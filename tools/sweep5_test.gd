extends SceneTree
## Round 97: a fifth sweep, over rounds 90 to 95 (celebrations and the
## putting routine, the Putting aids setting and the putt read, divot and
## sitting-up lies, the practice green and its furniture) and long sessions.
##
## SWEEP=putt (default): the putt read on every green of every course, from
##   the green, the collar, the fairway and the rough, at 1 to 60 m: the
##   "plays like" length is never more than the putter's longest range or
##   the putt itself (whichever is longer), never under 0.4 of the putt,
##   and the break is never more than 0.4 of the putt; the words for an
##   over-long read say "+". Physics only, no game.
##   Run: godot --headless --path . --script tools/sweep5_test.gd
## SWEEP=long: a whole round of 18 holes in party mode played by the
##   computer: the node, object and orphan counts, the sound players and the
##   tweens stay level from hole to hole (no leak), and a gimme after a long
##   missed putt is not taken for a long putt holed.
##   Run: SWEEP=long godot --headless --fixed-fps 30 --path . --script tools/sweep5_test.gd -- --quick --course 1 --players 2 --autoplay --quality 0
##   (--fixed-fps 30 plays it faster than real time: about 4 minutes, not
##   over an hour on a busy machine.)
## SWEEP=cart: Free roam's cart and round 95's furniture, every hole of
##   every course: the cart starts clear of the furniture and drives its
##   first 30 m of path without a prop in the way; driven straight at the
##   practice green it stops at the collar ("green"); driven at the bench,
##   ball washer, signs and yardage posts it stops short of each.
##   Run: SWEEP=cart godot --headless --path . --script tools/sweep5_test.gd [-- course]
## SWEEP=replay: a holed ball's highlight doesn't play a second time when R
##   played the replay by hand during the wait (party mode, nothing saved).
##   Run: SWEEP=replay godot --headless --path . --script tools/sweep5_test.gd -- --quick --course 1 --players 2 --holes 1 --autoplay --quality 0
## Prints SWEEP5 lines and "SWEEP5 TEST DONE, fails: N".

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	match OS.get_environment("SWEEP"):
		"long":
			_run_long()
		"cart":
			_run_cart()
		"replay":
			_run_replay()
		_:
			_run_putt()


func _finish() -> void:
	print("SWEEP5 TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


# ---------------------------------------------------------------------------
# SWEEP=putt
# ---------------------------------------------------------------------------

func _run_putt() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var reach: float = Clubs.PUTT_RANGES[Clubs.PUTT_RANGES.size() - 1]
	var n := 0
	var bad_plays := 0
	var bad_brk := 0
	var bad_words := 0
	var worst_ft := 0
	for ci in CourseCatalog.course_count():
		for h in 18:
			var lay := HoleLayout.new(ci, h)
			var w := HoleWorld.create_physics_only(lay)
			for k in 8:
				var ang := rng.randf() * TAU
				var d := rng.randf_range(1.0, 50.0) if k < 6 else rng.randf_range(30.0, 60.0)
				var p2 := lay.pin + Vector2.from_angle(ang) * d
				var g := w.terrain.height(p2.x, p2.y)
				var s := lay.surface_at(p2, g)
				if s == HoleLayout.Surf.WATER or s == HoleLayout.Surf.SAND or s == HoleLayout.Surf.OOB:
					continue
				var from := Vector3(p2.x, g + BallPhysics.RADIUS, p2.y)
				var info := ShotMaker.putt_info(w, from, lay.pin, s)
				var words := ShotMaker.putt_words(info)
				n += 1
				var plays: float = info["plays"]
				var brk: float = info["brk"]
				worst_ft = maxi(worst_ft, roundi(plays * 3.281))
				if plays > maxf(reach, d) + 0.01 or plays < d * 0.4 - 0.01:
					bad_plays += 1
					print("  plays out of range: c%d h%d surface %d, %.1f m plays %.1f m" % [ci, h + 1, s, d, plays])
				if absf(brk) > maxf(d * ShotMaker.BRK_LIMIT, 0.3) + 0.01:
					bad_brk += 1
					print("  break out of range: c%d h%d surface %d, %.1f m breaks %.1f m" % [ci, h + 1, s, d, brk])
				if info.get("plays_over", false) and not String(words[0]).contains("+ FT"):
					bad_words += 1
				if info.get("brk_over", false) and not String(words[1]).contains("+"):
					bad_words += 1
	print("SWEEP5 putt reads: %d, longest 'plays' %d ft" % [n, worst_ft])
	_check(n > 300, "read %d putts" % n)
	_check(bad_plays == 0, "every 'plays like' length is between 0.4 of the putt and the longer of the putt and the putter's range (%d out)" % bad_plays)
	_check(bad_brk == 0, "every break is within 0.4 of the putt (%d out)" % bad_brk)
	_check(bad_words == 0, "a capped read says so with a '+' (%d without)" % bad_words)
	# A flat 50 m putt (longer than the putter's longest range) reads its
	# own length, not more: the capped stroke is allowed for.
	var wf := ShotMaker.putt_words({"rise": 0.0, "plays": reach, "plays_over": true, "brk": 2.0, "brk_over": true, "dist": 30.0})
	_check(wf[0] == "LEVEL · PLAYS 131+ FT" and wf[1] == "BREAKS 6+ FT LEFT TO RIGHT", "capped words read %s / %s" % [wf[0], wf[1]])
	_finish()


# ---------------------------------------------------------------------------
# SWEEP=long
# ---------------------------------------------------------------------------

func _count_kind(n: Node, out: Dictionary) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
		out["audio"] = int(out.get("audio", 0)) + 1
		if (n as Node).get("playing"):
			out["audio_on"] = int(out.get("audio_on", 0)) + 1
	elif n is Timer:
		out["timer"] = int(out.get("timer", 0)) + 1
	for c in n.get_children():
		_count_kind(c, out)


func _sample(game: Game) -> Dictionary:
	var out := {
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"mem_mb": roundi(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
		"tweens": get_processed_tweens().size(),
		"game_kids": game.get_child_count(),
	}
	_count_kind(root, out)
	return out


func _run_long() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game != null and game.party_size >= 2, "a party round is under way")
	if game == null:
		_finish()
		return
	# A gimme after a long putt that missed: the hole is not finished with
	# that long putt's length (no long-putt achievement, career long putt,
	# cap-touch celebration or long-putt highlight for a tap-in).
	var samples: Array = []
	var last := -1
	var t0 := Time.get_ticks_msec()
	var gimme_done := false
	while game.state != Game.S.ROUND_DONE and Time.get_ticks_msec() - t0 < 3000000:
		await process_frame
		if game.state == Game.S.AIM and game.strokes == 0 and game.cur_player == 0 and game.hole_k != last:
			last = game.hole_k
			# Let the hole settle a moment, then sample.
			for f in 30:
				await process_frame
			var s := _sample(game)
			s["hole"] = game.hole_k + 1
			samples.append(s)
			print("SWEEP5 hole %d: %s" % [game.hole_k + 1, s])
		if not gimme_done and game.state == Game.S.AIM and game.lie == HoleLayout.Surf.GREEN and game.hole_k >= 1:
			gimme_done = true
			var pin3 := Vector3(game.layout.pin.x, 0.0, game.layout.pin.y)
			var near := pin3 + Vector3(0.5, 0.0, 0.0)
			near.y = game.world.terrain.height(near.x, near.z) + BallPhysics.RADIUS
			if game.layout.surface_at(Vector2(near.x, near.z), near.y) == HoleLayout.Surf.GREEN:
				game.ball_pos = near
				game.shot_dist0 = 14.0     # as if the last putt was from 46 ft
				game._take_gimme()
				_check(game.shot_dist0 < 1.0, "a gimme is the hole's last stroke at its own length (%.2f m), not the long putt before it" % game.shot_dist0)
			else:
				gimme_done = false
	_check(game.state == Game.S.ROUND_DONE, "the 18 holes finished (%d sampled)" % samples.size())
	_check(gimme_done, "tried a gimme after a long putt")
	if samples.size() >= 6:
		# Compare the third hole (everything warmed up) with the last: a
		# leak grows by every hole; the hole's own world may differ a little.
		var a: Dictionary = samples[2]
		var b: Dictionary = samples[-1]
		var holes := float(int(b["hole"]) - int(a["hole"]))
		for k in ["nodes", "objects", "orphans", "audio", "audio_on", "timer", "tweens", "game_kids", "resources", "mem_mb"]:
			var va := int(a.get(k, 0))
			var vb := int(b.get(k, 0))
			print("SWEEP5 %s: hole %d %d, hole %d %d (%+.1f a hole)" % [k, a["hole"], va, b["hole"], vb, (vb - va) / holes])
		var mx := {}
		for s in samples.slice(2):
			for k in s:
				mx[k] = maxi(int(mx.get(k, 0)), int(s[k]))
		_check(int(b["orphans"]) <= int(a["orphans"]) + 20, "orphan nodes don't pile up (%d -> %d)" % [a["orphans"], b["orphans"]])
		_check(int(b.get("audio", 0)) <= int(a.get("audio", 0)) + 4, "sound players don't pile up (%d -> %d)" % [a.get("audio", 0), b.get("audio", 0)])
		_check(int(b.get("audio_on", 0)) <= int(mx.get("audio_on", 0)) and int(mx.get("audio_on", 0)) <= int(a.get("audio_on", 0)) + 8, "sounds playing at a tee stay level (%d, most %d)" % [b.get("audio_on", 0), mx.get("audio_on", 0)])
		_check(int(b["tweens"]) <= int(a["tweens"]) + 4, "tweens don't pile up (%d -> %d)" % [a["tweens"], b["tweens"]])
		_check(int(b["game_kids"]) <= int(a["game_kids"]) + 2, "the game's children don't pile up (%d -> %d)" % [a["game_kids"], b["game_kids"]])
		_check(float(int(b["nodes"]) - int(a["nodes"])) < 0.25 * float(a["nodes"]), "the node count stays level (%d -> %d)" % [a["nodes"], b["nodes"]])
		_check(float(int(b["objects"]) - int(a["objects"])) < 0.25 * float(a["objects"]), "the object count stays level (%d -> %d)" % [a["objects"], b["objects"]])
	_finish()


# ---------------------------------------------------------------------------
# SWEEP=cart
# ---------------------------------------------------------------------------

func _new_cart(world: HoleWorld, life: CourseLife, at: Vector2, face: Vector2) -> CartDrive:
	var cart := CartDrive.new(world, at, face)
	cart.path_line = world.furniture.path_line
	cart.more_paths = world.furniture.extra_paths
	var fur := world.furniture
	cart.extra_block = func(q: Vector2) -> String:
		var e := life.cart_blocked(q, null)
		return e if e != "" else fur.cart_blocked(q)
	return cart


## Drives straight on (throttle full, wheel centred) for up to `secs`:
## [what stopped it or "", whether its front was ever `inside`].
func _drive(cart: CartDrive, secs: float, inside: Callable) -> Array:
	var t := 0.0
	var was_in := false
	while t < secs:
		cart.step(1.0 / 30.0, 1.0, 0.0, false)
		t += 1.0 / 30.0
		was_in = was_in or bool(inside.call(cart.pos + cart.forward() * CartDrive.HALF_L))
		if cart.blocked_by != "":
			return [cart.blocked_by, was_in]
	return ["", was_in]


func _run_cart() -> void:
	var stub := Node3D.new()
	root.add_child(stub)
	var cam := Camera3D.new()
	root.add_child(cam)
	await process_frame
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else range(CourseCatalog.course_count())
	var spawn_bad := 0
	var path_bad := 0
	var pg_n := 0
	var pg_bad := 0
	var prop_n := 0
	var prop_bad := 0
	for c in courses:
		for h in 18:
			var lay := HoleLayout.new(c, h)
			var world := HoleWorld.create(lay, 0)
			stub.add_child(world)
			var life := CourseLife.new()
			world.add_child(life)
			life.setup(world, 0)
			var fur := world.furniture
			fur.build()
			var tag := "c%d h%d" % [c, h + 1]
			var line: PackedVector2Array = fur.path_line
			# The cart where the game puts it (game.gd _spawn_cart).
			var at := lay.tee_pos + HoleLayout.right_of(lay.route_dir(0.0)) * 9.0
			var face := lay.route_dir(0.0)
			if line.size() >= 4:
				at = line[0]
				face = (line[3] - line[0]).normalized()
			var e := fur.cart_blocked(at + face * CartDrive.HALF_L)
			if e != "":
				spawn_bad += 1
				print("  %s: the cart starts against the %s" % [tag, e])
			# Its first 30 m of path, steering along it.
			if line.size() >= 8:
				var cart := _new_cart(world, life, at, face)
				var k := 1
				var t := 0.0
				var hit := ""
				while t < 12.0 and k < line.size() and line[0].distance_to(cart.pos) < 30.0:
					while k < line.size() - 1 and line[k].distance_to(cart.pos) < 3.0:
						k += 1
					var to := line[k] - cart.pos
					var turn := clampf(-cart.forward().angle_to(to) * 2.0, -1.0, 1.0)
					cart.step(1.0 / 30.0, 0.7, turn, false)
					t += 1.0 / 30.0
					if cart.blocked_by != "" and fur.cart_blocked(cart.pos + cart.forward() * CartDrive.HALF_L) != "":
						hit = cart.blocked_by
						break
				if hit != "":
					path_bad += 1
					print("  %s: the %s blocks the cart path %.0f m from its start" % [tag, hit, line[0].distance_to(cart.pos)])
			# Straight at the practice green from 18 m out on four sides.
			if fur.pg_center != Vector2.INF:
				for a in 4:
					var dirv := Vector2.from_angle(a * TAU / 4.0 + 0.4)
					var start := fur.pg_center + dirv * 18.0
					var cart := _new_cart(world, life, start, -dirv)
					if fur.cart_blocked(start + -dirv * CartDrive.HALF_L) != "" or life.cart_blocked(start, null) != "":
						continue
					# It may stop for a tree or the clubhouse first; it must
					# never reach the green itself.
					var on_green := func(f: Vector2) -> bool:
						var lx := (f - fur.pg_center).dot(fur._pg_ax) / CourseFurniture.PG_HALF.x
						var lz := (f - fur.pg_center).dot(fur._pg_az) / CourseFurniture.PG_HALF.y
						return lx * lx + lz * lz < 1.0
					var r := _drive(cart, 8.0, on_green)
					pg_n += 1
					if r[1]:
						pg_bad += 1
						print("  %s: the cart drove onto the practice green (stopped by '%s')" % [tag, r[0]])
			# Straight at each upright prop from 7 m out.
			for i in fur.solids.size():
				var sp := Vector2(fur.solids[i].x, fur.solids[i].y)
				var rr: float = fur.solids[i].z
				for a in 2:
					var dirv := Vector2.from_angle(a * PI + 0.3 + i)
					var start := sp + dirv * 7.0
					if fur.cart_blocked(start + -dirv * CartDrive.HALF_L) != "" or life.cart_blocked(start, null) != "":
						continue
					var cart := _new_cart(world, life, start, -dirv)
					var r := _drive(cart, 5.0, func(f: Vector2) -> bool: return f.distance_to(sp) < rr)
					prop_n += 1
					if r[1]:
						prop_bad += 1
						print("  %s: the cart drove through the %s (stopped by '%s')" % [tag, fur.solid_kinds[i], r[0]])
			world.free()
			await process_frame
	print("SWEEP5 cart: practice green runs %d, prop runs %d" % [pg_n, prop_n])
	_check(spawn_bad == 0, "the cart never starts against the furniture (%d holes)" % spawn_bad)
	_check(path_bad == 0, "no prop blocks the first 30 m of the cart path (%d holes)" % path_bad)
	_check(pg_n >= 8 and pg_bad == 0, "the cart stops at the practice green's collar (%d of %d drove on)" % [pg_bad, pg_n])
	_check(prop_n >= 100 and prop_bad == 0, "the cart stops short of the benches, signs and posts (%d of %d drove through)" % [prop_bad, prop_n])
	_finish()


# ---------------------------------------------------------------------------
# SWEEP=replay
# ---------------------------------------------------------------------------

func _run_replay() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game != null and game.party_size >= 2, "a party round (nothing is saved)")
	var t0 := Time.get_ticks_msec()
	while game.strokes < 1 and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
	game.hold_aim = true
	while not (game.state == Game.S.AIM and game._replay_ready()) and Time.get_ticks_msec() - t0 < 240000:
		await process_frame
	_check(game._replay_ready(), "the tee shot can be replayed")
	# As if that shot had been a long putt holed, played by a person: the
	# highlight waits; R plays the replay by hand at once and it ends
	# before the wait is over.
	game.autoplay = false
	game.highlights = 1
	game.club = Clubs.PUTTER
	game.shot_dist0 = 12.0
	game.strokes = game.layout.par
	game._hole_finished(false)
	_check(game.state == Game.S.HOLE_DONE, "the hole is finished")
	game._start_replay()
	var w := Time.get_ticks_msec()
	while Time.get_ticks_msec() - w < 500:
		await process_frame
	_check(game.state == Game.S.REPLAY, "R plays the replay")
	game._end_replay()
	var again := false
	w = Time.get_ticks_msec()
	while Time.get_ticks_msec() - w < 3000:
		await process_frame
		if game.state == Game.S.REPLAY and Time.get_ticks_msec() - w > 400:
			again = true
	_check(not again, "the highlight doesn't play it a second time (state %d)" % game.state)
	_finish()
