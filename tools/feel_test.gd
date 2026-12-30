extends SceneTree
## Round 103: how the swing and the time between shots feel.
##  1. A click is acted on in the very next frame (the meter reacts at once).
##  2. A short swing: the falling marker hangs at the top so it reaches the
##     line no sooner than Game.RETURN_MIN_T after the power click, and a tap
##     on the line then is a good strike (it used to be long past it).
##  3. The meter says how many milliseconds early or late the tap was.
##  4. A tap while the shot's result is up moves straight on.
##  5. A tap while the camera swings round into the stance hurries it, never
##     starts the swing, and the next tap swings as usual.
##  6. The club's swish peaks just before the strike, not at the start of the
##     downswing.
##  7. A tap on the aim key nudges the aim; holding it comes up to full speed.
## Run: godot --headless --path . --script tools/feel_test.gd -- --quick --course 0 --quality 0

var fails := 0


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _click() -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = Vector2(400, 300)
		Input.parse_input_event(e)
	Input.flush_buffered_events()


func _wait(sec: float) -> void:
	var t0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < int(sec * 1e6):
		await process_frame


func _wait_until_us(t: int) -> void:
	while Time.get_ticks_usec() < t:
		await process_frame


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _to_aim(game: Game) -> void:
	for i in 20000:
		await process_frame
		if game.state == Game.S.AIM and not game.cam.gliding() and not game.golfer.walking() and Time.get_ticks_usec() > game._input_block_us:
			return


func _run(main: Node) -> void:
	var game: Game = null
	for i in 3000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
		if game and game.state == Game.S.FLYOVER and game.state_t > 0.5:
			_click()
	_check(game != null and game.state == Game.S.AIM, "reached aim")
	if game.help_open:
		game._toggle_help(false)
	game.rides = false
	game.highlights = 0
	game.sfx.log_plays = true
	await _wait(0.6)
	await _to_aim(game)

	# 7. Aim: a short hold turns slowly, a long one at full speed.
	var a0: Vector2 = game.aim_dir
	Input.action_press("aim_right")
	await _wait(0.1)
	var a1: Vector2 = game.aim_dir
	await _wait(0.6)
	var a2: Vector2 = game.aim_dir
	await _wait(0.2)
	var a3: Vector2 = game.aim_dir
	Input.action_release("aim_right")
	await process_frame
	var full := 0.22 if game.club == Clubs.PUTTER else 0.45
	var early_rate := absf(a0.angle_to(a1)) / 0.1
	var late_rate := absf(a2.angle_to(a3)) / 0.2
	_check(early_rate < full * 0.6, "a short press nudges the aim (%.3f rad/s, full %.2f)" % [early_rate, full])
	_check(absf(late_rate - full) < full * 0.15, "holding comes up to full speed (%.3f rad/s)" % late_rate)
	game.aim_dir = a0
	game._place_golfer()
	game.preview_dirty = true
	await _wait(0.3)

	# 1. Latency: the click starts the backswing in the next frame.
	_click()
	await process_frame
	var started := game.state == Game.S.BACKSWING
	await process_frame
	_check(started and game.hud.meter.power > 0.0, "the click starts the meter in the next frame (state %s, power %.3f)" % [Game.S.keys()[game.state], game.hud.meter.power])
	# 2. A short swing: lock at about 10 % power.
	var t_start: int = Time.get_ticks_usec()
	await _wait_until_us(t_start + 150000)
	_click()
	var t_lock := Time.get_ticks_usec()
	await process_frame
	_check(game.state == Game.S.RETURN, "the second click locks the power in the next frame (state %s)" % Game.S.keys()[game.state])
	var p: float = game.locked_power
	var rate: float = game.return_rate
	print("  locked %.3f, marker falls at %.3f bars/s, the line %.0f ms after the click before round 103" % [p, rate, p / rate * 1000.0])
	# The marker must still be above the sweet spot a little before the line.
	var zone: float = Hud.SwingMeter.ZONE * game.hud.meter.zone_scale
	await _wait_until_us(t_lock + int((Game.RETURN_MIN_T - zone / rate - 0.03) * 1e6))
	_check(game.state == Game.S.RETURN and game.needle > zone, "the marker hangs before the line on a short swing (needle %.3f)" % game.needle)
	await _wait_until_us(t_lock + int(Game.RETURN_MIN_T * 1e6))
	_click()
	await process_frame
	_check(game.state == Game.S.SWING or game.state == Game.S.FLIGHT, "the tap on the line is taken (state %s)" % Game.S.keys()[game.state])
	_check(absf(game.accuracy) <= zone, "a tap %.0f ms after the power click is in the sweet spot (accuracy %.3f, zone %.3f)" % [Game.RETURN_MIN_T * 1000.0, game.accuracy, zone])
	# 3. The timing readout.
	var txt := Hud.SwingMeter.timing_text(game.hud.meter.timing_ms)
	_check(txt.ends_with("EARLY") or txt.ends_with("LATE") or txt.ends_with("ON THE LINE"), "the meter shows the timing: %s" % txt)
	_check(Hud.SwingMeter.timing_text(12.4) == "12 MS EARLY" and Hud.SwingMeter.timing_text(-30.0) == "30 MS LATE" and Hud.SwingMeter.timing_text(INF) == "",
		"timing words")

	# 4. Skip the result.
	for i in 20000:
		await process_frame
		if game.state != Game.S.SWING and game.state != Game.S.FLIGHT:
			break
	_check(game.state == Game.S.RESULT, "the short shot stops on the course (state %s)" % Game.S.keys()[game.state])
	var full_wait: float = game.result_wait
	await _wait(0.45)
	var t_skip := Time.get_ticks_usec()
	_click()
	for i in 20000:
		await process_frame
		if game.state != Game.S.RESULT:
			break
	var skip_s := float(Time.get_ticks_usec() - t_skip) / 1e6
	_check(game.state == Game.S.AIM and game.result_skipped == 1 and skip_s < Game.DIP_OUT + 0.15,
		"a tap ends the result wait (%.2f s after the tap, %.2f s left before; state %s)" % [skip_s, full_wait - 0.45, Game.S.keys()[game.state]])

	# 5. Hurry the glide into the stance.
	var glided: bool = game.cam.gliding()
	if glided:
		await _wait(0.08)
		var left_before: float = game.cam._glide_len - game.cam._glide_t
		var t_h := Time.get_ticks_usec()
		_click()
		await process_frame
		_check(game.state == Game.S.AIM, "a tap in the glide doesn't start the swing (state %s)" % Game.S.keys()[game.state])
		for i in 20000:
			if not game.cam.gliding():
				break
			await process_frame
		var took := float(Time.get_ticks_usec() - t_h) / 1e6
		_check(game.glide_hurried == 1 and (took < Game.GLIDE_HURRY + 0.2 or took < left_before), "the tap hurries the glide (%.2f s left, done in %.2f s)" % [left_before, took])
		await _wait(0.15)
		_check(game.golfer.fade >= 1.0 and not game.golfer.walking(), "the golfer is solid in his stance (fade %.2f)" % game.golfer.fade)
	else:
		print("  (no glide after this shot; the hurry check is skipped)")
	await _to_aim(game)

	# 6. The swish. A mid-power swing with a good tap.
	game.sfx.played.clear()
	_click()
	t_start = Time.get_ticks_usec()
	await _wait_until_us(t_start + int(0.6 * Game.FILL_TIME * 1e6))
	_click()
	for i in 20000:
		await process_frame
		if game.state != Game.S.RETURN:
			break
		if game.needle <= 0.0:
			_click()
	var t_swing := Time.get_ticks_usec()
	var t_whoosh := -1
	var t_hit := -1
	for i in 20000:
		await process_frame
		if t_whoosh < 0 and game.sfx.played.has("whoosh"):
			t_whoosh = Time.get_ticks_usec()
		if t_hit < 0 and game.state == Game.S.FLIGHT:
			t_hit = Time.get_ticks_usec()
		if t_whoosh >= 0 and t_hit >= 0:
			break
	var lead := float(t_hit - t_whoosh) / 1e6
	var after := float(t_whoosh - t_swing) / 1e6
	_check(t_whoosh >= 0 and after > 0.03 and lead > 0.1 and lead < Game.DOWNSWING_T,
		"the swish starts %.0f ms into the downswing, %.0f ms before the strike (its peak just ahead of it)" % [after * 1000.0, lead * 1000.0])
	print("FEEL TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
