extends SceneTree
## Run with a windowed renderer. See notes/ART_NOTES.md.
var frames := 0
var world: HoleWorld
var level := 0
var output := ""


func _init() -> void:
	call_deferred("_build")


func _build() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not DirAccess.dir_exists_absolute(args[1]):
		push_error("Supply quality 0..2 and an existing output directory")
		quit(1)
		return
	level = clampi(int(args[0]), 0, 2)
	output = args[1]
	Perf.laptop = RenderingServer.get_current_rendering_method() == "gl_compatibility"
	# Keep software-rendered smoke tests tractable without changing game presets.
	if "llvmpipe" in RenderingServer.get_video_adapter_name().to_lower():
		RenderingServer.directional_shadow_atlas_set_size(1024, true)
	var layout: HoleLayout
	for hole in 18:
		layout = HoleLayout.new(1, hole)
		if layout.pond_count > 0:
			break
	if layout.pond_count == 0:
		push_error("No pond in course 1")
		quit(1)
		return
	var lighting := WorldEnv.create(layout.theme, level, 0)
	if "llvmpipe" in RenderingServer.get_video_adapter_name().to_lower():
		lighting.env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	root.add_child(lighting)
	world = HoleWorld.create(layout, level)
	root.add_child(world)
	var cam := Camera3D.new()
	root.add_child(cam)
	var e: Vector4 = layout.pond_e[0]
	var y := layout.pond_level[layout.pond_id[0]]
	cam.fov = 54
	cam.far = 4800
	cam.look_at_from_position(Vector3(e.x, y + 1.4, e.y + e.w * 0.68),
			Vector3(e.x, y + 0.45, e.y - e.w), Vector3.UP)
	var env := lighting.env
	var full := RenderingServer.get_current_rendering_method() == "forward_plus"
	if env.tonemap_mode != Environment.TONE_MAPPER_ACES or not env.glow_enabled \
			or env.ssao_enabled != (full and level >= 1) \
			or env.volumetric_fog_enabled != (full and level == 2):
		push_error("Unexpected lighting options")
		quit(1)
		return
	frames = 1


func _process(_dt: float) -> bool:
	if frames == 0:
		return false
	frames += 1
	if frames < 6:
		return false
	var mirrors := 0
	for mat in world.water_mats:
		if mat.get_shader_parameter("use_caustics") != (level >= 1 and not Perf.laptop):
			push_error("Unexpected caustic setting")
			quit(1)
			return false
		if mat.get_shader_parameter("use_planar"):
			mirrors += 1
			var tex := mat.get_shader_parameter("planar_tex") as Texture2D
			if not tex or tex.get_width() > 640 or tex.get_image().save_png(output.path_join("mirror.png")) != OK:
				push_error("Invalid reflection buffer")
				quit(1)
				return false
	var expected := int(level == 2 and RenderingServer.get_current_rendering_method() == "forward_plus")
	if mirrors != expected or root.get_texture().get_image().save_png(output.path_join("course.png")) != OK:
		push_error("Unexpected reflection count or failed capture")
		quit(1)
		return false
	print("PASS pond quality ", level, " reflections ", mirrors)
	quit()
	return false
