import SwiftUI
import PhotosUI

struct CalibrationView: View {
    @EnvironmentObject private var motionService: MotionAndCalibrationService

    @AppStorage("mototrack.rider.name") private var riderName: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showAvatarPicker = false
    @State private var avatarImage: UIImage?
    @FocusState private var isNameFocused: Bool

    private static var avatarURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rider_avatar.jpg")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("骑手档案（用于海报签名）") {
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

                Section("安装方向与导出自动校准") {
                    Picker("手机安装方向", selection: $motionService.config.mountOrientation) {
                        ForEach(MountOrientation.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    Toggle("反转左右压弯方向", isOn: $motionService.config.invertRoll)

                    Toggle("导出 GPX 时自动校准", isOn: $motionService.config.autoCalibrateOnExport)
                    Text("开启后，导出 GPX 时会自动寻找整趟骑行中「最长稳定段」（低角速度、低侧向 G 值、直行/静止）作为直立基准，并同时保留原始四元数供 Blender 复查。")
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
                    .disabled(motionService.isManualCalibrating)

                    if motionService.isManualCalibrating {
                        ProgressView(value: motionService.calibrationProgress)
                            .tint(.orange)
                    }

                    Button("重置仪表校准基准", role: .destructive) {
                        motionService.resetCalibration()
                    }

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
                        Text("数值越小越抗震平滑；数值越大压弯响应越跟手。内部固定以 20 Hz 采集滤波。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("硬件提示") {
                    Label("摩托车高频震动可能损伤手机相机光学防抖 (OIS)，建议搭配减震支架使用。", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                }

                Section {
                    HStack {
                        Text("当前版本")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.01.002")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("姿态与校准")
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
