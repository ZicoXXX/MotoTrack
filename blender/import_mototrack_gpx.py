"""
MotoTrack Enhanced GPX 1.1 -> Blender 3D Route & Lean-Angle Animation Importer

Compatible with Blender 4.x / 5.x (tested on Blender 5.3).

Usage (headless CLI):
  "D:\\Program Files\\Blender Foundation\\Blender 5.3\\blender.exe" ^
    --background --python blender/import_mototrack_gpx.py -- ^
    --gpx "path/to/ride.gpx" ^
    --out "output/ride.blend" ^
    --render "output/ride_preview.png"

Usage (inside Blender Scripting tab):
  Edit DEFAULT_GPX_PATH below or run from CLI with --gpx.
"""

from __future__ import annotations

import argparse
import datetime
import math
import os
import sys
import xml.etree.ElementTree as ET

import bpy
from mathutils import Euler, Matrix, Vector

NS = {
    "g": "http://www.topografix.com/GPX/1/1",
    "m": "https://mototrack.local/gpx/1",
}

DEFAULT_GPX_PATH = r"d:\AI\xwechat_files\liangzicongabc_5733\msg\file\2026-12\骑行记录_2026-12-30_15-28没有校准.gpx"


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Import MotoTrack GPX into Blender")
    parser.add_argument("--gpx", default=DEFAULT_GPX_PATH, help="Path to MotoTrack .gpx file")
    parser.add_argument("--out", default="", help="Output .blend path")
    parser.add_argument("--render", default="", help="Optional preview PNG render path")
    parser.add_argument("--fps", type=int, default=30, help="Timeline FPS (default 30)")
    parser.add_argument("--elev-scale", type=float, default=2.0, help="Vertical elevation exaggeration")
    parser.add_argument("--max-hacc", type=float, default=35.0, help="Filter points with hAcc > value (m)")
    parser.add_argument("--ribbon-width", type=float, default=4.5, help="3D route ribbon width (m)")
    return parser.parse_args(argv)


def latlon_to_enu(lat: float, lon: float, ele: float, lat0: float, lon0: float, ele0: float) -> Vector:
    """Equirectangular local tangent plane ENU (meters): +X East, +Y North, +Z Up."""
    r_earth = 6378137.0
    x = math.radians(lon - lon0) * r_earth * math.cos(math.radians(lat0))
    y = math.radians(lat - lat0) * r_earth
    z = ele - ele0
    return Vector((x, y, z))


def parse_gpx(path: str, max_hacc: float = 35.0, elev_scale: float = 2.0):
    tree = ET.parse(path)
    root = tree.getroot()
    pts_xml = root.findall(".//g:trkpt", NS)
    if not pts_xml:
        raise ValueError(f"No <trkpt> found in {path}")

    raw_points = []
    for p in pts_xml:
        lat = float(p.attrib["lat"])
        lon = float(p.attrib["lon"])
        ele_el = p.find("g:ele", NS)
        time_el = p.find("g:time", NS)
        ele = float(ele_el.text) if ele_el is not None and ele_el.text else 0.0
        t = (
            datetime.datetime.fromisoformat(time_el.text.replace("Z", "+00:00"))
            if time_el is not None and time_el.text
            else datetime.datetime.now(datetime.timezone.utc)
        )
        ext = p.find("g:extensions", NS)

        def ext_float(tag: str, default: float = 0.0) -> float:
            if ext is None:
                return default
            el = ext.find(f"m:{tag}", NS)
            return float(el.text) if el is not None and el.text else default

        hacc = ext_float("hAcc", 5.0)
        raw_points.append(
            {
                "lat": lat,
                "lon": lon,
                "ele": ele,
                "time": t,
                "speed": ext_float("speed", 0.0),
                "course": ext_float("course", -1.0),
                "heading": ext_float("heading", -1.0),
                "hAcc": hacc,
                "roll": ext_float("roll", 0.0),
                "pitch": ext_float("pitch", 0.0),
                "yaw": ext_float("yaw", 0.0),
                "gLat": ext_float("gLat", 0.0),
                "gLon": ext_float("gLon", 0.0),
            }
        )

    # Filter severe GPS spikes while keeping endpoints
    filtered = []
    for i, pt in enumerate(raw_points):
        if i == 0 or i == len(raw_points) - 1 or pt["hAcc"] <= max_hacc:
            filtered.append(pt)
    if len(filtered) < 2:
        filtered = raw_points

    lat0 = filtered[0]["lat"]
    lon0 = filtered[0]["lon"]
    ele0 = min(p["ele"] for p in filtered)
    t0 = filtered[0]["time"]

    for pt in filtered:
        pos = latlon_to_enu(pt["lat"], pt["lon"], pt["ele"], lat0, lon0, ele0)
        pos.z *= elev_scale
        pt["pos"] = pos
        pt["t_sec"] = (pt["time"] - t0).total_seconds()

    # Light 3-point moving average on XY to reduce minor GPS jitter
    smoothed_pos = []
    n = len(filtered)
    for i in range(n):
        if 0 < i < n - 1:
            p = (filtered[i - 1]["pos"] * 0.25) + (filtered[i]["pos"] * 0.5) + (filtered[i + 1]["pos"] * 0.25)
        else:
            p = filtered[i]["pos"].copy()
        smoothed_pos.append(p)
    for i in range(n):
        filtered[i]["pos"] = smoothed_pos[i]

    return filtered


def lean_to_color(roll_deg: float):
    """Map lean angle magnitude to cyan -> orange -> red gradient (RGBA)."""
    t = min(1.0, abs(roll_deg) / 35.0)
    if t < 0.5:
        u = t * 2.0
        # cyan (0.1, 0.85, 1.0) -> orange (1.0, 0.52, 0.08)
        return (0.1 + 0.9 * u, 0.85 - 0.33 * u, 1.0 - 0.92 * u, 1.0)
    else:
        u = (t - 0.5) * 2.0
        # orange (1.0, 0.52, 0.08) -> red (1.0, 0.12, 0.12)
        return (1.0, 0.52 - 0.40 * u, 0.08 + 0.04 * u, 1.0)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_collection(name: str):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


def build_ribbon_mesh(name: str, points, width: float, z_override: float | None, collection):
    verts = []
    faces = []
    colors_per_vert = []

    half_w = width * 0.5
    n = len(points)
    for i, pt in enumerate(points):
        pos = pt["pos"].copy()
        if z_override is not None:
            pos.z = z_override

        if i == 0:
            tangent = (points[1]["pos"] - points[0]["pos"])
        elif i == n - 1:
            tangent = (points[-1]["pos"] - points[-2]["pos"])
        else:
            tangent = (points[i + 1]["pos"] - points[i - 1]["pos"])
        tangent.z = 0.0
        if tangent.length < 1e-6:
            tangent = Vector((0.0, 1.0, 0.0))
        else:
            tangent.normalize()
        right = Vector((tangent.y, -tangent.x, 0.0))

        verts.append(pos - right * half_w)
        verts.append(pos + right * half_w)
        c = lean_to_color(pt["roll"]) if z_override is None else (0.12, 0.18, 0.25, 1.0)
        colors_per_vert.append(c)
        colors_per_vert.append(c)

    for i in range(n - 1):
        v0 = i * 2
        faces.append((v0, v0 + 1, v0 + 3, v0 + 2))

    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()

    # Vertex color attribute for Blender 4/5
    attr = mesh.color_attributes.new(name="LeanColor", type="FLOAT_COLOR", domain="POINT")
    for idx, rgba in enumerate(colors_per_vert):
        attr.data[idx].color = rgba

    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    return obj


def build_emissive_vertex_color_material(name: str, attr_name: str, strength: float = 2.2):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.35
    bsdf.inputs["Emission Strength"].default_value = strength

    vcol = nt.nodes.new("ShaderNodeAttribute")
    vcol.attribute_name = attr_name

    nt.links.new(vcol.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(vcol.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def build_solid_material(name: str, color, roughness: float = 0.5, emission: float = 0.0, metallic: float = 0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission > 0:
        bsdf.inputs["Emission Color"].default_value = color
        bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def build_center_curve(points, collection):
    curve_data = bpy.data.curves.new("MotoTrack_Path", type="CURVE")
    curve_data.dimensions = "3D"
    curve_data.resolution_u = 12
    curve_data.bevel_depth = 0.45
    curve_data.bevel_resolution = 4

    spline = curve_data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for i, pt in enumerate(points):
        p = pt["pos"]
        spline.points[i].co = (p.x, p.y, p.z + 0.35, 1.0)

    obj = bpy.data.objects.new("MotoTrack_Path", curve_data)
    mat = build_solid_material("Mat_PathWhite", (0.98, 0.98, 1.0, 1.0), roughness=0.25, emission=3.0)
    obj.data.materials.append(mat)
    collection.objects.link(obj)
    return obj


def build_drop_pillars(points, collection, step: int = 4):
    """Vertical translucent drop lines connecting elevated route down to ground plane."""
    verts = []
    edges = []
    for i in range(0, len(points), step):
        p = points[i]["pos"]
        idx = len(verts)
        verts.append((p.x, p.y, 0.0))
        verts.append((p.x, p.y, p.z))
        edges.append((idx, idx + 1))

    mesh = bpy.data.meshes.new("MotoTrack_DropLines")
    mesh.from_pydata(verts, edges, [])
    obj = bpy.data.objects.new("MotoTrack_DropLines", mesh)
    # Give slight thickness via geometry bevel curve or wire skin
    skin = obj.modifiers.new("Skin", type="SKIN")
    obj.data.skin_vertices[0].data
    for sv in obj.data.skin_vertices[0].data:
        sv.radius = (0.35, 0.35)
    mat = build_solid_material("Mat_DropLine", (0.25, 0.55, 0.75, 1.0), roughness=0.6, emission=0.8)
    obj.data.materials.append(mat)
    collection.objects.link(obj)
    return obj


def build_marker(name: str, location: Vector, color, radius: float, collection):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, location=location)
    obj = bpy.context.active_object
    obj.name = name
    mat = build_solid_material(f"Mat_{name}", color, roughness=0.3, emission=3.5)
    obj.data.materials.append(mat)
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def build_motorcycle_rig(collection):
    """Stylized low-poly motorcycle facing +Y in local frame, leaning around +Y."""
    root = bpy.data.objects.new("MotoTrack_Bike", None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 6.0
    collection.objects.link(root)

    mat_body = build_solid_material("Mat_BikeBody", (1.0, 0.42, 0.05, 1.0), roughness=0.25, emission=2.0, metallic=0.3)
    mat_wheel = build_solid_material("Mat_BikeWheel", (0.08, 0.08, 0.09, 1.0), roughness=0.6)
    mat_glow = build_solid_material("Mat_BikeGlow", (0.2, 0.9, 1.0, 1.0), roughness=0.2, emission=5.0)

    def add_part(obj, name, mat):
        obj.name = name
        obj.data.materials.append(mat)
        obj.parent = root
        for c in list(obj.users_collection):
            c.objects.unlink(obj)
        collection.objects.link(obj)
        return obj

    # Body fairing (scaled up slightly for route visibility)
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0.0, 0.0, 4.2))
    body = add_part(bpy.context.active_object, "Bike_Body", mat_body)
    body.scale = (2.8, 7.2, 2.8)

    # Rear & front wheels
    for wy, wname in [(-3.4, "Bike_RearWheel"), (3.4, "Bike_FrontWheel")]:
        bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=2.1, depth=1.2, location=(0.0, wy, 2.1), rotation=(0.0, math.pi / 2, 0.0))
        add_part(bpy.context.active_object, wname, mat_wheel)

    # Forward headlight arrow beacon
    bpy.ops.mesh.primitive_cone_add(vertices=12, radius1=1.6, depth=3.5, location=(0.0, 5.2, 4.2), rotation=(-math.pi / 2, 0.0, 0.0))
    add_part(bpy.context.active_object, "Bike_Beacon", mat_glow)

    # Third-person chase camera parented to the motorcycle (leans with the bike!)
    chase_cam_data = bpy.data.cameras.new("Bike_ChaseCam")
    chase_cam_data.lens = 24.0
    chase_cam_data.clip_start = 0.2
    chase_cam_data.clip_end = 5000.0
    chase_cam = bpy.data.objects.new("Bike_ChaseCam", chase_cam_data)
    chase_cam.parent = root
    chase_cam.location = Vector((0.0, -24.0, 13.0))
    look_target = Vector((0.0, 16.0, 3.8))
    chase_cam.rotation_euler = (look_target - chase_cam.location).to_track_quat("-Z", "Y").to_euler()
    collection.objects.link(chase_cam)

    return root, chase_cam


def animate_bike(bike, points, fps: int):
    scene = bpy.context.scene
    scene.render.fps = fps
    total_dur = max(1.0, points[-1]["t_sec"])
    end_frame = int(math.ceil(total_dur * fps)) + 1
    scene.frame_start = 1
    scene.frame_end = end_frame

    n = len(points)
    prev_yaw: float | None = None
    max_step_deg = 0.0
    for i, pt in enumerate(points):
        frame = int(round(pt["t_sec"] * fps)) + 1
        bike.location = pt["pos"] + Vector((0.0, 0.0, 0.6))

        # Heading from local path tangent (+Y forward in Blender ENU)
        if i == 0:
            tan = points[1]["pos"] - points[0]["pos"]
        elif i == n - 1:
            tan = points[-1]["pos"] - points[-2]["pos"]
        else:
            tan = points[i + 1]["pos"] - points[i - 1]["pos"]
        tan.z = 0.0
        if tan.length > 0.2:
            heading_yaw = math.atan2(-tan.x, tan.y)  # +Y forward -> yaw around +Z
            if prev_yaw is not None:
                # Unwrap across +/-180 deg so keyframes always take the shortest turn
                while heading_yaw - prev_yaw > math.pi:
                    heading_yaw -= 2.0 * math.pi
                while heading_yaw - prev_yaw < -math.pi:
                    heading_yaw += 2.0 * math.pi
                max_step_deg = max(max_step_deg, abs(math.degrees(heading_yaw - prev_yaw)))
            prev_yaw = heading_yaw
        else:
            heading_yaw = prev_yaw if prev_yaw is not None else 0.0

        # Roll (lean right = clockwise looking forward along +Y = +Y rotation)
        roll_rad = math.radians(pt["roll"])
        pitch_rad = math.radians(pt["pitch"])

        bike.rotation_mode = "ZYX"
        bike.rotation_euler = Euler((pitch_rad, roll_rad, heading_yaw), "ZYX")
        bike.keyframe_insert(data_path="location", frame=frame)
        bike.keyframe_insert(data_path="rotation_euler", frame=frame)

    print(f"[MotoTrack] Max single-step unwrapped yaw delta: {max_step_deg:.1f} deg")
    return end_frame


def build_ground_grid(points, collection):
    xs = [p["pos"].x for p in points]
    ys = [p["pos"].y for p in points]
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    span = max(max(xs) - min(xs), max(ys) - min(ys), 100.0) * 1.45

    bpy.ops.mesh.primitive_plane_add(size=span, location=(cx, cy, -0.3))
    ground = bpy.context.active_object
    ground.name = "Ground_Plane"
    mat = bpy.data.materials.new("Mat_GroundGrid")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.85

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")
    brick = nt.nodes.new("ShaderNodeTexBrick")
    brick.inputs["Scale"].default_value = max(12.0, span / 25.0)
    brick.inputs["Mortar Size"].default_value = 0.025
    brick.inputs["Mortar Smooth"].default_value = 0.2
    brick.inputs["Color1"].default_value = (0.04, 0.045, 0.055, 1.0)
    brick.inputs["Color2"].default_value = (0.045, 0.05, 0.06, 1.0)
    brick.inputs["Mortar"].default_value = (0.12, 0.16, 0.22, 1.0)
    brick.offset = 0.0

    nt.links.new(tex_coord.outputs["Generated"], brick.inputs["Vector"])
    nt.links.new(brick.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    ground.data.materials.append(mat)

    for c in list(ground.users_collection):
        c.objects.unlink(ground)
    collection.objects.link(ground)
    return ground, Vector((cx, cy, 0.0)), span


def setup_world_and_lighting(center: Vector, span: float, collection):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("MotoTrack_World")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.02, 0.025, 0.038, 1.0)
    bg.inputs["Strength"].default_value = 0.8

    # Sun light
    sun_data = bpy.data.lights.new("Sun_Key", type="SUN")
    sun_data.energy = 3.2
    sun_data.color = (1.0, 0.94, 0.86)
    sun = bpy.data.objects.new("Sun_Key", sun_data)
    sun.rotation_euler = Euler((math.radians(52), math.radians(18), math.radians(-35)), "XYZ")
    collection.objects.link(sun)

    # Overview camera positioned south-east looking across the whole route
    cam_data = bpy.data.cameras.new("Overview_Camera")
    cam_data.lens = 35.0
    cam_data.clip_end = max(5000.0, span * 10.0)
    cam = bpy.data.objects.new("Overview_Camera", cam_data)
    cam_pos = center + Vector((span * 0.42, -span * 0.56, span * 0.44))
    cam.location = cam_pos
    direction = (center + Vector((0.0, 0.0, 12.0))) - cam_pos
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    collection.objects.link(cam)
    scene.camera = cam


def main():
    args = parse_args()
    if not os.path.exists(args.gpx):
        raise FileNotFoundError(f"GPX not found: {args.gpx}")

    points = parse_gpx(args.gpx, max_hacc=args.max_hacc, elev_scale=args.elev_scale)
    print(f"[MotoTrack] Loaded {len(points)} filtered points from {args.gpx}")

    clear_scene()
    col_route = make_collection("MotoTrack_Route")
    col_env = make_collection("MotoTrack_Env")

    ribbon = build_ribbon_mesh("MotoTrack_Ribbon", points, width=args.ribbon_width, z_override=None, collection=col_route)
    ribbon.data.materials.append(build_emissive_vertex_color_material("Mat_LeanRibbon", "LeanColor", strength=2.6))

    shadow = build_ribbon_mesh("MotoTrack_GroundShadow", points, width=args.ribbon_width * 0.9, z_override=0.05, collection=col_route)
    shadow.data.materials.append(build_solid_material("Mat_Shadow", (0.09, 0.14, 0.22, 1.0), roughness=0.9))

    build_center_curve(points, col_route)
    build_drop_pillars(points, col_route, step=max(2, len(points) // 45))

    build_marker("Start_Pin", points[0]["pos"] + Vector((0, 0, 6.0)), (0.12, 0.95, 0.35, 1.0), radius=6.5, collection=col_route)
    build_marker("End_Pin", points[-1]["pos"] + Vector((0, 0, 6.0)), (1.0, 0.22, 0.22, 1.0), radius=6.5, collection=col_route)

    bike, chase_cam = build_motorcycle_rig(col_route)
    end_frame = animate_bike(bike, points, fps=args.fps)

    # Set playhead to peak lean frame for a dramatic still preview
    peak_idx = max(range(len(points)), key=lambda i: abs(points[i]["roll"]))
    peak_frame = int(round(points[peak_idx]["t_sec"] * args.fps)) + 1
    bpy.context.scene.frame_set(peak_frame)
    print(f"[MotoTrack] Animated 1..{end_frame} @ {args.fps}fps | Peak lean {points[peak_idx]['roll']:+.1f} deg at frame {peak_frame}")

    _, center, span = build_ground_grid(points, col_env)
    setup_world_and_lighting(center, span, col_env)
    bpy.context.scene.camera = chase_cam

    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.out))
        print(f"[MotoTrack] Saved .blend -> {os.path.abspath(args.out)}")

    if args.render:
        scene = bpy.context.scene
        os.makedirs(os.path.dirname(os.path.abspath(args.render)), exist_ok=True)
        scene.render.engine = "BLENDER_EEVEE"
        scene.render.resolution_x = 1280
        scene.render.resolution_y = 720
        scene.render.resolution_percentage = 100
        scene.render.filepath = os.path.abspath(args.render)
        bpy.ops.render.render(write_still=True)
        print(f"[MotoTrack] Rendered preview -> {os.path.abspath(args.render)}")


if __name__ == "__main__":
    main()
