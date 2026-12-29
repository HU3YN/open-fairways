extends SceneTree
## Round 100: menus driven the way a player drives them, by keyboard and by
## pad events only: every start menu page walked from top to bottom and
## round again, the buttons along the bottom wrapping, W / S as well as the
## arrows, the Settings page (every line steps both ways, saves, and reads
## back the same after a reload), B and Esc backing out everywhere, the
## controls card from the menu, and the pause menu's buttons wrapping.
## Run: godot --headless --path . --script tools/menu_nav_test.gd

var fails := 0
var menu: StartMenu


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame


func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		await _send(e)
	await process_frame


func _pad(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		e.pressure = 1.0 if down else 0.0
		await _send(e)
	await process_frame


func _stick(axis: JoyAxis, v: float) -> void:
	for val in [v, 0.0]:
		var e := InputEventJoypadMotion.new()
		e.axis = axis
		e.axis_value = val
		await _send(e)
	await process_frame


func _focus() -> Control:
	return menu.get_viewport().gui_get_focus_owner()


func _name(c: Control) -> String:
	if c == null:
		return "nothing"
	if c is StartMenu.MenuRow:
		return (c as StartMenu.MenuRow).caption
	if c is Hud.SettingRow:
		return (c as Hud.SettingRow).caption
	if c is Button:
		return (c as Button).text
	return c.name


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _run(main: Node) -> void:
	for i in 20000:
		await process_frame
		menu = main.get("menu")
		if menu and menu.settings_btn:
			break
	await _frames(30)
	var pad_ok := true
	for a in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept", "ui_cancel"]:
		var has := false
		for e in InputMap.action_get_events(a):
			has = has or e is InputEventJoypadButton
		pad_ok = pad_ok and has
	_check(pad_ok, "the ui actions have pad buttons (D-pad, A, B)")
	var keep_page := menu.menu_mode

	# Every page: D-pad right from the top row moves to it, then down runs
	# through each shown row to the first button and wraps back to the top.
	menu.rows[0].grab_focus()
	while menu.menu_mode != 0:
		menu.change("menu_mode", 1)
	await _frames(2)
	for p in StartMenu.MENU_MODES.size():
		if p > 0:
			menu.rows[0].grab_focus()
			await _frames(1)
			await _pad(JOY_BUTTON_DPAD_RIGHT)
		await _frames(2)
		var shown: Array = []
		for r in menu.rows:
			if r.visible:
				shown.append(r)
		var path: Array = []
		var all_vis := true
		for s in shown.size():
			path.append(_name(_focus()))
			all_vis = all_vis and _focus() != null and _focus().is_visible_in_tree()
			if p == 0 and s == 3:
				await _stick(JOY_AXIS_LEFT_Y, 1.0)     # one step on the stick too
			elif p == 1 and s == 2:
				await _key(KEY_S)                      # and one on S
			else:
				await _pad(JOY_BUTTON_DPAD_DOWN)
		var at_btn := _focus()
		path.append(_name(at_btn))
		var first_btn: Control = menu.play_btn if menu.play_btn.visible else menu.settings_btn
		await _pad(JOY_BUTTON_DPAD_DOWN)
		var wrapped := _focus() == menu.rows[0]
		await _pad(JOY_BUTTON_DPAD_UP)
		var back_up := _focus() == first_btn or _focus() is Button
		_check(menu.menu_mode == p and all_vis and path.size() == shown.size() + 1 and at_btn == first_btn and wrapped and back_up,
			"%s page: down runs %s to %s, then wraps to the top" % [StartMenu.MENU_MODES[p], " > ".join(path), _name(at_btn)])
		# The value on the second row changes with the D-pad and comes back.
		if shown.size() > 1 and p != StartMenu.RECORDS_PAGE:
			var r2: StartMenu.MenuRow = shown[1]
			r2.grab_focus()
			await _frames(1)
			var v0 := menu.value_text(r2.key)
			await _pad(JOY_BUTTON_DPAD_RIGHT)
			var v1 := menu.value_text(r2.key)
			await _pad(JOY_BUTTON_DPAD_LEFT)
			_check(v1 != v0 and menu.value_text(r2.key) == v0, "%s page: right then left on %s: %s > %s > %s" % [StartMenu.MENU_MODES[p], r2.caption, v0, v1, menu.value_text(r2.key)])
	# Records page wraps to Free play.
	menu.rows[0].grab_focus()
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(menu.menu_mode == 0, "right from Records comes round to Free play")

	# The buttons along the bottom: right runs along them and wraps.
	menu.play_btn.grab_focus()
	await _frames(1)
	var along: Array = []
	for i in 6:
		along.append(_name(_focus()))
		await _pad(JOY_BUTTON_DPAD_RIGHT)
	var nb := 0
	for b in [menu.play_btn, menu.resume_btn, menu.settings_btn, menu.controls_btn, menu.quit_btn]:
		if b.visible:
			nb += 1
	_check(nb < along.size() and along[nb] == along[0] and along.has("QUIT") and along.has("CONTROLS"), "buttons wrap along the bottom: %s" % " > ".join(along))

	# Esc and B on the menu move to Quit (nothing quits by itself).
	menu.rows[2].grab_focus()
	await _key(KEY_ESCAPE)
	var esc_q := menu.quit_btn.has_focus()
	menu.rows[2].grab_focus()
	await _pad(JOY_BUTTON_B)
	_check(esc_q and menu.quit_btn.has_focus() and not menu.hud.settings_open, "Esc and B on the menu move to Quit")

	# The controls card: X on a pad opens it, the D-pad doesn't move the menu
	# underneath, B closes it with Controls focused; H opens it, Esc closes.
	menu.rows[1].grab_focus()
	await _pad(JOY_BUTTON_X)
	await _frames(12)
	var opened: bool = menu.help_open and menu.hud.help_panel.visible and menu.help_dim.visible
	var page0 := menu.menu_mode
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	var still := menu.menu_mode == page0 and menu.help_open
	await _pad(JOY_BUTTON_B)
	await create_timer(0.4).timeout
	var closed: bool = not menu.help_open and not menu.hud.help_panel.visible and menu.controls_btn.has_focus()
	await _key(KEY_H)
	await _frames(4)
	var h_open := menu.help_open
	await _key(KEY_ESCAPE)
	await create_timer(0.4).timeout
	_check(opened and still and closed and h_open and not menu.help_open, "controls card: X opens (%s), D-pad held off (%s), B closes with Controls focused (%s), H (%s) and Esc too" % [opened, still, closed, h_open])
	# Every control InputSetup binds is named on the card.
	var card_text := ""
	for g in Hud.HELP_LEFT + Hud.HELP_RIGHT:
		for r in g[1]:
			card_text += " %s %s %s |" % r
	var want := ["Space", "Q / E", "W / S", "Z draw", "F ", "Hold V", "C ", "R ", "G ", "M ", "U ", "K ", "T ", "Tab", "H or F1", "Esc", "F11", "Hold G", "B", "N", "LT / RT", "LB / RB", "Back / View", "Right stick up", "Hold right stick down", "Left stick click", "Right stick click", "Hold RB", "Start"]
	var missing: Array = []
	for w in want:
		if not card_text.contains(w):
			missing.append(w)
	_check(missing.is_empty(), "the controls card names every bound control (missing: %s)" % ", ".join(missing))

	# Settings: A on the Settings button opens it on Master volume.
	var cfg0 := ConfigFile.new()
	cfg0.load(Championship.SETTINGS)
	var keep_vol := {}
	for k in Sfx.VOLUME_KEYS:
		keep_vol[k] = Sfx.load_volume(k)
		Sfx.save_volume(k, 5)
	var had_window := cfg0.has_section_key("display", Hud.DISPLAY_KEY)
	menu.settings_btn.grab_focus()
	await _frames(1)
	await _pad(JOY_BUTTON_A)
	await _frames(4)
	var hud := menu.hud
	_check(hud.settings_open and hud.volume_btns["master"].has_focus(), "A on Settings opens the page on Master volume")
	# Down runs through every line, then Back, then wraps to the top.
	var lines: Array = []
	for i in hud.settings_rows.size() + 1:
		lines.append(_name(_focus()))
		await _pad(JOY_BUTTON_DPAD_DOWN)
	var wrap_top: bool = hud.volume_btns["master"].has_focus()
	await _pad(JOY_BUTTON_DPAD_UP)
	_check(wrap_top and hud.settings_back_btn.has_focus() and lines.size() == 11 and lines[lines.size() - 1] == "BACK", "Settings: down runs %s and wraps; up from the top is Back" % " > ".join(lines))
	# Every line steps right and left, saves, and reads back after a reload.
	for r in hud.settings_rows:
		r.grab_focus()
		await _frames(1)
		var v0 := r.value
		var c0 := _saved_value(r.id)
		await _pad(JOY_BUTTON_DPAD_RIGHT)
		var v1 := r.value
		var c1 := _saved_value(r.id)
		hud.refresh_settings()
		var reread := r.value == v1
		await _pad(JOY_BUTTON_DPAD_LEFT)
		var v2 := r.value
		var c2 := _saved_value(r.id)
		_check(v1 != v0 and c1 != c0 and reread and v2 == v0 and c2 == c0, "Settings %s: %s > %s > %s, saved %s > %s > %s, the same after a reload" % [r.caption, v0, v1, v2, c0, c1, c2])
	# One push of the stick is one step, however many motion events it sends.
	var cr: Hud.SettingRow = hud.volume_btns["crowd"]
	cr.grab_focus()
	await _frames(1)
	var cv0 := Sfx.load_volume("crowd")
	for val in [0.2, 0.45, 0.6, 0.8, 1.0, 0.7, 0.3, 0.0]:
		var mo := InputEventJoypadMotion.new()
		mo.axis = JOY_AXIS_LEFT_X
		mo.axis_value = val
		await _send(mo)
	var cv1 := Sfx.load_volume("crowd")
	for val in [0.0, 0.5, 0.0]:
		var mo2 := InputEventJoypadMotion.new()
		mo2.axis = JOY_AXIS_LEFT_X
		mo2.axis_value = -val
		await _send(mo2)
	_check(cv1 == cv0 + 1 and Sfx.load_volume("crowd") == cv0 and cr.has_focus(), "one push of the stick is one step (%d > %d > %d)" % [cv0, cv1, Sfx.load_volume("crowd")])
	# Enter (or A) moves a line on too.
	var tr: Hud.SettingRow = hud.tips_btn
	tr.grab_focus()
	await _frames(1)
	var t0 := Game.load_tips_setting()
	await _key(KEY_ENTER)
	var t1 := Game.load_tips_setting()
	await _pad(JOY_BUTTON_A)
	_check(t1 != t0 and Game.load_tips_setting() == t0, "Enter and A move Caddie tips on and back")
	# B goes back to the menu with Settings focused.
	await _pad(JOY_BUTTON_B)
	await _frames(3)
	_check(not hud.settings_open and not hud.pause_panel.visible and menu.settings_btn.has_focus(), "B leaves Settings, Settings focused")
	for k in Sfx.VOLUME_KEYS:
		Sfx.save_volume(k, keep_vol[k])
	Sfx.apply_volumes()
	if not had_window:
		var cfg := ConfigFile.new()
		cfg.load(Championship.SETTINGS)
		if cfg.has_section_key("display", Hud.DISPLAY_KEY):
			cfg.erase_section_key("display", Hud.DISPLAY_KEY)
		cfg.save(Championship.SETTINGS)

	# The pause menu (the same Hud the game uses): Resume first, up wraps to
	# the last button, down runs through every shown button and round.
	hud.layer = 20
	hud.show_pause(true)
	await _frames(4)
	var shown_btns := 0
	for c in hud.pause_box.get_children():
		if c is Button and c.visible:
			shown_btns += 1
	var first: Control = _focus()
	var seen := {}
	for i in shown_btns:
		seen[_name(_focus())] = true
		await _key(KEY_DOWN)
	var round_trip := _focus() == first
	await _key(KEY_UP)
	var last := _name(_focus())
	hud.show_pause(false)
	hud.layer = 5
	_check(_name(first) == "RESUME" and seen.size() == shown_btns and round_trip and last == "QUIT GAME", "pause menu: %d buttons, down comes round to Resume, up from Resume is %s" % [shown_btns, last])

	while menu.menu_mode != keep_page:
		menu.change("menu_mode", 1)
	await create_timer(1.5).timeout     # let the menu's scenery rebuild settle before quitting
	print("MENU NAV TEST DONE, fails: %d" % fails)
	main.queue_free()     # stops the sounds the volume steps started
	await _frames(5)
	quit()


## What the settings file holds for a line, as text.
func _saved_value(id: String) -> String:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	if id.begins_with("vol:"):
		return str(Sfx.load_volume(id.substr(4)))
	match id:
		"tips":
			return str(cfg.get_value("play", "tips", true))
		"rides":
			return str(cfg.get_value("play", "rides", true))
		"highlights":
			return str(cfg.get_value("play", "highlights", 2))
		"putt_aids":
			return str(cfg.get_value("play", "putt_aids", 2))
		"rumble":
			return str(cfg.get_value("play", "rumble", true))
		"window":
			return str(cfg.get_value("display", Hud.DISPLAY_KEY, "fullscreen"))     # unset reads as the project's fullscreen
	return "?"
