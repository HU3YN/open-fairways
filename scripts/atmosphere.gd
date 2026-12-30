class_name Atmosphere
extends Node3D
## The moving parts of the sky, made by WorldEnv:
## - the cloud layer you see, on a big dome that follows the camera, so the
##   clouds can drift with the wind (the sky shader itself must not use
##   TIME, or its lighting cubemap would be redrawn every frame);
## - dust and pollen glinting in the sunlight around the camera (High and
##   Ultra only);
## - the sun and wind for the water shader (sun glints, wind ripples), sent
##   to whichever HoleWorld is in the scene, whenever one is added.
## - round 98: rain falling round the camera in light rain (one mesh of thin
##   streaks moved by its shader, so it costs one draw and no simulation).
## Quality: the dome is on every level (Balanced draws plain clouds, High
## and Ultra add lit edges and self-shading); motes: High 50, Ultra 110.
## Rain streaks: Balanced 420, High 1400, Ultra 2200.

const DOME_R := 5200.0
## How fast the visible clouds drift, relative to their shadows' speed
## measured in the same noise units. Below 1 so they sail slowly.
const DRIFT_SCALE := 0.4
const SHADOW_SCALE := 0.0028   # cloud_shadow.gdshaderinc cloud_shadow_scale

static var _dome_mesh: ArrayMesh

var wenv: WorldEnv
var quality := 1
var theme: Dictionary
var dome: MeshInstance3D
var cloud_mat: ShaderMaterial
var motes: GPUParticles3D
var mote_mat: ShaderMaterial
var world_ref: WeakRef
var rain: MeshInstance3D       # round 98
var rain_mat: ShaderMaterial
const RAIN_STREAKS := [420, 1400, 2200]
static var _rain_meshes := {}
var _last_wind := Vector3(INF, 0, 0)
var _sun_dir := Vector3.UP
var _sun_light := Vector3.ONE


func setup(p_env: WorldEnv, p_theme: Dictionary, p_quality: int) -> void:
	wenv = p_env
	theme = p_theme
	quality = p_quality
	_sun_dir = wenv.sun.transform.basis.z.normalized()
	var sc: Color = theme["sun_col"]
	var se := float(theme["sun_energy"])
	_sun_light = Vector3(sc.r, sc.g, sc.b) * se
	_build_dome()
	if float(theme.get("wet", 0.0)) > 0.0:
		_build_rain()
	# Round 80: a hole found before setup got the default sun; give it this one.
	var w: HoleWorld = world_ref.get_ref() if world_ref else null
	if w and is_instance_valid(w):
		_attach_world(w)
	# Round 8: the floating sun motes read as bugs, so they're off.


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	# A hole may already be in the scene (the start menu and the test
	# renders build the hole before the sky).
	_find_world(get_tree().root, 0)


func _on_node_added(n: Node) -> void:
	if n is HoleWorld:
		_attach_world(n)


func _find_world(n: Node, depth: int) -> void:
	if depth > 4:
		return
	for c in n.get_children():
		if c is HoleWorld:
			_attach_world(c)
		elif c.get_child_count() > 0 and not (c is Atmosphere):
			_find_world(c, depth + 1)


func _attach_world(w: HoleWorld) -> void:
	world_ref = weakref(w)
	_last_wind = Vector3(INF, 0, 0)
	for m in w.water_mats:
		m.set_shader_parameter("sun_dir", _sun_dir)
		m.set_shader_parameter("sun_light", _sun_light)
		m.set_shader_parameter("cloud_shadow_tex", Textures.cloud_tex)
		m.set_shader_parameter("cloud_shadow_amount", float(w.theme.get("clouds", 0.3)))
		m.set_shader_parameter("sparkle_detail", quality)
	# Round 80: leaves, blades and petals glow when you look toward the sun
	# (light through them), and crown undersides catch the grass's bounce.
	var plant_mats: Array = [w.foliage_mat, w.grass_mat]
	if w.landscape:
		plant_mats.append_array([w.landscape.fescue_mat, w.landscape.flower_mat])
	for m in plant_mats:
		if m:
			m.set_shader_parameter("sun_dir", _sun_dir)
	if w.foliage_mat:
		w.foliage_mat.set_shader_parameter("sun_light", _sun_light)
	# Round 101: raindrop rings on the water in light rain (High, Ultra).
	var rings := wenv.rain_fx if wenv else 0.0
	for m in w.water_mats:
		m.set_shader_parameter("rain_rings", rings)
	# Round 91: dew on the turf and blades in the morning (High, Ultra).
	var dew := 1.0 if wenv and wenv.photo > 0 and wenv.light == 1 else 0.0
	for m in [w.terrain_mat, w.grass_mat]:
		if m:
			m.set_shader_parameter("dew", dew)
	# Round 98: the cloud shadows on the ground follow the weather (big
	# sailing shadows under scattered cloud, only a faint unevenness under
	# an overcast deck). Clear leaves the course's own.
	if theme.has("cloud_ground"):
		var cg := float(theme["cloud_ground"])
		var cmats: Array = [w.terrain_mat, w.foliage_mat, w.grass_mat]
		cmats.append_array(w.water_mats)
		if w.landscape:
			cmats.append_array([w.landscape.fescue_mat, w.landscape.flower_mat])
		for m in cmats:
			if m:
				m.set_shader_parameter("cloud_shadow_amount", cg)


# ---------------------------------------------------------------------------
# Clouds
# ---------------------------------------------------------------------------

func _build_dome() -> void:
	if _dome_mesh == null:
		_dome_mesh = _make_dome()
	cloud_mat = ShaderMaterial.new()
	cloud_mat.shader = load("res://shaders/clouds.gdshader")
	# Draw before every other see-through thing (the ball's trail, the aim
	# line, splashes), so the clouds never cover them.
	cloud_mat.render_priority = -100
	var h: Color = theme["horizon"]
	cloud_mat.set_shader_parameter("horizon_col", h)
	cloud_mat.set_shader_parameter("cloud_cover", float(theme["clouds"]))
	cloud_mat.set_shader_parameter("cloud_noise", Textures.cloud_tex)
	var ct: Color = theme["cloud_tint"]
	var cs: Color = theme["cloud_shade"]
	cloud_mat.set_shader_parameter("cloud_tint", Vector3(ct.r, ct.g, ct.b))
	cloud_mat.set_shader_parameter("cloud_shade", Vector3(cs.r, cs.g, cs.b))
	cloud_mat.set_shader_parameter("sun_dir", _sun_dir)
	cloud_mat.set_shader_parameter("sun_col", _sun_light / maxf(_sun_light.x, 0.001))
	cloud_mat.set_shader_parameter("detail", 1 if quality >= 1 else 0)
	if float(theme.get("overcast", 0.0)) > 0.0:
		cloud_mat.set_shader_parameter("overcast", float(theme["overcast"]))
		if wenv and wenv.photo > 0:
			# Round 101: the photographic deck's rolls (High, Ultra).
			cloud_mat.set_shader_parameter("deck_photo", 2 if float(theme.get("wet", 0.0)) > 0.0 else 1)
	_set_drift(Vector2(1.2, 0.5))
	dome = MeshInstance3D.new()
	dome.name = "CloudDome"
	dome.mesh = _dome_mesh
	dome.material_override = cloud_mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	dome.sorting_offset = -100000.0
	dome.extra_cull_margin = 16384.0
	dome.top_level = true
	add_child(dome)


func _set_drift(vel: Vector2) -> void:
	cloud_mat.set_shader_parameter("drift", vel * SHADOW_SCALE * DRIFT_SCALE)


## A dome of triangles around the origin, from just below the horizon to
## straight up. The shader works out the view direction itself, so only
## its shape matters.
static func _make_dome() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 48
	var rings := 16
	var rows: Array = []
	for r in rings + 1:
		var el := lerpf(-0.04, PI * 0.5, pow(float(r) / rings, 1.3))
		var row: Array = []
		for s in seg + 1:
			var az := TAU * float(s) / seg
			row.append(Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az)) * DOME_R)
		rows.append(row)
	for r in rings:
		for s in seg:
			var a: Vector3 = rows[r][s]
			var b: Vector3 = rows[r][s + 1]
			var c: Vector3 = rows[r + 1][s]
			var d: Vector3 = rows[r + 1][s + 1]
			for v in [a, c, b, b, c, d]:
				st.set_normal(-(v as Vector3).normalized())
				st.add_vertex(v)
	return st.commit()


# ---------------------------------------------------------------------------
# Rain (round 98)
# ---------------------------------------------------------------------------

## Thin streaks in a box round the camera. Each streak is a quad whose
## corners carry the same random spot (vertex colour); the shader moves
## the spot down and with the wind over time and wraps it into the box
## round the camera, so the rain is always there wherever the camera goes
## (cuts included) with nothing to update on the CPU. Hills, trees and
## people in front hide it through the depth test.
func _build_rain() -> void:
	var n: int = RAIN_STREAKS[clampi(quality, 0, 2)]
	if not _rain_meshes.has(n):
		_rain_meshes[n] = _make_rain_mesh(n)
	rain_mat = ShaderMaterial.new()
	rain_mat.shader = load("res://shaders/rain.gdshader")
	var hz: Color = theme["horizon"]
	rain_mat.set_shader_parameter("rain_col", Vector3(hz.r, hz.g, hz.b))
	# Fewer, so each one is a little more visible on the lighter level.
	rain_mat.set_shader_parameter("opacity", 0.42 if quality <= 0 else 0.32)
	if wenv and wenv.photo > 0:
		# Round 101 (High, Ultra): fine, a little longer streaks (a camera's
		# shutter blurs a falling drop into a line), fainter each, kept off
		# the lens, a shade darker than the bright horizon so they read
		# against the sky without glowing in front of the trees.
		rain_mat.set_shader_parameter("rain_col", Vector3(hz.r, hz.g, hz.b) * 0.9)
		rain_mat.set_shader_parameter("opacity", 0.24)
		rain_mat.set_shader_parameter("streak_len", 0.95)
		rain_mat.set_shader_parameter("streak_w", 0.006)
		rain_mat.set_shader_parameter("near_fade", Vector2(1.6, 4.0))
	rain = MeshInstance3D.new()
	rain.name = "Rain"
	rain.mesh = _rain_meshes[n]
	rain.material_override = rain_mat
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	rain.top_level = true
	# The shader places the streaks round the camera: never cull the mesh.
	rain.custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	add_child(rain)


static func _make_rain_mesh(n: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9811
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	verts.resize(n * 4)
	cols.resize(n * 4)
	uvs.resize(n * 4)
	idx.resize(n * 6)
	var corners := [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]
	for i in n:
		var c := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		for k in 4:
			verts[i * 4 + k] = Vector3.ZERO
			cols[i * 4 + k] = c
			uvs[i * 4 + k] = corners[k]
		var b := i * 4
		var j := i * 6
		idx[j] = b
		idx[j + 1] = b + 1
		idx[j + 2] = b + 2
		idx[j + 3] = b
		idx[j + 4] = b + 2
		idx[j + 5] = b + 3
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# ---------------------------------------------------------------------------
# Dust and pollen in the sunlight
# ---------------------------------------------------------------------------

func _build_motes() -> void:
	motes = GPUParticles3D.new()
	motes.name = "Motes"
	motes.amount = 110 if quality >= 2 else 50
	motes.lifetime = 9.0
	motes.preprocess = 9.0
	motes.local_coords = false
	motes.top_level = true
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	motes.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 40, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(13.0, 4.0, 13.0)
	pm.direction = Vector3(1, 0.15, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.22
	pm.gravity = Vector3(0, -0.015, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.35
	pm.turbulence_noise_scale = 6.0
	pm.turbulence_noise_speed_random = 0.4
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.06
	pm.scale_min = 0.025
	pm.scale_max = 0.06
	# Fade in and out over each mote's life.
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.2, Color(1, 1, 1, 1))
	g.add_point(0.8, Color(1, 1, 1, 1))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	motes.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	mote_mat = ShaderMaterial.new()
	mote_mat.shader = load("res://shaders/motes.gdshader")
	mote_mat.set_shader_parameter("sun_dir", _sun_dir)
	mote_mat.set_shader_parameter("sun_col", _sun_light / maxf(_sun_light.x, 0.001))
	mote_mat.set_shader_parameter("strength", 1.6 if int(wenv.light) == 2 else 1.0)
	quad.material = mote_mat
	motes.draw_pass_1 = quad
	add_child(motes)


# ---------------------------------------------------------------------------
# Every frame
# ---------------------------------------------------------------------------

func _process(_dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		var cp := cam.global_position
		dome.global_position = cp
		# Keep the dome inside the camera's far plane.
		var s := minf(1.0, cam.far * 0.92 / DOME_R)
		dome.scale = Vector3.ONE * s
		if motes:
			motes.global_position = cp - cam.global_basis.z * 9.0
	var w: HoleWorld = world_ref.get_ref() if world_ref else null
	if w == null or not is_instance_valid(w):
		return
	if w.terrain_mat:
		var v = w.terrain_mat.get_shader_parameter("cloud_shadow_vel")
		if v is Vector2:
			_set_drift(v)
			for m in w.water_mats:
				m.set_shader_parameter("cloud_shadow_vel", v)
	if w.foliage_mat:
		var wd = w.foliage_mat.get_shader_parameter("wind_dir")
		var ws = w.foliage_mat.get_shader_parameter("wind_strength")
		if wd is Vector2 and (ws is float or ws is int):
			var key := Vector3(wd.x, wd.y, float(ws))
			if key != _last_wind:
				_last_wind = key
				for m in w.water_mats:
					m.set_shader_parameter("wind_dir", wd)
					m.set_shader_parameter("wind_strength", float(ws))
				if rain_mat:
					# Round 98: the rain slants with the wind (ws is about
					# mph / 15; a drop drifts at most of the wind's speed).
					var wmps := float(ws) * 15.0 * 0.447 * 0.7
					rain_mat.set_shader_parameter("wind", Vector2(wd.x, wd.y).normalized() * wmps)
				if motes:
					var pm := motes.process_material as ParticleProcessMaterial
					pm.direction = Vector3(wd.x, 0.12, wd.y)
					pm.initial_velocity_max = 0.15 + float(ws) * 0.5
