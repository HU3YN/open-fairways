"""Builds assets/trophies.glb: the four championship trophies, modelled in
Blender. All four designs are original to Open Fairways.

Run with Blender 4.x (no window):

    blender -b --python tools/blender_trophies.py -- assets/trophies.glb

The file holds four root objects, one per trophy, each a single mesh with a
few named materials:

  FoundersBowl      The Founders Invitational: a polished silver rose bowl
                    with a fluted rim, on a dark walnut plinth with a silver
                    band.
  SummitShield      The Summit Championship: a large round silver salver
                    standing upright on a walnut stand, with engraved rings
                    and a raised mountain-ridge relief in the middle.
  LighthouseTrophy  The Seaboard Open: a silver lighthouse on a rocky silver
                    base, with a gold lantern room on top.
  ContinentalSpire  The Continental Championship: a tall gold obelisk with a
                    sunburst near the top, on a stepped black stone base.

Each is built at the world origin with its base on the ground (Blender
Z = 0) and its front facing -Y, so after the glTF exporter's axis change
(Blender X, Y, Z -> Godot X, Z, -Y) the base sits on Godot y = 0 and the
front faces Godot +Z. Sizes are real sizes in metres (0.55 - 0.7 m tall).

Shapes are made the same ways as tools/blender_props.py: lathe() spins a
side profile around an axis (bowls, towers, the salver), and boxes get a
Bevel modifier so no edge is sharp. Everything is smooth shaded; the high
segment counts keep the silver's reflections clean.
"""
import math
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

out = sys.argv[sys.argv.index("--") + 1]

bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------------------
# Materials (Godot imports these as StandardMaterial3D: metallic and
# roughness carry straight over).
# ---------------------------------------------------------------------------

def material(name, rgb, metal, rough, emit=None, emit_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1.0)
        b.inputs["Emission Strength"].default_value = emit_strength
    return m


MAT = {
    # Polished sterling silver and a brushed (satin) finish for contrast.
    "Silver": material("Silver", (0.93, 0.93, 0.95), 1.0, 0.13),
    "SilverSatin": material("SilverSatin", (0.72, 0.73, 0.76), 1.0, 0.42),
    "Gold": material("Gold", (1.0, 0.77, 0.36), 1.0, 0.2),
    # Varnished dark walnut and polished black stone.
    "Walnut": material("Walnut", (0.075, 0.034, 0.016), 0.0, 0.3),
    "BlackStone": material("BlackStone", (0.02, 0.02, 0.021), 0.0, 0.16),
    # The lantern's glass, glowing faintly warm.
    "Glass": material("Glass", (1.0, 0.92, 0.7), 0.0, 0.08, (1.0, 0.82, 0.5), 0.6),
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def set_smooth(obj, angle_deg=40.0):
    """Smooth shading, keeping edges sharper than angle_deg crisp."""
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.use_auto_smooth = True
    obj.data.auto_smooth_angle = math.radians(angle_deg)


def new_object(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    for m in mats:
        ob.data.materials.append(MAT[m])
    return ob


def lathe(name, profile, segments=96, mod=None, angle_deg=40.0, cap_ends=True):
    """Spin a side profile around the Z axis.

    profile: list of (radius, height, material) from one end to the other. A
    radius of 0 makes a single pole vertex. Faces between point i and i+1 use
    point i's material. mod(i, angle, r, z) may return (dr, dz) to shape the
    surface away from a perfect solid of revolution (flutes, beads).
    """
    bm = bmesh.new()
    rings = []
    for i, (r, z, _m) in enumerate(profile):
        if r <= 1e-7:
            rings.append([bm.verts.new((0.0, 0.0, z))])
            continue
        ring = []
        for s in range(segments):
            a = 2.0 * math.pi * s / segments
            dr, dz = mod(i, a, r, z) if mod else (0.0, 0.0)
            rr = r + dr
            ring.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), z + dz)))
        rings.append(ring)
    names = []
    for (_r, _z, m) in profile:
        if m not in names:
            names.append(m)
    for i in range(len(profile) - 1):
        a, b = rings[i], rings[i + 1]
        mi = names.index(profile[i][2])
        for s in range(segments):
            s2 = (s + 1) % segments
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                f = bm.faces.new((a[0], b[s2], b[s]))
            elif len(b) == 1:
                f = bm.faces.new((a[s], a[s2], b[0]))
            else:
                f = bm.faces.new((a[s], a[s2], b[s2], b[s]))
            f.material_index = mi
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_object(name, bm, names)
    set_smooth(ob, angle_deg)
    return ob


def rbox(name, sx, sy, sz, loc=(0, 0, 0), bevel=0.004, segs=3, mat="Walnut", rot=(0, 0, 0), taper=None):
    """A box with rounded edges, centred on loc. taper=(tx, ty) shrinks the
    top face by those factors (for obelisks and plinth steps)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= sx
        v.co.y *= sy
        v.co.z *= sz
        if taper and v.co.z > 0:
            v.co.x *= taper[0]
            v.co.y *= taper[1]
    ob = new_object(name, bm, [mat])
    if bevel > 0:
        apply_bevel(ob, bevel, segs)
    ob.matrix_world = Matrix.Translation(loc) @ euler_matrix(rot)
    bake_transform(ob)
    set_smooth(ob, 35.0)
    return ob


def euler_matrix(rot):
    from mathutils import Euler
    return Euler(tuple(math.radians(a) for a in rot)).to_matrix().to_4x4()


def bake_transform(ob):
    ob.data.transform(ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)


def apply_bevel(ob, width, segs, angle_deg=30.0):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new("Bevel", "BEVEL")
    m.width = width
    m.segments = segs
    m.limit_method = "ANGLE"
    m.angle_limit = math.radians(angle_deg)
    m.harden_normals = False
    bpy.ops.object.modifier_apply(modifier=m.name)
    ob.select_set(False)


def subdivide(ob, levels=1):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new("Subsurf", "SUBSURF")
    m.levels = levels
    m.render_levels = levels
    bpy.ops.object.modifier_apply(modifier=m.name)
    ob.select_set(False)


def extruded_shape(name, pts, depth, mat, bevel=0.0015, segs=3):
    """A flat polygon in the X-Z plane (points (x, z)), extruded toward -Y
    by `depth` (the front), with rounded edges."""
    bm = bmesh.new()
    vs = [bm.verts.new((x, 0.0, z)) for x, z in pts]
    face = bm.faces.new(vs)
    if face.normal.y > 0:
        face.normal_flip()
    r = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [e for e in r["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=(0.0, -depth, 0.0), verts=moved)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # Split the big flat faces into triangles so the bevel stays clean.
    ob = new_object(name, bm, [mat])
    if bevel > 0:
        apply_bevel(ob, bevel, segs, 25.0)
    set_smooth(ob, 30.0)
    return ob


def tube_ring(name, radius, tube, z, mat, segments=96, tube_segs=12):
    """A torus lying flat at height z (a rail or a bead)."""
    bpy.ops.mesh.primitive_torus_add(major_radius=radius, minor_radius=tube, major_segments=segments,
                                     minor_segments=tube_segs, location=(0, 0, z))
    ob = bpy.context.active_object
    ob.name = name
    ob.data.materials.append(MAT[mat])
    bake_transform(ob)
    set_smooth(ob, 60.0)
    ob.select_set(False)
    return ob


def cylinder(name, r, z0, z1, mat, segments=24, round_ends=0.0):
    """An upright rod from z0 to z1 with slightly rounded ends."""
    e = min(round_ends, (z1 - z0) * 0.4)
    prof = [(0.0, z0, mat)]
    if e > 0:
        prof += [(r * 0.75, z0, mat), (r * 0.97, z0 + e * 0.3, mat), (r, z0 + e, mat), (r, z1 - e, mat),
                 (r * 0.97, z1 - e * 0.3, mat), (r * 0.75, z1, mat)]
    else:
        prof += [(r, z0, mat), (r, z1, mat)]
    prof.append((0.0, z1, mat))
    return lathe(name, prof, segments, angle_deg=50.0)


def join(objs, name):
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


def arc(cx, cz, rx, rz, a0, a1, steps, mat):
    """Points along an elliptical arc (degrees), for rounded profile corners."""
    pts = []
    for k in range(steps + 1):
        a = math.radians(a0 + (a1 - a0) * k / steps)
        pts.append((cx + rx * math.cos(a), cz + rz * math.sin(a), mat))
    return pts


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------------------
# 1. The Founders Bowl: rose bowl on a walnut plinth. About 0.52 m tall.
# ---------------------------------------------------------------------------

def founders_bowl():
    parts = []
    # Round walnut plinth with a chamfered top and a raised silver band.
    plinth = [(0.0, 0.0, "Walnut"), (0.146, 0.0, "Walnut")]
    plinth += arc(0.146, 0.006, 0.006, 0.006, -90, 0, 3, "Walnut")
    plinth += [(0.152, 0.052, "Silver")]
    plinth += arc(0.152, 0.056, 0.004, 0.004, -90, 90, 4, "Silver")[1:-1]
    plinth += [(0.156, 0.07, "Silver")]
    plinth += arc(0.152, 0.07, 0.004, 0.004, 0, 90, 3, "Walnut")[1:]
    plinth[-1] = (0.152, 0.074, "Walnut")
    plinth += [(0.152, 0.13, "Walnut")]
    plinth += arc(0.136, 0.13, 0.016, 0.016, 0, 90, 5, "Walnut")[1:]
    plinth += [(0.0, 0.146, "Walnut")]
    parts.append(lathe("FB_plinth", plinth, 96))

    # The bowl, its stem and foot, in one profile: up the outside, over the
    # rolled lip and back down the inside.
    S = "Silver"
    p = [(0.0, 0.146, S), (0.096, 0.146, S)]
    p += arc(0.096, 0.151, 0.005, 0.005, -90, 60, 4, S)[1:]          # foot rim
    p += [(0.082, 0.162, S), (0.06, 0.172, S), (0.042, 0.184, S), (0.03, 0.2, S),
          (0.022, 0.218, S), (0.02, 0.232, S)]                        # trumpet foot and stem
    p += arc(0.02, 0.245, 0.016, 0.012, -90, 90, 6, S)[1:]           # the knop
    p += [(0.021, 0.262, S), (0.026, 0.272, S), (0.04, 0.282, S)]
    # Outer wall of the bowl: a round belly (part of an ellipse) that turns
    # up into a short neck and a flared, rolled lip.
    cz, rx, rz = 0.40, 0.19, 0.125
    for k in range(1, 17):
        a = math.radians(-75 + 100 * k / 16)
        p.append((rx * math.cos(a), cz + rz * math.sin(a), S))
    top_z = cz + rz * math.sin(math.radians(25))
    p += [(0.168, top_z + 0.016, S), (0.171, top_z + 0.03, S)]
    lip_r, lip_z = 0.176, top_z + 0.036
    p += arc(lip_r, lip_z, 0.0045, 0.0045, -90, 200, 8, S)[1:]          # rolled lip
    # Inside, back down to the centre (5 mm wall).
    p += [(0.164, top_z + 0.028, S), (0.161, top_z + 0.014, S)]
    for k in range(0, 15):
        a = math.radians(25 - 95 * k / 14)
        p.append(((rx - 0.006) * math.cos(a), cz + (rz - 0.006) * math.sin(a), S))
    p.append((0.0, cz - (rz - 0.006) * math.sin(math.radians(70)) - 0.002, S))
    FL = 24     # flutes around the rim

    def flute(i, a, r, z):
        # Flutes grow from nothing at the belly to full depth at the rim;
        # gadroons (short rounded lobes) wrap the bottom of the bowl.
        k = smoothstep(top_z - 0.1, top_z + 0.02, z)
        w = 0.5 + 0.5 * math.cos(FL * a)
        dr = 0.012 * k * (w - 0.5)
        dz = 0.004 * k * smoothstep(top_z, lip_z, z) * (w - 0.5)
        g = smoothstep(0.28, 0.29, z) * (1.0 - smoothstep(0.31, 0.33, z))
        if r > 0.03 and z < 0.34:
            dr += 0.008 * g * (abs(math.cos(FL * 0.5 * a)) - 0.6)
        return dr, dz

    parts.append(lathe("FB_bowl", p, 168, flute, angle_deg=55.0))
    return join(parts, "FoundersBowl")


# ---------------------------------------------------------------------------
# 2. The Summit Shield: an upright engraved salver on a stand, a mountain
#    ridge in relief in the middle. About 0.64 m tall, 0.56 m across.
# ---------------------------------------------------------------------------

def summit_shield():
    R = 0.28
    # Front profile, built around +Z (the shield's face), from the centre out
    # and round the rim to the back.
    p = [(0.0, 0.009, "SilverSatin"), (0.15, 0.009, "Silver")]
    # Two engraved rings (shallow V grooves, polished) round the field.
    for rc in (0.158, 0.19):
        p += [(rc - 0.004, 0.009, "Silver"), (rc - 0.0015, 0.0075, "Silver"), (rc + 0.0015, 0.0075, "Silver"),
              (rc + 0.004, 0.009, "SilverSatin" if rc > 0.17 else "Silver")]
    p += [(0.226, 0.009, "Silver"), (0.232, 0.011, "Silver")]
    # A raised, beaded rim.
    p += arc(0.252, 0.012, 0.02, 0.009, 180, 0, 8, "Silver")[1:]
    p += arc(R - 0.004, 0.0, 0.004, 0.012, 90, -90, 6, "Silver")[1:]
    p += [(0.25, -0.012, "SilverSatin"), (0.0, -0.012, "SilverSatin")]

    def beads(i, a, r, z):
        # 72 beads along the crest of the rim.
        if 0.238 < r < 0.27 and z > 0.012:
            return 0.0, 0.0022 * max(0.0, math.cos(72 * a)) ** 0.7 * smoothstep(0.236, 0.25, r) * (1 - smoothstep(0.262, 0.272, r))
        return 0.0, 0.0

    disc = lathe("SS_disc", p, 216, beads, angle_deg=45.0)

    # The mountain ridge relief: a jagged skyline of peaks, in two layers
    # (far range, then a lower near ridge in front), each a rounded slab.
    far = [(-0.14, -0.05), (-0.115, -0.012), (-0.094, 0.012), (-0.078, 0.004), (-0.05, 0.05),
           (-0.034, 0.038), (-0.012, 0.064), (0.004, 0.096), (0.018, 0.076), (0.032, 0.082),
           (0.056, 0.042), (0.074, 0.056), (0.1, 0.02), (0.12, 0.008), (0.14, -0.05)]
    near = [(-0.15, -0.075), (-0.13, -0.04), (-0.1, -0.024), (-0.07, -0.036), (-0.04, -0.012),
            (-0.01, -0.03), (0.03, -0.006), (0.06, -0.026), (0.09, -0.016), (0.12, -0.036),
            (0.15, -0.075)]
    m1 = extruded_shape("SS_far", far, 0.007, "Silver", 0.0018)
    m2 = extruded_shape("SS_near", near, 0.011, "Silver", 0.0024)
    # A small sun disc rising behind the far range.
    sun = lathe("SS_sun", [(0.0, 0.0, "Gold"), (0.022, 0.0, "Gold")] + arc(0.022, 0.0035, 0.0035, 0.0035, -90, 0, 3, "Gold")[1:]
                + [(0.0, 0.007, "Gold")], 48)
    # The relief pieces lie in X-Z facing -Y; the disc faces +Z. Turn the
    # disc so it faces -Y too, sitting the relief on its field.
    disc.matrix_world = Matrix.Rotation(math.radians(90.0), 4, "X")
    bake_transform(disc)
    sun.matrix_world = Matrix.Translation((-0.06, 0.0, 0.07)) @ Matrix.Rotation(math.radians(90.0), 4, "X")
    bake_transform(sun)
    for m in (m1, m2):
        m.matrix_world = Matrix.Translation((0.0, -0.0085, 0.0))
        bake_transform(m)
    sun.matrix_world = Matrix.Translation((0.0, -0.007, 0.0))
    bake_transform(sun)
    shield = join([disc, m1, m2, sun], "SS_shield")
    # Stand it up, leaning back 8 degrees, its centre 0.34 m up.
    centre_z = 0.34
    shield.matrix_world = Matrix.Translation((0.0, 0.012, centre_z)) @ Matrix.Rotation(math.radians(-8.0), 4, "X")
    bake_transform(shield)

    # Walnut stand: a low block with a silver cradle holding the rim and a
    # silver strut behind.
    parts = [shield]
    parts.append(rbox("SS_base", 0.30, 0.15, 0.045, loc=(0, 0.02, 0.0225), bevel=0.008, segs=4, mat="Walnut"))
    parts.append(rbox("SS_cap", 0.24, 0.1, 0.018, loc=(0, 0.02, 0.054), bevel=0.006, segs=3, mat="Walnut"))
    for sx in (-1.0, 1.0):
        # Two cradle arms curving up to cup the rim at about 5 and 7 o'clock.
        a = math.radians(90 + sx * 28)
        rim = Vector((R * math.cos(a) * -1.0, 0.0, centre_z - R * math.sin(a)))
        parts.append(rbox("SS_arm", 0.016, 0.03, 0.05, loc=(rim.x, -0.008, 0.063 + 0.018), bevel=0.006, segs=3,
                          mat="Silver", rot=(0, sx * 20, 0)))
    strut = cylinder("SS_strut", 0.006, 0.0, 0.27, "Silver", 16, 0.004)
    strut.matrix_world = Matrix.Translation((0.0, 0.085, 0.05)) @ Matrix.Rotation(math.radians(12.0), 4, "X")
    bake_transform(strut)
    parts.append(strut)
    return join(parts, "SummitShield")


# ---------------------------------------------------------------------------
# 3. The Lighthouse Trophy: a silver lighthouse on silver rocks, gold lantern.
#    About 0.68 m tall.
# ---------------------------------------------------------------------------

def lighthouse():
    parts = []
    # A round walnut plinth.
    pl = [(0.0, 0.0, "Walnut"), (0.15, 0.0, "Walnut")]
    pl += arc(0.15, 0.006, 0.006, 0.006, -90, 0, 3, "Walnut")[1:]
    pl += [(0.156, 0.04, "Walnut")]
    pl += arc(0.144, 0.04, 0.012, 0.012, 0, 90, 4, "Walnut")[1:]
    pl += [(0.0, 0.052, "Walnut")]
    parts.append(lathe("LT_plinth", pl, 96))

    # Rocks: a lumpy, flattened mound of satin silver, smooth (subdivided
    # icosphere moved by noise, no flat facets).
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=4, radius=1.0)
    for v in bm.verts:
        d = v.co.normalized()
        n = noise.noise(d * 2.2 + Vector((3.1, 1.7, 0.4))) * 0.22 + noise.noise(d * 5.0 + Vector((9, 2, 5))) * 0.07
        r = 1.0 + n
        v.co = Vector((d.x * 0.142 * r, d.y * 0.135 * r, d.z * 0.08 * r))
        v.co.z = max(v.co.z, -0.01)
    rocks = new_object("LT_rocks", bm, ["SilverSatin"])
    rocks.matrix_world = Matrix.Translation((0.0, 0.0, 0.05))
    bake_transform(rocks)
    set_smooth(rocks, 80.0)
    parts.append(rocks)
    # A few loose boulders around the mound.
    for k, (x, y, s) in enumerate(((0.11, -0.06, 0.035), (-0.12, -0.03, 0.03), (0.06, 0.1, 0.028), (-0.05, -0.11, 0.024))):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
        for v in bm.verts:
            d = v.co.normalized()
            r = 1.0 + noise.noise(d * 2.5 + Vector((k * 4.0, 1.0, 2.0))) * 0.25
            v.co = Vector((d.x * s * r, d.y * s * r * 0.9, d.z * s * r * 0.7))
        b = new_object("LT_boulder", bm, ["SilverSatin"])
        b.matrix_world = Matrix.Translation((x, y, 0.052 + s * 0.35))
        bake_transform(b)
        set_smooth(b, 80.0)
        parts.append(b)

    # The tower: a gently curved taper with bands of polished and satin
    # silver, a corbelled ledge under the gallery.
    z0, z1 = 0.1, 0.5
    tw = [(0.0, z0, "Silver")]
    n = 24
    for k in range(n + 1):
        t = k / n
        z = z0 + (z1 - z0) * t
        r = 0.066 - 0.024 * t - 0.006 * math.sin(math.pi * t)
        band = "Silver" if int(t * 6.0) % 2 == 0 else "SilverSatin"
        tw.append((r, z, band))
    tw += [(0.05, z1 + 0.008, "Silver")]
    tw += arc(0.058, z1 + 0.008, 0.008, 0.008, 180, 90, 3, "Silver")[1:]      # corbel flare
    tw += [(0.074, z1 + 0.016, "Silver"), (0.076, z1 + 0.02, "Silver"), (0.074, z1 + 0.024, "Silver"),
           (0.0, z1 + 0.024, "Silver")]
    parts.append(lathe("LT_tower", tw, 96, angle_deg=35.0))
    # A small arched door at the foot, facing the front (-Y).
    door = [(-0.012, 0.0)]
    door += [(-0.012, 0.03)] + [(0.012 * math.cos(math.radians(a)), 0.03 + 0.012 * math.sin(math.radians(a))) for a in range(170, 0, -20)]
    door += [(0.012, 0.03), (0.012, 0.0)]
    d = extruded_shape("LT_door", door, 0.006, "Gold", 0.0012)
    d.matrix_world = Matrix.Translation((0.0, -0.058, 0.13))
    bake_transform(d)
    parts.append(d)

    # Gallery railing: a ring rail on short posts.
    gz = z1 + 0.024
    parts.append(tube_ring("LT_rail", 0.071, 0.0022, gz + 0.022, "Silver", 96, 8))
    parts.append(tube_ring("LT_rail2", 0.071, 0.0016, gz + 0.011, "Silver", 96, 8))
    for k in range(16):
        a = 2 * math.pi * k / 16
        post = cylinder("LT_post", 0.0018, gz, gz + 0.022, "Silver", 8)
        post.matrix_world = Matrix.Translation((0.071 * math.cos(a), 0.071 * math.sin(a), 0.0))
        bake_transform(post)
        parts.append(post)

    # Lantern room: warm glass behind gold glazing bars, a gold dome, a
    # ventilator ball and a spike.
    lz = gz
    parts.append(lathe("LT_glass", [(0.0, lz, "Glass"), (0.04, lz, "Glass"), (0.04, lz + 0.07, "Glass"), (0.0, lz + 0.07, "Glass")], 48))
    parts.append(lathe("LT_lantern_base", [(0.0, lz, "Gold"), (0.047, lz, "Gold")] + arc(0.047, lz + 0.006, 0.004, 0.006, -90, 90, 4, "Gold")[1:]
                       + [(0.042, lz + 0.014, "Gold"), (0.0, lz + 0.014, "Gold")], 64))
    for k in range(8):
        a = 2 * math.pi * (k + 0.5) / 8
        bar = cylinder("LT_bar", 0.0028, lz + 0.012, lz + 0.074, "Gold", 10)
        bar.matrix_world = Matrix.Translation((0.041 * math.cos(a), 0.041 * math.sin(a), 0.0))
        bake_transform(bar)
        parts.append(bar)
    parts.append(tube_ring("LT_band", 0.041, 0.0026, lz + 0.04, "Gold", 64, 8))
    dz = lz + 0.072
    dome = [(0.0, dz, "Gold"), (0.05, dz, "Gold")]
    dome += arc(0.05, dz + 0.003, 0.003, 0.003, -90, 90, 3, "Gold")[1:]
    dome += [(0.046, dz + 0.006, "Gold")]
    dome += [(0.046 * math.cos(math.radians(a)), dz + 0.006 + 0.036 * math.sin(math.radians(a)), "Gold") for a in range(10, 90, 10)]
    dome += [(0.008, dz + 0.042, "Gold")]
    dome += arc(0.0, dz + 0.052, 0.011, 0.011, -50, 90, 7, "Gold")[1:]          # ventilator ball
    dome[-1] = (0.0, dz + 0.063, "Gold")
    parts.append(lathe("LT_dome", dome, 64))
    parts.append(lathe("LT_spike", [(0.0, dz + 0.06, "Gold"), (0.0025, dz + 0.06, "Gold"), (0.0012, dz + 0.085, "Gold"),
                                    (0.0, dz + 0.088, "Gold")], 16))
    return join(parts, "LighthouseTrophy")


# ---------------------------------------------------------------------------
# 4. The Continental Spire: a gold obelisk with a sunburst, on a stepped
#    black stone base. About 0.72 m tall.
# ---------------------------------------------------------------------------

def continental_spire():
    parts = []
    # Three stepped blocks of polished black stone.
    z = 0.0
    for k, (w, h) in enumerate(((0.26, 0.046), (0.205, 0.04), (0.155, 0.036))):
        parts.append(rbox("CS_step%d" % k, w, w, h, loc=(0, 0, z + h * 0.5), bevel=0.006, segs=4, mat="BlackStone"))
        z += h
    base_top = z
    # A gold name plate on the front of the middle step.
    parts.append(rbox("CS_plate", 0.12, 0.004, 0.022, loc=(0, -0.205 * 0.5 - 0.0015, 0.046 + 0.02), bevel=0.0015, segs=2, mat="Gold"))
    # A gold collar where the spire meets the stone.
    parts.append(rbox("CS_collar", 0.1, 0.1, 0.018, loc=(0, 0, base_top + 0.009), bevel=0.005, segs=3, mat="Gold"))
    # The obelisk: a square shaft tapering upward, with a pyramid tip. Its
    # edges are rounded by a bevel so the gold catches soft highlights.
    h = 0.5
    shaft = rbox("CS_shaft", 0.074, 0.074, h, loc=(0, 0, base_top + 0.018 + h * 0.5), bevel=0.005, segs=4,
                 mat="Gold", taper=(0.55, 0.55))
    parts.append(shaft)
    top = base_top + 0.018 + h
    tip_w = 0.074 * 0.55
    bm = bmesh.new()
    vs = [bm.verts.new((sx * tip_w * 0.5, sy * tip_w * 0.5, 0.0)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    apex = bm.verts.new((0.0, 0.0, 0.05))
    bm.faces.new(vs[::-1])
    for i in range(4):
        bm.faces.new((vs[i], vs[(i + 1) % 4], apex))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    tip = new_object("CS_tip", bm, ["Gold"])
    apply_bevel(tip, 0.003, 3, 25.0)
    tip.matrix_world = Matrix.Translation((0.0, 0.0, top))
    bake_transform(tip)
    set_smooth(tip, 35.0)
    parts.append(tip)

    # The sunburst: a star of long and short pointed rays round a domed boss,
    # one on the front face of the spire and one on the back, near the top.
    sz = top - 0.1
    zb = base_top + 0.018
    half = 0.5 * 0.074 * (1.0 - 0.45 * (sz - zb) / h)
    pts = []
    rays = 16
    for k in range(rays * 2):
        a = math.pi * k / rays + math.pi / 2
        if k % 2 == 0:
            r = 0.125 if (k // 2) % 2 == 0 else 0.098
        else:
            r = 0.05
        pts.append((r * math.cos(a), r * math.sin(a)))
    for side in (-1.0, 1.0):
        star = extruded_shape("CS_star", pts, 0.009, "Gold", 0.002)
        # Extruded toward -Y from y = 0; each plate sinks 2 mm into the spire.
        y_off = (half + 0.007) if side > 0 else -(half - 0.002)
        star.matrix_world = Matrix.Translation((0.0, y_off, sz))
        bake_transform(star)
        parts.append(star)
        boss = lathe("CS_boss", [(0.0, 0.0, "Gold"), (0.052, 0.0, "Gold")] + arc(0.046, 0.0, 0.006, 0.004, 0, 90, 3, "Gold")[1:]
                     + [(0.03, 0.009, "Gold"), (0.0, 0.012, "Gold")], 64)
        boss.matrix_world = Matrix.Translation((0.0, side * (half + 0.0065), sz)) @ Matrix.Rotation(math.radians(-90.0 * side), 4, "X")
        bake_transform(boss)
        parts.append(boss)
    return join(parts, "ContinentalSpire")


founders_bowl()
summit_shield()
lighthouse()
continental_spire()

for ob in bpy.data.objects:
    if ob.type == "MESH":
        tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        dims = ob.dimensions
        print("%-18s %6d triangles  %.3f x %.3f x %.3f m (w, d, h)" % (ob.name, tris, dims.x, dims.y, dims.z))

bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=False, export_apply=True)
print("wrote", out)
