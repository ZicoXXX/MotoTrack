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
                        Section {
                            careerSummaryCard
                                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                                .listRowBackground(Color.clear)
                        }

                        Section("历史骑行") {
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

    private var careerSummaryCard: some View {
        let sessions = trackStore.sessions
        let totalKm = sessions.reduce(0.0) { $0 + $1.totalDistanceMeters } / 1000.0
        let totalGain = sessions.reduce(0.0) { $0 + $1.totalElevationGain }
        let allPoints = sessions.flatMap(\.points)
        let maxLeft = abs(min(0, allPoints.map(\.attitude.roll).min() ?? 0))
        let maxRight = max(0, allPoints.map(\.attitude.roll).max() ?? 0)
        let validSpeeds = allPoints.filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 30 && $0.speedKmh <= 260 }.map(\.speedKmh)
        let careerMaxSpd = validSpeeds.max() ?? (sessions.map(\.maxSpeedKmh).max() ?? 0)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("骑士生涯档案", systemImage: "trophy.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.orange)
                Spacer()
                Text("共 \(sessions.count) 趟")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.18), in: Capsule())
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("累计里程")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.1f km", totalKm))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text("生涯极速")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.0f km/h", careerMaxSpd))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("最大压弯 L / R")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.1f° / %.1f°", maxLeft, maxRight))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.cyan)
                }
            }

            Text(String(format: "累计爬升 +%.0f m · 每一公里都算数", totalGain))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [Color.orange.opacity(0.16), Color.white.opacity(0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.orange.opacity(0.28), lineWidth: 0.8)
        )
    }
}
