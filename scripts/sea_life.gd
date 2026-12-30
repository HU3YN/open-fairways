class_name SeaLife
extends Node3D
## Life out on the sea for holes by the ocean: a few small boats offshore
## (sailboats heeling under white or tan sails, a little motorboat with a
## wake) that ride the swell and sail slow loops, and a handful of seabirds
## gliding low over the water (High and Ultra). Everything here is far
## away, so it is all simple vertex-coloured meshes.
## HoleWorld adds it with SeaLife.attach(world).

const OCEAN_WAVE_H := 0.35   # HoleWorld._water_material ocean wave_height
## A little larger than life: they are far off and should read as boats
## from the tee.
const BOAT_SCALE := 1.35

var world: HoleWorld
var layout: HoleLayout
var boats: Array = []    # {node, centre, radius, angle, speed, dir, phase, heel, wake}
var bird_mm: MultiMesh
var birds: Array = []
var t := 0.0


static func attach(w: HoleWorld) -> void:
	if not w.layout.has_sea:
		return
	var s := SeaLife.new()
	s.name = "SeaLife"
	w.add_child(s)
	s.setup(w)


func setup(w: HoleWorld) -> void:
	world = w
	layout = w.layout
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 4401
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.55
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Round 102: sailcloth lets the sun through. Seen from its shaded side a
	# sail glows a soft grey-white, never the dark slab a solid board would
	# be (from the tee they read as black huts on the horizon).
	var sail_mat := mat.duplicate() as StandardMaterial3D
	sail_mat.backlight_enabled = true
	sail_mat.backlight = Color(0.62, 0.62, 0.58)
	sail_mat.roughness = 0.8
	var kinds := ["sail", "sail", "motor", "sail", "sail", "sail"]
	var sail_cols := [Color(0.97, 0.96, 0.93), Color(0.80, 0.52, 0.34), Color(0.97, 0.97, 0.95), Color(0.95, 0.92, 0.84), Color(0.97, 0.96, 0.93)]
	var hull_cols := [Color(0.95, 0.95, 0.93), Color(0.12, 0.20, 0.33), Color(0.62, 0.15, 0.13), Color(0.93, 0.92, 0.88)]
	var centre := layout.bbox.get_center()
	# Candidate loops out at sea, nearest to the hole first, so the boats
	# are close enough to see from the course.
	var cands: Array = []
	for i in 260:
		var r := rng.randf_range(40.0, 110.0)
		var p := centre + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(100.0, 700.0)
		if _loop_at_sea(p, r):
			cands.append([p.distance_to(centre) + rng.randf_range(0.0, 120.0), p, r])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	for cand in cands:
		if boats.size() >= kinds.size():
			break
		var kind: String = kinds[boats.size()]
		var p: Vector2 = cand[1]
		var radius: float = cand[2] * (1.0 if kind == "sail" else 1.5)
		if kind == "motor" and not _loop_at_sea(p, radius):
			continue
		var too_close := false
		for b in boats:
			if (b["centre"] as Vector2).distance_to(p) < 150.0:
				too_close = true
		if too_close:
			continue
		var node := MeshInstance3D.new()
		var hc: Color = hull_cols[rng.randi() % hull_cols.size()]
		var mesh: ArrayMesh
		if kind == "sail":
			var sc: Color = sail_cols[rng.randi() % sail_cols.size()]
			mesh = _sailboat_mesh(rng.randf_range(9.0, 12.5), hc, sc)
		else:
			mesh = _motorboat_mesh(8.0, Color(0.96, 0.96, 0.95), Color(0.14, 0.32, 0.55))
		node.mesh = mesh
		node.material_override = null
		mesh.surface_set_material(0, mat)
		if mesh.get_surface_count() > 1:
			mesh.surface_set_material(1, sail_mat)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		var wake: MeshInstance3D = null
		if kind == "motor":
			wake = _make_wake()
			add_child(wake)
		boats.append({
			"node": node, "centre": p, "radius": radius, "angle": rng.randf() * TAU,
			# Metres per second along the loop.
			"speed": rng.randf_range(1.2, 2.2) if kind == "sail" else rng.randf_range(5.0, 6.5),
			"dir": 1.0 if rng.randf() < 0.5 else -1.0, "phase": rng.randf() * 10.0,
			"heel": rng.randf_range(0.10, 0.18) if kind == "sail" else 0.0,
			"wake": wake, "motor": kind == "motor",
		})
	if w.quality >= 1:
		_build_birds(rng)
	_update(0.0)


## The whole loop should be well out at sea, away from the cliffs.
func _loop_at_sea(c: Vector2, r: float) -> bool:
	for i in 10:
		var q := c + Vector2.from_angle(TAU * i / 10.0) * r
		if layout.sea_sdf(q) < 35.0:
			return false
		if world.terrain.height(q.x, q.y) > -1.0:
			return false
	return true


func _process(dt: float) -> void:
	_update(dt)


## Same swell as the water shader, so the boats ride the waves.
static func _waves(p: Vector2, tt: float) -> float:
	var h := 0.0
	h += sin(p.dot(Vector2(0.031, 0.022)) + tt * 0.9) * 0.55
	h += sin(p.dot(Vector2(-0.047, 0.036)) + tt * 1.3) * 0.3
	h += sin(p.dot(Vector2(0.081, -0.067)) + tt * 1.9) * 0.15
	return h * OCEAN_WAVE_H


func _update(dt: float) -> void:
	t += dt
	# The shader's TIME runs from start-up, like this clock.
	var tt := Time.get_ticks_msec() / 1000.0
	for b in boats:
		var r: float = b["radius"]
		b["angle"] = float(b["angle"]) + float(b["dir"]) * float(b["speed"]) / r * dt
		var a: float = b["angle"]
		var c: Vector2 = b["centre"]
		var p := c + Vector2(cos(a), sin(a)) * r
		var fwd := Vector2(-sin(a), cos(a)) * float(b["dir"])
		var y := _waves(p, tt)
		# Pitch and roll from the slope of the swell under the boat.
		var ahead := _waves(p + fwd * 3.0, tt) - _waves(p - fwd * 3.0, tt)
		var side := Vector2(-fwd.y, fwd.x)
		var across := _waves(p + side * 1.5, tt) - _waves(p - side * 1.5, tt)
		var ph: float = b["phase"]
		var pitch := atan2(ahead, 6.0) + sin(tt * 0.9 + ph) * 0.02
		var roll := atan2(across, 3.0) + sin(tt * 0.7 + ph * 1.3) * 0.035 + float(b["heel"]) * float(b["dir"])
		var basis := Basis.looking_at(Vector3(fwd.x, 0.0, fwd.y), Vector3.UP)
		basis = basis * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, roll)
		var node: MeshInstance3D = b["node"]
		var bob := sin(tt * 1.1 + ph) * 0.06
		node.transform = Transform3D(basis.scaled(Vector3.ONE * BOAT_SCALE), Vector3(p.x, y + bob - 0.15, p.y))
		var wake: MeshInstance3D = b["wake"]
		if wake:
			wake.transform = Transform3D(Basis.looking_at(Vector3(fwd.x, 0.0, fwd.y), Vector3.UP), Vector3(p.x, y + 0.22, p.y))
	if bird_mm:
		for i in birds.size():
			var bd: Dictionary = birds[i]
			var br: float = bd["radius"]
			bd["angle"] = float(bd["angle"]) + float(bd["dir"]) * float(bd["speed"]) / br * dt
			var a: float = bd["angle"]
			var c: Vector2 = bd["centre"]
			var p := c + Vector2(cos(a), sin(a)) * br * Vector2(1.0, 0.6)
			var y := float(bd["height"]) + sin(a * 1.7 + i) * 3.0
			var fwd := Vector3(-sin(a), 0.0, cos(a) * 0.6) * float(bd["dir"])
			var bb := Basis.looking_at(fwd.normalized(), Vector3.UP) * Basis(Vector3.FORWARD, -0.25 * float(bd["dir"]))
			bird_mm.set_instance_transform(i, Transform3D(bb, Vector3(p.x, y, p.y)))


# ---------------------------------------------------------------------------
# Meshes. Bow toward -Z, deck at about y = 0.6, waterline at 0.
# ---------------------------------------------------------------------------

## Hull stations from stern (u = 0) to bow (u = 1): deck edge, chine and
## keel. Returns rows of [deck_l, chine_l, keel, chine_r, deck_r].
static func _hull_rows(length: float, beam: float, sheer: float, n: int) -> Array:
	var rows: Array = []
	for i in n + 1:
		var u := float(i) / n
		var z := length * (0.5 - u)
		var half := beam * 0.5 * pow(maxf(sin(PI * (0.25 + 0.75 * u)), 0.0), 0.75)
		var yd := 0.55 + sheer * u * u
		var yk := -0.35 - 0.25 * sin(PI * clampf(u * 1.1, 0.0, 1.0))
		var chine_y := lerpf(yd, yk, 0.55)
		rows.append([Vector3(-half, yd, z), Vector3(-half * 0.8, chine_y, z), Vector3(0, yk, z), Vector3(half * 0.8, chine_y, z), Vector3(half, yd, z)])
	return rows


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	for v in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)


static func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	var h := s * 0.5
	var p := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z),
		c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	for f in [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]:
		_quad(st, p[f[0]], p[f[1]], p[f[2]], p[f[3]], col)


static func _hull(st: SurfaceTool, rows: Array, hull: Color, bottom: Color, deck: Color) -> void:
	for i in rows.size() - 1:
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		for k in 4:
			var col := hull if (k == 0 or k == 3) else bottom
			_quad(st, a[k], b[k], b[k + 1], a[k + 1], col)
		_quad(st, a[4], b[4], b[0], a[0], deck)
	# Transom (the flat stern).
	var s: Array = rows[0]
	_quad(st, s[0], s[1], s[3], s[4], hull.darkened(0.1))
	_tri(st, s[1], s[2], s[3], bottom)


static func _sailboat_mesh(length: float, hull: Color, sail: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var beam := length * 0.32
	var rows := _hull_rows(length, beam, 0.3, 8)
	_hull(st, rows, hull, Color(0.25, 0.12, 0.10), Color(0.78, 0.70, 0.58))
	# Coachroof.
	_box(st, Vector3(0, 0.82, length * 0.02), Vector3(beam * 0.55, 0.38, length * 0.32), Color(0.94, 0.94, 0.92))
	# Mast and boom.
	var mast_z := -length * 0.12
	var mh := length * 1.25
	_box(st, Vector3(0, 0.6 + mh * 0.5, mast_z), Vector3(0.1, mh, 0.1), Color(0.75, 0.76, 0.78))
	var boom_len := length * 0.42
	_box(st, Vector3(0, 1.45, mast_z + boom_len * 0.5), Vector3(0.08, 0.08, boom_len), Color(0.72, 0.73, 0.75))
	var hull_mesh := st.commit()
	# Sails go in a second surface, drawn with the sailcloth material.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Mainsail with a little belly (offset sideways at the middle).
	var tack := Vector3(0, 1.5, mast_z + 0.1)
	var head := Vector3(0, 0.6 + mh * 0.96, mast_z + 0.1)
	var clew := Vector3(0, 1.5, mast_z + boom_len)
	var belly := (tack + head + clew) / 3.0 + Vector3(0.35, 0, 0)
	_tri(st, tack, head, belly, sail)
	_tri(st, head, clew, belly, sail)
	_tri(st, clew, tack, belly, sail.darkened(0.06))
	# Jib from the masthead area to the bow.
	var bow := Vector3(0, 0.6 + 0.3, -length * 0.48)
	var jhead := Vector3(0, 0.6 + mh * 0.82, mast_z - 0.05)
	var jclew := Vector3(0.4, 1.1, mast_z + length * 0.08)
	var jb := (bow + jhead + jclew) / 3.0 + Vector3(0.3, 0, 0)
	_tri(st, bow, jhead, jb, sail)
	_tri(st, jhead, jclew, jb, sail.darkened(0.04))
	_tri(st, jclew, bow, jb, sail.darkened(0.08))
	return st.commit(hull_mesh)


static func _motorboat_mesh(length: float, hull: Color, stripe: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var beam := length * 0.36
	var rows := _hull_rows(length, beam, 0.45, 8)
	_hull(st, rows, hull, stripe, Color(0.86, 0.84, 0.80))
	# Cabin with a dark windscreen, and a little mast light.
	_box(st, Vector3(0, 0.95, -length * 0.05), Vector3(beam * 0.7, 0.75, length * 0.32), Color(0.95, 0.95, 0.94))
	_box(st, Vector3(0, 1.18, -length * 0.215), Vector3(beam * 0.66, 0.32, 0.06), Color(0.10, 0.13, 0.16))
	_box(st, Vector3(0, 1.75, length * 0.02), Vector3(0.06, 0.9, 0.06), Color(0.8, 0.8, 0.8))
	return st.commit()


## A V of white water fanning out behind the motorboat, fading with
## distance from the stern.
func _make_wake() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 6
	var length := 40.0
	for i in segs:
		var u0 := float(i) / segs
		var u1 := float(i + 1) / segs
		for sgn in [-1.0, 1.0]:
			var w0 := 0.6 + u0 * 9.0
			var w1 := 0.6 + u1 * 9.0
			var a0 := 1.0 - u0
			var a1 := 1.0 - u1
			var z0 := 3.0 + u0 * length
			var z1 := 3.0 + u1 * length
			# Each arm is a band from the wake's centre line outward.
			var pts := [Vector3(sgn * w0 * 0.55, 0, z0), Vector3(sgn * w0, 0, z0), Vector3(sgn * w1, 0, z1), Vector3(sgn * w1 * 0.55, 0, z1)]
			var al := [a0 * 0.35, a0 * 0.85, a1 * 0.85, a1 * 0.35]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(Color(1, 1, 1, al[k] * 0.75))
				st.set_normal(Vector3.UP)
				st.add_vertex(pts[k])
		# Churned water straight behind the stern.
		if i < 2:
			var c0 := 0.9 + u0 * 2.0
			var c1 := 0.9 + u1 * 2.0
			var pts2 := [Vector3(-c0, 0, 3.0 + u0 * 12.0), Vector3(c0, 0, 3.0 + u0 * 12.0), Vector3(c1, 0, 3.0 + u1 * 12.0), Vector3(-c1, 0, 3.0 + u1 * 12.0)]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(Color(1, 1, 1, (1.0 - (u0 if k < 2 else u1) * 2.0) * 0.6))
				st.set_normal(Vector3.UP)
				st.add_vertex(pts2[k])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.95, 0.97, 0.97)
	m.roughness = 0.7
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ---------------------------------------------------------------------------
# Seabirds
# ---------------------------------------------------------------------------

func _build_birds(rng: RandomNumberGenerator) -> void:
	if boats.is_empty():
		return
	var count := 6
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/bird.gdshader")
	mat.set_shader_parameter("body_col", Color(0.94, 0.94, 0.93))
	mat.set_shader_parameter("flap_rate", 4.5)
	bird_mm = MultiMesh.new()
	bird_mm.transform_format = MultiMesh.TRANSFORM_3D
	bird_mm.mesh = _bird_mesh(1.1)
	bird_mm.instance_count = count
	var lo := Vector2(INF, INF)
	var hi := -lo
	for i in count:
		# Gulls hang around the boats.
		var b: Dictionary = boats[i % boats.size()]
		var c: Vector2 = b["centre"] + Vector2(rng.randf_range(-60, 60), rng.randf_range(-60, 60))
		lo = Vector2(minf(lo.x, c.x), minf(lo.y, c.y))
		hi = Vector2(maxf(hi.x, c.x), maxf(hi.y, c.y))
		birds.append({
			"centre": c, "radius": rng.randf_range(25.0, 70.0), "height": rng.randf_range(6.0, 18.0),
			"speed": rng.randf_range(6.0, 9.0), "angle": rng.randf() * TAU,
			"dir": 1.0 if rng.randf() < 0.5 else -1.0,
		})
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = bird_mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(lo.x - 100, -10, lo.y - 100), Vector3(hi.x - lo.x + 200, 60, hi.y - lo.y + 200))
	add_child(mmi)


static func _bird_mesh(span: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := span * 0.5
	for v in [Vector3(0, 0, -0.22 * span), Vector3(0.04 * span, 0, 0.14 * span), Vector3(-0.04 * span, 0, 0.14 * span)]:
		st.set_normal(Vector3.UP)
		st.add_vertex(v)
	for sgn in [-1.0, 1.0]:
		# Long, slightly bent wings, like a gull's.
		var root_f := Vector3(0, 0, -0.07 * span)
		var root_b := Vector3(0, 0, 0.07 * span)
		var elbow := Vector3(sgn * h * 0.45, 0.04 * span, -0.06 * span)
		var tip := Vector3(sgn * h, -0.02 * span, 0.08 * span)
		for v in [root_f, elbow, root_b, elbow, tip, root_b]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()
