class_name ShotFx
extends Node3D
## Round 85: what you see at contact and where the ball comes down, the way
## television shows it.
##
## At the strike: an iron or wedge off the short grass tears out a divot (a
## few chunks of turf and a fine spray of soil and clippings) and leaves the
## scar behind; from the rough the club flicks up a spray of grass; from a
## bunker it blasts a fan of sand that drifts as dust and leaves a scooped-out
## scar; off a tee a few bits of grass and peg. When the ball comes down: a
## little puff of clippings on the fairway or in the rough, a sand puff and a
## crater in a bunker, a pitch mark on the green, a crown of spray and a ring
## spreading out on water.
##
## Cheap on purpose: nothing exists or runs until a shot. Each burst is one
## small one-shot CPUParticles3D (a single draw call, works on the laptop
## renderer), freed a moment after its last particle lands; the processing
## here switches itself off as soon as nothing is left. Marks are one quad
## each, at most MAX_MARKS a hole, and go with the hole. The whole node is a
## child of the hole's world, so a new hole takes everything with it.

const MAX_MARKS := 14

var terrain: Terrain
var layout: HoleLayout
var quality := 0
var spawned := 0                   # bursts made this hole (for the tests)

var _live: Array = []              # [node, clock time to free it at]
var _clock := 0.0                  # seconds of this node's own processing (pauses with the game)
var _marks: Array = []
var _col := {}                     # surface colours from the course theme

static var _mats := {}             # shared materials, made once per run
static var _meshes := {}
static var _tex := {}
static var _mark_shader: Shader
static var _ring_shader: Shader
static var _warmed := false


func setup(p_theme: Dictionary, p_terrain: Terrain, p_layout: HoleLayout, p_quality: int) -> void:
	terrain = p_terrain
	layout = p_layout
	quality = p_quality
	_col = {
		"sand": p_theme.get("sand", Color(0.88, 0.82, 0.68)),
		"waste": p_theme.get("waste_col", Color(0.78, 0.70, 0.55)),
		"fairway": p_theme.get("fairway", Color(0.37, 0.56, 0.17)),
		"rough": p_theme.get("rough", Color(0.30, 0.42, 0.16)),
		"tip": p_theme.get("grass_tip", Color(0.55, 0.60, 0.28)),
		"green": p_theme.get("green", Color(0.30, 0.56, 0.18)),
	}
	set_process(false)


## Balanced gets three quarters of the particles.
func _n(full: int) -> int:
	return maxi(1, int(round(full * (0.75 if quality == 0 else 1.0))))


func _process(dt: float) -> void:
	_clock += dt
	var i := _live.size() - 1
	while i >= 0:
		var it: Array = _live[i]
		if _clock >= float(it[1]):
			var n = it[0]
			if is_instance_valid(n):
				(n as Node).queue_free()
			_live.remove_at(i)
		i -= 1
	if _live.is_empty():
		set_process(false)


func live_count() -> int:
	return _live.size()


func _keep(n: Node, secs: float) -> void:
	_live.append([n, _clock + secs])
	set_process(true)


# ---------------------------------------------------------------------------
# The strike
# ---------------------------------------------------------------------------

## The club meets the ground. `kind` is the club kind ("wood", "iron",
## "wedge", "putter"), `dir` the shot's line on the ground, `power` 0..1,
## `heavy` 0..1 how fat it was struck (a bigger divot). `marks` false in a
## replay (the scar is already there).
func impact(pos: Vector3, lie: int, kind: String, dir: Vector2, power: float, heavy := 0.0, marks := true) -> void:
	if kind == "putter" or terrain == null:
		return
	var d3 := Vector3(dir.x, 0.0, dir.y).normalized()
	var g := Vector3(pos.x, terrain.height(pos.x, pos.z), pos.z)
	var k := clampf(power, 0.2, 1.0)
	match lie:
		HoleLayout.Surf.SAND, HoleLayout.Surf.WASTE:
			var waste := lie == HoleLayout.Surf.WASTE
			var sc: Color = _col["waste" if waste else "sand"]
			var f := 0.5 if waste else 1.0
			# A fan of sand thrown forward and up, most of it falling back
			# within a couple of metres; a haze drifting off it.
			# (Thrown sand is damp from underneath: a shade darker than the
			# raked top, which is what lets it read against the bunker.)
			_burst(g + d3 * 0.08 + Vector3.UP * 0.03, _n(int(150 * f)), 1.25, (d3 + Vector3.UP * 1.25).normalized(), 30.0,
				1.2, 4.8 * (0.6 + 0.4 * k), 9.8, 0.009, 0.024, [sc * 0.62, sc * 0.72, sc * 0.54], "grain", 2.4)
			_burst(g + d3 * 0.3 + Vector3.UP * 0.15, _n(int(8 * f)), 2.4, (d3 + Vector3.UP).normalized(), 50.0,
				0.4, 1.3, -0.15, 0.25, 0.55, [Color(sc * 0.85, 0.55), Color(sc * 0.9, 0.4)], "dust", 1.2)
			if marks and not waste:
				_mark(g + d3 * 0.12, d3, Vector2(0.22, 0.42), 1)
		HoleLayout.Surf.ROUGH, HoleLayout.Surf.OOB:
			# The club rips through long grass: a spray of blades, a few
			# clumps, light enough to flutter.
			var rc: Color = _col["rough"]
			var tc: Color = _col["tip"]
			_burst(g + d3 * 0.06 + Vector3.UP * 0.05, _n(32), 1.1, (d3 + Vector3.UP * 0.9).normalized(), 45.0,
				1.5, 5.0 * (0.6 + 0.4 * k), 6.0, 0.03, 0.06, [rc, tc, rc * 0.8], "blade", 2.2)
			if kind != "wood":
				_burst(g + d3 * 0.08 + Vector3.UP * 0.03, _n(4), 1.0, (d3 + Vector3.UP * 0.6).normalized(), 25.0,
					2.0, 4.5, 9.8, 0.035, 0.06, [rc * 0.7, Color(0.25, 0.19, 0.12)], "chunk", 0.5)
		HoleLayout.Surf.TEE:
			var fc: Color = _col["fairway"]
			if kind == "wood":
				# Off a peg: a pinch of clippings and splinters, nothing more.
				_burst(g + Vector3.UP * 0.03, _n(8), 0.8, (d3 + Vector3.UP * 0.7).normalized(), 40.0,
					1.0, 3.0, 9.8, 0.008, 0.016, [fc, _col["tip"], Color(0.92, 0.9, 0.84)], "bit", 0.3)
			else:
				_divot(g, d3, k * 0.75, heavy, fc, marks)
		HoleLayout.Surf.GREEN:
			pass
		_:
			var fc2: Color = _col["fairway"]
			if kind == "wood":
				# A fairway wood sweeps it: a brush of clippings.
				_burst(g + d3 * 0.05 + Vector3.UP * 0.02, _n(12), 0.9, (d3 + Vector3.UP * 0.5).normalized(), 35.0,
					1.5, 4.0, 9.8, 0.008, 0.018, [fc2, _col["tip"], Color(0.3, 0.22, 0.14)], "bit", 0.3)
			else:
				_divot(g, d3, k, heavy, fc2, marks)
	spawned += 1


## An iron's divot: a few chunks of turf tumbling forward, a fine spray of
## soil and clippings, and the scar where it came out, just past the ball.
func _divot(g: Vector3, d3: Vector3, k: float, heavy: float, grass: Color, marks: bool) -> void:
	var soil := Color(0.27, 0.19, 0.12)
	var big := 1.0 + 0.6 * heavy
	_burst(g + d3 * 0.12 + Vector3.UP * 0.02, _n(4) + (1 if heavy > 0.3 else 0), 1.2, (d3 + Vector3.UP * 0.55).normalized(), 16.0,
		2.5 * k, 6.5 * k, 9.8, 0.04 * big, 0.075 * big, [grass * 0.85, grass * 0.7, soil * 1.2], "chunk", 0.2)
	_burst(g + d3 * 0.1 + Vector3.UP * 0.02, _n(34), 0.9, (d3 + Vector3.UP * 0.7).normalized(), 36.0,
		1.2, 4.5 * k, 9.8, 0.006, 0.016, [soil, soil * 1.3, grass, _col["tip"]], "bit", 0.6)
	if marks:
		_mark(g + d3 * (0.14 + 0.04 * k), d3, Vector2(0.045, 0.1) * big * (0.75 + 0.25 * k), 0)


# ---------------------------------------------------------------------------
# Landing
# ---------------------------------------------------------------------------

## The ball comes down. `speed` is how fast it hits the ground (m/s, into
## the ground), `vel` its velocity, `first` whether this is the landing
## from the air (the pitch marks and craters only come from that one).
func land(pos: Vector3, surface: int, speed: float, vel: Vector3, first: bool, on_path := false, marks := true) -> void:
	if terrain == null or speed < 3.0:
		return
	var g := Vector3(pos.x, terrain.height(pos.x, pos.z), pos.z)
	var fwd := Vector3(vel.x, 0.0, vel.z)
	var d3 := fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD
	var k := clampf((speed - 3.0) / 15.0, 0.0, 1.0)
	var up := (Vector3.UP * 1.4 + d3 * 0.35).normalized()
	match surface:
		HoleLayout.Surf.SAND, HoleLayout.Surf.WASTE:
			var sc: Color = _col["waste" if surface == HoleLayout.Surf.WASTE else "sand"]
			_burst(g + Vector3.UP * 0.02, _n(int(24 + 36 * k)), 0.9, up, 50.0,
				0.8, 1.5 + 2.5 * k, 9.8, 0.008, 0.02, [sc * 0.62, sc * 0.72, sc * 0.54], "grain", 1.2)
			if k > 0.25:
				_burst(g + Vector3.UP * 0.08, _n(3), 1.8, up, 60.0, 0.2, 0.7, -0.1, 0.15, 0.32,
					[Color(sc, 0.35), Color(sc * 1.05, 0.25)], "dust", 1.0)
			if first and marks and surface == HoleLayout.Surf.SAND:
				_mark(g, d3, Vector2(0.075, 0.09) * (0.8 + 0.4 * k), 2)
		HoleLayout.Surf.GREEN:
			if first and marks and speed > 5.0:
				_mark(g + d3 * 0.01, d3, Vector2(0.032, 0.04) * (0.8 + 0.4 * k), 3)
		HoleLayout.Surf.ROUGH, HoleLayout.Surf.OOB:
			var rc: Color = _col["rough"]
			_burst(g + Vector3.UP * 0.04, _n(int(8 + 12 * k)), 0.9, up, 55.0,
				0.8, 1.2 + 2.5 * k, 6.0, 0.025, 0.05, [rc, _col["tip"], rc * 0.8], "blade", 2.0)
		HoleLayout.Surf.WATER:
			pass
		_:
			if on_path:
				return
			if speed < 5.0:
				return
			var fc: Color = _col["fairway"]
			_burst(g + Vector3.UP * 0.02, _n(int(10 + 14 * k)), 0.75, up, 55.0,
				0.6, 1.0 + 2.0 * k, 9.8, 0.009, 0.02, [Color(0.3, 0.22, 0.14), _col["tip"] * 1.15, Color(0.38, 0.29, 0.19), fc], "bit", 0.8)
	spawned += 1


## Into the water: a crown of spray, a puff of mist and a ring spreading
## across the surface. `surface_y` is the water's height there.
func splash(pos: Vector3, surface_y: float, speed: float) -> void:
	var g := Vector3(pos.x, surface_y, pos.z)
	var k := clampf(speed / 25.0, 0.15, 1.0)
	var wc := Color(0.9, 0.94, 0.96)
	# The crown: drops thrown up and out all round.
	_burst(g + Vector3.UP * 0.02, _n(int(36 + 36 * k)), 1.1, Vector3.UP, 28.0,
		1.5, 2.0 + 3.0 * k, 9.8, 0.012, 0.03, [wc, Color(0.8, 0.88, 0.9), Color(1, 1, 1)], "drop", 0.3)
	# The column straight up the ball's hole, a little taller.
	_burst(g + Vector3.UP * 0.02, _n(int(14 + 16 * k)), 1.2, Vector3.UP, 6.0,
		2.5, 3.0 + 3.0 * k, 9.8, 0.014, 0.034, [wc, Color(1, 1, 1)], "drop", 0.2)
	_burst(g + Vector3.UP * 0.15, _n(int(3 + 5 * k)), 1.4, Vector3.UP, 30.0, 0.4, 1.4, 0.6, 0.18, 0.4 * (0.5 + k),
		[Color(1, 1, 1, 0.5), Color(0.92, 0.96, 1.0, 0.4)], "dust", 0.8)
	# (A little above the surface so the waves don't swallow it.)
	_ring(g + Vector3.UP * 0.04, 0.6 + 1.0 * k, 1.8)
	spawned += 1


# ---------------------------------------------------------------------------
# Building blocks
# ---------------------------------------------------------------------------

## One burst. Sizes in metres; `cols` picks each particle's colour (alpha
## too, for dust); `drag` slows it in the air (light grass and dust more).
func _burst(at: Vector3, amount: int, life: float, dir: Vector3, spread: float, v_min: float, v_max: float,
		grav: float, s_min: float, s_max: float, cols: Array, kind: String, drag: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Fx_" + kind
	p.one_shot = true
	# Sand pours off the club face for a moment; the rest flies off at once.
	p.explosiveness = 0.7 if kind == "grain" else 0.92
	p.randomness = 0.4
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.12 if kind == "dust" else (0.07 if kind == "grain" else 0.03)
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.gravity = Vector3(0.0, -grav, 0.0)
	p.damping_min = drag * 0.6
	p.damping_max = drag
	# Sizes are a little over life size so they read from the playing
	# camera a few metres back (true-size crumbs would be a pixel or two).
	var big := 1.0 if kind == "dust" else 1.6
	p.scale_amount_min = s_min * big
	p.scale_amount_max = s_max * big
	p.angle_min = -180.0
	p.angle_max = 180.0
	if kind != "dust":
		p.angular_velocity_min = -540.0 if kind != "blade" else -900.0
		p.angular_velocity_max = 540.0 if kind != "blade" else 900.0
	p.scale_amount_curve = _scale_curve(kind)
	if kind != "dust":
		# Opaque (darker shades are made by scaling a colour, alpha too, and
		# the cut-out would shrink), and a touch darker than the lawn: bits
		# in the air face the camera full on and catch all the sun.
		var dk := 1.0 if kind == "drop" else 0.72
		cols = cols.map(func(c: Color): return Color(c * dk, 1.0))
	var gi := Gradient.new()
	gi.offsets = PackedFloat32Array([0.0, 1.0])
	gi.colors = PackedColorArray([cols[0], cols[cols.size() - 1]])
	for i in range(1, cols.size() - 1):
		gi.add_point(float(i) / float(cols.size() - 1), cols[i])
	gi.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	p.color_initial_ramp = gi
	if kind == "dust":
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
		fade.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.0)])
		p.color_ramp = fade
	p.mesh = _mesh(kind)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = at
	p.emitting = true
	_keep(p, life + 0.4)
	return p


## Each kind keeps its size, then shrinks away at the end of its life (bits
## falling into the grass, sand settling, dust thinning out).
func _scale_curve(kind: String) -> Curve:
	var key := "curve_" + kind
	if _meshes.has(key):
		return _meshes[key]
	var c := Curve.new()
	if kind == "dust":
		c.add_point(Vector2(0.0, 0.45))
		c.add_point(Vector2(1.0, 1.0))
	else:
		c.add_point(Vector2(0.0, 1.0))
		c.add_point(Vector2(0.7, 1.0))
		c.add_point(Vector2(1.0, 0.0))
	_meshes[key] = c
	return c


func _mesh(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var q := QuadMesh.new()
	match kind:
		"blade":
			q.size = Vector2(0.22, 1.0)
		"chunk":
			q.size = Vector2(1.0, 0.7)
		_:
			q.size = Vector2(1.0, 1.0)
	q.material = _material(kind)
	_meshes[kind] = q
	return q


func _material(kind: String) -> Material:
	var key := "dust" if kind == "dust" else ("drop" if kind == "drop" else "solid")
	if _mats.has(key):
		return _mats[key]
	var mat: Material
	if key == "dust":
		var m := StandardMaterial3D.new()
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true      # each particle's size comes from its scale
		m.vertex_color_use_as_albedo = true
		# The colours are written as seen (sRGB); the full renderer lights in
		# linear space, the laptop one takes them as they are.
		m.vertex_color_is_srgb = RenderingServer.get_current_rendering_method() != "gl_compatibility"
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.9
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = _blob_tex(true)
		# Unshaded: a lit card goes dark against the sun, and a haze of fine
		# sand or spray scatters light rather than shading.
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat = m
	else:
		# Ragged little cut-outs (no blending, so no sorting), lit like the
		# ground they came from (shaders/shot_bits.gdshader).
		var sm := ShaderMaterial.new()
		sm.shader = load("res://shaders/shot_bits.gdshader")
		sm.set_shader_parameter("shape", _blob_tex(false))
		sm.set_shader_parameter("gloss", 1.0 if key == "drop" else 0.0)
		mat = sm
	_mats[key] = mat
	return mat


## A small texture made once: a ragged blob for bits and chunks (cut out at
## half alpha), or a soft round puff for dust.
func _blob_tex(soft: bool) -> Texture2D:
	var key := "soft" if soft else "ragged"
	if _tex.has(key):
		return _tex[key]
	var n := 32
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 85
	var wob := PackedFloat32Array()
	for i in 8:
		wob.append(rng.randf_range(0.7, 1.0))
	for y in n:
		for x in n:
			var v := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5) / (n * 0.5)
			var r := v.length()
			var a := 0.0
			if soft:
				a = clampf(1.0 - r, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a)
			else:
				var ang := fposmod(atan2(v.y, v.x) / TAU * 8.0, 8.0)
				var i0 := int(ang) % 8
				var edge := lerpf(wob[i0], wob[(i0 + 1) % 8], ang - floorf(ang))
				a = clampf((edge - r) * 6.0 + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex[key] = t
	return t


## A mark left on the ground, one quad lying on the slope: 0 a divot scar,
## 1 a bunker shot's scooped-out scar, 2 a plugged crater in the sand, 3 a
## pitch mark on the green. `half` = half width, half length (m).
func _mark(at: Vector3, d3: Vector3, half: Vector2, kind: int) -> void:
	if terrain == null:
		return
	var n := terrain.normal(at.x, at.z)
	var fwd := (d3 - n * d3.dot(n)).normalized()
	if fwd.length_squared() < 0.5:
		fwd = Vector3.FORWARD
	var side := n.cross(fwd).normalized()
	var mi := MeshInstance3D.new()
	mi.name = "FxMark"
	mi.mesh = _mark_mesh()
	mi.material_override = _mark_mat(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var h := terrain.height(at.x, at.z)
	mi.global_transform = Transform3D(Basis(side * half.x * 2.0, n, fwd * half.y * 2.0), Vector3(at.x, h, at.z) + n * 0.006)
	_marks.append(mi)
	while _marks.size() > MAX_MARKS:
		var old = _marks.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()


func mark_count() -> int:
	return _marks.size()


func _mark_mesh() -> Mesh:
	if _meshes.has("mark"):
		return _meshes["mark"]
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.orientation = PlaneMesh.FACE_Y
	_meshes["mark"] = q
	return q


func _mark_mat(kind: int) -> Material:
	var key := "mark%d_%s" % [kind, str(_col["sand"])]
	if _mats.has(key):
		return _mats[key]
	if _mark_shader == null:
		_mark_shader = load("res://shaders/shot_mark.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _mark_shader
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("sand_col", _col["sand"])
	m.set_shader_parameter("grass_col", _col["green"] if kind == 3 else _col["fairway"])
	_mats[key] = m
	return m


## A ring spreading out over the water and fading.
func _ring(at: Vector3, radius: float, life: float) -> void:
	if _ring_shader == null:
		_ring_shader = load("res://shaders/shot_mark.gdshader")
	var mi := MeshInstance3D.new()
	mi.name = "FxRing"
	mi.mesh = _mark_mesh()
	var m := ShaderMaterial.new()
	m.shader = _ring_shader
	m.set_shader_parameter("kind", 4)
	m.set_shader_parameter("age", 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = at
	mi.scale = Vector3(radius * 2.0, 1.0, radius * 2.0)
	var tw := mi.create_tween()
	tw.tween_method(func(a: float): m.set_shader_parameter("age", a), 0.0, 1.0, life)
	_keep(mi, life + 0.1)


## The first shot of the session would otherwise compile these materials
## the moment the club hits. Shows each one once, far too small to see,
## right in front of the camera, while the hole is being set up.
func prewarm(cam: Camera3D) -> void:
	if _warmed or cam == null:
		return
	_warmed = true
	var at := cam.global_position - cam.global_transform.basis.z * 1.5
	for kind in ["bit", "dust", "drop"]:
		var p := _burst(at, 1, 0.2, Vector3.UP, 0.0, 0.0, 0.0, 0.0, 0.0005, 0.0005, [Color.WHITE], kind, 0.0)
		p.name = "FxWarm"
	var mi := MeshInstance3D.new()
	mi.mesh = _mark_mesh()
	mi.material_override = _mark_mat(0)
	add_child(mi)
	mi.global_position = at
	mi.scale = Vector3.ONE * 0.0005
	_keep(mi, 0.3)
