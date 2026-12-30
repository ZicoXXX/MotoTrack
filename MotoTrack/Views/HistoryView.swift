import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var trackStore: TrackStore

    @State private var renamingSession: TrackSession?
    @State private var newNameText: String = ""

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
                                HStack(spacing: 12) {
                                    // Mini route thumbnail
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(Color.white.opacity(0.06))
                                        RouteSilhouetteView(points: session.points)
                                            .padding(5)
                                    }
                                    .frame(width: 50, height: 50)

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(session.name)
                                            .font(.headline)
                                            .lineLimit(1)

                                        HStack(spacing: 10) {
                                            Label(String(format: "%.2f km", session.totalDistanceMeters / 1000.0), systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                                            Label(String(format: "+%.0f m", session.totalElevationGain), systemImage: "arrow.up.right")
                                            Label("\(session.points.count) 点", systemImage: "waveform.path")
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                        // Compact MBTI & weather badges
                                        let persona = RiderPersonaSummary.analyze(session: session, points: session.points)
                                        HStack(spacing: 6) {
                                            Text(persona.mbtiCode)
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.orange.opacity(0.20), in: Capsule())
                                                .foregroundStyle(.orange)

                                            if let w = session.weather {
                                                Text(w.isSevere ? "⚠️ \(w.badgeTitle)" : "\(w.regionName.isEmpty ? "" : "\(w.regionName) · ")\(w.badgeTitle)")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background((w.isSevere ? Color.orange : Color.cyan).opacity(0.18), in: Capsule())
                                                    .foregroundStyle(w.isSevere ? .orange : .cyan)
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    renamingSession = session
                                    newNameText = session.name
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                                .tint(.orange)
                            }
                            .contextMenu {
                                Button {
                                    renamingSession = session
                                    newNameText = session.name
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                            }
                        }
                        .onDelete(perform: trackStore.delete)
                    }
                }
            }
            .navigationTitle("路线记录")
            .alert("重命名路线", isPresented: Binding(
                get: { renamingSession != nil },
                set: { if !$0 { renamingSession = nil } }
            )) {
                TextField("例如：白云山晚风小兜", text: $newNameText)
                Button("取消", role: .cancel) {
                    renamingSession = nil
                }
                Button("保存") {
                    if var target = renamingSession {
                        let trimmed = newNameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            target.name = trimmed
                            trackStore.save(session: target)
                        }
                    }
                    renamingSession = nil
                }
            }
        }
    }
}
