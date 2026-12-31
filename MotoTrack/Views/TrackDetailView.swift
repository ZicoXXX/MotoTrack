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

    enum TelemetryChartMetric: String, CaseIterable, Identifiable {
        case lean = "倾角"
        case speed = "速度"
        case elevation = "海拔"
        case gForce = "G 值"
        var id: String { rawValue }
    }

    struct ApexMomentItem: Identifiable {
        let id: String
        let title: String
        let value: String
        let detail: String
        let icon: String
        let color: Color
        let pointIndex: Int
    }

    @State private var useAutoCalibration = true
    @State private var cachedPreview: PoseCalibrationEngine.CalibratedSessionResult?
    @State private var routeColorMode: RouteColorMode = .lean
    @State private var useHybridMap = false
    @State private var showPosterSheet = false
    @State private var exportedItem: ExportShareItem?
    @State private var calibrationReport: AutoCalibrationReport?
    @State private var exportError: String?
    @State private var selectedChartMetric: TelemetryChartMetric = .lean
    @State private var scrubbedIndex: Int? = nil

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
                        if let idx = scrubbedIndex, idx >= 0, idx < points.count {
                            let pt = points[idx]
                            Annotation("", coordinate: CoordinateTransform.wgs84ToGCJ02(pt.coordinate)) {
                                ZStack {
                                    Circle()
                                        .fill(Color.orange.opacity(0.32))
                                        .frame(width: 28, height: 28)
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 12, height: 12)
                                        .overlay(Circle().stroke(Color.orange, lineWidth: 3))
                                }
                            }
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

                // 4 Apex Moments ("摩刻瞬间") quick-jump cards
                if points.count > 2 {
                    let moments = computeApexMoments(points)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("摩刻瞬间", systemImage: "sparkles")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Spacer()
                            Text("点击定位到轨迹")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(moments) { moment in
                                let isActive = scrubbedIndex == moment.pointIndex
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        scrubbedIndex = moment.pointIndex
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 5) {
                                            Image(systemName: moment.icon)
                                                .font(.caption2)
                                                .foregroundStyle(moment.color)
                                            Text(moment.title)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                        }
                                        Text(moment.value)
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.white)
                                        Text(moment.detail)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(moment.color.opacity(0.9))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                                    .background(
                                        (isActive ? moment.color.opacity(0.18) : Color.white.opacity(0.06)),
                                        in: RoundedRectangle(cornerRadius: 12)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(isActive ? moment.color.opacity(0.8) : Color.clear, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding()
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }

                // Interactive Telemetry Scrubber (synced with Map cursor)
                if points.count > 1 {
                    let chartPoints = downsampleForCharts(points, maxCount: 240)
                    let activeIdx = min(points.count - 1, max(0, scrubbedIndex ?? 0))
                    let activePt = points[activeIdx]

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("遥测曲线联动回放")
                                .font(.headline)
                            Spacer()
                            if scrubbedIndex != nil {
                                Button("重置光标") {
                                    scrubbedIndex = nil
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                            }
                        }

                        Picker("曲线维度", selection: $selectedChartMetric) {
                            ForEach(TelemetryChartMetric.allCases) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)

                        // Live scrubbed readout strip
                        HStack(spacing: 10) {
                            Text(activePt.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.orange)
                            Text(String(format: "%.0f km/h", activePt.speedKmh))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                            Text(String(format: "%@%.1f°", activePt.attitude.roll < -1 ? "左" : (activePt.attitude.roll > 1 ? "右" : ""), abs(activePt.attitude.roll)))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.cyan)
                            Text(String(format: "%.2fG", hypot(activePt.attitude.gLat, activePt.attitude.gLon)))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.yellow)
                            Spacer()
                            Text(String(format: "%.0fm", activePt.fusedElevation))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                        Chart {
                            ForEach(Array(chartPoints.enumerated()), id: \.offset) { _, pt in
                                let val = metricValue(for: pt, metric: selectedChartMetric)
                                if selectedChartMetric == .elevation {
                                    AreaMark(
                                        x: .value("时间", pt.timestamp),
                                        y: .value(selectedChartMetric.rawValue, val)
                                    )
                                    .foregroundStyle(.orange.opacity(0.22))
                                }
                                LineMark(
                                    x: .value("时间", pt.timestamp),
                                    y: .value(selectedChartMetric.rawValue, val)
                                )
                                .foregroundStyle(metricColor(for: selectedChartMetric))
                            }
                            if selectedChartMetric == .lean {
                                RuleMark(y: .value("直立", 0))
                                    .foregroundStyle(.white.opacity(0.22))
                            }
                            if scrubbedIndex != nil {
                                RuleMark(x: .value("当前", activePt.timestamp))
                                    .foregroundStyle(.orange)
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            }
                        }
                        .frame(height: 165)

                        Slider(
                            value: Binding(
                                get: { Double(scrubbedIndex ?? 0) },
                                set: { scrubbedIndex = Int(round($0)) }
                            ),
                            in: 0...Double(max(1, points.count - 1)),
                            step: 1
                        )
                        .tint(.orange)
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

    private func metricValue(for pt: TrackPoint, metric: TelemetryChartMetric) -> Double {
        switch metric {
        case .lean: return pt.attitude.roll
        case .speed: return pt.speedKmh
        case .elevation: return pt.fusedElevation
        case .gForce: return hypot(pt.attitude.gLat, pt.attitude.gLon)
        }
    }

    private func metricColor(for metric: TelemetryChartMetric) -> Color {
        switch metric {
        case .lean: return .cyan
        case .speed: return .orange
        case .elevation: return .green
        case .gForce: return .yellow
        }
    }

    private func computeApexMoments(_ points: [TrackPoint]) -> [ApexMomentItem] {
        guard !points.isEmpty else { return [] }
        var leftIdx = 0
        var rightIdx = 0
        var speedIdx = 0
        var gIdx = 0

        for i in 0..<points.count {
            if points[i].attitude.roll < points[leftIdx].attitude.roll { leftIdx = i }
            if points[i].attitude.roll > points[rightIdx].attitude.roll { rightIdx = i }
            if points[i].speedKmh > points[speedIdx].speedKmh { speedIdx = i }
            let gCur = hypot(points[i].attitude.gLat, points[i].attitude.gLon)
            let gBest = hypot(points[gIdx].attitude.gLat, points[gIdx].attitude.gLon)
            if gCur > gBest { gIdx = i }
        }

        let lp = points[leftIdx]
        let rp = points[rightIdx]
        let sp = points[speedIdx]
        let gp = points[gIdx]
        let gMag = hypot(gp.attitude.gLat, gp.attitude.gLon)
        let gTag = gp.attitude.gLon < -0.15 ? "重刹" : (gp.attitude.gLon > 0.15 ? "加速" : "过弯")

        return [
            ApexMomentItem(
                id: "left",
                title: "最大左倾",
                value: String(format: "%.1f°", abs(min(0, lp.attitude.roll))),
                detail: String(format: "%.0f km/h · %@", lp.speedKmh, lp.timestamp.formatted(date: .omitted, time: .shortened)),
                icon: "arrow.turn.up.left",
                color: .cyan,
                pointIndex: leftIdx
            ),
            ApexMomentItem(
                id: "right",
                title: "最大右倾",
                value: String(format: "%.1f°", max(0, rp.attitude.roll)),
                detail: String(format: "%.0f km/h · %@", rp.speedKmh, rp.timestamp.formatted(date: .omitted, time: .shortened)),
                icon: "arrow.turn.up.right",
                color: .orange,
                pointIndex: rightIdx
            ),
            ApexMomentItem(
                id: "speed",
                title: "最高极速",
                value: String(format: "%.1f km/h", sp.speedKmh),
                detail: sp.timestamp.formatted(date: .omitted, time: .standard),
                icon: "speedometer",
                color: .red,
                pointIndex: speedIdx
            ),
            ApexMomentItem(
                id: "gforce",
                title: "峰值 G 值",
                value: String(format: "%.2f G", gMag),
                detail: "\(gTag) · \(gp.timestamp.formatted(date: .omitted, time: .shortened))",
                icon: "bolt.fill",
                color: .yellow,
                pointIndex: gIdx
            )
        ]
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
