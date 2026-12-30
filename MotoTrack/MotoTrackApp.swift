import SwiftUI

@main
struct MotoTrackApp: App {
    @StateObject private var motionService = MotionAndCalibrationService()
    @StateObject private var trackStore = TrackStore()
    @StateObject private var locationService = LocationTrackerService()
    @StateObject private var weatherService = WeatherService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(motionService)
                .environmentObject(locationService)
                .environmentObject(trackStore)
                .environmentObject(weatherService)
                .preferredColorScheme(.dark)
                .onAppear {
                    trackStore.recoverDraftIfNeeded()
                    trackStore.cleanTemporaryExports()
                    locationService.bind(motionService: motionService, trackStore: trackStore, weatherService: weatherService)
                    motionService.startUpdates()
                    locationService.requestAuthorizationAndStartMonitoring()
                }
        }
    }
}
