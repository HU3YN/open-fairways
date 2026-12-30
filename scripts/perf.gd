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
