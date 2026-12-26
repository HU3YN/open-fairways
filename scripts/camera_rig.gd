class_name CameraRig
extends Camera3D
## The game camera. It moves smoothly between a few shots:
##   AIM     - behind the golfer looking down the aim line
##   LANDING - above where the ball should land
##   FLIGHT  - chasing the ball through the air and along the ground
##   FLYOVER - a quick tour of the hole before you tee off
##   ORBIT   - slow circle used behind the start menu
##   REPLAY  - round 26: fixed broadcast-style cameras for a shot replay
##   DRIVE   - round 66: behind the golf cart in Free roam

enum Mode { AIM, LANDING, FLIGHT, FLYOVER, ORBIT, HOLED, REPLAY, LIE, DRIVE }

var mode := Mode.AIM
var terrain: Terrain
var world: HoleWorld    # for keeping the camera out of trees (may be null)
var target_pos := Vector3.ZERO
var target_look := Vector3.ZERO
var look := Vector3.ZERO
var follow_speed := 4.0
var water_y := -1e6     # set while the ball is in water: keep the view above it
var _anchor := Vector3.INF   # what the camera must keep a clear line to (AIM, FLIGHT)
# Round 9: the camera rides a critically damped spring instead of a plain
# lag, so it eases in and out of every move (no sudden starts when the
# ball is struck or the shot changes) and never overshoots.
var _pos_vel := Vector3.ZERO
var _look_vel := Vector3.ZERO
const BASE_FOV := 52.0
var _kick := 0.0        # a small widening of the view at impact, eased back


## A short, gentle punch of the view at impact (0..1).
func impact_kick(strength: float) -> void:
	_kick = clampf(strength, 0.0, 1.0)

# Aim
var ball := Vector3.ZERO
var aim_dir := Vector2(0, 1)
var putting := false
var landing := Vector3.ZERO

# Flight
var ball_vel := Vector3.ZERO
var chase_dir := Vector3.FORWARD
var flight_t := 0.0
var shot_start := Vector3.ZERO

# Flyover
var fly_points: Array[Vector3] = []
var fly_looks: Array[Vector3] = []
var fly_t := 0.0
var fly_len := 5.5

# Drive (round 66): where the cart is and how fast it goes (m/s, negative
# in reverse); the camera sits behind and above, a little further back at
# speed, and swings round slowly so steering doesn't whip the view.
var cart_xf := Transform3D()
var cart_speed := 0.0
var _drive_dir := Vector3.ZERO

# Orbit
var orbit_center := Vector3.ZERO
var orbit_r := 60.0
var orbit_h := 22.0
var orbit_a := 0.0
var orbit_speed := 0.035     # radians per second
var orbit_look_h := 2.0      # look this high above the centre
var orbit_look_side := 0.0   # look this far to the camera's left, so the centre sits right of the middle


func _ready() -> void:
	# Move after everything else each frame, so the camera always frames
	# where the ball and golfer are now, not where they were.
	process_priority = 100
	fov = BASE_FOV
	near = 0.05
	far = 7000.0


func snap() -> void:
	_glide_t = -1.0
	_update_targets(0.0)
	global_position = target_pos
	look = target_look
	_pos_vel = Vector3.ZERO
	_look_vel = Vector3.ZERO
	_look()


## Round 13: between shots the camera eases round to its spot behind the
## golfer along an arc about the new ball, instead of a dip to dark and a cut.
## It always ends behind the ball on the golfer's right, turns the short way,
## and rises a little when it has far to turn so it reads as a crane move.
var _glide_t := -1.0
var _glide_len := 1.0
var _g_pos := Vector3.ZERO
var _g_look := Vector3.ZERO
var _g_off := Vector3.ZERO   # eased pull clear of trees during the glide


## Starts the glide from wherever the camera is now; returns its length.
func glide_to_aim() -> float:
	_update_targets(0.0)
	var a := Vector2(global_position.x - ball.x, global_position.z - ball.z)
	var b := Vector2(target_pos.x - ball.x, target_pos.z - ball.z)
	var turn := 0.0
	if a.length() > 0.3 and b.length() > 0.3:
		turn = absf(a.angle_to(b))
	var dist := global_position.distance_to(target_pos)
	# Round 15: a bit longer for big turns, so even a half-circle round
	# the ball peaks near 110 degrees a second instead of 130 to 250.
	_glide_len = clampf(0.95 + 1.9 * turn / PI + dist / 70.0, 0.95, 3.0)
	_glide_t = 0.0
	_g_pos = global_position
	_g_look = look
	_g_off = Vector3.ZERO
	_pos_vel = Vector3.ZERO
	_look_vel = Vector3.ZERO
	return _glide_len


## Round 71: about how long glide_to_aim() would take from here to the aim
## view of a ball at p_ball (for planning the golfer's walk up to it).
func glide_estimate(p_ball: Vector3, p_dir: Vector2, p_putting: bool) -> float:
	var d3 := Vector3(p_dir.x, 0.0, p_dir.y)
	var r3 := Vector3(-d3.z, 0.0, d3.x)
	var tp := p_ball - d3 * 5.6 + r3 * 0.9 + Vector3.UP * 1.95
	if p_putting:
		tp = p_ball - d3 * 3.4 + r3 * 0.55 + Vector3.UP * 1.45
	tp = _clear_of_trees(p_ball + Vector3.UP * 1.2, tp, 1.6)
	var a := Vector2(global_position.x - p_ball.x, global_position.z - p_ball.z)
	var b := Vector2(tp.x - p_ball.x, tp.z - p_ball.z)
	var turn := 0.0
	if a.length() > 0.3 and b.length() > 0.3:
		turn = absf(a.angle_to(b))
	return clampf(0.95 + 1.9 * turn / PI + global_position.distance_to(tp) / 70.0, 0.95, 3.0)


func gliding() -> bool:
	return _glide_t >= 0.0


## 0..1 through the current glide (1 when not gliding).
func glide_progress() -> float:
	return 1.0 if _glide_t < 0.0 else clampf(_glide_t / _glide_len, 0.0, 1.0)


func _glide_step(h: float) -> void:
	_glide_t += h
	var u := clampf(_glide_t / _glide_len, 0.0, 1.0)
	var e := u * u * u * (u * (u * 6.0 - 15.0) + 10.0)   # smootherstep
	var a := _g_pos - ball
	var b := target_pos - ball
	var ra := Vector2(a.x, a.z).length()
	var rb := Vector2(b.x, b.z).length()
	var ya := atan2(a.x, a.z) if ra > 0.3 else atan2(b.x, b.z)
	var yb := atan2(b.x, b.z)
	var dy := wrapf(yb - ya, -PI, PI)
	# A big turn always swings round on the open side (the golfer's back is
	# on the other), so the move looks the same every time.
	if absf(dy) > deg_to_rad(150.0):
		var r3 := Vector3(-aim_dir.y, 0.0, aim_dir.x)
		var mid := ya + dy * 0.5
		if Vector3(sin(mid), 0.0, cos(mid)).dot(r3) < 0.0:
			dy -= signf(dy) * TAU
	var yaw := ya + dy * e
	# Pull out a touch and lift while turning, so a big turn is an orbit
	# around the golfer, never a whip past his head.
	var arc := sin(PI * e)
	var r := lerpf(ra, rb, e) + arc * 1.5 * absf(dy) / PI
	var y := lerpf(a.y, b.y, e) + arc * (0.6 + 2.6 * absf(dy) / PI)
	global_position = ball + Vector3(sin(yaw) * r, y, cos(yaw) * r)
	# Round 15: the view turns in one steady sweep, in the same direction
	# as the camera swings, and tilts once from where it was looking to
	# down the line. (It used to dip to the ball and lift again: a nod
	# that read as the camera shaking.)
	var la := _g_look - _g_pos
	var lb := target_look - target_pos
	var lya := atan2(la.x, la.z)
	var lyb := atan2(lb.x, lb.z)
	var dly := wrapf(lyb - lya, -PI, PI)
	if absf(dly) > PI * 0.5 and signf(dly) != signf(dy) and absf(dy) > 0.2:
		dly -= signf(dly) * TAU
	var lpa := atan2(la.y, Vector2(la.x, la.z).length())
	var lpb := atan2(lb.y, Vector2(lb.x, lb.z).length())
	var lyaw := lya + dly * e
	var lpitch := lerpf(lpa, lpb, e)
	var ldist := lerpf(la.length(), lb.length(), e)
	look = global_position + Vector3(sin(lyaw) * cos(lpitch), sin(lpitch), cos(lyaw) * cos(lpitch)) * ldist
	if u >= 1.0:
		# (Here the path is exactly at target_pos and target_look.) The
		# spring takes over from the same spot, so any pull clear of a
		# tree that is still easing out carries on smoothly.
		_glide_t = -1.0


func set_aim(p_ball: Vector3, p_dir: Vector2, p_putting: bool) -> void:
	ball = p_ball
	aim_dir = p_dir
	putting = p_putting


func start_flight(p_ball: Vector3, dir: Vector2) -> void:
	mode = Mode.FLIGHT
	flight_t = 0.0
	water_y = -1e6
	shot_start = p_ball
	chase_dir = Vector3(dir.x, 0.0, dir.y)


## Round 26: a replay is shown from fixed cameras, the way a broadcast
## does: one behind the player down the line (long shots), then a cut to one
## beyond where the ball ends up, looking back as it comes in. Short shots and
## putts use only the second. Each camera stays put and turns to follow the ball.
var _rp_cams: Array[Vector3] = []
var _rp_cam := 0
var _rp_fov := BASE_FOV


## Sets up the replay cameras for a shot from `from` to `to` (where it
## ended, or the cup when it ended near it; `end` is where it really
## stopped), hit along `dir`. Returns how many cameras there are (1 or 2).
func start_replay(from: Vector3, to: Vector3, end: Vector3, dir: Vector2, short: bool) -> int:
	mode = Mode.REPLAY
	water_y = -1e6
	_kick = 0.0
	var d3 := Vector3(dir.x, 0.0, dir.y).normalized()
	var se := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var span := se.length()
	var de := se / span if span > 0.5 else d3
	var r3 := Vector3(-de.z, 0.0, de.x)
	_rp_cams.clear()
	if not short:
		var a := from - d3 * 4.6 + Vector3(-d3.z, 0.0, d3.x) * 0.7 + Vector3.UP * 1.8
		_rp_cams.append(_clear_of_trees(from + Vector3.UP * 1.2, a, 1.6))
	var back := clampf(span * 0.12, 2.2, 18.0)
	# A ball that ran on past the cup must not roll into the camera.
	back = maxf(back, (end - to).dot(de) + 2.5)
	var side := clampf(span * 0.08, 0.5, 12.0)
	var up := clampf(span * 0.025, 0.7, 5.0)
	var b := to + de * back + r3 * side + Vector3.UP * up
	_rp_cams.append(_clear_of_trees(to + Vector3.UP * 0.6, b, 1.2))
	_rp_cam = 0
	return _rp_cams.size()


## Cuts to replay camera `i` (no move between them, like a TV cut).
func replay_cut(i: int) -> void:
	_rp_cam = clampi(i, 0, _rp_cams.size() - 1)
	snap()
	_rp_fov = clampf(rad_to_deg(2.0 * atan(32.0 / maxf(global_position.distance_to(ball), 1.0))), 16.0, BASE_FOV)


func start_flyover(points: Array[Vector3], looks: Array[Vector3], dur: float) -> void:
	mode = Mode.FLYOVER
	fly_points = points
	fly_looks = looks
	fly_t = 0.0
	fly_len = dur
	snap()


func flyover_done() -> bool:
	return fly_t >= fly_len


## Round 59: photo mode moves the camera itself; the rig keeps still.
var frozen := false


func set_frozen(on: bool) -> void:
	frozen = on


func _process(dt: float) -> void:
	if frozen:
		return
	_update_targets(dt)
	# Round 11: keep the target itself above the ground, so the spring eases
	# the camera up over a rise instead of the hard clamp below shoving it
	# up a little every frame (a visible shudder when chasing a low ball or
	# one going into water).
	if terrain != null and mode != Mode.ORBIT:
		var gmin := terrain.height(target_pos.x, target_pos.z) + (0.6 if mode == Mode.AIM or mode == Mode.REPLAY else 1.6)
		if mode == Mode.LIE:
			gmin = terrain.height(target_pos.x, target_pos.z) + 0.12     # round 55: down at the ball
		target_pos.y = maxf(target_pos.y, gmin)
		if water_y > -1e5:
			target_pos.y = maxf(target_pos.y, water_y + 1.6)
			target_look.y = maxf(target_look.y, water_y - 0.2)
	# A long frame (a hitch) shouldn't throw the camera: cap the step.
	var h := minf(dt, 0.05)
	if _glide_t >= 0.0 and mode != Mode.AIM:
		_glide_t = -1.0
	var gliding_now := _glide_t >= 0.0
	if _glide_t >= 0.0:
		# The glide follows the clock exactly (it is a fixed path, so a
		# long frame can't throw it); a tighter cap made slow laptop frames
		# lag and then catch up, a small stutter in the sweep.
		_glide_step(minf(dt, 0.12))
	else:
		var r := _damp(global_position, target_pos, _pos_vel, 1.0 / follow_speed, h)
		global_position = r[0]
		_pos_vel = r[1]
		r = _damp(look, target_look, _look_vel, 1.0 / (follow_speed * 1.6), h)
		look = r[0]
		_look_vel = r[1]
	_keep_above_ground()
	# Round 12: on the way to a clear spot the camera could still pass
	# through a tree's leaves; keep it on the near side of them.
	if gliding_now and _anchor != Vector3.INF:
		# Round 15: during the glide into the stance the way round can
		# cross a tree. Pulling the camera clear in one frame and letting
		# go the next made it jump back and forth (the shake); ease in and
		# out of the pull instead.
		var want := _clear_of_trees(_anchor, global_position, 1.6) - global_position
		# Round 16: take the pull up faster than it is let go, so the ease
		# can't trail the camera into the leaves; letting go stays gentle.
		var rate := 20.0 if want.length() > _g_off.length() else 9.0
		_g_off = _g_off.lerp(want, 1.0 - exp(-h * rate))
		global_position += _g_off
		# Still in the leaves (a long frame): stop at the near side.
		if world != null and is_instance_valid(world) and not world.tree_hit(global_position).is_empty():
			var cp := _clear_of_trees(_anchor, global_position, 1.6)
			_g_off += cp - global_position
			global_position = cp
		_keep_above_ground()
	elif (mode == Mode.AIM or mode == Mode.FLIGHT or mode == Mode.ORBIT or mode == Mode.DRIVE) and _anchor != Vector3.INF:
		# Round 34: the slow circle at the end of a hole or round too: the
		# spring could carry it into a crown between two cleared targets.
		var cp := _clear_of_trees(_anchor, global_position, 3.0 if mode == Mode.ORBIT else 1.6)
		if cp != global_position and mode == Mode.ORBIT:
			global_position = global_position.lerp(cp, 1.0 - exp(-h * 12.0))
		elif cp != global_position:
			global_position = cp
			_pos_vel *= 0.5
	# Round 26: in a replay the fixed camera zooms in as the ball goes
	# away from it, the way a broadcast camera does, so the ball never
	# shrinks to a dot; it eases back out as the ball comes closer.
	var base := BASE_FOV
	if mode == Mode.REPLAY:
		var d := global_position.distance_to(ball)
		var want := clampf(rad_to_deg(2.0 * atan(32.0 / maxf(d, 1.0))), 16.0, BASE_FOV)
		_rp_fov = lerpf(_rp_fov, want, 1.0 - exp(-h * 2.5))
		base = _rp_fov
	else:
		_rp_fov = BASE_FOV
	if _kick > 0.0005:
		_kick *= exp(-h * 5.0)
		fov = base + 2.2 * _kick
	elif fov != base:
		_kick = 0.0
		fov = base
	_look()


## Critically damped spring toward `target` (the usual smooth-damp form).
## Returns [new position, new velocity]. `t` is roughly the time to settle.
static func _damp(cur: Vector3, target: Vector3, vel: Vector3, t: float, dt: float) -> Array:
	t = maxf(t, 0.0001)
	var omega := 2.0 / t
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - target
	var tmp := (vel + omega * change) * dt
	var nvel := (vel - omega * tmp) * e
	var npos := target + (change + tmp) * e
	return [npos, nvel]


func _look() -> void:
	if global_position.distance_to(look) > 0.01:
		look_at(look, Vector3.UP)


func _keep_above_ground() -> void:
	if terrain == null:
		return
	var g := terrain.height(global_position.x, global_position.z)
	var min_h := 0.6 if mode == Mode.AIM or mode == Mode.REPLAY else 1.2
	if mode == Mode.LIE:
		min_h = 0.12
	if global_position.y < g + min_h:
		global_position.y = g + min_h
		_pos_vel.y = maxf(_pos_vel.y, 0.0)


func _update_targets(dt: float) -> void:
	var d3 := Vector3(aim_dir.x, 0.0, aim_dir.y)
	_anchor = Vector3.INF
	match mode:
		Mode.AIM:
			follow_speed = 5.0
			# Behind the ball and a little to the right, so the golfer
			# (who stands on the left of the line) doesn't block the view.
			var r3 := Vector3(-d3.z, 0.0, d3.x)
			if putting:
				target_pos = ball - d3 * 3.4 + r3 * 0.55 + Vector3.UP * 1.45
				target_look = ball + d3 * 5.0
			else:
				target_pos = ball - d3 * 5.6 + r3 * 0.9 + Vector3.UP * 1.95
				target_look = ball + d3 * 30.0 + Vector3.UP * 2.5
			# Round 12: with the ball beside a tree the spot behind the
			# golfer could be inside its leaves or trunk, so the view was
			# a wall of foliage. Come in along the line until it's clear.
			_anchor = ball + Vector3.UP * 1.2
			target_pos = _clear_of_trees(_anchor, target_pos, 1.6)
		Mode.LANDING:
			follow_speed = 3.0
			target_pos = landing - d3 * 22.0 + Vector3.UP * 14.0
			target_look = landing
		Mode.LIE:
			# Round 55: down at the ball from the side away from the golfer,
			# low enough to see how it's sitting.
			follow_speed = 4.0
			var rl := Vector3(-d3.z, 0.0, d3.x)
			target_pos = ball + rl * 0.95 + d3 * 0.25 + Vector3.UP * 0.16
			target_look = ball - rl * 0.15 + Vector3.UP * 0.03
		Mode.FLIGHT:
			flight_t += dt
			var hv := Vector3(ball_vel.x, 0.0, ball_vel.z)
			if hv.length() > 1.0:
				chase_dir = chase_dir.lerp(hv.normalized(), 1.0 - exp(-dt * 1.5)).normalized()
			var speed := ball_vel.length()
			var back := 7.0 + clampf(speed * 0.12, 0.0, 6.0)
			var up := 2.2 + clampf(speed * 0.03, 0.0, 2.0)
			if putting:
				back = 2.8
				up = 1.0
			target_pos = ball - chase_dir * back + Vector3.UP * up
			target_look = ball + chase_dir * (2.0 if putting else 6.0)
			_anchor = ball + Vector3.UP * 0.5
			target_pos = _clear_of_trees(_anchor, target_pos, 2.0)
			# Start close behind the golfer, then let the camera catch up.
			# Round 11: it used to lurch off, ease for a few frames, then
			# speed up again; now it holds a beat on the strike and eases
			# into the chase in one smooth build-up.
			follow_speed = lerpf(0.8, 3.2, smoothstep(0.1, 1.2, flight_t)) if not putting else 4.0
		Mode.HOLED:
			follow_speed = 1.5
			target_pos = ball - chase_dir * 2.2 + Vector3.UP * 0.9
			target_look = ball
			# Round 12: after a short putt the golfer is still standing by
			# the hole, and the camera behind the ball ended up in their
			# back (a screen full of shirt). Look back from beyond the cup
			# instead, with the golfer in the picture.
			var near := Vector2(shot_start.x - ball.x, shot_start.z - ball.z).length()
			if near < 6.0:
				target_pos = ball + chase_dir * 2.8 + Vector3.UP * 1.2
				target_look = ball + Vector3.UP * 0.35
		Mode.REPLAY:
			if not _rp_cams.is_empty():
				target_pos = _rp_cams[_rp_cam]
			target_look = ball
			follow_speed = 7.0
		Mode.DRIVE:
			var f := cart_xf.basis.z
			f.y = 0.0
			f = f.normalized() if f.length() > 0.01 else Vector3(0, 0, 1)
			if _drive_dir == Vector3.ZERO:
				_drive_dir = f
			_drive_dir = _drive_dir.slerp(f, 1.0 - exp(-dt * 2.4)).normalized()
			var o := cart_xf.origin
			var back := 5.4 + clampf(absf(cart_speed) * 0.25, 0.0, 1.6)
			target_pos = o - _drive_dir * back + Vector3.UP * 2.35
			target_look = o + _drive_dir * 7.0 + Vector3.UP * 0.9
			_anchor = o + Vector3.UP * 1.4
			target_pos = _clear_of_trees(_anchor, target_pos, 1.8)
			follow_speed = 5.0
		Mode.FLYOVER:
			fly_t += dt
			var u := clampf(fly_t / fly_len, 0.0, 1.0)
			u = u * u * (3.0 - 2.0 * u)
			target_pos = _sample(fly_points, u)
			target_look = _sample(fly_looks, u)
			follow_speed = 6.0
		Mode.ORBIT:
			orbit_a += dt * orbit_speed
			target_pos = orbit_center + Vector3(cos(orbit_a) * orbit_r, orbit_h, sin(orbit_a) * orbit_r)
			target_look = orbit_center + Vector3(0, orbit_look_h, 0)
			if orbit_look_side != 0.0:
				# Right of the camera, looking at the centre, is (-dz, 0, dx).
				var right := Vector3(sin(orbit_a), 0.0, -cos(orbit_a))
				target_look -= right * orbit_look_side
			# Round 12: the slow circle round the green at the end of a
			# hole or round could pass through a tree's leaves.
			_anchor = orbit_center + Vector3(0, orbit_look_h, 0)
			# Round 34: a tree in the way lifts the circle over it (a crane
			# move) rather than pulling the camera in through the leaves.
			var lifted := target_pos
			for k in 12:
				if _clear_of_trees(_anchor, lifted, 3.0) == lifted:
					break
				lifted.y += 2.0
			target_pos = _clear_of_trees(_anchor, lifted, 3.0)
			follow_speed = 2.0


## The first spot on the way from `from` to `to` that is inside a tree
## (trunk or crown), backed off a little; `to` itself if the way is clear.
## Never closer than `min_d` to `from`.
func _clear_of_trees(from: Vector3, to: Vector3, min_d: float) -> Vector3:
	if world == null or not is_instance_valid(world):
		return to
	var seg := to - from
	var L := seg.length()
	if L < min_d:
		return to
	if not world.tree_hit(from).is_empty():
		# Round 35: the point the camera keeps its view to is itself in a
		# tree (a ball resting against a trunk or under a low crown). Start
		# the check from the first clear spot on the way out to the camera,
		# so the camera still stops short of the leaves.
		var dir := seg / L
		var moved := false
		for k in range(1, 7):
			var q := from + dir * (0.25 * k)
			if world.tree_hit(q).is_empty():
				from = q
				seg = to - from
				L = seg.length()
				moved = true
				break
		if not moved or L < 0.5:
			return to
	var steps := int(ceil(L / 0.5))
	for i in range(1, steps + 1):
		var u := float(i) / steps
		var p := from + seg * u
		# A little margin around the camera, so the near plane stays clear.
		if not world.tree_hit(p).is_empty() or not world.tree_hit(p + seg.normalized() * 0.4).is_empty():
			var d := maxf(L * u - 0.6, min_d)
			return from + seg / L * d
	return to


## Smooth curve through the points (Catmull-Rom), u from 0 to 1.
func _sample(pts: Array[Vector3], u: float) -> Vector3:
	if pts.size() == 1:
		return pts[0]
	var f := u * (pts.size() - 1)
	var i := clampi(int(f), 0, pts.size() - 2)
	var t := f - i
	var p0 := pts[maxi(i - 1, 0)]
	var p1 := pts[i]
	var p2 := pts[i + 1]
	var p3 := pts[mini(i + 2, pts.size() - 1)]
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


## Round 66: follow the golf cart (Free roam).
func start_drive(xf: Transform3D, speed: float) -> void:
	cart_xf = xf
	cart_speed = speed
	_drive_dir = Vector3.ZERO
	mode = Mode.DRIVE
