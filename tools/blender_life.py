"""Builds assets/life.glb: the meshes that bring the land around each hole to
life (scripts/course_life.gd):

  GolfCart        a two-seat golf cart with a canopy and two bags on the back
  UtilityCart     the greenkeepers' flatbed utility vehicle (with beacon)
  Mower           a ride-on fairway mower (its driver is a seated spectator
                  mesh from crowd.glb, placed by the game)
  Club_<kind>     a clubhouse in four styles: links (white walls, slate roof),
                  park (cream and brick, green roof, cupola), desert (adobe,
                  flat roofs, vigas) and lodge (stone and timber, steep roof)
  House_<kind>_A/B  two homes per style for the edge of the course
  Lighthouse      a striped coastal lighthouse with a keeper's cottage
  Rabbit, Squirrel  small animals for the parkland rough

Run with Blender 4.x (no window):

    blender -b --python tools/blender_life.py -- assets/life.glb

Then let Godot import it:  godot --headless --path . --import

Everything is original and made from simple shapes (boxes, cylinders,
spheres and hand-built roof prisms). Positions below are written in Godot's
frame (x = left/right, y = up, z = toward the front) and converted to
Blender's (x, -z, y); the glTF exporter turns them back, so in the game every
model's front faces +Z and its origin is on the ground at its centre.
Sizes are real metres: a cart is 2.4 m long, a clubhouse about 30 m wide.

Clubhouse fittings the game needs to know about (keep in sync with
scripts/course_life.gd): flag poles stand at CLUB_POLES (tops at POLE_H), and
the terrace floor is at TERRACE_Y between TERRACE_Z0 and TERRACE_Z1.
"""
import sys
import math
import bpy
import bmesh
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT = argv[0]

CLUB_POLES = [(-15.5, 15.0), (-13.5, 15.6), (-11.5, 16.2)]
POLE_H = 9.0
TERRACE_Y = 0.65
TERRACE_Z0 = 6.4
TERRACE_Z1 = 12.0


def B(p):
    """Godot (x, y, z) -> Blender (x, -z, y)."""
    return Vector((p[0], -p[2], p[1]))


def material(name, rgb, metal=0.0, rough=0.6, alpha=1.0, emit=None):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emit is not None:
        b.inputs["Emission Color"].default_value = (*emit, 1.0)
        b.inputs["Emission Strength"].default_value = 1.0
    return m


def set_smooth(obj, angle_deg=35.0):
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.use_auto_smooth = True
    obj.data.auto_smooth_angle = math.radians(angle_deg)


def box(c, size, mat, bevel=0.0, segs=1, rot_y=0.0):
    """Box centred at c (Godot frame) with size (x, y, z), turned rot_y
    radians about the vertical."""
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=B(c))
    ob = bpy.context.active_object
    ob.scale = (size[0], size[2], size[1])
    ob.rotation_euler = (0, 0, rot_y)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if bevel > 0:
        md = ob.modifiers.new("bev", "BEVEL")
        md.width = bevel
        md.segments = segs
        md.limit_method = "ANGLE"
        bpy.ops.object.modifier_apply(modifier="bev")
    ob.data.materials.append(mat)
    set_smooth(ob)
    return ob


def cyl(a, b, r, mat, seg=8, r2=None):
    """Cylinder (or cone, with r2) from point a to point b (Godot frame)."""
    a = B(a)
    b = B(b)
    d = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=seg, radius1=r, radius2=r if r2 is None else r2, depth=d.length, location=(a + b) / 2)
    ob = bpy.context.active_object
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    ob.data.materials.append(mat)
    set_smooth(ob, 50)
    return ob


def sphere(c, r, mat, seg=12, rings=8):
    """Ellipsoid at c with radii r = (x, y, z) in the Godot frame."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=rings, radius=1.0, location=B(c))
    ob = bpy.context.active_object
    ob.scale = (r[0], r[2], r[1])
    bpy.ops.object.transform_apply(scale=True)
    ob.data.materials.append(mat)
    set_smooth(ob, 80)
    return ob


def wheel(c, r, w, M):
    """A wheel on an axle along x: black tyre and a grey hub."""
    t = cyl((c[0] - w / 2, c[1], c[2]), (c[0] + w / 2, c[1], c[2]), r, M["Tyre"], 14)
    s = 1 if c[0] > 0 else -1
    h = cyl((c[0] + s * w / 2, c[1], c[2]), (c[0] + s * (w / 2 + 0.01), c[1], c[2]), r * 0.55, M["Hub"], 10)
    return [t, h]


def poly(verts, faces, mat, smooth=False):
    """A mesh from Godot-frame vertices and faces."""
    me = bpy.data.meshes.new("poly")
    me.from_pydata([B(v) for v in verts], [], faces)
    me.update()
    # Make every face point away from the middle of the shape.
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("poly", me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat)
    for p in me.polygons:
        p.use_smooth = smooth
    return ob


def gable_roof(cx, cz, w, d, y0, rise, over, mat, along_x=True, thick=0.18):
    """A pitched roof: ridge along x (or z), eaves at y0, overhang `over`."""
    hw = w / 2 + over
    hd = d / 2 + over
    if along_x:
        v = [(cx - hw, y0, cz - hd), (cx + hw, y0, cz - hd), (cx + hw, y0 + rise, cz), (cx - hw, y0 + rise, cz),
             (cx - hw, y0, cz + hd), (cx + hw, y0, cz + hd)]
        f = [(0, 1, 2, 3), (3, 2, 5, 4), (0, 3, 4), (1, 5, 2), (0, 4, 5, 1)]
    else:
        v = [(cx - hw, y0, cz - hd), (cx - hw, y0, cz + hd), (cx, y0 + rise, cz + hd), (cx, y0 + rise, cz - hd),
             (cx + hw, y0, cz - hd), (cx + hw, y0, cz + hd)]
        f = [(0, 1, 2, 3), (3, 2, 5, 4), (0, 3, 4), (1, 5, 2), (0, 4, 5, 1)]
    ob = poly(v, f, mat)
    md = ob.modifiers.new("sol", "SOLIDIFY")
    md.thickness = thick
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier="sol")
    return ob


def gable_ends(cx, cz, w, d, y0, rise, mat, along_x=True):
    """The triangular wall under each end of a gable roof."""
    obs = []
    for s in (-1, 1):
        if along_x:
            x = cx + s * w / 2
            v = [(x, y0, cz - d / 2), (x, y0, cz + d / 2), (x, y0 + rise * (1 - 0.0), cz)]
        else:
            z = cz + s * d / 2
            v = [(cx - w / 2, y0, z), (cx + w / 2, y0, z), (cx, y0 + rise, z)]
        ob = poly(v, [(0, 1, 2)], mat)
        md = ob.modifiers.new("sol", "SOLIDIFY")
        md.thickness = 0.2
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier="sol")
        obs.append(ob)
    return obs


def hip_roof(cx, cz, w, d, y0, rise, over, mat):
    """Hipped roof: four sloping sides meeting at a short ridge along x."""
    hw = w / 2 + over
    hd = d / 2 + over
    r = max(hw - hd, 0.2)
    v = [(cx - hw, y0, cz - hd), (cx + hw, y0, cz - hd), (cx + hw, y0, cz + hd), (cx - hw, y0, cz + hd),
         (cx - r, y0 + rise, cz), (cx + r, y0 + rise, cz)]
    f = [(0, 1, 5, 4), (2, 3, 4, 5), (1, 2, 5), (3, 0, 4), (0, 3, 2, 1)]
    return poly(v, f, mat)


def pyramid(cx, y0, cz, w, rise, mat):
    h = w / 2
    v = [(cx - h, y0, cz - h), (cx + h, y0, cz - h), (cx + h, y0, cz + h), (cx - h, y0, cz + h), (cx, y0 + rise, cz)]
    return poly(v, [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (0, 3, 2, 1)], mat)


def window(parts, c, w, h, face, M, frame="Trim", arch=False):
    """A window on a wall: dark glass with a frame and a sill. face is the
    wall's outward direction: "+z", "-z", "+x" or "-x"."""
    x, y, z = c
    t = 0.08
    if face in ("+z", "-z"):
        s = 1 if face == "+z" else -1
        parts.append(box((x, y, z + s * 0.03), (w, h, t), M["Glass"]))
        parts.append(box((x, y + h / 2 + 0.05, z + s * 0.06), (w + 0.2, 0.1, 0.1), M[frame]))
        parts.append(box((x, y - h / 2 - 0.06, z + s * 0.09), (w + 0.25, 0.08, 0.18), M[frame]))
        parts.append(box((x, y, z + s * 0.06), (0.06, h, 0.06), M[frame]))
        if h > 1.3:
            parts.append(box((x, y + h * 0.15, z + s * 0.06), (w, 0.05, 0.06), M[frame]))
        for e in (-1, 1):
            parts.append(box((x + e * (w / 2 + 0.04), y, z + s * 0.06), (0.08, h + 0.1, 0.08), M[frame]))
    else:
        s = 1 if face == "+x" else -1
        parts.append(box((x + s * 0.03, y, z), (t, h, w), M["Glass"]))
        parts.append(box((x + s * 0.06, y + h / 2 + 0.05, z), (0.1, 0.1, w + 0.2), M[frame]))
        parts.append(box((x + s * 0.09, y - h / 2 - 0.06, z), (0.18, 0.08, w + 0.25), M[frame]))
        parts.append(box((x + s * 0.06, y, z), (0.06, h, 0.06), M[frame]))
        for e in (-1, 1):
            parts.append(box((x + s * 0.06, y, z + e * (w / 2 + 0.04)), (0.08, h + 0.1, 0.08), M[frame]))


def join(objs, name):
    objs = [o for o in objs if o is not None]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    ob.data.name = name
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------

def golf_cart(M):
    p = []
    # Chassis and body shell (cream), front cowl rounded.
    p.append(box((0, 0.42, 0.0), (1.12, 0.34, 2.3), M["CartBody"], 0.08, 3))
    p.append(box((0, 0.72, 0.78), (1.08, 0.42, 0.62), M["CartBody"], 0.14, 4))
    p.append(box((0, 0.94, 0.62), (1.0, 0.06, 0.25), M["Dark"], 0.02, 1))   # dash
    p.append(box((0, 0.36, 1.13), (1.0, 0.2, 0.1), M["Dark"], 0.03, 2))     # bumper
    for s in (-1, 1):
        p.append(box((s * 0.36, 0.78, 1.09), (0.16, 0.08, 0.02), M["Lamp"], 0.02, 1))
    # Seat: base, cushion and back rest.
    p.append(box((0, 0.68, -0.18), (1.0, 0.36, 0.62), M["CartBody"], 0.05, 2))
    p.append(box((0, 0.9, -0.16), (0.98, 0.12, 0.56), M["Seat"], 0.04, 2))
    p.append(box((0, 1.22, -0.48), (0.98, 0.5, 0.1), M["Seat"], 0.04, 2))
    # Floor mat.
    p.append(box((0, 0.6, 0.3), (0.96, 0.02, 0.5), M["Dark"]))
    # Steering column and wheel (left seat).
    p.append(cyl((0.24, 0.9, 0.62), (0.26, 1.16, 0.42), 0.022, M["Dark"], 8))
    bpy.ops.mesh.primitive_torus_add(major_radius=0.17, minor_radius=0.018, major_segments=16, minor_segments=6, location=B((0.26, 1.17, 0.41)))
    t = bpy.context.active_object
    t.rotation_euler = (math.radians(60), 0, 0)
    bpy.ops.object.transform_apply(rotation=True)
    t.data.materials.append(M["Dark"])
    p.append(t)
    # Canopy: four struts and a white roof.
    for x, z in ((0.5, 0.92), (-0.5, 0.92), (0.5, -0.6), (-0.5, -0.6)):
        top = (x * 0.96, 1.92, z * (0.92 if z > 0 else 1.0))
        p.append(cyl((x, 0.8 if z > 0 else 0.75, z), top, 0.022, M["Strut"], 8))
    p.append(box((0, 1.96, 0.12), (1.22, 0.08, 1.95), M["Roof"], 0.04, 2))
    # Windscreen: a thin slightly tinted pane.
    p.append(box((0, 1.42, 0.9), (1.0, 0.95, 0.02), M["Screen"], 0.0))
    # Bag rack and two golf bags standing on the back.
    p.append(box((0, 0.66, -0.95), (0.9, 0.1, 0.4), M["Dark"], 0.02, 1))
    for x, col in ((-0.22, "Bag1"), (0.22, "Bag2")):
        p.append(cyl((x, 0.66, -0.98), (x, 1.5, -0.88), 0.12, M[col], 12))
        p.append(cyl((x, 1.5, -0.88), (x, 1.62, -0.86), 0.13, M["Trim"], 12))
        for k in range(3):
            xx = x + (k - 1) * 0.06
            p.append(sphere((xx, 1.7, -0.86 + (k % 2) * 0.04), (0.045, 0.055, 0.045), M["Cover"], 8, 6))
    # Wheels.
    for x in (-0.52, 0.52):
        for z in (-0.72, 0.74):
            p += wheel((x, 0.22, z), 0.22, 0.18, M)
    return join(p, "GolfCart")


def utility_cart(M):
    p = []
    p.append(box((0, 0.48, 0.1), (1.24, 0.36, 2.7), M["UtilBody"], 0.06, 2))
    p.append(box((0, 0.8, 0.95), (1.2, 0.5, 0.7), M["UtilBody"], 0.12, 3))
    p.append(box((0, 0.42, 1.48), (1.1, 0.2, 0.1), M["Dark"], 0.03, 1))
    for s in (-1, 1):
        p.append(box((s * 0.4, 0.86, 1.31), (0.16, 0.08, 0.02), M["Lamp"], 0.02, 1))
    p.append(box((0, 0.78, 0.2), (1.1, 0.34, 0.55), M["Dark"], 0.04, 2))
    p.append(box((0, 0.98, 0.22), (1.06, 0.1, 0.5), M["Seat"], 0.04, 2))
    p.append(box((0, 1.28, -0.04), (1.06, 0.5, 0.1), M["Seat"], 0.04, 2))
    # Roll cage and roof.
    for x in (-0.58, 0.58):
        p.append(cyl((x, 0.66, 0.82), (x * 0.95, 1.95, 0.62), 0.03, M["Dark"], 8))
        p.append(cyl((x, 0.66, -0.1), (x * 0.95, 1.95, -0.1), 0.03, M["Dark"], 8))
    p.append(box((0, 1.97, 0.26), (1.2, 0.06, 0.9), M["Dark"], 0.02, 1))
    # Orange beacon on the roof.
    p.append(cyl((0.42, 2.0, -0.05), (0.42, 2.12, -0.05), 0.06, M["Beacon"], 10))
    # Flatbed with low sides, carrying sand bags, a rake and a hose reel.
    p.append(box((0, 0.74, -0.85), (1.24, 0.08, 1.3), M["Bed"], 0.02, 1))
    for s in (-1, 1):
        p.append(box((s * 0.6, 0.92, -0.85), (0.04, 0.3, 1.3), M["Bed"]))
    p.append(box((0, 0.92, -1.48), (1.24, 0.3, 0.04), M["Bed"]))
    for k in range(3):
        p.append(box((-0.3 + k * 0.3, 0.88, -1.1), (0.26, 0.16, 0.42), M["Sack"], 0.06, 2))
    p.append(cyl((0.35, 0.85, -0.25), (0.35, 0.85, -1.4), 0.015, M["Wood"], 6))
    p.append(box((0.35, 0.85, -1.42), (0.5, 0.04, 0.05), M["Dark"]))
    bpy.ops.mesh.primitive_torus_add(major_radius=0.2, minor_radius=0.07, major_segments=16, minor_segments=8, location=B((-0.25, 0.98, -0.55)))
    t = bpy.context.active_object
    t.data.materials.append(M["Hose"])
    p.append(t)
    for x in (-0.56, 0.56):
        for z in (-0.85, 0.92):
            p += wheel((x, 0.25, z), 0.25, 0.22, M)
    return join(p, "UtilityCart")


def mower(M):
    """Ride-on fairway mower: three reel units out front, seat in the
    middle over the engine, a roll-over bar behind. The driver sits at
    MOWER_SEAT (0, 1.0, -0.15) in course_life.gd."""
    p = []
    p.append(box((0, 0.62, -0.25), (1.0, 0.5, 1.5), M["MowerBody"], 0.1, 3))
    p.append(box((0, 0.95, -0.15), (0.7, 0.12, 0.5), M["Seat"], 0.04, 2))
    p.append(box((0, 1.25, -0.42), (0.62, 0.5, 0.1), M["Seat"], 0.04, 2))
    p.append(box((0, 0.85, 0.55), (0.6, 0.6, 0.35), M["MowerBody"], 0.1, 3))
    p.append(cyl((0, 1.1, 0.5), (0, 1.3, 0.38), 0.025, M["Dark"], 8))
    bpy.ops.mesh.primitive_torus_add(major_radius=0.16, minor_radius=0.016, major_segments=16, minor_segments=6, location=B((0, 1.31, 0.37)))
    t = bpy.context.active_object
    t.rotation_euler = (math.radians(55), 0, 0)
    bpy.ops.object.transform_apply(rotation=True)
    t.data.materials.append(M["Dark"])
    p.append(t)
    # Roll bar.
    for x in (-0.45, 0.45):
        p.append(cyl((x, 0.7, -0.75), (x, 2.0, -0.75), 0.035, M["Dark"], 8))
    p.append(cyl((-0.45, 2.0, -0.75), (0.45, 2.0, -0.75), 0.035, M["Dark"], 8))
    # Reel units: three yellow cylinders with guards, two front one middle.
    for x, z in ((-0.62, 1.05), (0.62, 1.05), (0.0, 0.85)):
        p.append(cyl((x - 0.36, 0.17, z), (x + 0.36, 0.17, z), 0.15, M["Reel"], 12))
        p.append(box((x, 0.32, z - 0.02), (0.78, 0.06, 0.38), M["MowerBody"], 0.03, 1))
    p.append(box((0, 0.36, 0.75), (1.6, 0.06, 0.1), M["Dark"]))
    for x in (-0.55, 0.55):
        p += wheel((x, 0.32, 0.25), 0.32, 0.26, M)
    for x in (-0.45, 0.45):
        p += wheel((x, 0.22, -0.82), 0.22, 0.18, M)
    return join(p, "Mower")


# ---------------------------------------------------------------------------
# Buildings
# ---------------------------------------------------------------------------

STYLES = {
    # walls, lower walls, trim, roof, roof kind
    "links": {"wall": "WhiteWall", "base": "Stone", "trim": "Trim", "roof": "Slate", "kind": "gable"},
    "park": {"wall": "CreamWall", "base": "Brick", "trim": "Trim", "roof": "GreenRoof", "kind": "hip"},
    "desert": {"wall": "Adobe", "base": "AdobeDark", "trim": "Wood", "roof": "Terracotta", "kind": "flat"},
    "lodge": {"wall": "Timber", "base": "Stone", "trim": "TimberTrim", "roof": "DarkRoof", "kind": "steep"},
}


def flat_roof(p, cx, cz, w, d, y0, M, st, parapet=0.6):
    """Flat roof with a parapet and wooden beams (vigas) poking out."""
    p.append(box((cx, y0 + 0.1, cz), (w, 0.2, d), M["RoofFlat"]))
    for s in (-1, 1):
        p.append(box((cx, y0 + parapet / 2, cz + s * d / 2), (w + 0.3, parapet, 0.3), M[st["wall"]], 0.12, 3))
        p.append(box((cx + s * w / 2, y0 + parapet / 2, cz), (0.3, parapet, d + 0.3), M[st["wall"]], 0.12, 3))
    n = int(w / 1.4)
    for i in range(n):
        x = cx - w / 2 + 0.7 + i * 1.4
        p.append(cyl((x, y0 - 0.35, cz + d / 2 - 0.1), (x, y0 - 0.35, cz + d / 2 + 0.45), 0.1, M["Wood"], 6))


def roof_over(p, cx, cz, w, d, y0, M, st, scale=1.0):
    k = st["kind"]
    if k == "flat":
        flat_roof(p, cx, cz, w, d, y0, M, st)
    elif k == "hip":
        p.append(hip_roof(cx, cz, w, d, y0, 2.4 * scale, 0.7, M[st["roof"]]))
    elif k == "steep":
        rise = d * 0.55
        p.append(gable_roof(cx, cz, w, d, y0, rise, 0.9, M[st["roof"]], True, 0.25))
        p += gable_ends(cx, cz, w, d, y0, rise, M[st["wall"]], True)
    else:
        rise = d * 0.38
        p.append(gable_roof(cx, cz, w, d, y0, rise, 0.5, M[st["roof"]], True))
        p += gable_ends(cx, cz, w, d, y0, rise, M[st["wall"]], True)


def clubhouse(kind, M):
    st = STYLES[kind]
    p = []
    W, D, H = 30.0, 12.0, 4.4
    y0 = 0.6
    # Plinth going well below ground so sloping sites never show a gap.
    p.append(box((0, -0.6, 0), (W + 0.6, 2.4, D + 0.6), M[st["base"]]))
    # Main wing.
    p.append(box((0, y0 + H / 2, 0), (W, H, D), M[st["wall"]]))
    if kind == "lodge":
        p.append(box((0, y0 + 0.7, 0), (W + 0.1, 1.4, D + 0.1), M["Stone"]))
    if kind == "park":
        # Brick lower band and quoins.
        p.append(box((0, y0 + 0.5, 0), (W + 0.08, 1.0, D + 0.08), M["Brick"]))
        for x in (-W / 2, W / 2):
            for z in (-D / 2, D / 2):
                p.append(box((x, y0 + H / 2, z), (0.5, H, 0.5), M["Brick"]))
    # Central upper storey.
    cw, cd, ch = 11.0, 10.0, 3.4
    p.append(box((0, y0 + H + ch / 2, -0.5), (cw, ch, cd), M[st["wall"]]))
    if kind == "flat" or st["kind"] == "flat":
        roof_over(p, 0, 0, W, D, y0 + H, M, st)
        roof_over(p, 0, -0.5, cw, cd, y0 + H + ch, M, st)
        # A round tower with a domed lantern at one end.
        p.append(cyl((W / 2 - 2.5, y0, 2.0), (W / 2 - 2.5, y0 + H + 4.2, 2.0), 2.0, M[st["wall"]], 20))
        p.append(sphere((W / 2 - 2.5, y0 + H + 4.2, 2.0), (2.0, 1.4, 2.0), M["Terracotta"], 16, 8))
        # Shaded arcade (portal) along the front.
        for i in range(9):
            x = -12 + i * 3.0
            p.append(box((x, y0 + 1.6, D / 2 + 2.6), (0.6, 3.2, 0.6), M[st["wall"]], 0.15, 3))
        p.append(box((0, y0 + 3.45, D / 2 + 1.6), (27.0, 0.5, 2.8), M[st["wall"]], 0.1, 2))
        for i in range(18):
            x = -12.8 + i * 1.5
            p.append(cyl((x, y0 + 3.6, D / 2 + 0.2), (x, y0 + 3.6, D / 2 + 3.3), 0.08, M["Wood"], 6))
    else:
        roof_over(p, 0, 0, W, D, y0 + H, M, st)
        roof_over(p, 0, -0.5, cw, cd, y0 + H + ch, M, st, 0.9)
    if kind == "park":
        # Clock cupola on the ridge.
        cy = y0 + H + ch + 2.2
        p.append(box((0, cy + 0.8, -0.5), (1.6, 1.6, 1.6), M["Trim"]))
        p.append(pyramid(0, cy + 1.6, -0.5, 2.1, 1.6, M["GreenRoof"]))
        p.append(cyl((0, cy + 0.9, 0.31), (0, cy + 0.9, 0.33), 0.5, M["Clock"], 16))
        p.append(cyl((0, cy + 3.2, -0.5), (0, cy + 4.0, -0.5), 0.04, M["Dark"], 6))
    if kind == "lodge":
        # A tall glass gable over the entrance, timber frame on the glass.
        gz = D / 2 + 0.3
        rise = 4.2
        v = [(-4.5, y0 + 0.3, gz), (4.5, y0 + 0.3, gz), (4.5, y0 + H, gz), (0, y0 + H + rise, gz), (-4.5, y0 + H, gz)]
        p.append(poly(v, [(0, 1, 2, 3, 4)], M["Glass"]))
        p.append(gable_roof(0, gz - 2.0, 10.0, 4.6, y0 + H - 0.3, rise + 0.3, 0.6, M["DarkRoof"], False, 0.25))
        for x in (-4.5, -1.5, 1.5, 4.5):
            top = y0 + H + rise * (1 - abs(x) / 4.5)
            p.append(box((x, (y0 + top) / 2, gz + 0.08), (0.22, top - y0, 0.22), M["TimberTrim"]))
        p.append(box((0, y0 + H, gz + 0.08), (9.2, 0.22, 0.22), M["TimberTrim"]))
        # Stone chimney.
        p.append(box((-W / 2 + 3, y0 + H + 3.0, -2), (1.6, 7.0, 1.4), M["Stone"]))
    else:
        # Chimneys.
        for x in (-W / 2 + 4, W / 2 - 5):
            p.append(box((x, y0 + H + 2.2, -2.5), (0.9, 3.0, 0.9), M["Brick" if kind == "park" else st["wall"]]))
    # Windows, front: tall ones either side of the doors.
    for i in range(10):
        x = -13.0 + i * 2.6
        if abs(x) < 2.0 or (kind == "lodge" and abs(x) < 5.0):
            continue
        window(p, (x, y0 + 2.0, D / 2), 1.5, 2.3 if kind != "desert" else 1.9, "+z", M, st["trim"])
    for x in (-3.3, 0.0, 3.3):
        window(p, (x, y0 + H + 1.6, cd / 2 - 0.5), 1.4, 1.5, "+z", M, st["trim"])
    # Back and side windows.
    for i in range(7):
        window(p, (-12.0 + i * 4.0, y0 + 2.0, -D / 2), 1.3, 1.7, "-z", M, st["trim"])
    for s, f in ((-1, "-x"), (1, "+x")):
        for z in (-3.0, 2.5):
            window(p, (s * W / 2, y0 + 2.0, z), 1.3, 1.7, f, M, st["trim"])
    # Double door with a canopy.
    p.append(box((0, y0 + 1.3, D / 2 + 0.04), (2.4, 2.6, 0.1), M["Door"]))
    p.append(box((0, y0 + 1.3, D / 2 + 0.1), (0.06, 2.6, 0.06), M["Dark"]))
    if kind != "lodge":
        p.append(box((0, y0 + 2.9, D / 2 + 0.9), (4.2, 0.18, 1.9), M[st["trim"]], 0.05, 2))
    # Terrace: deck, railing, steps, parasol tables.
    tz = (TERRACE_Z0 + TERRACE_Z1) / 2
    td = TERRACE_Z1 - TERRACE_Z0
    p.append(box((-1.0, TERRACE_Y - 1.0, tz), (26.0, 2.0, td), M[st["base"]]))
    p.append(box((-1.0, TERRACE_Y - 0.05, tz), (25.8, 0.1, td - 0.2), M["Deck"]))
    rail_y = TERRACE_Y + 1.0
    for x0, x1, z0, z1 in ((-14.0, -2.0, TERRACE_Z1, TERRACE_Z1), (2.0, 12.0, TERRACE_Z1, TERRACE_Z1),
                           (-14.0, -14.0, TERRACE_Z0, TERRACE_Z1), (12.0, 12.0, TERRACE_Z0, TERRACE_Z1)):
        p.append(cyl((x0, rail_y, z0), (x1, rail_y, z1), 0.05, M["Rail"], 6))
        L = math.hypot(x1 - x0, z1 - z0)
        n = max(int(L / 1.5), 1)
        for k in range(n + 1):
            t = k / n
            p.append(cyl((x0 + (x1 - x0) * t, TERRACE_Y, z0 + (z1 - z0) * t), (x0 + (x1 - x0) * t, rail_y, z0 + (z1 - z0) * t), 0.04, M["Rail"], 6))
    for k in range(4):
        p.append(box((0, TERRACE_Y - 0.17 * (k + 1), TERRACE_Z1 + 0.2 + 0.35 * k), (4.0, 0.17, 0.35), M[st["base"]]))
    canopies = ["Parasol1", "Parasol2"]
    for i, x in enumerate((-11.5, -7.0, 6.0, 9.8)):
        z = tz + (0.6 if i % 2 else -0.4)
        p.append(cyl((x, TERRACE_Y, z), (x, TERRACE_Y + 0.75, z), 0.05, M["Dark"], 6))
        p.append(cyl((x, TERRACE_Y + 0.75, z), (x, TERRACE_Y + 0.79, z), 0.5, M["TableTop"], 14))
        p.append(cyl((x, TERRACE_Y + 0.79, z), (x, TERRACE_Y + 2.5, z), 0.025, M["Rail"], 6))
        p.append(cyl((x, TERRACE_Y + 2.05, z), (x, TERRACE_Y + 2.55, z), 1.3, M[canopies[i % 2]], 8, 0.04))
        for a in range(4):
            ang = a * math.pi / 2 + 0.4
            cx = x + math.cos(ang) * 0.85
            cz = z + math.sin(ang) * 0.85
            p.append(box((cx, TERRACE_Y + 0.45, cz), (0.42, 0.06, 0.42), M["Chair"]))
            p.append(box((cx + math.cos(ang) * 0.19, TERRACE_Y + 0.7, cz + math.sin(ang) * 0.19), (0.42 if abs(math.sin(ang)) > 0.7 else 0.06, 0.5, 0.06 if abs(math.sin(ang)) > 0.7 else 0.42), M["Chair"]))
    # Planters with shrubs flanking the steps.
    for x in (-2.6, 2.6):
        p.append(box((x, TERRACE_Y + 0.3, TERRACE_Z1 - 0.5), (0.8, 0.6, 0.8), M[st["base"]]))
        p.append(sphere((x, TERRACE_Y + 0.95, TERRACE_Z1 - 0.5), (0.5, 0.45, 0.5), M["Shrub"], 10, 6))
    # Flag poles with a white ball on top (the flags are hung in the game).
    for x, z in CLUB_POLES:
        p.append(cyl((x, -0.3, z), (x, POLE_H, z), 0.06, M["Pole"], 8, 0.04))
        p.append(sphere((x, POLE_H + 0.06, z), (0.09, 0.09, 0.09), M["Pole"], 8, 6))
        p.append(cyl((x, -0.2, z), (x, 0.15, z), 0.3, M["Stone"], 10))
    return join(p, "Club_" + kind)


def house(kind, variant, M):
    st = STYLES[kind]
    p = []
    if kind == "desert":
        W, D, H = (13.0, 9.0, 3.4) if variant == "A" else (10.0, 10.0, 3.2)
    elif kind == "links":
        W, D, H = (10.0, 6.0, 2.8) if variant == "A" else (8.0, 6.5, 3.0)
    elif kind == "lodge":
        W, D, H = (11.0, 9.0, 3.2) if variant == "A" else (9.0, 8.0, 5.6)
    else:
        W, D, H = (11.0, 8.5, 5.8) if variant == "A" else (12.0, 9.0, 3.2)
    y0 = 0.3
    p.append(box((0, -0.8, 0), (W + 0.4, 2.2, D + 0.4), M[st["base"]]))
    p.append(box((0, y0 + H / 2, 0), (W, H, D), M[st["wall"]]))
    if kind == "lodge":
        p.append(box((0, y0 + 0.6, 0), (W + 0.1, 1.2, D + 0.1), M["Stone"]))
    roof_over(p, 0, 0, W, D, y0 + H, M, st)
    if kind == "desert":
        # A second, smaller block on top and a walled courtyard.
        if variant == "A":
            p.append(box((-W / 4, y0 + H + 1.5, -1.0), (W / 2.2, 3.0, D / 1.8), M[st["wall"]]))
            flat_roof(p, -W / 4, -1.0, W / 2.2, D / 1.8, y0 + H + 3.0, M, st)
        p.append(box((W / 2 + 3.0, 0.7, 1.0), (0.4, 1.4, D + 2.0), M[st["wall"]], 0.15, 3))
        p.append(box((W / 2 + 1.5, 0.7, D / 2 + 2.0), (3.4, 1.4, 0.4), M[st["wall"]], 0.15, 3))
    elif kind == "links":
        # Chimneys at both ends.
        for s in (-1, 1):
            p.append(box((s * (W / 2 - 0.5), y0 + H + 1.9, 0), (0.8, 2.6, 1.1), M[st["wall"]]))
            p.append(cyl((s * (W / 2 - 0.5), y0 + H + 3.2, 0), (s * (W / 2 - 0.5), y0 + H + 3.5, 0), 0.14, M["Terracotta"], 8))
    else:
        p.append(box((W / 2 - 1.5, y0 + H + 2.0, -1.0), (0.9, 3.4, 0.9), M["Brick" if kind == "park" else "Stone"]))
    # Door, porch and windows.
    p.append(box((0.8, y0 + 1.05, D / 2 + 0.04), (1.0, 2.1, 0.1), M["Door"]))
    if kind in ("park", "lodge"):
        p.append(box((0.8, y0 + 2.5, D / 2 + 0.8), (2.6, 0.15, 1.6), M[st["roof"]]))
        for s in (-1, 1):
            p.append(cyl((0.8 + s * 1.15, y0, D / 2 + 1.5), (0.8 + s * 1.15, y0 + 2.45, D / 2 + 1.5), 0.07, M[st["trim"]], 8))
    for x in (-W / 2 + 1.6, -W / 2 + 4.0, W / 2 - 1.8):
        if abs(x - 0.8) < 1.4:
            continue
        window(p, (x, y0 + 1.5, D / 2), 1.2, 1.3, "+z", M, st["trim"])
        window(p, (x, y0 + 1.5, -D / 2), 1.2, 1.3, "-z", M, st["trim"])
    if H > 5.0:
        for x in (-W / 2 + 1.6, 0.0, W / 2 - 1.8):
            window(p, (x, y0 + H - 1.3, D / 2), 1.1, 1.2, "+z", M, st["trim"])
    for s, f in ((-1, "-x"), (1, "+x")):
        window(p, (s * W / 2, y0 + 1.5, 0.0), 1.1, 1.2, f, M, st["trim"])
    if kind == "lodge" and variant == "B":
        # Balcony across the front at the upper floor.
        p.append(box((0, y0 + 3.0, D / 2 + 0.7), (W - 0.6, 0.15, 1.4), M["TimberTrim"]))
        p.append(box((0, y0 + 3.6, D / 2 + 1.35), (W - 0.6, 0.08, 0.08), M["TimberTrim"]))
        for k in range(7):
            x = -W / 2 + 0.6 + k * (W - 1.2) / 6
            p.append(box((x, y0 + 3.3, D / 2 + 1.35), (0.08, 0.6, 0.08), M["TimberTrim"]))
    return join(p, "House_%s_%s" % (kind, variant))


def lighthouse(M):
    p = []
    h = 21.0
    n = 6
    for i in range(n):
        y0 = 1.0 + h * i / n
        y1 = 1.0 + h * (i + 1) / n
        r0 = 2.6 - 1.0 * i / n
        r1 = 2.6 - 1.0 * (i + 1) / n
        p.append(cyl((0, y0, 0), (0, y1, 0), r0, M["Red" if i % 2 else "WhiteWall"], 20, r1))
    p.append(cyl((0, -1.0, 0), (0, 1.0, 0), 3.0, M["Stone"], 20))
    top = 1.0 + h
    p.append(cyl((0, top, 0), (0, top + 0.3, 0), 2.3, M["Dark"], 20))
    for k in range(16):
        a = k / 16 * math.tau
        p.append(cyl((math.cos(a) * 2.2, top + 0.3, math.sin(a) * 2.2), (math.cos(a) * 2.2, top + 1.2, math.sin(a) * 2.2), 0.03, M["Dark"], 4))
    p.append(cyl((0, top + 1.2, 0), (0, top + 1.25, 0), 2.25, M["Dark"], 20))
    p.append(cyl((0, top + 0.3, 0), (0, top + 2.6, 0), 1.25, M["LampGlass"], 14))
    p.append(cyl((0, top + 2.6, 0), (0, top + 3.8, 0), 1.45, M["Dark"], 14, 0.2))
    p.append(sphere((0, top + 3.9, 0), (0.25, 0.25, 0.25), M["Dark"], 8, 6))
    # Keeper's cottage beside it.
    p.append(box((5.5, -0.4, 0), (7.4, 2.0, 5.4), M["Stone"]))
    p.append(box((5.5, 2.0, 0), (7.0, 3.0, 5.0), M["WhiteWall"]))
    p.append(gable_roof(5.5, 0, 7.0, 5.0, 3.5, 2.0, 0.4, M["Slate"], True))
    p += gable_ends(5.5, 0, 7.0, 5.0, 3.5, 2.0, M["WhiteWall"], True)
    for x in (3.6, 7.4):
        window(p, (x, 2.0, 2.5), 1.0, 1.1, "+z", M, "Trim")
    return join(p, "Lighthouse")


# ---------------------------------------------------------------------------
# Small animals
# ---------------------------------------------------------------------------

def rabbit(M):
    p = []
    p.append(sphere((0, 0.13, -0.02), (0.085, 0.1, 0.15), M["Fur"], 12, 8))
    p.append(sphere((0, 0.21, 0.12), (0.055, 0.055, 0.065), M["Fur"], 10, 8))
    for s in (-1, 1):
        p.append(sphere((s * 0.022, 0.31, 0.1), (0.016, 0.07, 0.03), M["Fur"], 8, 6))
        p.append(sphere((s * 0.035, 0.225, 0.16), (0.008, 0.008, 0.008), M["Dark"], 6, 4))
        p.append(sphere((s * 0.05, 0.05, -0.04), (0.03, 0.05, 0.09), M["Fur"], 8, 6))
    p.append(sphere((0, 0.15, -0.17), (0.035, 0.035, 0.03), M["Tail"], 8, 6))
    return join(p, "Rabbit")


def squirrel(M):
    p = []
    p.append(sphere((0, 0.1, 0.0), (0.05, 0.07, 0.09), M["SqFur"], 10, 8))
    p.append(sphere((0, 0.17, 0.08), (0.04, 0.04, 0.05), M["SqFur"], 10, 8))
    for s in (-1, 1):
        p.append(sphere((s * 0.02, 0.215, 0.07), (0.012, 0.02, 0.01), M["SqFur"], 6, 4))
        p.append(sphere((s * 0.025, 0.18, 0.12), (0.006, 0.006, 0.006), M["Dark"], 6, 4))
    # Bushy tail curling up over the back.
    pts = [(0, 0.08, -0.1), (0, 0.16, -0.17), (0, 0.27, -0.16), (0, 0.33, -0.1)]
    for i, c in enumerate(pts):
        r = 0.045 + 0.012 * i
        p.append(sphere(c, (r * 0.8, r, r), M["SqFur"], 8, 6))
    return join(p, "Squirrel")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = {
        "CartBody": material("CartBody", (0.92, 0.91, 0.86), 0.0, 0.35),
        "Roof": material("CartRoof", (0.93, 0.93, 0.9), 0.0, 0.5),
        "Seat": material("CartSeat", (0.12, 0.2, 0.16), 0.0, 0.6),
        "Strut": material("Strut", (0.7, 0.71, 0.72), 0.8, 0.35),
        "Screen": material("Screen", (0.5, 0.6, 0.65), 0.0, 0.1),
        "Lamp": material("Lamp", (0.95, 0.95, 0.85), 0.0, 0.2, emit=(0.5, 0.5, 0.45)),
        "Tyre": material("Tyre", (0.05, 0.05, 0.05), 0.0, 0.8),
        "Hub": material("Hub", (0.6, 0.6, 0.62), 0.7, 0.4),
        "Dark": material("Dark", (0.04, 0.04, 0.045), 0.0, 0.55),
        "Bag1": material("Bag1", (0.08, 0.14, 0.32), 0.0, 0.4),
        "Bag2": material("Bag2", (0.55, 0.1, 0.08), 0.0, 0.4),
        "Trim": material("Trim", (0.94, 0.94, 0.91), 0.0, 0.5),
        "Cover": material("Cover", (0.85, 0.82, 0.7), 0.0, 0.9),
        "UtilBody": material("UtilBody", (0.16, 0.36, 0.2), 0.0, 0.45),
        "Beacon": material("Beacon", (1.0, 0.55, 0.05), 0.0, 0.3, emit=(0.9, 0.4, 0.02)),
        "Bed": material("Bed", (0.3, 0.31, 0.3), 0.5, 0.5),
        "Sack": material("Sack", (0.85, 0.78, 0.6), 0.0, 0.95),
        "Wood": material("Wood", (0.45, 0.3, 0.18), 0.0, 0.8),
        "Hose": material("Hose", (0.15, 0.45, 0.15), 0.0, 0.5),
        "MowerBody": material("MowerBody", (0.2, 0.42, 0.18), 0.0, 0.4),
        "Reel": material("Reel", (0.95, 0.78, 0.1), 0.2, 0.4),
        "WhiteWall": material("WhiteWall", (0.92, 0.91, 0.87), 0.0, 0.85),
        "CreamWall": material("CreamWall", (0.88, 0.82, 0.68), 0.0, 0.85),
        "Adobe": material("Adobe", (0.80, 0.62, 0.45), 0.0, 0.95),
        "AdobeDark": material("AdobeDark", (0.62, 0.45, 0.32), 0.0, 0.95),
        "Timber": material("Timber", (0.42, 0.28, 0.17), 0.0, 0.8),
        "TimberTrim": material("TimberTrim", (0.26, 0.17, 0.1), 0.0, 0.8),
        "Stone": material("Stone", (0.5, 0.48, 0.44), 0.0, 0.95),
        "Brick": material("Brick", (0.55, 0.25, 0.18), 0.0, 0.9),
        "Slate": material("Slate", (0.2, 0.22, 0.25), 0.0, 0.7),
        "GreenRoof": material("GreenRoof", (0.16, 0.3, 0.22), 0.3, 0.55),
        "Terracotta": material("Terracotta", (0.68, 0.32, 0.18), 0.0, 0.8),
        "DarkRoof": material("DarkRoof", (0.18, 0.15, 0.13), 0.0, 0.8),
        "RoofFlat": material("RoofFlat", (0.55, 0.5, 0.45), 0.0, 0.95),
        "Glass": material("Glass", (0.08, 0.12, 0.16), 0.3, 0.08),
        "Door": material("Door", (0.3, 0.17, 0.1), 0.0, 0.5),
        "Clock": material("Clock", (0.95, 0.94, 0.88), 0.0, 0.4),
        "Deck": material("Deck", (0.55, 0.42, 0.3), 0.0, 0.8),
        "Rail": material("Rail", (0.92, 0.92, 0.9), 0.3, 0.4),
        "TableTop": material("TableTop", (0.9, 0.9, 0.88), 0.0, 0.4),
        "Parasol1": material("Parasol1", (0.12, 0.3, 0.22), 0.0, 0.8),
        "Parasol2": material("Parasol2", (0.92, 0.9, 0.82), 0.0, 0.8),
        "Chair": material("Chair", (0.2, 0.2, 0.22), 0.4, 0.5),
        "Shrub": material("Shrub", (0.14, 0.3, 0.12), 0.0, 0.9),
        "Pole": material("Pole", (0.92, 0.92, 0.92), 0.6, 0.3),
        "Red": material("Red", (0.72, 0.1, 0.08), 0.0, 0.6),
        "LampGlass": material("LampGlass", (0.95, 0.9, 0.65), 0.0, 0.1, emit=(0.9, 0.8, 0.45)),
        "Fur": material("Fur", (0.45, 0.36, 0.27), 0.0, 1.0),
        "Tail": material("Tail", (0.92, 0.9, 0.86), 0.0, 1.0),
        "SqFur": material("SqFur", (0.42, 0.3, 0.2), 0.0, 1.0),
    }
    golf_cart(M)
    utility_cart(M)
    mower(M)
    for k in ("links", "park", "desert", "lodge"):
        clubhouse(k, M)
        house(k, "A", M)
        house(k, "B", M)
    lighthouse(M)
    rabbit(M)
    squirrel(M)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=False, export_apply=True)


main()
