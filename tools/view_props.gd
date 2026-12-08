extends SceneTree
# Renders the course props from assets/props.glb (via scripts/props.gd) to
# /tmp/props_*.png so their shape, size and materials can be checked.
#   xvfb-run -a godot --path . --resolution 960x540 --windowed --script tools/view_props.gd
var frames := 0
var cam: Camera3D
var vi := 0
# Each view: [file name, camera position, point the camera looks at, fov].
var views := [
	["overview", Vector3(0.2, 1.6, 4.2), Vector3(0.2, 0.5, 0.0), 45.0],
	["tee", Vector3(-1.7, 0.35, 1.0), Vector3(-1.7, 0.05, 0.0), 40.0],
	["cup", Vector3(1.6, 0.55, 1.0), Vector3(1.6, 0.0, 0.0), 30.0],
	["cup_low", Vector3(1.6, 0.3, 1.6), Vector3(1.6, 0.25, 0.0), 40.0],
	["bench", Vector3(0.6, 1.6, 1.4), Vector3(-0.1, 0.45, -1.1), 45.0],
	["far", Vector3(1.6, 1.7, 120.0), Vector3(1.6, 1.2, 0.0), 30.0],
	["mid", Vector3(1.0, 1.7, 30.0), Vector3(1.0, 1.0, 0.0), 30.0],
]

func _init() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.6, 0.7, 0.8)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.72)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 20.0
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(300, 300)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.2, 0.42, 0.14)
	gm.roughness = 0.9
	ground.material_override = gm
	root.add_child(ground)

	# Lay the props out in a row along X.
	var items: Array = [
		[Props.tee_marker(Color(0.85, 0.08, 0.06)), Vector3(-2.0, 0, 0)],
		[Props.tee_marker(Color(0.93, 0.93, 0.9)), Vector3(-1.7, 0, 0)],
		[Props.tee_marker(Color(0.1, 0.25, 0.7)), Vector3(-1.4, 0, 0)],
		[Props.yardage_marker(150), Vector3(-0.9, 0, 0.3)],
		[Props.yardage_marker(200), Vector3(-0.55, 0, 0.3)],
		[Props.cup(), Vector3(1.6, 0, 0)],
		[Props.flagstick(), Vector3(1.6, 0, 0)],
		[Props.cup(Color(0.2, 0.42, 0.14), false), Vector3(1.85, 0, 0.25)],
		[Props.bench(), Vector3(-0.2, 0, -1.2)],
		[Props.ball_washer(), Vector3(0.9, 0, -0.9)],
		[Props.sprinkler(), Vector3(0.9, 0, 0.5)],
	]
	for it in items:
		var n: Node3D = it[0]
		n.position = it[1]
		root.add_child(n)
	# A white flag on the pin, hung between the clips, like the game's cloth.
	var cloth := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.5, Props.FLAG_TOP - Props.FLAG_BOTTOM)
	cloth.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.85, 0.12, 0.1)
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.material_override = fm
	cloth.position = Vector3(1.6 + 0.25, (Props.FLAG_TOP + Props.FLAG_BOTTOM) * 0.5, 0.0)
	root.add_child(cloth)

	cam = Camera3D.new()
	root.add_child(cam)
	_set_view()

func _set_view() -> void:
	var v: Array = views[vi]
	cam.fov = v[3]
	cam.look_at_from_position(v[1], v[2], Vector3.UP)

func _process(_dt: float) -> bool:
	frames += 1
	if frames % 10 == 0:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("/tmp/props_%s.png" % views[vi][0])
		vi += 1
		if vi >= views.size():
			return true
		_set_view()
	return false
