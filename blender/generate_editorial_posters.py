"""
MotoTrack Enhanced GPX -> Magazine-Grade Editorial Social Posters (3:4, 1080x1440).

Outputs:
  1. Paper / Minimal Gallery style (warm off-white + subtle grain + zero boxes + hairline dividers)
  2. Film / Moody Dark style (supports --photo to blend over any real motorcycle photograph)
"""

from __future__ import annotations

import argparse
import datetime
import math
import os
import random
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont, ImageOps

NS = {
    "g": "http://www.topografix.com/GPX/1/1",
    "m": "https://mototrack.local/gpx/1",
}


def load_font(size: int, bold: bool = False, mono: bool = False):
    if mono:
        candidates = [
            r"C:\Windows\Fonts\consolab.ttf" if bold else r"C:\Windows\Fonts\consola.ttf",
            r"C:\Windows\Fonts\seguisb.ttf" if bold else r"C:\Windows\Fonts\segoeui.ttf",
        ]
    else:
        candidates = [
            r"C:\Windows\Fonts\segoeuib.ttf" if bold else r"C:\Windows\Fonts\segoeui.ttf",
            r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
            r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
        ]
    for path in candidates:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def load_cn_font(size: int, bold: bool = False):
    for p in ([r"C:\Windows\Fonts\msyhbd.ttc", r"C:\Windows\Fonts\msyh.ttc"] if bold else [r"C:\Windows\Fonts\msyh.ttc"]):
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return load_font(size, bold=bold)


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
        t = (datetime.datetime.fromisoformat(p.find("g:time", NS).text.replace("Z", "+00:00")) - t0).total_seconds()
        g_lat = float(ext.find("m:gLat", NS).text)
        g_lon = float(ext.find("m:gLon", NS).text)
        pts.append(
            {
                "lat": float(p.attrib["lat"]),
                "lon": float(p.attrib["lon"]),
                "ele": float(p.find("g:ele", NS).text),
                "t": t,
                "spd_kmh": float(ext.find("m:speed", NS).text) * 3.6,
                "roll": float(ext.find("m:roll", NS).text),
                "g_mag": math.hypot(g_lat, g_lon),
            }
        )
    # Smooth XY lightly for razor-clean editorial linework
    sm = []
    n = len(pts)
    for i in range(n):
        c = dict(pts[i])
        if 0 < i < n - 1:
            c["lat"] = pts[i - 1]["lat"] * 0.22 + pts[i]["lat"] * 0.56 + pts[i + 1]["lat"] * 0.22
            c["lon"] = pts[i - 1]["lon"] * 0.22 + pts[i]["lon"] * 0.56 + pts[i + 1]["lon"] * 0.22
        sm.append(c)
    return sm, t0


def compute_stats(pts):
    dist = 0.0
    elev_gain = 0.0
    for i in range(1, len(pts)):
        d = haversine(pts[i - 1]["lat"], pts[i - 1]["lon"], pts[i]["lat"], pts[i]["lon"])
        if d < 500:
            dist += d
        de = pts[i]["ele"] - pts[i - 1]["ele"]
        if 0.1 < de < 50:
            elev_gain += de
    dur = max(0.0, pts[-1]["t"] - pts[0]["t"])
    max_spd = max(p["spd_kmh"] for p in pts)
    max_left = abs(min(0.0, min(p["roll"] for p in pts)))
    max_right = max(0.0, max(p["roll"] for p in pts))
    peak_idx = max(range(len(pts)), key=lambda i: abs(pts[i]["roll"]))
    peak_side = "LEFT" if pts[peak_idx]["roll"] < 0 else "RIGHT"
    peak_g = max(p["g_mag"] for p in pts)
    lat0, lon0 = pts[0]["lat"], pts[0]["lon"]
    lat_h = "N" if lat0 >= 0 else "S"
    lon_h = "E" if lon0 >= 0 else "W"
    coord_str = f"{abs(lat0):.4f}° {lat_h}  ·  {abs(lon0):.4f}° {lon_h}"
    return {
        "dist_km": dist / 1000.0,
        "dur_s": dur,
        "max_spd": max_spd,
        "elev_gain": elev_gain,
        "max_left": max_left,
        "max_right": max_right,
        "max_lean": max(max_left, max_right),
        "peak_side": peak_side,
        "peak_idx": peak_idx,
        "peak_g": peak_g,
        "coord": coord_str,
    }


def add_grain(img: Image.Image, strength: int = 8) -> Image.Image:
    w, h = img.size
    noise = Image.effect_noise((w // 2, h // 2), strength).resize((w, h), Image.Resampling.BILINEAR).convert("L")
    base = img.convert("RGB")
    overlay = Image.merge("RGB", (noise, noise, noise))
    return Image.blend(base, overlay, 0.045)


def project_route(pts, box):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    lat0 = sum(p["lat"] for p in pts) / len(pts)
    cos_lat = math.cos(math.radians(lat0))
    xs = [p["lon"] * cos_lat for p in pts]
    ys = [p["lat"] for p in pts]
    min_x, max_x = min(xs), max(xs)
    min_y, max_y = min(ys), max(ys)
    dx = max(max_x - min_x, 1e-6)
    dy = max(max_y - min_y, 1e-6)
    scale = min(w / dx, h / dy)
    ox = x0 + (w - dx * scale) * 0.5
    oy = y0 + (h - dy * scale) * 0.5
    return [(ox + (xs[i] - min_x) * scale, oy + (max_y - ys[i]) * scale) for i in range(len(pts))]


def draw_route_editorial(canvas: Image.Image, pts, coords, line_col, accent_col, bg_col, width=7, apex_idx=0):
    d = ImageDraw.Draw(canvas)
    # Main crisp route line
    d.line(coords, fill=line_col, width=width, joint="curve")

    # Highlight the peak-lean corner arc segment in accent color
    s_i = max(1, apex_idx - 5)
    e_i = min(len(coords), apex_idx + 6)
    if e_i - s_i >= 2:
        d.line(coords[s_i:e_i], fill=accent_col, width=width + 3, joint="curve")

    # Hollow minimalist start circle
    sx, sy = coords[0]
    d.ellipse([sx - 9, sy - 9, sx + 9, sy + 9], fill=bg_col, outline=line_col, width=3)

    # Solid end dot
    ex, ey = coords[-1]
    d.ellipse([ex - 6, ey - 6, ex + 6, ey + 6], fill=line_col)

    # Apex marker dot
    ax, ay = coords[apex_idx]
    d.ellipse([ax - 10, ay - 10, ax + 10, ay + 10], fill=accent_col, outline=bg_col, width=3)
    return (ax, ay)


def make_paper_poster(pts, stats, t0, out_path: str):
    W, H = 1080, 1440
    bg = (244, 241, 234)  # Warm archival gallery paper
    ink = (22, 24, 28)
    muted = (118, 118, 112)
    rule = (212, 207, 198)
    accent = (218, 68, 28)  # Burnt vermilion

    img = Image.new("RGB", (W, H), bg)
    d = ImageDraw.Draw(img)

    f_eyebrow = load_font(20, bold=True, mono=True)
    f_title = load_cn_font(34, bold=True)
    f_mono = load_font(19, bold=False, mono=True)
    f_hero = load_font(132, bold=True)
    f_hero_sub = load_font(20, bold=True, mono=True)
    f_stat = load_font(42, bold=True)
    f_lbl = load_font(17, bold=True, mono=True)

    pad = 80
    # Top editorial hairline header
    local_dt = (t0 + datetime.timedelta(hours=8)).strftime("%Y.%m.%d  /  %H:%M")
    d.text((pad, 68), "MOTOTRACK  —  RIDE LOG 01", font=f_eyebrow, fill=ink)
    dt_bb = d.textbbox((0, 0), local_dt, font=f_mono)
    d.text((W - pad - (dt_bb[2] - dt_bb[0]), 69), local_dt, font=f_mono, fill=muted)
    d.line([(pad, 110), (W - pad, 110)], fill=ink, width=2)

    d.text((pad, 130), stats["coord"], font=f_mono, fill=muted)
    tag = "左弯偏执狂" if stats["max_left"] - stats["max_right"] >= 6 else "山路巡航"
    tb = d.textbbox((0, 0), tag, font=load_cn_font(20, bold=True))
    d.text((W - pad - (tb[2] - tb[0]), 126), tag, font=load_cn_font(20, bold=True), fill=accent)

    # Centerpiece route with generous whitespace
    coords = project_route(pts, (pad + 55, 225, W - pad - 55, 860))
    ax, ay = draw_route_editorial(img, pts, coords, line_col=ink, accent_col=accent, bg_col=bg, width=7, apex_idx=stats["peak_idx"])
    # Subtle callout tucked cleanly below the apex into open paper space
    d.line([(ax + 8, ay + 12), (ax + 40, ay + 54)], fill=accent, width=2)
    d.text((ax + 46, ay + 44), f"APEX {stats['max_lean']:.1f}°", font=f_eyebrow, fill=accent)

    # Whisper-thin elevation silhouette above divider
    ey_base = 992
    eles = [p["ele"] for p in pts]
    emin, emax = min(eles), max(eles)
    espan = max(emax - emin, 1.0)
    ep = []
    for i, e in enumerate(eles):
        x = pad + (i / max(1, len(eles) - 1)) * (W - pad * 2)
        y = ey_base - ((e - emin) / espan) * 44
        ep.append((x, y))
    d.line(ep, fill=(140, 136, 128), width=2)
    d.text((pad, ey_base - 66), f"ELEVATION PROFILE  +{stats['elev_gain']:.0f}M", font=f_lbl, fill=muted)

    d.line([(pad, 1022), (W - pad, 1022)], fill=rule, width=2)

    # Giant Hero Flex Stat: MAX LEAN ANGLE
    d.text((pad, 1048), f"MAX LEAN  ·  {stats['peak_side']}", font=f_hero_sub, fill=accent)
    lean_txt = f"{stats['max_lean']:.1f}°"
    d.text((pad - 4, 1072), lean_txt, font=f_hero, fill=ink)

    # Right column clean stacked metadata next to hero stat
    mm, ss = divmod(int(stats["dur_s"]), 60)
    rx = W - pad - 250
    stack = [
        ("DISTANCE", f"{stats['dist_km']:.2f} km"),
        ("TOP SPEED", f"{stats['max_spd']:.1f} km/h"),
        ("DURATION", f"{mm:02d}:{ss:02d}"),
    ]
    for i, (k, v) in enumerate(stack):
        sy = 1054 + i * 68
        d.text((rx, sy), k, font=f_lbl, fill=muted)
        d.text((rx, sy + 20), v, font=load_font(30, bold=True), fill=ink)

    # Bottom hairline footer
    d.line([(pad, 1296), (W - pad, 1296)], fill=rule, width=2)
    foot_items = [
        ("LEFT MAX", f"{stats['max_left']:.1f}°"),
        ("RIGHT MAX", f"{stats['max_right']:.1f}°"),
        ("PEAK G", f"{stats['peak_g']:.2f} G"),
    ]
    col_w = (W - pad * 2) // 3
    for i, (k, v) in enumerate(foot_items):
        fx = pad + i * col_w
        d.text((fx, 1322), k, font=f_lbl, fill=muted)
        d.text((fx, 1348), v, font=f_stat, fill=ink)

    img = add_grain(img, strength=20)
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    img.save(out_path, quality=95)
    print(f"[Editorial Paper] Saved -> {out_path}")


def make_film_poster(pts, stats, t0, out_path: str, photo_path: str = ""):
    W, H = 1080, 1440
    accent = (255, 118, 42)
    white = (246, 246, 244)
    muted = (176, 180, 186)

    if photo_path and os.path.exists(photo_path):
        bg_img = ImageOps.fit(Image.open(photo_path).convert("RGB"), (W, H), Image.Resampling.LANCZOS)
        bg_img = ImageEnhance.Color(bg_img).enhance(0.72)
        bg_img = ImageEnhance.Brightness(bg_img).enhance(0.76)
        img = bg_img.convert("RGBA")
        # Moody film vignette top & bottom for effortless legibility
        vig = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        vd = ImageDraw.Draw(vig)
        for y in range(280):
            vd.line([(0, y), (W, y)], fill=(8, 10, 14, int(175 * (1 - y / 280))))
        for i in range(620):
            y = H - 620 + i
            vd.line([(0, y), (W, y)], fill=(8, 10, 14, int(215 * (i / 620))))
        img.alpha_composite(vig)
    else:
        img = Image.new("RGBA", (W, H), (14, 16, 20, 255))
        d0 = ImageDraw.Draw(img)
        for y in range(H):
            u = y / H
            c = int(13 + 12 * math.sin(u * math.pi))
            d0.line([(0, y), (W, y)], fill=(c, c + 2, c + 6, 255))

    pad = 80
    d = ImageDraw.Draw(img)
    f_eyebrow = load_font(20, bold=True, mono=True)
    f_mono = load_font(19, bold=False, mono=True)
    f_hero = load_font(128, bold=True)
    f_stat = load_font(38, bold=True)
    f_lbl = load_font(16, bold=True, mono=True)

    # Top minimal floating header (zero card boxes!)
    local_dt = (t0 + datetime.timedelta(hours=8)).strftime("%Y.%m.%d  %H:%M")
    d.text((pad, 72), "MOTOTRACK // ON THE ROAD", font=f_eyebrow, fill=white)
    d.text((pad, 104), f"{local_dt}   {stats['coord']}", font=f_mono, fill=muted)

    # Floating minimalist white route with one burnt-orange apex accent
    route_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rd = ImageDraw.Draw(route_layer)
    coords = project_route(pts, (pad + 70, 255, W - pad - 70, 875))
    rd.line(coords, fill=(246, 246, 244, 215), width=6, joint="curve")
    s_i = max(1, stats["peak_idx"] - 5)
    e_i = min(len(coords), stats["peak_idx"] + 6)
    rd.line(coords[s_i:e_i], fill=(255, 118, 42, 255), width=9, joint="curve")
    sx, sy = coords[0]
    rd.ellipse([sx - 8, sy - 8, sx + 8, sy + 8], fill=(14, 16, 20, 220), outline=(255, 255, 255, 240), width=3)
    ax, ay = coords[stats["peak_idx"]]
    rd.ellipse([ax - 9, ay - 9, ax + 9, ay + 9], fill=(255, 118, 42, 255), outline=(255, 255, 255, 240), width=2)
    img.alpha_composite(route_layer)

    # Subtle bottom-left floating apex title + huge clean number
    d = ImageDraw.Draw(img)
    d.line([(pad, 1020), (W - pad, 1020)], fill=(255, 255, 255, 58), width=1)
    d.text((pad, 1048), f"PEAK LEAN  ·  {stats['peak_side']}", font=f_eyebrow, fill=accent)
    d.text((pad - 4, 1072), f"{stats['max_lean']:.1f}°", font=f_hero, fill=white)

    # Clean floating bottom telemetry strip (NO boxes)
    mm, ss = divmod(int(stats["dur_s"]), 60)
    strip = [
        ("DIST", f"{stats['dist_km']:.2f} km"),
        ("TOP SPD", f"{stats['max_spd']:.1f} km/h"),
        ("TIME", f"{mm:02d}:{ss:02d}"),
        ("PEAK G", f"{stats['peak_g']:.2f} G"),
    ]
    cw = (W - pad * 2) // 4
    d.line([(pad, 1280), (W - pad, 1280)], fill=(255, 255, 255, 42), width=1)
    for i, (k, v) in enumerate(strip):
        fx = pad + i * cw
        d.text((fx, 1306), k, font=f_lbl, fill=muted)
        d.text((fx, 1332), v, font=f_stat, fill=white)

    out_rgb = add_grain(img.convert("RGB"), strength=26)
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    out_rgb.save(out_path, quality=95)
    print(f"[Editorial Film] Saved -> {out_path}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--gpx", required=True)
    p.add_argument("--paper", required=True)
    p.add_argument("--film", required=True)
    p.add_argument("--photo", default="", help="Optional real motorcycle photo for film poster background")
    args = p.parse_args()

    pts, t0 = parse_gpx(args.gpx)
    stats = compute_stats(pts)
    make_paper_poster(pts, stats, t0, args.paper)
    make_film_poster(pts, stats, t0, args.film, photo_path=args.photo)


if __name__ == "__main__":
    main()
