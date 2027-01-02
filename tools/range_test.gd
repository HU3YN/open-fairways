extends SceneTree
## Round 112: the driving range. Starts the range on a course, checks the
## range is built (target greens, flags, the 300-yard green as the last
## target), the hint stays short, N and the pad's left stick step the
## target and aim at it, then hits balls with four clubs through the
## normal input path (keys pick the club, the computer swings) and checks
## each comes back to the tee with nothing counted, the read-out shows
## seven numbers, and the distances make sense (driver longest, then the
## 7 iron, the pitching wedge and the sand wedge). Ends with Esc and Main
## menu, which must bring the start menu back.
## Run: godot --headless --path . --script tools/range_test.gd -- --range --autoplay --quality 0 --course 1

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame
		await process_frame


func _pad(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame
		await process_frame


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _until_aim(game: Game, sec: float) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(sec * 1000.0):
		await process_frame
		if game.state == Game.S.AIM and not game.cam.gliding():
			return true
	return false


func _aim_error_deg(game: Game) -> float:
	var from := Vector2(game.ball_pos.x, game.ball_pos.z)
	var to := (game.layout.pin - from).normalized()
	return rad_to_deg(absf(game.aim_dir.angle_to(to)))


func _run(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	game.autoplay = false
	if game.help_open:
		game._toggle_help(false)
	_check(game.driving_range and game.practice and not game.save_progress, "the range starts, nothing saved")
	var rn: DrivingRange = game.range_node
	_check(rn != null and game.layout.is_range and rn.targets.size() == 6, "range scenery built: %d targets" % (rn.targets.size() if rn else 0))
	var yards: Array = []
	for t in rn.targets:
		yards.append(int(t["yards"]))
	_check(yards == [50, 100, 150, 200, 250, 300], "targets at %s yards" % str(yards))
	# Each target green is where its board says, measured from the tee.
	var ok_d := true
	for t in rn.targets:
		var d: float = (t["pos"] as Vector2).distance_to(game.layout.tee_pos) * ShotMaker.YD
		ok_d = ok_d and absf(d - float(t["yards"])) < 3.0
	_check(ok_d, "each target is its yardage from the tee")
	var spot := game.ball_pos
	_check(Vector2(spot.x, spot.z).distance_to(game.layout.tee_pos) < 0.5 and game.lie == HoleLayout.Surf.TEE, "the ball is on the tee line (%s)" % HoleLayout.SURF_NAMES[game.lie])
	var hint: String = game.hud.hint_label.text + game.hud.hint_more.text
	_check(hint.count("·") <= 3, "short hint: %s" % hint.replace("\n", " "))
	_check(_aim_error_deg(game) < 0.5, "aimed at the %d target (%.2f deg off)" % [int(rn.targets[game._range_t]["yards"]), _aim_error_deg(game)])
	# N steps the target; the aim and the hole card follow.
	var t0 := game._range_t
	await _key(KEY_N)
	await _until_aim(game, 20.0)
	_check(game._range_t == (t0 + 1) % 6 and game.layout.pin == rn.targets[game._range_t]["pos"] and _aim_error_deg(game) < 0.5
		and game.hud.hole_title.text == str(rn.targets[game._range_t]["yards"]),
		"N: next target %s yds, aimed at it, card says %s" % [str(rn.targets[game._range_t]["yards"]), game.hud.hole_title.text])
	var t1 := game._range_t
	await _pad(JOY_BUTTON_LEFT_STICK)
	await _until_aim(game, 20.0)
	_check(game._range_t == (t1 + 1) % 6, "pad left stick: next target")
	game._on_menu("prac_spot")
	await _until_aim(game, 20.0)
	_check(game._range_t == (t1 + 2) % 6, "pause menu Next target")
	# Go to the 300-yard target so every club gets a full swing.
	while game._range_t != 5:
		await _key(KEY_N)
		await _until_aim(game, 20.0)
	var carries := {}
	var plan := [Clubs.DRIVER, 6, 9, 11]      # driver, 7 iron, pitching wedge, sand wedge
	for c in plan:
		for i in 14:
			if game.club == c:
				break
			await _key(KEY_E)
		_check(game.club == c, "E picks the %s" % Clubs.get_club(c)["name"])
		var balls0: int = game._range_balls
		game.autoplay = true
		var tw := Time.get_ticks_msec()
		# The computer swings (all three presses), then leaves the next ball to us.
		while game.state in [Game.S.AIM, Game.S.BACKSWING, Game.S.RETURN] and Time.get_ticks_msec() - tw < 40000:
			await process_frame
		game.autoplay = false
		# Round 119: while the result shows, the ball is drawn where it
		# stopped (far down the range, with the ring round it), not back on
		# the tee; the next ball comes after that.
		var seen_rest := false
		var tr := Time.get_ticks_msec()
		while Time.get_ticks_msec() - tr < 60000 and game.state != Game.S.RESULT:
			await process_frame
		for k in 5:
			await process_frame
		if game.state == Game.S.RESULT:
			var drawn: Vector3 = game.vis.ball_mesh.global_position
			seen_rest = drawn.distance_to(spot) > 40.0 and game.vis.ring.visible and game.vis.ring.global_position.distance_to(drawn) < 0.5
		_check(seen_rest, "%s: the ball stays where it stopped (ring round it) until the next ball" % Clubs.get_club(c)["name"])
		var back: bool = await _until_aim(game, 90.0)
		_check(not game.vis.ring.visible or game.vis.show_arc, "the ring leaves with the next ball")
		var items: Array = game.hud.shot_strip.items
		var carry := int(String(items[0][1])) if items.size() > 0 else -1
		carries[c] = carry
		_check(back and game.ball_pos.distance_to(spot) < 0.05 and game.strokes == 0 and game.club == c and game._range_balls == balls0 + 1,
			"%s: carry %d, ball back on the tee with the same club" % [Clubs.get_club(c)["name"], carry])
		var labels: Array = []
		for it in items:
			labels.append(it[0])
		_check(labels == ["CARRY", "TOTAL", "SPEED", "LAUNCH", "PEAK", "CURVE", "SIDE"] and game.hud.shot_strip.visible,
			"read-out: %s" % "  ".join(items.map(func(it): return "%s %s" % [it[0], it[1]])))
	var dr: int = carries[Clubs.DRIVER]
	var i7: int = carries[6]
	var pw: int = carries[9]
	var sw: int = carries[11]
	_check(dr > 200 and dr < 320, "driver carry %d is a drive" % dr)
	_check(i7 > 120 and i7 < 200 and pw > 90 and pw < 160 and sw > 60 and sw < 135, "iron and wedges in range: 7i %d, PW %d, SW %d" % [i7, pw, sw])
	_check(dr > i7 and i7 > pw and pw > sw, "driver longer than the 7 iron, longer than the wedges")
	_check(game.scores.all(func(s): return s == null), "nothing scored")
	# Esc, then Main menu (the controls card, shown once on the first aim
	# of a session, would take the Esc first).
	if game.help_open:
		game._toggle_help(false)
	await _key(KEY_ESCAPE)
	_check(game.paused, "Esc pauses the range")
	game._on_menu("menu")
	for i in 60:
		await process_frame
	_check(main.get("menu") != null and main.get("game") == null, "Main menu goes back to the start menu")
	print("RANGE TEST DONE, fails: %d" % fails)
	quit()
