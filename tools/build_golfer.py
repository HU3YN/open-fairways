#!/usr/bin/env python3
"""Builds assets/golfer.glb: a realistic golfer with a skeleton.

Run once (the result is committed with the game):

    python3 tools/build_golfer.py <makehuman/data folder> assets/golfer.glb

Where the body comes from
-------------------------
The body, skeleton and skin weights come from MakeHuman's base mesh, which
the MakeHuman project released under CC0 (public domain). We shape it into
an athletic adult man with MakeHuman's own "target" files (lists of vertex
offsets), then dress him with clothes made here from the body itself:

* polo shirt: the torso and upper-arm skin, pushed out a few millimetres
* trousers:   MakeHuman's "tights" helper shell, cut at the ankle and loosened
* shoes:      the foot skin, pushed out, with a thick sole added
* cap:        the scalp helper shell above a tilted line, plus a curved brim
* hair, eyebrows, lips and a golf glove on the left hand are painted on
  with vertex colours

The output is a binary glTF (.glb) with three materials (Skin, Cloth, Eyes),
a skin (bone weights) and the full MakeHuman skeleton. Each bone's local Y
axis runs from its head to its tail, the same convention Blender uses, so
the game can point bones at targets easily.
"""
import json
import math
import os
import struct
import sys

import numpy as np

MH = sys.argv[1]
OUT = sys.argv[2]

# ---------------------------------------------------------------------------
# Look
# ---------------------------------------------------------------------------
SKIN = (0.72, 0.53, 0.42)
HAIR = (0.10, 0.075, 0.06)
BROW = (0.16, 0.11, 0.08)
LIPS = (0.64, 0.44, 0.39)
SHIRT = (0.09, 0.16, 0.29)       # navy polo
SHIRT_COLLAR = (0.95, 0.95, 0.93)
TROUSERS = (0.66, 0.62, 0.55)    # stone chinos
BELT = (0.10, 0.09, 0.085)
SHOE = (0.93, 0.93, 0.91)
SOLE = (0.16, 0.17, 0.18)
CAP = (0.96, 0.96, 0.94)
CAP_BRIM_UNDER = (0.12, 0.2, 0.33)
GLOVE = (0.97, 0.97, 0.95)
LASH = (0.05, 0.04, 0.035)


def srgb_to_linear(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


# ---------------------------------------------------------------------------
# Loading MakeHuman data
# ---------------------------------------------------------------------------

def load_obj(path):
    vs, vts, faces = [], [], []
    group = ""
    with open(path) as f:
        for line in f:
            if line.startswith("v "):
                vs.append([float(x) for x in line.split()[1:4]])
            elif line.startswith("vt "):
                vts.append([float(x) for x in line.split()[1:3]])
            elif line.startswith("g "):
                group = line.split()[1]
            elif line.startswith("f "):
                idx, tex = [], []
                for tok in line.split()[1:]:
                    parts = tok.split("/")
                    idx.append(int(parts[0]) - 1)
                    tex.append(int(parts[1]) - 1 if len(parts) > 1 and parts[1] else -1)
                faces.append((group, idx, tex))
    return np.array(vs, dtype=np.float64), np.array(vts, dtype=np.float64), faces


def load_target(path):
    d = []
    with open(path) as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            p = line.split()
            d.append((int(p[0]), float(p[1]), float(p[2]), float(p[3])))
    return d


base, uvs, faces = load_obj(os.path.join(MH, "3dobjs/base.obj"))
P = base.copy()

# Shape: a young adult man, between average and athletic build, slightly tall.
MD = os.path.join(MH, "targets/macrodetails")
mix = [
    ("universal-male-young-averagemuscle-averageweight", 0.6),
    ("universal-male-young-maxmuscle-averageweight", 0.4),
    ("caucasian-male-young", 1 / 3),
    ("african-male-young", 1 / 3),
    ("asian-male-young", 1 / 3),
    ("height/male-young-averagemuscle-averageweight-maxheight", 0.1),
]
for name, w in mix:
    for i, dx, dy, dz in load_target(os.path.join(MD, name + ".target")):
        P[i] += w * np.array([dx, dy, dz])

skel = json.load(open(os.path.join(MH, "rigs/default.mhskel")))
wts = json.load(open(os.path.join(MH, "rigs/default_weights.mhw")))["weights"]

# MakeHuman works in decimetres; convert to metres.
P *= 0.1


def joint_pos(name):
    return P[skel["joints"][name]].mean(axis=0)


# ---------------------------------------------------------------------------
# Skeleton
# ---------------------------------------------------------------------------
bone_names = list(skel["bones"].keys())
bone_index = {n: i for i, n in enumerate(bone_names)}
bones = []
for n in bone_names:
    b = skel["bones"][n]
    h = joint_pos(b["head"])
    t = joint_pos(b["tail"])
    pl = [joint_pos(j) for j in skel["planes"][b["rotation_plane"]]]
    bones.append({"name": n, "parent": b["parent"], "head": h, "tail": t, "plane": pl})


def bone_basis(b):
    y = b["tail"] - b["head"]
    y /= np.linalg.norm(y)
    p0, p1, p2 = b["plane"]
    nrm = np.cross(p1 - p0, p2 - p1)
    if np.linalg.norm(nrm) < 1e-9:
        nrm = np.array([1.0, 0.0, 0.0])
    x = nrm - y * np.dot(nrm, y)
    if np.linalg.norm(x) < 1e-6:
        x = np.cross(y, [0.0, 0.0, 1.0])
    x /= np.linalg.norm(x)
    z = np.cross(x, y)
    return np.stack([x, y, z], axis=1)  # columns are the axes


# Bone categories, used to decide what each patch of skin is.
CATS = {
    "neck01": "head", "clavicle.L": "torso", "clavicle.R": "torso",
    "shoulder01.L": "torso", "shoulder01.R": "torso",
    "upperarm01.L": "uarm", "upperarm01.R": "uarm", "upperarm02.L": "uarm2", "upperarm02.R": "uarm2",
    "lowerarm01.L": "farm", "lowerarm01.R": "farm", "lowerarm02.L": "farm", "lowerarm02.R": "farm",
    "wrist.L": "hand", "wrist.R": "hand",
    "pelvis.L": "hip", "pelvis.R": "hip",
    "upperleg01.L": "thigh", "upperleg01.R": "thigh", "upperleg02.L": "thigh", "upperleg02.R": "thigh",
    "lowerleg01.L": "shin", "lowerleg01.R": "shin", "lowerleg02.L": "shin", "lowerleg02.R": "shin",
    "foot.L": "foot", "foot.R": "foot",
}


def category(name):
    n = name
    while n is not None:
        if n in CATS:
            return CATS[n]
        n = skel["bones"][n]["parent"]
    return "torso"


bone_cat = [category(n) for n in bone_names]
NV = len(P)
cw = {c: np.zeros(NV) for c in set(bone_cat) | {"torso"}}
oris = np.zeros(NV)
left_hand = np.zeros(NV)
vw = [dict() for _ in range(NV)]
for bn, lst in wts.items():
    bi = bone_index[bn]
    for vi, w in lst:
        vw[vi][bi] = vw[vi].get(bi, 0.0) + w
        cw[bone_cat[bi]][vi] += w
        if "oris" in bn:
            oris[vi] += w
        if bone_cat[bi] == "hand" and bn.endswith(".L"):
            left_hand[vi] += w

# ---------------------------------------------------------------------------
# Body geometry helpers
# ---------------------------------------------------------------------------

def group_faces(prefix):
    return [f for f in faces if f[0] == prefix or f[0].startswith(prefix + "-")]


def vertex_normals(pos, flist):
    n = np.zeros_like(pos)
    for idx in flist:
        pts = pos[idx]
        for k in range(1, len(idx) - 1):
            fn = np.cross(pts[k] - pts[0], pts[k + 1] - pts[0])
            for j in (0, k, k + 1):
                n[idx[j]] += fn
    ln = np.linalg.norm(n, axis=1)
    ln[ln < 1e-12] = 1.0
    return n / ln[:, None]


body_faces = [f[1] for f in faces if f[0] == "body"]
tights_faces = [f[1] for f in faces if f[0] == "helper-tights"]
hair_faces = [f[1] for f in faces if f[0] == "helper-hair"]
lash_faces = [f[1] for f in faces if "eyelashes" in f[0]]
N_body = vertex_normals(P, body_faces)
N_tights = vertex_normals(P, tights_faces)
N_hair = vertex_normals(P, hair_faces)

body_v = sorted({i for f in body_faces for i in f})
tights_v = sorted({i for f in tights_faces for i in f})
hair_v = sorted({i for f in hair_faces for i in f})

head_b = bones[bone_index["head"]]
eyeL = joint_pos("eye.L____head")
eyeR = joint_pos("eye.R____head")
eye_mid = (eyeL + eyeR) * 0.5
ankle_y = joint_pos("foot.L____head")[1]
# The tights helper is a full bodysuit, so the belt line comes from the spine.
waist_y = joint_pos("spine04____head")[1] + 0.035
knee_y = joint_pos("lowerleg01.L____head")[1]
print("height %.3f m, waist %.3f, knee %.3f, ankle %.3f" % (P[body_v][:, 1].max() - P[body_v][:, 1].min(), waist_y, knee_y, ankle_y))

arms = cw["uarm"] + cw["uarm2"] + cw["farm"] + cw["hand"]
y = P[:, 1]

# ---------------------------------------------------------------------------
# Clothes are cut from the body with smooth "cut" surfaces. A vertex is inside
# a garment when every cut function is <= 0. Faces that cross a cut keep their
# outside corners, but those corners are slid back onto the cut, so every
# hem and neckline is a clean line instead of a jagged row of quads.
# ---------------------------------------------------------------------------
neck_y = joint_pos("neck01____head")[1]
neck_z = joint_pos("neck01____head")[2]
shoulder = {s: joint_pos("upperarm01.%s____head" % s) for s in "LR"}
elbow = {s: joint_pos("lowerarm01.%s____head" % s) for s in "LR"}
head_c = P[hair_v].mean(axis=0)


def plane_cut(n, c, move=None):
    """f(p) = n.p - c. 'move' is the direction a vertex slides in to reach the
    cut (straight up/down for necklines and hems, so it stays on the skin)."""
    n = np.asarray(n, dtype=float)
    m = n if move is None else np.asarray(move, dtype=float)
    return lambda p: (float(np.dot(n, p) - c), n, m)


def is_arm(vi):
    return arms[vi] > 0.5


def sleeve_cut(side):
    a = elbow[side] - shoulder[side]
    ln = np.linalg.norm(a)
    a = a / ln
    return plane_cut(a, float(np.dot(a, shoulder[side])) + 0.5 * ln)


# Polo neckline: drops a little at the front.
NECK = plane_cut(np.array([0.0, 1.0, 0.45]) / math.hypot(1, 0.45), (neck_y - 0.012 + 0.45 * (neck_z + 0.02)) / math.hypot(1, 0.45), [0, 1, 0])
SHIRT_HEM = plane_cut([0, -1, 0], -(waist_y - 0.025))
SLEEVE = {"L": sleeve_cut("L"), "R": sleeve_cut("R")}


def shirt_cuts(vi):
    if cw["head"][vi] > 0.5 or (cw["farm"][vi] + cw["hand"][vi]) > 0.3:
        return None  # never part of the shirt
    cuts = [NECK, SHIRT_HEM]
    if is_arm(vi):
        cuts.append(SLEEVE["L" if P[vi][0] > 0 else "R"])
    return cuts


HEM_Y = ankle_y + 0.05
TROUSER_TOP = plane_cut([0, 1, 0], waist_y + 0.004)
TROUSER_HEM = plane_cut([0, -1, 0], -HEM_Y)


def trouser_cuts(vi):
    return [TROUSER_TOP, TROUSER_HEM]


SHOE_TOP = plane_cut([0, 1, 0], ankle_y + 0.035)


def shoe_cuts(vi):
    if (cw["foot"][vi] + cw["shin"][vi]) < 0.5:
        return None
    return [SHOE_TOP]


# Cap: the scalp above a line that tilts up toward the forehead.
CAP_N = np.array([0.0, -1.0, 0.16])
CAP_C = float(np.dot(CAP_N, [0.0, eye_mid[1] + 0.042, head_c[2]]))
CAP_CUT = plane_cut(CAP_N / np.linalg.norm(CAP_N), CAP_C / np.linalg.norm(CAP_N), [0, -1, 0])


def cap_cuts(vi):
    if cw["head"][vi] < 0.6:
        return None
    return [CAP_CUT]


def inside(cuts, p):
    return cuts is not None and all(f(p)[0] <= 0 for f in cuts)


def snap(cuts, p):
    """Slides a point that is outside a garment back onto its cut."""
    p = p.copy()
    for _ in range(4):
        for f in cuts:
            v, g, m = f(p)
            if v > 0:
                p -= m * v / float(np.dot(g, m))
    return p


def adjacency(flist):
    nb = {}
    edges = {}
    for idx in flist:
        for k in range(len(idx)):
            a, b = idx[k], idx[(k + 1) % len(idx)]
            nb.setdefault(a, set()).add(b)
            nb.setdefault(b, set()).add(a)
            e = (min(a, b), max(a, b))
            edges[e] = edges.get(e, 0) + 1
    border = {v for e, n in edges.items() if n == 1 for v in e}
    return nb, border


def garment(src_faces, cuts_of, normals, offset_of, smooth_iters):
    """Returns (faces, positions dict) for a garment cut from src_faces."""
    vin = {}
    for idx in src_faces:
        for v in idx:
            if v not in vin:
                vin[v] = inside(cuts_of(v), P[v])
    flist = []
    for idx in src_faces:
        if any(cuts_of(v) is None for v in idx):
            continue
        if any(vin[v] for v in idx):
            flist.append(idx)
    pos = {}
    for idx in flist:
        for v in idx:
            if v not in pos:
                p = P[v] if vin[v] else snap(cuts_of(v), P[v])
                pos[v] = p
    nb, border = adjacency(flist)
    # Smooth away small body detail (toes, abs) so cloth reads as cloth.
    for _ in range(smooth_iters):
        new = {}
        for v, p in pos.items():
            if v in border:
                new[v] = p
                continue
            avg = np.mean([pos[u] for u in nb[v]], axis=0)
            new[v] = p + 0.5 * (avg - p)
        pos = new
    for v in pos:
        pos[v] = pos[v] + normals[v] * offset_of(v)
    return flist, pos, vin


def hidden_by(vin_map, vi):
    return vin_map.get(vi, False)


shirt_f, shirt_p, shirt_in = garment(body_faces, shirt_cuts, N_body,
                                      lambda v: 0.011 if not is_arm(v) else 0.009, 3)
trouser_f, trouser_p, _ = garment(tights_faces, trouser_cuts, N_tights,
                                  lambda v: 0.008 + (0.012 * (knee_y - y[v]) / (knee_y - ankle_y) if y[v] < knee_y else 0.0)
                                  + (0.006 if y[v] > waist_y - 0.03 else 0.0), 2)
shoe_f, shoe_p, shoe_in = garment(body_faces, shoe_cuts, N_body, lambda v: 0.007, 10)
cap_f, cap_p, cap_in = garment(body_faces, cap_cuts, N_body, lambda v: 0.014, 4)

# Body skin that is well inside the trousers (the tights shell is separate).
is_trousers_skin = (y < waist_y - 0.015) & (y > HEM_Y + 0.02) & (arms < 0.05)

# ---------------------------------------------------------------------------
# Build output vertices
# ---------------------------------------------------------------------------
out = {"Skin": {"p": [], "c": [], "src": [], "f": []},
       "Cloth": {"p": [], "c": [], "src": [], "f": []},
       "Eyes": {"p": [], "c": [], "src": [], "f": []}}
extra_weights = {}  # (prim, out index) -> {bone: w} for vertices without a source


def add_part(prim, flist, pos_of, col_of):
    """Copies faces into a primitive. pos_of / col_of map a base vertex index
    to its new position and colour."""
    o = out[prim]
    remap = {}
    for idx in flist:
        ids = []
        for vi in idx:
            if vi not in remap:
                remap[vi] = len(o["p"])
                o["p"].append(pos_of(vi))
                o["c"].append(col_of(vi))
                o["src"].append(vi)
            ids.append(remap[vi])
        for k in range(1, len(ids) - 1):
            o["f"].append((ids[0], ids[k], ids[k + 1]))
    return remap


def lerp3(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# Skin: drop patches fully hidden under clothes.
def hidden(vi):
    return shirt_in.get(vi, False) or is_trousers_skin[vi] or shoe_in.get(vi, False) or cap_in.get(vi, False)


def skin_col(vi):
    c = SKIN
    p = P[vi]
    # Lips.
    if oris[vi] > 0.45:
        c = lerp3(c, LIPS, min(1.0, (oris[vi] - 0.45) * 2.0))
    # Eyebrows: a soft arched band above each eye.
    for e, side in ((eyeL, 1.0), (eyeR, -1.0)):
        dx = (p[0] - e[0]) * side          # + = toward the outside of the face
        dy = p[1] - e[1]
        arch = 0.0145 + 0.004 * math.exp(-((dx - 0.004) / 0.012) ** 2) - 0.003 * max(dx - 0.012, 0) / 0.01
        if -0.02 < dx < 0.028 and abs(dy - arch) < 0.0042 and p[2] > e[2] - 0.006:
            k = 1.0 - abs(dy - arch) / 0.0042
            k *= min(1.0, (dx + 0.02) / 0.01) * min(1.0, (0.028 - dx) / 0.008)
            c = lerp3(c, BROW, max(0.0, min(1.0, k * 1.4)))
    # Short hair below the cap: sides and back of the head, with a soft edge.
    if cw["head"][vi] > 0.5:
        back = eye_mid[2] - 0.045 - p[2]          # > 0 behind the temples
        lift = p[1] - (eye_mid[1] - 0.075)        # > 0 above the hairline at the nape
        k = smoothstep(0.0, 0.012, back) * smoothstep(0.0, 0.015, lift)
        # Leave the ears bare.
        ear = abs(p[0]) > 0.062 and abs(p[1] - eye_mid[1] + 0.02) < 0.035 and back < 0.06
        if ear:
            k *= 0.0
        c = lerp3(c, HAIR, k * 0.92)
    # Golf glove on the lead (left) hand.
    if left_hand[vi] > 0.5:
        c = GLOVE
    return srgb_to_linear(c)


skin_faces = [f for f in body_faces if not all(hidden(v) for v in f)]
add_part("Skin", skin_faces, lambda v: P[v].copy(), skin_col)

# Polo shirt, with a slightly darker placket line down the front.
def shirt_col(vi):
    c = SHIRT
    p = P[vi]
    if abs(p[0]) < 0.006 and p[2] > 0.05 and p[1] > neck_y - 0.13:
        c = lerp3(SHIRT, (0.04, 0.07, 0.14), 0.7)
    return srgb_to_linear(c)


add_part("Cloth", shirt_f, lambda v: shirt_p[v], shirt_col)

# Collar: a band that stands up around the neckline.
nb, border = adjacency(shirt_f)
neck_ring = [v for v in border if abs(NECK(shirt_p[v])[0]) < 0.03 and shirt_p[v][1] > neck_y - 0.1]
co = out["Cloth"]
if neck_ring:
    centre = np.mean([shirt_p[v] for v in neck_ring], axis=0)
    # Order the ring by angle around the neck.
    ring = sorted(neck_ring, key=lambda v: math.atan2(shirt_p[v][0] - centre[0], shirt_p[v][2] - centre[2]))
    base_i = len(co["p"])
    for v in ring:
        p0 = shirt_p[v]
        out_dir = p0 - centre
        out_dir[1] = 0.0
        out_dir /= max(np.linalg.norm(out_dir), 1e-6)
        for j, (up, outv) in enumerate(((0.0, 0.0), (0.022, 0.004), (0.03, 0.012), (0.014, 0.024))):
            front = p0[2] - centre[2] > 0.03 and abs(p0[0]) < 0.02
            u = up * (0.4 if front else 1.0)
            co["p"].append(p0 + np.array([0.0, u, 0.0]) + out_dir * outv)
            co["c"].append(srgb_to_linear(SHIRT))
            co["src"].append(v)
    n = len(ring)
    for i in range(n):
        a = base_i + i * 4
        b = base_i + ((i + 1) % n) * 4
        for j in range(3):
            co["f"] += [(a + j, b + j, a + j + 1), (b + j, b + j + 1, a + j + 1)]

# Trousers with a dark belt.
def trouser_col(vi):
    return srgb_to_linear(BELT if y[vi] > waist_y - 0.028 else TROUSERS)


add_part("Cloth", trouser_f, lambda v: trouser_p[v], trouser_col)

# Shoes: smoothed foot with a thick sole.
foot_floor = min(P[v][1] for v in shoe_p)


def shoe_pos(vi):
    p = shoe_p[vi].copy()
    if P[vi][1] < foot_floor + 0.014:
        p[1] -= 0.018
    return p


def shoe_col(vi):
    return srgb_to_linear(SOLE if P[vi][1] < foot_floor + 0.014 else SHOE)


add_part("Cloth", shoe_f, shoe_pos, shoe_col)

# Cap crown.
add_part("Cloth", cap_f, lambda v: cap_p[v], lambda v: srgb_to_linear(CAP))

# Eyelashes.
add_part("Cloth", lash_faces, lambda v: P[v].copy(), lambda v: srgb_to_linear(LASH))

# Brim: a curved peak fixed to the front edge of the cap.
nb, border = adjacency(cap_f)
edge = [cap_p[v] for v in border]
def ang(p):
    return math.atan2(p[0] - head_c[0], p[2] - head_c[2])
brim_start = len(co["p"])
NA, NR = 19, 5
inner = []
for i in range(NA):
    th = math.radians(-78 + 156 * i / (NA - 1))
    near = sorted(edge, key=lambda p: abs((ang(p) - th + math.pi) % (2 * math.pi) - math.pi))[:3]
    inner.append(np.mean(near, axis=0) + np.array([0, -0.003, 0]))
rows = []
for j in range(NR):
    t = j / (NR - 1)
    row = []
    for i, p0 in enumerate(inner):
        th = math.radians(-78 + 156 * i / (NA - 1))
        reach = (0.078 * max(math.cos(th), 0.0) ** 1.4 + 0.006) * t
        d = np.array([math.sin(th) * 0.45, 0.0, math.cos(th)])
        d /= np.linalg.norm(d)
        droop = 0.018 * t + 0.012 * (math.sin(th) ** 2) * t
        row.append(p0 + d * reach + np.array([0, -droop, 0]))
    rows.append(row)
thick = np.array([0, -0.006, 0])
for side in (0, 1):
    for j in range(NR):
        for i in range(NA):
            co["p"].append(rows[j][i] + (thick if side else 0))
            co["c"].append(srgb_to_linear(CAP if side == 0 else CAP_BRIM_UNDER))
            co["src"].append(-1)
            extra_weights[("Cloth", len(co["p"]) - 1)] = {bone_index["head"]: 1.0}
    off = brim_start + side * NR * NA
    for j in range(NR - 1):
        for i in range(NA - 1):
            a0 = off + j * NA + i
            b0, c0, d0 = a0 + 1, a0 + NA, a0 + NA + 1
            co["f"] += [(a0, c0, b0), (b0, c0, d0)] if side == 0 else [(a0, b0, c0), (b0, d0, c0)]
for i in range(NA - 1):
    a0 = brim_start + (NR - 1) * NA + i
    c0 = brim_start + (2 * NR - 1) * NA + i
    co["f"] += [(a0, a0 + 1, c0), (a0 + 1, c0 + 1, c0)]

# Eyes from MakeHuman's high-poly eye proxy, coloured from its texture.
try:
    from PIL import Image
    eye_img = Image.open(os.path.join(MH, "eyes/materials/brown_eye.png")).convert("RGB")
except Exception:
    eye_img = None
ev, evt, efaces = load_obj(os.path.join(MH, "eyes/high-poly/high-poly.obj"))
scales = {}
refs = []
with open(os.path.join(MH, "eyes/high-poly/high-poly.mhclo")) as f:
    in_verts = False
    for line in f:
        s = line.split()
        if not s or s[0].startswith("#"):
            continue
        if s[0] in ("x_scale", "y_scale", "z_scale"):
            scales[s[0][0]] = (int(s[1]), int(s[2]), float(s[3]))
        elif s[0] == "verts":
            in_verts = True
        elif in_verts and len(s) == 9:
            refs.append(([int(x) for x in s[:3]], [float(x) for x in s[3:6]], [float(x) for x in s[6:9]]))
        elif in_verts and len(s) == 1:
            refs.append(([int(s[0])] * 3, [1.0, 0, 0], [0, 0, 0]))
        elif in_verts and s[0] in ("delete_verts", "faces"):
            in_verts = False


def axis_scale(k, i):
    a, b, d = scales[k]
    return abs(base[a][i] - base[b][i]) * 0.1 / (d * 0.1) if d else 1.0


sx, sy, sz = axis_scale("x", 0), axis_scale("y", 1), axis_scale("z", 2)
eye_pos = []
for idx, w, d in refs:
    p = w[0] * P[idx[0]] + w[1] * P[idx[1]] + w[2] * P[idx[2]]
    p = p + np.array([d[0] * sx, d[1] * sy, d[2] * sz]) * 0.1
    eye_pos.append(p)
eye_pos = np.array(eye_pos)
eye_col = []
vt_of_v = {}
for g, idx, tex in efaces:
    for vi, ti in zip(idx, tex):
        if ti >= 0:
            vt_of_v[vi] = ti
for vi in range(len(eye_pos)):
    c = (0.9, 0.9, 0.88)
    if eye_img is not None and vi in vt_of_v:
        u, v = evt[vt_of_v[vi]]
        px = eye_img.getpixel((min(int(u * eye_img.width), eye_img.width - 1), min(int((1 - v) * eye_img.height), eye_img.height - 1)))
        c = tuple(x / 255.0 for x in px)
        if sum(c) < 1.4:  # iris: a deeper, less red brown
            c = (c[0] * 0.62, c[1] * 0.6, c[2] * 0.6)
    eye_col.append(srgb_to_linear(c))
eo = out["Eyes"]
for vi in range(len(eye_pos)):
    eo["p"].append(eye_pos[vi])
    eo["c"].append(eye_col[vi])
    eo["src"].append(-1)
    extra_weights[("Eyes", vi)] = {bone_index["head"]: 1.0}
# The eye proxy has a clear cornea shell over each eyeball; it would render as
# an opaque white cap, so it is left out (its faces use a tiny UV corner).
for g, idx, tex in efaces:
    if all(ti >= 0 and evt[ti][0] > 0.85 for ti in tex):
        continue
    for k in range(1, len(idx) - 1):
        eo["f"].append((idx[0], idx[k], idx[k + 1]))

# ---------------------------------------------------------------------------
# Ground the model: the shoe soles touch y = 0.
# ---------------------------------------------------------------------------
min_y = min(np.array(o["p"])[:, 1].min() for o in out.values() if o["p"])
shift = np.array([0.0, -min_y, 0.0])
for o in out.values():
    o["p"] = [np.asarray(p) + shift for p in o["p"]]
for b in bones:
    b["head"] = b["head"] + shift
    b["tail"] = b["tail"] + shift
    b["plane"] = [q + shift for q in b["plane"]]

# ---------------------------------------------------------------------------
# glTF writing
# ---------------------------------------------------------------------------
bin_data = bytearray()
buffer_views = []
accessors = []


def add_view(data, target=None):
    while len(bin_data) % 4:
        bin_data.append(0)
    off = len(bin_data)
    bin_data.extend(data)
    v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
    if target:
        v["target"] = target
    buffer_views.append(v)
    return len(buffer_views) - 1


def add_accessor(arr, comp, typ, target=None, minmax=False):
    view = add_view(arr.tobytes(), target)
    acc = {"bufferView": view, "componentType": comp, "count": int(arr.shape[0]), "type": typ}
    if minmax:
        acc["min"] = arr.min(axis=0).tolist()
        acc["max"] = arr.max(axis=0).tolist()
    accessors.append(acc)
    return len(accessors) - 1


FLOAT, USHORT, UINT = 5126, 5123, 5125
primitives = []
materials = []
for mi, name in enumerate(["Skin", "Cloth", "Eyes"]):
    o = out[name]
    pos = np.array(o["p"], dtype=np.float32)
    fl = np.array(o["f"], dtype=np.uint32)
    nrm = vertex_normals(pos.astype(np.float64), [list(f) for f in fl]).astype(np.float32)
    col = np.array([list(c) + [1.0] for c in o["c"]], dtype=np.float32)
    joints = np.zeros((len(pos), 4), dtype=np.uint16)
    weights = np.zeros((len(pos), 4), dtype=np.float32)
    for k, src in enumerate(o["src"]):
        wdict = vw[src] if src >= 0 else extra_weights.get((name, k), {bone_index["head"]: 1.0})
        if not wdict:
            wdict = {bone_index["root"]: 1.0}
        top = sorted(wdict.items(), key=lambda kv: -kv[1])[:4]
        tot = sum(w for _, w in top)
        for j, (bi, w) in enumerate(top):
            joints[k, j] = bi
            weights[k, j] = w / tot
    attrs = {
        "POSITION": add_accessor(pos, FLOAT, "VEC3", 34962, True),
        "NORMAL": add_accessor(nrm, FLOAT, "VEC3", 34962),
        "COLOR_0": add_accessor(col, FLOAT, "VEC4", 34962),
        "JOINTS_0": add_accessor(joints, USHORT, "VEC4", 34962),
        "WEIGHTS_0": add_accessor(weights, FLOAT, "VEC4", 34962),
    }
    ind = add_accessor(fl.reshape(-1), UINT, "SCALAR", 34963)
    primitives.append({"attributes": attrs, "indices": ind, "material": mi})
    materials.append({"name": name, "doubleSided": name == "Cloth",
                      "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0.0, "roughnessFactor": 0.8}})
    print("%s: %d verts, %d tris" % (name, len(pos), len(fl)))

# Bone nodes.
globals_ = []
for b in bones:
    m = np.eye(4)
    m[:3, :3] = bone_basis(b)
    m[:3, 3] = b["head"]
    globals_.append(m)
nodes = []
for i, b in enumerate(bones):
    g = globals_[i]
    if b["parent"] is not None:
        local = np.linalg.inv(globals_[bone_index[b["parent"]]]) @ g
    else:
        local = g
    rot = local[:3, :3]
    # Matrix -> quaternion (x, y, z, w).
    tr = np.trace(rot)
    if tr > 0:
        s = math.sqrt(tr + 1.0) * 2
        q = [(rot[2, 1] - rot[1, 2]) / s, (rot[0, 2] - rot[2, 0]) / s, (rot[1, 0] - rot[0, 1]) / s, 0.25 * s]
    elif rot[0, 0] > rot[1, 1] and rot[0, 0] > rot[2, 2]:
        s = math.sqrt(1.0 + rot[0, 0] - rot[1, 1] - rot[2, 2]) * 2
        q = [0.25 * s, (rot[0, 1] + rot[1, 0]) / s, (rot[0, 2] + rot[2, 0]) / s, (rot[2, 1] - rot[1, 2]) / s]
    elif rot[1, 1] > rot[2, 2]:
        s = math.sqrt(1.0 + rot[1, 1] - rot[0, 0] - rot[2, 2]) * 2
        q = [(rot[0, 1] + rot[1, 0]) / s, 0.25 * s, (rot[1, 2] + rot[2, 1]) / s, (rot[0, 2] - rot[2, 0]) / s]
    else:
        s = math.sqrt(1.0 + rot[2, 2] - rot[0, 0] - rot[1, 1]) * 2
        q = [(rot[0, 2] + rot[2, 0]) / s, (rot[1, 2] + rot[2, 1]) / s, 0.25 * s, (rot[1, 0] - rot[0, 1]) / s]
    qn = np.array(q) / np.linalg.norm(q)
    nodes.append({"name": b["name"], "translation": local[:3, 3].tolist(), "rotation": qn.tolist()})
for i, b in enumerate(bones):
    kids = [j for j, c in enumerate(bones) if c["parent"] == b["name"]]
    if kids:
        nodes[i]["children"] = kids
ibm = np.array([np.linalg.inv(g).T.reshape(-1) for g in globals_], dtype=np.float32)  # column-major
ibm_acc = add_accessor(ibm, FLOAT, "MAT4")
root_i = bone_index["root"]
mesh_node = len(nodes)
nodes.append({"name": "GolferMesh", "mesh": 0, "skin": 0})
top = len(nodes)
nodes.append({"name": "Golfer", "children": [root_i, mesh_node]})

gltf = {
    "asset": {"version": "2.0", "generator": "Open Fairways build_golfer.py (MakeHuman CC0 assets)"},
    "scene": 0,
    "scenes": [{"nodes": [top]}],
    "nodes": nodes,
    "meshes": [{"name": "Golfer", "primitives": primitives}],
    "materials": materials,
    "skins": [{"joints": list(range(len(bones))), "inverseBindMatrices": ibm_acc, "skeleton": root_i}],
    "accessors": accessors,
    "bufferViews": buffer_views,
    "buffers": [{"byteLength": len(bin_data)}],
}
js = json.dumps(gltf).encode()
while len(js) % 4:
    js += b" "
while len(bin_data) % 4:
    bin_data.append(0)
with open(OUT, "wb") as f:
    f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(bin_data)))
    f.write(struct.pack("<II", len(js), 0x4E4F534A))
    f.write(js)
    f.write(struct.pack("<II", len(bin_data), 0x004E4942))
    f.write(bin_data)
print("wrote", OUT, len(bin_data) // 1024, "KB")
