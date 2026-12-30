"""
MotoTrack Enhanced GPX -> Social Media Ride Poster (3:4 Xiaohongshu/Moments)
+ Transparent Route & Stats Sticker PNG (for overlaying on real bike photos).
"""

from __future__ import annotations

import argparse
import datetime
import math
import os
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageFilter, ImageFont

NS = {
    "g": "http://www.topografix.com/GPX/1/1",
    "m": "https://mototrack.local/gpx/1",
}


def load_font(size: int, bold: bool = False):
    candidates = [
        r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\segoeuib.ttf" if bold else r"C:\Windows\Fonts\segoeui.ttf",
        r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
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
    meta_name = root.find("./g:metadata/g:name", NS)
    title = meta_name.text if meta_name is not None and meta_name.text else os.path.basename(path)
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
    return title, pts, t0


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
    peak_g = max(p["g_mag"] for p in pts)
    peak_idx = max(range(len(pts)), key=lambda i: abs(pts[i]["roll"]))

    if max_left - max_right >= 6:
        badge = "左弯偏执狂"
    elif max_right - max_left >= 6:
        badge = "右弯爱好者"
    elif max(max_left, max_right) >= 35:
        badge = "贴地飞行"
    elif peak_g >= 0.45:
        badge = "重刹控"
    else:
        badge = "城市巡航"

    return {
        "dist_km": dist / 1000.0,
        "dur_s": dur,
        "max_spd": max_spd,
        "elev_gain": elev_gain,
        "max_left": max_left,
        "max_right": max_right,
        "peak_g": peak_g,
        "peak_idx": peak_idx,
        "badge": badge,
    }


def lean_color(roll_deg: float):
    t = min(1.0, abs(roll_deg) / 34.0)
    if t < 0.5:
        u = t * 2.0
        # cyan -> amber
        return (int(40 + 215 * u), int(218 - 68 * u), int(255 - 215 * u), 255)
    else:
        u = (t - 0.5) * 2.0
        # amber -> crimson
        return (255, int(150 - 92 * u), int(40 + 22 * u), 255)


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


def draw_glowing_route(canvas: Image.Image, pts, coords, line_width: int = 10, draw_pins: bool = True, peak_idx: int = 0):
    glow_layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow_layer)
    for i in range(1, len(coords)):
        c = lean_color(pts[i]["roll"])
        gd.line([coords[i - 1], coords[i]], fill=(c[0], c[1], c[2], 140), width=line_width * 3)
    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=14))
    canvas.alpha_composite(glow_layer)

    d = ImageDraw.Draw(canvas)
    for i in range(1, len(coords)):
        c = lean_color(pts[i]["roll"])
        d.line([coords[i - 1], coords[i]], fill=c, width=line_width)

    if draw_pins:
        # Start (green) and End (red)
        sx, sy = coords[0]
        ex, ey = coords[-1]
        d.ellipse([sx - 12, sy - 12, sx + 12, sy + 12], fill=(40, 230, 120, 255), outline=(255, 255, 255, 255), width=3)
        d.ellipse([ex - 12, ey - 12, ex + 12, ey + 12], fill=(255, 72, 72, 255), outline=(255, 255, 255, 255), width=3)

        # Peak lean apex callout
        px, py = coords[peak_idx]
        d.ellipse([px - 10, py - 10, px + 10, py + 10], fill=(255, 138, 28, 255), outline=(255, 255, 255, 255), width=3)
        return (px, py)
    return None


def make_poster(pts, stats, t0, out_path: str):
    W, H = 1080, 1440
    img = Image.new("RGBA", (W, H), (10, 13, 20, 255))
    d = ImageDraw.Draw(img)

    # Vertical deep slate gradient
    for y in range(H):
        u = y / H
        r = int(10 + 8 * u)
        g = int(13 + 7 * u)
        b = int(20 + 12 * (1 - abs(u - 0.45) * 2))
        d.line([(0, y), (W, y)], fill=(r, g, b, 255))

    # Subtle telemetry grid
    for gx in range(60, W, 60):
        d.line([(gx, 0), (gx, H)], fill=(255, 255, 255, 10), width=1)
    for gy in range(60, H, 60):
        d.line([(0, gy), (W, gy)], fill=(255, 255, 255, 10), width=1)

    # Ambient warm radial glow behind route
    aura = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ad = ImageDraw.Draw(aura)
    ad.ellipse([160, 240, 920, 900], fill=(255, 122, 32, 36))
    aura = aura.filter(ImageFilter.GaussianBlur(radius=95))
    img.alpha_composite(aura)
    d = ImageDraw.Draw(img, "RGBA")

    f_brand = load_font(34, bold=True)
    f_date = load_font(24, bold=False)
    f_badge = load_font(24, bold=True)
    f_big = load_font(62, bold=True)
    f_val = load_font(40, bold=True)
    f_lbl = load_font(20, bold=False)
    f_call = load_font(22, bold=True)
    f_tiny = load_font(18, bold=False)

    # Header
    d.rounded_rectangle([64, 68, 74, 134], radius=5, fill=(255, 138, 28, 255))
    d.text((92, 64), "MOTOTRACK", font=f_brand, fill=(255, 255, 255, 255))
    local_date = (t0 + datetime.timedelta(hours=8)).strftime("%Y.%m.%d  %H:%M")
    d.text((92, 108), f"{local_date}  •  实测骑行记录", font=f_date, fill=(175, 192, 210, 220))

    # Fun auto-badge pill
    bt = f"★ {stats['badge']}"
    bb = d.textbbox((0, 0), bt, font=f_badge)
    bw = bb[2] - bb[0]
    d.rounded_rectangle([W - 64 - bw - 48, 74, W - 64, 128], radius=27, fill=(255, 110, 32, 42), outline=(255, 148, 52, 210), width=2)
    d.text((W - 64 - bw - 24, 84), bt, font=f_badge, fill=(255, 178, 92, 255))

    # Hero route area
    route_box = (115, 215, W - 115, 835)
    coords = project_route(pts, route_box)
    peak_xy = draw_glowing_route(img, pts, coords, line_width=10, draw_pins=True, peak_idx=stats["peak_idx"])
    d = ImageDraw.Draw(img, "RGBA")

    # Apex callout label
    if peak_xy:
        px, py = peak_xy
        lx, ly = px + 34, py - 58
        d.line([(px + 8, py - 8), (lx - 4, ly + 22)], fill=(255, 180, 90, 220), width=2)
        ptxt = f"最大压弯 {stats['peak_idx'] and abs(pts[stats['peak_idx']]['roll']):.1f}°"
        pb = d.textbbox((0, 0), ptxt, font=f_call)
        pw = pb[2] - pb[0]
        d.rounded_rectangle([lx - 12, ly - 6, lx + pw + 16, ly + 34], radius=12, fill=(20, 26, 38, 225), outline=(255, 138, 28, 210), width=2)
        d.text((lx + 2, ly - 2), ptxt, font=f_call, fill=(255, 188, 108, 255))

    # Color legend bar under route
    leg_y = 876
    d.text((64, leg_y - 4), "倾角热力", font=f_tiny, fill=(150, 168, 188, 210))
    for i in range(180):
        u = i / 179.0
        col = lean_color(u * 34.0)
        d.line([(160 + i, leg_y + 4), (160 + i, leg_y + 12)], fill=col, width=1)
    d.text((352, leg_y - 4), "0° ──────── 34°+", font=f_tiny, fill=(150, 168, 188, 210))

    # Elevation sparkline card + translucent stats cards on separate alpha layer
    ey0, ey1 = 924, 1048
    cw = (W - 128 - 28 * 2) // 3
    ch = 118
    cards_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cards_layer)
    cd.rounded_rectangle([64, ey0, W - 64, ey1], radius=22, fill=(22, 28, 42, 185), outline=(255, 255, 255, 36), width=2)
    for idx in range(6):
        row, col_i = divmod(idx, 3)
        cx0 = 64 + col_i * (cw + 28)
        cy0 = 1084 + row * (ch + 22)
        cd.rounded_rectangle([cx0, cy0, cx0 + cw, cy0 + ch], radius=22, fill=(22, 28, 42, 185), outline=(255, 255, 255, 36), width=2)
    img.alpha_composite(cards_layer)

    d = ImageDraw.Draw(img)
    d.text((88, ey0 + 16), f"融合海拔剖面  ·  累计爬升 +{stats['elev_gain']:.0f} m", font=f_lbl, fill=(185, 202, 220, 235))
    eles = [p["ele"] for p in pts]
    emin, emax = min(eles), max(eles)
    espan = max(emax - emin, 1.0)
    ex0, ex1 = 88, W - 88
    poly_pts = []
    for i, e in enumerate(eles):
        sx = ex0 + (i / max(1, len(eles) - 1)) * (ex1 - ex0)
        sy = ey1 - 18 - ((e - emin) / espan) * 56
        poly_pts.append((sx, sy))
    fill_poly = [(ex0, ey1 - 16)] + poly_pts + [(ex1, ey1 - 16)]
    el_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(el_layer).polygon(fill_poly, fill=(255, 138, 28, 56))
    img.alpha_composite(el_layer)
    d = ImageDraw.Draw(img)
    d.line(poly_pts, fill=(255, 148, 44, 245), width=4)

    # Stats card text (2x3)
    mm, ss = divmod(int(stats["dur_s"]), 60)
    items = [
        ("总里程", f"{stats['dist_km']:.2f}", "km", (255, 255, 255, 255)),
        ("骑行时长", f"{mm}:{ss:02d}", "min", (255, 255, 255, 255)),
        ("最高速度", f"{stats['max_spd']:.1f}", "km/h", (255, 168, 72, 255)),
        ("最大左倾", f"{stats['max_left']:.1f}°", "LEFT", (56, 218, 255, 255)),
        ("最大右倾", f"{stats['max_right']:.1f}°", "RIGHT", (255, 128, 56, 255)),
        ("峰值 G 值", f"{stats['peak_g']:.2f}", "G", (255, 92, 92, 255)),
    ]
    for idx, (lbl, val, unit, col) in enumerate(items):
        row, col_i = divmod(idx, 3)
        cx0 = 64 + col_i * (cw + 28)
        cy0 = 1084 + row * (ch + 22)
        d.text((cx0 + 22, cy0 + 18), lbl, font=f_lbl, fill=(175, 194, 212, 235))
        d.text((cx0 + 22, cy0 + 48), val, font=f_val, fill=col)
        vb = d.textbbox((cx0 + 22, cy0 + 48), val, font=f_val)
        d.text((vb[2] + 8, cy0 + 68), unit, font=f_tiny, fill=(155, 174, 194, 220))

    # Footer
    d.text((64, H - 62), "Recorded with MotoTrack iOS  •  Enhanced GPX 1.1", font=f_tiny, fill=(130, 148, 168, 190))
    d.text((W - 180, H - 62), "@MotoTrack", font=f_tiny, fill=(255, 148, 52, 200))

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    img.convert("RGB").save(out_path, quality=95)
    print(f"[Poster] Saved -> {out_path}")


def make_sticker(pts, stats, out_path: str):
    S = 1080
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    coords = project_route(pts, (120, 110, S - 120, S - 270))
    draw_glowing_route(img, pts, coords, line_width=14, draw_pins=True, peak_idx=stats["peak_idx"])

    d = ImageDraw.Draw(img, "RGBA")
    f_val = load_font(54, bold=True)
    f_lbl = load_font(24, bold=False)
    f_brand = load_font(24, bold=True)

    # Top glass badge pill so text stays crisp on any bright/dark photo
    bt = f"MOTOTRACK // {stats['badge']}"
    bb = d.textbbox((0, 0), bt, font=f_brand)
    bw = bb[2] - bb[0]
    d.rounded_rectangle([90, 42, 90 + bw + 48, 94], radius=26, fill=(12, 16, 24, 190), outline=(255, 148, 52, 185), width=2)
    d.text((114, 52), bt, font=f_brand, fill=(255, 255, 255, 245))

    # Bottom clean glass pill for photo overlay
    d.rounded_rectangle([90, S - 210, S - 90, S - 64], radius=34, fill=(12, 16, 24, 195), outline=(255, 255, 255, 85), width=2)
    cols = [
        ("里程", f"{stats['dist_km']:.2f} km", (255, 255, 255, 255)),
        ("极速", f"{stats['max_spd']:.0f} km/h", (255, 168, 72, 255)),
        ("最大压弯", f"{max(stats['max_left'], stats['max_right']):.1f}°", (56, 218, 255, 255)),
    ]
    seg_w = (S - 180) // 3
    for i, (lbl, val, col) in enumerate(cols):
        cx = 90 + i * seg_w + seg_w // 2
        lb = d.textbbox((0, 0), lbl, font=f_lbl)
        vb = d.textbbox((0, 0), val, font=f_val)
        d.text((cx - (lb[2] - lb[0]) / 2, S - 188), lbl, font=f_lbl, fill=(195, 210, 225, 230))
        d.text((cx - (vb[2] - vb[0]) / 2, S - 152), val, font=f_val, fill=col)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    img.save(out_path)
    print(f"[Sticker] Saved -> {out_path}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--gpx", required=True)
    p.add_argument("--poster", required=True)
    p.add_argument("--sticker", required=True)
    args = p.parse_args()

    _, pts, t0 = parse_gpx(args.gpx)
    stats = compute_stats(pts)
    make_poster(pts, stats, t0, args.poster)
    make_sticker(pts, stats, args.sticker)


if __name__ == "__main__":
    main()
