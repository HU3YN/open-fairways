extends SceneTree
## Round 115: a check of the live shot cameras. On every hole it plays the
## hole the way the computer player would (tee shot, approach, chips and
## putts, with a little random error), flies each ball with the real ball
## physics and drives the game camera exactly as the game does during the
## shot (CameraRig.start_flight, then the shot plan, the ball each frame,
## the cup view after a holed ball), frame by frame at 30 fps and again at
## uneven 18 to 40 fps like a slow laptop. It counts:
##   low    - frames with the camera under 0.25 m from the ground (or the water)
##   tree   - frames with the camera inside a tree
##   jumps  - frames where the camera moved faster than MAX_SPEED m/s (or
##            more than MAX_STEP m) without a deliberate cut
##   pops   - a step over 5 cm and three times the steps either side of it
##   flips  - the view heading turning more than FLIP_DEG within 0.5 s (a cut
##            to a reverse angle counts too); worst = most in any one shot
##   cuts   - deliberate cuts (CameraRig.cut_count)
##   seen   - share of the frames in flight with the ball inside the picture
##   godot --headless --path . --script tools/shotcam_check.gd [-- --course C] [--hole H] [--quick]
## Prints SHOTCAM lines per hole, then SHOTCAM_DONE and SHOTCAM_RESULT PASS/FAIL
## (fails on any low, tree, jump or pop frame, or a shot with two flips).
##
## Frame sequences (needs a display):
##   xvfb-run -a -s "-screen 0 960x540x24" godot --path . --rendering-method gl_compatibility \
##     --resolution 960x540 --windowed --script tools/shotcam_check.gd -- --render DIR --course C --hole H [--every 0.2] [--shots N]
## renders the camera's view every 0.2 s of each shot on that hole to DIR
## (the ball drawn a little larger than life, with its trail, so it reads).

const MAX_SPEED := 90.0      # m/s
const MAX_STEP := 5.0        # m in one frame
const FLIP_DEG := 100.0
const ASPECT := 16.0 / 9.0

var rng := RandomNumberGenerator.new()
var tot := {"shots": 0, "low": 0, "tree": 0, "jumps": 0, "pops": 0, "flips": 0, "worst": 0, "cuts": 0,
	"fl_frames": 0, "fl_seen": 0, "max_speed": 0.0, "max_cut": 0.0, "holes": 0, "land_views": 0, "behind_views": 0}
var _ran := false
var render_dir := ""
var every := 0.2
var max_shots := 8
var _frames: Array = []       # [cam xf, fov, ball, trail so far, name]
var _trail := PackedVector3Array()
var _fi := 0
var _wait := 0
var _rcam: Camera3D
var _ball_mesh: MeshInstance3D
var _trail_mesh: MeshInstance3D
var _im: ImmediateMesh


func _process(_d: float) -> bool:
	if render_dir != "":
		return _render_step()
	if _ran:
		return false
	_ran = true
	var args := OS.get_cmdline_user_args()
	var courses := [0, 1, 2, 3]
	var ci := args.find("--course")
	if ci >= 0 and ci + 1 < args.size():
		courses = [int(args[ci + 1])]
	var only := -1
	var hi := args.find("--hole")
	if hi >= 0 and hi + 1 < args.size():
		only = int(args[hi + 1]) - 1
	var ri := args.find("--render")
	if ri >= 0 and ri + 1 < args.size():
		render_dir = args[ri + 1]
		var ei := args.find("--every")
		if ei >= 0 and ei + 1 < args.size():
			every = float(args[ei + 1])
		var si := args.find("--shots")
		if si >= 0 and si + 1 < args.size():
			max_shots = int(args[si + 1])
		_setup_render(courses[0], maxi(only, 0))
		return false
	var quick := args.has("--quick")
	for c in courses:
		for h in 18:
			if only >= 0 and h != only:
				continue
			if quick and h % 3 != 0:
				continue
			_hole(c, h)
	var seen: float = 100.0 * tot["fl_seen"] / maxf(tot["fl_frames"], 1)
	print("SHOTCAM_DONE holes=%d shots=%d low=%d tree=%d jumps=%d pops=%d flips=%d worst=%d cuts=%d landing_views=%d behind_views=%d seen=%.1f%% max_speed=%.1f max_cut_turn=%.0f" % [
		tot["holes"], tot["shots"], tot["low"], tot["tree"], tot["jumps"], tot["pops"], tot["flips"], tot["worst"], tot["cuts"], tot["land_views"], tot["behind_views"], seen, tot["max_speed"], tot["max_cut"]])
	var ok: bool = tot["low"] == 0 and tot["tree"] == 0 and tot["jumps"] == 0 and tot["pops"] == 0 and tot["worst"] <= 1
	print("SHOTCAM_RESULT " + ("PASS" if ok else "FAIL"))
	quit()
	return false


func _hole(c: int, h: int) -> void:
	var lay := HoleLayout.new(c, h)
	var world := HoleWorld.create_physics_only(lay)
	root.add_child(world)
	var cam := _make_cam(world, lay)
	var before := tot.duplicate()
	for jitter in [false, true]:
		rng.seed = c * 1000 + h * 10 + int(jitter)
		_play(world, lay, cam, jitter, false)
	var s := "SHOTCAM c%d h%d" % [c, h + 1]
	for k in ["shots", "low", "tree", "jumps", "pops", "flips", "cuts"]:
		s += " %s=%d" % [k, tot[k] - before[k]]
	print(s)
	tot["holes"] += 1
	cam.free()
	world.free()


func _make_cam(world: HoleWorld, lay: HoleLayout) -> CameraRig:
	var cam := CameraRig.new()
	root.add_child(cam)
	cam.set_process(false)
	cam.terrain = world.terrain
	cam.world = world
	cam.set("pin2", lay.pin)
	return cam


func _dt(jitter: bool) -> float:
	return 1.0 / rng.randf_range(18.0, 40.0) if jitter else 1.0 / 30.0


## Plays the hole (at most 8 shots). With `record`, keeps the frames to render.
func _play(world: HoleWorld, lay: HoleLayout, cam: CameraRig, jitter: bool, record: bool) -> void:
	var ter := world.terrain
	var pin3 := Vector3(lay.pin.x, ter.height(lay.pin.x, lay.pin.y), lay.pin.y)
	var bp := Vector3(lay.tee_pos.x, ter.height(lay.tee_pos.x, lay.tee_pos.y) + BallPhysics.RADIUS, lay.tee_pos.y)
	var lie := HoleLayout.Surf.TEE
	for n in 8:
		if record and n >= max_shots:
			return
		var p2 := Vector2(bp.x, bp.z)
		var dist := p2.distance_to(lay.pin)
		var club := ShotMaker.auto_club(dist, lie, lay.green_sdf(p2) < 6.0, "")
		var putter := club == Clubs.PUTTER
		var pr := Clubs.best_putt_range(dist) if putter else 0
		var target := lay.pin if putter else lay.aim_point(p2, ShotMaker.carry_yards(club, lie, "") / ShotMaker.YD)
		var aim := (target - p2).normalized()
		var power := 1.0
		if putter:
			power = ShotMaker.power_for(world, bp, aim, club, lie, 0, dist * 1.08, pr)
		else:
			power = ShotMaker.power_for(world, bp, aim, club, lie, 0, p2.distance_to(target), 0)
		var acc := rng.randf_range(-0.04, 0.04)
		var sp := ShotMaker.params(club, minf(power, 1.0), lie, 0, acc, pr, 0, Vector2.ZERO, "", 0)
		var dir := ShotMaker.rotate_dir(aim, sp["dir_deg"])
		var ball := BallPhysics.new(world)
		ball.launch(bp, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
		# The aim view first, as in the game.
		cam.mode = CameraRig.Mode.AIM
		cam.water_y = -1e6
		cam.set_aim(bp, aim, putter)
		cam.snap()
		var t := 0.0
		while t < 0.3:
			var dt := _dt(jitter)
			t += dt
			cam._process(dt)
		cam.ball = ball.pos
		cam.putting = putter
		cam.start_flight(ball.pos, dir)
		if cam.has_method("plan_from_launch"):
			cam.call("plan_from_launch", world, bp, dir, sp, Vector3.ZERO, pin3)
		var sh := {"prev": cam.global_position, "d0": -1.0, "d1": -1.0, "yaws": [], "flips": 0, "cuts": int(cam.get("cut_count")) if cam.get("cut_count") != null else 0}
		tot["shots"] += 1
		if record:
			_trail = PackedVector3Array([ball.pos])
		var st := 0.0
		var next_rec := 0.0
		var landed_view := false
		while ball.is_moving() and st < 30.0:
			var dt := _dt(jitter)
			st += dt
			ball.step(dt)
			if ball.events.size() > 0:
				for e in ball.events:
					if e["type"] == "water":
						cam.water_y = (e["pos"] as Vector3).y
				ball.events.clear()
			cam.ball = ball.pos
			cam.ball_vel = ball.vel
			if "ball_t" in cam:
				cam.set("ball_t", st)
			cam._process(dt)
			if int(cam.get("_fl_view") if cam.get("_fl_view") != null else 0) != 0:
				landed_view = true
			_check(cam, world, lay, sh, st, dt, ball.pos, true)
			if record:
				_trail.append(ball.pos)
				if st >= next_rec:
					next_rec += every
					_frames.append([cam.global_transform, cam.fov, ball.pos, _trail.duplicate(), "shot%d_%05.2f" % [n + 1, st]])
		if landed_view:
			tot["land_views"] += 1
		if ball.state != BallPhysics.State.HOLED and ball.state != BallPhysics.State.WATER and ball.state != BallPhysics.State.OOB:
			# Round 119: the ball has stopped; the camera carries on as in
			# the game's result beat (it may cut back behind the ball).
			cam.ball_vel = Vector3.ZERO
			var rt := 0.0
			while rt < 1.6:
				var dt := _dt(jitter)
				rt += dt
				cam._process(dt)
				_check(cam, world, lay, sh, st + rt, dt, ball.pos, false)
		if int(cam.get("_fl_view") if cam.get("_fl_view") != null else 0) == 3:
			tot["behind_views"] += 1
		if ball.state == BallPhysics.State.HOLED:
			cam.mode = CameraRig.Mode.HOLED
			cam.ball = ball.pos
			var ht := 0.0
			while ht < 2.5:
				var dt := _dt(jitter)
				ht += dt
				cam._process(dt)
				_check(cam, world, lay, sh, st + ht, dt, ball.pos, false)
				if record and ht >= next_rec - st:
					next_rec += every
					_frames.append([cam.global_transform, cam.fov, ball.pos, _trail.duplicate(), "shot%d_holed_%04.2f" % [n + 1, ht]])
		tot["flips"] += sh["flips"]
		tot["worst"] = maxi(tot["worst"], sh["flips"])
		if sh["flips"] > 1:
			print("SHOTCAM_BAD flips=%d c? shot %d putt=%s" % [sh["flips"], n + 1, str(putter)])
		var cc = cam.get("cut_count")
		if cc != null:
			tot["cuts"] += int(cc) - int(sh["cuts"])
		match ball.state:
			BallPhysics.State.HOLED:
				return
			BallPhysics.State.WATER:
				bp = ball.last_dry
			BallPhysics.State.OOB:
				pass
			_:
				bp = ball.pos
		bp.y = ter.height(bp.x, bp.z) + BallPhysics.RADIUS
		lie = ball.surface_at(bp)
		if lie == HoleLayout.Surf.OOB or lie == HoleLayout.Surf.WATER:
			lie = HoleLayout.Surf.ROUGH


func _check(cam: CameraRig, world: HoleWorld, lay: HoleLayout, sh: Dictionary, t: float, dt: float, bpos: Vector3, flying: bool) -> void:
	var p := cam.global_position
	var g := world.terrain.height(p.x, p.z)
	var wl := lay.water_level_at(Vector2(p.x, p.z), g)
	if p.y < g + 0.25 or (wl > -1e8 and p.y < wl + 0.2):
		tot["low"] += 1
		if tot["low"] <= 8:
			print("SHOTCAM_BAD low at %s ground %.2f mode %d" % [str(p.snapped(Vector3.ONE * 0.01)), g, cam.mode])
	if not world.tree_hit(p).is_empty():
		tot["tree"] += 1
		if tot["tree"] <= 8:
			print("SHOTCAM_BAD tree at %s mode %d" % [str(p.snapped(Vector3.ONE * 0.1)), cam.mode])
	# Deliberate cuts.
	var cut := false
	var cc = cam.get("cut_count")
	if cc != null and int(cc) != int(sh.get("seen_cuts", sh["cuts"])):
		cut = true
		sh["seen_cuts"] = int(cc)
	var step := p.distance_to(sh["prev"])
	var fwd := -cam.global_transform.basis.z
	var yaw := atan2(fwd.x, fwd.z)
	if cut and sh.has("yaw"):
		tot["max_cut"] = maxf(tot["max_cut"], absf(rad_to_deg(wrapf(yaw - float(sh["yaw"]), -PI, PI))))
	sh["yaw"] = yaw
	if cut and int(cam.get("_fl_view") if cam.get("_fl_view") != null else 0) == 3:
		# Round 119: the cut from the landing camera back behind the ball is
		# a deliberate reverse angle (the player asked for it): it starts a
		# new heading rather than counting as a flip.
		sh["yaws"] = []
	if cut:
		sh["d0"] = -1.0
		sh["d1"] = -1.0
	else:
		var spd := step / maxf(dt, 1e-4)
		tot["max_speed"] = maxf(tot["max_speed"], spd)
		if spd > MAX_SPEED or step > MAX_STEP:
			tot["jumps"] += 1
			if tot["jumps"] <= 8:
				print("SHOTCAM_BAD jump %.2f m in %.3f s at %s mode %d" % [step, dt, str(p.snapped(Vector3.ONE * 0.1)), cam.mode])
		var d0: float = sh["d0"]
		var d1: float = sh["d1"]
		if d0 >= 0.0 and d1 >= 0.0 and d0 > 0.05 and d0 > 3.0 * maxf(d1, step):
			tot["pops"] += 1
			if tot["pops"] <= 8:
				print("SHOTCAM_BAD pop %.2f m (around %.2f / %.2f) at %s mode %d" % [d0, d1, step, str(p.snapped(Vector3.ONE * 0.1)), cam.mode])
		sh["d1"] = d0
		sh["d0"] = step
	sh["prev"] = p
	# Flips: the heading now against the heading up to 0.5 s ago.
	var ys: Array = sh["yaws"]
	ys.append([t, yaw])
	while ys.size() > 1 and t - float(ys[0][0]) > 0.5:
		ys.pop_front()
	for e in ys:
		if absf(rad_to_deg(wrapf(yaw - float(e[1]), -PI, PI))) > FLIP_DEG:
			sh["flips"] += 1
			if OS.get_environment("SHOTDBG") != "":
				print("SHOTCAM_FLIP t=%.2f mode=%d putting=%s view=%s %.0f deg" % [t, cam.mode, str(cam.putting), str(cam.get("_fl_view")), rad_to_deg(wrapf(yaw - float(e[1]), -PI, PI))])
			ys.clear()
			ys.append([t, yaw])
			break
	# Is the ball in the picture?
	if flying:
		tot["fl_frames"] += 1
		var to_b := bpos - p
		var f := fwd.normalized()
		var z := to_b.dot(f)
		if z > 0.05:
			var up := cam.global_transform.basis.y
			var right := cam.global_transform.basis.x
			var ty := tan(deg_to_rad(cam.fov * 0.5))
			if absf(to_b.dot(up) / z) < ty * 0.95 and absf(to_b.dot(right) / z) < ty * ASPECT * 0.95:
				tot["fl_seen"] += 1


# ---------------------------------------------------------------------------
# Frame sequences
# ---------------------------------------------------------------------------

func _setup_render(c: int, h: int) -> void:
	DirAccess.make_dir_recursive_absolute(render_dir)
	var lay := HoleLayout.new(c, h)
	var world := HoleWorld.create(lay, 0)
	root.add_child(WorldEnv.create(lay.theme, 0, 0))
	root.add_child(world)
	world.set_wind(Vector2(0.7, 0.7), 6.0)
	var cam := _make_cam(world, lay)
	rng.seed = c * 1000 + h * 10
	_play(world, lay, cam, false, true)
	cam.queue_free()
	_rcam = Camera3D.new()
	_rcam.near = 0.05
	_rcam.far = 7000.0
	root.add_child(_rcam)
	_rcam.current = true
	_ball_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.emission_enabled = true
	mat.emission = Color(1, 1, 1)
	mat.emission_energy_multiplier = 0.6
	sm.material = mat
	_ball_mesh.mesh = sm
	root.add_child(_ball_mesh)
	_im = ImmediateMesh.new()
	_trail_mesh = MeshInstance3D.new()
	_trail_mesh.mesh = _im
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(1.0, 0.85, 0.4)
	_trail_mesh.material_override = tm
	root.add_child(_trail_mesh)
	print("SHOTCAM_RENDER frames=%d" % _frames.size())


func _render_step() -> bool:
	if _fi >= _frames.size():
		print("SHOTCAM_RENDER_DONE")
		return true
	var fr: Array = _frames[_fi]
	if _wait == 0:
		_rcam.global_transform = fr[0]
		_rcam.fov = fr[1]
		_ball_mesh.global_position = fr[2]
		_im.clear_surfaces()
		var tr: PackedVector3Array = fr[3]
		if tr.size() >= 2:
			_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
			for i in range(0, tr.size(), 2):
				_im.surface_add_vertex(tr[i])
			_im.surface_end()
	_wait += 1
	if _wait >= 3:
		_wait = 0
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [render_dir, fr[4]])
		_fi += 1
	return false
