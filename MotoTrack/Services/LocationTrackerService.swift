import Foundation
import CoreLocation
import Combine
import UserNotifications

/// Manages CoreLocation GPS/heading tracking, complementary barometer+GPS elevation fusion,
/// and active recording session lifecycle.
final class LocationTrackerService: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum RecordingState {
        case idle
        case recording
        case paused
    }

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var recordingState: RecordingState = .idle
    @Published var latestLocation: CLLocation?
    @Published var currentSpeedKmh: Double = 0
    @Published var currentCourse: Double = -1
    @Published var currentHeading: Double?
    @Published var currentGpsAltitude: Double = 0
    @Published var currentFusedElevation: Double = 0
    @Published var horizontalAccuracy: Double = -1
    @Published var verticalAccuracy: Double = -1

    var activeSession: TrackSession?
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var liveDistanceMeters: Double = 0
    @Published var liveElevationGain: Double = 0
    @Published var livePointCount: Int = 0

    private let locationManager = CLLocationManager()
    private weak var motionService: MotionAndCalibrationService?
    private weak var trackStore: TrackStore?
    private weak var weatherService: WeatherService?

    private var lastSampleTime: Date?
    private var lastDraftSaveTime: Date?
    private var lastBaroRelAlt: Double?
    private var fusedBaseElevation: Double?
    private var elevationGainAnchor: Double?
    private var pauseStartedAt: Date?
    private var accumulatedPausedSeconds: TimeInterval = 0
    private var timer: Timer?
    private var recentValidSpeedsMs: [Double] = []
    private var lastValidSpeedTime: Date?
    private var stationarySince: Date?
    private var didSendStationaryReminder = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.headingFilter = 2.0
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true
        authorizationStatus = locationManager.authorizationStatus
    }

    func bind(motionService: MotionAndCalibrationService, trackStore: TrackStore, weatherService: WeatherService? = nil) {
        self.motionService = motionService
        self.trackStore = trackStore
        self.weatherService = weatherService
    }

    func requestAuthorizationAndStartMonitoring() {
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else {
            startLocationUpdates()
        }
    }

    func requestAlwaysAuthorizationIfNeeded() {
        if locationManager.authorizationStatus == .authorizedWhenInUse {
            locationManager.requestAlwaysAuthorization()
        }
    }

    func startLocationUpdates() {
        locationManager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            locationManager.startUpdatingHeading()
        }
    }

    func startRecording() {
        guard recordingState == .idle else { return }
        requestAlwaysAuthorizationIfNeeded()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let name = "骑行记录 \(formatter.string(from: Date()))"

        let orientation = motionService?.config.effectiveMountOrientation ?? .portrait
        let invert = motionService?.config.invertRoll ?? false

        activeSession = TrackSession(
            name: name,
            startTime: Date(),
            mountOrientation: orientation,
            invertRoll: invert,
            weather: weatherService?.currentWeather
        )
        motionService?.resetPeaks()
        motionService?.resetBarometerBaseline()

        fusedBaseElevation = latestLocation?.altitude
        elevationGainAnchor = latestLocation?.altitude
        lastBaroRelAlt = nil
        lastSampleTime = nil
        lastDraftSaveTime = Date()
        pauseStartedAt = nil
        accumulatedPausedSeconds = 0
        elapsedSeconds = 0
        liveDistanceMeters = 0
        liveElevationGain = 0
        livePointCount = 0
        recentValidSpeedsMs.removeAll()
        lastValidSpeedTime = nil
        stationarySince = nil
        didSendStationaryReminder = false
        recordingState = .recording

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        locationManager.allowsBackgroundLocationUpdates = true
        startLocationUpdates()
        startElapsedTimer()
    }

    func pauseRecording() {
        guard recordingState == .recording else { return }
        recordingState = .paused
        pauseStartedAt = Date()
        stationarySince = nil
        didSendStationaryReminder = false
        if let active = activeSession, !active.points.isEmpty {
            trackStore?.saveDraft(session: active)
        }
        timer?.invalidate()
        timer = nil
    }

    func resumeRecording() {
        guard recordingState == .paused else { return }
        if let pausedAt = pauseStartedAt {
            accumulatedPausedSeconds += max(0, Date().timeIntervalSince(pausedAt))
            pauseStartedAt = nil
        }
        recordingState = .recording
        startElapsedTimer()
    }

    func stopRecording() {
        guard var session = activeSession else { return }
        session.endTime = Date()
        recordingState = .idle
        stationarySince = nil
        didSendStationaryReminder = false
        timer?.invalidate()
        timer = nil
        locationManager.allowsBackgroundLocationUpdates = false

        if !session.points.isEmpty {
            trackStore?.save(session: session)
        }
        trackStore?.clearDraft()
        activeSession = nil
    }

    func addWaypoint(label: String? = nil) {
        guard var session = activeSession, let loc = latestLocation else { return }
        let idx = session.waypoints.count + 1
        let wp = TrackWaypoint(
            timestamp: Date(),
            latitude: loc.coordinate.latitude,
            longitude: loc.coordinate.longitude,
            elevation: currentFusedElevation,
            label: (label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? label! : "标记点 \(idx)"
        )
        session.waypoints.append(wp)
        activeSession = session
    }

    private func startElapsedTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, let start = self.activeSession?.startTime else { return }
            self.elapsedSeconds = max(0, Date().timeIntervalSince(start) - self.accumulatedPausedSeconds)
        }
    }

    /// Complementary filter fusing short-term smooth barometric delta
    /// with slow GPS altitude convergence to eliminate weather drift.
    private func updateFusedElevation(gpsAltitude: Double, verticalAccuracy: Double) -> Double {
        guard let baroRel = motionService?.baroRelativeElevation else {
            fusedBaseElevation = gpsAltitude
            return gpsAltitude
        }

        if fusedBaseElevation == nil || lastBaroRelAlt == nil {
            fusedBaseElevation = gpsAltitude
            lastBaroRelAlt = baroRel
            return gpsAltitude
        }

        let baroDelta = baroRel - (lastBaroRelAlt ?? baroRel)
        lastBaroRelAlt = baroRel

        var estimate = (fusedBaseElevation ?? gpsAltitude) + baroDelta

        // Pull estimate gently toward GPS altitude when vertical accuracy is good
        if verticalAccuracy > 0 && verticalAccuracy <= 20.0 {
            let weight = verticalAccuracy <= 8.0 ? 0.04 : 0.015
            estimate = estimate * (1.0 - weight) + gpsAltitude * weight
        }

        fusedBaseElevation = estimate
        return estimate
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        switch authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            startLocationUpdates()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        if newHeading.headingAccuracy >= 0 {
            currentHeading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        }
    }

    /// Navigation-style smart speed filter: when GPS signal drops (tunnel/overpass)
    /// or exhibits an unphysical single-step jump, smoothly falls back to the recent valid cruise mean.
    private func resolveSmartSpeedMs(for loc: CLLocation) -> Double {
        let now = loc.timestamp
        let raw = loc.speed
        let hasGoodFix = loc.horizontalAccuracy > 0 && loc.horizontalAccuracy <= 28.0 && raw >= 0
        let recentMean = recentValidSpeedsMs.isEmpty
            ? 0.0
            : (recentValidSpeedsMs.reduce(0, +) / Double(recentValidSpeedsMs.count))

        var isSpike = false
        if raw > 80.0 {
            isSpike = true
        } else if let prevTime = lastValidSpeedTime, now.timeIntervalSince(prevTime) <= 3.0, !recentValidSpeedsMs.isEmpty {
            if raw - recentMean > 18.0 {
                isSpike = true
            }
        }

        if hasGoodFix && !isSpike {
            recentValidSpeedsMs.append(raw)
            if recentValidSpeedsMs.count > 5 {
                recentValidSpeedsMs.removeFirst(recentValidSpeedsMs.count - 5)
            }
            lastValidSpeedTime = now
            return raw
        }

        if let prevTime = lastValidSpeedTime, now.timeIntervalSince(prevTime) <= 15.0, !recentValidSpeedsMs.isEmpty {
            return recentMean
        }
        return max(0, raw)
    }

    private func updateStationaryReminder(speedKmh: Double, at now: Date) {
        if speedKmh < 2.0 {
            if stationarySince == nil {
                stationarySince = now
            } else if let since = stationarySince, now.timeIntervalSince(since) >= 600, !didSendStationaryReminder {
                didSendStationaryReminder = true
                let content = UNMutableNotificationContent()
                content.title = "摩刻仍在后台记录中"
                content.body = "已连续静止超过 10 分钟，如果已到达目的地请记得结束并保存本次骑行。"
                content.sound = .default
                let request = UNNotificationRequest(identifier: "motomoment.stationary.reminder", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(request)
            }
        } else if speedKmh >= 5.0 {
            stationarySince = nil
            didSendStationaryReminder = false
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        latestLocation = loc
        let smartSpeedMs = resolveSmartSpeedMs(for: loc)
        currentSpeedKmh = smartSpeedMs * 3.6
        currentCourse = loc.course
        currentGpsAltitude = loc.altitude
        horizontalAccuracy = loc.horizontalAccuracy
        verticalAccuracy = loc.verticalAccuracy

        let fused = updateFusedElevation(gpsAltitude: loc.altitude, verticalAccuracy: loc.verticalAccuracy)
        currentFusedElevation = fused

        weatherService?.updateIfNeeded(location: loc) { [weak self] snapshot in
            guard let self, var active = self.activeSession else { return }
            if active.weather == nil || snapshot.isSevere || !(active.weather?.isSevere ?? false) {
                active.weather = snapshot
                self.activeSession = active
            }
        }

        guard recordingState == .recording, var session = activeSession else { return }
        updateStationaryReminder(speedKmh: currentSpeedKmh, at: loc.timestamp)

        let targetInterval = motionService?.config.samplingRate.interval ?? 0.5
        if let last = lastSampleTime, loc.timestamp.timeIntervalSince(last) < targetInterval * 0.85 {
            return
        }
        lastSampleTime = loc.timestamp

        let attitude = motionService?.currentSnapshot() ?? AttitudeSnapshot(
            roll: 0, pitch: 0, yaw: 0,
            rawRoll: 0, rawPitch: 0, rawYaw: 0,
            rawQuaternion: .identity,
            gLat: 0, gLon: 0, gyroRateDegPerSec: 0
        )

        let point = TrackPoint(
            timestamp: loc.timestamp,
            latitude: loc.coordinate.latitude,
            longitude: loc.coordinate.longitude,
            gpsAltitude: loc.altitude,
            baroRelativeElevation: motionService?.baroRelativeElevation,
            fusedElevation: fused,
            speed: smartSpeedMs,
            course: loc.course,
            heading: currentHeading,
            horizontalAccuracy: loc.horizontalAccuracy,
            verticalAccuracy: loc.verticalAccuracy,
            attitude: attitude
        )

        if let prev = session.points.last {
            let prevLoc = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
            let d = loc.distance(from: prevLoc)
            // Ignore stationary GPS scatter (red lights) and severe accuracy spikes.
            let accurate = loc.horizontalAccuracy > 0 && loc.horizontalAccuracy <= 35.0
            let moving = loc.speed >= 0.8 || d >= 8.0
            if d < 500 && accurate && moving {
                liveDistanceMeters += d
            }
        }
        if let anchor = elevationGainAnchor {
            let delta = fused - anchor
            if delta >= 1.0 && delta < 50 {
                liveElevationGain += delta
                elevationGainAnchor = fused
            } else if delta <= -1.0 {
                elevationGainAnchor = fused
            }
        } else {
            elevationGainAnchor = fused
        }

        session.points.append(point)
        activeSession = session
        livePointCount = session.points.count

        // Autosave draft every 30s so low-battery / unexpected termination never loses a ride.
        if let lastDraft = lastDraftSaveTime {
            if Date().timeIntervalSince(lastDraft) >= 30.0 {
                lastDraftSaveTime = Date()
                trackStore?.saveDraft(session: session)
            }
        } else {
            lastDraftSaveTime = Date()
            trackStore?.saveDraft(session: session)
        }
    }
}
