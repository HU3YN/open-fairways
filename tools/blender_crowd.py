"""Builds the tournament gallery assets, modelled in Blender:

  assets/crowd.glb          spectators (standing and seated, two levels of
                            detail each)
  assets/gallery_props.glb  grandstand bay and end, rope stake, TV camera
                            tower, scoreboard and the caddie's tour bag

Run with Blender 4.x (no window):

    blender -b --python tools/blender_crowd.py -- assets/crowd.glb assets/gallery_props.glb

Then let Godot import them:  godot --headless --path . --import

How the spectators are made
---------------------------
Every person is built from smooth "lofts": a chain of oval rings swept
along a path (like a sleeve or a trouser leg) and closed with rounded ends,
plus ellipsoids for the head, hands, hair and hats. All people share one
skeleton layout (the joint positions below, in metres, for a 1.76 m person),
so the crowd shader (shaders/crowd.gdshader) can swing every arm about the
same shoulder and elbow points. Height differences come from the scale of
each instance in the game, and body shape from the ring sizes here.

Each face stores two small numbers in its UV (the shader reads them back;
glTF flips V, so the game reads the part from 1 - UV.y):
  UV.x = region (what the face is: skin, shirt, trousers, hat, hair, shoes,
         dark trim, white trim); the shader picks a colour per region, so
         one mesh can wear thousands of different shirts and caps.
  UV.y = body part (torso, head, upper/lower arm, upper/lower leg, left and
         right); the shader rotates each part about its joint to clap, cheer,
         look around and walk.
The vertex colour holds a soft baked shade (darker toward the feet and on
the inner sides of limbs), a cheap stand-in for ambient occlusion.

Axes: positions below are written in Godot's frame (x = the person's left,
y = up, z = forward, the way they face) and converted to Blender's
(x, -z, y). The glTF exporter turns Blender Z-up back into Godot Y-up, so in
the game every person and prop faces +Z.
"""
import sys
import math
import bpy
import bmesh
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT_CROWD = argv[0]
OUT_PROPS = argv[1]

# Region and part numbers (must match shaders/crowd.gdshader).
SKIN, SHIRT, PANTS, HAT, HAIR, SHOES, DARK, WHITE = range(8)
TORSO, HEAD, UARM_L, LARM_L, UARM_R, LARM_R, ULEG_L, LLEG_L, ULEG_R, LLEG_R = range(10)


def B(p):
    """Godot (x, y, z) -> Blender (x, -z, y)."""
    return Vector((p[0], -p[2], p[1]))


class MeshBuilder:
    """Collects vertices and faces (with a region and a part per face) in
    Godot coordinates, then turns them into one Blender mesh object."""

    def __init__(self):
        self.v = []
        self.f = []
        self.reg = []
        self.part = []

    def vert(self, p):
        self.v.append(Vector(p))
        return len(self.v) - 1

    def face(self, idx, reg, part, out=None):
        """Add a face. If out (a point or direction test) is given, the
        winding is flipped when needed so the face's normal points the
        same way as out: a Vector direction."""
        idx = list(idx)
        if out is not None:
            nrm = Vector()
            for i in range(len(idx)):
                a = self.v[idx[i]]
                b = self.v[idx[(i + 1) % len(idx)]]
                nrm.x += (a.y - b.y) * (a.z + b.z)
                nrm.y += (a.z - b.z) * (a.x + b.x)
                nrm.z += (a.x - b.x) * (a.y + b.y)
            if nrm.dot(out) < 0:
                idx.reverse()
        self.f.append(idx)
        self.reg.append(reg)
        self.part.append(part)

    def centroid(self, idx):
        return sum((self.v[i] for i in idx), Vector()) / len(idx)

    def offset(self, d, start=0):
        for i in range(start, len(self.v)):
            self.v[i] = self.v[i] + Vector(d)

    def build(self, name, mat, shade_fn=None):
        me = bpy.data.meshes.new(name)
        me.from_pydata([B(p) for p in self.v], [], self.f)
        me.update()
        me.uv_layers.new(name="UVMap")
        me.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="CORNER")
        # Fetch both again: adding a layer can move the other one's data.
        uv = me.uv_layers["UVMap"]
        col = me.color_attributes["Col"]
        for poly in me.polygons:
            poly.use_smooth = True
            r = self.reg[poly.index]
            pt = self.part[poly.index]
            for li in poly.loop_indices:
                uv.data[li].uv = ((r + 0.5) / 8.0, (pt + 0.5) / 16.0)
                vi = me.loops[li].vertex_index
                s = shade_fn(self.v[vi], pt) if shade_fn else 1.0
                col.data[li].color = (s, s, s, 1.0)
        me.color_attributes.active_color = col
        me.materials.append(mat)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def frame(t):
    """Side and front unit vectors for a ring whose axis is t. The side
    vector stays as close to +x (the person's left) as it can."""
    t = t.normalized()
    ref = Vector((1, 0, 0))
    if abs(t.dot(ref)) > 0.9:
        ref = Vector((0, 0, 1))
    side = (ref - t * ref.dot(t)).normalized()
    front = t.cross(side).normalized()
    # Keep "front" pointing forward (+z) or up for horizontal limbs.
    if front.z < -1e-3 or (abs(front.z) <= 1e-3 and front.y < 0):
        front = -front
    return side, front


LOD = 0  # 0 = near, 1 = middle distance, 2 = far (set by person())


def loft(mb, rings, n, part, cap0=True, cap1=True, mirror=False):
    """Sweep oval rings along a path.
    rings: list of (centre, side radius, front radius, region of the band
    that starts at this ring). Ends are closed with a rounded cap.
    At the far level of detail, rings in the middle of a run of one region
    are dropped (they only add roundness)."""
    if LOD == 2 and len(rings) > 2:
        keep = [rings[0]]
        for i in range(1, len(rings) - 1):
            if rings[i][3] != rings[i - 1][3] or rings[i][3] != rings[i + 1][3]:
                keep.append(rings[i])
        keep.append(rings[-1])
        rings = keep
    pts = [Vector(r[0]) for r in rings]
    if mirror:
        pts = [Vector((-p.x, p.y, p.z)) for p in pts]
    idx = []
    tans = []
    for i, p in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        t = (b - a)
        tans.append(t.normalized())
        side, front = frame(t)
        ring = []
        for k in range(n):
            th = 2 * math.pi * k / n
            q = p + side * (rings[i][1] * math.cos(th)) + front * (rings[i][2] * math.sin(th))
            ring.append(mb.vert(q))
        idx.append(ring)
    for i in range(len(pts) - 1):
        reg = rings[i][3]
        axis = (pts[i] + pts[i + 1]) * 0.5
        for k in range(n):
            k2 = (k + 1) % n
            q = [idx[i][k], idx[i][k2], idx[i + 1][k2], idx[i + 1][k]]
            mb.face(q, reg, part, mb.centroid(q) - axis)

    def cap(i, sign, reg):
        t = tans[i] * sign
        r = max(rings[i][1], rings[i][2])
        side, front = frame(tans[i])
        c = pts[i]
        if LOD > 0:
            pole = mb.vert(c + t * (r * 0.5))
            for k in range(n):
                q = [idx[i][k], idx[i][(k + 1) % n], pole]
                mb.face(q, reg, part, mb.centroid(q) - c)
            return
        mid = []
        for k in range(n):
            th = 2 * math.pi * k / n
            q = c + t * (r * 0.45) + side * (rings[i][1] * 0.72 * math.cos(th)) + front * (rings[i][2] * 0.72 * math.sin(th))
            mid.append(mb.vert(q))
        pole = mb.vert(c + t * (r * 0.62))
        for k in range(n):
            k2 = (k + 1) % n
            q = [idx[i][k], idx[i][k2], mid[k2], mid[k]]
            mb.face(q, reg, part, mb.centroid(q) - c)
            q = [mid[k], mid[k2], pole]
            mb.face(q, reg, part, mb.centroid(q) - c)

    if cap0:
        cap(0, -1, rings[0][3])
    if cap1:
        cap(len(pts) - 1, 1, rings[-2][3] if len(rings) > 1 else rings[0][3])


def ellipsoid(mb, c, r, reg, part, seg=12, rings=8, keep=None, mirror=False, rot_x=0.0):
    """An ellipsoid (centre c, radii r). keep(local point) can drop faces to
    make shells (hair, cap crowns)."""
    c = Vector(c)
    if mirror:
        c = Vector((-c.x, c.y, c.z))
    grid = []
    locs = []
    for j in range(rings + 1):
        phi = math.pi * j / rings  # 0 = top
        row = []
        lrow = []
        for k in range(seg):
            th = 2 * math.pi * k / seg
            l = Vector((math.sin(phi) * math.cos(th), math.cos(phi), math.sin(phi) * math.sin(th)))
            p = Vector((l.x * r[0], l.y * r[1], l.z * r[2]))
            if rot_x:
                ca, sa = math.cos(rot_x), math.sin(rot_x)
                p = Vector((p.x, p.y * ca - p.z * sa, p.y * sa + p.z * ca))
            row.append(mb.vert(c + p))
            lrow.append(p)
        grid.append(row)
        locs.append(lrow)
    for j in range(rings):
        for k in range(seg):
            k2 = (k + 1) % seg
            q = [(j, k), (j, k2), (j + 1, k2), (j + 1, k)]
            if keep is not None:
                m = sum((locs[a][b] for a, b in q), Vector()) / 4.0
                if not keep(m):
                    continue
            if j == 0:
                f = [grid[0][k], grid[1][k2], grid[1][k]]
            elif j == rings - 1:
                f = [grid[j][k], grid[j][k2], grid[j + 1][k]]
            else:
                f = [grid[a][b] for a, b in q]
            mb.face(f, reg, part, mb.centroid(f) - c)


def brim(mb, c, rx, rz, outer, thick, droop, reg, part, a0=-math.pi, a1=math.pi, steps=16):
    """A hat brim: a thin closed band from the inner oval (rx, rz) out to
    outer(angle) metres beyond it, sagging by droop at the edge.
    Angle 0 points forward (+z)."""
    c = Vector(c)
    full = abs((a1 - a0) - 2 * math.pi) < 1e-6
    cnt = steps if full else steps + 1
    top_in, top_out, bot_in, bot_out = [], [], [], []
    for i in range(cnt):
        a = a0 + (a1 - a0) * i / steps
        d = Vector((math.sin(a), 0, math.cos(a)))
        pin = c + Vector((d.x * rx, 0, d.z * rz))
        w = outer(a)
        pout = pin + d * w + Vector((0, -droop * (w / 0.08), 0))
        top_in.append(mb.vert(pin + Vector((0, thick * 0.5, 0))))
        bot_in.append(mb.vert(pin - Vector((0, thick * 0.5, 0))))
        top_out.append(mb.vert(pout + Vector((0, thick * 0.3, 0))))
        bot_out.append(mb.vert(pout - Vector((0, thick * 0.3, 0))))
    segs = steps if full else steps
    for i in range(segs):
        i2 = (i + 1) % cnt
        mb.face([top_in[i], top_in[i2], top_out[i2], top_out[i]], reg, part, Vector((0, 1, 0)))
        mb.face([bot_in[i], bot_out[i], bot_out[i2], bot_in[i2]], reg, part, Vector((0, -1, 0)))
        rim = [top_out[i], top_out[i2], bot_out[i2], bot_out[i]]
        mb.face(rim, reg, part, mb.centroid(rim) - c)
    if not full:
        for i, sg in ((0, -1), (cnt - 1, 1)):
            a = a0 if i == 0 else a1
            side = Vector((math.cos(a), 0, -math.sin(a))) * sg
            mb.face([top_in[i], top_out[i], bot_out[i], bot_in[i]], reg, part, side)


# ---------------------------------------------------------------------------
# The person generator
# ---------------------------------------------------------------------------

# Shared joints (Godot frame, metres) for a standing 1.76 m person. The
# crowd shader uses the same numbers (keep them in sync).
SHOULDER = (0.175, 1.43, -0.01)
ELBOW = (0.215, 1.15, -0.02)
NECK_Y = 1.52
HIP = (0.095, 0.93, 0.0)
KNEE = (0.10, 0.51, 0.02)
SEAT_DROP = 0.87  # seated people: the upper body sits this much lower


def person(name, opts, hi, mat):
    """hi: level of detail (0 near, 1 middle, 2 far). opts: female, build (0 slim .. 1 heavy), legs ("shorts", "trousers",
    "skirt"), hat ("cap", "visor", "sunhat", "bucket", None), shades,
    hair ("short", "long", "bald"), seated."""
    global LOD
    LOD = hi
    n = [10, 6, 4][hi]
    sph = [(12, 8), (8, 5), (6, 4)][hi]
    mb = MeshBuilder()
    fem = opts.get("female", False)
    bld = opts.get("build", 0.4)
    seated = opts.get("seated", False)
    legs = opts.get("legs", "trousers")
    w = 1.0 + 0.10 * (bld - 0.4)   # wider for heavier people
    belly = 0.025 * max(bld - 0.3, 0.0)

    # --- torso -----------------------------------------------------------
    if fem:
        T = [(0.86, 0.130, 0.095, 0.0), (0.93, 0.178, 0.115, -0.01), (1.00, 0.172, 0.108, -0.005),
             (1.05, 0.146, 0.098, 0.0), (1.12, 0.134, 0.096, 0.0), (1.22, 0.146, 0.108, 0.005),
             (1.30, 0.158, 0.128, 0.018), (1.38, 0.162, 0.112, 0.008), (1.44, 0.148, 0.085, 0.0),
             (1.475, 0.072, 0.058, 0.0)]
    else:
        T = [(0.86, 0.120, 0.090, 0.0), (0.93, 0.165, 0.106, -0.01), (1.00, 0.168, 0.108, -0.005),
             (1.05, 0.156, 0.106 + belly, 0.004), (1.12, 0.152, 0.112 + belly * 1.4, 0.008 + belly),
             (1.22, 0.162, 0.118 + belly, 0.008), (1.32, 0.176, 0.122, 0.01), (1.40, 0.186, 0.112, 0.0),
             (1.45, 0.160, 0.090, 0.0), (1.48, 0.078, 0.062, 0.0)]
    rings = []
    for (y, rx, rz, zo) in T:
        if y < 1.025:
            reg = PANTS
        elif y < 1.05:
            reg = DARK  # belt
        else:
            reg = SHIRT
        rings.append(((0, y, zo), rx * w, rz * (w if not fem else 1.0), reg))
    # The belt band sits between two extra rings.
    rings.insert(3, ((0, 1.025, -0.003), T[2][1] * w * 0.97, T[2][2] * w * 0.98, DARK))
    rings[2] = (rings[2][0], rings[2][1], rings[2][2], PANTS)
    loft(mb, rings, n + 2, TORSO, cap0=True, cap1=True)
    # Neck.
    loft(mb, [((0, 1.44, -0.005), 0.050 * w, 0.048 * w, SKIN), ((0, 1.575, 0.005), 0.047, 0.046, SKIN)], n, HEAD, cap0=False, cap1=False)

    # --- head --------------------------------------------------------------
    hc = Vector((0, 1.645, 0.012))
    hr = (0.076, 0.104, 0.092) if not fem else (0.072, 0.100, 0.088)
    ellipsoid(mb, hc, hr, SKIN, HEAD, *sph)
    if hi == 0:
        ellipsoid(mb, hc + Vector((0, -0.01, hr[2] - 0.004)), (0.011, 0.022, 0.016), SKIN, HEAD, 6, 4)  # nose
        for s in (1, -1):
            ellipsoid(mb, (s * hr[0], 1.64, 0.0), (0.012, 0.027, 0.019), SKIN, HEAD, 6, 4)  # ears
            if not opts.get("shades"):
                ellipsoid(mb, (s * 0.029, 1.663, hr[2] + 0.004), (0.011, 0.007, 0.006), DARK, HEAD, 6, 4)
    if opts.get("shades"):
        ellipsoid(mb, (0, 1.663, hr[2] - 0.004), (0.066, 0.017, 0.024), DARK, HEAD, sph[0], 4)
    hair = opts.get("hair", "short")
    if hair != "bald":
        hs = 1.06
        hrr = (hr[0] * hs, hr[1] * hs, hr[2] * hs)
        long = hair == "long"

        def keep_hair(m):
            # m is a point on the unit-ish ellipsoid (local, metres).
            if m.z > 0.045 and m.y < 0.055:
                return False  # leave the face clear
            if long:
                return m.y > -0.085 or m.z < -0.02 and m.y > -0.13
            return m.y > -0.03 or (m.z < -0.01 and m.y > -0.075)
        ellipsoid(mb, hc + Vector((0, 0.006, -0.004)), hrr, HAIR, HEAD, sph[0], sph[1], keep=keep_hair)
        if long and hi < 2:
            ellipsoid(mb, (0, 1.60, -0.105), (0.038, 0.075, 0.034), HAIR, HEAD, max(sph[0] - 2, 6), max(sph[1] - 2, 4), rot_x=-0.35)

    # --- hats --------------------------------------------------------------
    hat = opts.get("hat")
    top = hc.y + hr[1]
    if hat == "cap":
        cc = Vector((0, hc.y + 0.018, hc.z - 0.004))
        ellipsoid(mb, cc, (hr[0] * 1.13, hr[1] * 0.86, hr[2] * 1.12), HAT, HEAD, sph[0], sph[1], keep=lambda m: m.y > -0.004)
        brim(mb, (0, cc.y + 0.002, cc.z), hr[0] * 1.10, hr[2] * 1.10,
             lambda a: 0.072 * max(math.cos(a), 0.0) ** 0.7, 0.008, 0.012, HAT, HEAD, -1.25, 1.25, [10, 6, 4][hi])
    elif hat == "visor":
        y0 = hc.y + 0.03
        loft(mb, [((0, y0, -0.004), hr[0] * 1.10, hr[2] * 1.10, HAT), ((0, y0 + 0.035, -0.004), hr[0] * 1.06, hr[2] * 1.06, HAT)], sph[0], HEAD, cap0=False, cap1=False)
        brim(mb, (0, y0 + 0.004, -0.004), hr[0] * 1.10, hr[2] * 1.10,
             lambda a: 0.075 * max(math.cos(a), 0.0) ** 0.7, 0.008, 0.010, HAT, HEAD, -1.2, 1.2, [10, 6, 4][hi])
    elif hat == "sunhat":
        cc = Vector((0, hc.y + 0.03, hc.z - 0.004))
        ellipsoid(mb, cc, (hr[0] * 1.2, hr[1] * 0.78, hr[2] * 1.17), HAT, HEAD, sph[0], sph[1], keep=lambda m: m.y > -0.004)
        loft(mb, [((0, cc.y + 0.028, cc.z), hr[0] * 1.17, hr[2] * 1.14, DARK), ((0, cc.y + 0.004, cc.z), hr[0] * 1.21, hr[2] * 1.18, HAT)], sph[0], HEAD, cap0=False, cap1=False)
        brim(mb, (0, cc.y + 0.004, cc.z), hr[0] * 1.2, hr[2] * 1.17, lambda a: 0.11, 0.008, 0.016, HAT, HEAD, -math.pi, math.pi, [16, 10, 8][hi])
    elif hat == "bucket":
        y0 = hc.y + 0.02
        loft(mb, [((0, y0, -0.004), hr[0] * 1.16, hr[2] * 1.14, HAT), ((0, top + 0.022, -0.004), hr[0] * 1.02, hr[2] * 1.0, HAT)], sph[0], HEAD, cap0=False, cap1=True)
        brim(mb, (0, y0, -0.004), hr[0] * 1.16, hr[2] * 1.14, lambda a: 0.055, 0.008, 0.022, HAT, HEAD, -math.pi, math.pi, [14, 8, 6][hi])

    # --- arms ----------------------------------------------------------------
    aw = (0.88 if fem else 1.0) * (1.0 + 0.12 * (bld - 0.4))
    sx = 0.163 if fem else 0.175
    for s, (up, lo) in ((1, (UARM_L, LARM_L)), (-1, (UARM_R, LARM_R))):
        sleeve = opts.get("sleeve", 0.14)
        ys = 1.45
        U = [((sx + 0.003, ys, -0.01), 0.052 * aw, 0.054 * aw, SHIRT),
             ((sx + 0.016, ys - sleeve + 0.012, -0.014), 0.054 * aw, 0.056 * aw, SHIRT),
             ((sx + 0.018, ys - sleeve, -0.015), 0.055 * aw, 0.057 * aw, SKIN),
             ((sx + 0.019, ys - sleeve - 0.004, -0.015), 0.043 * aw, 0.044 * aw, SKIN),
             ((sx + 0.034, 1.18, -0.02), 0.037 * aw, 0.038 * aw, SKIN),
             ((sx + 0.040, 1.14, -0.02), 0.036 * aw, 0.037 * aw, SKIN)]
        if s < 0:
            U = [((-p[0][0], p[0][1], p[0][2]), p[1], p[2], p[3]) for p in U]
        loft(mb, U, n, up)
        F = [((sx + 0.040, 1.17, -0.018), 0.038 * aw, 0.039 * aw, SKIN),
             ((sx + 0.050, 1.04, -0.01), 0.036 * aw, 0.038 * aw, SKIN),
             ((sx + 0.060, 0.915, 0.004), 0.026 * aw, 0.030 * aw, SKIN)]
        if s < 0:
            F = [((-p[0][0], p[0][1], p[0][2]), p[1], p[2], p[3]) for p in F]
        loft(mb, F, n, lo)
        if hi < 2:
            ellipsoid(mb, (s * (sx + 0.064), 0.855, 0.012), (0.022, 0.056, 0.040), SKIN, lo, max(sph[0] - 4, 6), max(sph[1] - 2, 4))

    # --- legs ----------------------------------------------------------------
    lw = (1.02 if fem else 1.0) * (1.0 + 0.10 * (bld - 0.4))
    for s, (up, lo) in ((1, (ULEG_L, LLEG_L)), (-1, (ULEG_R, LLEG_R))):
        if seated:
            # Thighs forward along the seat, shins straight down.
            th_reg = PANTS if legs != "skirt" else SKIN
            Th = [((0.092, 0.06 + SEAT_DROP, -0.02), 0.088 * lw, 0.084 * lw, th_reg),
                  ((0.098, 0.065 + SEAT_DROP, 0.24), 0.072 * lw, 0.068 * lw, th_reg),
                  ((0.10, 0.07 + SEAT_DROP, 0.44), 0.056 * lw, 0.054 * lw, th_reg)]
            if legs == "shorts":
                Th = [((0.092, 0.06 + SEAT_DROP, -0.02), 0.09 * lw, 0.086 * lw, PANTS),
                      ((0.098, 0.065 + SEAT_DROP, 0.24), 0.078 * lw, 0.074 * lw, PANTS),
                      ((0.099, 0.066 + SEAT_DROP, 0.25), 0.066 * lw, 0.064 * lw, SKIN),
                      ((0.10, 0.07 + SEAT_DROP, 0.44), 0.056 * lw, 0.054 * lw, SKIN)]
            sh_reg = PANTS if legs == "trousers" else SKIN
            Sh = [((0.10, 0.08 + SEAT_DROP, 0.46), 0.054 * lw, 0.052 * lw, sh_reg),
                  ((0.101, -0.08 + SEAT_DROP, 0.47), 0.058 * lw, 0.056 * lw, sh_reg),
                  ((0.102, -0.25 + SEAT_DROP, 0.47), 0.044 * lw, 0.042 * lw, sh_reg),
                  ((0.103, -0.33 + SEAT_DROP, 0.47), 0.034 * lw, 0.034 * lw, sh_reg)]
            shoe = [((0.103, -0.375 + SEAT_DROP, 0.43), 0.044, 0.042, SHOES),
                    ((0.105, -0.38 + SEAT_DROP, 0.52), 0.048, 0.046, SHOES),
                    ((0.108, -0.39 + SEAT_DROP, 0.62), 0.040, 0.028, SHOES)]
        else:
            if legs == "shorts":
                Th = [((0.092, 0.96, -0.004), 0.090 * lw, 0.088 * lw, PANTS),
                      ((0.097, 0.74, 0.008), 0.078 * lw, 0.076 * lw, PANTS),
                      ((0.098, 0.60, 0.014), 0.072 * lw, 0.070 * lw, PANTS),
                      ((0.0985, 0.598, 0.014), 0.062 * lw, 0.060 * lw, SKIN),
                      ((0.10, 0.52, 0.02), 0.055 * lw, 0.054 * lw, SKIN)]
            elif legs == "skirt":
                Th = [((0.092, 0.96, -0.004), 0.084 * lw, 0.082 * lw, SKIN),
                      ((0.097, 0.72, 0.008), 0.068 * lw, 0.066 * lw, SKIN),
                      ((0.10, 0.52, 0.02), 0.054 * lw, 0.053 * lw, SKIN)]
            else:
                Th = [((0.092, 0.96, -0.004), 0.090 * lw, 0.088 * lw, PANTS),
                      ((0.097, 0.72, 0.008), 0.076 * lw, 0.074 * lw, PANTS),
                      ((0.10, 0.52, 0.02), 0.064 * lw, 0.062 * lw, PANTS)]
            if legs == "trousers":
                Sh = [((0.10, 0.54, 0.02), 0.063 * lw, 0.061 * lw, PANTS),
                      ((0.102, 0.34, 0.005), 0.062 * lw, 0.060 * lw, PANTS),
                      ((0.104, 0.10, -0.012), 0.060 * lw, 0.058 * lw, PANTS)]
            else:
                Sh = [((0.10, 0.54, 0.02), 0.054 * lw, 0.053 * lw, SKIN),
                      ((0.102, 0.38, 0.002), 0.057 * lw, 0.058 * lw, SKIN),
                      ((0.104, 0.20, -0.006), 0.040 * lw, 0.040 * lw, SKIN),
                      ((0.104, 0.165, -0.008), 0.036 * lw, 0.036 * lw, WHITE),
                      ((0.105, 0.09, -0.01), 0.036 * lw, 0.036 * lw, WHITE)]
            shoe = [((0.104, 0.055, -0.065), 0.044, 0.044, SHOES),
                    ((0.106, 0.052, 0.04), 0.049, 0.048, SHOES),
                    ((0.109, 0.040, 0.15), 0.041, 0.029, SHOES)]
        for L in (Th, Sh, shoe):
            if s < 0:
                L[:] = [((-p[0][0], p[0][1], p[0][2]), p[1], p[2], p[3]) for p in L]
        loft(mb, Th, n, up)
        loft(mb, Sh, n, lo)
        loft(mb, shoe, n, lo)
    if legs == "skirt":
        loft(mb, [((0, 1.03, 0.0), 0.150, 0.106, PANTS), ((0, 0.86, 0.0), 0.19, 0.14, PANTS),
                  ((0, 0.68, 0.0), 0.215, 0.165, PANTS), ((0, 0.665, 0.0), 0.212, 0.162, PANTS)],
             n + 4, TORSO, cap0=False, cap1=False)

    if seated:
        # Everything but the legs (already placed) drops onto the seat: the
        # legs were built at the dropped height plus SEAT_DROP, so drop all.
        mb.offset((0, -SEAT_DROP, 0))

    def shade(p, part):
        y = p.y + (SEAT_DROP if seated else 0.0)
        s = 0.62 + 0.38 * min(max((y - 0.02) / 0.9, 0.0), 1.0) ** 0.6
        if part in (UARM_L, LARM_L, UARM_R, LARM_R, ULEG_L, ULEG_R, LLEG_L, LLEG_R):
            # Inner side of limbs (toward the body) is a little darker.
            if abs(p.x) < (0.17 if part < ULEG_L else 0.085):
                s *= 0.88
        return s

    return mb.build(name, mat, shade)


# ---------------------------------------------------------------------------
# Gallery props (plain Blender materials, used as imported)
# ---------------------------------------------------------------------------

def material(name, rgb, metal=0.0, rough=0.6):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    return m


def set_smooth(obj, angle_deg=35.0):
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.use_auto_smooth = True
    obj.data.auto_smooth_angle = math.radians(angle_deg)


def box(name, c, size, mat, bevel=0.0, segs=1):
    """Box centred at c (Godot frame) with size (x, y, z)."""
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=B(c))
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = (size[0], size[2], size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        md = ob.modifiers.new("bev", "BEVEL")
        md.width = bevel
        md.segments = segs
        md.limit_method = "ANGLE"
        bpy.ops.object.modifier_apply(modifier="bev")
    ob.data.materials.append(mat)
    set_smooth(ob)
    return ob


def cyl(name, a, b, r, mat, seg=8, r2=None):
    """Cylinder from point a to point b (Godot frame)."""
    a = B(a)
    b = B(b)
    d = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=seg, radius1=r, radius2=r if r2 is None else r2, depth=d.length, location=(a + b) / 2)
    ob = bpy.context.active_object
    ob.name = name
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    ob.data.materials.append(mat)
    set_smooth(ob, 50)
    return ob


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    ob.data.name = name
    # The join keeps the first part's origin; bake it so the prop's origin is
    # the world origin (its base), since the game uses the bare mesh.
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


# Grandstand numbers (keep in sync with scripts/gallery.gd).
BAY_W = 4.0
ROWS = 8
RISE = 0.45
TREAD = 0.85
DECK0 = 0.45


def stand_bay(M):
    parts = []
    for k in range(ROWS):
        yf = DECK0 + k * RISE
        z0 = -k * TREAD
        # Deck (footboard) across the whole tread.
        parts.append(box("d", (0, yf - 0.025, z0 - TREAD / 2), (BAY_W, 0.05, TREAD - 0.02), M["Plank"], 0.008, 1))
        # Riser at the back of the tread up to the next deck.
        parts.append(box("r", (0, yf + RISE / 2, z0 - TREAD + 0.015), (BAY_W, RISE, 0.03), M["Panel"]))
        # Bench: plank on two small legs.
        parts.append(box("b", (0, yf + 0.415, z0 - 0.62), (BAY_W - 0.04, 0.04, 0.30), M["Seat"], 0.01, 1))
        for x in (-BAY_W / 2 + 0.3, 0, BAY_W / 2 - 0.3):
            parts.append(box("bl", (x, yf + 0.2, z0 - 0.62), (0.05, 0.4, 0.2), M["Steel"]))
        # Support posts under the front edge of this row, down into the ground.
        for x in (-BAY_W / 2 + 0.05, BAY_W / 2 - 0.05):
            parts.append(cyl("p", (x, -3.0, z0 - 0.05), (x, yf - 0.05, z0 - 0.05), 0.035, M["Steel"], 8))
        # Cross braces between rows.
        if k > 0:
            for x in (-BAY_W / 2 + 0.05, BAY_W / 2 - 0.05):
                parts.append(cyl("x", (x, DECK0 + (k - 1) * RISE - 0.6, z0 + TREAD - 0.05), (x, yf - 0.4, z0 - 0.05), 0.018, M["Steel"], 6))
        parts.append(box("beam", (0, yf - 0.09, z0 - 0.05), (BAY_W, 0.1, 0.06), M["Steel"]))
    # Back posts and back rail at the top.
    zb = -ROWS * TREAD
    ytop = DECK0 + ROWS * RISE
    for x in (-BAY_W / 2 + 0.05, BAY_W / 2 - 0.05):
        parts.append(cyl("bp", (x, -3.0, zb + 0.03), (x, ytop + 1.05, zb + 0.03), 0.04, M["Steel"], 8))
    parts.append(box("deck_top", (0, ytop - 0.025, zb + 0.4), (BAY_W, 0.05, 0.8), M["Plank"]))
    parts.append(box("back", (0, ytop + 0.45, zb + 0.02), (BAY_W, 0.9, 0.03), M["Banner"]))
    parts.append(cyl("br", (-BAY_W / 2, ytop + 1.0, zb + 0.03), (BAY_W / 2, ytop + 1.0, zb + 0.03), 0.03, M["Steel"], 8))
    # Front fence with a coloured banner panel.
    parts.append(box("front", (0, DECK0 / 2 + 0.25, 0.06), (BAY_W, DECK0 + 0.5, 0.03), M["Banner"]))
    parts.append(cyl("fr", (-BAY_W / 2, DECK0 + 0.52, 0.06), (BAY_W / 2, DECK0 + 0.52, 0.06), 0.025, M["Steel"], 8))
    parts.append(box("skirt", (0, -0.5, 0.03), (BAY_W, 1.0, 0.02), M["Panel"]))
    return join(parts, "StandBay")


def stand_end(M):
    """Side panel for one end of a grandstand (stepped, with a hand rail)."""
    parts = []
    for k in range(ROWS + 1):
        yf = DECK0 + k * RISE
        z0 = -k * TREAD
        h = yf + 1.0
        zz = z0 - TREAD / 2 if k < ROWS else z0 + 0.4
        parts.append(box("panel", (0, (yf - 3.0 + h) / 2 - 0.5, zz), (0.04, h + 3.0 - 1.0, TREAD), M["Panel"]))
    ytop = DECK0 + ROWS * RISE
    parts.append(cyl("rail", (0, DECK0 + 1.0, 0.05), (0, ytop + 1.0, -ROWS * TREAD), 0.03, M["Steel"], 8))
    return join(parts, "StandEnd")


def stake(M):
    parts = [cyl("post", (0, 0, 0), (0, 0.92, 0), 0.022, M["StakePaint"], 8, 0.018),
             cyl("tip", (0, -0.15, 0), (0, 0.0, 0), 0.004, M["StakePaint"], 6, 0.022)]
    bpy.ops.mesh.primitive_uv_sphere_add(segments=10, ring_count=6, radius=0.03, location=B((0, 0.93, 0)))
    s = bpy.context.active_object
    s.data.materials.append(M["StakeTop"])
    set_smooth(s, 80)
    parts.append(s)
    # Small hook the rope hangs from.
    bpy.ops.mesh.primitive_torus_add(major_radius=0.03, minor_radius=0.007, major_segments=10, minor_segments=5, location=B((0, 0.86, 0)))
    t = bpy.context.active_object
    t.data.materials.append(M["Steel"])
    parts.append(t)
    return join(parts, "Stake")


def cam_tower(M):
    parts = []
    w = 2.2
    hp = 5.0
    for x in (-w / 2, w / 2):
        for z in (-w / 2, w / 2):
            parts.append(cyl("leg", (x, -1.0, z), (x, hp + 1.05, z), 0.035, M["Steel"], 8))
    for y in (0.3, 1.9, 3.5):
        for (a, b) in [((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))]:
            parts.append(cyl("h", (a[0] * w / 2, y, a[1] * w / 2), (b[0] * w / 2, y, b[1] * w / 2), 0.022, M["Steel"], 6))
            parts.append(cyl("dg", (a[0] * w / 2, y, a[1] * w / 2), (b[0] * w / 2, y + 1.6, b[1] * w / 2), 0.016, M["Steel"], 6))
    parts.append(box("deck", (0, hp, 0), (w + 0.2, 0.08, w + 0.2), M["Plank"]))
    for (a, b) in [((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))]:
        parts.append(cyl("rail", (a[0] * w / 2, hp + 1.0, a[1] * w / 2), (b[0] * w / 2, hp + 1.0, b[1] * w / 2), 0.025, M["Steel"], 6))
    parts.append(box("kick", (0, hp + 0.35, w / 2), (w, 0.6, 0.02), M["Banner"]))
    # Ladder at the back.
    for x in (-0.25, 0.25):
        parts.append(cyl("lr", (x, 0, -w / 2 - 0.15), (x, hp + 0.9, -w / 2 - 0.15), 0.02, M["Steel"], 6))
    for i in range(16):
        y = 0.3 + i * 0.3
        parts.append(cyl("rung", (-0.25, y, -w / 2 - 0.15), (0.25, y, -w / 2 - 0.15), 0.012, M["Steel"], 5))
    # Broadcast camera on a tripod, pointing forward (+z).
    yb = hp + 0.04
    for a in (0.0, 2.1, 4.2):
        parts.append(cyl("tri", (0.3 + 0.0, yb + 1.25, 0.2), (0.3 + 0.45 * math.sin(a), yb, 0.2 + 0.45 * math.cos(a)), 0.015, M["Dark"], 5))
    parts.append(box("body", (0.3, yb + 1.42, 0.15), (0.22, 0.26, 0.5), M["CamBody"], 0.02, 2))
    parts.append(cyl("lens", (0.3, yb + 1.42, 0.4), (0.3, yb + 1.42, 0.85), 0.07, M["Dark"], 12, 0.085))
    parts.append(box("vf", (0.3, yb + 1.58, 0.1), (0.12, 0.08, 0.16), M["Dark"], 0.01, 1))
    # Shade umbrella.
    parts.append(cyl("pole", (-0.7, hp, -0.7), (-0.7, hp + 2.4, -0.7), 0.02, M["Steel"], 6))
    bpy.ops.mesh.primitive_cone_add(vertices=12, radius1=1.3, radius2=0.03, depth=0.45, location=B((-0.7, hp + 2.45, -0.7)))
    u = bpy.context.active_object
    u.data.materials.append(M["Umbrella"])
    set_smooth(u, 30)
    parts.append(u)
    return join(parts, "CamTower")


# Scoreboard numbers (keep in sync with scripts/gallery.gd).
BOARD_W = 6.0
BOARD_H = 3.2
BOARD_Y = 1.3


def scoreboard(M):
    parts = []
    parts.append(box("face", (0, BOARD_Y + BOARD_H / 2, 0), (BOARD_W, BOARD_H, 0.18), M["BoardFace"], 0.02, 1))
    parts.append(box("frame_t", (0, BOARD_Y + BOARD_H + 0.06, 0), (BOARD_W + 0.2, 0.14, 0.24), M["BoardTrim"], 0.02, 1))
    parts.append(box("frame_b", (0, BOARD_Y - 0.06, 0), (BOARD_W + 0.2, 0.14, 0.24), M["BoardTrim"], 0.02, 1))
    for x in (-BOARD_W / 2 - 0.05, BOARD_W / 2 + 0.05):
        parts.append(box("side", (x, BOARD_Y + BOARD_H / 2, 0), (0.12, BOARD_H + 0.2, 0.24), M["BoardTrim"], 0.02, 1))
    # Header strip and row lines (the text is drawn by the game).
    parts.append(box("head", (0, BOARD_Y + BOARD_H - 0.38, 0.1), (BOARD_W - 0.3, 0.55, 0.02), M["BoardTrim"]))
    for i in range(6):
        y = BOARD_Y + BOARD_H - 0.85 - i * 0.37
        parts.append(box("line", (0, y - 0.17, 0.1), (BOARD_W - 0.4, 0.015, 0.01), M["BoardLine"]))
    for x in (-BOARD_W / 2 + 0.6, BOARD_W / 2 - 0.6):
        parts.append(box("leg", (x, (BOARD_Y - 1.0) / 2, -0.05), (0.16, BOARD_Y + 1.0, 0.16), M["Steel"]))
    parts.append(box("roof", (0, BOARD_Y + BOARD_H + 0.22, -0.05), (BOARD_W + 0.5, 0.08, 0.7), M["BoardTrim"], 0.02, 1))
    return join(parts, "Board")


def golf_bag(M):
    """A tour-style staff bag, about 0.95 m tall, with head covers on the
    woods and irons showing. Original colours: navy with white panels and a
    red stripe."""
    parts = []
    mb = MeshBuilder()
    # Body: oval tube, a little wider at the top cuff.
    n = 20
    rings = [((0, 0.0, 0), 0.125, 0.105, 0), ((0, 0.05, 0), 0.135, 0.115, 0), ((0, 0.62, 0), 0.135, 0.115, 1),
             ((0, 0.70, 0), 0.136, 0.116, 2), ((0, 0.74, 0), 0.137, 0.117, 0), ((0, 0.84, 0), 0.142, 0.122, 1),
             ((0, 0.90, 0), 0.142, 0.122, 1)]
    loft(mb, rings, n, 0, cap0=True, cap1=False)
    me_mats = [M["BagMain"], M["BagTrim"], M["BagAccent"]]
    me = bpy.data.meshes.new("bagbody")
    me.from_pydata([B(p) for p in mb.v], [], mb.f)
    for i, p in enumerate(me.polygons):
        p.material_index = mb.reg[i]
        p.use_smooth = True
    for m in me_mats:
        me.materials.append(m)
    body = bpy.data.objects.new("bagbody", me)
    bpy.context.scene.collection.objects.link(body)
    parts.append(body)
    # Thick cuff ring at the top.
    bpy.ops.mesh.primitive_torus_add(major_radius=0.13, minor_radius=0.022, major_segments=20, minor_segments=8, location=B((0, 0.9, 0)))
    t = bpy.context.active_object
    t.scale = (1.0, 0.86, 1.0)
    bpy.ops.object.transform_apply(scale=True)
    t.data.materials.append(M["BagTrim"])
    set_smooth(t, 80)
    parts.append(t)
    # Dark inside so the opening reads.
    parts.append(cyl("inside", (0, 0.86, 0), (0, 0.895, 0), 0.128, M["Dark"], 16))
    # Big front pocket and ball pocket.
    parts.append(box("pocket", (0, 0.36, 0.11), (0.16, 0.42, 0.06), M["BagTrim"], 0.03, 3))
    parts.append(box("pocket2", (0, 0.36, 0.14), (0.12, 0.30, 0.02), M["BagMain"], 0.01, 2))
    parts.append(box("ballpk", (0.12, 0.30, 0.03), (0.06, 0.34, 0.12), M["BagMain"], 0.025, 3))
    # Base rim and carry handle.
    parts.append(cyl("base", (0, 0.0, 0), (0, 0.06, 0), 0.142, M["Dark"], 20))
    bpy.ops.mesh.primitive_torus_add(major_radius=0.07, minor_radius=0.012, major_segments=12, minor_segments=5, location=B((-0.14, 0.62, 0)))
    h = bpy.context.active_object
    h.rotation_euler = (0, math.radians(90), 0)
    bpy.ops.object.transform_apply(rotation=True)
    h.data.materials.append(M["Dark"])
    parts.append(h)
    # Shoulder strap down the back.
    parts.append(box("strap", (0, 0.55, -0.125), (0.07, 0.55, 0.025), M["Dark"], 0.008, 1))
    # Clubs: three woods with knit head covers (with pompoms), irons, putter.
    covers = [((-0.06, 0.06), M["Cover1"]), ((0.0, 0.07), M["Cover2"]), ((0.06, 0.055), M["Cover1"])]
    for (x, z), cm in covers:
        y0 = 0.9
        parts.append(cyl("sock", (x, y0 - 0.05, -z), (x, y0 + 0.20, -z), 0.032, cm, 10, 0.038))
        bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=0.055, location=B((x, y0 + 0.26, -z)))
        hd = bpy.context.active_object
        hd.scale = (1.0, 1.15, 0.85)
        bpy.ops.object.transform_apply(scale=True)
        hd.data.materials.append(cm)
        set_smooth(hd, 80)
        parts.append(hd)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.022, location=B((x, y0 + 0.33, -z)))
        pp = bpy.context.active_object
        pp.data.materials.append(M["BagTrim"])
        parts.append(pp)
    for i in range(7):
        x = -0.07 + i * 0.023
        z = 0.035 + (i % 2) * 0.02
        top = 0.97 + i * 0.006
        parts.append(cyl("shaft", (x, 0.85, z), (x, top, z), 0.005, M["Shaft"], 5))
        parts.append(box("iron", (x + 0.018, top + 0.02, z), (0.05, 0.04, 0.012), M["Chrome"], 0.004, 1))
    parts.append(cyl("putter", (0.09, 0.88, -0.03), (0.09, 1.0, -0.03), 0.03, M["BagTrim"], 10, 0.03))
    bag = join(parts, "GolfBag")
    return bag


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    crowd_mat = material("Crowd", (0.7, 0.6, 0.5), 0.0, 0.8)
    # The glTF exporter only writes UVs when a material uses a texture, so
    # give the material a tiny white one (the game draws its own colours).
    img = bpy.data.images.new("crowd_white", 4, 4)
    img.pixels = [1.0] * 64
    img.pack()
    tex = crowd_mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = img
    crowd_mat.node_tree.links.new(tex.outputs["Color"], crowd_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    variants = [
        ("ManCapShorts", {"build": 0.35, "legs": "shorts", "hat": "cap", "hair": "short"}),
        ("ManVisorTrousers", {"build": 0.5, "legs": "trousers", "hat": "visor", "shades": True}),
        ("ManBareTrousers", {"build": 0.95, "legs": "trousers", "hat": None, "hair": "short", "sleeve": 0.16}),
        ("WomanVisorSkirt", {"female": True, "build": 0.3, "legs": "skirt", "hat": "visor", "hair": "long"}),
        ("WomanSunhatTrousers", {"female": True, "build": 0.5, "legs": "trousers", "hat": "sunhat", "hair": "long", "shades": True}),
        ("ManBucketShorts", {"build": 0.2, "legs": "shorts", "hat": "bucket", "hair": "short"}),
        ("SeatManCap", {"build": 0.6, "legs": "trousers", "hat": "cap", "seated": True}),
        ("SeatWomanSunhat", {"female": True, "build": 0.4, "legs": "shorts", "hat": "sunhat", "hair": "long", "seated": True}),
        ("SeatManBare", {"build": 0.8, "legs": "shorts", "hat": None, "hair": "short", "seated": True, "shades": True}),
    ]
    for name, o in variants:
        for lvl, suffix in enumerate(["_hi", "_mid", "_far"]):
            person(name + suffix, o, lvl, crowd_mat)
    bpy.ops.export_scene.gltf(filepath=OUT_CROWD, export_format="GLB", use_selection=False, export_apply=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = {
        "Steel": material("Steel", (0.55, 0.57, 0.6), 0.85, 0.4),
        "Plank": material("Plank", (0.62, 0.64, 0.66), 0.7, 0.5),
        "Seat": material("Seat", (0.10, 0.28, 0.20), 0.0, 0.5),
        "Panel": material("Panel", (0.06, 0.18, 0.13), 0.0, 0.7),
        "Banner": material("Banner", (0.05, 0.24, 0.16), 0.0, 0.65),
        "StakePaint": material("StakePaint", (0.88, 0.88, 0.85), 0.0, 0.5),
        "StakeTop": material("StakeTop", (0.08, 0.32, 0.18), 0.0, 0.4),
        "Dark": material("Dark", (0.03, 0.03, 0.035), 0.0, 0.55),
        "CamBody": material("CamBody", (0.12, 0.12, 0.13), 0.2, 0.45),
        "Umbrella": material("Umbrella", (0.85, 0.85, 0.82), 0.0, 0.7),
        "BoardFace": material("BoardFace", (0.03, 0.17, 0.10), 0.0, 0.7),
        "BoardTrim": material("BoardTrim", (0.92, 0.92, 0.88), 0.0, 0.5),
        "BoardLine": material("BoardLine", (0.2, 0.4, 0.3), 0.0, 0.7),
        "BagMain": material("BagMain", (0.03, 0.06, 0.16), 0.0, 0.35),
        "BagTrim": material("BagTrim", (0.92, 0.92, 0.9), 0.0, 0.35),
        "BagAccent": material("BagAccent", (0.62, 0.05, 0.06), 0.0, 0.35),
        "Cover1": material("Cover1", (0.03, 0.06, 0.16), 0.0, 0.9),
        "Cover2": material("Cover2", (0.62, 0.05, 0.06), 0.0, 0.9),
        "Shaft": material("Shaft", (0.75, 0.76, 0.78), 1.0, 0.25),
        "Chrome": material("Chrome", (0.8, 0.8, 0.82), 1.0, 0.18),
    }
    stand_bay(M)
    stand_end(M)
    stake(M)
    cam_tower(M)
    scoreboard(M)
    golf_bag(M)
    bpy.ops.export_scene.gltf(filepath=OUT_PROPS, export_format="GLB", use_selection=False, export_apply=True)


main()
