extends SceneTree
## Plays every hole of every course with a computer player and checks that
## each one can be finished. Uses the real ball physics, trees and wind.
## Run: godot --headless --path . --script tools/autotest.gd [-- course]
##
## The player is decent but not perfect: small random timing errors.
## It reads putts by trying a few aims and strengths and keeping the best,
## just like a golfer would by looking at the slope grid.

var rng := RandomNumberGenerator.new()
var fails := 0
## Round 18: SLOPES=1 plays with sloping lies on (the player aims off for
## the curve the slope puts on the ball, as a golfer would). Round 19: it
## also turns on each course's conditions (rough, green speed, firmness)
## and flier and buried lies.
var slopes := OS.get_environment("SLOPES") == "1"

func _init() -> void:
	rng.seed = 2024
	var args := OS.get_cmdline_user_args()
	var only := int(args[0]) if args.size() > 0 else -1
	var grand := {}
	for c in CourseCatalog.course_count():
		if only >= 0 and c != only:
			continue
		var course := CourseCatalog.get_course(c)
		if slopes:
			CourseCatalog.apply_conditions(course["theme"])
		var tot := 0
		var par := 0
		var line := ""
		for h in 18:
			var t0 := Time.get_ticks_msec()
			var lay := HoleLayout.new(c, h)
			var w := HoleWorld.create_physics_only(lay)
			var res := play_hole(w)
			tot += res["strokes"]
			par += lay.par
			line += "%d " % res["strokes"]
			var flag := ""
			if res["strokes"] >= 10:
				flag = "  <-- PICKED UP"
				fails += 1
			print("%s hole %2d par %d %3d yds: %2d strokes  (%s) %d ms%s" % [course["name"], h + 1, lay.par, lay.yards, res["strokes"], res["log"], Time.get_ticks_msec() - t0, flag])
		print("== %s: %d strokes, par %d (%+d)  [%s]" % [course["name"], tot, par, tot - par, line])
	print("AUTOTEST DONE, holes picked up: %d" % fails)
	quit(1 if fails > 0 else 0)


func play_hole(w: HoleWorld) -> Dictionary:
	var lay := w.layout
	var ball := BallPhysics.new(w)
	var wdir := Vector2.from_angle(rng.randf() * TAU)
	var mph := rng.randf_range(float(lay.theme["wind_min"]), float(lay.theme["wind_max"]))
	ball.wind = Vector3(wdir.x, 0, wdir.y) * mph * 0.447
	var pos := Vector3(lay.tee_pos.x, w.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + BallPhysics.RADIUS, lay.tee_pos.y)
	var strokes := 0
	var log := []
	while strokes < 10:
		var lie := ball.surface_at(pos)
		if lie == HoleLayout.Surf.WATER or lie == HoleLayout.Surf.OOB:
			lie = HoleLayout.Surf.ROUGH
		var from2 := Vector2(pos.x, pos.z)
		var dist := from2.distance_to(lay.pin)
		var mod := ShotMaker.lie_mod_at(lie, pos, ball.plugged and ball.pos.distance_to(pos) < 0.05) if slopes else ""
		var club := ShotMaker.auto_club(dist, lie, lay.green_sdf(from2) < 6.0, mod)
		var shot: Dictionary
		if club == Clubs.PUTTER:
			shot = read_putt(w, pos, lie)
		else:
			shot = plan_full(w, pos, lie, club, dist, mod)
		var sl: Vector2 = ShotMaker.slope_at(w, pos, shot["dir"]) if slopes and shot["club"] != Clubs.PUTTER and lie != HoleLayout.Surf.GREEN else Vector2.ZERO
		var sp := ShotMaker.params(shot["club"], shot["power"], lie, 0, rng.randfn(0.0, 0.035) if shot["club"] != Clubs.PUTTER else rng.randfn(0.0, 0.015), shot["range"], 0, sl, mod)
		var dir := ShotMaker.rotate_dir(shot["dir"], sp["dir_deg"])
		ball.wind = Vector3(wdir.x, 0, wdir.y) * mph * 0.447 if shot["club"] != Clubs.PUTTER else Vector3.ZERO
		ball.launch(pos, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
		var t := 0.0
		while ball.is_moving() and t < 60.0:
			ball.step(1.0 / 30.0)
			t += 1.0 / 30.0
		strokes += 1
		var c: Dictionary = Clubs.get_club(shot["club"])
		match ball.state:
			BallPhysics.State.HOLED:
				log.append(c["short"] + ":IN")
				return {"strokes": strokes, "log": " ".join(log)}
			BallPhysics.State.WATER:
				strokes += 1
				log.append(c["short"] + ":WATER")
				pos = drop(w, ball.last_dry, pos)
			BallPhysics.State.OOB:
				strokes += 1
				log.append(c["short"] + ":OOB")
			_:
				pos = ball.pos
				log.append("%s:%s%s" % [c["short"], HoleLayout.SURF_NAMES[ball.surface].substr(0, 4), "(buried)" if ball.plugged else ""])
	return {"strokes": strokes, "log": " ".join(log)}


func plan_full(w: HoleWorld, pos: Vector3, lie: int, club: int, dist: float, mod := "") -> Dictionary:
	var from2 := Vector2(pos.x, pos.z)
	var carry_m := ShotMaker.carry_yards(club, lie, mod) / ShotMaker.YD
	var target := w.layout.aim_point(from2, carry_m)
	var dir := (target - from2).normalized()
	if slopes:
		# Aim off so the slope's curve brings it back to the target line.
		var sl := ShotMaker.slope_at(w, pos, dir)
		var cp := ShotMaker.carry_point(w, pos, dir, ShotMaker.params(club, 1.0, lie, 0, 0.0, 0, 0, sl, mod))
		var v := Vector2(cp.x - pos.x, cp.z - pos.z)
		var off := v.dot(HoleLayout.right_of(dir))
		if v.length() > 1.0:
			dir = dir.rotated(-atan2(off, v.dot(dir)))
		var p2 := ShotMaker.power_for(w, pos, dir, club, lie, 0, dist, 0, 0, ShotMaker.slope_at(w, pos, dir), mod)
		return {"club": club, "power": clampf(p2, 0.1, 1.0), "dir": dir, "range": 0}
	var p := ShotMaker.power_for(w, pos, dir, club, lie, 0, dist, 0)
	return {"club": club, "power": clampf(p, 0.1, 1.0), "dir": dir, "range": 0}


func read_putt(w: HoleWorld, pos: Vector3, lie: int) -> Dictionary:
	var from2 := Vector2(pos.x, pos.z)
	var to_pin := w.layout.pin - from2
	var dist := to_pin.length()
	var rr := Clubs.best_putt_range(dist)
	var base := to_pin.normalized()
	var best := {"club": Clubs.PUTTER, "power": dist / Clubs.PUTT_RANGES[rr] * 1.05, "dir": base, "range": rr}
	var best_d := 1e9
	for a in range(-8, 9):
		for k in [1.0, 1.08, 1.16, 0.94, 1.3, 1.5, 1.8]:   # the stronger ones climb tiers
			var dir := base.rotated(deg_to_rad(a * 1.2))
			var pw := clampf(dist / Clubs.PUTT_RANGES[rr] * k, 0.02, 1.0)
			var sp := ShotMaker.params(Clubs.PUTTER, pw, lie, 0, 0.0, rr)
			var r := BallPhysics.predict(w, pos, dir, sp["speed"], 0.0, 0.0, 0.0, Vector3.ZERO, 30.0)
			if r["state"] == BallPhysics.State.HOLED:
				return {"club": Clubs.PUTTER, "power": pw, "dir": dir, "range": rr}
			var rest: Vector3 = r["rest"]
			var d := Vector2(rest.x, rest.z).distance_to(w.layout.pin)
			if d < best_d:
				best_d = d
				best = {"club": Clubs.PUTTER, "power": pw, "dir": dir, "range": rr}
	return best


func drop(w: HoleWorld, last_dry: Vector3, prev: Vector3) -> Vector3:
	var p := Vector2(last_dry.x, last_dry.z)
	var back := Vector2(prev.x, prev.z) - p
	var dist := back.length()
	var dir := back.normalized() if dist > 0.1 else Vector2.ZERO
	var s := 0.0
	while s <= dist:
		var q := p + dir * s
		var h := w.terrain.height(q.x, q.y)
		var sf := w.layout.surface_at(q, h)
		if sf != HoleLayout.Surf.WATER and sf != HoleLayout.Surf.OOB and w.layout.pond_sdf(q) > 2.5 and (not w.layout.has_sea or w.layout.sea_sdf(q) < -4.0) and w.terrain.normal(q.x, q.y).y > 0.85:
			return Vector3(q.x, h + BallPhysics.RADIUS, q.y)
		s += 1.0
	return prev
