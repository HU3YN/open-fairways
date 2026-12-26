extends SceneTree
## Round 85: shot effects. Plays the first hole of a free play round with
## the computer swinging and checks that the strikes and landings made
## effects, then sets off every kind of effect on purpose (a divot, a fat
## divot, rough, bunker, waste, tee, every landing, a splash) and checks:
## each burst is freed again within a few seconds, nothing keeps running
## (the effects node stops processing), marks stay at or under their cap,
## and the scene's node count comes back to where it was.
## Run: godot --headless --path . --script tools/fx_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


func _wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		await process_frame


func _count(n: Node) -> int:
	var c := 1
	for k in n.get_children():
		c += _count(k)
	return c


func _run(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game != null and game.fx != null, "the hole has a shot effects node")
	_check(game.vis.terrain != null, "the ball's contact shadow knows the ground")
	# Play until three shots have been hit (or the hole is done).
	var t0 := Time.get_ticks_msec()
	while game.strokes < 3 and game.hole_k == 0 and Time.get_ticks_msec() - t0 < 300000:
		await process_frame
	var fx: ShotFx = game.fx
	if is_instance_valid(fx):
		print("  after %d shots: %d bursts, %d marks" % [game.strokes, fx.spawned, fx.mark_count()])
		_check(fx.spawned >= 2, "the computer's strikes and landings made effects")
	# Hold the game still at the next aim, then fire everything on purpose.
	game.hold_aim = true
	for i in 100000:
		await process_frame
		if game.state == Game.S.AIM and not game.cam.gliding():
			break
	fx = game.fx
	await _wait(3.0)
	_check(fx.live_count() == 0 and not fx.is_processing(), "nothing left running between shots")
	var before := _count(root)
	var marks0 := fx.mark_count()
	var p := game.ball_pos
	var d := game.aim_dir
	var t := Time.get_ticks_usec()
	fx.impact(p, HoleLayout.Surf.FAIRWAY, "iron", d, 0.9)
	fx.impact(p, HoleLayout.Surf.FAIRWAY, "wedge", d, 0.6, 1.0)
	fx.impact(p, HoleLayout.Surf.ROUGH, "iron", d, 0.8)
	fx.impact(p, HoleLayout.Surf.SAND, "wedge", d, 0.5)
	fx.impact(p, HoleLayout.Surf.WASTE, "iron", d, 0.7)
	fx.impact(p, HoleLayout.Surf.TEE, "wood", d, 1.0)
	fx.impact(p, HoleLayout.Surf.FAIRWAY, "wood", d, 0.9)
	fx.impact(p, HoleLayout.Surf.GREEN, "putter", d, 0.3)
	var v := Vector3(d.x, -1.0, d.y) * 12.0
	for s in [HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.ROUGH, HoleLayout.Surf.SAND, HoleLayout.Surf.GREEN, HoleLayout.Surf.WASTE, HoleLayout.Surf.FIRST_CUT]:
		fx.land(p + Vector3(1, 0, 1), s, 14.0, v, true)
	fx.splash(p + Vector3(2, 0, 0), p.y, 20.0)
	var us := Time.get_ticks_usec() - t
	print("  every effect at once: %d bursts made in %.2f ms" % [fx.live_count(), us / 1000.0])
	_check(us < 30000, "setting off every effect at once takes under 30 ms")
	_check(fx.live_count() >= 15, "each kind of effect made its burst")
	_check(fx.mark_count() > marks0 and fx.mark_count() <= ShotFx.MAX_MARKS, "the strikes and landings left marks (at most %d)" % ShotFx.MAX_MARKS)
	await process_frame
	var during := _count(root)
	await _wait(3.5)
	var after := _count(root)
	var added := fx.mark_count() - marks0
	print("  nodes: before %d, during %d, after %d (%d new marks)" % [before, during, after, added])
	_check(fx.live_count() == 0, "every burst was freed")
	_check(not fx.is_processing(), "the effects stop processing once they are gone")
	_check(after - before == added, "the node count is back where it was (plus the marks)")
	# Twenty more strikes: the marks stay capped.
	for i in 20:
		fx.impact(p + Vector3(i * 0.5, 0, 0), HoleLayout.Surf.FAIRWAY, "iron", d, 0.8)
	_check(fx.mark_count() <= ShotFx.MAX_MARKS, "marks are capped at %d (have %d)" % [ShotFx.MAX_MARKS, fx.mark_count()])
	await _wait(3.0)
	_check(fx.live_count() == 0, "those bursts were freed too")
	# The contact shadow follows a resting ball and hides in the air.
	game.vis.set_ball(p, true)
	_check(game.vis.ball_shadow.visible, "the resting ball has a contact shadow")
	game.vis.set_ball(p + Vector3.UP * 3.0, true)
	_check(not game.vis.ball_shadow.visible, "no contact shadow in the air")
	game.vis.set_ball(p, false)
	_check(not game.vis.ball_shadow.visible, "no contact shadow in the water or the cup")
	print("FX TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
