extends SceneTree
## Round 87: a third sweep for things that only broke in combination.
## SWEEP=resume (default):
##   a round saved by one player, resumed after the free play page was set
##   to two players, Stableford off, the forward tees and Calm: it carries on
##   for one player with its saved scores, still saves, and keeps the
##   scoring, tees and wind it was started with;
##   Restart round then throws the saved round away (it offered to resume
##   the round you had just restarted).
## Run: SWEEP=resume godot --headless --path . --script tools/sweep3_test.gd -- --resume play --quality 0
## (No --autoplay: the computer player never takes the players row, so it
## would hide the bug. Nothing needs swinging; it waits on the tee.)
## SWEEP=replay: restart hole from the pause menu in the middle of a
##   replay: the new hole has no REPLAY badge left up and the golfer is on
##   the tee.
## Run: SWEEP=replay godot --headless --path . --script tools/sweep3_test.gd -- --quick --course 2 --holes 1 --quality 0 --autoplay
## SWEEP=tees: every hole of every course from every tee row: the spot is on
##   a teeing ground, clear of trees, and the hole plays shorter from the
##   middle and forward tees, but not absurdly so.
## Run: SWEEP=tees godot --headless --path . --script tools/sweep3_test.gd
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
	var mode := OS.get_environment("SWEEP")
	if mode == "tees":
		_run_tees()
		return
	if mode == "" or mode == "resume":
		_setup_resume()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	match mode:
		"replay":
			_run_replay(main)
		_:
			_run_resume(main)


## Waits until cond(game) is true or the time runs out; true if it came.
func _until(main: Node, cond: Callable, sec: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await process_frame
		var g = main.get("game")
		if g and is_instance_valid(g) and cond.call(g):
			return true
	return false


func _finish() -> void:
	var f := FileAccess.open(SavedRound.SETTINGS, FileAccess.WRITE)
	f.store_string(_backup)
	f.close()
	print("SWEEP3 TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


func _wait(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await process_frame


## A Stableford round from the middle tees in Calm, two holes in, saved by
## one player; the free play page has since been set to two players,
## stroke play, the back tees and the course's own wind.
func _setup_resume() -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "players", 1)
	cfg.set_value("play", "scoring", 0)
	cfg.set_value("play", "tees", 0)
	cfg.set_value("play", "wind", 1)
	cfg.save(Championship.SETTINGS)
	var holes: Array = range(9)
	var sc: Array = [5, 6, null, null, null, null, null, null, null]
	SavedRound.save({"kind": "play", "course": 1, "mode": 1, "light": 0, "holes": holes, "hole_k": 2,
		"scores": sc, "stats_shots": [], "stats_holes": {}, "mulligans": 0,
		"tees": 1, "wind": 0, "scoring": 1})


func _run_resume(main: Node) -> void:
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	game.hold_aim = true
	print("  resumed: party %d, hole_k %d, scores %s, tees %d, wind %d, stableford %s, saving %s" % [
		game.party_size, game.hole_k, str(game.scores.slice(0, 3)), game.tee_level, game.wind_level, game.stableford, game.save_progress])
	_check(game.party_size == 1 and game.players.is_empty(), "the resumed round stays a one-player round (party %d)" % game.party_size)
	_check(game.hole_k == 2 and game.scores[0] == 5 and game.scores[1] == 6, "its saved scores are kept (%s)" % str(game.scores.slice(0, 2)))
	_check(game.save_progress, "the resumed round is still saved as it goes")
	_check(game.tee_level == 1, "it keeps the middle tees it was started from (tees %d)" % game.tee_level)
	_check(game.wind_level == 0, "it keeps the Calm wind it was started in (wind %d)" % game.wind_level)
	_check(game.stableford, "it is still a Stableford round")
	var line := SavedRound.summary(SavedRound.load_round("play"))
	print("  menu line: ", line)
	var c1 := CourseCatalog.get_course(1)
	var want := Game.points_for(5, int(c1["holes"][0]["p"])) + Game.points_for(6, int(c1["holes"][1]["p"]))
	_check(line.contains("Stableford %d point" % want), "the menu's Resume line says Stableford and its %d points" % want)
	# Its next save carries the same conditions.
	game._save_resume(3)
	var d := SavedRound.load_round("play")
	_check(int(d.get("hole_k", -1)) == 3 and int(d.get("tees", -1)) == 1 and int(d.get("wind", -1)) == 0 and int(d.get("scoring", -1)) == 1, "the save keeps tees, wind and scoring (%s %s %s)" % [d.get("tees"), d.get("wind"), d.get("scoring")])
	# Restart round: the old save goes, the round starts again from hole 1.
	game._set_paused(true)
	game._on_menu("restart_round")
	var back := false
	for i in 200000:
		await process_frame
		if game.state == Game.S.AIM:
			back = true
			break
	_check(back and game.hole_k == 0 and game.scores.all(func(x): return x == null), "restart round: back on the first tee with an empty card")
	_check(SavedRound.load_round("play").is_empty(), "restart round throws the saved round away")
	_check(game.stableford and game.tee_level == 1, "the restarted round keeps its scoring and tees")
	_finish()


func _run_replay(main: Node) -> void:
	var ok := await _until(main, func(g): return g.state == Game.S.AIM and g.strokes >= 1 and g._replay_ready(), 300.0)
	var game: Game = main.get("game")
	game.hold_aim = true
	_check(ok, "a shot played, its replay ready")
	game._start_replay()
	var on := await _until(main, func(g): return g.state == Game.S.REPLAY and g._rp_t > 0.2, 10.0)
	_check(on and game.hud.replay_badge.visible, "the replay is running with its badge")
	game._set_paused(true)
	game._on_menu("restart_hole")
	var back := await _until(main, func(g): return g.state == Game.S.AIM, 120.0)
	await _wait(0.5)
	_check(back and game.strokes == 0, "restart hole mid-replay: back on the tee")
	_check(not game.hud.replay_badge.visible, "no REPLAY badge left up on the restarted hole")
	_check(game.golfer.visible, "the golfer is on the tee")
	_finish()


func _run_tees() -> void:
	var bad := 0
	var g := Game.new()
	for c in CourseCatalog.course_count():
		var line := ""
		for h in 18:
			var lay := HoleLayout.new(c, h)
			var w := HoleWorld.create_physics_only(lay)
			var ball := BallPhysics.new(w)
			g.layout = lay
			var prev := lay.yards
			for lv in [1, 2]:
				g.tee_level = lv
				var ts: Dictionary = g._tee_spot()
				var p: Vector2 = ts["pos"]
				var y := int(ts["yards"])
				var p3 := Vector3(p.x, w.terrain.height(p.x, p.y) + BallPhysics.RADIUS, p.y)
				var sf := ball.surface_at(p3)
				var tree := not w.tree_hit(p3 + Vector3.UP * 0.8).is_empty()
				var ok := sf == HoleLayout.Surf.TEE and not tree and y <= prev and y >= int(lay.yards * 0.6) and y >= 70
				if not ok:
					bad += 1
					print("  c%d h%d %s tees: surface %d, tree %s, %d yds (back %d, previous %d)" % [c, h + 1, Game.TEE_LEVELS[lv], sf, tree, y, lay.yards, prev])
				prev = y
				line += "%d/" % y
			line += "%d " % lay.yards
			w.free()
		print("  c%d middle/forward/back: %s" % [c, line])
	g.free()
	_check(bad == 0, "every tee row of every hole is a clear teeing ground that plays a little shorter (%d bad)" % bad)
	_finish()
