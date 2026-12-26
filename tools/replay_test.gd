extends SceneTree
## Round 89: TV-style replays and the live shot-trace card.
## - the trace card shows ball speed, height and a carry that counts up while
##   a full shot flies, and is gone again at the next aim;
## - a big shot (a stuffed approach, off the pin, a lip-out, a huge drive)
##   gets a caption, a small one gets none; a holed one says what it was;
## - a big-shot highlight starts on its own once the ball has settled, shows
##   its caption and the trace again, a tap skips it, and play goes on to the
##   next shot from the same spot with the same score;
## - R replays by hand without a caption, R again ends it;
## - the Replays setting steps Off / Holed shots / Big shots and is saved.
## Run: godot --headless --path . --script tools/replay_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		await process_frame


func _wait_state(game: Game, st: int, s: float) -> bool:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		if game.state == st:
			return true
		await process_frame
	return game.state == st


func _action(name: String) -> void:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame
	var u := InputEventAction.new()
	u.action = name
	u.pressed = false
	Input.parse_input_event(u)
	Input.flush_buffered_events()


func _run(main: Node) -> void:
	# Captions first (pure functions).
	_check(Game.big_shot_caption(false, false, 140.0, 1.2, 140.0, true, false, false) == "4 FT FROM 153 YDS", "a stuffed approach: '%s'" % Game.big_shot_caption(false, false, 140.0, 1.2, 140.0, true, false, false))
	_check(Game.big_shot_caption(false, false, 140.0, 6.0, 140.0, true, false, false) == "", "a plain green in regulation: no highlight")
	_check(Game.big_shot_caption(false, false, 30.0, 0.8, 30.0, true, false, false) == "", "a short pitch close: no highlight")
	_check(Game.big_shot_caption(false, false, 90.0, 2.5, 90.0, true, true, false).begins_with("OFF THE FLAGSTICK"), "off the flagstick")
	_check(Game.big_shot_caption(true, false, 9.0, 0.3, 9.0, true, false, true) == "LIPPED OUT FROM 30 FT", "a long putt that lips out")
	_check(Game.big_shot_caption(true, false, 9.0, 0.3, 9.0, true, false, false) == "", "a long putt left close: no highlight")
	_check(Game.big_shot_caption(false, true, 400.0, 120.0, 290.0, false, false, false) == "317 YARD DRIVE", "a huge drive")
	_check(Game.big_shot_caption(false, true, 400.0, 150.0, 255.0, false, false, false) == "", "an ordinary drive: no highlight")
	_check(Game.holed_caption(1, -2, false, 150.0) == "HOLE IN ONE FROM 164 YDS", "hole in one caption")
	_check(Game.holed_caption(3, -1, true, 10.0) == "33 FT PUTT FOR BIRDIE", "long putt caption")
	_check(Game.holed_caption(3, 0, false, 20.0) == "HOLED FROM 22 YDS FOR PAR", "chip-in caption")

	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	var ft: FlightTrace = game.hud.flight_trace
	_check(ft != null and not ft.visible, "the trace card is there and hidden at the first aim")
	# Watch the computer's tee shot.
	var seen := false
	var max_carry := 0
	var max_apex := 0
	var speed := 0
	var carry_mid := -1
	var t0 := Time.get_ticks_msec()
	while game.strokes < 1 and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
	while game.state != Game.S.FLIGHT and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
	var tag := ft.tag
	while game.state == Game.S.FLIGHT and Time.get_ticks_msec() - t0 < 120000:
		if ft.visible and ft.shown:
			seen = true
			if carry_mid < 0 and ft.carry_yds > 20:
				carry_mid = ft.carry_yds
			max_carry = maxi(max_carry, ft.carry_yds)
			max_apex = maxi(max_apex, ft.apex_ft)
			speed = ft.speed_mph
		await process_frame
	print("  trace: tag %s, %d mph, apex %d ft, carry %d yds (first read %d)" % [tag, speed, max_apex, max_carry, carry_mid])
	_check(tag == "TEE SHOT", "the tee shot is tagged TEE SHOT")
	_check(seen and speed > 80 and max_apex > 20 and max_carry > 100, "the card showed speed, apex and carry in the air")
	_check(carry_mid > 0 and carry_mid < max_carry, "the carry counts up as the ball flies")
	_check(ft.landed, "the carry stopped counting at the first bounce")
	game.hold_aim = true
	for i in 100000:
		await process_frame
		if game.state == Game.S.AIM and not game.cam.gliding():
			break
	await _wait(1.0)
	_check(not ft.visible, "the card is gone at the next aim")
	_check(game._replay_ready(), "the tee shot can be replayed")
	if not game._replay_ready():
		print("REPLAY TEST DONE, fails: %d" % fails)
		quit()
		return

	# A big-shot highlight, as if the ball had just stopped next to the pin.
	var pos0: Vector3 = game.ball_pos
	var strokes0: int = game.strokes
	game._set_state(Game.S.RESULT)
	game.result_wait = 30.0
	game._hl_pending = "4 FT FROM 153 YDS"
	game.hud.toast("Fairway", "Carry 250  ·  Total 277 yds", Hud.TEXT, 6.0)
	var started := await _wait_state(game, Game.S.REPLAY, 3.0)
	_check(started, "the highlight starts once the ball has settled")
	await _wait(1.2)
	_check(game.hud.replay_badge.visible and game.hud.replay_caption.visible and game.hud.replay_caption.text == "4 FT FROM 153 YDS", "REPLAY tab and caption up")
	_check(not game.golfer.visible, "the golfer at the ball is hidden during it")
	var drifts: Array = []
	for v in game.cam._rp_drift:
		drifts.append("%.1f" % (v as Vector3).length())
	_check(game.cam._rp_drift.size() == game.cam._rp_cams.size(), "each replay camera has its slow move (%s m)" % ", ".join(drifts))
	_check(game.hud.toast_t <= 0.0, "the result line faded before the replay (%.1f s left)" % game.hud.toast_t)
	await _wait(0.6)
	_check(ft.visible and ft.shown and ft.tag == "TEE SHOT", "the trace card runs again in the replay")
	game._press_us = Time.get_ticks_usec()
	var back := await _wait_state(game, Game.S.RESULT, 2.0)
	_check(back, "a tap skips the highlight")
	_check(not game.hud.replay_badge.visible and not game.hud.replay_caption.visible and not ft.visible, "tab, caption and card are gone")
	var aim := await _wait_state(game, Game.S.AIM, 8.0)
	_check(aim and game.golfer.visible, "then on to the next shot as usual")
	_check(game.ball_pos.distance_to(pos0) < 0.01 and game.strokes == strokes0, "same spot, same score")
	_check(game._hl_pending == "", "the highlight plays once")

	# R by hand: no caption; R again ends it.
	for i in 100000:
		await process_frame
		if game.state == Game.S.AIM and not game.cam.gliding() and game.state_t > 0.5:
			break
	await _action("replay")
	started = await _wait_state(game, Game.S.REPLAY, 2.0)
	_check(started, "R replays the last shot")
	await _wait(0.8)
	_check(game.hud.replay_badge.visible and not game.hud.replay_caption.visible, "a replay by hand has the tab but no caption")
	await _action("replay")
	back = await _wait_state(game, Game.S.AIM, 3.0)
	_check(back and game.ball_pos.distance_to(pos0) < 0.01, "R again ends it, back at the aim")

	# The setting.
	var h0 := Game.load_highlights()
	var seen_labels: Array = []
	for i in 3:
		game._on_menu("highlights")
		seen_labels.append(game.hud.highlights_btn.text)
	_check(Game.load_highlights() == h0 and game.highlights == h0, "three presses come back round (%s)" % ", ".join(seen_labels))
	_check(seen_labels.has("REPLAYS: OFF") and seen_labels.has("REPLAYS: HOLED SHOTS") and seen_labels.has("REPLAYS: BIG SHOTS"), "the button names each setting")
	print("REPLAY TEST DONE, fails: %d" % fails)
	quit()
