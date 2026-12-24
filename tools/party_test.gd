extends SceneTree
## Round 50: local multiplayer. The computer plays a short round for two
## players taking turns; checks each player tees off in turn on every hole,
## their scores are kept apart, the HUD names whose turn it is, the
## scorecard lists the other player, the end screen ranks them, and nothing
## goes into the records or the saved round.
## Run: godot --headless --path . --script tools/party_test.gd -- --quick --players 2 --holes 1 --autoplay --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var saved_before := SavedRound.load_round("play")
	var rec_before := JSON.stringify(Records.load_all())
	# Round 63: player 1 has a long typed name; player 2 left blank.
	Game.save_name(0, "  Bartholomew Q.  ")
	Game.save_name(1, "")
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
	_check(game.party_size == 2 and game.players.size() == 2 and not game.save_progress, "two players, round not saved to resume")
	var cn := Game.card_name(String(game.players[0]["name"]))
	_check(game.players[0]["name"] == "Bartholomew" and game.players[1]["name"] == "Player 2" and cn == "BARTHOLOM" and Game.card_name("Player 2") == "P2", "names: a typed name is trimmed to 12 letters (%s, card %s), a blank one reads Player 2" % [game.players[0]["name"], cn])
	game.holes.resize(3)      # keep the test short: three holes each
	var order: Array = []
	var turn_ok := true
	var last := ""
	var t0 := Time.get_ticks_msec()
	while game.state != Game.S.ROUND_DONE and Time.get_ticks_msec() - t0 < 1150000:
		await process_frame
		if game.state == Game.S.AIM and game.strokes == 0:
			var key := "%d/%d" % [game.hole_k, game.cur_player]
			if key != last:
				last = key
				var hud_txt: String = game.hud.score_label.text
				var tee_d: float = Vector2(game.ball_pos.x, game.ball_pos.z).distance_to(game.layout.tee_pos)
				print("  hole %d, %s on the tee (%.1f m from the tee marker)   HUD %s" % [game.hole_k + 1, game.players[game.cur_player]["name"], tee_d, hud_txt])
				order.append(key)
				if not hud_txt.begins_with(String(game.players[game.cur_player]["name"]).to_upper()) or tee_d > 3.0 or game.scores[game.hole_k] != null:
					turn_ok = false
		if game.state == Game.S.HOLE_DONE and order.size() > 0 and not String(order[-1]).ends_with("done"):
			print("    %s holes out in %d" % [game.players[game.cur_player]["name"], game.scores[game.hole_k]])
			if game.cur_player == 1:
				var sd: Dictionary = game._score_data()
				var oth: Array = sd.get("others", [])
				if oth.size() != 1 or oth[0]["scores"][game.hole_k] == null or sd["holes"][game.hole_k].get("score", null) == null:
					turn_ok = false
					print("    scorecard is missing a score")
			order.append(String(order[-1]) + " done")
	_check(game.state == Game.S.ROUND_DONE, "the round finished")
	var starts: Array = order.filter(func(k): return not String(k).ends_with("done"))
	_check(starts == ["0/0", "0/1", "1/0", "1/1", "2/0", "2/1"], "each player teed off in turn on every hole: %s" % [starts])
	_check(turn_ok, "the HUD named the player, each started from the tee with a clean card, and the scorecard showed both scores")
	var p0: Array = game.players[0]["scores"]
	var p1: Array = game.players[1]["scores"]
	var both := true
	for k in 3:
		both = both and p0[k] != null and p1[k] != null
	_check(both, "both players have a score on every hole: %s and %s" % [p0.slice(0, 3), p1.slice(0, 3)])
	var res: Array = game._party_results()
	print("  " + res[0] + "   |   " + res[1])
	_check(game.hud.end_panel.visible and game.hud.end_sub.text.contains(res[0]) and game.hud.end_sub.text.contains(res[1]), "end screen ranks the players")
	_check(JSON.stringify(Records.load_all()) == rec_before, "nothing went into the records")
	_check(SavedRound.load_round("play").hash() == saved_before.hash(), "the free-play round in progress is untouched")
	Game.save_name(0, "")
	print("PARTY TEST DONE, fails: %d" % fails)
	quit()
