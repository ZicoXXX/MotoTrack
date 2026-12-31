package com.mototrack.app.service

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import com.mototrack.app.model.AttitudeSnapshot
import com.mototrack.app.model.CalibrationConfig
import com.mototrack.app.model.MountOrientation
import com.mototrack.app.model.QuaternionData
import com.mototrack.app.model.Vec3
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.PI
import kotlin.math.sqrt

/**
 * Manages Android hardware sensors (Rotation Vector, Linear Acceleration, Gyroscope, Barometer)
 * and computes calibrated motorcycle lean/pitch/yaw + G-forces.
 */
class MotionSensorManager(context: Context) : SensorEventListener {

    private val sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val rotationSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
    private val linearAccelSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
    private val gyroSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val pressureSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_PRESSURE)

    val hasBarometer: Boolean = pressureSensor != null
    val hasRotationSensor: Boolean = rotationSensor != null

    @Volatile
    private var config: CalibrationConfig = CalibrationConfig()

    private val lock = Any()
    private var filteredQuat: QuaternionData? = null
    private var latestUserAccelG: Vec3 = Vec3(0.0, 0.0, 0.0)
    private var filteredGyroDegPerSec: Double = 0.0
    private var baseBaroAltitude: Double? = null
    private var latestBaroRelEle: Double? = null
    private var lastUiEmitMs: Long = 0L

    private var latestSnapshot: AttitudeSnapshot = AttitudeSnapshot()
    private val _attitudeFlow = MutableStateFlow(AttitudeSnapshot())
    val attitudeFlow: StateFlow<AttitudeSnapshot> = _attitudeFlow.asStateFlow()

    private val _baroRelEleFlow = MutableStateFlow<Double?>(null)
    val baroRelEleFlow: StateFlow<Double?> = _baroRelEleFlow.asStateFlow()

    private var isStarted = false

    fun updateConfig(newConfig: CalibrationConfig) {
        val restartNeeded = isStarted && newConfig.uiRefreshMode != config.uiRefreshMode
        config = newConfig
        if (restartNeeded) {
            stop()
            start()
        }
    }

    fun start() {
        if (isStarted) return
        isStarted = true
        val periodUs = config.uiRefreshMode.sensorSamplingPeriodUs
        rotationSensor?.let { sensorManager.registerListener(this, it, periodUs) }
        linearAccelSensor?.let { sensorManager.registerListener(this, it, periodUs) }
        gyroSensor?.let { sensorManager.registerListener(this, it, periodUs) }
        pressureSensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
    }

    fun stop() {
        if (!isStarted) return
        isStarted = false
        sensorManager.unregisterListener(this)
    }

    fun resetBarometerBaseline() {
        synchronized(lock) {
            baseBaroAltitude = null
            latestBaroRelEle = null
        }
        _baroRelEleFlow.value = null
    }

    fun currentSnapshot(): AttitudeSnapshot = synchronized(lock) { latestSnapshot }

    fun currentBaroRelativeElevation(): Double? = synchronized(lock) { latestBaroRelEle }

    /**
     * Captures the current filtered quaternion as the upright motorcycle reference.
     */
    fun calibrateNow(currentConfig: CalibrationConfig): CalibrationConfig {
        val ref = synchronized(lock) {
            (filteredQuat ?: latestSnapshot.rawQuaternion).normalized()
        }
        val detected = MountOrientation.detectFromGravity(ref, fallback = currentConfig.detectedMountOrientation)
        val updated = currentConfig.copy(
            mountReference = ref,
            isCalibrated = true,
            lastCalibratedAtMs = System.currentTimeMillis(),
            detectedMountOrientation = detected
        )
        config = updated
        return updated
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_LINEAR_ACCELERATION -> {
                val g = 9.80665
                synchronized(lock) {
                    latestUserAccelG = Vec3(
                        x = event.values[0] / g,
                        y = event.values[1] / g,
                        z = event.values[2] / g
                    )
                }
            }

            Sensor.TYPE_GYROSCOPE -> {
                val wx = event.values[0].toDouble()
                val wy = event.values[1].toDouble()
                val wz = event.values[2].toDouble()
                val magDeg = sqrt(wx * wx + wy * wy + wz * wz) * (180.0 / PI)
                synchronized(lock) {
                    filteredGyroDegPerSec = 0.3 * magDeg + 0.7 * filteredGyroDegPerSec
                }
            }

            Sensor.TYPE_PRESSURE -> {
                val hpa = event.values[0]
                if (hpa > 300f && hpa < 1100f) {
                    val alt = SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE, hpa).toDouble()
                    val rel = synchronized(lock) {
                        if (baseBaroAltitude == null) baseBaroAltitude = alt
                        val r = alt - (baseBaroAltitude ?: alt)
                        latestBaroRelEle = r
                        r
                    }
                    _baroRelEleFlow.value = rel
                }
            }

            Sensor.TYPE_ROTATION_VECTOR -> {
                val qArr = FloatArray(4)
                SensorManager.getQuaternionFromVector(qArr, event.values)
                // Android getQuaternionFromVector returns [w, x, y, z]
                val rawQ = QuaternionData(
                    x = qArr[1].toDouble(),
                    y = qArr[2].toDouble(),
                    z = qArr[3].toDouble(),
                    w = qArr[0].toDouble()
                ).normalized()

                val cfg = config
                val alpha = cfg.smoothingFactor.coerceIn(0.05, 0.8)

                val snap = synchronized(lock) {
                    val smoothQ = if (filteredQuat == null) {
                        rawQ
                    } else {
                        QuaternionData.slerp(filteredQuat!!, rawQ, alpha)
                    }
                    filteredQuat = smoothQ

                    val (rawRoll, rawPitch, rawYaw) = smoothQ.toEulerDegrees()
                    val orient = cfg.effectiveMountOrientation
                    val (lean, pitch, yaw) = if (cfg.isCalibrated) {
                        orient.mapAngles(cfg.mountReference, smoothQ, cfg.invertRoll)
                    } else {
                        Triple(rawRoll, rawPitch, rawYaw)
                    }

                    val (gLat, gLon, _) = if (cfg.isCalibrated) {
                        orient.projectAcceleration(cfg.mountReference, latestUserAccelG, cfg.invertRoll)
                    } else {
                        Triple(latestUserAccelG.x, latestUserAccelG.y, latestUserAccelG.z)
                    }

                    val s = AttitudeSnapshot(
                        roll = lean,
                        pitch = pitch,
                        yaw = yaw,
                        rawRoll = rawRoll,
                        rawPitch = rawPitch,
                        rawYaw = rawYaw,
                        rawQuaternion = smoothQ,
                        gLat = gLat,
                        gLon = gLon,
                        gyroRateDegPerSec = filteredGyroDegPerSec
                    )
                    latestSnapshot = s
                    s
                }

                val now = System.currentTimeMillis()
                if (now - lastUiEmitMs >= cfg.uiRefreshMode.uiPublishIntervalMs) {
                    lastUiEmitMs = now
                    _attitudeFlow.value = snap
                }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        // No-op
    }
}
