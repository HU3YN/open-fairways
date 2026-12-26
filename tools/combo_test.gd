extends SceneTree
## Round 81: things that only broke in combination.
## COMBO=free (cart rides on, free play):
##   a mulligan right after a cart ride brings the cart back by the ball;
##   restart hole from the pause menu in the middle of a ride;
##   with rides turned off, no cart is left over on the next hole.
## COMBO=match (match play, cart rides on):
##   restart hole after the hole's result is in doesn't count the hole twice;
##   the match carries on to the next holes with conceded putts and rides.
## COMBO=roam (you driving, no computer player): Free roam is for one
##   player with nothing scored, even when the free play page is set to
##   several players or Stableford.
## Run: RIDES=1 COMBO=free godot --headless --path . --script tools/combo_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay
##      RIDES=1 COMBO=match godot --headless --path . --script tools/combo_test.gd -- --match 0 --course 1 --holes 1 --quality 0 --autoplay
##      COMBO=roam godot --headless --path . --script tools/combo_test.gd -- --roam --course 1 --quality 0

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


var _keep := {}


func _init() -> void:
	Game.save_rides(true)
	if OS.get_environment("COMBO") == "roam":
		# The free play page set to three players and Stableford.
		var cfg := ConfigFile.new()
		cfg.load(Championship.SETTINGS)
		_keep = {"players": cfg.get_value("play", "players", 0), "scoring": cfg.get_value("play", "scoring", 0)}
		cfg.set_value("play", "players", 2)
		cfg.set_value("play", "scoring", 1)
		cfg.save(Championship.SETTINGS)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	if OS.get_environment("COMBO") == "match":
		_run_match(main)
	elif OS.get_environment("COMBO") == "roam":
		_run_roam(main)
	else:
		_run_free(main)


func _wait(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await process_frame


## Waits until cond(game) is true or the time runs out; true if it came.
func _until(game: Game, cond: Callable, sec: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await process_frame
		if cond.call(game):
			return true
	return false


func _game(main: Node) -> Game:
	for i in 200000:
		await process_frame
		var g: Game = main.get("game")
		if g and g.state == Game.S.AIM:
			return g
	return null


func _run_free(main: Node) -> void:
	var game: Game = await _game(main)
	_check(game.rides and game.cart != null, "cart rides on, a cart on the hole")
	# 1. A mulligan right after a ride.
	var rode := await _until(game, func(g): return g._riding, 120.0)
	_check(rode, "rode the cart after a shot")
	var back := await _until(game, func(g): return g.state == Game.S.AIM and not g._riding, 60.0)
	game.hold_aim = true
	await _wait(0.5)
	var s1 := game.strokes
	var shot_spot: Vector3 = game._mull.get("pos", Vector3.INF)
	print("  after the ride: stroke %d, cart %.1f m from the ball" % [s1, game._cart_to_ball()])
	_check(back and not game._mull.is_empty(), "back lining up after the ride, a mulligan to take")
	game._take_mulligan()
	await _until(game, func(g): return g.state == Game.S.AIM, 5.0)
	await _wait(0.4)
	print("  after the mulligan: stroke %d, ball %.1f m from the first spot, cart %.1f m from the ball" % [game.strokes, game.ball_pos.distance_to(shot_spot), game._cart_to_ball()])
	_check(game.strokes == s1 - 1, "the mulligan takes the stroke off")
	_check(game._cart_to_ball() < 45.0, "the cart is back by the ball after the mulligan (%.1f m)" % game._cart_to_ball())
	# 2. Restart hole from the pause menu in the middle of a ride.
	game.hold_aim = false
	rode = await _until(game, func(g): return g._riding and g.state_t > 0.5, 120.0)
	_check(rode, "another ride")
	game._set_paused(true)
	game._on_menu("restart_hole")
	var aim := await _until(game, func(g): return g.state == Game.S.AIM, 90.0)
	await _wait(0.3)
	_check(aim and game.strokes == 0, "restart hole mid-ride: back on the tee")
	_check(game.golfer.visible, "the golfer is there on the tee after restarting mid-ride")
	_check(not game._riding, "the ride is over after restarting the hole")
	_check(game.sfx.cart_playing().is_empty(), "no cart motor sound left running on the tee (%s)" % str(game.sfx.cart_playing()))
	_check(game.cart != null and game._cart_to_ball() < 40.0, "the cart waits by the tee again")
	var moved := await _until(game, func(g): return g.strokes >= 1 and g.state == Game.S.AIM, 120.0)
	_check(moved, "the hole carries on after the restart")
	# 3. Rides turned off: no cart left over from the hole before.
	game.hold_aim = true
	game.rides = false     # as the Settings button does when you're playing yourself
	game._on_menu("restart_hole")
	aim = await _until(game, func(g): return g.state == Game.S.AIM, 90.0)
	_check(aim and game.cart == null, "rides off: no cart left on the next hole load (cart %s)" % str(game.cart))
	Game.save_rides(true)
	print("COMBO TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


func _run_match(main: Node) -> void:
	var game: Game = await _game(main)
	_check(game.match_level >= 0 and game.rides, "match play with cart rides")
	var done := await _until(game, func(g): return g.state == Game.S.HOLE_DONE, 300.0)
	_check(done, "first hole finished")
	var up := game.match_up
	var played := game.match_played
	var k := game.hole_k
	game._set_paused(true)
	game._on_menu("restart_hole")
	print("  after restart hole: state %s, hole %d, played %d (was %d), up %d (was %d)" % [Game.S.keys()[game.state], game.hole_k, game.match_played, played, game.match_up, up])
	_check(game.state == Game.S.HOLE_DONE and game.hole_k == k and game.scores[k] != null, "the decided hole stays finished, with its score")
	# A putt the rival gives while you pause: still given after the pause.
	var tee := await _until(game, func(g): return g.state == Game.S.AIM and g.hole_k == k + 1 and g.strokes == 0, 120.0)
	game.hold_aim = true
	await _wait(0.5)
	var pin := game.layout.pin
	var near := pin + Vector2(0.5, 0.0)
	game.ball_pos = Vector3(near.x, game.world.terrain.height(near.x, near.y) + BallPhysics.RADIUS, near.y)
	game.lie = HoleLayout.Surf.GREEN
	game.strokes = 2
	var c0 := game.conceded
	game._concede_later()
	await _wait(0.3)
	game._set_paused(true)
	await _wait(1.5)
	game._set_paused(false)
	var given := await _until(game, func(g): return g.conceded > c0, 4.0)
	_check(tee and given and game.strokes == 3, "paused as the rival gives a putt: it is still given (conceded %d -> %d)" % [c0, game.conceded])
	game.hold_aim = false
	# Play on: the hole may not be counted twice.
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 400000 and game.hole_k < k + 3 and game.state != Game.S.ROUND_DONE:
		await process_frame
	var n := 0
	for i in game.rival_scores.size():
		if game.scores[i] != null:
			n += 1
	print("  holes scored %d, match_played %d, up %d, conceded %d" % [n, game.match_played, game.match_up, game.conceded])
	_check(game.match_played == n, "each hole counted once in the match (%d holes, %d counted)" % [n, game.match_played])
	Game.save_rides(true)
	print("COMBO TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


func _run_roam(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.DRIVE:
			break
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	for k in _keep:
		cfg.set_value("play", k, _keep[k])
	cfg.save(Championship.SETTINGS)
	_check(game.roam and game.state == Game.S.DRIVE, "Free roam: in the cart")
	_check(game.party_size == 1 and game.players.is_empty(), "Free roam is for one player (party %d)" % game.party_size)
	_check(not game.stableford, "no Stableford points in Free roam")
	print("COMBO TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
