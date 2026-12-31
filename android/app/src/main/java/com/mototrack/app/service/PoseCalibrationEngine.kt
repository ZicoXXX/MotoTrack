package com.mototrack.app.service

import com.mototrack.app.model.AutoCalibrationReport
import com.mototrack.app.model.MountOrientation
import com.mototrack.app.model.QuaternionData
import com.mototrack.app.model.TrackPoint
import com.mototrack.app.model.TrackSession
import java.util.Locale
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max

/**
 * Post-hoc calibration engine aligned with iOS PoseCalibrationEngine.
 * Uses the longest moving straight-line cruise segment as the upright reference,
 * avoiding parked/side-stand lean bias.
 */
object PoseCalibrationEngine {

    data class CalibratedSessionResult(
        val calibratedPoints: List<TrackPoint>,
        val report: AutoCalibrationReport
    )

    fun calibrateForExport(
        session: TrackSession,
        fallbackReference: QuaternionData? = null,
        mountOrientation: MountOrientation? = null,
        invertRoll: Boolean? = null
    ): CalibratedSessionResult {
        val points = session.points
        val orientation = mountOrientation ?: session.mountOrientation
        val shouldInvert = invertRoll ?: session.invertRoll

        if (points.isEmpty()) {
            return CalibratedSessionResult(
                calibratedPoints = emptyList(),
                report = AutoCalibrationReport(
                    method = "empty",
                    referenceQuaternion = QuaternionData.IDENTITY,
                    segmentStartMs = null,
                    segmentEndMs = null,
                    segmentDurationSec = 0.0,
                    sampleCount = 0,
                    summary = "无轨迹点"
                )
            )
        }

        val strictSeg = findLongestStableSegment(
            points = points,
            minSpeedMps = 4.2,
            maxQuatDeltaDegPerSec = 3.0,
            maxLinearG = 0.25,
            maxGyroDegPerSec = 35.0,
            maxCourseRateDegPerSec = 4.0
        )

        val chosenSeg: IntRange?
        val methodName: String
        if (strictSeg != null && durationSec(points, strictSeg) >= 3.0) {
            chosenSeg = strictSeg
            methodName = "longest_straight_cruise"
        } else {
            val relaxedSeg = findLongestStableSegment(
                points = points,
                minSpeedMps = 2.8,
                maxQuatDeltaDegPerSec = 5.0,
                maxLinearG = 0.35,
                maxGyroDegPerSec = 45.0,
                maxCourseRateDegPerSec = 8.0
            )
            if (relaxedSeg != null && durationSec(points, relaxedSeg) >= 2.0) {
                chosenSeg = relaxedSeg
                methodName = "longest_straight_cruise_relaxed"
            } else {
                chosenSeg = null
                methodName = if (fallbackReference != null) "manual_reference" else "first_sample_fallback"
            }
        }

        val referenceQuat: QuaternionData
        val segStartMs: Long?
        val segEndMs: Long?
        val segDuration: Double
        val sampleCount: Int
        val summary: String

        if (chosenSeg != null) {
            val slice = points.subList(chosenSeg.first, chosenSeg.last + 1)
            val quats = slice.map { it.attitude.rawQuaternion }
            referenceQuat = QuaternionData.average(quats)
            segStartMs = slice.first().timestampMs
            segEndMs = slice.last().timestampMs
            segDuration = durationSec(points, chosenSeg)
            sampleCount = quats.size
            summary = String.format(
                Locale.US,
                "已自动选取最长直道巡航段（%.1f 秒，%d 个采样点）作为直立基准，已排除停车歪车段",
                segDuration,
                sampleCount
            )
        } else if (fallbackReference != null) {
            referenceQuat = fallbackReference.normalized()
            segStartMs = null
            segEndMs = null
            segDuration = 0.0
            sampleCount = 0
            summary = "未检测到足够长的直道巡航段，已回退使用手动直立校准基准"
        } else {
            referenceQuat = points.first().attitude.rawQuaternion.normalized()
            segStartMs = points.first().timestampMs
            segEndMs = points.first().timestampMs
            segDuration = 0.0
            sampleCount = 1
            summary = "未检测到直道稳定段且无手动校准，已使用起点姿态作为临时基准"
        }

        val calibratedPoints = points.map { pt ->
            val (lean, pitch, yaw) = orientation.mapAngles(
                reference = referenceQuat,
                current = pt.attitude.rawQuaternion,
                invertRoll = shouldInvert
            )
            pt.copy(
                attitude = pt.attitude.copy(
                    roll = lean,
                    pitch = pitch,
                    yaw = yaw
                )
            )
        }

        return CalibratedSessionResult(
            calibratedPoints = calibratedPoints,
            report = AutoCalibrationReport(
                method = methodName,
                referenceQuaternion = referenceQuat,
                segmentStartMs = segStartMs,
                segmentEndMs = segEndMs,
                segmentDurationSec = segDuration,
                sampleCount = sampleCount,
                summary = summary
            )
        )
    }

    private fun findLongestStableSegment(
        points: List<TrackPoint>,
        minSpeedMps: Double,
        maxQuatDeltaDegPerSec: Double,
        maxLinearG: Double,
        maxGyroDegPerSec: Double,
        maxCourseRateDegPerSec: Double
    ): IntRange? {
        if (points.size < 2) return null

        var bestRange: IntRange? = null
        var bestDuration = -1.0
        var currentStart: Int? = null

        for (i in 1 until points.size) {
            val prev = points[i - 1]
            val curr = points[i]
            val dt = max(0.05, (curr.timestampMs - prev.timestampMs) / 1000.0)

            val qDeltaRate = prev.attitude.rawQuaternion.angleDegreesTo(curr.attitude.rawQuaternion) / dt
            val gMag = hypot(curr.attitude.gLat, curr.attitude.gLon)
            val gyro = curr.attitude.gyroRateDegPerSec

            val isMoving = prev.speed >= minSpeedMps && curr.speed >= minSpeedMps
            var courseStable = true
            if (prev.course >= 0.0 && curr.course >= 0.0) {
                val courseDiff = shortestAngleDelta(prev.course, curr.course)
                if (abs(courseDiff) / dt > maxCourseRateDegPerSec) {
                    courseStable = false
                }
            }

            val isStable = isMoving &&
                qDeltaRate <= maxQuatDeltaDegPerSec &&
                gMag <= maxLinearG &&
                gyro <= maxGyroDegPerSec &&
                courseStable

            if (isStable) {
                if (currentStart == null) currentStart = i - 1
                val candidate = currentStart..i
                val dur = durationSec(points, candidate)
                if (dur > bestDuration) {
                    bestDuration = dur
                    bestRange = candidate
                }
            } else {
                currentStart = null
            }
        }

        return bestRange
    }

    private fun durationSec(points: List<TrackPoint>, range: IntRange): Double {
        if (range.last <= range.first) return 0.0
        return max(0L, points[range.last].timestampMs - points[range.first].timestampMs) / 1000.0
    }

    private fun shortestAngleDelta(a: Double, b: Double): Double {
        var diff = (b - a) % 360.0
        if (diff > 180.0) diff -= 360.0
        if (diff < -180.0) diff += 360.0
        return diff
    }
}
