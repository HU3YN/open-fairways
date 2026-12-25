extends Node
## One low-resolution reflection for the nearest visible water elevation.
## Layer 20 excludes every water mesh from its own reflection.

const WATER := 1 << 19
var surfaces: Array[MeshInstance3D] = []
var ground: ShaderMaterial
var target := SubViewport.new()
var mirror := Camera3D.new()
var active: MeshInstance3D


func setup(pools: Array[MeshInstance3D], terrain: ShaderMaterial) -> void:
	surfaces = pools
	ground = terrain
	for pool in surfaces:
		pool.layers = WATER
	process_priority = 100
	target.name = "WaterReflection"
	target.gui_disable_input = true
	target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	target.positional_shadow_atlas_size = 0
	add_child(target)
	target.add_child(mirror)


func _select(cam: Camera3D) -> MeshInstance3D:
	var nearest: MeshInstance3D
	var best := 180.0 * 180.0
	var planes := cam.get_frustum()
	for pool in surfaces:
		if not pool.is_visible_in_tree() or cam.global_position.y <= pool.global_position.y + 0.05:
			continue
		var box := pool.global_transform * pool.get_aabb().grow(0.45)
		var distance := cam.global_position.distance_squared_to(cam.global_position.clamp(box.position, box.end))
		if distance >= best:
			continue
		var visible := true
		for plane in planes:
			if plane.is_point_over(box.get_support(-plane.normal)):
				visible = false
				break
		if visible:
			best = distance
			nearest = pool
	return nearest


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var pool := _select(cam) if cam and cam.projection == Camera3D.PROJECTION_PERSPECTIVE else null
	if active != pool:
		if active:
			active.material_override.set_shader_parameter("use_planar", false)
			active.material_override.set_shader_parameter("planar_tex", null)
		active = pool
		if active:
			active.material_override.set_shader_parameter("planar_tex", target.get_texture())
			active.material_override.set_shader_parameter("use_planar", true)
	if not active:
		return
	var size := get_viewport().get_visible_rect().size
	if size.y <= 0.0:
		return
	var width := clampi(int(size.x / 3.0), 160, 640)
	target.size = Vector2i(width, maxi(1, roundi(width * size.y / size.x)))
	# Keep sky and direct light, skip a second postprocessing pass.
	if not mirror.environment and cam.get_world_3d().environment:
		var env := cam.get_world_3d().environment.duplicate() as Environment
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.glow_enabled = false
		env.volumetric_fog_enabled = false
		env.adjustment_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.tonemap_exposure = 1.0
		mirror.environment = env
	var level := active.global_position.y
	ground.set_shader_parameter("reflection_level", level)
	var pose := cam.get_camera_transform()
	pose.origin.y = 2.0 * level - pose.origin.y
	# Reverse the vertical screen axis to retain a right-handed camera.
	pose.basis = Basis(pose.basis.x.bounce(Vector3.UP), -pose.basis.y.bounce(Vector3.UP),
			pose.basis.z.bounce(Vector3.UP))
	mirror.global_transform = pose
	mirror.keep_aspect = cam.keep_aspect
	mirror.set_perspective(cam.fov, cam.near, cam.far)
	# Claude (lakeside integration): the grass and flowers (layer 19, see
	# HoleWorld.PLANT_LAYER) stay out of the mirror too; they barely show in
	# it and were most of its cost.
	mirror.cull_mask = cam.cull_mask & ~WATER & ~HoleWorld.PLANT_LAYER
	target.render_target_update_mode = SubViewport.UPDATE_ONCE
