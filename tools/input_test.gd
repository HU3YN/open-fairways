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


func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame


## Round 51: Godot's own ui_left/ui_right match the logical key, so the
## menu checks send it as well as the physical one.
func _key_ui(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame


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
		if game.help_open:
			game._toggle_help(false)
		# 3b. Round 110: the prompt bar shows at most three prompts and the
		# tiny Controls tag; a pad swaps in its buttons and a key swaps the
		# keys back; tapping H opens and closes the controls card, holding
		# it closes the card when it is let go.
		await _wait(0.4)
		var hud: Hud = game.hud
		var shown := 0
		for c in hud._chips:
			if c.visible:
				shown += 1
		var k0: String = (hud._chips[0].get_child(0) as Label).text
		_check(shown >= 1 and shown <= Hud.MAX_PROMPTS and hud.controls_tag.visible and hud.controls_tag.text.begins_with("H") and k0 == "SPACE",
			"aiming shows %d prompts (first %s) and the controls tag" % [shown, k0])
		var pe := InputEventJoypadButton.new()
		pe.button_index = JOY_BUTTON_LEFT_STICK
		pe.pressed = false
		Input.parse_input_event(pe)
		Input.flush_buffered_events()
		await process_frame
		var k1: String = (hud._chips[0].get_child(0) as Label).text
		var tag1: String = hud.controls_tag.text
		await _key(KEY_SHIFT)
		var k2: String = (hud._chips[0].get_child(0) as Label).text
		_check(k1 == "A" and tag1.begins_with("X") and k2 == "SPACE", "pad button A after a pad, SPACE again after a key (%s, %s, %s)" % [k1, tag1, k2])
		await _key(KEY_H)
		await _wait(0.3)
		var tap_open: bool = game.help_open
		await _key(KEY_H)
		await _wait(0.3)
		var tap_closed: bool = not game.help_open
		var hd := InputEventKey.new()
		hd.physical_keycode = KEY_H
		hd.pressed = true
		Input.parse_input_event(hd)
		Input.flush_buffered_events()
		await _wait(0.6)
		var held_open: bool = game.help_open
		var hu := InputEventKey.new()
		hu.physical_keycode = KEY_H
		hu.pressed = false
		Input.parse_input_event(hu)
		Input.flush_buffered_events()
		await _wait(0.3)
		_check(tap_open and tap_closed and held_open and not game.help_open,
			"H: tap opens (%s) and closes (%s) the controls card, hold shows it (%s) until let go (%s)" % [tap_open, tap_closed, held_open, not game.help_open])
		if game.help_open:
			game._toggle_help(false)
		await _wait(0.3)
		# 4. Round 21: the caddie's card shows in free play, and T hides and
		# shows it again (twice, so the saved choice ends where it started).
		var was: bool = game.caddie_tips
		if not was:
			await _key(KEY_T)
			await _wait(0.2)
		await _wait(2.0)
		var p: Control = game.hud.caddie_panel
		_check(p != null and p.visible and game.hud.caddie_label.text != "", "caddie card shows in free play: %s" % (game.hud.caddie_label.text if p else "none"))
		await _key(KEY_T)
		await _wait(0.3)
		_check(not game.caddie_tips and not p.visible, "T hides the caddie card")
		await _key(KEY_T)
		await _wait(2.0)
		_check(game.caddie_tips and p.visible, "T shows it again")
		if not was:
			await _key(KEY_T)
			await _wait(0.2)
		# 4b. Round 26: R replays the last shot and changes nothing.
		var st0: int = game.strokes
		var bp0: Vector3 = game.ball_pos
		await _key(KEY_R)
		await _wait(0.6)
		_check(game.state == Game.S.REPLAY and game.hud.replay_badge.visible and not game.golfer.visible and game.cam.mode == CameraRig.Mode.REPLAY,
			"R starts the replay (state %s)" % Game.S.keys()[game.state])
		var moved := false
		var p0: Vector3 = game._rp_pos
		for i in 6000:
			await process_frame
			if game._rp_pos.distance_to(p0) > 1.0:
				moved = true
			if game.state == Game.S.AIM:
				break
		await _wait(0.6)
		_check(moved, "the replay ball moves")
		_check(game.state == Game.S.AIM and game.strokes == st0 and game.ball_pos.distance_to(bp0) < 0.001 and game.golfer.visible
			and not game.hud.replay_badge.visible and game.cam.mode == CameraRig.Mode.AIM,
			"replay ends back at the shot, nothing changed (strokes %d -> %d, state %s)" % [st0, game.strokes, Game.S.keys()[game.state]])
		await _key(KEY_R)
		await _wait(1.0)
		await _key(KEY_R)
		await _wait(0.8)
		_check(game.state == Game.S.AIM and game.strokes == st0 and game.golfer.visible, "R again skips the replay (state %s)" % Game.S.keys()[game.state])
		# 4c. Round 27: the shot is kept for the hole's shot tracker.
		var hs: Array = game._hole_shots
		_check(hs.size() == 1 and int(hs[0]["n"]) == 1 and (hs[0]["track"] as PackedVector2Array).size() >= 2,
			"first shot kept for the tracker (%d kept)" % hs.size())
		# 4d. Round 31: holding V shows the yardage book, letting go hides it.
		if game.club != Clubs.PUTTER:
			var ev := InputEventKey.new()
			ev.physical_keycode = KEY_V
			ev.pressed = true
			Input.parse_input_event(ev)
			Input.flush_buffered_events()
			await _wait(0.3)
			var rows_n: int = game.hud.book_grid.get_child_count()
			_check(game.hud.book_panel.visible and rows_n >= 3 * 10, "holding V shows the yardage book (%d cells)" % rows_n)
			var up := InputEventKey.new()
			up.physical_keycode = KEY_V
			up.pressed = false
			Input.parse_input_event(up)
			Input.flush_buffered_events()
			await _wait(0.3)
			_check(not game.hud.book_panel.visible, "letting go of V hides it")
		# 5. Round 24: M takes the last shot again (free play): the stroke
		# comes off and the ball is back where it was struck from.
		var st_before: int = game.strokes
		var from: Vector3 = game.shot_from
		await _wait(0.4)
		await _key(KEY_M)
		await _wait(1.2)
		_check(game.state == Game.S.AIM and game.strokes == st_before - 1 and game.ball_pos.distance_to(from) < 0.01 and game.mulligans == 1,
			"M takes a mulligan (strokes %d -> %d, ball back %.3f m off, state %s)" % [st_before, game.strokes, game.ball_pos.distance_to(from), Game.S.keys()[game.state]])
		await _key(KEY_M)
		await _wait(0.5)
		_check(game.strokes == st_before - 1 and game.mulligans == 1, "a second M does nothing before the next shot")
		await _key(KEY_R)
		await _wait(0.4)
		_check(game.state == Game.S.AIM, "no replay of a shot taken back")
		_check(game._hole_shots.is_empty(), "a mulligan takes the shot off the tracker")
		# 6. Round 28: G taps in a putt inside 2 feet for one stroke (free play).
		var pin3: Vector3 = game._v3(game.layout.pin)
		var green_dir := Vector3(1, 0, 0)
		game.ball_pos = pin3 + green_dir * 1.5
		game.ball_pos.y = game.world.terrain.height(game.ball_pos.x, game.ball_pos.z)
		game._new_shot()
		game._enter_aim()
		await _wait(0.4)
		var s0: int = game.strokes
		await _key(KEY_G)
		await _wait(0.3)
		_check(game.state == Game.S.AIM and game.strokes == s0, "G does nothing from 5 feet")
		game.ball_pos = pin3 + green_dir * 0.4
		game.ball_pos.y = game.world.terrain.height(game.ball_pos.x, game.ball_pos.z)
		game._new_shot()
		game._enter_aim()
		await _wait(0.4)
		if game.lie == HoleLayout.Surf.GREEN:
			_check(game._can_gimme() and game.hud.hint_label.text.begins_with("Inside 2 feet"), "gimme offered inside 2 feet")
			await _key(KEY_G)
			await _wait(0.4)
			_check(game.state == Game.S.HOLE_DONE and game.strokes == s0 + 1 and int(game.scores[game.hole_k]) == s0 + 1,
				"G taps it in for one stroke (strokes %d -> %d, state %s)" % [s0, game.strokes, Game.S.keys()[game.state]])
		else:
			print("SKIP gimme check: test spot is not on the green")
	# 7. Round 32: the swing setting sizes the sweet spot.
	var keep_level: int = game.swing_level
	game.accuracy = 0.07
	game.swing_level = 0
	var easy_in: bool = game._in_zone()
	game.swing_level = 1
	var std_in: bool = game._in_zone()
	game.accuracy = 0.04
	game.swing_level = 2
	var tour_in: bool = game._in_zone()
	game.swing_level = keep_level
	_check(easy_in and not std_in and not tour_in, "swing setting: a tap 0.07 off is in the zone on Easy only, 0.04 off is out on Tour")
	# 8. Round 33: which holed shots get an automatic highlight replay.
	var ks: int = game.strokes
	var kc: int = game.club
	var kd: float = game.shot_dist0
	game.strokes = 3
	game.club = Clubs.PUTTER
	game.shot_dist0 = 12.0
	var long_putt: bool = game._highlight_worthy(-1)
	game.shot_dist0 = 2.0
	var short_putt: bool = game._highlight_worthy(-1)
	game.club = 8
	game.shot_dist0 = 15.0
	var chip_in: bool = game._highlight_worthy(0)
	game.strokes = ks
	game.club = kc
	game.shot_dist0 = kd
	_check(long_putt and chip_in and not short_putt, "highlights: a 40 ft putt and a chip-in yes, a 6 ft birdie putt no")
	# 9. Round 36: free play's wind setting is on Course unless chosen.
	var th: Dictionary = game.course["theme"]
	# (Round 87: the hole's own wind; round 58's shifts between shots may
	# take the wind of the moment a fifth above it, which failed now and then.)
	_check(game.wind_level == Game.load_wind_level() and game._wind_base_mph <= (float(th["wind_max"]) + 0.01) * Game.WIND_SCALE[game.wind_level]
			and game.wind_mph <= game._wind_base_mph * (1.0 + Game.WIND_GUST) + 0.01,
		"wind setting %s, hole wind %.1f mph within the course's range (now %.1f)" % [Game.WIND_LEVELS[game.wind_level], game._wind_base_mph, game.wind_mph])
	# 10. Round 37: the flagstick is in play. A ball thrown flat at the pole
	# at waist height bounces back off it; one dropping onto the base of
	# the pole falls into the cup.
	var pb := BallPhysics.new(game.world)
	var pin3 := Vector3(game.layout.pin.x, game.world.terrain.height(game.layout.pin.x, game.layout.pin.y), game.layout.pin.y)
	pb.launch(pin3 + Vector3(-3.0, 1.0, 0.0), Vector2.RIGHT, 8.0, 0.0001, 0.0, 0.0)
	pb.state = BallPhysics.State.FLYING
	for i in 120:
		pb.step(BallPhysics.DT)
	_check(pb.pin_hit and pb.vel.x < 0.0, "ball thrown at the flagstick bounces off it (pin hit %s, speed back %.1f m/s)" % [pb.pin_hit, -pb.vel.x])
	pb.launch(pin3 + Vector3(-0.6, 0.12, 0.0), Vector2.RIGHT, 3.0, 0.0001, 0.0, 0.0)
	pb.state = BallPhysics.State.FLYING
	pb.vel.y = -0.3
	for i in 480:
		pb.step(BallPhysics.DT)
	_check(pb.pin_hit and pb.state == BallPhysics.State.HOLED, "ball dropping onto the bottom of the pole falls in (state %d)" % pb.state)
	# 11. Round 38: rumble. No pad in the test, so check the strengths it
	# would ask for and the pause menu toggle (saved, then restored).
	game.autoplay = false
	var was_on := game.rumble_on
	game._on_menu("rumble")
	_check(game.rumble_on != was_on and Game.load_rumble() == game.rumble_on and game.hud.rumble_btn.text.ends_with("OFF" if was_on else "ON"),
		"pause menu turns rumble %s and saves it" % ("off" if was_on else "on"))
	game._on_menu("rumble")
	_check(game.rumble_on == was_on and Game.load_rumble() == was_on, "and back %s" % ("on" if was_on else "off"))
	# 12. Round 39: unplayable lie. A ball just next to a tree trunk: U drops
	# it within two club lengths, no nearer the hole, on a clearer spot,
	# for one stroke.
	var mid: Vector2 = (game.layout.tee_pos + game.layout.pin) * 0.5
	var best_t := Vector4.ZERO
	var best_d := 1e9
	for t in game.world.trunks:
		var dd := Vector2(t.x, t.z).distance_to(mid)
		var tq := Vector2(t.x, t.z) + (game.layout.pin - Vector2(t.x, t.z)).normalized() * (t.w + 0.35)
		var sq := game.layout.surface_at(tq, game.world.terrain.height(tq.x, tq.y))
		if dd < best_d and sq != HoleLayout.Surf.WATER and sq != HoleLayout.Surf.OOB and sq != HoleLayout.Surf.GREEN and sq != HoleLayout.Surf.TEE:
			best_d = dd
			best_t = t
	if best_d < 1e8:
		var bq := Vector2(best_t.x, best_t.z) + (game.layout.pin - Vector2(best_t.x, best_t.z)).normalized() * (best_t.w + 0.35)
		game.ball_pos = Vector3(bq.x, game.world.terrain.height(bq.x, bq.y) + BallPhysics.RADIUS, bq.y)
		game.strokes = maxi(game.strokes, 1)
		game._set_state(Game.S.AIM)
		game._new_shot()
		game._enter_aim()
		await _wait(0.4)
		var rank0 := {}
		var sc0: float = game._drop_score(bq, game.lie, rank0)
		var d_before: float = game._dist_to_pin()
		var st0: int = game.strokes
		await _key(KEY_U)
		await _wait(0.9)
		var moved: float = Vector2(game.ball_pos.x - bq.x, game.ball_pos.z - bq.y).length()
		var sc1: float = game._drop_score(Vector2(game.ball_pos.x, game.ball_pos.z), game.lie, rank0)
		_check(game.state == Game.S.AIM and game.strokes == st0 + 1 and moved > 0.5 and moved <= Game.UNPLAYABLE_R + 0.01 and game._dist_to_pin() >= d_before - 0.02 and sc1 < sc0,
			"U by a tree trunk: one-stroke drop %.1f m away, no nearer the hole (%.1f -> %.1f m), clearer spot (%.1f -> %.1f)" % [moved, d_before, game._dist_to_pin(), sc0, sc1])
	else:
		print("SKIP no tree for the unplayable check")
	# 13. Round 40: a putt tracking at the hole slows down for its last few
	# feet. Find a 4 m putt on this green that drops, then roll it live.
	var found := {}
	var pinv: Vector2 = game.layout.pin
	for ai in 16:
		var from2: Vector2 = pinv + Vector2.from_angle(TAU * ai / 16.0) * 4.0
		if game.layout.green_sdf(from2) > -0.5:
			continue
		var p3 := Vector3(from2.x, game.world.terrain.height(from2.x, from2.y) + BallPhysics.RADIUS, from2.y)
		for pk in range(4, 60):
			var spp := ShotMaker.params(Clubs.PUTTER, pk * 0.01, HoleLayout.Surf.GREEN, 0, 0.0, 1)
			var pr := BallPhysics.predict(game.world, p3, (pinv - from2).normalized(), spp["speed"], spp["launch"], 0.0, 0.0, Vector3.ZERO, 20.0)
			if pr["state"] == BallPhysics.State.HOLED:
				found = {"pos": p3, "dir": (pinv - from2).normalized(), "sp": spp}
				break
		if not found.is_empty():
			break
	if found.is_empty():
		print("SKIP no straight-in 4 m putt found for the slow-motion check")
	else:
		game.ball_pos = found["pos"]
		game._set_state(Game.S.AIM)
		game._new_shot()
		game.club = Clubs.PUTTER
		game.shot_dist0 = 4.0
		game.drama_k = 1.0
		game.drama_seen = false
		var fsp: Dictionary = found["sp"]
		game.ball.wind = Vector3.ZERO
		game.ball.launch(found["pos"], found["dir"], fsp["speed"], fsp["launch"], 0.0, 0.0)
		game.flight_track = PackedVector2Array([Vector2(found["pos"].x, found["pos"].z)])
		game._set_state(Game.S.FLIGHT)
		var t0 := Time.get_ticks_msec()
		var min_k := 1.0
		while game.state == Game.S.FLIGHT and Time.get_ticks_msec() - t0 < 20000:
			await process_frame
			min_k = minf(min_k, game.drama_k)
		_check(game.drama_seen and min_k < 0.6 and game.ball.state == BallPhysics.State.HOLED,
			"a 4 m putt tracking at the cup slows to %.2f speed for its last feet, then drops" % min_k)
	# 14. Round 41: F cycles the shot types the club allows; a punch flies
	# lower and a flop higher than a normal swing with the same wedge.
	var tee_like: Vector2 = (game.layout.tee_pos + game.layout.pin) * 0.5
	game.ball_pos = Vector3(tee_like.x, game.world.terrain.height(tee_like.x, tee_like.y) + BallPhysics.RADIUS, tee_like.y)
	game._set_state(Game.S.AIM)
	game._new_shot()
	game._enter_aim()
	await _wait(0.3)
	while game.club != 11 and game.club != Clubs.PUTTER:
		await _key(KEY_E)
	if game.club == 11:
		var seen: Array = [game.shot_type]
		for i in 3:
			await _key(KEY_F)
			seen.append(game.shot_type)
		_check(seen == [0, 1, 2, 0] and game.hud.spin_label.text == "", "F on the sand wedge: normal, punch, flop, normal (%s)" % [seen])
		var apex := []
		for st in 3:
			var sp := ShotMaker.params(11, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0, 0, Vector2.ZERO, "", st)
			var r := BallPhysics.predict(game.world, game.ball_pos, game.aim_dir, sp["speed"], sp["launch"], sp["spin"], 0.0)
			var h := 0.0
			for p in r["points"]:
				h = maxf(h, p.y - game.ball_pos.y)
			apex.append(h)
		_check(apex[1] < apex[0] * 0.7 and apex[2] > apex[0] * 0.95, "punch flies lower, flop at least as high (peaks %.0f / %.0f / %.0f m)" % apex)
		await _key(KEY_F)
		_check(game.shot_type == 1 and game.hud.spin_label.text.begins_with("PUNCH"), "club panel names the punch")
		await _key(KEY_Q)
		_check(game.shot_type == 1, "a punch stays on the gap wedge")
		for i in 14:
			if not ShotMaker.shot_type_ok(1, game.club):
				break
			await _key(KEY_Q)
		_check(game.shot_type == 0, "no punch with the %s" % Clubs.get_club(game.club)["name"])
	# 15. Round 42: the caddie calls out trees and tucked pins. Along the
	# middle of the hole it should mostly stay quiet; right behind a tree
	# it should say so.
	var calls := 0
	var spots := 0
	var lt: Vector2 = game.layout.tee_pos
	var lp: Vector2 = game.layout.pin
	for k in range(3, 19):
		var q: Vector2 = lt.lerp(lp, k / 20.0)
		var sq := game.layout.surface_at(q, game.world.terrain.height(q.x, q.y))
		if sq == HoleLayout.Surf.WATER or sq == HoleLayout.Surf.OOB or sq == HoleLayout.Surf.GREEN:
			continue
		game.ball_pos = Vector3(q.x, game.world.terrain.height(q.x, q.y) + BallPhysics.RADIUS, q.y)
		game._set_state(Game.S.AIM)
		game._new_shot()
		game._caddy_token += 1
		var tr: String = await game._caddy_trouble(q, game.aim_dir, (lp - q).normalized(), game._dist_to_pin())
		spots += 1
		if tr != "":
			calls += 1
			print("  caddie at %d m: %s" % [roundi(game._dist_to_pin()), tr])
	_check(spots > 0 and calls * 4 <= spots, "caddie mostly quiet down the middle (%d calls from %d spots)" % [calls, spots])
	var tb := Vector4.ZERO
	var tbd := 1e9
	for t in game.world.trunks:
		var tq := Vector2(t.x, t.z) + (Vector2(t.x, t.z) - lp).normalized() * 3.0
		var ssq := game.layout.surface_at(tq, game.world.terrain.height(tq.x, tq.y))
		var dd := Vector2(t.x, t.z).distance_to(lt.lerp(lp, 0.5))
		if dd < tbd and Vector2(t.x, t.z).distance_to(lp) > 60.0 and ssq != HoleLayout.Surf.WATER and ssq != HoleLayout.Surf.OOB and ssq != HoleLayout.Surf.GREEN and ssq != HoleLayout.Surf.TEE:
			tbd = dd
			tb = t
	if tbd < 1e8:
		var bq2 := Vector2(tb.x, tb.z) + (Vector2(tb.x, tb.z) - lp).normalized() * 3.0
		game.ball_pos = Vector3(bq2.x, game.world.terrain.height(bq2.x, bq2.y) + BallPhysics.RADIUS, bq2.y)
		game._set_state(Game.S.AIM)
		game._new_shot()
		var tr2: String = await game._caddy_trouble(bq2, (lp - bq2).normalized(), (lp - bq2).normalized(), game._dist_to_pin())
		print("  caddie 3 m behind a tree: ", tr2)
		_check(tr2.begins_with("Branches") or tr2.begins_with("No room"), "caddie calls the tree 3 m in front")
	# 16. Round 44: the caddie and the yardage book follow the shot type.
	var p44: Vector2 = game.layout.pin + (game.layout.tee_pos - game.layout.pin).normalized() * 110.0
	game.ball_pos = Vector3(p44.x, game.world.terrain.height(p44.x, p44.y) + BallPhysics.RADIUS, p44.y)
	game.caddie_tips = true
	game._set_state(Game.S.AIM)
	game._new_shot()
	game._enter_aim()
	await _wait(1.5)
	if game.club != Clubs.PUTTER and ShotMaker.shot_type_ok(1, game.club):
		while game.shot_type != 1:
			await _key(KEY_F)
		await _wait(2.5)
		var ct: String = game.hud.caddie_label.text
		_check(ct.to_lower().contains("punch") or ct.contains("No room"), "caddie names the punch: %s" % ct)
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_V
		ev.pressed = true
		Input.parse_input_event(ev)
		await _wait(0.4)
		var bsub: String = game.hud.book_sub.text
		var has_driver := false
		for ch in game.hud.book_grid.get_children():
			if ch is Label and (ch as Label).text.to_upper() == "DRIVER":
				has_driver = true
		_check(game.hud.book_panel.visible and bsub.contains("punch") and not has_driver, "yardage book shows punch carries, no driver (%s)" % bsub)
		ev = InputEventKey.new()
		ev.physical_keycode = KEY_V
		ev.pressed = false
		Input.parse_input_event(ev)
		await _wait(0.2)
	else:
		print("SKIP no punch club at 110 m")
	# 17. Round 45: a drive longer than the career best is called at once.
	game.autoplay = false
	var mull_was: int = game.mulligans
	game.mulligans = 0
	game._career = {"long_drive": 280, "long_putt_ft": 30}
	var ok_round: bool = game._records_count()
	var was_d: int = game._check_long_drive(301) if game.layout.par >= 4 else 280
	var again: int = game._check_long_drive(295) if game.layout.par >= 4 else -1
	var was_p: int = game._check_long_putt(42)
	_check(not ok_round or (was_d == 280 and again == -1 and was_p == 30 and game._career["long_putt_ft"] == 42),
		"career long drive and putt caught live (round counts %s, drive was %d, putt was %d)" % [ok_round, was_d, was_p])
	game.mulligans = 1
	_check(not game._records_count(), "not in a round with a mulligan")
	game.mulligans = mull_was
	game._career = {}
	# 18. Round 46: middle and forward tees, on every hole of this course.
	var keep_lay = game.layout
	var keep_lv: int = game.tee_level
	var shorter := [0, 0, 0]
	var on_tee := 0
	var nholes := 0
	for hh in 18:
		var lay18 := HoleLayout.new(game.course_i, hh)
		var w18 := HoleWorld.create_physics_only(lay18)
		game.layout = lay18
		var ys := []
		for lv in 3:
			game.tee_level = lv
			var ts: Dictionary = game._tee_spot()
			ys.append(int(ts["yards"]))
			var tp: Vector2 = ts["pos"]
			if lv > 0 and lay18.surface_at(tp, w18.terrain.height(tp.x, tp.y)) == HoleLayout.Surf.TEE:
				on_tee += 1
		nholes += 1
		if ys[1] < ys[0]:
			shorter[1] += 1
		if ys[2] < ys[1]:
			shorter[2] += 1
	game.layout = keep_lay
	game.tee_level = keep_lv
	_check(shorter[1] >= 15 and shorter[2] >= 12 and on_tee == 36, "middle tees shorter on %d of %d holes, forward shorter again on %d; all %d spots on a tee" % [shorter[1], nholes, shorter[2], on_tee])
	# 19. Round 49: Stableford. Points per hole, and K picks up once a hole
	# can't score.
	_check(Game.points_for(3, 4) == 3 and Game.points_for(4, 4) == 2 and Game.points_for(6, 4) == 0 and Game.points_for(2, 5) == 5,
		"Stableford points: birdie 3, par 2, double 0, albatross 5")
	var keep_sf: bool = game.stableford
	game.stableford = true
	var hk19: int = game.hole_k
	game.scores[hk19] = null
	game._set_state(Game.S.AIM)
	game.strokes = game.layout.par + 2
	game._update_hint()
	var hint_ok: bool = game.hud.hint_label.text.begins_with("No points left")
	await _key(KEY_K)
	await _wait(0.3)
	_check(hint_ok and game.state == Game.S.HOLE_DONE and int(game.scores[hk19]) == game.layout.par + 2 and game.hud.score_label.text.begins_with("POINTS"),
		"K picks up once a hole can't score (score %s, HUD %s)" % [game.scores[hk19], game.hud.score_label.text])
	var sd19: Dictionary = game._score_data()
	_check(sd19.has("points") and int(sd19["holes"][hk19].get("points", -1)) == 0, "scorecard has a points row")
	game.stableford = keep_sf
	# 20. Round 51: sound settings. Esc, then Settings: left on the shot
	# sounds row lowers that bus, Esc goes back to the pause menu.
	var keep_fx := Sfx.load_volume("effects")
	Sfx.save_volume("effects", 10)
	Sfx.apply_volumes()
	await _key(KEY_ESCAPE)
	await _wait(0.4)
	game._on_menu("settings")
	await _wait(0.2)
	var fx_btn: Button = game.hud.volume_btns["effects"]
	fx_btn.grab_focus()
	await _wait(0.1)
	await _key_ui(KEY_LEFT)
	await _key_ui(KEY_LEFT)
	await _wait(0.2)
	var fxi := AudioServer.get_bus_index("Effects")
	var db20 := AudioServer.get_bus_volume_db(fxi)
	var lv20 := Sfx.load_volume("effects")
	var lab20 := fx_btn.text
	await _key(KEY_ESCAPE)
	await _wait(0.3)
	_check(game.paused and lv20 == 8 and absf(db20 - linear_to_db(0.64)) < 0.1 and lab20.contains("80%") and game.hud.pause_box.visible and not game.hud.settings_open,
		"Settings: left twice on shot sounds sets 80%% (bus %.1f dB, %s), Esc back to the pause menu" % [db20, lab20.strip_edges()])
	await _key(KEY_ESCAPE)
	await _wait(0.4)
	Sfx.save_volume("effects", keep_fx)
	Sfx.apply_volumes()
	_check(not game.paused and AudioServer.get_bus_index("Crowd") >= 0 and AudioServer.get_bus_index("Nature") >= 0 and game.sfx.players[0].bus == "Effects" and game.sfx.ambience.bus == "Nature",
		"shot sounds, crowd and nature each on their own bus; Esc resumes")
	# 21. Round 55: C goes aim -> landing -> ball view -> aim (putter: aim ->
	# ball view -> aim), and the aim line hides in the ball view.
	game.scores[game.hole_k] = null
	game.club = 0
	game._enter_aim()
	await _wait(0.3)
	var modes21: Array = []
	for i in 3:
		await _key(KEY_C)
		await _wait(0.15)
		modes21.append(game.cam.mode)
	var arc_hidden: bool = modes21[1] == CameraRig.Mode.LIE
	game.club = Clubs.PUTTER
	await _key(KEY_C)
	await _wait(0.15)
	var putt21: int = game.cam.mode
	await _key(KEY_C)
	await _wait(0.15)
	_check(modes21 == [CameraRig.Mode.LANDING, CameraRig.Mode.LIE, CameraRig.Mode.AIM] and putt21 == CameraRig.Mode.LIE and game.cam.mode == CameraRig.Mode.AIM and arc_hidden,
		"C cycles landing view, ball view, aim (%s); with the putter straight to the ball view" % [modes21])
	# 22. Round 58: the wind shifts between shots, around the hole's own wind.
	var base_m: float = game._wind_base_mph
	var base_d: Vector2 = game._wind_base_dir
	var ok22 := base_m > 0.5
	var lo := 1e9
	var hi := 0.0
	var amax := 0.0
	for i in 60:
		game._shift_wind()
		lo = minf(lo, game.wind_mph)
		hi = maxf(hi, game.wind_mph)
		amax = maxf(amax, absf(Vector2(game.wind.x, game.wind.z).angle_to(base_d)))
		ok22 = ok22 and absf(Vector2(game.wind.x, game.wind.z).length() - game.wind_mph * 0.447) < 0.01
	ok22 = ok22 and lo >= base_m * 0.79 and hi <= base_m * 1.21 and hi - lo > base_m * 0.15 and amax <= Game.WIND_SWING + 0.01 and amax > 0.1
	_check(ok22 and game._wind_base_mph == base_m, "wind shifts %.1f to %.1f mph around %.1f, up to %d degrees" % [lo, hi, base_m, roundi(rad_to_deg(amax))])
	# 23. Round 62: achievements. A round of 18 birdies earns Breaking 80,
	# Under par and Clean card; the same key twice is not new.
	var cfg23 := ConfigFile.new()
	cfg23.load(Records.SETTINGS)
	var keep23 = cfg23.get_value("achievements", "earned", [])
	cfg23.set_value("achievements", "earned", [])
	cfg23.save(Records.SETTINGS)
	var keep_scores: Array = game.scores.duplicate()
	var keep_m: int = game.match_level
	game.match_level = -1
	game.mulligans = 0
	game.swing_level = 1
	game.wind_level = 1
	game.tee_level = 0
	game.stableford = false
	for i in game.holes.size():
		game.scores[i] = int(game.course["holes"][game.holes[i]]["p"]) - 1
	game._round_achievements()
	var got23: Array = Records.achievements()
	var again23 := Records.earn("break_80")
	_check(game.holes.size() == 18 and got23.has("break_80") and got23.has("under_par") and got23.has("clean_card") and not again23, "achievements: a round of birdies earns %s; earning one twice is not new" % [got23])
	game.scores = keep_scores
	game.match_level = keep_m
	cfg23.load(Records.SETTINGS)
	cfg23.set_value("achievements", "earned", keep23)
	cfg23.save(Records.SETTINGS)
	print("INPUT TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
