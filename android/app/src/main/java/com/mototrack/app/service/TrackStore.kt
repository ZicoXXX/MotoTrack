package com.mototrack.app.service

import android.content.Context
import com.mototrack.app.model.AttitudeSnapshot
import com.mototrack.app.model.CalibrationConfig
import com.mototrack.app.model.MountOrientation
import com.mototrack.app.model.QuaternionData
import com.mototrack.app.model.SamplingRate
import com.mototrack.app.model.TrackPoint
import com.mototrack.app.model.TrackSession
import com.mototrack.app.model.TrackWaypoint
import com.mototrack.app.model.UIRefreshMode
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Local JSON persistence for calibration settings and ride sessions.
 * Uses built-in org.json to keep dependencies minimal and rock-solid.
 */
class TrackStore(context: Context) {

    private val tracksDir = File(context.filesDir, "tracks").apply { mkdirs() }
    private val configFile = File(context.filesDir, "calibration_config.json")

    fun loadConfig(): CalibrationConfig {
        if (!configFile.exists()) return CalibrationConfig()
        return runCatching {
            val o = JSONObject(configFile.readText(Charsets.UTF_8))
            val rq = o.optJSONObject("mountReference")
            CalibrationConfig(
                mountReference = if (rq != null) {
                    QuaternionData(
                        x = rq.optDouble("x", 0.0),
                        y = rq.optDouble("y", 0.0),
                        z = rq.optDouble("z", 0.0),
                        w = rq.optDouble("w", 1.0)
                    )
                } else {
                    QuaternionData.IDENTITY
                },
                isCalibrated = o.optBoolean("isCalibrated", false),
                lastCalibratedAtMs = if (o.has("lastCalibratedAtMs") && !o.isNull("lastCalibratedAtMs")) {
                    o.getLong("lastCalibratedAtMs")
                } else {
                    null
                },
                smoothingFactor = o.optDouble("smoothingFactor", 0.22),
                mountOrientation = MountOrientation.fromRaw(o.optString("mountOrientation", "auto")),
                detectedMountOrientation = MountOrientation.fromRaw(o.optString("detectedMountOrientation", "portrait")),
                invertRoll = o.optBoolean("invertRoll", false),
                samplingRate = SamplingRate.fromHz(o.optInt("samplingRate", 2)),
                autoCalibrateOnExport = o.optBoolean("autoCalibrateOnExport", true),
                uiRefreshMode = UIRefreshMode.fromRaw(o.optString("uiRefreshMode", "high"))
            )
        }.getOrDefault(CalibrationConfig())
    }

    fun saveConfig(config: CalibrationConfig) {
        val o = JSONObject().apply {
            put("mountReference", JSONObject().apply {
                put("x", config.mountReference.x)
                put("y", config.mountReference.y)
                put("z", config.mountReference.z)
                put("w", config.mountReference.w)
            })
            put("isCalibrated", config.isCalibrated)
            put("lastCalibratedAtMs", config.lastCalibratedAtMs ?: JSONObject.NULL)
            put("smoothingFactor", config.smoothingFactor)
            put("mountOrientation", config.mountOrientation.rawValue)
            put("detectedMountOrientation", config.detectedMountOrientation.rawValue)
            put("invertRoll", config.invertRoll)
            put("samplingRate", config.samplingRate.hz)
            put("autoCalibrateOnExport", config.autoCalibrateOnExport)
            put("uiRefreshMode", config.uiRefreshMode.rawValue)
        }
        configFile.writeText(o.toString(), Charsets.UTF_8)
    }

    fun saveSession(session: TrackSession) {
        val file = File(tracksDir, "${session.id}.json")
        file.writeText(sessionToJson(session).toString(), Charsets.UTF_8)
    }

    fun deleteSession(sessionId: String) {
        File(tracksDir, "$sessionId.json").delete()
    }

    fun loadAllSessions(): List<TrackSession> {
        val files = tracksDir.listFiles { f -> f.extension == "json" } ?: return emptyList()
        return files.mapNotNull { file ->
            runCatching { jsonToSession(JSONObject(file.readText(Charsets.UTF_8))) }.getOrNull()
        }.sortedByDescending { it.startTimeMs }
    }

    private fun sessionToJson(s: TrackSession): JSONObject = JSONObject().apply {
        put("id", s.id)
        put("name", s.name)
        put("startTimeMs", s.startTimeMs)
        put("endTimeMs", s.endTimeMs ?: JSONObject.NULL)
        put("mountOrientation", s.mountOrientation.rawValue)
        put("invertRoll", s.invertRoll)

        val pts = JSONArray()
        for (p in s.points) {
            pts.put(JSONObject().apply {
                put("id", p.id)
                put("t", p.timestampMs)
                put("lat", p.latitude)
                put("lon", p.longitude)
                put("gpsEle", p.gpsAltitude)
                put("baro", p.baroRelativeElevation ?: JSONObject.NULL)
                put("ele", p.fusedElevation)
                put("spd", p.speed)
                put("crs", p.course)
                put("hdg", p.heading ?: JSONObject.NULL)
                put("hAcc", p.horizontalAccuracy)
                put("vAcc", p.verticalAccuracy)
                put("roll", p.attitude.roll)
                put("pitch", p.attitude.pitch)
                put("yaw", p.attitude.yaw)
                put("rRoll", p.attitude.rawRoll)
                put("rPitch", p.attitude.rawPitch)
                put("rYaw", p.attitude.rawYaw)
                put("qx", p.attitude.rawQuaternion.x)
                put("qy", p.attitude.rawQuaternion.y)
                put("qz", p.attitude.rawQuaternion.z)
                put("qw", p.attitude.rawQuaternion.w)
                put("gLat", p.attitude.gLat)
                put("gLon", p.attitude.gLon)
                put("gyro", p.attitude.gyroRateDegPerSec)
            })
        }
        put("points", pts)

        val wps = JSONArray()
        for (w in s.waypoints) {
            wps.put(JSONObject().apply {
                put("id", w.id)
                put("t", w.timestampMs)
                put("lat", w.latitude)
                put("lon", w.longitude)
                put("ele", w.elevation)
                put("label", w.label)
            })
        }
        put("waypoints", wps)
    }

    private fun jsonToSession(o: JSONObject): TrackSession {
        val ptsArr = o.optJSONArray("points") ?: JSONArray()
        val points = ArrayList<TrackPoint>(ptsArr.length())
        for (i in 0 until ptsArr.length()) {
            val p = ptsArr.getJSONObject(i)
            points.add(
                TrackPoint(
                    id = p.optString("id"),
                    timestampMs = p.getLong("t"),
                    latitude = p.getDouble("lat"),
                    longitude = p.getDouble("lon"),
                    gpsAltitude = p.optDouble("gpsEle", 0.0),
                    baroRelativeElevation = if (p.has("baro") && !p.isNull("baro")) p.getDouble("baro") else null,
                    fusedElevation = p.optDouble("ele", 0.0),
                    speed = p.optDouble("spd", 0.0),
                    course = p.optDouble("crs", -1.0),
                    heading = if (p.has("hdg") && !p.isNull("hdg")) p.getDouble("hdg") else null,
                    horizontalAccuracy = p.optDouble("hAcc", 99.0),
                    verticalAccuracy = p.optDouble("vAcc", 99.0),
                    attitude = AttitudeSnapshot(
                        roll = p.optDouble("roll", 0.0),
                        pitch = p.optDouble("pitch", 0.0),
                        yaw = p.optDouble("yaw", 0.0),
                        rawRoll = p.optDouble("rRoll", 0.0),
                        rawPitch = p.optDouble("rPitch", 0.0),
                        rawYaw = p.optDouble("rYaw", 0.0),
                        rawQuaternion = QuaternionData(
                            x = p.optDouble("qx", 0.0),
                            y = p.optDouble("qy", 0.0),
                            z = p.optDouble("qz", 0.0),
                            w = p.optDouble("qw", 1.0)
                        ),
                        gLat = p.optDouble("gLat", 0.0),
                        gLon = p.optDouble("gLon", 0.0),
                        gyroRateDegPerSec = p.optDouble("gyro", 0.0)
                    )
                )
            )
        }

        val wpsArr = o.optJSONArray("waypoints") ?: JSONArray()
        val waypoints = ArrayList<TrackWaypoint>(wpsArr.length())
        for (i in 0 until wpsArr.length()) {
            val w = wpsArr.getJSONObject(i)
            waypoints.add(
                TrackWaypoint(
                    id = w.optString("id"),
                    timestampMs = w.getLong("t"),
                    latitude = w.getDouble("lat"),
                    longitude = w.getDouble("lon"),
                    elevation = w.optDouble("ele", 0.0),
                    label = w.optString("label", "标记点")
                )
            )
        }

        return TrackSession(
            id = o.getString("id"),
            name = o.optString("name", "骑行记录"),
            startTimeMs = o.getLong("startTimeMs"),
            endTimeMs = if (o.has("endTimeMs") && !o.isNull("endTimeMs")) o.getLong("endTimeMs") else null,
            mountOrientation = MountOrientation.fromRaw(o.optString("mountOrientation", "portrait")),
            invertRoll = o.optBoolean("invertRoll", false),
            points = points,
            waypoints = waypoints
        )
    }
}
