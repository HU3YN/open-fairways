extends SceneTree
## Round 53: challenges. The computer plays one: checks the hole (a par 3
## for Closest to the pin, a par 5 for Long drive), that every ball starts
## from the same tee, that five balls are scored with the right rule, the
## end screen, and that nothing is saved for a round the computer played.
## Run: godot --headless --path . --script tools/challenge_test.gd -- --challenge 0 --course 1 --autoplay --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var saved_before := SavedRound.load_round("play")
	var rec_before := JSON.stringify(Records.load_all())
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main, saved_before, rec_before)


func _run(main: Node, saved_before: Dictionary, rec_before: String) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	var kind: int = game.challenge
	var par := int(game.course["holes"][game.holes[0]]["p"])
	_check(kind >= 0 and game.holes.size() == 1 and par == (3 if kind == 0 else 5), "%s on hole %d, a par %d" % [Game.CHALLENGES[kind], game.holes[0] + 1, par])
	var tee := game.ball_pos
	var starts := 0
	var same_tee := true
	var seen := -1
	var ch_before := Records.challenge_best(kind, game.course_i)
	var t0 := Time.get_ticks_msec()
	while game.state != Game.S.ROUND_DONE and Time.get_ticks_msec() - t0 < 900000:
		await process_frame
		if game.state == Game.S.AIM and game._ch_results.size() != seen:
			seen = game._ch_results.size()
			starts += 1
			if game.ball_pos.distance_to(tee) > 0.05:
				same_tee = false
			print("  ball %d from %.2f m off the tee   HUD %s / %s" % [seen + 1, game.ball_pos.distance_to(tee), game.hud.shot_label.text, game.hud.score_label.text])
	_check(game.state == Game.S.ROUND_DONE and game._ch_results.size() == Game.CH_BALLS, "five balls, then the end: %s" % [game._ch_results])
	_check(starts == Game.CH_BALLS and same_tee, "every ball from the same tee (%d starts)" % starts)
	var best := game._challenge_best_now()
	var want := -1
	for v in game._ch_results:
		if v >= 0 and (want < 0 or (kind == 0 and v < want) or (kind == 1 and v > want)):
			want = v
	_check(best == want, "best ball picked right: %s" % (Records.challenge_text(kind, best) if best >= 0 else "none"))
	_check(game.hud.end_panel.visible and game.hud.end_title.text == "CHALLENGE COMPLETE" and game.hud.end_sub.text.contains(Game.CHALLENGES[kind]), "end screen: " + game.hud.end_sub.text.replace("\n", " | "))
	_check(Records.challenge_best(kind, game.course_i) == ch_before and JSON.stringify(Records.load_all()) == rec_before, "nothing saved when the computer plays")
	_check(SavedRound.load_round("play").hash() == saved_before.hash(), "the free-play round in progress is untouched")
	# A person's result is saved when it beats the best, and only then.
	game.autoplay = false
	game.swing_level = 1
	game.wind_level = 1
	var fake: Array = [400, -1, 120, 90, 300] if kind == 0 else [250, 301, -1, 288, 260]
	game._ch_results = fake.duplicate()
	game._challenge_done()
	var saved1 := Records.challenge_best(kind, game.course_i)
	game._ch_results = ([500, 500, 500, 500, 500] if kind == 0 else [100, 100, 100, 100, 100])
	game._challenge_done()
	var saved2 := Records.challenge_best(kind, game.course_i)
	var exp1 := 90 if kind == 0 else 301
	if ch_before >= 0 and ((kind == 0 and ch_before <= exp1) or (kind == 1 and ch_before >= exp1)):
		exp1 = ch_before
	_check(saved1 == exp1, "a person's best is saved (%s)" % Records.challenge_text(kind, saved1))
	_check(saved2 == saved1 and game.hud.end_sub.text.contains("Your best on"), "a worse go doesn't replace it")
	var cfg := ConfigFile.new()
	cfg.load(Records.SETTINGS)
	if ch_before < 0:
		cfg.erase_section_key("records", "ch%d_%d" % [kind, game.course_i])
	else:
		cfg.set_value("records", "ch%d_%d" % [kind, game.course_i], ch_before)
	cfg.save(Records.SETTINGS)
	print("CHALLENGE TEST DONE, fails: %d" % fails)
	quit()
