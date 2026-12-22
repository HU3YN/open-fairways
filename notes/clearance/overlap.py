import numpy as np, json, struct, sys, os

def read(name):
    global g, b
    f = open('assets/' + name + '.glb', 'rb')
    f.seek(12)
    n, t = struct.unpack('<II', f.read(8))
    g = json.loads(f.read(n))
    f.read(8)
    b = bytearray(f.read())

def arr(i):
    a = g['accessors'][i]
    v = g['bufferViews'][a['bufferView']]
    return np.frombuffer(b, {5126: '<f4', 5123: '<u2', 5121: 'u1', 5125: '<u4'}[a['componentType']], count=a['count'] * {'MAT4': 16, 'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']], offset=v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(a['count'], -1)

def mat(p):
    return g['materials'][p['material']]['name']

def meshes():
    for n in g['nodes']:
        if 'mesh' in n:
            yield (n['name'], g['meshes'][n['mesh']]['primitives'])
from mathutils.bvhtree import BVHTree
from pathlib import Path
folder = Path(os.environ['POSE_DIR'])
read('golfer')
names = json.load(open(folder / 'names.json'))
order = [names.index(g['nodes'][i]['name']) for i in g['skins'][0]['joints']]

# Select triangles in the current golfer rest pose, in metres.
pieces = {}
check_torso = os.getenv('CHECK_TORSO') == '1'
for p in next(meshes())[1]:
    a = p['attributes']
    v = arr(a['POSITION'])
    m = mat(p)
    idx = arr(p['indices']).reshape(-1, 3)
    x, y, z = v.T

    def piece(k, mask):
        f = idx[mask[idx].all(axis=1)]
        ix, rev = np.unique(f.flatten(), return_inverse=True)
        pieces[k] = (v[ix], arr(a['JOINTS_0'])[ix], arr(a['WEIGHTS_0'])[ix], rev.reshape(-1, 3))
    if m == 'Skin':
        piece('head', (y > 1.62) & (abs(x) < 0.105))
        piece('arms', (abs(x) > 0.23) & (y > 0.94))
        if check_torso:
            piece('right_arm', (x < -0.36) & (y > 0.94))
            piece('left_arm', (x > 0.36) & (y > 0.94))
    if m == 'Shirt':
        if check_torso:
            # Exclude sleeves and the shoulder seam in the rest pose.
            piece('chest', (abs(x) < 0.115) & (y < 1.53) & (z > 0.04))
            piece('back', (abs(x) < 0.115) & (y < 1.53) & (z < 0.0))
        piece('shoulder', (abs(x) > 0.104) & (y > 1.215))
    if m == 'Glove':
        piece('glove', y > 0)
    if m == 'Cap':
        piece('cap', y > 0)

def pose(k):
    """Blend Godot skin matrices in GLB joint order."""
    v, j, w, f = pieces[k]
    t = (M[j] * w[:, :, None, None]).sum(1)
    return (np.einsum('ij,ijk->ik', v, t[:, :3]) + t[:, 3], f)

def tree(p, f):
    return BVHTree.FromPolygons(p.tolist(), f.tolist(), all_triangles=True)
clubs = range(14) if os.getenv('ALL_CLUBS') == '1' else [0, 6, 13]
failed = []
for club in clubs:
    frames = np.fromfile(folder / ('swing%d.bin' % club), dtype='<f4').reshape(-1, len(names), 4, 3)[:, order]
    results = {}
    targets = {'head': ['arms', 'shoulder', 'glove'], 'cap': ['arms', 'shoulder', 'glove']}
    if check_torso:
        targets['chest'] = targets['back'] = ['right_arm', 'left_arm', 'glove']
    parts = list(dict.fromkeys(name for group in targets.values() for name in group))
    for i, M in enumerate(frames):
        bodies = [(k, *pose(k)) for k in parts]
        for target, checks in targets.items():
            v, f = pose(target)
            bvh = None
            lo, hi = (v.min(0), v.max(0))
            for name, verts, idx in bodies:
                if name not in checks:
                    continue
                close = ((verts >= lo - 0.045) & (verts <= hi + 0.045)).all(1)
                if not close.any():
                    continue
                if bvh is None:
                    bvh = tree(v, f)
                other = tree(verts, idx[close[idx].any(1)])
                hits = bvh.overlap(other)
                if hits:
                    results.setdefault((target, name), []).append((i + 359, len(hits)))
    print(club, len(frames), {str(k): (len(t), t[0], t[-1], max(t, key=lambda x: x[1])) for k, t in results.items()}, flush=True)
    if results or len(frames) != 361:
        failed.append(club)
if failed:
    raise RuntimeError(f"Contact or incomplete capture for clubs {failed}")
