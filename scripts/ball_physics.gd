class_name BallPhysics
extends RefCounted
## Golf ball flight and roll.
##
## In the air the ball feels gravity, air drag and lift from its spin
## (the Magnus effect): backspin makes it climb and hang, sidespin bends
## it left or right, and wind pushes it. On the ground it bounces, checks
## up with backspin, then rolls with friction that depends on the grass,
## and slopes pull it downhill. It can hit trees, land in water or go out
## of bounds, and fall into the cup.
##
## The same code runs the real shot and the preview arc, so what you see
## when aiming matches what happens (apart from the wind, which the
## preview ignores on purpose).

const G := 9.81
const RADIUS := 0.02135
const AIR_K := 0.0191        # 0.5 * air density * area / mass
const SPIN_DECAY := 22.0     # seconds for spin to drop to 1/e
const DT := 1.0 / 240.0      # simulation step

enum State { FLYING, ROLLING, STOPPED, HOLED, WATER, OOB }

# How each surface treats a landing ball and a rolling one.
# rest = bounce, fric = grab on impact, roll = rolling resistance (in g)
const SURF := {
	HoleLayout.Surf.FAIRWAY: {"rest": 0.34, "fric": 0.4, "roll": 0.2},
	HoleLayout.Surf.TEE: {"rest": 0.34, "fric": 0.4, "roll": 0.2},
	HoleLayout.Surf.ROUGH: {"rest": 0.22, "fric": 0.62, "roll": 0.55},
	HoleLayout.Surf.GREEN: {"rest": 0.30, "fric": 0.30, "roll": 0.065},
	HoleLayout.Surf.FRINGE: {"rest": 0.30, "fric": 0.42, "roll": 0.16},
	HoleLayout.Surf.SAND: {"rest": 0.05, "fric": 0.92, "roll": 1.4},
	HoleLayout.Surf.WASTE: {"rest": 0.24, "fric": 0.6, "roll": 0.5},
	HoleLayout.Surf.OOB: {"rest": 0.25, "fric": 0.6, "roll": 0.42},
	HoleLayout.Surf.WATER: {"rest": 0.0, "fric": 1.0, "roll": 5.0},
	# Intermediate cut between fairway and rough: a little grabby.
	HoleLayout.Surf.FIRST_CUT: {"rest": 0.28, "fric": 0.52, "roll": 0.34},
	# Chipping areas are mown like a fairway and run a touch faster.
	HoleLayout.Surf.COLLECTION: {"rest": 0.33, "fric": 0.38, "roll": 0.17},
}

## Round 19: course conditions, set per course before play (see
## CourseCatalog.apply_conditions). green_speed > 1 means faster greens
## (less rolling resistance, so slopes break more); firmness > 1 means
## firmer fairways (more bounce and run), < 1 softer.
static var green_speed := 1.0
static var firmness := 1.0

var world: HoleWorld
var layout: HoleLayout
var terrain: Terrain

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var spin := Vector3.ZERO     # angular velocity (rad/s), world axis
var wind := Vector3.ZERO     # m/s
var state := State.STOPPED
var surface := HoleLayout.Surf.TEE
var time_in_state := 0.0
var flight_time := 0.0
var max_height := 0.0
var carry_point := Vector3.ZERO
var landed := false
var last_safe := Vector3.ZERO     # last spot on the ground inside bounds
var last_dry := Vector3.ZERO      # last spot over dry land (for water drops)
var start_pos := Vector3.ZERO
var use_trees := true
var _dry_k := 0
var step_dt := DT                  # previews may use a coarser step
var events: Array = []            # [{type, pos, surface}] for sounds and messages
var plugged := false              # round 19: came to rest buried in a bunker
var _cup_touch := false           # round 22: already lipped or hopped on this pass of the cup
var _lip_pending := {}            # round 22: a lip that becomes a "lip" event if the ball comes back out
var _surf_cache_pos := Vector2(1e9, 1e9)
## Round 37: the flagstick is in play. A ball that flies or rolls into the
## pole bounces off it (a fibreglass pole soaks up most of the speed), so
## a firm putt or a pitch can hit the pin and drop, or kick away. A ball
## that lands on the fly inside the cup drops in (it wedges against the
## pole). The aiming preview leaves the pole out, as it does the trees.
const POLE_R := 0.008
const POLE_REST := 0.25
var pin_hit := false              # this shot hit the flagstick


func _init(p_world: HoleWorld) -> void:
	world = p_world
	layout = world.layout
	terrain = world.terrain


func surface_at(p: Vector3) -> int:
	return layout.surface_at(Vector2(p.x, p.z), terrain.height(p.x, p.z))


func ground(p: Vector3) -> float:
	return terrain.height(p.x, p.z) + RADIUS


## Start a shot. `dir` is a unit vector on the ground plane.
## `side_spin` is in rpm, positive curves to the right.
func launch(from: Vector3, dir: Vector2, speed: float, launch_deg: float, backspin_rpm: float, side_spin_rpm: float) -> void:
	pos = from
	start_pos = from
	_cup_touch = false
	_lip_pending = {}
	pin_hit = false
	var a := deg_to_rad(launch_deg)
	var d3 := Vector3(dir.x, 0.0, dir.y)
	vel = d3 * cos(a) * speed + Vector3.UP * sin(a) * speed
	# Backspin turns around the axis pointing to the right of the flight
	# (lift = spin x velocity then points up). Sidespin adds a vertical
	# component to the axis: positive side spin curves the ball right.
	var r2 := HoleLayout.right_of(dir)
	var right := Vector3(r2.x, 0.0, r2.y)
	var w := backspin_rpm * TAU / 60.0
	var side := side_spin_rpm * TAU / 60.0
	spin = right * w - Vector3.UP * side
	state = State.FLYING
	time_in_state = 0.0
	flight_time = 0.0
	max_height = from.y
	landed = false
	plugged = false
	carry_point = from
	last_safe = from
	last_dry = from
	events.clear()
	if launch_deg < 1.0:
		# Putts start on the ground.
		state = State.ROLLING
		landed = true
		carry_point = from


## Advance the ball by `dt` seconds (in small steps).
func step(dt: float) -> void:
	var t := 0.0
	while t < dt - 1e-6 and (state == State.FLYING or state == State.ROLLING):
		var h := minf(step_dt, dt - t)
		if state == State.FLYING:
			_fly(h)
		else:
			_roll(h)
		t += h
		time_in_state += h


func is_moving() -> bool:
	return state == State.FLYING or state == State.ROLLING


func _fly(h: float) -> void:
	flight_time += h
	var rel := vel - wind
	var v := rel.length()
	var acc := Vector3(0.0, -G, 0.0)
	if v > 0.5:
		var w := spin.length()
		var s := RADIUS * w / v
		var cd := 0.25 + 0.14 * s
		var cl := minf(0.3, 1.45 * s + 0.035) if w > 1.0 else 0.0
		acc -= AIR_K * cd * v * rel
		if w > 1.0:
			var lift_dir := spin.cross(rel).normalized()
			acc += AIR_K * cl * v * v * lift_dir
	vel += acc * h
	pos += vel * h
	spin *= exp(-h / SPIN_DECAY)
	max_height = maxf(max_height, pos.y)

	# Trees.
	if use_trees:
		var hit := world.tree_hit(pos)
		if not hit.is_empty():
			_hit_tree(hit)
		_check_pole()

	var g := ground(pos)
	if pos.y <= g:
		pos.y = g
		_land()
	else:
		# Round 9: the surface lookup is costly, and it only keeps track of
		# the last spot over dry land (for water drops), so check it every
		# eighth step (about 3 cm of flight time) instead of every step.
		_dry_k += 1
		if _dry_k >= 8:
			_dry_k = 0
			if surface_at(pos) != HoleLayout.Surf.WATER:
				last_dry = pos
	if pos.y < -60.0 or flight_time > 25.0:
		state = State.OOB
		events.append({"type": "oob", "pos": pos})


func _hit_tree(hit: Dictionary) -> void:
	var n: Vector3 = hit["normal"]
	if hit["kind"] == "wood":
		var vn := vel.dot(n)
		if vn < 0.0:
			vel -= n * vn * 1.45
			vel *= 0.55
			pos += n * 0.05
			spin *= 0.3
			events.append({"type": "tree", "pos": pos, "wood": true})
	else:
		# Leaves: the ball loses speed each step it spends inside the canopy
		# and gets knocked around a little.
		vel *= 0.982
		vel += Vector3(randf_range(-0.6, 0.6), randf_range(-0.6, 0.2), randf_range(-0.6, 0.6))
		spin *= 0.98
		if events.is_empty() or events[-1]["type"] != "tree":
			events.append({"type": "tree", "pos": pos, "wood": false})


func _land() -> void:
	var s := surface_at(pos)
	surface = s
	if not landed:
		landed = true
		carry_point = pos
	if s == HoleLayout.Surf.WATER:
		state = State.WATER
		events.append({"type": "water", "pos": pos})
		return
	if s == HoleLayout.Surf.OOB:
		state = State.OOB
		events.append({"type": "oob", "pos": pos})
		return
	var n := terrain.normal(pos.x, pos.z)
	var p: Dictionary = _surf(s)
	var vn := vel.dot(n)
	if vn >= 0.0:
		return
	# Round 37: dropped straight into the cup (a dunk, or off the pin).
	if use_trees and Vector2(pos.x - layout.pin.x, pos.z - layout.pin.y).length() < HoleLayout.CUP_RADIUS - RADIUS * 0.25:
		state = State.HOLED
		pos = Vector3(layout.pin.x, terrain.height(layout.pin.x, layout.pin.y) - 0.07, layout.pin.y)
		vel = Vector3.ZERO
		_lip_pending = {}
		events.append({"type": "holed", "pos": pos})
		return
	# Round 19: a high, fast shot that drops steeply into a bunker can bury
	# itself where it lands (a "fried egg"). About one in three of those
	# does; which ones is decided by the spot, so a replay matches.
	if s == HoleLayout.Surf.SAND and not plugged:
		var steep0 := clampf(-vn / maxf(vel.length(), 0.1), 0.0, 1.0)
		if steep0 > 0.62 and -vn > 11.0 and ShotMaker.spot_chance(pos.x, pos.z, 17) < 0.35:
			plugged = true
			pos.y = ground(pos) - RADIUS * 0.55
			vel = Vector3.ZERO
			spin = Vector3.ZERO
			state = State.STOPPED
			events.append({"type": "bounce", "pos": pos, "surface": s, "speed": -vn})
			events.append({"type": "stop", "pos": pos, "surface": s})
			return
	var vt := vel - n * vn
	# Backspin bites on landing: the spin pulls against the direction of
	# travel. Steep, spinning wedge shots stop quickly or even spin back.
	var spin_at_contact := spin.cross(-n * RADIUS)
	var slip := vt + spin_at_contact
	var grab: float = p["fric"]
	var steep := clampf(-vn / maxf(vel.length(), 0.1), 0.0, 1.0)
	var bite := grab * (0.35 + 0.65 * steep)
	vt -= slip * bite * 0.95
	vt *= 1.0 - 0.3 * steep * grab
	spin *= (1.0 - bite * 0.75)
	var bounce_n := -vn * float(p["rest"]) * (1.0 - 0.25 * steep)
	events.append({"type": "bounce", "pos": pos, "surface": s, "speed": -vn})
	if bounce_n < 0.9:
		# Too slow to bounce again: start rolling.
		vel = vt
		state = State.ROLLING
		time_in_state = 0.0
	else:
		vel = vt + n * bounce_n
		pos += n * 0.002


func _roll(h: float) -> void:
	var g_here := terrain.height(pos.x, pos.z)
	var p2 := Vector2(pos.x, pos.z)
	if p2.distance_squared_to(_surf_cache_pos) > 0.04:
		surface = surface_at(pos)
		_surf_cache_pos = p2
	var s := surface
	if s == HoleLayout.Surf.WATER:
		state = State.WATER
		events.append({"type": "water", "pos": pos})
		return
	if s == HoleLayout.Surf.OOB:
		state = State.OOB
		events.append({"type": "oob", "pos": pos})
		return
	last_safe = Vector3(pos.x, g_here + RADIUS, pos.z)
	last_dry = last_safe
	var n := terrain.normal(pos.x, pos.z)
	var p: Dictionary = _surf(s)
	# Gravity along the slope (a rolling sphere gets 5/7 of it).
	var g_t := Vector3(0.0, -G, 0.0) - n * (-G * n.y)
	var acc := g_t * (5.0 / 7.0)
	var v := Vector3(vel.x, 0.0, vel.z)
	# Keep the velocity in the slope plane.
	v = vel - n * vel.dot(n)
	var speed := v.length()
	var mu: float = p["roll"]
	# Round 19: on a fast green the extra speed shows in putts and slow,
	# settling rolls; a ball still running hard from a pitch slows as it
	# always did (otherwise a well-struck wedge onto a fast green could run
	# 30 m off the back).
	if s == HoleLayout.Surf.GREEN and p.has("hold"):
		mu = lerpf(mu, float(p["hold"]), smoothstep(1.2, 3.0, speed))
	if speed > 0.001:
		acc -= v / speed * mu * G * n.y
	# Any leftover spin fades fast on the ground.
	spin *= exp(-h * 6.0)
	v += acc * h
	var mu_hold: float = p.get("hold", mu)
	if speed > 0.001 and v.dot(vel) < 0.0 and g_t.length() * (5.0 / 7.0) < mu_hold * G:
		v = Vector3.ZERO
	vel = v
	pos += vel * h
	var gnew := ground(pos)
	# Follow the ground, or take off if it drops away under a fast ball.
	if pos.y > gnew + 0.03 and vel.length() > 4.0:
		state = State.FLYING
	else:
		pos.y = gnew
	if use_trees:
		_check_pole()
	_check_cup()
	if state != State.ROLLING:
		return
	var slope_pull := g_t.length() * (5.0 / 7.0)
	if vel.length() < 0.035 and slope_pull < mu_hold * G * 1.05:
		vel = Vector3.ZERO
		state = State.STOPPED
		events.append({"type": "stop", "pos": pos, "surface": s})
	elif time_in_state > 40.0:
		vel = Vector3.ZERO
		state = State.STOPPED


## Round 19: the surface numbers with this course's conditions. Fairway-cut
## grass gets the firmness (less grab and rolling resistance, more bounce
## when firm); greens get the green speed, and a little of the firmness
## for how they take a landing ball.
func _surf(s: int) -> Dictionary:
	var p: Dictionary = SURF.get(s, SURF[HoleLayout.Surf.ROUGH])
	if green_speed == 1.0 and firmness == 1.0:
		return p
	if s in [HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.TEE, HoleLayout.Surf.FIRST_CUT, HoleLayout.Surf.COLLECTION, HoleLayout.Surf.FRINGE]:
		var q := p.duplicate()
		q["roll"] = float(p["roll"]) / firmness
		q["hold"] = float(p["roll"])
		q["fric"] = float(p["fric"]) / sqrt(firmness)
		q["rest"] = minf(float(p["rest"]) * (1.0 + (firmness - 1.0) * 0.5), 0.5)
		return q
	if s == HoleLayout.Surf.GREEN:
		var g := p.duplicate()
		g["roll"] = float(p["roll"]) / green_speed
		# A faster green rolls further, but where a ball could come to
		# rest before it still can: without this, on the steepest parts
		# of a fast green a slowing ball never settled and ran off.
		g["hold"] = float(p["roll"])
		g["rest"] = minf(float(p["rest"]) * (1.0 + (firmness - 1.0) * 0.3), 0.45)
		return g
	return p


func _check_cup() -> void:
	var d := Vector2(pos.x - layout.pin.x, pos.z - layout.pin.y)
	var r := d.length()
	if r > HoleLayout.CUP_RADIUS + 0.004:
		if r > HoleLayout.CUP_RADIUS + 0.03:
			_cup_touch = false
			# It caught the rim and came back out: now it's a lip-out.
			if not _lip_pending.is_empty():
				events.append(_lip_pending)
				_lip_pending = {}
		return
	var speed := Vector2(vel.x, vel.z).length()
	# Round 22: a ball dead centre drops at up to 1.55 m/s; one that only
	# catches the edge has to be dying to fall in. Anything quicker over
	# the edge lips out, and quicker through the middle hops the hole.
	var c := clampf(r / HoleLayout.CUP_RADIUS, 0.0, 1.0)
	var v_max := 1.55 * (0.45 + 0.55 * sqrt(maxf(0.0, 1.0 - c * c)))
	if speed < v_max:
		state = State.HOLED
		pos = Vector3(layout.pin.x, terrain.height(layout.pin.x, layout.pin.y) - 0.07, layout.pin.y)
		vel = Vector3.ZERO
		_lip_pending = {}    # it rattled in: the cup sound says it all
		events.append({"type": "holed", "pos": pos})
	elif c < 0.6:
		# Too fast: it hops the hole and slows down a little.
		vel *= 0.8
		if not _cup_touch:
			_cup_touch = true
			_lip_pending = {"type": "lip", "pos": pos, "hop": true, "speed": speed}
	elif not _cup_touch:
		# Lip-out: the rim grabs the ball, swings it round and throws it
		# off at an angle, a little slower. Faster balls bend less.
		_cup_touch = true
		var h := Vector2(vel.x, vel.z)
		var n := d / maxf(r, 0.001)
		var turn := deg_to_rad(lerpf(42.0, 12.0, clampf((speed - v_max) / 1.5, 0.0, 1.0)) * c)
		var side := signf(h.x * n.y - h.y * n.x)
		var h2 := h.rotated(-side * turn) * 0.72
		if h2.dot(n) < h.dot(n) * 0.72:
			h2 = h.rotated(side * turn) * 0.72
		vel.x = h2.x
		vel.z = h2.y
		_lip_pending = {"type": "lip", "pos": pos, "hop": false, "speed": speed}


func _check_pole() -> void:
	var dx := pos.x - layout.pin.x
	var dz := pos.z - layout.pin.y
	var reach := RADIUS + POLE_R
	if dx * dx + dz * dz > reach * reach:
		return
	var g := terrain.height(layout.pin.x, layout.pin.y)
	if pos.y > g + Props.FLAG_HEIGHT or pos.y < g - 0.05:
		return
	var r := sqrt(dx * dx + dz * dz)
	var n := Vector2(dx, dz) / r if r > 0.0001 else -Vector2(vel.x, vel.z).normalized()
	var h := Vector2(vel.x, vel.z)
	var vn := h.dot(n)
	if vn >= 0.0:
		return
	var t := h - n * vn
	var rest := POLE_REST
	var keep := 0.65
	if state == State.FLYING and vel.y < 0.0 and pos.y < g + 0.15:
		# Coming down onto the bottom of the pole, right over the cup: it
		# deadens the ball, which mostly drops into the hole.
		rest = 0.0
		keep = 0.15
	h = t * keep - n * vn * rest
	vel.x = h.x
	vel.z = h.y
	spin *= 0.4
	pos.x = layout.pin.x + n.x * reach
	pos.z = layout.pin.y + n.y * reach
	pin_hit = true
	events.append({"type": "pin", "pos": pos, "speed": -vn})


## Quick simulation without trees or wind, used for the aiming preview.
## Returns {"points": PackedVector3Array (flight), "carry": Vector3, "rest": Vector3, "state": State}
static func predict(p_world: HoleWorld, from: Vector3, dir: Vector2, speed: float, launch_deg: float, backspin: float, side_spin: float, p_wind := Vector3.ZERO, max_roll := 12.0) -> Dictionary:
	var b := BallPhysics.new(p_world)
	b.use_trees = false
	b.step_dt = DT * 2.0   # round 9: previews use a coarser step (within 0.3 m, 2.5x faster)
	b.wind = p_wind
	b.launch(from, dir, speed, launch_deg, backspin, side_spin)
	var pts := PackedVector3Array()
	pts.append(from)
	var t := 0.0
	var step_t := 1.0 / 30.0
	while b.state == State.FLYING and t < 20.0:
		b.step(step_t)
		t += step_t
		if not b.landed:
			pts.append(b.pos)
	var carry := b.carry_point
	var rt := 0.0
	while b.is_moving() and rt < max_roll:
		b.step(step_t)
		rt += step_t
	return {"points": pts, "carry": carry, "rest": b.pos, "state": b.state, "surface": b.surface, "ball": b}
