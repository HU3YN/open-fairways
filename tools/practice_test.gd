extends SceneTree
## Round 43: practice mode. Starts practice on a course with the computer
## swinging, and checks that each ball comes back to the spot with the
## club kept, nothing is counted, keys 1 to 6 move the spot, N goes to the
## next hole, and the round in progress (if any) isn't touched.
## Run: godot --headless --path . --script tools/practice_test.gd -- --practice --autoplay --quality 0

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


func _wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		await process_frame


func _init() -> void:
	var saved_before := SavedRound.load_round("play")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main, saved_before)


func _until_aim(game: Game, sec: float) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(sec * 1000.0):
		await process_frame
		if game.state == Game.S.AIM:
			return true
	return false


func _run(main: Node, saved_before: Dictionary) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game.practice and not game.save_progress, "practice mode starts, nothing saved")
	if game.help_open:
		game._toggle_help(false)
	var spot := game.ball_pos
	_check(Vector2(spot.x, spot.z).distance_to(game.layout.tee_pos) < 0.5, "first spot is the tee")
	# The computer hits three from the tee: each comes back, nothing counted.
	for n in 3:
		var t0 := Time.get_ticks_msec()
		while game.state == Game.S.AIM and Time.get_ticks_msec() - t0 < 30000:
			await process_frame
		var club_hit := game.club
		var ok: bool = await _until_aim(game, 90.0)
		_check(ok and game.ball_pos.distance_to(spot) < 0.05 and game.strokes == 0 and game.club == club_hit,
			"ball %d back on the tee with the %s, strokes %d" % [n + 1, Clubs.get_club(game.club)["name"], game.strokes])
	_check(game.scores.all(func(s): return s == null), "no hole scored")
	game.autoplay = false
	for k in [KEY_2, KEY_4, KEY_5, KEY_6]:
		await _until_aim(game, 30.0)
		await _key(k)
		await _wait(0.3)
		var name: String = Game.PRAC_SPOTS[k - KEY_1]
		var d := game._dist_to_pin() * ShotMaker.YD
		var ok2 := false
		match k:
			KEY_2: ok2 = d > 120.0 and d < 175.0 or d > game.layout.yards * 0.9
			KEY_4: ok2 = d > 35.0 and d < 65.0
			KEY_5: ok2 = game.lie != HoleLayout.Surf.GREEN and game.lie != HoleLayout.Surf.SAND and d < 60.0
			KEY_6: ok2 = game.lie == HoleLayout.Surf.GREEN and d > 4.0 and d < 8.0 and game.club == Clubs.PUTTER
		_check(game._prac_k == k - KEY_1 and ok2, "key %d: %s, %d yds out on %s" % [k - KEY_1 + 1, name, roundi(d), HoleLayout.SURF_NAMES[game.lie]])
	var h0 := game.hole_k
	await _key(KEY_N)
	await _until_aim(game, 60.0)
	await _wait(0.5)
	_check(game.hole_k == (h0 + 1) % game.holes.size() and game.lie == HoleLayout.Surf.GREEN, "N: next hole, same spot kind (putt)")
	var saved_after := SavedRound.load_round("play")
	_check(saved_after.hash() == saved_before.hash(), "the free-play round in progress is untouched")
	print("PRACTICE TEST DONE, fails: %d" % fails)
	quit()
