import SwiftUI
import UIKit
import Photos
import PhotosUI

enum PosterBackgroundPreset: String, CaseIterable, Identifiable {
    case auto
    case mountain
    case coast
    case city
    case dawn
    case morning
    case noon
    case afternoon
    case sunset
    case night
    case midnight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动"
        case .mountain: return "山路"
        case .coast: return "海边"
        case .city: return "城市"
        case .dawn: return "清晨"
        case .morning: return "早上"
        case .noon: return "中午"
        case .afternoon: return "下午"
        case .sunset: return "日落"
        case .night: return "夜骑"
        case .midnight: return "凌晨"
        }
    }

    func resolvedResourceName(date: Date, elevRange: Double, leanPct: Int, maxEle: Double, avgSpdKmh: Double) -> String {
        if self != .auto {
            return self == .mountain ? "mountain_dusk" : rawValue
        }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let localHour = Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0

        if localHour >= 7.5 && localHour < 17.5 {
            if elevRange >= 25.0 || leanPct >= 16 {
                return "mountain_dusk"
            }
            if maxEle < 15.0 && avgSpdKmh >= 35.0 {
                return "coast"
            }
        }

        if localHour >= 5.0 && localHour < 7.5 { return "dawn" }
        if localHour >= 7.5 && localHour < 11.0 { return "morning" }
        if localHour >= 11.0 && localHour < 14.5 { return "noon" }
        if localHour >= 14.5 && localHour < 17.0 { return "afternoon" }
        if localHour >= 17.0 && localHour < 18.5 { return "mountain_dusk" }
        if localHour >= 18.5 && localHour < 19.5 { return "sunset" }
        if localHour >= 19.5 && localHour < 24.0 { return "night" }
        return "midnight"
    }

    static func loadImage(resourceName: String) -> UIImage? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "jpg") else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }
}

/// Computes a multi-dimensional Chinese rider persona directly from a recorded TrackSession.
struct RiderPersonaSummary {
    let persona: String
    let keyword: String
    let cornerCount: Int
    let leanSeconds: Int
    let heroMetrics: [(label: String, value: String)]
    let subMetrics: String
    let descriptionLines: [String]
    let quote: String
    let traits: [(label: String, score: Double)]
    let sceneLabel: String
    let bgColors: [Color]
    let glowColors: [Color]

    static func analyze(session: TrackSession, points: [TrackPoint]) -> RiderPersonaSummary {
        let valid = points.isEmpty ? session.points : points
        let distKm = session.totalDistanceMeters / 1000.0
        let durSec = max(0, session.duration)
        let mm = Int(durSec) / 60
        let ss = Int(durSec) % 60
        let durStr = String(format: "%02d:%02d", mm, ss)
        let elevGain = session.totalElevationGain
        let maxSpd = valid.map(\.speedKmh).max() ?? 0
        let maxLeft = abs(min(0, valid.map(\.attitude.roll).min() ?? 0))
        let maxRight = max(0, valid.map(\.attitude.roll).max() ?? 0)
        let maxLean = max(maxLeft, maxRight)
        let peakG = valid.map { hypot($0.attitude.gLat, $0.attitude.gLon) }.max() ?? 0

        var rollDeltaSum = 0.0
        if valid.count > 1 {
            for i in 1..<valid.count {
                rollDeltaSum += abs(valid[i].attitude.roll - valid[i - 1].attitude.roll)
            }
        }
        let avgRollDelta = valid.count > 1 ? rollDeltaSum / Double(valid.count - 1) : 0

        let leftCorners = countCornerEvents(in: valid, isLeft: true, threshold: 8.0)
        let rightCorners = countCornerEvents(in: valid, isLeft: false, threshold: 8.0)
        let leftPts = valid.filter { $0.attitude.roll <= -8.0 }.count
        let rightPts = valid.filter { $0.attitude.roll >= 8.0 }.count
        let leanPct = valid.isEmpty ? 0 : Int(round(Double(leftPts + rightPts) / Double(valid.count) * 100.0))

        // Estimate average seconds per point for lean duration readout
        let avgDt = valid.count > 1 ? max(0.2, durSec / Double(valid.count - 1)) : 1.0
        let leftSecs = Int(round(Double(leftPts) * avgDt))
        let rightSecs = Int(round(Double(rightPts) * avgDt))

        // 5-dimension normalized scores (0.15 ... 1.0)
        let sLean = min(1.0, max(0.15, maxLean / 40.0))
        let sBurst = min(1.0, max(0.15, peakG / 0.60))
        let sSpeed = min(1.0, max(0.15, maxSpd / 90.0))
        let sEndure = min(1.0, max(0.15, distKm / 20.0))
        let sSmooth = min(1.0, max(0.20, 1.0 - (avgRollDelta / 12.0)))

        let persona: String
        let keyword: String
        let cornerCount: Int
        let leanSecs: Int
        let desc: [String]
        let quote: String
        let hero: [(String, String)]
        let sub: String

        if maxLeft - maxRight >= 6.0 {
            persona = "左弯偏执狂"
            keyword = "左弯"
            cornerCount = leftCorners
            leanSecs = leftSecs
            desc = ["明显偏爱左侧攻弯，入弯果断、出弯节奏利落，", "属于典型「弯道优先」的感官派骑手。"]
            quote = "左手满胎是勋章，右侧只是用来调头的。"
            hero = [("最大左倾", String(format: "%.1f°", maxLeft)), ("弯道占比", "\(leanPct)%"), ("峰值 G 值", String(format: "%.2f G", peakG))]
            sub = String(format: "右倾 %.1f°  ·  极速 %.1f km/h  ·  距离 %.2f km  ·  时长 %@  ·  爬升 +%.0f m", maxRight, maxSpd, distKm, durStr, elevGain)
        } else if maxRight - maxLeft >= 6.0 {
            persona = "右弯收藏家"
            keyword = "右弯"
            cornerCount = rightCorners
            leanSecs = rightSecs
            desc = ["右侧压弯更具攻击性，重心转换干脆，", "一遇到右弯就会不自觉打开油门。"]
            quote = "右弯贴地的瞬间，整条山路都在让位。"
            hero = [("最大右倾", String(format: "%.1f°", maxRight)), ("弯道占比", "\(leanPct)%"), ("峰值 G 值", String(format: "%.2f G", peakG))]
            sub = String(format: "左倾 %.1f°  ·  极速 %.1f km/h  ·  距离 %.2f km  ·  时长 %@  ·  爬升 +%.0f m", maxLeft, maxSpd, distKm, durStr, elevGain)
        } else if maxLean >= 35.0 {
            persona = "贴地飞行家"
            keyword = "压弯"
            cornerCount = leftCorners + rightCorners
            leanSecs = leftSecs + rightSecs
            desc = ["左右倾角均衡且激进，直线只是过渡，", "真正让你兴奋的是弯心那一刻。"]
            quote = "直线只是两个弯道之间的缓冲带。"
            hero = [("最大压弯", String(format: "%.1f°", maxLean)), ("峰值 G 值", String(format: "%.2f G", peakG)), ("最高速度", String(format: "%.1f", maxSpd))]
            sub = String(format: "左 %.1f° / 右 %.1f°  ·  距离 %.2f km  ·  时长 %@  ·  爬升 +%.0f m", maxLeft, maxRight, distKm, durStr, elevGain)
        } else if peakG >= 0.45 {
            persona = "弹射指挥官"
            keyword = "爆发"
            cornerCount = leftCorners + rightCorners
            leanSecs = leftSecs + rightSecs
            desc = ["加减速 G 值突出，油门与刹车切换果断，", "追求每一次起步与出弯的推背感。"]
            quote = "绿灯亮起的 0.3 秒，你已经把后视镜清空了。"
            hero = [("峰值 G 值", String(format: "%.2f G", peakG)), ("最高速度", String(format: "%.1f", maxSpd)), ("最大压弯", String(format: "%.1f°", maxLean))]
            sub = String(format: "距离 %.2f km  ·  时长 %@  ·  左 %.1f° / 右 %.1f°  ·  爬升 +%.0f m", distKm, durStr, maxLeft, maxRight, elevGain)
        } else if distKm >= 15.0 || durSec >= 1800 {
            persona = "万里孤独客"
            keyword = "远行"
            cornerCount = leftCorners + rightCorners
            leanSecs = leftSecs + rightSecs
            desc = ["擅长长距离续航与稳定控节奏，", "相比短途冲刺，你更享受一直向前。"]
            quote = "油表见底前，你不想听任何城市的回音。"
            hero = [("骑行距离", String(format: "%.2f km", distKm)), ("驾驶时长", durStr), ("累计爬升", String(format: "+%.0f m", elevGain))]
            sub = String(format: "极速 %.1f km/h  ·  左 %.1f° / 右 %.1f°  ·  峰值 %.2f G", maxSpd, maxLeft, maxRight, peakG)
        } else {
            persona = "风系漫游者"
            keyword = "巡航"
            cornerCount = leftCorners + rightCorners
            leanSecs = leftSecs + rightSecs
            desc = ["节奏松弛、控车丝滑，不追求极速与极限，", "更享受风声与路面起伏本身。"]
            quote = "不赶时间，只负责吹风和看路灯。"
            hero = [("驾驶时长", durStr), ("骑行距离", String(format: "%.2f km", distKm)), ("最高速度", String(format: "%.1f", maxSpd))]
            sub = String(format: "左倾 %.1f°  ·  右倾 %.1f°  ·  峰值 %.2f G  ·  爬升 +%.0f m", maxLeft, maxRight, peakG, elevGain)
        }

        let theme = pickSceneTheme(date: session.startTime, elevRange: session.maxElevation - session.minElevation, leanPct: leanPct)

        return RiderPersonaSummary(
            persona: persona,
            keyword: keyword,
            cornerCount: cornerCount,
            leanSeconds: leanSecs,
            heroMetrics: hero,
            subMetrics: sub,
            descriptionLines: desc,
            quote: quote,
            traits: [
                ("压弯", sLean),
                ("爆发", sBurst),
                ("极速", sSpeed),
                ("远行", sEndure),
                ("丝滑", sSmooth)
            ],
            sceneLabel: theme.label,
            bgColors: theme.bg,
            glowColors: theme.glow
        )
    }

    private static func countCornerEvents(in points: [TrackPoint], isLeft: Bool, threshold: Double) -> Int {
        var count = 0
        var inside = false
        for p in points {
            let hit = isLeft ? (p.attitude.roll <= -threshold) : (p.attitude.roll >= threshold)
            if hit && !inside {
                count += 1
                inside = true
            } else if !hit {
                inside = false
            }
        }
        return count
    }

    private static func pickSceneTheme(date: Date, elevRange: Double, leanPct: Int) -> (label: String, bg: [Color], glow: [Color]) {
        let hour = Calendar.current.component(.hour, from: date)
        if hour >= 5 && hour < 7 {
            return ("清晨", [Color(red: 0.08, green: 0.13, blue: 0.22), Color(red: 0.18, green: 0.16, blue: 0.24)], [Color(red: 0.96, green: 0.62, blue: 0.56).opacity(0.42), Color(red: 0.34, green: 0.58, blue: 0.88).opacity(0.38)])
        } else if hour >= 7 && hour < 11 {
            return ("早上", [Color(red: 0.07, green: 0.15, blue: 0.16), Color(red: 0.05, green: 0.09, blue: 0.12)], [Color(red: 0.28, green: 0.72, blue: 0.62).opacity(0.36), Color(red: 0.95, green: 0.78, blue: 0.42).opacity(0.28)])
        } else if hour >= 11 && hour < 14 {
            return ("中午", [Color(red: 0.11, green: 0.14, blue: 0.17), Color(red: 0.07, green: 0.09, blue: 0.11)], [Color(red: 0.52, green: 0.66, blue: 0.74).opacity(0.34), Color(red: 0.95, green: 0.68, blue: 0.32).opacity(0.30)])
        } else if hour >= 14 && hour < 17 {
            if elevRange >= 25 || leanPct >= 16 {
                return ("山路 · 下午", [Color(red: 0.10, green: 0.13, blue: 0.11), Color(red: 0.06, green: 0.08, blue: 0.08)], [Color(red: 0.88, green: 0.56, blue: 0.22).opacity(0.42), Color(red: 0.22, green: 0.42, blue: 0.30).opacity(0.45)])
            }
            return ("下午", [Color(red: 0.13, green: 0.12, blue: 0.10), Color(red: 0.08, green: 0.08, blue: 0.10)], [Color(red: 0.92, green: 0.58, blue: 0.24).opacity(0.42), Color(red: 0.48, green: 0.36, blue: 0.28).opacity(0.36)])
        } else if hour >= 17 && hour < 19 {
            return ("日落", [Color(red: 0.14, green: 0.09, blue: 0.16), Color(red: 0.07, green: 0.06, blue: 0.11)], [Color(red: 0.96, green: 0.42, blue: 0.24).opacity(0.50), Color(red: 0.76, green: 0.26, blue: 0.48).opacity(0.42)])
        } else if hour >= 19 && hour < 24 {
            return ("夜骑", [Color(red: 0.06, green: 0.08, blue: 0.16), Color(red: 0.04, green: 0.05, blue: 0.10)], [Color(red: 0.98, green: 0.62, blue: 0.22).opacity(0.32), Color(red: 0.34, green: 0.42, blue: 0.90).opacity(0.42)])
        } else {
            return ("凌晨", [Color(red: 0.05, green: 0.06, blue: 0.14), Color(red: 0.02, green: 0.03, blue: 0.08)], [Color(red: 0.36, green: 0.42, blue: 0.80).opacity(0.40), Color(red: 0.56, green: 0.34, blue: 0.72).opacity(0.34)])
        }
    }
}

/// 9:16 vertical shareable poster canvas (360x640 logical @3x -> 1080x1920 PNG).
struct RidePosterCanvas: View {
    let session: TrackSession
    let points: [TrackPoint]
    let riderName: String
    let avatarImage: UIImage?
    let backgroundImage: UIImage?

    private var summary: RiderPersonaSummary {
        RiderPersonaSummary.analyze(session: session, points: points)
    }

    private var displayName: String {
        riderName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        let info = summary
        ZStack {
            if let backgroundImage {
                Image(uiImage: backgroundImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 360, height: 640)
                    .clipped()
                    .saturation(0.84)

                Color.black.opacity(0.36)

                VStack(spacing: 0) {
                    LinearGradient(colors: [Color.black.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 160)
                    Spacer()
                    LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 320)
                }
            } else {
                LinearGradient(colors: info.bgColors, startPoint: .topLeading, endPoint: .bottomTrailing)

                // Soft atmospheric glows
                Circle()
                    .fill(info.glowColors[0])
                    .frame(width: 280, height: 280)
                    .blur(radius: 72)
                    .offset(x: -95, y: -120)

                Circle()
                    .fill(info.glowColors[1])
                    .frame(width: 260, height: 260)
                    .blur(radius: 76)
                    .offset(x: 110, y: -60)
            }

            VStack(spacing: 0) {
                // Top-right user avatar & name pill
                HStack {
                    Spacer()
                    if !displayName.isEmpty || avatarImage != nil {
                        HStack(spacing: 6) {
                            avatarBadge(size: 20)
                            if !displayName.isEmpty {
                                Text(displayName)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.95))
                            }
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, displayName.isEmpty ? 4 : 9)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.7))
                    }
                }
                .padding(.top, 20)
                .padding(.horizontal, 18)
                .frame(height: 44)

                // Title & date
                VStack(spacing: 3) {
                    Text("你的本趟骑行关键词")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Text("\(session.startTime.formatted(date: .numeric, time: .shortened)) · \(info.sceneLabel)")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .padding(.top, 4)

                // Glowing gold GPX route path (unobstructed between header & keyword)
                RouteSilhouetteView(points: points.isEmpty ? session.points : points)
                    .frame(width: 210, height: 108)
                    .padding(.top, 10)

                // Giant Chinese keyword
                Text(info.keyword)
                    .font(.system(size: 76, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                    .shadow(color: Color(red: 1.0, green: 0.78, blue: 0.56).opacity(0.45), radius: 14)
                    .padding(.top, 2)

                // Corner count
                Text("\(info.cornerCount) 个弯 · \(info.leanSeconds) 秒压弯")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.96))
                    .padding(.top, 4)

                // 3 Persona-emphasized hero metrics
                HStack(spacing: 0) {
                    ForEach(Array(info.heroMetrics.enumerated()), id: \.offset) { _, item in
                        VStack(spacing: 2) {
                            Text(item.label)
                                .font(.system(size: 7.5))
                                .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.54).opacity(0.92))
                            Text(item.value)
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 12)

                // Understated complete telemetry line
                Text(info.subMetrics)
                    .font(.system(size: 6.8).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.66))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 18)
                    .padding(.top, 6)

                // Frosted Rider Persona card
                VStack(spacing: 8) {
                    Text("骑手人格")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.42))

                    Text("「\(info.persona)」")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)

                    VStack(spacing: 2) {
                        ForEach(info.descriptionLines, id: \.self) { line in
                            Text(line)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.88))
                                .multilineTextAlignment(.center)
                        }
                    }

                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 0.7)
                        .padding(.vertical, 3)

                    // 5-dimension horizontal bars
                    VStack(spacing: 7) {
                        ForEach(Array(info.traits.enumerated()), id: \.offset) { _, trait in
                            HStack(spacing: 8) {
                                Text(trait.label)
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .frame(width: 24, alignment: .leading)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.white.opacity(0.16))
                                        Capsule()
                                            .fill(trait.score >= 0.72 ? Color(red: 1.0, green: 0.73, blue: 0.24) : Color.white.opacity(0.78))
                                            .frame(width: geo.size.width * trait.score)
                                    }
                                }
                                .frame(height: 5)

                                Text("\(Int(round(trait.score * 100)))")
                                    .font(.system(size: 8).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.78))
                                    .frame(width: 18, alignment: .trailing)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.2), lineWidth: 0.7))
                .padding(.horizontal, 28)
                .padding(.top, 14)

                Spacer(minLength: 8)

                Text(info.quote)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.bottom, 8)

                Text(displayName.isEmpty ? "MotoTrack · 骑行记忆" : "\(displayName)的骑行记忆")
                    .font(.system(size: 7.5))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.bottom, 18)
            }
        }
        .frame(width: 360, height: 640)
        .clipShape(RoundedRectangle(cornerRadius: 0))
    }

    @ViewBuilder
    private func avatarBadge(size: CGFloat) -> some View {
        if let avatarImage {
            Image(uiImage: avatarImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            ZStack {
                Circle()
                    .fill(Color.orange)
                Text(displayName.first.map { String($0).uppercased() } ?? "M")
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(.black)
            }
            .frame(width: size, height: size)
        }
    }
}

private struct RouteSilhouetteView: View {
    let points: [TrackPoint]

    var body: some View {
        GeometryReader { geo in
            if points.count > 1 {
                let lat0 = points.map(\.latitude).reduce(0, +) / Double(points.count)
                let cosLat = cos(lat0 * .pi / 180.0)
                let xs = points.map { $0.longitude * cosLat }
                let ys = points.map(\.latitude)
                let minX = xs.min() ?? 0
                let maxX = xs.max() ?? 1
                let minY = ys.min() ?? 0
                let maxY = ys.max() ?? 1
                let dx = max(maxX - minX, 1e-6)
                let dy = max(maxY - minY, 1e-6)
                let scale = min((geo.size.width - 12) / dx, (geo.size.height - 12) / dy)
                let ox = (geo.size.width - dx * scale) * 0.5
                let oy = (geo.size.height - dy * scale) * 0.5

                let mapped = zip(xs, ys).map { x, y in
                    CGPoint(x: ox + (x - minX) * scale, y: oy + (maxY - y) * scale)
                }

                ZStack {
                    Path { path in
                        path.addLines(mapped)
                    }
                    .stroke(Color(red: 1.0, green: 0.72, blue: 0.18).opacity(0.45), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    .blur(radius: 4)

                    Path { path in
                        path.addLines(mapped)
                    }
                    .stroke(Color(red: 1.0, green: 0.80, blue: 0.25), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))

                    if let first = mapped.first {
                        Circle()
                            .fill(.white)
                            .frame(width: 6, height: 6)
                            .position(first)
                    }
                }
            }
        }
    }
}

/// Interactive preview sheet allowing preset/photo background switching,
/// long-press saving to Photos, and 1-tap sharing of the 1080x1920 PNG.
struct RidePosterPreviewSheet: View {
    let session: TrackSession
    let points: [TrackPoint]

    @Environment(\.dismiss) private var dismiss
    @AppStorage("mototrack.rider.name") private var riderName: String = ""
    @State private var avatarImage: UIImage?
    @State private var selectedPreset: PosterBackgroundPreset = .auto
    @State private var customBgPhotoItem: PhotosPickerItem?
    @State private var customBgImage: UIImage?
    @State private var saveToastText: String?
    @State private var shareURL: URL?

    private static var avatarURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rider_avatar.jpg")
    }

    private var activeBackgroundImage: UIImage? {
        if let customBgImage {
            return customBgImage
        }
        let valid = points.isEmpty ? session.points : points
        let leanPts = valid.filter { abs($0.attitude.roll) >= 8.0 }.count
        let leanPct = valid.isEmpty ? 0 : Int(round(Double(leanPts) / Double(valid.count) * 100.0))
        let resourceName = selectedPreset.resolvedResourceName(
            date: session.startTime,
            elevRange: session.maxElevation - session.minElevation,
            leanPct: leanPct,
            maxEle: session.maxElevation,
            avgSpdKmh: session.averageSpeedKmh
        )
        return PosterBackgroundPreset.loadImage(resourceName: resourceName)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                ZStack {
                    RidePosterCanvas(
                        session: session,
                        points: points,
                        riderName: riderName,
                        avatarImage: avatarImage,
                        backgroundImage: activeBackgroundImage
                    )
                    .scaleEffect(0.80)
                    .frame(width: 360 * 0.80, height: 640 * 0.80)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                    .onLongPressGesture(minimumDuration: 0.45) {
                        savePosterToPhotos()
                    }

                    if let saveToastText {
                        Text(saveToastText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: saveToastText)

                Text("长按海报可直接保存到相册")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PosterBackgroundPreset.allCases) { preset in
                            let isSelected = (customBgImage == nil && selectedPreset == preset)
                            Button {
                                customBgImage = nil
                                selectedPreset = preset
                            } label: {
                                Text(preset.displayName)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(isSelected ? Color.orange : Color.white.opacity(0.12), in: Capsule())
                                    .foregroundStyle(isSelected ? .black : .white)
                            }
                        }

                        PhotosPicker(selection: $customBgPhotoItem, matching: .images) {
                            Label("相册照片", systemImage: "photo")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(customBgImage != nil ? Color.orange : Color.white.opacity(0.12), in: Capsule())
                                .foregroundStyle(customBgImage != nil ? .black : .white)
                        }
                    }
                    .padding(.horizontal)
                }

                Button {
                    exportPosterPNG()
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("分享 9:16 海报（1080×1920）")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(.orange, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.black)
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 8)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("骑行人格海报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                if let data = try? Data(contentsOf: Self.avatarURL),
                   let img = UIImage(data: data) {
                    avatarImage = img
                }
            }
            .onChange(of: customBgPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run {
                            customBgImage = img
                        }
                    }
                }
            }
            .sheet(item: Binding(
                get: { shareURL.map { TrackDetailView.ExportShareItem(url: $0) } },
                set: { shareURL = $0?.url }
            )) { item in
                ShareSheet(items: [item.url])
            }
        }
    }

    @MainActor
    private func renderPosterImage() -> UIImage? {
        let canvas = RidePosterCanvas(
            session: session,
            points: points,
            riderName: riderName,
            avatarImage: avatarImage,
            backgroundImage: activeBackgroundImage
        )
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = 3.0 // 360x640 -> 1080x1920 crisp PNG
        return renderer.uiImage
    }

    @MainActor
    private func savePosterToPhotos() {
        guard let uiImage = renderPosterImage() else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            if status == .authorized || status == .limited {
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAsset(from: uiImage)
                }) { success, _ in
                    DispatchQueue.main.async {
                        if success {
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            showToast("已保存到相册")
                        } else {
                            showToast("保存失败，请重试")
                        }
                    }
                }
            } else {
                DispatchQueue.main.async {
                    showToast("请在系统设置中允许访问相册")
                }
            }
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        saveToastText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if saveToastText == text {
                saveToastText = nil
            }
        }
    }

    @MainActor
    private func exportPosterPNG() {
        if let uiImage = renderPosterImage(), let data = uiImage.pngData() {
            let safeName = session.name.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: ":", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("MotoTrack_Poster_\(safeName).png")
            try? data.write(to: url, options: .atomic)
            shareURL = url
        }
    }
}
