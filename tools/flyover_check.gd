extends SceneTree
## Round 105: how smoothly the hole flyover turns. For every hole it plans
## the flyover the game plays from the tee (CameraRig.flyover_plan), runs
## the camera through it frame by frame at 60 fps (and again at uneven 18
## to 40 fps like a slow laptop), then 1.5 s of the aim view it hands over
## to, and measures:
##   rev    - turns that change direction: the camera's heading (yaw)
##            turning one way at more than 4 deg/s and then the other way
##            at more than 4 deg/s (back and forth)
##   swing  - degrees of heading turned in all, minus the net turn
##            (0 = it only ever turns one way)
##   max_w  - the fastest the view direction turns (deg/s)
##   max_a  - the biggest change in heading speed (deg/s^2, over 0.1 s)
##   tree / low - frames with the camera in a tree, or under 1 m from the ground
##   godot --headless --path . --script tools/flyover_check.gd [-- --course C] [--hole H] [--champ]
## Prints FLYCHECK lines per hole and
## "FLYCHECK_DONE holes=N rev=N swing=D max_w=D max_a=D tree=N low=N secs=S".
## FLYDBG=1 also prints the heading speed (deg/s) every 0.1 s per hole.
## Round 105 numbers, all 72 holes: before rev=30 max_w=344 max_a=111688
## (championship: rev=206 max_w=633); after rev=0 max_w=24 max_a=22.

var tot := {"rev": 0, "swing": 0.0, "max_w": 0.0, "max_a": 0.0, "tree": 0, "low": 0, "holes": 0, "secs": 0.0, "worst_rev": 0}
var rng := RandomNumberGenerator.new()
var _ran := false


func _process(_d: float) -> bool:
	if _ran:
		return false
	_ran = true
	var args := OS.get_cmdline_user_args()
	var courses := [0, 1, 2, 3]
	var ci := args.find("--course")
	if ci >= 0 and ci + 1 < args.size():
		courses = [int(args[ci + 1])]
	var champ := args.has("--champ")
	var only := -1
	var hi := args.find("--hole")
	if hi >= 0 and hi + 1 < args.size():
		only = int(args[hi + 1]) - 1
	for c in courses:
		for h in 18:
			if only >= 0 and h != only:
				continue
			_hole(c, h, champ)
	print("FLYCHECK_DONE%s holes=%d rev=%d worst_rev=%d swing=%.0f max_w=%.0f max_a=%.0f tree=%d low=%d secs=%.1f" % [
		" champ" if champ else "", tot["holes"], tot["rev"], tot["worst_rev"], tot["swing"], tot["max_w"], tot["max_a"], tot["tree"], tot["low"], tot["secs"] / maxf(tot["holes"], 1)])
	quit()
	return false


func _hole(c: int, h: int, champ: bool) -> void:
	rng.seed = c * 100 + h
	var lay := HoleLayout.new(c, h)
	var world := HoleWorld.create(lay, 0)
	root.add_child(world)
	var cam := CameraRig.new()
	root.add_child(cam)
	cam.set_process(false)
	cam.terrain = world.terrain
	cam.world = world
	cam.set("pin2", lay.pin)
	var tee2 := lay.tee_pos
	var ball := Vector3(tee2.x, world.terrain.height(tee2.x, tee2.y) + BallPhysics.RADIUS, tee2.y)
	var dist := tee2.distance_to(lay.pin)
	var club := ShotMaker.auto_club(dist, HoleLayout.Surf.TEE, false, "")
	var target := lay.aim_point(tee2, ShotMaker.carry_yards(club, HoleLayout.Surf.TEE, "") / ShotMaker.YD)
	var dir := (target - tee2).normalized()
	var res := []
	for jitter in [false, true]:
		var plan := cam.flyover_plan(lay, ball, dir, champ)
		cam.start_flyover(plan[0], plan[1], plan[2], plan[3], plan[4])
		var t := 0.0
		var yaw_prev := NAN
		var fwd_prev := Vector3.ZERO
		var rates: Array[float] = []
		var times: Array[float] = []
		var turned := 0.0
		var net := 0.0
		var max_w := 0.0
		var tree := 0
		var low := 0
		var handed := false
		var after := 0.0
		var secs := 0.0
		while after < 1.5:
			var dt := 1.0 / 60.0
			if jitter:
				dt = 1.0 / rng.randf_range(18.0, 40.0)
			if not handed and cam.flyover_done():
				handed = true
				secs = t
				cam.mode = CameraRig.Mode.AIM
				cam.set_aim(ball, dir, false)
			if handed:
				after += dt
			t += dt
			var ft0 := cam.fly_t
			cam._process(dt)
			if cam.fly_cut > 0 and ft0 < cam.fly_cut_t and cam.fly_t >= cam.fly_cut_t:
				yaw_prev = NAN    # a cut, not a turn
				rates.append(NAN)
				times.append(t)
			var fwd := -cam.global_transform.basis.z
			var yaw := atan2(fwd.x, fwd.z)
			if not is_nan(yaw_prev) and dt > 0.0:
				var dy := wrapf(yaw - yaw_prev, -PI, PI)
				rates.append(rad_to_deg(dy) / dt)
				times.append(t)
				turned += absf(dy)
				net += dy
				max_w = maxf(max_w, rad_to_deg(fwd_prev.angle_to(fwd)) / dt)
			yaw_prev = yaw
			fwd_prev = fwd
			var p := cam.global_position
			if not world.tree_hit(p).is_empty():
				tree += 1
			if p.y < world.terrain.height(p.x, p.z) + 1.0 and cam.mode == CameraRig.Mode.FLYOVER:
				low += 1
		# Reversals with a little hysteresis: a turn counts once it passes
		# 4 deg/s one way after having passed 4 deg/s the other way.
		var sgn := 0
		var rev := 0
		for r in rates:
			if is_nan(r):
				sgn = 0
			elif r > 4.0:
				if sgn < 0:
					rev += 1
				sgn = 1
			elif r < -4.0:
				if sgn > 0:
					rev += 1
				sgn = -1
		# Heading acceleration over 0.1 s windows (so one uneven frame
		# doesn't count as a jolt).
		var max_a := 0.0
		var j := 0
		var last_cut := -1
		for i in rates.size():
			if is_nan(rates[i]):
				last_cut = i
				continue
			j = maxi(j, last_cut + 1)
			while j < i and times[i] - times[j] > 0.1:
				j += 1
			if i > j and times[i] - times[j] > 0.05:
				max_a = maxf(max_a, absf(rates[i] - rates[j]) / (times[i] - times[j]))
		if OS.get_environment("FLYDBG") != "" and not jitter:
			var line := ""
			for i in range(0, rates.size(), 6):
				line += "%.1f:%.0f " % [times[i], rates[i]]
			print("RATES c%d h%d %s" % [c, h + 1, line])
		var swing := rad_to_deg(turned - absf(net))
		res.append([rev, swing, max_w, max_a, tree, low, secs])
		tot["rev"] += rev
		tot["worst_rev"] = maxi(tot["worst_rev"], rev)
		tot["swing"] += swing
		tot["max_w"] = maxf(tot["max_w"], max_w)
		tot["max_a"] = maxf(tot["max_a"], max_a)
		tot["tree"] += tree
		tot["low"] += low
	tot["holes"] += 1
	tot["secs"] += res[0][6]
	print("FLYCHECK c%d h%d rev=%d/%d swing=%.0f/%.0f max_w=%.0f/%.0f max_a=%.0f/%.0f tree=%d low=%d secs=%.1f" % [
		c, h + 1, res[0][0], res[1][0], res[0][1], res[1][1], res[0][2], res[1][2], res[0][3], res[1][3],
		res[0][4] + res[1][4], res[0][5] + res[1][5], res[0][6]])
	cam.free()
	world.free()
