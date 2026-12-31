import SwiftUI
import PhotosUI

struct CalibrationView: View {
    @EnvironmentObject private var motionService: MotionAndCalibrationService
    @EnvironmentObject private var locationService: LocationTrackerService
    @Environment(\.openURL) private var openURL

    @StateObject private var otaService = OTAUpdateService()
    @AppStorage("mototrack.rider.name") private var riderName: String = ""
    @AppStorage("mototrack.poster.showRegion") private var showRegionOnPoster: Bool = true
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showAvatarPicker = false
    @State private var avatarImage: UIImage?
    @State private var showUpdateAlert = false
    @FocusState private var isNameFocused: Bool

    private var isRecordingLocked: Bool {
        locationService.recordingState != .idle
    }

    private static var avatarURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rider_avatar.jpg")
    }

    var body: some View {
        NavigationStack {
            Form {
                if isRecordingLocked {
                    Section {
                        Label("骑行记录进行中，仪表刷新率、安装方向与姿态校准已锁定，结束记录后可修改。", systemImage: "lock.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                }

                Section("骑手档案与海报隐私") {
                    HStack(spacing: 14) {
                        Button {
                            isNameFocused = false
                            showAvatarPicker = true
                        } label: {
                            Group {
                                if let avatarImage {
                                    Image(uiImage: avatarImage)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        Circle()
                                            .fill(Color.orange.opacity(0.85))
                                        Text(riderName.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "M")
                                            .font(.title2.weight(.bold))
                                            .foregroundStyle(.black)
                                    }
                                }
                            }
                            .frame(width: 56, height: 56)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                            .contentShape(Circle())
                        }
                        .buttonStyle(.borderless)

                        VStack(alignment: .leading, spacing: 4) {
                            TextField("输入骑手昵称", text: $riderName)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .focused($isNameFocused)
                                .onSubmit {
                                    isNameFocused = false
                                }
                            Text(riderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "轻点左侧头像选择照片"
                                 : "海报签名：\(riderName.trimmingCharacters(in: .whitespacesAndNewlines))的骑行记忆")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    Toggle("分享海报显示地区", isOn: $showRegionOnPoster)
                    Text(showRegionOnPoster
                         ? "海报标签与天气文案中会显示骑行所在区县（如「番禺区 · 雨中硬汉」）。"
                         : "已开启位置隐私保护，海报标签与文案中将自动隐藏区县和城市名称。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("实时姿态预览") {
                    VStack(spacing: 12) {
                        HStack {
                            Text("校准后倾角 (Roll)")
                            Spacer()
                            Text(String(format: "%+.1f°", motionService.leanAngle))
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                        }
                        HStack {
                            Text("校准后俯仰 (Pitch)")
                            Spacer()
                            Text(String(format: "%+.1f°", motionService.pitchAngle))
                                .monospacedDigit()
                        }
                        Divider()
                        HStack {
                            Text("原始欧拉角 (R / P / Y)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f° / %.1f° / %.1f°", motionService.rawRoll, motionService.rawPitch, motionService.rawYaw))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("角速度 / 加速度")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f°/s • %.2fG", motionService.gyroRateDegPerSec, hypot(motionService.gLat, motionService.gLon)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("界面刷新率") {
                    Picker("仪表显示刷新", selection: $motionService.config.uiRefreshMode) {
                        ForEach(UIRefreshMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .disabled(isRecordingLocked)

                    Text(motionService.config.uiRefreshMode == .high
                         ? "高刷流畅（30 Hz）：倾角仪与摩擦圆动画更跟手顺滑，适合短途/跑山实时看表。"
                         : "省电低刷（10 Hz）：降低界面重绘功耗，适合长途摩旅与老款机型，不影响后台 GPX 精度。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("安装方向与导出自动校准") {
                    Picker("手机安装方向", selection: $motionService.config.mountOrientation) {
                        ForEach(MountOrientation.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .disabled(isRecordingLocked)

                    if motionService.config.mountOrientation == .auto {
                        HStack {
                            Text("当前自动识别")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(motionService.config.effectiveMountOrientation.displayName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                        Text("选择自动模式后，在首页点击「归零」或下方点击校准时，会自动根据手机重力朝向判断竖放 / 横放（左 / 右）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Toggle("反转左右压弯方向", isOn: $motionService.config.invertRoll)
                        .disabled(isRecordingLocked)

                    Toggle("导出 GPX 时自动校准", isOn: $motionService.config.autoCalibrateOnExport)
                    Text("开启后，导出 GPX 时会自动寻找整趟骑行中「最长稳定段」（低角速度、低侧向 G 值、直行/静止）作为直立基准，并同时保留原始四元数供复查。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("实时仪表手动直立归零") {
                    Button {
                        motionService.startManualCalibration()
                    } label: {
                        HStack {
                            Image(systemName: "scope")
                            Text(motionService.isManualCalibrating ? "保持车辆直立静止…" : "一键保持直立校准（2 秒）")
                        }
                    }
                    .disabled(motionService.isManualCalibrating || isRecordingLocked)

                    if motionService.isManualCalibrating {
                        ProgressView(value: motionService.calibrationProgress)
                            .tint(.orange)
                    }

                    Button("重置仪表校准基准", role: .destructive) {
                        motionService.resetCalibration()
                    }
                    .disabled(isRecordingLocked)

                    if let date = motionService.config.lastCalibratedAt {
                        HStack {
                            Text("上次手动校准")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(date, style: .time)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("采集与防抖滤波") {
                    Picker("GPX 记录采样率", selection: $motionService.config.samplingRate) {
                        ForEach(SamplingRate.allCases) { rate in
                            Text(rate.displayName).tag(rate)
                        }
                    }
                    .disabled(isRecordingLocked)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("震动平滑系数")
                            Spacer()
                            Text(String(format: "%.2f", motionService.config.smoothingFactor))
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                        }
                        Slider(value: $motionService.config.smoothingFactor, in: 0.08...0.45, step: 0.02)
                            .tint(.orange)
                            .disabled(isRecordingLocked)
                        Text("数值越小越抗震平滑；数值越大压弯响应越跟手。高刷模式下以 30 Hz 采集滤波。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("硬件提示") {
                    Label("摩托车高频震动可能损伤手机相机光学防抖 (OIS)，建议搭配减震支架使用。", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                }

                Section("版本与 OTA 更新") {
                    HStack {
                        Text("当前版本")
                            .font(.subheadline)
                        Spacer()
                        Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.04.001")")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Task {
                            await otaService.checkForUpdates()
                            if otaService.availableUpdate != nil {
                                showUpdateAlert = true
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundStyle(.orange)
                            Text(otaService.isChecking ? "正在检查更新…" : "检查新版本（GitHub OTA）")
                            Spacer()
                            if otaService.isChecking {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(otaService.isChecking)

                    if let status = otaService.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(otaService.availableUpdate != nil ? .orange : .secondary)
                    }

                    DisclosureGroup("自定义更新源（预留服务器接口）") {
                        TextField("留空默认使用 GitHub 仓库更新源", text: $otaService.customManifestURL)
                            .font(.caption)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Text("当前源：\(otaService.activeManifestURLString)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .font(.caption)
                }
            }
            .navigationTitle("设置")
            .alert("发现新版本 v\(otaService.availableUpdate?.latestVersion ?? "")", isPresented: $showUpdateAlert) {
                if let urlStr = otaService.availableUpdate?.downloadURL, let url = URL(string: urlStr) {
                    Button("前往下载") {
                        openURL(url)
                    }
                }
                Button("稍后再说", role: .cancel) {}
            } message: {
                Text(otaService.availableUpdate?.releaseNotes ?? "已有新版本可供下载。")
            }
            .scrollDismissesKeyboard(.interactively)
            .photosPicker(isPresented: $showAvatarPicker, selection: $selectedPhotoItem, matching: .images)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        isNameFocused = false
                    }
                }
            }
            .onAppear {
                if let data = try? Data(contentsOf: Self.avatarURL),
                   let img = UIImage(data: data) {
                    avatarImage = img
                }
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = ImageDownsampler.downsample(data: data, maxPixelSize: 256),
                       let jpeg = img.jpegData(compressionQuality: 0.82) {
                        try? jpeg.write(to: Self.avatarURL, options: .atomic)
                        await MainActor.run {
                            avatarImage = img
                        }
                    }
                }
            }
        }
    }
}
