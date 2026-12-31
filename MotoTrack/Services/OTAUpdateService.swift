import Foundation
import Combine

struct OTAManifest: Codable, Equatable {
    let latestVersion: String
    let minSupportedVersion: String?
    let releaseNotes: String
    let downloadURL: String
    let publishedAt: String?
    let forceUpdate: Bool?
}

/// Lightweight zero-dependency OTA version checker backed by GitHub raw JSON
/// (or any custom HTTPS manifest URL configured by the user).
@MainActor
final class OTAUpdateService: ObservableObject {
    static let defaultManifestURLString = "https://raw.githubusercontent.com/ZicoXXX/MotoTrack/main/ota-manifest.json"
    private static let customURLKey = "mototrack.ota.customManifestURL"

    @Published var isChecking: Bool = false
    @Published var availableUpdate: OTAManifest?
    @Published var statusMessage: String?
    @Published var customManifestURL: String {
        didSet {
            UserDefaults.standard.set(customManifestURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.customURLKey)
        }
    }

    init() {
        self.customManifestURL = UserDefaults.standard.string(forKey: Self.customURLKey) ?? ""
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.04.000"
    }

    var activeManifestURLString: String {
        let trimmed = customManifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultManifestURLString : trimmed
    }

    func checkForUpdates() async {
        guard !isChecking else { return }
        guard let url = URL(string: activeManifestURLString) else {
            statusMessage = "更新源地址格式无效"
            return
        }

        isChecking = true
        statusMessage = nil
        availableUpdate = nil
        defer { isChecking = false }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("MotoMoment/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                statusMessage = code == 404
                    ? "未读取到更新清单（若仓库为私有，请先公开或在下方填自定义更新地址）"
                    : "检查更新失败（HTTP \(code)）"
                return
            }

            let manifest = try JSONDecoder().decode(OTAManifest.self, from: data)
            if Self.isVersion(manifest.latestVersion, newerThan: currentVersion) {
                availableUpdate = manifest
                statusMessage = "发现新版本 v\(manifest.latestVersion)"
            } else {
                statusMessage = "当前已是最新版本（v\(currentVersion)）"
            }
        } catch {
            statusMessage = "网络不可用或更新清单解析失败"
        }
    }

    /// Numeric comparison for X.XX.XXX semantic versions.
    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }
}
