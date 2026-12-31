import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            DashboardView()
                .tabItem {
                    Label("仪表", systemImage: "gauge.with.dots.needle.bottom.50percent")
                }
                .tag(0)

            HistoryView()
                .tabItem {
                    Label("路线", systemImage: "map.fill")
                }
                .tag(1)

            CalibrationView()
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
                }
                .tag(2)
        }
        .tint(.orange)
    }
}
