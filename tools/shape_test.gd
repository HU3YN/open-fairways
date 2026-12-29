extends SceneTree
## Round 94: checks the shot-making physics on real holes, headless.
##  - a fade curves right and a draw left (for the right-handed golfer),
##    a fade flies higher and a draw lower, for the driver, a 7 iron and a
##    wedge, and the curve is a sensible size
##  - a mistimed shaped shot curves more with a long club than a straight
##    one would, but the same with a wedge
##  - a wedge struck with back spin stops sooner on a green than with top spin
##  - lies: a ball in a divot carries less than a clean fairway lie, one
##    sitting up in the rough more than a normal rough lie; ball above the
##    feet goes left, below the feet right; how often each lie comes up
##  - the putt read: uphill putts play longer and downhill shorter, and
##    aiming off by the break it reads finishes nearer the hole
## Run: godot --headless --path . --script tools/shape_test.gd

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var lay := HoleLayout.new(1, 0)
	var w := HoleWorld.create_physics_only(lay)
	var from := Vector3(lay.tee_pos.x, w.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + BallPhysics.RADIUS, lay.tee_pos.y)
	var dir := (lay.pin - lay.tee_pos).normalized()
	_shapes(w, from, dir)
	_mistimed(w, from, dir)
	_lies(w, from, dir)
	_spin_on_green()
	_lie_odds()
	_putt_reads()
	_settings()
	print("shape_test: %d fails" % fails)
	quit(1 if fails > 0 else 0)


## Where it lands: [carry yd, lateral yd (+ right), apex m].
func _fly(w: HoleWorld, from: Vector3, dir: Vector2, sp: Dictionary) -> Array:
	var b := BallPhysics.new(w)
	b.use_trees = false
	b.launch(from, ShotMaker.rotate_dir(dir, sp["dir_deg"]), sp["speed"], sp["launch"], sp["spin"], sp["side"])
	var t := 0.0
	while b.state == BallPhysics.State.FLYING and t < 15.0:
		b.step(1.0 / 60.0)
		t += 1.0 / 60.0
	var v := Vector2(b.carry_point.x - from.x, b.carry_point.z - from.z)
	return [v.dot(dir) * ShotMaker.YD, v.dot(HoleLayout.right_of(dir)) * ShotMaker.YD, b.max_height - from.y]


func _shapes(w: HoleWorld, from: Vector3, dir: Vector2) -> void:
	for ci in [0, 6, 11]:
		var lie := HoleLayout.Surf.TEE
		var nm: String = Clubs.get_club(ci)["short"]
		var st := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 0))
		var dr := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, -1))
		var fd := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 1))
		print("  %s straight carry %.0f lat %+.1f apex %.1f | draw carry %.0f lat %+.1f apex %.1f | fade carry %.0f lat %+.1f apex %.1f" % [nm, st[0], st[1], st[2], dr[0], dr[1], dr[2], fd[0], fd[1], fd[2]])
		# The bend itself: compared with the same start line and no side
		# spin, a fade bends right and a draw left. With the driver and
		# irons it finishes on that side of the aim too; a wedge's high
		# backspin keeps the bend small, so it finishes about on the aim.
		var spf := ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 1)
		var spd := ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, -1)
		var fd0 := _fly(w, from, dir, _no_side(spf))
		var dr0 := _fly(w, from, dir, _no_side(spd))
		print("  %s bend from the start line: fade %+.1f yds, draw %+.1f yds" % [nm, fd[1] - fd0[1], dr[1] - dr0[1]])
		_check(fd[1] - fd0[1] > 1.5, "%s fade bends right" % nm)
		_check(dr[1] - dr0[1] < -1.5, "%s draw bends left" % nm)
		if ci != 11:
			_check(fd[1] > st[1] + 2.0, "%s fade finishes right of straight" % nm)
			_check(dr[1] < st[1] - 2.0, "%s draw finishes left of straight" % nm)
		else:
			_check(absf(fd[1]) < 3.0 and absf(dr[1]) < 3.0, "%s shaped wedge finishes within 3 yds of the aim" % nm)
		_check(absf(fd[1]) < 25.0 and absf(dr[1]) < 25.0, "%s shaped shots stay within 25 yds of the line" % nm)
		_check(fd[2] > dr[2], "%s fade flies higher than the draw" % nm)
		_check(absf(fd[0] - st[0]) < st[0] * 0.08 and absf(dr[0] - st[0]) < st[0] * 0.08, "%s shaping costs under 8%% of the carry" % nm)
		# The shot starts out the other way and curves back: the start line
		# of a fade is left of the aim.
		var sp := ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 1)
		_check(float(sp["dir_deg"]) < 0.0 and float(sp["side"]) > 0.0, "%s fade starts left with fade spin" % nm)


func _no_side(sp: Dictionary) -> Dictionary:
	var q := sp.duplicate()
	q["side"] = 0.0
	return q


func _mistimed(w: HoleWorld, from: Vector3, dir: Vector2) -> void:
	var lie := HoleLayout.Surf.TEE
	for ci in [0, 11]:
		var nm: String = Clubs.get_club(ci)["short"]
		# A late tap (curves left) with and without a fade dialled in.
		var straight := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, -0.08, 0, 0))
		var clean := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 0))
		var fade_ok := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 1))
		var fade_miss := _fly(w, from, dir, ShotMaker.params(ci, 1.0, lie, 0, -0.08, 0, 1))
		var miss_straight: float = straight[1] - clean[1]
		var miss_shaped: float = fade_miss[1] - fade_ok[1]
		print("  %s mistimed: straight swing moves %+.1f yds, faded swing %+.1f yds (difficulty %.2f)" % [nm, miss_straight, miss_shaped, ShotMaker.shape_difficulty(ci)])
		if ci == 0:
			_check(absf(miss_shaped) > absf(miss_straight) * 1.15, "a mistimed shaped driver curves more than a mistimed straight one")
		else:
			_check(absf(absf(miss_shaped) - absf(miss_straight)) < absf(miss_straight) * 0.12 + 0.5, "a mistimed shaped wedge curves about as much as a straight one")
		var perfect := ShotMaker.params(ci, 1.0, lie, 0, 0.015, 0, 1)
		var perfect0 := ShotMaker.params(ci, 1.0, lie, 0, 0.0, 0, 1)
		_check(is_equal_approx(float(perfect["side"]), float(perfect0["side"])), "%s inside the sweet spot a shaped shot is unchanged" % nm)


func _lies(w: HoleWorld, from: Vector3, dir: Vector2) -> void:
	var fw := _fly(w, from, dir, ShotMaker.params(6, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0))
	var dv := _fly(w, from, dir, ShotMaker.params(6, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0, 0, Vector2.ZERO, "divot"))
	var rough := _fly(w, from, dir, ShotMaker.params(6, 1.0, HoleLayout.Surf.ROUGH, 0, 0.0, 0))
	var sitting := _fly(w, from, dir, ShotMaker.params(6, 1.0, HoleLayout.Surf.ROUGH, 0, 0.0, 0, 0, Vector2.ZERO, "sitting"))
	print("  7i carry: fairway %.0f, divot %.0f, rough %.0f, sitting up in rough %.0f" % [fw[0], dv[0], rough[0], sitting[0]])
	_check(dv[0] < fw[0] - 3.0 and dv[0] > fw[0] * 0.85, "a divot lie carries a little shorter than a clean one")
	_check(dv[2] < fw[2], "a divot lie flies lower")
	_check(sitting[0] > rough[0] + 3.0 and sitting[0] <= fw[0] + 1.0, "sitting up in the rough carries between the rough and the fairway")
	_check(ShotMaker.carry_yards(6, HoleLayout.Surf.FAIRWAY, "divot") < ShotMaker.carry_yards(6, HoleLayout.Surf.FAIRWAY), "the club card lists less carry from a divot")
	var above := _fly(w, from, dir, ShotMaker.params(6, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0, 0, Vector2(0.0, deg_to_rad(6.0))))
	var below := _fly(w, from, dir, ShotMaker.params(6, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0, 0, Vector2(0.0, deg_to_rad(-6.0))))
	_check(above[1] < fw[1] - 1.0, "ball above the feet goes left")
	_check(below[1] > fw[1] + 1.0, "ball below the feet goes right")
	for lm in ["flier", "buried", "divot", "sitting"]:
		_check(ShotMaker.lie_mod_name(lm) != "", "the HUD names a %s lie" % lm)


## A full sand wedge onto a green with top, normal and back spin: how far
## it runs after it first lands.
func _spin_on_green() -> void:
	var done := false
	for ci in CourseCatalog.course_count():
		for h in 18:
			var lay := HoleLayout.new(ci, h)
			var w := HoleWorld.create_physics_only(lay)
			var dir := (lay.pin - lay.tee_pos).normalized()
			var sp0 := ShotMaker.params(11, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
			# Find where a stock wedge lands from 100 m back, then move the
			# start so it lands 3 m short of the pin.
			var st2 := lay.pin - dir * 100.0
			var from := Vector3(st2.x, w.terrain.height(st2.x, st2.y) + BallPhysics.RADIUS, st2.y)
			var c := ShotMaker.carry_point(w, from, dir, sp0)
			var land_d := Vector2(c.x - from.x, c.z - from.z).length()
			st2 = lay.pin - dir * (land_d + 3.0)
			from = Vector3(st2.x, w.terrain.height(st2.x, st2.y) + BallPhysics.RADIUS, st2.y)
			var rolls := []
			var all_green := true
			for sm in [-1, 0, 1]:
				var sp := ShotMaker.params(11, 1.0, HoleLayout.Surf.FAIRWAY, sm, 0.0, 0)
				var b := BallPhysics.new(w)
				b.use_trees = false
				b.use_cup = false
				b.launch(from, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
				var t := 0.0
				var land := Vector3.ZERO
				var landed := false
				while b.is_moving() and t < 30.0:
					b.step(1.0 / 60.0)
					t += 1.0 / 60.0
					if not landed and b.state != BallPhysics.State.FLYING:
						landed = true
						land = b.pos
						if b.surface_at(b.pos) != HoleLayout.Surf.GREEN:
							all_green = false
				rolls.append(Vector2(b.pos.x - land.x, b.pos.z - land.z).dot(dir))
			if not all_green:
				continue
			print("  SW onto the green (course %d hole %d): runs %.1f m with top spin, %.1f m normal, %.1f m with back spin" % [ci, h + 1, rolls[0], rolls[1], rolls[2]])
			_check(rolls[2] < rolls[1] and rolls[1] < rolls[0], "more back spin stops a wedge sooner on the green")
			_check(rolls[2] < 2.5, "a back-spin wedge checks up within a couple of metres (round 73 greens)")
			done = true
			break
		if done:
			break
	_check(done, "found a green to test spin on")


func _lie_odds() -> void:
	var n := 4000
	var rough := {"": 0, "flier": 0, "sitting": 0}
	var divots := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 94
	for i in n:
		var p := Vector3(rng.randf_range(-400.0, 400.0), 0.0, rng.randf_range(-400.0, 400.0))
		rough[ShotMaker.lie_mod_at(HoleLayout.Surf.ROUGH, p, false)] += 1
		if ShotMaker.lie_mod_at(HoleLayout.Surf.FAIRWAY, p, false) == "divot":
			divots += 1
	print("  lies from %d spots: rough flier %d, sitting up %d; fairway divot %d" % [n, rough["flier"], rough["sitting"], divots])
	_check(absf(float(rough["flier"]) / n - 0.10) < 0.03, "about 1 in 10 rough lies is a flier")
	_check(absf(float(rough["sitting"]) / n - 0.16) < 0.04, "about 1 in 6 rough lies sits up")
	_check(absf(float(divots) / n - 0.05) < 0.02, "about 1 in 20 fairway lies is in a divot")


## Putts of 3-9 m toward the hole on several greens: the read's uphill and
## downhill length, and whether aiming off by its break helps.
func _putt_reads() -> void:
	var up_ok := 0
	var up_n := 0
	var down_ok := 0
	var down_n := 0
	var better := 0
	var tried := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for ci in CourseCatalog.course_count():
		for h in [0, 4, 9, 14]:
			var lay := HoleLayout.new(ci, h)
			var w := HoleWorld.create_physics_only(lay)
			for k in 4:
				var ang := rng.randf() * TAU
				var d := rng.randf_range(3.0, 9.0)
				var p2 := lay.pin + Vector2.from_angle(ang) * d
				var g := w.terrain.height(p2.x, p2.y)
				if lay.surface_at(p2, g) != HoleLayout.Surf.GREEN:
					continue
				var from := Vector3(p2.x, g + BallPhysics.RADIUS, p2.y)
				var info := ShotMaker.putt_info(w, from, lay.pin, HoleLayout.Surf.GREEN)
				var words := ShotMaker.putt_words(info)
				var rise: float = info["rise"]
				if rise > 0.04:
					up_n += 1
					if float(info["plays"]) > d:
						up_ok += 1
				elif rise < -0.04:
					down_n += 1
					if float(info["plays"]) < d:
						down_ok += 1
				var brk: float = info["brk"]
				if absf(brk) < 0.08:
					continue
				# Aim straight, then aim off by the read's break (the
				# opposite way, by the angle it bends), at the read's length.
				var dir := (lay.pin - p2).normalized()
				var pr := Clubs.PUTT_RANGES.size() - 1
				var pw := minf(float(info["plays"]) / Clubs.PUTT_RANGES[pr], 1.0)
				var miss0 := _putt_miss(w, from, dir, pw, pr, lay.pin)
				var off := -atan2(brk, d)
				var miss1 := _putt_miss(w, from, dir.rotated(off), pw, pr, lay.pin)
				tried += 1
				if miss1 < miss0:
					better += 1
				print("  c%d h%d %.1f m: %s / %s  -> straight misses by %.2f m, aimed off %.2f m" % [ci, h + 1, d, words[0], words[1], miss0, miss1])
	print("  uphill reads longer %d of %d, downhill shorter %d of %d, aiming off helped %d of %d" % [up_ok, up_n, down_ok, down_n, better, tried])
	_check(up_n == 0 or up_ok >= ceili(up_n * 0.8), "uphill putts read as playing longer")
	_check(down_n == 0 or down_ok >= ceili(down_n * 0.8), "downhill putts read as playing shorter")
	_check(tried >= 4, "found breaking putts to try")
	_check(better >= ceili(tried * 0.75), "aiming off by the read's break finishes nearer the hole")


## How far from the hole a putt stops (the cup left out, so it rolls on).
func _putt_miss(w: HoleWorld, from: Vector3, dir: Vector2, pw: float, pr: int, pin: Vector2) -> float:
	var sp := ShotMaker.params(Clubs.PUTTER, pw, HoleLayout.Surf.GREEN, 0, 0.0, pr)
	var b := BallPhysics.new(w)
	b.use_trees = false
	b.use_cup = false
	b.launch(from, dir, sp["speed"], 0.0, 0.0, 0.0)
	var best := 1e9
	var t := 0.0
	while b.is_moving() and t < 15.0:
		b.step(1.0 / 60.0)
		t += 1.0 / 60.0
		best = minf(best, Vector2(b.pos.x - pin.x, b.pos.z - pin.y).length())
	# Closest pass and where it stopped both count: a good read rolls over
	# the hole and stops near it.
	return best + 0.25 * Vector2(b.pos.x - pin.x, b.pos.z - pin.y).length()


## The Putting aids setting saves and loads, and the putt line's share
## follows the swing setting (Easy shows the most, Tour the least).
func _settings() -> void:
	var keep := Game.load_putt_aids()
	var cfg := ConfigFile.new()
	var had := cfg.load(Championship.SETTINGS) == OK and cfg.has_section_key("play", "putt_aids")
	Game.save_putt_aids(1)
	_check(Game.load_putt_aids() == 1, "Putting aids saves and loads")
	Game.save_putt_aids(keep)
	_check(Game.load_putt_aids() == keep, "Putting aids restored")
	if not had:
		# Leave the settings file as it was.
		var c2 := ConfigFile.new()
		if c2.load(Championship.SETTINGS) == OK:
			c2.erase_section_key("play", "putt_aids")
			c2.save(Championship.SETTINGS)
	_check(ShotMaker.PUTT_SHOW[0] > ShotMaker.PUTT_SHOW[1] and ShotMaker.PUTT_SHOW[1] > ShotMaker.PUTT_SHOW[2], "the putt line is longest on Easy and shortest on Tour")
	var w := ShotMaker.putt_words({"rise": 0.1, "plays": 6.0, "brk": -0.3, "dist": 5.0})
	_check(w[0] == "4 IN UPHILL · PLAYS 20 FT" and w[1] == "BREAKS 12 IN RIGHT TO LEFT", "putt words read %s / %s" % [w[0], w[1]])
