import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var motionService: MotionAndCalibrationService
    @EnvironmentObject private var locationService: LocationTrackerService
    @EnvironmentObject private var weatherService: WeatherService

    @State private var stealthMode = false
    @State private var showStopConfirm = false
    @State private var showWaypointAlert = false
    @State private var waypointLabel = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if stealthMode {
                stealthOverlay
            } else {
                GeometryReader { geo in
                    let isLandscape = geo.size.width > geo.size.height
                    if isLandscape {
                        landscapeDashboard(size: geo.size)
                    } else {
                        portraitDashboard
                    }
                }
            }
        }
        .alert("添加标记点", isPresented: $showWaypointAlert) {
            TextField("例如：山顶 / 发卡弯 / 休息点", text: $waypointLabel)
            Button("取消", role: .cancel) { waypointLabel = "" }
            Button("保存") {
                locationService.addWaypoint(label: waypointLabel)
                waypointLabel = ""
            }
        }
        .confirmationDialog("结束并保存本次骑行？", isPresented: $showStopConfirm, titleVisibility: .visible) {
            Button("结束并保存", role: .destructive) {
                locationService.stopRecording()
            }
            Button("继续骑行", role: .cancel) {}
        }
    }

    private var stealthOverlay: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 36))
                .foregroundStyle(.gray.opacity(0.45))
            Text(locationService.recordingState == .recording ? "低功耗记录中" : "低功耗待机")
                .font(.headline)
                .foregroundStyle(.gray.opacity(0.6))
            Text(String(format: "%.0f km/h  •  %.0f m", locationService.currentSpeedKmh, locationService.currentFusedElevation))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.gray.opacity(0.45))
            Text("轻点屏幕恢复仪表")
                .font(.caption)
                .foregroundStyle(.gray.opacity(0.35))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .onTapGesture {
            stealthMode = false
        }
    }

    private var portraitDashboard: some View {
        VStack(spacing: 10) {
            // Top Status Bar
            VStack(spacing: 5) {
                HStack {
                    accuracyBadge
                    Spacer()
                    stealthButton
                }

                if let w = weatherService.currentWeather {
                    HStack {
                        weatherPill(w)
                        Spacer()
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 4)

            // Lean Angle Gauge
            LeanAngleGauge(
                angle: motionService.leanAngle,
                peakLeft: motionService.peakLeftLean,
                peakRight: motionService.peakRightLean,
                isCompact: false
            )
            .frame(height: 158)
            .padding(.horizontal)

            // Big Speed Display
            VStack(spacing: 0) {
                Text(String(format: "%.0f", locationService.currentSpeedKmh))
                    .font(.system(size: 68, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("km/h")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            // Telemetry Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MetricTile(
                    title: "融合海拔",
                    value: String(format: "%.1f m", locationService.currentFusedElevation),
                    icon: "mountain.2.fill"
                )
                MetricTile(
                    title: "航向 / 朝向",
                    value: headingText,
                    icon: "location.north.fill"
                )
                MetricTile(
                    title: "俯仰角",
                    value: String(format: "%+.1f°", motionService.pitchAngle),
                    icon: "angle"
                )
                MetricTile(
                    title: "里程",
                    value: String(format: "%.2f km", locationService.liveDistanceMeters / 1000.0),
                    icon: "point.topleft.down.curvedto.point.bottomright.up"
                )
                MetricTile(
                    title: "累计爬升",
                    value: String(format: "+%.0f m", locationService.liveElevationGain),
                    icon: "arrow.up.right"
                )
                MetricTile(
                    title: "时长 / 点数",
                    value: "\(formatDuration(locationService.elapsedSeconds)) · \(locationService.livePointCount)",
                    icon: "timer"
                )
            }
            .padding(.horizontal)

            // Live G-Meter Card (tap to reset peaks)
            GMeterCard(
                gLat: motionService.gLat,
                gLon: motionService.gLon,
                peakLat: motionService.peakGLat,
                peakAccel: motionService.peakGLonAccel,
                peakBrake: motionService.peakGLonBrake,
                isCompact: false
            )
            .padding(.horizontal)
            .onTapGesture {
                motionService.resetPeaks()
            }

            Spacer(minLength: 4)

            // Quick Actions (kept well clear of iOS floating glass TabBar)
            controlsBar(height: 52)
                .padding(.horizontal)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func landscapeDashboard(size: CGSize) -> some View {
        VStack(spacing: 8) {
            // Slim inline top bar
            HStack(spacing: 8) {
                accuracyBadge
                if let w = weatherService.currentWeather {
                    weatherPill(w)
                }
                Spacer()
                stealthButton
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)

            HStack(alignment: .center, spacing: 12) {
                // Left column: Lean gauge + Speed & compact G-meter
                VStack(spacing: 8) {
                    LeanAngleGauge(
                        angle: motionService.leanAngle,
                        peakLeft: motionService.peakLeftLean,
                        peakRight: motionService.peakRightLean,
                        isCompact: true
                    )
                    .frame(height: min(142, max(112, size.height * 0.43)))

                    HStack(spacing: 10) {
                        VStack(spacing: 0) {
                            Text(String(format: "%.0f", locationService.currentSpeedKmh))
                                .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("km/h")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                        .frame(minWidth: 96)

                        GMeterCard(
                            gLat: motionService.gLat,
                            gLon: motionService.gLon,
                            peakLat: motionService.peakGLat,
                            peakAccel: motionService.peakGLonAccel,
                            peakBrake: motionService.peakGLonBrake,
                            isCompact: true
                        )
                        .onTapGesture {
                            motionService.resetPeaks()
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Right column: 2x3 telemetry grid + thumb-friendly controls
                VStack(spacing: 8) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        MetricTile(
                            title: "融合海拔",
                            value: String(format: "%.1f m", locationService.currentFusedElevation),
                            icon: "mountain.2.fill",
                            isCompact: true
                        )
                        MetricTile(
                            title: "航向 / 朝向",
                            value: headingText,
                            icon: "location.north.fill",
                            isCompact: true
                        )
                        MetricTile(
                            title: "俯仰角",
                            value: String(format: "%+.1f°", motionService.pitchAngle),
                            icon: "angle",
                            isCompact: true
                        )
                        MetricTile(
                            title: "里程",
                            value: String(format: "%.2f km", locationService.liveDistanceMeters / 1000.0),
                            icon: "point.topleft.down.curvedto.point.bottomright.up",
                            isCompact: true
                        )
                        MetricTile(
                            title: "累计爬升",
                            value: String(format: "+%.0f m", locationService.liveElevationGain),
                            icon: "arrow.up.right",
                            isCompact: true
                        )
                        MetricTile(
                            title: "时长 / 点数",
                            value: "\(formatDuration(locationService.elapsedSeconds)) · \(locationService.livePointCount)",
                            icon: "timer",
                            isCompact: true
                        )
                    }

                    Spacer(minLength: 2)

                    controlsBar(height: 48)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var stealthButton: some View {
        Button {
            stealthMode = true
        } label: {
            Image(systemName: "moon.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(8)
                .background(Color.white.opacity(0.08), in: Circle())
        }
    }

    private func weatherPill(_ w: RideWeatherSnapshot) -> some View {
        HStack(spacing: 5) {
            if w.isSevere {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            } else {
                Image(systemName: "cloud.sun.fill")
                    .font(.caption2)
                    .foregroundStyle(.cyan)
            }
            Text(w.isSevere ? "\(w.shortDisplay) · \(w.badgeTitle)" : w.shortDisplay)
                .font(.caption2.weight(.medium))
                .foregroundStyle(w.isSevere ? .orange : .white.opacity(0.82))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background((w.isSevere ? Color.orange.opacity(0.18) : Color.white.opacity(0.08)), in: Capsule())
    }

    private var accuracyBadge: some View {
        let acc = locationService.horizontalAccuracy
        let color: Color
        let label: String
        if acc < 0 {
            color = .gray
            label = "GPS 搜索中"
        } else if acc <= 8 {
            color = .green
            label = String(format: "GPS 极佳 ±%.0fm", acc)
        } else if acc <= 20 {
            color = .yellow
            label = String(format: "GPS 良好 ±%.0fm", acc)
        } else {
            color = .red
            label = String(format: "GPS 较弱 ±%.0fm", acc)
        }

        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
            if motionService.isAltimeterAvailable {
                Text("• 气压计在线")
                    .font(.caption2)
                    .foregroundStyle(.cyan.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: Capsule())
    }

    private func controlsBar(height: CGFloat = 52) -> some View {
        HStack(spacing: 12) {
            switch locationService.recordingState {
            case .idle:
                Button {
                    motionService.startManualCalibration()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: motionService.isManualCalibrating ? "hourglass" : "scope")
                        Text(motionService.isManualCalibrating ? "校准中" : "归零")
                            .font(.caption2)
                    }
                    .frame(width: 66, height: height)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.white)
                }
                .disabled(motionService.isManualCalibrating)

                Button {
                    locationService.startRecording()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "record.circle.fill")
                        Text("开始记录")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(.orange, in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.black)
                }

            case .recording:
                Button {
                    showWaypointAlert = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "mappin.and.ellipse")
                        Text("打点")
                            .font(.caption2)
                    }
                    .frame(width: 66, height: height)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.cyan)
                }

                Button {
                    locationService.pauseRecording()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "pause.fill")
                        Text("暂停")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(Color.yellow, in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.black)
                }

                Button {
                    showStopConfirm = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "stop.fill")
                        Text("结束")
                            .font(.caption2)
                    }
                    .frame(width: 66, height: height)
                    .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.white)
                }

            case .paused:
                Button {
                    locationService.resumeRecording()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("继续")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(.green, in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.black)
                }

                Button {
                    showStopConfirm = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stop.fill")
                        Text("保存")
                            .fontWeight(.bold)
                    }
                    .frame(width: 106, height: height)
                    .background(.red, in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(.white)
                }
            }
        }
    }

    private var headingText: String {
        if locationService.currentCourse >= 0 {
            return String(format: "%.0f°", locationService.currentCourse)
        } else if let h = locationService.currentHeading {
            return String(format: "%.0f°", h)
        } else {
            return "--°"
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

struct LeanAngleGauge: View {
    let angle: Double
    let peakLeft: Double
    let peakRight: Double
    var isCompact: Bool = false

    private let maxDisplayAngle: Double = 60

    var body: some View {
        let arcWidth: CGFloat = isCompact ? 176 : 210
        let arcHeight: CGFloat = isCompact ? 88 : 105
        let lineWidth: CGFloat = isCompact ? 13 : 15

        VStack(spacing: isCompact ? 4 : 6) {
            ZStack {
                // Arc background
                ArcShape(startAngle: .degrees(180), endAngle: .degrees(360))
                    .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .frame(width: arcWidth, height: arcHeight)

                // Active lean arc
                let clamped = max(-maxDisplayAngle, min(maxDisplayAngle, angle))
                let ratio = abs(clamped) / maxDisplayAngle
                let startDeg = clamped < 0 ? 270.0 - ratio * 90.0 : 270.0
                let endDeg = clamped < 0 ? 270.0 : 270.0 + ratio * 90.0

                ArcShape(startAngle: .degrees(startDeg), endAngle: .degrees(endDeg))
                    .stroke(
                        abs(clamped) > 40 ? Color.red : (abs(clamped) > 25 ? Color.orange : Color.cyan),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .frame(width: arcWidth, height: arcHeight)

                // Center tick
                Rectangle()
                    .fill(Color.white.opacity(0.8))
                    .frame(width: 3, height: isCompact ? 18 : 20)
                    .offset(y: -arcHeight / 2)

                // Angle readout
                VStack(spacing: 1) {
                    Text(String(format: "%.1f°", abs(angle)))
                        .font(.system(size: isCompact ? 28 : 34, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(angle < -1 ? "左压弯" : (angle > 1 ? "右压弯" : "直立"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .offset(y: isCompact ? 10 : 12)
            }

            HStack {
                Label(String(format: "L %.1f°", peakLeft), systemImage: "arrow.turn.up.left")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.cyan)
                Spacer()
                Label(String(format: "R %.1f°", peakRight), systemImage: "arrow.turn.up.right")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.orange)
            }
            .padding(.horizontal, isCompact ? 18 : 26)
        }
        .padding(.vertical, isCompact ? 7 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: isCompact ? 16 : 20))
    }
}

struct ArcShape: Shape {
    var startAngle: Angle
    var endAngle: Angle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.maxY)
        let radius = min(rect.width / 2, rect.height)
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        return path
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let icon: String
    var isCompact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 3 : 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, isCompact ? 8 : 10)
        .padding(.vertical, isCompact ? 7 : 8)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct GMeterCard: View {
    let gLat: Double
    let gLon: Double
    let peakLat: Double
    let peakAccel: Double
    let peakBrake: Double
    var isCompact: Bool = false

    private let maxG: Double = 1.0

    var body: some View {
        let dialSize: CGFloat = isCompact ? 50 : 60

        HStack(spacing: isCompact ? 10 : 14) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.16), lineWidth: 1.5)
                    .frame(width: dialSize, height: dialSize)
                Circle()
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    .frame(width: dialSize * 0.5, height: dialSize * 0.5)
                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: dialSize, height: 1)
                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 1, height: dialSize)

                let nx = max(-1.0, min(1.0, gLat / maxG))
                let ny = max(-1.0, min(1.0, gLon / maxG))
                let mag = min(1.0, hypot(nx, ny))
                let scale = hypot(nx, ny) > 1e-6 ? mag / hypot(nx, ny) : 0
                let dotR = (dialSize / 2) - 5

                Circle()
                    .fill(mag > 0.6 ? Color.red : (mag > 0.3 ? Color.orange : Color.cyan))
                    .frame(width: isCompact ? 8 : 10, height: isCompact ? 8 : 10)
                    .offset(x: nx * scale * dotR, y: -ny * scale * dotR)
            }

            VStack(alignment: .leading, spacing: isCompact ? 4 : 5) {
                HStack {
                    Label(isCompact ? "G 值" : "实时 G 值", systemImage: "gauge.with.dots.needle.33percent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text(String(format: "%.2f G", hypot(gLat, gLon)))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.orange)
                }

                if isCompact {
                    HStack(spacing: 8) {
                        Text(String(format: "横 %+.2f", gLat))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.cyan)
                        Text(String(format: "纵 %+.2f", gLon))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.orange)
                        Spacer()
                    }
                    Text(String(format: "峰 横%.2f · 加%.2f/刹%.2f", peakLat, peakAccel, peakBrake))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("横向")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(String(format: "%+.2f", gLat))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.cyan)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("纵向")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(String(format: "%+.2f", gLon))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.orange)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "峰值 横%.2f", peakLat))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(String(format: "加%.2f / 刹%.2f", peakAccel, peakBrake))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, isCompact ? 10 : 12)
        .padding(.vertical, isCompact ? 8 : 9)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: isCompact ? 14 : 16))
    }
}
