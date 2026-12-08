#!/usr/bin/env python3
"""Builds assets/golfer.glb: a realistic golfer with a skeleton.

Run once (the result is committed with the game):

    python3 tools/build_golfer.py <makehuman/data folder> assets/golfer.glb
    blender -b --python tools/blender_smooth_golfer.py -- assets/golfer.glb assets/golfer.glb

The second step rounds off the coarse parts (polo, chinos, cap, arms) with
Blender's Subdivision Surface; see tools/blender_smooth_golfer.py. It leaves
the skeleton, node names and materials untouched.

Where the body comes from
-------------------------
The body, skeleton and skin weights come from MakeHuman's base mesh, which
the MakeHuman project released under CC0 (public domain). We shape it into
an athletic adult man with MakeHuman's own "target" files (lists of vertex
offsets), then dress him with clothes made here from the body itself:

* polo shirt: the torso and upper-arm skin, pushed out a few millimetres,
              with a proper fold-over collar, placket and buttons
* trousers:   MakeHuman's "tights" helper shell, cut at the ankle and loosened
* shoes:      modelled here from scratch around each foot (upper, midsole,
              outsole, laces), bending at the ball of the foot
* cap:        the scalp shell above a tilted line, panel seams, a button and
              a curved brim with thickness
* glove:      the lead (left) hand skin, pushed out a little
* hair:       a thin shell over the painted short hair below the cap

Skin tone, freckle-free mottling, a light "farmer's tan" from the polo
sleeves, stubble shadow, lips and eyebrows are vertex colours. Fine surface
detail (skin pores, the knit of the polo, the twill of the trousers, shoe
leather, hair strands) comes from small tiling normal maps that this script
draws with numpy and saves under assets/golfer/. All of it is our own work
except the MakeHuman data and the MakeHuman eye texture (both CC0).

The output is a binary glTF (.glb) with one material per kind of surface, UV
coordinates (MakeHuman's own UV layout for the body and clothes cut from it),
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
from PIL import Image

MH = sys.argv[1]
OUT = sys.argv[2]
TEX_DIR = os.path.join(os.path.dirname(os.path.abspath(OUT)), "golfer")
os.makedirs(TEX_DIR, exist_ok=True)

# ---------------------------------------------------------------------------
# Look
# ---------------------------------------------------------------------------
SKIN = (0.72, 0.53, 0.42)
SKIN_RED = (0.77, 0.48, 0.41)    # cheeks, nose, ears, knuckles
SKIN_PALE = (0.78, 0.60, 0.49)   # upper arm that the sleeve keeps out of the sun
STUBBLE = (0.50, 0.40, 0.35)     # shaved beard shadow (blended in lightly)
HAIR = (0.10, 0.075, 0.06)
HAIR_TIP = (0.17, 0.12, 0.085)
BROW = (0.16, 0.11, 0.08)
LIPS = (0.66, 0.43, 0.39)
SHIRT = (0.09, 0.16, 0.29)       # navy polo
SHIRT_SEAM = (0.065, 0.12, 0.23)
BUTTON = (0.88, 0.88, 0.86)
TROUSERS = (0.66, 0.62, 0.55)    # stone chinos
TROUSER_SEAM = (0.58, 0.54, 0.47)
BELT = (0.10, 0.09, 0.085)
BUCKLE = (0.78, 0.78, 0.80)
SHOE = (0.94, 0.94, 0.92)        # white leather upper
SHOE_ACCENT = (0.12, 0.2, 0.33)  # navy heel counter and side flash
MIDSOLE = (0.97, 0.97, 0.96)
OUTSOLE = (0.2, 0.21, 0.22)
LACE = (0.9, 0.9, 0.88)
SOCK = (0.12, 0.13, 0.16)
CAP = (0.96, 0.96, 0.94)
CAP_SEAM = (0.82, 0.82, 0.80)
CAP_BRIM_UNDER = (0.12, 0.2, 0.33)
GLOVE = (0.96, 0.96, 0.94)
GLOVE_TAB = (0.12, 0.2, 0.33)
LASH = (0.2, 0.15, 0.11)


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


HEM_Y = ankle_y + 0.022
TROUSER_TOP = plane_cut([0, 1, 0], waist_y + 0.004)
TROUSER_HEM = plane_cut([0, -1, 0], -HEM_Y)


def trouser_cuts(vi):
    # The tights helper is a whole bodysuit: leave its arms out, or they hang
    # at the wrists (they sit below the waist line in the rest pose).
    if arms[vi] > 0.2:
        return None
    return [TROUSER_TOP, TROUSER_HEM]


# Cap: the scalp above a line that tilts up toward the forehead.
CAP_N = np.array([0.0, -1.0, 0.2])
CAP_C = float(np.dot(CAP_N, [0.0, eye_mid[1] + 0.031, head_c[2]]))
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
                                  lambda v: 0.010 + (0.014 * (knee_y - y[v]) / (knee_y - ankle_y) if y[v] < knee_y else 0.004)
                                  + (0.006 if y[v] > waist_y - 0.03 else 0.0), 2)

# Chinos hang straight from the knee instead of hugging the calf: push every
# trouser point below the thigh out to at least a cylinder around the leg's
# centre line, a little wider at the hem so it sits on the shoe ("break").
def straighten_leg(p):
    side = "L" if p[0] > 0 else "R"
    hip = joint_pos("upperleg02.%s____head" % side)
    knee = joint_pos("lowerleg01.%s____head" % side)
    ank = joint_pos("foot.%s____head" % side)
    if p[1] > knee[1] + 0.12:
        return p
    if p[1] > knee[1]:
        t_ = (p[1] - knee[1]) / max(hip[1] - knee[1], 1e-6)
        axis = knee + (hip - knee) * t_
        r_min = 0.0
        blend = 1.0 - min(1.0, (p[1] - knee[1]) / 0.12)
    else:
        t_ = (knee[1] - p[1]) / max(knee[1] - ank[1], 1e-6)
        axis = knee + (ank - knee) * t_
        blend = 1.0
    t_low = min(1.0, max(0.0, (knee[1] - p[1]) / max(knee[1] - ank[1], 1e-6)))
    r_min = 0.066 + 0.006 * t_low ** 3
    d = p - axis
    d[1] = 0.0
    r = np.linalg.norm(d)
    if r < 1e-6 or r >= r_min:
        return p
    q = p.copy()
    q[[0, 2]] = axis[[0, 2]] + d[[0, 2]] / r * (r + (r_min - r) * blend)
    return q


for v in trouser_p:
    trouser_p[v] = straighten_leg(trouser_p[v])

# The foot skin that the modelled shoe covers.
shoe_in = {v: bool((cw["foot"][v] + cw["shin"][v]) > 0.5 and P[v][1] < ankle_y + 0.03) for v in body_v}
cap_f, cap_p, cap_in = garment(body_faces, cap_cuts, N_body, lambda v: 0.012, 4)

# Body skin that is well inside the trousers (the tights shell is separate).
is_trousers_skin = (y < waist_y - 0.015) & (y > HEM_Y + 0.02) & (arms < 0.05)

# ---------------------------------------------------------------------------
# Detail textures
#
# Each is a small square that tiles (repeats with no visible seam), made from
# a "height" image: bright = raised, dark = sunken. The normal map stores the
# slope of that height in each pixel as a colour (red = left/right slope,
# green = up/down slope, blue = facing out), which the renderer uses to light
# tiny bumps that are not really in the mesh.
# ---------------------------------------------------------------------------
RNG = np.random.default_rng(20261208)


def band_noise(n, lo, hi, aniso=(1.0, 1.0)):
    """Tiling noise with features between `lo` and `hi` cycles per tile.
    Made in the frequency domain, so it wraps around perfectly."""
    w = RNG.standard_normal((n, n))
    f = np.fft.fft2(w)
    fy = np.fft.fftfreq(n)[:, None] * n * aniso[1]
    fx = np.fft.fftfreq(n)[None, :] * n * aniso[0]
    r = np.sqrt(fx * fx + fy * fy)
    mask = np.exp(-((np.log(np.maximum(r, 1e-6)) - math.log(math.sqrt(lo * hi))) / (0.5 * math.log(hi / lo) + 1e-6)) ** 2)
    mask[0, 0] = 0.0
    h = np.real(np.fft.ifft2(f * mask))
    return h / (np.abs(h).max() + 1e-9)


def blur_wrap(h, sigma):
    """Gaussian blur that wraps around the edges (keeps the tile seamless)."""
    n = h.shape[0]
    fy = np.fft.fftfreq(n)[:, None]
    fx = np.fft.fftfreq(n)[None, :]
    g = np.exp(-2 * (math.pi * sigma) ** 2 * (fx * fx + fy * fy))
    return np.real(np.fft.ifft2(np.fft.fft2(h) * g))


def save_normal(h, strength, name):
    """Turns a height image into a tangent-space normal map (OpenGL style:
    green points up the image, which is what Godot expects)."""
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5 * strength
    nrm = np.stack([-dx, dy, np.ones_like(h)], axis=-1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    img = ((nrm * 0.5 + 0.5) * 255.0 + 0.5).clip(0, 255).astype(np.uint8)
    Image.fromarray(img, "RGB").save(os.path.join(TEX_DIR, name))


def make_textures():
    n = 512
    yy, xx = np.mgrid[0:n, 0:n] / n
    # Skin: pores (small pits scattered at random), very fine criss-cross
    # creases and a soft unevenness.
    pores = np.zeros((n, n))
    idx = RNG.integers(0, n, size=(2600, 2))
    pores[idx[:, 0], idx[:, 1]] = -1.0
    pores = blur_wrap(pores, 1.1)
    pores /= np.abs(pores).max()
    creases = band_noise(n, 40, 90, (1.0, 0.25)) + band_noise(n, 40, 90, (0.25, 1.0))
    creases = -np.abs(creases)
    skin = 0.9 * pores + 0.35 * creases / np.abs(creases).max() + 0.25 * band_noise(n, 6, 20)
    save_normal(skin, 6.0, "skin_n.png")
    # Polo shirt "pique" knit: a grid of small raised cells in offset rows,
    # with a little yarn-to-yarn unevenness.
    cells = 24
    u = xx * cells
    v = yy * cells
    row = np.floor(v)
    u2 = u + 0.5 * (row % 2)
    cu = np.abs(np.sin(math.pi * u2))
    cv = np.abs(np.sin(math.pi * v))
    pique = blur_wrap(cu * cv, 1.2) + 0.25 * band_noise(n, 60, 160)
    save_normal(pique, 4.0, "pique_n.png")
    # Trousers: cotton twill, fine diagonal ribs.
    ribs = 40
    twill = np.sin(2 * math.pi * ribs * (xx + yy))
    twill = twill + 0.5 * band_noise(n, 40, 120, (1.0, 0.4))
    save_normal(twill / np.abs(twill).max(), 4.0, "twill_n.png")
    # Leather (shoes, glove): a pebbly grain from ridged noise.
    grain = -np.abs(band_noise(n, 25, 60)) + 0.3 * band_noise(n, 70, 160)
    save_normal(grain, 6.0, "leather_n.png")
    # Hair: thin strands running down the image (stretched noise).
    strands = band_noise(n, 30, 140, (1.0, 0.06)) + 0.3 * band_noise(n, 8, 30, (1.0, 0.2))
    save_normal(strands, 8.0, "hair_n.png")
    # Eye: MakeHuman's eye texture (CC0) with a deeper, less red iris.
    eye = Image.open(os.path.join(MH, "eyes/materials/brown_eye.png")).convert("RGB").resize((512, 512), Image.LANCZOS)
    e = np.asarray(eye).astype(np.float64) / 255.0
    lum = e.mean(axis=-1, keepdims=True)
    iris = np.clip((0.55 - lum[..., 0]) / 0.2, 0.0, 1.0)[..., None]
    deep = np.concatenate([e[..., :1] * 0.55, e[..., 1:2] * 0.62, e[..., 2:3] * 0.6], axis=-1)
    e = e * (1 - iris) + deep * iris
    white = np.clip((lum[..., 0] - 0.6) / 0.2, 0.0, 1.0)[..., None]
    e = e * (1 - 0.35 * white) + 0.35 * white * np.array([0.93, 0.9, 0.87])
    Image.fromarray((e * 255 + 0.5).clip(0, 255).astype(np.uint8), "RGB").save(os.path.join(TEX_DIR, "eye.png"))


make_textures()

# ---------------------------------------------------------------------------
# Build output vertices
#
# Each material gets its own list of vertices. A vertex is a corner of the
# MakeHuman mesh plus the UV it has on that face: where the UV map is cut
# (a "seam"), one mesh corner becomes two vertices with different UVs.
# "weld" says which vertices are really the same point, so their lighting
# normal is shared and the seam does not show.
# ---------------------------------------------------------------------------
MATS = ["Skin", "Hair", "Eyes", "Shirt", "Trousers", "Belt", "Shoes", "Cap", "Glove", "Metal"]
out = {m: {"p": [], "c": [], "uv": [], "src": [], "weld": [], "f": []} for m in MATS}
extra_weights = {}  # (prim, out index) -> {bone: w} for vertices without a source
face_tex = {tuple(f[1]): f[2] for f in faces}
BODY_UV_M = 1.8     # roughly how many metres of body one unit of MakeHuman UV covers


def add_part(prim, flist, pos_of, col_of, tag):
    """Copies faces into a primitive. pos_of / col_of map a base vertex index
    to its new position and colour (colour is RGBA: A is a roughness tweak)."""
    o = out[prim]
    remap = {}
    for idx in flist:
        tex = face_tex.get(tuple(idx), [-1] * len(idx))
        ids = []
        for vi, ti in zip(idx, tex):
            key = (vi, ti)
            if key not in remap:
                remap[key] = len(o["p"])
                o["p"].append(np.asarray(pos_of(vi), dtype=float))
                c = col_of(vi)
                o["c"].append(tuple(c) + (1.0,) if len(c) == 3 else tuple(c))
                o["uv"].append((uvs[ti][0], 1.0 - uvs[ti][1]) if ti >= 0 else (0.0, 0.0))
                o["src"].append(vi)
                o["weld"].append((tag, vi))
            ids.append(remap[key])
        for k in range(1, len(ids) - 1):
            o["f"].append((ids[0], ids[k], ids[k + 1]))
    return remap


def add_vertex(prim, p, c, uv, src=-1, weights=None):
    """Adds one generated vertex (for parts modelled here: collar, brim...)."""
    o = out[prim]
    o["p"].append(np.asarray(p, dtype=float))
    o["c"].append(tuple(c) + (1.0,) if len(c) == 3 else tuple(c))
    o["uv"].append(tuple(uv))
    o["src"].append(src)
    o["weld"].append(("gen", prim, len(o["p"])))
    if weights is not None:
        extra_weights[(prim, len(o["p"]) - 1)] = weights
    return len(o["p"]) - 1


def lerp3(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def value_noise3(p, scale):
    """Smooth 3D noise from a few sine waves (cheap, deterministic)."""
    x, yv, z = p[0] * scale, p[1] * scale, p[2] * scale
    return (math.sin(x * 1.7 + yv * 0.3 + 1.1) * math.sin(yv * 1.3 - z * 0.7 + 0.4)
            + 0.5 * math.sin(z * 2.3 + x * 0.9 + 2.0) * math.sin(yv * 2.9 + 0.7)) / 1.5


# Patches of skin covered by the glove.
glove_v = {v for v in body_v if left_hand[v] > 0.5}
wristL = joint_pos("wrist.L____head")


# Skin: drop patches fully hidden under clothes.
def hidden(vi):
    return (shirt_in.get(vi, False) or is_trousers_skin[vi] or shoe_in.get(vi, False)
            or cap_in.get(vi, False) or vi in glove_v)


nose_tip = P[body_v][np.argmax(P[body_v][:, 2] * (np.abs(P[body_v][:, 0]) < 0.01) * (cw["head"][body_v] > 0.5))]


def hair_mask(vi):
    """1 where the short hair grows below the cap: sides and back of the head."""
    if cw["head"][vi] <= 0.5:
        return 0.0
    p = P[vi]
    back = eye_mid[2] - 0.045 - p[2]          # > 0 behind the temples
    # The hairline is low at the nape and rises at the sides to the bottom
    # of the ears, so the hair never reaches the jaw or the neck's sides.
    hairline = eye_mid[1] - 0.075 + 0.04 * smoothstep(0.025, 0.06, abs(p[0]))
    lift = p[1] - hairline
    k = smoothstep(0.0, 0.012, back) * smoothstep(0.0, 0.015, lift)
    ear = abs(p[0]) > 0.062 and abs(p[1] - eye_mid[1] + 0.02) < 0.035 and back < 0.06
    return 0.0 if ear else k


def skin_col(vi):
    c = SKIN
    p = P[vi]
    shine = 1.0     # alpha channel: below 1 makes the skin a little glossier
    head = cw["head"][vi] > 0.5
    # Gentle mottling, so the skin is not one flat colour.
    m = value_noise3(p, 40.0)
    c = tuple(x * (1.0 + 0.035 * m) for x in c)
    if head:
        # Warmer, redder cheeks, nose and ears (thin skin, more blood).
        for side in (1.0, -1.0):
            cheek = eye_mid + np.array([side * 0.035, -0.035, 0.01])
            d = np.linalg.norm(p - cheek)
            c = lerp3(c, SKIN_RED, 0.45 * math.exp(-(d / 0.02) ** 2))
        d = np.linalg.norm(p - nose_tip)
        c = lerp3(c, SKIN_RED, 0.5 * math.exp(-(d / 0.015) ** 2))
        if abs(p[0]) > 0.062 and abs(p[1] - eye_mid[1] + 0.02) < 0.04:
            c = lerp3(c, SKIN_RED, 0.45)
        # Shaved beard shadow on the jaw, chin and upper lip.
        jaw = (p[1] < eye_mid[1] - 0.045) and (p[2] > eye_mid[2] - 0.09) and (oris[vi] < 0.4)
        if jaw:
            k = smoothstep(eye_mid[1] - 0.045, eye_mid[1] - 0.07, p[1])
            c = lerp3(c, STUBBLE, 0.16 * k)
        # A little shine on the forehead and nose (the "T-zone").
        if abs(p[0]) < 0.02 and p[1] > eye_mid[1] - 0.04:
            shine = 0.7
        if d < 0.02:
            shine = 0.6
        # Slightly darker, cooler skin under the eyes.
        for e in (eyeL, eyeR):
            de = np.linalg.norm(p - (e + np.array([0, -0.014, 0.004])))
            c = lerp3(c, (0.6, 0.45, 0.4), 0.25 * math.exp(-(de / 0.008) ** 2))
    # Lips.
    if oris[vi] > 0.45:
        k = min(1.0, (oris[vi] - 0.45) * 2.0)
        c = lerp3(c, LIPS, k)
        shine = min(shine, 1.0 - 0.45 * k)
    # Eyebrows: a soft arched band above each eye.
    for e, side in ((eyeL, 1.0), (eyeR, -1.0)):
        dx = (p[0] - e[0]) * side          # + = toward the outside of the face
        dy = p[1] - e[1]
        arch = 0.0145 + 0.004 * math.exp(-((dx - 0.004) / 0.012) ** 2) - 0.003 * max(dx - 0.012, 0) / 0.01
        if -0.02 < dx < 0.028 and abs(dy - arch) < 0.0042 and p[2] > e[2] - 0.006:
            k = 1.0 - abs(dy - arch) / 0.0042
            k *= min(1.0, (dx + 0.02) / 0.01) * min(1.0, (0.028 - dx) / 0.008)
            c = lerp3(c, BROW, max(0.0, min(1.0, k * 1.3)))
    # Short hair below the cap (the hair shell sits on top of this).
    c = lerp3(c, HAIR, hair_mask(vi) * 0.92)
    # Socks: any skin between the shoe and the trouser hem.
    if (cw["foot"][vi] + cw["shin"][vi]) > 0.5 and p[1] < HEM_Y + 0.03:
        return srgb_to_linear(SOCK) + (1.0,)
    # Knuckles and elbows are a touch redder.
    if cw["hand"][vi] > 0.5 or (cw["farm"][vi] > 0.3 and cw["uarm2"][vi] > 0.2):
        c = lerp3(c, SKIN_RED, 0.18)
    # Farmer's tan: the upper arm just inside the sleeve sees less sun.
    if cw["uarm"][vi] + cw["uarm2"][vi] > 0.5:
        c = lerp3(c, SKIN_PALE, 0.5)
    return srgb_to_linear(c) + (shine,)


skin_faces = [f for f in body_faces if not all(hidden(v) for v in f)]
add_part("Skin", skin_faces, lambda v: P[v].copy(), skin_col, "skin")

# Hair: a thin shell over the painted hair. Its offset fades to nothing at the
# hairline, so it grows out of the scalp without a visible edge.
hair_f = [f for f in body_faces if all(hair_mask(v) > 0.05 for v in f) and not any(cap_in.get(v, False) for v in f)]


def hair_pos(v):
    return P[v] + N_body[v] * 0.0028 * smoothstep(0.05, 0.6, hair_mask(v))


def hair_col(v):
    k = value_noise3(P[v], 260.0) * 0.5 + 0.5
    return srgb_to_linear(lerp3(HAIR, HAIR_TIP, 0.4 * k))


add_part("Hair", hair_f, hair_pos, hair_col, "hair")
# Upper eyelashes only (the lower ones looked like eyeliner), dark brown.
lash_faces = [f[1] for f in faces if "eyelashes-2" in f[0]]
add_part("Hair", lash_faces, lambda v: P[v].copy(), lambda v: srgb_to_linear(LASH), "lash")

# Glove on the lead hand: the hand skin pushed out a little, with a dark tab
# on the back of the hand at the wrist.
glove_f = [f for f in body_faces if all(v in glove_v for v in f)]


def glove_col(v):
    p = P[v]
    if np.linalg.norm(p - wristL) < 0.045 and N_body[v][1] > 0.45:
        return srgb_to_linear(GLOVE_TAB)
    return srgb_to_linear(GLOVE)


add_part("Glove", glove_f, lambda v: P[v] + N_body[v] * 0.0012, glove_col, "glove")


# Polo shirt: placket down the front, side seams, shoulder seams and a ribbed
# band at the sleeve hem are slightly darker lines.
def shirt_col(vi):
    c = SHIRT
    p = P[vi]
    if abs(p[0]) < 0.009 and p[2] > 0.05 and p[1] > neck_y - 0.13:
        c = SHIRT_SEAM
    if is_arm(vi):
        side = "L" if p[0] > 0 else "R"
        v_, n_, _ = SLEEVE[side](p)
        if -0.018 < v_ <= 0.0:   # the band at the sleeve hem
            c = SHIRT_SEAM
    else:
        # Side seam under the arm, along the body's side.
        if abs(abs(p[0]) - 0.16) < 0.006 and p[1] < neck_y - 0.1 and abs(p[2] - 0.0) < 0.05:
            c = lerp3(c, SHIRT_SEAM, 0.6)
    return srgb_to_linear(c)


add_part("Shirt", shirt_f, lambda v: shirt_p[v], shirt_col, "shirt")

# Collar: modelled from a smooth ring around the neckline, so it has a clean
# edge. It stands up from the neckline, folds over and lies down, and is open
# at the front where the placket is, with pointed tips.
nb, border = adjacency(shirt_f)
neck_ring = [v for v in border if abs(NECK(shirt_p[v])[0]) < 0.03 and shirt_p[v][1] > neck_y - 0.1]
if neck_ring:
    centre = np.mean([shirt_p[v] for v in neck_ring], axis=0)

    def ang_of(p):
        return math.atan2(p[0] - centre[0], p[2] - centre[2])   # 0 = front

    ring = sorted(neck_ring, key=lambda v: ang_of(shirt_p[v]))
    ra = np.array([ang_of(shirt_p[v]) for v in ring])
    rp = np.array([shirt_p[v] for v in ring])

    def ring_at(th):
        """Neckline point at angle th, averaged over its neighbours (smooth)."""
        d = np.abs((ra - th + math.pi) % (2 * math.pi) - math.pi)
        w = np.exp(-(d / 0.18) ** 2)
        return (rp * w[:, None]).sum(axis=0) / w.sum(), ring[int(np.argmin(d))]

    NA = 48
    gap = 0.2                     # half the opening at the front (radians)
    prof = [(0.0, 0.0), (0.005, 0.0012), (0.02, 0.0025), (0.026, 0.007),
            (0.023, 0.015), (0.01, 0.023), (-0.004, 0.028)]   # (up, out) along the collar
    rows = []
    for i in range(NA):
        th = gap + (2 * math.pi - 2 * gap) * i / (NA - 1)
        th = (th + math.pi) % (2 * math.pi) - math.pi
        nbase, src = ring_at(th)
        out_dir = nbase - centre
        out_dir[1] = 0.0
        out_dir /= max(np.linalg.norm(out_dir), 1e-6)
        front = smoothstep(1.2, gap, abs(th))   # 1 at the collar tips
        back = smoothstep(2.0, math.pi, abs(th))
        row = []
        for j, (up, o) in enumerate(prof):
            u_ = up * (1.0 + 0.15 * back) * (1.0 - 0.35 * front)
            o_ = o
            if j >= 4:
                # The leaf drops lower and longer toward the points at the front.
                u_ -= 0.03 * front * (j - 3) / 3.0
                o_ += 0.012 * front * (j - 3) / 3.0
            p = nbase + np.array([0.0, u_, 0.0]) + out_dir * o_
            # uv in body-UV units (metres / BODY_UV_M) so the knit is the same size.
            uv = (th * 0.07 / BODY_UV_M, j * 0.008 / BODY_UV_M)
            row.append(add_vertex("Shirt", p, srgb_to_linear(SHIRT), uv, src))
        rows.append(row)
    sf = out["Shirt"]["f"]
    for i in range(NA - 1):
        for j in range(len(prof) - 1):
            a, b, c2, d = rows[i][j], rows[i + 1][j], rows[i][j + 1], rows[i + 1][j + 1]
            sf += [(a, b, c2), (b, d, c2)]
    # Buttons on the placket: small flat discs.
    for k, dy in enumerate((0.05, 0.09)):
        target_y = neck_y - dy
        cand = [v for v in shirt_p if abs(P[v][0]) < 0.01 and P[v][2] > 0.04 and abs(P[v][1] - target_y) < 0.012]
        if not cand:
            continue
        v0 = max(cand, key=lambda v: shirt_p[v][2])
        c0 = shirt_p[v0] + N_body[v0] * 0.002
        nrm = N_body[v0]
        t1 = np.cross(nrm, [0, 1, 0])
        t1 /= np.linalg.norm(t1)
        t2 = np.cross(nrm, t1)
        ctr = add_vertex("Shirt", c0 + nrm * 0.0012, srgb_to_linear(BUTTON), (0, 0), v0)
        ids = []
        for s_ in range(8):
            a_ = 2 * math.pi * s_ / 8
            ids.append(add_vertex("Shirt", c0 + 0.0048 * (math.cos(a_) * t1 + math.sin(a_) * t2), srgb_to_linear(BUTTON), (0, 0), v0))
        for s_ in range(8):
            sf.append((ctr, ids[s_], ids[(s_ + 1) % 8]))


# Trousers with a dark belt, side seams and a centre crease line.
def trouser_col(vi):
    p = P[vi]
    c = TROUSERS
    if y[vi] < waist_y - 0.05:
        hip_x = abs(p[0])
        # Outer side seam of each leg.
        side_seam = abs(N_tights[vi][0]) > 0.92 and hip_x > 0.06
        if side_seam:
            c = lerp3(c, TROUSER_SEAM, 0.7)
    return srgb_to_linear(c)


add_part("Trousers", trouser_f, lambda v: trouser_p[v], trouser_col, "trousers")

# Belt: a leather band modelled around the top of the trousers (the tights
# mesh is too coarse at the front to paint a clean belt on it), with a metal
# buckle at the front.
nb_t, border_t = adjacency(trouser_f)
top_ring = [v for v in border_t if trouser_p[v][1] > waist_y - 0.02]
if top_ring:
    wc = np.mean([trouser_p[v] for v in top_ring], axis=0)

    def wang(p):
        return math.atan2(p[0] - wc[0], p[2] - wc[2])

    tr = sorted(top_ring, key=lambda v: wang(trouser_p[v]))
    ta = np.array([wang(trouser_p[v]) for v in tr])
    tp = np.array([trouser_p[v] for v in tr])
    NB = 64
    belt_rows = []
    for i in range(NB):
        th = -math.pi + 2 * math.pi * i / NB
        d = np.abs((ta - th + math.pi) % (2 * math.pi) - math.pi)
        w = np.exp(-(d / 0.12) ** 2)
        p0 = (tp * w[:, None]).sum(axis=0) / w.sum()
        src = tr[int(np.argmin(d))]
        out_dir = p0 - wc
        out_dir[1] = 0.0
        out_dir /= max(np.linalg.norm(out_dir), 1e-6)
        col = []
        for j, (dy, o) in enumerate(((0.002, 0.0), (0.0, 0.004), (-0.033, 0.004), (-0.035, 0.0))):
            p = p0 + np.array([0.0, dy, 0.0]) + out_dir * o
            col.append(add_vertex("Belt", p, srgb_to_linear(BELT), (th * 0.15, j * 0.01), src))
        belt_rows.append(col)
    bf = out["Belt"]["f"]
    for i in range(NB):
        a_row, b_row = belt_rows[i], belt_rows[(i + 1) % NB]
        for j in range(3):
            a, b, c2, d = a_row[j], b_row[j], a_row[j + 1], b_row[j + 1]
            bf += [(a, c2, b), (b, c2, d)]
    # Buckle: a small metal plate on the front of the belt.
    i0 = NB // 2
    fr = belt_rows[i0]
    src = out["Belt"]["src"][fr[1]]
    pf = out["Belt"]["p"][fr[1]]
    c0 = np.array([pf[0], pf[1] - 0.0165, pf[2] + 0.002])
    bw, bh, bd = 0.021, 0.015, 0.004
    base_i = len(out["Metal"]["p"])
    for sz in (0.0, bd):
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            add_vertex("Metal", c0 + np.array([sx * bw, sy * bh, sz]), srgb_to_linear(BUCKLE), (0, 0), src)
    mf = out["Metal"]["f"]
    q = [(4, 5, 6), (4, 6, 7), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (2, 3, 7), (2, 7, 6), (3, 0, 4), (3, 4, 7)]
    mf += [(base_i + a, base_i + b, base_i + c) for a, b, c in q]


# ---------------------------------------------------------------------------
# Shoes, modelled around each foot.
#
# The shoe is a tube of cross-sections from heel to toe. Each cross-section
# is a rounded "D" (flat at the bottom). Its width and height come from the
# foot skin at that point, plus a little room. Under it sits a midsole and a
# thin dark outsole, with a raised heel. The front part is skinned to the toe
# bones so the shoe bends at the ball of the foot when the heel comes up.
# ---------------------------------------------------------------------------
foot_floor = min(P[v][1] for v in body_v if cw["foot"][v] > 0.5)


def build_shoe(side):
    s = 1.0 if side == "L" else -1.0
    fv = np.array([P[v] for v in body_v if (cw["foot"][v] > 0.5) and P[v][1] < ankle_y + 0.03
                   and (P[v][0] * s) > 0])
    ankle = joint_pos("foot.%s____head" % side)
    ball = joint_pos("toe3-1.%s____head" % side)
    z0, z1 = fv[:, 2].min() - 0.008, fv[:, 2].max() + 0.012
    length = z1 - z0
    foot_b = bone_index["foot." + side]
    toe_b = bone_index["toe3-1." + side]
    shin_b = bone_index["lowerleg02." + side]
    NS, NR = 44, 30
    sole_top = foot_floor + 0.002
    rows = []
    shapes = []
    for i in range(NS):
        t = i / (NS - 1)
        # Stations bunch up at the rounded heel and toe.
        tt = 0.5 - 0.5 * math.cos(math.pi * t)
        z = z0 + length * tt
        near = fv[np.abs(fv[:, 2] - z) < 0.012]
        if len(near) < 3:
            near = fv[np.argsort(np.abs(fv[:, 2] - z))[:6]]
        xmin, xmax = near[:, 0].min() - 0.004, near[:, 0].max() + 0.004
        top = near[:, 1].max() + 0.005
        # Heel and toe are rounded off in plan view and lower at the toe.
        end = min(tt / 0.1, (1 - tt) / 0.16, 1.0)
        round_ = math.sqrt(max(0.0, 1 - (1 - max(end, 0.0)) ** 2))
        cx = 0.5 * (xmin + xmax)
        hw = 0.5 * (xmax - xmin) * max(round_, 0.08)
        # The collar: lower at the back of the ankle, the tongue higher at the front.
        collar = ankle_y + 0.012 if z < ankle[2] + 0.01 else ankle_y + 0.03
        top = min(max(top, sole_top + 0.035), collar)
        top = sole_top + (top - sole_top) * (0.55 + 0.45 * max(round_, 0.0))
        shapes.append([z, cx, hw, top, tt])
    # Smooth the shape along the length (the foot skin is bumpy: toes,
    # tendons), so the shoe has clean lines.
    arr = np.array(shapes)
    for _ in range(6):
        for col_i in (1, 2, 3):
            v_ = arr[:, col_i].copy()
            v_[1:-1] = 0.25 * v_[:-2] + 0.5 * v_[1:-1] + 0.25 * v_[2:]
            arr[:, col_i] = v_
    shapes = [tuple(r) for r in arr]
    for i, (z, cx, hw, top, tt) in enumerate(shapes):
        row = []
        h = top - sole_top
        for j in range(NR):
            a = 2 * math.pi * j / NR
            ca, sa = math.cos(a), math.sin(a)
            # Superellipse: boxy at the bottom, round on top.
            ex = 2.0 / (2.3 if sa > 0 else 6.0)
            px = cx + hw * math.copysign(abs(ca) ** ex, ca)
            py = sole_top + h * (0.42 + 0.58 * math.copysign(abs(sa) ** ex, sa)) if sa > 0 else \
                sole_top + h * 0.42 * (1 - abs(sa) ** ex)
            p = np.array([px, py, z])
            # Colour: navy heel counter, a navy flash along the outside, laces on top.
            col = SHOE
            on_top = sa > 0.55
            if tt < 0.07 and sa > -0.2:
                col = SHOE_ACCENT          # heel tab
            lace_zone = 0.42 < tt < 0.74 and sa > 0.8
            if lace_zone:
                # Bars of lace across the tongue.
                phase = (tt - 0.42) / 0.32 * 6.0
                col = LACE if (phase % 1.0) < 0.5 else (0.7, 0.7, 0.68)
            if tt > 0.85 and on_top:
                col = lerp3(SHOE, (0.85, 0.85, 0.83), 0.4)   # toe-cap seam area
            # Weights: heel part on the foot bone, front on the toe bone,
            # top of the collar partly on the shin so it follows the ankle.
            wt = smoothstep(ball[2] - 0.03, ball[2] + 0.01, z)
            w = {foot_b: 1.0 - wt, toe_b: wt}
            if py > ankle_y and z < ankle[2] + 0.03:
                w[shin_b] = 0.35
                w[foot_b] = w[foot_b] * 0.65
            uv = (a * 0.04, z)   # metres: around the shoe, along it
            row.append(add_vertex("Shoes", p, srgb_to_linear(col), uv, -1, w))
        rows.append(row)
    sf = out["Shoes"]["f"]
    for i in range(NS - 1):
        for j in range(NR):
            a, b = rows[i][j], rows[i][(j + 1) % NR]
            c2, d = rows[i + 1][j], rows[i + 1][(j + 1) % NR]
            sf += [(a, b, c2), (b, d, c2)]
    # Close the heel and toe ends with fans.
    for i, flip in ((0, True), (NS - 1, False)):
        ctr = np.mean([out["Shoes"]["p"][k] for k in rows[i]], axis=0)
        w = {foot_b: 1.0} if i == 0 else {toe_b: 1.0}
        ci = add_vertex("Shoes", ctr, srgb_to_linear(SHOE), (0, 0), -1, w)
        for j in range(NR):
            a, b = rows[i][j], rows[i][(j + 1) % NR]
            sf.append((ci, b, a) if flip else (ci, a, b))
    # Sole: a slab under the upper, white midsole over a dark outsole, thicker
    # at the heel, with the toe curving up a little ("toe spring").
    outline = []
    for i in range(NS):
        z, cx, hw, top, tt = shapes[i]
        outline.append((z, cx, hw * 1.06 + 0.003, tt))
    layers = [(0.004, MIDSOLE, 0.0), (-0.014, MIDSOLE, 1.0), (-0.016, OUTSOLE, 1.0), (-0.024, OUTSOLE, 0.92)]
    NO = 2 * NS
    ring_ids = []
    for (dy, col, scale) in layers:
        ids = []
        pts = [(z, cx + hw * scale, tt) for z, cx, hw, tt in outline] + \
              [(z, cx - hw * scale, tt) for z, cx, hw, tt in reversed(outline)]
        for z, x_, tt in pts:
            heel = 0.008 * smoothstep(0.45, 0.15, tt)           # thicker heel
            spring = 0.012 * smoothstep(0.82, 1.0, tt) ** 1.5    # toe spring
            yv = sole_top + dy - (heel if dy < 0 else 0.0) + (spring if dy < 0 else 0.0)
            wt = smoothstep(ball[2] - 0.03, ball[2] + 0.01, z)
            ids.append(add_vertex("Shoes", (x_, yv, z), srgb_to_linear(col), (x_ * 1.0, z), -1,
                                  {foot_b: 1.0 - wt, toe_b: wt}))
        ring_ids.append(ids)
    for li in range(len(layers) - 1):
        a_ids, b_ids = ring_ids[li], ring_ids[li + 1]
        for k in range(NO):
            a, b = a_ids[k], a_ids[(k + 1) % NO]
            c2, d = b_ids[k], b_ids[(k + 1) % NO]
            sf += [(a, b, c2), (b, d, c2)]
    # Bottom face of the outsole and top face of the midsole (fans from the
    # centre; the top one is hidden under the upper but closes any gap).
    for ids, col, up in ((ring_ids[-1], OUTSOLE, False), (ring_ids[0], MIDSOLE, True)):
        ctr = np.mean([out["Shoes"]["p"][k] for k in ids], axis=0)
        ci = add_vertex("Shoes", ctr, srgb_to_linear(col), (0, 0), -1, {foot_b: 1.0})
        for k in range(NO):
            a, b = ids[k], ids[(k + 1) % NO]
            sf.append((ci, b, a) if up else (ci, a, b))


build_shoe("L")
build_shoe("R")


# Cap crown with panel seams, and a button on top.
def cap_col(v):
    p = cap_p[v]
    th = math.atan2(p[0] - head_c[0], p[2] - head_c[2])
    seam = min(abs(((th - k * math.pi / 3) + math.pi) % (2 * math.pi) - math.pi) for k in range(6))
    r = math.hypot(p[0] - head_c[0], p[2] - head_c[2])
    k = smoothstep(0.004, 0.0, seam * r)
    return srgb_to_linear(lerp3(CAP, CAP_SEAM, 0.8 * k))


add_part("Cap", cap_f, lambda v: cap_p[v], cap_col, "cap")
top_v = max(cap_p, key=lambda v: cap_p[v][1])
top_p = cap_p[top_v]
bt = []
ctr = add_vertex("Cap", top_p + np.array([0, 0.006, 0]), srgb_to_linear(CAP), (0, 0), -1, {bone_index["head"]: 1.0})
for s_ in range(10):
    a_ = 2 * math.pi * s_ / 10
    bt.append(add_vertex("Cap", top_p + np.array([0.008 * math.cos(a_), 0.001, 0.008 * math.sin(a_)]),
                         srgb_to_linear(CAP), (0, 0), -1, {bone_index["head"]: 1.0}))
for s_ in range(10):
    out["Cap"]["f"].append((ctr, bt[(s_ + 1) % 10], bt[s_]))

# Brim: a curved peak fixed to the front edge of the cap, with real thickness
# and a rounded front edge. Darker underneath (cuts glare on a real cap).
nb, border = adjacency(cap_f)
edge = [cap_p[v] for v in border]


def ang(p):
    return math.atan2(p[0] - head_c[0], p[2] - head_c[2])


NA, NR = 23, 7
SPAN = 66.0   # the brim covers +-66 degrees around the front of the head
inner = []
for i in range(NA):
    th = math.radians(-SPAN + 2 * SPAN * i / (NA - 1))
    near = sorted(edge, key=lambda p: abs((ang(p) - th + math.pi) % (2 * math.pi) - math.pi))[:3]
    inner.append(np.mean(near, axis=0) + np.array([0, -0.002, 0]))
top_rows, bot_rows = [], []
head_w = {bone_index["head"]: 1.0}
for j in range(NR):
    t = j / (NR - 1)
    trow, brow = [], []
    for i, p0 in enumerate(inner):
        th = math.radians(-SPAN + 2 * SPAN * i / (NA - 1))
        # The peak is longest in the middle and runs out to nothing at the
        # sides, like a real cap's D-shaped brim.
        reach = 0.072 * max(1.0 - (abs(th) / math.radians(SPAN)) ** 2.2, 0.0) ** 0.6 * t + 0.003 * t
        d = np.array([math.sin(th) * 0.55, 0.0, math.cos(th)])
        d /= np.linalg.norm(d)
        # Curve: the sides bend down a little more than the middle and the
        # whole peak tips down a touch.
        droop = 0.012 * t + 0.012 * (math.sin(th) ** 2) * t * t
        p = p0 + d * reach + np.array([0, -droop, 0])
        thick = 0.0045 * (1.0 - 0.5 * t)
        uv = (th * 0.09 / BODY_UV_M, t * 0.075 / BODY_UV_M)
        trow.append(add_vertex("Cap", p, srgb_to_linear(CAP), uv, -1, head_w))
        brow.append(add_vertex("Cap", p + np.array([0, -thick, 0]) - d * 0.001 * t,
                               srgb_to_linear(CAP_BRIM_UNDER), uv, -1, head_w))
    top_rows.append(trow)
    bot_rows.append(brow)
cf = out["Cap"]["f"]
for j in range(NR - 1):
    for i in range(NA - 1):
        a, b, c2, d = top_rows[j][i], top_rows[j][i + 1], top_rows[j + 1][i], top_rows[j + 1][i + 1]
        cf += [(a, c2, b), (b, c2, d)]
        a, b, c2, d = bot_rows[j][i], bot_rows[j][i + 1], bot_rows[j + 1][i], bot_rows[j + 1][i + 1]
        cf += [(a, b, c2), (b, d, c2)]
# Outer edge: join the top and bottom skins.
for i in range(NA - 1):
    a, b = top_rows[-1][i], top_rows[-1][i + 1]
    c2, d = bot_rows[-1][i], bot_rows[-1][i + 1]
    cf += [(a, c2, b), (b, c2, d)]

# Eyes from MakeHuman's high-poly eye proxy, with the eye texture.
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
eo = out["Eyes"]
eremap = {}
head_only = {bone_index["head"]: 1.0}
# The eye proxy has a clear cornea shell over each eyeball; it would render as
# an opaque white cap, so it is left out (its faces use a tiny UV corner).
for g, idx, tex in efaces:
    if all(ti >= 0 and evt[ti][0] > 0.85 for ti in tex):
        continue
    ids = []
    for vi, ti in zip(idx, tex):
        key = (vi, ti)
        if key not in eremap:
            uv = (evt[ti][0], 1.0 - evt[ti][1]) if ti >= 0 else (0.0, 0.0)
            eremap[key] = add_vertex("Eyes", eye_pos[vi], (1.0, 1.0, 1.0), uv, -1, head_only)
            eo["weld"][eremap[key]] = ("eye", vi)
        ids.append(eremap[key])
    for k in range(1, len(ids) - 1):
        eo["f"].append((ids[0], ids[k], ids[k + 1]))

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


def welded_normals(o):
    """Smooth normals shared by all vertices that are the same point."""
    pos = np.array(o["p"], dtype=np.float64)
    keys = o["weld"]
    kid = {}
    group = np.array([kid.setdefault(k, len(kid)) for k in keys])
    acc = np.zeros((len(kid), 3))
    for a, b, c in o["f"]:
        fn = np.cross(pos[b] - pos[a], pos[c] - pos[a])
        acc[group[a]] += fn
        acc[group[b]] += fn
        acc[group[c]] += fn
    n = acc[group]
    ln = np.linalg.norm(n, axis=1)
    ln[ln < 1e-12] = 1.0
    return n / ln[:, None]


FLOAT, USHORT, UINT = 5126, 5123, 5125
primitives = []
materials = []
for name in MATS:
    o = out[name]
    if not o["f"]:
        continue
    pos = np.array(o["p"], dtype=np.float32)
    fl = np.array(o["f"], dtype=np.uint32)
    nrm = welded_normals(o).astype(np.float32)
    col = np.array([list(c) for c in o["c"]], dtype=np.float32)
    uvarr = np.array(o["uv"], dtype=np.float32)
    joints = np.zeros((len(pos), 4), dtype=np.uint16)
    weights = np.zeros((len(pos), 4), dtype=np.float32)
    for k, src in enumerate(o["src"]):
        if (name, k) in extra_weights:
            wdict = extra_weights[(name, k)]
        elif src >= 0:
            wdict = vw[src]
        else:
            wdict = {bone_index["head"]: 1.0}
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
        "TEXCOORD_0": add_accessor(uvarr, FLOAT, "VEC2", 34962),
        "COLOR_0": add_accessor(col, FLOAT, "VEC4", 34962),
        "JOINTS_0": add_accessor(joints, USHORT, "VEC4", 34962),
        "WEIGHTS_0": add_accessor(weights, FLOAT, "VEC4", 34962),
    }
    ind = add_accessor(fl.reshape(-1), UINT, "SCALAR", 34963)
    primitives.append({"attributes": attrs, "indices": ind, "material": len(materials)})
    materials.append({"name": name, "doubleSided": name in ("Shirt", "Trousers", "Cap"),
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
