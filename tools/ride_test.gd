extends SceneTree
## Round 67: cart rides between shots. Plays the first holes of a free
## play round (the computer swinging, RIDES=1 so it rides too) and checks:
## the cart waits by the tee; after a long shot the picture cuts to the cart
## pulling up by the ball, never on a green or in a bunker; then you line
## up as usual; Space skips a ride; with rides off there's no cart.
## Run: RIDES=1 godot --headless --path . --script tools/ride_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay
## Round 111: also a championship, where the caddie rides along:
##   RIDES=1 ... tools/ride_test.gd -- --championship 0 --length 0 --quality 0 --autoplay
## RIDES=1 only lets the computer player ride (it walks otherwise); the
## test starts from Settings with no Ride / Walk choice saved and checks
## that a person playing this round would ride by default.

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	# No choice saved: the default.
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	if cfg.has_section_key("play", "rides"):
		cfg.erase_section_key("play", "rides")
	cfg.save(Championship.SETTINGS)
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
	_check(Game.load_rides(), "Settings says Ride when nothing is saved")
	_check(game.rides_for_you(), "a person playing this round rides by default (%s)" % ("championship" if game.champ else "free play"))
	_check(game.rides and game.cart != null, "cart rides on, a cart on the hole")
	var champ := game.champ != null
	_check(game.cart_v.riders.size() == (2 if champ else 1), "%d aboard (the golfer%s)" % [game.cart_v.riders.size(), ", his caddie" if champ else ""])
	# Each rider has a seat of their own in the seated people's drawing.
	var seats := {}
	var clash := 0
	for pr in game._life._people:
		if pr.seated:
			if seats.has(pr.index):
				clash += 1
			seats[pr.index] = true
	_check(clash == 0 and seats.size() <= game._life._mm_seat.instance_count, "every seated person has a seat of their own (%d seats, %d clashes)" % [game._life._mm_seat.instance_count, clash])
	var tee := Vector2(game.ball_pos.x, game.ball_pos.z)
	_check(game.cart.pos.distance_to(tee) < 40.0, "the cart waits by the tee (%.1f m)" % game.cart.pos.distance_to(tee))
	_check(game.cart_v.riders[0].hidden, "nobody at the wheel while you're on the tee")
	var rides := 0
	var bad_park := 0
	var far_park := 0
	var skipped := false
	var early_tap_kept := false
	var was := game.state
	var riding_was := false
	var seen_aboard := 0
	var seen_empty := 0
	var ride_t := 0
	var longest := 0.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600000 and game.hole_k < 2:
		await process_frame
		if game._riding:
			var aboard := not game.golfer.visible
			for pr in game.cart_v.riders:
				aboard = aboard and not pr.hidden
			if champ:
				aboard = aboard and not game.caddy3d.visible
			if aboard:
				seen_aboard += 1
			else:
				seen_empty += 1
		if game._riding and not riding_was:
			ride_t = Time.get_ticks_msec()
			rides += 1
			print("  ride %d: hole %d stroke %d, %d points" % [rides, game.hole_k + 1, game.strokes, game._ride_pts.size()])
			if rides == 1:
				# Round 111: a tap straight after the cut (a second tap from
				# hurrying the result on) doesn't skip the ride unseen.
				while game._riding and game.state_t < 0.25:
					await process_frame
				game._press_us = Time.get_ticks_usec()
				for k in 3:
					await process_frame
				early_tap_kept = game._riding and game.rides_skipped == 0 and game._press_us < 0
			if rides == 2:
				# Space skips this one.
				while game._riding and game.state_t < Game.RIDE_SKIP_AFTER + 0.2:
					await process_frame
				game._press_us = Time.get_ticks_usec()
				skipped = true
		if riding_was and not game._riding:
			if rides != 2:
				longest = maxf(longest, (Time.get_ticks_msec() - ride_t) / 1000.0)
			var q := game.cart.pos
			var h := game.world.terrain.height(q.x, q.y)
			var sf := game.layout.surface_at(q, h)
			if sf in [HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.WATER]:
				bad_park += 1
			var d := game._cart_to_ball()
			print("  parked %.1f m from the ball on %s" % [d, HoleLayout.SURF_NAMES[sf]])
			# Round 117: in a championship the cart stops short of the gallery
			# ropes, so it may park further out when the ball is in the rough.
			if d > (65.0 if champ else 45.0):
				far_park += 1
		riding_was = game._riding
		if game.state != was:
			was = game.state
	_check(rides >= 2, "rode the cart between shots (%d rides)" % rides)
	_check(seen_aboard > 0 and seen_empty == 0, "the golfer%s aboard while it drives (%d frames, %d without)" % [" and caddie" if champ else "", seen_aboard, seen_empty])
	_check(longest > 3.0 and longest <= Game.RIDE_MAX_T + 0.5, "a ride you can watch, not a glimpse (longest %.1f s)" % longest)
	_check(not champ or game.caddy3d.visible, "the caddie is back on foot after the ride")
	_check(game.cart_v.riders.all(func(pr): return pr.hidden), "nobody left in the parked cart")
	_check(bad_park == 0, "never parked on a green, in a bunker or in water")
	_check(far_park == 0, "parked within walking distance of the ball every time")
	_check(skipped and game.rides_skipped == 1 and game.state != Game.S.DRIVE, "Space skips a ride (%d skipped)" % game.rides_skipped)
	_check(early_tap_kept, "a tap in the first moment of a ride doesn't skip it")
	var before := Game.load_rides()
	game._on_menu("rides")
	_check(Game.load_rides() != before, "the Settings button turns cart rides off")
	game._on_menu("rides")
	_check(Game.load_rides() == before, "and on again")
	var cfg2 := ConfigFile.new()
	cfg2.load(Championship.SETTINGS)
	if cfg2.has_section_key("play", "rides"):
		cfg2.erase_section_key("play", "rides")
	cfg2.save(Championship.SETTINGS)
	print("RIDE TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
