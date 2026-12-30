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
## Prints SWEEP6 lines and "SWEEP6 TEST DONE, fails: N".

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	match OS.get_environment("SWEEP"):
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
