extends SceneTree
## Round 59: photo mode. From the pause menu: the HUD hides, the game stays
## paused, W flies the camera forward, it stays above the ground, Esc puts
## the camera back and returns to the pause menu.
## Run: godot --headless --path . --script tools/photo_test.gd -- --quick --course 1 --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _run(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	game._toggle_help(false)
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	for i in 10: await process_frame
	var xf0: Transform3D = game.cam.global_transform
	game._on_menu("photo")
	for i in 3: await process_frame
	_check(game.photo != null and game.photo.active and not game.hud.visible and game.paused and game.cam.frozen and not game.hud.pause_panel.visible, "photo mode: HUD hidden, still paused, rig frozen")
	var p0: Vector3 = game.cam.global_position
	var fwd: Vector3 = -game.cam.global_transform.basis.z
	await _key(KEY_W, true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 800:
		await process_frame
	await _key(KEY_W, false)
	var moved: Vector3 = game.cam.global_position - p0
	var fwd2 := Vector2(fwd.x, fwd.z).normalized()
	_check(moved.length() > 1.0 and Vector2(moved.x, moved.z).normalized().dot(fwd2) > 0.9, "W flies forward (%.1f m)" % moved.length())
	await _key(KEY_Q, true)
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	await _key(KEY_Q, false)
	var cp: Vector3 = game.cam.global_position
	_check(cp.y >= game.world.terrain.height(cp.x, cp.z) + 0.29, "stays above the ground (%.2f m up)" % (cp.y - game.world.terrain.height(cp.x, cp.z)))
	game.photo.move(Vector3(500, 0, 0))
	var flat := Vector2(game.cam.global_position.x - p0.x, game.cam.global_position.z - p0.z).length()
	_check(flat <= PhotoMode.REACH + 2.0, "stays within reach (%.0f m)" % flat)
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	for i in 3: await process_frame
	_check(not game.photo.active and game.hud.visible and game.hud.pause_panel.visible and game.paused and not game.cam.frozen and game.cam.global_transform.origin.distance_to(xf0.origin) < 0.01, "Esc puts the camera back, pause menu up")
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	for i in 10: await process_frame
	_check(not game.paused and game.state == Game.S.AIM, "Esc again resumes")
	print("PHOTO TEST DONE, fails: %d" % fails)
	quit()
