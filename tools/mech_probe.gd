extends SceneTree
## Round 18: checks the shot-shape and sloping-lie numbers on a real hole.
## Run: godot --headless --path . --script tools/mech_probe.gd
## For a 7 iron at full power from the fairway it prints carry and how far
## left (-) or right (+) of the aim line the ball lands, for each shape and
## for made-up slopes; then the slopes the game finds on a course's tees
## and fairways, so the effects can be checked against real ground.

func _init() -> void:
	var lay := HoleLayout.new(1, 0)
	var w := HoleWorld.create_physics_only(lay)
	var from := Vector3(lay.tee_pos.x, w.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + BallPhysics.RADIUS, lay.tee_pos.y)
	var dir := (lay.pin - lay.tee_pos).normalized()
	var right := HoleLayout.right_of(dir)
	var cases := [
		["straight", 0, Vector2.ZERO], ["draw", -1, Vector2.ZERO], ["fade", 1, Vector2.ZERO],
		["uphill 6deg", 0, Vector2(deg_to_rad(6.0), 0.0)], ["downhill 6deg", 0, Vector2(deg_to_rad(-6.0), 0.0)],
		["above feet 6deg", 0, Vector2(0.0, deg_to_rad(6.0))], ["below feet 6deg", 0, Vector2(0.0, deg_to_rad(-6.0))],
	]
	for club in [0, 6, 11]:
		for cs in cases:
			if club == 0 and cs[2] != Vector2.ZERO:
				continue
			var lie := HoleLayout.Surf.TEE if club == 0 else HoleLayout.Surf.FAIRWAY
			var sp := ShotMaker.params(club, 1.0, lie, 0, 0.0, 0, cs[1], cs[2])
			var c := ShotMaker.carry_point(w, from, dir, sp)
			var v := Vector2(c.x - from.x, c.z - from.z)
			print("%-3s %-16s carry %5.1f yd  lateral %+5.1f yd  launch %4.1f" % [Clubs.get_club(club)["short"], cs[0], v.dot(dir) * ShotMaker.YD, v.dot(right) * ShotMaker.YD, sp["launch"]])
	# Round 19: flier and buried lies, and course conditions.
	for cs2 in [["7i rough", 6, HoleLayout.Surf.ROUGH, ""], ["7i rough flier", 6, HoleLayout.Surf.ROUGH, "flier"],
			["SW sand", 11, HoleLayout.Surf.SAND, ""], ["SW sand buried", 11, HoleLayout.Surf.SAND, "buried"]]:
		var spx := ShotMaker.params(cs2[1], 1.0, cs2[2], 0, 0.0, 0, 0, Vector2.ZERO, cs2[3])
		var bx := BallPhysics.new(w)
		bx.use_trees = false
		bx.launch(from, dir, spx["speed"], spx["launch"], spx["spin"], spx["side"])
		var tt := 0.0
		while bx.is_moving() and tt < 30.0:
			bx.step(1.0 / 30.0)
			tt += 1.0 / 30.0
		var vc := Vector2(bx.carry_point.x - from.x, bx.carry_point.z - from.z).dot(dir) * ShotMaker.YD
		var vt := Vector2(bx.pos.x - from.x, bx.pos.z - from.z).dot(dir) * ShotMaker.YD
		print("%-16s carry %5.1f yd  total %5.1f yd  listed %d" % [cs2[0], vc, vt, ShotMaker.carry_yards(cs2[1], cs2[2], cs2[3])])
	for ci2 in CourseCatalog.course_count():
		CourseCatalog.apply_conditions(CourseCatalog.get_course(ci2)["theme"])
		var spd := ShotMaker.params(6, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
		var bd := BallPhysics.new(w)
		bd.use_trees = false
		# A 7 iron into the middle of the fairway (aimed where the hole
		# wants a shot of that length).
		var tgt := lay.aim_point(lay.tee_pos, 150.0)
		bd.launch(from, (tgt - lay.tee_pos).normalized(), spd["speed"], spd["launch"], spd["spin"], spd["side"])
		var td := 0.0
		while bd.is_moving() and td < 30.0:
			bd.step(1.0 / 30.0)
			td += 1.0 / 30.0
		var roll := Vector2(bd.pos.x - bd.carry_point.x, bd.pos.z - bd.carry_point.z).length() * ShotMaker.YD
		print("%s conditions (%s): 7 iron rolls %.1f yd after landing on %s" % [CourseCatalog.get_course(ci2)["name"], CourseCatalog.conditions_text(CourseCatalog.get_course(ci2)["theme"]), roll, HoleLayout.SURF_NAMES[bd.surface]])
	CourseCatalog.apply_conditions({})
	# Real slopes on every course: how often a fairway lie is worth naming.
	for ci in CourseCatalog.course_count():
		var named := 0
		var total := 0
		var big := 0.0
		for h in 18:
			var l2 := HoleLayout.new(ci, h)
			var w2 := HoleWorld.create_physics_only(l2)
			var rng := RandomNumberGenerator.new()
			rng.seed = 7 + h
			for k in 40:
				var p := l2.route_point(rng.randf_range(0.2, 0.8) * l2.route_cum[l2.route_cum.size() - 1])
				p += HoleLayout.right_of(l2.route_dir(0.5)) * rng.randf_range(-12.0, 12.0)
				var d := (l2.pin - p).normalized()
				var s := ShotMaker.slope_at(w2, Vector3(p.x, w2.terrain.height(p.x, p.y), p.y), d)
				total += 1
				big = maxf(big, maxf(absf(s.x), absf(s.y)))
				if ShotMaker.slope_words(s) != "":
					named += 1
		print("%s: %d of %d spots named a slope (%d%%), steepest %.1f deg" % [CourseCatalog.get_course(ci)["name"], named, total, roundi(100.0 * named / total), rad_to_deg(big)])
	# Putt line: on each green of Cedar Hollow, a putt from 8 m out toward
	# the hole: how far the shown line has bent off the aim at its end, and
	# how far the full roll finishes off the aim line.
	for h in 18:
		var l3 := HoleLayout.new(1, h)
		var w3 := HoleWorld.create_physics_only(l3)
		var back := -l3.green_dir
		var p2 := l3.pin + back * 8.0
		var from3 := Vector3(p2.x, w3.terrain.height(p2.x, p2.y) + BallPhysics.RADIUS, p2.y)
		var d3 := (l3.pin - p2).normalized()
		var r3 := HoleLayout.right_of(d3)
		var rng2 := Clubs.best_putt_range(8.0)
		var pw := ShotMaker.power_for(w3, from3, d3, Clubs.PUTTER, HoleLayout.Surf.GREEN, 0, 8.0, rng2)
		var t0 := Time.get_ticks_usec()
		var shown := ShotMaker.putt_read(w3, from3, d3, HoleLayout.Surf.GREEN, rng2, clampf(pw, 0.05, 1.0))
		var us := Time.get_ticks_usec() - t0
		var full := ShotMaker.putt_read(w3, from3, d3, HoleLayout.Surf.GREEN, rng2, clampf(pw, 0.05, 1.0), 1.0)
		var e1 := shown[shown.size() - 1]
		var e2 := full[full.size() - 1]
		var lat1 := Vector2(e1.x - from3.x, e1.z - from3.z).dot(r3)
		var lat2 := Vector2(e2.x - from3.x, e2.z - from3.z).dot(r3)
		var len1 := Vector2(e1.x - from3.x, e1.z - from3.z).dot(d3)
		BallPhysics.green_speed = 1.2
		var fast := ShotMaker.putt_read(w3, from3, d3, HoleLayout.Surf.GREEN, rng2, clampf(pw, 0.05, 1.0), 1.0)
		BallPhysics.green_speed = 1.0
		var e3 := fast[fast.size() - 1]
		var lat3 := Vector2(e3.x - from3.x, e3.z - from3.z).dot(r3)
		var len3 := Vector2(e3.x - from3.x, e3.z - from3.z).dot(d3)
		var len2 := Vector2(e2.x - from3.x, e2.z - from3.z).dot(d3)
		print("    same putt length on a green 20%% faster (softer stroke): rolls %.1f m (was %.1f), bends %+.2f m (was %+.2f)" % [len3, len2, lat3, lat2])
		print("green %2d: line %d pts, shows %.1f m, bent %+.2f m; full roll bends %+.2f m; %.1f ms" % [h + 1, shown.size(), len1, lat1, lat2, us / 1000.0])
	quit()
