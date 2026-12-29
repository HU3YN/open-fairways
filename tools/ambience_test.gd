extends SceneTree
## Round 96: the course's ambience. The tests run with the Dummy audio
## driver, so this checks what the sound code chose and set up rather than
## listening:
##   * each course has its own bed (the mountain course its own "ridge");
##   * the time of day picks the day layer (dawn chorus, midday insects,
##     evening crickets), the bird spacing and the bed's level;
##   * Balanced plays only a few loops at once;
##   * every new loop loops its whole file and has no jump at the seam, and
##     the new files are mono, 22 kHz and small;
##   * the wind gets louder and higher with the wind's strength;
##   * the far sounds: right for the course, from a direction, never while
##     the course is hushed, at most one jet in a while, cheers only in a
##     championship;
##   * the course is hushed through the swing and a putt and comes back;
##   * in the game: Ironwood Ridge in the morning plays the ridge bed and
##     the chorus, the swing ducks it, and going back to the menu stops it
##     all and leaves nothing hushed.
## Run: godot --headless --path . --script tools/ambience_test.gd -- --quick --course 3 --quality 0 --light 1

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
	_run()


func _run() -> void:
	await process_frame
	await _unit()
	await _in_game()
	print("AMBIENCE TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


## Steps an Sfx by hand (its own _process is switched off).
func _step(sfx: Sfx, sec: float) -> void:
	var n := int(sec / 0.05)
	for i in n:
		sfx._process(0.05)


func _unit() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	var sfx := Sfx.new()
	root.add_child(sfx)
	await process_frame
	sfx.set_process(false)

	# --- Each course has its own bed ---------------------------------------
	var want_kind := ["coast", "forest", "desert", "ridge"]
	for i in CourseCatalog.course_count():
		var c := CourseCatalog.get_course(i)
		var k: String = c["theme"]["ambience"]
		_check(k == want_kind[i] and ResourceLoader.exists("res://audio/amb_%s.wav" % k) and Sfx.BIRDS.has(k) and Sfx.FAR_BY_KIND.has(k),
			"%s sounds like %s (bed, birds and far sounds all there)" % [c["name"], k])

	# --- Time of day and quality pick the layers ---------------------------
	var day_names := ["midday", "morning", "golden hour"]
	var want_day := {
		"coast": ["", "chorus", "crickets"], "forest": ["meadow", "chorus", "crickets"],
		"ridge": ["meadow", "chorus", "crickets"], "desert": ["insects", "chorus", "crickets"],
	}
	for k in want_day:
		for d in 3:
			for q in [0, 2]:
				sfx.stop_ambience()
				sfx.set_daypart(d)
				sfx.set_ambience(k, q)
				var dl: String = want_day[k][d]
				var ok: bool = sfx.ambience_file == "amb_" + k and sfx.day_layer == dl
				if dl != "":
					ok = ok and sfx.life_allowed.has(dl) and float(sfx.life_target[dl]) > 0.3
				# The other times' layers are off.
				for other in ["chorus", "meadow", "crickets"]:
					if other != dl and float(sfx.life_target.get(other, 0.0)) > 0.0:
						ok = false
				if q == 0:
					# Balanced: the bed, the wind and the day layer, nothing more.
					var n_loops := sfx.life_allowed.size()
					ok = ok and n_loops <= 2 and not sfx.life_allowed.has("creek")
				else:
					ok = ok and (k == "desert" or sfx.life_allowed.has("creek"))
				_check(ok, "%s at %s on %s: bed %s, day layer '%s' (%s)" % [k, day_names[d], ["Balanced", "", "Ultra"][q], sfx.ambience_file, sfx.day_layer, ", ".join(sfx.life_allowed.keys())])
	# The bed is quieter early and late, the birds sing more at dawn.
	var bed := []
	var gaps := []
	var bird_db := []
	for d in 3:
		sfx.stop_ambience()
		sfx.set_daypart(d)
		sfx.set_ambience("forest", 1)
		bed.append(sfx.ambience.volume_db)
		var g := 0.0
		var lv := 0.0
		for i in 40:
			sfx._on_bird_timer()
			g += sfx.bird_timer.wait_time
			var p: AudioStreamPlayer = sfx.bird_players[(sfx.next_bird_player + 1) % 2]
			lv += p.volume_db
		gaps.append(g / 40.0)
		bird_db.append(lv / 40.0)
	_check(gaps[1] < gaps[0] and gaps[0] < gaps[2], "birds call most often in the morning, least at golden hour (mean gap %.1f / %.1f / %.1f s)" % [gaps[0], gaps[1], gaps[2]])
	_check(bird_db[1] > bird_db[0] and bird_db[0] > bird_db[2], "and louder in the morning, softer late (%.1f / %.1f / %.1f dB)" % bird_db)
	_check(bed[0] > bed[1] and bed[1] > bed[2], "the bed is quieter early and late (%.1f / %.1f / %.1f dB)" % bed)
	# set_daypart on a playing course switches the layer at once.
	sfx.set_daypart(1)
	_check(sfx.day_layer == "chorus" and float(sfx.life_target.get("crickets", 0.0)) == 0.0, "changing the time of day swaps the layer while playing (%s)" % sfx.day_layer)

	# --- The creek holes know where their creek is ---------------------------
	var creeks := []
	var dry_ok := true
	for ci in CourseCatalog.course_count():
		var holes: Array = CourseCatalog.get_course(ci)["holes"]
		for hi in holes.size():
			var is_creek: bool = holes[hi].get("w", "") == "creek"
			if not is_creek and hi > 3:
				continue
			var cl := CourseLife.new()
			cl.layout = HoleLayout.new(ci, hi)
			cl._find_creek()
			if is_creek:
				creeks.append("%d/%d: %d pts" % [ci, hi + 1, cl._creek_pts.size()])
				dry_ok = dry_ok and cl._creek_pts.size() >= 3
			else:
				dry_ok = dry_ok and cl._creek_pts.is_empty()
			cl.free()
	_check(dry_ok and creeks.size() >= 6, "creek holes find their creek and other holes none (%s)" % ", ".join(creeks))

	# --- The day layer actually plays, and stops with the ambience ---------
	sfx.stop_ambience()
	sfx.set_daypart(2)
	sfx.set_ambience("ridge", 0)
	_step(sfx, 3.0)
	var pl: AudioStreamPlayer = sfx.life_players.get("crickets")
	_check(pl != null and pl.playing and sfx.ambience.playing, "golden hour on the ridge: the bed and the crickets play")
	var playing := []
	for n in sfx.life_players:
		if (sfx.life_players[n] as AudioStreamPlayer).playing:
			playing.append(n)
	_check(playing.size() <= 2, "Balanced: at most two layers over the bed (%s)" % ", ".join(playing))
	sfx.stop_ambience()
	_step(sfx, 0.2)
	var any := sfx.ambience.playing
	for n in sfx.life_players:
		any = any or (sfx.life_players[n] as AudioStreamPlayer).playing
	for p in sfx.far_players:
		any = any or p.playing
	for p in sfx.bird_players:
		any = any or p.playing
	_check(not any and sfx.far_timer.is_stopped() and sfx.bird_timer.is_stopped(), "stop_ambience silences the bed, layers, birds and far sounds (still: %s %s %s)" % [any, sfx.far_timer.is_stopped(), sfx.bird_timer.is_stopped()])

	# --- The new files loop cleanly and are small --------------------------
	for f in ["amb_ridge", "life_chorus", "life_meadow", "life_crickets", "life_creek"]:
		var raw: AudioStreamWAV = load("res://audio/%s.wav" % f)
		var s := Sfx.looped(raw)
		var whole := s != null and s.loop_end == roundi(raw.get_length() * raw.mix_rate) - 1
		var pcm := _wav_pcm("res://audio/%s.wav" % f)
		var steps := PackedFloat32Array()
		for i in range(0, pcm.size() - 1, 7):
			steps.append(absf(pcm[i + 1] - pcm[i]))
		steps.sort()
		var p99 := steps[int(steps.size() * 0.99)]
		var seam := absf(pcm[pcm.size() - 1] - pcm[0])
		var bytes := FileAccess.get_file_as_bytes("res://audio/%s.wav" % f).size()
		_check(whole and seam <= p99 and not raw.stereo and raw.mix_rate <= 22050 and bytes < 1200000,
			"%s loops whole (%d samples), seam step %.4f within the usual %.4f, %s %d Hz, %d KB" % [f, s.loop_end + 1 if s else 0, seam, p99, "stereo" if raw.stereo else "mono", raw.mix_rate, bytes / 1024])

	# --- The wind follows the wind's strength ------------------------------
	var wl := []
	var wp := []
	for ws in [0.1, 1.0]:
		sfx.stop_ambience()
		sfx.set_daypart(0)
		sfx.set_ambience("coast", 0)
		sfx.set_wind_strength(ws)
		sfx._field_on = false
		sfx._gust_stage = 0
		sfx._gust_t = 0.0
		sfx._gust_len = 1000.0
		sfx.gust = 0.4
		_step(sfx, 3.0)
		var w: AudioStreamPlayer = sfx.life_players["wind"]
		wl.append(w.volume_db)
		wp.append(w.pitch_scale)
	_check(wl[1] > wl[0] + 6.0 and wp[1] > wp[0], "a strong wind is louder and higher than a light one (%.1f vs %.1f dB, pitch %.2f vs %.2f)" % [wl[1], wl[0], wp[1], wp[0]])

	# --- Far sounds ---------------------------------------------------------
	sfx.stop_ambience()
	sfx.set_ambience("coast", 0)
	var seen := {}
	for i in 200:
		seen[sfx._pick_far()] = true
	_check(seen.has("bell") and not seen.has("woodpecker") and not seen.has("cheer"), "the clifftop hears the bell buoy, never a woodpecker or a gallery (%s)" % ", ".join(seen.keys()))
	sfx.far_cheers = true
	seen.clear()
	for i in 200:
		seen[sfx._pick_far()] = true
	_check(seen.has("cheer"), "in a championship far galleries roar too (%s)" % ", ".join(seen.keys()))
	sfx.far_cheers = false
	sfx.play_far("plane")
	var plane: AudioStreamPlayer3D = sfx.far_players[(sfx.next_far + 1) % 2]
	var p0 := plane.global_position
	await _wait(0.5)
	_check(plane.playing and plane.global_position.y > 500.0 and plane.global_position.distance_to(p0) > 5.0, "the jet is high up and crosses the sky (%.0f m up, moved %.1f m)" % [plane.global_position.y, plane.global_position.distance_to(p0)])
	seen.clear()
	for i in 200:
		seen[sfx._pick_far()] = true
	_check(not seen.has("plane"), "no second jet straight after the first")
	sfx.play_far("bell")
	var bell: AudioStreamPlayer3D = sfx.far_players[(sfx.next_far + 1) % 2]
	var bd := bell.global_position.distance_to(cam.global_position)
	_check(bell.playing and bd > 200.0 and bell.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED and bell.bus == "Nature",
		"the bell is heard from a direction %.0f m off, on the Nature bus" % bd)
	sfx.life_event("strike", -30.0, Vector3(300, 0, 40))
	var lp: AudioStreamPlayer3D = sfx.life_shot_players[(sfx.next_life_shot + 1) % 2]
	_check(lp.global_position.is_equal_approx(Vector3(300, 0, 40)), "another group's strike comes from where they are")
	sfx.played.clear()
	sfx.log_plays = true
	sfx.set_duck(-8.0)
	_step(sfx, 1.0)
	sfx._on_far_timer()
	_check(not sfx.played.any(func(x: String) -> bool: return x.begins_with("far:")) and sfx.far_timer.time_left <= 4.01, "no far sound while the course is hushed (tried again in %.1f s)" % sfx.far_timer.time_left)

	# --- Ducking -------------------------------------------------------------
	var bus := AudioServer.get_bus_index("Nature")
	var base := Sfx._nature_db
	sfx.set_duck(-8.0)
	_step(sfx, 1.0)
	var down := AudioServer.get_bus_volume_db(bus)
	_check(is_equal_approx(Sfx.duck_db, -8.0) and absf(down - (base - 8.0)) < 0.01, "the swing hushes the Nature bus by 8 dB over the player's level (%.1f dB, level %.1f)" % [down, base])
	Sfx.apply_volumes()
	_check(absf(AudioServer.get_bus_volume_db(bus) - (base - 8.0)) < 0.01, "changing a volume in Settings keeps the hush")
	sfx.set_duck(0.0)
	_step(sfx, 0.5)
	var mid := Sfx.duck_db
	_step(sfx, 2.0)
	_check(mid < -3.0 and is_equal_approx(Sfx.duck_db, 0.0) and absf(AudioServer.get_bus_volume_db(bus) - base) < 0.01, "then comes back gently (%.1f dB after 0.5 s, %.1f after 2.5 s)" % [mid, Sfx.duck_db])
	sfx.set_duck(-8.0)
	_step(sfx, 1.0)
	sfx.queue_free()
	cam.queue_free()
	await process_frame
	await process_frame
	_check(is_equal_approx(Sfx.duck_db, 0.0) and absf(AudioServer.get_bus_volume_db(bus) - base) < 0.01, "a freed Sfx never leaves the next scene hushed")


func _in_game() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var game: Game = null
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 240000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	if game == null or game.state != Game.S.AIM:
		_check(false, "the game reached the first shot")
		return
	if game.help_open:
		game._toggle_help(false)
	var sfx := game.sfx
	await _wait(3.0)
	var ch: AudioStreamPlayer = sfx.life_players.get("chorus")
	_check(sfx.ambience_file == "amb_ridge" and sfx.ambience.playing and ch != null and ch.playing,
		"Ironwood Ridge in the morning: the ridge bed and the dawn chorus play (%s, day layer %s)" % [sfx.ambience_file, sfx.day_layer])
	var aim_duck := Sfx.duck_db
	game._set_state(Game.S.BACKSWING)
	await _wait(0.8)
	var swing_duck := Sfx.duck_db
	game._set_state(Game.S.AIM)
	await _wait(2.5)
	_check(aim_duck <= -1.9 and swing_duck <= -7.5 and Sfx.duck_db > swing_duck + 4.0,
		"lining up hushes a little (%.1f dB), the swing more (%.1f dB), then it comes back (%.1f dB)" % [aim_duck, swing_duck, Sfx.duck_db])
	game._set_state(Game.S.BACKSWING)
	await _wait(0.8)
	var old := sfx
	var players := []
	for c in old.get_children():
		if c is AudioStreamPlayer or c is AudioStreamPlayer3D:
			players.append(c)
	main.show_menu()
	await _wait(1.0)
	var gone := not is_instance_valid(old)
	for p in players:
		gone = gone and not is_instance_valid(p)
	var bus := AudioServer.get_bus_index("Nature")
	_check(gone and is_equal_approx(Sfx.duck_db, 0.0) and absf(AudioServer.get_bus_volume_db(bus) - Sfx._nature_db) < 0.01,
		"back to the menu: the round's sounds are gone (%d players) and nothing stays hushed" % players.size())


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
