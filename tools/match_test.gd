extends SceneTree
## Round 47: match play. The computer plays a front nine against a rival;
## checks the rival scores each hole, the match score follows the holes
## won and lost, the HUD shows it, and the match stops as soon as it's
## decided, with the result on the end screen.
## Run: godot --headless --path . --script tools/match_test.gd -- --match 1 --holes 1 --autoplay --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var saved_before := SavedRound.load_round("play")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main, saved_before)


func _run(main: Node, saved_before: Dictionary) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game.match_level >= 0 and game.rival_name != "" and not game.save_progress, "match play vs %s (%s)" % [game.rival_name, Game.MATCH_RIVALS[game.match_level][0]])
	# Round 61: a putt inside 3 feet is given.
	var lay: HoleLayout = game.layout
	var back := (lay.tee_pos - lay.pin).normalized()
	var spot := lay.pin + back * 0.6
	game.ball_pos = Vector3(spot.x, game.world.terrain.height(spot.x, spot.y) + BallPhysics.RADIUS, spot.y)
	game.strokes = 2
	game._after_result()
	var tc := Time.get_ticks_msec()
	while Time.get_ticks_msec() - tc < 4000 and game.state != Game.S.HOLE_DONE:
		await process_frame
	_check(game.state == Game.S.HOLE_DONE and game.conceded == 1 and int(game.scores[0]) == 3, "a 2 ft putt is given: holed in 3 (%s), %d conceded" % [game.scores[0], game.conceded])
	var up := 0
	var last_k := -1
	var t0 := Time.get_ticks_msec()
	var consistent := true
	while game.state != Game.S.ROUND_DONE and Time.get_ticks_msec() - t0 < 1100000:
		await process_frame
		if game.state == Game.S.HOLE_DONE and game.hole_k != last_k:
			last_k = game.hole_k
			var me: int = game.scores[game.hole_k]
			var rv = game.rival_scores[game.hole_k]
			if rv == null:
				consistent = false
				print("  hole %d: no rival score" % (game.hole_k + 1))
				continue
			up += 1 if me < int(rv) else (-1 if me > int(rv) else 0)
			print("  hole %d: you %d, rival %d -> %s   HUD %s" % [game.hole_k + 1, me, int(rv), game._match_status(), game.hud.score_label.text])
			if up != game.match_up or not game.hud.score_label.text.begins_with("MATCH"):
				consistent = false
	_check(game.state == Game.S.ROUND_DONE, "the match finished")
	var sd: Dictionary = game._score_data()
	var rows_ok: bool = sd.has("rival_name")
	for i in game.match_played:
		rows_ok = rows_ok and sd["holes"][i].get("rival", null) != null and String(sd["holes"][i].get("match", "")) != ""
	_check(rows_ok, "scorecard has the rival's score and the match score for every hole played (%s)" % sd.get("rival_name", "none"))
	_check(consistent, "match score follows each hole (%d) and the HUD shows it" % game.match_up)
	var left: int = game.holes.size() - game.match_played
	_check(game.match_over and (absi(game.match_up) > left or left == 0), "stopped when decided: %s after %d holes" % [game._match_result_text(), game.match_played])
	var saved_after := SavedRound.load_round("play")
	_check(saved_after.hash() == saved_before.hash(), "the free-play round in progress is untouched")
	print("MATCH TEST DONE, fails: %d" % fails)
	quit()
