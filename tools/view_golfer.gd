extends SceneTree
# Renders the golfer to /tmp/golfer_*.png so the model and poses can be checked.
#   xvfb-run godot --path . --script tools/view_golfer.gd                 (T-pose model)
#   xvfb-run godot --path . --script tools/view_golfer.gd -- pose <club>  (swing poses)
#   xvfb-run godot --path . --script tools/view_golfer.gd -- seq <club> [front|dtl]
#       Plays a whole shot (idle at address, backswing, downswing, finish,
#       relax) with a fixed clock and saves frames /tmp/golfer_seq_NN.png.
#       It also prints the biggest jump of any bone between two frames, which
#       shows up any "snap" between swing phases.
var frames := 0
var cam: Camera3D
var vi := 0
var views := []
var golfer: Node3D
# name, arm angle, wrist angle, phase (1 back, 2 down, 4 finish), seconds to run on
var poses := [["address", 0.0, 0.0, 1], ["half", 60.0, 50.0, 1], ["top", 118.0, 120.0, 1],
	["down", 55.0, 110.0, 2], ["impact", 0.0, 0.0, 2], ["finish", -160.0, -75.0, 4],
	["relax", -160.0, -75.0, 4, 3.5]]

# Sequence mode.
var seq := false
var seq_shots := []   # [time, label]
var seq_i := 0
var seq_time := 0.0
var seq_events := []  # [time, callable]
var seq_power := 0.0
var last_pos := PackedVector3Array()
var worst := []
var _only: PackedStringArray = []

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
	if args.size() > 0 and (args[0] == "pose" or args[0] == "seq"):
		golfer = Golfer.new()
		root.add_child(golfer)
		golfer.set_club(int(args[1]) if args.size() > 1 else 6)
		if OS.get_environment("HTL") != "":
			golfer.HAND_TWIST_L = float(OS.get_environment("HTL"))
			golfer.HAND_TWIST_R = float(OS.get_environment("HTR"))
			golfer.HAND_BLEND = float(OS.get_environment("HB"))
		if OS.get_environment("ONLY") != "":
			_only = OS.get_environment("ONLY").split(",")
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.021
		sm.height = 0.042
		ball.mesh = sm
		root.add_child(ball)
		ball.position = golfer.ball_local
		golfer.set_meta("ball", ball)
	if args.size() > 0 and args[0] == "pose":
		for p in poses:
			views.append([p[0] + "_front", Vector3(0.0, 1.1, 3.6), Vector3(0, 0.9, 0), p])
			views.append([p[0] + "_dtl", Vector3(-3.4, 1.2, 0.6), Vector3(0, 0.9, 0.5), p])
		views.append(["club", Vector3(-0.5, 0.35, 1.1), Vector3(0.0, 0.05, 0.75), poses[0]])
		views.append(["club2", Vector3.ZERO, Vector3.ZERO, poses[0]])
		views.append(["hands", Vector3(-0.9, 1.1, 0.9), Vector3(0.0, 0.8, 0.45), poses[0]])
		views.append(["impact_hands", Vector3(0.55, 0.95, 1.55), Vector3(0.05, 0.72, 0.4), poses[4]])
		views.append(["finish_foot", Vector3(0.35, 0.3, 0.9), Vector3(-0.16, 0.1, 0.0), poses[5]])
		# Round 8: close views of the hands through the backswing.
		views.append(["half_hands_dtl", Vector3(-1.3, 1.25, 0.2), Vector3(0.0, 1.0, 0.3), poses[1]])
		views.append(["top_hands_dtl", Vector3(-1.3, 1.6, 0.0), Vector3(0.0, 1.45, 0.1), poses[2]])
		views.append(["top_hands_back", Vector3(0.4, 1.7, -1.2), Vector3(0.0, 1.45, 0.1), poses[2]])
		views.append(["top_hands_front", Vector3(0.0, 1.5, 1.4), Vector3(0.0, 1.45, 0.0), poses[2]])
		views.append(["half_hands_front", Vector3(0.0, 1.1, 1.5), Vector3(0.0, 1.0, 0.0), poses[1]])
		views.append(["face_pose", Vector3(0.3, 0.75, 0.95), Vector3(0.0, 1.42, 0.3), poses[0]])
	if not _only.is_empty():
		views = views.filter(func(v): return v[0] in _only)
	elif args.size() > 0 and args[0] == "seq":
		seq = true
		golfer.frozen = true
		golfer.address()
		var dtl := args.size() > 2 and args[2] == "dtl"
		var cpos := Vector3(-3.4, 1.2, 0.6) if dtl else Vector3(0.0, 1.1, 3.6)
		var ctgt := Vector3(0, 0.9, 0.5) if dtl else Vector3(0, 0.9, 0)
		views = [["seq", cpos, ctgt]]
		# The shot: 6 s of idle, a 1.1 s backswing, a short pause at the top,
		# then the downswing and 4 s of finish.
		seq_events = [[6.0, "back"], [7.4, "down"]]
		# Round 79: STRIKE=-1..1 plays a mishit or a pure strike (how long the
		# finish is held, the head drop), and the frames run on to 13 s to
		# show him settle after relaxing.
		if OS.get_environment("STRIKE") != "":
			seq_events.append([7.66, "strike"])
		for tt in [0.0, 1.2, 1.6, 2.0, 3.6, 4.2, 4.8, 6.3, 6.8, 7.2, 7.52, 7.6, 7.66, 7.8, 8.1, 9.0, 10.0, 11.0, 12.0, 13.0]:
			seq_shots.append(tt)
	else:
		golfer = GolferModel.instantiate()
		root.add_child(golfer)
		views = [
			["front", Vector3(0, 1.0, 3.2), Vector3(0, 0.95, 0)],
			["side", Vector3(3.2, 1.0, 0), Vector3(0, 0.95, 0)],
			["face", Vector3(0.18, 1.66, 0.55), Vector3(0, 1.64, 0)],
			["back", Vector3(-1.5, 1.2, -2.6), Vector3(0, 0.95, 0)],
			["feet", Vector3(0.5, 0.35, 0.9), Vector3(0.1, 0.06, 0.05)],
			["head3q", Vector3(-0.45, 1.7, 0.45), Vector3(0, 1.63, 0)],
			["face2", Vector3(0.05, 1.7, 0.5), Vector3(0, 1.67, 0)],
			["shoe", Vector3(0.75, 0.2, 0.25), Vector3(0.1, 0.06, 0.05)],
			["torso", Vector3(0.35, 1.45, 0.75), Vector3(0.05, 1.35, 0.0)],
			["legs", Vector3(0.5, 0.6, 1.0), Vector3(0.05, 0.55, 0.0)],
			["belt", Vector3(0.1, 1.1, 0.45), Vector3(0.0, 1.03, 0.0)],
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
		if p.size() > 4:
			# Let the clock run on (for the relaxed pose after the finish).
			var steps := int(p[4] * 60.0)
			for _s in steps:
				golfer.debug_advance(1.0 / 60.0)
		(golfer.get_meta("ball") as Node3D).position = golfer.ball_local
		if (p[0] == "impact" or p[0] == "address") and golfer.club_head:
			var miss: Vector3 = golfer.club_head_global() - golfer.ball_local
			print(p[0], ": club head origin minus ball = ", miss, " lead arm overreach ", golfer.debug_reach, " grip ", golfer.grip_point, " hands ", golfer._hands)
	if v[0] == "club" and v.size() > 3:
		var b: Vector3 = golfer.ball_local
		cam.look_at_from_position(b + Vector3(0.4, 0.18, 0.28), b + Vector3(0, 0.03, -0.04), Vector3.UP)
	elif v[0] == "club2":
		var b2: Vector3 = golfer.ball_local
		cam.look_at_from_position(b2 + Vector3(0.0, 0.3, 0.55), b2 + Vector3(0, 0.0, -0.05), Vector3.UP)
	else:
		cam.look_at_from_position(v[1], v[2], Vector3.UP)

## Plays the sequence up to time `until` in 1/60 s steps.
func _run_seq(until: float) -> void:
	var sk: Skeleton3D = golfer.sk
	while seq_time < until - 1e-6:
		var dt := 1.0 / 60.0
		for ev in seq_events:
			if absf(seq_time - ev[0]) < dt * 0.5:
				if ev[1] == "back":
					golfer.begin_backswing()
				elif ev[1] == "down":
					golfer.begin_downswing(1.0)
				elif ev[1] == "strike":
					golfer.set_strike(float(OS.get_environment("STRIKE")))
		if golfer.phase == Golfer.Phase.BACKSWING:
			seq_power = minf(seq_power + dt / 1.1, 1.0)
			golfer.set_backswing(seq_power)
		golfer.debug_advance(dt)
		seq_time += dt
		# Biggest move of any bone since the last step (in metres).
		var big := 0.0
		var who := ""
		for i in sk.get_bone_count():
			var p := sk.get_bone_global_pose(i).origin
			if last_pos.size() == sk.get_bone_count():
				var dd := p.distance_to(last_pos[i])
				if dd > big:
					big = dd
					who = sk.get_bone_name(i)
			if last_pos.size() < sk.get_bone_count():
				last_pos.append(p)
			else:
				last_pos[i] = p
		worst.append([big, seq_time, who, golfer.phase])

func _process(_dt: float) -> bool:
	frames += 1
	if seq:
		if frames == 1:
			_run_seq(seq_shots[0])
		if frames % 6 == 0:
			var img := root.get_viewport().get_texture().get_image()
			img.save_png("/tmp/golfer_seq_%02d.png" % seq_i)
			seq_i += 1
			if seq_i >= seq_shots.size():
				_report()
				return true
			_run_seq(seq_shots[seq_i])
		return false
	if frames % 10 == 0:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("/tmp/golfer_%s.png" % views[vi][0])
		vi += 1
		if vi >= views.size():
			return true
		_set_view()
	return false

## Prints the largest per-frame bone jumps for each phase. Fast swing phases
## move a lot by design; what matters is that nothing jumps at a phase change.
func _report() -> void:
	var names := ["ADDRESS", "BACKSWING", "DOWNSWING", "FOLLOW", "FINISH", "WALK"]
	for ph in 6:
		var best := [0.0, 0.0, "", ph]
		for w in worst:
			if w[3] == ph and w[0] > best[0]:
				best = w
		if best[0] > 0.0:
			print("%-9s biggest step %.3f m at t=%.2f (%s)" % [names[ph], best[0], best[1], best[2]])
	# Step-to-step ratio: a snap is a step much bigger than its neighbours.
	for i in range(2, worst.size() - 2):
		var nb: float = maxf(maxf(worst[i - 1][0], worst[i + 1][0]), 0.004)
		if worst[i][0] > nb * 2.5:
			print("possible snap at t=%.3f: %.3f m (%s), neighbours %.3f / %.3f" % [worst[i][1], worst[i][0], worst[i][2], worst[i - 1][0], worst[i + 1][0]])
