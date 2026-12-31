package com.mototrack.app.model

import android.location.Location
import java.util.UUID
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.sqrt

data class Vec3(val x: Double, val y: Double, val z: Double) {
    fun dot(other: Vec3): Double = x * other.x + y * other.y + z * other.z
    fun cross(other: Vec3): Vec3 = Vec3(
        x = y * other.z - z * other.y,
        y = z * other.x - x * other.z,
        z = x * other.y - y * other.x
    )
    fun length(): Double = sqrt(x * x + y * y + z * z)
    fun normalized(): Vec3 {
        val len = length()
        return if (len > 1e-9) Vec3(x / len, y / len, z / len) else Vec3(0.0, 0.0, 1.0)
    }
}

/**
 * Unit quaternion stored in lossless form for gimbal-lock-free pose recording and calibration.
 * Fully aligned with iOS MotoTrack QuaternionData.
 */
data class QuaternionData(
    val x: Double,
    val y: Double,
    val z: Double,
    val w: Double
) {
    companion object {
        val IDENTITY = QuaternionData(0.0, 0.0, 0.0, 1.0)

        fun average(quaternions: List<QuaternionData>): QuaternionData {
            val first = quaternions.firstOrNull()?.normalized() ?: return IDENTITY
            var sx = 0.0
            var sy = 0.0
            var sz = 0.0
            var sw = 0.0
            for (raw in quaternions) {
                val q = raw.normalized()
                val dot = first.x * q.x + first.y * q.y + first.z * q.z + first.w * q.w
                val s = if (dot < 0.0) -1.0 else 1.0
                sx += s * q.x
                sy += s * q.y
                sz += s * q.z
                sw += s * q.w
            }
            return QuaternionData(sx, sy, sz, sw).normalized()
        }

        fun slerp(from: QuaternionData, to: QuaternionData, t: Double): QuaternionData {
            val q1 = from.normalized()
            var q2 = to.normalized()
            var dot = q1.x * q2.x + q1.y * q2.y + q1.z * q2.z + q1.w * q2.w

            if (dot < 0.0) {
                dot = -dot
                q2 = QuaternionData(-q2.x, -q2.y, -q2.z, -q2.w)
            }

            if (dot > 0.9995) {
                return QuaternionData(
                    x = q1.x + t * (q2.x - q1.x),
                    y = q1.y + t * (q2.y - q1.y),
                    z = q1.z + t * (q2.z - q1.z),
                    w = q1.w + t * (q2.w - q1.w)
                ).normalized()
            }

            val theta0 = acos(dot.coerceIn(-1.0, 1.0))
            val theta = theta0 * t
            val sinTheta = sin(theta)
            val sinTheta0 = sin(theta0)
            val s0 = cos(theta) - dot * sinTheta / sinTheta0
            val s1 = sinTheta / sinTheta0

            return QuaternionData(
                x = s0 * q1.x + s1 * q2.x,
                y = s0 * q1.y + s1 * q2.y,
                z = s0 * q1.z + s1 * q2.z,
                w = s0 * q1.w + s1 * q2.w
            ).normalized()
        }
    }

    fun normalized(): QuaternionData {
        val len = sqrt(x * x + y * y + z * z + w * w)
        return if (len > 1e-9) {
            QuaternionData(x / len, y / len, z / len, w / len)
        } else {
            IDENTITY
        }
    }

    fun inverse(): QuaternionData {
        val n = normalized()
        return QuaternionData(-n.x, -n.y, -n.z, n.w)
    }

    fun angleDegreesTo(other: QuaternionData): Double {
        val q1 = normalized()
        val q2 = other.normalized()
        val dot = min(1.0, abs(q1.x * q2.x + q1.y * q2.y + q1.z * q2.z + q1.w * q2.w))
        return 2.0 * acos(dot) * (180.0 / PI)
    }

    fun rotate(v: Vec3): Vec3 {
        val q = normalized()
        val tx = 2.0 * (q.y * v.z - q.z * v.y)
        val ty = 2.0 * (q.z * v.x - q.x * v.z)
        val tz = 2.0 * (q.x * v.y - q.y * v.x)
        return Vec3(
            x = v.x + q.w * tx + (q.y * tz - q.z * ty),
            y = v.y + q.w * ty + (q.z * tx - q.x * tz),
            z = v.z + q.w * tz + (q.x * ty - q.y * tx)
        )
    }

    fun toEulerDegrees(): Triple<Double, Double, Double> {
        val q = normalized()
        val sinrCosp = 2.0 * (q.w * q.x + q.y * q.z)
        val cosrCosp = 1.0 - 2.0 * (q.x * q.x + q.y * q.y)
        val roll = atan2(sinrCosp, cosrCosp)

        val sinp = 2.0 * (q.w * q.y - q.z * q.x)
        val pitch = if (abs(sinp) >= 1.0) (PI / 2.0) * sign(sinp) else asin(sinp)

        val sinyCosp = 2.0 * (q.w * q.z + q.x * q.y)
        val cosyCosp = 1.0 - 2.0 * (q.y * q.y + q.z * q.z)
        val yaw = atan2(sinyCosp, cosyCosp)

        val radToDeg = 180.0 / PI
        return Triple(roll * radToDeg, pitch * radToDeg, yaw * radToDeg)
    }
}

enum class MountOrientation(
    val rawValue: String,
    val displayName: String,
    val shortName: String
) {
    AUTO("auto", "自动判断（校准时识别）", "自动"),
    PORTRAIT("portrait", "竖放", "竖放"),
    LANDSCAPE_LEFT("landscapeLeft", "横放（左侧）", "横放(左)"),
    LANDSCAPE_RIGHT("landscapeRight", "横放（右侧）", "横放(右)");

    companion object {
        fun fromRaw(raw: String?): MountOrientation =
            entries.firstOrNull { it.rawValue == raw } ?: AUTO

        fun detectFromGravity(
            reference: QuaternionData,
            fallback: MountOrientation = PORTRAIT
        ): MountOrientation {
            val ref = reference.normalized()
            val up = ref.inverse().rotate(Vec3(0.0, 0.0, 1.0))
            val ax = abs(up.x)
            val ay = abs(up.y)
            return when {
                ax > ay && ax > 0.32 -> if (up.x > 0) LANDSCAPE_LEFT else LANDSCAPE_RIGHT
                ay >= ax && ay > 0.32 -> PORTRAIT
                else -> if (fallback == AUTO) PORTRAIT else fallback
            }
        }
    }

    fun bikeBasis(reference: QuaternionData): Triple<Vec3, Vec3, Vec3> {
        if (this == AUTO) {
            return detectFromGravity(reference).bikeBasis(reference)
        }
        val ref = reference.normalized()
        val worldUp = Vec3(0.0, 0.0, 1.0)

        val (rightHint, topHint) = when (this) {
            AUTO, PORTRAIT -> Vec3(1.0, 0.0, 0.0) to Vec3(0.0, 1.0, 0.0)
            LANDSCAPE_LEFT -> Vec3(0.0, -1.0, 0.0) to Vec3(1.0, 0.0, 0.0)
            LANDSCAPE_RIGHT -> Vec3(0.0, 1.0, 0.0) to Vec3(-1.0, 0.0, 0.0)
        }

        val upBike = ref.inverse().rotate(worldUp).normalized()
        val rDotU = rightHint.dot(upBike)
        var rProj = Vec3(
            x = rightHint.x - rDotU * upBike.x,
            y = rightHint.y - rDotU * upBike.y,
            z = rightHint.z - rDotU * upBike.z
        )
        if (rProj.length() < 1e-4) {
            rProj = topHint.cross(upBike)
        }
        val rightBike = rProj.normalized()
        val forwardBike = upBike.cross(rightBike).normalized()
        return Triple(rightBike, forwardBike, upBike)
    }

    fun mapAngles(
        reference: QuaternionData,
        current: QuaternionData,
        invertRoll: Boolean
    ): Triple<Double, Double, Double> {
        val ref = reference.normalized()
        val curr = current.normalized()
        val worldUp = Vec3(0.0, 0.0, 1.0)
        val (rightBike, forwardBike, upBike) = bikeBasis(ref)

        val upCurr = curr.inverse().rotate(worldUp).normalized()
        val upComp = upCurr.dot(upBike)
        val rightComp = upCurr.dot(rightBike)
        val fwdComp = upCurr.dot(forwardBike)

        val radToDeg = 180.0 / PI
        var lean = atan2(-rightComp, upComp) * radToDeg
        val pitch = atan2(fwdComp, upComp) * radToDeg

        val fwdWorldRef = ref.rotate(forwardBike)
        val fwdWorldCurr = curr.rotate(forwardBike)
        var yaw = (atan2(fwdWorldCurr.y, fwdWorldCurr.x) - atan2(fwdWorldRef.y, fwdWorldRef.x)) * radToDeg
        if (yaw > 180.0) yaw -= 360.0
        if (yaw < -180.0) yaw += 360.0

        if (invertRoll) lean = -lean
        return Triple(lean, pitch, yaw)
    }

    fun projectAcceleration(
        reference: QuaternionData,
        userAccelG: Vec3,
        invertRoll: Boolean
    ): Triple<Double, Double, Double> {
        val (rightBike, forwardBike, upBike) = bikeBasis(reference)
        var gLat = userAccelG.dot(rightBike)
        val gLon = userAccelG.dot(forwardBike)
        val gVert = userAccelG.dot(upBike)
        if (invertRoll) gLat = -gLat
        return Triple(gLat, gLon, gVert)
    }
}

enum class SamplingRate(val hz: Int, val displayName: String) {
    HZ1(1, "1 Hz（省电巡航）"),
    HZ2(2, "2 Hz（均衡推荐）"),
    HZ5(5, "5 Hz（跑山精细）");

    val intervalMs: Long get() = (1000L / hz)

    companion object {
        fun fromHz(hz: Int): SamplingRate = entries.firstOrNull { it.hz == hz } ?: HZ2
    }
}

enum class UIRefreshMode(
    val rawValue: String,
    val displayName: String,
    val uiPublishIntervalMs: Long,
    val sensorSamplingPeriodUs: Int
) {
    HIGH("high", "高刷流畅（30 Hz）", 33L, 33_333),
    ECO("eco", "省电低刷（10 Hz）", 95L, 50_000);

    companion object {
        fun fromRaw(raw: String?): UIRefreshMode = entries.firstOrNull { it.rawValue == raw } ?: HIGH
    }
}

data class CalibrationConfig(
    val mountReference: QuaternionData = QuaternionData.IDENTITY,
    val isCalibrated: Boolean = false,
    val lastCalibratedAtMs: Long? = null,
    val smoothingFactor: Double = 0.22,
    val mountOrientation: MountOrientation = MountOrientation.AUTO,
    val detectedMountOrientation: MountOrientation = MountOrientation.PORTRAIT,
    val invertRoll: Boolean = false,
    val samplingRate: SamplingRate = SamplingRate.HZ2,
    val autoCalibrateOnExport: Boolean = true,
    val uiRefreshMode: UIRefreshMode = UIRefreshMode.HIGH
) {
    val effectiveMountOrientation: MountOrientation
        get() = if (mountOrientation == MountOrientation.AUTO) {
            if (detectedMountOrientation == MountOrientation.AUTO) MountOrientation.PORTRAIT else detectedMountOrientation
        } else {
            mountOrientation
        }
}

data class AttitudeSnapshot(
    val roll: Double = 0.0,
    val pitch: Double = 0.0,
    val yaw: Double = 0.0,
    val rawRoll: Double = 0.0,
    val rawPitch: Double = 0.0,
    val rawYaw: Double = 0.0,
    val rawQuaternion: QuaternionData = QuaternionData.IDENTITY,
    val gLat: Double = 0.0,
    val gLon: Double = 0.0,
    val gyroRateDegPerSec: Double = 0.0
)

data class TrackPoint(
    val id: String = UUID.randomUUID().toString(),
    val timestampMs: Long,
    val latitude: Double,
    val longitude: Double,
    val gpsAltitude: Double,
    val baroRelativeElevation: Double?,
    val fusedElevation: Double,
    val speed: Double, // m/s
    val course: Double, // degrees, -1 if invalid
    val heading: Double?, // degrees
    val horizontalAccuracy: Double,
    val verticalAccuracy: Double,
    val attitude: AttitudeSnapshot
) {
    val speedKmh: Double get() = max(0.0, speed) * 3.6
}

data class TrackWaypoint(
    val id: String = UUID.randomUUID().toString(),
    val timestampMs: Long,
    val latitude: Double,
    val longitude: Double,
    val elevation: Double,
    val label: String
)

data class AutoCalibrationReport(
    val method: String,
    val referenceQuaternion: QuaternionData,
    val segmentStartMs: Long?,
    val segmentEndMs: Long?,
    val segmentDurationSec: Double,
    val sampleCount: Int,
    val summary: String
)

data class TrackSession(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val startTimeMs: Long,
    val endTimeMs: Long? = null,
    val mountOrientation: MountOrientation = MountOrientation.PORTRAIT,
    val invertRoll: Boolean = false,
    val points: List<TrackPoint> = emptyList(),
    val waypoints: List<TrackWaypoint> = emptyList()
) {
    val durationSec: Double
        get() {
            val end = endTimeMs ?: points.lastOrNull()?.timestampMs ?: startTimeMs
            return max(0L, end - startTimeMs) / 1000.0
        }

    val totalDistanceMeters: Double
        get() {
            if (points.size <= 1) return 0.0
            var total = 0.0
            val results = FloatArray(1)
            for (i in 1 until points.size) {
                Location.distanceBetween(
                    points[i - 1].latitude,
                    points[i - 1].longitude,
                    points[i].latitude,
                    points[i].longitude,
                    results
                )
                val delta = results[0].toDouble()
                if (delta < 500.0) total += delta
            }
            return total
        }

    val maxSpeedKmh: Double
        get() = points.maxOfOrNull { it.speedKmh } ?: 0.0

    val averageSpeedKmh: Double
        get() {
            val secs = durationSec
            return if (secs > 0.0) (totalDistanceMeters / secs) * 3.6 else 0.0
        }

    val totalElevationGain: Double
        get() {
            if (points.size <= 1) return 0.0
            var gain = 0.0
            var anchor = points[0].fusedElevation
            for (i in 1 until points.size) {
                val curr = points[i].fusedElevation
                val diff = curr - anchor
                if (diff >= 1.0 && diff < 50.0) {
                    gain += diff
                    anchor = curr
                } else if (diff <= -1.0) {
                    anchor = curr
                }
            }
            return gain
        }

    val maxLeftLean: Double
        get() = abs(points.minOfOrNull { it.attitude.roll } ?: 0.0)

    val maxRightLean: Double
        get() = max(0.0, points.maxOfOrNull { it.attitude.roll } ?: 0.0)
}
