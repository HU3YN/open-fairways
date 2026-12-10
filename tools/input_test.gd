extends SceneTree
## Checks the swing clicks: a quick double click starts only one swing step,
## the power is taken where the marker was at the moment of the click, and
## clicks while the help is open don't swing.
## Run: godot --headless --path . --script tools/input_test.gd -- --quick --course 0 --quality 0

var fails := 0

func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _click() -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = Vector2(400, 300)
	Input.parse_input_event(e)
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_LEFT
	r.pressed = false
	r.position = Vector2(400, 300)
	Input.parse_input_event(r)
	Input.flush_buffered_events()


func _wait(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await process_frame


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _run(main: Node) -> void:
	var game: Game = null
	for i in 2000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
		if game and game.state == Game.S.FLYOVER and game.state_t > 0.5:
			_click()
	_check(game != null and game.state == Game.S.AIM, "reached aim")
	if game.help_open:
		game._toggle_help(false)
	await _wait(0.5)
	# 1. A double click (90 ms apart) starts the backswing only.
	_click()
	await _wait(0.09)
	_click()
	await _wait(0.3)
	_check(game.state == Game.S.BACKSWING, "double click gives one step (state %s)" % Game.S.keys()[game.state])
	# 2. Power is taken at the click time.
	await _wait(0.5)
	var t_start: int = game._marker_us
	var p_now := game.power
	var t_click := Time.get_ticks_usec()
	_click()
	await _wait(0.2)
	_check(game.state == Game.S.RETURN, "second click locks power (state %s)" % Game.S.keys()[game.state])
	var expect := p_now + float(t_click - t_start) / 1e6 / Game.FILL_TIME
	_check(absf(game.locked_power - expect) < 0.02, "power at click %.3f, expected about %.3f" % [game.locked_power, expect])
	# Let the shot play out.
	await _wait(0.2)
	_click()
	for i in 3000:
		await process_frame
		if game.state == Game.S.AIM or game.state == Game.S.HOLE_DONE:
			break
	if game.state == Game.S.AIM:
		await _wait(0.4)
		# 3. A click while the help is open only closes the help.
		game._toggle_help(true)
		await _wait(0.4)
		_click()
		await _wait(0.3)
		_check(game.state == Game.S.AIM, "click with help open doesn't swing")
	print("INPUT TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
