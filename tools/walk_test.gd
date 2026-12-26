extends SceneTree
## Round 71: the golfer walks up to his ball between shots. Plays the first
## hole of a free play round at a person's pace (the computer swinging,
## cart rides off) and checks: he walks to the ball after shots that leave
## the green out of it, ends exactly in his stance (within 2 cm, facing the
## right way), never passes within 0.3 m of a tree trunk, the swing never
## starts before he is in his stance, Space during the walk jumps straight
## to the stance, and he keeps clear of the caddie (championship).
## Run: godot --headless --path . --script tools/walk_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay --human
##   WALK_RIDES=1 RIDES=1 ... the same with cart rides on (any walk is from the cart)
##   ... -- --championship 0 --length 1 --quality 0 --autoplay --human  (with the caddie)

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var rides_was := Game.load_rides()
	Game.save_rides(OS.get_environment("WALK_RIDES") == "1")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main, rides_was)


func _run(main: Node, rides_was: bool) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game.human_pace and game.autoplay, "autoplay at a person's pace")
	var g: Golfer = game.golfer
	var walks := 0
	var ended_ok := 0
	var bad_end := 0
	var min_tree := 1e9
	var swing_while_walking := 0
	var skipped := false
	var skip_ok := false
	var from_cart := 0
	var lengths := []
	var was_walking := false
	var target := Transform3D()
	var start := Vector3.ZERO
	var max_step := 0.0
	var prev := Vector3.INF
	var late := 0
	var min_caddie := 1e9
	var t0 := Time.get_ticks_msec()
	# Play on until there have been at least three walks (a hole can need
	# just one when the ball goes on the green in two), up to three holes.
	while Time.get_ticks_msec() - t0 < 900000 and (game.hole_k < 1 or (walks < 3 and game.hole_k < 3)):
		await process_frame
		var w := g.walking()
		if w and not was_walking:
			walks += 1
			target = g.walk_target
			start = g.global_position
			prev = Vector3.INF
			var door := game._walk_door(Vector2(target.origin.x, target.origin.z))
			if door != Vector2.INF:
				from_cart += 1
			print("  walk %d: hole %d stroke %d, from %.1f m out%s" % [walks, game.hole_k + 1, game.strokes,
				Vector2(start.x - target.origin.x, start.z - target.origin.z).length(), " (from the cart)" if door != Vector2.INF else ""])
			if walks == 2 and not skipped and OS.get_environment("WALK_RIDES") != "1":
				# Space part-way through skips to the stance.
				for k in 12:
					await process_frame
				var ev := InputEventAction.new()
				ev.action = "swing"
				ev.pressed = true
				Input.parse_input_event(ev)
				await process_frame
				await process_frame
				var rel := ev.duplicate()
				rel.pressed = false
				Input.parse_input_event(rel)
				skipped = true
				skip_ok = not g.walking() and g.global_position.distance_to(target.origin) < 0.02
				w = g.walking()
		if w:
			target = g.walk_target
			var p := g.global_position
			for t in game.world.trunks:
				var d := Vector2(p.x - t.x, p.z - t.z).length() - t.w
				min_tree = minf(min_tree, d)
			var cd = game.caddy3d
			if cd != null and is_instance_valid(cd) and cd.visible:
				min_caddie = minf(min_caddie, Vector2(p.x - cd.global_position.x, p.z - cd.global_position.z).length())
			if prev != Vector3.INF:
				max_step = maxf(max_step, Vector2(p.x - prev.x, p.z - prev.z).length())
			prev = p
			if game.state == Game.S.BACKSWING or game.state == Game.S.SWING:
				swing_while_walking += 1
			if game.state == Game.S.AIM and Time.get_ticks_usec() > game._input_block_us:
				late += 1
		if was_walking and not w:
			var err := g.global_position.distance_to(target.origin)
			var face := g.global_transform.basis.z.normalized().dot(target.basis.z.normalized())
			lengths.append(g.walked)
			if err <= 0.02 and face > 0.9995:
				ended_ok += 1
			else:
				bad_end += 1
				print("  bad end: %.3f m off, facing dot %.5f" % [err, face])
			if g.phase != Golfer.Phase.ADDRESS:
				bad_end += 1
				print("  not at address after the walk (phase %d)" % g.phase)
		was_walking = w
	var rides := OS.get_environment("WALK_RIDES") == "1"
	if rides:
		# After a ride the cart is usually parked further away than the
		# camera glide leaves time to walk, so he may just appear as before.
		print("  %d walks after rides (%d from the cart), lengths %s m" % [walks, from_cart, str(lengths)])
		_check(bad_end == 0, "every walk ended in the stance within 2 cm, facing the shot (%d ok)" % ended_ok)
	else:
		_check(walks >= 2, "walked up to the ball between shots (%d walks, lengths %s m)" % [walks, str(lengths)])
		_check(bad_end == 0 and ended_ok >= 1, "every walk ended in the stance within 2 cm, facing the shot (%d ok)" % ended_ok)
	_check(min_tree >= 0.3, "never within 0.3 m of a tree trunk (closest %.2f m)" % min_tree)
	_check(swing_while_walking == 0, "no swing before he is in his stance")
	_check(late == 0, "the swing stays locked out until he is in his stance (%d frames)" % late)
	if min_caddie < 1e8:
		_check(min_caddie >= 0.6, "never walks into the caddie (closest %.2f m)" % min_caddie)
	_check(max_step < 0.2, "no jumps along the way (biggest move in a frame %.3f m)" % max_step)
	if not rides:
		_check(skipped and skip_ok, "Space during the walk jumps straight to the stance")
	Game.save_rides(rides_was)
	print("WALK TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
