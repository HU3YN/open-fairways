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
## Every tree drawn: position, crown radius and height, its MultiMesh and
## index there, and whether it is far-away scenery (see CourseLife).
var tree_entries: Array = []
## Laptop mode: distance (to a square's centre) where trees switch to their
## lighter twins: detailed trees (100 m squares, so none nearer than about
## 90 m) and scenery trees (150 m squares, none nearer than about 125 m).
const TREE_TWIN_AT := {"hi": 160.0, "lo": 230.0}
const TREE_CELL := {"hi": 100.0, "lo": 150.0}
var grass_mat: ShaderMaterial
var flag_mat: ShaderMaterial
var water_mats: Array[ShaderMaterial] = []
var flag_root: Node3D
var landscape: Landscape
var _grass_chunks := {}
var _grass_nodes := {}
var _grass_clump_mesh: Mesh
var _grass_view := Vector2.ZERO
var grass_cleared := 0
## Claude (lakeside integration): Astra's BentFescue model stands in for
## about one rough clump in seven within ACCENT_NEAR of the camera; further
## out the same spot draws the procedural clump. The swap is per plant in
## the grass shader (instance custom data: 1 stand-in, 2 model), and the
## models ride in one extra batch per nearby 40 m chunk, so the draw calls
## stay close to what they were. See ART_NOTES "Vegetation integration".
const ACCENT_NEAR := 12.0
const ACCENT_SHARE := 0.14
const ACCENT_CELL := 10.0      # the models' own batches, so few are drawn
const STANDIN_CELL := 80.0     # the stand-in clumps' batches: few, large
var _standin_nodes: Array = []
## Visual layer 19 holds the grass and flowers, which the Ultra water
## reflection leaves out (they barely show in it and cost most of its pass).
const PLANT_LAYER := 1 << 18
var _accent_mesh: Mesh


func accent_total() -> int:
	var n := 0
	for key in _grass_chunks:
		for f in (_grass_chunks[key][2] as PackedByteArray):
			n += f
	return n
var furniture: CourseFurniture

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
	# Boats and seabirds out on the sea (holes by the ocean only).
	SeaLife.attach(self)


# ---------------------------------------------------------------------------
# Ground
# ---------------------------------------------------------------------------

## (cos, sin) of each angle, so the ground shader doesn't work them out
## again for every pixel.
static func _cos_sin(angles) -> PackedVector2Array:
	var out := PackedVector2Array()
	for a in angles:
		out.append(Vector2(cos(float(a)), sin(float(a))))
	return out


func _build_ground() -> void:
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = _terrain_shader()
	var fair_arr: Array[Vector4] = []
	for f in layout.fair:
		fair_arr.append(Vector4(f.x, f.y, f.z, 0.0))
	terrain_mat.set_shader_parameter("fair", fair_arr)
	terrain_mat.set_shader_parameter("mow_gain", 0.6 if theme.get("mow", "stripes") == "checker" else 1.0)
	terrain_mat.set_shader_parameter("fair_n", fair_arr.size())
	terrain_mat.set_shader_parameter("green_e", layout.green_e)
	terrain_mat.set_shader_parameter("green_cs", _cos_sin(layout.green_a))
	terrain_mat.set_shader_parameter("bunker_e", layout.bunker_e)
	terrain_mat.set_shader_parameter("bunker_cs", _cos_sin(layout.bunker_a))
	terrain_mat.set_shader_parameter("bunker_n", mini(layout.bunker_e.size(), 24))
	terrain_mat.set_shader_parameter("pond_e", layout.pond_e)
	terrain_mat.set_shader_parameter("pond_cs", _cos_sin(layout.pond_a))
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
	SurfaceArt.apply(terrain_mat, quality)
	_set_landing_zones()
	# Round 70: the rough's cool, dark tint came out teal (its red was so
	# low the filmic curve crushed it), so the rough and first cut keep a
	# lighter, only slightly cool tint. Round 78: Ultra too; its bounce
	# light didn't save it (the rough there read dark teal, hue ~148).
	var dye := WorldEnv.turf_dye()
	terrain_mat.set_shader_parameter("fringe_dye", dye["fringe"])
	terrain_mat.set_shader_parameter("rough_dye", dye["rough"])

	for mesh in terrain.build_chunks():
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = terrain_mat
		if Perf.laptop:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	if Perf.laptop:
		# Round 106: the sun's shadow passes draw the ground from a grid half
		# as fine (a quarter of the triangles); see Terrain.build_shadow_chunks.
		for mesh in terrain.build_shadow_chunks(2):
			var si := MeshInstance3D.new()
			si.mesh = mesh
			si.material_override = terrain_mat
			si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			add_child(si)
	# Round 106: the far land in tiles, so the ones behind the camera are
	# skipped (it was one 210k-triangle mesh drawn whole every frame).
	for mesh in terrain.build_outer_tiles(6):
		var outer := MeshInstance3D.new()
		outer.mesh = mesh
		outer.material_override = terrain_mat
		outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(outer)


## Round 76: where tee shots come down (and a par 5's lay-up), for the
## divots the ground shader scatters there. Same spots as the divot meshes
## in course_furniture.gd.
func _set_landing_zones() -> void:
	var far := Vector2(100000.0, 100000.0)
	var a := far
	var b := far
	var total: float = layout.route_cum[layout.route_cum.size() - 1]
	if layout.par >= 4:
		a = layout.route_point(clampf(250.0, 180.0, minf(layout.length_m - 120.0, total)))
	if layout.par == 5:
		b = layout.route_point(clampf(layout.length_m - 100.0, 0.0, total))
	terrain_mat.set_shader_parameter("land_c", Vector4(a.x, a.y, b.x, b.y))
	terrain_mat.set_shader_parameter("land_r", Vector2(42.0, 32.0))


## Round 94: the Putting aids setting can turn the green's read grid off.
static var read_grid := true


func set_grid(on: bool, center: Vector2, radius: float = 18.0) -> void:
	terrain_mat.set_shader_parameter("grid_on", on and read_grid)
	terrain_mat.set_shader_parameter("grid_center", center)
	terrain_mat.set_shader_parameter("grid_radius", radius)


# ---------------------------------------------------------------------------
# Water
# ---------------------------------------------------------------------------

func _water_material(ocean: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/water.gdshader")
	m.set_shader_parameter("ripple_nm", Textures.ripple_nm)
	m.set_shader_parameter("use_caustics", quality >= 1 and not Perf.laptop)
	m.set_shader_parameter("noise_tex", Textures.noise_tex)
	if ocean:
		m.set_shader_parameter("deep_col", Color(0.02, 0.10, 0.17))
		m.set_shader_parameter("shallow_col", Color(0.10, 0.36, 0.40))
		m.set_shader_parameter("wave_height", 0.35)
		m.set_shader_parameter("ripple_scale", 0.05)
		m.set_shader_parameter("clarity", 0.35)
		m.set_shader_parameter("foam_amount", 1.0)
		m.set_shader_parameter("ocean", 1.0)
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
		m.set_shader_parameter("pond_rings", 1.0)
		m.set_shader_parameter("ripple_amount", 0.55)
		# Round 74: banks and trees reflect on ponds without the mirror.
		m.set_shader_parameter("ssr_steps", 8 if quality < 1 else 12)
	water_mats.append(m)
	return m


## Claude: the water reflection (Ultra on Forward+) needs the ground to cut
## away below the water for the mirror camera. That cut-out is a discard,
## which can cost a weak graphics chip even when unused, so it is compiled
## in a copy of the ground shader used only when the reflection will run.
static var _mirror_terrain: Shader


func _mirror_wanted() -> bool:
	return quality >= 2 and not Perf.laptop and (layout.has_sea or layout.pond_count > 0) and RenderingServer.get_current_rendering_method() == "forward_plus"


## Balanced: the ground shader without round 76's per-pixel detail
## (TURF_LITE), made once and shared by every hole.
static var _lite_terrain: Shader = null


func _terrain_shader() -> Shader:
	var base: Shader = load("res://shaders/terrain.gdshader")
	if quality <= 0:
		if _lite_terrain == null:
			var lcode := base.code
			var le := lcode.find(";", lcode.find("shader_type")) + 1
			_lite_terrain = Shader.new()
			_lite_terrain.code = lcode.left(le) + "\n#define TURF_LITE\n" + lcode.substr(le)
		return _lite_terrain
	if not _mirror_wanted():
		return base
	if _mirror_terrain == null:
		var code := base.code
		var e := code.find(";", code.find("shader_type")) + 1
		_mirror_terrain = Shader.new()
		_mirror_terrain.code = code.left(e) + "\n#define WATER_MIRROR\n" + code.substr(e)
	return _mirror_terrain


func _build_water() -> void:
	var pools: Array[MeshInstance3D] = []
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
		pools.append(sea)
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
		pools.append(mi)
	if _mirror_wanted() and not pools.is_empty():
		var reflection := preload("res://shaders/planar.gd").new()
		# Claude: keep following the camera while the game is paused, so the
		# reflection is right in photo mode.
		reflection.process_mode = Node.PROCESS_MODE_ALWAYS
		reflection.setup(pools, terrain_mat)
		add_child(reflection)


# ---------------------------------------------------------------------------
# Trees
# ---------------------------------------------------------------------------

func _build_trees() -> void:
	foliage_mat = ShaderMaterial.new()
	foliage_mat.shader = load("res://shaders/foliage.gdshader")
	Textures.ensure()
	foliage_mat.set_shader_parameter("leaf_tex", Textures.leaf_tex)
	if quality >= 1 and not Perf.laptop:
		for channel in ["albedo", "normal", "roughness"]:
			foliage_mat.set_shader_parameter("bark_" + channel, load("res://assets/terrain/bark/%s.png" % channel))
		foliage_mat.set_shader_parameter("bark_detail", true)
	_cloud_params(foliage_mat)
	if Perf.laptop:
		foliage_mat.set_shader_parameter("core_detail", Vector2(25.0, 70.0))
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
	if Perf.laptop and quality <= 0:
		_plant_lean(groups, leaf, bark)
		return
	# Each kind of tree is split into squares (100 m, 150 m for far scenery
	# trees), one MultiMesh per square.
	# One MultiMesh for a whole hole has a bounding box as big as the hole,
	# so every tree on it was drawn every time, even behind the camera, and
	# again in each of the four sun-shadow passes. In squares, Godot skips
	# the squares a pass can't see: same trees, far fewer triangles.
	for key in groups:
		var parts: PackedStringArray = key.split("|")
		var cell: float = TREE_CELL[parts[2]]
		var twin_at: float = TREE_TWIN_AT[parts[2]]
		var mesh: Mesh = null
		var twin: Mesh = null
		var shadow_proxy: Mesh = null
		# The art team's models stand in for some kinds (Botany): the
		# detailed model near play, its lighter model further out. Far
		# scenery uses the lighter model on High and Ultra only.
		if Botany.has(parts[0]) and (parts[2] == "hi" or (quality >= 1 and not Perf.laptop)):
			if parts[2] == "hi" and not Perf.laptop:
				mesh = Botany.mesh(parts[0], false, leaf, bark)
				twin = Botany.mesh(parts[0], true, leaf, bark)
				twin_at = 130.0
			else:
				# Laptop: the lighter model everywhere (fewer triangles than
				# the procedural tree it replaces).
				twin = null
				mesh = Botany.mesh(parts[0], true, leaf, bark)
				if Perf.laptop and parts[2] == "hi":
					# Its sun shadow comes from the light procedural tree of
					# the same size (a third of the triangles in the two
					# shadow passes); at laptop shadow detail it looks the same.
					shadow_proxy = TreeFactory.build_mesh(parts[0], int(parts[1]), leaf, bark, true, true)
		if mesh == null:
			mesh = TreeFactory.build_mesh(parts[0], int(parts[1]), leaf, bark, parts[2] == "hi", false, Perf.laptop)
			twin = null
			# Laptop mode: detailed trees whose square is far from the camera
			# switch to a lighter twin of the same tree (same crown shapes).
			if Perf.laptop:
				twin = TreeFactory.build_mesh(parts[0], int(parts[1]), leaf, bark, parts[2] == "hi", true)
		var cells := {}
		for it in groups[key]:
			var pos: Vector3 = it[0]
			var ck := Vector2i(floori(pos.x / cell), floori(pos.z / cell))
			if not cells.has(ck):
				cells[ck] = []
			cells[ck].append(it)
		for ck in cells:
			var list: Array = cells[ck]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = mesh
			mm.instance_count = list.size()
			var ab := mesh.get_aabb()
			var first_entry := tree_entries.size()
			var xfs: Array[Transform3D] = []
			var cols: Array[Color] = []
			for i in list.size():
				var it: Array = list[i]
				var basis := Basis(Vector3.UP, it[2]).scaled(Vector3.ONE * float(it[1]))
				xfs.append(Transform3D(basis, it[0]))
				mm.set_instance_transform(i, xfs[i])
				var o: Vector3 = it[0]
				var sc := float(it[1])
				tree_entries.append({"x": o.x, "z": o.z, "y": o.y, "r": maxf(ab.size.x, ab.size.z) * 0.5 * sc,
					"h": ab.end.y * sc, "mm": mm, "i": i, "s": sc, "outer": parts[2] == "lo"})
				var tint: float = it[3]
				cols.append(Color(tint, tint * randf_range(0.97, 1.03), tint, 1.0))
				mm.set_instance_color(i, cols[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = foliage_mat
			mmi.set_meta("tree_part", parts[2])
			if parts[2] == "lo":
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
			if shadow_proxy and mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				var smm := MultiMesh.new()
				smm.transform_format = MultiMesh.TRANSFORM_3D
				smm.mesh = shadow_proxy
				smm.instance_count = mm.instance_count
				for i in mm.instance_count:
					smm.set_instance_transform(i, xfs[i])
				var spi := MultiMeshInstance3D.new()
				spi.multimesh = smm
				spi.material_override = foliage_mat
				spi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				spi.set_meta("tree_part", parts[2] + "_shadow")
				add_child(spi)
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for k in range(first_entry, tree_entries.size()):
					tree_entries[k]["twin_mm"] = smm
			if twin:
				# Same instances; the detailed set ends where the twin starts.
				# (Distances are to the square's centre, so no tree in a
				# twin square is nearer than about 90 m.)
				mmi.visibility_range_end = twin_at
				var tmm := MultiMesh.new()
				tmm.transform_format = MultiMesh.TRANSFORM_3D
				tmm.use_colors = true
				tmm.mesh = twin
				tmm.instance_count = mm.instance_count
				for i in mm.instance_count:
					tmm.set_instance_transform(i, xfs[i])
					tmm.set_instance_color(i, cols[i])
				var tmi := MultiMeshInstance3D.new()
				tmi.multimesh = tmm
				tmi.material_override = foliage_mat
				tmi.visibility_range_begin = twin_at
				tmi.cast_shadow = mmi.cast_shadow
				tmi.set_meta("tree_part", parts[2] + "_twin")
				add_child(tmi)
				# Near the camera the twin also stands in for the detailed tree
				# in the sun-shadow passes only (same crowns, a third of the
				# triangles), and the detailed tree is drawn without casting.
				if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					var smi := MultiMeshInstance3D.new()
					smi.multimesh = tmm
					smi.material_override = foliage_mat
					smi.visibility_range_end = twin_at
					smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
					smi.set_meta("tree_part", parts[2] + "_shadow")
					add_child(smi)
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for k in range(first_entry, tree_entries.size()):
					tree_entries[k]["twin_mm"] = tmm


## Round 118: Low and Balanced in laptop mode plant the same trees in far
## fewer draws. The trees were one MultiMesh per kind, variant and square,
## each with a lighter copy for the distance and another for the sun
## shadow, so one square of one kind cost up to nine draws. Now, per kind
## and square:
## - the trees near the camera stay one MultiMesh per variant (exactly as
##   before), except the art team's models, which are the same model for
##   every variant, so those variants share one MultiMesh;
## - the lighter copy (beyond TREE_TWIN_AT, where the nearest tree of a
##   square is 90 m or more away) is one MultiMesh for all variants, with
##   the plain variant's light mesh: at that range the variants' small
##   differences in crown placement are a pixel or two, and every tree keeps
##   its own turn, size, tint and lean;
## - the sun shadow of the detailed trees comes from one shadow-only
##   MultiMesh per square (all variants, the plain variant's light tree, no
##   distance limit), as the shadow-only stand-ins already came from the
##   light trees before.
## - that shadow stand-in has the plainest core (TreeFactory shadow_core):
##   the leaf cards make the shadow's outline, the core only fills it.
## Each tree's entry keeps its place in every copy ("mm"/"i", "twin_mm"/
## "twin_i", "shadow_mm"/"shadow_i"), so CourseLife can still hide single
## trees.
func _plant_lean(groups: Dictionary, leaf: Color, bark: Color) -> void:
	var sets := {}      # "type|tier" -> square -> [[placement, variant], ...]
	var order: Array = []
	for key in groups:
		var parts: PackedStringArray = key.split("|")
		var sk: String = parts[0] + "|" + parts[2]
		if not sets.has(sk):
			sets[sk] = {}
			order.append(sk)
		var cell: float = TREE_CELL[parts[2]]
		for it in groups[key]:
			var pos: Vector3 = it[0]
			var ck := Vector2i(floori(pos.x / cell), floori(pos.z / cell))
			if not sets[sk].has(ck):
				sets[sk][ck] = []
			sets[sk][ck].append([it, int(parts[1])])
	for sk in order:
		var type: String = sk.get_slice("|", 0)
		var tier: String = sk.get_slice("|", 1)
		var hi: bool = tier == "hi"
		var botany: bool = hi and Botany.has(type)
		var twin_at: float = TREE_TWIN_AT[tier]
		var near_mesh := {}          # variant -> mesh of the trees near the camera
		var twin_mesh: Mesh = null   # the light copy for the distance (and shadows)
		var shadow_mesh: Mesh = null
		if botany:
			near_mesh[0] = Botany.mesh(type, true, leaf, bark)
		else:
			twin_mesh = TreeFactory.build_mesh(type, 0, leaf, bark, hi, true)
		if hi:
			shadow_mesh = TreeFactory.build_mesh(type, 0, leaf, bark, true, true, false, true)
		for ck in sets[sk]:
			var by_v := {}
			for pv in sets[sk][ck]:
				var v: int = 0 if botany else pv[1]
				if not by_v.has(v):
					by_v[v] = []
				by_v[v].append(pv[0])
			var xfs: Array[Transform3D] = []
			var cols: Array[Color] = []
			var ents: Array = []
			for v in by_v:
				if not near_mesh.has(v):
					near_mesh[v] = TreeFactory.build_mesh(type, v, leaf, bark, hi, false, true)
				var mesh: Mesh = near_mesh[v]
				var items: Array = by_v[v]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_colors = true
				mm.mesh = mesh
				mm.instance_count = items.size()
				var ab := mesh.get_aabb()
				for i in items.size():
					var it: Array = items[i]
					var o: Vector3 = it[0]
					var sc := float(it[1])
					var xf := Transform3D(Basis(Vector3.UP, it[2]).scaled(Vector3.ONE * sc), o)
					var tint: float = it[3]
					var col := Color(tint, tint * randf_range(0.97, 1.03), tint, 1.0)
					mm.set_instance_transform(i, xf)
					mm.set_instance_color(i, col)
					xfs.append(xf)
					cols.append(col)
					var e := {"x": o.x, "z": o.z, "y": o.y, "r": maxf(ab.size.x, ab.size.z) * 0.5 * sc,
						"h": ab.end.y * sc, "mm": mm, "i": i, "s": sc, "outer": not hi}
					tree_entries.append(e)
					ents.append(e)
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.material_override = foliage_mat
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if twin_mesh:
					mmi.visibility_range_end = twin_at
				mmi.set_meta("tree_part", tier)
				add_child(mmi)
			if twin_mesh:
				var tmi := MultiMeshInstance3D.new()
				tmi.multimesh = _tree_copy(twin_mesh, xfs, cols, ents, "twin")
				tmi.material_override = foliage_mat
				tmi.visibility_range_begin = twin_at
				tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				tmi.set_meta("tree_part", tier + "_twin")
				add_child(tmi)
			if shadow_mesh:
				var smi := MultiMeshInstance3D.new()
				smi.multimesh = _tree_copy(shadow_mesh, xfs, [], ents, "shadow")
				smi.material_override = foliage_mat
				smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				smi.set_meta("tree_part", tier + "_shadow")
				add_child(smi)


## One more copy of a square's trees (with another mesh), noted in each
## tree's entry as <what>_mm / <what>_i so it can be hidden with the tree.
func _tree_copy(mesh: Mesh, xfs: Array[Transform3D], cols: Array, ents: Array, what: String) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for j in xfs.size():
		mm.set_instance_transform(j, xfs[j])
		if not cols.is_empty():
			mm.set_instance_color(j, cols[j])
		ents[j][what + "_mm"] = mm
		ents[j][what + "_i"] = j
	return mm


func _register_tree_collision(type: String, base: Vector3, s: float, rot: float) -> void:
	var col := TreeFactory.collision(type)
	var basis := Basis(Vector3.UP, rot)
	if float(col["trunk_r"]) > 0.0:
		trunks.append(Vector4(base.x, base.y, base.z, float(col["trunk_r"]) * s))
		trunk_tops.append(base.y + float(col["trunk_h"]) * s)
		_hash_add(Vector2(base.x, base.z), 1.0, -trunks.size())
	for sp in col["spheres"]:
		# Where the foliage shader draws this crown (see TreeFactory.crown_bend).
		var bent: Array = TreeFactory.crown_bend(Vector3(sp.x, sp.y, sp.z), Vector2(base.x, base.z))
		var c: Vector3 = base + basis * ((bent[0] as Vector3) * s)
		crowns.append(Vector4(c.x, c.y, c.z, sp.w * float(bent[1]) * s))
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


## Round 77: p moved the shortest way out of any trunk or crown it is in
## (`margin` beyond the surface). A way out that would end under the ground
## (less than `ground_min` above it) goes over the top of the crown instead.
## Only for the camera's last safety check, so it is rarely more than one
## hash lookup.
func tree_push_out(p: Vector3, margin: float, ground_min: float) -> Vector3:
	for it in 4:
		var hit := false
		var k := Vector2i(int(floor(p.x / HASH)), int(floor(p.z / HASH)))
		if not hash_cells.has(k):
			return p
		for id in hash_cells[k]:
			if id < 0:
				var t := trunks[-id - 1]
				if p.y < trunk_tops[-id - 1] and p.y > t.y - 0.5:
					var d := Vector2(p.x - t.x, p.z - t.z)
					if d.length() < t.w + 0.02:
						var n := d.normalized() if d.length() > 0.001 else Vector2(1, 0)
						p.x = t.x + n.x * (t.w + margin)
						p.z = t.z + n.y * (t.w + margin)
						hit = true
						break
			else:
				var c := crowns[id]
				var d := Vector3(p.x - c.x, p.y - c.y, p.z - c.z)
				if d.length_squared() < c.w * c.w:
					var n := d.normalized() if d.length() > 0.001 else Vector3.UP
					var q := Vector3(c.x, c.y, c.z) + n * (c.w + margin)
					if terrain and q.y < terrain.height(q.x, q.z) + ground_min:
						var r2 := Vector2(d.x, d.z).length_squared()
						q = Vector3(p.x, c.y + sqrt(maxf((c.w + margin) * (c.w + margin) - r2, 0.0)), p.z)
					p = q
					hit = true
					break
		if not hit:
			return p
	# Several crowns in a cluster: go up until clear of them all.
	for k in 20:
		if tree_hit(p).is_empty():
			break
		p.y += 0.5
	return p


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


## Round 116: Ultra's rough on a gaming card (see _build_grass).
const ULTRA_GRASS := {"spacing": 0.62, "max_count": 320000, "fade_start": 135.0, "fade_end": 230.0, "view_end": 250.0}


func _build_grass() -> void:
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = load("res://shaders/grass.gdshader")
	var gb: Color = theme["grass_base"]
	var gt: Color = theme["grass_tip"]
	grass_mat.set_shader_parameter("base_col", gb)
	grass_mat.set_shader_parameter("tip_col", gt)
	_cloud_params(grass_mat)
	# Blades shrink away between these distances (further on better settings).
	var q := clampi(quality, 0, 2)
	# Round 116: Ultra on a gaming card (the full renderer, not laptop mode)
	# fills the rough more densely and keeps the blades standing further
	# out; every other level keeps its grass exactly as before.
	var lush := WorldEnv.photo_level(quality) >= 2
	var fade0: float = [45.0, 70.0, 110.0][q] if not lush else ULTRA_GRASS["fade_start"]
	grass_mat.set_shader_parameter("fade_start", fade0)
	grass_mat.set_shader_parameter("fade_end", [85.0, 130.0, 190.0][q] if not lush else ULTRA_GRASS["fade_end"])
	var density: float = theme["grass"]
	var spacing: float = [1.6, 1.05, 0.8][q] if Perf.laptop else [1.43, 0.93, 0.72][q]
	if lush:
		spacing = ULTRA_GRASS["spacing"]
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 77
	# Grass is split into square chunks so the GPU only draws the chunks in
	# view, and far chunks fade out. That is what lets High and Ultra afford
	# far more blades than one big batch would.
	const CHUNK := 40.0
	var chunks := {}
	var count := 0
	var b := layout.bbox
	var max_count: int = [50000, 140000, 220000][q] if not lush else ULTRA_GRASS["max_count"]
	_accent_mesh = Botany.plant("BentFescue")
	var arng := RandomNumberGenerator.new()
	arng.seed = layout.rng.seed + 78
	grass_mat.set_shader_parameter("accent_near", ACCENT_NEAR)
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
				chunks[key] = [[], PackedFloat32Array(), PackedByteArray()]
			chunks[key][0].append(Transform3D(basis, Vector3(px, y - 0.02, pz)))
			# Tint follows the same patch noise, so colour comes in clumps
			# rather than as random speckle.
			chunks[key][1].append(lerpf(0.84, 1.1, f) * rng.randf_range(0.94, 1.06))
			chunks[key][2].append(1 if _accent_mesh and arng.randf() < ACCENT_SHARE else 0)
			count += 1
		z += spacing
	if chunks.is_empty():
		return
	var clump := _grass_clump()
	var view_end: float = [90.0, 150.0, 210.0][q] if not lush else ULTRA_GRASS["view_end"]
	# Laptop mode: past the distance where blades start to shrink away, a
	# chunk is drawn with every third clump only. Those blades are already
	# small and fading there, so it barely shows, and it removes most of
	# the grass triangles the graphics chip has to handle.
	var lod_at: float = fade0 + 15.0
	_grass_clump_mesh = clump
	_grass_view = Vector2(lod_at, view_end)
	if Perf.laptop:
		# Round 83: the clumps a far chunk leaves out shrink away one by
		# one before the near chunk hands over (see thin_bands in
		# grass.gdshader); the chunk-centre band ends early by the most a
		# clump's height can put the shader's centre off the box's.
		var half_y := 0.0
		for key in chunks:
			half_y = maxf(half_y, _cell_box(key, chunks[key][0]).size.y * 0.5)
		grass_mat.set_shader_parameter("chunk_size", CHUNK)
		var done_by := lod_at - half_y - 0.5
		grass_mat.set_shader_parameter("thin_bands", Vector4(lod_at - 20.0, lod_at, minf(lod_at - 16.0, done_by - 6.0), done_by))
	for key in chunks:
		_grass_chunks[key] = chunks[key]
		_add_grass_chunk(key)
	_rebuild_standins()
	# Round 83: a chunk is cut off whole once its centre passes its range
	# (the renderer measures to the centre of the bounding box, and the
	# laptop renderer does not fade), so every blade must have shrunk to
	# nothing before the nearest one in any chunk can be cut.
	var cut := INF
	for key in _grass_nodes:
		for n in _grass_nodes[key]:
			cut = minf(cut, _cut_reach(n as MultiMeshInstance3D))
	for n in _standin_nodes:
		cut = minf(cut, _cut_reach(n as MultiMeshInstance3D))
	if cut < float(grass_mat.get_shader_parameter("fade_end")):
		grass_mat.set_shader_parameter("fade_end", cut)
		grass_mat.set_shader_parameter("fade_start", minf(float(grass_mat.get_shader_parameter("fade_start")), cut - 15.0))


## Round 83: the box a laptop-mode grass chunk is culled by: its whole grid
## cell (a little wider, for blades leaning over the edge), so the grass
## shader can work out the centre the renderer measures the range to.
func _cell_box(key: Vector2i, xforms: Array) -> AABB:
	var lo := INF
	var hi := -INF
	for xf in xforms:
		var y: float = (xf as Transform3D).origin.y
		lo = minf(lo, y)
		hi = maxf(hi, y)
	const C := 40.0
	return AABB(Vector3(key.x * C - 1.0, lo - 0.3, key.y * C - 1.0), Vector3(C + 2.0, hi - lo + 1.3, C + 2.0))


## Round 83: the distance from the camera inside which every plant of a
## batch must have shrunk away, so its range end never cuts a visible
## plant: where the batch is cut, less the furthest any of it reaches from
## its box's centre. INF for batches that hand over to another (the laptop
## near grass) or hide their plants themselves (the close-up models).
static func _cut_reach(m: MultiMeshInstance3D) -> float:
	if m == null or m.visibility_range_end <= 0.0 or m.has_meta("handover"):
		return INF
	var mm := m.multimesh
	if mm == null or mm.instance_count == 0 or mm.use_custom_data and mm.get_instance_custom_data(0).r > 1.5:
		return INF
	var box := m.custom_aabb
	if box.size == Vector3.ZERO:
		box = mm.get_aabb()
	var cut := m.visibility_range_end + (m.visibility_range_end_margin if m.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED else 0.0)
	return cut - box.size.length() * 0.5 - 0.5


## Lakeside integration: the procedural clumps that BentFescue replaces up
## close, in a few large batches with the swap marker (one per 40 m chunk
## cost High about 130 draw calls). Drawn a little further than the rest
## because a batch's distance is taken from its centre; the grass shader's
## own fade still shrinks far clumps away.
func _rebuild_standins() -> void:
	for n in _standin_nodes:
		(n as Node).queue_free()
	_standin_nodes.clear()
	var cells := {}
	for key in _grass_chunks:
		var xforms: Array = _grass_chunks[key][0]
		var tints: PackedFloat32Array = _grass_chunks[key][1]
		var flags: PackedByteArray = _grass_chunks[key][2]
		for i in flags.size():
			if flags[i] != 1:
				continue
			var o: Vector3 = (xforms[i] as Transform3D).origin
			var ck := Vector2i(floori(o.x / STANDIN_CELL), floori(o.z / STANDIN_CELL))
			if not cells.has(ck):
				cells[ck] = [[], PackedFloat32Array()]
			cells[ck][0].append(xforms[i])
			cells[ck][1].append(tints[i])
	for ck in cells:
		_standin_nodes.append(_grass_chunk(_grass_clump_mesh, cells[ck][0], cells[ck][1], 1, 0.0, _grass_view.y + STANDIN_CELL * 0.71, 25.0, 0.0, 1))


func _add_grass_chunk(key: Vector2i) -> void:
	var xforms: Array = _grass_chunks[key][0]
	var tints: PackedFloat32Array = _grass_chunks[key][1]
	if xforms.is_empty():
		return
	var flags: PackedByteArray = _grass_chunks[key][2]
	# Lakeside integration: the clumps that swap for BentFescue go in a
	# batch of their own with the swap marker; the rest stay as before.
	# (Marking every batch cost about a fifth of the frame on the laptop
	# renderer.)
	var px: Array = []
	var pt := PackedFloat32Array()
	var sx: Array = []
	var st := PackedFloat32Array()
	var mt := PackedFloat32Array()
	for i in xforms.size():
		if i < flags.size() and flags[i] == 1:
			sx.append(xforms[i])
			st.append(tints[i])
			mt.append(tints[i] / 0.9)     # the model's vertex colour is 0.9 grey
		else:
			px.append(xforms[i])
			pt.append(tints[i])
	var nodes: Array = []
	if not px.is_empty():
		if Perf.laptop:
			# Round 83: both halves culled by the same cell box, so they
			# swap at the same moment; the near half carries the thinning
			# stagger, and its kept clumps are the far half's.
			var box := _cell_box(key, px)
			var near := _grass_chunk(_grass_clump_mesh, px, pt, 1, 0.0, _grass_view.x, 0.0, 0.0, 0, true)
			near.custom_aabb = box
			near.set_meta("handover", true)
			nodes.append(near)
			var far := _grass_chunk(_grass_clump_mesh, px, pt, 3, _grass_view.x, _grass_view.y, 25.0)
			far.custom_aabb = box
			nodes.append(far)
		else:
			nodes.append(_grass_chunk(_grass_clump_mesh, px, pt, 1, 0.0, _grass_view.y, 25.0))
	if not sx.is_empty():
		# (The stand-in clumps themselves are batched across chunks in
		# _rebuild_standins, so they add only a few draw calls.)
		# The models in small cells drawn only near the camera (the shader
		# hides each one beyond ACCENT_NEAR anyway).
		var cells := {}
		for i in sx.size():
			var o: Vector3 = (sx[i] as Transform3D).origin
			var ck := Vector2i(floori(o.x / ACCENT_CELL), floori(o.z / ACCENT_CELL))
			if not cells.has(ck):
				cells[ck] = [[], PackedFloat32Array()]
			cells[ck][0].append(sx[i])
			cells[ck][1].append(mt[i])
		for ck in cells:
			var m := _grass_chunk(_accent_mesh, cells[ck][0], cells[ck][1], 1, 0.0, ACCENT_NEAR + ACCENT_CELL * 0.75, 0.0, 0.0, 2)
			m.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			nodes.append(m)
	_grass_nodes[key] = nodes


## Takes the grass clumps off a strip around a line (the cart path, built a
## frame after the grass), so blades don't grow up through the paving.
func clear_grass_along(line: PackedVector2Array, half_w: float) -> void:
	if line.size() < 2:
		return
	grass_cleared = _clear_cells(_grass_chunks, _grass_nodes, 40.0, line, half_w, _add_grass_chunk)
	if grass_cleared > 0:
		_rebuild_standins()


## Removes the clumps within half_w of the line from one set of cells and
## rebuilds the cells that changed; returns how many went.
func _clear_cells(cells: Dictionary, nodes: Dictionary, CHUNK: float, line: PackedVector2Array, half_w: float, rebuild: Callable) -> int:
	if cells.is_empty():
		return 0
	var hit := {}
	for p in line:
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var k := Vector2i(floori((p.x + dx * half_w) / CHUNK), floori((p.y + dz * half_w) / CHUNK))
				if cells.has(k):
					hit[k] = true
	var removed := 0
	for key in hit:
		var xforms: Array = cells[key][0]
		var tints: PackedFloat32Array = cells[key][1]
		var flags: PackedByteArray = cells[key][2]
		var keep_x: Array = []
		var keep_t := PackedFloat32Array()
		var keep_f := PackedByteArray()
		for i in xforms.size():
			var o: Vector3 = (xforms[i] as Transform3D).origin
			if _dist_to_line(Vector2(o.x, o.z), line) > half_w:
				keep_x.append(xforms[i])
				keep_t.append(tints[i])
				keep_f.append(flags[i])
		if keep_x.size() == xforms.size():
			continue
		removed += xforms.size() - keep_x.size()
		for n in nodes.get(key, []):
			(n as Node).queue_free()
		nodes.erase(key)
		cells[key] = [keep_x, keep_t, keep_f]
		rebuild.call(key)
	return removed


static func _dist_to_line(p: Vector2, line: PackedVector2Array) -> float:
	var best := 1e9
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


## One chunk of grass, keeping every `every`-th clump, drawn between the
## given distances from the camera.
func _grass_chunk(clump: Mesh, xforms: Array, tints: PackedFloat32Array, every: int, from: float, to: float, margin: float, begin_margin := 0.0, mark := 0, thin := false) -> MultiMeshInstance3D:
	var n := ceili(float(xforms.size()) / every)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	# Lakeside integration: custom data marks the BentFescue swap (see
	# ACCENT_NEAR), only on the swap batches.
	var marks := mark > 0
	mm.use_custom_data = marks
	mm.mesh = clump
	mm.instance_count = n
	for j in n:
		var i := j * every
		mm.set_instance_transform(j, xforms[i])
		var t := tints[i]
		# Round 83: with thin set, the clumps every third leaves out carry
		# their shrink stagger (0..0.95) in alpha; see thin_bands.
		var a := 1.0 if not thin or i % 3 == 0 else fmod(float(i) * 0.6180339, 1.0) * 0.95
		mm.set_instance_color(j, Color(t, t, t * 0.95, a))
		if marks:
			mm.set_instance_custom_data(j, Color(float(mark), 0.0, 0.0, 0.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = grass_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.layers = PLANT_LAYER
	mmi.visibility_range_begin = from
	mmi.visibility_range_begin_margin = begin_margin
	mmi.visibility_range_end = to
	mmi.visibility_range_end_margin = margin
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(mmi)
	return mmi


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


## Tee markers, the tee sign and benches, yardage markers, stakes, the cart
## path, rakes, divots: see course_furniture.gd. It builds itself one frame
## later (once the clubhouse and crowd are in place, so it keeps clear).
func _build_tee_markers() -> void:
	furniture = CourseFurniture.new()
	furniture.setup(self)
	add_child(furniture)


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
			# Sea stacks: tall, wave-washed rock columns. Round 102: their own
			# rough, leaning, tapering shape with a grassy top (the smooth
			# dark mesa columns read as huts or barrels on the horizon).
			mi.mesh = _sea_stack_mesh(rng, rng.randf_range(5.0, 9.5), rng.randf_range(20.0, 36.0), rock)
			mi.position = Vector3(p.x, -6.0, p.y)
			var sm := _vertex_color_mat()
			sm.vertex_color_is_srgb = true
			mi.material_override = sm
			add_child(mi)
			placed += 1
	if theme.get("peaks", false):
		_build_peaks(rng, center)


## Snow-capped mountains far beyond the course (themes with "peaks": true).
## Round 102: each one is a massif, not a lone cone: a long ridge with
## several summits carved by ridged noise into spurs and gullies, smooth
## shading, snow lying on the high, gentler faces while the steep ribs stay
## dark rock, and the haze of the air between added in its own shader
## instead of the distance fog, which bleached them flat white (from the
## course the old faceted white cones read as giant tents). Still one
## mesh, one draw.
func _build_peaks(rng: RandomNumberGenerator, center: Vector2) -> void:
	var rock: Color = theme["rock"]
	var haze: Color = theme.get("fog", Color(0.72, 0.81, 0.9))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 7
	var base_a := rng.randf() * TAU
	for i in count:
		# Spread around a wide arc so the range shows behind most holes.
		var ang := base_a + TAU * float(i) / count + rng.randf_range(-0.2, 0.2)
		var dist := rng.randf_range(3300.0, 4200.0)
		var p := center + Vector2(cos(ang), sin(ang)) * dist
		var height := rng.randf_range(420.0, 760.0)
		_massif(st, rng, p, Vector2(cos(ang), sin(ang)), height, rock, haze)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/peaks.gdshader")
	mat.set_shader_parameter("haze", haze)
	mat.set_shader_parameter("haze_k", 0.5 if (quality >= 2 and not Perf.laptop) else 0.58)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Same haze colour as the morning or evening light's fog.
	mi.tree_entered.connect(_match_peak_haze.bind(mi, mat), CONNECT_DEFERRED)
	add_child(mi)


func _match_peak_haze(mi: MeshInstance3D, mat: ShaderMaterial) -> void:
	if mi.is_inside_tree() and mi.get_world_3d().environment:
		mat.set_shader_parameter("haze", mi.get_world_3d().environment.fog_light_color)


## One mountain massif centred at p, its long side facing the course (out
## is the direction away from the course).
func _massif(st: SurfaceTool, rng: RandomNumberGenerator, p: Vector2, out: Vector2, height: float, rock: Color, haze: Color) -> void:
	var along := Vector2(-out.y, out.x)
	var half_l := height * rng.randf_range(1.4, 2.1)
	var half_d := height * rng.randf_range(1.1, 1.4)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	noise.fractal_octaves = 4
	noise.frequency = 1.0 / (height * 0.5)
	var base_y := layout.outer_height(p) - 40.0
	var nu: int = [40, 52, 64][clampi(quality, 0, 2)]
	var nv: int = [18, 22, 28][clampi(quality, 0, 2)]
	# The main summit sits off-centre; lower tops along the ridge.
	var crest_u := rng.randf_range(-0.35, 0.35)
	var hs := PackedFloat32Array()
	hs.resize((nu + 1) * (nv + 1))
	var pos: Array[Vector3] = []
	for iv in nv + 1:
		var v := -1.0 + 2.0 * iv / nv
		for iu in nu + 1:
			var u := -1.0 + 2.0 * iu / nu
			var q := p + along * (u * half_l) + out * (v * half_d)
			var eu := pow(maxf(1.0 - u * u, 0.0), 0.85)
			var ev := pow(maxf(1.0 - v * v, 0.0), 1.15)
			var peak := exp(-pow((u - crest_u) / 0.4, 2.0))
			var n := noise.get_noise_2d(q.x, q.y) * 0.5 + 0.5
			var h := height * eu * ev * (0.25 + 0.45 * peak + 0.6 * n * n)
			hs[iv * (nu + 1) + iu] = h
			pos.append(Vector3(q.x, base_y + h, q.y))
	var du := 2.0 * half_l / nu
	var dv := 2.0 * half_d / nv
	var snow := Color(0.86, 0.89, 0.94)
	var rock_c := rock.lerp(Color(0.26, 0.29, 0.35), 0.55)
	var nrm: Array[Vector3] = []
	var col: Array[Color] = []
	for iv in nv + 1:
		for iu in nu + 1:
			var k := iv * (nu + 1) + iu
			var hl := hs[iv * (nu + 1) + maxi(iu - 1, 0)]
			var hr := hs[iv * (nu + 1) + mini(iu + 1, nu)]
			var hd := hs[maxi(iv - 1, 0) * (nu + 1) + iu]
			var hu := hs[mini(iv + 1, nv) * (nu + 1) + iu]
			var gu := (hr - hl) / (du * float(mini(iu + 1, nu) - maxi(iu - 1, 0)))
			var gv := (hu - hd) / (dv * float(mini(iv + 1, nv) - maxi(iv - 1, 0)))
			var g3 := Vector3(along.x, 0, along.y) * gu + Vector3(out.x, 0, out.y) * gv
			var n := (Vector3.UP - g3).normalized()
			nrm.append(n)
			var hn := hs[k] / height
			# Snow above a wavering line, only where the face is gentle
			# enough to hold it: the steep ribs and cliffs stay rock.
			var line := 0.66 + 0.09 * sin(pos[k].x * 0.004 + pos[k].z * 0.0053)
			var snow_k := smoothstep(line - 0.05, line + 0.07, hn) * smoothstep(0.5, 0.78, n.y)
			var c := (rock_c * (0.62 + 0.4 * hn)).lerp(snow, snow_k)
			# Linear colour for shaders/peaks.gdshader, which adds the haze.
			c = c.srgb_to_linear()
			c.a = 1.0
			col.append(c)
	for iv in nv:
		for iu in nu:
			var a := iv * (nu + 1) + iu
			var b := a + 1
			var c2 := a + (nu + 1)
			var d := c2 + 1
			for tri in [[a, c2, b], [b, c2, d]]:
				var t0: int = tri[0]
				var t1: int = tri[1]
				var t2: int = tri[2]
				# Godot's front faces wind clockwise seen from outside.
				if (pos[t1] - pos[t0]).cross(pos[t2] - pos[t0]).y > 0.0:
					var tmp := t1
					t1 = t2
					t2 = tmp
				for vi in [t0, t1, t2]:
					st.set_color(col[vi])
					st.set_normal(nrm[vi])
					st.add_vertex(pos[vi])


## Round 102: a sea stack: a rough column of rock that tapers and leans,
## its sides broken into ledges and buttresses (flat-shaded facets read as
## rock from the tee), dark and wet at the waterline, weathered pale near
## the top where the seabirds sit, and a cap of sea grass.
func _sea_stack_mesh(rng: RandomNumberGenerator, radius: float, height: float, rock: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 11
	var rings := 9
	var lean := Vector2(rng.randf_range(-0.12, 0.12), rng.randf_range(-0.12, 0.12)) * height
	var bias := PackedFloat32Array()
	for i in sides:
		bias.append(rng.randf_range(0.72, 1.18))
	var pts: Array = []
	for k in rings + 1:
		var t := float(k) / rings
		var ledge := rng.randf_range(0.86, 1.1)
		var r := radius * (1.0 - 0.32 * t) * ledge
		var ring: Array[Vector3] = []
		for i in sides:
			var a := TAU * (i + rng.randf_range(-0.2, 0.2)) / sides
			var rr := r * bias[i] * rng.randf_range(0.9, 1.08)
			ring.append(Vector3(cos(a) * rr + lean.x * t * t, height * t + rng.randf_range(-0.6, 0.6) * (1.0 if k > 0 and k < rings else 0.0), sin(a) * rr + lean.y * t * t))
		pts.append(ring)
	var wet := rock.darkened(0.55)
	var stone := rock * 0.84
	var pale := rock.lerp(Color(0.86, 0.84, 0.78), 0.5)
	var grass := Color(0.36, 0.42, 0.2)
	for k in rings:
		var t := (float(k) + 0.5) / rings
		var c := stone * rng.randf_range(0.82, 1.08)
		if t < 0.3:
			c = wet.lerp(stone, smoothstep(0.18, 0.3, t))
		elif t > 0.78:
			c = stone.lerp(pale, 0.45)
		c.a = 1.0
		for i in sides:
			var a: Vector3 = pts[k][i]
			var b: Vector3 = pts[k][(i + 1) % sides]
			var c2: Vector3 = pts[k + 1][i]
			var d: Vector3 = pts[k + 1][(i + 1) % sides]
			for tri in [[a, c2, b], [b, c2, d]]:
				var n: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				var mid: Vector3 = (tri[0] + tri[1] + tri[2]) / 3.0
				var cen := Vector3(lean.x * t * t, mid.y, lean.y * t * t)
				var verts: Array = tri
				# Front faces wind clockwise seen from outside.
				if n.dot(mid - cen) > 0.0:
					verts = [tri[0], tri[2], tri[1]]
					n = -n
				for v: Vector3 in verts:
					st.set_color(c * rng.randf_range(0.94, 1.04))
					st.set_normal(-n)
					st.add_vertex(v)
	# A low grassy dome on top.
	var top: Array = pts[rings]
	var apex := Vector3(lean.x, height + radius * 0.25, lean.y)
	for i in sides:
		var a: Vector3 = top[i]
		var b: Vector3 = top[(i + 1) % sides]
		var n := (b - a).cross(apex - a).normalized()
		var verts := [a, b, apex]
		if n.y > 0.0:
			verts = [a, apex, b]
		else:
			n = -n
		for v: Vector3 in verts:
			st.set_color(grass * rng.randf_range(0.9, 1.1))
			st.set_normal(n)
			st.add_vertex(v)
	return st.commit()


func _vertex_color_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	return m


## A flat-topped rock formation with banded colours (rock strata). The
## outline round the base is a smooth closed curve through the random
## radii, the walls have smooth normals, the cliff edge rolls over into the
## cap, and each stratum keeps its own colour with a crisp line between.
## It draws the same random numbers as before, so scenery placement after
## it does not change.
func _mesa_mesh(rng: RandomNumberGenerator, radius: float, height: float, col: Color) -> ArrayMesh:
	var base_sides := 28
	var bands := 6
	var ph := rng.randf() * 10.0
	var ctrl := PackedFloat32Array()
	for i in base_sides:
		var a := TAU * i / base_sides
		ctrl.append(radius * (0.75 + 0.25 * sin(a * 3.0 + ph) * cos(a * 2.0 + ph * 0.5) + rng.randf_range(-0.06, 0.06)))
	var sides: int = [40, 56, 72][clampi(quality, 0, 2)]
	var sub := 3   # rows per stratum
	# Radius at each angle: a periodic Catmull-Rom curve through the 28
	# control radii (no corners between them).
	var radii := PackedFloat32Array()
	for i in sides:
		var x := float(i) * base_sides / sides
		var k := int(floor(x))
		var t := x - k
		var p0 := ctrl[(k - 1 + base_sides) % base_sides]
		var p1 := ctrl[k % base_sides]
		var p2 := ctrl[(k + 1) % base_sides]
		var p3 := ctrl[(k + 2) % base_sides]
		radii.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t))
	# Wall shape: nearly vertical cliffs leaning in a little, shallow
	# gullies, and a rounded rim (extra rows curving in over the top).
	var heights: Array[float] = []
	var shrinks: Array[float] = []
	var band_of: Array[int] = []
	for k in bands * sub + 1:
		var t := float(k) / (bands * sub)
		heights.append(height * t)
		shrinks.append(1.0 - 0.18 * t - 0.25 * pow(t, 6.0))
		band_of.append(mini(k / sub, bands - 1))
	var rim := minf(height * 0.06, radius * 0.05)
	var top_shrink: float = shrinks[-1]
	for k in range(1, 4):
		var phi := PI * 0.5 * k / 4.0
		heights.append(height + rim * sin(phi) * 0.6)
		shrinks.append(top_shrink - (rim / radius) * (1.0 - cos(phi)) * 1.6)
		band_of.append(bands - 1)
	var rows := heights.size()
	var grid: Array = []
	for k in rows:
		var y: float = heights[k]
		var ring := PackedVector3Array()
		for i in sides:
			var a := TAU * i / sides
			# Shallow vertical gullies down the cliffs, as erosion cuts them.
			var gully := 0.03 * sin(a * 13.0 + ph) + 0.018 * sin(a * 29.0 + ph * 2.3 + y * 0.03)
			var r := radii[i] * shrinks[k] * (1.0 + gully * (0.4 + 0.6 * smoothstep(0.0, height * 0.3, y)))
			ring.append(Vector3(cos(a) * r, y, sin(a) * r))
		grid.append(ring)
	# Smooth normals from the grid (across the ring and up the wall).
	var normals: Array = []
	for k in rows:
		var ring_n := PackedVector3Array()
		for i in sides:
			var g: PackedVector3Array = grid[k]
			var across: Vector3 = g[(i + 1) % sides] - g[(i - 1 + sides) % sides]
			var up: Vector3 = (grid[mini(k + 1, rows - 1)] as PackedVector3Array)[i] - (grid[maxi(k - 1, 0)] as PackedVector3Array)[i]
			var n := up.cross(across).normalized()
			var p: Vector3 = g[i]
			if n.dot(Vector3(p.x, 0, p.z)) < 0.0:
				n = -n
			ring_n.append(n)
		normals.append(ring_n)
	var band_col: Array[Color] = []
	for k in bands:
		var band := 0.85 + 0.2 * sin(k * 1.9 + ph)
		band_col.append(Color(col.r * band, col.g * band, col.b * band))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in rows - 1:
		var bk: int = band_of[k]
		var c0 := band_col[bk]
		var c1 := c0
		# Within a stratum, a touch darker at its foot (weathering).
		if k < bands * sub:
			var f0 := float(k % sub) / sub
			var f1 := float(k % sub + 1) / sub
			c0 = c0 * lerpf(0.93, 1.0, f0)
			c1 = c1 * lerpf(0.93, 1.0, f1)
		c0.a = 1.0
		c1.a = 1.0
		var g0: PackedVector3Array = grid[k]
		var g1: PackedVector3Array = grid[k + 1]
		var n0: PackedVector3Array = normals[k]
		var n1: PackedVector3Array = normals[k + 1]
		for i in sides:
			var j := (i + 1) % sides
			for v in [[g0[i], n0[i], c0], [g1[i], n1[i], c1], [g0[j], n0[j], c0],
					[g0[j], n0[j], c0], [g1[i], n1[i], c1], [g1[j], n1[j], c1]]:
				st.set_color(v[2])
				st.set_normal(v[1])
				st.add_vertex(v[0])
	# The cap: a gentle dome over the last rim row.
	var top: PackedVector3Array = grid[rows - 1]
	var topn: PackedVector3Array = normals[rows - 1]
	var cy: float = heights[rows - 1]
	var topc := Color(col.r * 0.95, col.g * 0.9, col.b * 0.85)
	var centre := Vector3(0, cy + rim * 0.3, 0)
	for i in sides:
		var j := (i + 1) % sides
		for v in [[centre, Vector3.UP], [top[j], (topn[j] + Vector3.UP * 2.0).normalized()], [top[i], (topn[i] + Vector3.UP * 2.0).normalized()]]:
			st.set_color(topc)
			st.set_normal(v[1])
			st.add_vertex(v[0])
	return st.commit()


# ---------------------------------------------------------------------------
# Runtime updates
# ---------------------------------------------------------------------------

## Cloud shadows: same texture and drift on every surface so they line up.
func _cloud_params(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("cloud_shadow_tex", Textures.cloud_tex)
	mat.set_shader_parameter("cloud_shadow_amount", float(theme.get("clouds", 0.3)))


func set_wind(dir: Vector2, mph: float, clouds := true) -> void:
	var strength := clampf(mph / 15.0, 0.0, 1.2)
	# Clouds drift with the wind (they move faster than the breeze on the
	# ground, so give them a head start).
	var vel := dir.normalized() * (1.5 + mph * 0.35) if dir.length() > 0.01 else Vector2(1.2, 0.5)
	var mats: Array = [terrain_mat, foliage_mat, grass_mat]
	if landscape:
		mats.append_array([landscape.fescue_mat, landscape.flower_mat])
	# Round 58: a shift between shots leaves the clouds alone (their
	# shadows move by time x speed, so a new speed would make them jump).
	for m in mats:
		if m and clouds:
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
