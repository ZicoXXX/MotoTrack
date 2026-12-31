import Foundation
import CoreMotion
import Combine

/// Reads CoreMotion DeviceMotion at 20 Hz + CMAltimeter relative altitude.
/// Applies SLERP low-pass filtering to suppress motorcycle engine vibration,
/// while preserving the filtered raw quaternion for export-time auto-calibration.
final class MotionAndCalibrationService: ObservableObject {
    @Published var config: CalibrationConfig {
        didSet {
            saveConfig()
            if oldValue.uiRefreshMode != config.uiRefreshMode {
                applyRefreshModeInterval()
            }
        }
    }

    @Published var leanAngle: Double = 0          // Live calibrated lean (deg, -left / +right)
    @Published var pitchAngle: Double = 0         // Live calibrated pitch (deg)
    @Published var yawAngle: Double = 0           // Live calibrated yaw delta (deg)
    @Published var rawRoll: Double = 0
    @Published var rawPitch: Double = 0
    @Published var rawYaw: Double = 0
    @Published var peakLeftLean: Double = 0
    @Published var peakRightLean: Double = 0
    @Published var baroRelativeElevation: Double?
    @Published var pressureKPa: Double?
    @Published var gLat: Double = 0
    @Published var gLon: Double = 0
    @Published var gVert: Double = 0
    struct GTrailPoint: Equatable {
        let gLat: Double
        let gLon: Double
    }

    @Published var peakGLat: Double = 0
    @Published var peakGLonAccel: Double = 0
    @Published var peakGLonBrake: Double = 0
    @Published var gTrail: [GTrailPoint] = []
    @Published var gyroRateDegPerSec: Double = 0

    @Published var isManualCalibrating: Bool = false
    @Published var calibrationProgress: Double = 0
    @Published var isMotionAvailable: Bool = false
    @Published var isAltimeterAvailable: Bool = false

    private let motionManager = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let motionQueue = OperationQueue()
    private let configKey = "mototrack.calibration.config.v1"

    private var smoothedRawQuat: QuaternionData?
    private var mainThreadRawQuat: QuaternionData = .identity
    private var lastUIPublishTime: Date = .distantPast
    private var lastTrailSampleTime: Date = .distantPast
    private var calibrationSamples: [QuaternionData] = []
    private var calibrationStartTime: Date?
    private var calibrationFallbackOrientation: MountOrientation = .portrait
    private let calibrationDuration: TimeInterval = 2.0

    init() {
        if let data = UserDefaults.standard.data(forKey: "mototrack.calibration.config.v1"),
           let decoded = try? JSONDecoder().decode(CalibrationConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = CalibrationConfig()
        }
        motionQueue.name = "com.mototrack.motion"
        motionQueue.maxConcurrentOperationCount = 1
    }

    func startUpdates() {
        isMotionAvailable = motionManager.isDeviceMotionAvailable
        isAltimeterAvailable = CMAltimeter.isRelativeAltitudeAvailable()

        if isMotionAvailable && !motionManager.isDeviceMotionActive {
            motionManager.deviceMotionUpdateInterval = config.uiRefreshMode.motionSampleInterval
            motionManager.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: motionQueue) { [weak self] motion, _ in
                guard let self, let motion else { return }
                self.handleDeviceMotion(motion)
            }
        }

        if isAltimeterAvailable {
            altimeter.startRelativeAltitudeUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, let data else { return }
                let relAlt = data.relativeAltitude.doubleValue
                let pressure = data.pressure.doubleValue
                DispatchQueue.main.async {
                    self.baroRelativeElevation = relAlt
                    self.pressureKPa = pressure
                }
            }
        }
    }

    func stopUpdates() {
        motionManager.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
    }

    func resetBarometerBaseline() {
        if isAltimeterAvailable {
            altimeter.stopRelativeAltitudeUpdates()
            DispatchQueue.main.async {
                self.baroRelativeElevation = 0
            }
            altimeter.startRelativeAltitudeUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, let data else { return }
                let relAlt = data.relativeAltitude.doubleValue
                let pressure = data.pressure.doubleValue
                DispatchQueue.main.async {
                    self.baroRelativeElevation = relAlt
                    self.pressureKPa = pressure
                }
            }
        }
    }

    func resetPeaks() {
        peakLeftLean = 0
        peakRightLean = 0
        peakGLat = 0
        peakGLonAccel = 0
        peakGLonBrake = 0
        gTrail.removeAll()
    }

    func applyRefreshModeInterval() {
        let interval = config.uiRefreshMode.motionSampleInterval
        motionQueue.addOperation { [weak self] in
            guard let self else { return }
            self.motionManager.deviceMotionUpdateInterval = interval
        }
    }

    /// Starts a 2-second upright averaging calibration for the live dashboard gauge.
    /// When mountOrientation == .auto, automatically infers physical mounting orientation from gravity.
    func startManualCalibration(fallbackOrientation: MountOrientation = .portrait) {
        motionQueue.addOperation { [weak self] in
            guard let self else { return }
            self.calibrationSamples.removeAll()
            self.calibrationStartTime = Date()
            self.calibrationFallbackOrientation = fallbackOrientation
        }
        DispatchQueue.main.async {
            self.isManualCalibrating = true
            self.calibrationProgress = 0
        }
    }

    func resetCalibration() {
        config.mountReference = .identity
        config.isCalibrated = false
        config.lastCalibratedAt = nil
        resetPeaks()
    }

    func currentSnapshot() -> AttitudeSnapshot {
        AttitudeSnapshot(
            roll: leanAngle,
            pitch: pitchAngle,
            yaw: yawAngle,
            rawRoll: rawRoll,
            rawPitch: rawPitch,
            rawYaw: rawYaw,
            rawQuaternion: mainThreadRawQuat,
            gLat: gLat,
            gLon: gLon,
            gyroRateDegPerSec: gyroRateDegPerSec
        )
    }

    private func handleDeviceMotion(_ motion: CMDeviceMotion) {
        let cq = motion.attitude.quaternion
        let rawQ = QuaternionData(x: cq.x, y: cq.y, z: cq.z, w: cq.w).normalized

        // SLERP low-pass filter to reduce motorcycle engine vibration
        let alpha = min(max(config.smoothingFactor, 0.05), 0.6)
        let filteredQ: QuaternionData
        if let prev = smoothedRawQuat {
            filteredQ = QuaternionData.slerp(from: prev, to: rawQ, t: alpha)
        } else {
            filteredQ = rawQ
        }
        smoothedRawQuat = filteredQ

        // Linear user acceleration (G) & gyro rate (deg/s)
        let ua = motion.userAcceleration
        let rr = motion.rotationRate
        let radToDeg = 180.0 / .pi
        let gyroMag = sqrt(rr.x * rr.x + rr.y * rr.y + rr.z * rr.z) * radToDeg

        // Handle 2-second manual calibration averaging
        if let start = calibrationStartTime {
            calibrationSamples.append(filteredQ)
            let elapsed = Date().timeIntervalSince(start)
            let progress = min(1.0, elapsed / calibrationDuration)
            if elapsed >= calibrationDuration {
                let avgRef = QuaternionData.average(calibrationSamples)
                let fallback = calibrationFallbackOrientation
                calibrationSamples.removeAll()
                calibrationStartTime = nil
                DispatchQueue.main.async {
                    self.config.mountReference = avgRef
                    if self.config.mountOrientation == .auto {
                        self.config.detectedMountOrientation = MountOrientation.detectFromGravity(
                            reference: avgRef,
                            fallback: fallback
                        )
                    }
                    self.config.isCalibrated = true
                    self.config.lastCalibratedAt = Date()
                    self.isManualCalibrating = false
                    self.calibrationProgress = 1.0
                    self.resetPeaks()
                }
            } else {
                DispatchQueue.main.async {
                    self.calibrationProgress = progress
                }
            }
        }

        let activeOrientation = config.effectiveMountOrientation
        let rawEuler = filteredQ.toEulerDegrees()
        let mapped = activeOrientation.mapAngles(
            reference: config.mountReference,
            current: filteredQ,
            invertRoll: config.invertRoll
        )
        let bikeG = activeOrientation.projectAcceleration(
            reference: config.mountReference,
            userAccel: (x: ua.x, y: ua.y, z: ua.z),
            invertRoll: config.invertRoll
        )

        // Publish UI at 30 Hz (high) or 10 Hz (eco) based on user setting.
        let now = Date()
        let uiInterval = config.uiRefreshMode.uiPublishInterval
        guard now.timeIntervalSince(lastUIPublishTime) >= uiInterval || calibrationStartTime != nil else { return }
        lastUIPublishTime = now
        let shouldAppendTrail = now.timeIntervalSince(lastTrailSampleTime) >= 0.095
        if shouldAppendTrail {
            lastTrailSampleTime = now
        }

        DispatchQueue.main.async {
            self.mainThreadRawQuat = filteredQ
            self.rawRoll = rawEuler.roll
            self.rawPitch = rawEuler.pitch
            self.rawYaw = rawEuler.yaw

            self.leanAngle = mapped.lean
            self.pitchAngle = mapped.pitch
            self.yawAngle = mapped.yaw

            self.gLat = self.gLat * (1 - alpha) + bikeG.gLat * alpha
            self.gLon = self.gLon * (1 - alpha) + bikeG.gLon * alpha
            self.gVert = self.gVert * (1 - alpha) + bikeG.gVert * alpha
            self.gyroRateDegPerSec = self.gyroRateDegPerSec * (1 - alpha) + gyroMag * alpha

            if shouldAppendTrail {
                self.gTrail.append(GTrailPoint(gLat: self.gLat, gLon: self.gLon))
                if self.gTrail.count > 24 {
                    self.gTrail.removeFirst(self.gTrail.count - 24)
                }
            }

            if abs(self.gLat) > self.peakGLat {
                self.peakGLat = abs(self.gLat)
            }
            if self.gLon > self.peakGLonAccel {
                self.peakGLonAccel = self.gLon
            }
            if self.gLon < -self.peakGLonBrake {
                self.peakGLonBrake = abs(self.gLon)
            }

            if mapped.lean < -self.peakLeftLean {
                self.peakLeftLean = abs(mapped.lean)
            }
            if mapped.lean > self.peakRightLean {
                self.peakRightLean = mapped.lean
            }
        }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configKey)
        }
    }
}
