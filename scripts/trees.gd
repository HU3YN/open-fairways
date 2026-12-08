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


## One mesh per variant. `hi` controls how round the leaf clumps are.
static func build_mesh(type: String, variant: int, leaf: Color, bark: Color, hi: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(type) + variant * 977
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts: Array = TEMPLATES[type]
	var cactus := type == "cactus"
	var jitter := 0.0 if variant == 0 else 0.18
	for part in parts:
		if part[0] == "trunk":
			var a: Vector3 = part[1]
			var b: Vector3 = part[2]
			if a.y >= 0.0:
				b += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * jitter * b.distance_to(a) * 0.5
			var col := bark
			if cactus:
				col = leaf
			_add_trunk(st, a, b, part[3], part[4], 16 if hi else 8, Color(col.r, col.g, col.b, 0.0), cactus)
		else:
			var c: Vector3 = part[1]
			var r: Vector3 = part[2]
			c += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * jitter * r.x
			r *= 1.0 + rng.randf_range(-1, 1) * jitter
			var tone := leaf * rng.randf_range(0.9, 1.1)
			if cactus:
				_add_blob(st, c, r, Color(tone.r, tone.g, tone.b, 0.0), 2 if hi else 1, rng, 0.02)
			else:
				# A darker solid core so you can't see through the crown, then
				# many small leaf cards around it for a leafy outline.
				var core := tone * 0.78
				_add_blob(st, c, r * 0.84, Color(core.r, core.g, core.b, 1.0), 2 if hi else 1, rng, 0.2)
				_add_leaf_cards(st, c, r, Color(tone.r, tone.g, tone.b, 1.0), 70 if hi else 26, rng)
	return st.commit()


static func _add_trunk(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, sides: int, col: Color, ribs: bool) -> void:
	var axis := (b - a).normalized()
	var ref := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	var rings := 4
	for k in rings:
		var t0 := float(k) / rings
		var t1 := float(k + 1) / rings
		var p0 := a.lerp(b, t0)
		var p1 := a.lerp(b, t1)
		var ra := lerpf(r0, r1, t0)
		var rb := lerpf(r0, r1, t1)
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var n0 := (u * cos(a0) + v * sin(a0))
			var n1 := (u * cos(a1) + v * sin(a1))
			var rib0 := 1.0
			var rib1 := 1.0
			if ribs:
				rib0 = 1.0 + 0.08 * cos(a0 * 6.0)
				rib1 = 1.0 + 0.08 * cos(a1 * 6.0)
			# Darker toward the ground (fake ambient occlusion).
			var c0 := col * lerpf(0.65, 1.0, clampf(p0.y / 3.0, 0.0, 1.0))
			var c1 := col * lerpf(0.65, 1.0, clampf(p1.y / 3.0, 0.0, 1.0))
			c0.a = col.a
			c1.a = col.a
			var q00 := p0 + n0 * ra * rib0
			var q01 := p0 + n1 * ra * rib1
			var q10 := p1 + n0 * rb * rib0
			var q11 := p1 + n1 * rb * rib1
			_tri(st, q00, n0, c0, q10, n0, c1, q01, n1, c0)
			_tri(st, q01, n1, c0, q10, n0, c1, q11, n1, c1)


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
static func _add_leaf_cards(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, count: int, rng: RandomNumberGenerator) -> void:
	var avg := (r.x + r.y + r.z) / 3.0
	for k in count:
		var d := Vector3(rng.randfn(), rng.randfn() * 0.8 + 0.25, rng.randfn()).normalized()
		var centre := c + Vector3(d.x * r.x, d.y * r.y, d.z * r.z) * rng.randf_range(0.82, 1.06)
		var s := clampf(avg * 0.5, 0.45, 1.7) * rng.randf_range(0.8, 1.2)
		var nc := (d + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.55).normalized()
		var ref := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
		var u := nc.cross(ref).normalized() * s * 0.5
		var v := nc.cross(u).normalized() * s * 0.5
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
