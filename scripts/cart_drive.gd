class_name CartDrive
extends RefCounted
## Round 66: the golf cart you drive in Free roam. A simple car model on
## the ground: throttle, brake and reverse, front-wheel steering about the
## rear axle, top speed about 15 mph (a real cart's), slower off the path
## and up steep slopes. Trees, water, greens and bunkers stop it (real
## courses keep carts off greens and out of bunkers). The caller draws it:
## `xf()` is where the cart is, facing +Z like the course carts.

const TOP := 6.7          # m/s forward (15 mph)
const TOP_BACK := 2.6     # m/s in reverse
const ACCEL := 2.3        # m/s² on the throttle
const BRAKE := 6.5        # m/s² braking
const DRAG := 0.55        # m/s² rolling to a stop off the throttle
const WHEELBASE := 1.66
const MAX_STEER := deg_to_rad(31.0)
const STEER_RATE := 2.6   # rad/s the wheel turns
const HALF_L := 1.25      # front and rear bumper from the middle
const HALF_W := 0.62

var world: HoleWorld
var layout: HoleLayout
var pos := Vector2.ZERO
var yaw := 0.0            # forward is (sin yaw, cos yaw)
var speed := 0.0
var steer := 0.0
var lift := 0.06
var blocked_by := ""      # what stopped the cart last (for a hint), or ""
var _blocked_t := 0.0
var path_line := PackedVector2Array()   # the hole's cart path, for the off-path slowdown
var more_paths: Array = []               # round 68: the clubhouse cart park and its way out
var extra_block: Callable               # q -> "" or what of the course's life is in the way
var _pitch := 0.0
var _roll := 0.0
var _y := 0.0


func _init(p_world: HoleWorld, at: Vector2, facing: Vector2) -> void:
	world = p_world
	layout = p_world.layout
	pos = at
	yaw = atan2(facing.x, facing.y)
	_y = world.terrain.height(pos.x, pos.y)


func forward() -> Vector2:
	return Vector2(sin(yaw), cos(yaw))


## One step. throttle -1..1 (negative = brake, then reverse when stopped),
## turn -1..1 (positive = left), brake_on: the handbrake.
func step(dt: float, throttle: float, turn: float, brake_on: bool) -> void:
	dt = minf(dt, 0.05)
	_blocked_t = maxf(0.0, _blocked_t - dt)
	if _blocked_t <= 0.0:
		blocked_by = ""
	var top := TOP * _ground_factor()
	if brake_on:
		speed = move_toward(speed, 0.0, BRAKE * dt)
	elif throttle > 0.05:
		if speed < -0.05:
			speed = move_toward(speed, 0.0, BRAKE * dt)
		else:
			speed = move_toward(speed, top * throttle, ACCEL * dt if speed < top * throttle else DRAG * 2.0 * dt)
	elif throttle < -0.05:
		if speed > 0.05:
			speed = move_toward(speed, 0.0, BRAKE * dt * -throttle)
		else:
			speed = move_toward(speed, -TOP_BACK * -throttle, ACCEL * 0.7 * dt)
	else:
		speed = move_toward(speed, 0.0, DRAG * dt)
	# Uphill slows it, downhill it runs on a little (a cart has a governor).
	var n := world.terrain.normal(pos.x, pos.y)
	var down := Vector2(n.x, n.z)
	speed += down.dot(forward()) * 2.6 * dt
	speed = clampf(speed, -TOP_BACK, TOP * 1.08)
	# Steering: quicker centring than turning in, and less lock at speed.
	var want := clampf(turn, -1.0, 1.0) * MAX_STEER * lerpf(1.0, 0.55, clampf(absf(speed) / TOP, 0.0, 1.0))
	steer = move_toward(steer, want, STEER_RATE * dt * (1.6 if absf(want) < absf(steer) else 1.0))
	var yaw_rate := speed * tan(steer) / WHEELBASE
	var new_yaw := yaw + yaw_rate * dt
	var fwd := Vector2(sin(new_yaw), cos(new_yaw))
	var new_pos := pos + fwd * speed * dt
	var hit := _blocked(new_pos, new_yaw)
	if hit != "":
		# Stop against it; a slow turn on the spot may still clear it.
		blocked_by = hit
		_blocked_t = 1.5
		if _blocked(pos, new_yaw) == "":
			yaw = new_yaw
		speed = 0.0
	else:
		pos = new_pos
		yaw = new_yaw
	_settle(dt)


## How fast the ground lets it go: full on the path and fairway, slower
## in the rough and on slopes.
func _ground_factor() -> float:
	var h := world.terrain.height(pos.x, pos.y)
	var s := layout.surface_at(pos, h)
	var f := 1.0
	if s == HoleLayout.Surf.ROUGH or s == HoleLayout.Surf.OOB or s == HoleLayout.Surf.WASTE:
		f = 0.72
	elif s == HoleLayout.Surf.FIRST_CUT or s == HoleLayout.Surf.COLLECTION:
		f = 0.9
	if (not path_line.is_empty() or not more_paths.is_empty()) and _near_path(pos, 2.2):
		f = 1.0
	var ny := world.terrain.normal(pos.x, pos.y).y
	f *= clampf(remap(ny, 0.8, 0.95, 0.45, 1.0), 0.45, 1.0)
	return f


func _near_path(p: Vector2, r: float) -> bool:
	var r2 := r * r
	for i in range(0, path_line.size(), 2):
		if path_line[i].distance_squared_to(p) < r2:
			return true
	for line: PackedVector2Array in more_paths:
		for i in line.size():
			if line[i].distance_squared_to(p) < r2:
				return true
	return false


## Round 72: is p within r of any point of these lines (PackedVector2Array
## each)? The paths are sampled every 1.5 m and paved 1.25 m either side,
## so r about 1.4 means "on the paving". For the tyre and bounce sounds.
static func near_lines(p: Vector2, lines: Array, r: float) -> bool:
	var r2 := r * r
	for line: PackedVector2Array in lines:
		for q in line:
			if q.distance_squared_to(p) < r2:
				return true
	return false


func on_paving() -> bool:
	var lines: Array = [path_line]
	lines.append_array(more_paths)
	return near_lines(pos, lines, 1.4)


## What would stop the cart with its middle at p facing yaw "", "tree",
## "water", "green", "bunker", "slope" or "edge".
func _blocked(p: Vector2, y: float) -> String:
	var f := Vector2(sin(y), cos(y))
	var r := Vector2(f.y, -f.x)
	for c in [f * HALF_L + r * HALF_W, f * HALF_L - r * HALF_W, -f * HALF_L + r * HALF_W, -f * HALF_L - r * HALF_W, f * HALF_L]:
		var q: Vector2 = p + c
		if not world.terrain.in_grid(q.x, q.y) and not _near_path(q, 2.2):
			return "edge"     # beyond the hole's detailed ground only on a paved way (the clubhouse cart way)
		var h := world.terrain.height(q.x, q.y)
		var s := layout.surface_at(q, h)
		if s == HoleLayout.Surf.WATER and not _near_path(q, 1.7):
			return "water"     # a footbridge on the path is fine
		if s == HoleLayout.Surf.GREEN:
			return "green"
		if s == HoleLayout.Surf.SAND:
			return "bunker"
		if world.terrain.normal(q.x, q.y).y < 0.74:
			return "slope"
		var hit := world.tree_hit(Vector3(q.x, h + 0.7, q.y))
		if not hit.is_empty() and hit["kind"] == "wood":
			return "tree"
	if extra_block.is_valid():
		var e: String = extra_block.call(p + f * HALF_L)
		if e != "":
			return e
	return ""


## Height, pitch and roll from the ground under the wheels.
func _settle(dt: float) -> void:
	var f := forward()
	var r := Vector2(f.y, -f.x)
	var hf := world.terrain.height(pos.x + f.x * 0.83, pos.y + f.y * 0.83)
	var hb := world.terrain.height(pos.x - f.x * 0.83, pos.y - f.y * 0.83)
	var hl := world.terrain.height(pos.x - r.x * 0.5, pos.y - r.y * 0.5)
	var hr := world.terrain.height(pos.x + r.x * 0.5, pos.y + r.y * 0.5)
	var k := 1.0 - exp(-dt * 14.0)
	_y = lerpf(_y, (hf + hb + hl + hr) * 0.25, k)
	_pitch = lerpf(_pitch, atan2(hf - hb, 1.66), k)
	_roll = lerpf(_roll, atan2(hr - hl, 1.0), k)


## Jump straight to the ground under the cart (after it is moved).
func settle_now() -> void:
	_y = world.terrain.height(pos.x, pos.y)
	_pitch = 0.0
	_roll = 0.0
	_settle(10.0)


func xf() -> Transform3D:
	var f := forward()
	var b := Basis(Vector3.UP, yaw)
	b = b * Basis(Vector3.RIGHT, -_pitch) * Basis(Vector3.BACK, _roll)
	return Transform3D(b, Vector3(pos.x, _y + lift, pos.y))


func pos3() -> Vector3:
	return Vector3(pos.x, _y + lift, pos.y)
