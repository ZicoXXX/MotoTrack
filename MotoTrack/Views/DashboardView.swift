import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var motionService: MotionAndCalibrationService
    @EnvironmentObject private var locationService: LocationTrackerService
    @EnvironmentObject private var weatherService: WeatherService

    enum FocusMetricMode: Equatable {
        case speed
        case lean
        case gForce
    }

    @State private var stealthMode = false
    @State private var focusedMetric: FocusMetricMode? = nil
    @State private var showStopConfirm = false
    @State private var showWaypointAlert = false
    @State private var waypointLabel = ""
    @State private var activeCornerPeakAngle: Double = 0
    @State private var activeCornerPeakSpeed: Double = 0
    @State private var apexFlashText: String?
    @State private var apexFlashToken: Int = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if stealthMode {
                stealthOverlay
            } else if let mode = focusedMetric {
                GeometryReader { geo in
                    focusedMetricOverlay(mode: mode, size: geo.size)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                GeometryReader { geo in
                    let isLandscape = geo.size.width > geo.size.height
                    if isLandscape {
                        landscapeDashboard(size: geo.size)
                    } else {
                        portraitDashboard
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: focusedMetric)
        .toolbar((focusedMetric != nil || stealthMode) ? .hidden : .visible, for: .tabBar)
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
        .onChange(of: motionService.leanAngle) { _, newAngle in
            updateCornerApexFlash(leanAngle: newAngle, speedKmh: locationService.currentSpeedKmh)
        }
        .onChange(of: motionService.isManualCalibrating) { oldVal, newVal in
            if oldVal && !newVal {
                let orientName = motionService.config.effectiveMountOrientation.shortName
                let msg = motionService.config.mountOrientation == .auto
                    ? "已归零 · 自动识别 \(orientName)"
                    : "已归零 · \(orientName)"
                showApexBanner(msg)
            }
        }
        .onAppear {
            updateIdleTimer()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: stealthMode) { _, _ in
            updateIdleTimer()
        }
    }

    private func updateIdleTimer() {
        // Keep handlebar screen awake during active dashboard/focus modes; allow sleep in stealth mode.
        UIApplication.shared.isIdleTimerDisabled = !stealthMode
    }

    private func showApexBanner(_ text: String) {
        apexFlashToken += 1
        let currentToken = apexFlashToken
        withAnimation(.easeOut(duration: 0.2)) {
            apexFlashText = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            if apexFlashToken == currentToken {
                withAnimation(.easeIn(duration: 0.25)) {
                    apexFlashText = nil
                }
            }
        }
    }

    private func currentInterfaceMountFallback() -> MountOrientation {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else {
            return .portrait
        }
        switch scene.interfaceOrientation {
        case .landscapeLeft: return .landscapeRight
        case .landscapeRight: return .landscapeLeft
        default: return .portrait
        }
    }

    private func updateCornerApexFlash(leanAngle: Double, speedKmh: Double) {
        let absLean = abs(leanAngle)
        if absLean >= 20.0 {
            if absLean > abs(activeCornerPeakAngle) {
                activeCornerPeakAngle = leanAngle
                activeCornerPeakSpeed = speedKmh
            }
        } else if absLean < 8.0 && abs(activeCornerPeakAngle) >= 20.0 {
            let dir = activeCornerPeakAngle < 0 ? "左" : "右"
            let peakDeg = abs(activeCornerPeakAngle)
            let spd = activeCornerPeakSpeed
            activeCornerPeakAngle = 0
            activeCornerPeakSpeed = 0

            let text = spd >= 5.0
                ? String(format: "刚才那弯 · %@ %.1f° @ %.0f km/h", dir, peakDeg, spd)
                : String(format: "刚才那弯 · %@ %.1f°", dir, peakDeg)
            showApexBanner(text)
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

            // Lean Angle Gauge (tap for full-screen focus)
            LeanAngleGauge(
                angle: motionService.leanAngle,
                peakLeft: motionService.peakLeftLean,
                peakRight: motionService.peakRightLean,
                apexFlashText: apexFlashText,
                isCompact: false
            )
            .frame(height: 158)
            .overlay(alignment: .topTrailing) {
                expandHintIcon
                    .padding(10)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                focusedMetric = .lean
            }
            .padding(.horizontal)

            // Big Speed Display (tap for full-screen focus)
            VStack(spacing: 0) {
                Text(String(format: "%.0f", locationService.currentSpeedKmh))
                    .font(.system(size: 68, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    Text("km/h")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                    expandHintIcon
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                focusedMetric = .speed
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

            // Live G-Meter Card (tap for full-screen focus, long-press to reset peaks)
            GMeterCard(
                gLat: motionService.gLat,
                gLon: motionService.gLon,
                peakLat: motionService.peakGLat,
                peakAccel: motionService.peakGLonAccel,
                peakBrake: motionService.peakGLonBrake,
                trail: motionService.gTrail,
                isCompact: false
            )
            .overlay(alignment: .bottomTrailing) {
                expandHintIcon
                    .padding(8)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                focusedMetric = .gForce
            }
            .onLongPressGesture {
                motionService.resetPeaks()
            }
            .padding(.horizontal)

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
                        apexFlashText: apexFlashText,
                        isCompact: true
                    )
                    .frame(height: min(142, max(112, size.height * 0.43)))
                    .overlay(alignment: .topTrailing) {
                        expandHintIcon
                            .padding(8)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        focusedMetric = .lean
                    }

                    HStack(spacing: 10) {
                        VStack(spacing: 0) {
                            Text(String(format: "%.0f", locationService.currentSpeedKmh))
                                .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            HStack(spacing: 3) {
                                Text("km/h")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                                expandHintIcon
                            }
                        }
                        .frame(minWidth: 96)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            focusedMetric = .speed
                        }

                        GMeterCard(
                            gLat: motionService.gLat,
                            gLon: motionService.gLon,
                            peakLat: motionService.peakGLat,
                            peakAccel: motionService.peakGLonAccel,
                            peakBrake: motionService.peakGLonBrake,
                            trail: motionService.gTrail,
                            isCompact: true
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            focusedMetric = .gForce
                        }
                        .onLongPressGesture {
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

    private var expandHintIcon: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white.opacity(0.28))
    }

    private func focusedMetricOverlay(mode: FocusMetricMode, size: CGSize) -> some View {
        let isLandscape = size.width > size.height

        return ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: isLandscape ? 10 : 18) {
                // Minimal top status strip
                HStack {
                    if locationService.recordingState == .recording {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                            Text("记录中 · \(formatDuration(locationService.elapsedSeconds))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    Spacer()
                    Text("轻点屏幕返回仪表")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)

                Spacer(minLength: 4)

                switch mode {
                case .speed:
                    focusedSpeedContent(isLandscape: isLandscape)
                case .lean:
                    focusedLeanContent(size: size, isLandscape: isLandscape)
                case .gForce:
                    focusedGForceContent(size: size, isLandscape: isLandscape)
                }

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            focusedMetric = nil
        }
    }

    private func focusedSpeedContent(isLandscape: Bool) -> some View {
        VStack(spacing: isLandscape ? 6 : 14) {
            Text(String(format: "%.0f", locationService.currentSpeedKmh))
                .font(.system(size: isLandscape ? 178 : 152, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.45)

            Text("km/h")
                .font(.system(size: isLandscape ? 26 : 30, weight: .bold))
                .foregroundStyle(.orange)

            HStack(spacing: 22) {
                Label(
                    String(format: "%@ %.1f°", motionService.leanAngle < -1 ? "左倾" : (motionService.leanAngle > 1 ? "右倾" : "倾角"), abs(motionService.leanAngle)),
                    systemImage: "angle"
                )
                .foregroundStyle(.cyan)

                Label(
                    String(format: "%.2f km", locationService.liveDistanceMeters / 1000.0),
                    systemImage: "road.lanes"
                )
                .foregroundStyle(.white.opacity(0.8))

                Label(
                    String(format: "%.0f m", locationService.currentFusedElevation),
                    systemImage: "mountain.2.fill"
                )
                .foregroundStyle(.white.opacity(0.75))
            }
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .padding(.top, isLandscape ? 4 : 12)
        }
        .padding(.horizontal, 20)
    }

    private func focusedLeanContent(size: CGSize, isLandscape: Bool) -> some View {
        let maxDisplayAngle = 60.0
        let arcRadius: CGFloat = isLandscape
            ? min(size.height * 0.48, 170)
            : min(size.width * 0.42, 165)
        let arcWidth = arcRadius * 2
        let lineWidth: CGFloat = isLandscape ? 20 : 22
        let clamped = max(-maxDisplayAngle, min(maxDisplayAngle, motionService.leanAngle))
        let ratio = abs(clamped) / maxDisplayAngle
        let startDeg = clamped < 0 ? 270.0 - ratio * 90.0 : 270.0
        let endDeg = clamped < 0 ? 270.0 : 270.0 + ratio * 90.0
        let activeColor: Color = abs(clamped) > 40 ? .red : (abs(clamped) > 25 ? .orange : .cyan)

        return VStack(spacing: isLandscape ? 12 : 24) {
            ZStack {
                ArcShape(startAngle: .degrees(180), endAngle: .degrees(360))
                    .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .frame(width: arcWidth, height: arcRadius)

                ArcShape(startAngle: .degrees(startDeg), endAngle: .degrees(endDeg))
                    .stroke(activeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .frame(width: arcWidth, height: arcRadius)

                if motionService.peakLeftLean >= 3.0 {
                    fullScreenPeakNeedle(degFromVertical: -min(maxDisplayAngle, motionService.peakLeftLean), maxAngle: maxDisplayAngle, radius: arcRadius, color: .cyan)
                }
                if motionService.peakRightLean >= 3.0 {
                    fullScreenPeakNeedle(degFromVertical: min(maxDisplayAngle, motionService.peakRightLean), maxAngle: maxDisplayAngle, radius: arcRadius, color: .orange)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 4, height: 28)
                    .offset(y: -arcRadius / 2)

                VStack(spacing: 4) {
                    Text(String(format: "%.1f°", abs(motionService.leanAngle)))
                        .font(.system(size: isLandscape ? 66 : 74, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(motionService.leanAngle < -1 ? "左压弯" : (motionService.leanAngle > 1 ? "右压弯" : "直立"))
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(activeColor)
                }
                .offset(y: isLandscape ? 22 : 28)
            }

            HStack(spacing: 28) {
                Label(String(format: "L 峰值 %.1f°", motionService.peakLeftLean), systemImage: "arrow.turn.up.left")
                    .foregroundStyle(.cyan)
                Text(String(format: "%.0f km/h", locationService.currentSpeedKmh))
                    .foregroundStyle(.white.opacity(0.85))
                Label(String(format: "R 峰值 %.1f°", motionService.peakRightLean), systemImage: "arrow.turn.up.right")
                    .foregroundStyle(.orange)
            }
            .font(.headline.monospacedDigit())

            if let flash = apexFlashText {
                Text(flash)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.orange, in: Capsule())
            }
        }
        .padding(.horizontal, 20)
    }

    private func fullScreenPeakNeedle(degFromVertical: Double, maxAngle: Double, radius: CGFloat, color: Color) -> some View {
        let mappedDeg = (degFromVertical / maxAngle) * 90.0
        let rad = (mappedDeg - 90.0) * .pi / 180.0
        let x = cos(rad) * radius
        let y = (radius / 2.0) + sin(rad) * radius
        return Capsule()
            .fill(color)
            .frame(width: 4.5, height: 26)
            .shadow(color: color.opacity(0.85), radius: 5)
            .rotationEffect(.degrees(mappedDeg))
            .offset(x: x, y: y)
    }

    private func focusedGForceContent(size: CGSize, isLandscape: Bool) -> some View {
        let maxG = 1.0
        let dialSize: CGFloat = isLandscape
            ? min(size.height * 0.72, 240)
            : min(size.width * 0.74, 280)
        let dotR = (dialSize / 2) - 10

        func offsetFor(lat: Double, lon: Double) -> CGPoint {
            let nx = max(-1.0, min(1.0, lat / maxG))
            let ny = max(-1.0, min(1.0, lon / maxG))
            let h = hypot(nx, ny)
            let mag = min(1.0, h)
            let scale = h > 1e-6 ? mag / h : 0
            return CGPoint(x: nx * scale * dotR, y: -ny * scale * dotR)
        }

        let dialView = ZStack {
            ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { ring in
                Circle()
                    .stroke(Color.white.opacity(ring == 1.0 ? 0.24 : 0.12), lineWidth: ring == 1.0 ? 2 : 1)
                    .frame(width: dialSize * ring, height: dialSize * ring)
            }
            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: dialSize, height: 1)
            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: dialSize)

            // 2.4-second friction circle trail
            if motionService.gTrail.count > 1 {
                let count = motionService.gTrail.count
                ForEach(Array(motionService.gTrail.enumerated()), id: \.offset) { idx, sample in
                    let progress = Double(idx + 1) / Double(count)
                    let pt = offsetFor(lat: sample.gLat, lon: sample.gLon)
                    let mag = min(1.0, hypot(sample.gLat, sample.gLon) / maxG)
                    let col: Color = mag > 0.6 ? .red : (mag > 0.3 ? .orange : .cyan)
                    Circle()
                        .fill(col.opacity(progress * 0.7))
                        .frame(width: max(4, 11 * progress), height: max(4, 11 * progress))
                        .offset(x: pt.x, y: pt.y)
                }
            }

            let curPt = offsetFor(lat: motionService.gLat, lon: motionService.gLon)
            let curMag = min(1.0, hypot(motionService.gLat, motionService.gLon) / maxG)
            let curCol: Color = curMag > 0.6 ? .red : (curMag > 0.3 ? .orange : .cyan)
            Circle()
                .fill(curCol)
                .frame(width: 18, height: 18)
                .shadow(color: curCol.opacity(0.85), radius: 8)
                .offset(x: curPt.x, y: curPt.y)
        }

        let statsView = VStack(spacing: isLandscape ? 10 : 14) {
            Text(String(format: "%.2f G", hypot(motionService.gLat, motionService.gLon)))
                .font(.system(size: isLandscape ? 46 : 54, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.orange)

            HStack(spacing: 22) {
                VStack(spacing: 2) {
                    Text("横向 G")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%+.2f", motionService.gLat))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.cyan)
                }
                VStack(spacing: 2) {
                    Text("纵向 G")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%+.2f", motionService.gLon))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(.orange)
                }
            }

            Text(String(format: "峰值  横 %.2f · 加速 %.2f · 刹车 %.2f", motionService.peakGLat, motionService.peakGLonAccel, motionService.peakGLonBrake))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.72))

            Button {
                motionService.resetPeaks()
            } label: {
                Label("重置峰值", systemImage: "arrow.counterclockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }

        return Group {
            if isLandscape {
                HStack(spacing: 28) {
                    dialView
                    statsView
                }
            } else {
                VStack(spacing: 26) {
                    dialView
                    statsView
                }
            }
        }
        .padding(.horizontal, 20)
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
                    motionService.startManualCalibration(fallbackOrientation: currentInterfaceMountFallback())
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
    var apexFlashText: String? = nil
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

                // Peak Hold markers directly on the semicircular gauge
                if peakLeft >= 3.0 {
                    peakHoldNeedle(degFromVertical: -min(maxDisplayAngle, peakLeft), radius: arcHeight, color: .cyan)
                }
                if peakRight >= 3.0 {
                    peakHoldNeedle(degFromVertical: min(maxDisplayAngle, peakRight), radius: arcHeight, color: .orange)
                }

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
                if let flash = apexFlashText {
                    Text(flash)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.orange, in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                Spacer()
                Label(String(format: "R %.1f°", peakRight), systemImage: "arrow.turn.up.right")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.orange)
            }
            .padding(.horizontal, isCompact ? 14 : 22)
        }
        .padding(.vertical, isCompact ? 7 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: isCompact ? 16 : 20))
    }

    private func peakHoldNeedle(degFromVertical: Double, radius: CGFloat, color: Color) -> some View {
        // Map [-60, +60] deg to [-90, +90] deg along the semicircular gauge
        let mappedDeg = (degFromVertical / maxDisplayAngle) * 90.0
        let rad = (mappedDeg - 90.0) * .pi / 180.0
        let x = cos(rad) * radius
        let y = (radius / 2.0) + sin(rad) * radius
        return Capsule()
            .fill(color)
            .frame(width: 3.5, height: isCompact ? 16 : 19)
            .shadow(color: color.opacity(0.8), radius: 3)
            .rotationEffect(.degrees(mappedDeg))
            .offset(x: x, y: y)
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
    var trail: [MotionAndCalibrationService.GTrailPoint] = []
    var isCompact: Bool = false

    private let maxG: Double = 1.0

    private func dialOffset(lat: Double, lon: Double, dotR: CGFloat) -> CGPoint {
        let nx = max(-1.0, min(1.0, lat / maxG))
        let ny = max(-1.0, min(1.0, lon / maxG))
        let h = hypot(nx, ny)
        let mag = min(1.0, h)
        let scale = h > 1e-6 ? mag / h : 0
        return CGPoint(x: nx * scale * dotR, y: -ny * scale * dotR)
    }

    var body: some View {
        let dialSize: CGFloat = isCompact ? 50 : 60
        let dotR = (dialSize / 2) - 5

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

                // Dynamic 2-second Friction Circle trail
                if trail.count > 1 {
                    let count = trail.count
                    ForEach(Array(trail.enumerated()), id: \.offset) { idx, sample in
                        let progress = Double(idx + 1) / Double(count)
                        let pt = dialOffset(lat: sample.gLat, lon: sample.gLon, dotR: dotR)
                        let mag = min(1.0, hypot(sample.gLat, sample.gLon) / maxG)
                        let col: Color = mag > 0.6 ? .red : (mag > 0.3 ? .orange : .cyan)
                        Circle()
                            .fill(col.opacity(progress * 0.65))
                            .frame(width: max(2.2, (isCompact ? 4.5 : 5.5) * progress), height: max(2.2, (isCompact ? 4.5 : 5.5) * progress))
                            .offset(x: pt.x, y: pt.y)
                    }
                }

                let currentPt = dialOffset(lat: gLat, lon: gLon, dotR: dotR)
                let mag = min(1.0, hypot(gLat, gLon) / maxG)

                Circle()
                    .fill(mag > 0.6 ? Color.red : (mag > 0.3 ? Color.orange : Color.cyan))
                    .frame(width: isCompact ? 8 : 10, height: isCompact ? 8 : 10)
                    .shadow(color: (mag > 0.3 ? Color.orange : Color.cyan).opacity(0.7), radius: 3)
                    .offset(x: currentPt.x, y: currentPt.y)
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
