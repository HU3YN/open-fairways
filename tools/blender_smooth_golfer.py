"""Smooths the golfer: rounds off the blocky parts of assets/golfer.glb with
Blender's Subdivision Surface (Catmull-Clark) and writes the result back.

Run with Blender 4.x (no window), after tools/build_golfer.py:

    python3 tools/build_golfer.py <makehuman/data folder> /tmp/golfer_raw.glb
    blender -b --python tools/blender_smooth_golfer.py -- /tmp/golfer_raw.glb assets/golfer.glb

(build_golfer.py also writes the detail textures next to its output, under
/tmp/golfer/ in this example; they do not change, so the ones in
assets/golfer/ stay valid. To rebuild those too, build straight into
assets/golfer.glb and pass that file as both the input and the output.)

What it does
------------
build_golfer.py makes the body from MakeHuman's base mesh, which is dense on
the face and hands but has edges 2-5 cm long on the clothes, so the polo,
the chinos and the cap had polygonal outlines. This script:

  * reads the glTF file itself (no Blender glTF import/export, so the
    skeleton, every node and bone name, the bind matrices, the material names
    and the texture files stay exactly as they were: scripts/golfer.gd poses
    bones by name and by their local axes, and the caddy reuses the model);
  * turns each coarse surface into a Blender mesh (welding the copies of a
    vertex that build_golfer.py made at UV seams, so the seams stay closed),
    joins its triangles back into quads, applies a Subdivision Surface
    modifier, and reads the smooth mesh back with interpolated UVs, vertex
    colours and bone weights, and smooth normals;
  * for the skin, only the arms, neck and ankles are subdivided (the face and
    hands are already dense). Where that patch meets the untouched skin, its
    edge is snapped back onto the original edge and given the original
    normals, so there is no crack or shading seam.

The file is stamped in asset.generator, and the script refuses to smooth a
file twice.
"""
import json
import struct
import sys

import bpy
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, DST = argv[0], argv[1]
STAMP = "+ blender_smooth_golfer.py"

# Surfaces smoothed as a whole, and their subdivision level.
FULL = {"Shirt": 1, "Trousers": 1, "Cap": 1}
# Surfaces smoothed in part: faces whose main bone starts with one of these.
PARTIAL = {"Skin": (1, ("lowerarm", "upperarm", "neck", "lowerleg"))}

# ---------------------------------------------------------------------------
# glTF reading
# ---------------------------------------------------------------------------
data = open(SRC, "rb").read()
jlen = struct.unpack("<I", data[12:16])[0]
gltf = json.loads(data[20:20 + jlen])
blob = data[20 + jlen + 8:]
if STAMP in gltf["asset"].get("generator", ""):
    raise SystemExit("%s is already smoothed; rebuild it with tools/build_golfer.py first" % SRC)

CT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def read_acc(i):
    a = gltf["accessors"][i]
    v = gltf["bufferViews"][a["bufferView"]]
    n = NC[a["type"]]
    arr = np.frombuffer(blob, dtype=CT[a["componentType"]], count=a["count"] * n,
                        offset=v.get("byteOffset", 0) + a.get("byteOffset", 0)).copy()
    return arr.reshape(a["count"], n) if n > 1 else arr


bone_names = [n["name"] for n in gltf["nodes"]]
skin_joints = gltf["skins"][0]["joints"]

# ---------------------------------------------------------------------------
# Subdivision in Blender
# ---------------------------------------------------------------------------
bpy.ops.wm.read_factory_settings(use_empty=True)


def weld(P):
    """Unique positions (bit-exact copies are the same vertex)."""
    U, first, inv = np.unique(P, axis=0, return_index=True, return_inverse=True)
    return U, first, inv.reshape(-1)


def subdivide(prim, tris, level):
    """Subdivides the triangles `tris` (indices into prim's arrays).
    Returns dict of output arrays plus the welded source data for seams."""
    P, UV, C, J, W = prim["P"], prim["UV"], prim["C"], prim["J"], prim["W"]
    U, first, inv = weld(P)
    faces = inv[tris]
    ok = (faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2])
    faces, tris = faces[ok], tris[ok]
    # Only the welded vertices these faces use.
    used = np.unique(faces)
    remap = -np.ones(len(U), dtype=np.int64)
    remap[used] = np.arange(len(used))
    faces = remap[faces]
    U, first = U[used], first[used]

    me = bpy.data.meshes.new("part")
    me.from_pydata(U.astype(np.float64).tolist(), [], faces.tolist())
    uvl = me.uv_layers.new(name="UVMap")
    uvl.data.foreach_set("uv", UV[tris].reshape(-1).astype(np.float32))
    col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    col.data.foreach_set("color", C[first].reshape(-1).astype(np.float32))
    me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), dtype=bool))
    me.validate(clean_customdata=False)
    ob = bpy.data.objects.new("part", me)
    bpy.context.collection.objects.link(ob)
    groups = {}
    for k, src in enumerate(first):
        for j in range(4):
            w = float(W[src, j])
            if w <= 0.0:
                continue
            b = int(J[src, j])
            if b not in groups:
                groups[b] = ob.vertex_groups.new(name=str(b))
            groups[b].add([k], w, "REPLACE")

    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    # Triangles back to quads: Catmull-Clark gives much rounder results on
    # the quads MakeHuman's mesh was made of than on split triangles.
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.tris_convert_to_quads(face_threshold=0.7, shape_threshold=0.7)
    bpy.ops.object.mode_set(mode="OBJECT")
    m = ob.modifiers.new("Subsurf", "SUBSURF")
    m.levels = level
    m.render_levels = level
    m.quality = 3
    m.uv_smooth = "PRESERVE_BOUNDARIES"
    m.boundary_smooth = "ALL"
    bpy.ops.object.modifier_apply(modifier=m.name)

    me = ob.data
    me.calc_loop_triangles()
    nv = len(me.vertices)
    pos = np.empty(nv * 3, dtype=np.float32)
    me.vertices.foreach_get("co", pos)
    pos = pos.reshape(-1, 3)
    nrm = np.empty(nv * 3, dtype=np.float32)
    me.vertex_normals.foreach_get("vector", nrm)
    nrm = nrm.reshape(-1, 3)
    cols = np.empty(nv * 4, dtype=np.float32)
    me.attributes["Col"].data.foreach_get("color", cols)
    cols = cols.reshape(-1, 4)
    nt = len(me.loop_triangles)
    tl = np.empty(nt * 3, dtype=np.int64)
    me.loop_triangles.foreach_get("loops", tl)
    tv = np.empty(nt * 3, dtype=np.int64)
    me.loop_triangles.foreach_get("vertices", tv)
    luv = np.empty(len(me.loops) * 2, dtype=np.float32)
    me.uv_layers[0].data.foreach_get("uv", luv)
    luv = luv.reshape(-1, 2)
    # Bone weights: the four strongest, normalised.
    gid = {g.index: int(g.name) for g in ob.vertex_groups}
    vj = np.zeros((nv, 4), dtype=np.uint16)
    vw = np.zeros((nv, 4), dtype=np.float32)
    for v in me.vertices:
        g = sorted(((e.weight, gid[e.group]) for e in v.groups if e.weight > 1e-5), reverse=True)[:4]
        tot = sum(w for w, _ in g)
        for j, (w, b) in enumerate(g):
            vj[v.index, j] = b
            vw[v.index, j] = w / tot
    # Boundary vertices (edges used by one face).
    ecount = {}
    for poly in me.polygons:
        for ek in poly.edge_keys:
            ecount[ek] = ecount.get(ek, 0) + 1
    bverts = sorted({v for ek, n in ecount.items() if n == 1 for v in ek})
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)

    # Output vertices: one per (vertex, UV) pair, so UV seams split again.
    corner_uv = luv[tl]
    keys = np.concatenate([tv[:, None].astype(np.float64), np.round(corner_uv.astype(np.float64) * 1e6)], axis=1)
    uk, uidx, uinv = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    uinv = uinv.reshape(-1)
    ov = tv[uidx]
    out = {
        "P": pos[ov], "N": nrm[ov], "UV": corner_uv[uidx], "C": cols[ov],
        "J": vj[ov], "W": vw[ov], "I": uinv.reshape(-1, 3).astype(np.uint32),
        "src_vert": ov, "bverts": np.array(bverts, dtype=np.int64),
        "cage": U, "cage_faces": faces,
    }
    return out


def seg_snap(points, a, b):
    """Closest point on each of the segments a-b for every point.
    Returns (closest point, segment index, t along it, distance)."""
    ab = b - a
    ll = np.maximum((ab * ab).sum(axis=1), 1e-20)
    t = ((points[:, None, :] - a[None]) * ab[None]).sum(axis=2) / ll[None]
    t = np.clip(t, 0.0, 1.0)
    q = a[None] + t[..., None] * ab[None]
    d = np.linalg.norm(points[:, None, :] - q, axis=2)
    k = np.argmin(d, axis=1)
    r = np.arange(len(points))
    return q[r, k], k, t[r, k], d[r, k]


def smooth_partial(prim, level, prefixes):
    I = prim["I"]
    main = prim["J"][:, 0]
    is_region = np.array([bone_names[skin_joints[b]].startswith(prefixes) for b in range(len(skin_joints))])
    region = is_region[main[I]].all(axis=1)
    sub = subdivide(prim, I[region], level)
    # Snap the patch's edge back onto the original edge, with the original
    # smooth normals, so it meets the untouched skin exactly.
    U, cf = sub["cage"], sub["cage_faces"]
    ecount = {}
    for f in cf:
        for k in range(3):
            e = (min(f[k], f[(k + 1) % 3]), max(f[k], f[(k + 1) % 3]))
            ecount[e] = ecount.get(e, 0) + 1
    bedges = np.array([e for e, n in ecount.items() if n == 1], dtype=np.int64)
    # Original normals per welded cage vertex.
    Uall, first_all, _ = weld(prim["P"])
    lut = {tuple(p): prim["N"][first_all[i]] for i, p in enumerate(Uall)}
    a, b = U[bedges[:, 0]], U[bedges[:, 1]]
    na = np.array([lut[tuple(p)] for p in a])
    nb = np.array([lut[tuple(p)] for p in b])
    bset = set(sub["bverts"].tolist())
    sel = np.array([i for i, v in enumerate(sub["src_vert"]) if v in bset], dtype=np.int64)
    snapped = 0
    if len(sel):
        q, k, t, d = seg_snap(sub["P"][sel].astype(np.float64), a.astype(np.float64), b.astype(np.float64))
        close = d < 0.01
        sel, q, k, t = sel[close], q[close], k[close], t[close]
        sub["P"][sel] = q
        n = na[k] * (1 - t)[:, None] + nb[k] * t[:, None]
        sub["N"][sel] = n / np.linalg.norm(n, axis=1, keepdims=True)
        snapped = len(sel)
    # Untouched part: the original triangles and vertices.
    rest = I[~region]
    used = np.unique(rest)
    remap = -np.ones(len(prim["P"]), dtype=np.int64)
    remap[used] = np.arange(len(used))
    out = {k: np.concatenate([prim[k][used], sub[k]]) for k in ("P", "N", "UV", "C", "J", "W")}
    out["I"] = np.concatenate([remap[rest], sub["I"] + len(used)]).astype(np.uint32)
    print("  %s: %d of %d triangles subdivided, %d edge vertices snapped" % (prim["name"], int(region.sum()), len(I), snapped))
    return out


# ---------------------------------------------------------------------------
# Process every surface
# ---------------------------------------------------------------------------
prims_out = []
for p in gltf["meshes"][0]["primitives"]:
    name = gltf["materials"][p["material"]]["name"]
    at = p["attributes"]
    prim = {"name": name, "P": read_acc(at["POSITION"]), "N": read_acc(at["NORMAL"]),
            "UV": read_acc(at["TEXCOORD_0"]), "C": read_acc(at["COLOR_0"]),
            "J": read_acc(at["JOINTS_0"]), "W": read_acc(at["WEIGHTS_0"]),
            "I": read_acc(p["indices"]).reshape(-1, 3).astype(np.int64)}
    before = len(prim["I"])
    if name in FULL:
        res = subdivide(prim, prim["I"], FULL[name])
    elif name in PARTIAL:
        lv, pre = PARTIAL[name]
        res = smooth_partial(prim, lv, pre)
    else:
        res = {k: prim[k] for k in ("P", "N", "UV", "C", "J", "W")}
        res["I"] = prim["I"].astype(np.uint32)
    print("%-9s %6d -> %6d triangles" % (name, before, len(res["I"])))
    prims_out.append((p, res))

# ---------------------------------------------------------------------------
# glTF writing: same JSON, new buffers for the mesh, same bind matrices
# ---------------------------------------------------------------------------
ibm = read_acc(gltf["skins"][0]["inverseBindMatrices"])
bin_data = bytearray()
views, accs = [], []


def add(arr, comp, typ, target=None, minmax=False):
    while len(bin_data) % 4:
        bin_data.append(0)
    off = len(bin_data)
    bin_data.extend(arr.tobytes())
    v = {"buffer": 0, "byteOffset": off, "byteLength": arr.nbytes}
    if target:
        v["target"] = target
    views.append(v)
    a = {"bufferView": len(views) - 1, "componentType": comp, "count": int(arr.shape[0]), "type": typ}
    if minmax:
        a["min"] = arr.min(axis=0).tolist()
        a["max"] = arr.max(axis=0).tolist()
    accs.append(a)
    return len(accs) - 1


total = 0
new_prims = []
for p, r in prims_out:
    n = r["N"].astype(np.float32)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    w = r["W"].astype(np.float32)
    w /= np.maximum(w.sum(axis=1, keepdims=True), 1e-12)
    attrs = {
        "POSITION": add(r["P"].astype(np.float32), 5126, "VEC3", 34962, True),
        "NORMAL": add(n, 5126, "VEC3", 34962),
        "TEXCOORD_0": add(r["UV"].astype(np.float32), 5126, "VEC2", 34962),
        "COLOR_0": add(r["C"].astype(np.float32), 5126, "VEC4", 34962),
        "JOINTS_0": add(r["J"].astype(np.uint16), 5123, "VEC4", 34962),
        "WEIGHTS_0": add(w, 5126, "VEC4", 34962),
    }
    ind = add(r["I"].reshape(-1).astype(np.uint32), 5125, "SCALAR", 34963)
    q = dict(p)
    q["attributes"] = attrs
    q["indices"] = ind
    new_prims.append(q)
    total += len(r["I"])
gltf["meshes"][0]["primitives"] = new_prims
gltf["skins"][0]["inverseBindMatrices"] = add(ibm.astype(np.float32), 5126, "MAT4")
gltf["accessors"] = accs
gltf["bufferViews"] = views
gltf["buffers"] = [{"byteLength": len(bin_data)}]
gltf["asset"]["generator"] = gltf["asset"].get("generator", "") + " " + STAMP
js = json.dumps(gltf).encode()
while len(js) % 4:
    js += b" "
while len(bin_data) % 4:
    bin_data.append(0)
with open(DST, "wb") as f:
    f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(bin_data)))
    f.write(struct.pack("<II", len(js), 0x4E4F534A))
    f.write(js)
    f.write(struct.pack("<II", len(bin_data), 0x004E4942))
    f.write(bin_data)
print("total %d triangles; wrote %s (%d KB)" % (total, DST, len(bin_data) // 1024))
