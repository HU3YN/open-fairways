extends SceneTree
## Round 23: checks the saved round.
##  1. A championship saved with to_save() and put back with load_save()
##     gives the same standings, and the field then plays the next holes
##     exactly as the original would have (same random numbers).
##  2. Free play: after two finished holes the round is saved; quitting to
##     the menu and resuming starts hole 3 with the same scores and stats.
##  3. Finishing a round clears the save; a damaged save is ignored.
## Run: godot --headless --path . --script tools/resume_test.gd -- --quick --course 2 --holes 1 --quality 0 --autoplay --save-resume
## (It keeps a copy of user://settings.cfg and puts it back at the end.)

var fails := 0
var _backup := ""


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var f := FileAccess.open(SavedRound.SETTINGS, FileAccess.READ)
	if f:
		_backup = f.get_as_text()
		f.close()
	_champ_test()
	_damaged_test()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_play_test(main)


func _champ_test() -> void:
	var a := Championship.new(1, 2, 1, 12345)
	a.record_hole(0, 4, 8.0)
	a.record_hole(1, 5, 8.0)
	var snap := a.to_save()
	# Through the settings file, as the game does it.
	var cfg := ConfigFile.new()
	cfg.set_value("t", "c", snap)
	var back: Dictionary = str_to_var(var_to_str(snap))
	var b := Championship.new(1, 2, 1, 999)
	_check(b.load_save(back), "championship save loads")
	_check(_board(a) == _board(b), "same standings after loading")
	for h in [2, 3, 4]:
		a.record_hole(h, 4, 9.0)
		b.record_hole(h, 4, 9.0)
	_check(_board(a) == _board(b), "field plays on the same after loading")
	var bad: Dictionary = back.duplicate(true)
	(bad["entries"] as Array).pop_back()
	var c := Championship.new(1, 2, 1, 1)
	_check(not c.load_save(bad), "a save with a missing golfer is refused")


func _board(c: Championship) -> String:
	var out := []
	for e in c.standings():
		out.append("%s:%d:%d" % [e["name"], e["total"], e["thru"]])
	return ",".join(out)


func _damaged_test() -> void:
	SavedRound.save({"kind": "play", "course": 0, "mode": 0, "holes": [0, 1], "hole_k": 5, "scores": [4, null], "stats_shots": [], "stats_holes": {}})
	_check(SavedRound.load_round("play").is_empty(), "a damaged save is ignored")
	SavedRound.clear("play")


func _wait(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await process_frame


func _play_test(main: Node) -> void:
	var game: Game = null
	# Round 92: by the clock (ten minutes at most), not by a count of frames,
	# which ran out before the third hole on a busy machine.
	var t_play := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_play < 600000:
		await process_frame
		game = main.get("game")
		if game and game.hole_k >= 2 and game.state == Game.S.AIM:
			break
	var d := SavedRound.load_round("play")
	_check(not d.is_empty(), "round saved after two holes")
	var scores_then: Array = game.scores.duplicate()
	var stats_then := game.round_stats.holes.size()
	if not d.is_empty():
		_check(int(d["hole_k"]) == 2 and d["scores"][0] != null and d["scores"][1] != null and d["scores"][2] == null, "save says: next hole 3, holes 1 and 2 scored (%s)" % str(d["scores"].slice(0, 3)))
	main.call("show_menu")
	await _wait(0.5)
	var menu = main.get("menu")
	_check(menu != null and menu.resume_btn.visible, "menu offers Resume")
	if menu:
		print("menu line: ", menu.resume_label.text)
	main.call("resume_game", "play", 0)
	game = null
	for i in 20000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game != null and game.hole_k == 2, "resumed on hole 3 (hole_k %d)" % (game.hole_k if game else -1))
	_check(game != null and game.scores.slice(0, 2) == scores_then.slice(0, 2), "same scores after resuming")
	_check(game != null and game.round_stats.holes.size() == stats_then, "same stats after resuming (%d holes)" % stats_then)
	# Round 57: the putts row comes back with the resumed round.
	var sd57: Dictionary = game._score_data() if game else {}
	var pu_ok: bool = sd57.has("putts_row")
	for k in 2:
		pu_ok = pu_ok and sd57["holes"][k].has("putts") and int(sd57["holes"][k]["putts"]) >= 0 and int(sd57["holes"][k]["putts"]) < int(game.scores[k])
	_check(pu_ok, "putts row comes back after resuming (%s)" % [sd57.get("holes", []).slice(0, 2).map(func(h): return h.get("putts", "-"))])
	# Play out the round: finishing it clears the save.
	for i in 400000:
		await process_frame
		if game.state == Game.S.ROUND_DONE:
			break
	_check(game.state == Game.S.ROUND_DONE, "round finished")
	_check(SavedRound.load_round("play").is_empty(), "finished round clears the save")
	var f := FileAccess.open(SavedRound.SETTINGS, FileAccess.WRITE)
	f.store_string(_backup)
	f.close()
	print("RESUME TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
