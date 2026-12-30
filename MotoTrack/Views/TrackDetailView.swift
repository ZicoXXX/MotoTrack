import SwiftUI
import MapKit
import Charts

struct TrackDetailView: View {
    let session: TrackSession
    @EnvironmentObject private var motionService: MotionAndCalibrationService

    enum RouteColorMode: String, CaseIterable, Identifiable {
        case lean = "倾角热力"
        case speed = "速度热力"
        case solid = "单色"
        var id: String { rawValue }
    }

    @State private var useAutoCalibration = true
    @State private var cachedPreview: PoseCalibrationEngine.CalibratedSessionResult?
    @State private var routeColorMode: RouteColorMode = .lean
    @State private var useHybridMap = false
    @State private var showPosterSheet = false
    @State private var exportedItem: ExportShareItem?
    @State private var calibrationReport: AutoCalibrationReport?
    @State private var exportError: String?

    struct ExportShareItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    private var previewResult: PoseCalibrationEngine.CalibratedSessionResult {
        if let cachedPreview {
            return cachedPreview
        }
        return PoseCalibrationEngine.CalibratedSessionResult(
            calibratedPoints: session.points,
            report: AutoCalibrationReport(
                method: "live_calibration_as_recorded",
                referenceQuaternion: motionService.config.mountReference,
                segmentStart: nil,
                segmentEnd: nil,
                segmentDuration: 0,
                sampleCount: 0,
                summary: "使用骑行时记录的实时校准值"
            )
        )
    }

    private func recomputePreview() {
        if useAutoCalibration {
            cachedPreview = PoseCalibrationEngine.calibrateForExport(
                session: session,
                fallbackReference: motionService.config.isCalibrated ? motionService.config.mountReference : nil
            )
        } else {
            cachedPreview = PoseCalibrationEngine.CalibratedSessionResult(
                calibratedPoints: session.points,
                report: AutoCalibrationReport(
                    method: "live_calibration_as_recorded",
                    referenceQuaternion: motionService.config.mountReference,
                    segmentStart: nil,
                    segmentEnd: nil,
                    segmentDuration: 0,
                    sampleCount: 0,
                    summary: "使用骑行时记录的实时校准值"
                )
            )
        }
    }

    var body: some View {
        let preview = previewResult
        let points = preview.calibratedPoints

        ScrollView {
            VStack(spacing: 16) {
                // Route Map with heatmap coloring & satellite hybrid toggle
                VStack(spacing: 8) {
                    Map {
                        if points.count > 1 {
                            if routeColorMode == .solid {
                                MapPolyline(coordinates: points.map { CoordinateTransform.wgs84ToGCJ02($0.coordinate) })
                                    .stroke(.orange, lineWidth: 4)
                            } else {
                                ForEach(heatmapSegments(for: points, mode: routeColorMode)) { seg in
                                    MapPolyline(coordinates: seg.coords)
                                        .stroke(seg.color, lineWidth: 4)
                                }
                            }
                        }
                        ForEach(session.waypoints) { wp in
                            Marker(wp.label, coordinate: CoordinateTransform.wgs84ToGCJ02(CLLocationCoordinate2D(latitude: wp.latitude, longitude: wp.longitude)))
                                .tint(.cyan)
                        }
                    }
                    .mapStyle(useHybridMap ? .hybrid(elevation: .realistic) : .standard)
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    HStack(spacing: 8) {
                        Picker("轨迹染色", selection: $routeColorMode) {
                            ForEach(RouteColorMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Button {
                            useHybridMap.toggle()
                        } label: {
                            Label(useHybridMap ? "卫星" : "标准", systemImage: useHybridMap ? "globe.asia.australia.fill" : "map")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(useHybridMap ? Color.orange : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(useHybridMap ? .black : .white)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)

                // Weather & District Badge (if recorded)
                if let w = session.weather {
                    HStack(spacing: 8) {
                        Image(systemName: w.isSevere ? "exclamationmark.triangle.fill" : "cloud.sun.fill")
                            .foregroundStyle(w.isSevere ? .orange : .cyan)
                        Text(w.shortDisplay)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Text(w.badgeTitle)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((w.isSevere ? Color.orange : Color.cyan).opacity(0.22), in: Capsule())
                            .foregroundStyle(w.isSevere ? .orange : .cyan)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                // Key Stats
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    MetricTile(title: "总里程", value: String(format: "%.2f km", session.totalDistanceMeters / 1000.0), icon: "road.lanes")
                    MetricTile(title: "最高速度", value: String(format: "%.0f km/h", session.maxSpeedKmh), icon: "speedometer")
                    MetricTile(title: "累计爬升", value: String(format: "+%.0f m", session.totalElevationGain), icon: "mountain.2.fill")
                    MetricTile(title: "最大左倾", value: String(format: "%.1f°", abs(points.map(\.attitude.roll).min() ?? 0)), icon: "arrow.turn.up.left")
                    MetricTile(title: "最大右倾", value: String(format: "%.1f°", max(0, points.map(\.attitude.roll).max() ?? 0)), icon: "arrow.turn.up.right")
                    MetricTile(title: "总点数", value: "\(points.count)", icon: "dot.radiowaves.left.and.right")
                }
                .padding(.horizontal)

                // Elevation Chart
                if points.count > 1 {
                    let chartPoints = downsampleForCharts(points, maxCount: 250)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("海拔剖面（融合高度）")
                            .font(.headline)
                        Chart(Array(chartPoints.enumerated()), id: \.offset) { idx, pt in
                            AreaMark(
                                x: .value("时间", pt.timestamp),
                                y: .value("海拔(m)", pt.fusedElevation)
                            )
                            .foregroundStyle(.orange.opacity(0.25))
                            LineMark(
                                x: .value("时间", pt.timestamp),
                                y: .value("海拔(m)", pt.fusedElevation)
                            )
                            .foregroundStyle(.orange)
                        }
                        .frame(height: 150)
                    }
                    .padding()
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)

                    // Lean Angle Chart
                    VStack(alignment: .leading, spacing: 8) {
                        Text("压弯倾角变化（°）")
                            .font(.headline)
                        Chart(Array(chartPoints.enumerated()), id: \.offset) { idx, pt in
                            LineMark(
                                x: .value("时间", pt.timestamp),
                                y: .value("倾角(°)", pt.attitude.roll)
                            )
                            .foregroundStyle(.cyan)
                            RuleMark(y: .value("直立", 0))
                                .foregroundStyle(.white.opacity(0.25))
                        }
                        .frame(height: 150)
                    }
                    .padding()
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }

                // Export Auto-Calibration Card
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("导出前按最长稳定段自动校准", isOn: $useAutoCalibration)
                        .font(.subheadline.weight(.semibold))
                    Text(preview.report.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let start = preview.report.segmentStart, let end = preview.report.segmentEnd {
                        Text("参考稳定段：\(start.formatted(date: .omitted, time: .standard)) – \(end.formatted(date: .omitted, time: .standard))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.orange)
                    }

                    Button {
                        showPosterSheet = true
                    } label: {
                        HStack {
                            Image(systemName: "photo.artframe")
                            Text("生成骑行人格海报（9:16 晒圈图）")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                    }

                    Button {
                        exportGPX()
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("导出增强版 GPX（Blender 可用）")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.orange, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.black)
                    }
                }
                .padding()
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .navigationTitle(session.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            useAutoCalibration = motionService.config.autoCalibrateOnExport
            recomputePreview()
        }
        .onChange(of: useAutoCalibration) { _, _ in
            recomputePreview()
        }
        .sheet(isPresented: $showPosterSheet) {
            RidePosterPreviewSheet(session: session, points: points, routeColorMode: routeColorMode)
        }
        .sheet(item: $exportedItem) { item in
            ShareSheet(items: [item.url])
        }
        .alert("导出失败", isPresented: .constant(exportError != nil)) {
            Button("确定") { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private struct RouteSegment: Identifiable {
        let id: Int
        let coords: [CLLocationCoordinate2D]
        let color: Color
    }

    private func heatmapSegments(for points: [TrackPoint], mode: RouteColorMode) -> [RouteSegment] {
        guard points.count > 1 else { return [] }
        let maxSpd = max(10.0, points.map(\.speedKmh).max() ?? 10.0)
        // Group consecutive points into ~100 max segments for smooth MapKit rendering
        let strideStep = max(1, (points.count - 1) / 100)
        var segments: [RouteSegment] = []
        var idx = 0
        var i = 0
        while i < points.count - 1 {
            let end = min(points.count - 1, i + strideStep)
            let slice = Array(points[i...end])
            let t: Double
            if mode == .lean {
                let peakLean = slice.map { abs($0.attitude.roll) }.max() ?? 0
                t = min(1.0, peakLean / 35.0)
            } else {
                let avgSpd = slice.map(\.speedKmh).reduce(0, +) / Double(slice.count)
                t = min(1.0, avgSpd / maxSpd)
            }
            let color: Color
            if t < 0.35 {
                color = .cyan
            } else if t < 0.70 {
                color = .orange
            } else {
                color = .red
            }
            segments.append(RouteSegment(id: idx, coords: slice.map { CoordinateTransform.wgs84ToGCJ02($0.coordinate) }, color: color))
            idx += 1
            i = end
        }
        return segments
    }

    private func downsampleForCharts(_ points: [TrackPoint], maxCount: Int) -> [TrackPoint] {
        guard points.count > maxCount, maxCount > 2 else { return points }
        let step = Double(points.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { i in
            points[min(points.count - 1, Int(round(Double(i) * step)))]
        }
    }

    private func exportGPX() {
        do {
            let output = try GPXExporter.exportToTemporaryFile(
                session: session,
                autoCalibrate: useAutoCalibration,
                fallbackReference: motionService.config.isCalibrated ? motionService.config.mountReference : nil
            )
            calibrationReport = output.report
            exportedItem = ExportShareItem(url: output.fileURL)
        } catch {
            exportError = error.localizedDescription
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
