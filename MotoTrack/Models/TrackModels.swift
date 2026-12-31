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

    /// Rotates a 3D vector by this unit quaternion: q * (0, v) * q^-1.
    func rotate(_ v: (x: Double, y: Double, z: Double)) -> (x: Double, y: Double, z: Double) {
        let q = normalized
        // t = 2 * cross(q.xyz, v)
        let tx = 2.0 * (q.y * v.z - q.z * v.y)
        let ty = 2.0 * (q.z * v.x - q.x * v.z)
        let tz = 2.0 * (q.x * v.y - q.y * v.x)
        // v' = v + q.w * t + cross(q.xyz, t)
        return (
            x: v.x + q.w * tx + (q.y * tz - q.z * ty),
            y: v.y + q.w * ty + (q.z * tx - q.x * tz),
            z: v.z + q.w * tz + (q.x * ty - q.y * tx)
        )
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
    case auto = "auto"
    case portrait = "portrait"
    case landscapeLeft = "landscapeLeft"
    case landscapeRight = "landscapeRight"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动判断（校准时识别）"
        case .portrait: return "竖放"
        case .landscapeLeft: return "横放（左侧）"
        case .landscapeRight: return "横放（右侧）"
        }
    }

    var shortName: String {
        switch self {
        case .auto: return "自动"
        case .portrait: return "竖放"
        case .landscapeLeft: return "横放(左)"
        case .landscapeRight: return "横放(右)"
        }
    }

    typealias Vec3 = (x: Double, y: Double, z: Double)

    /// Automatically infers physical handlebar mounting orientation from upright gravity vector.
    static func detectFromGravity(reference: QuaternionData, fallback: MountOrientation = .portrait) -> MountOrientation {
        let ref = reference.normalized
        let up = ref.inverse.rotate((0, 0, 1))
        let ax = abs(up.x)
        let ay = abs(up.y)
        // If phone is tilted upright enough (not lying nearly flat), gravity cleanly identifies orientation.
        if ax > ay && ax > 0.32 {
            return up.x > 0 ? .landscapeLeft : .landscapeRight
        } else if ay >= ax && ay > 0.32 {
            return .portrait
        }
        return fallback == .auto ? .portrait : fallback
    }

    /// Computes the orthonormal motorcycle frame (right, forward, up) expressed
    /// in device coordinates for the given upright calibration quaternion.
    func bikeBasis(reference: QuaternionData) -> (right: Vec3, forward: Vec3, up: Vec3) {
        if self == .auto {
            return MountOrientation.detectFromGravity(reference: reference).bikeBasis(reference: reference)
        }
        let ref = reference.normalized
        let worldUp: Vec3 = (0, 0, 1)

        // Device-frame screen-right and screen-top hints per mounting mode.
        let rightHint: Vec3
        let topHint: Vec3
        switch self {
        case .auto, .portrait:
            rightHint = (1, 0, 0)
            topHint = (0, 1, 0)
        case .landscapeLeft:
            // Device rotated 90° CCW (top edge points left).
            rightHint = (0, -1, 0)
            topHint = (1, 0, 0)
        case .landscapeRight:
            // Device rotated 90° CW (top edge points right).
            rightHint = (0, 1, 0)
            topHint = (-1, 0, 0)
        }

        // Upright reference vertical vector expressed in the device frame.
        let upBike = normalize(ref.inverse.rotate(worldUp))

        // Project rightHint onto the horizontal plane perpendicular to upBike.
        let rDotU = dot(rightHint, upBike)
        var rProj: Vec3 = (
            x: rightHint.x - rDotU * upBike.x,
            y: rightHint.y - rDotU * upBike.y,
            z: rightHint.z - rDotU * upBike.z
        )
        if length(rProj) < 1e-4 {
            // Degenerate fallback if rightHint is nearly parallel to gravity.
            rProj = cross(topHint, upBike)
        }
        let rightBike = normalize(rProj)

        // Right-handed motorcycle forward axis (pointing away from rider).
        // Flat portrait: up=(0,0,1), right=(1,0,0) -> fwd=(0,1,0) (+Y top).
        // Vertical portrait: up=(0,1,0), right=(1,0,0) -> fwd=(0,0,-1) (-Z into screen).
        let forwardBike = normalize(cross(upBike, rightBike))
        return (rightBike, forwardBike, upBike)
    }

    /// Projects the world vertical vector into the calibrated motorcycle frame
    /// so lean (roll) and pitch remain accurate at ANY mount tilt angle (0° flat,
    /// 45° handlebar tilt, or 90° upright).
    func mapAngles(
        reference: QuaternionData,
        current: QuaternionData,
        invertRoll: Bool
    ) -> (lean: Double, pitch: Double, yaw: Double) {
        let ref = reference.normalized
        let curr = current.normalized
        let worldUp: Vec3 = (0, 0, 1)
        let basis = bikeBasis(reference: ref)

        // Current world vertical vector expressed in the device frame.
        let upCurr = normalize(curr.inverse.rotate(worldUp))

        let upComp = dot(upCurr, basis.up)
        let rightComp = dot(upCurr, basis.right)
        let fwdComp = dot(upCurr, basis.forward)

        let radToDeg = 180.0 / .pi
        // Leaning right drops right handlebar -> world-up shifts toward -rightBike.
        var lean = atan2(-rightComp, upComp) * radToDeg
        // Nose-up rotates +forward upward -> world-up shifts toward +forwardBike.
        let bikePitch = atan2(fwdComp, upComp) * radToDeg

        // Horizontal heading delta of bike forward axis relative to reference pose.
        let fwdWorldRef = ref.rotate(basis.forward)
        let fwdWorldCurr = curr.rotate(basis.forward)
        var yaw = (atan2(fwdWorldCurr.y, fwdWorldCurr.x) - atan2(fwdWorldRef.y, fwdWorldRef.x)) * radToDeg
        if yaw > 180.0 { yaw -= 360.0 }
        if yaw < -180.0 { yaw += 360.0 }

        if invertRoll {
            lean = -lean
        }
        return (lean, bikePitch, yaw)
    }

    /// Projects CoreMotion linear user acceleration (in G, device frame)
    /// into the calibrated motorcycle frame: lateral (right +), longitudinal (accel +), vertical (up +).
    func projectAcceleration(
        reference: QuaternionData,
        userAccel: Vec3,
        invertRoll: Bool
    ) -> (gLat: Double, gLon: Double, gVert: Double) {
        let basis = bikeBasis(reference: reference)
        var gLat = dot(userAccel, basis.right)
        let gLon = dot(userAccel, basis.forward)
        let gVert = dot(userAccel, basis.up)
        if invertRoll {
            gLat = -gLat
        }
        return (gLat, gLon, gVert)
    }

    private func dot(_ a: (x: Double, y: Double, z: Double), _ b: (x: Double, y: Double, z: Double)) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    private func cross(_ a: (x: Double, y: Double, z: Double), _ b: (x: Double, y: Double, z: Double)) -> (x: Double, y: Double, z: Double) {
        (
            x: a.y * b.z - a.z * b.y,
            y: a.z * b.x - a.x * b.z,
            z: a.x * b.y - a.y * b.x
        )
    }

    private func length(_ v: (x: Double, y: Double, z: Double)) -> Double {
        sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
    }

    private func normalize(_ v: (x: Double, y: Double, z: Double)) -> (x: Double, y: Double, z: Double) {
        let len = length(v)
        guard len > 1e-9 else { return (0, 0, 1) }
        return (v.x / len, v.y / len, v.z / len)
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

enum UIRefreshMode: String, Codable, CaseIterable, Identifiable {
    case high = "high"
    case eco = "eco"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .high: return "高刷流畅（30 Hz）"
        case .eco: return "省电低刷（10 Hz）"
        }
    }

    var motionSampleInterval: TimeInterval {
        switch self {
        case .high: return 1.0 / 30.0
        case .eco: return 1.0 / 20.0
        }
    }

    var uiPublishInterval: TimeInterval {
        switch self {
        case .high: return 1.0 / 30.0
        case .eco: return 0.095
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
    /// Mounting orientation on motorcycle handlebar (supports .auto detection on calibration).
    var mountOrientation: MountOrientation = .auto
    /// Resolved physical orientation detected during last calibration when mountOrientation == .auto.
    var detectedMountOrientation: MountOrientation = .portrait
    /// Invert left/right lean direction if mounted facing opposite way.
    var invertRoll: Bool = false
    /// Recording frequency written to local track / GPX.
    var samplingRate: SamplingRate = .hz2
    /// Auto-calibrate using the longest stable segment when exporting GPX.
    var autoCalibrateOnExport: Bool = true
    /// Dashboard UI refresh rate: high (30 Hz smooth) vs eco (10 Hz battery saver).
    var uiRefreshMode: UIRefreshMode = .high

    var effectiveMountOrientation: MountOrientation {
        if mountOrientation == .auto {
            return detectedMountOrientation == .auto ? .portrait : detectedMountOrientation
        }
        return mountOrientation
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mountReference = try c.decodeIfPresent(QuaternionData.self, forKey: .mountReference) ?? .identity
        isCalibrated = try c.decodeIfPresent(Bool.self, forKey: .isCalibrated) ?? false
        lastCalibratedAt = try c.decodeIfPresent(Date.self, forKey: .lastCalibratedAt)
        smoothingFactor = try c.decodeIfPresent(Double.self, forKey: .smoothingFactor) ?? 0.22
        mountOrientation = try c.decodeIfPresent(MountOrientation.self, forKey: .mountOrientation) ?? .auto
        detectedMountOrientation = try c.decodeIfPresent(MountOrientation.self, forKey: .detectedMountOrientation) ?? .portrait
        invertRoll = try c.decodeIfPresent(Bool.self, forKey: .invertRoll) ?? false
        samplingRate = try c.decodeIfPresent(SamplingRate.self, forKey: .samplingRate) ?? .hz2
        autoCalibrateOnExport = try c.decodeIfPresent(Bool.self, forKey: .autoCalibrateOnExport) ?? true
        uiRefreshMode = try c.decodeIfPresent(UIRefreshMode.self, forKey: .uiRefreshMode) ?? .high
    }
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

struct RideWeatherSnapshot: Codable, Equatable {
    var district: String?
    var city: String?
    var temperatureC: Double
    var windSpeedKmh: Double
    var precipitationMm: Double
    var weatherCode: Int
    var conditionText: String
    var badgeTitle: String
    var isSevere: Bool
    var updatedAt: Date

    var regionName: String {
        if let d = district, !d.isEmpty { return d }
        if let c = city, !c.isEmpty { return c }
        return ""
    }

    var shortDisplay: String {
        let temp = "\(Int(round(temperatureC)))°C"
        if regionName.isEmpty {
            return "\(temp) \(conditionText)"
        }
        return "\(regionName) · \(temp) \(conditionText)"
    }
}

struct TrackSession: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var startTime: Date
    var endTime: Date?
    var mountOrientation: MountOrientation = .portrait
    var invertRoll: Bool = false
    var weather: RideWeatherSnapshot? = nil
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
        var anchor = points[0].fusedElevation
        for i in 1..<points.count {
            let curr = points[i].fusedElevation
            let diff = curr - anchor
            if diff >= 1.0 && diff < 50 {
                gain += diff
                anchor = curr
            } else if diff <= -1.0 {
                anchor = curr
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

/// Converts raw GPS WGS-84 coordinates to GCJ-02 ("Mars coordinates") for display
/// on mainland China AutoNavi/AMap-backed Apple Maps tiles.
/// NOTE: Never use this when exporting GPX — keep GPX strictly in WGS-84.
enum CoordinateTransform {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323

    static func wgs84ToGCJ02(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if isOutOfChina(lat: coord.latitude, lon: coord.longitude) {
            return coord
        }
        var dLat = transformLat(x: coord.longitude - 105.0, y: coord.latitude - 35.0)
        var dLon = transformLon(x: coord.longitude - 105.0, y: coord.latitude - 35.0)
        let radLat = coord.latitude / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1.0 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((a * (1.0 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: coord.latitude + dLat, longitude: coord.longitude + dLon)
    }

    private static func isOutOfChina(lat: Double, lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}
