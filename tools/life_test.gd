extends SceneTree
## Builds holes with CourseLife at each quality and runs it for a while, to
## catch script errors and report what was placed and how long it took.
## Run: godot --headless --path . --script tools/life_test.gd [-- course hole quality]
var jobs: Array = []
var ji := 0
var world: HoleWorld
var life: CourseLife
var frames := 0
var cam: Camera3D

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else [0, 1, 2, 3]
	var holes := [int(args[1])] if args.size() > 1 else [0, 5, 8]
	if args.size() > 1 and args[1] == "all":
		holes = range(18)
	var qs := [int(args[2])] if args.size() > 2 else [0, 2]
	for c in courses:
		for h in holes:
			for q in qs:
				jobs.append([c, h, q])
	cam = Camera3D.new()
	root.add_child(cam)
	_next()

func _next() -> void:
	if world:
		world.queue_free()
		world = null
	if ji >= jobs.size():
		print("LIFE TEST DONE")
		quit()
		return
	var j: Array = jobs[ji]
	ji += 1
	var lay := HoleLayout.new(j[0], j[1])
	var t0 := Time.get_ticks_msec()
	world = HoleWorld.create(lay, j[2])
	var t1 := Time.get_ticks_msec()
	root.add_child(world)
	life = CourseLife.new()
	world.add_child(life)
	life.setup(world, j[2])
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + 2.0, lay.tee_pos.y)
	var d := lay.route_dir(0.0)
	cam.look_at_from_position(tee, tee + Vector3(d.x, 0, d.y) * 50.0, Vector3.UP)
	print("course %d hole %d q%d: world %d ms, life %s" % [j[0], j[1], j[2], t1 - t0, life.stats])
	if OS.has_environment("LIFE_VIEWS"):
		var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
		var tv := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
		var cams := {"tee": [tv - Vector3(d.x, 0, d.y) * 6.0 + Vector3(0, 2.2, 0), tv + Vector3(d.x, 0, d.y) * 100.0],
			"menu": [pin + Vector3(50, 24, 40), pin]}
		for cn in cams:
			var line := "   %s:" % cn
			for pt in life.debug_points():
				var r: Array = life.debug_seen(cams[cn][0], cams[cn][1], pt[1])
				if not r.is_empty():
					line += " %s%s" % [pt[0], r]
			print(line)
		var cp: Vector3 = life._club_root.position if life._club_root else Vector3.ZERO
		var rp := lay.route_project(Vector2(cp.x, cp.z))
		print("   club at s %d lat %d (oob %d)" % [rp.x, rp.y, lay.oob])
	if OS.has_environment("LIFE_DUMP"):
		var f := FileAccess.open("%s/life_%d_%d.json" % [OS.get_environment("LIFE_DUMP"), j[0], j[1]], FileAccess.WRITE)
		f.store_string(JSON.stringify(life.debug_dump()))
		f.close()
	frames = 0

func _process(dt: float) -> bool:
	frames += 1
	if frames == 1:
		var t := Time.get_ticks_usec()
		# Fast-forward: two minutes of life in 0.1 s steps.
		for k in 1200:
			life._process(0.1)
		print("   1200 steps: %.1f ms each" % ((Time.get_ticks_usec() - t) / 1200000.0))
	if frames == 2 and OS.has_environment("LIFE_GALLERY"):
		var gal: Node3D = (load("res://scripts/gallery.gd") as GDScript).new()
		root.add_child(gal)
		gal.call("setup", world, 0, null, 1.0)
		for k in 10:
			life._process(0.1)
		var hidden := 0
		for m in life._near_group.members if life._near_group else []:
			hidden += int(m.hidden)
		print("   gallery: next tee visible %s, golfers hidden %d" % [life._near_root.visible if life._near_root else "-", hidden])
		gal.queue_free()
	if frames >= 3:
		_next()
	return false
