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

enum Surf { ROUGH, FAIRWAY, GREEN, FRINGE, SAND, TEE, WATER, WASTE, OOB }
const SURF_NAMES := ["Rough", "Fairway", "Green", "Fringe", "Bunker", "Tee box", "Water", "Waste area", "Out of bounds"]

const FRINGE_W := 1.4        # width of the collar around each green (m)
const CUP_RADIUS := 0.054    # regulation cup is 4.25 in wide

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

var tee_box := Vector4()     # centre x, centre z, half width, half length
var tee_angle := 0.0
var tee_pos := Vector2.ZERO  # where the ball is teed up
var green_c := Vector2.ZERO
var green_dir := Vector2(0, 1)  # direction of approach into the green
var green_slope := Vector2.ZERO # uphill vector (rise per metre)
var green_ph := Vector2.ZERO
var pin := Vector2.ZERO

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


func _init(p_course: int, p_hole: int) -> void:
	course_index = p_course
	hole_index = p_hole
	course = CourseCatalog.get_course(p_course)
	theme = course["theme"]
	spec = course["holes"][p_hole]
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
	if feature == "blind":
		# A ridge across the fairway hides the landing area from the tee.
		ridge_s = rng.randf_range(150.0, 180.0)
		ridge_h = rng.randf_range(4.0, 5.5)
	_build_fairway()
	_build_green()
	_build_tee()
	_build_sea()
	_build_water()
	_build_bunkers()
	_compute_levels()
	_compute_bbox()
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


## Distance to the nearest pond; also returns which pond in `out_id[0]`.
func pond_sdf(p: Vector2, out_id: Array = []) -> float:
	var best := 1e9
	var best_id := -1
	for i in pond_e.size():
		var d := ellipse_sdf(p, pond_e[i], pond_a[i])
		if pond_id[i] == island_pid:
			d = maxf(d, 9.0 - green_sdf(p))   # leave the green and a collar of land dry
		if d < best:
			best = d
			best_id = pond_id[i]
	if out_id.size() > 0:
		out_id[0] = best_id
	return best


func tee_sdf(p: Vector2) -> float:
	var d := p - Vector2(tee_box.x, tee_box.y)
	var c := cos(tee_angle)
	var s := sin(tee_angle)
	var q := Vector2(absf(c * d.x + s * d.y), absf(-s * d.x + c * d.y))
	var r := 2.5
	var b := Vector2(tee_box.z - r, tee_box.w - r)
	var o := Vector2(maxf(q.x - b.x, 0.0), maxf(q.y - b.y, 0.0))
	return o.length() + minf(maxf(q.x - b.x, q.y - b.y), 0.0) - r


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
	if ridge_s > 0.0:
		h += ridge_h * exp(-pow((rp.x - ridge_s) / 17.0, 2.0)) * (1.0 - smoothstep(45.0, 95.0, rp.y))
	return h


func green_surface(p: Vector2) -> float:
	var d := p - green_c
	var h := green_h + d.dot(green_slope) + 0.07 * sin(p.x * 0.23 + green_ph.x) * sin(p.y * 0.19 + green_ph.y)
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
	var near_route := route_project(p).y < hw + 80.0
	if near_route:
		var td := tee_sdf(p)
		if td < 5.0:
			h = lerpf(tee_flat_h, h, smoothstep(0.0, 5.0, td))
		var gd := green_sdf(p)
		if gd < 11.0:
			h = lerpf(green_surface(p), h, smoothstep(0.0, 11.0, gd))
		if green_tpl == "punchbowl" and gd > 1.5 and gd < 17.0:
			# Grassy mounds ring the bowl.
			h += 1.7 * sin((gd - 1.5) / 15.5 * PI) * (0.8 + 0.2 * sin(p.x * 0.3 + p.y * 0.2))
		var bd := bunker_sdf(p)
		if bd < 1.8:
			if bd < 0.0:
				if pots:
					h -= 1.35 * smoothstep(0.0, 1.3, -bd)   # steep revetted face
				else:
					h -= 0.85 * smoothstep(0.0, 2.4, -bd)
			else:
				h += (0.3 if pots else 0.18) * sin(bd / 1.8 * PI)
	if pond_count > 0:
		var idv := [0]
		var pd := pond_sdf(p, idv)
		if pd < 9.0 and idv[0] >= 0:
			var lv := pond_level[idv[0]]
			if pd < 0.0:
				h = lv + 0.35 - minf(2.6, -pd * 0.45)
			else:
				var bank := lv + 0.35 + pd * 0.33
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
	if par == 3:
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
	if par == 3:
		if spec.get("w", "") == "carry" or spec.get("s", "") == "carry" or green_tpl == "island":
			return
		s0 = L - 42.0
		s1 = L - 12.0
	else:
		s0 = rng.randf_range(32.0, 52.0)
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
	# Pin: somewhere comfortably inside the green.
	pin = green_c
	for i in 40:
		var cand := green_c + across * rng.randf_range(-0.6, 0.6) * rx + green_dir * rng.randf_range(-0.6, 0.6) * rz
		if green_sdf(cand) < -3.5:
			pin = cand
			break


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
			green_e.append(Vector4(green_c.x, green_c.y, 7.0, 9.0))
			green_a = PackedFloat32Array([ang])
		"island":
			var ang := atan2(across.y, across.x)
			green_e.clear()
			green_e.append(Vector4(green_c.x, green_c.y, 13.0, 14.5))
			green_a = PackedFloat32Array([ang])
			green_slope *= 0.6
	if green_tpl != "":
		pin = green_c
		for i in 40:
			var rx := green_e[0].z
			var rz := green_e[0].w
			var cand := green_c + Vector2(rng.randf_range(-0.6, 0.6) * rx, rng.randf_range(-0.6, 0.6) * rz).rotated(green_a[0])
			if green_sdf(cand) < -2.5:
				pin = cand
				break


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
	# Inside the green but only 2.2-3.2 m from its edge (normal pins keep 3.5 m+).
	var lo := -3.2
	var hi := -2.2
	var best := pin
	var best_score := -1e9
	for i in 80:
		var cand := green_c + across * r.randf_range(-0.85, 0.85) * rx + green_dir * r.randf_range(-0.85, 0.85) * rz
		var sd := green_sdf(cand)
		if sd > hi or sd < lo - 1.5:
			continue
		# Prefer spots tucked toward a bunker or the back of the green.
		var score := -absf(sd - (lo + hi) * 0.5)
		score -= minf(bunker_sdf(cand), 20.0) * 0.08
		score += r.randf() * 0.6
		if score > best_score:
			best_score = score
			best = cand
	pin = best
	green_slope *= 1.0 + 0.12 * tough


func _build_tee() -> void:
	var d := route_dir(0.0)
	var across := right_of(d)
	tee_angle = atan2(across.y, across.x)
	var c := -d * 3.0
	tee_box = Vector4(c.x, c.y, 5.5, 11.0)
	tee_pos = Vector2.ZERO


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
		var pp := ru * side * off
		var nn := ru * side
		sea_planes.append(Vector4(pp.x, pp.y, nn.x, nn.y))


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
		"creek":
			var sc := L - rng.randf_range(150.0, 172.0)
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


func _add_bunker(c: Vector2, along_axis: Vector2, rl: float, rw: float) -> void:
	var ang := atan2(along_axis.y, along_axis.x)
	bunker_e.append(Vector4(c.x, c.y, rl, rw))
	bunker_a.append(ang)
	var off := along_axis * rl * rng.randf_range(-0.6, 0.6) - right_of(along_axis) * rng.randf_range(-1.5, 1.5)
	bunker_e.append(Vector4(c.x + off.x, c.y + off.y, rl * rng.randf_range(0.45, 0.7), rw * rng.randf_range(0.7, 1.1)))
	bunker_a.append(ang + rng.randf_range(-0.5, 0.5))


func _add_pot(c: Vector2, r: float) -> void:
	bunker_e.append(Vector4(c.x, c.y, r, r * rng.randf_range(0.85, 1.0)))
	bunker_a.append(rng.randf() * TAU)


## Links bunkering: small, deep, round pots around the green and scattered
## across the driving zone (some right in the fairway).
func _build_pot_bunkers() -> void:
	var L := length_m
	var greenside := rng.randi_range(3, 5)
	if green_tpl == "stamp":
		greenside = 6
	var tries := 0
	var placed := 0
	while placed < greenside and tries < 40:
		tries += 1
		var u := (-green_dir).rotated(rng.randf_range(-PI, PI) * (0.85 if green_tpl != "stamp" else 1.0))
		var edge := 0.0
		while edge < 30.0 and green_sdf(green_c + u * edge) < 0.0:
			edge += 0.5
		var r := rng.randf_range(2.0, 2.9)
		var c := green_c + u * (edge + FRINGE_W + 0.6 + r)
		if not _bunker_ok(c, r + 1.0) or bunker_sdf(c) < r + 2.0:
			continue
		_add_pot(c, r)
		placed += 1
	if green_tpl == "redan":
		# The deep bunker guarding the front-left of the diagonal green.
		var u := (-green_dir - right_of(green_dir)).normalized()
		var edge := 0.0
		while edge < 30.0 and green_sdf(green_c + u * edge) < 0.0:
			edge += 0.5
		_add_pot(green_c + u * (edge + FRINGE_W + 3.0), 3.4)
	if par == 3:
		return
	var n := rng.randi_range(4, 7)
	for i in n:
		var s := rng.randf_range(180.0, 290.0)
		if s > L - 90.0:
			continue
		var d := route_dir(s)
		var r := rng.randf_range(1.9, 2.6)
		var lat := rng.randf_range(-1.15, 1.15) * _fair_half_width(s)
		var c := route_point(s) + right_of(d) * lat
		if _bunker_ok(c, r + 1.0) and bunker_sdf(c) > r + 6.0:
			_add_pot(c, r)
	if par == 5:
		for i in 3:
			var s := L - rng.randf_range(70.0, 130.0)
			var c := route_point(s) + right_of(route_dir(s)) * rng.randf_range(-1.0, 1.0) * _fair_half_width(s)
			if _bunker_ok(c, 3.5) and bunker_sdf(c) > 8.0:
				_add_pot(c, rng.randf_range(2.0, 2.6))


func _build_bunkers() -> void:
	bunker_e.clear()
	bunker_a = PackedFloat32Array()
	if pots:
		_build_pot_bunkers()
		return
	var L := length_m
	# Greenside bunkers hug the green edge.
	var angles := [-38.0, 38.0, -85.0, 85.0, 150.0, -150.0, 0.0]
	var want := rng.randi_range(2, 4)
	if theme["kind"] == "desert":
		want = rng.randi_range(1, 3)
	# Shuffle the candidate angles with our seeded generator.
	for i in range(angles.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = angles[i]
		angles[i] = angles[j]
		angles[j] = tmp
	var placed := 0
	for a in angles:
		if placed >= want:
			break
		var u := (-green_dir).rotated(deg_to_rad(a))
		var edge := 0.0
		while edge < 30.0 and green_sdf(green_c + u * edge) < 0.0:
			edge += 0.5
		var radial := rng.randf_range(3.5, 5.0)
		var c := green_c + u * (edge + FRINGE_W + 1.6 + radial)
		if not _bunker_ok(c, radial + 2.0):
			continue
		_add_bunker(c, right_of(u), rng.randf_range(7.0, 11.0), radial)
		placed += 1
	if green_tpl == "redan":
		var u := (-green_dir - right_of(green_dir)).normalized()
		var edge := 0.0
		while edge < 30.0 and green_sdf(green_c + u * edge) < 0.0:
			edge += 0.5
		var c := green_c + u * (edge + FRINGE_W + 3.5)
		if bunker_sdf(c) > 2.0:
			_add_bunker(c, right_of(u), 8.0, 3.6)
	if green_tpl == "stamp":
		for k in 5:
			var u := (-green_dir).rotated(TAU * k / 5.0 + 0.3)
			var edge := 0.0
			while edge < 30.0 and green_sdf(green_c + u * edge) < 0.0:
				edge += 0.5
			var c := green_c + u * (edge + FRINGE_W + 3.0)
			if _bunker_ok(c, 3.0) and bunker_sdf(c) > 1.0:
				_add_bunker(c, right_of(u), 4.5, 2.6)
	if par == 3:
		return
	# Fairway bunkers around the driving zone.
	var n := rng.randi_range(1, 3)
	for i in n:
		var s := rng.randf_range(212.0, 268.0)
		if s > L - 120.0:
			continue
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var d := route_dir(s)
		var r := right_of(d)
		var c := route_point(s) + r * side * (_fair_half_width(s) + rng.randf_range(-1.0, 3.0))
		if _bunker_ok(c, 6.0):
			_add_bunker(c, d, rng.randf_range(8.0, 13.0), rng.randf_range(3.5, 5.0))
	if par == 5:
		var s := L - rng.randf_range(85.0, 120.0)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var d := route_dir(s)
		var c := route_point(s) + right_of(d) * side * (_fair_half_width(s) + rng.randf_range(0.0, 2.0))
		if _bunker_ok(c, 6.0):
			_add_bunker(c, d, rng.randf_range(8.0, 12.0), rng.randf_range(3.5, 5.0))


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
