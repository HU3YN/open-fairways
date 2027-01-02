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
## Round 115: the flight is directed like a broadcast (see plan_shot): a
## chase that holds a high ball against the sky, then a cut to a camera by
## where the ball will come down so you see it land, bounce and check up; a
## low camera at the green for a chip that runs up near the hole; a low
## camera behind a putt that stops short of the cup and watches it drop.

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

# Round 77: the lens. Like a TV broadcast, the aim view of a long shot is
# wide; for an approach or a putt the camera stands further back with a
# longer lens, so the golfer is framed the same but the green and flag
# behind are drawn bigger and closer (the compressed look of TV golf). In
# the flight the camera zooms in as the ball gets away from it and eases
# back out as the chase catches up. The lens always eases, never jumps.
const FOV_APPROACH := 43.0   # 90 m or closer to the pin
const FOV_PUTT := 38.0
const LENS_NEAR := 90.0      # metres from the pin
const LENS_FAR := 175.0      # this far or more: the wide lens
const FOV_FLIGHT_MIN := 34.0
var pin2 := Vector2.INF       # the hole's pin (set by the game)
var solid := Callable()       # (p, carts) -> true inside the clubhouse or (carts) a parked cart (Free roam)
var crowd_ok := Callable()    # round 115: (p) -> true where a camera may stand clear of the gallery (championships)
var _lens := BASE_FOV         # the lens now (before the impact punch)
var _lens_vel := 0.0
var _lens_target := BASE_FOV
var _g_lens := BASE_FOV       # the lens where the glide started
var _step_h := 0.0            # this frame's time step (large for a snap: no limit)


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

# Round 115: the shot director (set by plan_shot when the ball is struck).
enum View { CHASE, LANDING, GREENSIDE, BEHIND }
var ball_t := 0.0             # seconds since the strike in game time (set by the game each frame)
var drama := 0.0              # 0..1 how far into the putt slow motion the game is
var cut_count := 0            # one more at every deliberate cut (snap), for the tests
var _fl_view := View.CHASE
var _plan_kind := 0           # 0 none, 1 landing camera, 2 green-side camera
var _plan_cam := Vector3.INF  # where the landing / green-side camera stands
var _plan_carry := Vector3.ZERO
var _plan_t := 0.0            # seconds from the strike to the first landing
var _plan_lead := 1.0         # cut this long before the landing
var _plan_half := 9.0         # metres from the middle to the top of the picture at the ball
var _plan_pin := Vector3.INF
var _cut_now := false
var _putt_hold := Vector3.INF # a putt's camera stops here short of the cup
var _last_mode := -1
var _holed_t := 0.0
var _holed_at := Vector3.INF  # the cup view chosen as the ball dropped (INF: the usual)
var _holed_look := Vector3.ZERO
var _holed_cut := false       # that view is cut to, after a beat
var _in_snap := false
# Round 119: how long the landing camera has watched, and the line the
# camera behind the ball looks along once the ball has slowed (see _want_behind).
var _view_t := 0.0
var _behind_dir := Vector3.FORWARD
const BEHIND_MIN_T := 1.3      # the landing camera holds at least this long (the bounce)
const BEHIND_SPEED := 4.0      # m/s: rolling slower than this, back behind the ball
const BEHIND_BACK := 6.5
const BEHIND_UP := 2.4

# Round 90: the reaction shot after a long holed ball (game.gd cuts to it
# with snap()): framed from in front of the golfer and toward the hole, so
# his celebration is seen. INF = none.
var react_at := Vector3.INF
var react_dir := Vector3.FORWARD

# Flyover
var fly_points: Array[Vector3] = []
var fly_looks: Array[Vector3] = []
var fly_t := 0.0
var fly_len := 5.5
var fly_cut := -1              # round 105: first point after a cut (-1: none)
var fly_cut_t := 0.0           # seconds before that cut
var fly_cum := PackedFloat32Array()
var _fly_cut_pending := false
var _fly_snap := false

# Drive (round 66): where the cart is and how fast it goes (m/s, negative
# in reverse); the camera sits behind and above, a little further back at
# speed, and swings round slowly so steering doesn't whip the view.
var cart_xf := Transform3D()
var ride_view := false      # round 111: the ride-to-the-ball view (see Mode.DRIVE)
var crowd_at := Callable()   # round 117: (p) -> true where the gallery stands (championships)
var _ride_lift := 0.0
var _ride_fresh := false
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
	cut_count += 1
	_glide_t = -1.0
	_in_snap = true
	_update_targets(0.0)
	_in_snap = false
	global_position = target_pos
	look = target_look
	_pos_vel = Vector3.ZERO
	_look_vel = Vector3.ZERO
	_step_h = 10.0
	_keep_out()
	_lens = _lens_target
	_lens_vel = 0.0
	if not frozen:
		fov = _lens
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
# Round 103: Space hurries the rest of a glide. The clock runs faster,
# eased up to speed over a few frames so the move quickens rather than jumps.
var _glide_rate := 1.0
var _glide_rate_to := 1.0
const GLIDE_RATE_EASE := 22.0     # 1/s: about 0.1 s to come up to speed


## Round 103: makes the rest of the glide take about `sec` seconds (a
## glide already that close to the end is left alone). Returns about how
## long is left after the call.
func hurry_glide(sec: float) -> float:
	if _glide_t < 0.0:
		return 0.0
	var left := (_glide_len - _glide_t) / _glide_rate
	if left <= sec:
		return left
	_glide_rate_to = maxf(_glide_rate_to, (_glide_len - _glide_t) / sec)
	return sec + 1.0 / GLIDE_RATE_EASE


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
	_glide_rate = 1.0
	_glide_rate_to = 1.0
	_g_pos = global_position
	_g_look = look
	_g_lens = _lens
	_g_off = Vector3.ZERO
	_pos_vel = Vector3.ZERO
	_look_vel = Vector3.ZERO
	return _glide_len


## Round 71: about how long glide_to_aim() would take from here to the aim
## view of a ball at p_ball (for planning the golfer's walk up to it).
func glide_estimate(p_ball: Vector3, p_dir: Vector2, p_putting: bool) -> float:
	var tp: Vector3 = _aim_spot(p_ball, p_dir, p_putting)[0]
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
	var gp := _glide_path(_glide_t)
	global_position = gp[0]
	var e: float = gp[1]
	var dy: float = gp[2]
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
	_lens = lerpf(_g_lens, _lens_target, e)
	_lens_vel = 0.0
	if u >= 1.0:
		# (Here the path is exactly at target_pos and target_look.) The
		# spring takes over from the same spot, so any pull clear of a
		# tree that is still easing out carries on smoothly.
		_glide_t = -1.0


## Round 77: where the glide puts the camera at time t (before any pull
## clear of a tree): [position, eased progress, turn].
func _glide_path(t: float) -> Array:
	var u := clampf(t / _glide_len, 0.0, 1.0)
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
	return [ball + Vector3(sin(yaw) * r, y, cos(yaw) * r), e, dy]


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
	ball_t = 0.0
	drama = 0.0
	_fl_view = View.CHASE
	_view_t = 0.0
	_plan_kind = 0
	_plan_pin = Vector3.INF
	_putt_hold = Vector3.INF
	_holed_at = Vector3.INF


## Round 115: plans the live cameras for a shot just struck from `from`
## along `dir` with ShotMaker params `sp` (the same ball the game launched):
## flies it once without trees to see where it should land and stop. Call
## after start_flight.
func plan_from_launch(p_world: HoleWorld, from: Vector3, dir: Vector2, sp: Dictionary, p_wind: Vector3, pin3: Vector3) -> void:
	_plan_pin = pin3
	if putting or float(sp.get("launch", 0.0)) < 1.0:
		return
	var r := BallPhysics.predict(p_world, from, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"], p_wind, 8.0)
	var pts: PackedVector3Array = r["points"]
	plan_shot(r["carry"], r["rest"], float(pts.size()) / 30.0, pin3)


## Round 115: where the ball should first land (`carry`, `t_carry` seconds
## after the strike) and come to rest. A full shot of 30 m or more gets a
## camera off to the side beyond where it stops, looking back up the line
## (on the same side as the camera behind the golfer, so the picture never
## crosses the line); a chip that should finish near the hole gets a low
## one just past the cup. Both are only used if they stand clear of trees,
## the clubhouse and water.
func plan_shot(carry: Vector3, rest: Vector3, t_carry: float, pin3: Vector3) -> void:
	_plan_kind = 0
	_plan_pin = pin3
	if putting or terrain == null:
		return
	var se := Vector3(carry.x - shot_start.x, 0.0, carry.z - shot_start.z)
	var span := se.length()
	if span < 6.0:
		return
	var de := se / span
	var r3 := Vector3(-de.z, 0.0, de.x)
	var run := (rest - carry).dot(de)
	var near_pin := pin3 != Vector3.INF and Vector2(rest.x - pin3.x, rest.z - pin3.z).length() < 9.0
	var kind := 0
	var cam_p := Vector3.ZERO
	var focus := Vector3.ZERO
	if span >= 30.0:
		kind = 1
		var back := clampf(span * 0.05, 3.0, 10.0) + maxf(run, 0.0) * 0.5
		var side := clampf(span * 0.16, 10.0, 34.0)
		focus = carry.lerp(rest, 0.5) if run > 0.0 else carry
		cam_p = carry + de * back + r3 * side
		cam_p.y = terrain.height(cam_p.x, cam_p.z) + clampf(span * 0.015, 1.8, 4.5)
		cam_p.y = maxf(cam_p.y, focus.y + 1.2)
		_plan_lead = clampf(0.9 + span / 220.0, 1.1, 1.9)
		_plan_half = clampf(span * 0.05, 5.0, 11.0)
	elif near_pin and span >= 8.0:
		kind = 2
		var past := clampf((rest - pin3).dot(de) + 1.2, 0.0, 3.0)
		focus = pin3
		cam_p = pin3 + de * past + r3 * 2.8
		cam_p.y = terrain.height(cam_p.x, cam_p.z) + 0.8
		_plan_lead = 0.35
		_plan_half = 2.6
	else:
		return
	# Clear of trees, the clubhouse and water; failing that the other side,
	# failing that no cut at all (the chase carries on).
	var anchor := focus + Vector3.UP * 1.0
	var ok := false
	for flip in [1.0, -1.0]:
		var q := cam_p
		if flip < 0.0:
			q = cam_p - r3 * 2.0 * (cam_p - carry).dot(r3)
			q.y = terrain.height(q.x, q.z) + (cam_p.y - terrain.height(cam_p.x, cam_p.z))
		if _spot_ok(anchor, q):
			cam_p = q
			ok = true
			break
	if not ok:
		return
	_plan_kind = kind
	_plan_cam = cam_p
	_plan_carry = carry
	_plan_t = t_carry


## Round 115: a camera spot the live director may use: out of the leaves
## with a clear view to `anchor` (no trees or rise of the ground between),
## not in the clubhouse or the gallery, not over water.
func _spot_ok(anchor: Vector3, q: Vector3) -> bool:
	if world != null and is_instance_valid(world):
		if not world.tree_hit(q).is_empty() or _clear_of_trees(anchor, q, 1.0) != q:
			return false
		if world.layout != null:
			var lay: HoleLayout = world.layout
			var g := terrain.height(q.x, q.z)
			if lay.water_level_at(Vector2(q.x, q.z), g) > -1e8:
				return false
	if terrain != null:
		# Nor with a rise of the ground between it and what it watches.
		for i in range(1, 10):
			var m := q.lerp(anchor, i / 10.0)
			if terrain.height(m.x, m.z) > m.y - 0.15:
				return false
	if solid.is_valid() and solid.call(q):
		return false
	if crowd_ok.is_valid() and not crowd_ok.call(q):
		return false
	return true


## Round 115: puts the camera (a cut) where the chase would have come to
## rest behind a ball at `p_ball` that travelled along `dir`, clear of trees,
## so the glide into the stance starts from there.
func place_behind(p_ball: Vector3, dir: Vector3) -> void:
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length() > 0.01 else Vector3(aim_dir.x, 0.0, aim_dir.y)
	var a := p_ball + Vector3.UP * 1.2
	var p := _clear_of_trees(a, p_ball - d * 7.5 + Vector3.UP * 2.6, 2.0)
	if world != null and is_instance_valid(world) and not world.tree_hit(p).is_empty():
		p = world.tree_push_out(p, 0.3, 1.2)
	if terrain != null:
		p.y = maxf(p.y, terrain.height(p.x, p.z) + 1.2)
	cut_count += 1
	_glide_t = -1.0
	global_position = p
	look = p_ball + d * 10.0 + Vector3.UP * 1.0
	_pos_vel = Vector3.ZERO
	_look_vel = Vector3.ZERO
	_fl_view = View.CHASE
	_lens = BASE_FOV
	_lens_vel = 0.0
	if not frozen:
		fov = _lens
	_look()


## Round 115: the flight is being watched from the landing or green-side
## camera (it looks back up the line, so the move to the next shot is a cut).
## Round 119: not once it is back behind the ball (that glides into the stance).
func in_shot_view() -> bool:
	return mode == Mode.FLIGHT and _fl_view != View.CHASE and _fl_view != View.BEHIND


## Round 26: a replay is shown from fixed cameras, the way a broadcast
## does: one behind the player down the line (long shots), then a cut to one
## beyond where the ball ends up, looking back as it comes in. Short shots and
## putts use only the second. Each camera stays put and turns to follow the ball.
var _rp_cams: Array[Vector3] = []
var _rp_drift: Array[Vector3] = []     # round 89: where each camera eases to (a jib or a truck)
var _rp_age := 0.0                     # seconds on the current replay camera
const RP_DRIFT_T := 5.0                # seconds the move takes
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
	# Round 89: each camera moves a little while it is on air, the way a
	# broadcast crew's do: the one behind the player cranes up, the one at
	# the far end trucks slowly sideways. Only where the path is clear of
	# trees (checked once, here); otherwise it holds still as before.
	_rp_drift.clear()
	for i in _rp_cams.size():
		var c := _rp_cams[i]
		var mv := Vector3.UP * 0.8
		if i == _rp_cams.size() - 1:
			var look_at := to - c
			look_at.y = 0.0
			var lat := Vector3(-look_at.z, 0.0, look_at.x).normalized() if look_at.length() > 0.5 else r3
			mv = lat * clampf(span * 0.02, 0.8, 2.4) + Vector3.UP * 0.25
			# Further out to the side it sits on, so the ball's run reads
			# across the frame (never in toward the line of play).
			if lat.dot(r3) < 0.0:
				mv = Vector3(-mv.x, mv.y, -mv.z)
		var ok := world == null or not is_instance_valid(world) or (world.tree_hit(c + mv).is_empty() and _clear_of_trees(c, c + mv, 0.5).distance_to(c + mv) < 0.05)
		_rp_drift.append(mv if ok else Vector3.ZERO)
	_rp_cam = 0
	_rp_age = 0.0
	return _rp_cams.size()


## Cuts to replay camera `i` (no move between them, like a TV cut).
func replay_cut(i: int) -> void:
	_rp_cam = clampi(i, 0, _rp_cams.size() - 1)
	_rp_age = 0.0
	snap()
	_rp_fov = clampf(rad_to_deg(2.0 * atan(32.0 / maxf(global_position.distance_to(ball), 1.0))), 16.0, BASE_FOV)


func start_flyover(points: Array[Vector3], looks: Array[Vector3], dur: float, cut: int = -1, cut_t: float = 0.0) -> void:
	mode = Mode.FLYOVER
	fly_points = points
	fly_looks = looks
	fly_t = 0.0
	fly_len = dur
	fly_cut = cut if cut > 0 and cut < points.size() - 1 else -1
	fly_cut_t = cut_t if fly_cut > 0 else 0.0
	_fly_cut_pending = fly_cut > 0
	# Round 105: distance along the path to each point, so the camera moves
	# at an eased, steady speed however unevenly the points are spaced.
	fly_cum = PackedFloat32Array()
	var c0 := maxi(fly_cut, 0)
	var acc := 0.0
	for i in range(c0, points.size()):
		if i > c0:
			acc += points[i].distance_to(points[i - 1])
		fly_cum.append(acc)
	snap()


## Round 105: the flyover before a hole, planned so it never swings back
## and forth. It used to fly from beyond the green back to the tee facing
## the tee, then turn right round over the golfer (and in a championship
## round swing out to face him and back again): the turns the player saw
## as the camera flipping about. Now it is one pull-back: it opens short of
## the green looking at the flag, then draws back along the hole (a
## smoothed line through the doglegs, so no corners), rising over the
## middle, facing down the hole, its heading turning steadily one way from
## the flag to the aim line, and settles
## exactly into the aim view behind the golfer, so the hand-over is seamless.
## A championship round opens on the low face-on look at the golfer first
## and cuts (a broadcast cut, not a swing) to the green.
## Returns [camera points, look points, seconds, index of the first point
## after the cut (-1: none), seconds before the cut].
func flyover_plan(layout: HoleLayout, ball_pos: Vector3, p_aim: Vector2, champ: bool) -> Array:
	var spot := _aim_spot(ball_pos, p_aim, false)
	var end_p: Vector3 = spot[0]
	var end_look: Vector3 = spot[1]
	var pin := _g3(layout.pin)
	var L: float = layout.route_cum[layout.route_cum.size() - 1]
	var pts: Array[Vector3] = []
	var looks: Array[Vector3] = []
	var cut := -1
	var cut_t := 0.0
	var dur := 5.0
	if champ:
		# Broadcast touch: a low, face-on look at the golfer on the tee,
		# drifting a little, before the cut to the green.
		var d3 := Vector3(p_aim.x, 0, p_aim.y)
		var r3 := Vector3(-d3.z, 0.0, d3.x)
		var lk := ball_pos - r3 * 0.7 + Vector3.UP * 1.05
		pts.append(ball_pos + r3 * 3.4 + d3 * 3.2 + Vector3.UP * 1.25)
		pts.append(ball_pos + r3 * 3.9 + d3 * 2.7 + Vector3.UP * 1.4)
		looks.append(lk)
		looks.append(lk + Vector3.UP * 0.05)
		cut = 2
		cut_t = 1.8
		dur = 7.0
	# Along the hole: from short of the green back to the tee.
	var s0 := maxf(L - clampf(L * 0.12, 28.0, 45.0), L * 0.6)
	var n := 36
	var hor: Array[Vector2] = []
	for k in n + 1:
		var sk := s0 * (1.0 - float(k) / n)
		# The route bends at its corners: average it over about 70 m so
		# the path (and the heading) turns gradually.
		var w := minf(35.0, minf(sk, L - sk) + 8.0)
		var acc := Vector2.ZERO
		for j in 7:
			acc += layout.route_point(clampf(sk + w * (j / 3.0 - 1.0), 0.0, L))
		hor.append(acc / 7.0)
	# The last stretch: from over the ball to the aim spot behind him.
	var e2 := Vector2(end_p.x, end_p.z)
	var b2 := Vector2(ball_pos.x, ball_pos.z)
	var last := hor[hor.size() - 1]
	hor[hor.size() - 1] = last.lerp(b2, 0.5)
	for k in 3:
		hor.append(b2.lerp(e2, (k + 1) / 3.0))
	# Heights: low over the green, high over the middle, down behind the
	# golfer; never closer than 9 m to the ground under the middle of it.
	var cum := PackedFloat32Array([0.0])
	for k in range(1, hor.size()):
		cum.append(cum[k - 1] + hor[k].distance_to(hor[k - 1]))
	var tot_len := cum[cum.size() - 1]
	var hs := PackedFloat32Array()
	var m := hor.size()
	for k in m:
		var q := cum[k] / maxf(tot_len, 1.0)
		var base := lerpf(pin.y + 17.0, ball_pos.y + 5.5, q) + 30.0 * pow(sin(PI * q), 1.3)
		if k >= m - 4:
			# Over the ball and down to the aim spot.
			var a := float(k - (m - 4)) / 3.0
			base = lerpf(ball_pos.y + 5.5, end_p.y, a * a * (3.0 - 2.0 * a))
		elif k > 0:
			var g := 0.0
			for j in 5:
				var t := hor[k].lerp(hor[mini(k + 1, m - 1)], j / 4.0)
				g = maxf(g, terrain.height(t.x, t.y))
			base = maxf(base, g + 9.0)
		hs.append(base)
	# Smooth the heights (the ends stay put).
	for _it in 3:
		var hs2 := hs.duplicate()
		for k in range(1, m - 4):
			hs2[k] = maxf(hs[k], (hs[k - 1] + hs[k] * 2.0 + hs[k + 1]) * 0.25)
		hs = hs2
	# Its heading turns steadily, one way, from facing the flag to facing
	# down the aim line; how far it looks and how far down eases from the
	# flag to the aim view's look point over the last part.
	var h0 := atan2(pin.x - hor[0].x, pin.z - hor[0].y)
	var h1 := atan2(end_look.x - end_p.x, end_look.z - end_p.z)
	var dh := wrapf(h1 - h0, -PI, PI)
	var end_d := Vector2(end_look.x - end_p.x, end_look.z - end_p.z).length()
	for k in m:
		var cp := Vector3(hor[k].x, hs[k], hor[k].y)
		pts.append(cp)
		var q := cum[k] / maxf(tot_len, 1.0)
		var hd := h0 + dh * smoothstep(0.0, 1.0, q)
		var wl := smoothstep(0.62, 1.0, q)
		var dist := lerpf(maxf(hor[k].distance_to(layout.pin), 30.0), end_d, wl)
		var lk := cp + Vector3(sin(hd), 0.0, cos(hd)) * dist
		lk.y = lerpf(pin.y, end_look.y, wl)
		looks.append(lk)
	pts[pts.size() - 1] = end_p
	looks[looks.size() - 1] = end_look
	return [pts, looks, dur, cut, cut_t]


func _g3(p: Vector2) -> Vector3:
	return Vector3(p.x, terrain.height(p.x, p.y), p.y)


func flyover_done() -> bool:
	return fly_t >= fly_len


## Round 59: photo mode moves the camera itself; the rig keeps still.
var frozen := false


func set_frozen(on: bool) -> void:
	frozen = on


## Round 116: a film camera's depth of field on High (1) and Ultra (2) on a
## gaming card (set by the game; 0 elsewhere: never used). Only in the shot
## replays, where the long lens keeps the ball sharp while the ground in
## front and the land far behind soften, and in the hole flyover, where the
## far hills and sky behind the hole soften a touch. It eases in and out
## (no pop when the view cuts back to the player).
var cine_dof := 0
var _dof: CameraAttributesPractical
var _dof_k := 0.0


func _update_dof(dt: float) -> void:
	var want := 1.0 if mode == Mode.REPLAY or mode == Mode.FLYOVER else 0.0
	_dof_k = move_toward(_dof_k, want, dt * 1.6)
	if _dof_k <= 0.0:
		if attributes != null:
			attributes = null
		return
	if _dof == null:
		_dof = CameraAttributesPractical.new()
		_dof.dof_blur_far_enabled = true
	var amount := (0.05 if cine_dof >= 2 else 0.04) * smoothstep(0.0, 1.0, _dof_k)
	if mode == Mode.REPLAY:
		var d := maxf(global_position.distance_to(ball), 1.0)
		_dof.dof_blur_far_distance = d + maxf(8.0, d * 0.6)
		_dof.dof_blur_far_transition = maxf(25.0, d * 1.5)
		# The ground between the lens and a ball well away from it.
		_dof.dof_blur_near_enabled = d > 8.0
		_dof.dof_blur_near_distance = d * 0.4
		_dof.dof_blur_near_transition = d * 0.3
	elif mode == Mode.FLYOVER:
		var f := global_position.distance_to(look)
		_dof.dof_blur_far_distance = f + 160.0
		_dof.dof_blur_far_transition = 450.0
		_dof.dof_blur_near_enabled = false
		amount *= 0.7
	_dof.dof_blur_amount = amount
	if attributes != _dof:
		attributes = _dof


func _process(dt: float) -> void:
	if frozen:
		return
	_update_targets(dt)
	if _cut_now:
		# Round 115: the cut to the landing or green-side camera, or to the cup.
		_cut_now = false
		_fly_snap = false
		cut_count += 1
		global_position = target_pos
		look = target_look
		_pos_vel = Vector3.ZERO
		_look_vel = Vector3.ZERO
		_lens = _lens_target
		_lens_vel = 0.0
	if _fly_snap:
		# Round 105: the cut in a championship flyover is a cut.
		_fly_snap = false
		cut_count += 1
		global_position = target_pos
		look = target_look
		_pos_vel = Vector3.ZERO
		_look_vel = Vector3.ZERO
	# Round 11: keep the target itself above the ground, so the spring eases
	# the camera up over a rise instead of the hard clamp below shoving it
	# up a little every frame (a visible shudder when chasing a low ball or
	# one going into water).
	if terrain != null and mode != Mode.ORBIT:
		var gmin := terrain.height(target_pos.x, target_pos.z) + (0.6 if mode == Mode.AIM or mode == Mode.REPLAY else 1.6)
		if _low_ok():
			gmin = terrain.height(target_pos.x, target_pos.z) + 0.45     # round 115: the low putt and chip cameras
		if mode == Mode.LIE:
			gmin = terrain.height(target_pos.x, target_pos.z) + 0.12     # round 55: down at the ball
		target_pos.y = maxf(target_pos.y, gmin)
		if water_y > -1e5:
			target_pos.y = maxf(target_pos.y, water_y + 1.6)
			target_look.y = maxf(target_look.y, water_y - 0.2)
	# A long frame (a hitch) shouldn't throw the camera: cap the step.
	var h := minf(dt, 0.05)
	_step_h = h
	if _glide_t >= 0.0 and mode != Mode.AIM:
		_glide_t = -1.0
	var gliding_now := _glide_t >= 0.0
	if _glide_t >= 0.0:
		# The glide follows the clock exactly (it is a fixed path, so a
		# long frame can't throw it); a tighter cap made slow laptop frames
		# lag and then catch up, a small stutter in the sweep.
		if _glide_rate_to > _glide_rate:
			_glide_rate = lerpf(_glide_rate, _glide_rate_to, 1.0 - exp(-minf(dt, 0.12) * GLIDE_RATE_EASE))
		_glide_step(minf(dt, 0.12) * _glide_rate)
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
		# Round 77: look a third of a second along the path too, and start
		# easing in early for a tree that is about to cross the view, so the
		# pull no longer has to jump a metre or two in a frame or two.
		if _glide_t >= 0.0:
			var ahead: Vector3 = _glide_path(_glide_t + 0.33 * _glide_rate)[0]
			var pre := _clear_of_trees(_anchor, ahead, 1.6) - ahead
			if pre.length() > want.length() + 0.05:
				want = pre
				rate = 9.0
		_g_off = _g_off.lerp(want, 1.0 - exp(-h * rate))
		global_position += _g_off
		# Still in the leaves (a long frame): stop at the near side.
		if world != null and is_instance_valid(world) and not world.tree_hit(global_position).is_empty():
			var cp := _clear_of_trees(_anchor, global_position, 1.6)
			_g_off += cp - global_position
			global_position = cp
		# Round 77: the last word on where the camera may be (it used to
		# lift the camera off the ground here after the pull clear of the
		# tree, which could lift it straight into a low crown). Whatever it
		# moves is kept in the eased pull, so it lets go smoothly too.
		_g_off += _keep_out()
	elif (mode == Mode.AIM or mode == Mode.FLIGHT or mode == Mode.ORBIT or mode == Mode.DRIVE) and _anchor != Vector3.INF:
		# Round 34: the slow circle at the end of a hole or round too: the
		# spring could carry it into a crown between two cleared targets.
		var cp := _clear_of_trees(_anchor, global_position, 3.0 if mode == Mode.ORBIT else 1.6)
		if cp != global_position and mode != Mode.ORBIT and not world.tree_hit(cp).is_empty():
			# Round 77: the nearest it may come is still in the leaves (the
			# ball right by a crown): step out of them from there, the same
			# way every frame, so this and the last check below don't take
			# turns pulling the camera about.
			cp = world.tree_push_out(cp, 0.3, 0.6 if mode == Mode.AIM else 1.2)
		if cp != global_position and mode == Mode.ORBIT:
			global_position = global_position.lerp(cp, 1.0 - exp(-h * 12.0))
		elif cp != global_position:
			global_position = cp
			_pos_vel *= 0.5
		_keep_out()
	else:
		_keep_out()
	# Round 26: in a replay the fixed camera zooms in as the ball goes
	# away from it, the way a broadcast camera does, so the ball never
	# shrinks to a dot; it eases back out as the ball comes closer.
	if mode == Mode.REPLAY:
		var d := global_position.distance_to(ball)
		var want := clampf(rad_to_deg(2.0 * atan(32.0 / maxf(d, 1.0))), 16.0, BASE_FOV)
		_rp_fov = lerpf(_rp_fov, want, 1.0 - exp(-h * 2.5))
		_lens = _rp_fov
		_lens_vel = 0.0
	else:
		_rp_fov = BASE_FOV
		if not gliding_now:
			# Round 77: the lens eases on the same kind of spring as the
			# camera (a little slower), so a change of lens is a smooth zoom.
			var lr := _damp1(_lens, _lens_target, _lens_vel, 1.0 / (follow_speed * 0.8), h)
			_lens = lr.x
			_lens_vel = lr.y
	var base := _lens
	if _kick > 0.0005:
		_kick *= exp(-h * 5.0)
		fov = base + 2.2 * _kick
	elif fov != base:
		_kick = 0.0
		fov = base
	_look()
	if cine_dof > 0:
		_update_dof(dt)


## The same spring for one number. Returns (new value, new velocity).
static func _damp1(cur: float, target: float, vel: float, t: float, dt: float) -> Vector2:
	t = maxf(t, 0.0001)
	var omega := 2.0 / t
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - target
	var tmp := (vel + omega * change) * dt
	return Vector2(target + (change + tmp) * e, (vel - omega * tmp) * e)


## Round 77: the last word on where the camera may be: above the ground,
## out of any trunk or crown (the shortest way out, or over the top), and in
## Free roam out of the clubhouse and other carts. Returns how far it moved.
func _keep_out() -> Vector3:
	var p0 := global_position
	_keep_above_ground()
	if world != null and is_instance_valid(world):
		var min_h := 0.6 if mode == Mode.AIM or mode == Mode.REPLAY else 1.2
		if mode == Mode.LIE:
			min_h = 0.12
		elif _low_ok():
			min_h = 0.42
		var p := world.tree_push_out(global_position, 0.3, min_h)
		if p != global_position:
			# Out at a brisk but bounded speed: a small step out of the edge
			# of the leaves is made at once, a deep one over a few frames
			# rather than as a jump.
			var step := p - global_position
			var most := maxf(_step_h * 9.0, 0.12)
			if step.length() > most:
				step = step.normalized() * most
			global_position += step
			_keep_above_ground()
	if mode == Mode.DRIVE and solid.is_valid() and solid.call(global_position):
		var a := _anchor if _anchor != Vector3.INF else cart_xf.origin + Vector3.UP * 1.4
		var p := global_position
		for k in range(1, 11):
			var q := p.lerp(a, k / 10.0)
			if not solid.call(q):
				var step := q - p
				var most := maxf(_step_h * 9.0, 0.12)
				global_position = p + (step.normalized() * most if step.length() > most else step)
				break
		_keep_above_ground()
	return global_position - p0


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
	elif _low_ok():
		min_h = 0.42
	if global_position.y < g + min_h:
		global_position.y = g + min_h
		_pos_vel.y = maxf(_pos_vel.y, 0.0)


## Round 115: the putt's camera, the green-side one and the cup view may sit low.
func _low_ok() -> bool:
	return (mode == Mode.FLIGHT and (putting or _fl_view == View.GREENSIDE)) or (mode == Mode.HOLED and react_at == Vector3.INF)


## Round 77: the lens for the aim view of a ball at p_ball.
func _aim_lens(p_ball: Vector3, p_putting: bool) -> float:
	if p_putting:
		return FOV_PUTT
	if pin2 == Vector2.INF:
		return BASE_FOV
	var d := Vector2(p_ball.x - pin2.x, p_ball.z - pin2.y).length()
	return lerpf(FOV_APPROACH, BASE_FOV, smoothstep(LENS_NEAR, LENS_FAR, d))


## The aim view of a ball at p_ball aimed along p_dir: [camera spot, look
## point, lens]. Behind the ball and a little to the right, so the golfer
## (who stands on the left of the line) doesn't block the view. A longer
## lens stands further back along the line through the ball, so the
## golfer is framed just the same.
func _aim_spot(p_ball: Vector3, p_dir: Vector2, p_putting: bool) -> Array:
	var d3 := Vector3(p_dir.x, 0.0, p_dir.y)
	var r3 := Vector3(-d3.z, 0.0, d3.x)
	var pos := p_ball - d3 * 5.6 + r3 * 0.9 + Vector3.UP * 1.95
	var lk := p_ball + d3 * 30.0 + Vector3.UP * 2.5
	var focus := p_ball + Vector3.UP * 0.4
	if p_putting:
		pos = p_ball - d3 * 3.4 + r3 * 0.55 + Vector3.UP * 1.45
		lk = p_ball + d3 * 5.0
		focus = p_ball + Vector3.UP * 0.15
	var lens := _aim_lens(p_ball, p_putting)
	var t0 := tan(deg_to_rad(BASE_FOV * 0.5))
	var k := t0 / tan(deg_to_rad(lens * 0.5))
	var want := focus + (pos - focus) * k
	lk += want - pos
	if k > 1.001:
		# A longer lens also spreads everything out from the middle of the
		# picture, so turn the view a touch toward the ball: it then sits
		# where it did on the wide lens (as does the golfer beside it).
		var lv := lk - want
		var to_f := (focus - want).normalized()
		var th := to_f.angle_to(lv.normalized())
		if th > 0.001:
			var th2 := atan(tan(th) / k)
			lk = want + to_f.slerp(lv.normalized(), th2 / th) * lv.length()
	# Round 12: with the ball beside a tree the spot behind the golfer
	# could be inside its leaves or trunk, so the view was a wall of
	# foliage. Come in along the line until it's clear.
	var anchor := p_ball + Vector3.UP * 1.2
	var cp := _clear_of_trees(anchor, want, 1.6)
	if world != null and is_instance_valid(world) and not world.tree_hit(cp).is_empty():
		# Round 77: a crown right behind the ball (closer than the nearest
		# the camera may come): swing round the ball to the open side,
		# away from the golfer first, or failing that rise over it.
		var off := want - anchor
		var found := false
		for a in [0.5, -0.5, 1.0, -1.0, 1.5, -1.5, 2.0, -2.0]:
			var o2 := off.rotated(Vector3.UP, a)
			var q := _clear_of_trees(anchor, anchor + o2, 1.6)
			if world.tree_hit(q).is_empty() and q.distance_to(anchor) > 2.4:
				# Still look down the line, a little more at the ball the
				# further round it had to go, so the ball stays in the frame.
				lk = lk.lerp(p_ball + d3 * 6.0, clampf((absf(a) - 0.5) / 1.5, 0.0, 0.8))
				cp = q
				found = true
				break
		if not found:
			for up in [1.5, 3.0, 4.5]:
				var q := _clear_of_trees(anchor, want + Vector3.UP * up, 1.6)
				if world.tree_hit(q).is_empty():
					cp = q
					break
	if cp.distance_squared_to(want) > 0.0001:
		# Brought in closer by a tree: open the lens to match, so the
		# golfer doesn't fill the screen (never wider than the base lens).
		var kk := cp.distance_to(focus) / maxf(want.distance_to(focus), 0.01) * k
		lens = clampf(rad_to_deg(2.0 * atan(t0 / maxf(kk, 0.01))), lens, BASE_FOV)
	return [cp, lk, lens]


func _update_targets(dt: float) -> void:
	_update_targets_mode(dt)
	_last_mode = mode


func _update_targets_mode(dt: float) -> void:
	var d3 := Vector3(aim_dir.x, 0.0, aim_dir.y)
	_anchor = Vector3.INF
	_lens_target = BASE_FOV
	match mode:
		Mode.AIM:
			follow_speed = 5.0
			var spot := _aim_spot(ball, aim_dir, putting)
			target_pos = spot[0]
			target_look = spot[1]
			_lens_target = spot[2]
			_anchor = ball + Vector3.UP * 1.2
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
			if _fl_view == View.CHASE and _plan_kind != 0 and _want_cut():
				_fl_view = View.LANDING if _plan_kind == 1 else View.GREENSIDE
				_view_t = 0.0
				_cut_now = true
			if _fl_view == View.LANDING:
				_view_t += dt
				if _want_behind():
					# Round 119: the ball has landed, bounced and slowed: a
					# clean cut back to just behind it, looking on down the
					# line it travelled, the way the chase used to finish,
					# so you see where it ends up.
					_fl_view = View.BEHIND
					_behind_dir = Vector3(chase_dir.x, 0.0, chase_dir.z)
					_behind_dir = _behind_dir.normalized() if _behind_dir.length() > 0.01 else Vector3(aim_dir.x, 0.0, aim_dir.y)
					_behind_targets()
					_cut_now = true
					return
			if _fl_view == View.BEHIND:
				_behind_targets()
				return
			if _fl_view != View.CHASE:
				_shot_view_targets(dt)
				return
			var speed := ball_vel.length()
			var back := 7.0 + clampf(speed * 0.12, 0.0, 6.0)
			var up := 2.2 + clampf(speed * 0.03, 0.0, 2.0)
			if putting:
				back = 2.8
				up = 1.0
			target_pos = ball - chase_dir * back + Vector3.UP * up
			target_look = ball + chase_dir * (2.0 if putting else 6.0)
			if not putting and terrain != null:
				# Round 115: a high ball is held against the sky: the chase
				# stays lower than the ball and looks up at it, so it climbs
				# across the sky with the horizon low in the picture.
				var hb := ball.y - terrain.height(ball.x, ball.z)
				var k := smoothstep(3.0, 14.0, hb) * smoothstep(0.0, 0.6, flight_t)
				if k > 0.0:
					var gc := terrain.height(target_pos.x, target_pos.z)
					var low := maxf(gc + up + hb * 0.45, ball.y - hb * 0.6 + up)
					# Never more than about 10 degrees below the ball, so the
					# horizon stays in the bottom of the picture.
					var dh := Vector2(ball.x - target_pos.x, ball.z - target_pos.z).length()
					low = maxf(low, ball.y - dh * 0.18)
					target_pos.y = lerpf(target_pos.y, minf(target_pos.y, low), k)
			if putting:
				_putt_targets()
			_anchor = ball + Vector3.UP * 0.5
			target_pos = _clear_of_trees(_anchor, target_pos, 2.0)
			if putting:
				# Round 77: a putt keeps the long lens while it rolls.
				# Round 115: and draws in a touch as it slows toward the cup.
				_lens_target = FOV_PUTT - 7.0 * clampf(drama, 0.0, 1.0)
			else:
				# Round 77: zoom in as the ball gets away from the camera,
				# the way a broadcast camera holds a drive in the frame.
				var dz := global_position.distance_to(ball)
				_lens_target = clampf(rad_to_deg(2.0 * atan(13.0 / maxf(dz, 1.0))), FOV_FLIGHT_MIN, BASE_FOV)
			# Start close behind the golfer, then let the camera catch up.
			# Round 11: it used to lurch off, ease for a few frames, then
			# speed up again; now it holds a beat on the strike and eases
			# into the chase in one smooth build-up.
			follow_speed = lerpf(0.8, 3.2, smoothstep(0.1, 1.2, flight_t)) if not putting else 4.0
		Mode.HOLED:
			if _last_mode != Mode.HOLED:
				_holed_begin()
			_holed_t += dt
			follow_speed = 1.5
			target_pos = ball - chase_dir * 2.2 + Vector3.UP * 0.9
			target_look = ball
			if _holed_at != Vector3.INF:
				# Round 115: the cup view chosen as it dropped: a push in along
				# the way the camera already looked, or a cut after a beat.
				follow_speed = 2.6
				if not _holed_cut or _holed_t >= HOLED_CUT_AFTER or _in_snap:
					if _holed_cut:
						_holed_cut = false
						_cut_now = not _in_snap
					target_pos = _holed_at
					target_look = _holed_look
				else:
					target_pos = global_position
					target_look = look
			if react_at != Vector3.INF:
				follow_speed = 3.0
				var rs := Vector3(-react_dir.z, 0.0, react_dir.x)
				target_pos = react_at + react_dir * 3.5 + rs * 0.5 + Vector3.UP * 1.55
				target_look = react_at + Vector3.UP * 1.2
		Mode.REPLAY:
			if not _rp_cams.is_empty():
				_rp_age += dt
				target_pos = _rp_cams[_rp_cam]
				if _rp_cam < _rp_drift.size():
					target_pos += _rp_drift[_rp_cam] * smoothstep(0.0, RP_DRIFT_T, _rp_age)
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
			if ride_view:
				# Round 111: a ride to the ball is watched from off the
				# driver's rear quarter, lower, so you see yourself (and
				# your caddie) in the seats rather than the bags on the back.
				var side := Vector3(_drive_dir.z, 0.0, -_drive_dir.x)   # the driver's side (the cart's +X)
				target_pos = o - _drive_dir * (back - 1.2) + side * 2.9 + Vector3.UP * 1.75
				target_look = o + _drive_dir * 4.5 + side * 0.2 + Vector3.UP * 1.05
				# Round 117: where the path runs along the gallery that spot
				# is among the spectators (the camera went through their
				# heads): rise over them to just off the back of the cart,
				# and come down again once past.
				if crowd_at.is_valid():
					# (Looking a little ahead, so it is up before it gets there;
					# straight up when the ride opens among them.)
					var busy: bool = crowd_at.call(target_pos) or crowd_at.call(global_position) \
						or crowd_at.call(target_pos + _drive_dir * 3.5)
					_ride_lift = move_toward(_ride_lift, 1.0 if busy else 0.0, dt * (3.0 if busy else 0.8))
					if busy and _ride_fresh:
						_ride_lift = 1.0
				else:
					_ride_lift = 0.0
				_ride_fresh = false
				if _ride_lift > 0.0:
					var k := smoothstep(0.0, 1.0, _ride_lift)
					target_pos = target_pos.lerp(o - _drive_dir * (back - 0.4) + side * 1.0 + Vector3.UP * 3.5, k)
					target_look = target_look.lerp(o + _drive_dir * 5.0 + Vector3.UP * 0.8, k)
			_anchor = o + Vector3.UP * 1.4
			target_pos = _clear_of_trees(_anchor, target_pos, 1.8)
			# Round 77: nor behind the clubhouse wall.
			if solid.is_valid():
				var seg := target_pos - _anchor
				var steps := int(ceil(seg.length() / 0.5))
				for i in range(1, steps + 1):
					if solid.call(_anchor + seg * (float(i) / steps), false):
						# Up against a wall: stop short of it, but no nearer
						# than over the back of the cart; still in, crane up.
						var u := maxf(float(i - 1) / steps - 0.05, 2.6 / maxf(seg.length(), 0.01))
						target_pos = _anchor + seg * minf(u, 1.0)
						for k in 8:
							if not solid.call(target_pos, false):
								break
							target_pos.y += 1.0
						break
			follow_speed = 5.0
		Mode.FLYOVER:
			fly_t += dt
			follow_speed = 6.0
			if fly_cut > 0 and fly_t < fly_cut_t:
				# The shot before the cut: a slow drift between two spots.
				var a := smoothstep(0.0, 1.0, fly_t / fly_cut_t)
				target_pos = fly_points[0].lerp(fly_points[1], a)
				target_look = fly_looks[0].lerp(fly_looks[1], a)
				return
			# The first frame after it: snap (see _process).
			if _fly_cut_pending:
				_fly_cut_pending = false
				_fly_snap = true
			var u := clampf((fly_t - fly_cut_t) / maxf(fly_len - fly_cut_t, 0.01), 0.0, 1.0)
			u = u * u * (3.0 - 2.0 * u)
			var f := _arc_index(u)
			target_pos = _sample_i(fly_points, f, maxi(fly_cut, 0))
			target_look = _sample_i(fly_looks, f, maxi(fly_cut, 0))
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



## Round 115: time to cut from the chase to the planned landing or
## green-side camera? Shortly before the ball comes down where it was meant
## to (not if a tree knocked it off course), and only if the camera can see
## it from there.
func _want_cut() -> bool:
	var t_left := _plan_t - ball_t
	if t_left > _plan_lead:
		return false
	var late := -0.5 if _plan_kind == 1 else -2.5
	var hv := Vector2(ball_vel.x, ball_vel.z).length()
	if t_left < late or (_plan_kind == 2 and Vector2(ball.x - _plan_pin.x, ball.z - _plan_pin.z).length() < 1.5) or hv < 0.4:
		_plan_kind = 0          # too late now: it stays on the chase
		return false
	if _plan_kind == 1 and t_left > 0.0 and ball_vel.y > 0.0:
		return false
	var off := Vector2(ball.x - _plan_carry.x, ball.z - _plan_carry.z).length()
	if off > hv * absf(t_left) * 1.5 + 8.0:
		_plan_kind = 0          # off its line (a tree): no cut
		return false
	# Never a cut that turns the view right round: wait until the ball has
	# come far enough in that the new view is at most CUT_MAX_DEG from this one.
	var f := -global_transform.basis.z
	var to_b := ball - _plan_cam
	if Vector2(f.x, f.z).length() > 0.1 and Vector2(to_b.x, to_b.z).length() > 0.1:
		if absf(Vector2(f.x, f.z).angle_to(Vector2(to_b.x, to_b.z))) > deg_to_rad(CUT_MAX_DEG):
			return false
	if world != null and is_instance_valid(world) and _clear_of_trees(ball, _plan_cam, 1.0) != _plan_cam:
		_plan_kind = 0          # leaves between the camera and the ball
		return false
	return true


const CUT_MAX_DEG := 150.0


## Round 119: time to leave the landing camera? Once it has shown the ball
## come down and bounce, and the ball is on the ground rolling slower than
## BEHIND_SPEED (or has stopped).
func _want_behind() -> bool:
	if _view_t < BEHIND_MIN_T or terrain == null:
		return false
	var hv := Vector2(ball_vel.x, ball_vel.z).length()
	var up := ball.y - terrain.height(ball.x, ball.z)
	return hv < BEHIND_SPEED and absf(ball_vel.y) < 1.5 and up < 0.3


## Round 119: the camera behind the ball as it rolls out: a fixed line (the
## one it travelled when the cut came), following it gently, clear of trees.
func _behind_targets() -> void:
	var d := _behind_dir
	_anchor = ball + Vector3.UP * 1.2
	var p := _clear_of_trees(_anchor, ball - d * BEHIND_BACK + Vector3.UP * BEHIND_UP, 2.0)
	if world != null and is_instance_valid(world) and not world.tree_hit(p).is_empty():
		p = world.tree_push_out(p, 0.3, 1.2)
	target_pos = p
	target_look = ball + d * 10.0 + Vector3.UP * 1.0
	follow_speed = 4.0
	_lens_target = BASE_FOV


## Round 115: the landing or green-side camera: it stands still and turns
## to keep the ball in the middle, zooming in while it is far off and
## easing out as it comes in, the way a camera crew follows it.
func _shot_view_targets(_dt: float) -> void:
	target_pos = _plan_cam
	target_look = ball + Vector3.UP * (0.05 if _fl_view == View.GREENSIDE else 0.0)
	follow_speed = 7.0
	var d := _plan_cam.distance_to(ball)
	var half := _plan_half
	_lens_target = clampf(rad_to_deg(2.0 * atan(half / maxf(d, 1.0))), 16.0, BASE_FOV)


## Round 115: the putt's camera: low behind the ball, a little to the side
## away from the golfer, looking on toward the cup; it stops short of the
## cup as the ball gets near, so the ball runs away from it into the hole.
func _putt_targets() -> void:
	var r3 := Vector3(-chase_dir.z, 0.0, chase_dir.x)
	target_pos = ball - chase_dir * 2.4 + r3 * 0.45 + Vector3.UP * 0.55
	target_look = ball + chase_dir * 2.0 + Vector3.UP * 0.05
	if _plan_pin == Vector3.INF:
		return
	var to_cup := Vector3(_plan_pin.x - ball.x, 0.0, _plan_pin.z - ball.z)
	var dc := to_cup.length()
	var long := Vector2(shot_start.x - _plan_pin.x, shot_start.z - _plan_pin.z).length() > 4.0
	if not long:
		return
	var w := smoothstep(3.5, 1.0, dc) * 0.6
	target_look = target_look.lerp(_plan_pin + Vector3.UP * 0.05, w)
	var coming := Vector3(ball_vel.x, 0.0, ball_vel.z).dot(to_cup) > 0.0
	if _putt_hold == Vector3.INF and dc < 2.6 and coming:
		_putt_hold = target_pos
	elif _putt_hold != Vector3.INF and dc > 4.0 and not coming:
		_putt_hold = Vector3.INF      # well past: carry on after it
	if _putt_hold != Vector3.INF:
		target_pos = _putt_hold
		target_look = ball.lerp(_plan_pin, 0.35) + Vector3.UP * 0.05


## Round 115: the view of the ball in the cup, chosen once as it drops.
## From the landing or green-side camera it pushes in along the way the
## camera already looks (or, from far off, cuts in after a beat); after a
## short putt, where the golfer stands just behind, it cuts to beside the
## cup on the side away from him, a quarter turn rather than the half-circle
## swing it used to make round to beyond the cup. Otherwise the usual view
## from behind the ball.
const HOLED_CUT_AFTER := 0.4


func _holed_begin() -> void:
	_holed_t = 0.0
	_holed_at = Vector3.INF
	_holed_cut = false
	var off := Vector3(global_position.x - ball.x, 0.0, global_position.z - ball.z)
	var near := Vector2(shot_start.x - ball.x, shot_start.z - ball.z).length()
	if _fl_view != View.CHASE and off.length() > 0.5:
		var dir := off.normalized()
		_holed_at = ball + dir * 2.6 + Vector3.UP * 0.95
		_holed_cut = off.length() > 12.0
	elif near < 6.0:
		var r3 := Vector3(-chase_dir.z, 0.0, chase_dir.x)
		_holed_at = ball + r3 * 2.4 + chase_dir * 0.3 + Vector3.UP * 1.05
		_holed_cut = true
	else:
		return
	_holed_look = ball + Vector3.UP * 0.12
	if world != null and is_instance_valid(world) and not _spot_ok(ball + Vector3.UP * 0.6, _holed_at):
		# Leaves, a wall or water there: come in closer on the same line.
		var q := _clear_of_trees(ball + Vector3.UP * 0.6, _holed_at, 1.2)
		_holed_at = q if world.tree_hit(q).is_empty() else Vector3.INF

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
## Round 105: the point index (with its fraction) a fraction u of the way
## along the flyover path by distance (after any cut).
func _arc_index(u: float) -> float:
	var c0 := maxi(fly_cut, 0)
	if fly_cum.size() < 2 or fly_cum.size() != fly_points.size() - c0:
		return c0 + u * (fly_points.size() - 1 - c0)
	var d := u * fly_cum[fly_cum.size() - 1]
	var i := fly_cum.bsearch(d) - 1
	i = clampi(i, 0, fly_cum.size() - 2)
	var seg := fly_cum[i + 1] - fly_cum[i]
	var t := 0.0 if seg <= 0.0001 else clampf((d - fly_cum[i]) / seg, 0.0, 1.0)
	return c0 + i + t


func _sample(pts: Array[Vector3], u: float) -> Vector3:
	return _sample_i(pts, u * (pts.size() - 1))


## Catmull-Rom through the points at index f (a fraction between points),
## not reaching back before a cut.
func _sample_i(pts: Array[Vector3], f: float, lo: int = 0) -> Vector3:
	if pts.size() == 1:
		return pts[0]
	var i := clampi(int(f), 0, pts.size() - 2)
	var t := clampf(f - i, 0.0, 1.0)
	var p0 := pts[maxi(i - 1, lo)]
	var p1 := pts[i]
	var p2 := pts[i + 1]
	var p3 := pts[mini(i + 2, pts.size() - 1)]
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


## Round 66: follow the golf cart (Free roam).
func start_drive(xf: Transform3D, speed: float) -> void:
	ride_view = false
	_ride_lift = 0.0
	_ride_fresh = true
	cart_xf = xf
	cart_speed = speed
	_drive_dir = Vector3.ZERO
	mode = Mode.DRIVE
