class_name TreeFactory
extends RefCounted
## Builds tree, shrub and cactus meshes from simple parts (tapered
## cylinders for trunks, lumpy squashed spheres for leaf clumps) and keeps
## a matching set of collision shapes so the ball can hit them.
##
## Vertex colour alpha marks leaves (1) and bark (0); the foliage shader uses
## that to decide what sways in the wind and what glows when backlit.

# Each part: ["trunk", from, to, r0, r1] or ["blob", centre, radii].
const TEMPLATES := {
	"cypress": [
		["trunk", Vector3(0, -0.3, 0), Vector3(0.8, 3.4, 0.2), 0.38, 0.22],
		["trunk", Vector3(0.8, 3.2, 0.2), Vector3(2.4, 4.7, 0.6), 0.18, 0.08],
		["trunk", Vector3(0.7, 3.0, 0.1), Vector3(-1.4, 4.8, -0.3), 0.17, 0.08],
		["blob", Vector3(0.8, 5.4, 0.2), Vector3(3.6, 1.4, 3.2)],
		["blob", Vector3(2.8, 4.9, 0.7), Vector3(2.4, 1.1, 2.2)],
		["blob", Vector3(-1.5, 5.1, -0.3), Vector3(2.4, 1.15, 2.2)],
		["blob", Vector3(0.4, 6.3, 0.0), Vector3(2.3, 1.0, 2.0)],
	],
	"pine": [
		["trunk", Vector3(0, -0.3, 0), Vector3(0, 9.5, 0), 0.34, 0.07],
		["blob", Vector3(0, 3.6, 0), Vector3(2.7, 1.3, 2.7)],
		["blob", Vector3(0, 5.0, 0), Vector3(2.35, 1.25, 2.35)],
		["blob", Vector3(0, 6.4, 0), Vector3(1.95, 1.2, 1.95)],
		["blob", Vector3(0, 7.7, 0), Vector3(1.5, 1.1, 1.5)],
		["blob", Vector3(0, 8.9, 0), Vector3(0.95, 1.0, 0.95)],
		["blob", Vector3(0, 9.9, 0), Vector3(0.45, 0.8, 0.45)],
	],
	"oak": [
		["trunk", Vector3(0, -0.3, 0), Vector3(0, 3.4, 0), 0.52, 0.36],
		["trunk", Vector3(0, 3.2, 0), Vector3(2.0, 5.2, 0.8), 0.24, 0.12],
		["trunk", Vector3(0, 3.2, 0), Vector3(-1.9, 5.4, -0.7), 0.24, 0.12],
		["blob", Vector3(0, 6.2, 0), Vector3(3.9, 2.8, 3.9)],
		["blob", Vector3(2.5, 5.3, 1.0), Vector3(2.8, 2.2, 2.8)],
		["blob", Vector3(-2.4, 5.5, -0.8), Vector3(2.8, 2.2, 2.7)],
		["blob", Vector3(0.5, 7.6, -0.5), Vector3(2.6, 1.9, 2.6)],
		["blob", Vector3(-0.8, 5.1, 2.3), Vector3(2.4, 1.9, 2.4)],
	],
	"shrub": [
		["blob", Vector3(0, 0.7, 0), Vector3(1.45, 0.9, 1.3)],
		["blob", Vector3(0.85, 0.55, 0.4), Vector3(0.95, 0.7, 0.9)],
		["blob", Vector3(-0.75, 0.55, -0.35), Vector3(0.95, 0.7, 0.85)],
	],
	"desert_tree": [
		["trunk", Vector3(0, -0.2, 0), Vector3(0.3, 1.4, 0), 0.26, 0.18],
		["trunk", Vector3(0.3, 1.3, 0), Vector3(1.7, 2.9, 0.4), 0.13, 0.06],
		["trunk", Vector3(0.3, 1.3, 0), Vector3(-1.2, 3.0, -0.5), 0.13, 0.06],
		["trunk", Vector3(0.3, 1.3, 0), Vector3(0.2, 3.3, 1.2), 0.12, 0.06],
		["blob", Vector3(1.8, 3.1, 0.4), Vector3(1.5, 0.65, 1.4)],
		["blob", Vector3(-1.3, 3.2, -0.5), Vector3(1.5, 0.65, 1.4)],
		["blob", Vector3(0.2, 3.5, 1.3), Vector3(1.4, 0.6, 1.3)],
		["blob", Vector3(0.3, 3.7, 0.2), Vector3(1.7, 0.7, 1.6)],
	],
	"cactus": [
		["trunk", Vector3(0, -0.3, 0), Vector3(0, 4.8, 0), 0.34, 0.3],
		["blob", Vector3(0, 4.8, 0), Vector3(0.3, 0.32, 0.3)],
		["trunk", Vector3(0, 2.1, 0), Vector3(0.75, 2.2, 0), 0.22, 0.22],
		["trunk", Vector3(0.75, 2.1, 0), Vector3(0.78, 3.7, 0), 0.22, 0.2],
		["blob", Vector3(0.78, 3.7, 0), Vector3(0.2, 0.22, 0.2)],
		["trunk", Vector3(0, 2.8, 0), Vector3(-0.62, 2.9, 0.1), 0.2, 0.2],
		["trunk", Vector3(-0.62, 2.8, 0.1), Vector3(-0.64, 4.1, 0.1), 0.2, 0.18],
		["blob", Vector3(-0.64, 4.1, 0.1), Vector3(0.18, 0.2, 0.18)],
	],
	"dry_shrub": [
		["blob", Vector3(0, 0.45, 0), Vector3(0.95, 0.55, 0.9)],
		["blob", Vector3(0.55, 0.38, 0.3), Vector3(0.6, 0.45, 0.6)],
		["blob", Vector3(-0.5, 0.36, -0.25), Vector3(0.6, 0.42, 0.55)],
	],
}

const VARIANTS := 3

static var _ico_cache := {}


## Collision description in unit scale: {trunk_r, trunk_h, spheres: [Vector4(x,y,z,r)]}
## Club-lounge integration (Claude): shaders/foliage.gdshader bends each
## crown by the tree's position (its lean, and Astra's growing habit and
## lobes). This is the same bend on the CPU, so the ball's crown spheres
## sit where the leaves are drawn. v is in the tree's own (unscaled,
## unrotated) space, seed its world x/z. Returns [new centre, radius scale].
## Keep in step with the foliage shader's vertex() if that changes.
static func crown_bend(v: Vector3, seed: Vector2) -> Array:
	var lean := Vector2(sin(seed.dot(Vector2(0.33, 0.72))), sin(seed.dot(Vector2(0.57, -0.23))))
	var ch := maxf(0.0, v.y - 1.6)
	var habit := sin(seed.dot(Vector2(1.73, 0.814)) + 1.1)
	var crown := smoothstep(0.0, 3.8, ch)
	var lobe := sin(Vector2(v.x, v.z).dot(Vector2(0.86, 0.41)) + lean.x * 3.0) * cos(Vector2(v.x, v.z).dot(Vector2(0.26, -0.77)) + lean.y * 2.8)
	var sx := 1.0 + crown * (0.12 * habit + lobe * 0.065)
	var sz := 1.0 + crown * (-0.065 * habit + lobe * 0.065)
	var o := Vector3(v.x * sx, v.y + crown * (0.57 * lobe - 0.085 * habit * (v.y - 4.8)), v.z * sz)
	o.x += lean.x * 0.084 * ch
	o.z += lean.y * 0.084 * ch
	o.y += 0.067 * lean.dot(Vector2(o.x, o.z)) * smoothstep(0.0, 2.0, ch)
	return [o, (sx + sz) * 0.5]


static func collision(type: String) -> Dictionary:
	var parts: Array = TEMPLATES[type]
	var trunk_r := 0.0
	var trunk_h := 0.0
	var spheres: Array = []
	var cactus := type == "cactus"
	for part in parts:
		if part[0] == "trunk":
			var a: Vector3 = part[1]
			var b: Vector3 = part[2]
			if a.y < 0.0 or cactus:
				trunk_r = maxf(trunk_r, part[3])
				trunk_h = maxf(trunk_h, b.y)
			if cactus and a.y >= 0.0:
				spheres.append(Vector4(b.x, (a.y + b.y) * 0.5, b.z, maxf(0.3, absf(b.y - a.y) * 0.5)))
		else:
			if cactus:
				continue
			var c: Vector3 = part[1]
			var r: Vector3 = part[2]
			spheres.append(Vector4(c.x, c.y, c.z, (r.x + r.z) * 0.5 * 0.95))
	return {"trunk_r": trunk_r, "trunk_h": trunk_h, "spheres": spheres, "solid": cactus}


## One mesh per variant. `hi` (trees in and near play) gets rounder trunks
## and leaf clumps than the far-away scenery trees.
## far_twin: a lighter mesh of exactly the same tree (detailed or scenery), for
## laptop mode at a distance: the same crown shapes in the same places (the
## random numbers run exactly as for the detailed tree), with a simpler
## core and every third leaf card, a little larger.
## lite_core (round 106, laptop mode): the detailed tree with the twin's
## simpler solid core (a quarter of its triangles) under all of the leaf
## cards, which make the crown's outline, so it reads the same.
## shadow_core (round 118, with far_twin): the light twin with the plainest
## solid core (20 triangles a crown instead of 80) for the sun-shadow
## stand-in on Low and Balanced; the leaf cards, which make the outline of
## the shadow, are the twin's.
static func build_mesh(type: String, variant: int, leaf: Color, bark: Color, hi: bool, far_twin := false, lite_core := false, shadow_core := false) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(type) + variant * 977
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts: Array = TEMPLATES[type]
	var cactus := type == "cactus"
	var jitter := 0.0 if variant == 0 else 0.18
	# Trunk and branch pieces first. A cactus's arm is two pieces (out, then
	# up); those are joined into one tube with a rounded elbow and a domed
	# tip, so the arms grow smoothly out of the stem.
	var chains: Array = []   # each: [points, r0, r1, template end, is the main trunk]
	for part in parts:
		if part[0] != "trunk":
			continue
		var a: Vector3 = part[1]
		var b: Vector3 = part[2]
		if a.y >= 0.0:
			b += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * jitter * b.distance_to(a) * 0.5
		if cactus and not chains.is_empty():
			var last: Array = chains[-1]
			var tip: Vector3 = last[3]
			if (part[1] as Vector3).distance_to(tip) < 0.15:
				(last[0] as Array).append(b)
				last[2] = part[4]
				last[3] = part[2]
				continue
		chains.append([[a, b], part[3], part[4], part[2], a.y < 0.0])
	var sides: int = (36 if hi else 20) if cactus else (20 if hi else 10)
	for ch in chains:
		var col := leaf if cactus else bark
		var pts := _fillet(ch[0], 0.32)
		_add_tube(st, pts, ch[1], ch[2], (10 if not cactus else 20) if far_twin else sides, Color(col.r, col.g, col.b, 0.0), cactus, cactus, ch[4] and not cactus, hi and not far_twin)
	for part in parts:
		if part[0] != "blob":
			continue
		var c: Vector3 = part[1]
		var r: Vector3 = part[2]
		c += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * jitter * r.x
		r *= 1.0 + rng.randf_range(-1, 1) * jitter
		var tone := leaf * rng.randf_range(0.9, 1.1)
		if cactus:
			# The tube's domed tips replace the little cap blobs.
			continue
		# A darker solid core so you can't see through the crown, then
		# many small leaf cards around it for a leafy outline.
		var core := tone * 0.78
		# (The plain 20-sided core sits a little further out, so its flat faces
		# fill about as much of the crown as the rounder one.)
		_add_blob(st, c, r * (0.9 if shadow_core else 0.84), Color(core.r, core.g, core.b, 1.0), 0 if shadow_core else (1 if (far_twin or lite_core or not hi) else 2), rng, 0.2 if hi else 0.12)
		_add_leaf_cards(st, c, r, Color(tone.r, tone.g, tone.b, 1.0), 70 if hi else 26, rng, 3 if far_twin else 1)
	return st.commit()


## Rounds the corners of a polyline: each inner corner becomes a short
## curve (a quadratic Bezier from `radius` metres before it to `radius`
## metres after it).
static func _fillet(src: Array, radius: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.append(src[0])
	for i in range(1, src.size() - 1):
		var p0: Vector3 = src[i - 1]
		var p1: Vector3 = src[i]
		var p2: Vector3 = src[i + 1]
		var d0 := minf(radius, p0.distance_to(p1) * 0.45)
		var d1 := minf(radius, p1.distance_to(p2) * 0.45)
		var s := p1 + (p0 - p1).normalized() * d0
		var e := p1 + (p2 - p1).normalized() * d1
		for k in 7:
			var t := float(k) / 6.0
			out.append(s.lerp(p1, t).lerp(p1.lerp(e, t), t))
	out.append(src[-1])
	return out


## A round tube along a path: tapering from r0 to r1, with smooth normals
## that follow the taper (and the ribs of a cactus), an optional rounded
## dome on the far end and an optional root flare at the ground.
static func _add_tube(st: SurfaceTool, path: PackedVector3Array, r0: float, r1: float, sides: int, col: Color,
		ribs: bool, dome: bool, flare: bool, hi: bool) -> void:
	# Rings every ~1 m (2.5 m far away) along straight runs, bunched up
	# near a flared root; every point of a curved elbow is kept.
	var pts := PackedVector3Array()
	var len_acc := PackedFloat32Array()
	var total := 0.0
	pts.append(path[0])
	len_acc.append(0.0)
	for i in range(1, path.size()):
		var seg := path[i - 1].distance_to(path[i])
		var n := maxi(1, int(ceil(seg / (1.0 if hi else 2.5))))
		var bunch := flare and i == 1
		if bunch:
			n = maxi(n, 6 if hi else 3)
		for k in range(1, n + 1):
			var t := float(k) / n
			if bunch:
				t = t * t   # rings bunch up near the ground for the flare
			pts.append(path[i - 1].lerp(path[i], t))
			len_acc.append(total + seg * t)
		total += seg
	var ring_count := pts.size()
	var rad := PackedFloat32Array()
	for i in ring_count:
		var r := lerpf(r0, r1, len_acc[i] / maxf(total, 1e-4))
		if flare:
			# Roots spread the trunk out where it meets the ground.
			r *= 1.0 + 0.55 * exp(-maxf(pts[i].y + 0.05, 0.0) / 0.28)
		rad.append(r)
	var dome_rings := (4 if hi else 2) if dome else 0
	var tangents := PackedVector3Array()
	for i in ring_count:
		tangents.append((pts[mini(i + 1, ring_count - 1)] - pts[maxi(i - 1, 0)]).normalized())
	# A frame carried along the path without twisting.
	var ref := Vector3.UP if absf(tangents[0].y) < 0.9 else Vector3.RIGHT
	var u := tangents[0].cross(ref).normalized()
	var rings: Array = []   # each: [positions, normals, colour]
	for i in ring_count + dome_rings:
		var ii := mini(i, ring_count - 1)
		var t: Vector3 = tangents[ii]
		u = (u - t * u.dot(t)).normalized()
		var v := t.cross(u).normalized()
		var centre: Vector3 = pts[ii]
		var r: float = rad[ii]
		var slope := 0.0
		var phi := 0.0
		var rib_k := 1.0
		if i < ring_count:
			var j0 := maxi(i - 1, 0)
			var j1 := mini(i + 1, ring_count - 1)
			slope = (rad[j1] - rad[j0]) / maxf(len_acc[j1] - len_acc[j0], 1e-4)
		else:
			phi = PI * 0.5 * float(i - ring_count + 1) / (dome_rings + 1)
			centre = pts[ring_count - 1] + t * rad[ring_count - 1] * sin(phi) * 0.85
			r = rad[ring_count - 1] * cos(phi)
			rib_k = cos(phi)
		# Darker toward the ground (fake ambient occlusion).
		var c := col * lerpf(0.65, 1.0, clampf(centre.y / 3.0, 0.0, 1.0))
		c.a = col.a
		var ps := PackedVector3Array()
		var ns := PackedVector3Array()
		for k in sides + 1:
			var ang := TAU * float(k % sides) / sides
			var radial := u * cos(ang) + v * sin(ang)
			var around := -u * sin(ang) + v * cos(ang)
			var rib := 1.0
			var drib := 0.0
			if ribs:
				rib = 1.0 + 0.07 * rib_k * cos(ang * 6.0)
				drib = -0.42 * rib_k * sin(ang * 6.0)
			ps.append(centre + radial * r * rib)
			var n := radial - around * (drib / rib) - t * slope
			if i >= ring_count:
				n = (radial - around * (drib / rib)) * cos(phi) + t * sin(phi) * 1.2
			ns.append(n.normalized())
		rings.append([ps, ns, c])
	for i in rings.size() - 1:
		var ra: Array = rings[i]
		var rb: Array = rings[i + 1]
		var pa: PackedVector3Array = ra[0]
		var na: PackedVector3Array = ra[1]
		var pb: PackedVector3Array = rb[0]
		var nb: PackedVector3Array = rb[1]
		for k in sides:
			_tri(st, pa[k], na[k], ra[2], pb[k], nb[k], rb[2], pa[k + 1], na[k + 1], ra[2])
			_tri(st, pa[k + 1], na[k + 1], ra[2], pb[k], nb[k], rb[2], pb[k + 1], nb[k + 1], rb[2])
	if dome:
		var rl: Array = rings[-1]
		var tl: Vector3 = tangents[ring_count - 1]
		var apex := pts[ring_count - 1] + tl * rad[ring_count - 1] * 0.85
		var pl: PackedVector3Array = rl[0]
		var nl: PackedVector3Array = rl[1]
		for k in sides:
			_tri(st, pl[k], nl[k], rl[2], apex, tl, rl[2], pl[k + 1], nl[k + 1], rl[2])


static func _tri(st: SurfaceTool, a: Vector3, na: Vector3, ca: Color, b: Vector3, nb: Vector3, cb: Color, c: Vector3, nc: Vector3, cc: Color,
		ua := Vector2(-1, -1), ub := Vector2(-1, -1), uc := Vector2(-1, -1)) -> void:
	st.set_color(ca)
	st.set_normal(na)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_normal(nb)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_normal(nc)
	st.set_uv(uc)
	st.add_vertex(c)


static func _add_blob(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, subdiv: int, rng: RandomNumberGenerator, lump: float) -> void:
	var ico: Array = _icosphere(subdiv)
	var verts: PackedVector3Array = ico[0]
	var tris: PackedInt32Array = ico[1]
	var seed_off := Vector3(rng.randf() * 10.0, rng.randf() * 10.0, rng.randf() * 10.0)
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var cols := PackedColorArray()
	pos.resize(verts.size())
	nrm.resize(verts.size())
	cols.resize(verts.size())
	for i in verts.size():
		var d: Vector3 = verts[i]
		var q := d + seed_off
		var bump := 1.0 + lump * (sin(q.x * 3.1) * sin(q.y * 2.7 + 1.3) * sin(q.z * 3.3 + 0.7) * 1.6 + sin(q.x * 7.0 + q.z * 6.0) * 0.35)
		pos[i] = c + Vector3(d.x * r.x, d.y * r.y, d.z * r.z) * bump
		# Soft "puffy" normal: mostly the sphere direction, slightly tilted up.
		nrm[i] = (d + Vector3(0, 0.25, 0)).normalized()
		var shade := lerpf(0.5, 1.08, d.y * 0.5 + 0.5)
		var cc := col * shade
		cc.a = col.a
		cols[i] = cc
	for t in range(0, tris.size(), 3):
		var i0 := tris[t]
		var i1 := tris[t + 1]
		var i2 := tris[t + 2]
		_tri(st, pos[i0], nrm[i0], cols[i0], pos[i1], nrm[i1], cols[i1], pos[i2], nrm[i2], cols[i2])


## Leaf cards: small square quads scattered over a clump's surface, each
## showing a patch of leaves from a texture with see-through gaps.
## keep_every > 1 makes only every n-th card (a little larger), while the
## random numbers still run as for all of them.
static func _add_leaf_cards(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, count: int, rng: RandomNumberGenerator, keep_every := 1) -> void:
	var avg := (r.x + r.y + r.z) / 3.0
	var grow := 1.0 if keep_every <= 1 else 1.25
	for k in count:
		var d := Vector3(rng.randfn(), rng.randfn() * 0.8 + 0.25, rng.randfn()).normalized()
		var centre := c + Vector3(d.x * r.x, d.y * r.y, d.z * r.z) * rng.randf_range(0.82, 1.06)
		var s := clampf(avg * 0.5, 0.45, 1.7) * rng.randf_range(0.8, 1.2)
		var nc := (d + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.55).normalized()
		var ref := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
		if k % keep_every != 0:
			continue
		var u := nc.cross(ref).normalized() * s * 0.5 * grow
		var v := nc.cross(u).normalized() * s * 0.5 * grow
		var n := (d + Vector3(0, 0.25, 0)).normalized()
		var cc := col * lerpf(0.6, 1.12, d.y * 0.5 + 0.5)
		cc.a = 1.0
		var p00 := centre - u - v
		var p10 := centre + u - v
		var p11 := centre + u + v
		var p01 := centre - u + v
		_tri(st, p00, n, cc, p11, n, cc, p10, n, cc, Vector2(0, 0), Vector2(1, 1), Vector2(1, 0))
		_tri(st, p00, n, cc, p01, n, cc, p11, n, cc, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1))


## Unit icosphere: [vertices, triangle indices]. Cached per subdivision.
static func _icosphere(subdiv: int) -> Array:
	if _ico_cache.has(subdiv):
		return _ico_cache[subdiv]
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	]
	for i in v.size():
		v[i] = (v[i] as Vector3).normalized()
	var f: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	for s in subdiv:
		var mid := {}
		var nf: Array = []
		for tri in f:
			var m: Array = []
			for e in 3:
				var a: int = tri[e]
				var b: int = tri[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					v.append(((v[a] as Vector3) + (v[b] as Vector3)).normalized())
					mid[key] = v.size() - 1
				m.append(mid[key])
			nf.append([tri[0], m[0], m[2]])
			nf.append([tri[1], m[1], m[0]])
			nf.append([tri[2], m[2], m[1]])
			nf.append([m[0], m[1], m[2]])
		f = nf
	var pv := PackedVector3Array(v)
	var pi := PackedInt32Array()
	for tri in f:
		# Godot's front faces are clockwise; the list above is counter-clockwise.
		pi.append(tri[0])
		pi.append(tri[2])
		pi.append(tri[1])
	_ico_cache[subdiv] = [pv, pi]
	return _ico_cache[subdiv]
