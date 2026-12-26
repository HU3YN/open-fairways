extends SceneTree
## Round 66: Free roam. Starts it on a course and checks: you begin in the
## cart by the tee; W drives and A steers; greens, bunkers and tree trunks
## stop the cart; Space by the tee plays the shot; after the shot you're
## back in the cart; the computer then drives and plays a whole hole; N
## moves on to the next hole; nothing is saved or counted for records.
## Round 82: the horn (B) beeps and people nearby look round, anyone in
## front of the cart steps aside; the minimap shows the cart and the cart
## path; M opens the course map (a card per hole, the session's tally,
## arrows move, Esc closes, Space drives to the hole picked); holding G
## has the cart drive itself to the ball along the path, letting go hands
## the wheel back.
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
	# Round 82: the minimap shows the cart and the hole's cart path.
	var mm := game.hud.minimap
	_check(mm.show_cart and mm.cart.distance_to(game.cart.pos) < 8.0, "the minimap marks the cart")
	_check(mm.path.size() == game.cart.path_line.size() and (mm.path.size() >= 4 or game.cart.path_line.size() < 4), "the minimap draws the cart path (%d points)" % mm.path.size())
	# Round 82: the horn.
	await _horn(game)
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
	var moved_on := await _until(game, Game.S.LOADING, 5.0)
	moved_on = await _until(game, Game.S.DRIVE, 120.0) and moved_on
	_check(moved_on and game.hole_k == 2, "N moves on to the next hole (hole %d)" % (game.hole_k + 1))
	await _map(game)
	await _auto(game)
	_check(Records.load_all().hash() == records_before.hash(), "nothing counted for records")
	print("ROAM TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


## Round 82: B sounds the horn; someone on foot just ahead of the cart
## looks round and steps aside, then goes back to what they were doing.
func _horn(game: Game) -> void:
	var life = game._life
	var who = null
	for pr in life._people:
		if pr.vehicle == null and not pr.hidden and not pr.seated and is_nan(pr.y) and pr.swing_t < 0.0 and game.world.terrain.in_grid(pr.p.x, pr.p.y):
			who = pr
			break
	var sfx: Sfx = game.sfx
	sfx.log_plays = true
	sfx.played.clear()
	var keep_pos := game.cart.pos
	var keep_yaw := game.cart.yaw
	if who == null:
		print("SKIP no one on foot on this hole for the horn")
		await _key(KEY_B)
		_check(sfx.played.has("cart_horn"), "B sounds the horn")
		return
	# The cart 6 m behind them, pointing at them.
	var away := Vector2(0, -1)
	game.cart.pos = who.p + away * 6.0
	game.cart.yaw = atan2(-away.x, -away.y)
	game.cart.speed = 0.0
	var start: Vector2 = who.p
	var target0: Vector2 = who.target
	var to_cart: Vector2 = game.cart.pos - who.p
	var yaw_err0 := absf(angle_difference(who.yaw, atan2(to_cart.x, to_cart.y)))
	await _wait(0.2)
	game._horn_t = 0.0
	await _key(KEY_B)
	await _wait(0.05)
	_check(sfx.played.has("cart_horn") and game.honks >= 1, "B sounds the horn (%s)" % ", ".join(sfx.played))
	var spot: Vector2 = who.dodge_to
	_check(who.glance_t > 0.0 and spot != Vector2.INF, "someone just ahead looks round and steps aside (glance %.1f s)" % who.glance_t)
	await _wait(1.6)
	var stepped: float = who.p.distance_to(start)
	_check(stepped > 1.2, "they step out of the cart's way (%.1f m)" % stepped)
	await _wait(3.6)
	_check(who.dodge_to == Vector2.INF and who.target != spot, "then they go back to what they were doing (%.1f m from where they were headed)" % who.target.distance_to(target0))
	# Someone further off only looks round (once they're standing still).
	var t0 := Time.get_ticks_msec()
	while who.p.distance_to(who.target) > 0.05 and Time.get_ticks_msec() - t0 < 8000:
		await process_frame
	game.cart.pos = who.p + Vector2(14.0, 0.0)
	game.cart.yaw = atan2(0.0, 1.0)
	who.glance_t = 0.0
	game._horn_t = 0.0
	await _key(KEY_B)
	var tc: Vector2 = game.cart.pos - who.p
	await _wait(0.9)
	var err := absf(angle_difference(who.yaw, atan2(tc.x, tc.y)))
	_check(who.dodge_to == Vector2.INF and err < 0.5, "someone off to the side just turns to look (%.2f rad off)" % err)
	sfx.log_plays = false
	game.cart.pos = keep_pos
	game.cart.yaw = keep_yaw
	game.cart.speed = 0.0
	print("  (horn: first look error %.2f rad)" % yaw_err0)


## Round 82: the course map. M opens it with a card per hole and the
## session so far; arrows move the pick; Esc closes it; Space on a card
## drives to that hole's tee.
func _map(game: Game) -> void:
	var on := game.hole_k
	await _key(KEY_M)
	var m: CourseMap = game._map
	_check(m != null and m.visible and m.card_count() == game.holes.size(), "M opens the course map with a card for each hole (%d)" % (m.card_count() if m else 0))
	var t := Time.get_ticks_msec()
	while m and m.sketched() < m.card_count() and Time.get_ticks_msec() - t < 20000:
		await process_frame
	_check(m.sketched() == m.card_count(), "every card gets a drawing of its hole (%d of %d)" % [m.sketched(), m.card_count()])
	var ss: Dictionary = m.session
	_check(int(ss["played"]) >= 1 and int(ss["strokes"]) == int(game.scores[0]) + (int(game.scores[1]) if game.scores[1] != null else 0) and float(ss["drove_m"]) > 20.0, "the session card: %d played, %d strokes, best card %d, %.0f m in the cart" % [int(ss["played"]), int(ss["strokes"]), int(ss["best_k"]), float(ss["drove_m"])])
	_check(m.sel == on, "the hole you're on is picked first")
	await _key(KEY_RIGHT)
	_check(m.sel == (on + 1) % game.holes.size(), "the arrows move the pick")
	var speed0 := game.cart.speed
	Input.action_press("spin_up")
	await _wait(0.6)
	Input.action_release("spin_up")
	_check(game.cart.speed <= maxf(speed0, 0.05) + 0.01, "the cart doesn't drive while the map is up")
	await _key(KEY_ESCAPE)
	_check(not m.visible and not game.paused and game.hole_k == on and game.state == Game.S.DRIVE, "Esc closes the map, still on the same hole, not paused")
	await _wait(0.4)
	await _key(KEY_M)
	m.sel = 5
	await _wait(0.3)
	await _key(KEY_SPACE)
	var there := await _until(game, Game.S.LOADING, 3.0)
	there = await _until(game, Game.S.DRIVE, 120.0) and there
	_check(there and game.hole_k == 5 and not m.visible and game.cart != null, "picking a card drives to that hole's tee (hole %d)" % (game.hole_k + 1))
	game._take_press()


## Round 82: holding G drives the cart to the ball along the cart path.
func _auto(game: Game) -> void:
	await _wait(0.5)
	var lay := game.layout
	var far := lay.route_point(lay.length_m * 0.55)
	var h := game.world.terrain.height(far.x, far.y)
	game.ball_pos = Vector3(far.x, h + BallPhysics.RADIUS, far.y)
	game.strokes = 1
	var d0 := game._cart_to_ball()
	Input.action_press("cart_auto")
	var t := Time.get_ticks_msec()
	var saw_ahead := false
	var max_speed := 0.0
	var paved := 0
	var frames := 0
	while Time.get_ticks_msec() - t < 120000:
		await process_frame
		frames += 1
		max_speed = maxf(max_speed, game.cart.speed)
		if game.hud.minimap.ahead.size() > 0:
			saw_ahead = true
		if game._cart_paved:
			paved += 1
		if game._auto_parked:
			break
	var took := (Time.get_ticks_msec() - t) / 1000.0
	Input.action_release("cart_auto")
	var d1 := game._cart_to_ball()
	_check(game._auto_parked and d1 < game._reach(), "holding G drives the cart to the ball (%.0f m -> %.1f m in %.0f s, top %.1f m/s, %d%% on the path)" % [d0, d1, took, max_speed, 100 * paved / maxi(frames, 1)])
	_check(saw_ahead, "the minimap shows the way ahead while it drives itself")
	_check(game._drive_hint(true).contains("Space to walk to your ball"), "parked by the ball: Space to walk to it")
	await _wait(0.3)
	_check(not game._auto_parked and not game._auto_drive, "letting go of G resets it")
	# Letting go mid-drive hands the wheel back.
	var further := lay.route_point(lay.length_m * 0.9)
	game.ball_pos = Vector3(further.x, game.world.terrain.height(further.x, further.y) + BallPhysics.RADIUS, further.y)
	Input.action_press("cart_auto")
	await _wait(2.0)
	var driving := game._auto_drive and game.cart.speed > 1.0
	var v0 := game.cart.speed
	Input.action_release("cart_auto")
	await _wait(1.5)
	var v1 := game.cart.speed
	_check(driving and not game._auto_drive and v1 < v0 - 0.4, "letting go of G mid-drive hands the wheel back (it coasts, %.1f -> %.1f m/s)" % [v0, v1])
	# The pedals take over at once too.
	Input.action_press("cart_auto")
	await _wait(1.5)
	var was_auto := game._auto_drive
	Input.action_press("spin_down")
	await _wait(0.3)
	var handed := not game._auto_drive
	await _wait(1.2)
	Input.action_release("spin_down")
	Input.action_release("cart_auto")
	_check(was_auto and handed and game.cart.speed < 0.5, "braking while G is held takes the wheel back (%.1f m/s)" % game.cart.speed)
