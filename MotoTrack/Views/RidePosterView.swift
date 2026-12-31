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
    case glacier
    case blizzard
    case rain
    case desert
    case forest
    case sakura
    case highway
    case street
    case bridge
    case overpass
    case dirtRoad = "dirt_road"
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
        case .glacier: return "冰川"
        case .blizzard: return "暴雪"
        case .rain: return "雨天"
        case .desert: return "荒漠"
        case .forest: return "迷雾"
        case .sakura: return "花道"
        case .highway: return "高速"
        case .street: return "城市道路"
        case .bridge: return "大桥"
        case .overpass: return "城市高架"
        case .dirtRoad: return "泥泞小路"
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

    func resolvedResourceName(date: Date, elevRange: Double, leanPct: Int, maxEle: Double, avgSpdKmh: Double, isRaining: Bool = false) -> String {
        if self != .auto {
            return self == .mountain ? "mountain_dusk" : rawValue
        }
        if isRaining {
            return "rain"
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

    private static func sanitizedSpeeds(_ points: [TrackPoint]) -> [Double] {
        let raw = points.map(\.speedKmh)
        let n = raw.count
        guard n > 2 else { return raw }

        // Mark reliable GPS samples (accurate fix and physically plausible speed)
        var validMask = [Bool](repeating: true, count: n)
        for i in 0..<n {
            let hAcc = points[i].horizontalAccuracy
            if hAcc <= 0 || hAcc > 30.0 || raw[i] > 260.0 {
                validMask[i] = false
            }
        }
        // Detect isolated single-point spikes (> +45 km/h above both immediate neighbors)
        for i in 1..<(n - 1) {
            if validMask[i] && raw[i] - raw[i - 1] > 45.0 && raw[i] - raw[i + 1] > 45.0 {
                validMask[i] = false
            }
        }

        // Navigation-style smart mean interpolation across no-signal / tunnel / spike gaps
        var out = raw
        for i in 0..<n where !validMask[i] {
            var prevVal: Double?
            var nextVal: Double?
            var j = i - 1
            while j >= 0 && i - j <= 12 {
                if validMask[j] { prevVal = raw[j]; break }
                j -= 1
            }
            var k = i + 1
            while k < n && k - i <= 12 {
                if validMask[k] { nextVal = raw[k]; break }
                k += 1
            }
            if let p = prevVal, let q = nextVal {
                out[i] = (p + q) * 0.5
            } else if let p = prevVal {
                out[i] = p
            } else if let q = nextVal {
                out[i] = q
            } else {
                out[i] = min(raw[i], 120.0)
            }
        }
        return out
    }

    static func analyze(session: TrackSession, points: [TrackPoint], quoteOffset: Int = 0, showRegion: Bool = true) -> RiderPersonaSummary {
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
        let speeds = sanitizedSpeeds(valid)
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

        // Locate exact apex moment (speed & direction at maximum smoothed lean angle)
        var maxLeanIdx = 0
        var bestAbsRoll = 0.0
        for i in 0..<absRolls.count {
            if absRolls[i] > bestAbsRoll {
                bestAbsRoll = absRolls[i]
                maxLeanIdx = i
            }
        }
        let maxLeanIsLeft = (maxLeanIdx < smoothRolls.count) ? (smoothRolls[maxLeanIdx] < 0) : (maxLeft >= maxRight)
        let maxLeanSpeedKmh = (maxLeanIdx < speeds.count) ? speeds[maxLeanIdx] : avgMovingSpd
        let totalCorners = leftCorners + rightCorners
        let totalLeanSecs = leftSecs + rightSecs

        // Dynamic TOP 3 Standout Hero Metrics (ranked by rarity/highlight score)
        struct HeroCandidate {
            let key: String
            let label: String
            let value: String
            let standout: Double
        }

        let leanLabel = maxLean >= 18.0 ? (maxLeanIsLeft ? "最大左倾" : "最大右倾") : "最大压弯"
        let burstLabel = peakBrake > peakAccel + 0.08 ? "最大重刹" : (peakAccel > peakBrake + 0.08 ? "最强弹射" : "平滑峰值 G")
        let burstVal = peakBrake > peakAccel + 0.08 ? peakBrake : (peakAccel > peakBrake + 0.08 ? peakAccel : peakG)
        let smoothInt = Int(round(sSmooth * 100.0))

        var candidates: [HeroCandidate] = [
            HeroCandidate(
                key: "lean",
                label: leanLabel,
                value: String(format: "%.1f°", maxLean),
                standout: (maxLean / 36.0) + (maxLean >= 28.0 ? 0.35 : 0.0)
            ),
            HeroCandidate(
                key: "apex_speed",
                label: "弯心速度",
                value: String(format: "%.0f km/h", maxLeanSpeedKmh),
                standout: (maxLean >= 22.0 && maxLeanSpeedKmh >= 30.0)
                    ? ((maxLean / 42.0) * 0.6 + (maxLeanSpeedKmh / 85.0) * 0.55)
                    : 0.12
            ),
            HeroCandidate(
                key: "speed",
                label: "最高速度",
                value: String(format: "%.1f km/h", maxSpd),
                standout: (maxSpd / 130.0) + (maxSpd >= 110.0 ? 0.25 : 0.0)
            ),
            HeroCandidate(
                key: "burst",
                label: burstLabel,
                value: String(format: "%.2f G", burstVal),
                standout: (burstVal / 0.72) + (burstVal >= 0.48 ? 0.22 : 0.0)
            ),
            HeroCandidate(
                key: "distance",
                label: "骑行距离",
                value: String(format: "%.1f km", distKm),
                standout: (distKm / 85.0) + (distKm >= 60.0 ? 0.30 : 0.0)
            ),
            HeroCandidate(
                key: "elev",
                label: "累计爬升",
                value: String(format: "+%.0f m", elevGain),
                standout: (elevGain / 650.0) + (elevGain >= 400.0 ? 0.20 : 0.0)
            ),
            HeroCandidate(
                key: "corners",
                label: "连续压弯",
                value: "\(totalCorners) 弯",
                standout: (Double(totalCorners) / 45.0) + (leanPct >= 18 ? 0.18 : 0.0)
            ),
            HeroCandidate(
                key: "smooth",
                label: "丝滑指数",
                value: "\(smoothInt) 分",
                standout: sSmooth >= 0.84 ? (sSmooth * 0.82) : (sSmooth * 0.45)
            ),
            HeroCandidate(
                key: "duration",
                label: "驾驶时长",
                value: durStr,
                standout: (durMin / 110.0) * 0.75
            )
        ]

        candidates.sort { $0.standout > $1.standout }
        let top3 = Array(candidates.prefix(3))
        let top3Keys = Set(top3.map(\.key))
        let hero: [(String, String)] = top3.map { ($0.label, $0.value) }

        // Build concise, non-duplicated secondary metrics balanced across 2 crisp lines
        var subParts: [String] = [String(format: "左 %.1f° / 右 %.1f°", maxLeft, maxRight)]
        if !top3Keys.contains("speed") {
            subParts.append(String(format: "极速 %.0f km/h", maxSpd))
        }
        if !top3Keys.contains("distance") {
            subParts.append(String(format: "距离 %.1f km", distKm))
        }
        if !top3Keys.contains("duration") {
            subParts.append("时长 \(durStr)")
        }
        if !top3Keys.contains("elev") {
            subParts.append(String(format: "爬升 +%.0f m", elevGain))
        }
        let sub: String
        if subParts.count >= 4 {
            let splitAt = (subParts.count + 1) / 2
            let line1 = subParts[..<splitAt].joined(separator: " · ")
            let line2 = subParts[splitAt...].joined(separator: " · ")
            sub = "\(line1)\n\(line2)"
        } else {
            sub = subParts.joined(separator: " · ")
        }

        // Deterministic variant seed based on session start time (+ user cycle offset)
        let seed = abs(Int(session.startTime.timeIntervalSince1970)) + abs(quoteOffset)
        func pick(_ variants: [String], offset: Int = 0) -> String {
            guard !variants.isEmpty else { return profile.quote }
            return variants[(seed + offset) % variants.count]
        }

        // Dynamic viral tags (up to 3 punchy data-backed tags)
        var tags: [(text: String, highlight: Bool)] = []
        let dirChar = maxLeanIsLeft ? "左" : "右"
        if let w = session.weather {
            let prefix = (showRegion && !w.regionName.isEmpty) ? "\(w.regionName) · " : ""
            if w.isSevere {
                if w.badgeTitle.contains("雨") || w.badgeTitle.contains("雷") {
                    tags.append((pick(["\(prefix)雨中硬汉", "鞋里养鱼骑士", "⚠️ \(prefix)\(w.badgeTitle)"]), true))
                } else if w.badgeTitle.contains("烈日") || w.temperatureC >= 34 {
                    tags.append((pick(["头盔桑拿房", "⚠️ \(prefix)\(w.badgeTitle)"]), true))
                } else if w.temperatureC <= 10 {
                    tags.append((pick(["寒风液氮保鲜", "⚠️ \(prefix)\(w.badgeTitle)"]), true))
                } else {
                    tags.append(("⚠️ \(prefix)\(w.badgeTitle)", true))
                }
            } else if showRegion && !w.regionName.isEmpty {
                tags.append(("\(w.regionName) · \(w.badgeTitle)", false))
            } else if !w.badgeTitle.isEmpty {
                tags.append((w.badgeTitle, false))
            }
        }

        if maxLean >= 35.0 {
            tags.append((pick([
                String(format: "%.1f° 擦地预警", maxLean),
                "脚踏探针告急",
                "差两度蹭头皮"
            ], offset: 1), tags.isEmpty))
        } else if maxLean >= 26.0 && maxLeanSpeedKmh >= 35.0 {
            tags.append((pick([
                String(format: "%.0fkm/h 切弯心", maxLeanSpeedKmh),
                "胎肩开封成功",
                "弯心收割机"
            ], offset: 1), tags.isEmpty))
        }

        if tags.count < 3 {
            if maxLeft - maxRight >= 8.0 && maxLean >= 22.0 {
                tags.append(("左弯满胎党", false))
            } else if maxRight - maxLeft >= 8.0 && maxLean >= 22.0 {
                tags.append(("右弯收藏家", false))
            }
        }
        if tags.count < 3 && peakBrake >= 0.50 {
            tags.append((pick([String(format: "%.2fG 前叉压缩大师", peakBrake), String(format: "%.2fG 重刹定海神针", peakBrake)], offset: 2), false))
        } else if tags.count < 3 && peakAccel >= 0.50 {
            tags.append((pick([String(format: "%.2fG 绿灯弹射王", peakAccel), String(format: "%.2fG 贴背推力", peakAccel)], offset: 2), false))
        }
        if tags.count < 3 && distKm >= 100.0 {
            tags.append((pick(["百公里铁屁股", "油表清零专家"], offset: 3), false))
        } else if tags.count < 3 && maxSpd >= 120.0 {
            tags.append((pick([String(format: "%.0fkm/h 破风", maxSpd), "后视镜清空术"], offset: 3), false))
        } else if tags.count < 3 && elevGain >= 500.0 {
            tags.append((String(format: "+%.0fm 爬山永动机", elevGain), false))
        }
        if tags.count < 3 && sSmooth >= 0.85 {
            tags.append((pick(["后座冰美式不洒", "黄油手油门"], offset: 4), false))
        }
        if tags.isEmpty {
            tags.append((pick(["情绪价值拉满", "带薪吹风摸鱼"], offset: 5), false))
        }
        if tags.count > 3 {
            tags = Array(tags.prefix(3))
        }

        // Dynamic viral quote engine (multi-variant, real telemetry woven in)
        let hour = Calendar.current.component(.hour, from: session.startTime)
        let leanStr = String(format: "%.1f", maxLean)
        let apexSpdStr = String(format: "%.0f", maxLeanSpeedKmh)
        let maxSpdStr = String(format: "%.0f", maxSpd)
        let distStr = String(format: "%.1f", distKm)
        let elevStr = String(format: "%.0f", elevGain)
        let avgSpdStr = String(format: "%.0f", avgMovingSpd)
        let accelStr = String(format: "%.2f", peakAccel)
        let brakeStr = String(format: "%.2f", peakBrake)
        let regionPrefix = showRegion ? (session.weather?.regionName ?? "") : ""
        let tempStr = session.weather.map { String(format: "%.0f", $0.temperatureC) } ?? ""

        let viralQuote: String
        if let w = session.weather, w.isSevere, (w.badgeTitle.contains("雨") || w.badgeTitle.contains("雷")) {
            let lead = [regionPrefix, tempStr.isEmpty ? "" : "\(tempStr)°C"].filter { !$0.isEmpty }.joined(separator: " ")
            let leadWithSpace = lead.isEmpty ? "" : "\(lead) "
            viralQuote = pick([
                "\(leadWithSpace)淋着雨还以 \(apexSpdStr) km/h 压出 \(leanStr)°，防水衣里装的全是倔强。",
                "下着雨照样骑完 \(distStr) km，别人出门打伞，骑士出门打胎。",
                "雨天干出 \(leanStr)° 倾角，鞋里能养鱼，心里全是火。",
                "\(regionPrefix.isEmpty ? "这场" : regionPrefix)降雨拦不住出门的心，雨点打在镜片上，自动开启赛博滤镜。"
            ])
        } else if maxLean >= 35.0 && maxLeanSpeedKmh >= 55.0 {
            viralQuote = pick([
                "以 \(apexSpdStr) km/h 压出 \(leanStr)° \(dirChar)弯，头皮都快蹭到柏油路了。",
                "\(leanStr)° 配 \(apexSpdStr) km/h 切进弯心，脚踏探针已经在写遗书。",
                "以 \(apexSpdStr) km/h 压出 \(leanStr)°，再低两度就得跟路边蚂蚁面基了。",
                "\(dirChar)弯干到 \(leanStr)° 时速还有 \(apexSpdStr)，地心引力当场申请加薪。",
                "以 \(apexSpdStr) km/h 甩出 \(leanStr)°，牛顿看了都想递张超速罚单。",
                "\(leanStr)° 贴地飞行配 \(apexSpdStr) km/h，这趟轮胎两侧的钱总算没白花。"
            ])
        } else if maxLean >= 30.0 {
            viralQuote = pick([
                "\(apexSpdStr) km/h 一把甩出 \(leanStr)° 发卡弯，胎肩终于不是全新未拆封了。",
                "以 \(apexSpdStr) km/h 压出 \(leanStr)° \(dirChar)弯，\(dirChar)手满胎是勋章，另一侧纯属用来调头。",
                "\(leanStr)° 折进弯心，弯速 \(apexSpdStr) km/h，主打一个把山路当自家客厅拐。",
                "以 \(apexSpdStr) km/h 干出 \(leanStr)° 倾角，连后视镜里的弯道线都替你捏把汗。",
                "区区 \(apexSpdStr) km/h 也能压出 \(leanStr)°，主打一个「慢但帅，低但稳」。"
            ])
        } else if peakBrake >= 0.50 || peakAccel >= 0.50 {
            if peakBrake >= peakAccel {
                viralQuote = pick([
                    "一脚 \(brakeStr) G 重刹把魂留在入弯前，前减震：你礼貌吗？",
                    "\(brakeStr) G 极限刹停，ABS 差点以为今天要加班。",
                    "重刹干到 \(brakeStr) G，头盔差点比人先一步冲过停止线。",
                    "入弯前一脚 \(brakeStr) G 稳稳按住，这刹车脚感，驾校教练看了都沉默。"
                ])
            } else {
                viralQuote = pick([
                    "\(accelStr) G 推背弹射，绿灯亮起 0.3 秒，后视镜已经清空。",
                    "一拧油门干出 \(accelStr) G，风还没反应过来，你已经换完二挡了。",
                    "\(accelStr) G 起步弹射，旁边的电瓶车以为自己挂了倒挡。",
                    "弹射飙到 \(accelStr) G，主打一个「红绿灯第一位绝不让贤」。"
                ])
            }
        } else if maxSpd >= 115.0 {
            viralQuote = pick([
                "拧到 \(maxSpdStr) km/h 撕开晚风，后视镜里只剩被甩远的城市尾灯。",
                "\(maxSpdStr) km/h 贴地巡航，风噪比老板的 59 秒语音好听多了。",
                "表显拉到 \(maxSpdStr) km/h，所有 KPI 和焦虑都在百公里之外吃灰。",
                "\(maxSpdStr) km/h 呼啸而过，导航语音还没播完，你已经过了下一个路口。",
                "干到 \(maxSpdStr) km/h，这一刻手机静音，只有引擎在跟心跳对拍。"
            ])
        } else if distKm >= 80.0 || elevGain >= 500.0 {
            viralQuote = pick([
                "一口气干了 \(distStr) km，屁股抗议了三次，油门一次没听。",
                "\(distStr) km 跑完油表见底，建议给坐垫颁个「年度劳模奖」。",
                "累计爬升 +\(elevStr) 米，把整座山甩在后视镜里当免费背景板。",
                "狂奔 \(distStr) km 爬升 +\(elevStr) 米，别人周末在刷手机，你在刷地球地图。"
            ])
        } else if hour >= 23 || hour < 5 {
            viralQuote = pick([
                "凌晨还在路上跑完 \(distStr) km，城市睡着了，你的引擎刚睡醒。",
                "夜深人静压完 \(totalCorners) 个弯，路灯一盏盏往后退，比心理咨询管用多了。"
            ])
        } else if maxLean >= 22.0 {
            viralQuote = pick([
                "以 \(apexSpdStr) km/h 顺滑切出 \(leanStr)° \(dirChar)弯，刚好把晚风切成两半。",
                "\(apexSpdStr) km/h 压出 \(leanStr)°，不拼命、不磨膝，但每个弯都像开了辅助线。",
                "轻轻松松 \(leanStr)° 配 \(apexSpdStr) km/h，属于交警看了点头、摩友看了点赞的程度。",
                "以 \(apexSpdStr) km/h 划出 \(leanStr)° 弧线，油门不大，情绪价值直接拉满。"
            ])
        } else if sSmooth >= 0.85 {
            viralQuote = pick([
                "丝滑度 \(smoothInt) 分，后座放杯冰美式跑完大概还剩八分满。",
                "丝滑 \(smoothInt) 分，油门给得像抹黄油，后座带猫都不会炸毛。",
                "控车丝滑 \(smoothInt) 分，这一趟平顺得像开了轨道巡航。",
                "\(smoothInt) 分丝滑拿捏，不猛轰不急刹，省下来的油够多喝两杯美式。"
            ])
        } else {
            viralQuote = pick([
                "均速 \(avgSpdStr) km/h 吹风摸鱼，不赶时间，只负责把烦恼留在尾气里。",
                "轻松溜达 \(distStr) km，车速不快，但快乐已经超速了。",
                "虽然只跑了 \(distStr) km，但戴上头盔的这 \(durStr)，世界彻底静音。",
                "不卷极速不卷倾角，今天主打一个「活着、骑着、吹着风」。"
            ])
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
            quote: viralQuote,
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
    var quoteOffset: Int = 0
    var showRegion: Bool = true

    private var summary: RiderPersonaSummary {
        RiderPersonaSummary.analyze(session: session, points: points, quoteOffset: quoteOffset, showRegion: showRegion)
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
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 26)
                .padding(.top, 8)

                // Secondary metrics: 2 balanced lines at prominent readable size
                Text(info.subMetrics)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.94))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                    .padding(.horizontal, 18)
                    .padding(.top, 7)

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
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .padding(.horizontal, 22)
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
    @AppStorage("mototrack.poster.showRegion") private var showRegionOnPoster: Bool = true
    @State private var avatarImage: UIImage?
    @State private var selectedPreset: PosterBackgroundPreset = .auto
    @State private var presetBackgroundImage: UIImage?
    @State private var customBgPhotoItem: PhotosPickerItem?
    @State private var customBgImage: UIImage?
    @State private var saveToastText: String?
    @State private var shareItem: TrackDetailView.ExportShareItem?
    @State private var quoteOffset: Int = 0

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
        let isRaining = (session.weather?.precipitationMm ?? 0) >= 0.2 || (session.weather?.badgeTitle.contains("雨") ?? false)
        let resourceName = selectedPreset.resolvedResourceName(
            date: session.startTime,
            elevRange: session.maxElevation - session.minElevation,
            leanPct: leanPct,
            maxEle: session.maxElevation,
            avgSpdKmh: session.averageSpeedKmh,
            isRaining: isRaining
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

                            HStack(spacing: 10) {
                                Text("长按左侧海报可存相册")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                cycleQuoteButton
                            }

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

                        HStack(spacing: 12) {
                            Text("长按海报可直接保存到相册")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            cycleQuoteButton
                        }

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
                routeColorMode: routeColorMode,
                quoteOffset: quoteOffset,
                showRegion: showRegionOnPoster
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
        // 1. Auto first
        presetChipButton(.auto)

        // 2. Custom photo picker immediately after Auto
        PhotosPicker(selection: $customBgPhotoItem, matching: .images) {
            Label("自定义图片", systemImage: "photo")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(customBgImage != nil ? Color.orange : Color.white.opacity(0.12), in: Capsule())
                .foregroundStyle(customBgImage != nil ? .black : .white)
        }

        // 3. Remaining scenic presets
        ForEach(PosterBackgroundPreset.allCases.filter { $0 != .auto }) { preset in
            presetChipButton(preset)
        }
    }

    private func presetChipButton(_ preset: PosterBackgroundPreset) -> some View {
        let isSelected = (customBgImage == nil && selectedPreset == preset)
        return Button {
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

    private var cycleQuoteButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                quoteOffset += 1
            }
        } label: {
            Label("换一句梗", systemImage: "sparkles")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.20), in: Capsule())
                .foregroundStyle(.orange)
        }
        .buttonStyle(.plain)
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
