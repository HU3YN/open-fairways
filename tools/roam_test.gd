extends SceneTree
## Round 66: Free roam. Starts it on a course and checks: you begin in the
## cart by the tee; W drives and A steers; greens, bunkers and tree trunks
## stop the cart; Space by the tee plays the shot; after the shot you're
## back in the cart; the computer then drives and plays a whole hole; N
## moves on to the next hole; nothing is saved or counted for records.
## Run: godot --headless --path . --script tools/roam_test.gd -- --roam --course 1 --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		await process_frame


func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame


func _until(game: Game, st: int, sec: float) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(sec * 1000.0):
		await process_frame
		if game.state == st:
			return true
	return false


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


## Drives with `action` held for `sec` seconds; returns the cart's path.
func _hold(game: Game, actions: Array, sec: float) -> PackedVector2Array:
	for a in actions:
		Input.action_press(a)
	var pts := PackedVector2Array()
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(sec * 1000.0):
		await process_frame
		pts.append(game.cart.pos)
	for a in actions:
		Input.action_release(a)
	return pts


## Puts the cart at p facing `face` and drives straight on for sec seconds.
func _ram(game: Game, p: Vector2, face: Vector2, sec: float) -> PackedVector2Array:
	game.cart.pos = p
	game.cart.yaw = atan2(face.x, face.y)
	game.cart.speed = 0.0
	game.cart.steer = 0.0
	return await _hold(game, ["spin_up"], sec)


func _run(main: Node) -> void:
	var records_before := Records.load_all()
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.DRIVE:
			break
	if game.help_open:
		game._toggle_help(false)
	_check(game.roam and not game.save_progress, "Free roam starts, nothing saved")
	_check(game.cart != null and game.cart_v != null and game.cart_v.riders.size() == 1 and not game.cart_v.riders[0].hidden, "in the cart with a driver at the wheel")
	_check(not game.golfer.visible and game.cam.mode == CameraRig.Mode.DRIVE, "the golfer is in the cart and the camera follows it")
	var tee := Vector2(game.ball_pos.x, game.ball_pos.z)
	var start := game.cart.pos
	_check(start.distance_to(tee) < 40.0, "the cart starts by the tee (%.1f m)" % start.distance_to(tee))
	await _wait(0.5)
	# Drive straight.
	var y0 := game.cart.yaw
	var pts: PackedVector2Array = await _hold(game, ["spin_up"], 3.0)
	var moved := pts[pts.size() - 1].distance_to(pts[0])
	_check(moved > 4.0, "W drives the cart (%.1f m in 3 s)" % moved)
	_check(game.cart.speed <= CartDrive.TOP * 1.1, "top speed about 15 mph (%.1f m/s)" % game.cart.speed)
	pts = await _hold(game, ["spin_up", "aim_left"], 1.5)
	_check(game.cart.yaw > y0 + 0.15, "A turns the cart left (yaw %.2f -> %.2f)" % [y0, game.cart.yaw])
	pts = await _hold(game, ["spin_down"], 2.5)
	_check(absf(game.cart.speed) < CartDrive.TOP_BACK + 0.1, "S brakes, then reverses slowly")
	# Greens and bunkers stop it.
	var lay := game.layout
	var g := lay.green_c
	var away := (g - lay.route_point(lay.length_m * 0.7)).normalized() * -1.0
	var edge := g
	while lay.green_sdf(edge) < 0.0:
		edge += away
	var from := edge + away * 9.0
	pts = await _ram(game, from, -away, 4.0)
	var on_green := false
	for q in pts:
		var h := game.world.terrain.height(q.x, q.y)
		if lay.surface_at(q, h) == HoleLayout.Surf.GREEN:
			on_green = true
	_check(not on_green, "the cart stops at the edge of the green (stopped by %s)" % game.cart.blocked_by)
	# A tree trunk stops it.
	var best := -1
	var bd := 1e9
	for i in game.world.trunks.size():
		var t: Vector4 = game.world.trunks[i]
		var d := Vector2(t.x, t.z).distance_to(tee)
		if d > 30.0 and d < bd and game.world.terrain.in_grid(t.x, t.z):
			bd = d
			best = i
	if best >= 0:
		var t: Vector4 = game.world.trunks[best]
		var tp := Vector2(t.x, t.z)
		var dir := Vector2(1, 0)
		pts = await _ram(game, tp - dir * 9.0, dir, 4.0)
		var closest := 1e9
		for q in pts:
			closest = minf(closest, q.distance_to(tp))
		_check(closest > t.w + 0.3, "a tree trunk stops the cart (closest %.2f m, trunk radius %.2f, stopped by %s)" % [closest, t.w, game.cart.blocked_by])
	# Back by the tee: Space plays.
	game.cart.pos = tee + Vector2(3.0, -3.0)
	game.cart.speed = 0.0
	await _wait(0.4)
	_check(game._drive_hint(true).begins_with("Space to tee off") or game._drive_hint(true).contains("Space to tee off"), "by the tee the hint says Space to tee off")
	game._press_us = Time.get_ticks_usec()
	var aimed := await _until(game, Game.S.AIM, 5.0)
	_check(aimed and game.golfer.visible and game.cart_v.riders[0].hidden, "Space by the tee: out of the cart and lined up at the ball")
	# The computer plays from here: shots, drives between them, the whole hole.
	game.autoplay = true
	var drives := 0
	var was := game.state
	var t0 := Time.get_ticks_msec()
	var last_print := 0
	while Time.get_ticks_msec() - t0 < 900000:
		await process_frame
		if Time.get_ticks_msec() - last_print > 20000:
			last_print = Time.get_ticks_msec()
			print("  hole %d state %s strokes %d cart %.0f m from the ball (%s)" % [game.hole_k + 1, Game.S.keys()[game.state], game.strokes, game._cart_to_ball() if game.cart else -1.0, game.cart.blocked_by if game.cart else ""])
		if game.state != was:
			if game.state == Game.S.DRIVE:
				drives += 1
			was = game.state
		if game.hole_k == 1 and game.state == Game.S.DRIVE:
			break
	_check(game.scores[0] != null, "hole 1 finished in Free roam (%s strokes)" % str(game.scores[0]))
	_check(drives >= 2, "back in the cart between shots (%d drives)" % drives)
	_check(game.hole_k == 1 and game.state == Game.S.DRIVE and game.cart != null, "on to hole 2, in the cart by its tee")
	# N skips a hole.
	game.autoplay = false
	await _wait(0.5)
	await _key(KEY_N)
	var moved_on := await _until(game, Game.S.DRIVE, 120.0)
	_check(moved_on and game.hole_k == 2, "N moves on to the next hole (hole %d)" % (game.hole_k + 1))
	_check(Records.load_all().hash() == records_before.hash(), "nothing counted for records")
	print("ROAM TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
