import Foundation

/// Post-hoc calibration engine that analyzes a full ride session at export time
/// and uses the longest stable upright segment as the standard reference pose.
enum PoseCalibrationEngine {

    struct CalibratedSessionResult {
        var calibratedPoints: [TrackPoint]
        var report: AutoCalibrationReport
    }

    /// Recomputes calibrated roll/pitch/yaw for every point in `session`
    /// using the longest continuous stable segment found in the recording.
    static func calibrateForExport(
        session: TrackSession,
        fallbackReference: QuaternionData? = nil,
        mountOrientation: MountOrientation? = nil,
        invertRoll: Bool? = nil
    ) -> CalibratedSessionResult {
        let points = session.points
        let orientation = mountOrientation ?? session.mountOrientation
        let shouldInvert = invertRoll ?? session.invertRoll

        guard !points.isEmpty else {
            return CalibratedSessionResult(
                calibratedPoints: [],
                report: AutoCalibrationReport(
                    method: "empty",
                    referenceQuaternion: .identity,
                    segmentStart: nil,
                    segmentEnd: nil,
                    segmentDuration: 0,
                    sampleCount: 0,
                    summary: "无轨迹点"
                )
            )
        }

        // Pass 1: Strict stability criteria (low gyro, low G-force, straight/stationary)
        let strictSegment = findLongestStableSegment(
            in: points,
            maxQuatDeltaDegPerSec: 2.5,
            maxLinearG: 0.18,
            maxGyroDegPerSec: 4.5,
            maxCourseRateDegPerSec: 5.0
        )

        // Pass 2: Relaxed fallback if the ride was very bumpy or short
        let chosenSegment: Range<Int>?
        let methodName: String
        if let strict = strictSegment, duration(of: points, range: strict) >= 2.0 {
            chosenSegment = strict
            methodName = "longest_stable_segment"
        } else if let relaxed = findLongestStableSegment(
            in: points,
            maxQuatDeltaDegPerSec: 5.0,
            maxLinearG: 0.30,
            maxGyroDegPerSec: 10.0,
            maxCourseRateDegPerSec: 12.0
        ), duration(of: points, range: relaxed) >= 1.0 {
            chosenSegment = relaxed
            methodName = "longest_stable_segment_relaxed"
        } else {
            chosenSegment = nil
            methodName = fallbackReference != nil ? "manual_reference" : "first_sample_fallback"
        }

        let referenceQuat: QuaternionData
        let segStart: Date?
        let segEnd: Date?
        let segDuration: TimeInterval
        let sampleCount: Int
        let summary: String

        if let seg = chosenSegment {
            let quats = points[seg].map { $0.attitude.rawQuaternion }
            referenceQuat = QuaternionData.average(quats)
            segStart = points[seg.lowerBound].timestamp
            segEnd = points[seg.upperBound - 1].timestamp
            segDuration = duration(of: points, range: seg)
            sampleCount = quats.count
            summary = String(
                format: "已自动选取最长稳定段（%.1f 秒，%d 个采样点）作为直立基准",
                segDuration,
                sampleCount
            )
        } else if let fallback = fallbackReference {
            referenceQuat = fallback.normalized
            segStart = nil
            segEnd = nil
            segDuration = 0
            sampleCount = 0
            summary = "未检测到足够长的稳定段，已回退使用手动校准基准"
        } else {
            referenceQuat = points[0].attitude.rawQuaternion.normalized
            segStart = points[0].timestamp
            segEnd = points[0].timestamp
            segDuration = 0
            sampleCount = 1
            summary = "未检测到稳定段，已使用起点姿态作为临时基准"
        }

        let refInv = referenceQuat.inverse
        let calibratedPoints = points.map { point -> TrackPoint in
            var copy = point
            let relQuat = refInv.multiplied(by: point.attitude.rawQuaternion)
            let euler = relQuat.toEulerDegrees()
            let mapped = orientation.mapAngles(
                roll: euler.roll,
                pitch: euler.pitch,
                yaw: euler.yaw,
                invertRoll: shouldInvert
            )
            copy.attitude.roll = mapped.lean
            copy.attitude.pitch = mapped.pitch
            copy.attitude.yaw = mapped.yaw
            return copy
        }

        return CalibratedSessionResult(
            calibratedPoints: calibratedPoints,
            report: AutoCalibrationReport(
                method: methodName,
                referenceQuaternion: referenceQuat,
                segmentStart: segStart,
                segmentEnd: segEnd,
                segmentDuration: segDuration,
                sampleCount: sampleCount,
                summary: summary
            )
        )
    }

    private static func findLongestStableSegment(
        in points: [TrackPoint],
        maxQuatDeltaDegPerSec: Double,
        maxLinearG: Double,
        maxGyroDegPerSec: Double,
        maxCourseRateDegPerSec: Double
    ) -> Range<Int>? {
        guard points.count >= 2 else { return nil }

        var bestRange: Range<Int>?
        var bestDuration: TimeInterval = -1
        var currentStart: Int?

        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let dt = max(0.05, curr.timestamp.timeIntervalSince(prev.timestamp))

            let qDeltaRate = prev.attitude.rawQuaternion.angleDegrees(to: curr.attitude.rawQuaternion) / dt
            let gMag = hypot(curr.attitude.gLat, curr.attitude.gLon)
            let gyro = curr.attitude.gyroRateDegPerSec

            // Check course stability only when moving above ~5 km/h (1.4 m/s)
            var courseStable = true
            if prev.speed > 1.4 && curr.speed > 1.4 && prev.course >= 0 && curr.course >= 0 {
                let courseDiff = shortestAngleDelta(from: prev.course, to: curr.course)
                if abs(courseDiff) / dt > maxCourseRateDegPerSec {
                    courseStable = false
                }
            }

            let isStable = (qDeltaRate <= maxQuatDeltaDegPerSec)
                && (gMag <= maxLinearG)
                && (gyro <= maxGyroDegPerSec)
                && courseStable

            if isStable {
                if currentStart == nil {
                    currentStart = i - 1
                }
                let candidate = currentStart! ..< (i + 1)
                let dur = duration(of: points, range: candidate)
                if dur > bestDuration {
                    bestDuration = dur
                    bestRange = candidate
                }
            } else {
                currentStart = nil
            }
        }

        return bestRange
    }

    private static func duration(of points: [TrackPoint], range: Range<Int>) -> TimeInterval {
        guard range.count >= 2 else { return 0 }
        return max(0, points[range.upperBound - 1].timestamp.timeIntervalSince(points[range.lowerBound].timestamp))
    }

    private static func shortestAngleDelta(from a: Double, to b: Double) -> Double {
        var diff = (b - a).truncatingRemainder(dividingBy: 360.0)
        if diff > 180.0 { diff -= 360.0 }
        if diff < -180.0 { diff += 360.0 }
        return diff
    }
}
