"""Builds assets/props.glb: the small course props (tee markers, flagstick,
cup, yardage post, bench, ball washer, sprinkler cover), modelled in Blender.

Run with Blender 4.x (no window):

    blender -b --python tools/blender_props.py -- assets/props.glb

Every prop is built at the world origin with its base on the ground
(Blender Z = 0), so the mesh data itself is already in the right place and
scripts/props.gd can grab the mesh and drop it anywhere. Sizes are real
sizes in metres.

Axes: Blender is Z up and its "front" view looks along +Y, so the front of a
prop faces -Y here. The glTF exporter turns Blender (X, Y, Z) into Godot
(X, Z, -Y): Z up becomes Godot Y up, and the -Y front becomes Godot +Z.
So in the game every prop's front (bench seat, yardage number) faces +Z.

Two ways of making shapes are used:
  * lathe(): spin a 2D side profile around the vertical axis, like a
    potter's wheel. Good for anything round (tee marker, pole, cup, washer).
  * rounded boxes: a cube with a Bevel modifier, like blender_clubs.py.
    Good for the bench slats, the bench frame and the yardage post.

Each part keeps a named material ("Paint", "Metal", "Wood", ...). Props.gd
swaps them for its own Godot materials by name, so colours can be changed in
the game (for example red, white or blue tee markers).
"""
import sys
import math
import bpy
import bmesh

out = sys.argv[sys.argv.index("--") + 1]

bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------------------
# Materials. Only the names really matter (props.gd replaces them), but the
# colours are set too so the .glb also looks right in any glTF viewer.
# ---------------------------------------------------------------------------

def material(name, rgb, metal, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    return m


MAT = {
    "Paint": material("Paint", (0.8, 0.1, 0.08), 0.0, 0.3),       # runtime colour
    "Dark": material("Dark", (0.03, 0.03, 0.035), 0.0, 0.55),      # black plastic / rubber
    "White": material("White", (0.92, 0.92, 0.9), 0.0, 0.35),      # fibreglass, plastic
    "Metal": material("Metal", (0.6, 0.61, 0.63), 0.9, 0.3),       # brushed steel
    "Iron": material("Iron", (0.06, 0.07, 0.065), 0.7, 0.55),      # dark cast metal
    "Wood": material("Wood", (0.42, 0.26, 0.14), 0.0, 0.6),        # bench slats
    "Plate": material("Plate", (0.05, 0.08, 0.06), 0.0, 0.45),     # number plate
    "Hole": material("Hole", (0.02, 0.015, 0.01), 0.0, 1.0),       # cup canvas
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def set_smooth(obj, angle_deg=40.0):
    """Smooth shading, but keep edges sharper than angle_deg crisp.
    (Blender 4.0 "auto smooth"; the glTF exporter writes the split normals.)"""
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.use_auto_smooth = True
    obj.data.auto_smooth_angle = math.radians(angle_deg)


def lathe(name, profile, segments=32, angle_deg=40.0):
    """Spin a side profile around the Z axis.

    profile is a list of (radius, height, material_name) from the bottom to
    the top. A point with radius 0 sits on the axis and becomes a single
    "pole" vertex (so there is no hole in the middle). The faces between
    point i and point i+1 use point i's material.
    """
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    rings = []
    for (r, z, _m) in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            ring = []
            for s in range(segments):
                a = 2.0 * math.pi * s / segments
                ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), z)))
            rings.append(ring)
    names = []
    for (_r, _z, m) in profile:
        if m not in names:
            names.append(m)
    n = len(profile)
    for i in range(n - 1):
        a, b = rings[i], rings[i + 1]
        mi = names.index(profile[i][2])
        v0 = i / (n - 1)
        v1 = (i + 1) / (n - 1)
        for s in range(segments):
            s2 = (s + 1) % segments
            u0 = s / segments
            u1 = (s + 1) / segments
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:      # fan from a bottom pole
                f = bm.faces.new((a[0], b[s2], b[s]))
                uvs = ((u0, v0), (u1, v1), (u0, v1))
            elif len(b) == 1:    # fan to a top pole
                f = bm.faces.new((a[s], a[s2], b[0]))
                uvs = ((u0, v0), (u1, v0), (u0, v1))
            else:
                f = bm.faces.new((a[s], a[s2], b[s2], b[s]))
                uvs = ((u0, v0), (u1, v0), (u1, v1), (u0, v1))
            f.material_index = mi
            for loop, t in zip(f.loops, uvs):
                loop[uv].uv = t
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for m in names:
        obj.data.materials.append(MAT[m])
    set_smooth(obj, angle_deg)
    return obj


def rbox(name, sx, sy, sz, loc=(0, 0, 0), bevel=0.005, segs=2, mat="Wood", rot=(0, 0, 0)):
    """A box sx * sy * sz (metres) with rounded edges, centred on loc."""
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0, 0, 0))
    o = bpy.context.active_object
    o.name = name
    o.scale = (sx, sy, sz)
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        m = o.modifiers.new("Bevel", "BEVEL")
        m.width = bevel
        m.segments = segs
        m.limit_method = "ANGLE"
        bpy.ops.object.modifier_apply(modifier=m.name)
    o.rotation_euler = tuple(math.radians(a) for a in rot)
    o.location = loc
    bpy.ops.object.transform_apply(location=True, rotation=True)
    o.data.materials.append(MAT[mat])
    set_smooth(o, 35.0)
    o.select_set(False)
    return o


def cyl(name, r, z0, z1, mat, segments=16):
    """A simple upright tube from height z0 to z1 with slightly rounded ends."""
    prof = [(0.0, z0, mat), (r * 0.9, z0, mat), (r, z0 + 0.002, mat),
            (r, z1 - 0.002, mat), (r * 0.9, z1, mat), (0.0, z1, mat)]
    return lathe(name, prof, segments)


def join(objs, name):
    """Merge parts into one object (keeps every part's material slot)."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.active_object
    o.name = name
    o.data.name = name
    bpy.ops.object.select_all(action="DESELECT")
    return o


def arc(r0, z0, rx, rz, a0, a1, steps, mat):
    """Points along a quarter-ellipse, for rounded profile corners."""
    pts = []
    for k in range(steps + 1):
        a = math.radians(a0 + (a1 - a0) * k / steps)
        pts.append((r0 + rx * math.cos(a), z0 + rz * math.sin(a), mat))
    return pts


# ---------------------------------------------------------------------------
# 1. Tee marker: a squat painted dome on a dark rubber foot ring, with a
#    metal spike under it that is pushed into the turf (hidden in the game).
#    About 0.17 m across and 0.1 m tall.
# ---------------------------------------------------------------------------

def tee_marker():
    p = [
        (0.0, -0.11, "Metal"),        # spike tip (below ground)
        (0.004, -0.10, "Metal"),
        (0.0055, -0.02, "Metal"),
        (0.0055, 0.0, "Dark"),
        (0.068, 0.0, "Dark"),          # flat underside of the rubber foot
    ]
    p += arc(0.068, 0.006, 0.006, 0.006, -90, 0, 3, "Dark")   # rounded foot edge
    p += [(0.074, 0.012, "Dark"), (0.072, 0.016, "Paint")]    # small step up into the dome
    # The dome is a "super-ellipse" (fuller shoulder than a plain half-sphere),
    # so it reads as a moulded marker and not as a ball.
    R, H, z0 = 0.084, 0.088, 0.016
    steps = 14

    def dome(k):
        t = math.radians(90.0 * k / steps)
        c, s = math.cos(t), math.sin(t)
        return R * (abs(c) ** (2.0 / 2.6)), z0 + H * (abs(s) ** (2.0 / 2.6))

    for k in range(steps + 1):
        r, z = dome(k)
        if k == 0:
            r = R * 0.985
        p.append((r, z, "Paint"))
        if k == 3:
            # A moulded groove ring around the shoulder: two points pushed in
            # by 3 mm between this point and the next. Small details like this
            # make it look like a manufactured part and not a blob.
            r2, z2 = dome(3.5)
            p.append((r2 - 0.0005, z2 - 0.002, "Dark"))
            p.append((r2 - 0.003, z2 - 0.0012, "Dark"))
            p.append((r2 - 0.003, z2 + 0.0012, "Paint"))
            p.append((r2 - 0.0005, z2 + 0.002, "Paint"))
    p[-1] = (0.0, z0 + H, "Paint")
    return lathe("TeeMarker", p, segments=40, angle_deg=50.0)


# ---------------------------------------------------------------------------
# 2. Flagstick: 12.7 mm white fibreglass pole. It is 2.23 m long: 0.10 m goes
#    down into the cup (the dark metal ferrule sits in the cup's socket) and
#    2.13 m (7 ft) stands above the green. A small black cap on top and two
#    thin black clips that hold the flag.
# ---------------------------------------------------------------------------

FLAG_TOP = 2.105      # top flag clip (metres above the green)
FLAG_BOTTOM = 1.745   # bottom flag clip (a 0.36 m tall flag)


def flagstick():
    r = 0.00635
    p = [
        (0.0, -0.102, "Iron"),
        (0.0045, -0.102, "Iron"),          # ferrule: a tapered metal plug
        (0.0055, -0.098, "Iron"),
        (0.0062, -0.05, "Iron"),
        (0.0066, -0.046, "Iron"),          # little lip where it meets the pole
        (r, -0.044, "White"),
        (r, 2.105, "White"),
        (r, 2.106, "Dark"),               # top cap
        (0.0082, 2.108, "Dark"),
    ]
    p += arc(0.0, 2.122, 0.0082, 0.008, -10, 90, 4, "Dark")[0:]
    p[-1] = (0.0, 2.13, "Dark")
    pole = lathe("Flagstick_pole", p, segments=12, angle_deg=50.0)
    parts = [pole]
    for i, z in enumerate((FLAG_TOP - 0.006, FLAG_BOTTOM)):
        clip = lathe("clip%d" % i, [
            (0.0, z - 0.004, "Dark"), (0.0078, z - 0.004, "Dark"),
            (0.0085, z, "Dark"), (0.0078, z + 0.004, "Dark"), (0.0, z + 0.004, "Dark"),
        ], segments=12)
        parts.append(clip)
    return join(parts, "Flagstick")


# ---------------------------------------------------------------------------
# 3. Cup: the green itself is not cut, so the cup is a flat disc exactly the
#    size of a real hole (108 mm across) floating 3 mm above the turf. In the
#    game a small shader paints the inside of the hole on it (dirt wall, the
#    white liner 25 mm down, the dark bottom), so it looks deep from any angle.
# ---------------------------------------------------------------------------

def cup():
    R = 0.054
    p = [(0.0, 0.003, "Hole")]
    for k in range(1, 4):
        p.append((R * k / 3.0, 0.003, "Hole"))
    o = lathe("Cup", list(reversed(p)), segments=48, angle_deg=80.0)
    # Make sure the disc faces up (lathe made it from the outside in).
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for f in bm.faces:
        if f.normal.z < 0:
            f.normal_flip()
    bm.to_mesh(o.data)
    bm.free()
    return o


# ---------------------------------------------------------------------------
# 4. Yardage post: a short square post with a sloped top, painted at runtime
#    (red / white / blue for 100 / 150 / 200), with a dark front plate for the
#    number. The plate faces -Y here, which is +Z in Godot (toward the player).
# ---------------------------------------------------------------------------

def yardage_post():
    w = 0.1
    post = rbox("YP_post", w, w, 0.38, loc=(0, 0, 0.09), bevel=0.012, segs=3, mat="Paint")
    # Slope the top: front edge lower than the back, so it faces up the fairway.
    bm = bmesh.new()
    bm.from_mesh(post.data)
    for v in bm.verts:
        if v.co.z > 0.22:
            v.co.z += (v.co.y / w) * 0.05   # back (+Y) higher, front (-Y) lower
    bm.to_mesh(post.data)
    bm.free()
    plate = rbox("YP_plate", 0.084, 0.008, 0.1, loc=(0, -w * 0.5 - 0.002, 0.18), bevel=0.004, segs=2, mat="Plate")
    # A dark band at the ground line, like a concrete footing collar.
    collar = rbox("YP_collar", w + 0.02, w + 0.02, 0.03, loc=(0, 0, 0.0), bevel=0.008, segs=2, mat="Dark")
    return join([post, plate, collar], "YardagePost")


# ---------------------------------------------------------------------------
# 5a. Tee-box bench: two dark cast-metal end frames, four seat slats and two
#     back slats in oiled hardwood. 1.5 m long, seat 0.45 m high. The seat
#     faces -Y here (+Z in Godot): people sit looking toward +Z.
# ---------------------------------------------------------------------------

def bench():
    L = 1.5
    parts = []
    # Seat slats (run along X), slightly spaced, seat height 0.45 m.
    for i, y in enumerate((-0.2, -0.11, -0.02, 0.07)):
        parts.append(rbox("seat%d" % i, L, 0.072, 0.03, loc=(0, y, 0.445), bevel=0.007, segs=2))
    # Back slats, leaning back by 15 degrees.
    for i, z in enumerate((0.62, 0.75)):
        lean = (z - 0.47) * math.tan(math.radians(15))
        parts.append(rbox("back%d" % i, L, 0.028, 0.095, loc=(0, 0.075 + lean, z), bevel=0.008, segs=2, rot=(-15, 0, 0)))
    # End frames: front leg, back leg that carries on up as the back support,
    # a seat rail and an arm rest.
    for side in (-1.0, 1.0):
        x = side * (L * 0.5 - 0.12)
        parts.append(rbox("legF", 0.05, 0.05, 0.43, loc=(x, -0.18, 0.215), bevel=0.01, segs=2, mat="Iron", rot=(-4, 0, 0)))
        parts.append(rbox("legB", 0.05, 0.05, 0.86, loc=(x, 0.12, 0.43), bevel=0.01, segs=2, mat="Iron", rot=(-12, 0, 0)))
        parts.append(rbox("rail", 0.05, 0.38, 0.04, loc=(x, -0.06, 0.41), bevel=0.008, segs=2, mat="Iron"))
        parts.append(rbox("foot", 0.07, 0.4, 0.025, loc=(x, -0.03, 0.0125), bevel=0.008, segs=2, mat="Iron"))
        parts.append(rbox("arm", 0.06, 0.42, 0.03, loc=(x + side * 0.02, -0.04, 0.66), bevel=0.012, segs=2, mat="Iron"))
        parts.append(rbox("armpost", 0.035, 0.035, 0.2, loc=(x + side * 0.02, -0.2, 0.56), bevel=0.008, segs=2, mat="Iron"))
    return join(parts, "Bench")


# ---------------------------------------------------------------------------
# 5b. Ball washer: a painted steel post on a small base plate, with a round
#     washer housing on top, a seam where the lid opens, and a plunger handle
#     you pump up and down to scrub the ball. About 1.1 m tall.
# ---------------------------------------------------------------------------

def ball_washer():
    parts = []
    parts.append(lathe("BW_base", [
        (0.0, 0.0, "Iron"), (0.09, 0.0, "Iron"), (0.092, 0.006, "Iron"),
        (0.088, 0.012, "Iron"), (0.04, 0.02, "Iron"), (0.0, 0.02, "Iron")], segments=24))
    parts.append(cyl("BW_post", 0.024, 0.0, 0.86, "Paint", segments=16))
    # Housing: a fat, rounded drum, with a dark seam band where the lid sits.
    z0, H, R = 0.84, 0.2, 0.085
    prof = [(0.0, z0, "Paint"), (0.03, z0, "Paint")]
    prof += arc(R - 0.02, z0 + 0.02, 0.02, 0.02, -90, 0, 3, "Paint")
    prof += [(R, z0 + H * 0.62, "Paint"), (R + 0.003, z0 + H * 0.64, "Dark"),
             (R + 0.003, z0 + H * 0.68, "Dark"), (R, z0 + H * 0.70, "Paint")]
    prof += arc(R - 0.025, z0 + H - 0.025, 0.025, 0.025, 0, 90, 4, "Paint")
    prof[-1] = (0.0, z0 + H, "Paint")
    parts.append(lathe("BW_drum", prof, segments=32, angle_deg=45.0))
    # Plunger rod and a black knob.
    parts.append(cyl("BW_rod", 0.007, z0 + H - 0.01, z0 + H + 0.1, "Metal", segments=12))
    knob = lathe("BW_knob", [(0.0, z0 + H + 0.095, "Dark")]
                 + arc(0.0, z0 + H + 0.12, 0.024, 0.025, -80, 80, 8, "Dark")
                 + [(0.0, z0 + H + 0.145, "Dark")], segments=20)
    parts.append(knob)
    # A small towel hook sticking out the side of the post.
    parts.append(rbox("BW_hook", 0.07, 0.012, 0.012, loc=(0.055, 0.0, 0.72), bevel=0.004, segs=2, mat="Metal"))
    return join(parts, "BallWasher")


# ---------------------------------------------------------------------------
# 6. Sprinkler-head cover: a low dark plastic disc, flush with the turf,
#    with a raised rim and a rubber cap in the middle. 11 cm across.
# ---------------------------------------------------------------------------

def sprinkler():
    p = [(0.0, -0.01, "Dark"), (0.056, -0.01, "Dark"), (0.056, 0.0, "Dark"),
         (0.054, 0.004, "Dark"), (0.05, 0.005, "Dark"), (0.046, 0.0035, "Plate"),
         (0.024, 0.0035, "Plate"), (0.022, 0.005, "Dark"), (0.019, 0.006, "Dark"),
         (0.0, 0.006, "Dark")]
    return lathe("Sprinkler", p, segments=32, angle_deg=50.0)


tee_marker()
flagstick()
cup()
yardage_post()
bench()
ball_washer()
sprinkler()

# Report triangle counts so they can be kept modest.
for ob in bpy.data.objects:
    if ob.type == "MESH":
        tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        print("%-12s %5d triangles" % (ob.name, tris))

bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=False, export_apply=True)
print("wrote", out)
