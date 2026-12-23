import Foundation
import CoreLocation

/// Unit quaternion stored in Codable form for gimbal-lock-free pose recording and calibration.
struct QuaternionData: Codable, Equatable {
    var x: Double
    var y: Double
    var z: Double
    var w: Double

    static let identity = QuaternionData(x: 0, y: 0, z: 0, w: 1)

    var normalized: QuaternionData {
        let len = sqrt(x * x + y * y + z * z + w * w)
        guard len > 1e-9 else { return .identity }
        return QuaternionData(x: x / len, y: y / len, z: z / len, w: w / len)
    }

    var inverse: QuaternionData {
        let n = normalized
        return QuaternionData(x: -n.x, y: -n.y, z: -n.z, w: n.w)
    }

    /// Hamilton product: self * other
    func multiplied(by other: QuaternionData) -> QuaternionData {
        QuaternionData(
            x: w * other.x + x * other.w + y * other.z - z * other.y,
            y: w * other.y - x * other.z + y * other.w + z * other.x,
            z: w * other.z + x * other.y - y * other.x + z * other.w,
            w: w * other.w - x * other.x - y * other.y - z * other.z
        ).normalized
    }

    /// Angular distance between two unit quaternions in degrees [0, 180].
    func angleDegrees(to other: QuaternionData) -> Double {
        let q1 = normalized
        let q2 = other.normalized
        let dot = min(1.0, abs(q1.x * q2.x + q1.y * q2.y + q1.z * q2.z + q1.w * q2.w))
        return 2.0 * acos(dot) * (180.0 / .pi)
    }

    /// Sign-aligned arithmetic average of unit quaternions (fast & accurate for clustered poses).
    static func average(_ quaternions: [QuaternionData]) -> QuaternionData {
        guard let first = quaternions.first?.normalized else { return .identity }
        var sx = 0.0, sy = 0.0, sz = 0.0, sw = 0.0
        for raw in quaternions {
            let q = raw.normalized
            let dot = first.x * q.x + first.y * q.y + first.z * q.z + first.w * q.w
            let sign = dot < 0 ? -1.0 : 1.0
            sx += sign * q.x
            sy += sign * q.y
            sz += sign * q.z
            sw += sign * q.w
        }
        return QuaternionData(x: sx, y: sy, z: sz, w: sw).normalized
    }

    /// Spherical linear interpolation (SLERP) between two unit quaternions.
    static func slerp(from a: QuaternionData, to b: QuaternionData, t: Double) -> QuaternionData {
        var q1 = a.normalized
        var q2 = b.normalized
        var dot = q1.x * q2.x + q1.y * q2.y + q1.z * q2.z + q1.w * q2.w

        if dot < 0 {
            dot = -dot
            q2 = QuaternionData(x: -q2.x, y: -q2.y, z: -q2.z, w: -q2.w)
        }

        if dot > 0.9995 {
            return QuaternionData(
                x: q1.x + t * (q2.x - q1.x),
                y: q1.y + t * (q2.y - q1.y),
                z: q1.z + t * (q2.z - q1.z),
                w: q1.w + t * (q2.w - q1.w)
            ).normalized
        }

        let theta0 = acos(min(max(dot, -1.0), 1.0))
        let theta = theta0 * t
        let sinTheta = sin(theta)
        let sinTheta0 = sin(theta0)

        let s0 = cos(theta) - dot * sinTheta / sinTheta0
        let s1 = sinTheta / sinTheta0

        return QuaternionData(
            x: s0 * q1.x + s1 * q2.x,
            y: s0 * q1.y + s1 * q2.y,
            z: s0 * q1.z + s1 * q2.z,
            w: s0 * q1.w + s1 * q2.w
        ).normalized
    }

    /// Converts unit quaternion to Euler angles (degrees): roll (X), pitch (Y), yaw (Z).
    func toEulerDegrees() -> (roll: Double, pitch: Double, yaw: Double) {
        let q = normalized

        // Roll (x-axis rotation)
        let sinrCosp = 2.0 * (q.w * q.x + q.y * q.z)
        let cosrCosp = 1.0 - 2.0 * (q.x * q.x + q.y * q.y)
        let roll = atan2(sinrCosp, cosrCosp)

        // Pitch (y-axis rotation)
        let sinp = 2.0 * (q.w * q.y - q.z * q.x)
        let pitch: Double
        if abs(sinp) >= 1.0 {
            pitch = copysign(.pi / 2.0, sinp)
        } else {
            pitch = asin(sinp)
        }

        // Yaw (z-axis rotation)
        let sinyCosp = 2.0 * (q.w * q.z + q.x * q.y)
        let cosyCosp = 1.0 - 2.0 * (q.y * q.y + q.z * q.z)
        let yaw = atan2(sinyCosp, cosyCosp)

        let radToDeg = 180.0 / .pi
        return (roll * radToDeg, pitch * radToDeg, yaw * radToDeg)
    }
}

enum MountOrientation: String, Codable, CaseIterable, Identifiable {
    case portrait = "portrait"
    case landscapeLeft = "landscapeLeft"
    case landscapeRight = "landscapeRight"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .portrait: return "竖放"
        case .landscapeLeft: return "横放（左侧）"
        case .landscapeRight: return "横放（右侧）"
        }
    }

    /// Maps device-frame relative Euler angles to motorcycle lean (roll) & pitch (degrees).
    func mapAngles(roll: Double, pitch: Double, yaw: Double, invertRoll: Bool) -> (lean: Double, pitch: Double, yaw: Double) {
        var lean: Double
        var bikePitch: Double
        switch self {
        case .portrait:
            lean = roll
            bikePitch = pitch
        case .landscapeLeft:
            lean = pitch
            bikePitch = -roll
        case .landscapeRight:
            lean = -pitch
            bikePitch = roll
        }
        if invertRoll {
            lean = -lean
        }
        return (lean, bikePitch, yaw)
    }
}

enum SamplingRate: Int, Codable, CaseIterable, Identifiable {
    case hz1 = 1
    case hz2 = 2
    case hz5 = 5

    var id: Int { rawValue }

    var interval: TimeInterval {
        1.0 / Double(rawValue)
    }

    var displayName: String {
        switch self {
        case .hz1: return "1 Hz（省电巡航）"
        case .hz2: return "2 Hz（均衡推荐）"
        case .hz5: return "5 Hz（跑山精细）"
        }
    }
}

struct CalibrationConfig: Codable, Equatable {
    /// Manual reference orientation used for live dashboard gauge display.
    var mountReference: QuaternionData = .identity
    var isCalibrated: Bool = false
    var lastCalibratedAt: Date?
    /// Exponential SLERP smoothing factor (0.08 = very smooth, 0.45 = snappy).
    var smoothingFactor: Double = 0.22
    /// Mounting orientation on motorcycle handlebar.
    var mountOrientation: MountOrientation = .portrait
    /// Invert left/right lean direction if mounted facing opposite way.
    var invertRoll: Bool = false
    /// Recording frequency written to local track / GPX.
    var samplingRate: SamplingRate = .hz2
    /// Auto-calibrate using the longest stable segment when exporting GPX.
    var autoCalibrateOnExport: Bool = true
}

struct AttitudeSnapshot: Codable, Equatable {
    /// Calibrated angles relative to upright motorcycle reference (degrees).
    var roll: Double      // Lean angle: negative = left, positive = right
    var pitch: Double     // Wheelie / nose-dive / slope angle
    var yaw: Double       // Relative heading delta from calibration
    /// Raw device angles before mount calibration (degrees).
    var rawRoll: Double
    var rawPitch: Double
    var rawYaw: Double
    /// Filtered raw unit quaternion (lossless preservation for export-time calibration & Blender).
    var rawQuaternion: QuaternionData
    /// Filtered linear acceleration in G (user acceleration without gravity).
    var gLat: Double
    var gLon: Double
    /// Filtered rotation rate magnitude in deg/s (used to detect stable segments).
    var gyroRateDegPerSec: Double
}

struct TrackPoint: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var gpsAltitude: Double
    var baroRelativeElevation: Double?
    var fusedElevation: Double
    var speed: Double          // m/s
    var course: Double         // degrees (direction of travel, -1 if invalid)
    var heading: Double?       // degrees (magnetic/true compass heading)
    var horizontalAccuracy: Double
    var verticalAccuracy: Double
    var attitude: AttitudeSnapshot

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var speedKmh: Double {
        max(0, speed) * 3.6
    }
}

struct TrackWaypoint: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var elevation: Double
    var label: String
}

struct AutoCalibrationReport: Codable, Equatable {
    var method: String               // e.g. "longest_stable_segment" / "manual_reference" / "identity"
    var referenceQuaternion: QuaternionData
    var segmentStart: Date?
    var segmentEnd: Date?
    var segmentDuration: TimeInterval
    var sampleCount: Int
    var summary: String
}

struct TrackSession: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var startTime: Date
    var endTime: Date?
    var mountOrientation: MountOrientation = .portrait
    var invertRoll: Bool = false
    var points: [TrackPoint] = []
    var waypoints: [TrackWaypoint] = []

    var duration: TimeInterval {
        let end = endTime ?? points.last?.timestamp ?? startTime
        return max(0, end.timeIntervalSince(startTime))
    }

    var totalDistanceMeters: Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for i in 1..<points.count {
            let prev = CLLocation(latitude: points[i - 1].latitude, longitude: points[i - 1].longitude)
            let curr = CLLocation(latitude: points[i].latitude, longitude: points[i].longitude)
            let delta = curr.distance(from: prev)
            if delta < 500 {
                total += delta
            }
        }
        return total
    }

    var maxSpeedKmh: Double {
        points.map(\.speedKmh).max() ?? 0
    }

    var averageSpeedKmh: Double {
        let secs = duration
        guard secs > 0 else { return 0 }
        return (totalDistanceMeters / secs) * 3.6
    }

    var minElevation: Double {
        points.map(\.fusedElevation).min() ?? 0
    }

    var maxElevation: Double {
        points.map(\.fusedElevation).max() ?? 0
    }

    var totalElevationGain: Double {
        guard points.count > 1 else { return 0 }
        var gain = 0.0
        for i in 1..<points.count {
            let diff = points[i].fusedElevation - points[i - 1].fusedElevation
            if diff > 0.5 && diff < 50 {
                gain += diff
            }
        }
        return gain
    }

    var maxLeftLean: Double {
        abs(points.map(\.attitude.roll).min() ?? 0)
    }

    var maxRightLean: Double {
        max(0, points.map(\.attitude.roll).max() ?? 0)
    }
}
