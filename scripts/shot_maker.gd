class_name ShotMaker
extends RefCounted
## Turns a swing (club, power, lie, spin choice, timing) into the numbers
## the ball physics needs, and helps pick a sensible club and power.
## Used by the game and by the automatic test player.

const YD := 1.0936   # yards per metre
const PUTT_DECEL := 0.065 * 9.81  # how fast a putt slows on a flat green


## Numbers for one shot.
##  power    0..1 from the meter
##  accuracy needle position when you tapped: 0 is perfect,
##           + means early (ball curves right), - means late (curves left)
static func params(club_i: int, power: float, lie: int, spin_mode: int, accuracy: float, putt_range: int) -> Dictionary:
	var c: Dictionary = Clubs.get_club(club_i)
	var p := clampf(power, 0.0, 1.0)
	if c["kind"] == "putter":
		var reach: float = Clubs.PUTT_RANGES[putt_range] * p
		var lie_k := 1.0 if lie == HoleLayout.Surf.GREEN else (0.8 if lie == HoleLayout.Surf.FRINGE else 0.55)
		var speed := sqrt(2.0 * PUTT_DECEL * reach) / sqrt(lie_k)
		return {"speed": speed, "launch": 0.0, "spin": 0.0, "side": 0.0, "dir_deg": accuracy * 5.0}
	var f := Clubs.lie_factor(lie, club_i)
	var speed := float(c["speed"]) * float(f["power"]) * (0.14 + 0.86 * p)
	var launch := float(c["launch"]) * (0.88 + 0.12 * p) + spin_mode * 1.6
	var spin_k: float = [0.45, 1.0, 1.35][spin_mode + 1]
	var spin := float(c["spin"]) * float(f["spin"]) * (0.5 + 0.5 * p) * spin_k
	# Timing error: a small miss gives a gentle curve, a big one a hook or slice.
	var a := accuracy
	var miss := maxf(absf(a) - 0.02, 0.0) * signf(a)
	var curve := 1.3 if c["kind"] == "wood" else 1.0
	var side := miss * 8500.0 * float(f["error"]) * curve * (0.45 + 0.55 * p)
	var dir_deg := miss * 7.0 * float(f["error"])
	return {"speed": speed, "launch": launch, "spin": spin, "side": side, "dir_deg": dir_deg}


static func carry_yards(club_i: int, lie: int) -> int:
	var c: Dictionary = Clubs.get_club(club_i)
	var f := Clubs.lie_factor(lie, club_i)
	return int(float(c["carry"]) * pow(float(f["power"]), 1.25))


## A sensible club for this distance and lie.
static func auto_club(dist_m: float, lie: int, on_or_near_green: bool) -> int:
	if lie == HoleLayout.Surf.GREEN or (on_or_near_green and dist_m < 22.0 and lie == HoleLayout.Surf.FRINGE):
		return Clubs.PUTTER
	var yds := dist_m * YD
	for i in range(Clubs.PUTTER - 1, -1, -1):
		if not Clubs.allowed(lie, i):
			continue
		if carry_yards(i, lie) >= yds * 0.97:
			return i
	for i in Clubs.PUTTER:
		if Clubs.allowed(lie, i):
			return i
	return 1


static func rotate_dir(d: Vector2, deg: float) -> Vector2:
	return d.rotated(deg_to_rad(deg))


## Flight-only simulation: where does the ball first land?
static func carry_point(world: HoleWorld, from: Vector3, dir: Vector2, sp: Dictionary, wind := Vector3.ZERO) -> Vector3:
	var b := BallPhysics.new(world)
	b.use_trees = false
	b.step_dt = BallPhysics.DT * 2.0
	b.wind = wind
	b.launch(from, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
	var t := 0.0
	while b.state == BallPhysics.State.FLYING and t < 15.0:
		b.step(1.0 / 30.0)
		t += 1.0 / 30.0
	return b.carry_point


## Power (0..1) that carries the ball `dist` metres (flat-ish), or > 1 if
## even a full swing comes up short. Found by bisection on the real flight.
static func power_for(world: HoleWorld, from: Vector3, dir: Vector2, club_i: int, lie: int, spin_mode: int, dist: float, putt_range: int) -> float:
	var c: Dictionary = Clubs.get_club(club_i)
	if c["kind"] == "putter":
		var reach: float = Clubs.PUTT_RANGES[putt_range]
		return dist / reach
	var full := carry_point(world, from, dir, params(club_i, 1.0, lie, spin_mode, 0.0, 0))
	var full_d := Vector2(full.x - from.x, full.z - from.z).length()
	if full_d < dist:
		return 1.0 + (dist - full_d) / maxf(full_d, 1.0)
	var lo := 0.0
	var hi := 1.0
	for i in 7:
		var mid := (lo + hi) * 0.5
		var cp := carry_point(world, from, dir, params(club_i, mid, lie, spin_mode, 0.0, 0))
		var d := Vector2(cp.x - from.x, cp.z - from.z).length()
		if d < dist:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5
