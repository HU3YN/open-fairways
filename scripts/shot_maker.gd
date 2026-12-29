class_name ShotMaker
extends RefCounted
## Turns a swing (club, power, lie, spin choice, timing) into the numbers
## the ball physics needs, and helps pick a sensible club and power.
## Used by the game and by the automatic test player.

const YD := 1.0936   # yards per metre
const PUTT_DECEL := BallPhysics.GREEN_ROLL * 9.81  # how fast a putt slows on a flat green


## Numbers for one shot.
##  power    0..1 from the meter
##  accuracy needle position when you tapped: 0 is perfect,
##           + means early (ball curves right), - means late (curves left)
##  shape    round 18: -1 draw (starts right, curves left), 0 straight,
##           +1 fade (starts left, curves right)
##  slope    round 18: the ground at the ball, in radians: x = uphill
##           toward the target (+) or downhill (-), y = ball above the
##           feet (+) or below them (-). See slope_at().
##  lie_mod  round 19: "" normal, "flier" (grass between ball and face in
##           the rough: less spin, little loss of distance, it flies and
##           runs), "buried" (plugged in a bunker: much shorter, no spin).
## Round 41: shot types. Punch: a low, three-quarter swing that keeps the
## ball under branches and wind and runs out. Flop: wedges only, an open
## face and a full swing for a high, soft shot that stops quickly.
enum ShotType { NORMAL, PUNCH, FLOP }
const SHOT_TYPE_NAMES := ["", "PUNCH", "FLOP"]
## Carry compared with a normal shot (for the club panel; the flight itself
## comes from the physics). Measured with tools/shot_type_probe.gd.
const SHOT_TYPE_CARRY := [1.0, 0.95, 0.66]


static func shot_type_ok(st: int, club_i: int) -> bool:
	var kind: String = Clubs.get_club(club_i)["kind"]
	match st:
		ShotType.PUNCH:
			return kind != "putter" and club_i != Clubs.DRIVER
		ShotType.FLOP:
			return kind == "wedge"
	return true


static func params(club_i: int, power: float, lie: int, spin_mode: int, accuracy: float, putt_range: int, shape := 0, slope := Vector2.ZERO, lie_mod := "", stype := 0) -> Dictionary:
	var c: Dictionary = Clubs.get_club(club_i)
	var p := clampf(power, 0.0, 1.0)
	if c["kind"] == "putter":
		var reach: float = Clubs.PUTT_RANGES[putt_range] * p
		var lie_k := 1.0 if lie == HoleLayout.Surf.GREEN else (0.8 if lie == HoleLayout.Surf.FRINGE else 0.55)
		# Round 19: on a faster green the ball rolls further for the same
		# hit, so the same putt length needs a softer stroke.
		var decel := PUTT_DECEL / BallPhysics.green_speed if lie == HoleLayout.Surf.GREEN else PUTT_DECEL
		var speed := sqrt(2.0 * decel * reach) / sqrt(lie_k)
		return {"speed": speed, "launch": 0.0, "spin": 0.0, "side": 0.0, "dir_deg": accuracy * 5.0}
	var f := lie_factor(lie, club_i, lie_mod)
	var speed := float(c["speed"]) * float(f["power"]) * (0.14 + 0.86 * p)
	var launch := float(c["launch"]) * (0.88 + 0.12 * p) + spin_mode * 1.6
	var spin_k: float = [0.45, 1.0, 1.35][spin_mode + 1]
	var spin := float(c["spin"]) * float(f["spin"]) * (0.5 + 0.5 * p) * spin_k
	# Timing error: a small miss gives a gentle curve, a big one a hook or slice.
	var a := accuracy
	var miss := maxf(absf(a) - 0.02, 0.0) * signf(a)
	var curve := 1.3 if c["kind"] == "wood" else 1.0
	# Round 94: working the ball is harder with a long club. A shaped swing
	# that is mistimed curves more than a straight one would, most with the
	# driver and woods, hardly at all with the wedges. A well-timed shaped
	# shot (the sweet spot) is unchanged.
	if shape != 0:
		miss *= 1.0 + shape_difficulty(club_i)
	var side := miss * 8500.0 * float(f["error"]) * curve * (0.45 + 0.55 * p)
	var dir_deg := miss * 7.0 * float(f["error"])
	# Round 18: a shaped shot. The face points a little where the ball
	# should finish and the path the other way, so it starts out to one
	# side and curves back. A draw flies a touch lower and runs, a fade a
	# touch higher and lands softer. From the rough or sand the ball comes
	# off the face with less spin, so it shapes less.
	if shape != 0:
		var hold := sqrt(clampf(float(f["spin"]), 0.2, 1.0))
		# Low-spin clubs (driver, woods) need far less side spin for the
		# same bend, since there is less backspin to keep the axis level.
		var sk := (0.45 + 0.55 * p) * clampf(float(c["spin"]) / 6800.0, 0.3, 1.15)
		if shape < 0:
			side -= 1300.0 * sk * hold
			dir_deg += 2.6 * hold
			launch -= 0.6
			spin *= 0.93
		else:
			side += 1150.0 * sk * hold
			dir_deg -= 2.3 * hold
			launch += 0.8
			spin *= 1.06
			speed *= 0.985
	# Round 18: sloping lies. Hitting up a slope adds loft (higher, shorter);
	# down a slope takes it off. A ball above the feet tends to go left,
	# below the feet right, and either costs a little balance.
	if slope != Vector2.ZERO:
		var up := clampf(slope.x, -0.3, 0.3)
		var above := clampf(slope.y, -0.3, 0.3)
		launch = maxf(launch + rad_to_deg(up) * 0.8, 3.0)
		speed *= 1.0 - minf(absf(above) * 0.2, 0.05)
		side -= rad_to_deg(above) * 90.0 * (0.45 + 0.55 * p)
		dir_deg -= rad_to_deg(above) * 0.2
	if stype == ShotType.PUNCH:
		launch *= 0.68
		# Round 46: keep enough spin for the ball to hold its flight, also
		# from the rough (where the lie has already taken most of it).
		spin = maxf(spin * 0.5, float(c["spin"]) * 0.55 * (0.5 + 0.5 * p))
		speed *= 0.95
		side *= 0.75        # a shorter, firmer swing curves less
	elif stype == ShotType.FLOP:
		launch += 16.0
		spin *= 1.12
		speed *= 0.84
		side *= 1.15
	# Round 94: an old divot hole. The club has to dig the ball out, so it
	# comes off lower with less spin.
	if lie_mod == "divot":
		launch = maxf(launch - 1.5, 3.0)
	return {"speed": speed, "launch": launch, "spin": spin, "side": side, "dir_deg": dir_deg}


## Round 94: how much harder a shaped shot is to control with this club,
## 0 (wedges) to 0.3 (driver): a mistimed shaped swing curves this much more.
static func shape_difficulty(club_i: int) -> float:
	var c: Dictionary = Clubs.get_club(club_i)
	if c["kind"] == "putter":
		return 0.0
	return 0.3 * clampf((float(c["carry"]) - 110.0) / 142.0, 0.0, 1.0)


## Round 18: the slope of the ground at the ball for a shot toward `dir`
## (radians): x = rise toward the target, y = rise from the golfer's feet
## toward the ball (he stands on the left of the line, facing right_of(dir)).
static func slope_at(world: HoleWorld, at: Vector3, dir: Vector2) -> Vector2:
	var n := world.terrain.normal(at.x, at.z)
	if n.y < 0.2:
		return Vector2.ZERO
	var d3 := Vector3(dir.x, 0.0, dir.y)
	var r2 := HoleLayout.right_of(dir)
	var r3 := Vector3(r2.x, 0.0, r2.y)
	return Vector2(atan(-n.dot(d3) / n.y), atan(-n.dot(r3) / n.y))


## Words for a slope worth mentioning ("" when it is fairly flat).
static func slope_words(slope: Vector2) -> String:
	var bits: Array = []
	var lim := deg_to_rad(2.5)
	if slope.x > lim:
		bits.append("UPHILL")
	elif slope.x < -lim:
		bits.append("DOWNHILL")
	if slope.y > lim:
		bits.append("BALL ABOVE FEET")
	elif slope.y < -lim:
		bits.append("BALL BELOW FEET")
	return " · ".join(bits)


static func carry_yards(club_i: int, lie: int, lie_mod := "") -> int:
	var c: Dictionary = Clubs.get_club(club_i)
	var f := lie_factor(lie, club_i, lie_mod)
	return int(float(c["carry"]) * pow(float(f["power"]), 1.25))


## Round 19: the lie's power, spin and error with a flier or buried ball.
static func lie_factor(lie: int, club_i: int, lie_mod := "") -> Dictionary:
	var f := Clubs.lie_factor(lie, club_i)
	if lie_mod == "flier" and Clubs.get_club(club_i)["kind"] != "wood":
		# The grass takes the spin off but hardly any speed: the ball
		# comes out hot and runs. A flier goes further than you'd expect.
		# (Round 19 tune: milder, so a flier is a surprise to plan for
		# rather than a stroke lost every time.)
		f["power"] = maxf(float(f["power"]), 0.93)
		f["spin"] = float(f["spin"]) * 0.7
	elif lie_mod == "buried":
		f["power"] = float(f["power"]) * 0.72
		f["spin"] = float(f["spin"]) * 0.3
		f["error"] = float(f["error"]) * 1.25
	elif lie_mod == "divot":
		# Round 94: in an old divot on the fairway: a little shorter, less
		# spin and harder to strike cleanly.
		f["power"] = float(f["power"]) * 0.95
		f["spin"] = float(f["spin"]) * 0.75
		f["error"] = float(f["error"]) * 1.15
	elif lie_mod == "sitting":
		# Round 94: sitting up on top of the rough: about half the rough's
		# cost in distance, spin and control.
		f["power"] = 1.0 - (1.0 - float(f["power"])) * 0.5
		f["spin"] = 1.0 - (1.0 - float(f["spin"])) * 0.5
		f["error"] = 1.0 + (float(f["error"]) - 1.0) * 0.5
	return f


## Round 19: a repeatable 0..1 number for a spot on the course (so the same
## lie always plays the same way, and a replay or test matches).
static func spot_chance(x: float, z: float, salt: int) -> float:
	var v := sin(x * 12.9898 + z * 78.233 + float(salt) * 37.719) * 43758.5453
	return v - floorf(v)


## Round 19: is this a flier or a buried lie? Fliers come from the first cut
## (about 1 in 7) and the rough (about 1 in 10); a ball that buried itself
## on landing (BallPhysics.plugged) is a buried lie.
static func lie_mod_at(lie: int, at: Vector3, plugged: bool) -> String:
	if lie == HoleLayout.Surf.SAND and plugged:
		return "buried"
	if lie == HoleLayout.Surf.FIRST_CUT and spot_chance(at.x, at.z, 5) < 0.15:
		return "flier"
	if lie == HoleLayout.Surf.ROUGH and spot_chance(at.x, at.z, 5) < 0.1:
		return "flier"
	# Round 94: lies vary more. About 1 in 6 balls in the rough sit up on
	# top of the grass; about 1 in 20 on the fairway finish in an old divot.
	if lie == HoleLayout.Surf.ROUGH and spot_chance(at.x, at.z, 5) < 0.26:
		return "sitting"
	if lie == HoleLayout.Surf.FAIRWAY and spot_chance(at.x, at.z, 9) < 0.05:
		return "divot"
	return ""


## Round 94: the HUD's name for a lie_mod ("" for none).
static func lie_mod_name(lie_mod: String) -> String:
	match lie_mod:
		"flier":
			return "FLIER LIE"
		"buried":
			return "BURIED LIE"
		"divot":
			return "IN A DIVOT"
		"sitting":
			return "SITTING UP"
	return ""


## A sensible club for this distance and lie.
static func auto_club(dist_m: float, lie: int, on_or_near_green: bool, lie_mod := "") -> int:
	if lie == HoleLayout.Surf.GREEN or (on_or_near_green and dist_m < 22.0 and lie == HoleLayout.Surf.FRINGE):
		return Clubs.PUTTER
	var yds := dist_m * YD
	for i in range(Clubs.PUTTER - 1, -1, -1):
		if not Clubs.allowed(lie, i):
			continue
		if carry_yards(i, lie, lie_mod) >= yds * 0.97:
			return i
	for i in Clubs.PUTTER:
		if Clubs.allowed(lie, i):
			return i
	return 1


static func rotate_dir(d: Vector2, deg: float) -> Vector2:
	return d.rotated(deg_to_rad(deg))


## Flight-only simulation: where does the ball first land?
static func carry_point(world: HoleWorld, from: Vector3, dir: Vector2, sp: Dictionary, wind := Vector3.ZERO) -> Vector3:
	# The shot's own start direction (a shaped or sloping-lie shot starts
	# off the aim line).
	dir = rotate_dir(dir, float(sp.get("dir_deg", 0.0)))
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
static func power_for(world: HoleWorld, from: Vector3, dir: Vector2, club_i: int, lie: int, spin_mode: int, dist: float, putt_range: int, shape := 0, slope := Vector2.ZERO, lie_mod := "", wind := Vector3.ZERO, stype := 0) -> float:
	var c: Dictionary = Clubs.get_club(club_i)
	if c["kind"] == "putter":
		var reach: float = Clubs.PUTT_RANGES[putt_range]
		return dist / reach
	var full := carry_point(world, from, dir, params(club_i, 1.0, lie, spin_mode, 0.0, 0, shape, slope, lie_mod, stype), wind)
	var full_d := Vector2(full.x - from.x, full.z - from.z).length()
	if full_d < dist:
		return 1.0 + (dist - full_d) / maxf(full_d, 1.0)
	var lo := 0.0
	var hi := 1.0
	for i in 7:
		var mid := (lo + hi) * 0.5
		var cp := carry_point(world, from, dir, params(club_i, mid, lie, spin_mode, 0.0, 0, shape, slope, lie_mod, stype), wind)
		var d := Vector2(cp.x - from.x, cp.z - from.z).length()
		if d < dist:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


## Round 94: how much of the putt line shows, by the swing setting (Easy,
## Standard, Tour). Standard is the line as it was.
const PUTT_SHOW := [0.9, 0.65, 0.4]


## Round 94: the read of a putt straight at the hole, for the HUD:
##  rise     metres the hole sits above (+) or below (-) the ball
##  plays    how long the putt plays (metres): the flat-green length that
##           needs the same stroke, from a roll with the cup left out
##  brk      how far the ball has moved right (+) or left (-) of the
##           straight line by the time it reaches the hole (metres), when
##           struck at the strength that gets it there
##  dist     the straight distance (metres)
static func putt_info(world: HoleWorld, from: Vector3, pin: Vector2, lie: int) -> Dictionary:
	var to := pin - Vector2(from.x, from.z)
	var dist := to.length()
	var out := {"rise": 0.0, "plays": dist, "brk": 0.0, "dist": dist}
	if dist < 0.3:
		return out
	var dir := to / dist
	out["rise"] = world.terrain.height(pin.x, pin.y) - (from.y - BallPhysics.RADIUS)
	# The stroke's speed depends only on range x power, so the longest
	# range reads every putt without running out of power.
	var putt_range := Clubs.PUTT_RANGES.size() - 1
	var reach: float = Clubs.PUTT_RANGES[putt_range]
	# First the flat-green strength: how far along the line it really goes.
	# Round 97: past the longest range the stroke is full power, which on
	# the flat goes `reach`, not `dist`, so the length scales from that.
	var p1 := minf(dist / reach, 1.0)
	var r1 := _putt_roll(world, from, dir, lie, putt_range, p1, dist)
	var along: float = r1["along"]
	if along > 0.2:
		out["plays"] = clampf(reach * p1 * dist / along, dist * 0.4, dist * 2.5)
	# Round 97: a putt that plays longer than the putter's longest range
	# (from the rough, or a long way up a slope) reads as "longer than
	# that", not as a made-up length of several hundred feet.
	var cap := maxf(reach, dist)
	if float(out["plays"]) > cap:
		out["plays"] = cap
		out["plays_over"] = true
	# Then at the strength that reaches the hole: the break on the way.
	var p2 := minf(float(out["plays"]) / reach, 1.0)
	var r2 := _putt_roll(world, from, dir, lie, putt_range, p2, dist)
	# Round 97: a putt that falls away sideways never gets level with the
	# hole; its break is capped at the read's limit (about 22 degrees of
	# aim off) and shown as "more than", not as the distance it rolled away.
	var lim := maxf(dist * BRK_LIMIT, 0.3)
	out["brk"] = clampf(r2["side"], -lim, lim)
	if absf(float(r2["side"])) > lim:
		out["brk_over"] = true
	return out


## Round 97: the largest break the read shows, as a share of the distance.
const BRK_LIMIT := 0.4


## One roll for putt_info: how far along `dir` it got, and how far to the
## side it was when it passed `dist` along the line (or where it stopped).
static func _putt_roll(world: HoleWorld, from: Vector3, dir: Vector2, lie: int, putt_range: int, power: float, dist: float) -> Dictionary:
	var sp := params(Clubs.PUTTER, power, lie, 0, 0.0, putt_range)
	var b := BallPhysics.new(world)
	b.use_trees = false
	b.use_cup = false
	b.step_dt = BallPhysics.DT * 2.0
	b.launch(from, dir, sp["speed"], 0.0, 0.0, 0.0)
	var right := HoleLayout.right_of(dir)
	var side := 0.0
	var passed := false
	var along := 0.0
	var side_at_far := 0.0
	var t := 0.0
	while b.is_moving() and t < 12.0:
		b.step(1.0 / 30.0)
		t += 1.0 / 30.0
		var v := Vector2(b.pos.x - from.x, b.pos.z - from.z)
		if v.dot(dir) > along:
			along = v.dot(dir)
			side_at_far = v.dot(right)
		if not passed and v.dot(dir) >= dist:
			passed = true
			side = v.dot(right)
	if not passed:
		# Round 97: where it was furthest along the line (the hole's
		# side of its path), not where it finished after falling away.
		side = side_at_far
	return {"along": along, "side": side}


## Round 94: the putt read as HUD text: [length line, break line].
static func putt_words(info: Dictionary) -> Array:
	var rise_in := float(info["rise"]) * 39.37
	var plays_ft := roundi(float(info["plays"]) * 3.281)
	var dist_ft := roundi(float(info["dist"]) * 3.281)
	var l1 := ""
	if absf(rise_in) < 1.0:
		l1 = "LEVEL"
	elif absf(rise_in) < 24.0:
		l1 = "%d IN %s" % [roundi(absf(rise_in)), "UPHILL" if rise_in > 0.0 else "DOWNHILL"]
	else:
		l1 = "%.1f FT %s" % [absf(rise_in) / 12.0, "UPHILL" if rise_in > 0.0 else "DOWNHILL"]
	if info.get("plays_over", false):
		l1 += " · PLAYS %d+ FT" % plays_ft
	elif absf(plays_ft - dist_ft) >= maxi(2, roundi(dist_ft * 0.1)) and dist_ft >= 3:
		l1 += " · PLAYS %d FT" % plays_ft
	var brk_in := float(info["brk"]) * 39.37
	var l2 := "STRAIGHT"
	if absf(brk_in) >= 2.0:
		var n := "%d IN" % roundi(absf(brk_in)) if absf(brk_in) < 24.0 else "%.1f FT" % (absf(brk_in) / 12.0)
		if info.get("brk_over", false):
			n = "%d+ FT" % floori(absf(brk_in) / 12.0) if absf(brk_in) >= 24.0 else "%d+ IN" % floori(absf(brk_in))
		l2 = "BREAKS %s %s" % [n, "LEFT TO RIGHT" if brk_in > 0.0 else "RIGHT TO LEFT"]
	return [l1, l2]


## Round 18: the putt line. Rolls a ball along the aim at `power` (the game
## passes the power that would reach the hole's distance on the flat) and
## returns the first two thirds of its path (at least 1.5 m), so most of the
## break shows and the last part of the read is still the player's.
static func putt_read(world: HoleWorld, from: Vector3, dir: Vector2, lie: int, putt_range: int, power: float, share := PUTT_SHOW[1]) -> PackedVector3Array:
	var sp := params(Clubs.PUTTER, power, lie, 0, 0.0, putt_range)
	var b := BallPhysics.new(world)
	b.use_trees = false
	b.step_dt = BallPhysics.DT * 2.0
	b.launch(from, dir, sp["speed"], 0.0, 0.0, 0.0)
	var path := PackedVector3Array([from])
	var total := 0.0
	var t := 0.0
	while b.is_moving() and t < 12.0:
		b.step(1.0 / 60.0)
		t += 1.0 / 60.0
		var last := path[path.size() - 1]
		if b.pos.distance_to(last) >= 0.3:
			total += b.pos.distance_to(last)
			path.append(b.pos)
	if b.pos.distance_to(path[path.size() - 1]) > 0.02:
		total += b.pos.distance_to(path[path.size() - 1])
		path.append(b.pos)
	var show := maxf(total * share, minf(1.5, total))
	var pts := PackedVector3Array()
	var acc := 0.0
	for i in path.size():
		if i > 0:
			acc += path[i].distance_to(path[i - 1])
		if acc > show:
			break
		var p := path[i]
		pts.append(Vector3(p.x, world.terrain.height(p.x, p.z) + 0.02, p.z))
	if pts.size() < 2:
		var q := Vector2(from.x, from.z) + dir * 1.0
		pts = PackedVector3Array([from, Vector3(q.x, world.terrain.height(q.x, q.y) + 0.02, q.y)])
	return pts
