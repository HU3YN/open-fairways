class_name HoleLayout
extends RefCounted
## Turns a hole "spec" (see CourseCatalog) into a concrete hole.
##
## Everything is described with simple 2D shapes on the ground plane
## (world X and Z): the fairway is a chain of circles of varying width,
## greens / bunkers / ponds are ellipses, the sea is half-planes and circles.
## For each shape we can compute a signed distance (SDF): negative inside,
## positive outside, in metres. The terrain height, the ground type used by
## the ball physics and the ground colours drawn by the terrain shader all
## come from the same SDFs, so what you see is what the ball feels.
##
## Coordinates: the tee is at (0, 0) and the hole plays roughly toward +Z.

enum Surf { ROUGH, FAIRWAY, GREEN, FRINGE, SAND, TEE, WATER, WASTE, OOB, FIRST_CUT, COLLECTION }
const SURF_NAMES := ["Rough", "Fairway", "Green", "Fringe", "Bunker", "Tee box", "Water", "Waste area", "Out of bounds", "First cut", "Chipping area"]

const FRINGE_W := 1.4        # width of the collar around each green (m)
const CUP_RADIUS := 0.054    # regulation cup is 4.25 in wide
const FIRST_CUT_W := 1.9     # intermediate cut between fairway and rough (m)
const GREEN_CUT_W := 1.6     # same, around the collar of each green
const TIER_W := 3.0          # half width of the slope between two green tiers
const FF_W := 4.0            # depth of a false front, measured in from the green edge
const SHADER_BUNKERS := 24   # bunker ellipses the terrain shader reads as uniforms
const FAR_SDF := 50.0        # "nowhere near" value for the per-vertex shape channels

var course_index := 0
var hole_index := 0
var course: Dictionary
var theme: Dictionary
var spec: Dictionary
var hole_name := ""
var par := 4
var yards := 400
var length_m := 360.0

var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()    # big rolling terrain
var noise2 := FastNoiseLite.new()   # small detail, coastline wobble

# Route: the centre line of the hole from tee to green (2-4 points).
var route := PackedVector2Array()
var route_cum := PackedFloat32Array()  # distance along the route at each point

# Fairway: chain of (x, z, half width).
var fair := PackedVector3Array()

# Ellipses are Vector4(centre x, centre z, radius x, radius z) plus an angle.
var green_e: Array[Vector4] = []
var green_a := PackedFloat32Array()
var bunker_e: Array[Vector4] = []
var bunker_a := PackedFloat32Array()
var bunker_c := PackedVector2Array()  # per ellipse: centre of the bunker it belongs to
var bunker_f := PackedVector2Array()  # per ellipse: direction of its raised face / bunker size
var bunker_pot := PackedByteArray()   # per ellipse: 1 = deep revetted pot bunker
# Closely mown run-off / chipping areas around the green (ellipses).
var coll_e: Array[Vector4] = []
var coll_a := PackedFloat32Array()
# Mounds (height > 0) and hollows (height < 0) around the green: x, z, radius, height.
var mounds: Array[Vector4] = []
var pond_e: Array[Vector4] = []      # all pond ellipses
var pond_a := PackedFloat32Array()
var pond_id := PackedInt32Array()    # which pond each ellipse belongs to
var pond_level := PackedFloat32Array()  # water height per pond
var pond_count := 0

var sea_planes: Array[Vector4] = []   # Vector4(point x, point z, normal x, normal z)
var sea_circles: Array[Vector3] = []  # Vector3(centre x, centre z, radius)
var has_sea := false

# Classic hole formats (spec keys "g" = green template, "f" = hole feature).
var green_tpl := ""          # "" | "redan" | "biarritz" | "punchbowl" | "stamp" | "island"
var feature := ""            # "" | "blind" | "cape" | "drivable"
var pots := false            # links-style small, deep pot bunkers (theme "pots")
var ridge_s := -1.0          # blind tee shot: distance along the route of the ridge
var ridge_h := 0.0
var island_pid := -1         # pond id that rings an island green
const ISLAND_LAND := 7.5     # dry land kept round an island green (from its edge)
## Famous-type hints for the scenery code (read-only for other scripts).
## Points along the top of the sea cliff where a low stone sea wall runs
## (spec "sea_wall": true), from the tee end to the green end.
var sea_wall_pts := PackedVector2Array()
## Spec "flowers_behind": true: centres of the planting bank behind the
## green (a raised bank, 10-20 m behind the putting surface).
var flower_bank := PackedVector2Array()

var tee_box := Vector4()     # back (championship) tee: centre x, centre z, half width, half length
var tee_angle := 0.0
var tee_pos := Vector2.ZERO  # where the ball is teed up (always the back tee)
## Every tee pad on the hole, back first: [{kind: "back"|"middle"|"forward",
## pos: Vector2 centre, dir: Vector2 along the hole, half: Vector2(half width,
## half length), h: Height of the flat top}]. Middle and forward pads are
## terrain shapes only; the ball always plays from the back tee.
var tee_pads: Array = []
var pad_box: Array[Vector4] = []     # all pads (index 0 = back tee), same layout as tee_box
var pad_ang := PackedFloat32Array()
var pad_h := PackedFloat32Array()
var green_c := Vector2.ZERO
var green_dir := Vector2(0, 1)  # direction of approach into the green
var green_slope := Vector2.ZERO # uphill vector (rise per metre)
var green_ph := Vector2.ZERO
var pin := Vector2.ZERO
# Green contours: a tier (step) across part of the green, a false front,
# and a few soft humps and dips inside it.
var tier_n := Vector2.ZERO   # uphill direction across the tier step
var tier_off := 0.0
var tier_h := 0.0            # 0 = no tier
var ff_h := 0.0              # false front drop (m), 0 = none
var humps: Array[Vector4] = []   # x, z, radius, height
# Strategy: the side of the hole (+1 right, -1 left) where the bold tee
# shot goes. Fairway bunkers guard it; the green opens up from it.
var brave_side := 1.0
var guard_side := -1.0
var last_route_s := 0.0      # along-route distance of the last base_height() call
var last_route_lat := 0.0    # and its distance from the route
var last_route_side := 0.0   # same, signed (+ = right of the route)
var green_reach := 60.0      # beyond this distance from the green centre nothing is sculpted
var coll_depth := 0.55       # how far chipping areas sit below the green surrounds

var tee_h := 20.0
var tee_flat_h := 20.0
var green_h := 20.0
var elev := 0.0

# Cached theme numbers (dictionary lookups are slow in hot loops).
var amp := 2.0
var amp2 := 0.5
var valley := 0.0
var hw := 15.0
var oob := 80.0
var waste := false

var bbox := Rect2()          # area covered by the detailed terrain
var trees: Array = []        # [{type, pos: Vector2, scale, rot, tint}]

## Round 112: the driving range. A straight, wide practice field in the
## course's own colours: a long grass tee line at the near end, the whole
## field mown, no bunkers or water, tree lines down both sides and a big
## target green 300 yards out (driving_range.gd adds the nearer target
## greens, flags, boards and mats). Built like a hole so the swing, ball,
## camera and renderer all work on it unchanged.
const RANGE_SPEC := {"n": "Driving range", "p": 5, "y": 300, "d": 0.0}
const RANGE_HW := 40.0       # half width of the mown field (m)
const RANGE_TEE_HALF := Vector2(26.0, 6.5)   # the grass tee line: half width, half depth (m)
var is_range := false


func _init(p_course: int, p_hole: int, p_range := false) -> void:
	course_index = p_course
	hole_index = p_hole
	is_range = p_range
	course = CourseCatalog.get_course(p_course)
	theme = course["theme"]
	spec = RANGE_SPEC if is_range else course["holes"][p_hole]
	hole_name = spec["n"]
	par = spec["p"]
	yards = spec["y"]
	length_m = yards * 0.9144
	elev = spec.get("e", 0.0)
	amp = theme["amp"]
	amp2 = theme["amp2"]
	valley = theme["valley"]
	hw = theme["hw"]
	oob = theme["oob"]
	waste = theme["waste"]
	tee_h = theme["base_h"]
	green_tpl = spec.get("g", "")
	feature = spec.get("f", "")
	pots = theme.get("pots", false)

	rng.seed = int(course["seed"]) * 1000 + p_hole * 7919 + 13
	if is_range:
		rng.seed = int(course["seed"]) * 1000 + 777
		# A flat field with the wide fairway and its out-of-bounds line well
		# beyond the tree lines.
		amp *= 0.35
		amp2 *= 0.4
		valley = 0.0
		hw = RANGE_HW + 4.0
		oob = hw + 40.0
	noise.seed = rng.randi()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = theme["freq"]
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise2.seed = rng.randi()
	noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise2.frequency = 0.04
	noise2.fractal_octaves = 2

	_build_route()
	_choose_strategy()
	if feature == "blind":
		# A ridge across the fairway hides the landing area from the tee.
		ridge_s = rng.randf_range(150.0, 180.0)
		ridge_h = rng.randf_range(4.0, 5.5)
	_build_fairway()
	_build_green()
	_build_tee()
	if is_range:
		has_sea = false      # no sea, ponds, extra tees, bunkers or chipping areas
	else:
		_build_sea()
		_build_water()
		_build_tee_pads()
		_build_bunkers()
		_build_surrounds()
	_sort_bunkers()
	_compute_levels()
	_compute_bbox()
	_pick_pin()
	if is_range:
		pin = green_c      # the 300-yard flag stands in the middle of its green
	_place_trees()


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

## Right-hand side of a direction (when looking along +Z, "right" is -X).
static func right_of(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)


static func ellipse_sdf(p: Vector2, e: Vector4, ang: float) -> float:
	var dx := p.x - e.x
	var dz := p.y - e.y
	var c := cos(ang)
	var s := sin(ang)
	var qx := (c * dx + s * dz) / e.z
	var qz := (-s * dx + c * dz) / e.w
	var k0 := sqrt(qx * qx + qz * qz)
	var k1x := qx / e.z
	var k1z := qz / e.w
	var k1 := sqrt(k1x * k1x + k1z * k1z)
	if k1 < 0.000001:
		return -minf(e.z, e.w)
	return k0 * (k0 - 1.0) / k1


static func _ellipse_list_sdf(p: Vector2, list: Array, angs: PackedFloat32Array) -> float:
	var best := 1e9
	for i in list.size():
		var e: Vector4 = list[i]
		# Cheap rejection: far away from this ellipse, the distance to its
		# bounding circle is a good enough answer.
		var dx := p.x - e.x
		var dz := p.y - e.y
		var big := maxf(e.z, e.w)
		var dc := sqrt(dx * dx + dz * dz) - big
		if dc > best or dc > 25.0:
			best = minf(best, dc + 1.0)
			continue
		best = minf(best, ellipse_sdf(p, e, angs[i]))
	return best


func route_point(s: float) -> Vector2:
	s = clampf(s, 0.0, route_cum[route_cum.size() - 1])
	for i in route.size() - 1:
		if s <= route_cum[i + 1] or i == route.size() - 2:
			var seg := route_cum[i + 1] - route_cum[i]
			var t := 0.0 if seg <= 0.0 else (s - route_cum[i]) / seg
			return route[i].lerp(route[i + 1], clampf(t, 0.0, 1.0))
	return route[route.size() - 1]


func route_dir(s: float) -> Vector2:
	s = clampf(s, 0.0, route_cum[route_cum.size() - 1])
	for i in route.size() - 1:
		if s <= route_cum[i + 1] or i == route.size() - 2:
			return (route[i + 1] - route[i]).normalized()
	return Vector2(0, 1)


## Returns Vector3(distance along route, lateral distance, signed lateral)
## where signed lateral is positive on the right of the route.
func route_project(p: Vector2) -> Vector3:
	var best_d2 := 1e18
	var best_s := 0.0
	var best_sign := 0.0
	for i in route.size() - 1:
		var a := route[i]
		var b := route[i + 1]
		var ab := b - a
		var l2 := ab.length_squared()
		var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var q := a + ab * t
		var d2 := p.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			best_s = route_cum[i] + sqrt(l2) * t
			best_sign = signf((p - q).dot(right_of(ab)))
	var lat := sqrt(best_d2)
	return Vector3(best_s, lat, lat * best_sign)


# ---------------------------------------------------------------------------
# Signed distance functions (negative = inside)
# ---------------------------------------------------------------------------

func fairway_sdf(p: Vector2) -> float:
	var best := 1e9
	var n := fair.size()
	if n == 0:
		return best
	if n == 1:
		return Vector2(fair[0].x, fair[0].y).distance_to(p) - fair[0].z
	for i in n - 1:
		var a := fair[i]
		var b := fair[i + 1]
		var abx := b.x - a.x
		var abz := b.y - a.y
		var apx := p.x - a.x
		var apz := p.y - a.y
		var t := clampf((apx * abx + apz * abz) / (abx * abx + abz * abz), 0.0, 1.0)
		var dx := apx - abx * t
		var dz := apz - abz * t
		var d := sqrt(dx * dx + dz * dz) - lerpf(a.z, b.z, t)
		if d < best:
			best = d
	return best


func green_sdf(p: Vector2) -> float:
	return _ellipse_list_sdf(p, green_e, green_a)


func bunker_sdf(p: Vector2) -> float:
	if bunker_e.is_empty():
		return 1e9
	return _ellipse_list_sdf(p, bunker_e, bunker_a)


## Round 52: the water surface height at p if p is in water (a pond or
## the sea), else -INF.
func water_level_at(p: Vector2, h: float) -> float:
	if has_sea and h < 0.05:
		return 0.0
	if pond_count > 0:
		var idv := [0]
		var pd := pond_sdf(p, idv)
		if pd < 0.5 and idv[0] >= 0 and h < pond_level[idv[0]] + 0.02:
			return pond_level[idv[0]]
	return -INF


## Distance to the nearest pond; also returns which pond in `out_id[0]`.
func pond_sdf(p: Vector2, out_id: Array = []) -> float:
	var best := 1e9
	var best_id := -1
	for i in pond_e.size():
		var d := ellipse_sdf(p, pond_e[i], pond_a[i])
		if pond_id[i] == island_pid:
			d = maxf(d, ISLAND_LAND - green_sdf(p))   # leave the green and a collar of land dry
		if d < best:
			best = d
			best_id = pond_id[i]
	if out_id.size() > 0:
		out_id[0] = best_id
	return best


## Rounded box (a tee pad): Vector4(centre x, centre z, half width, half length).
static func box_sdf(p: Vector2, box: Vector4, ang: float) -> float:
	var d := p - Vector2(box.x, box.y)
	var c := cos(ang)
	var s := sin(ang)
	var q := Vector2(absf(c * d.x + s * d.y), absf(-s * d.x + c * d.y))
	var r := minf(2.5, minf(box.z, box.w) * 0.6)
	var b := Vector2(box.z - r, box.w - r)
	var o := Vector2(maxf(q.x - b.x, 0.0), maxf(q.y - b.y, 0.0))
	return o.length() + minf(maxf(q.x - b.x, q.y - b.y), 0.0) - r


## Distance to the nearest tee pad (back, middle or forward).
func tee_sdf(p: Vector2) -> float:
	if pad_box.is_empty():
		return box_sdf(p, tee_box, tee_angle)
	var best := 1e9
	for i in pad_box.size():
		best = minf(best, box_sdf(p, pad_box[i], pad_ang[i]))
	return best


## Distance to the nearest tee pad other than the back tee (the shader
## draws these from a per-vertex channel).
func extra_tee_sdf(p: Vector2) -> float:
	var best := 1e9
	for i in range(1, pad_box.size()):
		best = minf(best, box_sdf(p, pad_box[i], pad_ang[i]))
	return best


## Closely mown chipping / collection areas around the green.
func coll_sdf(p: Vector2) -> float:
	if coll_e.is_empty():
		return 1e9
	return _ellipse_list_sdf(p, coll_e, coll_a)


## Nearest bunker ellipse: Vector2(signed distance, ellipse index).
func bunker_query(p: Vector2) -> Vector2:
	var best := 1e9
	var bi := -1
	for i in bunker_e.size():
		var e: Vector4 = bunker_e[i]
		var dx := p.x - e.x
		var dz := p.y - e.y
		var big := maxf(e.z, e.w)
		var dc := sqrt(dx * dx + dz * dz) - big
		if dc > best or dc > 25.0:
			continue
		var d := ellipse_sdf(p, e, bunker_a[i])
		if d < best:
			best = d
			bi = i
	return Vector2(best, bi)


## Width of the first cut at a point (a gentle wobble so it isn't a ruled line).
static func first_cut_width(p: Vector2) -> float:
	return FIRST_CUT_W + 0.35 * sin(p.x * 0.13 + p.y * 0.07) * cos(p.y * 0.11 - p.x * 0.05)


## Positive inside the sea (without the coastline wobble).
func sea_sdf(p: Vector2) -> float:
	var best := -1e9
	for pl in sea_planes:
		best = maxf(best, (p.x - pl.x) * pl.z + (p.y - pl.y) * pl.w)
	for c in sea_circles:
		best = maxf(best, c.z - p.distance_to(Vector2(c.x, c.y)))
	return best


static func waste_threshold(p: Vector2) -> float:
	return 15.0 + 5.0 * sin(p.x * 0.045) * cos(p.y * 0.038) + 3.0 * sin(p.x * 0.11 + p.y * 0.07)


# ---------------------------------------------------------------------------
# Heights
# ---------------------------------------------------------------------------

## Natural ground before greens, bunkers, ponds and cliffs are carved in.
func base_height(p: Vector2) -> float:
	var rp := route_project(p)
	last_route_s = rp.x
	last_route_lat = rp.y
	last_route_side = rp.z
	var t := clampf(rp.x / length_m, 0.0, 1.0)
	var h := tee_h + elev * smoothstep(0.08, 0.92, t)
	h += valley * smoothstep(35.0, 150.0, rp.y)
	var n := noise.get_noise_2d(p.x, p.y) * amp
	var fw := 1e9
	if rp.y < hw + 60.0:
		fw = fairway_sdf(p)
	# Fairways are smoother than the rough around them.
	var damp := lerpf(0.35, 1.0, smoothstep(-10.0, 28.0, minf(fw, rp.y - hw)))
	h += n * damp
	h += noise2.get_noise_2d(p.x * 0.7, p.y * 0.7) * amp2 * damp
	# Gentle rolls through the fairway (tens of metres long, a few dozen cm
	# high), so the mown ground reads as natural land rather than a slab.
	if fw < 25.0:
		var roll := noise.get_noise_2d(p.x * 3.3 + 311.0, p.y * 3.3 - 97.0)
		h += roll * 0.42 * (1.0 - smoothstep(-2.0, 25.0, fw)) * (0.6 + 0.4 * float(theme.get("fair_roll", 1.0)))
	if ridge_s > 0.0:
		h += ridge_h * exp(-pow((rp.x - ridge_s) / 17.0, 2.0)) * (1.0 - smoothstep(45.0, 95.0, rp.y))
	return h


func green_surface(p: Vector2) -> float:
	var d := p - green_c
	var h := green_h + d.dot(green_slope) + 0.07 * sin(p.x * 0.23 + green_ph.x) * sin(p.y * 0.19 + green_ph.y)
	if tier_h > 0.0:
		# A step between a lower and an upper tier.
		h += tier_h * smoothstep(-TIER_W, TIER_W, d.dot(tier_n) - tier_off)
	if ff_h > 0.0:
		# False front: the first few metres of the green fall back toward
		# the fairway, so an approach that comes up short rolls off.
		var dl := d.length()
		if dl > 2.0:
			var cf := -d.dot(green_dir) / dl
			if cf > 0.45:
				h -= ff_h * smoothstep(-FF_W, 0.8, green_sdf(p)) * smoothstep(0.45, 0.8, cf)
	for hm in humps:
		var hx := p.x - hm.x
		var hz := p.y - hm.y
		h += hm.w * exp(-(hx * hx + hz * hz) / (hm.z * hm.z))
	match green_tpl:
		"biarritz":
			# A deep swale across the middle of a long green.
			h -= 0.75 * exp(-pow(d.dot(green_dir) / 4.5, 2.0))
		"punchbowl":
			# A bowl: the edges rise, so shots feed toward the middle.
			h += 0.0042 * d.length_squared()
	return h


## Final ground height used for the mesh and for the ball.
func height_at(p: Vector2) -> float:
	var h := base_height(p)
	if last_route_lat < hw + 80.0:
		for i in pad_box.size():
			var td := box_sdf(p, pad_box[i], pad_ang[i])
			if td < 5.0:
				h = lerpf(pad_h[i], h, smoothstep(0.0, 5.0, td))
		if p.distance_squared_to(green_c) < green_reach * green_reach:
			var gd := green_sdf(p)
			if gd < 10.0:
				# The green sits on a slightly raised pad: a defined shoulder,
				# then the surrounds fall away.
				h = lerpf(green_surface(p), h, smoothstep(0.0, 10.0, gd))
			if gd > FRINGE_W:
				var w := smoothstep(FRINGE_W, FRINGE_W + 3.5, gd)
				if not coll_e.is_empty():
					var cd := coll_sdf(p)
					if cd < 4.0:
						# Chipping areas are shaved hollows below the green.
						h -= coll_depth * (1.0 - smoothstep(-5.0, 4.0, cd)) * w
				for m in mounds:
					var mx := p.x - m.x
					var mz := p.y - m.y
					var r2 := (mx * mx + mz * mz) / (m.z * m.z)
					if r2 < 6.0:
						h += m.w * exp(-r2) * w
			if green_tpl == "punchbowl" and gd > 1.5 and gd < 17.0:
				# Grassy mounds ring the bowl.
				h += 1.7 * sin((gd - 1.5) / 15.5 * PI) * (0.8 + 0.2 * sin(p.x * 0.3 + p.y * 0.2))
		if not bunker_e.is_empty():
			var bq := bunker_query(p)
			var bd := bq.x
			if bd < 4.3:
				var bi := int(bq.y)
				var pot := bunker_pot[bi] == 1
				# 0 on the side the shot comes from, 1 on the far side, where
				# the face is built up so the sand shows to the player.
				var f := clampf((p - bunker_c[bi]).dot(bunker_f[bi]), 0.0, 1.0)
				if bd < 0.0:
					if pot:
						# Steep revetted face (deeper still round a postage stamp).
						h -= (1.65 if green_tpl == "stamp" else 1.35) * smoothstep(0.0, 1.3, -bd)
					else:
						h -= 0.85 * smoothstep(0.0, 2.4, -bd) * (1.0 - 0.35 * f)
				else:
					var lw := 1.8 if pot else 1.8 + 2.4 * f
					if bd < lw:
						var lh := (0.3 + 0.25 * f) if pot else (0.16 + 0.5 * f)
						h += lh * sin(bd / lw * PI)
	if pond_count > 0:
		var idv := [0]
		var pd := pond_sdf(p, idv)
		if pd < 9.0 and idv[0] >= 0:
			var lv := pond_level[idv[0]]
			if idv[0] == island_pid:
				# Island green: a built-up bank with a near-vertical edge
				# (it reads as a bulkhead) and a slightly raised rim.
				if pd < 0.0:
					h = lv - 0.35 - minf(2.3, -pd * 1.4)
				else:
					var rim := 0.14 * sin(clampf(pd / 1.4, 0.0, 1.0) * PI)
					h = maxf(minf(h, lv + 0.75 + pd * 0.45), lv + 0.75) + rim
			elif pd < 0.0:
				h = lv + 0.35 - minf(2.6, -pd * 0.45)
			else:
				# Next to a green the bank is steeper, so the water doesn't
				# eat into the putting surface.
				var bslope := 0.33
				if p.distance_squared_to(green_c) < green_reach * green_reach:
					bslope = lerpf(0.8, 0.33, smoothstep(FRINGE_W + 1.0, 12.0, green_sdf(p)))
				var bank := lv + 0.35 + pd * bslope
				h = minf(h, lerpf(bank, h, smoothstep(0.0, 9.0, pd)))
	if has_sea:
		var sd := sea_sdf(p) + noise2.get_noise_2d(p.x * 0.5, p.y * 0.5) * 6.0
		if sd > -16.0:
			h = lerpf(h, -5.0, smoothstep(-16.0, 4.0, sd))
	return h


## Cheaper height for the far-away scenery (no golf features).
func outer_height(p: Vector2) -> float:
	var rp := route_project(p)
	var t := clampf(rp.x / length_m, 0.0, 1.0)
	var h := tee_h + elev * smoothstep(0.08, 0.92, t)
	h += valley * smoothstep(35.0, 150.0, rp.y)
	h += valley * 2.5 * smoothstep(250.0, 900.0, rp.y)
	h += noise.get_noise_2d(p.x, p.y) * amp
	h += noise.get_noise_2d(p.x * 0.23 + 500.0, p.y * 0.23) * amp * 3.0 * smoothstep(150.0, 600.0, rp.y)
	if has_sea:
		var sd := sea_sdf(p) + noise2.get_noise_2d(p.x * 0.5, p.y * 0.5) * 6.0
		if sd > -16.0:
			h = lerpf(h, -5.0, smoothstep(-16.0, 4.0, sd))
	return h


## Ground type at a point. Pass the ground height if you already know it.
func surface_at(p: Vector2, h: float) -> int:
	var rp := route_project(p)
	if has_sea and h < 0.05:
		return Surf.WATER
	if pond_count > 0:
		var idv := [0]
		var pd := pond_sdf(p, idv)
		if pd < 0.5 and idv[0] >= 0 and h < pond_level[idv[0]] + 0.02:
			return Surf.WATER
	if rp.y > oob or not bbox.has_point(p):
		return Surf.OOB
	if bunker_sdf(p) < 0.0:
		return Surf.SAND
	var gd := green_sdf(p)
	if gd < 0.0:
		return Surf.GREEN
	if gd < FRINGE_W:
		return Surf.FRINGE
	var td := tee_sdf(p)
	if td < 0.0:
		return Surf.TEE
	var fw := fairway_sdf(p)
	if fw < 0.0:
		return Surf.FAIRWAY
	if gd < 40.0 and coll_sdf(p) < 0.0:
		return Surf.COLLECTION
	var fcw := first_cut_width(p)
	if fw < fcw or gd < FRINGE_W + GREEN_CUT_W:
		return Surf.FIRST_CUT
	if waste and fw > waste_threshold(p) and gd > 12.0 and td > 8.0:
		return Surf.WASTE
	return Surf.ROUGH


func pond_level_at(p: Vector2) -> float:
	var idv := [0]
	pond_sdf(p, idv)
	return pond_level[idv[0]] if idv[0] >= 0 else -100.0


# ---------------------------------------------------------------------------
# Generation steps
# ---------------------------------------------------------------------------

func _build_route() -> void:
	var L := length_m
	var d := Vector2(0, 1)
	var dog: float = spec.get("d", 0.0)
	var dog2: float = spec.get("d2", 0.0)
	route = PackedVector2Array([Vector2.ZERO])
	if is_range:
		route.append(d * L * 0.5)
		route.append(d * L)
	elif par == 3:
		d = d.rotated(rng.randf_range(-0.07, 0.07))
		route.append(d * L)
	elif par == 5 and absf(dog2) > 0.01:
		var c1 := rng.randf_range(228.0, 248.0)
		var c2 := c1 + (L - c1) * rng.randf_range(0.46, 0.55)
		var p1 := d * c1
		var d2 := d.rotated(deg_to_rad(dog * 55.0))
		var p2 := p1 + d2 * (c2 - c1)
		var d3 := d2.rotated(deg_to_rad(dog2 * 55.0))
		route.append(p1)
		route.append(p2)
		route.append(p2 + d3 * (L - c2))
	else:
		var c := clampf(L * 0.58, 205.0, 255.0)
		if par == 5:
			c = rng.randf_range(236.0, 256.0)
		var ang := dog * 55.0
		if absf(dog) < 0.01:
			ang = rng.randf_range(-5.0, 5.0)
		var p1 := d * c
		var d2 := d.rotated(deg_to_rad(ang))
		route.append(p1)
		route.append(p1 + d2 * (L - c))
	route_cum = PackedFloat32Array([0.0])
	for i in range(1, route.size()):
		route_cum.append(route_cum[i - 1] + route[i - 1].distance_to(route[i]))
	green_c = route[route.size() - 1]
	green_dir = (route[route.size() - 1] - route[route.size() - 2]).normalized()


func _build_fairway() -> void:
	fair = PackedVector3Array()
	var L := length_m
	var s0: float
	var s1: float
	if is_range:
		# Mown from just in front of the tee line to the far green.
		var sr := 12.0
		while true:
			var wr := RANGE_HW * (1.0 + noise2.get_noise_2d(sr * 0.4, 91.0) * 0.08)
			fair.append(Vector3(0.0, sr, wr))
			if sr >= L - 6.0:
				break
			sr = minf(sr + 22.0, L - 6.0)
		return
	if par == 3:
		if spec.get("w", "") == "carry" or spec.get("s", "") in ["carry", "inlet"] or green_tpl == "island":
			return
		s0 = L - 42.0
		s1 = L - 12.0
		if spec.get("w", "") == "creek":
			s0 = L - 24.0   # just a short apron between the creek and the green
	else:
		# Rough (and the forward tees) before the fairway starts, as on a
		# tour course where the fairway begins well out from the back tee.
		s0 = rng.randf_range(72.0, 98.0)
		s1 = L - 12.0
	var s := s0
	while true:
		var pt := route_point(s)
		var r := right_of(route_dir(s))
		var lat := noise2.get_noise_2d(s * 0.5, 33.0) * 6.0
		var w := hw
		if par >= 4:
			w *= 1.0 + 0.16 * exp(-pow((s - 245.0) / 35.0, 2.0))
		if par == 5:
			w *= 1.0 + 0.10 * exp(-pow((s - (L - 110.0)) / 35.0, 2.0))
		w = lerpf(w, hw * 0.78, smoothstep(L - 95.0, L - 20.0, s))
		if par == 3:
			w = 9.5
			lat *= 0.3
		lat *= smoothstep(L, L - 60.0, s)  # fairway lines up with the green at the end
		w *= 1.0 + noise2.get_noise_2d(s * 0.4, 91.0) * 0.2
		fair.append(Vector3(pt.x + r.x * lat, pt.y + r.y * lat, w))
		if s >= s1:
			break
		s = minf(s + 22.0, s1)


func _build_green() -> void:
	var rz := rng.randf_range(14.0, 17.0)
	var rx := rng.randf_range(11.0, 14.0)
	if par == 3:
		rz = rng.randf_range(12.5, 15.0)
		rx = rng.randf_range(10.5, 13.0)
	elif par == 5:
		rz = rng.randf_range(15.0, 18.0)
	var across := right_of(green_dir)
	var ang := atan2(across.y, across.x)
	green_e.clear()
	green_e.append(Vector4(green_c.x, green_c.y, rx, rz))
	green_a = PackedFloat32Array([ang])
	var off := across * rng.randf_range(-0.5, 0.5) * rx + green_dir * rng.randf_range(-0.4, 0.4) * rz
	green_e.append(Vector4(green_c.x + off.x, green_c.y + off.y, rx * rng.randf_range(0.55, 0.75), rz * rng.randf_range(0.55, 0.75)))
	green_a.append(ang + rng.randf_range(-0.4, 0.4))
	green_slope = green_dir.rotated(rng.randf_range(-1.1, 1.1)) * rng.randf_range(0.008, 0.02) * float(theme.get("green_tilt", 1.0))
	green_ph = Vector2(rng.randf() * TAU, rng.randf() * TAU)
	_apply_green_template(across)
	_build_green_contours(across)
	pin = green_c   # the real pin is picked once the whole hole exists (_pick_pin)
	green_reach = maxf(green_e[0].z, green_e[0].w) + 42.0


## Classic green shapes. Each replaces the random green above with a known
## architectural type (they are generic golf-design templates, not copies
## of any real hole).
func _apply_green_template(across: Vector2) -> void:
	match green_tpl:
		"redan":
			# Long, narrow green set on a diagonal from front-right to back-left,
			# falling away from the front: play a running shot that feeds left.
			var u := (green_dir - across).normalized()
			green_e.clear()
			green_e.append(Vector4(green_c.x, green_c.y, 21.0, 9.5))
			green_a = PackedFloat32Array([atan2(u.y, u.x)])
			green_slope = -u * 0.022 + across * 0.004
		"biarritz":
			# Very long green with a swale across its middle.
			var ang := atan2(across.y, across.x)
			green_e.clear()
			green_e.append(Vector4(green_c.x, green_c.y, 11.5, 27.0))
			green_a = PackedFloat32Array([ang])
			green_slope = green_dir * 0.004
		"punchbowl":
			var ang := atan2(across.y, across.x)
			green_e.clear()
			green_e.append(Vector4(green_c.x, green_c.y, 14.0, 15.5))
			green_a = PackedFloat32Array([ang])
			green_slope *= 0.35
		"stamp":
			# A tiny "postage stamp" green ringed by deep bunkers.
			var ang := atan2(across.y, across.x)
			green_e.clear()
			green_e.append(Vector4(green_c.x, green_c.y, 5.8, 7.4))
			green_a = PackedFloat32Array([ang])
		"island":
			var ang := atan2(across.y, across.x)
			green_e.clear()
			green_e.append(Vector4(green_c.x, green_c.y, 13.0, 14.5))
			green_a = PackedFloat32Array([ang])
			green_slope *= 0.6


## Tiers, false fronts and soft internal humps. Bolder on short holes
## (wedge approaches), gentler where a long iron or wood comes in.
func _build_green_contours(across: Vector2) -> void:
	tier_h = 0.0
	ff_h = 0.0
	humps.clear()
	var short_hole := (par == 3 and yards < 175) or feature == "drivable"
	var long_in := (par == 3 and yards >= 205) or par == 5
	var water_front: bool = spec.get("w", "") == "front"
	var rx := green_e[0].z
	var rz := green_e[0].w
	if green_tpl == "":
		var p_tier := 0.6 if short_hole else (0.35 if long_in else 0.5)
		if rng.randf() < p_tier:
			var a := rng.randf()
			var ext := rz
			if a < 0.6:
				# Back tier higher than the front (sometimes the other way).
				tier_n = green_dir.rotated(rng.randf_range(-0.4, 0.4))
				if rng.randf() < 0.2:
					tier_n = -tier_n
			else:
				# Side tier: one half of the green sits up.
				tier_n = (across * (-1.0 if rng.randf() < 0.5 else 1.0)).rotated(rng.randf_range(-0.3, 0.3))
				ext = rx
			tier_off = rng.randf_range(-0.22, 0.22) * ext
			tier_h = rng.randf_range(0.4, 0.7) * (1.0 if short_hole else 0.85)
			# Keep the rest of the green calmer around a tier.
			green_slope *= 0.8
		if not water_front and not long_in and rng.randf() < (0.55 if short_hole else 0.35):
			ff_h = rng.randf_range(0.3, 0.45)
	if green_tpl != "stamp" and green_tpl != "island":
		var nh := rng.randi_range(1, 3)
		for i in nh:
			var off := across * rng.randf_range(-0.6, 0.6) * rx + green_dir * rng.randf_range(-0.6, 0.6) * rz
			var hh := rng.randf_range(0.08, 0.2) * (1.0 if rng.randf() < 0.65 else -1.0)
			humps.append(Vector4(green_c.x + off.x, green_c.y + off.y, rng.randf_range(3.0, 5.5), hh))


func _choose_strategy() -> void:
	var dog: float = spec.get("d", 0.0)
	if absf(dog) > 0.12:
		# Cutting the corner of a dogleg is the bold line.
		brave_side = signf(dog)
	else:
		brave_side = -1.0 if rng.randf() < 0.5 else 1.0
	guard_side = -brave_side


## Slope (rise per metre) of the putting surface at a point.
func green_slope_at(p: Vector2) -> float:
	var e := 0.6
	var dx := green_surface(p + Vector2(e, 0)) - green_surface(p - Vector2(e, 0))
	var dz := green_surface(p + Vector2(0, e)) - green_surface(p - Vector2(0, e))
	return Vector2(dx, dz).length() / (2.0 * e)


## Is this a fair place to cut a hole? Flat enough (about 3 % at most once
## `steepen` is applied), off the tier step and off the false front.
func pin_ok(p: Vector2, edge: float, steepen := 1.0) -> bool:
	var gd := green_sdf(p)
	if gd > -edge:
		return false
	if tier_h > 0.0 and absf((p - green_c).dot(tier_n) - tier_off) < TIER_W + 1.6:
		return false
	if ff_h > 0.0:
		var d := p - green_c
		if d.length() > 1.0 and -d.normalized().dot(green_dir) > 0.4 and gd > -(FF_W + 1.8):
			return false
	if green_tpl == "biarritz" and absf((p - green_c).dot(green_dir)) < 7.0:
		return false
	var sl := green_slope_at(p) * steepen
	for k in 4:
		var q := p + Vector2(1.4, 0).rotated(k * PI * 0.5)
		sl = maxf(sl, green_slope_at(q) * steepen)
	return sl <= 0.031


func _pick_pin() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = rng.seed * 17 + 3
	var rx := green_e[0].z
	var rz := green_e[0].w
	var best := green_c
	var best_sl := 1e9
	for i in 120:
		var cand := green_c + Vector2(r.randf_range(-0.75, 0.75) * rx, r.randf_range(-0.75, 0.75) * rz).rotated(green_a[0])
		if green_sdf(cand) > -3.5:
			continue
		if pin_ok(cand, 3.5):
			pin = cand
			return
		# Fall back to the flattest spot found.
		var sl := green_slope_at(cand)
		if sl < best_sl:
			best_sl = sl
			best = cand
	pin = best


## Championship setup: moves the pin to a tougher spot near the edge of the
## green (a different one each round) and steepens the green a little, so
## putts break more and run on. Uses its own random generator, so the rest
## of the hole stays exactly the same. Call it before HoleWorld.create().
func set_championship_pin(round_no: int, tough := 1.0) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = rng.seed * 31 + round_no * 977 + 5
	var across := right_of(green_dir)
	var rx := green_e[0].z
	var rz := green_e[0].w
	var steepen := 1.0 + 0.12 * tough
	# Inside the green but only 2.2-3.2 m from its edge (normal pins keep 3.5 m+).
	var lo := -3.2
	var hi := -2.2
	var best := pin
	var best_score := -1e9
	for i in 120:
		var cand := green_c + across * r.randf_range(-0.85, 0.85) * rx + green_dir * r.randf_range(-0.85, 0.85) * rz
		var sd := green_sdf(cand)
		if sd > hi or sd < lo - 1.5:
			continue
		# Never on a tier step, a false front or a steep spot.
		if not pin_ok(cand, 2.2, steepen):
			continue
		# Prefer spots tucked toward a bunker or the back of the green.
		var score := -absf(sd - (lo + hi) * 0.5)
		score -= minf(bunker_sdf(cand), 20.0) * 0.08
		score += r.randf() * 0.6
		if score > best_score:
			best_score = score
			best = cand
	pin = best
	green_slope *= steepen


func _build_tee() -> void:
	var d := route_dir(0.0)
	var across := right_of(d)
	tee_angle = atan2(across.y, across.x)
	var c := -d * 3.0
	tee_box = Vector4(c.x, c.y, 5.5, 11.0)
	if is_range:
		tee_box = Vector4(c.x, c.y, RANGE_TEE_HALF.x, RANGE_TEE_HALF.y)
	tee_pos = Vector2.ZERO
	pad_box = [tee_box]
	pad_ang = PackedFloat32Array([tee_angle])
	tee_pads = [{"kind": "back", "pos": Vector2(c.x, c.y), "dir": d, "half": Vector2(tee_box.z, tee_box.w), "h": 0.0}]


## Middle and forward tee pads, stepped up the hole from the back tee.
## Forward tees sit a little toward the inside of a dogleg, so the hole
## plays straighter and shorter for them.
func _build_tee_pads() -> void:
	var plan := []
	if par == 3:
		var sm := rng.randf_range(20.0, 27.0)
		plan = [["middle", sm, rng.randf_range(-2.5, 2.5), Vector2(4.5, 6.0)],
			["forward", sm + rng.randf_range(17.0, 24.0), rng.randf_range(-4.0, 4.0), Vector2(4.0, 5.0)]]
	else:
		var sm := rng.randf_range(24.0, 32.0)
		plan = [["middle", sm, rng.randf_range(-3.0, 3.0), Vector2(4.5, 6.5)],
			["forward", sm + rng.randf_range(22.0, 30.0), brave_side * rng.randf_range(0.0, 5.0), Vector2(4.0, 5.5)]]
	var last_s := 8.0
	for pl in plan:
		var s_at: float = pl[1]
		var half: Vector2 = pl[3]
		s_at = maxf(s_at, last_s + half.y + 5.0)
		var ok := false
		for tries in 8:
			var d := route_dir(s_at)
			var c: Vector2 = route_point(s_at) + right_of(d) * float(pl[2])
			var big := maxf(half.x, half.y)
			var clear := fairway_sdf(c) > half.y + 5.0
			if pond_count > 0 and pond_sdf(c) < big + 8.0:
				clear = false
			if has_sea and sea_sdf(c) > -(big + 14.0):
				clear = false
			if clear:
				var across := right_of(d)
				var ang := atan2(across.y, across.x)
				pad_box.append(Vector4(c.x, c.y, half.x, half.y))
				pad_ang.append(ang)
				tee_pads.append({"kind": pl[0], "pos": c, "dir": d, "half": half, "h": 0.0})
				last_s = s_at + half.y
				ok = true
				break
			s_at -= 3.0
			if s_at < last_s + half.y + 3.0:
				break
		if not ok:
			break


func _build_sea() -> void:
	var mode: String = spec.get("s", "")
	sea_planes.clear()
	sea_circles.clear()
	if mode == "":
		has_sea = false
		return
	has_sea = true
	var u := green_c.normalized()
	var ru := right_of(u)
	if mode == "carry":
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var L := green_c.length()
		var mid := green_c * 0.5
		var cc := mid + ru * side * 0.33 * L
		sea_circles.append(Vector3(cc.x, cc.y, 0.40 * L))
		var pp := ru * side * 0.62 * L
		var nn := ru * side
		sea_planes.append(Vector4(pp.x, pp.y, nn.x, nn.y))
	elif mode == "inlet":
		# Cliff-top par 3: the tee and the green sit on two headlands with
		# an ocean inlet between them, open to the sea on one side.
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		if spec.has("ss"):
			side = signf(float(spec["ss"]))
		var L := green_c.length()
		var cc := green_c * 0.5 + ru * side * 0.1 * L
		sea_circles.append(Vector3(cc.x, cc.y, 0.31 * L))
		var pp := ru * side * 0.3 * L
		var nn := ru * side
		sea_planes.append(Vector4(pp.x, pp.y, nn.x, nn.y))
	else:
		var side := -1.0 if mode == "left" else 1.0
		var ext := 0.0
		for f in fair:
			ext = maxf(ext, side * Vector2(f.x, f.y).dot(ru) + f.z)
		for e in green_e:
			ext = maxf(ext, side * Vector2(e.x, e.y).dot(ru) + maxf(e.z, e.w))
		for p in route:
			ext = maxf(ext, side * p.dot(ru) + hw)
		var off := ext + rng.randf_range(32.0, 44.0)
		if spec.get("sea_wall", false):
			# The hole hugs the shore: the cliff edge (and its old stone
			# wall) runs just off the fairway.
			off = ext + rng.randf_range(21.0, 24.0)
		var pp := ru * side * off
		var nn := ru * side
		sea_planes.append(Vector4(pp.x, pp.y, nn.x, nn.y))
		if spec.get("sea_wall", false):
			_build_sea_wall(nn)


## Points along the cliff top, about 20 m in from the sea line, where the
## scenery code can run a low stone wall.
func _build_sea_wall(nn: Vector2) -> void:
	sea_wall_pts = PackedVector2Array()
	var s := 30.0
	while s <= length_m + 40.0:
		var p := route_point(minf(s, length_m)) + route_dir(minf(s, length_m)) * maxf(s - length_m, 0.0)
		# Same noisy coast line as height_at(), so the wall follows the
		# real cliff top.
		var q := p + nn * (-sea_sdf(p) - 17.0)
		for it in 2:
			var sd := sea_sdf(q) + noise2.get_noise_2d(q.x * 0.5, q.y * 0.5) * 6.0
			q += nn * (-17.0 - sd)
		sea_wall_pts.append(q)
		s += 10.0


func _add_pond_ellipse(c: Vector2, rx: float, rz: float, ang: float) -> void:
	pond_e.append(Vector4(c.x, c.y, rx, rz))
	pond_a.append(ang)
	pond_id.append(pond_count)


func _build_water() -> void:
	var mode: String = spec.get("w", "")
	var L := length_m
	var gr := maxf(green_e[0].z, green_e[0].w)
	match mode:
		"carry":
			var sc := L * rng.randf_range(0.46, 0.54)
			var along := clampf(L * 0.2, 20.0, 40.0)
			along = minf(along, L - gr - 12.0 - sc)
			var c := route_point(sc) + right_of(route_dir(sc)) * rng.randf_range(-6.0, 6.0)
			var across := right_of(route_dir(sc))
			var ang := atan2(across.y, across.x)
			_add_pond_ellipse(c, rng.randf_range(30.0, 42.0), along, ang)
			var c2 := c + across * rng.randf_range(-14.0, 14.0) + route_dir(sc) * rng.randf_range(-6.0, 4.0)
			_add_pond_ellipse(c2, rng.randf_range(16.0, 24.0), along * 0.8, ang + rng.randf_range(-0.5, 0.5))
			pond_count += 1
		"front":
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			if spec.has("ws"):
				side = signf(float(spec["ws"]))
			var across := right_of(green_dir)
			var c := green_c - green_dir * (green_e[0].w + 13.0) + across * side * rng.randf_range(7.0, 12.0)
			var ang := atan2(across.y, across.x)
			_add_pond_ellipse(c, rng.randf_range(17.0, 23.0), rng.randf_range(9.0, 12.0), ang)
			_add_pond_ellipse(c + across * side * 14.0 + green_dir * 6.0, rng.randf_range(9.0, 13.0), rng.randf_range(8.0, 11.0), ang + 0.6 * side)
			pond_count += 1
		"side_l", "side_r":
			var side := -1.0 if mode == "side_l" else 1.0
			var sc := rng.randf_range(200.0, 250.0)
			sc = minf(sc, L - 140.0)
			var d := route_dir(sc)
			var c := route_point(sc) + right_of(d) * side * (hw * 1.15 + 17.0)
			var ang := atan2(d.y, d.x)
			_add_pond_ellipse(c, rng.randf_range(50.0, 64.0), rng.randf_range(14.0, 18.0), ang)
			_add_pond_ellipse(c + d * 30.0 + right_of(d) * side * 5.0, rng.randf_range(20.0, 28.0), rng.randf_range(11.0, 15.0), ang + 0.3 * side)
			pond_count += 1
		"gside":
			# Water down one whole side of the green and the last stretch of
			# fairway: the bold play (and the drive at a short par 4) has
			# to flirt with it.
			var side := guard_side
			if spec.has("ws"):
				side = signf(float(spec["ws"]))
			var across := right_of(green_dir)
			var ang := atan2(green_dir.y, green_dir.x)
			var c := green_c + across * side * (green_e[0].z + FRINGE_W + 13.5) - green_dir * 4.0
			_add_pond_ellipse(c, rng.randf_range(27.0, 32.0), rng.randf_range(10.0, 12.0), ang)
			var c2 := c - green_dir * 34.0 + across * side * 3.0
			_add_pond_ellipse(c2, rng.randf_range(20.0, 25.0), rng.randf_range(9.0, 11.0), ang - 0.15 * side)
			pond_count += 1
		"creek":
			var sc := L - rng.randf_range(150.0, 172.0)
			if par == 3:
				# Short par 3 over a creek just short of the green.
				sc = L - gr - 15.0
			var d := route_dir(sc)
			var r := right_of(d)
			var c := route_point(sc)
			var ang := atan2(r.y, r.x)
			for k in [-1, 0, 1]:
				var cc: Vector2 = c + r * (k * 52.0) + d * (rng.randf_range(-4.0, 4.0) + k * k * 3.0)
				_add_pond_ellipse(cc, 32.0, rng.randf_range(4.8, 6.0), ang + rng.randf_range(-0.12, 0.12))
			pond_count += 1
	if green_tpl == "island":
		island_pid = pond_count
		var gr2 := maxf(green_e[0].z, green_e[0].w)
		_add_pond_ellipse(green_c, gr2 + 24.0, gr2 + 22.0, green_a[0])
		pond_count += 1
		# (The scenery code adds a timber bulkhead and a footbridge.)
	if feature == "cape":
		# Water cuts diagonally into the inside of the dogleg off the tee:
		# the more of it you carry, the shorter the hole plays.
		var dog: float = spec.get("d", 0.0)
		var side := 1.0 if dog >= 0.0 else -1.0
		var sc := minf(rng.randf_range(165.0, 185.0), L - 150.0)
		var d := route_dir(sc)
		var c := route_point(sc) + right_of(d) * side * (hw * 0.55 + 15.0)
		var u := d.rotated(-side * 0.65)
		var ang := atan2(u.y, u.x)
		_add_pond_ellipse(c, 62.0, 17.0, ang)
		_add_pond_ellipse(c - u * 30.0 + right_of(d) * side * 10.0, 26.0, 14.0, ang + 0.3 * side)
		pond_count += 1


func _bunker_ok(c: Vector2, r: float) -> bool:
	if pond_count > 0 and pond_sdf(c) < r + 4.0:
		return false
	if green_sdf(c) < r * 0.5:
		return false
	if tee_sdf(c) < r + 6.0:
		return false
	if has_sea and sea_sdf(c) > -(r + 22.0):
		return false
	return true


func _push_bunker(e: Vector4, ang: float, c: Vector2, fdir: Vector2, pot: bool) -> void:
	bunker_e.append(e)
	bunker_a.append(ang)
	bunker_c.append(c)
	bunker_f.append(fdir)
	bunker_pot.append(1 if pot else 0)


## One bunker built from a main ellipse plus a few smaller lobes and the odd
## finger, so its edge is scalloped and irregular rather than a clean oval.
## `play_from` is where shots come from: the face away from it is built up.
func _add_bunker_complex(c: Vector2, along: Vector2, rl: float, rw: float, play_from: Vector2, lobes: int, near_green := false) -> void:
	var ang := atan2(along.y, along.x)
	var face := (c - play_from).normalized()
	var fdir := face / (maxf(rl, rw) * 1.15)
	_push_bunker(Vector4(c.x, c.y, rl, rw), ang, c, fdir, false)
	for k in lobes:
		var th := rng.randf() * TAU
		var local := Vector2(cos(th) * rl, sin(th) * rw) * rng.randf_range(0.5, 0.78)
		var lc := c + local.rotated(ang)
		var lrl := rl * rng.randf_range(0.32, 0.52)
		var lrw := rw * rng.randf_range(0.55, 0.85)
		if near_green and green_sdf(lc) < maxf(lrl, lrw) + FRINGE_W + 0.9:
			continue
		if pond_count > 0 and pond_sdf(lc) < maxf(lrl, lrw) + 3.0:
			continue
		_push_bunker(Vector4(lc.x, lc.y, lrl, lrw), ang + rng.randf_range(-0.8, 0.8), c, fdir, false)
	if lobes >= 2 and rng.randf() < 0.6:
		# A narrow finger of sand reaching out from the edge.
		var th := rng.randf() * TAU
		var edge_pt := Vector2(cos(th) * rl, sin(th) * rw).rotated(ang)
		var fc := c + edge_pt * 0.95
		var fl := maxf(rl, rw) * rng.randf_range(0.35, 0.5)
		var fw2 := minf(rl, rw) * rng.randf_range(0.25, 0.35)
		if not (near_green and green_sdf(fc) < fl + FRINGE_W + 0.9):
			_push_bunker(Vector4(fc.x, fc.y, fl, fw2), atan2(edge_pt.y, edge_pt.x), c, fdir, false)


func _add_pot(c: Vector2, r: float, play_from: Vector2) -> void:
	var face := (c - play_from).normalized()
	_push_bunker(Vector4(c.x, c.y, r, r * rng.randf_range(0.85, 1.0)), rng.randf() * TAU, c, face / (r * 1.1), true)


## How far from the green centre its edge is in direction `u`.
func _green_edge(u: Vector2) -> float:
	var edge := 0.0
	while edge < 40.0 and green_sdf(green_c + u * edge) < 0.0:
		edge += 0.5
	return edge


## Direction out of the green: `a_deg` from the front (0 = straight back
## down the line of play, 180 = behind), on `side` (+1 right, -1 left).
func _green_out(a_deg: float, side: float) -> Vector2:
	return (-green_dir).rotated(deg_to_rad(-side * a_deg))


func _approach_from() -> Vector2:
	return green_c - green_dir * 120.0


func _greenside_bunker(a_deg: float, side: float, rl: float, rw: float, lobes: int) -> bool:
	var u := _green_out(a_deg, side)
	var edge := _green_edge(u)
	var c := green_c + u * (edge + FRINGE_W + 1.3 + rw)
	if not _bunker_ok(c, rw + 2.0) or bunker_sdf(c) < rw + 2.5:
		return false
	_add_bunker_complex(c, right_of(u), rl, rw, _approach_from(), lobes, true)
	return true


func _greenside_pot(a_deg: float, side: float, r: float, gap := 0.6) -> bool:
	var u := _green_out(a_deg, side)
	var edge := _green_edge(u)
	var c := green_c + u * (edge + FRINGE_W + gap + r)
	if not _bunker_ok(c, r + 1.0) or bunker_sdf(c) < r + 2.0:
		return false
	_add_pot(c, r, _approach_from())
	return true


## Fairway centre and half width nearest to distance `s` along the route.
func _fair_at(s: float) -> Vector3:
	var p := route_point(s)
	if fair.is_empty():
		return Vector3(p.x, p.y, hw)
	var best := fair[0]
	var bd := 1e9
	for f in fair:
		var d := Vector2(f.x, f.y).distance_squared_to(p)
		if d < bd:
			bd = d
			best = f
	return best


## A point beside (lat = +-1 at the fairway edge) or across the fairway.
func _fair_point(s: float, lat: float) -> Vector2:
	var f := _fair_at(s)
	return Vector2(f.x, f.y) + right_of(route_dir(s)) * lat * f.z


func _fairway_bunker(s: float, lat: float, rl: float, rw: float, lobes: int, across := false) -> bool:
	if s < 60.0 or s > length_m - 40.0:
		return false
	var c := _fair_point(s, lat)
	var r := maxf(rl, rw)
	if not _bunker_ok(c, r * 0.6 + 2.0) or bunker_sdf(c) < r * 0.6 + 3.0:
		return false
	var d := route_dir(s)
	_add_bunker_complex(c, right_of(d) if across else d, rl, rw, route_point(maxf(s - 200.0, 0.0)), lobes)
	return true


func _fairway_pot(s: float, lat: float, r: float) -> bool:
	if s < 60.0 or s > length_m - 30.0:
		return false
	var c := _fair_point(s, lat)
	if not _bunker_ok(c, r + 1.0) or bunker_sdf(c) < r + 4.0:
		return false
	_add_pot(c, r, route_point(maxf(s - 200.0, 0.0)))
	return true


## Is this par 5 reachable in two (so the green gets guarded harder)?
func _reachable_five() -> bool:
	return par == 5 and yards <= 565


## Should the front of the green stay open for a running shot?
func _open_front() -> bool:
	if spec.get("w", "") == "front" or green_tpl == "stamp" or green_tpl == "island":
		return false
	if (par == 3 and yards >= 200) or (par == 5 and not _reachable_five()) or (par == 4 and yards >= 470):
		return true
	return rng.randf() < 0.2


## Links bunkering: small, deep, round pots. They guard the pin side of the
## green, pinch the bold side of the driving zone, and cross the lay-up
## area on the par 5s.
func _build_pot_bunkers() -> void:
	var L := length_m
	var gs := guard_side
	var bs := brave_side
	var open_front := _open_front()
	# Greenside: the guard side gets most of them; the bold side stays open.
	var plan := [
		[rng.randf_range(48.0, 66.0) if open_front else rng.randf_range(15.0, 32.0), gs],
		[rng.randf_range(75.0, 100.0), gs],
		[rng.randf_range(125.0, 150.0), gs],
		[rng.randf_range(140.0, 170.0), bs],
	]
	if not open_front:
		plan.append([rng.randf_range(30.0, 50.0), bs])
	var want := rng.randi_range(3, 5)
	var placed := 0
	if green_tpl == "stamp":
		# Six deep pots tight round a tiny green: miss it and you're in one.
		var a0 := rng.randf_range(8.0, 22.0)
		for k in 6:
			_greenside_pot(a0 + k * 60.0 + rng.randf_range(-6.0, 6.0), 1.0, rng.randf_range(2.0, 2.5), 0.25)
		placed = want
	for pl in plan:
		if placed >= want:
			break
		if _greenside_pot(pl[0], pl[1], rng.randf_range(2.0, 2.9)):
			placed += 1
	if green_tpl == "redan":
		# The deep bunker guarding the front-left of the diagonal green.
		var u := (-green_dir - right_of(green_dir)).normalized()
		var edge := _green_edge(u)
		_add_pot(green_c + u * (edge + FRINGE_W + 3.0), 3.4, _approach_from())
	if par == 3:
		return
	if feature == "drivable":
		# Pots short of the green catch the drive that is nearly perfect.
		_fairway_pot(L - rng.randf_range(30.0, 45.0), gs * rng.randf_range(0.2, 0.6), 2.4)
		_fairway_pot(L - rng.randf_range(50.0, 65.0), -gs * rng.randf_range(0.1, 0.5), 2.2)
		_fairway_pot(rng.randf_range(185.0, 205.0), bs * rng.randf_range(0.8, 1.1), 2.3)
		return
	var s_land := minf(rng.randf_range(235.0, 272.0) * 0.9144, L - 125.0)
	if s_land > 150.0:
		# A cluster pinching the bold side of the landing zone.
		var n := rng.randi_range(2, 3)
		for k in n:
			_fairway_pot(s_land + k * rng.randf_range(9.0, 14.0), bs * rng.randf_range(0.55, 1.05), rng.randf_range(2.0, 2.6))
		# One in the fairway on the safe side, a little further on.
		if rng.randf() < 0.7:
			_fairway_pot(minf(s_land + rng.randf_range(25.0, 40.0), L - 110.0), -bs * rng.randf_range(0.2, 0.6), rng.randf_range(1.9, 2.4))
	if spec.get("cl", false) or rng.randf() < 0.2:
		# Centre-line pot: pick a side.
		_fairway_pot(minf(rng.randf_range(255.0, 280.0) * 0.9144, L - 120.0), rng.randf_range(-0.12, 0.12), 2.5)
	if par == 5:
		var s_lay := L - rng.randf_range(90.0, 118.0)
		if spec.get("x", false) or rng.randf() < 0.6:
			# A line of pots across the lay-up area, open on the bold side.
			for k in 3:
				_fairway_pot(s_lay + k * 4.0, -bs * (0.85 - 0.45 * k), rng.randf_range(2.0, 2.4))
		else:
			_fairway_pot(s_lay, gs * rng.randf_range(0.4, 0.9), 2.4)
		if _reachable_five():
			_fairway_pot(L - rng.randf_range(24.0, 36.0), gs * rng.randf_range(0.15, 0.45), 2.6)


func _build_bunkers() -> void:
	bunker_e.clear()
	bunker_a = PackedFloat32Array()
	bunker_c = PackedVector2Array()
	bunker_f = PackedVector2Array()
	bunker_pot = PackedByteArray()
	if pots:
		_build_pot_bunkers()
		return
	var L := length_m
	var desert: bool = theme["kind"] == "desert"
	var gs := guard_side
	var bs := brave_side
	var open_front := _open_front()
	# Greenside: the main bunker guards the front corner on the guard side
	# (set back off the front when the front is open for a running shot),
	# a second one wraps round that side. The bold side mostly stays open,
	# with a chipping area instead (see _build_surrounds).
	var front_a := rng.randf_range(50.0, 66.0) if open_front else rng.randf_range(16.0, 34.0)
	_greenside_bunker(front_a, gs, rng.randf_range(8.5, 12.0), rng.randf_range(3.6, 5.0), 3)
	_greenside_bunker(rng.randf_range(98.0, 125.0), gs, rng.randf_range(6.5, 9.5), rng.randf_range(3.0, 4.2), 2)
	var extra := rng.randi_range(0, 2) - (1 if desert else 0)
	if par == 3 and yards < 175:
		extra += 1
	var opts := [[rng.randf_range(128.0, 160.0), bs, 5.5, 3.0, 1]]
	if not open_front:
		opts.append([rng.randf_range(32.0, 50.0), bs, 6.0, 3.2, 1])
	opts.append([180.0 + rng.randf_range(-15.0, 15.0), 1.0, 5.0, 2.8, 1])
	for i in mini(extra, opts.size()):
		var o: Array = opts[i]
		_greenside_bunker(o[0], o[1], float(o[2]) * rng.randf_range(0.9, 1.3), float(o[3]) * rng.randf_range(0.9, 1.25), o[4])
	if green_tpl == "redan":
		var u := (-green_dir - right_of(green_dir)).normalized()
		var edge := _green_edge(u)
		var c := green_c + u * (edge + FRINGE_W + 3.5)
		if bunker_sdf(c) > 2.0:
			_add_bunker_complex(c, right_of(u), 8.0, 3.6, _approach_from(), 1, true)
	if green_tpl == "stamp":
		for k in 5:
			var u := (-green_dir).rotated(TAU * k / 5.0 + 0.3)
			var edge := _green_edge(u)
			var c := green_c + u * (edge + FRINGE_W + 3.0)
			if _bunker_ok(c, 3.0) and bunker_sdf(c) > 1.0:
				_add_bunker_complex(c, right_of(u), 4.5, 2.6, _approach_from(), 1, true)
	if green_tpl == "island":
		# One small pot of sand on the island, behind on the guard side.
		var u := _green_out(150.0, guard_side)
		var edge := _green_edge(u)
		_add_bunker_complex(green_c + u * (edge + FRINGE_W + 2.6), right_of(u), 4.0, 1.9, _approach_from(), 1, true)
	if par == 3:
		return
	if feature == "drivable":
		# The green end is where the trouble is: sand short on the guard
		# side catches a driver that isn't quite there, and one beside the
		# lay-up zone keeps the safe play honest.
		_fairway_bunker(L - rng.randf_range(32.0, 48.0), gs * rng.randf_range(0.35, 0.75), rng.randf_range(9.0, 12.0), rng.randf_range(3.5, 4.5), 2)
		_fairway_bunker(rng.randf_range(180.0, 200.0), bs * rng.randf_range(0.95, 1.15), rng.randf_range(8.0, 11.0), rng.randf_range(3.2, 4.2), 2)
		return
	# Driving zone (230-290 yd from the back tee): a big bunker pinches the
	# bold side, where the best angle in is. The safe side is open, but
	# leaves a longer, worse-angled approach over the greenside sand.
	var s_land := minf(rng.randf_range(232.0, 270.0) * 0.9144, L - 125.0)
	if s_land > 150.0:
		_fairway_bunker(s_land, bs * rng.randf_range(0.85, 1.1), rng.randf_range(11.0, 15.0), rng.randf_range(4.0, 5.5), 3)
		if rng.randf() < 0.45:
			_fairway_bunker(s_land + rng.randf_range(30.0, 40.0), bs * rng.randf_range(1.0, 1.2), rng.randf_range(6.0, 9.0), rng.randf_range(3.0, 4.0), 2)
		if rng.randf() < 0.55 and not desert:
			# Through the fairway on the safe side, for the long hitter.
			_fairway_bunker(minf(s_land + rng.randf_range(30.0, 45.0), L - 110.0), -bs * rng.randf_range(1.05, 1.25), rng.randf_range(7.0, 10.0), rng.randf_range(3.0, 4.0), 2)
	if spec.get("cl", false):
		# Centre-line bunker: go left or right of it.
		_fairway_bunker(minf(rng.randf_range(258.0, 280.0) * 0.9144, L - 120.0), rng.randf_range(-0.12, 0.12), rng.randf_range(5.0, 6.5), rng.randf_range(3.0, 3.8), 1)
	if par == 5:
		var s_lay := L - rng.randf_range(88.0, 118.0)
		if spec.get("x", false) or rng.randf() < 0.4:
			# Cross bunkers laid diagonally over the lay-up, open on the bold side.
			for k in 3:
				_fairway_bunker(s_lay + k * 7.0, -bs * (0.8 - 0.5 * k), rng.randf_range(6.5, 8.5), rng.randf_range(2.8, 3.4), 1, true)
		else:
			_fairway_bunker(s_lay, gs * rng.randf_range(0.9, 1.1), rng.randf_range(9.0, 12.0), rng.randf_range(3.5, 4.5), 2)
		if _reachable_five():
			# Going for it in two means carrying sand short of the green.
			_fairway_bunker(L - rng.randf_range(26.0, 38.0), gs * rng.randf_range(0.3, 0.6), rng.randf_range(7.0, 9.0), rng.randf_range(3.2, 4.0), 2, true)


## Chipping areas, mounds and hollows: the ground around the green is
## shaped, not flat. Chipping areas sit on the open (bold) side and
## behind, where bunkers don't; mounds frame the green between them.
func _build_surrounds() -> void:
	coll_e.clear()
	coll_a = PackedFloat32Array()
	mounds.clear()
	if green_tpl == "island":
		return
	var desert: bool = theme["kind"] == "desert"
	coll_depth = rng.randf_range(0.5, 0.75) if pots else rng.randf_range(0.4, 0.65)
	var spots := [[rng.randf_range(68.0, 105.0), brave_side], [rng.randf_range(165.0, 195.0), 1.0]]
	if pots or rng.randf() < 0.35:
		spots.append([rng.randf_range(115.0, 145.0), guard_side])
	if green_tpl == "stamp":
		spots = [[rng.randf_range(160.0, 200.0), 1.0]]
	var flowers: bool = spec.get("flowers_behind", false)
	if flowers:
		spots = [[rng.randf_range(68.0, 105.0), brave_side]]
	for sp in spots:
		var u := _green_out(sp[0], sp[1])
		var edge := _green_edge(u)
		var rr := rng.randf_range(4.5, 7.0)
		var rt := rng.randf_range(8.0, 13.0)
		var c := green_c + u * (edge + FRINGE_W + rr * 0.55)
		if bunker_sdf(c) < rr + 1.0:
			continue
		if pond_count > 0 and pond_sdf(c) < rr + 6.0:
			continue
		if has_sea and sea_sdf(c) > -(rr + 16.0):
			continue
		var t := right_of(u)
		coll_e.append(Vector4(c.x, c.y, rt, rr))
		coll_a.append(atan2(t.y, t.x) + rng.randf_range(-0.25, 0.25))
	var nm := rng.randi_range(5, 7) if pots else (rng.randi_range(2, 4) if desert else rng.randi_range(3, 5))
	var hfac := 1.2 if pots else (0.8 if desert else 1.0)
	var tries := 0
	while mounds.size() < nm and tries < nm * 5:
		tries += 1
		var a := rng.randf_range(-180.0, 180.0)
		if absf(a) < 38.0:
			continue   # keep the run-up in front of the green clear
		var u := _green_out(absf(a), signf(a))
		var edge := _green_edge(u)
		var mr := rng.randf_range(3.5, 6.5)
		var c := green_c + u * (edge + rng.randf_range(5.5, 11.0))
		if bunker_sdf(c) < mr * 0.7 or coll_sdf(c) < mr * 0.4 or fairway_sdf(c) < 0.0:
			continue
		if pond_count > 0 and pond_sdf(c) < mr + 5.0:
			continue
		if has_sea and sea_sdf(c) > -(mr + 14.0):
			continue
		var mh := rng.randf_range(0.5, 1.2) * hfac
		if rng.randf() < 0.22:
			mh = -rng.randf_range(0.35, 0.65)   # a grassy hollow
		mounds.append(Vector4(c.x, c.y, mr, mh))
	flower_bank = PackedVector2Array()
	if flowers:
		# A raised bank wrapping round the back of the green, for a bed of
		# flowering shrubs (planted by the scenery code).
		for k in 5:
			var u := _green_out(180.0 + (k - 2) * 24.0, 1.0)
			var c := green_c + u * (_green_edge(u) + rng.randf_range(12.5, 15.0))
			if pond_count > 0 and pond_sdf(c) < 10.0:
				continue
			mounds.append(Vector4(c.x, c.y, rng.randf_range(7.0, 8.5), rng.randf_range(1.3, 1.8)))
			flower_bank.append(c)


## Put the smallest ellipses first: the shader reads the first 24 as exact
## shapes and the rest from a per-vertex channel, which suits big, smooth
## bunker bodies better than small round pots.
func _sort_bunkers() -> void:
	var n := bunker_e.size()
	if n <= SHADER_BUNKERS:
		return
	var idx := []
	for i in n:
		idx.append(i)
	var sizes := []
	for i in n:
		sizes.append(minf(bunker_e[i].z, bunker_e[i].w) * maxf(bunker_e[i].z, bunker_e[i].w))
	idx.sort_custom(func(a, b): return sizes[a] < sizes[b] or (sizes[a] == sizes[b] and a < b))
	var e2: Array[Vector4] = []
	var a2 := PackedFloat32Array()
	var c2 := PackedVector2Array()
	var f2 := PackedVector2Array()
	var p2 := PackedByteArray()
	for i in idx:
		e2.append(bunker_e[i])
		a2.append(bunker_a[i])
		c2.append(bunker_c[i])
		f2.append(bunker_f[i])
		p2.append(bunker_pot[i])
	bunker_e = e2
	bunker_a = a2
	bunker_c = c2
	bunker_f = f2
	bunker_pot = p2


## Distance to the bunker ellipses the shader can't hold as uniforms.
func extra_bunker_sdf(p: Vector2) -> float:
	var best := 1e9
	for i in range(SHADER_BUNKERS, bunker_e.size()):
		best = minf(best, ellipse_sdf(p, bunker_e[i], bunker_a[i]))
	return best


func _fair_half_width(s: float) -> float:
	var p := route_point(s)
	var best := hw
	var bd := 1e9
	for f in fair:
		var d := Vector2(f.x, f.y).distance_to(p)
		if d < bd:
			bd = d
			best = f.z
	return best


func _compute_levels() -> void:
	tee_flat_h = base_height(tee_pos) + 0.5
	pad_h = PackedFloat32Array([tee_flat_h])
	for i in range(1, pad_box.size()):
		var hh := base_height(Vector2(pad_box[i].x, pad_box[i].y)) + 0.4
		pad_h.append(hh)
		tee_pads[i]["h"] = hh
	tee_pads[0]["h"] = tee_flat_h
	green_h = base_height(green_c) + 0.45
	pond_level = PackedFloat32Array()
	for k in pond_count:
		var lowest := 1e9
		for i in pond_e.size():
			if pond_id[i] != k:
				continue
			var e: Vector4 = pond_e[i]
			for j in 24:
				var a := TAU * j / 24.0
				var q := Vector2(cos(a) * (e.z + 4.0), sin(a) * (e.w + 4.0)).rotated(pond_a[i])
				lowest = minf(lowest, base_height(Vector2(e.x, e.y) + q))
		pond_level.append(lowest - 0.8)


func _compute_bbox() -> void:
	var r := Rect2(route[0], Vector2.ZERO)
	for p in route:
		r = r.expand(p)
	for e in pond_e:
		r = r.expand(Vector2(e.x, e.y))
	var m := oob + 28.0
	r = r.grow(m)
	# Snap to a 16 m grid so the detailed and the far terrain line up.
	var x0 := floorf(r.position.x / 16.0) * 16.0
	var z0 := floorf(r.position.y / 16.0) * 16.0
	var x1 := ceilf(r.end.x / 16.0) * 16.0
	var z1 := ceilf(r.end.y / 16.0) * 16.0
	bbox = Rect2(x0, z0, x1 - x0, z1 - z0)


func _place_trees() -> void:
	trees = []
	var types: Array = theme["tree_types"]
	var dens: float = theme["tree_density"]
	var cell := 7.0
	var x := bbox.position.x
	while x < bbox.end.x:
		var z := bbox.position.y
		while z < bbox.end.y:
			var p := Vector2(x + rng.randf_range(0.0, cell), z + rng.randf_range(0.0, cell))
			z += cell
			var rp := route_project(p)
			if rp.y > oob + 22.0:
				continue
			if rp.y < hw + 9.0:
				continue
			var clear := 12.0 + noise2.get_noise_2d(p.x, p.y) * 4.0
			if fairway_sdf(p) < clear:
				continue
			if green_sdf(p) < 14.0 or tee_sdf(p) < 9.0:
				continue
			if bunker_sdf(p) < 4.0:
				continue
			if pond_count > 0 and pond_sdf(p) < 6.0:
				continue
			if has_sea and sea_sdf(p) > -22.0:
				continue
			# Keep the last 120 m in front of the green clear.
			var to_green := p.distance_to(green_c)
			if rp.x > length_m - 120.0 and rp.y < hw + 16.0 and to_green > 10.0:
				continue
			var f := noise.get_noise_2d(p.x * 2.3 + 100.0, p.y * 2.3) * 0.5 + 0.5
			var prob := dens * (0.3 + 0.7 * smoothstep(0.35, 0.72, f)) * (0.55 + 0.45 * smoothstep(hw + 10.0, hw + 40.0, rp.y))
			if rng.randf() > prob:
				continue
			var t: String = types[rng.randi() % types.size()]
			trees.append({
				"type": t, "pos": p, "scale": rng.randf_range(0.7, 1.4),
				"rot": rng.randf() * TAU, "tint": rng.randf_range(0.85, 1.12),
			})
		x += cell


## Suggested aim point for a shot of `carry` metres from `from`.
## On doglegs this follows the route instead of aiming through the trees.
func aim_point(from: Vector2, carry: float) -> Vector2:
	var to_pin := from.distance_to(pin)
	if carry >= to_pin * 0.96:
		return pin
	var rp := route_project(from)
	var s := rp.x
	# March along the route until we are `carry` away from the ball.
	var best := pin
	var step := 4.0
	var cur := s
	while cur < length_m:
		var q := route_point(cur)
		if q.distance_to(from) >= carry:
			best = q
			break
		cur += step
	return best
