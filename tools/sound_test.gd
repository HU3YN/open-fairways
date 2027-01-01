extends SceneTree
## Round 72: sounds. The tests run with the Dummy audio driver, so this
## checks which sound each situation asks for (Sfx.log_plays) and what the
## looping players were given, rather than listening:
##   * every looping player loops the whole file (the loop end used to be
##     data.size() / 2, a fifth of a QOA-compressed file);
##   * a captured mix of the ball-roll loop has no jump at the loop point;
##   * the strike follows the club, the lie and the contact;
##   * each landing surface, the cart path and the trees get their own sound;
##   * the cart: motor and tyres while it moves (path vs grass), silent when
##     parked, a squeal on a hard stop, the beeper in reverse, a thump into a tree, the seat creak
##     getting in and out;
##   * another group's strike far away is heard later than it is seen.
## Run: godot --headless --path . --script tools/sound_test.gd -- --roam --course 1 --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		await process_frame


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _hold(actions: Array, sec: float) -> void:
	for a in actions:
		Input.action_press(a)
	await _wait(sec)
	for a in actions:
		Input.action_release(a)


func _samples(s: AudioStreamWAV) -> int:
	return roundi(s.get_length() * s.mix_rate)


## The sounds asked for since the last call.
func _took(sfx: Sfx) -> Array[String]:
	var out := sfx.played.duplicate()
	sfx.played.clear()
	return out


func _run(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.DRIVE:
			break
	if game.help_open:
		game._toggle_help(false)
	var sfx := game.sfx
	sfx.log_plays = true
	await _wait(0.5)

	# --- Loops play the whole file ---------------------------------------
	var loops := {"roll": sfx.roll, "ambience": sfx.ambience}
	for n in sfx.life_players:
		loops["life " + n] = sfx.life_players[n]
	var all_whole := true
	var told := []
	for n in loops:
		var p: AudioStreamPlayer = loops[n]
		if p == null or not p.stream is AudioStreamWAV:
			continue
		var s: AudioStreamWAV = p.stream
		var whole := s.loop_mode == AudioStreamWAV.LOOP_FORWARD and s.loop_end == _samples(s) - 1
		all_whole = all_whole and whole
		told.append("%s %d/%d" % [n, s.loop_end, _samples(s)])
	_check(all_whole and told.size() >= 2, "every looping player loops its whole file (%s)" % ", ".join(told))
	var raw: AudioStreamWAV = load("res://audio/roll.wav")
	_check(raw.data.size() / 2 < _samples(raw) * 0.5, "the old loop end (data size / 2 = %d) was well short of the %d samples (QOA)" % [raw.data.size() / 2, _samples(raw)])

	# --- A captured loop has no jump at its loop point -------------------
	await _loop_capture(game)

	# --- Strikes ----------------------------------------------------------
	game.locked_power = 0.9
	game.accuracy = 0.0
	var cases := [
		[0, HoleLayout.Surf.TEE, 0.0, ["strike_driver", "strike_pure"], "driver off the tee (flushed: round 113's crisp layer)"],
		[1, HoleLayout.Surf.FAIRWAY, 0.0, ["strike_wood", "strike_pure", "turf_fairway"], "3 wood off the fairway (and a brush of turf)"],
		[6, HoleLayout.Surf.FAIRWAY, 0.0, ["strike_iron", "strike_pure", "turf_fairway"], "7 iron off the fairway takes a divot"],
		[6, HoleLayout.Surf.TEE, 0.0, ["strike_iron", "strike_pure", "turf_fairway"], "7 iron off a tee nicks the turf"],
		[10, HoleLayout.Surf.ROUGH, 0.0, ["strike_wedge", "turf_rough"], "wedge from the rough rips the grass"],
		[11, HoleLayout.Surf.SAND, 0.0, ["strike_sand"], "sand wedge from a bunker"],
		[13, HoleLayout.Surf.GREEN, 0.0, ["strike_putt"], "putter"],
		[6, HoleLayout.Surf.FAIRWAY, 0.2, ["strike_iron", "strike_thin", "turf_fairway"], "early mishit: thin"],
		[6, HoleLayout.Surf.FAIRWAY, -0.2, ["strike_iron", "strike_heavy", "turf_fairway"], "late mishit: heavy"],
		[6, HoleLayout.Surf.FAIRWAY, 0.0, ["strike_iron", "turf_fairway"], "a soft half swing is not 'flushed'", 0.5],
	]
	for c in cases:
		game.club = c[0]
		game.lie = c[1]
		game.accuracy = c[2]
		game.locked_power = c[5] if c.size() > 5 else 0.9
		_took(sfx)
		game._play_hit_sound()
		var got := _took(sfx)
		var want: Array = c[3]
		_check(got == Array(want, TYPE_STRING, "", null), "%s: %s" % [c[4], ", ".join(got)])
	game.accuracy = 0.0
	game.locked_power = 0.9

	# --- Landings ---------------------------------------------------------
	var land := [
		[HoleLayout.Surf.FAIRWAY, "land_fairway"], [HoleLayout.Surf.FIRST_CUT, "land_fairway"],
		[HoleLayout.Surf.ROUGH, "land_rough"], [HoleLayout.Surf.GREEN, "land_green"],
		[HoleLayout.Surf.FRINGE, "land_green"], [HoleLayout.Surf.SAND, "land_bunker"],
		[HoleLayout.Surf.WASTE, "land_hard"],
	]
	game.club = 6
	var far_off := Vector3(game.layout.green_c.x, 0.0, game.layout.green_c.y)
	for l in land:
		game.last_bounce_sound = -10.0
		game.ball.events = [{"type": "bounce", "pos": far_off, "surface": l[0], "speed": 12.0}]
		_took(sfx)
		game._handle_events()
		var got := _took(sfx)
		_check(got.has(l[1]), "landing on %s: %s" % [HoleLayout.SURF_NAMES[l[0]], ", ".join(got)])
	var line: PackedVector2Array = game.world.furniture.path_line if game.world.furniture else PackedVector2Array()
	if line.size() > 10:
		var q := line[line.size() / 2]
		game.last_bounce_sound = -10.0
		game.ball.events = [{"type": "bounce", "pos": Vector3(q.x, 0.0, q.y), "surface": HoleLayout.Surf.ROUGH, "speed": 12.0}]
		_took(sfx)
		game._handle_events()
		var got := _took(sfx)
		_check(got.has("land_path"), "landing on the cart path clacks: %s" % ", ".join(got))
	else:
		print("SKIP no cart path on this hole")
	var tree_names := {}
	for i in 30:
		game.ball.events = [{"type": "tree", "pos": far_off, "wood": true}]
		_took(sfx)
		game._handle_events()
		for n in _took(sfx):
			tree_names[n] = true
	_check(tree_names.has("tree_hit") and tree_names.has("tree_branch"), "wood hits vary between trunk and branch: %s" % ", ".join(tree_names.keys()))
	game.ball.events = [{"type": "tree", "pos": far_off, "wood": false}]
	_took(sfx)
	game._handle_events()
	_check(_took(sfx) == Array(["leaves"], TYPE_STRING, "", null), "through the leaves: leaves")
	game.ball.events.clear()

	# --- The cart -----------------------------------------------------------
	game.cart.speed = 0.0
	game.cart.pos = Vector2(game.ball_pos.x, game.ball_pos.z) + Vector2(4.0, -4.0)
	await _wait(0.6)
	_check(sfx.cart_playing().is_empty(), "a parked cart is silent (%s)" % str(sfx.cart_playing()))
	_took(sfx)
	await _hold(["spin_up"], 2.0)
	var on := sfx.cart_playing()
	var motor: AudioStreamPlayer = sfx._cart_players.get("motor")
	_check(on.has("motor") and (on.has("grass") or on.has("path")), "driving: motor and tyres play (%s)" % str(on))
	_check(motor != null and motor.pitch_scale > 1.0 and motor.volume_db > -30.0, "the motor whine rises with speed (pitch %.2f, %.1f dB at %.1f m/s)" % [motor.pitch_scale if motor else 0.0, motor.volume_db if motor else -80.0, game.cart.speed])
	var ms: AudioStreamWAV = motor.stream if motor else null
	_check(ms != null and ms.loop_end == _samples(ms) - 1, "the motor loops its whole file")
	Input.action_press("spin_up")
	await _wait(0.2)
	Input.action_release("spin_up")
	await _hold(["spin_down"], 1.6)
	var hard_stop := _took(sfx)
	_check(hard_stop.has("cart_brake"), "a hard stop squeals: %s" % ", ".join(hard_stop))
	await _wait(0.3)
	_check(game.cart.speed < -0.3 and sfx.cart_playing().has("reverse"), "backing up: the reversing beeper (%.1f m/s, %s)" % [game.cart.speed, str(sfx.cart_playing())])
	game.cart.speed = 0.0
	await _wait(1.0)
	_check(sfx.cart_playing().is_empty(), "stopped: the cart falls silent (%s)" % str(sfx.cart_playing()))
	# On the path vs on the grass.
	if line.size() > 20:
		var a := line[5]
		var b := line[8]
		game.cart.pos = a
		game.cart.yaw = atan2((b - a).x, (b - a).y)
		game.cart.speed = 3.0
		Input.action_press("spin_up")
		await _wait(0.9)
		var pth: AudioStreamPlayer = sfx._cart_players.get("path")
		var grs: AudioStreamPlayer = sfx._cart_players.get("grass")
		var on_path := game._cart_paved
		_check(on_path and pth.volume_db > grs.volume_db + 6.0, "on the paved path the path tyres take over (path %.1f dB, grass %.1f dB)" % [pth.volume_db, grs.volume_db])
		Input.action_release("spin_up")
	# Into a tree.
	var best := -1
	var bd := 1e9
	var here := game.cart.pos
	for i in game.world.trunks.size():
		var t: Vector4 = game.world.trunks[i]
		var d := Vector2(t.x, t.z).distance_to(here)
		if d > 20.0 and d < bd and game.world.terrain.in_grid(t.x, t.z):
			bd = d
			best = i
	if best >= 0:
		var t: Vector4 = game.world.trunks[best]
		var tp := Vector2(t.x, t.z)
		var hit_any := false
		for dir in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			game.cart.pos = tp - dir * 10.0
			game.cart.yaw = atan2(dir.x, dir.y)
			game.cart.speed = 0.0
			game.cart.blocked_by = ""
			await _wait(0.1)
			_took(sfx)
			await _hold(["spin_up"], 3.5)
			var got := _took(sfx)
			if game.cart.blocked_by == "tree" or got.has("cart_bump"):
				_check(got.has("cart_bump"), "into a tree: a thump and the clubs rattle (%s, stopped by %s)" % [", ".join(got), game.cart.blocked_by])
				hit_any = true
				break
		if not hit_any:
			print("SKIP could not drive into a tree from four sides")
	# Out of the cart and back in.
	game.cart.speed = 0.0
	game.cart.pos = Vector2(game.ball_pos.x, game.ball_pos.z) + Vector2(3.0, -3.0)
	await _wait(0.4)
	_took(sfx)
	game._press_us = Time.get_ticks_usec()
	var t0 := Time.get_ticks_msec()
	while game.state != Game.S.AIM and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	var out := _took(sfx)
	_check(game.state == Game.S.AIM and out.has("cart_seat"), "getting out creaks the seat: %s" % ", ".join(out))
	_check(sfx.cart_playing().is_empty(), "out of the cart: its loops stop")
	game._enter_drive()
	_check(_took(sfx).has("cart_seat"), "climbing back in creaks the seat")

	# --- Far strikes arrive later -------------------------------------------
	var life: Node = game._life
	if life and life.has_method("_sfx_event") and not sfx.life_shot_players.is_empty():
		var cam_p: Vector3 = life.get("_cam_pos")
		# Its level at 240 m, which marks it apart from the course's own strikes.
		var mark := "life:strike:%.2f" % (-16.0 - 20.0 * log(240.0 / 25.0) / log(10.0))
		_took(sfx)
		life._sfx_event("strike", cam_p + Vector3(240.0, 0.0, 0.0), -16.0)
		await _wait(0.35)
		var early := _took(sfx).has(mark)
		await _wait(0.7)
		var late := _took(sfx).has(mark)
		_check(not early and late, "a strike 240 m off is heard about 0.7 s after it is seen (by 0.35 s: %s, by 1.05 s: %s)" % [early, late])
	else:
		print("SKIP no course life on this quality")

	# --- Round 113: the moments ----------------------------------------------
	var cup_at := Vector3(game.layout.pin.x, 0.0, game.layout.pin.y)
	_took(sfx)
	game.ball.events = [{"type": "holed", "pos": cup_at, "speed": 1.3}]
	game._handle_events()
	var firm := _took(sfx)
	game.ball.events = [{"type": "holed", "pos": cup_at, "speed": 0.3}]
	game._handle_events()
	var soft := _took(sfx)
	_check(firm.has("cup_rattle") and soft.has("cup") and not soft.has("cup_rattle"), "a firm putt rattles in, a dying one drops (%s / %s)" % [", ".join(firm), ", ".join(soft)])
	var picks := {}
	for i in 300:
		picks[sfx._pick_far()] = true
	_check(sfx.far_life and picks.has("applause") and picks.has("cheer"), "free play: other groups clap and cheer far off now and then (%s)" % ", ".join(picks.keys()))
	sfx.crowd_react("birdie_big", 1.0)
	sfx.crowd_ooh(0.6)
	sfx.crowd_ooh(0.9)
	var crowd := _took(sfx)
	_check(crowd.has("crowd:birdie_big") and crowd.count("crowd:ooh_build") == 1, "the gallery's sounds: a big roar, one building ooh (%s)" % ", ".join(crowd))
	_check(sfx.crowd_ooh_player != null and sfx.crowd_ooh_player.volume_db > -15.0, "the ooh grows louder as the ball closes in (%.1f dB)" % (sfx.crowd_ooh_player.volume_db if sfx.crowd_ooh_player else -80.0))
	sfx.crowd_ooh_stop(true)
	await _wait(0.4)
	_check(not sfx.crowd_ooh_player.playing, "the ooh stops when the ball drops")
	print("SOUND TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


## Plays the roll loop through a capture on a spare bus for long enough to
## pass the loop point, then compares the captured mix with the WAV file
## itself, played round from its start: near the loop point the difference
## should be no bigger than the compression's own error elsewhere (no
## click). The same is done with the loop ending at the full length and with
## the old loop end, to show the check would catch a click.
func _loop_capture(game: Game) -> void:
	var src := _wav_pcm("res://audio/roll.wav")
	if src.size() < 44100:
		print("SKIP loop capture: could not read audio/roll.wav")
		return
	var bus := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, "R72Capture")
	AudioServer.set_bus_send(bus, "Master")
	var cap := AudioEffectCapture.new()
	cap.buffer_length = 10.0
	AudioServer.add_bus_effect(bus, cap)
	var raw: AudioStreamWAV = load("res://audio/roll.wav")
	var res := []
	for which in ["looped()", "end at the full length", "old end, data size / 2"]:
		var s := Sfx.looped(raw)
		if which.begins_with("end at"):
			s.loop_end = _samples(raw)
		elif which.begins_with("old"):
			s.loop_end = raw.data.size() / 2
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.bus = "R72Capture"
		game.add_child(p)
		await _wait(0.3)       # let the last run's sound clear the bus
		cap.clear_buffer()
		p.play()
		var buf := PackedFloat32Array()
		var want := s.loop_end + 30000
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 12000 and buf.size() < want:
			await process_frame
			var n := cap.get_frames_available()
			if n > 0:
				for f in cap.get_buffer(n):
					buf.append(f.x)
		p.stop()
		p.queue_free()
		if buf.size() < want:
			print("SKIP loop capture: too little audio captured (%d frames)" % buf.size())
			AudioServer.remove_bus(bus)
			return
		# Playback starts at the first sound in the capture.
		var st := 0
		while st < buf.size() and absf(buf[st]) < 1e-5:
			st += 1
		var L := s.loop_end
		var near := 0.0
		for i in range(L - 20, L + 20):
			near = maxf(near, absf(buf[st + i] - src[i % L]))
		var far := 0.0
		for i in range(2000, 22000):
			far = maxf(far, absf(buf[st + i] - src[i]))
		res.append([which, near, far])
	AudioServer.remove_bus(bus)
	var r: Array = res[0]
	_check(r[1] <= r[2] * 1.5 + 0.005, "no click where the roll loop comes round: biggest error there %.3f, the compression's own elsewhere %.3f" % [r[1], r[2]])
	for o in res.slice(1):
		print("  (%s: biggest error at its loop point %.3f, elsewhere %.3f)" % o)


## The samples of a 16-bit mono WAV file in the project (-1..1).
func _wav_pcm(path: String) -> PackedFloat32Array:
	var b := FileAccess.get_file_as_bytes(path)
	var out := PackedFloat32Array()
	var i := 12
	while i + 8 <= b.size():
		var id := b.slice(i, i + 4).get_string_from_ascii()
		var n := b.decode_u32(i + 4)
		if id == "data":
			var cnt := n / 2
			out.resize(cnt)
			for k in cnt:
				out[k] = b.decode_s16(i + 8 + k * 2) / 32768.0
			return out
		i += 8 + n + (n & 1)
	return out
