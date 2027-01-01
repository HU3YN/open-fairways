extends SceneTree
## Round 90: checks the golfer's and caddie's new bits of life on a fixed
## 60 Hz clock, headless:
##   - celebrations ("pump", "cap", "touch") only play in the finish, move the
##     trail hand where they should (up for the pump, the fingers at the cap
##     brim for "cap"), straighten him up, never pop a joint, and hand the
##     club back to both hands once over
##   - hands on hips after a ball in the water, and back again
##   - the putting routine: a look at the hole, practice strokes that keep
##     the putter head well clear of the ball, the putter back behind the
##     ball at the end; any input (stop_routine or a backswing) ends it and
##     the putter is back at the ball within half a second
##   - a pure strike holds the finish while the ball is in the air
##   - the impact position of the club head is the same with the routine
##     cut short by a swing as without it
##   - Game.holed_celebration picks the right one
##   - the caddie's bag gesture and his turn to watch the ball
## Run: godot --headless --path . --script tools/react_test.gd
## Prints PASS/FAIL lines and "react_test: N fails".

const DT := 1.0 / 60.0
var fails := 0
var _prev := {}


func _init() -> void:
	call_deferred("_go")


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1


func _bone(g: Golfer, n: String) -> Transform3D:
	return g.G[g.sk.find_bone(n)]


func _new_golfer(club: int) -> Golfer:
	var g := Golfer.new()
	root.add_child(g)
	g.set_club(club)
	g.frozen = true
	g.address()
	_prev.clear()
	return g


## Plays a full swing (or a putt) to the finish; returns the club head at impact.
func _swing(g: Golfer, strike := 0.0) -> Vector3:
	var power := 0.0
	var impact := Vector3.ZERO
	g.begin_backswing()
	var top := 66 if not g.is_putter else 30
	for f in range(top + 4):
		power = minf(power + 1.0 / float(top), 1.0)
		g.set_backswing(power)
		g.debug_advance(DT)
	g.begin_downswing(1.0)
	var was := g.phase
	for f in 90:
		g.debug_advance(DT)
		if was == Golfer.Phase.DOWNSWING and g.phase == Golfer.Phase.FOLLOW:
			impact = g.club_head_global()
			g.set_strike(strike)
		was = g.phase
	return impact


## Runs `sec` seconds; returns the biggest jump of a wrist, elbow or the head in one frame.
## (Joint positions carry over from the last call; _new_golfer() clears them.)
func _run(g: Golfer, sec: float) -> float:
	var jump := 0.0
	for f in int(round(sec / DT)):
		g.debug_advance(DT)
		for n in ["wrist.L", "wrist.R", "lowerarm01.L", "lowerarm01.R", "head"]:
			var p: Vector3 = _bone(g, n).origin
			if _prev.has(n):
				jump = maxf(jump, p.distance_to(_prev[n]))
			_prev[n] = p
	return jump


func _sweet(g: Golfer) -> Vector3:
	return g.club_head.global_transform * g.head_sweet


func _go() -> void:
	_celebrations()
	_hips()
	_routine()
	_hold_finish()
	_mapping()
	_caddie()
	print("react_test: %d fails" % fails)
	quit(1 if fails > 0 else 0)


func _celebrations() -> void:
	for club in [13, 9]:
		for kind in ["pump", "cap", "touch", "raise", "point", "wave"]:
			var g := _new_golfer(club)
			# Not at address: nothing plays.
			g.celebrate(kind)
			_check(g._cele == "", "club %d %s: no celebration at address" % [club, kind])
			_swing(g)
			_run(g, 3.5)
			var head0: Vector3 = _bone(g, "head").origin
			_run(g, DT)
			g.celebrate(kind)
			_check(g._cele == kind, "club %d %s: starts in the finish" % [club, kind])
			var peak := 0.0
			var near_brim := 9.0
			var reach := 0.0
			var clear := 9.0
			var jump := 0.0
			var t := 0.0
			var len: float = Golfer.CELE_LEN[kind]
			while t < len + 0.6:
				jump = maxf(jump, _run(g, DT))
				t += DT
				var wr: Transform3D = _bone(g, "wrist.R")
				peak = maxf(peak, wr.origin.y - _bone(g, "upperarm01.R").origin.y)
				if kind in ["raise", "point", "wave"]:
					reach = maxf(reach, wr.origin.distance_to(_bone(g, "upperarm01.R").origin))
					if g._arm_w > 0.3:
						# Round 113: the raised hand never goes through the head or cap.
						g._update_head_spheres()
						var tip2 := wr.origin + wr.basis.y.normalized() * Golfer.HAND_LEN
						for sp in g._spheres:
							clear = minf(clear, minf(wr.origin.distance_to(sp[0]), tip2.distance_to(sp[0])) - float(sp[1]))
				elif kind != "pump" and g._arm_w > 0.95:
					g._update_head_spheres()
					var tip := wr.origin + wr.basis.y.normalized() * Golfer.HAND_LEN
					near_brim = minf(near_brim, tip.distance_to(g._spheres[3][0]))
			var head1: Vector3 = _bone(g, "head").origin
			if kind == "pump":
				_check(peak > -0.15, "club %d pump: the fist comes up near the shoulder (%.2f m from it)" % [club, peak])
			elif kind == "raise" or kind == "wave":
				_check(peak > (0.3 if kind == "raise" else 0.2), "club %d %s: the hand goes up high (%.2f m above the shoulder)" % [club, kind, peak])
				_check(clear > 0.03, "club %d %s: the hand stays off the head and cap (%.3f m)" % [club, kind, clear])
			elif kind == "point":
				_check(reach > 0.4, "club %d point: the arm reaches out (%.2f m from the shoulder)" % [club, reach])
				_check(clear > 0.03, "club %d point: the hand stays off the head and cap (%.3f m)" % [club, clear])
			else:
				_check(near_brim < 0.11, "club %d %s: fingers reach the cap brim (%.3f m from its middle)" % [club, kind, near_brim])
			# A fist pump is quick, but nothing may pop (the swing itself moves
			# the hands about 0.105 m a frame at its fastest).
			_check(jump < 0.08, "club %d %s: no joint jumps more than 8 cm in a frame (%.3f m)" % [club, kind, jump])
			_check(club == 9 or head1.y > head0.y + 0.08, "club %d %s: he straightens up (head +%.2f m)" % [club, kind, head1.y - head0.y])
			_check(g._cele == "" and g._arm_w == 0.0, "club %d %s: over after %.1f s" % [club, kind, len])
			var grip_gap := _bone(g, "wrist.R").origin.distance_to(_bone(g, "wrist.L").origin)
			_check(grip_gap < 0.2, "club %d %s: trail hand back on the club (wrists %.3f m apart)" % [club, kind, grip_gap])
			# Address clears it all.
			g.address()
			_run(g, 0.2)
			_check(g._up_w == 0.0 and g._arm_w == 0.0, "club %d %s: next address starts clean" % [club, kind])
			g.queue_free()


func _hips() -> void:
	var g := _new_golfer(6)
	_swing(g)
	_run(g, 4.0)
	var head0: Vector3 = _bone(g, "head").origin
	g.react("water")
	var jump := _run(g, 1.6)
	var hw := g._hips_w
	var wr: Vector3 = _bone(g, "wrist.R").origin
	var wl: Vector3 = _bone(g, "wrist.L").origin
	var pel: Vector3 = _bone(g, "root").origin
	_check(hw > 0.95, "water: hands on hips (weight %.2f)" % hw)
	_check(absf(wr.y - pel.y) < 0.25 and absf(wl.y - pel.y) < 0.25, "water: both wrists at hip height (%.2f, %.2f m from the pelvis)" % [wr.y - pel.y, wl.y - pel.y])
	_check(wr.distance_to(wl) > 0.3, "water: hands either side (%.2f m apart)" % wr.distance_to(wl))
	_check(_bone(g, "head").origin.y < head0.y, "water: the head drops")
	jump = maxf(jump, _run(g, 4.5))
	_check(jump < 0.08, "water: no joint jumps more than 8 cm in a frame (%.3f m)" % jump)
	_check(g._hips_w == 0.0, "water: hands come off the hips")
	g.queue_free()


func _routine() -> void:
	var g := _new_golfer(13)
	_run(g, 1.0)
	var at_ball := _sweet(g)
	var ball := g.ball_local
	g.start_routine(6.0)
	_check(g.routine_running(), "routine: starts for a putter")
	var min_d := 9.0
	var inside := 0.0
	var looked := 0.0
	var jump := 0.0
	var t := 0.0
	while t < 7.2:
		jump = maxf(jump, _run(g, DT))
		t += DT
		var h := _sweet(g)
		# While the putter swings (not while it slides in and out).
		if g._prac_w > 0.05 and absf(g._wag_a) > 0.01:
			min_d = minf(min_d, Vector2(h.x - ball.x, h.z - ball.z).length())
		inside = maxf(inside, ball.z - h.z)
		looked = maxf(looked, g._look.x)
	_check(g.routine_done == 1 and not g.routine_running(), "routine: plays to the end")
	_check(inside > 0.1, "routine: the practice strokes are inside the ball (%.3f m)" % inside)
	_check(min_d > 0.08, "routine: the putter head stays clear of the ball (closest %.3f m)" % min_d)
	_check(looked > 0.5, "routine: he looks along the line at the hole (look x %.2f)" % looked)
	_check(jump < 0.03, "routine: smooth (biggest joint jump %.3f m)" % jump)
	_check(_sweet(g).distance_to(at_ball) < 0.01, "routine: the putter is back behind the ball (%.4f m)" % _sweet(g).distance_to(at_ball))
	# Any input ends it at once.
	g.start_routine(6.0)
	_run(g, 3.2)
	var off := _sweet(g).distance_to(at_ball)
	g.stop_routine()
	_check(not g.routine_running(), "routine: input stops it")
	_run(g, 0.5)
	_check(off > 0.05 and _sweet(g).distance_to(at_ball) < 0.01, "routine: putter back at the ball 0.5 s after input (%.3f m -> %.4f m)" % [off, _sweet(g).distance_to(at_ball)])
	# A swing mid-routine: the strike is the same as a plain one.
	var plain := _new_golfer(13)
	_run(plain, 4.2)
	var imp0 := _swing(plain)
	g.address()
	g.start_routine(6.0)
	_run(g, 3.2)
	var imp1 := _swing(g)
	_check(not g.routine_running(), "routine: a backswing stops it")
	_check(imp0.distance_to(imp1) < 0.001, "routine: impact unchanged by a routine cut short (%.5f m)" % imp0.distance_to(imp1))
	# Not for full shots.
	var iron := _new_golfer(6)
	iron.start_routine(6.0)
	_check(not iron.routine_running(), "routine: none for a full shot")
	for n in [g, plain, iron]:
		n.queue_free()


func _hold_finish() -> void:
	for airborne in [false, true]:
		var g := _new_golfer(1)
		_swing(g, 1.0)
		var relaxed_at := -1.0
		var t := 0.0
		while t < 9.0:
			if t < 5.0:
				g.watch(Vector3(0, 20, 80), airborne)
			_run(g, DT)
			t += DT
			if relaxed_at < 0.0 and g._relax_k() > 0.0:
				relaxed_at = t
		if airborne:
			_check(relaxed_at >= 4.9, "pure drive in the air: finish held until it comes down (relax at %.2f s)" % relaxed_at)
		else:
			_check(relaxed_at > 0.0 and relaxed_at < 3.0, "pure drive: usual hold without the ball in the air (relax at %.2f s)" % relaxed_at)
		g.queue_free()


func _mapping() -> void:
	_check(Game.holed_celebration(-1, true, 1.0, 3) == "pump", "birdie putt: fist pump")
	_check(Game.holed_celebration(0, false, 15.0, 3) == "pump", "chip-in for par: fist pump")
	_check(Game.holed_celebration(-2, false, 200.0, 1) == "pump", "ace: fist pump")
	_check(Game.holed_celebration(0, true, 8.0, 4) == "cap", "long putt for par: cap")
	_check(Game.holed_celebration(0, true, 2.5, 4) == "touch", "8-footer for par: touch of the cap")
	_check(Game.holed_celebration(0, true, 0.6, 4) == "", "tap-in: nothing")
	_check(Game.holed_celebration(2, true, 3.0, 6) == "", "double bogey: nothing")
	# Round 113: variety, and the gallery's reaction sized to the moment.
	_check(Game.celebration_variant("pump", -2, false, 200.0, 1, 0.9) == "raise", "ace: fist up high")
	_check(Game.celebration_variant("pump", -1, true, 8.0, 3, 0.1) == "point", "long birdie putt: can point it in")
	_check(Game.celebration_variant("cap", 0, true, 8.0, 4, 0.2) == "wave", "long par putt: can wave")
	_check(Game.celebration_variant("", 0, true, 0.6, 4, 0.2) == "", "tap-in: still nothing")
	_check(Game.celebration_variant("touch", 0, true, 2.5, 4, 0.0) == "touch", "8-footer: touch")
	_check(Game.holed_moment(-2, true, 5.0, 3) == "eagle", "eagle: the biggest roar")
	_check(Game.holed_moment(-1, true, 8.0, 3) == "birdie_big", "25-ft birdie: big roar")
	_check(Game.holed_moment(-1, true, 1.0, 3) == "birdie", "short birdie: roar")
	_check(Game.holed_moment(0, true, 4.0, 4) == "par_save", "12-ft par: par save")
	_check(Game.holed_moment(0, true, 0.6, 4) == "par", "tap-in par: polite")
	_check(Game.holed_moment(1, true, 0.6, 5) == "bogey", "bogey: quiet")
	_check(Game._mood_after(2, 0.0) != "" and Game._mood_after(0, 0.5) == "", "caddie: a word after a double, none after a par")


func _caddie() -> void:
	var c := Caddy.new()
	root.add_child(c)
	c.setup(null, 0)
	c.visible = true
	c._face_point = Vector3(0, 0, 3)
	c.look_at_point = Vector3(0, 1, 3)
	for f in 60:
		c._process(DT)
	var i := c.sk.find_bone("wrist.R")
	var y0 := c.sk.get_bone_global_pose(i).origin.y
	c.react("bag")
	var peak := 0.0
	for f in 120:
		c._process(DT)
		peak = maxf(peak, c.sk.get_bone_global_pose(i).origin.y - y0)
	_check(peak > 0.1, "caddie: lifts a club in the bag on a club change (%.2f m)" % peak)
	_check(c._gesture == "" and absf(c.sk.get_bone_global_pose(i).origin.y - y0) < 0.01, "caddie: hand back on the bag")
	c.react("great")
	c.react("bag")
	_check(c._gesture == "pump", "caddie: a cheer is not cut short by the bag")
	for f in 240:
		c._process(DT)
	# Round 113: both arms up for an eagle, a line pointed out before a putt.
	var il := c.sk.find_bone("wrist.L")
	var hd := c.sk.find_bone("head")
	c.react("eagle")
	var up := -9.0
	for f in 90:
		c._process(DT)
		var hy := c.sk.get_bone_global_pose(hd).origin.y
		up = maxf(up, minf(c.sk.get_bone_global_pose(i).origin.y, c.sk.get_bone_global_pose(il).origin.y) - hy)
	_check(up > 0.1, "caddie: both fists above his head for an eagle (%.2f m)" % up)
	for f in 240:
		c._process(DT)
	_check(c._gesture == "", "caddie: the eagle cheer ends")
	var sl0 := c.sk.get_bone_global_pose(c.sk.find_bone("upperarm01.L")).origin
	c.point_to(c.to_global(Vector3(1.5, 0.0, 4.0)))
	var out := 0.0
	for f in 90:
		c._process(DT)
		out = maxf(out, c.sk.get_bone_global_pose(il).origin.distance_to(sl0))
	_check(out > 0.45, "caddie: points out the line (wrist %.2f m from the shoulder)" % out)
	for f in 120:
		c._process(DT)
	_check(c._gesture == "", "caddie: the point ends")
	# Watching the ball: the body turns most of the way after it.
	var yaw0 := c._yaw
	c.set_focus(Vector3(40, 10, 0))
	for f in 240:
		c._process(DT)
	var want := atan2(40.0, 0.0)
	var turned := absf(angle_difference(yaw0, c._yaw))
	_check(turned > 0.5 * absf(angle_difference(yaw0, want)), "caddie: turns to watch the ball (%.0f of %.0f degrees)" % [rad_to_deg(turned), rad_to_deg(absf(angle_difference(yaw0, want)))])
	c.set_focus(Vector3(0, 1, 3))
	for f in 300:
		c._process(DT)
	_check(absf(angle_difference(yaw0, c._yaw)) < 0.05, "caddie: back to facing the golfer")
	c.queue_free()
