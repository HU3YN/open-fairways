extends SceneTree
## Round 104: a sixth sweep, over rounds 96 to 101 (course ambience, weather,
## round 99's CPU trims, round 100's menus) and long sessions.
##
## SWEEP=pose (default): round 99 skips the golfer's and caddie's pose while
##   they can't be seen. Every frame (checked at the start of the next one,
##   which is what was drawn) neither may be in view with a pose left out of
##   date, whatever cut the camera made: replays (R), the ball view (C),
##   photo mode, the hole flyover, the holed orbit and its reaction cut, the
##   cart and party switches. Where one is caught, how far its bones were
##   from the pose worked out now is printed.
##   Run: godot --headless --path . --script tools/sweep6_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay
##   (add --players 2 for party switches, RIDES=1 for the cart)
## SWEEP=session: one long session without restarting the game: six games
##   in a row (free play in the rain, Free roam in the rain, practice, a
##   championship in random weather, match play, a two-player round
##   overcast), each left for the menu part-way (one from the pause menu,
##   one mid-flight, one during the holed wait). Back at the menu each time:
##   no sound of the game still playing, the rain heard only if the menu's
##   own weather is rain, the Nature bus not left hushed, the node, orphan
##   and object counts level from game to game.
##   Run: SWEEP=session godot --headless --path . --script tools/sweep6_test.gd -- --quick --course 1 --holes 1 --quality 0 --autoplay
## Prints SWEEP6 lines and "SWEEP6 TEST DONE, fails: N".

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	match OS.get_environment("SWEEP"):
		"session":
			_run_session()
		_:
			_run_pose()


func _finish() -> void:
	print("SWEEP6 TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


# ---------------------------------------------------------------------------
# SWEEP=pose
# ---------------------------------------------------------------------------

## Within this many metres inside every side of the picture: plainly in view.
const IN_VIEW := 2.0
## Holes played (the cuts are tried on each).
const POSE_HOLES := 3

var _stale := {"golfer": 0, "caddie": 0}
var _skipped := {"golfer": 0, "caddie": 0}
var _worst := {"golfer": 0.0, "caddie": 0.0}
var _where := {}


func _in_view(n: Node3D, cam: Camera3D) -> bool:
	if not n.is_visible_in_tree():
		return false
	var c := n.global_position + Vector3(0.0, 1.0, 0.0)
	for pl: Plane in cam.get_frustum():
		if pl.distance_to(c) > IN_VIEW:
			return false
	return true


func _bones(sk: Skeleton3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in sk.get_bone_count():
		out.append(sk.get_bone_global_pose(i).origin)
	return out


## One drawn frame: is either of them in view with a pose not brought up
## to date?
func _look_at_frame(game: Game, what: String) -> void:
	var cam := game.get_viewport().get_camera_3d()
	if cam == null:
		return
	var who := {"golfer": game.golfer}
	if game.caddy3d is Caddy:
		who["caddie"] = game.caddy3d
	for k: String in who:
		var n: Node3D = who[k]
		if n == null or not is_instance_valid(n):
			continue
		if n.get("_unseen"):
			_skipped[k] += 1
		if n.get("_pose_pending") and _in_view(n, cam):
			_stale[k] += 1
			_where[what] = int(_where.get(what, 0)) + 1
			var sk: Skeleton3D = n.get("sk")
			if sk:
				var a := _bones(sk)
				if n is Golfer:
					(n as Golfer)._catch_up()
				else:
					n.call("_check_seen")
				var b := _bones(sk)
				var d := 0.0
				for i in a.size():
					d = maxf(d, a[i].distance_to(b[i]))
				_worst[k] = maxf(_worst[k], d * n.get("model").scale.x)


func _frames(game: Game, n: int, what: String) -> void:
	for i in n:
		await process_frame
		_look_at_frame(game, what)


func _press(name: String) -> void:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _release(name: String) -> void:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = false
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _run_pose() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var game: Game = null
	for i in 200000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game != null, "a round is under way")
	if game == null:
		_finish()
		return
	var t0 := Time.get_ticks_msec()
	var did := {}
	var last_state := -1
	while game.state != Game.S.ROUND_DONE and game.hole_k < POSE_HOLES and Time.get_ticks_msec() - t0 < 900000:
		await process_frame
		var tag: String = Game.S.keys()[game.state]
		_look_at_frame(game, tag)
		if game.state != last_state:
			last_state = game.state
		# Cuts a player makes, once each per hole where they can.
		var hk := "h%d_" % game.hole_k
		if game.state == Game.S.AIM and game.strokes >= 1 and game.state_t > 0.5:
			if not did.has(hk + "c"):
				did[hk + "c"] = true
				game.hold_aim = true
				# Ball view: C, then C again back.
				_press("landing_view")
				await _frames(game, 1, "C press")
				_release("landing_view")
				await _frames(game, 40, "ball view")
				_press("landing_view")
				await _frames(game, 1, "C press")
				_release("landing_view")
				await _frames(game, 40, "ball view back")
				game.hold_aim = false
			elif not did.has(hk + "r") and game._replay_ready():
				did[hk + "r"] = true
				game.hold_aim = true
				game._start_replay()
				await _frames(game, 2, "replay start")
				var w := Time.get_ticks_msec()
				while game.state == Game.S.REPLAY and Time.get_ticks_msec() - w < 30000:
					await _frames(game, 1, "replay")
				await _frames(game, 30, "after replay")
				game.hold_aim = false
		# Photo mode from the pause menu while the ball flies and the
		# golfer is well out of the picture: the game is paused, the camera
		# turns round to him.
		if game.state == Game.S.FLIGHT and not did.has(hk + "p") and game.golfer.get("_unseen") and game.state_t > 0.8:
			did[hk + "p"] = true
			game._set_paused(true)
			await _frames(game, 2, "paused")
			game._on_menu("photo")
			await _frames(game, 2, "photo mode")
			var ph: PhotoMode = game.photo
			var gp := game.golfer.global_position
			for k in 40:
				var to := gp - ph.cam.global_position
				to.y = 0.0
				if to.length() > 12.0:
					ph.move(to.normalized() * minf(to.length() - 10.0, 4.0))
				var f := (gp + Vector3(0, 1, 0) - ph.cam.global_position).normalized()
				ph._yaw = atan2(-f.x, -f.z)
				ph._pitch = asin(clampf(f.y, -1.0, 1.0))
				ph._apply()
				await _frames(game, 1, "photo mode at the golfer")
			ph.stop()
			await _frames(game, 2, "photo done")
			game._set_paused(false)
			await _frames(game, 5, "unpaused")
	print("SWEEP6 pose: golfer skipped %d frames, caddie %d" % [_skipped["golfer"], _skipped["caddie"]])
	print("SWEEP6 pose: stale frames in view: golfer %d (worst %.3f m), caddie %d (worst %.3f m), by state %s" % [_stale["golfer"], _worst["golfer"], _stale["caddie"], _worst["caddie"], _where])
	_check(game.state == Game.S.ROUND_DONE or game.hole_k >= POSE_HOLES, "played %d holes" % POSE_HOLES)
	_check(_skipped["golfer"] > 0, "the golfer's pose was skipped somewhere (%d frames), so the test saw it" % _skipped["golfer"])
	_check(_stale["golfer"] == 0, "the golfer is never drawn in view with an old pose (%d frames)" % _stale["golfer"])
	_check(_stale["caddie"] == 0, "the caddie is never drawn in view with an old pose (%d frames)" % _stale["caddie"])
	_finish()


# ---------------------------------------------------------------------------
# SWEEP=session
# ---------------------------------------------------------------------------

func _playing(n: Node, out: Array) -> void:
	if (n is AudioStreamPlayer or n is AudioStreamPlayer3D or n is AudioStreamPlayer2D) and n.get("playing"):
		out.append(str(n.get_path()).get_file() + ":" + (n.get("stream").resource_path.get_file() if n.get("stream") else "?"))
	for c in n.get_children():
		_playing(c, out)


func _menu_sample(main: Node) -> Dictionary:
	var on: Array = []
	_playing(root, on)
	var game_left := false
	for c in main.get_children():
		if c is Game:
			game_left = true
	var nature := AudioServer.get_bus_index("Nature")
	return {
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"mem_mb": roundi(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
		"playing": on,
		"game_left": game_left,
		"nature_db": AudioServer.get_bus_volume_db(nature) if nature >= 0 else 0.0,
		"paused": paused,
	}


func _wait_game(main: Node, secs: float) -> Game:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(secs * 1000.0):
		await process_frame
		var g: Game = main.get("game")
		if g and is_instance_valid(g) and g.state in [Game.S.AIM, Game.S.DRIVE]:
			return g
	return main.get("game")


func _run_session() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var game: Game = await _wait_game(main, 300.0)
	_check(game != null, "the first game started")
	# [how to start it, weather, how to leave]
	var plan := [
		["play", 3, "pause"],
		["roam", 3, "menu"],
		["practice", 0, "flight"],
		["champ", 4, "holed"],
		["match", 1, "flight"],
		["party", 2, "pause"],
	]
	var samples: Array = []
	var menu_weather := Game.load_weather()
	for i in plan.size():
		var step: Array = plan[i]
		# Leave the game running now for the menu.
		game = main.get("game")
		if game:
			var how: String = plan[i - 1][2] if i > 0 else "pause"
			var t := Time.get_ticks_msec()
			if how == "flight":
				while game.state != Game.S.FLIGHT and Time.get_ticks_msec() - t < 120000:
					await process_frame
			elif how == "holed":
				while game.state != Game.S.HOLE_DONE and Time.get_ticks_msec() - t < 400000:
					await process_frame
				for f in 20:
					await process_frame
			else:
				for f in 240:
					await process_frame
			print("SWEEP6 session: leaving game %d (%s) in state %s" % [i, how, Game.S.keys()[game.state]])
			if how == "pause":
				game._set_paused(true)
				for f in 10:
					await process_frame
			game._on_menu("menu")
		# At the menu for a few seconds (the old game's timers run out).
		for f in 200:
			await process_frame
		var s := _menu_sample(main)
		s["after"] = i
		samples.append(s)
		print("SWEEP6 session at the menu after game %d: %s" % [i, s])
		var menu: StartMenu = main.get("menu")
		_check(menu != null and is_instance_valid(menu), "back at the menu after game %d" % i)
		_check(not s["game_left"], "the old game is gone (%d)" % i)
		_check(not s["paused"], "the menu isn't paused (%d)" % i)
		_check(absf(float(s["nature_db"]) - Sfx._nature_db) < 0.5, "the Nature bus isn't left hushed (%.1f dB, the setting %.1f dB)" % [s["nature_db"], Sfx._nature_db])
		var stray := 0
		var rain := false
		for p: String in s["playing"]:
			if p.contains("life_rain"):
				rain = true
		for n in _game_sounds(main):
			stray += 1
			print("  still playing from a game: %s" % n)
		_check(stray == 0, "nothing of the game is still sounding (%d)" % stray)
		_check(rain == (menu_weather == 3), "the rain is heard at the menu only if its weather is rain (%s)" % rain)
		# The next game.
		var kind: String = step[0]
		main.opts["weather"] = step[1]
		main.opts.erase("players")
		match kind:
			"play":
				main.start_game(1, 1, 0, 0)
			"roam":
				main.start_roam(2, 0, 1)
			"practice":
				main.start_practice(3, 0, 2)
			"champ":
				main.start_championship(1, 1, 1, 0, 0)
			"match":
				main.start_match(0, 1, 0, 0, 1)
			"party":
				main.opts["players"] = 2
				main.start_game(2, 1, 0, 1)
		game = await _wait_game(main, 300.0)
		_check(game != null and game.state in [Game.S.AIM, Game.S.DRIVE], "game %d (%s) started" % [i + 1, kind])
		if game:
			_check(game.weather == (step[1] if step[1] < 4 else game.weather), "it plays in the weather asked (%d)" % game.weather)
	# Leave the last one too.
	game = main.get("game")
	if game:
		for f in 240:
			await process_frame
		game._on_menu("menu")
	for f in 200:
		await process_frame
	var last := _menu_sample(main)
	last["after"] = plan.size()
	samples.append(last)
	print("SWEEP6 session at the menu after game %d: %s" % [plan.size(), last])
	# Game 1 onward (the first menu has seen everything load once).
	var a: Dictionary = samples[1]
	var b: Dictionary = samples[-1]
	for k in ["nodes", "objects", "orphans", "resources", "mem_mb"]:
		print("SWEEP6 session %s: after game 1 %d, after game %d %d" % [k, a[k], b["after"], b[k]])
	_check(int(b["nodes"]) <= int(a["nodes"]) + 30, "menu node count level (%d -> %d)" % [a["nodes"], b["nodes"]])
	_check(int(b["orphans"]) <= int(a["orphans"]) + 10, "orphan nodes level (%d -> %d)" % [a["orphans"], b["orphans"]])
	_check(float(int(b["objects"]) - int(a["objects"])) < 0.1 * float(a["objects"]), "object count level (%d -> %d)" % [a["objects"], b["objects"]])
	_finish()


## Sound players still playing that don't belong to the menu.
func _game_sounds(main: Node) -> Array:
	var out: Array = []
	var menu: Node = main.get("menu")
	for c in main.get_children():
		if c == menu:
			continue
		var on: Array = []
		_playing(c, on)
		out.append_array(on)
	for c in root.get_children():
		if c == main:
			continue
		var on: Array = []
		_playing(c, on)
		out.append_array(on)
	return out
