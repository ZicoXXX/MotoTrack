"""
Renders a vertical 9:16 peak-lean highlight clip from a MotoTrack .blend file.
Saves PNG frames to --outdir and writes highlight timing metadata JSON.
"""

from __future__ import annotations

import argparse
import datetime
import json
import math
import os
import sys
import xml.etree.ElementTree as ET

import bpy

NS = {
    "g": "http://www.topografix.com/GPX/1/1",
    "m": "https://mototrack.local/gpx/1",
}


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--blend", required=True)
    p.add_argument("--gpx", required=True)
    p.add_argument("--outdir", required=True)
    p.add_argument("--meta", required=True)
    p.add_argument("--duration", type=float, default=6.0)
    p.add_argument("--fps", type=int, default=18)
    p.add_argument("--width", type=int, default=720)
    p.add_argument("--height", type=int, default=1280)
    return p.parse_args(argv)


def find_peak_window(gpx_path: str, duration: float):
    root = ET.parse(gpx_path).getroot()
    pts = root.findall(".//g:trkpt", NS)
    t0 = datetime.datetime.fromisoformat(pts[0].find("g:time", NS).text.replace("Z", "+00:00"))
    max_t = (datetime.datetime.fromisoformat(pts[-1].find("g:time", NS).text.replace("Z", "+00:00")) - t0).total_seconds()
    peak_roll = 0.0
    peak_t = duration * 0.5
    for p in pts:
        ext = p.find("g:extensions", NS)
        roll = float(ext.find("m:roll", NS).text)
        t = (datetime.datetime.fromisoformat(p.find("g:time", NS).text.replace("Z", "+00:00")) - t0).total_seconds()
        if abs(roll) > abs(peak_roll):
            peak_roll = roll
            peak_t = t
    start_t = max(0.0, min(max_t - duration, peak_t - duration * 0.5))
    end_t = start_t + duration
    return start_t, end_t, peak_t, peak_roll


def main():
    args = parse_args()
    os.makedirs(args.outdir, exist_ok=True)
    start_t, end_t, peak_t, peak_roll = find_peak_window(args.gpx, args.duration)

    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    scene = bpy.context.scene
    src_fps = scene.render.fps

    # Switch to chase camera and tune lens for crisp vertical 9:16 framing
    chase = bpy.data.objects.get("Bike_ChaseCam")
    if chase:
        scene.camera = chase
        chase.data.lens = 20.0
        chase.location = (0.0, -26.0, 14.5)

    # Render exact output timestamps mapped to original blend timeline
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = args.width
    scene.render.resolution_y = args.height
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"

    total_frames = int(round(args.duration * args.fps))
    frame_times = []
    for i in range(total_frames):
        t = start_t + (i / args.fps)
        blend_frame = t * src_fps + 1.0
        scene.frame_set(int(blend_frame), subframe=blend_frame - int(blend_frame))
        out_path = os.path.join(args.outdir, f"bg_{i:04d}.png")
        scene.render.filepath = out_path
        bpy.ops.render.render(write_still=True)
        frame_times.append(t)

    meta = {
        "start_t": start_t,
        "end_t": end_t,
        "peak_t": peak_t,
        "peak_roll": peak_roll,
        "fps": args.fps,
        "width": args.width,
        "height": args.height,
        "frame_times": frame_times,
    }
    os.makedirs(os.path.dirname(os.path.abspath(args.meta)), exist_ok=True)
    with open(args.meta, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
    print(f"[Reel] Rendered {total_frames} vertical frames ({start_t:.1f}s -> {end_t:.1f}s, peak {peak_roll:+.1f} deg)")


if __name__ == "__main__":
    main()
