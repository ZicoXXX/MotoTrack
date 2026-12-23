import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var trackStore: TrackStore

    var body: some View {
        NavigationStack {
            Group {
                if trackStore.sessions.isEmpty {
                    ContentUnavailableView(
                        "暂无骑行记录",
                        systemImage: "bicycle",
                        description: Text("切到「仪表」页点击开始记录，完成后这里会自动保存路线并支持导出 Blender 增强版 GPX。")
                    )
                } else {
                    List {
                        ForEach(trackStore.sessions) { session in
                            NavigationLink(destination: TrackDetailView(session: session)) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(session.name)
                                        .font(.headline)
                                    HStack(spacing: 12) {
                                        Label(String(format: "%.2f km", session.totalDistanceMeters / 1000.0), systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                                        Label(String(format: "+%.0f m", session.totalElevationGain), systemImage: "arrow.up.right")
                                        Label("\(session.points.count) 点", systemImage: "waveform.path")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .onDelete(perform: trackStore.delete)
                    }
                }
            }
            .navigationTitle("路线记录")
        }
    }
}
