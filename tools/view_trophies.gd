extends SceneTree
# Renders the four trophies (scripts/trophies.gd, assets/trophies.glb) side
# by side to /tmp/trophies.png, and a close-up of each to
# /tmp/trophy_<name>.png, so their shapes and materials can be checked.
#   xvfb-run -a godot --path . --resolution 960x540 --windowed --script tools/view_trophies.gd
var frames := 0
var cam: Camera3D
var vi := 0
var views: Array = []

func _init() -> void:
	var env := Environment.new()
	# A sky gives the silver and gold something to reflect.
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.5, 0.75)
	sm.sky_horizon_color = Color(0.75, 0.8, 0.85)
	sm.ground_bottom_color = Color(0.2, 0.22, 0.18)
	sm.ground_horizon_color = Color(0.55, 0.58, 0.5)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 10.0
	root.add_child(sun)
	var table := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(4.0, 0.05, 2.0)
	table.mesh = bm
	table.position = Vector3(0, -0.025, 0)
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.12, 0.2, 0.14)
	tm.roughness = 0.8
	table.material_override = tm
	root.add_child(table)
	var names := Trophies.names()
	var x := -1.2
	views.append(["trophies", Vector3(0.0, 0.75, 2.6), Vector3(0.0, 0.33, 0.0)])
	for n in names:
		var t := Trophies.make(n)
		t.position = Vector3(x, 0, 0)
		root.add_child(t)
		views.append(["trophy_" + n, Vector3(x + 0.35, 0.55, 1.05), Vector3(x, 0.33, 0.0)])
		x += 0.8
	cam = Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	_set_view()

func _set_view() -> void:
	cam.look_at_from_position(views[vi][1], views[vi][2], Vector3.UP)

func _process(_dt: float) -> bool:
	frames += 1
	if frames % 10 == 0:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("/tmp/%s.png" % views[vi][0])
		vi += 1
		if vi >= views.size():
			return true
		_set_view()
	return false
