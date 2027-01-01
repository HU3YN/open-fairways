class_name Perf
extends RefCounted
## Keeps the game smooth on laptops and other machines with built-in
## ("integrated") graphics, such as Intel Iris and UHD chips.
##
## 1. Picks the renderer by itself. The full renderer (Forward+) is built for
##    gaming graphics cards; on a built-in chip the lighter OpenGL renderer
##    runs the same scenes much faster. On the first start on such a machine
##    the game writes a small override.cfg next to itself that selects the
##    lighter renderer, and restarts once. Every later start goes straight
##    there. If the folder is later copied to a PC with a gaming card, the
##    game notices, deletes that file and restarts on the full renderer.
##    Start with `--rendering-method forward_plus` (or delete override.cfg)
##    to choose yourself; the game then leaves your choice alone.
## 2. Laptop mode (Perf.laptop): when the lighter renderer is running, a few
##    costs that barely show are trimmed (see game.gd and the world
##    builders), and the 3D picture is drawn at a slightly lower resolution
##    whenever the chip falls behind, then back at full resolution as soon
##    as it keeps up. Menus and text always stay at full resolution.

## True when the game runs in laptop mode.
static var laptop := false
## Round 108: true while a game runs on the Low graphics setting (the
## start menu's quality -1): Balanced's world, drawn at a lower resolution.
static var low := false
## Why (for the log): "lighter renderer", "built-in graphics", "--laptop".
static var reason := ""
## Round 114: the sun's shadow map size the game last set (for the log).
static var shadow_atlas := 0

const OVERRIDE_MARK := "; Written by Open Fairways (laptop mode)."


static func adapter_name() -> String:
	return RenderingServer.get_video_adapter_name()


## Built-in graphics or a software renderer, from the chip's type (full
## renderer only) or its name (any renderer).
static func is_weak_gpu() -> bool:
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		var t := RenderingServer.get_video_adapter_type()
		if t == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU or t == RenderingDevice.DEVICE_TYPE_CPU:
			return true
		if t == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return false
	var n := adapter_name().to_lower()
	# Intel's gaming cards ("Arc A770" and so on) are not built-in chips.
	if n.contains("intel") and not (n.contains("arc") and (n.contains(" a3") or n.contains(" a5") or n.contains(" a7") or n.contains(" b5") or n.contains(" b7"))):
		return true
	for k in ["iris", "uhd graphics", "hd graphics", "radeon(tm) graphics", "radeon graphics", "radeon vega", "vega 8", "vega 6", "vega 3", "llvmpipe", "softpipe", "swiftshader", "microsoft basic render"]:
		if n.contains(k):
			return true
	return false


## A graphics card that is clearly a gaming card (by name).
static func is_gaming_gpu() -> bool:
	var n := adapter_name().to_lower()
	for k in ["geforce", "rtx", "gtx", "quadro", "radeon rx", "radeon pro"]:
		if n.contains(k):
			return true
	return false


static func _override_path() -> String:
	return OS.get_executable_path().get_base_dir().path_join("override.cfg")


## The person (or a script) chose the renderer on the command line.
static func _renderer_chosen() -> bool:
	for a in OS.get_cmdline_args():
		if a.begins_with("--rendering-method") or a.begins_with("--rendering-driver"):
			return true
	return false


## Call first thing at start. Returns true when the game is restarting
## itself on the other renderer (the caller should then stop).
static func pick_renderer(opts: Dictionary) -> bool:
	if OS.has_feature("editor") or opts.has("no-auto-renderer") or _renderer_chosen():
		return false
	var method := RenderingServer.get_current_rendering_method()
	if OS.get_name() == "macOS":
		# Never write into the signed app bundle (macOS would then call the
		# app damaged). Apple chips stay on the full renderer (Metal), in
		# laptop mode; Intel Macs restart on the lighter renderer each time.
		if method != "gl_compatibility" and adapter_name().to_lower().contains("intel"):
			return _restart("gl_compatibility")
		return false
	var path := _override_path()
	if method != "gl_compatibility" and is_weak_gpu():
		# If the folder can't be written, the restart below still picks the
		# lighter renderer for this session.
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(OVERRIDE_MARK + "\n; Delete this file to use the full renderer.\n[rendering]\n\nrenderer/rendering_method=\"gl_compatibility\"\n")
			f.close()
		return _restart("gl_compatibility")
	if method == "gl_compatibility" and is_gaming_gpu() and FileAccess.file_exists(path):
		if FileAccess.get_file_as_string(path).begins_with(OVERRIDE_MARK):
			DirAccess.remove_absolute(path)
			return _restart("forward_plus")
	return false


## Starts the game again on the given renderer, with the same options.
## The new copy has the renderer on its command line, so it never restarts
## again.
static func _restart(method: String) -> bool:
	var args := PackedStringArray(OS.get_cmdline_args())
	args.append_array(PackedStringArray(["--rendering-method", method]))
	var user := OS.get_cmdline_user_args()
	if user.size() > 0:
		args.append("--")
		args.append_array(user)
	return OS.create_process(OS.get_executable_path(), args) > 0


## Decide laptop mode. Call after pick_renderer.
static func detect(opts: Dictionary) -> void:
	laptop = false
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		laptop = true
		reason = "lighter renderer"
	elif is_weak_gpu():
		laptop = true
		reason = "built-in graphics"
	if opts.has("laptop"):
		laptop = true
		reason = "--laptop"
	if opts.has("desktop"):
		laptop = false
		reason = ""
	print("Graphics: %s on %s%s" % [RenderingServer.get_current_rendering_method(), adapter_name(), (" (laptop mode: %s)" % reason) if laptop else ""])


# ---------------------------------------------------------------------------
# Resolution that follows the frame rate (laptop mode only)
# ---------------------------------------------------------------------------

const RES_MIN := 0.7      # never below 70 % of the screen's resolution
const RES_STEP := 0.05
## Frame times (ms) that lower or raise the resolution. Aims for 60 fps.
## Round 11: with vsync on, a frame that keeps up takes 16.7 ms however much
## time is spare, so the old "raise below 14 ms" never fired and the picture
## stayed soft for good after one slow moment. Now the resolution goes back
## up after a few seconds at full speed, and if that step up makes it slow
## again, it waits twice as long before the next try (up to a minute), so it
## settles instead of pumping sharper and softer.
const SLOW_MS := 18.5
const FAST_MS := 17.2

static var _avg_ms := 16.0
static var _hold := 0.0
static var _fast_t := 0.0
static var _raise_wait := 3.0
static var _since_raise := 999.0


## Round 108: the Low setting draws the 3D picture at LOW_MAX of the
## screen's resolution and, like laptop mode, lowers it further (to LOW_MIN)
## while the chip falls behind.
const LOW_MAX := 0.67
const LOW_MIN := 0.5


## The quality a game is built with for the menu's choice (-1 is Low,
## built as Balanced), noting whether it is Low.
static func take_quality(q: int) -> int:
	low = q < 0
	return clampi(q, 0, 2)


## At the start of a game: full resolution, or Low's.
static func start_resolution(vp: Viewport) -> void:
	if vp == null:
		return
	vp.scaling_3d_scale = LOW_MAX if low else 1.0
	_avg_ms = 16.0
	_hold = 2.0
	_fast_t = 0.0
	_raise_wait = 3.0


## Round 114: one line with the picture settings in effect (renderer,
## laptop mode, resolution, edge smoothing, shadow map and the costly
## full-renderer effects), printed at the start of each game.
static func settings_line(vp: Viewport, env: Environment) -> String:
	var s := "Picture: %s%s%s, 3D at %d%%, MSAA %s, FXAA %s, sun shadow map %d" % [RenderingServer.get_current_rendering_method(),
		", laptop mode" if laptop else "", ", Low" if low else "", roundi(vp.scaling_3d_scale * 100.0),
		["off", "2x", "4x", "8x"][vp.msaa_3d], "on" if vp.screen_space_aa != Viewport.SCREEN_SPACE_AA_DISABLED else "off", shadow_atlas]
	if env:
		s += ", SSAO %s, SSIL %s, SDFGI %s, SSR %s, volumetric fog %s, glow %s" % [_on(env.ssao_enabled), _on(env.ssil_enabled), _on(env.sdfgi_enabled),
			_on(env.ssr_enabled), _on(env.volumetric_fog_enabled), _on(env.glow_enabled)]
	return s


static func _on(b: bool) -> String:
	return "on" if b else "off"


## Call once per frame with the frame's real time in seconds.
static func update_resolution(vp: Viewport, dt: float) -> void:
	if not (laptop or low) or vp == null:
		return
	var res_min := LOW_MIN if low else RES_MIN
	var res_max := LOW_MAX if low else 1.0
	var ms := clampf(dt * 1000.0, 1.0, 40.0)   # one long frame (loading) mustn't count much
	_avg_ms = lerpf(_avg_ms, ms, 0.08)
	_since_raise += dt
	_hold -= dt
	if _hold > 0.0:
		return
	var s := vp.scaling_3d_scale
	if _avg_ms > SLOW_MS and s > res_min + 0.001:
		vp.scaling_3d_scale = maxf(res_min, s - RES_STEP)
		_hold = 1.0
		_fast_t = 0.0
		if _since_raise < 4.0:
			_raise_wait = minf(_raise_wait * 2.0, 60.0)
	elif _avg_ms < FAST_MS and s < res_max - 0.001:
		_fast_t += dt
		if _fast_t > _raise_wait:
			vp.scaling_3d_scale = minf(res_max, s + RES_STEP)
			_fast_t = 0.0
			_since_raise = 0.0
			_hold = 1.0
	else:
		_fast_t = 0.0


## Colours that the shaders use as lighting input. The full renderers light
## in linear space, so sRGB palette colours are converted; the laptop renderer
## (Compatibility) lights in sRGB, where the same conversion turns clothes and
## skin too dark.
static func palette_color(c: Color) -> Color:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		return c
	return c.srgb_to_linear()


## Round 12: the laptop (Compatibility) renderer multiplies a mesh's vertex
## colours by the MultiMesh's instance colour even when the MultiMesh has no
## colours, so every spectator (whose shading lives in the vertex colours)
## drew pitch black there. People MultiMeshes now carry colours, all white,
## which changes nothing on the other renderers.
static func white_instances(mm: MultiMesh) -> void:
	for i in mm.instance_count:
		mm.set_instance_color(i, Color.WHITE)


# ---------------------------------------------------------------------------
# Round 114: one-draw stand-ins for far props (Balanced and Low)
# ---------------------------------------------------------------------------
## A prop made of several plain-coloured parts (a golf cart has 13: body,
## seats, roof, wheels...) costs the graphics chip one draw for each part,
## however small it is on screen. Beyond a few dozen metres those parts are
## a handful of pixels, so the prop switches there to a copy of itself made
## of one part: the same triangles, each coloured with its part's colour
## (vertex colours), so it looks the same from that far. Textured,
## see-through, glowing or custom-shaded parts stay separate parts of the
## copy, drawn exactly as before.

static var _proxies := {}      # mesh and materials -> ArrayMesh (or null: not suitable)
## How many stand-ins were added (for tests and the probe).
static var proxies_added := 0


## The one-part copy of the mesh with its materials as drawn, or null.
static func flat_proxy(mi: MeshInstance3D) -> ArrayMesh:
	var mesh := mi.mesh
	if mesh == null:
		return null
	var n := mesh.get_surface_count()
	var mats: Array[Material] = []
	var key := str(mesh.get_rid().get_id())
	for s in n:
		var m := mi.get_active_material(s)
		mats.append(m)
		key += ":" + (str(m.get_rid().get_id()) if m else "0")
	if _proxies.has(key):
		return _proxies[key]
	var out: ArrayMesh = _build_proxy(mesh, mats)
	_proxies[key] = out
	return out


static func _build_proxy(mesh: Mesh, mats: Array[Material]) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var rough := 0.0
	var metal := 0.0
	var weight := 0.0
	var two_sided := false
	var merged := 0
	var kept: Array[int] = []      # parts drawn as they are (textured, glowing...)
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return null
		var arr := mesh.surface_get_arrays(s)
		if arr[Mesh.ARRAY_BONES] != null or arr[Mesh.ARRAY_CUSTOM0] != null or arr[Mesh.ARRAY_CUSTOM1] != null:
			return null
		var m := mats[s] as BaseMaterial3D
		var plain := m != null and not (m.normal_enabled or m.emission_enabled or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
				or m.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or m.detail_enabled or m.uv1_triplanar \
				or m.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or m.grow or m.use_point_size or m.next_pass != null)
		if plain:
			for t in BaseMaterial3D.TEXTURE_MAX:
				if m.get_texture(t as BaseMaterial3D.TextureParam) != null:
					plain = false
					break
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nr = arr[Mesh.ARRAY_NORMAL]
		if not plain or nr == null or (nr as PackedVector3Array).size() != v.size():
			kept.append(s)
			continue
		merged += 1
		var vc = arr[Mesh.ARRAY_COLOR] if m.vertex_color_use_as_albedo else null
		var base := m.albedo_color.srgb_to_linear()
		var first := verts.size()
		verts.append_array(v)
		norms.append_array(nr)
		for i in v.size():
			var c := base
			if vc != null and i < (vc as PackedColorArray).size():
				var vcol: Color = (vc as PackedColorArray)[i]
				if m.vertex_color_is_srgb:
					vcol = vcol.srgb_to_linear()
				c = Color(base.r * vcol.r, base.g * vcol.g, base.b * vcol.b)
			cols.append(c.linear_to_srgb())
		var ix = arr[Mesh.ARRAY_INDEX]
		if ix == null:
			for i in v.size():
				idx.append(first + i)
		else:
			for i in (ix as PackedInt32Array):
				idx.append(first + i)
		var w := float(v.size())
		rough += m.roughness * w
		metal += m.metallic * w
		weight += w
		if m.cull_mode == BaseMaterial3D.CULL_DISABLED:
			two_sided = true
	# Only worth it when at least two draws are saved.
	if merged < 3:
		return null
	var out := ArrayMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = norms
	a[Mesh.ARRAY_COLOR] = cols
	a[Mesh.ARRAY_INDEX] = idx
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.vertex_color_is_srgb = true
	pm.roughness = rough / weight
	pm.metallic = metal / weight
	if two_sided:
		pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	out.surface_set_material(0, pm)
	# The other parts (a textured wall, a glowing lamp) stay as they are.
	for s in kept:
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(s))
		out.surface_set_material(out.get_surface_count() - 1, mats[s])
	return out


## From `dist` metres on, draws mi's one-part copy instead of mi (when it
## has at least min_parts parts and a copy can be made). The copy is a
## child of mi, so it moves with it; it keeps mi's own far limit (and fade).
static func add_far_proxy(mi: MeshInstance3D, dist: float, min_parts := 3) -> void:
	if mi.mesh == null or mi.mesh.get_surface_count() < min_parts:
		return
	if mi.visibility_range_end > 0.0 and mi.visibility_range_end <= dist + 1.0:
		return
	var pm := flat_proxy(mi)
	if pm == null:
		return
	var far := MeshInstance3D.new()
	far.name = "FarProxy"
	far.mesh = pm
	far.cast_shadow = mi.cast_shadow
	far.visibility_range_begin = dist
	far.visibility_range_end = mi.visibility_range_end
	far.visibility_range_end_margin = mi.visibility_range_end_margin
	far.visibility_range_fade_mode = mi.visibility_range_fade_mode
	mi.visibility_range_end = dist
	mi.visibility_range_end_margin = 0.0
	mi.add_child(far)
	proxies_added += 1
