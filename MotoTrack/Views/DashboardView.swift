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
                dashboardContent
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

    private var dashboardContent: some View {
        VStack(spacing: 16) {
            // Top Status Bar
            VStack(spacing: 6) {
                HStack {
                    accuracyBadge
                    Spacer()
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

                if let w = weatherService.currentWeather {
                    HStack {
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
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background((w.isSevere ? Color.orange.opacity(0.18) : Color.white.opacity(0.08)), in: Capsule())
                        Spacer()
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)

            // Lean Angle Gauge
            LeanAngleGauge(
                angle: motionService.leanAngle,
                peakLeft: motionService.peakLeftLean,
                peakRight: motionService.peakRightLean
            )
            .frame(height: 190)
            .padding(.horizontal)

            // Big Speed Display
            VStack(spacing: 2) {
                Text(String(format: "%.0f", locationService.currentSpeedKmh))
                    .font(.system(size: 80, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text("km/h")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            // Telemetry Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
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
                peakBrake: motionService.peakGLonBrake
            )
            .padding(.horizontal)
            .onTapGesture {
                motionService.resetPeaks()
            }

            Spacer(minLength: 4)

            // Quick Actions
            controlsBar
                .padding(.horizontal)
                .padding(.bottom, 12)
        }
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

    private var controlsBar: some View {
        HStack(spacing: 12) {
            switch locationService.recordingState {
            case .idle:
                Button {
                    motionService.startManualCalibration()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: motionService.isManualCalibrating ? "hourglass" : "scope")
                        Text(motionService.isManualCalibrating ? "校准中" : "归零")
                            .font(.caption2)
                    }
                    .frame(width: 68, height: 58)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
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
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(.orange, in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(.black)
                }

            case .recording:
                Button {
                    showWaypointAlert = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                        Text("打点")
                            .font(.caption2)
                    }
                    .frame(width: 68, height: 58)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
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
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Color.yellow, in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(.black)
                }

                Button {
                    showStopConfirm = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "stop.fill")
                        Text("结束")
                            .font(.caption2)
                    }
                    .frame(width: 68, height: 58)
                    .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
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
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(.green, in: RoundedRectangle(cornerRadius: 16))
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
                    .frame(width: 110, height: 58)
                    .background(.red, in: RoundedRectangle(cornerRadius: 16))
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

    private let maxDisplayAngle: Double = 60

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Arc background
                ArcShape(startAngle: .degrees(180), endAngle: .degrees(360))
                    .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .frame(width: 240, height: 120)

                // Active lean arc
                let clamped = max(-maxDisplayAngle, min(maxDisplayAngle, angle))
                let ratio = abs(clamped) / maxDisplayAngle
                let startDeg = clamped < 0 ? 270.0 - ratio * 90.0 : 270.0
                let endDeg = clamped < 0 ? 270.0 : 270.0 + ratio * 90.0

                ArcShape(startAngle: .degrees(startDeg), endAngle: .degrees(endDeg))
                    .stroke(
                        abs(clamped) > 40 ? Color.red : (abs(clamped) > 25 ? Color.orange : Color.cyan),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .frame(width: 240, height: 120)

                // Center tick
                Rectangle()
                    .fill(Color.white.opacity(0.8))
                    .frame(width: 3, height: 22)
                    .offset(y: -60)

                // Angle readout
                VStack(spacing: 2) {
                    Text(String(format: "%.1f°", abs(angle)))
                        .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(angle < -1 ? "左压弯" : (angle > 1 ? "右压弯" : "直立"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .offset(y: 12)
            }

            HStack {
                Label(String(format: "L %.1f°", peakLeft), systemImage: "arrow.turn.up.left")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.cyan)
                Spacer()
                Label(String(format: "R %.1f°", peakRight), systemImage: "arrow.turn.up.right")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.orange)
            }
            .padding(.horizontal, 28)
        }
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct GMeterCard: View {
    let gLat: Double
    let gLon: Double
    let peakLat: Double
    let peakAccel: Double
    let peakBrake: Double

    private let maxG: Double = 1.0
    private let dialSize: CGFloat = 68

    var body: some View {
        HStack(spacing: 14) {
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
                let dotR = (dialSize / 2) - 6

                Circle()
                    .fill(mag > 0.6 ? Color.red : (mag > 0.3 ? Color.orange : Color.cyan))
                    .frame(width: 10, height: 10)
                    .offset(x: nx * scale * dotR, y: -ny * scale * dotR)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("实时 G 值", systemImage: "gauge.with.dots.needle.33percent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text(String(format: "%.2f G", hypot(gLat, gLon)))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.orange)
                }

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
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }
}
