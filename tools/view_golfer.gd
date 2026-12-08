extends SceneTree
# Renders the golfer to /tmp/golfer_*.png so the model and poses can be checked.
#   xvfb-run godot --path . --script tools/view_golfer.gd                 (T-pose model)
#   xvfb-run godot --path . --script tools/view_golfer.gd -- pose <club>  (swing poses)
var frames := 0
var cam: Camera3D
var vi := 0
var views := []
var golfer: Node3D
var poses := [["address", 0.0, 0.0, 1], ["half", 60.0, 50.0, 1], ["top", 118.0, 120.0, 1], ["impact", 0.0, 0.0, 1], ["finish", -160.0, -75.0, 4]]

func _init() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.68)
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
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.25, 0.42, 0.2)
	ground.material_override = gm
	root.add_child(ground)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "pose":
		golfer = Golfer.new()
		root.add_child(golfer)
		golfer.set_club(int(args[1]) if args.size() > 1 else 6)
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.021
		sm.height = 0.042
		ball.mesh = sm
		root.add_child(ball)
		golfer.set_meta("ball", ball)
		for p in poses:
			views.append([p[0] + "_front", Vector3(0.0, 1.1, 3.6), Vector3(0, 0.9, 0), p])
			views.append([p[0] + "_dtl", Vector3(-3.4, 1.2, 0.6), Vector3(0, 0.9, 0.5), p])
		views.append(["club", Vector3(-0.5, 0.35, 1.1), Vector3(0.0, 0.05, 0.75), poses[0]])
		views.append(["club2", Vector3.ZERO, Vector3.ZERO, poses[0]])
		views.append(["hands", Vector3(-0.9, 1.1, 0.9), Vector3(0.0, 0.8, 0.45), poses[0]])
	else:
		golfer = GolferModel.instantiate()
		root.add_child(golfer)
		views = [
			["front", Vector3(0, 1.0, 3.2), Vector3(0, 0.95, 0)],
			["side", Vector3(3.2, 1.0, 0), Vector3(0, 0.95, 0)],
			["face", Vector3(0.18, 1.66, 0.55), Vector3(0, 1.64, 0)],
			["back", Vector3(-1.5, 1.2, -2.6), Vector3(0, 0.95, 0)],
		]
	cam = Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	_set_view()

func _set_view() -> void:
	var v: Array = views[vi]
	if v.size() > 3:
		var p: Array = v[3]
		golfer.debug_pose(p[1], p[2], p[3])
		(golfer.get_meta("ball") as Node3D).position = golfer.ball_local
	if v[0] == "club":
		var b: Vector3 = golfer.ball_local
		cam.look_at_from_position(b + Vector3(0.4, 0.18, 0.28), b + Vector3(0, 0.03, -0.04), Vector3.UP)
	elif v[0] == "club2":
		var b2: Vector3 = golfer.ball_local
		cam.look_at_from_position(b2 + Vector3(0.0, 0.3, 0.55), b2 + Vector3(0, 0.0, -0.05), Vector3.UP)
	else:
		cam.look_at_from_position(v[1], v[2], Vector3.UP)

func _process(_dt: float) -> bool:
	frames += 1
	if frames % 10 == 0:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("/tmp/golfer_%s.png" % views[vi][0])
		vi += 1
		if vi >= views.size():
			return true
		_set_view()
	return false
