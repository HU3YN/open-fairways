class_name HoleWorld
extends Node3D
## Everything you can see on one hole: ground, water, trees, grass, flag,
## tee markers and far-away scenery. Built from a HoleLayout.
## Also answers "did the ball hit a tree?" for the ball physics.

var layout: HoleLayout
var terrain: Terrain
var theme: Dictionary

var terrain_mat: ShaderMaterial
var foliage_mat: ShaderMaterial
var grass_mat: ShaderMaterial
var flag_mat: ShaderMaterial
var water_mats: Array[ShaderMaterial] = []
var flag_root: Node3D
var landscape: Landscape

# Tree collision data in world space.
var trunks: Array[Vector4] = []      # x, base y, z, radius
var trunk_tops := PackedFloat32Array()
var crowns: Array[Vector4] = []      # x, y, z, radius
var solid_crown := PackedByteArray() # 1 = solid (cactus) instead of leaves
var hash_cells := {}                 # Vector2i -> Array[int] (crowns), negative = trunk index-1
const HASH := 12.0

var quality := 1  # 0 = balanced, 1 = high, 2 = ultra


static func create(p_layout: HoleLayout, p_quality: int) -> HoleWorld:
	var w := HoleWorld.new()
	w.name = "HoleWorld"
	w.quality = p_quality
	w._build(p_layout)
	return w


## Terrain and tree collisions only, no meshes (for the automatic test).
static func create_physics_only(p_layout: HoleLayout) -> HoleWorld:
	var w := HoleWorld.new()
	w.layout = p_layout
	w.theme = p_layout.theme
	w.terrain = Terrain.new()
	w.terrain.build(p_layout)
	for t in p_layout.trees:
		var p: Vector2 = t["pos"]
		w._register_tree_collision(t["type"], Vector3(p.x, w.terrain.height(p.x, p.y), p.y), t["scale"], t["rot"])
	return w


func _build(p_layout: HoleLayout) -> void:
	Textures.ensure()
	layout = p_layout
	theme = layout.theme
	terrain = Terrain.new()
	terrain.build(layout)
	terrain.build_surface_grid()
	_build_ground()
	_build_water()
	_build_trees()
	if float(theme["grass"]) > 0.0:
		_build_grass()
	_build_flag()
	_build_tee_markers()
	_build_scenery()
	# Fescue, wildflowers, rocks, distant hills and birds.
	landscape = Landscape.new()
	add_child(landscape)
	landscape.setup(self)


# ---------------------------------------------------------------------------
# Ground
# ---------------------------------------------------------------------------

func _build_ground() -> void:
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = load("res://shaders/terrain.gdshader")
	var fair_arr: Array[Vector4] = []
	for f in layout.fair:
		fair_arr.append(Vector4(f.x, f.y, f.z, 0.0))
	terrain_mat.set_shader_parameter("fair", fair_arr)
	terrain_mat.set_shader_parameter("fair_n", fair_arr.size())
	terrain_mat.set_shader_parameter("green_e", layout.green_e)
	terrain_mat.set_shader_parameter("green_a", layout.green_a)
	terrain_mat.set_shader_parameter("bunker_e", layout.bunker_e)
	terrain_mat.set_shader_parameter("bunker_a", layout.bunker_a)
	terrain_mat.set_shader_parameter("bunker_n", mini(layout.bunker_e.size(), 24))
	terrain_mat.set_shader_parameter("pond_e", layout.pond_e)
	terrain_mat.set_shader_parameter("pond_a", layout.pond_a)
	terrain_mat.set_shader_parameter("pond_n", mini(layout.pond_e.size(), 6))
	terrain_mat.set_shader_parameter("tee_box", layout.tee_box)
	terrain_mat.set_shader_parameter("tee_angle", layout.tee_angle)
	terrain_mat.set_shader_parameter("pin", layout.pin)
	terrain_mat.set_shader_parameter("hole_dir", layout.green_c.normalized())
	terrain_mat.set_shader_parameter("waste_on", layout.waste)
	terrain_mat.set_shader_parameter("fringe_w", HoleLayout.FRINGE_W)
	for key in ["rough", "rough2", "fairway", "green", "sand", "rock"]:
		var c: Color = theme[key]
		terrain_mat.set_shader_parameter(key + "_col", c)
	var wc: Color = theme["waste_col"]
	terrain_mat.set_shader_parameter("waste_col", wc)
	terrain_mat.set_shader_parameter("noise_tex", Textures.noise_tex)
	terrain_mat.set_shader_parameter("detail_nm", Textures.detail_nm)
	_cloud_params(terrain_mat)

	for mesh in terrain.build_chunks():
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = terrain_mat
		add_child(mi)
	var outer := MeshInstance3D.new()
	outer.mesh = terrain.build_outer_mesh()
	outer.material_override = terrain_mat
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outer)


func set_grid(on: bool, center: Vector2, radius: float = 18.0) -> void:
	terrain_mat.set_shader_parameter("grid_on", on)
	terrain_mat.set_shader_parameter("grid_center", center)
	terrain_mat.set_shader_parameter("grid_radius", radius)


# ---------------------------------------------------------------------------
# Water
# ---------------------------------------------------------------------------

func _water_material(ocean: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/water.gdshader")
	m.set_shader_parameter("ripple_nm", Textures.ripple_nm)
	m.set_shader_parameter("noise_tex", Textures.noise_tex)
	if ocean:
		m.set_shader_parameter("deep_col", Color(0.02, 0.10, 0.17))
		m.set_shader_parameter("shallow_col", Color(0.10, 0.36, 0.40))
		m.set_shader_parameter("wave_height", 0.35)
		m.set_shader_parameter("ripple_scale", 0.05)
		m.set_shader_parameter("clarity", 0.35)
		m.set_shader_parameter("foam_amount", 1.0)
	else:
		var d: Color = theme["pond_deep"]
		var s: Color = theme["pond_shallow"]
		m.set_shader_parameter("deep_col", d)
		m.set_shader_parameter("shallow_col", s)
		m.set_shader_parameter("wave_height", 0.02)
		m.set_shader_parameter("wave_speed", 0.6)
		m.set_shader_parameter("ripple_scale", 0.12)
		m.set_shader_parameter("clarity", 0.9)
		m.set_shader_parameter("foam_amount", 0.0)
	water_mats.append(m)
	return m


func _build_water() -> void:
	if layout.has_sea:
		var sea := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(9000, 9000)
		pm.subdivide_width = 220
		pm.subdivide_depth = 220
		sea.mesh = pm
		sea.position = Vector3(layout.bbox.get_center().x, 0.0, layout.bbox.get_center().y)
		sea.material_override = _water_material(true)
		sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sea)
	for k in layout.pond_count:
		var r := Rect2()
		var first := true
		for i in layout.pond_e.size():
			if layout.pond_id[i] != k:
				continue
			var e: Vector4 = layout.pond_e[i]
			var big := maxf(e.z, e.w) + 8.0
			var rr := Rect2(e.x - big, e.y - big, big * 2.0, big * 2.0)
			r = rr if first else r.merge(rr)
			first = false
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = r.size
		pm.subdivide_width = int(r.size.x / 4.0)
		pm.subdivide_depth = int(r.size.y / 4.0)
		mi.mesh = pm
		mi.position = Vector3(r.get_center().x, layout.pond_level[k], r.get_center().y)
		mi.material_override = _water_material(false)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


# ---------------------------------------------------------------------------
# Trees
# ---------------------------------------------------------------------------

func _build_trees() -> void:
	foliage_mat = ShaderMaterial.new()
	foliage_mat.shader = load("res://shaders/foliage.gdshader")
	Textures.ensure()
	foliage_mat.set_shader_parameter("leaf_tex", Textures.leaf_tex)
	_cloud_params(foliage_mat)
	var leaf: Color = theme["leaf"]
	var bark: Color = theme["bark"]
	# Group placements by (type, variant) so each group is one MultiMesh.
	var groups := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 5
	for t in layout.trees:
		var p: Vector2 = t["pos"]
		var y := terrain.height(p.x, p.y)
		var key := "%s|%d|hi" % [t["type"], rng.randi() % TreeFactory.VARIANTS]
		if not groups.has(key):
			groups[key] = []
		groups[key].append([Vector3(p.x, y - 0.05, p.y), t["scale"], t["rot"], t["tint"]])
		_register_tree_collision(t["type"], Vector3(p.x, y, p.y), t["scale"], t["rot"])
	# Far-away trees (scenery only).
	var outer_dens: float = theme["outer_trees"]
	if outer_dens > 0.0:
		var types: Array = theme["tree_types"]
		var b := layout.bbox.grow(260.0)
		var step: float = [14.0, 10.0, 8.0][clampi(quality, 0, 2)]
		var x := b.position.x
		while x < b.end.x:
			var z := b.position.y
			while z < b.end.y:
				var p := Vector2(x + rng.randf_range(0, step), z + rng.randf_range(0, step))
				z += step
				var rp := layout.route_project(p)
				if rp.y < layout.oob + 22.0 or rp.y > layout.oob + 260.0:
					continue
				var f := layout.noise.get_noise_2d(p.x * 1.7, p.y * 1.7 + 50.0) * 0.5 + 0.5
				if rng.randf() > outer_dens * smoothstep(0.3, 0.7, f):
					continue
				var y := terrain.height(p.x, p.y)
				if y < 2.0:
					continue
				var n := terrain.normal(p.x, p.y)
				if n.y < 0.8:
					continue
				var type: String = types[rng.randi() % types.size()]
				var key := "%s|%d|lo" % [type, rng.randi() % TreeFactory.VARIANTS]
				if not groups.has(key):
					groups[key] = []
				groups[key].append([Vector3(p.x, y - 0.05, p.y), rng.randf_range(0.85, 1.3), rng.randf() * TAU, rng.randf_range(0.85, 1.1)])
			x += step
	for key in groups:
		var parts: PackedStringArray = key.split("|")
		var mesh := TreeFactory.build_mesh(parts[0], int(parts[1]), leaf, bark, parts[2] == "hi")
		var list: Array = groups[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			var it: Array = list[i]
			var basis := Basis(Vector3.UP, it[2]).scaled(Vector3.ONE * float(it[1]))
			mm.set_instance_transform(i, Transform3D(basis, it[0]))
			var tint: float = it[3]
			mm.set_instance_color(i, Color(tint, tint * randf_range(0.97, 1.03), tint, 1.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = foliage_mat
		if parts[2] == "lo":
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _register_tree_collision(type: String, base: Vector3, s: float, rot: float) -> void:
	var col := TreeFactory.collision(type)
	var basis := Basis(Vector3.UP, rot)
	if float(col["trunk_r"]) > 0.0:
		trunks.append(Vector4(base.x, base.y, base.z, float(col["trunk_r"]) * s))
		trunk_tops.append(base.y + float(col["trunk_h"]) * s)
		_hash_add(Vector2(base.x, base.z), 1.0, -trunks.size())
	for sp in col["spheres"]:
		var c: Vector3 = base + basis * (Vector3(sp.x, sp.y, sp.z) * s)
		crowns.append(Vector4(c.x, c.y, c.z, sp.w * s))
		solid_crown.append(1 if col["solid"] else 0)
		_hash_add(Vector2(c.x, c.z), sp.w * s, crowns.size() - 1)


func _hash_add(p: Vector2, r: float, id: int) -> void:
	var i0 := int(floor((p.x - r) / HASH))
	var i1 := int(floor((p.x + r) / HASH))
	var j0 := int(floor((p.y - r) / HASH))
	var j1 := int(floor((p.y + r) / HASH))
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var k := Vector2i(i, j)
			if not hash_cells.has(k):
				hash_cells[k] = []
			hash_cells[k].append(id)


## Returns {} if nothing is hit, otherwise {"kind": "leaves"|"wood", "normal": Vector3}.
func tree_hit(p: Vector3) -> Dictionary:
	var k := Vector2i(int(floor(p.x / HASH)), int(floor(p.z / HASH)))
	if not hash_cells.has(k):
		return {}
	for id in hash_cells[k]:
		if id < 0:
			var t := trunks[-id - 1]
			if p.y < trunk_tops[-id - 1] and p.y > t.y - 0.5:
				var d := Vector2(p.x - t.x, p.z - t.z)
				if d.length() < t.w + 0.02:
					var n := Vector3(d.x, 0.0, d.y).normalized()
					return {"kind": "wood", "normal": n}
		else:
			var c := crowns[id]
			var d := Vector3(p.x - c.x, p.y - c.y, p.z - c.z)
			if d.length_squared() < c.w * c.w:
				return {"kind": "wood" if solid_crown[id] == 1 else "leaves", "normal": d.normalized()}
	return {}


# ---------------------------------------------------------------------------
# Grass blades in the rough
# ---------------------------------------------------------------------------

func _grass_clump() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for b in (9 if quality == 0 else 12):
		var ang := rng.randf() * TAU
		var off := Vector3(rng.randf_range(-0.35, 0.35), 0.0, rng.randf_range(-0.35, 0.35))
		var h := rng.randf_range(0.18, 0.38)
		var w := rng.randf_range(0.022, 0.035)
		var side := Vector3(cos(ang), 0.0, sin(ang)) * w
		var lean := Vector3(-sin(ang), 0.0, cos(ang)) * rng.randf_range(-0.12, 0.12) + Vector3(rng.randf_range(-0.05, 0.05), 0, 0)
		var n := Vector3(-sin(ang), 0.35, cos(ang)).normalized()
		var tint := rng.randf_range(0.85, 1.1)
		var col := Color(tint, tint, tint)
		var p0 := off - side
		var p1 := off + side
		var p2 := off + side * 0.25 + Vector3(0, h, 0) + lean
		var p3 := off - side * 0.25 + Vector3(0, h, 0) + lean
		var tip := off + Vector3(0, h * 1.18, 0) + lean * 1.3
		for tri in [[p0, 0.0, p1, 0.0, p2, 0.85], [p0, 0.0, p2, 0.85, p3, 0.85], [p3, 0.85, p2, 0.85, tip, 1.0]]:
			for k in 3:
				st.set_color(col)
				st.set_normal(n)
				st.set_uv(Vector2(0.5, tri[k * 2 + 1]))
				st.add_vertex(tri[k * 2])
	return st.commit()


func _build_grass() -> void:
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = load("res://shaders/grass.gdshader")
	var gb: Color = theme["grass_base"]
	var gt: Color = theme["grass_tip"]
	grass_mat.set_shader_parameter("base_col", gb)
	grass_mat.set_shader_parameter("tip_col", gt)
	_cloud_params(grass_mat)
	# Blades shrink away between these distances (further on better settings).
	grass_mat.set_shader_parameter("fade_start", [45.0, 70.0, 110.0][clampi(quality, 0, 2)])
	grass_mat.set_shader_parameter("fade_end", [85.0, 130.0, 190.0][clampi(quality, 0, 2)])
	var density: float = theme["grass"]
	var q := clampi(quality, 0, 2)
	var spacing: float = [1.6, 1.05, 0.8][q]
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 77
	# Grass is split into square chunks so the GPU only draws the chunks in
	# view, and far chunks fade out. That is what lets High and Ultra afford
	# far more blades than one big batch would.
	const CHUNK := 40.0
	var chunks := {}
	var count := 0
	var b := layout.bbox
	var max_count: int = [50000, 140000, 220000][q]
	var z := b.position.y
	while z < b.end.y and count < max_count:
		var x := b.position.x
		while x < b.end.x:
			var px := x + rng.randf_range(0.0, spacing)
			var pz := z + rng.randf_range(0.0, spacing)
			x += spacing
			var s := terrain.surface_cell(px, pz)
			if s != HoleLayout.Surf.ROUGH:
				continue
			# Stay out of the narrow edges around prepared surfaces.
			if terrain.surface_cell(px + 2.0, pz) != s or terrain.surface_cell(px - 2.0, pz) != s or terrain.surface_cell(px, pz + 2.0) != s or terrain.surface_cell(px, pz - 2.0) != s:
				continue
			var f := layout.noise2.get_noise_2d(px * 2.0, pz * 2.0) * 0.5 + 0.5
			if rng.randf() > density * (0.55 + f * 0.6):
				continue
			var y := terrain.height(px, pz)
			var n := terrain.normal(px, pz)
			if n.y < 0.75:
				continue
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, rng.randf_range(0.75, 1.35), 1.0) * rng.randf_range(0.8, 1.2))
			var key := Vector2i(floori(px / CHUNK), floori(pz / CHUNK))
			if not chunks.has(key):
				chunks[key] = [[], PackedFloat32Array()]
			chunks[key][0].append(Transform3D(basis, Vector3(px, y - 0.02, pz)))
			# Tint follows the same patch noise, so colour comes in clumps
			# rather than as random speckle.
			chunks[key][1].append(lerpf(0.84, 1.1, f) * rng.randf_range(0.94, 1.06))
			count += 1
		z += spacing
	if chunks.is_empty():
		return
	var clump := _grass_clump()
	var view_end: float = [90.0, 150.0, 210.0][q]
	for key in chunks:
		var xforms: Array = chunks[key][0]
		var tints: PackedFloat32Array = chunks[key][1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = clump
		mm.instance_count = xforms.size()
		for i in xforms.size():
			mm.set_instance_transform(i, xforms[i])
			var t := tints[i]
			mm.set_instance_color(i, Color(t, t, t * 0.95))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = grass_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = view_end
		mmi.visibility_range_end_margin = 25.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


# ---------------------------------------------------------------------------
# Flag, tee markers, scenery
# ---------------------------------------------------------------------------

func _build_flag() -> void:
	flag_root = Node3D.new()
	var py := terrain.height(layout.pin.x, layout.pin.y)
	flag_root.position = Vector3(layout.pin.x, py, layout.pin.y)
	add_child(flag_root)
	# Modelled flagstick (stays visible from the tee) with the cloth hung
	# between its two clips.
	flag_root.add_child(Props.flagstick())
	var cloth := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	var ch := Props.FLAG_TOP - Props.FLAG_BOTTOM
	plane.size = Vector2(ch * 1.45, ch)
	plane.subdivide_width = 14
	plane.subdivide_depth = 4
	plane.orientation = PlaneMesh.FACE_Z
	cloth.mesh = plane
	cloth.position = Vector3(ch * 1.45 * 0.5 + 0.012, (Props.FLAG_TOP + Props.FLAG_BOTTOM) * 0.5, 0.0)
	flag_mat = ShaderMaterial.new()
	flag_mat.shader = load("res://shaders/flag.gdshader")
	var fc: Color = theme["flag"]
	flag_mat.set_shader_parameter("flag_col", fc)
	cloth.material_override = flag_mat
	flag_root.add_child(cloth)
	# The cup: a modelled hole that sits flush on the green, tilted to the
	# slope. It replaces the painted circle in the ground shader.
	var cup := Props.cup(theme["green"])
	var n := terrain.normal(layout.pin.x, layout.pin.y)
	var up := n.normalized()
	var side := up.cross(Vector3.FORWARD).normalized()
	cup.transform = Transform3D(Basis(side, up, side.cross(up)), Vector3(layout.pin.x, py + 0.001, layout.pin.y))
	add_child(cup)
	terrain_mat.set_shader_parameter("draw_cup", false)


func _build_tee_markers() -> void:
	var d := layout.route_dir(0.0)
	var r := HoleLayout.right_of(d)
	var front := layout.tee_pos + d * 1.5
	var fc: Color = theme["flag"]
	for sd in [-1.0, 1.0]:
		var p: Vector2 = front + r * sd * 3.6
		var m := Props.tee_marker(fc)
		m.position = Vector3(p.x, terrain.height(p.x, p.y), p.y)
		add_child(m)
	_build_course_furniture(d, r)


## Yardage posts along the fairway edge (distance to the middle of the
## green), plus a bench and ball washer beside the tee.
func _build_course_furniture(d: Vector2, r: Vector2) -> void:
	var total := layout.route_cum[layout.route_cum.size() - 1]
	for yd in [100, 150, 200]:
		var want: float = yd * 0.9144
		# Walk back from the green until the route is that far from it.
		var s := total
		while s > 0.0 and layout.route_point(s).distance_to(layout.green_c) < want:
			s -= 1.0
		if s < 60.0:
			continue
		var c := layout.route_point(s)
		var rd := HoleLayout.right_of(layout.route_dir(s))
		# Step out to just past the fairway edge on the right side.
		var p := c
		var off := 0.0
		while off < 40.0 and layout.fairway_sdf(c + rd * off) < 1.2:
			off += 0.5
		p = c + rd * off
		if off >= 40.0 or terrain.surface_cell(p.x, p.y) != HoleLayout.Surf.ROUGH or _near_tree(p, 2.5):
			continue
		var post := Props.yardage_marker(yd)
		var y := terrain.height(p.x, p.y)
		# Number faces back toward the tee.
		var back := -layout.route_dir(s)
		post.transform = Transform3D(Basis.looking_at(-Vector3(back.x, 0.0, back.y)), Vector3(p.x, y, p.y))
		add_child(post)

	# Bench and ball washer on the left of the tee, facing it.
	var tc := Vector2(layout.tee_box.x, layout.tee_box.y)
	var spot := tc - r * (layout.tee_box.z + 4.5) - d * 2.0
	if terrain.surface_cell(spot.x, spot.y) == HoleLayout.Surf.ROUGH and terrain.normal(spot.x, spot.y).y > 0.93 and not _near_tree(spot, 2.5):
		var to_tee := (tc - spot).normalized()
		var bench := Props.bench()
		bench.transform = Transform3D(Basis.looking_at(-Vector3(to_tee.x, 0.0, to_tee.y)), Vector3(spot.x, terrain.height(spot.x, spot.y), spot.y))
		add_child(bench)
		var wp := spot + d * 2.4
		var washer := Props.ball_washer()
		washer.transform = Transform3D(Basis.looking_at(-Vector3(to_tee.x, 0.0, to_tee.y)), Vector3(wp.x, terrain.height(wp.x, wp.y), wp.y))
		add_child(washer)


func _near_tree(p: Vector2, r: float) -> bool:
	for t in layout.trees:
		var tp: Vector2 = t["pos"]
		if tp.distance_to(p) < r + 1.5 * float(t.get("scale", 1.0)):
			return true
	return false


func _build_scenery() -> void:
	var kind: String = theme["kind"]
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 313
	var center := layout.bbox.get_center()
	if kind == "desert":
		var rock: Color = theme["rock"]
		for i in 12:
			var ang := rng.randf() * TAU
			var dist := rng.randf_range(650.0, 1700.0)
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if layout.route_project(p).y < layout.oob + 300.0:
				continue
			var mesa := _mesa_mesh(rng, rng.randf_range(70.0, 220.0), rng.randf_range(35.0, 110.0), rock)
			var mi := MeshInstance3D.new()
			mi.mesh = mesa
			mi.position = Vector3(p.x, layout.outer_height(p) - 6.0, p.y)
			mi.rotation.y = rng.randf() * TAU
			mi.material_override = _vertex_color_mat()
			add_child(mi)
	elif kind == "coastal" and layout.has_sea:
		var rock: Color = theme["rock"]
		var placed := 0
		for i in 60:
			if placed >= 6:
				break
			var p := center + Vector2(rng.randf_range(-700, 700), rng.randf_range(-700, 700))
			var sd := layout.sea_sdf(p)
			if sd < 25.0 or sd > 200.0:
				continue
			var mi := MeshInstance3D.new()
			mi.mesh = _mesa_mesh(rng, rng.randf_range(6.0, 16.0), rng.randf_range(8.0, 24.0), rock)
			mi.position = Vector3(p.x, -3.0, p.y)
			mi.material_override = _vertex_color_mat()
			add_child(mi)
			placed += 1


func _vertex_color_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	return m


## A flat-topped rock formation with banded colours.
func _mesa_mesh(rng: RandomNumberGenerator, radius: float, height: float, col: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 28
	var rings := 6
	var radii := PackedFloat32Array()
	var ph := rng.randf() * 10.0
	for i in sides:
		var a := TAU * i / sides
		radii.append(radius * (0.75 + 0.25 * sin(a * 3.0 + ph) * cos(a * 2.0 + ph * 0.5) + rng.randf_range(-0.06, 0.06)))
	var pts: Array = []
	for k in rings + 1:
		var t := float(k) / rings
		var y := height * t
		var shrink := 1.0 - 0.18 * t - 0.25 * pow(t, 6.0)
		var ring: Array = []
		for i in sides:
			var a := TAU * i / sides
			var r := radii[i] * shrink * (1.0 + 0.05 * sin(y * 0.4 + i))
			ring.append(Vector3(cos(a) * r, y, sin(a) * r))
		pts.append(ring)
	for k in rings:
		var band := 0.85 + 0.2 * sin(k * 1.9 + ph)
		var c := Color(col.r * band, col.g * band, col.b * band)
		for i in sides:
			var a: Vector3 = pts[k][i]
			var b: Vector3 = pts[k][(i + 1) % sides]
			var c2: Vector3 = pts[k + 1][i]
			var d: Vector3 = pts[k + 1][(i + 1) % sides]
			var n := (b - a).cross(c2 - a).normalized()
			if n.dot(Vector3(a.x, 0, a.z)) < 0.0:
				n = -n
			for v in [a, c2, b, b, c2, d]:
				st.set_color(c)
				st.set_normal(n)
				st.add_vertex(v)
	var top: Array = pts[rings]
	var cy: float = (top[0] as Vector3).y
	var topc := Color(col.r * 0.95, col.g * 0.9, col.b * 0.85)
	for i in sides:
		for v in [Vector3(0, cy, 0), top[(i + 1) % sides], top[i]]:
			st.set_color(topc)
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()


# ---------------------------------------------------------------------------
# Runtime updates
# ---------------------------------------------------------------------------

## Cloud shadows: same texture and drift on every surface so they line up.
func _cloud_params(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("cloud_shadow_tex", Textures.cloud_tex)
	mat.set_shader_parameter("cloud_shadow_amount", float(theme.get("clouds", 0.3)))


func set_wind(dir: Vector2, mph: float) -> void:
	var strength := clampf(mph / 15.0, 0.0, 1.2)
	# Clouds drift with the wind (they move faster than the breeze on the
	# ground, so give them a head start).
	var vel := dir.normalized() * (1.5 + mph * 0.35) if dir.length() > 0.01 else Vector2(1.2, 0.5)
	var mats: Array = [terrain_mat, foliage_mat, grass_mat]
	if landscape:
		mats.append_array([landscape.fescue_mat, landscape.flower_mat])
	for m in mats:
		if m:
			m.set_shader_parameter("cloud_shadow_vel", vel)
	if landscape:
		for m in [landscape.fescue_mat, landscape.flower_mat]:
			if m:
				m.set_shader_parameter("wind_dir", dir)
				m.set_shader_parameter("wind_strength", strength)
	foliage_mat.set_shader_parameter("wind_dir", dir)
	foliage_mat.set_shader_parameter("wind_strength", strength)
	if grass_mat:
		grass_mat.set_shader_parameter("wind_dir", dir)
		grass_mat.set_shader_parameter("wind_strength", strength)
	flag_mat.set_shader_parameter("wind_strength", clampf(mph / 14.0, 0.05, 1.0))
	# The flag points where the wind blows to.
	if dir.length() > 0.01:
		flag_root.rotation.y = atan2(-dir.y, dir.x)
