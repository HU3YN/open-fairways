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

## Round 73: rolling resistance of a green at green speed 1.0, in g. A
## stimpmeter ball (1.83 m/s) then rolls 3.05 m, 10 feet: "Greens 10".
const GREEN_ROLL := 0.056
## A slow ball settles into the grass: on a green it can come to rest on a
## slope a little steeper than its rolling resistance alone would allow
## (the threshold the greens were built around).
const GREEN_HOLD := 0.065

# How each surface treats a landing ball and a rolling one.
# Round 73: rest = bounce compared with a green (the green's bounce falls
# from about 0.5 for a slow drop to 0.12 for a full shot), fric = grip of
# the grass on the ball (on landing and while it skids), crater = how far
# a landing ball digs in compared with a green, roll = rolling resistance
# (in g) once the ball rolls, plow = share of the forward speed that soft
# ground takes off on landing, spin_keep = share of the spin that grips
# (long grass and sand get between ball and ground, so no spin-back there).
const SURF := {
	HoleLayout.Surf.FAIRWAY: {"rest": 1.1, "fric": 0.40, "crater": 0.7, "roll": 0.2},
	HoleLayout.Surf.TEE: {"rest": 1.1, "fric": 0.40, "crater": 0.7, "roll": 0.2},
	HoleLayout.Surf.ROUGH: {"rest": 0.75, "fric": 0.60, "crater": 1.1, "roll": 0.55, "plow": 0.2, "spin_keep": 0.25},
	HoleLayout.Surf.GREEN: {"rest": 1.0, "fric": 0.43, "crater": 0.85, "roll": GREEN_ROLL, "hold": GREEN_HOLD},
	HoleLayout.Surf.FRINGE: {"rest": 1.05, "fric": 0.45, "crater": 0.9, "roll": 0.16},
	HoleLayout.Surf.SAND: {"rest": 0.15, "fric": 0.9, "crater": 2.0, "roll": 1.4, "plow": 0.75, "spin_keep": 0.1},
	HoleLayout.Surf.WASTE: {"rest": 0.9, "fric": 0.6, "crater": 0.7, "roll": 0.5, "spin_keep": 0.6},
	HoleLayout.Surf.OOB: {"rest": 0.8, "fric": 0.6, "crater": 0.8, "roll": 0.42, "spin_keep": 0.5},
	HoleLayout.Surf.WATER: {"rest": 0.0, "fric": 1.0, "crater": 0.0, "roll": 5.0},
	# Intermediate cut between fairway and rough: a little grabby.
	HoleLayout.Surf.FIRST_CUT: {"rest": 1.0, "fric": 0.50, "crater": 0.8, "roll": 0.34, "spin_keep": 0.7},
	# Chipping areas are mown like a fairway and run a touch faster.
	HoleLayout.Surf.COLLECTION: {"rest": 1.2, "fric": 0.40, "crater": 0.6, "roll": 0.17},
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
var use_cup := true                # round 94: the putt read rolls past the hole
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
var _skid := false                # round 73: rolling with spin that doesn't match the roll
var _from_air := false            # round 73: this roll started from a shot in the air (not a putt)
## Round 73: how fast the grass takes spin off a skidding ball (1/s), and
## the extra drag (in g per m/s) on a ball running faster than RUN_FROM m/s
## after a landing.
const SKID_SPIN_FADE := 2.5
const RUN_DRAG := 0.045
const RUN_FROM := 3.5
## Round 73: share of the spin lost on landing per unit of crater tilt (sine).
const CRATER_SPIN_LOSS := 0.9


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
	_skid = false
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
	_from_air = launch_deg >= 1.0
	if launch_deg < 1.0:
		# Putts start on the ground.
		state = State.ROLLING
		landed = true
		carry_point = from
		# Round 73: a putt comes off the face rolling (no skid).
		spin = Vector3.UP.cross(vel) / RADIUS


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
		# Round 73: drag and lift fitted to published tour launch-monitor
		# averages (carry, peak height and landing angle, driver to
		# pitching wedge). Drag grows with spin, and rises once the ball
		# slows below about 30 m/s (the dimples stop keeping the air
		# attached), which steepens the fall; lift grows with the spin
		# ratio and levels off.
		var cd := 0.23 + 0.132 * s + minf(0.88 * maxf(29.8 - v, 0.0) / 29.8, 0.28)
		var cl := minf(0.271, 0.557 * pow(s, 0.513)) if w > 1.0 else 0.0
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
		var dunk_sp := vel.length()     # round 113: how hard it went in (the cup sound)
		pos = Vector3(layout.pin.x, terrain.height(layout.pin.x, layout.pin.y) - 0.07, layout.pin.y)
		vel = Vector3.ZERO
		_lip_pending = {}
		events.append({"type": "holed", "pos": pos, "speed": dunk_sp})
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
	# Round 73: the landing, after the turf-impact model in A. R. Penner's
	# "The run of a golf ball" (2002). A ball landing on grass digs a small
	# crater, so it meets a surface tilted back toward it, steeper the faster
	# and steeper it comes in. That turns more of its forward speed into the
	# impact, which is why a steep iron or wedge checks on a green while a
	# shallow driver skips on. The bounce (restitution) falls with impact
	# speed, and friction acts like a rubber ball on grass: it can at most
	# bring the contact point to a stop (the ball then rolls), and backspin
	# pulls against the travel. Leftover spin keeps working on the ground
	# (see _roll), where a wedge can check up or spin back.
	var v_in := vel.length()
	var steep := clampf(-vn / maxf(v_in, 0.1), 0.0, 1.0)
	var vt0 := vel - n * vn
	var n2 := n
	if vt0.length() > 0.05:
		var crater := deg_to_rad(15.4) * (v_in / 18.6) * (rad_to_deg(asin(steep)) / 44.4) * float(p["crater"])
		crater = minf(crater, deg_to_rad(28.0))
		n2 = (n * cos(crater) - vt0.normalized() * sin(crater)).normalized()
		# The deeper it digs in, the more of its spin the turf soaks up
		# (otherwise a very high-spin wedge zips back many yards).
		spin *= 1.0 - CRATER_SPIN_LOSS * sin(crater)
	spin *= float(p.get("spin_keep", 1.0))
	var vn2 := vel.dot(n2)
	if vn2 >= 0.0:
		n2 = n
		vn2 = vn
	var e := (0.510 - 0.0375 * v_in + 0.000903 * v_in * v_in if v_in <= 20.0 else 0.12) * float(p["rest"])
	var vt := vel - n2 * vn2
	var slip := vt + spin.cross(-n2 * RADIUS)
	var sl := slip.length()
	if sl > 0.0001:
		var sdir := slip / sl
		var dv := minf(float(p["fric"]) * (1.0 + e) * -vn2, sl * (2.0 / 7.0))
		vt -= sdir * dv
		spin += n2.cross(sdir) * (2.5 * dv / RADIUS)
	# Loose sand (and long grass, a little) ploughs the ball to a halt
	# rather than letting it roll out of its crater.
	vt *= 1.0 - float(p.get("plow", 0.0))
	vel = vt - n2 * vn2 * e
	events.append({"type": "bounce", "pos": pos, "surface": s, "speed": -vn})
	var up := vel.dot(n)
	if up < 0.9:
		# Too slow to bounce again: start rolling (skidding first if the
		# spin doesn't match the roll yet).
		vel -= n * up
		state = State.ROLLING
		time_in_state = 0.0
	else:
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
	# Round 73: only for a ball coming in from the air. A putt rolls at the
	# green's own speed all the way, as the stroke strength assumes
	# (ShotMaker.params); before, long putts on fast greens came up short.
	if s == HoleLayout.Surf.GREEN and p.has("hold") and _from_air:
		mu = lerpf(mu, float(p["hold"]), smoothstep(1.2, 3.0, speed))
	var mu_hold: float = p.get("hold", mu)
	# Round 73: a ball whose spin doesn't match its roll skids, and the
	# grass's grip works on both: backspin from a wedge pulls it up (or
	# back), and a ball with no spin is spun up into a roll. Once the spin
	# matches the roll it just rolls.
	var slip := v + spin.cross(-n * RADIUS)
	slip -= n * slip.dot(n)
	var sl := slip.length()
	if sl > 0.05:
		var sdir := slip / sl
		var dv := minf(float(p["fric"]) * G * n.y * h, sl * (2.0 / 7.0))
		v += acc * h - sdir * dv
		spin += n.cross(sdir) * (2.5 * dv / RADIUS)
		# The grass also soaks up spin while the ball skids through it.
		spin *= exp(-h * SKID_SPIN_FADE)
		_skid = true
	else:
		if speed > 0.001:
			# A ball still running hot from a landing hops and skips over
			# the grass rather than rolling cleanly, which slows it more
			# than the smooth roll of a putt.
			var mu_run := mu + RUN_DRAG * maxf(speed - RUN_FROM, 0.0) if _from_air else mu
			acc -= v / speed * mu_run * G * n.y
		v += acc * h
		if speed > 0.001 and v.dot(vel) < 0.0 and g_t.length() * (5.0 / 7.0) < mu_hold * G:
			v = Vector3.ZERO
		spin = n.cross(v) / RADIUS
		_skid = false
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
	if use_cup:
		_check_cup()
	if state != State.ROLLING:
		return
	var slope_pull := g_t.length() * (5.0 / 7.0)
	if vel.length() < 0.035 and not _skid and slope_pull < mu_hold * G * 1.05:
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
		q["rest"] = float(p["rest"]) * (1.0 + (firmness - 1.0) * 0.5)
		q["crater"] = float(p["crater"]) / firmness
		return q
	if s == HoleLayout.Surf.GREEN:
		var g := p.duplicate()
		g["roll"] = float(p["roll"]) / green_speed
		# A faster green rolls further, but where a ball could come to
		# rest before it still can: without this, on the steepest parts
		# of a fast green a slowing ball never settled and ran off.
		g["hold"] = float(p.get("hold", p["roll"]))
		g["rest"] = float(p["rest"]) * (1.0 + (firmness - 1.0) * 0.3)
		g["crater"] = float(p["crater"]) / (1.0 + (firmness - 1.0) * 0.5)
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
		events.append({"type": "holed", "pos": pos, "speed": speed})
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
