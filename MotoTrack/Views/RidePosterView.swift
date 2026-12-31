import SwiftUI
import UIKit
import Photos
import PhotosUI
import ImageIO

enum ImageDownsampler {
    static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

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

/// Computes a multi-dimensional 16-type MBTI Chinese rider persona directly from a recorded TrackSession.
struct RiderPersonaSummary {
    let mbtiCode: String
    let persona: String
    let keyword: String
    let cornerCount: Int
    let leanSeconds: Int
    let heroMetrics: [(label: String, value: String)]
    let subMetrics: String
    let tags: [(text: String, highlight: Bool)]
    let descriptionLines: [String]
    let quote: String
    let traits: [(label: String, score: Double)]
    let sceneLabel: String
    let bgColors: [Color]
    let glowColors: [Color]

    private struct MBTIProfile {
        let title: String
        let keyword: String
        let desc: [String]
        let quote: String
        let focus: String // "lean", "burst", "speed", "endure", "smooth"
    }

    private static let mbtiProfiles: [String: MBTIProfile] = [
        "ESTP": MBTIProfile(title: "贴地弯道刺客", keyword: "压弯", desc: ["油门果断、入弯犀利，天生为弯心而生，", "哪里有连续弯道，哪里就是你的主场。"], quote: "直线只是两个弯道之间的缓冲带。", focus: "lean"),
        "ESTJ": MBTIProfile(title: "赛道秩序官", keyword: "控车", desc: ["快而不乱、走线精准，入弯出弯像尺子量过，", "兼具速度与极高纪律性的硬核车手。"], quote: "每一次精准倾角，都是对物理的尊重。", focus: "lean"),
        "ESFP": MBTIProfile(title: "追风气氛组", keyword: "追风", desc: ["热衷加速与压弯的感官刺激，骑得开心最重要，", "把每一条马路都当成露天舞台。"], quote: "拧下油门的那一刻，烦恼全留在后视镜。", focus: "burst"),
        "ESFJ": MBTIProfile(title: "车队领航员", keyword: "领航", desc: ["节奏稳健又不失激情，既能带队巡航也能小压一把，", "是车友群里最让人放心的那台头车。"], quote: "跟紧我的尾灯，风里我带你走。", focus: "endure"),
        "ENTP": MBTIProfile(title: "弹射指挥官", keyword: "爆发", desc: ["加减速 G 值拉满，喜欢试探车辆与路面的极限，", "每一次绿灯起步都要赢过风。"], quote: "绿灯亮起的 0.3 秒，后视镜已经清空。", focus: "burst"),
        "ENTJ": MBTIProfile(title: "公路征服者", keyword: "极速", desc: ["目标明确、高速巡航能力极强，偏爱长距离快节奏，", "油门与路线都在你的绝对掌控中。"], quote: "前方还有一百公里，刚好热完胎。", focus: "speed"),
        "ENFP": MBTIProfile(title: "自由野马", keyword: "野马", desc: ["随性起速、热爱探索未知弯道，从不按套路出牌，", "风往哪吹，车头就往哪偏。"], quote: "不用看导航，有趣的那条路就是对的路。", focus: "burst"),
        "ENFJ": MBTIProfile(title: "暮色领跑者", keyword: "领跑", desc: ["速度与温度并存，跑得快也看得到沿途风景，", "用一场痛快的骑行治愈所有日常。"], quote: "把晚霞甩在身后，把自由留给自己。", focus: "speed"),
        "ISTP": MBTIProfile(title: "机械外科医", keyword: "精准", desc: ["沉默寡言但控车极稳，对倾角与重心极其敏锐，", "用最省力的动作跑出最干净的弧线。"], quote: "少一分多余动作，多一分贴地从容。", focus: "lean"),
        "ISTJ": MBTIProfile(title: "里程苦行僧", keyword: "远行", desc: ["不骄不躁、耐力惊人，以稳定配速丈量每一公里，", "越是长途奔袭，越能显出你的定力。"], quote: "油表见底前，你不想听任何城市的回音。", focus: "endure"),
        "ISFP": MBTIProfile(title: "弯道艺术家", keyword: "随心", desc: ["对路面节奏有极强直觉，不刻意拼极速，", "只追求行云流水般的流畅压弯手感。"], quote: "车轮压过光影，就是最好的写生。", focus: "smooth"),
        "ISFJ": MBTIProfile(title: "稳健守护者", keyword: "平稳", desc: ["油门柔和、刹车线性，把平顺和安全刻进本能，", "车后座放一杯冰美式大概也洒不出来。"], quote: "骑得久、骑得稳，才是骑士的终极浪漫。", focus: "smooth"),
        "INTP": MBTIProfile(title: "轨迹解构师", keyword: "走线", desc: ["用脑子骑车的技术流，偏爱研究入弯点与倾角极限，", "每一趟骑行都是一次物理实验。"], quote: "外内外只是起点，完美切线才是答案。", focus: "lean"),
        "INTJ": MBTIProfile(title: "孤狼巡洋舰", keyword: "独行", desc: ["高度自律、享受独处，路线规划与节奏控制滴水不漏，", "不需要热闹，引擎声就是全部陪伴。"], quote: "头盔合上的那一秒，世界只剩自己。", focus: "endure"),
        "INFP": MBTIProfile(title: "风系漫游者", keyword: "漫游", desc: ["节奏松弛、不赶时间，骑车是为了和自己对话，", "比起极速，更在意吹过耳边的晚风。"], quote: "不赶时间，只负责吹风和看路灯。", focus: "smooth"),
        "INFJ": MBTIProfile(title: "夜风诗人", keyword: "夜风", desc: ["内敛而深情，偏爱安静路段与长距离放空，", "把城市的喧嚣留在身后，独自穿行在光影里。"], quote: "车灯照亮的前方十米，就是今晚的全部宇宙。", focus: "endure")
    ]

    private static func movingAverage3(_ values: [Double]) -> [Double] {
        let n = values.count
        guard n > 2 else { return values }
        return (0..<n).map { i in
            let lo = max(0, i - 1)
            let hi = min(n - 1, i + 1)
            var sum = 0.0
            for j in lo...hi { sum += values[j] }
            return sum / Double(hi - lo + 1)
        }
    }

    private static func percentile(_ values: [Double], _ q: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let idx = min(sorted.count - 1, max(0, Int(q * Double(sorted.count))))
        return sorted[idx]
    }

    private static func clamp(_ value: Double, _ lo: Double = 0.10, _ hi: Double = 1.0) -> Double {
        min(hi, max(lo, value))
    }

    static func analyze(session: TrackSession, points: [TrackPoint]) -> RiderPersonaSummary {
        let valid = points.isEmpty ? session.points : points
        let distKm = session.totalDistanceMeters / 1000.0
        let durSec = max(0, session.duration)
        let durMin = durSec / 60.0
        let mm = Int(durSec) / 60
        let ss = Int(durSec) % 60
        let durStr = String(format: "%02d:%02d", mm, ss)
        let elevGain = session.totalElevationGain

        // 3-point moving average smoothing suppresses single-frame pothole/engine spikes
        let smoothRolls = movingAverage3(valid.map { $0.attitude.roll })
        let smoothGLats = movingAverage3(valid.map { $0.attitude.gLat })
        let smoothGLons = movingAverage3(valid.map { $0.attitude.gLon })
        let smoothGMags = zip(smoothGLats, smoothGLons).map { hypot($0, $1) }
        let speeds = valid.map(\.speedKmh)
        let movingSpeeds = speeds.filter { $0 >= 5.0 }

        let maxSpd = speeds.max() ?? 0
        let p95Spd = percentile(speeds, 0.95)
        let avgMovingSpd = movingSpeeds.isEmpty ? 0 : (movingSpeeds.reduce(0, +) / Double(movingSpeeds.count))

        let absRolls = smoothRolls.map { abs($0) }
        let maxLeft = abs(min(0, smoothRolls.min() ?? 0))
        let maxRight = max(0, smoothRolls.max() ?? 0)
        let maxLean = max(maxLeft, maxRight)
        let p95Lean = percentile(absRolls, 0.95)

        let peakG = smoothGMags.max() ?? 0
        let p99G = percentile(smoothGMags, 0.99)
        let peakAccel = max(0, smoothGLons.max() ?? 0)
        let peakBrake = abs(min(0, smoothGLons.min() ?? 0))
        let peakLon = max(peakAccel, peakBrake)

        var rollDeltaSum = 0.0
        var gDeltaSum = 0.0
        if valid.count > 1 {
            for i in 1..<valid.count {
                rollDeltaSum += abs(smoothRolls[i] - smoothRolls[i - 1])
                gDeltaSum += hypot(smoothGLats[i] - smoothGLats[i - 1], smoothGLons[i] - smoothGLons[i - 1])
            }
        }
        let avgRollDelta = valid.count > 1 ? rollDeltaSum / Double(valid.count - 1) : 0
        let avgGDelta = valid.count > 1 ? gDeltaSum / Double(valid.count - 1) : 0

        let leftCorners = countCornerEvents(in: smoothRolls, isLeft: true, threshold: 8.0)
        let rightCorners = countCornerEvents(in: smoothRolls, isLeft: false, threshold: 8.0)
        let leftPts = smoothRolls.filter { $0 <= -8.0 }.count
        let rightPts = smoothRolls.filter { $0 >= 8.0 }.count
        let leanRatio = valid.isEmpty ? 0 : Double(leftPts + rightPts) / Double(valid.count)
        let leanPct = Int(round(leanRatio * 100.0))

        let avgDt = valid.count > 1 ? max(0.2, durSec / Double(valid.count - 1)) : 1.0
        let leftSecs = Int(round(Double(leftPts) * avgDt))
        let rightSecs = Int(round(Double(rightPts) * avgDt))

        // 5-dimension multi-signal weighted scores (calibrated for real motorcycle telemetry)
        // 压弯: 峰值倾角 50% + 弯道占比 30% + P95 持续倾角 20%
        let sLean = clamp(
            0.50 * min(1.0, maxLean / 45.0) +
            0.30 * min(1.0, leanRatio / 0.35) +
            0.20 * min(1.0, p95Lean / 22.0)
        )
        // 爆发: 平滑峰值 G 45% + P99 持续 G 25% + 最大纵向加减速 30%
        let sBurst = clamp(
            0.45 * min(1.0, peakG / 0.90) +
            0.25 * min(1.0, p99G / 0.55) +
            0.30 * min(1.0, peakLon / 0.75)
        )
        // 极速: 极速 55% + P95 高速巡航 25% + 移动均速 20%
        let sSpeed = clamp(
            0.55 * min(1.0, maxSpd / 150.0) +
            0.25 * min(1.0, p95Spd / 130.0) +
            0.20 * min(1.0, avgMovingSpd / 100.0)
        )
        // 远行: 里程 60% + 时长 25% + 累计爬升 15%
        let sEndure = clamp(
            0.60 * min(1.0, distKm / 100.0) +
            0.25 * min(1.0, durMin / 120.0) +
            0.15 * min(1.0, elevGain / 800.0)
        )
        // 丝滑: 倾角变化平滑度 55% + 加减速 G 值变化平滑度 45%
        let rollSmooth = clamp(1.0 - (avgRollDelta / 8.0), 0.15, 1.0)
        let gSmooth = clamp(1.0 - (avgGDelta / 0.18), 0.15, 1.0)
        let sSmooth = clamp(0.55 * rollSmooth + 0.45 * gSmooth, 0.15, 1.0)

        // 4 MBTI axes computed from smoothed real telemetry
        let isE = maxSpd >= 100.0 || peakG >= 0.55
        let isS = maxLean >= 24.0 || leanPct >= 15
        let isT = peakG >= 0.48 || (maxLean >= 28.0 && avgRollDelta >= 1.8)
        let isJ = avgRollDelta <= 2.5 && avgGDelta <= 0.08
        let mbtiCode = "\(isE ? "E" : "I")\(isS ? "S" : "N")\(isT ? "T" : "F")\(isJ ? "J" : "P")"

        let profile = mbtiProfiles[mbtiCode] ?? MBTIProfile(
            title: "风系漫游者",
            keyword: "巡航",
            desc: ["节奏松弛、控车丝滑，不追求极速与极限，", "更享受风声与路面起伏本身。"],
            quote: "不赶时间，只负责吹风和看路灯。",
            focus: "smooth"
        )

        var persona = profile.title
        var keyword = profile.keyword
        var cornerCount = leftCorners + rightCorners
        var leanSecs = leftSecs + rightSecs
        var focus = profile.focus

        // Strong left/right cornering bias overrides keyword/persona for sharper identity
        if maxLean >= 22.0 && maxLeft - maxRight >= 8.0 {
            persona = "左弯偏执狂"
            keyword = "左弯"
            cornerCount = leftCorners
            leanSecs = leftSecs
            focus = "lean_left"
        } else if maxLean >= 22.0 && maxRight - maxLeft >= 8.0 {
            persona = "右弯收藏家"
            keyword = "右弯"
            cornerCount = rightCorners
            leanSecs = rightSecs
            focus = "lean_right"
        }

        // Severe weather badge can also elevate keyword if present
        if let w = session.weather, w.isSevere {
            if w.badgeTitle == "风雨无阻" || w.badgeTitle == "雨中骑士" || w.badgeTitle == "雷暴穿行" {
                keyword = "风雨"
            } else if w.badgeTitle == "烈日当头" {
                keyword = "烈日"
            }
        }

        let hero: [(String, String)]
        let sub: String
        switch focus {
        case "lean_left":
            hero = [("最大左倾", String(format: "%.1f°", maxLeft)), ("弯道占比", "\(leanPct)%"), ("峰值 G 值", String(format: "%.2f G", peakG))]
            sub = String(format: "右倾 %.1f° · 极速 %.1f km/h · 距离 %.2f km · 时长 %@ · 爬升 +%.0f m", maxRight, maxSpd, distKm, durStr, elevGain)
        case "lean_right":
            hero = [("最大右倾", String(format: "%.1f°", maxRight)), ("弯道占比", "\(leanPct)%"), ("峰值 G 值", String(format: "%.2f G", peakG))]
            sub = String(format: "左倾 %.1f° · 极速 %.1f km/h · 距离 %.2f km · 时长 %@ · 爬升 +%.0f m", maxLeft, maxSpd, distKm, durStr, elevGain)
        case "lean":
            hero = [("最大压弯", String(format: "%.1f°", maxLean)), ("峰值 G 值", String(format: "%.2f G", peakG)), ("最高速度", String(format: "%.1f", maxSpd))]
            sub = String(format: "左 %.1f° / 右 %.1f° · 距离 %.2f km · 时长 %@ · 爬升 +%.0f m", maxLeft, maxRight, distKm, durStr, elevGain)
        case "burst":
            hero = [("峰值 G 值", String(format: "%.2f G", peakG)), ("最高速度", String(format: "%.1f", maxSpd)), ("最大压弯", String(format: "%.1f°", maxLean))]
            sub = String(format: "距离 %.2f km · 时长 %@ · 左 %.1f° / 右 %.1f° · 爬升 +%.0f m", distKm, durStr, maxLeft, maxRight, elevGain)
        case "speed":
            hero = [("最高速度", String(format: "%.1f", maxSpd)), ("骑行距离", String(format: "%.2f km", distKm)), ("峰值 G 值", String(format: "%.2f G", peakG))]
            sub = String(format: "时长 %@ · 左 %.1f° / 右 %.1f° · 爬升 +%.0f m", durStr, maxLeft, maxRight, elevGain)
        case "endure":
            hero = [("骑行距离", String(format: "%.2f km", distKm)), ("驾驶时长", durStr), ("累计爬升", String(format: "+%.0f m", elevGain))]
            sub = String(format: "极速 %.1f km/h · 左 %.1f° / 右 %.1f° · 峰值 %.2f G", maxSpd, maxLeft, maxRight, peakG)
        default: // smooth
            hero = [("驾驶时长", durStr), ("骑行距离", String(format: "%.2f km", distKm)), ("最高速度", String(format: "%.1f", maxSpd))]
            sub = String(format: "左倾 %.1f° · 右倾 %.1f° · 峰值 %.2f G · 爬升 +%.0f m", maxLeft, maxRight, peakG, elevGain)
        }

        // Build shareable tags (weather/district + corner/pace)
        var tags: [(text: String, highlight: Bool)] = []
        if let w = session.weather {
            let prefix = w.regionName.isEmpty ? "" : "\(w.regionName) · "
            let text = w.isSevere ? "⚠️ \(prefix)\(w.badgeTitle)" : "\(prefix)\(w.badgeTitle)"
            tags.append((text, w.isSevere))
        }
        if maxLeft - maxRight >= 8.0 && maxLean >= 22.0 {
            tags.append(("左弯偏执", false))
        } else if maxRight - maxLeft >= 8.0 && maxLean >= 22.0 {
            tags.append(("右弯偏爱", false))
        }
        if tags.count < 2 && peakG >= 0.55 {
            tags.append(("强加速/重刹", false))
        }

        let theme = pickSceneTheme(date: session.startTime, elevRange: session.maxElevation - session.minElevation, leanPct: leanPct)

        return RiderPersonaSummary(
            mbtiCode: mbtiCode,
            persona: persona,
            keyword: keyword,
            cornerCount: cornerCount,
            leanSeconds: leanSecs,
            heroMetrics: hero,
            subMetrics: sub,
            tags: tags,
            descriptionLines: profile.desc,
            quote: profile.quote,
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

    private static func countCornerEvents(in rolls: [Double], isLeft: Bool, threshold: Double) -> Int {
        var count = 0
        var inside = false
        for roll in rolls {
            let hit = isLeft ? (roll <= -threshold) : (roll >= threshold)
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
    var isCustomBackground: Bool = false
    var routeColorMode: TrackDetailView.RouteColorMode = .solid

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
                    .saturation(isCustomBackground ? 0.72 : 0.84)
                    .blur(radius: isCustomBackground ? 6 : 0)

                Color.black.opacity(isCustomBackground ? 0.50 : 0.36)

                VStack(spacing: 0) {
                    LinearGradient(colors: [Color.black.opacity(isCustomBackground ? 0.74 : 0.62), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 170)
                    Spacer()
                    LinearGradient(colors: [.clear, Color.black.opacity(isCustomBackground ? 0.84 : 0.75)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 330)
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

                // Glowing GPX route path matching user's selected color mode
                RouteSilhouetteView(points: points.isEmpty ? session.points : points, colorMode: routeColorMode)
                    .frame(width: 206, height: 96)
                    .padding(.top, 8)

                // Giant Chinese keyword
                Text(info.keyword)
                    .font(.system(size: 72, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                    .shadow(color: Color(red: 1.0, green: 0.78, blue: 0.56).opacity(0.45), radius: 14)
                    .padding(.top, 0)

                // Corner count
                Text("\(info.cornerCount) 个弯 · \(info.leanSeconds) 秒压弯")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.96))
                    .padding(.top, 2)

                // 3 Persona-emphasized hero metrics (equal bold weight)
                HStack(spacing: 0) {
                    ForEach(Array(info.heroMetrics.enumerated()), id: \.offset) { _, item in
                        VStack(spacing: 2) {
                            Text(item.label)
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.54).opacity(0.95))
                            Text(item.value)
                                .font(.system(size: 16, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 26)
                .padding(.top, 8)

                // Secondary metrics promoted to equal crisp readability
                Text(info.subMetrics)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                    .padding(.horizontal, 22)
                    .padding(.top, 6)

                // Weather & riding bias tags
                if !info.tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(info.tags.enumerated()), id: \.offset) { _, tag in
                            Text(tag.text)
                                .font(.system(size: 7.5, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background((tag.highlight ? Color.orange.opacity(0.28) : Color.white.opacity(0.14)), in: Capsule())
                                .overlay(Capsule().stroke((tag.highlight ? Color.orange.opacity(0.75) : Color.white.opacity(0.22)), lineWidth: 0.6))
                                .foregroundStyle(tag.highlight ? Color(red: 1.0, green: 0.82, blue: 0.48) : .white.opacity(0.9))
                        }
                    }
                    .padding(.top, 6)
                }

                // Frosted Rider Persona card
                VStack(spacing: 7) {
                    HStack(spacing: 6) {
                        Text(info.mbtiCode)
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(red: 1.0, green: 0.78, blue: 0.42).opacity(0.24), in: Capsule())
                            .foregroundStyle(Color(red: 1.0, green: 0.82, blue: 0.48))
                        Text("骑手人格")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.42))
                    }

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
                .padding(.vertical, 13)
                .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.2), lineWidth: 0.7))
                .padding(.horizontal, 28)
                .padding(.top, 10)

                Spacer(minLength: 8)

                Text(info.quote)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.bottom, 8)

                Text(displayName.isEmpty ? "摩刻 · 骑行记忆" : "\(displayName)的骑行记忆")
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

struct RouteSilhouetteView: View {
    let points: [TrackPoint]
    var colorMode: TrackDetailView.RouteColorMode = .solid

    var body: some View {
        GeometryReader { geo in
            if points.count > 1 {
                let sampled = downsamplePoints(points, maxCount: 200)
                let lat0 = sampled.map(\.latitude).reduce(0, +) / Double(sampled.count)
                let cosLat = cos(lat0 * .pi / 180.0)
                let xs = sampled.map { $0.longitude * cosLat }
                let ys = sampled.map(\.latitude)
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

                let maxSpd = max(10.0, sampled.map(\.speedKmh).max() ?? 10.0)
                let strideStep = max(1, (sampled.count - 1) / 80)

                ZStack {
                    if colorMode == .solid {
                        Path { path in
                            path.addLines(mapped)
                        }
                        .stroke(Color(red: 1.0, green: 0.72, blue: 0.18).opacity(0.45), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        .blur(radius: 4)

                        Path { path in
                            path.addLines(mapped)
                        }
                        .stroke(Color(red: 1.0, green: 0.80, blue: 0.25), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                    } else {
                        let segs = buildSegments(source: sampled, mapped: mapped, maxSpd: maxSpd, strideStep: strideStep)
                        // Single offscreen blur buffer instead of blurring each segment individually
                        ZStack {
                            ForEach(segs) { seg in
                                Path { path in
                                    path.addLines(seg.cgPoints)
                                }
                                .stroke(seg.color.opacity(0.45), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                            }
                        }
                        .blur(radius: 3)

                        ForEach(segs) { seg in
                            Path { path in
                                path.addLines(seg.cgPoints)
                            }
                            .stroke(seg.color, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
                        }
                    }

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

    private func downsamplePoints(_ pts: [TrackPoint], maxCount: Int) -> [TrackPoint] {
        guard pts.count > maxCount, maxCount > 2 else { return pts }
        let step = Double(pts.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { i in
            pts[min(pts.count - 1, Int(round(Double(i) * step)))]
        }
    }

    private struct StyledSegment: Identifiable {
        let id: Int
        let cgPoints: [CGPoint]
        let color: Color
    }

    private func buildSegments(source: [TrackPoint], mapped: [CGPoint], maxSpd: Double, strideStep: Int) -> [StyledSegment] {
        var result: [StyledSegment] = []
        var idx = 0
        var i = 0
        while i < source.count - 1 {
            let end = min(source.count - 1, i + strideStep)
            let slicePts = source[i...end]
            let sliceCoords = Array(mapped[i...end])
            let t: Double
            if colorMode == .lean {
                let peakLean = slicePts.map { abs($0.attitude.roll) }.max() ?? 0
                t = min(1.0, peakLean / 35.0)
            } else {
                let avgSpd = slicePts.map(\.speedKmh).reduce(0, +) / Double(slicePts.count)
                t = min(1.0, avgSpd / maxSpd)
            }
            let color: Color = t < 0.35 ? .cyan : (t < 0.70 ? .orange : .red)
            result.append(StyledSegment(id: idx, cgPoints: sliceCoords, color: color))
            idx += 1
            i = end
        }
        return result
    }
}

/// Interactive preview sheet allowing preset/photo background switching,
/// long-press saving to Photos, and 1-tap sharing of the 1080x1920 PNG.
struct RidePosterPreviewSheet: View {
    let session: TrackSession
    let points: [TrackPoint]
    var routeColorMode: TrackDetailView.RouteColorMode = .solid

    @Environment(\.dismiss) private var dismiss
    @AppStorage("mototrack.rider.name") private var riderName: String = ""
    @State private var avatarImage: UIImage?
    @State private var selectedPreset: PosterBackgroundPreset = .auto
    @State private var presetBackgroundImage: UIImage?
    @State private var customBgPhotoItem: PhotosPickerItem?
    @State private var customBgImage: UIImage?
    @State private var saveToastText: String?
    @State private var shareItem: TrackDetailView.ExportShareItem?

    private static var avatarURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rider_avatar.jpg")
    }

    private var activeBackgroundImage: UIImage? {
        customBgImage ?? presetBackgroundImage
    }

    private func reloadPresetBackground() {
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
        presetBackgroundImage = PosterBackgroundPreset.loadImage(resourceName: resourceName)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let isLandscape = geo.size.width > geo.size.height

                if isLandscape {
                    HStack(spacing: 16) {
                        posterPreviewCard(maxHeight: max(180, geo.size.height - 24), maxWidth: geo.size.width * 0.48)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        VStack(alignment: .leading, spacing: 12) {
                            Text("背景风格")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                                presetChips
                            }

                            Text("长按左侧海报可直接保存到相册")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            Spacer(minLength: 4)

                            sharePosterButton
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                } else {
                    VStack(spacing: 10) {
                        posterPreviewCard(maxHeight: max(220, geo.size.height - 155), maxWidth: geo.size.width - 32)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        Text("长按海报可直接保存到相册")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                presetChips
                            }
                            .padding(.horizontal)
                        }

                        sharePosterButton
                            .padding(.horizontal)
                    }
                    .padding(.vertical, 8)
                }
            }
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
                reloadPresetBackground()
            }
            .onChange(of: selectedPreset) { _, _ in
                reloadPresetBackground()
            }
            .onChange(of: customBgPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = ImageDownsampler.downsample(data: data, maxPixelSize: 1440) {
                        await MainActor.run {
                            customBgImage = img
                        }
                    }
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
        }
    }

    private func posterPreviewCard(maxHeight: CGFloat, maxWidth: CGFloat) -> some View {
        let scale = min(0.84, min(maxHeight / 640.0, maxWidth / 360.0))
        return ZStack {
            RidePosterCanvas(
                session: session,
                points: points,
                riderName: riderName,
                avatarImage: avatarImage,
                backgroundImage: activeBackgroundImage,
                isCustomBackground: customBgImage != nil,
                routeColorMode: routeColorMode
            )
            .scaleEffect(scale)
            .frame(width: 360 * scale, height: 640 * scale)
            .clipShape(RoundedRectangle(cornerRadius: 18 * max(0.7, scale)))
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
    }

    @ViewBuilder
    private var presetChips: some View {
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
                    .frame(maxWidth: .infinity)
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

    private var sharePosterButton: some View {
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
    }

    @MainActor
    private func renderPosterImage() -> UIImage? {
        let canvas = RidePosterCanvas(
            session: session,
            points: points,
            riderName: riderName,
            avatarImage: avatarImage,
            backgroundImage: activeBackgroundImage,
            isCustomBackground: customBgImage != nil,
            routeColorMode: routeColorMode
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
            shareItem = TrackDetailView.ExportShareItem(url: url)
        }
    }
}
