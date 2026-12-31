package com.mototrack.app.service

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import com.mototrack.app.MainActivity
import com.mototrack.app.R
import com.mototrack.app.model.AttitudeSnapshot
import com.mototrack.app.model.CalibrationConfig
import com.mototrack.app.model.TrackPoint
import com.mototrack.app.model.TrackSession
import com.mototrack.app.model.TrackWaypoint
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max

data class LiveTelemetryState(
    val isRecording: Boolean = false,
    val speedKmh: Double = 0.0,
    val altitudeMeters: Double = 0.0,
    val horizontalAccuracy: Double = -1.0,
    val distanceMeters: Double = 0.0,
    val elapsedSec: Long = 0L,
    val pointCount: Int = 0,
    val waypointCount: Int = 0,
    val maxSpeedKmh: Double = 0.0,
    val maxLeftLean: Double = 0.0,
    val maxRightLean: Double = 0.0,
    val attitude: AttitudeSnapshot = AttitudeSnapshot(),
    val statusText: String = "等待开始骑行"
)

/**
 * Shared singleton repository & live state bridge between Foreground Service and Compose UI.
 */
object RideRepository {
    private lateinit var store: TrackStore
    private lateinit var motionManager: MotionSensorManager
    private var initialized = false

    private val _config = MutableStateFlow(CalibrationConfig())
    val config: StateFlow<CalibrationConfig> = _config.asStateFlow()

    private val _sessions = MutableStateFlow<List<TrackSession>>(emptyList())
    val sessions: StateFlow<List<TrackSession>> = _sessions.asStateFlow()

    private val _telemetry = MutableStateFlow(LiveTelemetryState())
    val telemetry: StateFlow<LiveTelemetryState> = _telemetry.asStateFlow()

    private val _activeSession = MutableStateFlow<TrackSession?>(null)
    val activeSession: StateFlow<TrackSession?> = _activeSession.asStateFlow()

    fun ensureInitialized(context: Context) {
        if (initialized) return
        val appCtx = context.applicationContext
        store = TrackStore(appCtx)
        motionManager = MotionSensorManager(appCtx)
        val loadedConfig = store.loadConfig()
        _config.value = loadedConfig
        motionManager.updateConfig(loadedConfig)
        motionManager.start()
        _sessions.value = store.loadAllSessions()
        initialized = true
    }

    fun motionManager(): MotionSensorManager = motionManager
    fun store(): TrackStore = store

    fun updateConfig(transform: (CalibrationConfig) -> CalibrationConfig) {
        val updated = transform(_config.value)
        _config.value = updated
        store.saveConfig(updated)
        motionManager.updateConfig(updated)
    }

    fun calibrateNow() {
        val updated = motionManager.calibrateNow(_config.value)
        _config.value = updated
        store.saveConfig(updated)
    }

    fun updateTelemetry(transform: (LiveTelemetryState) -> LiveTelemetryState) {
        _telemetry.value = transform(_telemetry.value)
    }

    fun setActiveSession(session: TrackSession?) {
        _activeSession.value = session
    }

    fun saveAndReloadSession(session: TrackSession) {
        store.saveSession(session)
        _sessions.value = store.loadAllSessions()
    }

    fun deleteSession(sessionId: String) {
        store.deleteSession(sessionId)
        _sessions.value = store.loadAllSessions()
    }
}

/**
 * Foreground location + sensor recording service that keeps recording smoothly
 * even when the screen is off or locked. Uses native LocationManager (no GMS required).
 */
class RideRecorderService : Service(), LocationListener {

    companion object {
        const val ACTION_START = "com.mototrack.app.action.START"
        const val ACTION_STOP = "com.mototrack.app.action.STOP"
        const val ACTION_WAYPOINT = "com.mototrack.app.action.WAYPOINT"
        private const val CHANNEL_ID = "mototrack_recording"
        private const val NOTIFICATION_ID = 1001

        fun startRecording(context: Context) {
            val intent = Intent(context, RideRecorderService::class.java).setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stopRecording(context: Context) {
            val intent = Intent(context, RideRecorderService::class.java).setAction(ACTION_STOP)
            context.startService(intent)
        }

        fun addWaypoint(context: Context) {
            val intent = Intent(context, RideRecorderService::class.java).setAction(ACTION_WAYPOINT)
            context.startService(intent)
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var sampleJob: Job? = null
    private lateinit var locationManager: LocationManager

    private val pointsBuffer = mutableListOf<TrackPoint>()
    private val waypointsBuffer = mutableListOf<TrackWaypoint>()
    private var currentSession: TrackSession? = null

    @Volatile
    private var lastLocation: Location? = null
    private var fusedAltitude: Double? = null
    private var lastBaroRelEle: Double? = null
    private var totalDistanceMeters: Double = 0.0
    private var maxSpeedKmh: Double = 0.0
    private var maxLeftLean: Double = 0.0
    private var maxRightLean: Double = 0.0

    override fun onCreate() {
        super.onCreate()
        RideRepository.ensureInitialized(this)
        locationManager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> beginRecording()
            ACTION_STOP -> finishRecording()
            ACTION_WAYPOINT -> recordWaypoint()
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        super.onDestroy()
        stopLocationUpdates()
        sampleJob?.cancel()
        scope.cancel()
    }

    @SuppressLint("MissingPermission")
    private fun beginRecording() {
        if (currentSession != null) return

        val notification = buildNotification("正在记录骑行轨迹与压弯姿态…")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        val cfg = RideRepository.config.value
        val motion = RideRepository.motionManager()
        motion.start()
        motion.resetBarometerBaseline()

        val now = System.currentTimeMillis()
        val titleFormat = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault())
        currentSession = TrackSession(
            name = "骑行 ${titleFormat.format(Date(now))}",
            startTimeMs = now,
            mountOrientation = cfg.effectiveMountOrientation,
            invertRoll = cfg.invertRoll
        )
        pointsBuffer.clear()
        waypointsBuffer.clear()
        fusedAltitude = null
        lastBaroRelEle = null
        totalDistanceMeters = 0.0
        maxSpeedKmh = 0.0
        maxLeftLean = 0.0
        maxRightLean = 0.0
        lastLocation = null

        RideRepository.setActiveSession(currentSession)
        RideRepository.updateTelemetry {
            it.copy(
                isRecording = true,
                distanceMeters = 0.0,
                elapsedSec = 0L,
                pointCount = 0,
                waypointCount = 0,
                maxSpeedKmh = 0.0,
                maxLeftLean = 0.0,
                maxRightLean = 0.0,
                statusText = "正在搜索 GPS 信号…"
            )
        }

        runCatching {
            if (locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                locationManager.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    400L,
                    0f,
                    this,
                    Looper.getMainLooper()
                )
            }
            if (locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                locationManager.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    2000L,
                    0f,
                    this,
                    Looper.getMainLooper()
                )
            }
        }

        sampleJob?.cancel()
        sampleJob = scope.launch {
            val intervalMs = RideRepository.config.value.samplingRate.intervalMs
            while (isActive) {
                samplePoint()
                delay(intervalMs)
            }
        }
    }

    private fun samplePoint() {
        val session = currentSession ?: return
        val now = System.currentTimeMillis()
        val elapsedSec = max(0L, (now - session.startTimeMs) / 1000L)
        val att = RideRepository.motionManager().currentSnapshot()
        val baroRel = RideRepository.motionManager().currentBaroRelativeElevation()
        val loc = lastLocation

        if (loc != null && loc.accuracy <= 65f) {
            val gpsEle = loc.altitude
            val ele = computeFusedElevation(gpsEle, baroRel)
            val speedMps = if (loc.hasSpeed()) max(0.0, loc.speed.toDouble()) else 0.0
            val course = if (loc.hasBearing()) loc.bearing.toDouble() else -1.0
            val vAcc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && loc.hasVerticalAccuracy()) {
                loc.verticalAccuracyMeters.toDouble()
            } else {
                12.0
            }

            val pt = TrackPoint(
                timestampMs = now,
                latitude = loc.latitude,
                longitude = loc.longitude,
                gpsAltitude = gpsEle,
                baroRelativeElevation = baroRel,
                fusedElevation = ele,
                speed = speedMps,
                course = course,
                heading = null,
                horizontalAccuracy = loc.accuracy.toDouble(),
                verticalAccuracy = vAcc,
                attitude = att
            )

            synchronized(pointsBuffer) {
                val prev = pointsBuffer.lastOrNull()
                if (prev != null) {
                    val dist = FloatArray(1)
                    Location.distanceBetween(prev.latitude, prev.longitude, pt.latitude, pt.longitude, dist)
                    val d = dist[0].toDouble()
                    if (d < 500.0) {
                        totalDistanceMeters += d
                    }
                }
                pointsBuffer.add(pt)
            }

            val speedKmh = speedMps * 3.6
            if (speedKmh > maxSpeedKmh && speedKmh < 320.0) maxSpeedKmh = speedKmh
            if (att.roll < 0 && abs(att.roll) > maxLeftLean) maxLeftLean = abs(att.roll)
            if (att.roll > 0 && att.roll > maxRightLean) maxRightLean = att.roll

            RideRepository.updateTelemetry {
                it.copy(
                    isRecording = true,
                    speedKmh = speedKmh,
                    altitudeMeters = ele,
                    horizontalAccuracy = loc.accuracy.toDouble(),
                    distanceMeters = totalDistanceMeters,
                    elapsedSec = elapsedSec,
                    pointCount = pointsBuffer.size,
                    waypointCount = waypointsBuffer.size,
                    maxSpeedKmh = maxSpeedKmh,
                    maxLeftLean = maxLeftLean,
                    maxRightLean = maxRightLean,
                    attitude = att,
                    statusText = String.format(Locale.US, "GPS 精度 ±%.0fm", loc.accuracy)
                )
            }
        } else {
            RideRepository.updateTelemetry {
                it.copy(
                    isRecording = true,
                    elapsedSec = elapsedSec,
                    attitude = att,
                    statusText = "正在搜索 GPS 信号…"
                )
            }
        }
    }

    private fun computeFusedElevation(gpsEle: Double, baroRel: Double?): Double {
        if (fusedAltitude == null) {
            fusedAltitude = gpsEle
            lastBaroRelEle = baroRel
            return gpsEle
        }
        var current = fusedAltitude!!
        if (baroRel != null && lastBaroRelEle != null) {
            val baroDelta = baroRel - lastBaroRelEle!!
            current += baroDelta
            // Gentle complementary pull toward GPS altitude to prevent barometric drift
            current = 0.96 * current + 0.04 * gpsEle
        } else {
            current = 0.85 * current + 0.15 * gpsEle
        }
        lastBaroRelEle = baroRel
        fusedAltitude = current
        return current
    }

    private fun recordWaypoint() {
        val loc = lastLocation ?: return
        val wp = TrackWaypoint(
            timestampMs = System.currentTimeMillis(),
            latitude = loc.latitude,
            longitude = loc.longitude,
            elevation = fusedAltitude ?: loc.altitude,
            label = "标记点 #${waypointsBuffer.size + 1}"
        )
        synchronized(waypointsBuffer) {
            waypointsBuffer.add(wp)
        }
        RideRepository.updateTelemetry { it.copy(waypointCount = waypointsBuffer.size) }
    }

    private fun finishRecording() {
        sampleJob?.cancel()
        stopLocationUpdates()

        val session = currentSession
        if (session != null) {
            val finalPoints = synchronized(pointsBuffer) { pointsBuffer.toList() }
            val finalWaypoints = synchronized(waypointsBuffer) { waypointsBuffer.toList() }
            if (finalPoints.isNotEmpty()) {
                val saved = session.copy(
                    endTimeMs = System.currentTimeMillis(),
                    points = finalPoints,
                    waypoints = finalWaypoints
                )
                RideRepository.saveAndReloadSession(saved)
            }
        }

        currentSession = null
        RideRepository.setActiveSession(null)
        RideRepository.updateTelemetry {
            it.copy(
                isRecording = false,
                speedKmh = 0.0,
                statusText = "骑行已保存"
            )
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun stopLocationUpdates() {
        runCatching { locationManager.removeUpdates(this) }
    }

    override fun onLocationChanged(location: Location) {
        // Prefer GPS over Network if both arrive close together
        val prev = lastLocation
        if (prev != null &&
            prev.provider == LocationManager.GPS_PROVIDER &&
            location.provider != LocationManager.GPS_PROVIDER &&
            (location.time - prev.time) < 5000L
        ) {
            return
        }
        lastLocation = location
    }

    @Deprecated("Deprecated in Android API 29")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "摩刻骑行记录",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "用于在锁屏或后台持续记录 GPS 与姿态数据"
            }
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(content: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("摩刻 · 骑行记录中")
            .setContentText(content)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setContentIntent(pendingIntent)
            .build()
    }
}
