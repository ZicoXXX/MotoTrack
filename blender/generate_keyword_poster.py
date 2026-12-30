"""
MotoTrack Enhanced GPX -> 9:16 Chinese Rider Persona & Keyword Poster (1080x1920).

Clean atmospheric aurora gradient (no tilted side text), prominent Rider Persona,
giant serif keyword, 5-dimension trait bars, whisper-faint GPX silhouette, and quote.
"""

from __future__ import annotations

import argparse
import datetime
import math
import os
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont, ImageOps

NS = {
    "g": "http://www.topografix.com/GPX/1/1",
    "m": "https://mototrack.local/gpx/1",
}


def load_cn_font(size: int, bold: bool = False, serif: bool = False):
    if serif:
        candidates = [
            r"C:\Windows\Fonts\STSONG.TTF",
            r"C:\Windows\Fonts\simsun.ttc",
            r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
        ]
    else:
        candidates = [
            r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
            r"C:\Windows\Fonts\simhei.ttf",
        ]
    for p in candidates:
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def haversine(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2.0 * r * math.asin(math.sqrt(a))


def parse_gpx(path: str, max_hacc: float = 35.0):
    root = ET.parse(path).getroot()
    pts_xml = root.findall(".//g:trkpt", NS)
    t0 = datetime.datetime.fromisoformat(pts_xml[0].find("g:time", NS).text.replace("Z", "+00:00"))
    pts = []
    for i, p in enumerate(pts_xml):
        ext = p.find("g:extensions", NS)
        hacc = float(ext.find("m:hAcc", NS).text)
        if i != 0 and i != len(pts_xml) - 1 and hacc > max_hacc:
            continue
        ts = datetime.datetime.fromisoformat(p.find("g:time", NS).text.replace("Z", "+00:00"))
        pts.append(
            {
                "lat": float(p.attrib["lat"]),
                "lon": float(p.attrib["lon"]),
                "ele": float(p.find("g:ele", NS).text),
                "ts": ts,
                "t": (ts - t0).total_seconds(),
                "spd_kmh": float(ext.find("m:speed", NS).text) * 3.6,
                "roll": float(ext.find("m:roll", NS).text),
                "g_lat": float(ext.find("m:gLat", NS).text),
                "g_lon": float(ext.find("m:gLon", NS).text),
            }
        )
    return pts, t0


def count_corner_events(pts, side: str, threshold_deg: float = 8.0):
    count = 0
    in_ev = False
    for p in pts:
        cond = (p["roll"] <= -threshold_deg) if side == "left" else (p["roll"] >= threshold_deg)
        if cond and not in_ev:
            count += 1
            in_ev = True
        elif not cond:
            in_ev = False
    return count


def compute_persona(pts):
    dist_m = 0.0
    elev_gain = 0.0
    for i in range(1, len(pts)):
        d = haversine(pts[i - 1]["lat"], pts[i - 1]["lon"], pts[i]["lat"], pts[i]["lon"])
        if d < 500:
            dist_m += d
        de = pts[i]["ele"] - pts[i - 1]["ele"]
        if 0.1 < de < 50:
            elev_gain += de
    dist_km = dist_m / 1000.0
    dur_s = max(0.0, pts[-1]["t"] - pts[0]["t"])
    mm, ss = divmod(int(dur_s), 60)
    dur_str = f"{mm:02d}:{ss:02d}"
    max_spd = max(p["spd_kmh"] for p in pts)
    max_left = abs(min(0.0, min(p["roll"] for p in pts)))
    max_right = max(0.0, max(p["roll"] for p in pts))
    max_lean = max(max_left, max_right)
    peak_g = max(math.hypot(p["g_lat"], p["g_lon"]) for p in pts)
    roll_deltas = [abs(pts[i]["roll"] - pts[i - 1]["roll"]) for i in range(1, len(pts))]
    avg_roll_delta = sum(roll_deltas) / max(1, len(roll_deltas))

    left_corners = count_corner_events(pts, "left", 8.0)
    right_corners = count_corner_events(pts, "right", 8.0)
    left_secs = sum(1 for p in pts if p["roll"] <= -8.0)
    right_secs = sum(1 for p in pts if p["roll"] >= 8.0)
    lean_pct = int(round(((left_secs + right_secs) / max(1, len(pts))) * 100))

    # 5-dimension normalized scores (0.15 .. 1.0)
    s_lean = min(1.0, max(0.15, max_lean / 40.0))
    s_burst = min(1.0, max(0.15, peak_g / 0.60))
    s_speed = min(1.0, max(0.15, max_spd / 90.0))
    s_endure = min(1.0, max(0.15, dist_km / 20.0))
    s_smooth = min(1.0, max(0.20, 1.0 - (avg_roll_delta / 12.0)))

    if max_left - max_right >= 6.0:
        persona = "左弯偏执狂"
        keyword = "左弯"
        corner_count, lean_secs = left_corners, left_secs
        desc = "明显偏爱左侧攻弯，入弯果断、出弯节奏利落，\n属于典型「弯道优先」的感官派骑手。"
        quote = "左手满胎是勋章，右侧只是用来调头的。"
        hero_metrics = [("最大左倾", f"{max_left:.1f}°"), ("弯道占比", f"{lean_pct}%"), ("峰值 G 值", f"{peak_g:.2f} G")]
        sub_metrics = f"右倾 {max_right:.1f}°  ·  极速 {max_spd:.1f} km/h  ·  距离 {dist_km:.2f} km  ·  时长 {dur_str}  ·  爬升 +{elev_gain:.0f} m"
    elif max_right - max_left >= 6.0:
        persona = "右弯收藏家"
        keyword = "右弯"
        corner_count, lean_secs = right_corners, right_secs
        desc = "右侧压弯更具攻击性，重心转换干脆，\n一遇到右弯就会不自觉打开油门。"
        quote = "右弯贴地的瞬间，整条山路都在让位。"
        hero_metrics = [("最大右倾", f"{max_right:.1f}°"), ("弯道占比", f"{lean_pct}%"), ("峰值 G 值", f"{peak_g:.2f} G")]
        sub_metrics = f"左倾 {max_left:.1f}°  ·  极速 {max_spd:.1f} km/h  ·  距离 {dist_km:.2f} km  ·  时长 {dur_str}  ·  爬升 +{elev_gain:.0f} m"
    elif max_lean >= 35.0:
        persona = "贴地飞行家"
        keyword = "压弯"
        corner_count, lean_secs = left_corners + right_corners, left_secs + right_secs
        desc = "左右倾角均衡且激进，直线只是过渡，\n真正让你兴奋的是弯心那一刻。"
        quote = "直线只是两个弯道之间的缓冲带。"
        hero_metrics = [("最大压弯", f"{max_lean:.1f}°"), ("峰值 G 值", f"{peak_g:.2f} G"), ("最高速度", f"{max_spd:.1f} km/h")]
        sub_metrics = f"左 {max_left:.1f}° / 右 {max_right:.1f}°  ·  距离 {dist_km:.2f} km  ·  时长 {dur_str}  ·  爬升 +{elev_gain:.0f} m"
    elif peak_g >= 0.45:
        persona = "弹射指挥官"
        keyword = "爆发"
        corner_count, lean_secs = left_corners + right_corners, left_secs + right_secs
        desc = "加减速 G 值突出，油门与刹车切换果断，\n追求每一次起步与出弯的推背感。"
        quote = "绿灯亮起的 0.3 秒，你已经把后视镜清空了。"
        hero_metrics = [("峰值 G 值", f"{peak_g:.2f} G"), ("最高速度", f"{max_spd:.1f} km/h"), ("最大压弯", f"{max_lean:.1f}°")]
        sub_metrics = f"距离 {dist_km:.2f} km  ·  时长 {dur_str}  ·  左 {max_left:.1f}° / 右 {max_right:.1f}°  ·  爬升 +{elev_gain:.0f} m"
    elif dist_km >= 15.0 or dur_s >= 1800:
        persona = "万里孤独客"
        keyword = "远行"
        corner_count, lean_secs = left_corners + right_corners, left_secs + right_secs
        desc = "擅长长距离续航与稳定控节奏，\n相比短途冲刺，你更享受一直向前。"
        quote = "油表见底前，你不想听任何城市的回音。"
        hero_metrics = [("骑行距离", f"{dist_km:.2f} km"), ("驾驶时长", dur_str), ("累计爬升", f"+{elev_gain:.0f} m")]
        sub_metrics = f"极速 {max_spd:.1f} km/h  ·  左 {max_left:.1f}° / 右 {max_right:.1f}°  ·  峰值 {peak_g:.2f} G"
    else:
        persona = "风系漫游者"
        keyword = "巡航"
        corner_count, lean_secs = left_corners + right_corners, left_secs + right_secs
        desc = "节奏松弛、控车丝滑，不追求极速与极限，\n更享受风声与路面起伏本身。"
        quote = "不赶时间，只负责吹风和看路灯。"
        hero_metrics = [("驾驶时长", dur_str), ("骑行距离", f"{dist_km:.2f} km"), ("最高速度", f"{max_spd:.1f} km/h")]
        sub_metrics = f"左倾 {max_left:.1f}°  ·  右倾 {max_right:.1f}°  ·  峰值 {peak_g:.2f} G  ·  爬升 +{elev_gain:.0f} m"

    return {
        "persona": persona,
        "keyword": keyword,
        "corner_count": corner_count,
        "lean_secs": lean_secs,
        "max_left": max_left,
        "max_right": max_right,
        "max_spd": max_spd,
        "dist_km": dist_km,
        "dur_str": dur_str,
        "elev_gain": elev_gain,
        "peak_g": peak_g,
        "hero_metrics": hero_metrics,
        "sub_metrics": sub_metrics,
        "desc": desc,
        "quote": quote,
        "traits": [
            ("压弯", s_lean),
            ("爆发", s_burst),
            ("极速", s_speed),
            ("远行", s_endure),
            ("丝滑", s_smooth),
        ],
    }


def add_grain(img: Image.Image, strength: int = 20) -> Image.Image:
    w, h = img.size
    noise = Image.effect_noise((w // 2, h // 2), strength).resize((w, h), Image.Resampling.BILINEAR).convert("L")
    overlay = Image.merge("RGB", (noise, noise, noise))
    return Image.blend(img.convert("RGB"), overlay, 0.04)


def draw_route_gold(canvas: Image.Image, pts, box, gold_style: bool = False):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    lat0 = sum(p["lat"] for p in pts) / len(pts)
    cos_lat = math.cos(math.radians(lat0))
    xs = [p["lon"] * cos_lat for p in pts]
    ys = [p["lat"] for p in pts]
    dx = max(max(xs) - min(xs), 1e-6)
    dy = max(max(ys) - min(ys), 1e-6)
    scale = min(w / dx, h / dy)
    ox = x0 + (w - dx * scale) * 0.5
    oy = y0 + (h - dy * scale) * 0.5
    coords = [(ox + (xs[i] - min(xs)) * scale, oy + (max(ys) - ys[i]) * scale) for i in range(len(pts))]

    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    if gold_style:
        # Soft amber glow inspired by classic circuit map overlays
        glow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow)
        gd.line(coords, fill=(255, 178, 42, 165), width=16, joint="curve")
        glow = glow.filter(ImageFilter.GaussianBlur(radius=10))
        canvas.alpha_composite(glow)
        ld.line(coords, fill=(255, 198, 58, 245), width=7, joint="curve")
        # Crisp hollow start/end dot
        sx, sy = coords[0]
        ld.ellipse([sx - 8, sy - 8, sx + 8, sy + 8], fill=(255, 255, 255, 255), outline=(24, 24, 24, 220), width=2)
    else:
        ld.line(coords, fill=(255, 245, 240, 44), width=5, joint="curve")
        layer = layer.filter(ImageFilter.GaussianBlur(radius=1.0))
    canvas.alpha_composite(layer)


def draw_centered_text(d, W, y, text, font, fill):
    bb = d.textbbox((0, 0), text, font=font)
    tw = bb[2] - bb[0]
    d.text(((W - tw) / 2, y), text, font=font, fill=fill)
    return bb[3] - bb[1]


PRESETS_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "backgrounds")

PRESET_FILES = {
    "dawn": "dawn.jpg",
    "morning": "morning.jpg",
    "noon": "noon.jpg",
    "afternoon": "afternoon.jpg",
    "dusk": "mountain_dusk.jpg",
    "sunset": "sunset.jpg",
    "night": "night.jpg",
    "midnight": "midnight.jpg",
    "mountain": "mountain_dusk.jpg",
    "city": "city.jpg",
    "coast": "coast.jpg",
}


def pick_auto_preset(pts, t0_utc) -> str:
    """First-principles auto selector from local ride hour + elevation/lean."""
    local_h = (t0_utc + datetime.timedelta(hours=8)).hour + (t0_utc.minute / 60.0)
    eles = [p["ele"] for p in pts]
    ele_range = max(eles) - min(eles)
    lean_pct = sum(1 for p in pts if abs(p["roll"]) >= 12.0) / max(1, len(pts))

    # Strong terrain signal overrides time-of-day during daytime
    if 7.5 <= local_h < 17.5:
        if ele_range >= 25.0 or lean_pct >= 0.16:
            return "mountain"
        avg_spd = sum(p["spd_kmh"] for p in pts) / max(1, len(pts))
        if max(eles) < 15.0 and avg_spd >= 35.0:
            return "coast"

    if 5.0 <= local_h < 7.5:
        return "dawn"
    if 7.5 <= local_h < 11.0:
        return "morning"
    if 11.0 <= local_h < 14.5:
        return "noon"
    if 14.5 <= local_h < 17.0:
        return "afternoon"
    if 17.0 <= local_h < 18.5:
        return "dusk"
    if 18.5 <= local_h < 19.5:
        return "sunset"
    if 19.5 <= local_h < 24.0:
        return "night"
    return "midnight"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--gpx", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--bg-photo", default="", help="Optional custom photo path (overrides --preset)")
    p.add_argument("--preset", default="auto", choices=["auto"] + list(PRESET_FILES.keys()), help="Preset background style")
    p.add_argument("--user-name", default="", help="Rider display name shown top-right & footer")
    p.add_argument("--avatar", default="", help="Optional circular avatar image path")
    args = p.parse_args()

    pts, t0 = parse_gpx(args.gpx)
    info = compute_persona(pts)

    chosen_preset = args.preset
    bg_path = args.bg_photo
    if not bg_path:
        if chosen_preset == "auto":
            chosen_preset = pick_auto_preset(pts, t0)
        candidate = os.path.join(PRESETS_DIR, PRESET_FILES.get(chosen_preset, "mountain_dusk.jpg"))
        if os.path.exists(candidate):
            bg_path = candidate
    print(f"[Preset] Using: {chosen_preset} -> {bg_path or 'procedural gradient'}")

    W, H = 1080, 1920  # 9:16 vertical full-screen
    has_photo = bool(bg_path and os.path.exists(bg_path))
    if has_photo:
        bg_photo = ImageOps.fit(Image.open(bg_path).convert("RGB"), (W, H), Image.Resampling.LANCZOS)
        bg_photo = ImageEnhance.Color(bg_photo).enhance(0.82)
        bg_photo = ImageEnhance.Brightness(bg_photo).enhance(0.58)
        bg_photo = ImageEnhance.Contrast(bg_photo).enhance(1.08)
        img = bg_photo.convert("RGBA")
        # Soft moody dusk vignette top & bottom for effortless typography legibility
        vig = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        vd = ImageDraw.Draw(vig)
        for y in range(420):
            vd.line([(0, y), (W, y)], fill=(8, 12, 14, int(145 * (1.0 - y / 420.0))))
        for i in range(980):
            y = H - 980 + i
            vd.line([(0, y), (W, y)], fill=(8, 12, 14, int(185 * (i / 980.0))))
        img.alpha_composite(vig)
    else:
        img = Image.new("RGBA", (W, H), (22, 18, 42, 255))
        bg_d = ImageDraw.Draw(img)
        for y in range(H):
            u = y / H
            r = int(22 + 34 * (1 - abs(u - 0.42) * 1.55))
            g = int(18 + 18 * (1 - u))
            b = int(46 + 40 * (1 - abs(u - 0.34) * 1.35))
            bg_d.line([(0, y), (W, y)], fill=(max(0, r), max(0, g), max(0, b), 255))

        # Lush atmospheric radial aura blobs (clean, uncluttered)
        aura = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ad = ImageDraw.Draw(aura)
        ad.ellipse([-140, 260, 780, 1300], fill=(218, 86, 138, 128))   # rose-magenta
        ad.ellipse([320, 340, 1220, 1260], fill=(255, 118, 56, 122))  # sunset amber
        ad.ellipse([140, 680, 960, 1520], fill=(116, 88, 255, 96))    # twilight violet
        ad.ellipse([240, 480, 840, 1080], fill=(255, 224, 210, 66))   # soft peach core
        aura = aura.filter(ImageFilter.GaussianBlur(radius=135))
        img.alpha_composite(aura)

    # Real GPX route placed cleanly between header and giant keyword (zero overlap)
    route_box = (210, 230, W - 210, 540) if has_photo else (190, 150, W - 190, 650)
    draw_route_gold(img, pts, route_box, gold_style=has_photo)

    f_eyebrow = load_cn_font(28, bold=False)
    f_date = load_cn_font(22, bold=False)
    f_persona_lbl = load_cn_font(24, bold=False)
    f_persona = load_cn_font(56, bold=True)
    f_kw = load_cn_font(220 if has_photo else 260, bold=True, serif=True)
    f_count = load_cn_font(44, bold=True)
    f_stat = load_cn_font(24, bold=False)
    f_desc = load_cn_font(28, bold=False)
    f_trait = load_cn_font(22, bold=True)
    f_quote = load_cn_font(28, bold=False)
    f_tiny = load_cn_font(20, bold=False)

    d = ImageDraw.Draw(img)
    local_date = (t0 + datetime.timedelta(hours=8)).strftime("2026年12月30日 · 15:28")

    # Top-right user avatar + name pill (when provided)
    user_name = args.user_name.strip()
    if user_name:
        f_un = load_cn_font(22, bold=True)
        ub = d.textbbox((0, 0), user_name, font=f_un)
        uw = ub[2] - ub[0]
        av_size = 44
        pill_w = av_size + 14 + uw + 24
        px1 = W - 54
        px0 = px1 - pill_w
        py0 = 64
        pill_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        pd = ImageDraw.Draw(pill_layer)
        pd.rounded_rectangle([px0, py0, px1, py0 + 58], radius=29, fill=(14, 18, 22, 168), outline=(255, 240, 230, 72), width=2)
        img.alpha_composite(pill_layer)

        # Circular avatar or initial badge
        ax, ay = px0 + 8, py0 + 7
        if args.avatar and os.path.exists(args.avatar):
            av_img = ImageOps.fit(Image.open(args.avatar).convert("RGBA"), (av_size, av_size), Image.Resampling.LANCZOS)
        else:
            av_img = Image.new("RGBA", (av_size, av_size), (255, 164, 52, 255))
            avd = ImageDraw.Draw(av_img)
            init_ch = user_name[0].upper()
            ib = avd.textbbox((0, 0), init_ch, font=load_cn_font(22, bold=True))
            avd.text(((av_size - (ib[2] - ib[0])) / 2, (av_size - (ib[3] - ib[1])) / 2 - 2), init_ch, font=load_cn_font(22, bold=True), fill=(20, 20, 20, 255))
        mask = Image.new("L", (av_size, av_size), 0)
        ImageDraw.Draw(mask).ellipse([0, 0, av_size - 1, av_size - 1], fill=255)
        img.paste(av_img, (ax, ay), mask)

        d = ImageDraw.Draw(img)
        d.text((ax + av_size + 12, py0 + 14), user_name, font=f_un, fill=(255, 250, 246, 242))

    draw_centered_text(d, W, 132 if has_photo else 178, "你的本趟骑行关键词", f_eyebrow, (255, 246, 242, 230))
    draw_centered_text(d, W, 178 if has_photo else 226, local_date, f_date, (255, 228, 218, 180))

    # Giant serif keyword with soft glow
    kw_glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    kgd = ImageDraw.Draw(kw_glow)
    kb = kgd.textbbox((0, 0), info["keyword"], font=f_kw)
    kw_w = kb[2] - kb[0]
    kx, ky = (W - kw_w) / 2, 540 if has_photo else 360
    kgd.text((kx, ky), info["keyword"], font=f_kw, fill=(255, 218, 198, 175))
    kw_glow = kw_glow.filter(ImageFilter.GaussianBlur(radius=24))
    img.alpha_composite(kw_glow)
    d = ImageDraw.Draw(img)
    d.text((kx, ky), info["keyword"], font=f_kw, fill=(255, 255, 255, 252))

    # Persona-emphasized hero metrics (3 columns) directly below keyword
    y_shift = 138 if has_photo else 0
    draw_centered_text(d, W, 692 + y_shift, f"{info['corner_count']} 个弯  ·  {info['lean_secs']} 秒压弯", load_cn_font(38, bold=True), (255, 248, 244, 242))

    # 3 emphasized hero metrics chosen specifically for this persona
    col_w = (W - 216) // 3
    f_hm_val = load_cn_font(44, bold=True)
    f_hm_lbl = load_cn_font(20, bold=False)
    for idx, (mlbl, mval) in enumerate(info["hero_metrics"]):
        cx = 108 + idx * col_w + col_w / 2
        lb = d.textbbox((0, 0), mlbl, font=f_hm_lbl)
        vb = d.textbbox((0, 0), mval, font=f_hm_val)
        d.text((cx - (lb[2] - lb[0]) / 2, 764 + y_shift), mlbl, font=f_hm_lbl, fill=(255, 200, 158, 218))
        d.text((cx - (vb[2] - vb[0]) / 2, 796 + y_shift), mval, font=f_hm_val, fill=(255, 255, 255, 250))

    # Softly understated secondary telemetry line (complete data, zero clutter)
    draw_centered_text(d, W, 868 + y_shift, info["sub_metrics"], load_cn_font(19, bold=False), (255, 228, 218, 175))

    # Rider Persona translucent pill card
    c_shift = 110 if has_photo else 0
    card_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cd = ImageDraw.Draw(card_layer)
    cd.rounded_rectangle([108, 946 + c_shift, W - 108, 1554 + c_shift], radius=36, fill=(14, 18, 20, 158), outline=(255, 235, 225, 62), width=2)
    img.alpha_composite(card_layer)

    d = ImageDraw.Draw(img)
    draw_centered_text(d, W, 990 + c_shift, "骑手人格", f_persona_lbl, (255, 198, 108, 238))
    draw_centered_text(d, W, 1030 + c_shift, f"「{info['persona']}」", f_persona, (255, 255, 255, 250))

    # Short personality analysis (2 lines)
    lines = info["desc"].split("\n")
    for idx, line in enumerate(lines):
        draw_centered_text(d, W, 1124 + c_shift + idx * 44, line, f_desc, (242, 238, 234, 230))

    # Hairline separator
    d.line([(178, 1240 + c_shift), (W - 178, 1240 + c_shift)], fill=(255, 240, 235, 48), width=1)

    # 5-dimension personality bars
    bx0, bx1 = 264, W - 186
    bar_w = bx1 - bx0
    bar_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bar_layer)
    for i, (label, score) in enumerate(info["traits"]):
        ry = 1278 + c_shift + i * 50
        d.text((178, ry - 8), label, font=f_trait, fill=(255, 236, 228, 222))
        bd.rounded_rectangle([bx0, ry + 2, bx1, ry + 14], radius=6, fill=(255, 255, 255, 38))
        fw = int(bar_w * score)
        fill_col = (255, 186, 62, 242) if score >= 0.72 else (255, 245, 240, 200)
        bd.rounded_rectangle([bx0, ry + 2, bx0 + fw, ry + 14], radius=6, fill=fill_col)
    img.alpha_composite(bar_layer)

    d = ImageDraw.Draw(img)
    for i, (_, score) in enumerate(info["traits"]):
        ry = 1278 + c_shift + i * 50
        d.text((bx1 + 16, ry - 9), f"{int(round(score * 100))}", font=load_cn_font(20, bold=False), fill=(255, 228, 218, 205))

    # Bottom quote & watermark
    footer_txt = f"{user_name}的骑行记忆" if user_name else "MotoTrack · 骑行记忆"
    draw_centered_text(d, W, 1718 if has_photo else 1662, info["quote"], f_quote, (255, 245, 240, 230))
    draw_centered_text(d, W, 1796 if has_photo else 1756, footer_txt, f_tiny, (255, 228, 218, 175))

    out_img = add_grain(img.convert("RGB"), strength=18)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    out_img.save(args.out, quality=95)
    print(f"[Persona 9:16 Poster] Saved -> {args.out} ({info['persona']})")


if __name__ == "__main__":
    main()
