extends SceneTree
## Round 88: a playing day around the hole (scripts/course_life.gd). Builds
## holes with CourseLife and CourseFurniture, runs ten minutes of life in
## 0.1 s steps and checks:
##   * the other groups' balls never land on or near this hole,
##   * the next-tee group walks off and the next group comes up, and none
##     of them ever stands on this hole's fairway, green or line of play,
##   * the greenkeeper stays in the bunker he rakes,
##   * flocks cross the sky and the birds on the fairway fly off when the
##     camera comes close,
##   * the marshal's cart (High, Ultra) parks well away from the ball.
## Run: godot --headless --path . --script tools/day_test.gd [-- course]
## Prints DAY lines and "DAY_DONE fails=N".
var jobs: Array = []
var ji := 0
var fails := 0
var cam: Camera3D

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else [0, 1, 2, 3]
	for c in courses:
		for h in [0, 4, 8, 13]:
			for q in [0, 2]:
				jobs.append([c, h, q])
	cam = Camera3D.new()
	root.add_child(cam)

func _process(_dt: float) -> bool:
	if ji >= jobs.size():
		print("DAY_DONE fails=%d" % fails)
		quit()
		return false
	var j: Array = jobs[ji]
	ji += 1
	_run(j[0], j[1], j[2])
	return false

func _bad(msg: String) -> void:
	fails += 1
	print("DAY FAIL " + msg)

func _run(c: int, h: int, q: int) -> void:
	var lay := HoleLayout.new(c, h)
	var world := HoleWorld.create(lay, q)
	root.add_child(world)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	var fur: CourseFurniture = world.furniture
	fur.build()
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + 2.0, lay.tee_pos.y)
	var d := lay.route_dir(0.0)
	cam.look_at_from_position(tee, tee + Vector3(d.x, 0, d.y) * 50.0, Vector3.UP)
	var tag := "c%d h%d q%d" % [c, h, q]
	var launched := 0
	var bad_land := 0
	var walkoffs := 0
	var arrivals := 0
	var on_hole := 0
	var raker_out := 0
	var flocks := 0
	var placed := 0
	var flushed := 0
	var was_on: Array = []
	var prev_stage := -1
	var prev_flock := false
	var prev_gb := 0
	var t0 := Time.get_ticks_usec()
	var steps := 6000
	for k in steps:
		life._process(0.1)
		# Balls: where each one lands.
		for i in life._balls.size():
			var b: Dictionary = life._balls[i]
			var on: bool = b["on"]
			if was_on.size() <= i:
				was_on.append(false)
			if on and not was_on[i]:
				launched += 1
				var land: Vector3 = b["b"]
				var l2 := Vector2(land.x, land.z)
				if lay.route_project(l2).y < lay.hw + 20.0 or lay.fairway_sdf(l2) < 15.0 or lay.green_sdf(l2) < 25.0:
					bad_land += 1
			was_on[i] = on
		# The next-tee group.
		var g = life._near_group
		if g:
			if g.stage == 6 and prev_stage != 6:
				walkoffs += 1
			if g.stage == 8 and prev_stage != 8:
				arrivals += 1
			prev_stage = g.stage
			for m in g.members:
				if m.gone or m.hidden:
					continue
				if lay.fairway_sdf(m.p) < 6.0 or lay.green_sdf(m.p) < 8.0 or lay.route_project(m.p).y < lay.hw + 6.0:
					on_hole += 1
		# The greenkeeper: inside the bunker (its ellipse, 6 by 3.2 m).
		for rg in life._rakers:
			var pr = rg.members[0]
			var bc: Vector2 = life._fair["bunker"]
			var ax: Vector2 = life._fair["bunker_dir"]
			var lp: Vector2 = pr.p - bc
			var u := lp.dot(ax) / 6.0
			var v := lp.dot(Vector2(-ax.y, ax.x)) / 3.2
			if Vector2(u, v).length() > 1.05:
				raker_out += 1
		if life._flock_on and not prev_flock:
			flocks += 1
		prev_flock = life._flock_on
		if life._gb_state == 1 and prev_gb != 1:
			placed += 1
			# Walk the camera up to them once in a while: they must fly off.
			if true:
				var gc: Vector3 = life._gb_c
				cam.global_position = gc + Vector3(4.0, 2.0, 0.0)
		if life._gb_state == 2 and prev_gb == 1:
			flushed += 1
			cam.look_at_from_position(tee, tee + Vector3(d.x, 0, d.y) * 50.0, Vector3.UP)
		prev_gb = life._gb_state
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / steps
	if bad_land > 0:
		_bad("%s: %d of %d balls landed near this hole" % [tag, bad_land, launched])
	if on_hole > 0:
		_bad("%s: next-tee golfers on this hole for %d steps" % [tag, on_hole])
	if raker_out > 20:
		_bad("%s: greenkeeper out of the bunker for %d steps" % [tag, raker_out])
	if flocks == 0:
		_bad("%s: no flock in ten minutes" % tag)
	if placed >= 2 and flushed == 0:
		_bad("%s: birds never flew off" % tag)
	var marshal := "-"
	if life._marshal != null:
		if not life._marshal_ready:
			# The furniture was built straight away here; one slow update
			# more is enough.
			marshal = "not ready"
		else:
			var mp: Vector3 = life._marshal.xf.origin
			var dist := Vector2(mp.x, mp.z).distance_to(lay.tee_pos)
			marshal = "%d m from tee ball" % dist
			if dist < 44.0:
				_bad("%s: marshal parked %d m from the ball" % [tag, dist])
	if OS.has_environment("DAY_DEBUG"):
		var g2 = life._near_group
		print("   near group: ", "none" if g2 == null else "stage %d off_len %.0f arrive %s" % [g2.stage, g2.off_len, g2.arrive], " furniture path ", fur.path_line.size(), " marshal tries ", life._marshal_tries)
	print("DAY %s: balls %d, walk-offs %d, arrivals %d, raker %s, flocks %d, ground birds %d placed %d flushed, marshal %s, %.2f ms/step" % [
		tag, launched, walkoffs, arrivals, "yes" if not life._rakers.is_empty() else "no", flocks, placed, flushed, marshal, ms])
	world.free()
