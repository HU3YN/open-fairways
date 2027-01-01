class_name CourseFurniture
extends Node3D
## The small things that make a hole look looked-after, as on the courses
## the professionals play:
##
## * The tee complex: marker pairs for each set of tees (black, blue, white),
##   a tee sign (stone or timber, by course) with the hole number, par, the
##   yardage of each set and a little map of the hole, a ball washer, a
##   bench, a bin, a divot box with a sand bottle and a yardage plate in the
##   turf by the markers.
## * Yardages: posts at the fairway's edge, coloured plates in the middle of
##   the fairway (100 red, 150 white, 200 blue) and sprinkler heads with the
##   yardage to the middle of the green on them.
## * Stakes: yellow round water you must carry, red beside water and the
##   sea, white along the out-of-bounds line.
## * A cart path from the tee down one side of the hole to behind the green,
##   with curbs where carts turn and small direction signs.
## * Rakes beside (and in the bigger) bunkers.
## * On High and Ultra: divots and pitch marks on the tee and in the landing
##   area of the fairway.
##
## Everything is placed with the hole's own shape functions (fairway_sdf,
## green_sdf, bunker_sdf, pond_sdf, tee_sdf, sea_sdf) and ground type
## (Terrain.surface_cell), so it follows any change to how holes are made.
## Things stay off greens, bunkers, water, tees and away from the hittable
## trees, and they keep clear of the other groups' tee, the clubhouse
## (course_life.gd) and the grandstands (gallery.gd): the build waits one
## frame so those are already there.
##
## Cheap on Balanced: stakes, sprinkler heads and plates are MultiMeshes in
## 64 m squares, small props fade out by distance (visibility ranges), and
## the wear marks are only built on High and Ultra.

const CELL := 64.0
## How far small props stay drawn, per quality (Balanced, High, Ultra).
const PROP_RANGE := [90.0, 140.0, 200.0]
const SMALL_RANGE := [45.0, 70.0, 100.0]
const WEAR_RANGE := [0.0, 45.0, 65.0]
const DIVOTS := [0, 70, 140]
const PITCH_MARKS := [0, 40, 80]

const TEE_COLS := {
	"black": Color(0.07, 0.07, 0.08), "blue": Color(0.1, 0.27, 0.72),
	"white": Color(0.93, 0.93, 0.9), "red": Color(0.85, 0.1, 0.07),
}
const STAKE_RED := Color(0.86, 0.12, 0.08)
const STAKE_YELLOW := Color(0.95, 0.78, 0.1)
const STAKE_WHITE := Color(0.94, 0.94, 0.92)

var world: HoleWorld
var layout: HoleLayout
var terrain: Terrain
var theme: Dictionary
var quality := 1
var rng := RandomNumberGenerator.new()
var side := -1.0             # -1 = left of the hole, +1 = right: where the path and tee furniture go
var stats := {}
## Tee boxes found along the line of play: [{"s0", "s1", "half_w"}], s from the ball's tee spot.
var tee_boxes: Array = []
var tee_sets: Array = []      # [{"name", "col", "yards", "s"}], back to front
var path_line := PackedVector2Array()
var extra_paths: Array = []        # round 68: other paved cart ways (PackedVector2Array each)

var _d0 := Vector2(0, 1)
var _r0 := Vector2(-1, 0)
var _taken: Array[Vector3] = []
var _life: Node = null
var _gallery: Node = null
var _mm := {}                 # "mesh|cell" -> [mesh, xforms, colors, range]
var _built := false
## Round 95: set before build() to have every placed thing listed in
## `placed` ({"kind", "xf", "aabb"} in world space) for
## tools/furniture_audit.gd. Off in the game.
var record := false
var placed: Array = []
## Round 97: what the player's cart can't drive through: the upright props
## (Vector3(x, z, radius) each: signs, the ball washer, bench, bin and divot
## box, yardage posts) and the practice green with its collar.
var solids: Array[Vector3] = []
var solid_kinds: PackedStringArray = []
var pg_center := Vector2.INF
var _pg_ax := Vector2.RIGHT
var _pg_az := Vector2.DOWN


func setup(p_world: HoleWorld) -> void:
	world = p_world
	layout = world.layout
	terrain = world.terrain
	theme = world.theme
	quality = clampi(world.quality, 0, 2)
	rng.seed = layout.rng.seed + 4243
	name = "CourseFurniture"


func _ready() -> void:
	# Wait for the clubhouse and other groups (course_life.gd) and the crowd
	# (gallery.gd), which are made just after the hole, so we can keep clear.
	build.call_deferred()


## Builds everything (once). Safe to call directly when nothing else is
## coming (for example in a test).
func build() -> void:
	if _built or world == null:
		return
	_built = true
	var t0 := Time.get_ticks_usec()
	_life = world.get_node_or_null("CourseLife")
	if world.get_parent():
		_gallery = world.get_parent().get_node_or_null("Gallery")
	_d0 = layout.route_dir(0.0)
	_r0 = HoleLayout.right_of(_d0)
	_scan_tees()
	side = _choose_side()
	_build_tee_complex()
	_build_yardages()
	_build_stakes()
	_build_cart_path()
	_build_club_lot()
	# Round 117: since round 111 the player's cart drives a championship's
	# path too; the gallery (placed before the path existed) steps off it.
	if _gallery and is_instance_valid(_gallery) and _gallery.has_method("keep_off_path"):
		_gallery.call("keep_off_path", [path_line] + extra_paths)
	_build_practice_green()
	_purge_stakes_on_paths()
	_build_rakes()
	_build_landmarks()
	if quality >= 1:
		_build_wear()
	_flush()
	stats["ms"] = (Time.get_ticks_usec() - t0) / 1000.0


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

func _g3(p: Vector2) -> Vector3:
	return Vector3(p.x, terrain.height(p.x, p.y), p.y)


## Basis that turns a model's front (+Z) toward dir.
static func _face(dir: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(dir.x, dir.y))


## Basis facing dir and leaning with the ground (normal n).
static func _face_on(dir: Vector2, n: Vector3) -> Basis:
	var z := Vector3(dir.x, 0.0, dir.y).normalized()
	var x := n.cross(z).normalized()
	z = x.cross(n).normalized()
	return Basis(x, n, z)


func _near_tree(p: Vector2, r: float) -> bool:
	for t in layout.trees:
		var tp: Vector2 = t["pos"]
		if absf(tp.x - p.x) > r + 6.0 or absf(tp.y - p.y) > r + 6.0:
			continue
		if tp.distance_to(p) < r + 1.3 * float(t.get("scale", 1.0)):
			return true
	return false


func _free(p: Vector2, r: float) -> bool:
	for c in _taken:
		if Vector2(c.x, c.y).distance_to(p) < r + c.z:
			return false
	if _life and "_taken" in _life:
		for c in _life.get("_taken"):
			if Vector2(c.x, c.y).distance_to(p) < r + c.z:
				return false
	if _gallery and is_instance_valid(_gallery) and _gallery.has_method("_blocked"):
		if _gallery.call("_blocked", p, r + 0.5):
			return false
	return true


func _take(p: Vector2, r: float) -> void:
	_taken.append(Vector3(p.x, p.y, r))


func _solid(p: Vector2, r: float, kind: String) -> void:
	solids.append(Vector3(p.x, p.y, r))
	solid_kinds.append(kind)


## Round 97: what of the furniture is in the way of the player's cart with
## its front at p: "green" (the practice green or its collar), the kind of
## prop ("bench", "sign", ...) or "". Only while the cart is driven.
func cart_blocked(p: Vector2) -> String:
	if pg_center != Vector2.INF:
		var v := p - pg_center
		var lx := v.dot(_pg_ax) / (PG_HALF.x * 1.12 + PG_COLLAR)
		var lz := v.dot(_pg_az) / (PG_HALF.y * 1.12 + PG_COLLAR)
		if lx * lx + lz * lz < 1.0:
			return "green"
	for i in solids.size():
		var c := solids[i]
		if Vector2(c.x, c.y).distance_squared_to(p) < (c.z + 0.5) * (c.z + 0.5):
			return solid_kinds[i]
	return ""


## Dry, gentle rough (or waste) with nothing else there.
func _spot_ok(p: Vector2, r: float, max_tilt := 0.9) -> bool:
	for q in [p, p + Vector2(r, 0), p - Vector2(r, 0), p + Vector2(0, r), p - Vector2(0, r)]:
		var s := terrain.surface_cell(q.x, q.y)
		if s != HoleLayout.Surf.ROUGH and s != HoleLayout.Surf.WASTE:
			return false
	if terrain.normal(p.x, p.y).y < max_tilt:
		return false
	if layout.pond_count > 0 and layout.pond_sdf(p) < r + 2.0:
		return false
	if layout.has_sea and terrain.height(p.x, p.y) < 1.0:
		return false
	if layout.bunker_sdf(p) < r + 1.0 or layout.green_sdf(p) < r + 2.0:
		return false
	if _near_tree(p, r):
		return false
	return _free(p, r)


## Round 95: no water (ponds, creeks, the sea) within r of p.
func _dry(p: Vector2, r: float) -> bool:
	if layout.pond_count > 0 and layout.pond_sdf(p) < r:
		return false
	if layout.has_sea and (layout.sea_sdf(p) > -r or terrain.height(p.x, p.y) < 0.8):
		return false
	return true


## Round 95: distance from p to the nearest paved cart way (the path along
## the hole, the cart park and the way to it), or a big number.
func _path_dist(p: Vector2) -> float:
	var best := 1e9
	for line: PackedVector2Array in [path_line] + extra_paths:
		for i in line.size() - 1:
			var a := line[i]
			var b := line[i + 1]
			if absf(a.x - p.x) > 40.0 and absf(b.x - p.x) > 40.0:
				continue
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			best = minf(best, p.distance_to(a + ab * t))
	return best


## Round 95: the stakes go in before the cart path is laid; take out any
## the paving (1.25 m either side) ended up on or right beside.
func _purge_stakes_on_paths() -> void:
	var dropped := 0
	for k in _mm.keys():
		if not String(k).begins_with("stake|"):
			continue
		var e: Array = _mm[k]
		var xs: Array = e[1]
		var keep_x: Array = []
		var keep_c := PackedColorArray()
		for i in xs.size():
			var o: Vector3 = (xs[i] as Transform3D).origin
			if _path_dist(Vector2(o.x, o.z)) < 1.25 + 0.6:
				dropped += 1
				continue
			keep_x.append(xs[i])
			keep_c.append(e[2][i])
		if keep_x.is_empty():
			_mm.erase(k)
		else:
			e[1] = keep_x
			e[2] = keep_c
	if record and dropped > 0:
		placed = placed.filter(func(r): return r["kind"] != "stake" or _path_dist(Vector2(r["xf"].origin.x, r["xf"].origin.z)) >= 1.25 + 0.6)
	stats["stakes"] = int(stats.get("stakes", 0)) - dropped


## Add one copy of a mesh to the MultiMesh of its 64 m square.
func _instance(key: String, mesh: Mesh, xf: Transform3D, col := Color.WHITE, view_end := 0.0) -> void:
	var cell := Vector2i(floori(xf.origin.x / CELL), floori(xf.origin.z / CELL))
	var k := "%s|%d|%d" % [key, cell.x, cell.y]
	if record:
		placed.append({"kind": key, "xf": xf, "aabb": mesh.get_aabb()})
	if not _mm.has(k):
		_mm[k] = [mesh, [], PackedColorArray(), view_end]
	_mm[k][1].append(xf)
	_mm[k][2].append(col)


func _flush() -> void:
	var count := 0
	for k in _mm:
		var e: Array = _mm[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = e[0]
		var xs: Array = e[1]
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_color(i, e[2][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.name = "MM_" + String(k).get_slice("|", 0)
		var ve: float = e[3]
		if ve > 0.0:
			mmi.visibility_range_end = ve + CELL * 0.7
			mmi.visibility_range_end_margin = 10.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if String(k).begins_with("wear") or String(k).begins_with("sprinkler") or String(k).begins_with("plate"):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		count += xs.size()
	stats["instances"] = count
	_mm.clear()


## A prop node placed and faded out by distance.
func _place(n: Node3D, xf: Transform3D, view_end: float) -> Node3D:
	n.transform = xf
	var nm := String(n.name)       # before add_child renames a second one
	add_child(n)
	if record:
		_record_node(n, xf, nm)
	if view_end > 0.0:
		for c in n.find_children("*", "GeometryInstance3D", true, false):
			var gi := c as GeometryInstance3D
			if gi.visibility_range_end <= 0.0 or gi.visibility_range_end > view_end:
				gi.visibility_range_end = view_end
				gi.visibility_range_end_margin = 6.0
				gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if quality <= 0:
		# Round 114 (Balanced, Low): a bench, bin or ball washer of three or
		# more coloured parts is drawn as one part from 35 to 70 m on (by
		# size), where its parts are a few pixels each.
		for c in n.find_children("*", "MeshInstance3D", true, false):
			var mi := c as MeshInstance3D
			if mi.mesh:
				Perf.add_far_proxy(mi, clampf(mi.mesh.get_aabb().size.length() * 30.0, 35.0, 70.0))
	return n


## Round 95: lists a placed prop's meshes (not its labels) for the audit.
func _record_node(n: Node3D, xf: Transform3D, nm: String) -> void:
	var box := AABB()
	var first := true
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		var local := Transform3D.IDENTITY
		var q: Node = mi
		while q != n and q != null:
			local = (q as Node3D).transform * local
			q = q.get_parent()
		var b := local * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		placed.append({"kind": nm, "xf": xf, "aabb": box})


# ---------------------------------------------------------------------------
# Tees
# ---------------------------------------------------------------------------

## Finds each tee box along the line of play from the tee spot (the hole's
## tee_sdf; there may be one long box or several).
func _scan_tees() -> void:
	tee_boxes.clear()
	var inside := false
	var s0 := 0.0
	var k := -140
	while k <= 260:
		var s := k * 0.5
		var p := layout.tee_pos + _d0 * s
		var t := layout.tee_sdf(p) < 0.0
		if t and not inside:
			s0 = s
			inside = true
		elif not t and inside:
			_add_box(s0, s - 0.5)
			inside = false
		k += 1
	if inside:
		_add_box(s0, 130.0)
	if tee_boxes.is_empty():
		# No box found (should not happen): a nominal one round the tee spot.
		tee_boxes.append({"s0": -6.0, "s1": 4.0, "half_w": 4.5})
	# Marker sets, back to front. The ball is teed from the blue markers
	# (the card's yardage). Black tips at the back of a long box. With the
	# separate middle and forward pads (layout.tee_pads) white markers go on
	# the middle pad and red on the forward pad; without them white goes at
	# the front of the box or on the next box forward.
	tee_sets.clear()
	var main := _main_box()
	var b: Dictionary = tee_boxes[main]
	var yd_per_m := 1.0936
	var bhalf := minf(3.6, float(b["half_w"]) - 0.9)
	if -float(b["s0"]) >= 8.5:
		var sb := float(b["s0"]) + 2.6
		tee_sets.append({"name": "black", "s": sb, "box": main, "yards": layout.yards + roundi((1.5 - sb) * yd_per_m),
			"c": layout.tee_pos + _d0 * sb, "r": _r0, "half": bhalf})
	tee_sets.append({"name": "blue", "s": 1.5, "box": main, "yards": layout.yards,
		"c": layout.tee_pos + _d0 * 1.5, "r": _r0, "half": bhalf})
	var pads: Array = layout.get("tee_pads") if "tee_pads" in layout else []
	if pads.size() >= 2:
		for i in range(1, pads.size()):
			var pd: Dictionary = pads[i]
			var pc: Vector2 = pd["pos"]
			var pdir: Vector2 = pd["dir"]
			var half: Vector2 = pd["half"]
			var c := pc + pdir * minf(1.0, half.y * 0.3)
			var along := layout.route_project(c).x
			var nm := "white" if String(pd.get("kind", "middle")) == "middle" else "red"
			tee_sets.append({"name": nm, "s": along, "box": -1, "yards": layout.yards - roundi(maxf(along - 1.5, 0.0) * yd_per_m),
				"c": c, "r": HoleLayout.right_of(pdir), "half": minf(3.2, half.x - 0.9)})
	else:
		var fwd := -1
		for i in tee_boxes.size():
			if float(tee_boxes[i]["s0"]) > float(b["s1"]) + 1.0 and fwd < 0:
				fwd = i
		if fwd >= 0:
			var f: Dictionary = tee_boxes[fwd]
			var sf := (float(f["s0"]) + float(f["s1"])) * 0.5 + 1.0
			tee_sets.append({"name": "white", "s": sf, "box": fwd, "yards": layout.yards - roundi((sf - 1.5) * yd_per_m),
				"c": layout.tee_pos + _d0 * sf, "r": _r0, "half": minf(3.6, float(f["half_w"]) - 0.9)})
		elif float(b["s1"]) - 1.5 >= 6.0:
			var sw := float(b["s1"]) - 1.2
			tee_sets.append({"name": "white", "s": sw, "box": main, "yards": layout.yards - roundi((sw - 1.5) * yd_per_m),
				"c": layout.tee_pos + _d0 * sw, "r": _r0, "half": bhalf})
	for t in tee_sets:
		t["col"] = TEE_COLS[t["name"]]


func _add_box(s0: float, s1: float) -> void:
	var mid := layout.tee_pos + _d0 * ((s0 + s1) * 0.5)
	var hw := 0.0
	while hw < 20.0 and layout.tee_sdf(mid + _r0 * hw) < 0.0 and layout.tee_sdf(mid - _r0 * hw) < 0.0:
		hw += 0.25
	tee_boxes.append({"s0": s0, "s1": s1, "half_w": maxf(hw, 2.0)})


func _main_box() -> int:
	for i in tee_boxes.size():
		if float(tee_boxes[i]["s0"]) <= 0.5 and float(tee_boxes[i]["s1"]) >= -0.5:
			return i
	return 0


## Which side of the hole gets the cart path and the tee furniture: away
## from the sea and water, toward the open side.
func _choose_side() -> float:
	var score := {-1.0: 0.0, 1.0: 0.0}
	var total := layout.route_cum[layout.route_cum.size() - 1]
	for sd: float in [-1.0, 1.0]:
		var s := 0.0
		while s < total:
			var c := layout.route_point(s)
			var r := HoleLayout.right_of(layout.route_dir(s))
			var p := c + r * sd * (layout.hw + 14.0)
			if layout.has_sea and layout.sea_sdf(p) > -30.0:
				score[sd] += 3.0
			if layout.pond_count > 0 and layout.pond_sdf(p) < 6.0:
				score[sd] += 2.0
			if layout.bunker_sdf(p) < 4.0:
				score[sd] += 0.5
			if _near_tree(p, 1.5):
				score[sd] += 0.3
			s += 15.0
	# Ties: the left (where the bench always was).
	return -1.0 if score[-1.0] <= score[1.0] + 0.01 else 1.0


func _build_tee_complex() -> void:
	var main: Dictionary = tee_boxes[_main_box()]
	var hw: float = main["half_w"]
	# Marker pairs. Round 95: one MultiMesh (a draw call or two) instead of
	# a node per marker, faded out by distance like the other small things.
	var marker_mesh := _tee_marker_mesh()
	for t in tee_sets:
		var half: float = maxf(float(t["half"]), 1.2)
		var c: Vector2 = t["c"]
		var tr: Vector2 = t["r"]
		var col: Color = t["col"]
		if col.get_luminance() > 0.85:
			col = col.darkened(0.12)     # as Props.tee_marker: white tones down in the sun
		for sd in [-1.0, 1.0]:
			var p: Vector2 = c + tr * sd * half
			_instance("teemarker", marker_mesh, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), _g3(p)), col, SMALL_RANGE[quality])
	# The furniture row beside the box, on the path side.
	var out := _r0 * side
	var lat := hw + 1.7
	var s_sign := clampf(-1.0, float(main["s0"]) + 1.0, float(main["s1"]) - 1.0)
	var to_tee := -out
	var pe: float = PROP_RANGE[quality]
	# Tee sign: faces the tee and a little toward the hole, so the golfer and
	# the broadcast camera beside the golfer can read it.
	var sp := _spot_near(layout.tee_pos + _d0 * s_sign + out * lat, out, 0.5)
	if sp != Vector2.INF:
		var stone: bool = theme.get("kind", "") in ["coastal", "desert"]
		var sign := Props.tee_sign(stone)
		var fdir := (to_tee + _d0 * 0.45).normalized()
		_place(sign, Transform3D(_face(fdir), _g3(sp) - Vector3(0, 0.04, 0)), pe)
		_dress_sign(sign)
		_take(sp, 0.6)
		_solid(sp, 0.35, "sign")
	# Ball washer, bench, bin, behind the sign; the divot box in front.
	var items := [
		["washer", s_sign - 2.3, 0.2],
		["bench", s_sign - 5.2, 0.9],
		["bin", s_sign - 7.4, 0.4],
		["divot", s_sign + 2.6, 0.1],
	]
	var club_col: Color = theme.get("furniture", Color(0.1, 0.24, 0.15))
	for it in items:
		var p: Vector2 = layout.tee_pos + _d0 * float(it[1]) + out * (lat + float(it[2]))
		var q := _spot_near(p, out, 0.5 if it[0] != "bench" else 0.9)
		if q == Vector2.INF:
			continue
		var n: Node3D
		match it[0]:
			"washer":
				n = Props.ball_washer(club_col)
			"bench":
				n = Props.bench()
			"bin":
				n = Props.bin(club_col)
			"divot":
				n = Props.divot_box(club_col)
		# Round 95: at the lowest ground under the footprint, so no corner
		# stands in the air on a slope (the high side goes a little in).
		var half_l := 0.75 if it[0] == "bench" else 0.2
		var yl := terrain.height(q.x, q.y)
		for o: Vector2 in [_d0 * half_l + _r0 * 0.25, -_d0 * half_l + _r0 * 0.25, _d0 * half_l - _r0 * 0.25, -_d0 * half_l - _r0 * 0.25]:
			yl = minf(yl, terrain.height(q.x + o.x, q.y + o.y))
		var xf := Transform3D(_face(to_tee), Vector3(q.x, yl - 0.02, q.y))
		_place(n, xf, pe)
		_take(q, 0.9 if it[0] == "bench" else 0.5)
		_solid(q, 0.85 if it[0] == "bench" else 0.3, "bench" if it[0] == "bench" else ("ball washer" if it[0] == "washer" else "furniture"))
	# The yardage plate in the turf just outside the blue markers.
	var bp := layout.tee_pos + _d0 * 1.5 + out * (minf(3.6, hw - 0.9) + 0.75)
	if layout.tee_sdf(bp) < -0.3:
		var plate := Props.ground_plate(TEE_COLS["blue"], str(layout.yards))
		var n3 := terrain.normal(bp.x, bp.y)
		_place(plate, Transform3D(_face_on(-_d0, n3), _g3(bp) - n3 * 0.004), SMALL_RANGE[quality])


static var _marker_mesh: Mesh = null


## The tee marker for a MultiMesh: Astra's model with the same matte enamel
## as Props.tee_marker(), coloured per copy (sRGB instance colours).
static func _tee_marker_mesh() -> Mesh:
	if _marker_mesh != null:
		return _marker_mesh
	var m: Mesh = Props.instanced_mesh("TeeMarker", true).duplicate()
	for i in m.get_surface_count():
		var sm := m.surface_get_material(i) as StandardMaterial3D
		if sm and sm.vertex_color_use_as_albedo:
			var pm := StandardMaterial3D.new()
			pm.albedo_color = Color.WHITE
			pm.roughness = 0.76
			pm.metallic_specular = 0.16
			pm.vertex_color_use_as_albedo = true
			pm.vertex_color_is_srgb = true
			m.surface_set_material(i, pm)
	_marker_mesh = m
	return m


## A clear spot near p (trying a little further out), or Vector2.INF.
func _spot_near(p: Vector2, out: Vector2, r: float) -> Vector2:
	for k in 6:
		var q := p + out * (k * 0.7)
		if _spot_ok(q, r, 0.88):
			return q
	return Vector2.INF


## The sign's face: a little map of the hole, the number, par and a line
## for each set of tees with its yardage.
func _dress_sign(sign: Node3D) -> void:
	var face := Props.sign_face(sign)
	var W := Props.SIGN_SIZE.x
	var H := Props.SIGN_SIZE.y
	var gold := Color(0.93, 0.78, 0.42)
	var cream := Color(0.95, 0.94, 0.88)
	# Map on the left.
	var m := HoleMap.make(layout, terrain, 72, 144)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	var mh := H - 0.05
	qm.size = Vector2(mh * 0.5, mh)
	quad.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = m.texture
	mat.roughness = 0.55
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	quad.material_override = mat
	quad.position = Vector3(-W * 0.5 + 0.03 + mh * 0.25, 0.0, 0.0025)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face.add_child(quad)
	# A thin gold frame line round the map.
	var fr := MeshInstance3D.new()
	var fm := QuadMesh.new()
	fm.size = Vector2(mh * 0.5 + 0.012, mh + 0.012)
	fr.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = gold.darkened(0.2)
	fmat.roughness = 0.4
	fmat.metallic = 0.6
	fr.material_override = fmat
	fr.position = quad.position - Vector3(0, 0, 0.001)
	face.add_child(fr)
	# Text column on the right.
	var x0 := -W * 0.5 + 0.03 + mh * 0.5 + 0.04
	var cx := (x0 + W * 0.5 - 0.02) * 0.5
	var t1 := Props.label3d("HOLE", 40, 0.0009, gold, false)
	t1.position = Vector3(cx, H * 0.5 - 0.045, 0.003)
	face.add_child(t1)
	var num := Props.label3d(str(layout.hole_index + 1), 120, 0.0011, cream)
	num.position = Vector3(cx, H * 0.5 - 0.125, 0.003)
	face.add_child(num)
	var par := Props.label3d("PAR %d" % layout.par, 48, 0.0009, gold)
	par.position = Vector3(cx, H * 0.5 - 0.205, 0.003)
	face.add_child(par)
	var y := H * 0.5 - 0.255
	for t in tee_sets:
		# A coloured disc for each set (outlined so black shows on the dark face).
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.0125
		rm.bottom_radius = 0.0125
		rm.height = 0.002
		rm.radial_segments = 20
		rm.rings = 1
		ring.mesh = rm
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(0.75, 0.72, 0.62)
		ring.material_override = rmat
		ring.rotation.x = PI * 0.5
		ring.position = Vector3(cx - 0.07, y + 0.012, 0.002)
		face.add_child(ring)
		var dot := MeshInstance3D.new()
		var dm := rm.duplicate() as CylinderMesh
		dm.top_radius = 0.0105
		dm.bottom_radius = 0.0105
		dot.mesh = dm
		var dmat := StandardMaterial3D.new()
		dmat.albedo_color = t["col"]
		dmat.roughness = 0.35
		dot.material_override = dmat
		dot.rotation.x = PI * 0.5
		dot.position = Vector3(cx - 0.07, y + 0.012, 0.003)
		face.add_child(dot)
		var yl := Props.label3d("%d" % int(t["yards"]), 40, 0.0009, cream, false)
		yl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		yl.position = Vector3(cx - 0.045, y, 0.003)
		face.add_child(yl)
		y -= 0.038
	for l in face.find_children("*", "Label3D", true, false):
		(l as Label3D).visibility_range_end = 45.0


# ---------------------------------------------------------------------------
# Yardages
# ---------------------------------------------------------------------------

## Distance along the route at which the route is `want` metres from the
## middle of the green (walking back from the green), or -1.
func _s_at_yards(yd: float) -> float:
	var total := layout.route_cum[layout.route_cum.size() - 1]
	var want := yd / ShotMaker.YD
	var s := total
	while s > 0.0 and layout.route_point(s).distance_to(layout.green_c) < want:
		s -= 0.5
	return s if s > 40.0 else -1.0


## The middle of the fairway across the route at s (Vector2.INF if the
## route is not on the fairway there), and its half width.
func _fairway_mid(s: float) -> Vector3:
	var c := layout.route_point(s)
	if layout.fairway_sdf(c) > -1.0:
		return Vector3.INF
	var r := HoleLayout.right_of(layout.route_dir(s))
	var a := 0.0
	while a < 50.0 and layout.fairway_sdf(c - r * a) < 0.0:
		a += 0.5
	var b := 0.0
	while b < 50.0 and layout.fairway_sdf(c + r * b) < 0.0:
		b += 0.5
	var m := c + r * ((b - a) * 0.5)
	return Vector3(m.x, m.y, (a + b) * 0.5)


func _build_yardages() -> void:
	var plate_mesh := Props.instanced_mesh("GroundPlate", true)
	var spr_mesh := Props.instanced_mesh("Sprinkler")
	for yd in [100, 150, 200, 250]:
		var s := _s_at_yards(yd)
		if s < 0.0:
			continue
		# Post at the right edge of the fairway (not 250).
		if yd < 250:
			_yardage_post(yd, s)
		# Plate in the middle of the fairway (not 250 either).
		var m := _fairway_mid(s)
		if m != Vector3.INF and yd < 250:
			var p := Vector2(m.x, m.y)
			if layout.bunker_sdf(p) > 1.0 and _dry(p, 1.0):
				var n := terrain.normal(p.x, p.y)
				var fwd := layout.route_dir(s)
				var xf := Transform3D(_face_on(-fwd, n), _g3(p) - n * 0.004)
				_instance("plate", plate_mesh, xf, Props.yardage_color(yd), SMALL_RANGE[quality] + 20.0)
				var l := Props.label3d(str(yd), 56, 0.0011, Color(0.96, 0.96, 0.92) if yd != 150 else Color(0.08, 0.08, 0.08))
				l.transform = xf * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.0105, 0))
				l.visibility_range_end = 30.0
				add_child(l)
	# Sprinkler heads every 25 yards between the plates, in two rows.
	var k := 0
	for yd in range(75, 326, 25):
		if yd % 50 == 0 and yd <= 200:
			continue
		var s := _s_at_yards(yd)
		if s < 0.0:
			continue
		var m := _fairway_mid(s)
		if m == Vector3.INF:
			continue
		var r := HoleLayout.right_of(layout.route_dir(s))
		var p := Vector2(m.x, m.y) + r * (m.z * 0.32 * (1.0 if k % 2 == 0 else -1.0))
		k += 1
		if layout.fairway_sdf(p) > -1.0 or layout.bunker_sdf(p) < 1.0 or not _dry(p, 1.0):
			continue
		var n := terrain.normal(p.x, p.y)
		var xf := Transform3D(_face_on(-layout.route_dir(s), n), _g3(p) - n * 0.002)
		_instance("sprinkler", spr_mesh, xf, Color.WHITE, SMALL_RANGE[quality] + 20.0)
		if quality >= 1:
			var yy := roundi(p.distance_to(layout.green_c) * ShotMaker.YD)
			var l := Props.label3d(str(yy), 40, 0.0008, Color(0.95, 0.95, 0.9))
			l.transform = xf * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.0065, 0))
			l.visibility_range_end = 18.0
			add_child(l)


## The old-style short post with the number, at the right edge of the fairway.
## Round 95: if the right edge is sand, water or trees there, it goes on
## the left edge, or a step or two further out into the rough.
func _yardage_post(yd: int, s: float) -> void:
	var c := layout.route_point(s)
	var p := Vector2.INF
	for sd in [1.0, -1.0]:
		var rd: Vector2 = HoleLayout.right_of(layout.route_dir(s)) * sd
		var off := 0.0
		while off < 40.0 and layout.fairway_sdf(c + rd * off) < 1.2:
			off += 0.5
		if off >= 40.0:
			continue
		for k in 5:
			var q: Vector2 = c + rd * (off + k * 0.8)
			if terrain.surface_cell(q.x, q.y) == HoleLayout.Surf.ROUGH and not _near_tree(q, 1.0) \
					and layout.bunker_sdf(q) > 1.0 and layout.tee_sdf(q) > 2.0 and _dry(q, 2.0) and terrain.normal(q.x, q.y).y > 0.85 and _free(q, 0.4):
				p = q
				break
		if p != Vector2.INF:
			break
	if p == Vector2.INF:
		return
	_take(p, 0.4)
	_solid(p, 0.25, "post")
	var post := Props.yardage_marker(yd)
	var back := -layout.route_dir(s)
	_place(post, Transform3D(_face(back), _g3(p)), PROP_RANGE[quality])


# ---------------------------------------------------------------------------
# Stakes
# ---------------------------------------------------------------------------

func _build_stakes() -> void:
	var mesh := Props.instanced_mesh("Stake", true)
	var placed: Array[Vector2] = []
	var ve: float = PROP_RANGE[quality] + 40.0
	var total := layout.route_cum[layout.route_cum.size() - 1]
	# Water: yellow where the line of play crosses it, red beside it.
	if layout.pond_count > 0:
		var crossing := {}
		var s := 0.0
		while s < total:
			var idv := [0]
			if layout.pond_sdf(layout.route_point(s), idv) < 0.0:
				crossing[idv[0]] = true
			s += 2.0
		var bb := Rect2()
		var first := true
		for e in layout.pond_e:
			var big := maxf(e.z, e.w) + 6.0
			var rr := Rect2(e.x - big, e.y - big, big * 2.0, big * 2.0)
			bb = rr if first else bb.merge(rr)
			first = false
		var cands: Array = []
		var y := bb.position.y
		while y < bb.end.y:
			var x := bb.position.x
			while x < bb.end.x:
				var p := Vector2(x, y)
				var idv := [0]
				var d := layout.pond_sdf(p, idv)
				if d > 1.6 and d < 2.4 and idv[0] >= 0:
					cands.append([p, idv[0]])
				x += 1.0
			y += 1.0
		cands.shuffle()
		for c in cands:
			var p: Vector2 = c[0]
			if int(c[1]) == layout.island_pid and layout.green_sdf(p) < 16.0:
				continue   # the island itself has a bulkhead, not stakes
			if not _stake_ok(p, placed, 8.0):
				continue
			var col := STAKE_YELLOW if crossing.has(c[1]) else STAKE_RED
			_stake(mesh, p, col, ve)
			placed.append(p)
	# The sea: red stakes along the top of the shore on the sea side.
	if layout.has_sea:
		var s := -10.0
		while s < total + 20.0:
			var c := layout.route_point(clampf(s, 0.0, total))
			if s < 0.0:
				c = layout.tee_pos + _d0 * s
			var r := HoleLayout.right_of(layout.route_dir(clampf(s, 0.0, total)))
			for sd in [-1.0, 1.0]:
				var lat := 10.0
				while lat < layout.oob + 30.0 and terrain.height(c.x + r.x * sd * lat, c.y + r.y * sd * lat) > 0.4:
					lat += 1.0
				if lat >= layout.oob + 30.0 or lat < 12.0:
					continue
				# Back off the shore to firm, fairly level ground.
				var b := lat - 3.0
				while b > 8.0:
					var q: Vector2 = c + r * sd * b
					if terrain.height(q.x, q.y) > 1.5 and terrain.normal(q.x, q.y).y > 0.8:
						break
					b -= 1.0
				var p: Vector2 = c + r * sd * b
				if b > 8.0 and _stake_ok(p, placed, 14.0):
					_stake(mesh, p, STAKE_RED, ve)
					placed.append(p)
			s += 16.0
	# Out of bounds: white stakes along both sides.
	var s2 := 0.0
	while s2 < total + 10.0:
		var c := layout.route_point(minf(s2, total))
		var r := HoleLayout.right_of(layout.route_dir(minf(s2, total)))
		for sd in [-1.0, 1.0]:
			var p: Vector2 = c + r * sd * (layout.oob - 0.6)
			if layout.route_project(p).y < layout.oob - 3.0:
				continue   # inside of a dogleg: another part of the hole is nearer
			if layout.has_sea and (layout.sea_sdf(p) > -14.0 or terrain.height(p.x, p.y) < 1.0):
				continue
			if _stake_ok(p, placed, 18.0):
				_stake(mesh, p, STAKE_WHITE, ve)
				placed.append(p)
		s2 += 24.0
	stats["stakes"] = placed.size()


func _stake_ok(p: Vector2, placed: Array[Vector2], gap: float) -> bool:
	for q in placed:
		if q.distance_to(p) < gap:
			return false
	var s := terrain.surface_cell(p.x, p.y)
	if s != HoleLayout.Surf.ROUGH and s != HoleLayout.Surf.WASTE and s != HoleLayout.Surf.OOB:
		return false
	if layout.bunker_sdf(p) < 1.0 or layout.green_sdf(p) < 4.0 or layout.tee_sdf(p) < 1.0:
		return false
	if not terrain.in_grid(p.x, p.y):
		return false
	if terrain.normal(p.x, p.y).y < 0.75 or _near_tree(p, 0.6):
		return false
	return _free(p, 0.3)


func _stake(mesh: Mesh, p: Vector2, col: Color, ve: float) -> void:
	var b := Basis(Vector3.UP, rng.randf() * TAU)
	# A slight lean, as stakes knocked in by hand have.
	b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.06)) * b
	_instance("stake", mesh, Transform3D(b, _g3(p) - Vector3(0, 0.02, 0)), col, ve)


# ---------------------------------------------------------------------------
# Cart path
# ---------------------------------------------------------------------------

## The pond id of the creek crossing the hole (spec w "creek"), or -1. The
## cart path crosses it on a footbridge instead of going round.
func _creek_id() -> int:
	return 0 if String(layout.spec.get("w", "")) == "creek" and layout.pond_count > 0 else -1


func _path_clear(p: Vector2) -> bool:
	if layout.fairway_sdf(p) < 7.0 or layout.green_sdf(p) < 9.0 or layout.bunker_sdf(p) < 4.0 or layout.tee_sdf(p) < 3.0:
		return false
	if layout.pond_count > 0:
		var idv := [0]
		if layout.pond_sdf(p, idv) < 5.0 and idv[0] != _creek_id():
			return false
	if layout.has_sea and (layout.sea_sdf(p) > -14.0 or terrain.height(p.x, p.y) < 1.2):
		return false
	return true


## Round 76: the ground shader wears the turf where golfers step off the
## cart path: the path point nearest the tee and the one nearest the green.
func _set_path_wear(line: PackedVector2Array) -> void:
	var mat := world.terrain_mat
	if mat == null or line.is_empty():
		return
	var at_tee := line[0]
	var at_green := line[0]
	for q in line:
		if q.distance_squared_to(layout.tee_pos) < at_tee.distance_squared_to(layout.tee_pos):
			at_tee = q
		if q.distance_squared_to(layout.green_c) < at_green.distance_squared_to(layout.green_c):
			at_green = q
	# The worn patch sits on the grass side of the paving, toward the play.
	at_tee = at_tee.move_toward(layout.tee_pos, 2.6)
	at_green = at_green.move_toward(layout.green_c, 2.6)
	mat.set_shader_parameter("path_ends", Vector4(at_tee.x, at_tee.y, at_green.x, at_green.y))


func _build_cart_path() -> void:
	var total := layout.route_cum[layout.route_cum.size() - 1]
	var main: Dictionary = tee_boxes[_main_box()]
	var gd := layout.green_dir
	var front := 0.0
	while front < 40.0 and layout.green_sdf(layout.green_c - gd * front) < 0.0:
		front += 1.0
	var s_end := total - front - 4.0
	# 1. Distance out from the centre line along the hole.
	var ss := PackedFloat32Array()
	var offs := PackedFloat32Array()
	var s: float = float(main["s0"]) - 4.0
	var max_off := layout.oob - 8.0
	while s <= s_end:
		var c := layout.route_point(s) if s >= 0.0 else layout.tee_pos + _d0 * s
		var r := HoleLayout.right_of(layout.route_dir(clampf(s, 0.0, total)))
		var min_lat := lerpf(float(main["half_w"]) + 4.5, layout.hw + 9.0, smoothstep(5.0, 60.0, s))
		var off := min_lat
		while off < max_off and not _path_clear(c + r * side * off):
			off += 1.0
		ss.append(s)
		offs.append(minf(off, max_off))
		s += 4.0
	if ss.size() < 4:
		return
	# Smooth: widen round bulges first, then average.
	var n := offs.size()
	var pts := PackedVector2Array()
	for i in n:
		var mx := 0.0
		for j in range(maxi(i - 3, 0), mini(i + 4, n)):
			mx = maxf(mx, offs[j])
		offs[i] = mx
	for i in n:
		var a := 0.0
		var cnt := 0
		for j in range(maxi(i - 3, 0), mini(i + 4, n)):
			a += offs[j]
			cnt += 1
		var si := ss[i]
		var c := layout.route_point(si) if si >= 0.0 else layout.tee_pos + _d0 * si
		var r := HoleLayout.right_of(layout.route_dir(clampf(si, 0.0, total)))
		pts.append(c + r * side * (a / cnt))
	# 2. Past the green on the same side, then round behind it.
	var rg := 0.0
	for e in layout.green_e:
		rg = maxf(rg, Vector2(e.x, e.y).distance_to(layout.green_c) + maxf(e.z, e.w))
	var gr := HoleLayout.right_of(gd) * side
	for a in [20.0, 50.0, 80.0]:
		var dir := (gr * cos(deg_to_rad(a)) + gd * sin(deg_to_rad(a))).normalized()
		var rad := rg + 12.0
		while rad < rg + 40.0 and not _path_clear(layout.green_c + dir * rad):
			rad += 1.5
		if rad < rg + 40.0:
			pts.append(layout.green_c + dir * rad)
	# Round 68: then on past the green toward the next tee, as far as the
	# ground stays clear (up to about 45 m), instead of stopping dead.
	if pts.size() >= 3:
		var ex := (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
		var last := pts[pts.size() - 1]
		for k in 11:
			ex = ex.rotated(-0.05 * side).normalized()
			var q := last + ex * 4.0
			if not terrain.in_grid(q.x, q.y) or not _path_clear(q) or not _free(q, 1.6):
				break
			pts.append(q)
			last = q
	# 3. Drop points that double back, round the corners, keep clear of trees.
	var clean := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var prev := clean[clean.size() - 1]
		if pts[i].distance_to(prev) < 2.0:
			continue
		if clean.size() > 1:
			var pd := prev - clean[clean.size() - 2]
			if pd.dot(pts[i] - prev) < 0.0:
				continue
		clean.append(pts[i])
	for it in 2:
		clean = _chaikin(clean)
	var line := _resample(clean, 1.5)
	for i in line.size():
		var p := line[i]
		for t in layout.trees:
			var tp: Vector2 = t["pos"]
			var need := 2.2 + 0.6 * float(t.get("scale", 1.0))
			var dd := p.distance_to(tp)
			if dd < need and dd > 0.01:
				p = tp + (p - tp) / dd * need
		line[i] = p
	# 4. Cut where the path would run into something (other hole's tee,
	# clubhouse, grandstands, water): keep the longest clear run from the tee.
	# A short run over the creek becomes a footbridge.
	var keep := PackedVector2Array()
	var wet := PackedByteArray()
	var wet_run := 0
	var creek := _creek_id()
	var spans: Array = []      # [index of the last dry point before, index of the first after]
	for p in line:
		var idv := [-1]
		var pd := layout.pond_sdf(p, idv) if layout.pond_count > 0 else 1e9
		var in_creek: bool = creek >= 0 and idv[0] == creek and (pd < 2.0 or terrain.surface_cell(p.x, p.y) == HoleLayout.Surf.WATER)
		if in_creek and not keep.is_empty():
			keep.append(p)
			wet.append(1)
			wet_run += 1
			continue
		var bad: bool = in_creek or not _free(p, 1.6) or pd < 2.0 or terrain.surface_cell(p.x, p.y) in [HoleLayout.Surf.SAND, HoleLayout.Surf.WATER, HoleLayout.Surf.GREEN, HoleLayout.Surf.TEE]
		if not bad and wet_run > 0:
			if wet_run * 1.5 > 32.0:
				bad = true
				# Too wide to bridge: drop the wet points again.
				keep.resize(keep.size() - wet_run)
				wet.resize(wet.size() - wet_run)
			else:
				spans.append([keep.size() - wet_run - 1, keep.size()])
			wet_run = 0
		if bad:
			if wet_run > 0:
				keep.resize(keep.size() - wet_run)
				wet.resize(wet.size() - wet_run)
				wet_run = 0
			if keep.size() > 20:
				break
			keep.clear()
			wet.clear()
			spans.clear()
			continue
		keep.append(p)
		wet.append(0)
	if wet_run > 0:
		keep.resize(keep.size() - wet_run)
		wet.resize(wet.size() - wet_run)
	if keep.size() < 12:
		return
	path_line = keep
	_set_path_wear(keep)
	# Paving 1.25 m either side; keep blades a little further off its edge.
	world.clear_grass_along(keep, 1.25 + 0.6)
	var pmat := _path_material()
	var piece := PackedVector2Array()
	for i in keep.size():
		if wet[i] == 0:
			piece.append(keep[i])
		if (wet[i] == 1 or i == keep.size() - 1) and piece.size() >= 2:
			var mi := MeshInstance3D.new()
			mi.name = "CartPath"
			mi.mesh = _ribbon(piece, 1.25)
			mi.material_override = pmat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			piece = PackedVector2Array()
		elif wet[i] == 1:
			piece = PackedVector2Array()
	for sp in spans:
		var a := keep[int(sp[0])]
		var b := keep[int(sp[1])]
		var dd := (b - a).normalized()
		_build_footbridge(a - dd * 1.0, b + dd * 1.0, layout.pond_level[creek], 1.35)
	for i in range(0, keep.size(), 2):
		_take(keep[i], 1.4)
	# Curbs at both ends, where carts stop and turn.
	var cl := _cumulate(keep)
	var L := cl[cl.size() - 1]
	var curb := _curbs(keep, cl, [[0.0, minf(28.0, L * 0.3)], [maxf(L - 40.0, L * 0.6), L]], 1.25)
	if curb:
		var cm := MeshInstance3D.new()
		cm.name = "Curbs"
		cm.mesh = curb
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.66, 0.65, 0.62)
		m.roughness = 0.85
		cm.material_override = m
		cm.visibility_range_end = PROP_RANGE[quality] + 60.0
		add_child(cm)
	# Direction signs: one where carts leave the tee, one by the green.
	_cart_sign(keep, cl, minf(12.0, L * 0.15), "CARTS", 1.0)
	_cart_sign(keep, cl, maxf(L - 22.0, L * 0.7), "NEXT TEE", 1.0)
	stats["path_m"] = roundi(L)


static func _cumulate(line: PackedVector2Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, line.size()):
		cum.append(cum[i - 1] + line[i - 1].distance_to(line[i]))
	return cum


static func _resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var cum := _cumulate(pts)
	var out := PackedVector2Array()
	var total := cum[cum.size() - 1]
	var u := 0.0
	var k := 0
	while u <= total:
		while k < cum.size() - 2 and cum[k + 1] < u:
			k += 1
		var seg := cum[k + 1] - cum[k]
		var t := 0.0 if seg <= 0.0 else (u - cum[k]) / seg
		out.append(pts[k].lerp(pts[k + 1], clampf(t, 0.0, 1.0)))
		u += step
	return out


static func _chaikin(p: PackedVector2Array) -> PackedVector2Array:
	if p.size() < 3:
		return p
	var out := PackedVector2Array([p[0]])
	for i in p.size() - 1:
		out.append(p[i].lerp(p[i + 1], 0.25))
		out.append(p[i].lerp(p[i + 1], 0.75))
	out.append(p[p.size() - 1])
	return out


## A flat strip half_w either side of the line, draped on the ground.
## UV.x runs across (0..1), UV.y along (metres).
func _ribbon(line: PackedVector2Array, half_w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cum := _cumulate(line)
	var across := 4
	var rows: Array = []
	for i in line.size():
		var a := line[maxi(i - 1, 0)]
		var b := line[mini(i + 1, line.size() - 1)]
		var dir := (b - a).normalized()
		var r := Vector2(-dir.y, dir.x)
		var row: Array = []
		for k in across + 1:
			var u := float(k) / across
			var p := line[i] + r * lerpf(-half_w, half_w, u)
			row.append([Vector3(p.x, terrain.height(p.x, p.y) + 0.012, p.y), Vector2(u, cum[i]), terrain.normal(p.x, p.y)])
		rows.append(row)
	for i in rows.size() - 1:
		for k in across:
			var q := [rows[i][k], rows[i][k + 1], rows[i + 1][k], rows[i + 1][k + 1]]
			for v in [q[0], q[2], q[1], q[1], q[2], q[3]]:
				st.set_uv(v[1])
				st.set_normal(v[2])
				st.add_vertex(v[0])
	return st.commit()


## Low concrete curbs along both edges of the path between the given
## distances [[from, to], ...].
func _curbs(line: PackedVector2Array, cum: PackedFloat32Array, spans: Array, half_w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	var w := 0.12
	var h := 0.09
	for sp in spans:
		for sd in [-1.0, 1.0]:
			var prev: Array = []
			for i in line.size():
				if cum[i] < float(sp[0]) or cum[i] > float(sp[1]):
					prev = []
					continue
				var a := line[maxi(i - 1, 0)]
				var b := line[mini(i + 1, line.size() - 1)]
				var dir := (b - a).normalized()
				var r: Vector2 = Vector2(-dir.y, dir.x) * sd
				var pin: Vector2 = line[i] + r * half_w
				var pout: Vector2 = line[i] + r * (half_w + w)
				var yi := terrain.height(pin.x, pin.y)
				var yo := terrain.height(pout.x, pout.y)
				var top := maxf(yi, yo) + h
				# Corners: inner-bottom, inner-top, outer-top, outer-bottom.
				var cur := [Vector3(pin.x, yi - 0.02, pin.y), Vector3(pin.x, top, pin.y), Vector3(pout.x, top, pout.y), Vector3(pout.x, yo - 0.02, pout.y)]
				if not prev.is_empty():
					var r3 := Vector3(r.x, 0, r.y)
					for f in [[0, 1, -r3], [1, 2, Vector3.UP], [2, 3, r3]]:
						var p0: Vector3 = prev[f[0]]
						var p1: Vector3 = prev[f[1]]
						var c0: Vector3 = cur[f[0]]
						var c1: Vector3 = cur[f[1]]
						var nrm: Vector3 = f[2]
						for v in [p0, c0, p1, p1, c0, c1]:
							st.set_normal(nrm)
							st.add_vertex(v)
						any = true
				prev = cur
	if not any:
		return null
	st.generate_normals()
	return st.commit()


func _cart_sign(line: PackedVector2Array, cum: PackedFloat32Array, at: float, text: String, arrow_dir: float) -> void:
	var i := 0
	while i < cum.size() - 2 and cum[i] < at:
		i += 1
	var dir := (line[mini(i + 2, line.size() - 1)] - line[maxi(i - 2, 0)]).normalized()
	var r := Vector2(-dir.y, dir.x)
	# On the side of the path away from the hole, facing carts coming along.
	var hole_side := (layout.route_point(layout.route_project(line[i]).x) - line[i]).dot(r)
	var out := -r if hole_side > 0.0 else r
	var p := line[i] + out * 2.0
	# Round 95: and not on another stretch of paving where the path bends.
	if not _spot_ok(p, 0.4, 0.8) or _path_dist(p) < 1.25 + 0.5:
		p = line[i] + out * 2.8
		if not _spot_ok(p, 0.4, 0.8) or _path_dist(p) < 1.25 + 0.5:
			return
	var sign := Props.cart_sign()
	_place(sign, Transform3D(_face(-dir), _g3(p) - Vector3(0, 0.03, 0)), PROP_RANGE[quality])
	_take(p, 0.6)
	_solid(p, 0.3, "sign")
	var white := Color(0.96, 0.96, 0.93)
	var l := Props.label3d(text, 56, 0.0011, white)
	l.position = Vector3(-0.045, 0.6, 0.024)
	l.visibility_range_end = 40.0
	sign.add_child(l)
	# Arrow: which way the path goes on from here, seen from the front (the
	# sign faces back along the path, so "on" is to the viewer's... front).
	# The sign faces back along the path (+Z toward oncoming carts), so for
	# the reader the path's own left/right are swapped.
	var ahead := line[mini(i + 14, line.size() - 1)] - line[i]
	var turn := dir.cross(ahead.normalized())
	var arrow := MeshInstance3D.new()
	arrow.mesh = _arrow_mesh()
	var am := StandardMaterial3D.new()
	am.albedo_color = Color(0.95, 0.8, 0.35)
	am.roughness = 0.5
	arrow.material_override = am
	arrow.position = Vector3(0.15, 0.6, 0.0235)
	# Points up (straight on) unless the path bends away.
	arrow.rotation.z = PI * 0.5
	if turn > 0.35:
		arrow.rotation.z = PI
	elif turn < -0.35:
		arrow.rotation.z = 0.0
	arrow.visibility_range_end = 40.0
	sign.add_child(arrow)


## A flat arrow pointing +X, 9 cm long, in the XY plane facing +Z.
static func _arrow_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector2(-0.045, -0.012), Vector2(0.005, -0.012), Vector2(0.005, -0.03), Vector2(0.045, 0.0),
		Vector2(0.005, 0.03), Vector2(0.005, 0.012), Vector2(-0.045, 0.012)]
	var tris := [[0, 1, 5], [0, 5, 6], [2, 3, 4]]
	for t in tris:
		for k in [0, 2, 1]:
			var v: Vector2 = pts[t[k]]
			st.set_normal(Vector3.BACK)
			st.add_vertex(Vector3(v.x, v.y, 0.0))
	return st.commit()


func _path_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PATH_SHADER
	m.shader = sh
	var kind: String = theme.get("kind", "parkland")
	var col := Color(0.47, 0.47, 0.46)
	if kind == "desert":
		col = Color(0.66, 0.56, 0.45)
	elif kind == "coastal":
		col = Color(0.62, 0.58, 0.51)
	m.set_shader_parameter("base_col", col)
	m.set_shader_parameter("noise_tex", Textures.noise_tex)
	# Round 25 (art notes): a textured aggregate surface. If the art has a
	# path set (res://assets/terrain/path/albedo.png, with normal.png and
	# roughness.png like the other ground layers), the path uses it, tinted
	# by the course's path colour; until then the shader adds a fine
	# aggregate grain of its own so the path isn't a flat grey band.
	if not _path_art.has("checked"):
		_path_art["checked"] = true
		for k in ["albedo", "normal", "roughness"]:
			var f := "res://assets/terrain/path/%s.png" % k
			if ResourceLoader.exists(f):
				_path_art[k] = load(f)
	if _path_art.has("albedo"):
		m.set_shader_parameter("has_art", true)
		m.set_shader_parameter("art_albedo", _path_art["albedo"])
		if _path_art.has("normal") and not Perf.laptop:
			m.set_shader_parameter("has_normal", true)
			m.set_shader_parameter("art_normal", _path_art["normal"])
		if _path_art.has("roughness"):
			m.set_shader_parameter("has_rough", true)
			m.set_shader_parameter("art_rough", _path_art["roughness"])
	return m


static var _path_art := {}


const PATH_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
// Cart path: draped on the ground and pulled a touch toward the camera
// (by a share of the distance) so it never flickers with the turf under it.
uniform vec3 base_col : source_color = vec3(0.56);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float tyre_amt = 1.0;
uniform bool has_art = false;
uniform bool has_normal = false;
uniform bool has_rough = false;
uniform sampler2D art_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D art_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D art_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float art_repeat = 1.2;   // metres per tile
// Round 98: 1 in light rain, else 0 (the branch that reads it is skipped).
global uniform float weather_wet;
// Round 101: 1 in light rain on High and Ultra only (puddles), else 0.
global uniform float weather_rain_fx;
varying vec3 wpos;
#include "res://shaders/ground_ao.gdshaderinc"

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vp.xyz *= 0.9975;
	POSITION = PROJECTION_MATRIX * vp;
}

void fragment() {
	float n = texture(noise_tex, wpos.xz * 0.35).r;
	float n2 = texture(noise_tex, wpos.xz * 2.7).r;
	vec3 c = base_col * (0.92 + 0.1 * n + 0.05 * (n2 - 0.5));
	float rough = 0.92;
	if (has_art) {
		vec2 uv = wpos.xz / art_repeat;
		vec3 a = texture(art_albedo, uv).rgb;
		// Keep the course's path colour: the art gives the grain and stones.
		c *= a / max(dot(a, vec3(0.333)), 0.05) * (0.92 + 0.1 * n);
		if (has_normal) {
			NORMAL_MAP = texture(art_normal, uv).rgb;
		}
		if (has_rough) {
			rough = texture(art_rough, uv).r;
		}
	} else {
		// Fine aggregate: small light and dark stones in the binder.
		float g1 = texture(noise_tex, wpos.xz * 9.0).r;
		float g2 = texture(noise_tex, wpos.xz * 23.0 + vec2(0.37, 0.11)).r;
		c *= 1.0 + 0.09 * smoothstep(0.62, 0.74, g1) - 0.08 * smoothstep(0.64, 0.78, g2);
	}
	// Darker, worn tyre lines and a soft dark edge where it meets the grass.
	float x = UV.x;
	float tyre = smoothstep(0.08, 0.0, abs(abs(x - 0.5) - 0.24));
	c *= 1.0 - 0.07 * tyre * tyre_amt;
	c *= mix(0.82, 1.0, smoothstep(0.0, 0.06, x) * smoothstep(1.0, 0.94, x));
	// Round 75: parked carts and props shade the paving too.
	c *= ground_ao(wpos.xz, length(wpos - CAMERA_POSITION_WORLD));
	ALBEDO = c;
	ROUGHNESS = rough;
	if (weather_wet > 0.0) {
		// Round 98: a wet path in the rain: darker, with a dull sheen that
		// picks up the grey sky (most down the worn tyre lines).
		ALBEDO = c * (1.0 - 0.36 * weather_wet);
		ROUGHNESS = mix(rough, 0.55 + 0.12 * n, weather_wet * (0.7 + 0.3 * tyre * tyre_amt));
		SPECULAR = mix(0.5, 0.35, weather_wet);
		if (weather_rain_fx > 0.0) {
			// Round 101 (High, Ultra): a little more sheen, and shallow
			// puddles here and there, most in the worn tyre lines, that hold
			// a still, dark mirror of the grey sky.
			float pn = texture(noise_tex, wpos.xz * 0.07 + vec2(0.4, 0.2)).r;
			float pud = smoothstep(0.64, 0.72, pn + 0.08 * tyre * tyre_amt + 0.04 * (n - 0.5)) * weather_rain_fx;
			ALBEDO *= (1.0 - 0.14 * weather_rain_fx) * (1.0 - 0.5 * pud);
			ROUGHNESS = mix(ROUGHNESS - 0.07 * weather_rain_fx, 0.1, pud);
			SPECULAR = mix(SPECULAR, 0.3, pud);
			if (has_normal) {
				NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5, 0.5, 1.0), pud);
			}
		}
	}
}
"""


# ---------------------------------------------------------------------------
# Rakes
# ---------------------------------------------------------------------------

func _build_rakes() -> void:
	var done: Array[Vector2] = []
	var count := 0
	for i in layout.bunker_e.size():
		var e: Vector4 = layout.bunker_e[i]
		var c := Vector2(e.x, e.y)
		var near := false
		for q in done:
			if q.distance_to(c) < 14.0:
				near = true
		if near:
			continue
		done.append(c)
		# Big bunkers sometimes have the rake lying in the sand; otherwise it
		# lies on the grass beside the bunker, along its edge, on the side
		# away from the green.
		var away := (c - layout.green_c).normalized()
		if away.length() < 0.1:
			away = -_d0
		var inside := minf(e.z, e.w) > 4.0 and rng.randf() < 0.4 and not layout.pots
		var p := Vector2.INF
		for k in 12:
			var dir := away.rotated(rng.randf_range(-1.2, 1.2))
			var q := c
			if inside:
				q = c + dir * rng.randf_range(0.0, 1.5)
				if layout.bunker_sdf(q) < -2.4 and _free(q, 0.8):
					p = q
					break
				continue
			var steps := 0
			while steps < 160 and layout.bunker_sdf(q) < 2.6:
				q += dir * 0.25
				steps += 1
			var sf := terrain.surface_cell(q.x, q.y)
			var ok := (sf == HoleLayout.Surf.ROUGH or sf == HoleLayout.Surf.FAIRWAY or sf == HoleLayout.Surf.FRINGE or sf == HoleLayout.Surf.WASTE or sf == HoleLayout.Surf.FIRST_CUT)
			ok = ok and layout.green_sdf(q) > 2.0 and not _near_tree(q, 1.0) and _free(q, 0.8)
			ok = ok and (layout.pond_count == 0 or layout.pond_sdf(q) > 2.0) and _path_dist(q) > 1.25 + 1.0
			ok = ok and terrain.normal(q.x, q.y).y > 0.86 and absf(terrain.height(q.x + dir.x * 0.8, q.y + dir.y * 0.8) - terrain.height(q.x - dir.x * 0.8, q.y - dir.y * 0.8)) < 0.6
			if ok:
				p = q
				break
		if p == Vector2.INF and not inside:
			# Round 95: no grass round it to lie on: in the sand instead.
			for k in 12:
				var q := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 2.0)
				if layout.bunker_sdf(q) < -1.0 and _free(q, 0.8) and _path_dist(q) > 2.25:
					p = q
					inside = true
					break
		if p == Vector2.INF:
			continue
		# Lie along the bunker's edge (tangent), head toward the sand a bit.
		var g := Vector2(layout.bunker_sdf(p + Vector2(0.3, 0)) - layout.bunker_sdf(p - Vector2(0.3, 0)),
				layout.bunker_sdf(p + Vector2(0, 0.3)) - layout.bunker_sdf(p - Vector2(0, 0.3))).normalized()
		var tang := Vector2(-g.y, g.x)
		var dir2 := (tang - g * 0.25).normalized() if not inside else tang.rotated(rng.randf_range(-0.5, 0.5))
		var a := p - dir2 * 0.8
		var b := p + dir2 * 0.8
		var ya := terrain.height(a.x, a.y)
		var yb := terrain.height(b.x, b.y)
		var fwd := Vector3(b.x - a.x, yb - ya, b.y - a.y).normalized()
		var n := terrain.normal(p.x, p.y)
		var x := n.cross(fwd).normalized()
		var up := fwd.cross(x).normalized()
		var base := Vector3(p.x, minf((ya + yb) * 0.5, terrain.height(p.x, p.y)) - 0.03, p.y)
		_place(Props.rake(), Transform3D(Basis(x, up, fwd), base), PROP_RANGE[quality])
		_take(p, 0.9)
		count += 1
	stats["rakes"] = count


# ---------------------------------------------------------------------------
# Divots and pitch marks (High and Ultra)
# ---------------------------------------------------------------------------

func _build_wear() -> void:
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = Vector2(1, 1)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = WEAR_SHADER
	mat.shader = sh
	quad.material = mat
	var ve: float = WEAR_RANGE[quality]
	var n_div: int = DIVOTS[quality]
	var n_pm: int = PITCH_MARKS[quality]
	var count := 0
	# On the tee: a scatter of divots just behind and between the markers
	# where everyone tees up.
	var main: Dictionary = tee_boxes[_main_box()]
	for i in n_div / 4:
		var sa := rng.randf_range(maxf(float(main["s0"]) + 1.0, -6.0), 1.3)
		var la := rng.randf_range(-3.2, 3.2)
		var p := layout.tee_pos + _d0 * sa + _r0 * la
		if layout.tee_sdf(p) > -0.5:
			continue
		_wear(quad, p, _d0, false, ve)
		count += 1
	# The landing area: where tee shots come down on par 4s and 5s, and the
	# lay-up area on a par 5.
	var zones: Array = []
	if layout.par >= 4:
		zones.append([clampf(250.0, 180.0, layout.length_m - 120.0), 45.0])
	if layout.par == 5:
		zones.append([layout.length_m - 100.0, 35.0])
	var total := layout.route_cum[layout.route_cum.size() - 1]
	zones.append([total - 55.0, 25.0])   # the approach: divots from the short irons
	for z in zones:
		var want := int(n_div * 0.75 / zones.size())
		var tries := 0
		var got := 0
		while got < want and tries < want * 6:
			tries += 1
			var s: float = float(z[0]) + rng.randfn(0.0, float(z[1]) * 0.45)
			var c := layout.route_point(clampf(s, 0.0, total))
			var r := HoleLayout.right_of(layout.route_dir(clampf(s, 0.0, total)))
			var p := c + r * rng.randfn(0.0, layout.hw * 0.4)
			if terrain.surface_cell(p.x, p.y) != HoleLayout.Surf.FAIRWAY or layout.fairway_sdf(p) > -0.8:
				continue
			_wear(quad, p, layout.route_dir(clampf(s, 0.0, total)), false, ve)
			got += 1
		count += got
		# Pitch marks where balls land.
		var pm := 0
		tries = 0
		while pm < n_pm / zones.size() and tries < n_pm * 6:
			tries += 1
			var s: float = float(z[0]) + rng.randfn(0.0, float(z[1]) * 0.5)
			var c := layout.route_point(clampf(s, 0.0, total))
			var r := HoleLayout.right_of(layout.route_dir(clampf(s, 0.0, total)))
			var p := c + r * rng.randfn(0.0, layout.hw * 0.45)
			if terrain.surface_cell(p.x, p.y) != HoleLayout.Surf.FAIRWAY:
				continue
			_wear(quad, p, layout.route_dir(clampf(s, 0.0, total)), true, ve)
			pm += 1
		count += pm
	stats["wear"] = count


func _wear(quad: Mesh, p: Vector2, along: Vector2, mark: bool, ve: float) -> void:
	# Round 95: the ground grid's cells can say fairway at a bunker's or a
	# pond's edge; the shapes themselves decide.
	if layout.bunker_sdf(p) < 0.4 or not _dry(p, 0.4) or layout.green_sdf(p) < 0.0:
		return
	var n := terrain.normal(p.x, p.y)
	var dir := along.rotated(rng.randf_range(-0.35, 0.35))
	var b := _face_on(dir, n)
	var sz := Vector3(0.06, 1.0, 0.06) * rng.randf_range(0.8, 1.2) if mark else Vector3(rng.randf_range(0.055, 0.08), 1.0, rng.randf_range(0.1, 0.16))
	b = b * Basis.from_scale(sz)
	# Instance colour: r = kind (0 divot, 1 pitch mark), g = seed, b = filled with sand.
	var col := Color(1.0 if mark else 0.0, rng.randf(), 1.0 if rng.randf() < 0.45 else 0.0, 1.0)
	_instance("wear", quad, Transform3D(b, _g3(p) + n * 0.004), col, ve)


const WEAR_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
// Divots (a strip of torn-out turf, bare soil or sand-filled) and pitch
// marks (small dented rings), drawn on a flat quad lying on the turf.
// COLOR.r: 0 divot / 1 pitch mark, COLOR.g: random seed, COLOR.b: sand filled.
varying vec3 info;

void vertex() {
	info = COLOR.rgb;
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vp.xyz *= 0.999;
	POSITION = PROJECTION_MATRIX * vp;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float seed = info.g * 37.0;
	float ang = atan(p.y, p.x);
	float wob = 0.12 * sin(ang * 5.0 + seed) + 0.07 * sin(ang * 11.0 + seed * 2.3);
	vec3 col;
	float a;
	if (info.r < 0.5) {
		float d = length(p) + wob;
		a = 1.0 - step(0.92, d);
		vec3 soil = vec3(0.30, 0.22, 0.14) * (0.8 + 0.3 * hash(floor(UV * 18.0) + seed));
		vec3 sand = vec3(0.66, 0.60, 0.45) * (0.9 + 0.15 * hash(floor(UV * 24.0) + seed));
		col = info.b > 0.5 ? sand : soil;
		// Torn grass edge, a little darker.
		col = mix(col, vec3(0.16, 0.2, 0.08), smoothstep(0.6, 0.9, d) * 0.6);
	} else {
		float d = length(p);
		a = 1.0 - step(0.95, d);
		// A dented ring: darker on one side (where it was pushed in).
		col = vec3(0.17, 0.22, 0.09) * (0.75 + 0.35 * smoothstep(-0.6, 0.6, p.y));
		col = mix(col, vec3(0.26, 0.2, 0.12), smoothstep(0.5, 0.15, abs(d - 0.55)) * 0.5);
	}
	if (a < 0.5) {
		discard;
	}
	ALBEDO = OUTPUT_IS_SRGB ? col : pow(col, vec3(2.2));   // the colours above are sRGB
	ROUGHNESS = 0.95;
}
"""


# ---------------------------------------------------------------------------
# Landmarks for the classic hole types (flags in the hole's spec, see
# course_catalog.gd and hole_layout.gd):
#   "flowers_behind"  a bank of flowering shrubs and a flower bed behind the
#                     green (the creek-guarded par 3)
#   "sea_wall"        a low old dry-stone wall and an old stone cottage near
#                     the line of a seaside dogleg
#   green_tpl "island"  a timber bulkhead round the island and a footbridge
#   w "creek"         a footbridge carries the cart path over the creek
# ---------------------------------------------------------------------------

const FLOWER_SHRUB_COLS := [Color(0.93, 0.36, 0.6), Color(0.84, 0.2, 0.46), Color(0.97, 0.93, 0.94),
	Color(0.98, 0.56, 0.62), Color(0.72, 0.32, 0.74)]
const BED_COLS := [Color(0.98, 0.84, 0.22), Color(0.96, 0.42, 0.2), Color(0.98, 0.97, 0.94), Color(0.95, 0.45, 0.68)]

var landmarks: Array[String] = []
var _plants := {}            # "type|variant|colour" -> [[pos, scale, rot, flat], ...]


## True if the hole's spec carries the given flag, in any of the forms the
## catalog might use: a key of its own, the "f" feature, or a list/string
## under "x", "v", "look" or "flags" (or a `flags` list on the layout).
func has_flag(flag: String) -> bool:
	var sp: Dictionary = layout.spec
	var direct = sp.get(flag, null)
	if direct is bool and direct:
		return true
	for k in ["f", "x", "v", "look", "flags", "feat", "lm"]:
		var v = sp.get(k, null)
		if v is String and (v == flag or flag in String(v).split(",")):
			return true
		if (v is Array or v is PackedStringArray) and flag in v:
			return true
	if "flags" in layout:
		var lf = layout.get("flags")
		if (lf is Array or lf is PackedStringArray) and flag in lf:
			return true
		if lf is Dictionary and lf.get(flag, false):
			return true
	return false


func _build_landmarks() -> void:
	if has_flag("flowers_behind"):
		_build_flower_bank()
	if has_flag("sea_wall"):
		_build_sea_wall()
	if layout.green_tpl == "island" and layout.island_pid >= 0:
		_build_island_bulkhead()
	_flush_plants()


static func _vc_mat(src: Material) -> StandardMaterial3D:
	var m := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
	m.vertex_color_use_as_albedo = true
	return m


## Adds a box (half extents h, in xf's space) with flat normals and colour.
static func _box(st: SurfaceTool, xf: Transform3D, h: Vector3, col: Color, skip_bottom := true) -> void:
	var faces := [
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.BACK, Vector3.UP, Vector3.LEFT],
		[Vector3.FORWARD, Vector3.UP, Vector3.RIGHT], [Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT],
	]
	for f in faces:
		var n: Vector3 = f[0]
		if skip_bottom and n == Vector3.DOWN:
			continue
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var c := n * h
		var uu := u * h
		var vv := v * h
		var q := [c - uu - vv, c + uu - vv, c + uu + vv, c - uu + vv]
		var wn := (xf.basis * n).normalized()
		# Wind so the face points out along n.
		var order := [0, 1, 2, 0, 2, 3] if u.cross(v).dot(n) < 0.0 else [0, 2, 1, 0, 3, 2]
		for k in order:
			st.set_color(col)
			st.set_normal(wn)
			st.add_vertex(xf * q[k])


## Adds one triangle with a flat normal facing roughly toward out.
static func _tri3(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, out: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot(out) < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	for v in [a, c, b]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)


func _mesh_node(name_: String, parts: Array, view_end: float) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for p in parts:
		var st: SurfaceTool = p[0]
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, p[1])
	var mi := MeshInstance3D.new()
	mi.name = name_
	mi.mesh = mesh
	if view_end > 0.0:
		mi.visibility_range_end = view_end
		mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(mi)
	return mi


func _plant(type: String, col_i: int, cols: Array, p: Vector2, s: float, flat := 1.0) -> void:
	var k := "%s|%d|%d|%d" % [type, rng.randi() % TreeFactory.VARIANTS, col_i, cols.size()]
	if not _plants.has(k):
		_plants[k] = [cols[col_i]]
	_plants[k].append([_g3(p) - Vector3(0, 0.08, 0), s, rng.randf() * TAU, flat])


func _flush_plants() -> void:
	if _plants.is_empty() or world.foliage_mat == null:
		return
	for k in _plants:
		var parts: PackedStringArray = String(k).split("|")
		var list: Array = _plants[k]
		var leaf: Color = list[0]
		var mesh := TreeFactory.build_mesh(parts[0], int(parts[1]), leaf, Color(0.3, 0.22, 0.14), true)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = list.size() - 1
		for i in range(1, list.size()):
			var it: Array = list[i]
			var s: float = it[1]
			var b := Basis(Vector3.UP, it[2]).scaled(Vector3(s, s * float(it[3]), s))
			mm.set_instance_transform(i - 1, Transform3D(b, it[0]))
			mm.set_instance_color(i - 1, Color(1, 1, 1, 1))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Plants"
		mmi.multimesh = mm
		mmi.material_override = world.foliage_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	_plants.clear()


## Clear ground for planting or building: rough (or waste), away from play.
func _land_ok(p: Vector2, r: float) -> bool:
	var s := terrain.surface_cell(p.x, p.y)
	if s != HoleLayout.Surf.ROUGH and s != HoleLayout.Surf.WASTE and s != HoleLayout.Surf.OOB:
		return false
	if layout.bunker_sdf(p) < r + 1.5 or layout.green_sdf(p) < r + 5.0 or layout.tee_sdf(p) < r + 2.0:
		return false
	if layout.coll_sdf(p) < r + 0.5:
		return false
	if layout.pond_count > 0 and layout.pond_sdf(p) < r + 1.5:
		return false
	if layout.has_sea and (layout.sea_sdf(p) > -(r + 6.0) or terrain.height(p.x, p.y) < 1.2):
		return false
	if not terrain.in_grid(p.x, p.y):
		return false
	return _free(p, r)


# --- Flowers behind the green ------------------------------------------------

func _build_flower_bank() -> void:
	var gd := layout.green_dir
	var bed := PackedVector2Array()
	var rads: Array[float] = []
	var a := -64.0
	while a <= 64.0:
		var dir := gd.rotated(deg_to_rad(a))
		var edge := 0.0
		while edge < 60.0 and layout.green_sdf(layout.green_c + dir * edge) < 0.0:
			edge += 0.5
		var rad := edge + 9.0
		var found := -1.0
		while rad < edge + 22.0:
			var p := layout.green_c + dir * rad
			if _land_ok(p, 2.2) and not _near_tree(p, 1.5) and terrain.normal(p.x, p.y).y > 0.85:
				found = rad
				break
			rad += 1.0
		if found > 0.0:
			bed.append(layout.green_c + dir * found)
			rads.append(found)
		else:
			bed.append(Vector2.INF)
			rads.append(-1.0)
		a += 3.0
	# Longest run of good spots, with a smoothed radius.
	var best: Array = []
	var cur: Array = []
	for i in bed.size():
		if bed[i] == Vector2.INF or (not cur.is_empty() and absf(rads[i] - rads[cur[-1]]) > 4.0):
			if cur.size() > best.size():
				best = cur
			cur = []
			if bed[i] == Vector2.INF:
				continue
		cur.append(i)
	if cur.size() > best.size():
		best = cur
	if best.size() < 6:
		return
	var line := PackedVector2Array()
	for j in best.size():
		var i: int = best[j]
		var sm := 0.0
		var n := 0
		for jj in range(maxi(j - 2, 0), mini(j + 3, best.size())):
			sm += rads[best[jj]]
			n += 1
		var dir := (bed[i] - layout.green_c).normalized()
		line.append(layout.green_c + dir * (sm / n))
	line = _resample(_chaikin(line), 1.0)
	var pts := PackedVector2Array()
	for p in line:
		if _land_ok(p, 1.6):
			pts.append(p)
	if pts.size() < 10:
		return
	# The mulched bed.
	var mi := MeshInstance3D.new()
	mi.name = "FlowerBed"
	mi.mesh = _ribbon(pts, 1.8)
	var mat := _path_material()
	mat.set_shader_parameter("base_col", Color(0.24, 0.16, 0.11))
	mat.set_shader_parameter("tyre_amt", 0.0)
	mat.set_shader_parameter("has_art", false)   # mulch, not paving
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Low mounds of bedding flowers in two rows, in drifts of one colour.
	var drift := rng.randi() % BED_COLS.size()
	for i in pts.size():
		if i % 7 == 0:
			drift = (drift + 1 + rng.randi() % 2) % BED_COLS.size()
		var p := pts[i]
		var dir := (p - layout.green_c).normalized()
		for row in [-0.75, 0.75]:
			var q: Vector2 = p + dir * float(row) + Vector2(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2))
			_plant("dry_shrub", drift, BED_COLS, q, rng.randf_range(0.55, 0.75), 0.75)
	# Wildflower detail in the bed close up (High and Ultra).
	if quality >= 1 and world.landscape and world.landscape.flower_mat:
		var meshes: Array = []
		for c in BED_COLS:
			meshes.append(world.landscape._flower_mesh(c, 900 + meshes.size()))
		for k in meshes.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true  # Round 12: see Perf.white_instances
			mm.mesh = meshes[k]
			var xs: Array[Transform3D] = []
			for i in range(k, pts.size(), meshes.size()):
				var dir := (pts[i] - layout.green_c).normalized()
				var q := pts[i] + dir * rng.randf_range(-1.3, 1.3)
				xs.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * 1.3), _g3(q)))
			mm.instance_count = xs.size()
			Perf.white_instances(mm)
			for i in xs.size():
				mm.set_instance_transform(i, xs[i])
			var fmi := MultiMeshInstance3D.new()
			fmi.multimesh = mm
			fmi.material_override = world.landscape.flower_mat
			fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(fmi)
	for i in range(0, pts.size(), 2):
		_take(pts[i], 1.8)
	# The bank of flowering shrubs behind the bed: a front row of smaller
	# bushes and a taller back row; mostly in flower, a few plain green.
	var green_leaf := Color(0.22, 0.36, 0.14)
	var cols: Array = FLOWER_SHRUB_COLS.duplicate()
	cols.append(green_leaf)
	var count := 0
	for row in [[3.6, 1.9, 0.9, 1.3], [6.4, 2.4, 1.3, 1.9], [9.6, 3.0, 1.6, 2.3]]:
		var u := 0.0
		var cl := _cumulate(pts)
		var L := cl[cl.size() - 1]
		var k := 0
		while u < L:
			while k < cl.size() - 2 and cl[k + 1] < u:
				k += 1
			var p := pts[k]
			var dir := (p - layout.green_c).normalized()
			var q: Vector2 = p + dir * (float(row[0]) + rng.randf_range(-0.6, 0.6))
			u += float(row[1]) * rng.randf_range(0.8, 1.2)
			if not _land_ok(q, 1.2) or _near_tree(q, 1.0):
				continue
			var ci := rng.randi() % cols.size()
			if rng.randf() < 0.2:
				ci = cols.size() - 1
			var s := rng.randf_range(float(row[2]), float(row[3]))
			_plant("shrub", ci, cols, q, s)
			world._register_tree_collision("shrub", _g3(q), s, 0.0)
			_take(q, s * 1.1)
			count += 1
	landmarks.append("flowers_behind")
	stats["flower_shrubs"] = count


# --- Old stone wall and cottage on the seaside dogleg ----------------------

func _build_sea_wall() -> void:
	var total := layout.route_cum[layout.route_cum.size() - 1]
	var dog: float = layout.spec.get("d", 0.0)
	var s_corner := total * 0.55
	if layout.route.size() > 2:
		s_corner = layout.route_cum[1]
	# The wall runs along the inside of the dogleg (or the landward side).
	var wside := signf(dog) if absf(dog) > 0.05 else -1.0
	if layout.has_sea:
		var c := layout.route_point(s_corner)
		var r := HoleLayout.right_of(layout.route_dir(s_corner))
		if layout.sea_sdf(c + r * wside * 40.0) > layout.sea_sdf(c - r * wside * 40.0):
			wside = -wside
	var s0 := maxf(s_corner - 95.0, 30.0)
	var s1 := minf(s_corner + 45.0, total - 50.0)
	var line := PackedVector2Array()
	var offs: Array[float] = []
	var s := s0
	while s <= s1:
		var c := layout.route_point(s)
		var r := HoleLayout.right_of(layout.route_dir(s))
		var off := layout.hw
		while off < layout.oob - 6.0 and layout.fairway_sdf(c + r * wside * off) < 9.0:
			off += 1.0
		offs.append(off)
		line.append(c)
		s += 3.0
	if line.size() < 8:
		return
	# Smooth the offset (widest nearby first), then lay the line out.
	var pts := PackedVector2Array()
	for i in line.size():
		var mx := 0.0
		for j in range(maxi(i - 3, 0), mini(i + 4, line.size())):
			mx = maxf(mx, offs[j])
		var ss := s0 + i * 3.0
		var r := HoleLayout.right_of(layout.route_dir(ss))
		pts.append(line[i] + r * wside * (mx + 2.0))
	pts = _resample(_chaikin(_chaikin(pts)), 1.15)
	var stone := SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var built := 0
	var gap := 0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var m := (a + b) * 0.5
		if gap > 0:
			gap -= 1
			continue
		if rng.randf() < 0.012:
			gap = rng.randi_range(2, 4)     # a tumbled gap
			continue
		if not _land_ok(m, 0.5) or _near_tree(m, 0.5):
			continue
		var dir := (b - a).normalized()
		var ya := terrain.height(a.x, a.y)
		var yb := terrain.height(b.x, b.y)
		var lo := minf(ya, yb) - 0.25
		var ht := 0.82 + 0.1 * sin(i * 0.7) + rng.randf_range(-0.06, 0.06)
		var top := maxf(ya, yb) + ht
		var basis := Basis(Vector3.UP, atan2(dir.x, dir.y))
		var tone := rng.randf_range(0.82, 1.08)
		var col := Color(0.86 * tone, 0.84 * tone, 0.8 * tone)
		var len := a.distance_to(b) * 0.5 + 0.04
		var ctr := Vector3(m.x, (lo + top) * 0.5, m.y)
		# Battered: a little wider at the foot.
		_box(stone, Transform3D(basis, ctr), Vector3(0.3, (top - lo) * 0.5, len), col)
		_box(stone, Transform3D(basis, Vector3(m.x, lo + 0.25, m.y)), Vector3(0.36, 0.25, len), col * 0.92)
		# Rough coping stones set on edge along the top.
		var nc := 3
		for k in nc:
			var t := (k + 0.5) / nc - 0.5
			var cp: Vector2 = m + dir * (t * len * 2.0)
			var ch := rng.randf_range(0.1, 0.2)
			var cb := Basis(Vector3.UP, atan2(dir.x, dir.y) + rng.randf_range(-0.15, 0.15)) * Basis(Vector3.FORWARD, rng.randf_range(-0.12, 0.12))
			_box(stone, Transform3D(cb, Vector3(cp.x, top + ch * 0.5, cp.y)), Vector3(0.25, ch * 0.5, len / nc * 0.85), col * rng.randf_range(0.85, 1.0))
		_take(m, 0.6)
		built += 1
	if built < 10:
		return
	var smat := _vc_mat(Props._std("Stone2"))
	smat.uv1_scale = Vector3(1.3, 1.3, 1.3)
	_mesh_node("SeaWall", [[stone, smat]], 0.0)
	landmarks.append("sea_wall")
	stats["wall_m"] = built
	# The cottage: just beyond the wall at the corner, gable end to the hole.
	var cc := layout.route_point(s_corner)
	var cr := HoleLayout.right_of(layout.route_dir(s_corner))
	var best_off := 0.0
	var off := layout.hw + 16.0
	while off < layout.oob + 10.0:
		var p := cc + cr * wside * off
		var ok := true
		for q in [p, p + cr * 5.0, p - cr * 5.0, p + layout.route_dir(s_corner) * 7.0, p - layout.route_dir(s_corner) * 7.0]:
			if not _land_ok(q, 2.0) or _near_tree(q, 3.0):
				ok = false
				break
		if ok and layout.fairway_sdf(p) > 18.0:
			best_off = off
			break
		off += 2.0
	if best_off > 0.0:
		var p := cc + cr * wside * best_off
		_build_cottage(p, layout.route_dir(s_corner))
		_take(p, 8.0)


## A small old stone cottage: rubble walls, a slate roof with a chimney,
## dark small windows and a timber door. Its long side runs along `along`.
func _build_cottage(p: Vector2, along: Vector2) -> void:
	var stone := SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roof := SurfaceTool.new()
	roof.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := 6.2     # half length
	var W := 3.3     # half width
	var H := 3.0     # eaves height above the highest corner
	var R := 2.4     # ridge above the eaves
	var x := Vector3(along.x, 0, along.y)
	var z := Vector3(along.y, 0, -along.x)
	var basis := Basis(z, Vector3.UP, x)   # local +Z runs along the long side
	var hs: Array[float] = []
	for cx in [-W, W]:
		for cz in [-L, L]:
			var q: Vector3 = Vector3(p.x, 0, p.y) + z * cx + x * cz
			hs.append(terrain.height(q.x, q.z))
	var lo: float = hs.min() - 0.4
	var hi: float = hs.max()
	var base := Vector3(p.x, 0.0, p.y)
	var col := Color(0.9, 0.87, 0.82)
	var y0 := lo
	var y1 := hi + H
	var xf := Transform3D(basis, base)
	# Walls.
	_box(stone, xf * Transform3D(Basis(), Vector3(0, (y0 + y1) * 0.5, 0)), Vector3(W, (y1 - y0) * 0.5, L), col)
	# Gable ends.
	for e in [-1.0, 1.0]:
		var a := xf * Vector3(-W, y1, e * L)
		var b := xf * Vector3(W, y1, e * L)
		var c := xf * Vector3(0, y1 + R, e * L)
		_tri3(stone, a, b, c, col, x * e)
	# Chimney on one gable.
	_box(stone, xf * Transform3D(Basis(), Vector3(0, y1 + R * 0.75, L - 0.45)), Vector3(0.5, R * 0.55 + 0.6, 0.45), col * 0.95)
	# Roof: two slate slabs with a small overhang.
	var ang := atan2(R, W)
	var slope := sqrt(R * R + W * W)
	var slate := Color(0.3, 0.32, 0.35)
	for sd in [-1.0, 1.0]:
		var rb := Basis(Vector3.BACK, -sd * ang)
		var ctr := Vector3(sd * W * 0.5, y1 + R * 0.5 + 0.08, 0)
		_box(roof, xf * Transform3D(rb, ctr), Vector3(slope * 0.5 + 0.35, 0.08, L + 0.35), slate, false)
	# Windows and a door: dark recesses on the long sides, framed in pale stone.
	var dark := Color(0.06, 0.06, 0.07)
	var frame := Color(1.0, 0.98, 0.94)
	for sd in [-1.0, 1.0]:
		for wz in [-3.4, 0.3, 3.4]:
			var is_door: bool = sd > 0.0 and wz == 0.3
			var wy := hi + (1.0 if is_door else 1.55)
			var hh := 1.0 if is_door else 0.48
			var hw := 0.5 if is_door else 0.42
			_box(stone, xf * Transform3D(Basis(), Vector3(sd * (W + 0.01), wy, wz)), Vector3(0.04, hh + 0.1, hw + 0.1), frame)
			_box(stone, xf * Transform3D(Basis(), Vector3(sd * (W + 0.03), wy, wz)), Vector3(0.04, hh, hw), dark if not is_door else Color(0.22, 0.12, 0.08))
	var smat := _vc_mat(Props._std("Stone"))
	smat.uv1_scale = Vector3(0.9, 0.9, 0.9)
	var rmat := StandardMaterial3D.new()
	rmat.vertex_color_use_as_albedo = true
	rmat.roughness = 0.6
	rmat.albedo_color = Color(0.85, 0.87, 0.9)
	_mesh_node("Cottage", [[stone, smat], [roof, rmat]], 0.0)
	# Some shrubs round its foot.
	for k in 6:
		var q := p + along.rotated(rng.randf() * TAU) * rng.randf_range(7.5, 9.5)
		if _land_ok(q, 0.8):
			_plant("shrub", 0, [Color(0.25, 0.36, 0.17)], q, rng.randf_range(0.7, 1.1))
	landmarks.append("cottage")


# --- Island green: timber bulkhead and footbridge --------------------------

## The island's shore: points round the green where the dry land ends.
func _island_ring() -> PackedVector2Array:
	var ring := PackedVector2Array()
	var n := 120
	for i in n:
		var dir := Vector2.from_angle(TAU * i / n)
		var r := 2.0
		while r < 70.0 and layout.pond_sdf(layout.green_c + dir * r) >= 0.0:
			r += 0.2
		if r >= 70.0:
			return PackedVector2Array()
		ring.append(layout.green_c + dir * (r - 0.1))
	return ring


func _build_island_bulkhead() -> void:
	var ring := _island_ring()
	if ring.size() < 20:
		return
	var level: float = layout.pond_level[layout.island_pid]
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := ring.size()
	# Smooth the ring a little.
	var sm := PackedVector2Array()
	for i in n:
		sm.append((ring[(i - 1 + n) % n] + ring[i] * 2.0 + ring[(i + 1) % n]) * 0.25)
	var line := _resample(sm + PackedVector2Array([sm[0]]), 0.32)
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var m := (a + b) * 0.5
		var out := (m - layout.green_c).normalized()
		var dir := (b - a).normalized()
		var land := terrain.height(m.x - out.x * 0.4, m.y - out.y * 0.4)
		var top := maxf(land + 0.06, level + 0.3)
		var bot := level - 0.6
		var tone := rng.randf_range(0.78, 1.05)
		var col := Color(tone, tone * 0.97, tone * 0.93)
		var basis := Basis(Vector3.UP, atan2(dir.x, dir.y))
		var len := a.distance_to(b) * 0.5 - 0.012
		_box(wood, Transform3D(basis, Vector3(m.x, (top + bot) * 0.5, m.y) + Vector3(out.x, 0, out.y) * 0.07), Vector3(0.07, (top - bot) * 0.5, len), col)
		# A heavier cap rail and a post every few boards.
		_box(wood, Transform3D(basis, Vector3(m.x, top + 0.04, m.y) + Vector3(out.x, 0, out.y) * 0.05), Vector3(0.12, 0.05, len + 0.013), col * 0.82)
		if i % 8 == 0:
			_box(wood, Transform3D(basis, Vector3(m.x, (top + bot) * 0.5 + 0.03, m.y) + Vector3(out.x, 0, out.y) * 0.2), Vector3(0.11, (top - bot) * 0.5 + 0.03, 0.11), col * 0.7)
	var wmat := _vc_mat(Props._std("Wood"))
	wmat.uv1_scale = Vector3(4.0, 0.6, 4.0)
	var node := _mesh_node("Bulkhead", [[wood, wmat]], 0.0)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if quality == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	landmarks.append("bulkhead")
	# Footbridge: from the island across to the bank on the path side,
	# angled a little toward the back of the green (out of the line of play).
	var bdir := (HoleLayout.right_of(layout.green_dir) * side + layout.green_dir * 0.55).normalized()
	var start := Vector2.INF
	var best := 1e9
	for p in sm:
		var d := (p - layout.green_c).normalized().distance_to(bdir)
		if d < best:
			best = d
			start = p
	if start == Vector2.INF:
		return
	var e := start + bdir * 0.5
	var steps := 0
	while steps < 200 and layout.pond_sdf(e) < 1.2:
		e += bdir * 0.25
		steps += 1
	if steps >= 200:
		return
	e += bdir * 1.0
	_build_footbridge(start - bdir * 1.2, e, level)


## A timber footbridge from a to b over water at `level`: plank deck with a
## gentle arch, posts and hand rails.
func _build_footbridge(a: Vector2, b: Vector2, level: float, half_w := 0.9) -> void:
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dir := (b - a).normalized()
	var across := Vector2(-dir.y, dir.x)
	var L := a.distance_to(b)
	var ha := terrain.height(a.x, a.y)
	var hb := terrain.height(b.x, b.y)
	var basis := Basis(Vector3.UP, atan2(dir.x, dir.y))
	var nplank := int(L / 0.2)
	var deck_y := func(t: float) -> float:
		var y := lerpf(ha, hb, t) + 0.12
		return maxf(y, level + 0.4) + sin(t * PI) * minf(0.6, L * 0.03)
	for k in nplank:
		var t := (k + 0.5) / nplank
		var p := a + dir * (t * L)
		var y: float = deck_y.call(t)
		var t2 := minf(t + 1.0 / nplank, 1.0)
		var slope := (float(deck_y.call(t2)) - y) * nplank / L
		var pb := basis * Basis(Vector3.RIGHT, -atan(slope))
		var tone := rng.randf_range(0.85, 1.05)
		_box(wood, Transform3D(pb, Vector3(p.x, y, p.y)), Vector3(half_w, 0.035, 0.085), Color(tone, tone, tone))
	# Stringers under the deck and posts with rails on both sides.
	var nposts := maxi(2, int(L / 2.2) + 1)
	for sd in [-1.0, 1.0]:
		var prev := Vector3.INF
		for k in nposts:
			var t := float(k) / (nposts - 1)
			var p: Vector2 = a + dir * (t * L) + across * sd * (half_w - 0.05)
			var y: float = deck_y.call(t)
			_box(wood, Transform3D(basis, Vector3(p.x, y + 0.45, p.y)), Vector3(0.06, 0.52, 0.06), Color(0.75, 0.75, 0.75))
			var top := Vector3(p.x, y + 0.95, p.y)
			if prev != Vector3.INF:
				var mid := (prev + top) * 0.5
				var seg := top - prev
				var rb := Basis.looking_at(seg.normalized(), Vector3.UP)
				_box(wood, Transform3D(rb, mid), Vector3(0.05, 0.045, seg.length() * 0.5 + 0.04), Color(0.9, 0.9, 0.9))
				_box(wood, Transform3D(rb, mid - Vector3(0, 0.45, 0)), Vector3(0.03, 0.035, seg.length() * 0.5), Color(0.85, 0.85, 0.85))
			prev = top
		# Stringer.
		var s0 := Vector3(a.x + across.x * sd * 0.6, float(deck_y.call(0.0)) - 0.12, a.y + across.y * sd * 0.6)
		var s1 := Vector3(b.x + across.x * sd * 0.6, float(deck_y.call(1.0)) - 0.12, b.y + across.y * sd * 0.6)
		var sb := Basis.looking_at((s1 - s0).normalized(), Vector3.UP)
		_box(wood, Transform3D(sb, (s0 + s1) * 0.5 + Vector3(0, minf(0.6, L * 0.03) * 0.5, 0)), Vector3(0.08, 0.12, L * 0.5), Color(0.6, 0.6, 0.6))
	var wmat := _vc_mat(Props._std("Wood"))
	wmat.uv1_scale = Vector3(2.0, 2.0, 0.5)
	_mesh_node("Footbridge", [[wood, wmat]], 0.0)
	_take((a + b) * 0.5, L * 0.5)
	landmarks.append("footbridge")


## Round 68: by the clubhouse (holes 1 and 10), the row of parked carts
## stands on a paved cart park, and a cart way runs from it out to the
## hole's cart path, so the carts you see have somewhere to come from.
func _build_club_lot() -> void:
	if _life == null or path_line.size() < 4 or float(_life.get("park_side")) == 0.0:
		return
	var club: Node3D = _life.get("_club_root")
	if club == null:
		return
	var xf := club.transform
	var sx: float = _life.get("park_side")
	var n: int = CourseLife.PARKED[quality]
	var z_hi := 8.0 + 1.6
	var z_lo := 8.0 - (n - 1) * 1.6 - 1.6
	var lot := PackedVector2Array()
	var z := z_lo
	while z <= z_hi + 0.01:
		var w := xf * Vector3(sx, 0.0, z)
		lot.append(Vector2(w.x, w.z))
		z += 1.0
	var pmat := _path_material()
	var mi := MeshInstance3D.new()
	mi.name = "CartPark"
	mi.mesh = _ribbon(lot, 1.9)
	mi.material_override = pmat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	world.clear_grass_along(lot, 1.9 + 0.5)
	# Out from the front of the park, across the lawn and on to the nearest
	# point of the cart path, keeping off the fairway and clear of trees.
	var w0 := xf * Vector3(sx, 0.0, z_hi + 1.0)
	var w1 := xf * Vector3(sx + (2.5 if sx > 0.0 else -2.5), 0.0, 24.0)
	var a := Vector2(w0.x, w0.z)
	var b := Vector2(w1.x, w1.z)
	var best := 0
	var bd := 1e18
	for i in path_line.size():
		var d := path_line[i].distance_squared_to(b)
		if d < bd:
			bd = d
			best = i
	var c := path_line[best]
	if b.distance_to(c) > 260.0:
		stats["club_way_why"] = "far %d m" % roundi(b.distance_to(c))
		return
	var way := PackedVector2Array([a, b, b.lerp(c, 0.5), c])
	for it in 3:
		way = _chaikin(way)
	way = _resample(way, 1.5)
	for i in way.size():
		var p := way[i]
		for t in layout.trees:
			var tp: Vector2 = t["pos"]
			var need := 2.2 + 0.6 * float(t.get("scale", 1.0))
			var dd := p.distance_to(tp)
			if dd < need and dd > 0.01:
				p = tp + (p - tp) / dd * need
		way[i] = p
		var h := terrain.height(p.x, p.y)
		var sf := layout.surface_at(p, h)
		if sf in [HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.WATER, HoleLayout.Surf.TEE] or terrain.normal(p.x, p.y).y < 0.85:
			stats["club_way_why"] = "%s ny %.2f at %d/%d" % [HoleLayout.SURF_NAMES[sf], terrain.normal(p.x, p.y).y, i, way.size()]
			return
	var wm := MeshInstance3D.new()
	wm.name = "CartWay"
	wm.mesh = _ribbon(way, 1.25)
	wm.material_override = pmat
	wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wm)
	world.clear_grass_along(way, 1.25 + 0.6)
	extra_paths.append(lot)
	extra_paths.append(way)
	stats["club_way_m"] = roundi(_cumulate(way)[way.size() - 1])


# ---------------------------------------------------------------------------
# Round 95: the practice putting green by the clubhouse
# ---------------------------------------------------------------------------

## Half size of the practice green (local x across the clubhouse's front,
## local z out from it) and the collar round it, in metres.
const PG_HALF := Vector2(8.0, 5.5)
const PG_COLLAR := 0.9
## Where to try it, in the clubhouse's own frame (+Z out of the front,
## x mirrored so +x is away from the cart park).
const PG_SPOTS := [Vector2(26.0, 30.0), Vector2(16.0, 40.0), Vector2(34.0, 12.0), Vector2(0.0, 42.0),
		Vector2(30.0, 44.0), Vector2(40.0, 26.0), Vector2(-16.0, 42.0), Vector2(38.0, -4.0), Vector2(0.0, 56.0)]

## A mown practice green on the lawn by the clubhouse with a few short
## practice flags and balls on it and a small sign: two draw calls and a
## sign. It sits on the lawn clear of the clubhouse, its terrace walk, the
## cart park and the paths, the trees and the course, on gentle ground.
func _build_practice_green() -> void:
	if _life == null:
		return
	var club: Node3D = _life.get("_club_root")
	if club == null:
		return
	var xf := club.transform
	var sx: float = _life.get("park_side")
	var away := -1.0 if sx > 0.0 else 1.0
	var why := ""
	var best := Vector2.INF
	var best_local := Vector2.ZERO
	var spots: Array = PG_SPOTS.duplicate()
	var grid: Array = []
	for gx in range(-56, 57, 8):
		for gz in range(-24, 81, 8):
			grid.append(Vector2(gx, gz))
	grid.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_to(Vector2(22, 30)) < b.distance_to(Vector2(22, 30)))
	spots.append_array(grid)
	for sp: Vector2 in spots:
		var lp := Vector2(sp.x * away, sp.y)
		why = _pg_local_clash(lp, sx)
		if why != "":
			continue
		var w := xf * Vector3(lp.x, 0.0, lp.y)
		why = _pg_ground_clash(Vector2(w.x, w.z), xf.basis)
		if why == "":
			best = Vector2(w.x, w.z)
			best_local = lp
			break
	if best == Vector2.INF:
		stats["practice_green_why"] = why
		return
	var ax3 := xf.basis.x
	var az3 := xf.basis.z
	var ax := Vector2(ax3.x, ax3.z).normalized()
	var az := Vector2(az3.x, az3.z).normalized()
	_life.call("_clear_trees", best, PG_HALF.x + 4.0)
	world.clear_grass_along(PackedVector2Array([best - ax * (PG_HALF.x - PG_HALF.y * 0.5), best + ax * (PG_HALF.x - PG_HALF.y * 0.5)]), PG_HALF.y + PG_COLLAR + 0.4)
	_take(best, PG_HALF.x + PG_COLLAR + 1.0)
	pg_center = best
	_pg_ax = ax
	_pg_az = az
	# The turf: a green with gentle lobes (not a perfect oval) and a collar
	# of longer grass round it; the mowing stripes are drawn by its shader.
	var gc: Color = theme["green"]
	var fw: Color = theme.get("fairway", gc)
	var green := gc * 0.72
	green.a = 1.0
	var collar := fw.lerp(gc, 0.5) * 0.8
	collar.a = 1.0
	var ph := Vector2(rng.randf() * TAU, rng.randf() * TAU)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 48
	var rings := [0.0, 0.3, 0.55, 0.75, 0.9, 1.0, -1.0]      # -1: the collar's outer edge
	var pts: Array = []
	for ri in rings.size():
		var ring: Array = []
		for k in seg:
			var a := TAU * k / seg
			var lobe := 1.0 + 0.07 * sin(2.0 * a + ph.x) + 0.045 * sin(3.0 * a + ph.y)
			var e := Vector2(cos(a), sin(a)) * lobe
			var f: float = float(rings[ri])
			var half := PG_HALF * f if f >= 0.0 else PG_HALF + Vector2.ONE * PG_COLLAR
			var q := best + ax * (e.x * half.x) + az * (e.y * half.y)
			ring.append(Vector3(q.x, float(_life.call("_gy", q.x, q.y)) + 0.05, q.y))
		pts.append(ring)
	for ri in pts.size() - 1:
		var on_green := ri < pts.size() - 2
		for k in seg:
			var k2 := (k + 1) % seg
			_pg_quad(st, pts[ri][k], pts[ri][k2], pts[ri + 1][k2], pts[ri + 1][k], green if on_green else collar,
					1.0 if on_green else 0.0, 1.0 if on_green else 0.0)
	var gmat := ShaderMaterial.new()
	gmat.shader = load("res://shaders/practice_green.gdshader")
	gmat.set_shader_parameter("noise_tex", Textures.noise_tex)
	gmat.set_shader_parameter("stripe_axis", ax)
	var gm := MeshInstance3D.new()
	gm.name = "PracticeGreen"
	gm.mesh = st.commit()
	gm.material_override = gmat
	gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gm)
	# Cups with short practice flags (club colours) and a few balls: one mesh.
	var cols := [theme.get("flag", Color(0.85, 0.16, 0.14)), Color(0.96, 0.96, 0.92), Color(0.1, 0.22, 0.42), Color(0.98, 0.78, 0.14)]
	var cup_at := [Vector2(-0.55, -0.35), Vector2(0.5, 0.4), Vector2(0.05, -0.05), Vector2(0.6, -0.45)]
	var ps := SurfaceTool.new()
	ps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wind := -ax.rotated(rng.randf_range(-0.6, 0.6))
	var nballs := 0
	for i in cup_at.size():
		var sp: Vector2 = cup_at[i]
		var q := best + ax * (sp.x * PG_HALF.x) + az * (sp.y * PG_HALF.y)
		var y: float = _life.call("_gy", q.x, q.y) + 0.052
		_pg_cup(ps, Vector3(q.x, y, q.y))
		_pg_flag(ps, Vector3(q.x, y, q.y), wind, cols[i])
		_record_prop("PracticeFlag", Transform3D(Basis.IDENTITY, Vector3(q.x, y, q.y)), AABB(Vector3(-0.01, -0.01, -0.01), Vector3(0.02, 0.6, 0.02)))
		# Two or three balls lying round each cup, a putt or two away.
		for b in rng.randi_range(1, 3):
			var bp := q + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.4, 2.6)
			var bl := (bp - best)
			if absf(bl.dot(ax)) > PG_HALF.x * 0.9 or absf(bl.dot(az)) > PG_HALF.y * 0.9:
				continue
			var by: float = _life.call("_gy", bp.x, bp.y) + 0.05 + 0.0213
			_pg_ball(ps, Vector3(bp.x, by, bp.y))
			nballs += 1
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.vertex_color_is_srgb = true
	pm.roughness = 0.5
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fm := MeshInstance3D.new()
	fm.name = "PracticeFlags"
	fm.mesh = ps.commit()
	fm.material_override = pm
	fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fm.visibility_range_end = PROP_RANGE[quality]
	fm.visibility_range_end_margin = 8.0
	fm.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(fm)
	# A small sign at the corner nearest the clubhouse.
	var sgn_l := best_local + Vector2(-signf(best_local.x) * (PG_HALF.x * 0.55) if absf(best_local.x) > 1.0 else -PG_HALF.x * 0.55, -(PG_HALF.y + PG_COLLAR + 1.2))
	var sw := xf * Vector3(sgn_l.x, 0.0, sgn_l.y)
	var sp2 := Vector2(sw.x, sw.z)
	if _pg_ground_ok(sp2) and _path_dist(sp2) > 2.2:
		var sign := Props.cart_sign()
		var to_club := Vector2(xf.origin.x - sp2.x, xf.origin.z - sp2.y).normalized()
		_place(sign, Transform3D(_face(to_club), Vector3(sp2.x, float(_life.call("_gy", sp2.x, sp2.y)) - 0.03, sp2.y)), PROP_RANGE[quality])
		var l := Props.label3d("PRACTICE GREEN", 40, 0.0009, Color(0.96, 0.96, 0.93))
		l.position = Vector3(0.0, 0.6, 0.024)
		l.visibility_range_end = 40.0
		sign.add_child(l)
		_take(sp2, 0.6)
		_solid(sp2, 0.3, "sign")
	stats["practice_green"] = "%d,%d" % [roundi(best.x), roundi(best.y)]
	stats["practice_balls"] = nballs


## Why the practice green can't go at lp (clubhouse frame), or "".
func _pg_local_clash(lp: Vector2, park_x: float) -> String:
	var r := Rect2(lp - PG_HALF - Vector2.ONE * (PG_COLLAR + 1.5), (PG_HALF + Vector2.ONE * (PG_COLLAR + 1.5)) * 2.0)
	if r.intersects(CourseLife.CLUB_FOOT.grow(3.0)):
		return "clubhouse"
	# The golfers strolling on the lawn in front (course_life.gd).
	if r.intersects(Rect2(-14.0, 22.0, 27.0, 4.0)):
		return "lawn walk"
	if park_x != 0.0:
		var n: int = CourseLife.PARKED[quality]
		var park := Rect2(park_x - 3.5, 8.0 - (n - 1) * 1.6 - 3.0, 7.0, (n - 1) * 1.6 + 20.0)
		if r.intersects(park):
			return "cart park"
	return ""


## Why the practice green can't go at p (world), or "".
func _pg_ground_clash(p: Vector2, b: Basis) -> String:
	var ax := Vector2(b.x.x, b.x.z).normalized()
	var az := Vector2(b.z.x, b.z.z).normalized()
	var lo := 1e9
	var hi := -1e9
	for k in 17:
		var q := p
		if k > 0:
			var a := TAU * (k - 1) / 16.0
			q = p + ax * (cos(a) * (PG_HALF.x + PG_COLLAR + 1.0)) + az * (sin(a) * (PG_HALF.y + PG_COLLAR + 1.0))
		if not _pg_ground_ok(q):
			return "ground"
		if _path_dist(q) < 1.25 + 1.0:
			return "path"
		if _near_tree(q, 1.0):
			return "tree"
		var h: float = _life.call("_gy", q.x, q.y)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if hi - lo > 0.9:
		return "slope %.1f m" % (hi - lo)
	if not _free(p, PG_HALF.x + PG_COLLAR):
		return "taken"
	return ""


## Dry, plain grass (rough or beyond the boundary), not part of the hole.
func _pg_ground_ok(q: Vector2) -> bool:
	var h: float = _life.call("_gy", q.x, q.y)
	var s := layout.surface_at(q, h)
	if not (s in [HoleLayout.Surf.ROUGH, HoleLayout.Surf.OOB, HoleLayout.Surf.FIRST_CUT, HoleLayout.Surf.WASTE]):
		return false
	if layout.green_sdf(q) < 15.0 or layout.fairway_sdf(q) < 6.0 or layout.tee_sdf(q) < 6.0 or layout.bunker_sdf(q) < 4.0:
		return false
	return _dry(q, 6.0)


## A quad facing up; ua is UV.x on its inner edge (a, b), uc on its outer.
func _pg_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, ua := 0.0, uc := 0.0) -> void:
	# Clockwise triangles are front faces in Godot: wind them to face up.
	var n := (d - b).cross(c - a).normalized()
	var order := [a, b, c, a, c, d]
	if n.y < 0.0:
		n = -n
		order = [a, c, b, a, d, c]
	for v in order:
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(Vector2(ua if (v == a or v == b) else uc, 0.0))
		st.add_vertex(v)


## A practice cup: the dark hole with a white liner lip, lying on the turf.
func _pg_cup(st: SurfaceTool, c: Vector3) -> void:
	var seg := 12
	var dark := Color(0.03, 0.03, 0.03)
	var liner := Color(0.9, 0.9, 0.87)
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var e0 := Vector3(cos(a0), 0.0, sin(a0))
		var e1 := Vector3(cos(a1), 0.0, sin(a1))
		for v in [c, c + e1 * 0.05, c + e0 * 0.05]:
			st.set_color(dark)
			st.set_normal(Vector3.UP)
			st.add_vertex(v + Vector3(0, 0.002, 0))
		var q := [c + e0 * 0.05, c + e1 * 0.05, c + e1 * Props.CUP_RADIUS, c + e0 * Props.CUP_RADIUS]
		for v in [q[0], q[1], q[2], q[0], q[2], q[3]]:
			st.set_color(liner)
			st.set_normal(Vector3.UP)
			st.add_vertex(v + Vector3(0, 0.002, 0))


## A short practice flag: a thin pole, 0.55 m, with a little pennant
## blowing toward `wind`.
func _pg_flag(st: SurfaceTool, c: Vector3, wind: Vector2, col: Color) -> void:
	var h := 0.55
	var r := 0.006
	var pole := Color(0.92, 0.92, 0.9)
	for k in 4:
		var a0 := TAU * k / 4.0
		var a1 := TAU * (k + 1) / 4.0
		var o0 := Vector3(cos(a0), 0.0, sin(a0)) * r
		var o1 := Vector3(cos(a1), 0.0, sin(a1)) * r
		var n := (o0 + o1).normalized()
		for v in [c + o0, c + o1 + Vector3(0, h, 0), c + o1, c + o0, c + o0 + Vector3(0, h, 0), c + o1 + Vector3(0, h, 0)]:
			st.set_color(pole)
			st.set_normal(n)
			st.add_vertex(v - Vector3(0, 0.03, 0))
	var w3 := Vector3(wind.x, 0.0, wind.y).normalized()
	var top := c + Vector3(0, h - 0.04, 0)
	var tri := [top, top + Vector3(0, -0.11, 0), top + w3 * 0.17 + Vector3(0, -0.05, 0)]
	var fn := w3.cross(Vector3.UP).normalized()
	for v in tri:
		st.set_color(col)
		st.set_normal(fn)
		st.add_vertex(v)


## A golf ball (42.7 mm), a low-poly ball that reads as round from a few
## metres away.
func _pg_ball(st: SurfaceTool, c: Vector3) -> void:
	var r := 0.0213
	var white := Color(0.97, 0.97, 0.95)
	var rows := 4
	var cols := 6
	for i in rows:
		var t0 := PI * i / rows
		var t1 := PI * (i + 1) / rows
		for j in cols:
			var p0 := TAU * j / cols
			var p1 := TAU * (j + 1) / cols
			var a := Vector3(sin(t0) * cos(p0), cos(t0), sin(t0) * sin(p0))
			var b := Vector3(sin(t0) * cos(p1), cos(t0), sin(t0) * sin(p1))
			var cc := Vector3(sin(t1) * cos(p1), cos(t1), sin(t1) * sin(p1))
			var d := Vector3(sin(t1) * cos(p0), cos(t1), sin(t1) * sin(p0))
			for v in [a, cc, b, a, d, cc]:
				st.set_color(white)
				st.set_normal(v)
				st.add_vertex(c + v * r)


## Round 95: lists something built in one piece (not a prop node) for the
## audit.
func _record_prop(kind: String, xf: Transform3D, box: AABB) -> void:
	if record:
		placed.append({"kind": kind, "xf": xf, "aabb": box})
