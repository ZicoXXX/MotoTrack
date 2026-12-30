"""
Generates MotoGP-style transparent HUD overlay frames and composites them over
the rendered Blender 3D frames into a vertical 9:16 MP4 highlight reel.
"""

from __future__ import annotations

import argparse
import datetime
import json
import math
import os
import subprocess
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageFont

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


def parse_gpx(path: str):
    root = ET.parse(path).getroot()
    pts = root.findall(".//g:trkpt", NS)
    t0 = datetime.datetime.fromisoformat(pts[0].find("g:time", NS).text.replace("Z", "+00:00"))
    out = []
    for p in pts:
        t = (datetime.datetime.fromisoformat(p.find("g:time", NS).text.replace("Z", "+00:00")) - t0).total_seconds()
        ext = p.find("g:extensions", NS)
        out.append(
            {
                "t": t,
                "lat": float(p.attrib["lat"]),
                "lon": float(p.attrib["lon"]),
                "ele": float(p.find("g:ele", NS).text),
                "spd_kmh": float(ext.find("m:speed", NS).text) * 3.6,
                "roll": float(ext.find("m:roll", NS).text),
                "pitch": float(ext.find("m:pitch", NS).text),
                "gLat": float(ext.find("m:gLat", NS).text),
                "gLon": float(ext.find("m:gLon", NS).text),
            }
        )
    return out


def interp(points, t: float):
    if t <= points[0]["t"]:
        return points[0]
    if t >= points[-1]["t"]:
        return points[-1]
    for i in range(1, len(points)):
        if points[i]["t"] >= t:
            a, b = points[i - 1], points[i]
            dt = max(1e-6, b["t"] - a["t"])
            u = (t - a["t"]) / dt
            res = {}
            for k in ("lat", "lon", "ele", "spd_kmh", "roll", "pitch", "gLat", "gLon"):
                res[k] = a[k] + (b[k] - a[k]) * u
            res["t"] = t
            return res
    return points[-1]


def lean_color(roll_deg: float):
    a = abs(roll_deg)
    if a >= 28:
        return (255, 68, 68, 255)
    if a >= 16:
        return (255, 148, 32, 255)
    return (38, 218, 255, 255)


def draw_hud_frame(w: int, h: int, pt, points, map_norm, peak_roll: float, fonts):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # Top subtle gradient banner
    for y in range(150):
        alpha = int(165 * (1.0 - y / 150.0))
        d.line([(0, y), (w, y)], fill=(8, 12, 20, alpha))

    # Bottom subtle gradient banner
    for i in range(360):
        y = h - 360 + i
        alpha = int(200 * (i / 360.0))
        d.line([(0, y), (w, y)], fill=(8, 12, 20, alpha))

    # Header bar
    d.rounded_rectangle([32, 42, 40, 96], radius=4, fill=(255, 138, 28, 255))
    d.text((54, 40), "MOTOTRACK // 压弯高光", font=fonts["title"], fill=(255, 255, 255, 245))
    d.text((54, 76), "2026-12-30  •  1.64 km 实测回放", font=fonts["sub"], fill=(190, 205, 220, 220))

    # Peak pill (top right)
    pill_text = f"MAX {abs(peak_roll):.1f}°"
    d.rounded_rectangle([w - 196, 46, w - 32, 92], radius=22, fill=(255, 92, 40, 215))
    bbox = d.textbbox((0, 0), pill_text, font=fonts["pill"])
    tw = bbox[2] - bbox[0]
    d.text((w - 114 - tw / 2, 55), pill_text, font=fonts["pill"], fill=(255, 255, 255, 255))

    # Bottom-left: Mini-map card
    mx0, my0, mx1, my1 = 32, h - 332, 232, h - 188
    d.rounded_rectangle([mx0, my0, mx1, my1], radius=18, fill=(14, 20, 32, 185), outline=(255, 255, 255, 45), width=2)
    coords = []
    lat_min, lat_max, lon_min, lon_max = map_norm
    pad = 16
    mw, mh = (mx1 - mx0) - pad * 2, (my1 - my0) - pad * 2
    span = max(lat_max - lat_min, lon_max - lon_min, 1e-6)
    ox = (mw - (lon_max - lon_min) / span * mw) * 0.5
    oy = (mh - (lat_max - lat_min) / span * mh) * 0.5
    for p in points:
        px = mx0 + pad + ox + ((p["lon"] - lon_min) / span) * mw
        py = my1 - pad - oy - ((p["lat"] - lat_min) / span) * mh
        coords.append((px, py))
    if len(coords) > 1:
        d.line(coords, fill=(90, 175, 220, 180), width=3, joint="curve")
    cx = mx0 + pad + ox + ((pt["lon"] - lon_min) / span) * mw
    cy = my1 - pad - oy - ((pt["lat"] - lat_min) / span) * mh
    d.ellipse([cx - 8, cy - 8, cx + 8, cy + 8], fill=(255, 138, 28, 255), outline=(255, 255, 255, 255), width=2)

    # Bottom-left: Speed + Elevation
    spd_str = f"{pt['spd_kmh']:.0f}"
    d.text((34, h - 166), spd_str, font=fonts["speed"], fill=(255, 255, 255, 255))
    sb = d.textbbox((34, h - 166), spd_str, font=fonts["speed"])
    d.text((sb[2] + 10, h - 120), "km/h", font=fonts["unit"], fill=(255, 152, 48, 245))
    d.text((38, h - 76), f"海拔 {pt['ele']:.1f} m", font=fonts["sub"], fill=(200, 215, 230, 220))

    # Bottom-right: Lean Angle semicircular arc gauge
    gcx, gcy, gr = w - 168, h - 162, 118
    arc_box = [gcx - gr, gcy - gr, gcx + gr, gcy + gr]
    d.arc(arc_box, start=180, end=360, fill=(255, 255, 255, 55), width=14)
    clamped = max(-55.0, min(55.0, pt["roll"]))
    frac = abs(clamped) / 55.0
    col = lean_color(pt["roll"])
    if clamped < 0:
        d.arc(arc_box, start=270 - frac * 90, end=270, fill=col, width=14)
    else:
        d.arc(arc_box, start=270, end=270 + frac * 90, fill=col, width=14)
    # Center vertical tick
    d.line([(gcx, gcy - gr - 6), (gcx, gcy - gr + 16)], fill=(255, 255, 255, 220), width=3)

    roll_txt = f"{abs(pt['roll']):.1f}°"
    rb = d.textbbox((0, 0), roll_txt, font=fonts["lean"])
    d.text((gcx - (rb[2] - rb[0]) / 2, gcy - 64), roll_txt, font=fonts["lean"], fill=col)
    side_txt = "左压弯" if pt["roll"] < -1 else ("右压弯" if pt["roll"] > 1 else "直立")
    lb = d.textbbox((0, 0), side_txt, font=fonts["sub"])
    d.text((gcx - (lb[2] - lb[0]) / 2, gcy - 14), side_txt, font=fonts["sub"], fill=(220, 230, 240, 235))

    # G-Force mini circle above lean gauge
    gx, gy, g_rad = w - 82, h - 302, 34
    d.ellipse([gx - g_rad, gy - g_rad, gx + g_rad, gy + g_rad], fill=(14, 20, 32, 185), outline=(255, 255, 255, 70), width=2)
    d.ellipse([gx - g_rad // 2, gy - g_rad // 2, gx + g_rad // 2, gy + g_rad // 2], outline=(255, 255, 255, 35), width=1)
    d.line([(gx - g_rad, gy), (gx + g_rad, gy)], fill=(255, 255, 255, 45), width=1)
    d.line([(gx, gy - g_rad), (gx, gy + g_rad)], fill=(255, 255, 255, 45), width=1)
    nx = max(-1.0, min(1.0, pt["gLat"] / 0.8))
    ny = max(-1.0, min(1.0, pt["gLon"] / 0.8))
    dot_x = gx + nx * (g_rad - 6)
    dot_y = gy - ny * (g_rad - 6)
    d.ellipse([dot_x - 6, dot_y - 6, dot_x + 6, dot_y + 6], fill=(38, 218, 255, 255))
    g_mag = math.hypot(pt["gLat"], pt["gLon"])
    d.text((gx - 28, gy + g_rad + 6), f"{g_mag:.2f} G", font=fonts["tiny"], fill=(200, 215, 230, 230))

    # Subtle bottom watermark
    d.text((w - 208, h - 58), "MotoTrack iOS + Blender", font=fonts["tiny"], fill=(160, 175, 190, 180))
    return img


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--gpx", required=True)
    p.add_argument("--bgdir", required=True)
    p.add_argument("--huddir", required=True)
    p.add_argument("--meta", required=True)
    p.add_argument("--out-mp4", required=True)
    p.add_argument("--out-still", required=True)
    args = p.parse_args()

    os.makedirs(args.huddir, exist_ok=True)
    with open(args.meta, "r", encoding="utf-8") as f:
        meta = json.load(f)

    points = parse_gpx(args.gpx)
    lats = [pt["lat"] for pt in points]
    lons = [pt["lon"] for pt in points]
    map_norm = (min(lats), max(lats), min(lons), max(lons))

    fonts = {
        "title": load_font(28, bold=True),
        "sub": load_font(20, bold=False),
        "pill": load_font(22, bold=True),
        "speed": load_font(86, bold=True),
        "unit": load_font(26, bold=True),
        "lean": load_font(42, bold=True),
        "tiny": load_font(16, bold=False),
    }

    w, h = meta["width"], meta["height"]
    peak_idx = 0
    best_diff = 1e9
    for i, t in enumerate(meta["frame_times"]):
        pt = interp(points, t)
        hud = draw_hud_frame(w, h, pt, points, map_norm, meta["peak_roll"], fonts)
        hud.save(os.path.join(args.huddir, f"hud_{i:04d}.png"))
        diff = abs(t - meta["peak_t"])
        if diff < best_diff:
            best_diff = diff
            peak_idx = i

    # Save composited still preview at peak lean frame
    bg_peak = Image.open(os.path.join(args.bgdir, f"bg_{peak_idx:04d}.png")).convert("RGBA")
    hud_peak = Image.open(os.path.join(args.huddir, f"hud_{peak_idx:04d}.png")).convert("RGBA")
    comp = Image.alpha_composite(bg_peak, hud_peak).convert("RGB")
    comp.save(args.out_still)
    print(f"[HUD] Saved peak preview still -> {args.out_still}")

    # Composite full MP4 via ffmpeg
    cmd = [
        "ffmpeg", "-y",
        "-framerate", str(meta["fps"]),
        "-i", os.path.join(args.bgdir, "bg_%04d.png"),
        "-framerate", str(meta["fps"]),
        "-i", os.path.join(args.huddir, "hud_%04d.png"),
        "-filter_complex", "[0:v][1:v]overlay=0:0:format=auto",
        "-c:v", "libx264",
        "-pix_fmt", "yuv420p",
        "-crf", "20",
        "-movflags", "+faststart",
        args.out_mp4,
    ]
    subprocess.run(cmd, check=True)
    print(f"[HUD] Exported 9:16 highlight reel -> {args.out_mp4}")


if __name__ == "__main__":
    main()
