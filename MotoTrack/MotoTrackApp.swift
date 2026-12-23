import SwiftUI

@main
struct MotoTrackApp: App {
    @StateObject private var motionService = MotionAndCalibrationService()
    @StateObject private var trackStore = TrackStore()
    @StateObject private var locationService = LocationTrackerService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(motionService)
                .environmentObject(locationService)
                .environmentObject(trackStore)
                .preferredColorScheme(.dark)
                .onAppear {
                    locationService.bind(motionService: motionService, trackStore: trackStore)
                    motionService.startUpdates()
                    locationService.requestAuthorizationAndStartMonitoring()
                }
        }
    }
}
