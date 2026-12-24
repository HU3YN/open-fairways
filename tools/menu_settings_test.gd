extends SceneTree
## Round 54: the start menu's Settings button opens the sound and rumble
## page; left lowers a level, Esc comes back to the menu with Settings
## focused. Run: godot --headless --path . --script tools/menu_settings_test.gd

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


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _run(main: Node) -> void:
	var menu: StartMenu = null
	for i in 20000:
		await process_frame
		menu = main.get("menu")
		if menu and menu.settings_btn:
			break
	await _frames(30)
	var keep := Sfx.load_volume("crowd")
	var keep_r := Game.load_rumble()
	Sfx.save_volume("crowd", 10)
	menu.settings_btn.grab_focus()
	await _frames(2)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(menu.hud.settings_open and menu.hud.pause_panel.visible and not menu.hud.pause_box.visible, "Settings opens the page from the menu (pause buttons hidden)")
	var cb: Button = menu.hud.volume_btns["crowd"]
	cb.grab_focus()
	await _frames(2)
	await _key(KEY_LEFT)
	await _frames(3)
	var ci := AudioServer.get_bus_index("Crowd")
	_check(Sfx.load_volume("crowd") == 9 and absf(AudioServer.get_bus_volume_db(ci) - linear_to_db(0.81)) < 0.1 and cb.text.contains("90%"), "left on Crowd sets 90%% (%s)" % cb.text.strip_edges())
	menu.hud.rumble_btn.grab_focus()
	await _frames(2)
	await _key(KEY_ENTER)
	await _frames(3)
	_check(Game.load_rumble() != keep_r and menu.hud.rumble_btn.text.ends_with("OFF" if keep_r else "ON"), "rumble toggles from the menu (%s)" % menu.hud.rumble_btn.text)
	await _key(KEY_ESCAPE)
	await _frames(3)
	_check(not menu.hud.settings_open and not menu.hud.pause_panel.visible and menu.settings_btn.has_focus(), "Esc goes back to the menu, Settings focused")
	# Round 56: the Records page only reads: one row, no Play button, every
	# course and championship listed, and Play does nothing there.
	while menu.menu_mode != StartMenu.RECORDS_PAGE:
		menu.change("menu_mode", 1)
	await _frames(3)
	var shown := 0
	for r in menu.rows:
		if r.visible:
			shown += 1
	var all_named := true
	for i in CourseCatalog.course_count():
		all_named = all_named and menu.detail.text.contains(CourseCatalog.get_course(i)["name"])
	for e in Championship.EVENTS:
		all_named = all_named and menu.detail.text.contains(e["short"])
	menu._on_action("play")
	await _frames(5)
	_check(shown == 1 and not menu.play_btn.visible and all_named and main.get("game") == null, "Records page: one row, no Play, every course and championship listed")
	menu.change("menu_mode", 1)
	await _frames(2)
	_check(menu.menu_mode == 0 and menu.play_btn.visible, "next page is Free play again, with Play")
	# Round 63: name boxes for two or more players.
	var keep_p: int = menu.players
	while menu.players != 0:
		menu.change("players", 1)
	await _frames(2)
	var hidden1 := not menu.names_box.visible
	menu.change("players", 1)
	await _frames(2)
	var shown2: int = menu.name_edits.filter(func(e): return e.is_visible_in_tree()).size()
	menu.rows[5].grab_focus()
	await _frames(1)
	var down := Input.is_action_pressed("ui_down")
	var ev := InputEventAction.new()
	ev.action = "ui_down"
	ev.pressed = true
	menu.get_viewport().push_input(ev)
	await _frames(2)
	var e0: LineEdit = menu.name_edits[0]
	var focused0 := e0.has_focus()
	for ch in "Huey":
		var k := InputEventKey.new()
		k.pressed = true
		k.unicode = ch.unicode_at(0)
		k.keycode = OS.find_keycode_from_string(ch.to_upper())
		menu.get_viewport().push_input(k)
		await _frames(1)
	print("  names: hidden1 %s shown %d focused %s text '%s'" % [hidden1, shown2, focused0, e0.text])
	var saved_n := Game.player_name(Game.load_names(), 0)
	e0.text_submitted.emit(e0.text)
	await _frames(1)
	var to_second: bool = menu.name_edits[1].has_focus()
	menu.name_edits[1].text_submitted.emit("")
	await _frames(1)
	_check(hidden1 and shown2 == 2 and focused0 and saved_n == "Huey" and to_second and menu.play_btn.has_focus() and not down, "names: hidden for 1 player, 2 boxes for 2, down from PLAYERS reaches the first, typing saves (%s), Enter moves on to the next then Play" % saved_n)
	Game.save_name(0, "")
	while menu.players != keep_p:
		menu.change("players", 1)
	Sfx.save_volume("crowd", keep)
	Game.save_rumble(keep_r)
	Sfx.apply_volumes()
	print("MENU SETTINGS TEST DONE, fails: %d" % fails)
	quit()
