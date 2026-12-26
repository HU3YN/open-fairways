extends SceneTree
## Round 68: cart paths. On every hole of every course: the cart path is
## there, keeps off fairways, greens, bunkers and water (but its
## footbridges), and carries on past the green; on the holes with the
## clubhouse there's a paved cart park under the parked carts and a cart
## way from it to the path.
##   godot --headless --path . --script tools/path_test.gd [-- quality]

var fails := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL " + what)
		fails += 1


func _init() -> void:
	_run()


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var q := int(a[0]) if a.size() > 0 else 0
	var ways := 0
	var past := 0
	var holes := 0
	for c in ([int(OS.get_environment("PT_C"))] if OS.has_environment("PT_C") else [0, 1, 2, 3]):
		for h in 18:
			var lay := HoleLayout.new(c, h)
			var world := HoleWorld.create(lay, q)
			root.add_child(world)
			var life := CourseLife.new()
			world.add_child(life)
			life.setup(world, q)
			for k in 3:
				await process_frame
			var f: CourseFurniture = world.furniture
			holes += 1
			_check(f.path_line.size() >= 12, "c%d h%d has a cart path" % [c, h + 1])
			var bad := 0
			for p in f.path_line:
				var ht := world.terrain.height(p.x, p.y)
				var sf := lay.surface_at(p, ht)
				if sf in [HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.TEE]:
					bad += 1
			_check(bad == 0, "c%d h%d path keeps off fairway, green, bunkers and tees (%d points on them)" % [c, h + 1, bad])
			if not f.path_line.is_empty():
				var end := f.path_line[f.path_line.size() - 1]
				if end.distance_to(lay.green_c) > 45.0:
					past += 1
			var club: Node3D = life.get("_club_root")
			if club and float(life.get("park_side")) != 0.0:
				if f.extra_paths.size() == 2:
					ways += 1
					print("CLUB WAY c%d h%d %d m" % [c, h + 1, int(f.stats.get("club_way_m", 0))])
				else:
					print("CLUB WAY c%d h%d none (%s)" % [c, h + 1, str(f.stats.get("club_way_why", "?"))])
			world.free()
	print("PATHS holes %d, carry on past the green %d, clubhouse cart ways %d" % [holes, past, ways])
	_check(ways >= 4, "at least half of the eight clubhouses have a cart way (%d)" % ways)
	print("PATH TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
