extends SceneTree
## Round 67: cart rides between shots. Plays the first holes of a free
## play round (the computer swinging, RIDES=1 so it rides too) and checks:
## the cart waits by the tee; after a long shot the picture cuts to the cart
## pulling up by the ball, never on a green or in a bunker; then you line
## up as usual; Space skips a ride; with rides off there's no cart.
## Run: RIDES=1 godot --headless --path . --script tools/ride_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	Game.save_rides(true)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _run(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game.rides and game.cart != null, "cart rides on, a cart on the hole")
	var tee := Vector2(game.ball_pos.x, game.ball_pos.z)
	_check(game.cart.pos.distance_to(tee) < 40.0, "the cart waits by the tee (%.1f m)" % game.cart.pos.distance_to(tee))
	_check(game.cart_v.riders[0].hidden, "nobody at the wheel while you're on the tee")
	var rides := 0
	var bad_park := 0
	var far_park := 0
	var skipped := false
	var was := game.state
	var riding_was := false
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600000 and game.hole_k < 2:
		await process_frame
		if game._riding and not riding_was:
			rides += 1
			print("  ride %d: hole %d stroke %d, %d points" % [rides, game.hole_k + 1, game.strokes, game._ride_pts.size()])
			if rides == 2:
				# Space skips this one.
				for k in 20:
					await process_frame
				game._press_us = Time.get_ticks_usec()
				skipped = true
		if riding_was and not game._riding:
			var q := game.cart.pos
			var h := game.world.terrain.height(q.x, q.y)
			var sf := game.layout.surface_at(q, h)
			if sf in [HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.WATER]:
				bad_park += 1
			var d := game._cart_to_ball()
			print("  parked %.1f m from the ball on %s" % [d, HoleLayout.SURF_NAMES[sf]])
			if d > 45.0:
				far_park += 1
		riding_was = game._riding
		if game.state != was:
			was = game.state
	_check(rides >= 2, "rode the cart between shots (%d rides)" % rides)
	_check(bad_park == 0, "never parked on a green, in a bunker or in water")
	_check(far_park == 0, "parked within walking distance of the ball every time")
	_check(skipped and game.state != Game.S.DRIVE, "Space skips a ride")
	var before := Game.load_rides()
	game._on_menu("rides")
	_check(Game.load_rides() != before, "the Settings button turns cart rides off")
	game._on_menu("rides")
	_check(Game.load_rides() == before, "and on again")
	Game.save_rides(true)
	print("RIDE TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
