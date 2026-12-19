"""Builds assets/conifers.glb: an upright pine and a coastal cypress with
real branch structure, each as a detailed (near) and a light (far) model.

Run with Blender 4.x (no window):

    blender -b --python tools/blender_conifers.py -- assets/conifers.glb

Original procedural models for Open Fairways (round 15). They follow the
same conventions as assets/botany.glb so scripts/botany.gd can use them:

  * vertex colour alpha 1 = foliage, 0 = wood;
  * UV x < 0 marks solid wood (no texture);
  * needle sprays use Blender UV v 1.02..1.98 (glTF/Godot v -0.02..-0.98);
    the foliage shader reads those from the game's own procedural needle
    texture (UV v 0..1 is the leaf texture);
  * every model stands at the origin with its base at ground level,
    in metres, Godot axes (Y up) converted for the glTF exporter.

Sizes match the game's procedural "pine" and "cypress" (TreeFactory), so
the ball's collision shapes still fit.
"""
import sys
import math
import random
import bpy
import bmesh
from mathutils import Vector, Matrix

out = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)

LEAF = (0.18, 0.30, 0.14, 1.0)
WOOD = (0.34, 0.26, 0.20, 0.0)


def gv(x, y, z):
    """Godot (x, y up, z) to Blender (x, -z, y)."""
    return Vector((x, -z, y))


class Builder:
    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.col = self.bm.loops.layers.float_color.new("Col")

    def face(self, pts, uvs, col):
        vs = [self.bm.verts.new(gv(*p)) for p in pts]
        f = self.bm.faces.new(vs)
        for loop, uv in zip(f.loops, uvs):
            loop[self.uv].uv = uv
            loop[self.col] = col
        return f

    def tube(self, path, r0, r1, sides, col, tone=1.0):
        """Tapered tube along a list of Godot points."""
        c = tuple(min(1.0, ch * tone) for ch in col[:3]) + (col[3],)
        rings = []
        n = len(path)
        for i, p in enumerate(path):
            t = i / (n - 1)
            r = r0 + (r1 - r0) * t
            d = (Vector(path[min(i + 1, n - 1)]) - Vector(path[max(i - 1, 0)])).normalized()
            up = Vector((0, 1, 0)) if abs(d.y) < 0.95 else Vector((1, 0, 0))
            a = d.cross(up).normalized()
            b = d.cross(a).normalized()
            ring = []
            for k in range(sides):
                ang = 2 * math.pi * k / sides
                q = Vector(p) + (a * math.cos(ang) + b * math.sin(ang)) * r
                ring.append(q)
            rings.append(ring)
        for i in range(n - 1):
            for k in range(sides):
                k2 = (k + 1) % sides
                pts = [rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]]
                # Shade the underside of branches a little darker.
                self.face([tuple(q) for q in pts], [(-1, -1)] * 4, c)
        # Cap the tip.
        tip = Vector(path[-1])
        for k in range(sides):
            k2 = (k + 1) % sides
            self.face([tuple(rings[-1][k]), tuple(rings[-1][k2]), tuple(tip)], [(-1, -1)] * 3, c)

    def card(self, centre, along, side, length, width, col, needle=True, droop=0.0):
        """A foliage card: centre, unit 'along' (card length axis), unit
        'side' (width axis). Bent slightly in the middle so it isn't flat."""
        c = Vector(centre)
        al = Vector(along) * (length * 0.5)
        sd = Vector(side) * (width * 0.5)
        mid_drop = Vector((0, -droop, 0))
        p0 = c - al - sd
        p1 = c - al + sd
        p2 = c + mid_drop + sd
        p3 = c + mid_drop - sd
        p4 = c + al + sd + mid_drop * 2.0
        p5 = c + al - sd + mid_drop * 2.0
        # Needle cards: Blender v 1.02..1.98, which glTF stores as -0.02..-0.98.
        v0, v1 = (1.02, 1.98) if needle else (0.0, 1.0)
        vm = (v0 + v1) * 0.5
        self.face([tuple(p0), tuple(p1), tuple(p2), tuple(p3)],
                  [(0, v0), (1, v0), (1, vm), (0, vm)], col)
        self.face([tuple(p3), tuple(p2), tuple(p4), tuple(p5)],
                  [(0, vm), (1, vm), (1, v1), (0, v1)], col)

    def finish(self):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = me.color_attributes.active_color_index
        for p in me.polygons:
            p.use_smooth = True
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def leaf_tone(rng, k=0.12):
    t = 1.0 + rng.uniform(-k, k)
    return (LEAF[0] * t, LEAF[1] * t, LEAF[2] * t * rng.uniform(0.9, 1.1), 1.0)


def spray(b, rng, start, d, length, far, tone_k=0.12):
    """Needle sprays along a branch from start in direction d: each spray is
    two cards crossed in a shallow V about the branch (like a real pine
    twig seen from any side), drooping a little toward the tip."""
    d = Vector(d).normalized()
    side = d.cross(Vector((0, 1, 0)))
    if side.length < 0.1:
        side = Vector((1, 0, 0))
    side.normalize()
    up = side.cross(d).normalized()
    step = 0.75 if far else 0.34
    n = max(1, int(length / step))
    for i in range(n):
        t = (i + 0.5) / n
        p = Vector(start) + d * (length * t) - Vector((0, 0.06 * t * length, 0))
        w = (1.5 if far else 0.85) * (1.1 - 0.35 * t)
        ln = (1.45 if far else 0.78) * (1.1 - 0.3 * t)
        for ang in ((-0.55, 0.55) if not far else (-0.5, 0.6)):
            a2 = ang + rng.uniform(-0.15, 0.15)
            s2 = (side * math.cos(a2) + up * math.sin(a2)).normalized()
            b.card(p, d, s2, ln, w, leaf_tone(rng, tone_k), droop=0.05)


def filler(b, rng, y, half_w, h, far):
    """Crossed upright cards on the trunk between whorls: they fill the
    inside of the crown so it reads as a dense mass, not a fishbone."""
    yaw0 = rng.uniform(0, math.pi)
    for k in range(2 if far else 3):
        yaw = yaw0 + math.pi * k / (2 if far else 3)
        side = Vector((math.cos(yaw), 0, math.sin(yaw)))
        b.card((0, y, 0), (0, 1, 0), side, h, half_w * 2.0, leaf_tone(rng, 0.1), droop=0.0)


def pine(name, far, seed=7):
    rng = random.Random(seed)
    b = Builder(name)
    height = 10.6
    # Trunk with a slight wander and a flared base.
    path = []
    segs = 6 if far else 12
    for i in range(segs + 1):
        t = i / segs
        y = -0.3 + (height + 0.3) * t
        wob = 0.12 * math.sin(t * 5.0 + 1.3) * t
        path.append((wob, y, 0.07 * math.sin(t * 3.7)))
    b.tube(path, 0.38, 0.03, 6 if far else 10, WOOD)
    if not far:
        b.tube([(0, -0.25, 0), (0, 0.45, 0)], 0.5, 0.36, 10, WOOD, 0.9)
    # Whorls of branches: long and drooping low down, short near the top.
    y = 2.3
    whorl = 0
    while y < height - 0.35:
        h = (y - 2.3) / (height - 2.6)
        length = 2.75 * (1.0 - h) ** 0.85 + 0.28
        count = (4 if far else 6) if h < 0.75 else (3 if far else 4)
        yaw0 = rng.uniform(0, 2 * math.pi)
        for k in range(count):
            yaw = yaw0 + 2 * math.pi * k / count + rng.uniform(-0.25, 0.25)
            dirx, dirz = math.cos(yaw), math.sin(yaw)
            droop = -0.32 + 0.45 * h + rng.uniform(-0.08, 0.08)  # low ones droop
            L = length * rng.uniform(0.82, 1.1)
            base = Vector((path[0][0] * 0, y, 0))
            mid = base + Vector((dirx * L * 0.55, droop * L * 0.55, dirz * L * 0.55))
            tip = base + Vector((dirx * L, droop * L * 0.75 + 0.12 * L, dirz * L))
            if not far and L > 1.1:
                b.tube([tuple(base), tuple(mid), tuple(tip)], 0.055 * min(1.0, L / 2.0) + 0.015, 0.012, 3, WOOD, 0.85)
            # Sprays along the outer two thirds of the branch.
            spray(b, rng, base + (mid - base) * 0.35, (tip - base), L * 0.72, far)
        y += rng.uniform(0.5, 0.62) * (1.6 if far else 1.0)
        whorl += 1
    # Fill the crown's core.
    fy = 2.6
    while fy < height - 0.8:
        h = (fy - 2.3) / (height - 2.6)
        half_w = (2.75 * (1.0 - h) ** 0.85 + 0.28) * 0.72
        filler(b, rng, fy, half_w, 1.25 if not far else 1.9, far)
        fy += 0.95 if not far else 1.5
    # Leader at the top.
    spray(b, rng, (0, height - 0.9, 0), (0, 1, 0.05), 1.1, far)
    return b.finish()


def cypress(name, far, seed=11):
    """Coastal cypress: a leaning trunk that forks into a few limbs, each
    carrying flat, wind-shaped plates of foliage (matches TreeFactory's
    "cypress" outline: a broad, flat-topped crown about 7 m across)."""
    rng = random.Random(seed)
    b = Builder(name)
    trunk = [(0, -0.3, 0), (0.25, 1.4, 0.05), (0.6, 2.6, 0.15), (0.85, 3.3, 0.2)]
    b.tube(trunk, 0.42, 0.24, 6 if far else 10, WOOD)
    limbs = [
        [(0.8, 3.2, 0.2), (1.6, 4.0, 0.4), (2.5, 4.6, 0.6)],
        [(0.75, 3.1, 0.15), (-0.3, 4.1, -0.15), (-1.5, 4.8, -0.35)],
        [(0.85, 3.3, 0.2), (0.9, 4.6, 0.1), (0.5, 5.9, 0.0)],
        [(0.8, 3.2, 0.2), (1.2, 4.2, -0.8), (1.4, 4.9, -1.6)],
    ]
    for lb in limbs:
        b.tube(lb, 0.17, 0.07, 5 if far else 8, WOOD)
    # Foliage plates: flattened discs of horizontal sprays at each limb end
    # and along the top.
    plates = [((0.8, 5.4, 0.2), 3.4, 1.3), ((2.8, 4.9, 0.7), 2.3, 1.0), ((-1.5, 5.1, -0.3), 2.3, 1.0),
              ((0.4, 6.3, 0.0), 2.2, 0.9), ((1.5, 5.0, -1.7), 1.8, 0.8), ((-0.2, 4.7, 1.3), 1.6, 0.7)]
    for (c, r, thick) in plates:
        c = Vector(c)
        n = int((r * r) * (2.2 if far else 6.0))
        for i in range(n):
            a = rng.uniform(0, 2 * math.pi)
            rr = r * math.sqrt(rng.uniform(0.0, 1.0))
            p = c + Vector((math.cos(a) * rr, rng.uniform(-0.5, 0.5) * thick * (1.0 - 0.5 * rr / r), math.sin(a) * rr * 0.9))
            # Upper surface sits a bit higher at the centre (domed plate).
            p.y += 0.35 * thick * (1.0 - rr / r)
            d = Vector((math.cos(a), rng.uniform(-0.05, 0.12), math.sin(a))).normalized()
            side = d.cross(Vector((0, 1, 0))).normalized()
            up = side.cross(d).normalized()
            size = (1.5 if far else 0.95) * rng.uniform(0.8, 1.2)
            # Three cards round the spray's axis (flat, and two steep ones)
            # so the plate has body from the side as well as from above.
            for ang in ((0.0, 1.0, -1.0) if not far else (0.2, -0.9)):
                a2 = ang + rng.uniform(-0.2, 0.2)
                s2 = (side * math.cos(a2) + up * math.sin(a2)).normalized()
                b.card(p, d, s2, size, size * 0.8, leaf_tone(rng, 0.14), droop=0.05)
    return b.finish()


pine("Pine_near", False)
pine("Pine_far", True)
cypress("Cypress_near", False)
cypress("Cypress_far", True)

for ob in bpy.context.scene.objects:
    me = ob.data
    print(ob.name, "tris", sum(len(p.vertices) - 2 for p in me.polygons))

bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=False,
                          export_apply=True, export_colors=True, export_attributes=True)
