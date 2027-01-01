class_name CourseLife
extends Node3D
## Life around the hole being played: other golfers out on the course, golf
## carts on the cart paths, the greenkeepers at work, the clubhouse, houses
## along the edge of the course, a town on the far hills, butterflies,
## falling leaves, a rabbit or a squirrel, and the sounds that go with them.
##
## None of it touches the ball: it is all scenery, placed well away from the
## line of play (and from the tournament gallery's ropes) when a hole loads,
## then animated cheaply every frame.
##
## Usage (once per hole, after the HoleWorld is built):
##     var life := CourseLife.new()
##     world.add_child(life)
##     life.setup(world, quality, sfx)     # sfx may be null
##
## What goes where
## ---------------
## * A neighbouring hole runs parallel to this one, beyond the out-of-bounds
##   line and the trees: a mown, striped fairway with a green and flag at its
##   end and a cart path beside it. A group of golfers plays along it (they
##   take turns to swing, walk on, hole out and clap), carts drive the path
##   and park, a greenkeeper mows stripes at its near end, sprinklers spray.
## * The next tee: a small tee box off to the side of this green where
##   another group waits its turn and tees off (free play only; hidden while
##   a tournament gallery is out).
## * The clubhouse sits near the first and tenth tees and the ninth and last
##   greens, with flags, a terrace with people and a row of parked carts.
##   Houses in the course's style line the edge of the course elsewhere, a
##   lighthouse stands on the coast, and a town sits on the far hills
##   (built by Landscape.add_town()).
## * Spots are chosen by how well they show from where the player looks
##   (behind the ball on the tee, the approach, the orbit around the green)
##   while staying clear of the fairway, water, sand and trees; far-away
##   scenery trees standing on a chosen spot are hidden.
##
## People are the spectator meshes from assets/crowd.glb drawn with
## MultiMeshes; their walking, clapping and swinging are done in
## shaders/life_people.gdshader. Vehicles and buildings come from
## assets/life.glb (tools/blender_life.py).
##
## Quality: 0 = Balanced, 1 = High, 2 = Ultra. Balanced gets one group, one
## cart, the mower, one sprinkler, three houses, a small town, a few
## butterflies and no falling leaves; Ultra gets the most of everything.

const LIFE_GLB := "res://assets/life.glb"
const STANDING := ["ManCapShorts", "ManVisorTrousers", "ManBareTrousers", "WomanVisorSkirt", "WomanSunhatTrousers", "ManBucketShorts"]
const FEMALE := [false, false, false, true, true, false]
const SEATED := "SeatManCap"
const SEAT_DROP := 0.87

## Clubhouse fittings as modelled in tools/blender_life.py (local metres,
## +Z is the front with the terrace).
const CLUB_POLES := [Vector2(-15.5, 15.0), Vector2(-13.5, 15.6), Vector2(-11.5, 16.2)]
const POLE_H := 9.0
const TERRACE_Y := 0.65
const TERRACE_Z0 := 6.4
const TERRACE_Z1 := 12.0
const CLUB_TABLES := [Vector2(-11.5, 8.8), Vector2(-7.0, 9.8), Vector2(6.0, 8.8), Vector2(9.8, 9.8)]
const CLUB_R := 22.0
## The clubhouse models' footprint (local x, z) and how far their plinth
## goes below the floor (life.glb's Club_* meshes).
const CLUB_FOOT := Rect2(-16.0, -7.0, 32.0, 23.5)
const CLUB_SKIRT := 1.8
## Where riders sit (seated meshes' origin), local to each vehicle.
const CART_SEATS := [Vector3(0.26, 0.96, -0.12), Vector3(-0.26, 0.96, -0.12)]
const UTIL_SEAT := Vector3(0.27, 1.02, 0.25)
const MOWER_SEAT := Vector3(0.0, 1.0, -0.1)

## Swing geometry: keep in step with shaders/life_people.gdshader.
const BEND_PIVOT := Vector3(0.0, 0.95, 0.0)
const SWING_PIVOT := Vector3(0.0, 1.40, 0.0)
const SWING_AXIS := Vector3(0.0, -0.7302, -0.6832)
const GRIP := Vector3(0.0, 1.035, 0.39)
const CLUB_HEAD := Vector3(0.0, 0.551, 1.209)
const SWING_TIME := 2.9
const IMPACT_U := 0.68

## Amounts per quality (Balanced, High, Ultra).
const NEAR_GROUP := [3, 4, 4]
const FAR_GROUPS := [1, 1, 2]
const CARTS := [1, 2, 3]
const PARKED := [2, 4, 6]
const TERRACE := [4, 8, 12]
const HOUSES := [3, 5, 8]
const SPRINKLERS := [1, 2, 3]
const TOWN := [[1, 18], [2, 26], [3, 34]]
# Round 8: no butterflies (Huey found them distracting).
const BUTTERFLIES := [0, 0, 0]
const LEAVES := [0, 10, 18]
const ANIMALS := [1, 2, 3]

var world: HoleWorld
var layout: HoleLayout
var terrain: Terrain
var theme: Dictionary
var quality := 1
var kind := "parkland"
var style := "park"
var sfx: Node = null
var rng := RandomNumberGenerator.new()
var stats := {}

var _now := 0.0
var _tick := 0.0
var _cam_pos := Vector3.ZERO

# Trees: every tree and bush in the world, by 16 m square.
const TCELL := 16.0
var _tree_cells := {}

# Circles (x, z, r) already used by something placed here.
var _taken: Array[Vector3] = []
# Where the player looks from: [position, forward, weight].
var _cams: Array = []
var _outer_cache := {}

var _mats := {}
var _club_root: Node3D
var _club_centre := Vector3.INF
var _near_root: Node3D
var _near_group = null
var _fair := {}
var _sprinklers: Array = []
var _flags: Array = []
var _boxes: Array = []
var _gallery_seen := false

# People and their MultiMeshes.
var _people: Array = []
var _mm_stand: Array = []
var _mm_seat: MultiMesh
var _mm_club: MultiMesh
var _mat_stand: ShaderMaterial
var _mat_seat: ShaderMaterial
var _club_count := 0
var _groups: Array = []
var _vehicles: Array = []
var _player_cart: Vehicle = null   # round 66
var park_side := 0.0               # round 68: local x of the clubhouse cart park (0: none)
var _mower = null

# Small life.
var _bf_mm: MultiMesh
var _bfs: Array = []
var _animals: Array = []
var _leaves: CPUParticles3D
var _leaf_timer := 0.0
var _flower_spots: Array[Vector2] = []


# ---------------------------------------------------------------------------
# Small classes for the moving things
# ---------------------------------------------------------------------------

class Person:
	var p := Vector2.ZERO        # where they stand (x, z)
	var y := NAN                 # fixed height (terrace), or NAN to follow the ground
	var yaw := 0.0
	var face := Vector2(0, 1)    # which way to face when standing still
	var target := Vector2.ZERO
	var speed := 1.3
	var variant := 0
	var seated := false
	var outfit := Color()
	var size := 1.0
	var swing_t := -1.0          # seconds into a swing; -1 = not swinging
	var clap_t := -1.0
	var club := -1               # index in the club MultiMesh
	var index := 0               # index in its MultiMesh
	var vehicle = null           # Vehicle they ride, or null
	var seat := Vector3.ZERO
	var on_strike: Callable      # called at the moment of impact
	var hidden := false
	# Round 82: the Free roam cart's horn. They look round at it for a
	# moment, and anyone just in front of the cart steps out of its way.
	var glance_t := 0.0
	var glance_at := Vector2.ZERO
	var dodge_t := 0.0
	var dodge_to := Vector2.INF   # where they stepped to (their target while it lasts)
	var dodge_back := Vector2.ZERO
	# Round 88: walked off down their hole (drawn nowhere until the next
	# group arrives), keeps facing `face` while shuffling (raking), and the
	# group they play in (for where their ball goes).
	var gone := false
	var fix_face := false
	var group = null
	# Round 99: what was last written to the MultiMeshes (unchanged
	# instances are not written again), and the ground height at gy_at.
	var drawn := false
	var drawn_xf := Transform3D()
	var drawn_cu := Color()
	var drawn_club := Transform3D()
	var gy_at := Vector2.INF
	var gy := 0.0


class Vehicle:
	var node: Node3D
	# Round 99: where it was last placed along its line (see _update_vehicle).
	var drawn_s := NAN
	var drawn_dir := 0.0
	var drawn_lift := 0.0
	var drawn_line := PackedVector2Array()
	var line := PackedVector2Array()
	var cum := PackedFloat32Array()
	var s := 0.0
	var dir := 1.0
	var speed := 3.2
	var v := 0.0                 # current speed
	var park_t := 0.0
	var next_stop := 1e9
	var loop_back := false       # mower: turn round at the ends without parking
	var riders: Array = []
	var xf := Transform3D()
	var moving := false
	var lift := 0.03             # 0.1 on a drawn cart path or fairway
	var driven := false          # round 66: the player's cart; Game sets xf


class Group:
	var members: Array = []
	var mode := "tee"            # "tee": take turns from one tee; "walk": play along a hole
	var tee := Vector2.ZERO
	var shot_dir := Vector2(0, 1)
	var waits: Array = []        # where each member waits on the tee
	var line := PackedVector2Array()
	var cum := PackedFloat32Array()
	var stops := PackedFloat32Array()
	var stop_i := 0
	var stage := 0
	var t := 0.0
	var turn := 0
	var offsets: Array = []      # sideways spread while walking
	var green := Vector2.ZERO
	# Round 88: the next-tee group walks off down their hole after teeing
	# off (off_dir, off_len) and the next group arrives from `arrive`.
	var off_dir := Vector2.ZERO
	var off_len := 0.0
	var arrive := Vector2.INF
	var held := false            # round 92: waiting down their hole until out of view
	# Round 88: a greenkeeper raking a bunker (mode "rake").
	var spots: Array = []
	var tool: Node3D = null
	var rake_t := 0.0


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func setup(p_world: HoleWorld, p_quality: int, p_sfx = null) -> void:
	var t0 := Time.get_ticks_usec()
	name = "CourseLife"
	world = p_world
	layout = world.layout
	terrain = world.terrain
	theme = world.theme
	quality = clampi(p_quality, 0, 2)
	kind = theme.get("kind", "parkland")
	style = {"coastal": "links", "desert": "desert"}.get(kind, "park")
	if theme.get("peaks", false):
		style = "lodge"
	sfx = p_sfx
	if sfx == null and world.get_parent() and "sfx" in world.get_parent():
		sfx = world.get_parent().get("sfx")
	rng.seed = layout.rng.seed + 7177
	_load()
	_make_people_materials()
	_index_trees()
	_make_cams()
	var t_index := Time.get_ticks_usec()
	var hole := layout.hole_index
	if hole in [0, 8, 9, 17]:
		_build_clubhouse(hole in [0, 9])
	_build_neighbour_hole()
	_build_next_tee()
	_build_houses()
	if kind == "coastal":
		_build_lighthouse()
	_build_town()
	_build_small_life()
	_build_raker()
	_prepare_marshal()
	_build_people_meshes()
	_build_balls()
	_build_birds()
	_find_creek()
	if sfx and sfx.has_method("set_ambience"):
		sfx.call("set_ambience", String(theme.get("ambience", "forest")), quality)
	stats = {"people": _people.size(), "vehicles": _vehicles.size(), "groups": _groups.size(),
		"sprinklers": _sprinklers.size(), "clubhouse": _club_root != null, "neighbour": not _fair.is_empty(),
		"next_tee": _near_root != null, "raker": not _rakers.is_empty(), "marshal": _marshal != null,
		"balls": _balls.size(), "flock": _flock.size(), "ground_birds": _gbirds.size(), "ms_index": (t_index - t0) / 1000.0, "ms_total": (Time.get_ticks_usec() - t0) / 1000.0}
	_update_people(0.0)


static var _meshes := {}

static func _load() -> void:
	if not _meshes.is_empty():
		return
	var ps: PackedScene = load(LIFE_GLB)
	if ps == null:
		push_error("CourseLife: cannot load " + LIFE_GLB)
		return
	var scene: Node = ps.instantiate()
	for c in scene.find_children("*", "MeshInstance3D", true, false):
		_meshes[str(c.name)] = (c as MeshInstance3D).mesh
	scene.free()


func _mesh_node(mesh_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes.get(mesh_name)
	mi.name = mesh_name
	if quality <= 0 and mi.mesh:
		# Round 114 (Balanced, Low): carts, the mower, houses and the like
		# switch to a one-draw copy of themselves from a distance that
		# grows with their size (a cart at about 65 m, a house at 160 m).
		Perf.add_far_proxy(mi, clampf(mi.mesh.get_aabb().size.length() * 20.0, 60.0, 160.0))
	return mi


# ---------------------------------------------------------------------------
# Ground, trees and how things show from the player's cameras
# ---------------------------------------------------------------------------

## Exact height of the drawn ground at x, z: the detailed grid near the
## hole, and the coarse outer mesh (16 m triangles) beyond it.
func _gy(x: float, z: float) -> float:
	if terrain.in_grid(x, z):
		return terrain.height(x, z)
	var S := Terrain.OUTER_STEP
	var i := floorf(x / S)
	var j := floorf(z / S)
	var fx := x / S - i
	var fz := z / S - j
	var a := _outer_h(i, j)
	var b := _outer_h(i + 1.0, j)
	var c := _outer_h(i, j + 1.0)
	var d := _outer_h(i + 1.0, j + 1.0)
	if fx + fz <= 1.0:
		return a + (b - a) * fx + (c - a) * fz
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)


func _outer_h(i: float, j: float) -> float:
	var key := Vector2i(int(i), int(j))
	if _outer_cache.has(key):
		return _outer_cache[key]
	var px := i * Terrain.OUTER_STEP
	var pz := j * Terrain.OUTER_STEP
	var bb := layout.bbox
	var h: float
	if px > bb.position.x + 0.01 and px < bb.end.x - 0.01 and pz > bb.position.y + 0.01 and pz < bb.end.y - 0.01:
		h = terrain.grid_height(px, pz) - 4.0   # as Terrain.build_outer_mesh sinks it
	elif px >= bb.position.x - 0.01 and px <= bb.end.x + 0.01 and pz >= bb.position.y - 0.01 and pz <= bb.end.y + 0.01:
		h = terrain.grid_height(px, pz)
	else:
		h = layout.outer_height(Vector2(px, pz))
	_outer_cache[key] = h
	return h


func _g3(p: Vector2) -> Vector3:
	return Vector3(p.x, _gy(p.x, p.y), p.y)


func _ground_normal(p: Vector2) -> Vector3:
	var e := 1.5
	var hx := _gy(p.x + e, p.y) - _gy(p.x - e, p.y)
	var hz := _gy(p.x, p.y + e) - _gy(p.x, p.y - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


## Every tree and bush the world drew: position, crown size and height,
## and whether it is far-away scenery (which may be hidden where something
## is built) or a tree the ball can hit (never hidden). A MultiMesh does not
## give its transforms back on every renderer, so the list is made again
## the same way HoleWorld._build_trees() made it (same seed, same order),
## and matched to its MultiMeshes by their instance counts.
func _index_trees() -> void:
	# HoleWorld now lists its trees as it places them (it splits them into
	# squares, so they can't be matched by MultiMesh order any more).
	if "tree_entries" in world and not (world.get("tree_entries") as Array).is_empty():
		for e in world.get("tree_entries"):
			var ck := Vector2i(floori(float(e["x"]) / TCELL), floori(float(e["z"]) / TCELL))
			if not _tree_cells.has(ck):
				_tree_cells[ck] = []
			_tree_cells[ck].append(e)
		_index_shrubs()
		return
	var groups := {}
	var order: Array = []
	var trng := RandomNumberGenerator.new()
	trng.seed = layout.rng.seed + 5
	for t in layout.trees:
		var p: Vector2 = t["pos"]
		var key := "%s|%d|hi" % [t["type"], trng.randi() % TreeFactory.VARIANTS]
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		groups[key].append([p.x, p.y, float(t["scale"]), false])
	var outer_dens: float = theme.get("outer_trees", 0.0)
	if outer_dens > 0.0:
		var types: Array = theme["tree_types"]
		var b := layout.bbox.grow(260.0)
		var step: float = [14.0, 10.0, 8.0][clampi(world.quality, 0, 2)]
		var x := b.position.x
		while x < b.end.x:
			var z := b.position.y
			while z < b.end.y:
				var p := Vector2(x + trng.randf_range(0, step), z + trng.randf_range(0, step))
				z += step
				var rp := layout.route_project(p)
				if rp.y < layout.oob + 22.0 or rp.y > layout.oob + 260.0:
					continue
				var f := layout.noise.get_noise_2d(p.x * 1.7, p.y * 1.7 + 50.0) * 0.5 + 0.5
				if trng.randf() > outer_dens * smoothstep(0.3, 0.7, f):
					continue
				var y := terrain.height(p.x, p.y)
				if y < 2.0:
					continue
				if terrain.normal(p.x, p.y).y < 0.8:
					continue
				var type: String = types[trng.randi() % types.size()]
				var key := "%s|%d|lo" % [type, trng.randi() % TreeFactory.VARIANTS]
				if not groups.has(key):
					groups[key] = []
					order.append(key)
				groups[key].append([p.x, p.y, trng.randf_range(0.85, 1.3), true])
				trng.randf()
				trng.randf()
			x += step
	_index_shrubs()
	var mmis: Array = []
	for c in world.get_children():
		if c is MultiMeshInstance3D and (c as MultiMeshInstance3D).material_override == world.foliage_mat:
			mmis.append(c)
	_index_matched(groups, order, mmis)


## The shrubs Landscape puts along the edges of the woods.
func _index_shrubs() -> void:
	var ls := world.landscape
	if ls and "shrub_mm" in ls and ls.get("shrub_mm") != null:
		var smm: MultiMesh = ls.get("shrub_mm")
		var sab := smm.mesh.get_aabb() if smm.mesh else AABB(Vector3(-1, 0, -1), Vector3(2, 1.5, 2))
		var sl: Array = ls.get("shrubs")
		var at: Array = ls.get("shrub_at") if "shrub_at" in ls else []
		for i in sl.size():
			var it: Array = sl[i]
			var o: Vector3 = it[0]
			var sc: float = it[1]
			var ck := Vector2i(floori(o.x / TCELL), floori(o.z / TCELL))
			if not _tree_cells.has(ck):
				_tree_cells[ck] = []
			_tree_cells[ck].append({"x": o.x, "z": o.z, "y": o.y, "r": maxf(sab.size.x, sab.size.z) * 0.5 * sc,
				"h": sab.end.y * sc, "mm": at[i][0] if i < at.size() else smm, "i": at[i][1] if i < at.size() else i, "s": sc, "outer": true})


## Old way (kept as a fallback): match the rebuilt list to the MultiMeshes.
func _index_matched(groups: Dictionary, order: Array, mmis: Array) -> void:
	if mmis.size() < order.size():
		push_warning("CourseLife: tree MultiMeshes do not match (%d of %d)" % [mmis.size(), order.size()])
		return
	for gi in order.size():
		var list: Array = groups[order[gi]]
		var mm: MultiMesh = (mmis[gi] as MultiMeshInstance3D).multimesh
		if mm == null or mm.instance_count != list.size():
			push_warning("CourseLife: tree MultiMesh %d does not match" % gi)
			_tree_cells.clear()
			return
		var ab := mm.mesh.get_aabb() if mm.mesh else AABB(Vector3(-2, 0, -2), Vector3(4, 8, 4))
		for i in list.size():
			var it: Array = list[i]
			var sc: float = it[2]
			var ox: float = it[0]
			var oz: float = it[1]
			var entry := {
				"x": ox, "z": oz, "y": terrain.height(ox, oz) - 0.05,
				"r": maxf(ab.size.x, ab.size.z) * 0.5 * sc,
				"h": ab.end.y * sc,
				"mm": mm, "i": i, "s": sc,
				"outer": it[3],
			}
			var ck := Vector2i(floori(ox / TCELL), floori(oz / TCELL))
			if not _tree_cells.has(ck):
				_tree_cells[ck] = []
			_tree_cells[ck].append(entry)


## True if a tree that must stay (one the ball can hit) stands within r of p.
func _near_kept_tree(p: Vector2, r: float) -> bool:
	for e in _trees_near(p, r + 8.0):
		if not e["outer"] and Vector2(e["x"], e["z"]).distance_to(p) < r + float(e["r"]) * 0.6:
			return true
	return false


func _trees_near(p: Vector2, r: float) -> Array:
	var out: Array = []
	var c0 := Vector2i(floori((p.x - r) / TCELL), floori((p.y - r) / TCELL))
	var c1 := Vector2i(floori((p.x + r) / TCELL), floori((p.y + r) / TCELL))
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var list = _tree_cells.get(Vector2i(cx, cz))
			if list == null:
				continue
			for e in list:
				if Vector2(e["x"], e["z"]).distance_to(p) < r:
					out.append(e)
	return out


## Hides far-away scenery trees and bushes within r of p (a clearing for a
## building or a fairway). Trees the ball can hit are never touched.
func _clear_trees(p: Vector2, r: float) -> void:
	for e in _trees_near(p, r + 6.0):
		if not e["outer"] or e.get("hidden", false):
			continue
		if Vector2(e["x"], e["z"]).distance_to(p) < r + float(e["r"]) * 0.7:
			_hide_tree(e)


func _hide_tree(e: Dictionary) -> void:
	var gone := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(e["x"], e["y"] - 60.0, e["z"]))
	(e["mm"] as MultiMesh).set_instance_transform(e["i"], gone)
	if e.has("twin_mm"):   # laptop mode's lighter twin of the same tree
		(e["twin_mm"] as MultiMesh).set_instance_transform(e.get("twin_i", e["i"]), gone)
	if e.has("shadow_mm"):   # round 118: its shadow-only stand-in (Low, Balanced)
		(e["shadow_mm"] as MultiMesh).set_instance_transform(e["shadow_i"], gone)
	e["hidden"] = true


## Clears the scenery trees from a half circle in front of a building, so
## it looks out over a lawn toward the course (and can be seen from it).
func _clear_lawn(p: Vector2, face: Vector2, r: float) -> void:
	for e in _trees_near(p, r + 6.0):
		if not e["outer"] or e.get("hidden", false):
			continue
		var d := Vector2(e["x"], e["z"]) - p
		if d.length() < r and d.normalized().dot(face) > -0.25:
			_hide_tree(e)


## Where the player's camera usually is: behind the ball on the tee, on the
## approach, circling the green (the menu and the end-of-hole view) and in
## the flyover. Used to put things where they will be seen.
func _make_cams() -> void:
	var tee := _g3(layout.tee_pos)
	var d0 := layout.route_dir(0.0)
	var pin := _g3(layout.pin)
	var gd := layout.green_dir
	_cams.append([tee - Vector3(d0.x, 0, d0.y) * 6.0 + Vector3(0, 2.2, 0), Vector3(d0.x, -0.02, d0.y).normalized(), 2.0])
	var ap := pin - Vector3(gd.x, 0, gd.y) * 60.0 + Vector3(0, 4.0, 0)
	_cams.append([ap, (pin - ap).normalized(), 1.0])
	var a0 := atan2(-gd.y, -gd.x) + 0.6
	var mc := pin + Vector3(cos(a0) * 70.0, 24.0, sin(a0) * 70.0)
	_cams.append([mc, (pin - mc).normalized(), 1.5])
	mc = pin + Vector3(50.0, 24.0, 40.0)
	_cams.append([mc, (pin - mc).normalized(), 1.0])
	for k in 8:
		var a := TAU * k / 8.0
		var cp := pin + Vector3(cos(a) * 70.0, 24.0, sin(a) * 70.0)
		_cams.append([cp, (pin - cp).normalized(), 0.5])
	for u in [0.4, 0.7]:
		var rp := layout.route_point(layout.length_m * u)
		var cp := _g3(rp) + Vector3(0, 45.0, 0)
		var look := _g3(layout.route_point(layout.length_m * (u - 0.25)))
		_cams.append([cp, (look - cp).normalized(), 0.4])


## How well something at base (height tall) shows from the cameras: each
## camera that has it in view and not hidden behind trees or ground adds its
## weight, more when it is nearer.
func _view_score(base: Vector3, tall: float, cams: Array = [], clear_r := 0.0) -> float:
	var score := 0.0
	if cams.is_empty():
		cams = _cams
	for cam in cams:
		var cp: Vector3 = cam[0]
		var fwd: Vector3 = cam[1]
		var w: float = cam[2]
		var best := 0.0
		for hf in [0.35, 0.9]:
			var tp := base + Vector3(0, tall * hf, 0)
			var to := tp - cp
			var dist := to.length()
			if dist < 15.0 or dist > 1400.0:
				continue
			var dir := to / dist
			# Rough frustum: about 40 degrees either side and 22 up or down.
			var flat := Vector2(dir.x, dir.z).normalized()
			var ff := Vector2(fwd.x, fwd.z).normalized()
			var off := acos(clampf(flat.dot(ff), -1.0, 1.0))
			if off > deg_to_rad(40.0):
				continue
			if absf(asin(clampf(dir.y, -1, 1)) - asin(clampf(fwd.y, -1, 1))) > deg_to_rad(22.0):
				continue
			if _blocked(cp, tp, clear_r):
				continue
			# Nearer and nearer the middle of the picture is better.
			best = maxf(best, (1.0 - 0.55 * off / deg_to_rad(40.0)) / (1.0 + dist / 250.0))
		score += w * best
	return score


## True if trees or the ground stand between a and b. Scenery trees within
## clear_r of b do not count (they will be cleared for whatever goes there).
func _blocked(a: Vector3, b: Vector3, clear_r := 0.0) -> bool:
	var d := b - a
	var L := d.length()
	var steps := int(L / 8.0)
	var seen := {}
	for k in range(1, steps):
		var t := float(k) / steps
		var p := a + d * t
		if t < 0.97 and _gy(p.x, p.z) > p.y - 0.3:
			return true
		var ck := Vector2i(floori(p.x / TCELL), floori(p.z / TCELL))
		if seen.has(ck):
			continue
		seen[ck] = true
		var list = _tree_cells.get(ck)
		if list == null:
			continue
		for e in list:
			if e.get("hidden", false):
				continue
			if clear_r > 0.0 and e["outer"] and Vector2(float(e["x"]) - b.x, float(e["z"]) - b.z).length() < clear_r:
				continue
			var cr: float = e["r"]
			var cy: float = float(e["y"]) + float(e["h"]) * 0.62
			var c := Vector3(e["x"], cy, e["z"])
			var tt := clampf((c - a).dot(d) / (L * L), 0.0, 1.0)
			if tt > 0.985:
				continue
			if (a + d * tt).distance_to(c) < cr * 0.75:
				return true
	return false


func _free(p: Vector2, r: float) -> bool:
	for c in _taken:
		if Vector2(c.x, c.y).distance_to(p) < r + c.z:
			return false
	return true


func _take(p: Vector2, r: float) -> void:
	_taken.append(Vector3(p.x, p.y, r))


## Clear, dry, gentle ground for a building of radius r (or NAN): returns
## the height to stand it at (a little below the highest corner, so its
## plinth covers the slope).
func _site(p: Vector2, r: float, max_rise: float) -> float:
	if layout.has_sea and layout.sea_sdf(p) > -(r + 14.0):
		return NAN
	if layout.pond_count > 0 and layout.pond_sdf(p) < r + 8.0:
		return NAN
	var lo := 1e9
	var hi := -1e9
	for k in 9:
		var q := p
		if k > 0:
			var a := TAU * k / 8.0
			q = p + Vector2(cos(a), sin(a)) * r
		var h := _gy(q.x, q.y)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if hi - lo > max_rise or lo < 1.0:
		return NAN
	return hi - 0.35


## Lowest and highest ground (x, y) under the clubhouse's footprint at p,
## facing fdir: the same local frame _build_clubhouse places it in.
func _club_span(p: Vector2, fdir: Vector2) -> Vector2:
	var ax := Vector2(fdir.y, -fdir.x)
	var lo := 1e9
	var hi := -1e9
	for ix in 5:
		var lx := lerpf(CLUB_FOOT.position.x, CLUB_FOOT.end.x, ix / 4.0)
		for iz in 5:
			var lz := lerpf(CLUB_FOOT.position.y, CLUB_FOOT.end.y, iz / 4.0)
			var q := p + ax * lx + fdir * lz
			var h := _gy(q.x, q.y)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return Vector2(lo, hi)


## Lateral distance from this hole's centre line (route).
func _lat(p: Vector2) -> float:
	return layout.route_project(p).y


# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

func _turf_mat() -> ShaderMaterial:
	if _mats.has("turf"):
		return _mats["turf"]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/life_turf.gdshader")
	m.set_shader_parameter("noise_tex", Textures.noise_tex)
	_mats["turf"] = m
	return m


func _make_people_materials() -> void:
	var shader: Shader = load("res://shaders/life_people.gdshader")
	_mat_stand = ShaderMaterial.new()
	_mat_stand.shader = shader
	_mat_seat = ShaderMaterial.new()
	_mat_seat.shader = shader
	_mat_seat.set_shader_parameter("body_drop", SEAT_DROP)
	var pals := {"shirt_pal": Gallery.SHIRT_PAL, "pants_pal": Gallery.PANTS_PAL, "hat_pal": Gallery.HAT_PAL,
		"skin_pal": Gallery.SKIN_PAL, "hair_pal": Gallery.HAIR_PAL}
	for k in pals:
		var arr := PackedVector3Array()
		for c in pals[k]:
			var l: Color = Perf.palette_color(c)
			arr.append(Vector3(l.r, l.g, l.b))
		_mat_stand.set_shader_parameter(k, arr)
		_mat_seat.set_shader_parameter(k, arr)


## Outfit numbers for the people shader. Golfers wear bright shirts and
## caps; greenkeepers (staff) dark green shirts and olive trousers.
func _outfit(female: bool, staff := false) -> Color:
	var shirt := rng.randi_range(0, 15)
	var pants: int = [0, 1, 2, 3, 6, 7][rng.randi_range(0, 5)]
	var hat := rng.randi_range(0, 15)
	if staff:
		shirt = 12
		pants = 5
		hat = 9
	var skin := rng.randi_range(0, 5)
	var hair := rng.randi_range(0, 5)
	if female and rng.randf() < 0.4:
		hair = 3
	return Color(shirt + 32 * pants, hat + 32 * skin + 256 * hair, rng.randf(), 0.0)


func _new_person(p: Vector2, face: Vector2, seated := false, staff := false) -> Person:
	var pr := Person.new()
	pr.p = p
	pr.target = p
	pr.face = face.normalized() if face.length() > 0.01 else Vector2(0, 1)
	pr.yaw = atan2(pr.face.x, pr.face.y)
	pr.seated = seated
	# Golfers: mostly caps and visors.
	pr.variant = [0, 0, 1, 1, 3, 2, 4, 5][rng.randi_range(0, 7)]
	if staff:
		pr.variant = 0
	var fem: bool = FEMALE[pr.variant] and not seated
	pr.outfit = _outfit(fem, staff)
	pr.size = rng.randf_range(0.9, 0.98) if fem else rng.randf_range(0.96, 1.06)
	pr.speed = rng.randf_range(1.15, 1.45)
	_people.append(pr)
	return pr


# ---------------------------------------------------------------------------
# Draped ground pieces (fairway, green, tee, cart path)
# ---------------------------------------------------------------------------

## A ribbon along `line` (2D), `half_w` either side, cut into columns of
## `col_w` metres across. col_fn(column, columns) gives each column's colour
## (sRGB), which is how mowing stripes and the first cut are drawn. Sits
## `lift` above the drawn ground.
func _ribbon(line: PackedVector2Array, half_w: float, col_w: float, col_fn: Callable, lift: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := maxi(int(round(half_w * 2.0 / col_w)), 1)
	var n := line.size()
	var rows: Array = []
	for i in n:
		var a := line[maxi(i - 1, 0)]
		var b := line[mini(i + 1, n - 1)]
		var t := (b - a).normalized()
		var r := Vector2(-t.y, t.x)
		var row: Array = []
		for k in cols + 1:
			var q := line[i] + r * lerpf(-half_w, half_w, float(k) / cols)
			row.append(Vector3(q.x, _gy(q.x, q.y) + lift, q.y))
		rows.append(row)
	for i in n - 1:
		for k in cols:
			var c: Color = col_fn.call(k, cols)
			var a: Vector3 = rows[i][k]
			var b: Vector3 = rows[i][k + 1]
			var c2: Vector3 = rows[i + 1][k]
			var d: Vector3 = rows[i + 1][k + 1]
			_quad(st, a, b, d, c2, c)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _turf_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, out := Vector3.UP) -> void:
	# Godot draws clockwise triangles as front faces: wind them to face `out`.
	# The diagonals give the facing even when two corners meet (disc centres).
	var n := (d - b).cross(c - a).normalized()
	var order := [a, b, c, a, c, d]
	if n.dot(out) < 0.0:
		n = -n
		order = [a, c, b, a, d, c]
	for v in order:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)


## A round green (radius r) with a fringe, or a tee box (an oblong when
## half_size is given), draped on the ground.
func _disc(c: Vector2, r: float, fringe: float, col: Color, fcol: Color, lift: float, squash := Vector2.ONE, ang := 0.0) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 28
	var rings := [0.0, r * 0.35, r * 0.7, r, r + fringe]
	var pts: Array = []
	for ri in rings.size():
		var ring: Array = []
		for k in seg:
			var a := TAU * k / seg
			var q := c + (Vector2(cos(a) * squash.x, sin(a) * squash.y) * float(rings[ri])).rotated(ang)
			ring.append(Vector3(q.x, _gy(q.x, q.y) + lift, q.y))
		pts.append(ring)
	for ri in rings.size() - 1:
		var cc := col if ri < rings.size() - 2 else fcol
		for k in seg:
			var k2 := (k + 1) % seg
			# Fine stripes across the green.
			var sc := cc * (1.0 + 0.035 * (1.0 if (k / 2) % 2 == 0 else -1.0)) if ri < rings.size() - 2 else cc
			sc.a = 1.0
			_quad(st, pts[ri][k], pts[ri][k2], pts[ri + 1][k2], pts[ri + 1][k], sc)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _turf_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## A raised tee box: a flat mown top (half.x across, half.y along `along`)
## a little above the highest ground under it, with sloping grass sides.
## Returns the height of the top.
func _tee_box(parent: Node3D, c: Vector2, half: Vector2, along: Vector2, col: Color) -> float:
	var r := Vector2(-along.y, along.x)
	var sum := 0.0
	var high := -INF
	for i in 5:
		for j in 5:
			var q := c + r * half.x * (i / 2.0 - 1.0) * 1.2 + along * half.y * (j / 2.0 - 1.0) * 1.2
			sum += _gy(q.x, q.y)
			var qt := c + r * half.x * (i / 2.0 - 1.0) + along * half.y * (j / 2.0 - 1.0)
			high = maxf(high, _gy(qt.x, qt.y))
	# Round 69: on a slope the average sat under the ground at the high end,
	# so the top (and a tee marker on it) sank into the hill there. Raise
	# it to clear the ground under it, but by no more than 0.35 m (a steep
	# site stays cut into the hill; markers and people there stand on the
	# ground, see _on_box).
	var top := clampf(high + 0.08, sum / 25.0 + 0.25, sum / 25.0 + 0.6)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var tp: Array = []
	var bt: Array = []
	for k in 4:
		var cc: Vector2 = corners[k]
		var q := c + r * half.x * cc.x + along * half.y * cc.y
		tp.append(Vector3(q.x, top, q.y))
		var qb := c + r * (half.x + 0.9) * cc.x + along * (half.y + 0.9) * cc.y
		bt.append(Vector3(qb.x, _gy(qb.x, qb.y) - 0.15, qb.y))
	# Mowing stripes across the top.
	var n := 6
	for k in n:
		var a: Vector3 = (tp[0] as Vector3).lerp(tp[3], float(k) / n)
		var b: Vector3 = (tp[1] as Vector3).lerp(tp[2], float(k) / n)
		var c2: Vector3 = (tp[1] as Vector3).lerp(tp[2], float(k + 1) / n)
		var d: Vector3 = (tp[0] as Vector3).lerp(tp[3], float(k + 1) / n)
		var sc := col * (1.04 if k % 2 == 0 else 0.96)
		sc.a = 1.0
		_quad(st, a, b, c2, d, sc)
	var side := col * 0.82
	side.a = 1.0
	var c3 := Vector3(c.x, top, c.y)
	for k in 4:
		var k2 := (k + 1) % 4
		var mid: Vector3 = ((tp[k] as Vector3) + (tp[k2] as Vector3)) * 0.5
		_quad(st, tp[k], tp[k2], bt[k2], bt[k], side, (mid - c3) * Vector3(1, 0, 1) + Vector3(0, 0.6, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _turf_mat()
	parent.add_child(mi)
	_boxes.append([c, half, along, top])
	return top


## Height to stand at: the top of a tee box, or the ground.
func _stand_y(p: Vector2) -> float:
	for b in _boxes:
		var d: Vector2 = p - (b[0] as Vector2)
		var along: Vector2 = b[2]
		var half: Vector2 = b[1]
		if absf(d.dot(along)) <= half.y + 0.2 and absf(d.dot(Vector2(-along.y, along.x))) <= half.x + 0.2:
			return _on_box(p, b[3])
	return _gy(p.x, p.y)


## Round 69: a tee box's top, or the ground where the hill rises through it.
func _on_box(p: Vector2, top: float) -> float:
	return maxf(top, _gy(p.x, p.y))


func _path_col() -> Color:
	match style:
		"desert":
			return Color(0.74, 0.62, 0.5)
		"links":
			return Color(0.66, 0.62, 0.55)
		_:
			return Color(0.6, 0.6, 0.58)


static func _cumulate(line: PackedVector2Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, line.size()):
		cum.append(cum[i - 1] + line[i].distance_to(line[i - 1]))
	return cum


static func _at(line: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	s = clampf(s, 0.0, cum[cum.size() - 1])
	var i := clampi(cum.bsearch(s) - 1, 0, line.size() - 2)
	var seg := maxf(cum[i + 1] - cum[i], 0.0001)
	return line[i].lerp(line[i + 1], clampf((s - cum[i]) / seg, 0.0, 1.0))


static func _resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var cum := _cumulate(pts)
	var total := cum[cum.size() - 1]
	var out := PackedVector2Array()
	var n := maxi(int(total / step), 1)
	for k in n + 1:
		out.append(_at(pts, cum, total * k / n))
	return out


# ---------------------------------------------------------------------------
# The neighbouring hole: fairway, green, cart path, group, carts, mower
# ---------------------------------------------------------------------------

func _build_neighbour_hole() -> void:
	var L := layout.length_m
	var half_w := 15.0
	var best: Dictionary = {}
	var best_score := -1.0
	for side: float in [-1.0, 1.0]:
		for extra: float in [0.0, 25.0, 55.0]:
			var off := layout.oob + 40.0 + extra
			var pts := PackedVector2Array()
			var s := L * 0.02
			while s <= L * 0.97:
				var rp := layout.route_point(s)
				var r := HoleLayout.right_of(layout.route_dir(s))
				pts.append(rp + r * side * off)
				s += 10.0
			if pts.size() < 12:
				continue
			# Smooth out the doglegs (a parallel line folds on the inside of a bend).
			var clean := PackedVector2Array([pts[0]])
			for i in range(1, pts.size()):
				var d := pts[i] - clean[clean.size() - 1]
				if d.length() < 4.0:
					continue
				if clean.size() > 1 and d.dot(clean[clean.size() - 1] - clean[clean.size() - 2]) < 0.0:
					continue
				clean.append(pts[i])
			for it in 4:
				var sm := PackedVector2Array([clean[0]])
				for i in range(1, clean.size() - 1):
					sm.append(clean[i - 1] * 0.25 + clean[i] * 0.5 + clean[i + 1] * 0.25)
				sm.append(clean[clean.size() - 1])
				clean = sm
			var line := _resample(clean, 4.0)
			# Keep only the stretch that is dry, clear of this hole and not too steep.
			var ok_run: Array = []
			var cur: Array = []
			for q in line:
				var good := _lat(q) >= layout.oob + 22.0 + half_w + 2.0
				if good and layout.has_sea:
					good = layout.sea_sdf(q) < -(half_w + 25.0)
				if good and layout.pond_count > 0:
					good = layout.pond_sdf(q) > half_w + 6.0
				if good:
					good = _free(q, half_w + 2.0)
				if good:
					var n := _ground_normal(q)
					good = n.y > 0.94
				if good:
					cur.append(q)
				else:
					if cur.size() > ok_run.size():
						ok_run = cur
					cur = []
			if cur.size() > ok_run.size():
				ok_run = cur
			if ok_run.size() * 4.0 < minf(160.0, L * 0.55):
				continue
			var cand := PackedVector2Array(ok_run)
			var score := cand.size() * 4.0 / L
			# Prefer the side that shows from the tee and the green.
			for k in [0.3, 0.6, 0.9]:
				var q := cand[int((cand.size() - 1) * k)]
				score += _view_score(_g3(q), 2.0) * 0.6
			score -= extra / 200.0
			if score > best_score:
				best_score = score
				best = {"line": cand, "side": side}
	if best.is_empty():
		return
	var line: PackedVector2Array = best["line"]
	var side: float = best["side"]
	var cum := _cumulate(line)
	var total := cum[cum.size() - 1]
	# The green sits just past the end of the fairway.
	var end_dir := (line[line.size() - 1] - line[line.size() - 5]).normalized()
	var green := line[line.size() - 1] + end_dir * 16.0
	var g_ok := not is_nan(_site(green, 15.0, 3.0))
	if not g_ok:
		green = line[line.size() - 1]
		line = line.slice(0, line.size() - 5)
		cum = _cumulate(line)
		total = cum[cum.size() - 1]
	# Cart path on the far side of the fairway (away from this hole).
	var path := PackedVector2Array()
	var path_start := line[0] - (line[1] - line[0]).normalized() * 25.0
	for i in line.size():
		if i % 2 != 0 and i != line.size() - 1:
			continue
		var a := line[maxi(i - 1, 0)]
		var b := line[mini(i + 1, line.size() - 1)]
		var t := (b - a).normalized()
		var r := Vector2(-t.y, t.x)
		# Which way is away from this hole?
		var out := r if _lat(line[i] + r * 5.0) > _lat(line[i]) else -r
		path.append(line[i] + out * (half_w + 6.0 + 2.0 * sin(i * 0.11)))
	path.insert(0, path_start + (path[0] - line[0]))
	# Curve round toward the green's side and stop beside it.
	var gside := path[path.size() - 1] + end_dir * 18.0
	path.append(gside)
	path = _resample(path, 3.0)
	var path_cum := _cumulate(path)
	_fair = {"line": line, "cum": cum, "total": total, "green": green, "path": path, "path_cum": path_cum, "half_w": half_w, "side": side}
	# Clear the far scenery trees off the fairway, green and path.
	for k in range(0, line.size(), 2):
		_clear_trees(line[k], half_w + 4.0)
		_take(line[k], half_w + 2.0)
	for k in range(0, path.size(), 2):
		_clear_trees(path[k], 3.5)
		_take(path[k], 3.0)
	_clear_trees(green, 20.0)
	_take(green, 18.0)
	# Draw them.
	var fw: Color = theme["fairway"]
	var rough: Color = theme["rough"]
	var cut := rough.lerp(fw, 0.55)
	var light := fw * 1.07
	var dark := fw * 0.93
	light.a = 1.0
	dark.a = 1.0
	cut.a = 1.0
	_ribbon(line, half_w, 2.5, func(k: int, n: int) -> Color:
		if k == 0 or k == n - 1:
			return cut
		return light if k % 2 == 0 else dark, 0.09)
	var pc := _path_col()
	_ribbon(path, 1.25, 2.5, func(_k: int, _n: int) -> Color: return pc, 0.1)
	var gc: Color = theme["green"]
	var fringe := fw.lerp(gc, 0.4) * 1.04
	fringe.a = 1.0
	_disc(green, 12.0, 1.6, gc, fringe, 0.11, Vector2(1.0, 0.8), atan2(end_dir.y, end_dir.x))
	# A bunker guarding the green on the side nearer this hole.
	var gr := Vector2(-end_dir.y, end_dir.x)
	if _lat(green + gr * 10.0) < _lat(green - gr * 10.0):
		gr = -gr
	gr = -gr
	var sand: Color = theme["sand"]
	sand.a = 1.0
	var bpos := green + gr * 15.5 - end_dir * 4.0
	_disc(bpos, 4.0, 0.0, sand, sand, 0.12, Vector2(1.5, 0.8), atan2(end_dir.y, end_dir.x))
	_fair["bunker"] = bpos
	_fair["bunker_dir"] = end_dir
	# Tee box at the start.
	var tee_dir := (line[2] - line[0]).normalized()
	var tee := line[0] - tee_dir * 12.0
	_clear_trees(tee, 9.0)
	var ttop := _tee_box(self, tee, Vector2(4.0, 6.5), tee_dir, fw * 1.05)
	for sd in [-1.0, 1.0]:
		var m := Props.tee_marker(Color(0.93, 0.93, 0.9))
		var mp: Vector2 = tee + Vector2(-tee_dir.y, tee_dir.x) * sd * 3.0 + tee_dir * 2.0
		m.position = Vector3(mp.x, _on_box(mp, ttop), mp.y)
		add_child(m)
	# Flag on the green.
	var pin := green + end_dir * rng.randf_range(-3.0, 4.0) + gr * rng.randf_range(-3.0, 3.0)
	var fr := Node3D.new()
	fr.position = _g3(pin) + Vector3(0, 0.1, 0)
	fr.add_child(Props.flagstick())
	add_child(fr)
	_add_flag_cloth(fr, Vector3(0, (Props.FLAG_TOP + Props.FLAG_BOTTOM) * 0.5, 0), Props.FLAG_TOP - Props.FLAG_BOTTOM, theme.get("flag", Color.WHITE))
	_fair["pin"] = pin
	_fair["tee"] = tee
	# Playing group(s), carts, the mower and sprinklers.
	for gi in FAR_GROUPS[quality]:
		_make_walk_group(gi)
	for ci in CARTS[quality]:
		var v := _make_vehicle("GolfCart", path, path_cum, 2 if rng.randf() < 0.7 else 1, false)
		v.s = rng.randf_range(0.1, 0.9) * path_cum[path_cum.size() - 1]
		v.dir = 1.0 if ci % 2 == 0 else -1.0
		v.speed = rng.randf_range(3.0, 4.2)
		v.next_stop = v.s + v.dir * rng.randf_range(40.0, 160.0)
	if quality >= 1:
		var u := _make_vehicle("UtilityCart", path, path_cum, 1, true)
		u.s = rng.randf_range(0.2, 0.8) * path_cum[path_cum.size() - 1]
		u.speed = 2.6
		u.next_stop = u.s + rng.randf_range(30.0, 90.0)
	_make_mower()
	_make_sprinklers()


func _make_walk_group(gi: int) -> void:
	var line: PackedVector2Array = _fair["line"]
	var cum: PackedFloat32Array = _fair["cum"]
	var total: float = _fair["total"]
	var g := Group.new()
	g.mode = "walk"
	g.line = line
	g.cum = cum
	g.green = _fair["pin"]
	# The group plays the far part of the hole; the mower works the near part.
	var start := total * 0.42
	var stops := PackedFloat32Array([start])
	var s := start
	while s + 150.0 < total - 30.0:
		s += rng.randf_range(110.0, 170.0)
		stops.append(minf(s, total - 30.0))
	stops.append(total + 10.0)
	g.stops = stops
	g.stop_i = (rng.randi() % (stops.size() - 1)) if gi == 0 else 0
	var n := rng.randi_range(2, 4) if quality > 0 else 3
	for k in n:
		g.offsets.append(Vector2(lerpf(-5.0, 5.0, (k + 0.5) / n) + rng.randf_range(-0.8, 0.8), rng.randf_range(-2.0, 2.0)))
	var here := stops[g.stop_i]
	for k in n:
		var pos := _group_spot(g, here, k)
		var pr := _new_person(pos, _dir_at(g, here))
		pr.on_strike = _on_far_strike.bind(pr)
		pr.group = g
		g.members.append(pr)
	g.stage = 0
	g.t = rng.randf_range(2.0, 8.0) + gi * 20.0
	_groups.append(g)


func _dir_at(g: Group, s: float) -> Vector2:
	var a := _at(g.line, g.cum, s - 3.0)
	var b := _at(g.line, g.cum, s + 3.0)
	return (b - a).normalized()


func _group_spot(g: Group, s: float, k: int) -> Vector2:
	var total: float = g.cum[g.cum.size() - 1]
	if s > total:
		# Round the flag on the green.
		var a := TAU * k / maxf(g.members.size(), 3.0) + 0.6
		return g.green + Vector2(cos(a), sin(a)) * rng.randf_range(2.5, 4.5)
	var d := _dir_at(g, s)
	var r := Vector2(-d.y, d.x)
	var off: Vector2 = g.offsets[k]
	return _at(g.line, g.cum, s + off.y) + r * off.x


func _make_vehicle(mesh_name: String, line: PackedVector2Array, cum: PackedFloat32Array, riders: int, utility: bool) -> Vehicle:
	var v := Vehicle.new()
	v.node = Node3D.new()
	v.node.add_child(_mesh_node(mesh_name))
	add_child(v.node)
	v.line = line
	v.cum = cum
	v.lift = 0.1
	for k in riders:
		var pr := _new_person(Vector2.ZERO, Vector2(0, 1), true, utility)
		pr.vehicle = v
		pr.seat = UTIL_SEAT if utility else CART_SEATS[k]
		v.riders.append(pr)
	_vehicles.append(v)
	return v


## Round 66: the cart the player drives in Free roam, with them at the
## wheel. Game moves it (Vehicle.xf) and hides the rider while they play.
func player_cart(xf: Transform3D, outfits: Array = []) -> Vehicle:
	var v := Vehicle.new()
	v.node = Node3D.new()
	v.node.name = "PlayerCart"
	v.node.add_child(_mesh_node("GolfCart"))
	add_child(v.node)
	v.driven = true
	_player_cart = v
	v.xf = xf
	v.node.global_transform = xf
	# Round 111: the riders are dressed as given (the golfer at the wheel,
	# his caddie beside him in a championship), and get seats of their own
	# in the seated people's MultiMesh. They used to be added after it was
	# built and so shared its first seat with another cart's driver: the
	# two fought over one drawing (a course cart's driver vanished while
	# the player's empty cart waited, and on a hole with nobody else seated
	# the player's driver was never drawn at all).
	if outfits.is_empty():
		outfits = [Color(-1, 0, 0, 0)]
	for k in mini(outfits.size(), CART_SEATS.size()):
		var pr := _new_person(Vector2.ZERO, Vector2(0, 1), true)
		pr.vehicle = v
		pr.seat = CART_SEATS[k]
		var o: Color = outfits[k]
		if o.r >= 0.0:
			pr.variant = 0
			pr.size = 1.0
			pr.outfit = Color(o.r, o.g, pr.outfit.b, 0.0)
		v.riders.append(pr)
	_seat_riders(v.riders)
	_vehicles.append(v)
	return v


## Round 111: room in the seated MultiMesh for people added after it was
## built (the player's cart). Resizing clears it, so every seated person is
## written again on the next update.
func _seat_riders(riders: Array) -> void:
	if _mm_seat == null:
		return
	var n := _mm_seat.instance_count
	for pr: Person in riders:
		pr.index = n
		n += 1
	_mm_seat.instance_count = n
	Perf.white_instances(_mm_seat)
	for pr: Person in _people:
		if pr.seated:
			pr.drawn = false
	var has_mmi := false
	for c in get_children():
		if c is MultiMeshInstance3D and (c as MultiMeshInstance3D).multimesh == _mm_seat:
			has_mmi = true
			break
	if not has_mmi:
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = _mm_seat
		mmi.material_override = _mat_seat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


## Round 77: would a camera at p be inside the clubhouse or (with `carts`)
## a cart other than the player's? (Keeps the Free roam cart camera out.)
func cam_blocked(p: Vector3, carts := true) -> bool:
	if _club_root:
		var lp := _club_root.transform.affine_inverse() * p
		if lp.y < 9.0 and CLUB_FOOT.grow(0.4).has_point(Vector2(lp.x, lp.z)):
			return true
	if not carts:
		return false
	for v: Vehicle in _vehicles:
		if v == _player_cart:
			continue
		var o := v.xf.origin
		if p.y < o.y + 2.0 and p.y > o.y - 0.3 and Vector2(o.x - p.x, o.z - p.z).length_squared() < 1.2 * 1.2:
			return true
	return false


## Round 66: is anything of the course's life in the way of the player's
## cart at p? The clubhouse, a parked or moving cart, or a person on foot.
func cart_blocked(p: Vector2, skip: Vehicle) -> String:
	if _club_root:
		var lp := _club_root.transform.affine_inverse() * Vector3(p.x, _club_root.position.y, p.y)
		if CLUB_FOOT.grow(0.6).has_point(Vector2(lp.x, lp.z)):
			return "clubhouse"
	for v: Vehicle in _vehicles:
		if v == skip:
			continue
		var o := v.xf.origin
		if Vector2(o.x, o.z).distance_squared_to(p) < 2.0 * 2.0:
			return "cart"
	for pr: Person in _people:
		if pr.vehicle == null and not pr.hidden and not pr.gone and pr.p.distance_squared_to(p) < 0.9 * 0.9:
			return "person"
	return ""


## Round 82: the player's cart sounded its horn at p, heading fwd. People
## on foot within earshot look round at it for a couple of seconds (unless
## they are mid-swing); anyone in the cart's way, a few metres ahead,
## steps to the side and goes back to what they were doing afterwards.
## Returns how many people reacted.
func honk(p: Vector2, fwd: Vector2) -> int:
	var n := 0
	var right := Vector2(-fwd.y, fwd.x)
	for pr: Person in _people:
		if pr.vehicle != null or pr.hidden or pr.gone or pr.seated:
			continue
		var to := pr.p - p
		var d := to.length()
		if d > HORN_HEAR:
			continue
		n += 1
		if pr.swing_t < 0.0:
			pr.glance_t = rng.randf_range(1.8, 3.2) * clampf(1.6 - d / HORN_HEAR, 0.6, 1.2)
			pr.glance_at = p
		var ahead := to.dot(fwd)
		var side := to.dot(right)
		if ahead > -1.0 and ahead < HORN_CLEAR and absf(side) < 2.4 and pr.swing_t < 0.0 and pr.dodge_t <= 0.0 and is_nan(pr.y):
			var sgn := 1.0 if side >= 0.0 else -1.0
			var spot := pr.p + right * sgn * (2.9 - absf(side))
			# Never into a pond.
			var h := _gy(spot.x, spot.y)
			if layout.surface_at(spot, h) != HoleLayout.Surf.WATER:
				pr.dodge_back = pr.target
				pr.dodge_to = spot
				pr.target = spot
				pr.dodge_t = rng.randf_range(3.0, 4.0)
	return n

const HORN_HEAR := 32.0    # m: how far away people look round at the horn
const HORN_CLEAR := 9.0    # m: how far ahead of the cart people step aside


## The greenkeeper mows stripes up and down the near part of the fairway.
func _make_mower() -> void:
	var line: PackedVector2Array = _fair["line"]
	var cum: PackedFloat32Array = _fair["cum"]
	var total: float = _fair["total"]
	var half_w: float = _fair["half_w"]
	var s0 := 6.0
	var s1 := minf(total * 0.34, 170.0)
	var pts := PackedVector2Array()
	var lanes := int((half_w * 2.0 - 2.5) / 2.5)
	for k in lanes:
		var off := -half_w + 2.5 + k * 2.5
		var a := s0 if k % 2 == 0 else s1
		var b := s1 if k % 2 == 0 else s0
		var steps := 8
		for j in steps + 1:
			var s := lerpf(a, b, float(j) / steps)
			var d := (_at(line, cum, s + 2.0) - _at(line, cum, s - 2.0)).normalized()
			pts.append(_at(line, cum, s) + Vector2(-d.y, d.x) * off)
	if pts.size() < 4:
		return
	pts = _resample(pts, 2.0)
	var v := Vehicle.new()
	v.node = Node3D.new()
	v.node.add_child(_mesh_node("Mower"))
	add_child(v.node)
	v.line = pts
	v.cum = _cumulate(pts)
	v.speed = 2.2
	v.lift = 0.09
	v.loop_back = true
	v.s = rng.randf() * v.cum[v.cum.size() - 1]
	var pr := _new_person(Vector2.ZERO, Vector2(0, 1), true, true)
	pr.vehicle = v
	pr.seat = MOWER_SEAT
	v.riders.append(pr)
	_vehicles.append(v)
	_mower = v


## Sprinklers spraying on the far parts of the neighbouring hole.
func _make_sprinklers() -> void:
	if WorldEnv.raining:
		return     # round 98: nobody waters the course in the rain
	var line: PackedVector2Array = _fair["line"]
	var cum: PackedFloat32Array = _fair["cum"]
	var total: float = _fair["total"]
	var half_w: float = _fair["half_w"]
	var spots: Array = []
	var green: Vector2 = _fair["green"]
	var end_dir := (line[line.size() - 1] - line[line.size() - 3]).normalized()
	spots.append([green + end_dir * 15.0, -end_dir])
	for f in [[0.38, 1.0], [0.2, -1.0]]:
		var s: float = total * float(f[0])
		var q := _at(line, cum, s)
		var d := (_at(line, cum, s + 3.0) - _at(line, cum, s - 3.0)).normalized()
		var r := Vector2(-d.y, d.x) * float(f[1])
		spots.append([q + r * (half_w - 1.0), -r])
	for i in mini(SPRINKLERS[quality], spots.size()):
		_add_sprinkler(spots[i][0], spots[i][1])


func _add_sprinkler(p: Vector2, toward: Vector2) -> void:
	var root := Node3D.new()
	root.position = _g3(p) + Vector3(0, 0.12, 0)
	add_child(root)
	var head := Props.sprinkler()
	head.position = Vector3(0, -0.1, 0)
	root.add_child(head)
	var riser := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.04
	cm.height = 0.16
	riser.mesh = cm
	riser.position.y = -0.02
	root.add_child(riser)
	var pivot := Node3D.new()
	pivot.position.y = 0.05
	root.add_child(pivot)
	var parts := CPUParticles3D.new()
	parts.amount = [40, 60, 90][quality]
	parts.lifetime = 1.5
	parts.local_coords = false
	parts.direction = Vector3(0, 0.45, 1).normalized()
	parts.spread = 4.0
	parts.initial_velocity_min = 8.5
	parts.initial_velocity_max = 10.5
	parts.gravity = Vector3(0, -9.8, 0)
	parts.scale_amount_min = 0.6
	parts.scale_amount_max = 1.4
	var grad := Gradient.new()
	# Kept well below white so the glow (bloom) does not blow it up into a cloud.
	grad.set_color(0, Color(0.62, 0.66, 0.7, 0.3))
	grad.set_color(1, Color(0.62, 0.66, 0.7, 0.0))
	parts.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.11, 0.11)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(1, 1, 1, 1)
	q.material = m
	parts.mesh = q
	pivot.add_child(parts)
	_sprinklers.append({"root": root, "pivot": pivot, "parts": parts, "base": atan2(toward.x, toward.y), "t": rng.randf() * 10.0, "pos": root.position})
	_take(p, 2.0)


# ---------------------------------------------------------------------------
# The next tee near this green (free play)
# ---------------------------------------------------------------------------

func _build_next_tee() -> void:
	var gc := layout.green_c
	var gd := layout.green_dir
	var best := Vector2.INF
	var best_score := -1.0
	var key_cams: Array = [_cams[2], _cams[3]]
	for ang in [35.0, -35.0, 50.0, -50.0, 65.0, -65.0, 80.0, -80.0, 100.0, -100.0, 120.0, -120.0, 140.0, -140.0]:
		for dist in [48.0, 56.0, 64.0, 72.0, 80.0]:
			var p: Vector2 = gc + gd.rotated(deg_to_rad(ang)) * dist
			if not _tee_spot_ok(p):
				continue
			var g := _g3(p)
			var sc := _view_score(g, 1.8) + rng.randf() * 0.05
			sc += _view_score(g, 1.8, key_cams) * 3.0 + _view_score(g + Vector3(0, 0.3, 0), 1.2, key_cams) * 2.0
			if sc > best_score:
				best_score = sc
				best = p
	if best == Vector2.INF:
		return
	_near_root = Node3D.new()
	_near_root.name = "NextTee"
	add_child(_near_root)
	# Tee off away from this hole.
	var out := (best - gc).normalized()
	var shot := out.rotated(deg_to_rad(rng.randf_range(-25.0, 25.0)))
	var fw: Color = theme["fairway"]
	var tc := fw * 0.98
	tc.a = 1.0
	var ttop := _tee_box(_near_root, best, Vector2(3.2, 5.5), shot, tc)
	for sd in [-1.0, 1.0]:
		var m := Props.tee_marker(theme.get("flag", Color.WHITE))
		var mp: Vector2 = best + Vector2(-shot.y, shot.x) * sd * 2.6 + shot * 1.5
		m.position = Vector3(mp.x, _on_box(mp, ttop), mp.y)
		_near_root.add_child(m)
	_take(best, 9.0)
	var g := Group.new()
	g.mode = "tee"
	g.tee = best
	g.shot_dir = shot
	var swing_face := Vector2(-shot.y, shot.x)
	var n: int = NEAR_GROUP[quality]
	for k in n:
		# Waiting spots: behind and to the side of the tee, facing the player.
		var w := best - swing_face * rng.randf_range(4.8, 6.0) + shot * lerpf(-2.5, 2.0, float(k) / maxf(n - 1, 1)) - shot * 1.0
		g.waits.append(w)
		var pr := _new_person(w, (best - w))
		pr.on_strike = _on_near_strike.bind(pr)
		pr.group = g
		g.members.append(pr)
	g.t = rng.randf_range(1.0, 5.0)
	g.green = gc
	_plan_walk_off(g)
	_groups.append(g)
	_near_group = g
	# Their cart, parked beside the tee.
	var cp := best - swing_face * 8.0 - shot * 4.0
	var csf := terrain.surface_cell(cp.x, cp.y)
	if not _near_kept_tree(cp, 2.0) and (csf == HoleLayout.Surf.ROUGH or csf == HoleLayout.Surf.WASTE):
		var v := Vehicle.new()
		v.node = Node3D.new()
		v.node.add_child(_mesh_node("GolfCart"))
		_near_root.add_child(v.node)
		v.line = PackedVector2Array([cp, cp + shot])
		v.cum = _cumulate(v.line)
		v.park_t = 1e9
		_vehicles.append(v)


func _tee_spot_ok(p: Vector2) -> bool:
	var sf := terrain.surface_cell(p.x, p.y)
	if sf != HoleLayout.Surf.ROUGH and sf != HoleLayout.Surf.WASTE:
		return false
	if layout.fairway_sdf(p) < 16.0 or layout.green_sdf(p) < 24.0 or layout.tee_sdf(p) < 15.0:
		return false
	if layout.bunker_sdf(p) < 6.0:
		return false
	if layout.pond_count > 0 and layout.pond_sdf(p) < 8.0:
		return false
	if layout.has_sea and layout.sea_sdf(p) > -12.0:
		return false
	if _lat(p) < layout.hw + 14.0 or _lat(p) > layout.oob - 4.0:
		return false
	if _near_kept_tree(p, 8.0):
		return false
	if not _free(p, 9.0):
		return false
	# Gentle ground for the tee box (about 7 by 12 m).
	var lo := 1e9
	var hi := -1e9
	for k in 9:
		var q := p + Vector2(cos(k * 0.785), sin(k * 0.785)) * 6.5 * float(k > 0)
		var h := _gy(q.x, q.y)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo < 0.9


# ---------------------------------------------------------------------------
# Clubhouse, houses, lighthouse, the far town
# ---------------------------------------------------------------------------

func _build_clubhouse(near_tee: bool) -> void:
	var anchor := layout.tee_pos if near_tee else layout.green_c
	var best := Vector2.INF
	var best_score := -1e9
	var best_y := 0.0
	# It should show from where the player looks: from the tee for the
	# first and tenth holes, and on the first hole also from the start
	# menu, which circles the first green. Spots are tried ahead of the tee
	# off to either side, and all round the anchor (and the first green).
	var menu_hole := layout.hole_index == 0
	var key_cams: Array = []
	if near_tee:
		key_cams.append([_cams[0][0], _cams[0][1], 3.0])
	if menu_hole:
		key_cams.append([_cams[2][0], _cams[2][1], 2.0])
		key_cams.append([_cams[3][0], _cams[3][1], 3.0])
	for k in 120:
		var p: Vector2
		var from := anchor
		if near_tee and k < 60:
			var s := rng.randf_range(40.0, minf(320.0, layout.length_m * 0.8))
			var side := -1.0 if k % 2 == 0 else 1.0
			var lat := rng.randf_range(layout.oob + 24.0, layout.oob + 110.0)
			p = layout.route_point(s) + HoleLayout.right_of(layout.route_dir(s)) * side * lat
		else:
			if menu_hole and k % 2 == 1:
				from = layout.green_c
			var a := rng.randf() * TAU
			var dist := rng.randf_range(layout.oob + 26.0, layout.oob + 150.0)
			p = from + Vector2(cos(a), sin(a)) * dist
		if _lat(p) < layout.oob + 24.0:
			continue
		# Clear of the tournament's grandstands and TV towers round the green.
		if p.distance_to(layout.green_c) < 105.0:
			continue
		if not _free(p, CLUB_R + 4.0):
			continue
		if _near_kept_tree(p, CLUB_R):
			continue
		var y := _site(p, CLUB_R * 0.8, 2.3)
		if is_nan(y):
			continue
		var fdir := (layout.route_point(layout.route_project(p).x) - p).normalized()
		# The ground under the building itself: its plinth goes CLUB_SKIRT
		# below the floor, so a spot that falls away more than that under
		# the footprint would leave it standing in the air on the low side.
		var span := _club_span(p, fdir)
		var level := span.y - span.x <= CLUB_SKIRT - 0.35 - 0.1
		if level:
			y = span.y - 0.35
		var base := Vector3(p.x, y, p.y)
		var sc := _view_score(base, 9.0, [], 55.0) * (0.3 if not key_cams.is_empty() else 1.0) - minf(p.distance_to(anchor), p.distance_to(from)) / 400.0
		# A level spot beats any view from one that leaves a gap.
		if not level:
			sc -= 1000.0
		# Both ends and the middle, from the key views.
		var across := Vector3(fdir.y, 0.0, -fdir.x) * 11.0
		for o in [Vector3.ZERO, across, -across]:
			sc += _view_score(base + o, 7.0, key_cams, 55.0)
		if sc > best_score:
			best_score = sc
			best = p
			best_y = y
	if best == Vector2.INF:
		return
	var to_hole := layout.route_point(layout.route_project(best).x) - best
	var face := to_hole.normalized()
	var basis := Basis(Vector3.UP, atan2(face.x, face.y))
	_club_root = Node3D.new()
	_club_root.name = "Clubhouse"
	_club_root.transform = Transform3D(basis, Vector3(best.x, best_y, best.y))
	add_child(_club_root)
	_club_root.add_child(_mesh_node("Club_" + style))
	_club_centre = _club_root.transform * Vector3(0, TERRACE_Y, (TERRACE_Z0 + TERRACE_Z1) * 0.5)
	_clear_trees(best, CLUB_R + 10.0)
	_clear_lawn(best, face, 55.0)
	_take(best, CLUB_R + 6.0)
	# Flags on the three poles: the club's own colours (original).
	var cols := [Color(0.1, 0.22, 0.42), Color(0.95, 0.95, 0.92), theme.get("flag", Color(0.85, 0.16, 0.14))]
	for i in 3:
		var pp: Vector2 = CLUB_POLES[i]
		var holder := Node3D.new()
		holder.position = Vector3(pp.x, POLE_H - 0.75, pp.y)
		_club_root.add_child(holder)
		_add_flag_cloth(holder, Vector3.ZERO, 1.2, cols[i])
		_flags.append(holder)
	# People on the terrace: some standing at the rail, some at the tables.
	var n: int = TERRACE[quality]
	var xf := _club_root.transform
	var seats: Array = []
	for t in CLUB_TABLES:
		for a in 4:
			seats.append([t, a * PI * 0.5 + 0.4])
	seats.shuffle()
	for i in n:
		if i % 2 == 0 and not seats.is_empty():
			var s: Array = seats.pop_back()
			var tpos: Vector2 = s[0]
			var ang: float = s[1]
			var lp := tpos + Vector2(cos(ang), sin(ang)) * 0.85
			var wp := xf * Vector3(lp.x, 0.0, lp.y)
			var tw := xf * Vector3(tpos.x, 0.0, tpos.y)
			var pr := _new_person(Vector2(wp.x, wp.z), Vector2(tw.x - wp.x, tw.z - wp.z), true)
			pr.y = best_y + TERRACE_Y + 0.48
		else:
			var lx := rng.randf_range(-13.0, 11.0)
			var lz := rng.randf_range(TERRACE_Z1 - 1.2, TERRACE_Z1 - 0.6)
			var wp := xf * Vector3(lx, 0.0, lz)
			var look := xf.basis * Vector3(rng.randf_range(-0.5, 0.5), 0, 1)
			var pr := _new_person(Vector2(wp.x, wp.z), Vector2(look.x, look.z))
			pr.y = best_y + TERRACE_Y
	# A row of parked carts beside the clubhouse.
	var side_x := 19.5 if rng.randf() < 0.5 else -21.5
	park_side = side_x     # round 68: the cart park is paved under them
	for i in PARKED[quality]:
		var lp := Vector3(side_x, 0, 8.0 - i * 1.6)
		var wp := xf * lp
		var v := Vehicle.new()
		v.node = Node3D.new()
		v.node.add_child(_mesh_node("GolfCart"))
		add_child(v.node)
		var fwd := xf.basis * Vector3(1, 0, 0) * (1.0 if side_x < 0 else -1.0)
		v.line = PackedVector2Array([Vector2(wp.x, wp.z), Vector2(wp.x + fwd.x, wp.z + fwd.z)])
		v.cum = _cumulate(v.line)
		v.park_t = 1e9
		_vehicles.append(v)
	# Two golfers strolling to and fro on the lawn in front of the clubhouse.
	var w0 := xf * Vector3(-13.0, 0.0, 23.0)
	var w1 := xf * Vector3(12.0, 0.0, 25.0)
	var a := Vector2(w0.x, w0.z)
	var b := Vector2(w1.x, w1.z)
	if quality >= 1 and not _near_kept_tree(a, 3.0) and not _near_kept_tree(b, 3.0) and not _near_kept_tree(a.lerp(b, 0.5), 3.0):
		var g := Group.new()
		g.mode = "stroll"
		g.line = PackedVector2Array([a, b])
		g.cum = _cumulate(g.line)
		g.stops = PackedFloat32Array([0.0, g.cum[1]])
		for k in 2:
			g.offsets.append(Vector2(k * 1.2 - 0.6, 0.0))
			var pr := _new_person(a + Vector2(k * 1.2, 0), b - a)
			g.members.append(pr)
		g.t = rng.randf_range(1.0, 6.0)
		_groups.append(g)


func _add_flag_cloth(parent: Node3D, at: Vector3, height: float, col: Color) -> void:
	var cloth := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(height * 1.5, height)
	plane.subdivide_width = 10
	plane.subdivide_depth = 3
	plane.orientation = PlaneMesh.FACE_Z
	cloth.mesh = plane
	cloth.position = at + Vector3(height * 0.75 + 0.03, 0, 0)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/flag.gdshader")
	m.set_shader_parameter("flag_col", col)
	m.set_shader_parameter("wind_strength", 0.5)
	cloth.material_override = m
	parent.add_child(cloth)
	parent.set_meta("cloth_mat", m)
	if not _flags.has(parent):
		_flags.append(parent)


func _build_houses() -> void:
	var want: int = HOUSES[quality]
	var names := ["House_%s_A" % style, "House_%s_B" % style]
	var cands: Array = []
	var c := layout.bbox.get_center()
	for k in 160:
		var p := c + Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * (layout.bbox.size * 0.5 + Vector2(200, 200))
		var lat := _lat(p)
		if lat < layout.oob + 32.0 or lat > layout.oob + 240.0:
			continue
		if not _free(p, 14.0) or _near_kept_tree(p, 12.0):
			continue
		var y := _site(p, 8.0, 1.8)
		if is_nan(y):
			continue
		cands.append([_view_score(Vector3(p.x, y, p.y), 7.0) + rng.randf() * 0.15, p, y])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	var placed := 0
	for cd in cands:
		if placed >= want:
			break
		var p: Vector2 = cd[1]
		if not _free(p, 14.0):
			continue
		var y: float = cd[2]
		var to_hole := layout.route_point(layout.route_project(p).x) - p
		var ang := atan2(to_hole.x, to_hole.y) + rng.randf_range(-0.35, 0.35)
		var mi := _mesh_node(names[placed % 2])
		mi.transform = Transform3D(Basis(Vector3.UP, ang), Vector3(p.x, y, p.y))
		add_child(mi)
		_clear_trees(p, 10.0)
		_take(p, 16.0)
		placed += 1
	stats["houses"] = placed


func _build_lighthouse() -> void:
	if not layout.has_sea:
		return
	var best := Vector2.INF
	var best_score := -1.0
	var best_y := 0.0
	var c := layout.bbox.get_center()
	for k in 140:
		var p := c + Vector2(rng.randf_range(-700, 700), rng.randf_range(-700, 700))
		var sd := layout.sea_sdf(p)
		if sd < -70.0 or sd > -24.0:
			continue
		if _lat(p) < layout.oob + 30.0 or not _free(p, 12.0) or _near_kept_tree(p, 8.0):
			continue
		var y := _site(p, 4.0, 2.0)
		if is_nan(y):
			# _site keeps buildings off the water; the lighthouse may stand nearer.
			var h := _gy(p.x, p.y)
			if h < 2.0:
				continue
			y = h - 0.4
		var sc := _view_score(Vector3(p.x, y, p.y), 24.0)
		if sc > best_score:
			best_score = sc
			best = p
			best_y = y
	if best == Vector2.INF or best_score <= 0.0:
		return
	var mi := _mesh_node("Lighthouse")
	var to_sea := Vector2(1, 0)
	var e := 2.0
	to_sea = Vector2(layout.sea_sdf(best + Vector2(e, 0)) - layout.sea_sdf(best - Vector2(e, 0)), layout.sea_sdf(best + Vector2(0, e)) - layout.sea_sdf(best - Vector2(0, e))).normalized()
	mi.transform = Transform3D(Basis(Vector3.UP, atan2(-to_sea.x, -to_sea.y)), Vector3(best.x, best_y, best.y))
	add_child(mi)
	_clear_trees(best, 12.0)
	_take(best, 12.0)


## A town (or two) on the far hills where the player will see it: past the
## end of the hole from the tee, and past the green on the approach.
func _build_town() -> void:
	var ls := world.landscape
	if ls == null or not ls.has_method("add_town"):
		return
	var centre := layout.bbox.get_center()
	var d0 := layout.route_dir(0.0)
	var dirs: Array[Vector2] = []
	dirs.append((layout.tee_pos + d0 * 2400.0 - centre))
	dirs.append((layout.green_c + layout.green_dir * 2400.0 - centre).rotated(rng.randf_range(-0.4, 0.4)))
	dirs.append(-d0.rotated(rng.randf_range(-0.8, 0.8)))
	var cfg: Array = TOWN[quality]
	for i in mini(cfg[0], dirs.size()):
		var dv: Vector2 = dirs[i]
		var a := atan2(dv.y, dv.x) + rng.randf_range(-0.12, 0.12)
		ls.call("add_town", a, rng.randf_range(0.14, 0.22), cfg[1], style, rng)


# ---------------------------------------------------------------------------
# People and club meshes
# ---------------------------------------------------------------------------

func _build_people_meshes() -> void:
	var lod := "_far" if quality == 0 else "_mid"
	var counts := [0, 0, 0, 0, 0, 0]
	var seated := 0
	for pr: Person in _people:
		if pr.seated:
			pr.index = seated
			seated += 1
		else:
			pr.index = counts[pr.variant]
			counts[pr.variant] += 1
	for v in STANDING.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true  # Round 12: see Perf.white_instances
		mm.mesh = Gallery.mesh(STANDING[v] + lod)
		mm.instance_count = counts[v]
		Perf.white_instances(mm)
		_mm_stand.append(mm)
		if counts[v] > 0:
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = _mat_stand
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
	_mm_seat = MultiMesh.new()
	_mm_seat.transform_format = MultiMesh.TRANSFORM_3D
	_mm_seat.use_custom_data = true
	_mm_seat.use_colors = true  # Round 12: see Perf.white_instances
	_mm_seat.mesh = Gallery.mesh(SEATED + lod)
	_mm_seat.instance_count = seated
	Perf.white_instances(_mm_seat)
	if seated > 0:
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = _mm_seat
		mmi.material_override = _mat_seat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	# One club per person who swings.
	for pr: Person in _people:
		if pr.on_strike.is_valid():
			pr.club = _club_count
			_club_count += 1
	_mm_club = MultiMesh.new()
	_mm_club.transform_format = MultiMesh.TRANSFORM_3D
	_mm_club.mesh = _club_mesh()
	_mm_club.instance_count = _club_count
	if _club_count > 0:
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = _mm_club
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.25, 0.25, 0.27)
		m.metallic = 0.7
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.35
		mmi.material_override = m
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	# Everything moves, so give the instances generous fixed bounds.
	var c := layout.bbox.get_center()
	var big := AABB(Vector3(c.x - 900, -100, c.y - 900), Vector3(1800, 500, 1800))
	for ch in get_children():
		if ch is MultiMeshInstance3D:
			(ch as MultiMeshInstance3D).custom_aabb = big


## A club in the hands' address frame: a shaft from the grip to the head
## and a small head. Thick enough to catch a pixel or two from afar.
func _club_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := GRIP + (GRIP - CLUB_HEAD).normalized() * 0.08
	var b := CLUB_HEAD
	var ax := (b - a).normalized()
	var s1 := ax.cross(Vector3.RIGHT).normalized()
	var s2 := ax.cross(s1).normalized()
	var r := 0.012
	for k in 6:
		var a0 := TAU * k / 6.0
		var a1 := TAU * (k + 1) / 6.0
		var o0 := (s1 * cos(a0) + s2 * sin(a0)) * r
		var o1 := (s1 * cos(a1) + s2 * sin(a1)) * r
		for v in [a + o0, b + o0, b + o1, a + o0, b + o1, a + o1]:
			st.set_normal(((v - a) - ax * (v - a).dot(ax)).normalized())
			st.add_vertex(v)
	# Head: a small block at the bottom of the shaft, toe pointing forward.
	var hc := b + Vector3(0.0, -0.01, 0.04)
	var hs := Vector3(0.05, 0.03, 0.06)
	var corners := []
	for i in 8:
		corners.append(hc + Vector3(hs.x * (1 if i & 1 else -1), hs.y * (1 if i & 2 else -1), hs.z * (1 if i & 4 else -1)))
	var faces := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f in faces:
		var p0: Vector3 = corners[f[0]]
		var p1: Vector3 = corners[f[1]]
		var p2: Vector3 = corners[f[2]]
		var p3: Vector3 = corners[f[3]]
		var n := (p1 - p0).cross(p2 - p0).normalized()
		for v in [p0, p1, p2, p0, p2, p3]:
			st.set_normal(n)
			st.add_vertex(v)
	return st.commit()


## Swing angles at progress u (0..1): x = arm swing, y = shoulder turn,
## z = forward bend, w = wrist hinge (radians), and the blend weight in and
## out of the swing pose. Mirrors swing_angles() in life_people.gdshader.
static func swing_pose(u: float) -> Array:
	var back := smoothstep(0.15, 0.55, u)
	var down := smoothstep(0.58, 0.68, u)
	var thru := smoothstep(0.68, 0.80, u)
	var relax := smoothstep(0.88, 0.97, u)
	var weight := smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.93, 1.0, u))
	var k := 1.0 - relax
	var sw := (1.9 * back * (1.0 - down) - 2.3 * thru) * k
	var turn := (-0.9 * back * (1.0 - down) + 1.2 * thru) * k
	var hinge := (1.3 * back * (1.0 - down) - 1.2 * thru) * k
	var bend := 0.49 * (1.0 - 0.7 * thru * k) * weight
	return [Vector4(sw * weight, turn * weight, bend, hinge * weight), weight]


## The club's transform in the golfer's own frame at swing progress u.
static func club_transform(u: float) -> Transform3D:
	var sp: Array = swing_pose(u)
	var a: Vector4 = sp[0]
	var hb := Basis(SWING_AXIS, a.w)
	var hinge := Transform3D(hb, GRIP - hb * GRIP)
	var sb := Basis(SWING_AXIS, a.x)
	var swing := Transform3D(sb, SWING_PIVOT - sb * SWING_PIVOT)
	var turn := Transform3D(Basis(Vector3.UP, a.y), Vector3.ZERO)
	var bb := Basis(Vector3.RIGHT, a.z)
	var bend := Transform3D(bb, BEND_PIVOT - bb * BEND_PIVOT)
	return bend * turn * swing * hinge


# ---------------------------------------------------------------------------
# Small life: butterflies, falling leaves, a rabbit or squirrel
# ---------------------------------------------------------------------------

func _build_small_life() -> void:
	# Butterflies over the rough, drifting between flowery spots near the camera.
	var n: int = BUTTERFLIES[quality]
	if kind == "desert":
		n = int(n * 0.6)
	if n > 0:
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/life_butterfly.gdshader")
		_bf_mm = MultiMesh.new()
		_bf_mm.transform_format = MultiMesh.TRANSFORM_3D
		_bf_mm.use_colors = true
		_bf_mm.use_custom_data = true
		_bf_mm.mesh = _butterfly_mesh()
		_bf_mm.instance_count = n
		var cols := [Color(0.98, 0.97, 0.92), Color(0.98, 0.85, 0.25), Color(0.95, 0.55, 0.15), Color(0.45, 0.6, 0.95), Color(0.9, 0.9, 0.6)]
		for i in n:
			_bf_mm.set_instance_color(i, cols[rng.randi() % cols.size()])
			_bf_mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf_range(0.8, 1.3), 0, 0))
			_bfs.append({"p": Vector3.ZERO, "home": Vector2.ZERO, "t": rng.randf() * 10.0, "ph": rng.randf() * TAU, "alive": false})
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = _bf_mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var c := layout.bbox.get_center()
		mmi.custom_aabb = AABB(Vector3(c.x - 900, -100, c.y - 900), Vector3(1800, 500, 1800))
		add_child(mmi)
	# Falling leaves from the crowns of nearby trees (wooded courses).
	if kind == "parkland" and LEAVES[quality] > 0:
		_leaves = CPUParticles3D.new()
		_leaves.amount = LEAVES[quality]
		_leaves.lifetime = 9.0
		_leaves.local_coords = false
		_leaves.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
		_leaves.emission_points = PackedVector3Array([Vector3.ZERO])
		_leaves.direction = Vector3(1, 0, 0)
		_leaves.spread = 180.0
		_leaves.initial_velocity_min = 0.2
		_leaves.initial_velocity_max = 0.8
		_leaves.gravity = Vector3(0.5, -0.9, 0.3)
		_leaves.damping_min = 0.3
		_leaves.damping_max = 0.8
		_leaves.angular_velocity_min = -220.0
		_leaves.angular_velocity_max = 220.0
		_leaves.angle_min = 0.0
		_leaves.angle_max = 360.0
		_leaves.scale_amount_min = 0.7
		_leaves.scale_amount_max = 1.3
		var g := Gradient.new()
		var leaf: Color = theme["leaf"]
		g.set_color(0, leaf.lightened(0.25))
		g.set_color(1, Color(0.62, 0.48, 0.18))
		_leaves.color_initial_ramp = g
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.05)
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		m.roughness = 0.8
		q.material = m
		_leaves.mesh = q
		_leaves.emitting = false
		add_child(_leaves)
	# A rabbit or two (and a squirrel) on the parkland courses.
	if kind == "parkland":
		for i in ANIMALS[quality]:
			var nm := "Squirrel" if i % 2 == 1 else "Rabbit"
			var node := Node3D.new()
			node.add_child(_mesh_node(nm))
			node.visible = false
			add_child(node)
			_animals.append({"node": node, "kind": nm, "p": Vector2.ZERO, "alive": false, "t": 0.0, "hop": -1.0, "from": Vector2.ZERO, "to": Vector2.ZERO, "yaw": 0.0})
	elif kind == "desert" and quality >= 1:
		var node := Node3D.new()
		node.add_child(_mesh_node("Rabbit"))
		node.visible = false
		add_child(node)
		_animals.append({"node": node, "kind": "Rabbit", "p": Vector2.ZERO, "alive": false, "t": 0.0, "hop": -1.0, "from": Vector2.ZERO, "to": Vector2.ZERO, "yaw": 0.0})


## Two wings (a pair of triangles each) on a thin body, 11 cm across. The
## shader flaps the wings by how far each vertex is from the body (UV.x).
func _butterfly_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-1.0, 1.0]:
		var pts := [Vector3(0, 0, 0.02), Vector3(sx * 0.055, 0, 0.035), Vector3(sx * 0.05, 0, -0.005),
			Vector3(0, 0, -0.01), Vector3(sx * 0.04, 0, -0.035)]
		for tri in [[0, 1, 2], [0, 2, 3], [3, 2, 4]]:
			for i in tri:
				var v: Vector3 = pts[i]
				st.set_uv(Vector2(absf(v.x) / 0.055, 0))
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
	return st.commit()


func _spawn_spot_near(cp: Vector3, fwd: Vector2, dmin: float, dmax: float, open_only: bool) -> Vector2:
	for k in 12:
		var ang := atan2(fwd.y, fwd.x) + rng.randf_range(-0.9, 0.9)
		var d := rng.randf_range(dmin, dmax)
		var p := Vector2(cp.x, cp.z) + Vector2(cos(ang), sin(ang)) * d
		if terrain.surface_cell(p.x, p.y) != HoleLayout.Surf.ROUGH:
			continue
		if open_only and (layout.fairway_sdf(p) < 4.0 or layout.green_sdf(p) < 6.0):
			continue
		return p
	return Vector2.INF


func _update_small_life(dt: float, cp: Vector3, cfwd: Vector3) -> void:
	var f2 := Vector2(cfwd.x, cfwd.z)
	if f2.length() < 0.01:
		f2 = Vector2(0, 1)
	f2 = f2.normalized()
	var cp2 := Vector2(cp.x, cp.z)
	for i in _bfs.size():
		var b: Dictionary = _bfs[i]
		var home: Vector2 = b["home"]
		if not b["alive"] or home.distance_to(cp2) > 55.0:
			var sp := _spawn_spot_near(cp, f2, 6.0, 32.0, true)
			if sp == Vector2.INF:
				_bf_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
				continue
			b["home"] = sp
			b["alive"] = true
			b["p"] = _g3(sp) + Vector3(0, 0.6, 0)
		b["t"] = float(b["t"]) + dt
		var t: float = b["t"]
		var ph: float = b["ph"]
		home = b["home"]
		# Wander: a lazy figure-of-eight around home, bobbing up and down,
		# with a new home now and then a few metres away.
		if fmod(t, 9.0) < dt:
			var nh := home + Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5))
			if terrain.surface_cell(nh.x, nh.y) == HoleLayout.Surf.ROUGH:
				b["home"] = nh
		var tgt := Vector2(home.x + sin(t * 0.7 + ph) * 2.2, home.y + sin(t * 1.1 + ph * 2.0) * 1.6)
		var gy := _gy(tgt.x, tgt.y)
		var want := Vector3(tgt.x, gy + 0.55 + 0.4 * sin(t * 2.3 + ph) * sin(t * 0.5), tgt.y)
		var p: Vector3 = b["p"]
		var np := p.lerp(want, clampf(dt * 1.5, 0.0, 1.0))
		np.y += sin(t * 9.0 + ph) * 0.04
		var vel := np - p
		b["p"] = np
		var yaw := atan2(vel.x, vel.z) if Vector2(vel.x, vel.z).length() > 0.0005 else ph
		_bf_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * 1.4), np))
	for a in _animals:
		_update_animal(a, dt, cp, f2)


func _update_animal(a: Dictionary, dt: float, cp: Vector3, f2: Vector2) -> void:
	var node: Node3D = a["node"]
	var cp2 := Vector2(cp.x, cp.z)
	var p: Vector2 = a["p"]
	if not a["alive"] or p.distance_to(cp2) > 80.0:
		var sp := _spawn_spot_near(cp, f2, 18.0, 45.0, true)
		if sp == Vector2.INF or _near_kept_tree(sp, 0.8):
			node.visible = false
			return
		a["p"] = sp
		a["alive"] = true
		a["t"] = rng.randf_range(1.0, 4.0)
		a["yaw"] = rng.randf() * TAU
		node.visible = true
		p = sp
	var hop: float = a["hop"]
	if hop >= 0.0:
		# Mid-hop: an arc from `from` to `to`.
		var dur := 0.32 if a["kind"] == "Rabbit" else 0.22
		hop += dt / dur
		var from: Vector2 = a["from"]
		var to: Vector2 = a["to"]
		var q := from.lerp(to, clampf(hop, 0.0, 1.0))
		a["p"] = q
		var lift := sin(clampf(hop, 0.0, 1.0) * PI) * (0.14 if a["kind"] == "Rabbit" else 0.05)
		node.transform = Transform3D(Basis(Vector3.UP, a["yaw"]), _g3(q) + Vector3(0, lift, 0))
		if hop >= 1.0:
			hop = -1.0
			a["t"] = rng.randf_range(0.1, 0.5) if a.get("hops", 0) > 0 else rng.randf_range(2.0, 6.0)
			a["hops"] = maxi(int(a.get("hops", 0)) - 1, 0)
		a["hop"] = hop
		return
	a["t"] = float(a["t"]) - dt
	# Startled when the camera comes close: a quick run of hops away.
	var close := p.distance_to(cp2) < 9.0
	if a["t"] <= 0.0 or close:
		var dir: Vector2
		if close:
			dir = (p - cp2).normalized().rotated(rng.randf_range(-0.5, 0.5))
			a["hops"] = 5
		else:
			dir = Vector2.from_angle(float(a["yaw"]) * -1.0 + PI * 0.5).rotated(rng.randf_range(-1.2, 1.2))
			if int(a.get("hops", 0)) == 0:
				a["hops"] = rng.randi_range(0, 3)
		var to := p + dir * (rng.randf_range(0.5, 1.0) if not close else 1.2)
		if terrain.surface_cell(to.x, to.y) == HoleLayout.Surf.WATER:
			a["t"] = 1.0
			return
		a["from"] = p
		a["to"] = to
		a["yaw"] = atan2(dir.x, dir.y)
		a["hop"] = 0.0
	else:
		# Nibbling: a small head-down bob.
		var bob := 0.004 * sin(_now * 9.0)
		node.transform = Transform3D(Basis(Vector3.UP, a["yaw"]), _g3(p) + Vector3(0, bob, 0))


func _update_leaves(cp: Vector3) -> void:
	if _leaves == null:
		return
	var pts := PackedVector3Array()
	for e in _trees_near(Vector2(cp.x, cp.z), 45.0):
		if e.get("hidden", false) or float(e["h"]) < 4.0:
			continue
		var r: float = e["r"]
		for k in 2:
			var a := rng.randf() * TAU
			pts.append(Vector3(float(e["x"]) + cos(a) * r * 0.6, float(e["y"]) + float(e["h"]) * rng.randf_range(0.45, 0.8), float(e["z"]) + sin(a) * r * 0.6))
		if pts.size() > 60:
			break
	_leaves.emitting = pts.size() > 0
	if pts.size() > 0:
		_leaves.emission_points = pts
	var lvl := clampf(pts.size() / 24.0, 0.1, 1.0)
	_sfx_level("leaves", lvl)


# ---------------------------------------------------------------------------
# Every frame
# ---------------------------------------------------------------------------

## Round 13: the people on the course hold still while the player lines up
## and hits (carts and the mower keep going). Group play waits too.
var _still := false
var _move_k := 1.0


func set_still(on: bool) -> void:
	_still = on


func _process(dt: float) -> void:
	if world == null:
		return
	dt = minf(dt, 0.1)
	_move_k = move_toward(_move_k, 0.0 if _still else 1.0, dt * 3.0)
	_now += dt
	_mat_stand.set_shader_parameter("now", _now)
	_mat_seat.set_shader_parameter("now", _now)
	var cam := get_viewport().get_camera_3d()
	var cfwd := Vector3(0, 0, 1)
	if cam:
		_cam_pos = cam.global_position
		cfwd = -cam.global_transform.basis.z
	if _move_k >= 1.0:
		for g in _groups:
			_update_group(g, dt)
	for v in _vehicles:
		if v == _marshal:
			if not _gallery_seen:
				_update_marshal(v, dt)
		else:
			_update_vehicle(v, dt)
	_update_people(dt)
	_update_sprinklers(dt)
	_update_day(dt, cam, cfwd)
	if _bf_mm or not _animals.is_empty():
		_update_small_life(dt, _cam_pos, cfwd)
	_tick -= dt
	if _tick <= 0.0:
		_tick = 0.5
		_slow_update()


## Twice a second: flags follow the wind, sounds follow the camera, the
## next-tee group steps aside while a tournament gallery is out.
func _slow_update() -> void:
	var ws := 0.5
	if world.flag_mat:
		var wv = world.flag_mat.get_shader_parameter("wind_strength")
		if wv is float or wv is int:
			ws = float(wv)
	var wind_yaw := world.flag_root.rotation.y if world.flag_root else 0.0
	for f: Node3D in _flags:
		f.global_rotation = Vector3(0, wind_yaw, 0)
		var m: ShaderMaterial = f.get_meta("cloth_mat", null)
		if m:
			m.set_shader_parameter("wind_strength", ws)
	if _leaves:
		var wd := Vector2.from_angle(-wind_yaw) * (0.3 + ws * 1.6)
		_leaves.gravity = Vector3(wd.x, -0.9, wd.y)
		# Round 98: leaves leave the crowns faster in a strong wind (as
		# before in the courses' usual breeze, ws about 0.5).
		_leaves.initial_velocity_max = 0.8 * clampf(0.6 + 0.8 * ws, 0.6, 1.8)
	var gal := false
	if world.get_parent():
		for c in world.get_parent().get_children():
			if c is Gallery and c.is_inside_tree():
				gal = true
				break
	if gal != _gallery_seen:
		_gallery_seen = gal
		if _near_root:
			_near_root.visible = not gal
		if _near_group:
			for m: Person in _near_group.members:
				m.hidden = gal
		_show_marshal()
	_slow_day()
	_leaf_timer -= 0.5
	if _leaf_timer <= 0.0:
		_leaf_timer = 2.0
		_update_leaves(_cam_pos)
	if sfx == null:
		return
	if sfx.has_method("set_wind_strength"):
		sfx.call("set_wind_strength", ws)
	# Round 80: the gusts heard are the ones the grass and trees show.
	if sfx.has_method("set_wind_field") and world.foliage_mat:
		var fd = world.foliage_mat.get_shader_parameter("wind_dir")
		var fs = world.foliage_mat.get_shader_parameter("wind_strength")
		if fd is Vector2 and (fs is float or fs is int):
			sfx.call("set_wind_field", fd, float(fs), Vector2(_cam_pos.x, _cam_pos.z))
	var cp := _cam_pos
	# Round 92: a hole without a mower or a clubhouse turns their sound
	# down (it carried on from the hole before at the level it was left at:
	# the clubhouse murmur from the first tee over the whole of the second).
	_sfx_level("mower", _falloff(cp.distance_to(_mower.xf.origin), 40.0, 420.0) * 0.9 if _mower else 0.0)
	_sfx_level("club", _falloff(cp.distance_to(_club_centre), 30.0, 240.0) if _club_root else 0.0)
	var near_spr := 1e9
	for s in _sprinklers:
		near_spr = minf(near_spr, cp.distance_to((s["root"] as Node3D).global_position))
	_sfx_level("sprinkler", _falloff(near_spr, 8.0, 130.0))
	var near_cart := 1e9
	for v: Vehicle in _vehicles:
		if v.moving and v != _mower:
			near_cart = minf(near_cart, cp.distance_to(v.xf.origin))
	_sfx_level("cart", _falloff(near_cart, 10.0, 140.0))
	# Round 96: a creek babbles as you come near it.
	if not _creek_pts.is_empty():
		var near_ck := 1e9
		for q in _creek_pts:
			near_ck = minf(near_ck, Vector2(cp.x, cp.z).distance_to(q))
		_sfx_level("creek", _falloff(near_ck, 18.0, 170.0))
	if layout.has_sea:
		var to_shore := -layout.sea_sdf(Vector2(cp.x, cp.z))
		_sfx_level("waves", clampf(_falloff(to_shore, 20.0, 400.0), 0.18, 1.0))


## Round 96: points along the hole's creek (its three long, narrow pond
## ellipses), for the babbling water's level. Ponds stay silent.
var _creek_pts := PackedVector2Array()


func _find_creek() -> void:
	_creek_pts.clear()
	if layout.spec.get("w", "") != "creek":
		return
	for i in layout.pond_e.size():
		var e: Vector4 = layout.pond_e[i]
		if e.z < 28.0 or e.w > 7.0:
			continue
		var along := Vector2.from_angle(layout.pond_a[i]) * e.z * 0.7
		var c := Vector2(e.x, e.y)
		for k in [-1.0, 0.0, 1.0]:
			_creek_pts.append(c + along * k)


static func _falloff(d: float, near: float, far: float) -> float:
	return pow(clampf(1.0 - (d - near) / (far - near), 0.0, 1.0), 1.4)


func _sfx_level(n: String, lvl: float) -> void:
	if sfx and sfx.has_method("set_life_level"):
		sfx.call("set_life_level", n, lvl)


func _sfx_event(n: String, at: Vector3, loud_db: float) -> void:
	if sfx == null or not sfx.has_method("life_event"):
		return
	var d := _cam_pos.distance_to(at)
	if d > 700.0:
		return
	var db := loud_db - 20.0 * log(maxf(d, 25.0) / 25.0) / log(10.0)
	# Round 72: sound takes its time over distance (343 m/s), so a strike
	# seen across the course is heard a beat later, as on a broadcast.
	var lag := d / 343.0
	# Round 96: heard from where it happened.
	if lag < 0.05 or not is_inside_tree():
		sfx.call("life_event", n, db, at)
	else:
		get_tree().create_timer(lag, false).timeout.connect(func() -> void:
			if is_instance_valid(sfx):
				sfx.call("life_event", n, db, at))


func _on_near_strike(pr: Person) -> void:
	if _gallery_seen:
		return
	_sfx_event("strike", Vector3(pr.p.x, _gy(pr.p.x, pr.p.y), pr.p.y), -16.0)
	if pr.group != null:
		_tee_ball(pr, pr.group)


func _on_far_strike(pr: Person) -> void:
	_sfx_event("strike", Vector3(pr.p.x, _gy(pr.p.x, pr.p.y), pr.p.y), -16.0)
	if pr.group != null:
		_fairway_ball(pr, pr.group)


func _update_group(g: Group, dt: float) -> void:
	g.t -= dt
	match g.mode:
		"tee":
			_update_tee_group(g)
		"walk":
			_update_walk_group(g)
		"stroll":
			_update_stroll(g)
		"rake":
			_update_rake(g, dt)


## Next tee: one at a time, a golfer walks onto the tee, swings and walks back.
func _update_tee_group(g: Group) -> void:
	var n := g.members.size()
	var pr: Person = g.members[g.turn % n]
	var face := Vector2(-g.shot_dir.y, g.shot_dir.x)
	match g.stage:
		0:
			if g.t <= 0.0:
				pr.target = g.tee
				g.stage = 1
		1:
			if pr.p.distance_to(g.tee) < 0.15:
				pr.face = face
				g.t = 1.4
				g.stage = 2
		2:
			if g.t <= 0.0:
				pr.swing_t = 0.0
				g.stage = 3
		3:
			if pr.swing_t < 0.0:
				g.t = 2.0
				g.stage = 4
		4:
			if g.t <= 0.0:
				pr.target = g.waits[g.turn % n]
				pr.face = g.tee - pr.target
				g.turn += 1
				g.t = rng.randf_range(4.0, 9.0)
				if g.turn % n == 0:
					g.t = rng.randf_range(18.0, 35.0)
					# Round 88: all have hit, so they walk off down their
					# hole after their balls, and later the group behind
					# them comes up to the tee.
					if g.off_len > 0.0:
						g.t = rng.randf_range(2.0, 4.0)
						g.stage = 5
						return
				g.stage = 0
		5:
			if g.t <= 0.0:
				# Round 92: everyone back at their spot beside the tee first
				# (the last to hit set off from the tee, along a way that
				# was never looked at, through a tree).
				for m: Person in g.members:
					if m.p.distance_to(m.target) > 0.3:
						g.t = 1.0
						return
				# Not past the player's ball or the golfer.
				var b := _live_ball()
				var gp := _golfer_xz()
				var far_end := g.tee + g.off_dir * g.off_len
				if (b != Vector3.INF and _seg_dist(Vector2(b.x, b.z), g.tee, far_end) < 15.0) or (gp != Vector2.INF and _seg_dist(gp, g.tee, far_end) < 12.0):
					g.t = 3.0
					return
				for k in n:
					var m: Person = g.members[k]
					m.target = _walk_off_spot(g, g.off_dir, g.off_len, k)
				g.t = 120.0
				g.stage = 6
		6:
			var there := true
			for m: Person in g.members:
				if m.p.distance_to(m.target) > 0.3:
					there = false
			if (there and not g.held) or g.t <= 0.0:
				# Round 92: not while the camera can see them (they vanished
				# in plain view); they wait down there until it looks away,
				# looked at again every two seconds.
				for m: Person in g.members:
					if _in_clear_view(m.p):
						g.t = 2.0
						g.held = true
						return
				g.held = false
				for m: Person in g.members:
					m.gone = true
				g.t = rng.randf_range(25.0, 50.0)
				g.stage = 7
		7:
			if g.t <= 0.0:
				if not _arrival_clear(g):
					g.t = 3.0
					return
				# Round 92: each of them out of sight too, not only the spot
				# they come from (one stepped out from behind a tree in view).
				var from: Array = []
				for k in n:
					var q := g.arrive + Vector2(rng.randf_range(-1.2, 1.2), rng.randf_range(-1.2, 1.2))
					if _in_clear_view(q):
						g.t = 3.0
						return
					from.append(q)
				for k in n:
					var m: Person = g.members[k]
					m.p = from[k]
					m.yaw = atan2(g.waits[k].x - m.p.x, g.waits[k].y - m.p.y)
					m.target = g.waits[k]
					m.face = g.tee - m.target
					m.outfit = _outfit(FEMALE[m.variant])
					m.gone = false
				g.turn = 0
				g.stage = 8
		8:
			var at_tee := true
			for m: Person in g.members:
				if m.p.distance_to(m.target) > 0.3:
					at_tee = false
			if at_tee:
				g.t = rng.randf_range(5.0, 10.0)
				g.stage = 0
	if g.stage >= 5:
		return
	# The others watch whoever is on the tee.
	for m: Person in g.members:
		if m != pr and m.p.distance_to(m.target) < 0.2:
			m.face = pr.p - m.p


## The group on the neighbouring hole: everyone plays a shot in turn, then
## they walk on to the next stop; on the green they gather round the flag,
## hole out, clap, and the next group appears back down the fairway.
func _update_walk_group(g: Group) -> void:
	var n := g.members.size()
	var total: float = g.cum[g.cum.size() - 1]
	var here := g.stops[g.stop_i]
	match g.stage:
		0:
			# Shots from this stop, one at a time.
			if g.t > 0.0:
				return
			if here > total:
				g.stage = 3
				g.t = rng.randf_range(10.0, 18.0)
				return
			var pr: Person = g.members[g.turn % n]
			if pr.swing_t < 0.0 and g.turn < n:
				pr.face = Vector2(-_dir_at(g, here).y, _dir_at(g, here).x)
				pr.swing_t = 0.0
				g.turn += 1
				g.t = SWING_TIME + rng.randf_range(2.5, 6.0)
			elif g.turn >= n:
				g.stage = 1
				g.turn = 0
				g.stop_i = mini(g.stop_i + 1, g.stops.size() - 1)
				var nxt := g.stops[g.stop_i]
				for k in n:
					var m: Person = g.members[k]
					m.target = _group_spot(g, nxt, k)
		1:
			var arrived := true
			for m: Person in g.members:
				if m.p.distance_to(m.target) > 0.2:
					arrived = false
			if arrived:
				g.stage = 0
				g.t = rng.randf_range(2.0, 5.0)
				for m: Person in g.members:
					m.face = _dir_at(g, minf(here, total))
					if g.stops[g.stop_i] > total:
						m.face = g.green - m.p
		3:
			# On the green: putting out takes a while, then polite applause.
			for m: Person in g.members:
				m.face = g.green - m.p
			if g.t <= 0.0:
				for m: Person in g.members:
					# Round 79: not all at once: each joins in a moment apart.
					m.clap_t = -rng.randf_range(0.0, 0.6)
				if not g.members.is_empty():
					var m0: Person = g.members[0]
					_sfx_event("clap", Vector3(m0.p.x, _gy(m0.p.x, m0.p.y), m0.p.y), -18.0)
				g.stage = 4
				g.t = 4.0
		4:
			if g.t <= 0.0:
				# The next group: back to the start of their part of the hole.
				g.stop_i = 0
				g.turn = 0
				var s0 := g.stops[0]
				for k in n:
					var m: Person = g.members[k]
					m.p = _group_spot(g, s0, k)
					m.target = m.p
					m.face = _dir_at(g, s0)
					m.outfit = _outfit(FEMALE[m.variant])
				g.stage = 0
				g.t = rng.randf_range(15.0, 40.0)


## Two golfers walking between the clubhouse and the first tee.
func _update_stroll(g: Group) -> void:
	if g.stage == 0 and g.t <= 0.0:
		g.stop_i = 1 - g.stop_i
		var a := _at(g.line, g.cum, g.stops[g.stop_i])
		for k in g.members.size():
			var m: Person = g.members[k]
			var off: Vector2 = g.offsets[k]
			m.target = a + Vector2(off.x, off.y)
		g.stage = 1
	elif g.stage == 1:
		var arrived := true
		for m: Person in g.members:
			if m.p.distance_to(m.target) > 0.2:
				arrived = false
		if arrived:
			g.stage = 0
			g.t = rng.randf_range(20.0, 50.0)
			if g.members.size() == 2:
				var a: Person = g.members[0]
				var b: Person = g.members[1]
				a.face = b.p - a.p
				b.face = a.p - b.p


func _update_vehicle(v: Vehicle, dt: float) -> void:
	if v.driven:
		v.node.global_transform = v.xf
		return
	var total: float = v.cum[v.cum.size() - 1]
	if v.park_t > 0.0:
		v.park_t -= dt
		v.v = 0.0
	else:
		v.v = move_toward(v.v, v.speed, dt * 1.5)
		# Round 66: wait behind the player's cart rather than drive through it.
		if _player_cart and _player_cart != v:
			var ahead_p := _at(v.line, v.cum, v.s + v.dir * 3.0)
			var po := _player_cart.xf.origin
			if ahead_p.distance_to(Vector2(po.x, po.z)) < 3.2:
				v.v = 0.0
		v.s += v.dir * v.v * dt
		if v.s <= 0.0 or v.s >= total:
			v.s = clampf(v.s, 0.0, total)
			v.dir = -v.dir
			if not v.loop_back:
				v.park_t = rng.randf_range(12.0, 35.0)
				v.v = 0.0
			v.next_stop = v.s + v.dir * rng.randf_range(60.0, 180.0)
		elif (v.dir > 0.0 and v.s >= v.next_stop) or (v.dir < 0.0 and v.s <= v.next_stop):
			if not v.loop_back:
				v.park_t = rng.randf_range(6.0, 20.0)
				v.v = 0.0
			v.next_stop = v.s + v.dir * rng.randf_range(60.0, 180.0)
	v.moving = v.v > 0.1
	# Round 99: a parked or waiting cart is where it was: nothing to work
	# out or move.
	if v.s == v.drawn_s and v.dir == v.drawn_dir and v.lift == v.drawn_lift and v.line == v.drawn_line:
		return
	v.drawn_s = v.s
	v.drawn_dir = v.dir
	v.drawn_lift = v.lift
	v.drawn_line = v.line
	var p := _at(v.line, v.cum, v.s)
	var ahead := _at(v.line, v.cum, v.s + v.dir * 1.2)
	var behind := _at(v.line, v.cum, v.s - v.dir * 1.2)
	var d := ahead - behind
	if d.length() < 0.01:
		d = v.line[1] - v.line[0]
	d = d.normalized()
	var hf := _gy(p.x + d.x * 1.0, p.y + d.y * 1.0)
	var hb := _gy(p.x - d.x * 1.0, p.y - d.y * 1.0)
	var fwd := Vector3(d.x, (hf - hb) / 2.0, d.y).normalized()
	# Round 92: over a crest or the top of a bank, no lower than the ground
	# under its middle (it sank a third of a metre in, from the wheels' mean).
	var y := maxf((hf + hb) * 0.5, _gy(p.x, p.y))
	var basis := Basis.looking_at(-fwd, Vector3.UP)
	v.xf = Transform3D(basis, Vector3(p.x, y + v.lift, p.y))
	v.node.global_transform = v.xf


func _update_sprinklers(dt: float) -> void:
	for s in _sprinklers:
		s["t"] = float(s["t"]) + dt
		var t: float = s["t"]
		# An impact sprinkler: steps round a half circle, then ratchets back.
		var cyc := fmod(t, 14.0)
		var a: float
		if cyc < 12.0:
			a = -1.4 + 2.8 * (floorf(cyc * 5.5) / (12.0 * 5.5))
		else:
			a = 1.4 - 2.8 * ((cyc - 12.0) / 2.0)
		(s["pivot"] as Node3D).rotation.y = float(s["base"]) + a


func _update_people(dt: float) -> void:
	for pr: Person in _people:
		var state := 0.0
		var club_xf := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0))
		var xf: Transform3D
		if pr.vehicle != null:
			var v: Vehicle = pr.vehicle
			xf = v.xf * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * pr.size), pr.seat)
		else:
			if pr.swing_t >= 0.0:
				pr.swing_t += dt
				var u := pr.swing_t / SWING_TIME
				var prev := (pr.swing_t - dt) / SWING_TIME
				if prev < IMPACT_U and u >= IMPACT_U and pr.on_strike.is_valid():
					pr.on_strike.call()
				if u >= 1.0:
					pr.swing_t = -1.0
				else:
					state = 2.0 + u
			elif pr.clap_t > -0.9:
				pr.clap_t += dt
				# Round 79: the hands come up over a quarter second instead of
				# jumping into the clap.
				state = 4.0 + clampf(minf(pr.clap_t, 1.0 - pr.clap_t / 3.0), 0.0, 1.0)
				if pr.clap_t > 3.2:
					pr.clap_t = -1.0
					state = 0.0
			pr.glance_t = maxf(0.0, pr.glance_t - dt)
			if pr.dodge_t > 0.0:
				pr.dodge_t -= dt
				if pr.dodge_t <= 0.0:
					# Back to where they were going, unless their group has
					# sent them somewhere new meanwhile.
					if pr.target == pr.dodge_to:
						pr.target = pr.dodge_back
					pr.dodge_to = Vector2.INF
			if pr.swing_t < 0.0 and pr.p.distance_to(pr.target) > 0.05:
				var step := pr.target - pr.p
				var dist := step.length()
				var mv := minf(dist, pr.speed * dt * _move_k)
				pr.p += step / dist * mv
				var want := atan2(step.x, step.y) if not pr.fix_face else atan2(pr.face.x, pr.face.y)
				pr.yaw = lerp_angle(pr.yaw, want, clampf(dt * 6.0, 0.0, 1.0))
				# Round 79: stride to suit the speed (the shader's full stride
				# covers 1.45 m/s at size 1), so the feet don't slide.
				state = (1.0 if dist > 0.3 else dist / 0.3) * _move_k * clampf(pr.speed / (1.45 * pr.size), 0.5, 1.0)
			else:
				var fc := pr.face
				if pr.glance_t > 0.0:
					# Round 82: looking round at the cart's horn.
					if pr.swing_t < 0.0 and pr.glance_at.distance_squared_to(pr.p) > 0.01:
						fc = pr.glance_at - pr.p
				var want2 := atan2(fc.x, fc.y)
				pr.yaw = lerp_angle(pr.yaw, want2, clampf(dt * (5.0 if pr.glance_t > 0.0 else 3.0), 0.0, 1.0))
			if is_nan(pr.y) and pr.gy_at != pr.p:
				pr.gy_at = pr.p
				pr.gy = _stand_y(pr.p) + 0.04
			var gy := pr.y if not is_nan(pr.y) else pr.gy
			xf = Transform3D(Basis(Vector3.UP, pr.yaw).scaled(Vector3.ONE * pr.size), Vector3(pr.p.x, gy, pr.p.y))
			if pr.club >= 0 and state >= 2.0 and state < 3.0:
				var sp: Array = swing_pose(state - 2.0)
				if float(sp[1]) > 0.5:
					club_xf = xf * club_transform(state - 2.0)
		if pr.hidden or pr.gone:
			xf = Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0))
			club_xf = xf
		var cu := pr.outfit
		cu.a = state
		# Round 99: only what changed is written (a still person was sent
		# to the graphics card again every frame).
		var mm: MultiMesh = _mm_seat if pr.seated else _mm_stand[pr.variant]
		if not pr.drawn or xf != pr.drawn_xf:
			pr.drawn_xf = xf
			mm.set_instance_transform(pr.index, xf)
		if not pr.drawn or cu != pr.drawn_cu:
			pr.drawn_cu = cu
			mm.set_instance_custom_data(pr.index, cu)
		if pr.club >= 0 and (not pr.drawn or club_xf != pr.drawn_club):
			pr.drawn_club = club_xf
			_mm_club.set_instance_transform(pr.club, club_xf)
		pr.drawn = true


## Round 75: what stands still, for the ground's contact shade (GroundAO):
## the clubhouse, the next tee, houses and the parked carts. Moving carts,
## animals and the people's MultiMeshes are left out.
func ao_still_nodes() -> Array:
	var skip := {}
	for v: Vehicle in _vehicles:
		if v.driven or v.park_t < 1e8:
			skip[v.node] = true
	for a in _animals:
		skip[a["node"]] = true
	for n in _moving_nodes:
		skip[n] = true
	var out: Array = []
	for c in get_children():
		if c is Node3D and not (c is GeometryInstance3D and not (c is MeshInstance3D)) and not skip.has(c):
			out.append(c)
	return out


## Round 75: carts and people on foot within reach of the camera (x, z):
## ["cart", node, mesh] or ["person", Vector2].
func ao_moving(cam: Vector2, reach: float) -> Array:
	var out: Array = []
	var r2 := reach * reach
	for v: Vehicle in _vehicles:
		if not v.driven and v.park_t >= 1e8:
			continue   # parked for good: painted once
		var o := v.xf.origin
		if Vector2(o.x, o.z).distance_squared_to(cam) < r2 and v.node.is_visible_in_tree() and v.node.get_child_count() > 0:
			var mi := v.node.get_child(0) as MeshInstance3D
			if mi:
				out.append(["cart", mi, mi.mesh])
	for pr: Person in _people:
		if pr.vehicle == null and not pr.hidden and not pr.gone and is_nan(pr.y) and pr.p.distance_squared_to(cam) < r2:
			out.append(["person", pr.p])
	return out


## Named points of interest (for tests and tools): the clubhouse, people
## and vehicles, at about chest height.
func debug_points() -> Array:
	var out: Array = []
	if _club_root:
		out.append(["club", _club_root.position + Vector3(0, 4.0, 0)])
	for pr: Person in _people:
		var tag := "rider" if pr.vehicle != null else ("seated" if pr.seated else "person")
		out.append([tag, Vector3(pr.p.x, _gy(pr.p.x, pr.p.y) + 1.2, pr.p.y) if pr.vehicle == null else (pr.vehicle as Vehicle).xf.origin + Vector3(0, 1.2, 0)])
	for v: Vehicle in _vehicles:
		out.append(["mower" if v == _mower else "cart", v.xf.origin + Vector3(0, 1.0, 0)])
	return out


## Is p in view of a camera at `from` looking at `at` (vertical fov 55,
## 16:9) and not hidden by trees or ground? Returns screen [x, y] in 0..1
## or an empty array.
func debug_seen(from: Vector3, at: Vector3, p: Vector3) -> Array:
	var b := Basis.looking_at(at - from, Vector3.UP)
	var l := b.inverse() * (p - from)
	if l.z > -1.0:
		return []
	var ty := tan(deg_to_rad(27.5))
	var sx := (l.x / -l.z) / (ty * 16.0 / 9.0)
	var sy := (l.y / -l.z) / ty
	if absf(sx) > 1.0 or absf(sy) > 1.0:
		return []
	if _blocked(from, p):
		return ["hidden", snappedf(sx * 0.5 + 0.5, 0.01), snappedf(0.5 - sy * 0.5, 0.01), int(from.distance_to(p))]
	return ["seen", snappedf(sx * 0.5 + 0.5, 0.01), snappedf(0.5 - sy * 0.5, 0.01), int(from.distance_to(p))]


## Everything placed, for a top-down map (tools/life_test.gd LIFE_DUMP).
func debug_dump() -> Dictionary:
	var trees: Array = []
	for list in _tree_cells.values():
		for e in list:
			trees.append([snappedf(e["x"], 0.1), snappedf(e["z"], 0.1), snappedf(e["r"], 0.1), 0 if e["outer"] else 1, 1 if e.get("hidden", false) else 0])
	var pts: Array = []
	for p in debug_points():
		var v: Vector3 = p[1]
		pts.append([p[0], v.x, v.z])
	var route: Array = []
	for q in layout.route:
		route.append([q.x, q.y])
	var cams: Array = []
	for c in _cams:
		cams.append([c[0].x, c[0].z, c[1].x, c[1].z, c[2]])
	var fair: Array = []
	var path: Array = []
	if not _fair.is_empty():
		for q in _fair["line"]:
			fair.append([q.x, q.y])
		for q in _fair["path"]:
			path.append([q.x, q.y])
	var taken: Array = []
	for t in _taken:
		taken.append([t.x, t.y, t.z])
	return {"trees": trees, "points": pts, "route": route, "cams": cams, "fair": fair, "path": path, "taken": taken,
		"hw": layout.hw, "oob": layout.oob, "green": [layout.green_c.x, layout.green_c.y], "tee": [layout.tee_pos.x, layout.tee_pos.y],
		"bbox": [layout.bbox.position.x, layout.bbox.position.y, layout.bbox.end.x, layout.bbox.end.y]}


# ---------------------------------------------------------------------------
# Round 88: a playing day. The other groups' balls in the air, the next-tee
# group walking off after their drives while the group behind comes up, a
# greenkeeper raking the neighbouring hole's bunker, the marshal's cart on
# this hole's cart path (High and Ultra), birds crossing the sky and birds
# on the fairway ahead that fly off when a ball lands near them.
#
# Cheap on Balanced: the balls and the birds are two or three small
# MultiMeshes that are hidden (no draw) while nothing is in the air or on
# the ground, the rake is drawn only near the camera, and only a handful of
# transforms change per frame.
# ---------------------------------------------------------------------------

const LIFE_BALLS := [3, 4, 6]
const FLOCK := [5, 7, 9]
const GROUND_BIRDS := [3, 4, 6]
## Seconds between flocks crossing the sky (Balanced, High, Ultra).
const FLOCK_GAP := [[70.0, 140.0], [45.0, 100.0], [35.0, 80.0]]
## How far away the birds on the ground and the greenkeeper's rake are drawn.
const BIRD_RANGE := [150.0, 220.0, 300.0]
const RAKE_RANGE := [140.0, 220.0, 300.0]
## A ball (on its way down or rolling) this close sends the birds up.
const FLUSH_R := 16.0
## Round 92: a flock's path stays at least this high over the ground.
const FLOCK_CLEAR := 30.0
## The bird mesh's wingspan at scale 1 (metres).
const BIRD_SPAN := 0.42

var _hide_xf := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0))
var _px := 0.002                 # one pixel's size at 1 m from the camera (m)
var _moving_nodes: Array = []    # left out of the ground shade's still list

var _ball_mm: MultiMesh
var _ball_mmi: MultiMeshInstance3D
var _balls: Array = []
var _balls_on := 0

var _bird_mat: ShaderMaterial
var _bird_scale := 1.0
var _flock_mm: MultiMesh
var _flock_mmi: MultiMeshInstance3D
var _flock: Array = []           # [{"off": Vector3 (along, up, side), "ph": float}]
var _flock_n := 0
var _flock_on := false
var _flock_t := 0.0
var _flock_wait := 20.0
var _flock_a := Vector3.ZERO
var _flock_dir := Vector3.FORWARD
var _flock_side := Vector3.RIGHT
var _flock_len := 0.0
var _flock_speed := 10.0
var _gb_mm: MultiMesh
var _gb_mmi: MultiMeshInstance3D
var _gbirds: Array = []          # [{"p": Vector3, "v": Vector3, "yaw", "ph", "t"}]
var _gb_state := 0               # 0 none, 1 feeding on the ground, 2 flying off
var _gb_t := 4.0
var _gb_c := Vector3.INF

var _rakers: Array = []
var _marshal: Vehicle = null
var _marshal_ready := false
var _marshal_tries := 0
var _marshal_s := 0.0
var _marshal_ball := Vector2.INF
var _marshal_prev := Vector2.INF
var _marshal_basis := Basis.IDENTITY


# --- the player's game ------------------------------------------------------

func _game() -> Node:
	var g := world.get_parent() if world else null
	if g != null and "ball_pos" in g and "state" in g:
		return g
	return null


## The player's ball now (in the air too), or INF outside a game.
func _live_ball() -> Vector3:
	var g := _game()
	if g == null:
		return Vector3.INF
	var b = g.get("ball")
	if b != null and int(g.get("state")) == Game.S.FLIGHT:
		return b.pos
	return g.get("ball_pos")


func _ball_flying() -> bool:
	var g := _game()
	return g != null and int(g.get("state")) == Game.S.FLIGHT


func _golfer_xz() -> Vector2:
	var g := _game()
	if g == null:
		return Vector2.INF
	var gf = g.get("golfer")
	if gf is Node3D and is_instance_valid(gf) and (gf as Node3D).is_inside_tree():
		var o: Vector3 = (gf as Node3D).global_position
		return Vector2(o.x, o.z)
	return Vector2.INF


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	return p.distance_to(a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0))


static func _closest_s(line: PackedVector2Array, cum: PackedFloat32Array, p: Vector2) -> float:
	var best := 1e18
	var bs := 0.0
	for i in line.size() - 1:
		var a := line[i]
		var ab := line[i + 1] - a
		var l2 := maxf(ab.length_squared(), 0.0001)
		var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var d2 := p.distance_squared_to(a + ab * t)
		if d2 < best:
			best = d2
			bs = cum[i] + sqrt(l2) * t
	return bs


## A walk from a to b that stays off water and out of tree trunks, and
## away from this hole's line of play and green.
func _walk_ok(a: Vector2, b: Vector2) -> bool:
	# Round 92: every 1.5 m (it was 3 m, which let a walk pass right through
	# a trunk standing between two checks).
	var n := maxi(int(ceil(a.distance_to(b) / 1.5)), 1)
	for k in n + 1:
		var q := a.lerp(b, float(k) / n)
		if _near_kept_tree(q, 1.2):
			return false
		for e in _trees_near(q, 2.5):
			if not e.get("hidden", false) and Vector2(e["x"], e["z"]).distance_to(q) < 1.1:
				return false
		var sf := terrain.surface_cell(q.x, q.y)
		if sf == HoleLayout.Surf.WATER or sf == HoleLayout.Surf.SAND:
			return false
		if layout.has_sea and layout.sea_sdf(q) > -4.0:
			return false
		if layout.pond_count > 0 and layout.pond_sdf(q) < 2.0:
			return false
		if k > 0 and (layout.green_sdf(q) < 10.0 or layout.fairway_sdf(q) < 8.0 or _lat(q) < layout.hw + 8.0):
			return false
	return true


# --- the next-tee group walks off and the next one arrives ------------------

func _plan_walk_off(g: Group) -> void:
	g.off_len = 0.0
	for ang in [0.0, 0.3, -0.3, 0.6, -0.6, 0.9, -0.9]:
		var d := g.shot_dir.rotated(ang)
		for ln in [75.0, 55.0, 40.0, 30.0]:
			if _walk_ok(g.tee, g.tee + d * (ln + 3.0)) and _walk_off_ok(g, d, ln):
				g.off_dir = d
				g.off_len = ln
				break
		if g.off_len > 0.0:
			break
	if g.off_len <= 0.0:
		return
	# The group behind comes from the side of the tee nearer this green
	# (they have just played it), never across it.
	var to_green := (g.green - g.tee).normalized()
	g.arrive = Vector2.INF
	for ang in [1.2, -1.2, 1.5, -1.5, 1.8, -1.8, 2.2, -2.2, 0.9, -0.9, 2.6, -2.6, PI]:
		for dist in [24.0, 18.0, 30.0, 14.0]:
			var q: Vector2 = g.tee + to_green.rotated(ang) * dist
			if _walk_ok(q, g.waits[0]) and _walk_ok(q, g.waits[g.waits.size() - 1]):
				g.arrive = q
				break
		if g.arrive != Vector2.INF:
			break
	if g.arrive == Vector2.INF:
		g.off_len = 0.0


## Where member k walks off to (down their hole, side by side).
func _walk_off_spot(g: Group, d: Vector2, ln: float, k: int) -> Vector2:
	var n := g.members.size()
	var side := Vector2(-d.y, d.x)
	return g.tee + d * (ln - k * 1.6) + side * (k - (n - 1) * 0.5) * 1.5


## Round 92: each of them walks from where they wait, beside the tee, to
## their own spot down the hole, not along the middle line alone (they
## walked through trees a couple of metres off it).
func _walk_off_ok(g: Group, d: Vector2, ln: float) -> bool:
	for k in g.members.size():
		if not _walk_ok(g.waits[k], _walk_off_spot(g, d, ln, k)):
			return false
	return true


## Round 92: would the camera see someone standing at p (chest height)?
## In its view, within 320 m and not behind trees or the ground. Used so
## people never vanish or appear in plain sight.
func _in_clear_view(p: Vector2) -> bool:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return false
	var p3 := Vector3(p.x, _gy(p.x, p.y) + 1.2, p.y)
	if cam.global_position.distance_to(p3) > 320.0:
		return false
	# In the picture (the lens's own angle; a little margin round the edge).
	var l := cam.global_transform.affine_inverse() * p3
	if l.z > -1.0:
		return false
	var vs := get_viewport().get_visible_rect().size
	var aspect := maxf(vs.x / vs.y if vs.y > 1.0 else 0.0, 16.0 / 9.0)   # at least as wide as 16:9
	var ty := tan(deg_to_rad(cam.fov * 0.5)) * 1.08
	if absf(l.y / -l.z) > ty or absf(l.x / -l.z) > ty * aspect:
		return false
	return not _blocked(cam.global_position, p3)


## Can the next group come up now? Not while the player's ball, the golfer
## or the camera is near their way to the tee.
func _arrival_clear(g: Group) -> bool:
	var b := _live_ball()
	if b != Vector3.INF and _seg_dist(Vector2(b.x, b.z), g.arrive, g.tee) < 18.0:
		return false
	var gp := _golfer_xz()
	if gp != Vector2.INF and _seg_dist(gp, g.arrive, g.tee) < 15.0:
		return false
	var c2 := Vector2(_cam_pos.x, _cam_pos.z)
	return c2.distance_to(g.arrive) > 30.0 and not _in_clear_view(g.arrive)


# --- the other groups' balls --------------------------------------------------

func _build_balls() -> void:
	var n: int = LIFE_BALLS[quality]
	_ball_mm = MultiMesh.new()
	_ball_mm.transform_format = MultiMesh.TRANSFORM_3D
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 6
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.97, 0.97, 0.95)
	sm.material = m
	_ball_mm.mesh = sm
	_ball_mm.instance_count = n
	for i in n:
		_ball_mm.set_instance_transform(i, _hide_xf)
		_balls.append({"on": false})
	_ball_mmi = MultiMeshInstance3D.new()
	_ball_mmi.name = "LifeBalls"
	_ball_mmi.multimesh = _ball_mm
	_ball_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var c := layout.bbox.get_center()
	_ball_mmi.custom_aabb = AABB(Vector3(c.x - 900, -100, c.y - 900), Vector3(1800, 500, 1800))
	_ball_mmi.visible = false
	add_child(_ball_mmi)


## A ball struck from `from` (x, z at height y0) to land at `land`, rising
## `apex` metres; it bounces on a little after landing.
func _launch_ball(from: Vector3, land: Vector2, apex: float) -> void:
	var slot := -1
	for i in _balls.size():
		if not _balls[i]["on"]:
			slot = i
			break
	if slot < 0:
		return
	var f2 := Vector2(from.x, from.z)
	var carry := f2.distance_to(land)
	if carry < 3.0:
		return
	var d := (land - f2) / carry
	var roll := land + d * carry * rng.randf_range(0.04, 0.1)
	_balls[slot] = {"on": true, "a": from, "b": Vector3(land.x, _gy(land.x, land.y) + 0.12, land.y),
		"c": Vector3(roll.x, _gy(roll.x, roll.y) + 0.12, roll.y), "apex": apex, "t": 0.0,
		"dur": clampf(carry / 36.0, 1.2, 6.5)}
	_balls_on += 1
	_ball_mmi.visible = true


func _ball_start(pr: Person) -> Vector3:
	var fw := Vector2(sin(pr.yaw), cos(pr.yaw))
	var q := pr.p + fw * 0.45
	return Vector3(q.x, _stand_y(q) + 0.08, q.y)


## A drive from the next tee: out along their shot, never onto this hole.
func _tee_ball(pr: Person, g: Group) -> void:
	var from := _ball_start(pr)
	var f2 := Vector2(from.x, from.z)
	var dir := g.shot_dir.rotated(rng.randf_range(-0.07, 0.07))
	for k: float in [1.0, 0.75, 0.55]:
		var land := f2 + dir * rng.randf_range(175.0, 235.0) * k
		if _lat(land) > layout.hw + 25.0 and layout.fairway_sdf(land) > 20.0 and layout.green_sdf(land) > 30.0:
			_launch_ball(from, land, rng.randf_range(22.0, 32.0) * k)
			return


## A shot on the neighbouring hole: on to their next stop, or at the flag.
func _fairway_ball(pr: Person, g: Group) -> void:
	var total: float = g.cum[g.cum.size() - 1]
	var nxt := g.stop_i + 1
	if nxt >= g.stops.size():
		return
	var land: Vector2
	var apex: float
	if g.stops[nxt] > total:
		land = g.green + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.5, 7.0)
		apex = 14.0
	else:
		var s := g.stops[nxt] + rng.randf_range(-8.0, 6.0)
		var d := _dir_at(g, s)
		land = _at(g.line, g.cum, s) + Vector2(-d.y, d.x) * rng.randf_range(-7.0, 7.0)
		apex = 26.0
	var from := _ball_start(pr)
	var carry := Vector2(from.x, from.z).distance_to(land)
	_launch_ball(from, land, minf(apex, 6.0 + carry * 0.13))


func _update_balls(dt: float) -> void:
	if _balls_on == 0:
		return
	for i in _balls.size():
		var b: Dictionary = _balls[i]
		if not b["on"]:
			continue
		b["t"] = float(b["t"]) + dt
		var t: float = b["t"]
		var dur: float = b["dur"]
		var p: Vector3
		if t < dur:
			var u := t / dur
			# The top of a real ball flight comes late, then it drops steeply.
			p = (b["a"] as Vector3).lerp(b["b"], u)
			p.y += float(b["apex"]) * sin(PI * pow(u, 0.8))
		else:
			var r := (t - dur) / 1.8
			if r >= 1.0:
				b["on"] = false
				_balls_on -= 1
				_ball_mm.set_instance_transform(i, _hide_xf)
				continue
			p = (b["b"] as Vector3).lerp(b["c"], 1.0 - (1.0 - r) * (1.0 - r))
			p.y += absf(sin(r * PI * 2.0)) * 0.6 * (1.0 - r)
		# Never smaller than about two pixels across, so it can be followed.
		var rad := maxf(0.0214, _cam_pos.distance_to(p) * _px)
		_ball_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * rad), p))
	if _balls_on <= 0:
		_balls_on = 0
		_ball_mmi.visible = false


# --- the greenkeeper raking a bunker ------------------------------------------

func _build_raker() -> void:
	if _fair.is_empty() or not _fair.has("bunker"):
		return
	var c: Vector2 = _fair["bunker"]
	var along: Vector2 = _fair["bunker_dir"]
	var across := Vector2(-along.y, along.x)
	var g := Group.new()
	g.mode = "rake"
	for k in [-3.4, -1.2, 1.1, 3.3]:
		# Facing the nearer edge, so the steps back while raking stay in the sand.
		var a := rng.randf_range(-0.9, 0.9)
		var q: Vector2 = c + along * float(k) + across * a
		g.spots.append([q, across * (1.0 if a >= 0.0 else -1.0)])
	var first: Array = g.spots[0]
	var pr := _new_person(first[0], first[1], false, true)
	pr.speed = 0.9
	g.members.append(pr)
	var tool := Props.rake()
	var parts: Array = tool.find_children("*", "GeometryInstance3D", true, false)
	if tool is GeometryInstance3D:
		parts.append(tool)
	for gi in parts:
		var gm := gi as GeometryInstance3D
		gm.visibility_range_end = RAKE_RANGE[quality]
		gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if quality == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(tool)
	_moving_nodes.append(tool)
	g.tool = tool
	g.t = rng.randf_range(4.0, 10.0)
	g.stage = 1
	_groups.append(g)
	_rakers.append(g)


## Rakes in strokes at one spot, stepping back as the sand is smoothed,
## then walks to the next spot.
func _update_rake(g: Group, dt: float) -> void:
	var pr: Person = g.members[0]
	match g.stage:
		0:
			if pr.p.distance_to(pr.target) < 0.08:
				var sp: Array = g.spots[g.turn % g.spots.size()]
				pr.face = sp[1]
				g.t = rng.randf_range(6.0, 11.0)
				g.stage = 1
		1:
			g.rake_t += dt
			if g.t <= 0.0:
				# A step back, still raking toward himself.
				pr.fix_face = true
				pr.speed = 0.22
				pr.target = pr.p - pr.face * 0.7
				g.stage = 2
		2:
			g.rake_t += dt
			if pr.p.distance_to(pr.target) < 0.05:
				g.stop_i += 1
				if g.stop_i % 2 == 0:
					pr.fix_face = false
					pr.speed = 0.9
					g.turn += 1
					var sp: Array = g.spots[g.turn % g.spots.size()]
					pr.target = sp[0]
					g.stage = 0
				else:
					g.t = rng.randf_range(5.0, 9.0)
					g.stage = 1


func _place_rakes() -> void:
	for g: Group in _rakers:
		var pr: Person = g.members[0]
		var tool := g.tool
		if pr.p.distance_to(Vector2(_cam_pos.x, _cam_pos.z)) > RAKE_RANGE[quality] + 10.0:
			continue
		var f := Vector3(sin(pr.yaw), 0.0, cos(pr.yaw))
		var base := Vector3(pr.p.x, _stand_y(pr.p) + 0.04, pr.p.y)
		var hands := base + Vector3(0, 0.98 * pr.size, 0) + f * 0.32
		var head: Vector3
		if g.stage == 0:
			# Walking: the rake trails behind on the sand and grass.
			head = base - f * 1.3
		else:
			head = base + f * (1.25 + 0.38 * sin(g.rake_t * 2.1))
		head.y = _gy(head.x, head.z) + 0.15   # on top of the drawn sand (0.12 up)
		var ax := (head - hands).normalized()
		var bs := Basis.looking_at(-ax, Vector3.UP)
		tool.global_transform = Transform3D(bs, head - ax * 0.8)


# --- the marshal's cart -------------------------------------------------------

func _prepare_marshal() -> void:
	if quality < 1:
		return
	var v := Vehicle.new()
	v.node = Node3D.new()
	v.node.name = "MarshalCart"
	v.node.add_child(_mesh_node("GolfCart"))
	v.node.visible = false
	add_child(v.node)
	v.lift = 0.1
	v.speed = 3.4
	var pr := _new_person(Vector2.ZERO, Vector2(0, 1), true, true)
	pr.vehicle = v
	pr.seat = CART_SEATS[0]
	pr.hidden = true
	v.riders.append(pr)
	_marshal = v
	_moving_nodes.append(v.node)


## Once the cart path along this hole is laid (CourseFurniture builds a
## frame after us), the marshal drives it.
func _try_marshal() -> void:
	_marshal_tries += 1
	if _marshal_tries > 20:
		_marshal = null
		return
	var fur: CourseFurniture = world.furniture
	if fur == null or not is_instance_valid(fur) or not fur._built:
		return
	var line := fur.path_line
	if line.size() < 8:
		_marshal = null
		return
	var v := _marshal
	v.line = _resample(line, 2.0)
	v.cum = _cumulate(v.line)
	var b := _live_ball()
	var b2 := Vector2(b.x, b.z) if b != Vector3.INF else layout.tee_pos
	_marshal_ball = b2
	_plan_marshal(b2)
	v.s = _marshal_s
	_marshal_basis = Basis.looking_at(-_path_fwd(v, v.s, 1.0), Vector3.UP)
	_pose_marshal(v)
	_vehicles.append(v)
	_marshal_ready = true
	_show_marshal()


## Round 92: no marshal's cart while a tournament gallery is out: it drove
## and parked on the hole's cart path, through the spectators standing on it
## (the tournament has its own marshals on foot with their QUIET signs).
func _show_marshal() -> void:
	var v := _marshal
	if v == null or not _marshal_ready:
		return
	v.node.visible = not _gallery_seen
	for pr: Person in v.riders:
		pr.hidden = _gallery_seen
	if _gallery_seen:
		v.v = 0.0
		v.moving = false


## Where the marshal parks to watch: down the path ahead of the ball, well
## away from it, from its line to the flag and from the golfer's walk.
func _plan_marshal(ball: Vector2) -> void:
	var v := _marshal
	var total: float = v.cum[v.cum.size() - 1]
	var sb := _closest_s(v.line, v.cum, ball)
	for c in [sb + 95.0, sb + 130.0, sb + 70.0, sb + 160.0, sb - 70.0, sb - 100.0, total - 6.0, 6.0]:
		var s := clampf(c, 4.0, total - 4.0)
		var q := _at(v.line, v.cum, s)
		if q.distance_to(ball) < 45.0 or _seg_dist(q, ball, layout.pin) < 24.0:
			continue
		if _marshal_prev != Vector2.INF and _seg_dist(q, _marshal_prev, ball) < 14.0:
			continue
		if layout.green_sdf(q) < 10.0 or layout.tee_sdf(q) < 6.0:
			continue
		_marshal_s = s
		return
	_marshal_s = v.s


func _path_fwd(v: Vehicle, s: float, dir: float) -> Vector3:
	var a := _at(v.line, v.cum, s + dir * 1.2)
	var b := _at(v.line, v.cum, s - dir * 1.2)
	var d := a - b
	if d.length() < 0.01:
		d = (v.line[1] - v.line[0]) * dir
	d = d.normalized()
	var hf := _gy(a.x, a.y)
	var hb := _gy(b.x, b.y)
	return Vector3(d.x, (hf - hb) / maxf(a.distance_to(b), 0.1), d.y).normalized()


func _update_marshal(v: Vehicle, dt: float) -> void:
	var total: float = v.cum[v.cum.size() - 1]
	var want := _marshal_s - v.s
	var dir := 1.0 if want >= 0.0 else -1.0
	var tb := Basis.looking_at(-_path_fwd(v, v.s, dir), Vector3.UP)
	# Holds still while the player lines up and hits; turns round slowly
	# before driving the other way.
	var go := absf(want) > 0.6 and _move_k >= 1.0
	var facing := (-_marshal_basis.z).dot(-tb.z)
	if go:
		_marshal_basis = _marshal_basis.slerp(tb, clampf(dt * 1.6, 0.0, 1.0)).orthonormalized()
	var vt := 0.0
	if go and facing > 0.85:
		vt = dir * minf(v.speed, absf(want) * 0.5 + 0.5)
		if _player_cart:
			var ahead_p := _at(v.line, v.cum, v.s + dir * 3.5)
			var po := _player_cart.xf.origin
			if ahead_p.distance_to(Vector2(po.x, po.z)) < 3.4:
				vt = 0.0
	v.v = move_toward(v.v, vt, dt * 1.6)
	v.s = clampf(v.s + v.v * dt, 0.0, total)
	v.dir = dir
	v.moving = absf(v.v) > 0.1
	_pose_marshal(v)


func _pose_marshal(v: Vehicle) -> void:
	var p := _at(v.line, v.cum, v.s)
	var f := -_marshal_basis.z
	var f2 := Vector2(f.x, f.z).normalized()
	var hf := _gy(p.x + f2.x, p.y + f2.y)
	var hb := _gy(p.x - f2.x, p.y - f2.y)
	var fwd := Vector3(f2.x, (hf - hb) * 0.5, f2.y).normalized()
	var y := maxf((hf + hb) * 0.5, _gy(p.x, p.y))    # round 92: as _update_vehicle
	v.xf = Transform3D(Basis.looking_at(-fwd, Vector3.UP), Vector3(p.x, y + v.lift, p.y))
	v.node.global_transform = v.xf


func _slow_marshal() -> void:
	if _marshal == null:
		return
	if not _marshal_ready:
		_try_marshal()
		return
	if _ball_flying():
		return
	var b := _live_ball()
	if b == Vector3.INF:
		return
	var b2 := Vector2(b.x, b.z)
	if b2.distance_to(_marshal_ball) > 3.0:
		_marshal_prev = _marshal_ball
		_marshal_ball = b2
		_plan_marshal(b2)


# --- birds --------------------------------------------------------------------

## A small bird, beak along +Z, wings along X (BIRD_SPAN across). UV.x is
## how far out along the wing a vertex is, which the shader flaps.
func _bird_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0, 0.005, 0.13)
	var tail := Vector3(0, 0.0, -0.1)
	var l := Vector3(-0.028, 0, 0.0)
	var r := Vector3(0.028, 0, 0.0)
	var top := Vector3(0, 0.032, 0.02)
	var bot := Vector3(0, -0.026, 0.01)
	var tris := [[nose, l, top], [nose, top, r], [tail, top, l], [tail, r, top],
		[nose, bot, l], [nose, r, bot], [tail, l, bot], [tail, bot, r],
		[tail, Vector3(-0.045, 0.004, -0.19), Vector3(0.045, 0.004, -0.19)]]
	for tri in tris:
		for v in tri:
			st.set_uv(Vector2.ZERO)
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var half := BIRD_SPAN * 0.5
	for sx in [-1.0, 1.0]:
		var rf := Vector3(sx * 0.022, 0.012, 0.05)
		var rb := Vector3(sx * 0.022, 0.012, -0.035)
		var mf := Vector3(sx * half * 0.55, 0.012, 0.045)
		var tip := Vector3(sx * half, 0.012, -0.045)
		for tri in [[rf, mf, rb], [mf, tip, rb]]:
			for v in tri:
				st.set_uv(Vector2(absf(v.x) / half, 0))
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
	return st.commit()


func _build_birds() -> void:
	var col := Color(0.11, 0.1, 0.1)
	var rate := 15.0
	_bird_scale = 1.3
	_flock_speed = 11.0
	_flock_n = FLOCK[quality]
	match kind:
		"coastal":
			# Gulls: big, pale, slow wingbeats.
			col = Color(0.8, 0.8, 0.78)
			rate = 6.5
			_bird_scale = 2.4
			_flock_speed = 8.5
			_flock_n = maxi(FLOCK[quality] - 2, 3)
		"desert":
			col = Color(0.14, 0.12, 0.11)
			rate = 9.0
			_bird_scale = 1.7
			_flock_speed = 9.5
			_flock_n = maxi(FLOCK[quality] - 2, 3)
	_bird_mat = ShaderMaterial.new()
	_bird_mat.shader = load("res://shaders/life_birds.gdshader")
	_bird_mat.set_shader_parameter("bird_col", Vector3(col.r, col.g, col.b))
	_bird_mat.set_shader_parameter("flap_rate", rate)
	var mesh := _bird_mesh()
	var c := layout.bbox.get_center()
	_flock_mm = MultiMesh.new()
	_flock_mm.transform_format = MultiMesh.TRANSFORM_3D
	_flock_mm.use_custom_data = true
	_flock_mm.mesh = mesh
	_flock_mm.instance_count = FLOCK[quality]
	for i in FLOCK[quality]:
		_flock_mm.set_instance_transform(i, _hide_xf)
		_flock.append({"off": Vector3(rng.randf_range(-9.0, 9.0), rng.randf_range(-3.0, 3.0), rng.randf_range(-7.0, 7.0)), "ph": rng.randf()})
	_flock_mmi = MultiMeshInstance3D.new()
	_flock_mmi.name = "Flock"
	_flock_mmi.multimesh = _flock_mm
	_flock_mmi.material_override = _bird_mat
	_flock_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flock_mmi.custom_aabb = AABB(Vector3(c.x - 1200, -200, c.y - 1200), Vector3(2400, 800, 2400))
	_flock_mmi.visible = false
	add_child(_flock_mmi)
	_flock_wait = rng.randf_range(8.0, 30.0)
	# Birds on the fairway ahead: their own small MultiMesh with its own
	# bounds, so it is culled when out of view and not drawn from afar.
	_gb_mm = MultiMesh.new()
	_gb_mm.transform_format = MultiMesh.TRANSFORM_3D
	_gb_mm.use_custom_data = true
	_gb_mm.mesh = mesh
	_gb_mm.instance_count = GROUND_BIRDS[quality]
	for i in GROUND_BIRDS[quality]:
		_gb_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(c.x, 0, c.y)))
		_gbirds.append({"p": Vector3.ZERO, "v": Vector3.ZERO, "yaw": 0.0, "ph": rng.randf(), "t": 0.0})
	_gb_mmi = MultiMeshInstance3D.new()
	_gb_mmi.name = "GroundBirds"
	_gb_mmi.multimesh = _gb_mm
	_gb_mmi.material_override = _bird_mat
	_gb_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gb_mmi.visibility_range_end = BIRD_RANGE[quality]
	_gb_mmi.visible = false
	add_child(_gb_mmi)


func _bird_xf(p: Vector3, fwd: Vector3, bank: float, min_px: float) -> Transform3D:
	var s := _bird_scale
	if min_px > 0.0:
		s = maxf(s, _cam_pos.distance_to(p) * _px * min_px / BIRD_SPAN)
	var f := fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
	var bs := Basis.looking_at(-f, Vector3.UP)
	if bank != 0.0:
		bs = bs * Basis(Vector3(0, 0, 1), bank)
	return Transform3D(bs.scaled(Vector3.ONE * s), p)


func _spawn_flock(cp: Vector3, f2: Vector2) -> void:
	var side := Vector2(-f2.y, f2.x) * (1.0 if rng.randf() < 0.5 else -1.0)
	var d2 := side.rotated(rng.randf_range(-0.55, 0.55))
	var mid := Vector2(cp.x, cp.z) + f2 * rng.randf_range(60.0, 160.0)
	var alt := maxf(_gy(mid.x, mid.y), cp.y) + rng.randf_range(24.0, 48.0)
	var half := 170.0
	_flock_a = Vector3(mid.x - d2.x * half, alt, mid.y - d2.y * half)
	_flock_dir = Vector3(d2.x, rng.randf_range(-0.03, 0.05), d2.y).normalized()
	_flock_side = Vector3(-d2.y, 0.0, d2.x)
	_flock_len = half * 2.0
	# Round 92: high enough over the whole crossing, not only over its middle
	# (on the hills they flew through the ground and the trees on it).
	var lift := 0.0
	for k in 18:
		var q := _flock_a + _flock_dir * (_flock_len * k / 17.0)
		lift = maxf(lift, _gy(q.x, q.z) + FLOCK_CLEAR - q.y)
	_flock_a.y += lift
	_flock_t = 0.0
	_flock_on = true
	_flock_mmi.visible = true


func _update_flock(dt: float) -> void:
	_flock_t += dt
	var along := _flock_t * _flock_speed
	if along > _flock_len + 20.0:
		_flock_on = false
		_flock_mmi.visible = false
		var gap: Array = FLOCK_GAP[quality]
		_flock_wait = rng.randf_range(gap[0], gap[1])
		return
	var gull := kind == "coastal"
	for i in _flock.size():
		if i >= _flock_n:
			_flock_mm.set_instance_transform(i, _hide_xf)
			continue
		var b: Dictionary = _flock[i]
		var off: Vector3 = b["off"]
		var ph: float = b["ph"]
		var wob := sin(_flock_t * 0.55 + ph * 6.0)
		var p := _flock_a + _flock_dir * (along + off.x) + Vector3.UP * (off.y + wob * 1.3) + _flock_side * (off.z + sin(_flock_t * 0.37 + ph * 4.0) * 1.8)
		# Small birds flap in bursts and glide between; gulls flap slowly
		# and glide for longer.
		var cyc := fmod(_flock_t * (0.32 if gull else 0.5) + ph, 1.0)
		var flap := (0.8 if gull else 1.0) if cyc < (0.45 if gull else 0.62) else 0.06
		_flock_mm.set_instance_custom_data(i, Color(ph, flap, 1.0, 0.0))
		_flock_mm.set_instance_transform(i, _bird_xf(p, _flock_dir, wob * 0.12, 5.0))


## Birds on the fairway somewhere ahead of the ball, feeding.
func _place_ground_birds() -> void:
	var b := _live_ball()
	var b2 := Vector2(b.x, b.z) if b != Vector3.INF else layout.tee_pos
	var c2 := Vector2(_cam_pos.x, _cam_pos.z)
	var sb := layout.route_project(b2).x
	var total: float = layout.route_cum[layout.route_cum.size() - 1]
	var spot := Vector2.INF
	for k in [100.0, 140.0, 70.0, 175.0, 50.0]:
		var s: float = sb + k
		if s > total - 25.0:
			continue
		var q := layout.route_point(s) + HoleLayout.right_of(layout.route_dir(s)) * rng.randf_range(-9.0, 9.0)
		if layout.fairway_sdf(q) > -2.5 or layout.green_sdf(q) < 10.0 or layout.bunker_sdf(q) < 3.0:
			continue
		if layout.pond_count > 0 and layout.pond_sdf(q) < 4.0:
			continue
		if q.distance_to(b2) < 45.0 or q.distance_to(c2) < 40.0:
			continue
		# Round 92: not put down in plain view near the camera (they
		# appeared out of nowhere 75 m in front of it).
		if q.distance_to(c2) < 110.0 and _in_clear_view(q):
			continue
		spot = q
		break
	if spot == Vector2.INF:
		_gb_t = 20.0
		return
	_gb_c = _g3(spot)
	for i in _gbirds.size():
		var g: Dictionary = _gbirds[i]
		var q := spot + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.3, 2.6)
		g["p"] = Vector3(q.x, _gy(q.x, q.y) + 0.035 * _bird_scale, q.y)
		g["yaw"] = rng.randf() * TAU
		g["t"] = 0.0
		_gb_mm.set_instance_custom_data(i, Color(g["ph"], 0.0, 0.0, 1.0))
		_gb_mm.set_instance_transform(i, _bird_xf(g["p"], Vector3(sin(g["yaw"]), 0, cos(g["yaw"])), 0.0, 0.0))
	_gb_state = 1
	_gb_mmi.visible = true


## Up they go: away from whatever came close.
func _flush_birds(from: Vector2) -> void:
	var c2 := Vector2(_gb_c.x, _gb_c.z)
	var away := (c2 - from)
	away = away.normalized() if away.length() > 0.1 else Vector2.from_angle(rng.randf() * TAU)
	# Round 92: away down the open fairway (up or down the hole), not
	# straight off its side into the trees.
	var ax := layout.route_dir(layout.route_project(c2).x)
	if ax.dot(away) < 0.0:
		ax = -ax
	away = (ax * 0.8 + away * 0.2).normalized()
	for i in _gbirds.size():
		var g: Dictionary = _gbirds[i]
		var d := away.rotated(rng.randf_range(-0.7, 0.7))
		g["v"] = Vector3(d.x * 3.0, rng.randf_range(2.6, 3.6), d.y * 3.0)
		g["t"] = -rng.randf_range(0.0, 0.35)
	_gb_state = 2
	_gb_t = 0.0
	_sfx_event("flap", _gb_c, -12.0)


func _update_ground_birds(dt: float) -> void:
	if _gb_state == 1:
		var c2 := Vector2(_gb_c.x, _gb_c.z)
		var b := _live_ball()
		if b != Vector3.INF and b.distance_to(_gb_c) < FLUSH_R:
			_flush_birds(Vector2(b.x, b.z))
			return
		var cam2 := Vector2(_cam_pos.x, _cam_pos.z)
		if cam2.distance_to(c2) < 9.0:
			_flush_birds(cam2)
			return
		var gp := _golfer_xz()
		if gp != Vector2.INF and gp.distance_to(c2) < 14.0:
			_flush_birds(gp)
			return
		if _player_cart:
			var po := _player_cart.xf.origin
			if Vector2(po.x, po.z).distance_to(c2) < 18.0:
				_flush_birds(Vector2(po.x, po.z))
		return
	# Flying off: a steep start, then away and up, out of sight.
	_gb_t += dt
	for i in _gbirds.size():
		var g: Dictionary = _gbirds[i]
		g["t"] = float(g["t"]) + dt
		if float(g["t"]) < 0.0:
			continue
		var v: Vector3 = g["v"]
		var hz := Vector2(v.x, v.z)
		hz = hz.normalized() * move_toward(hz.length(), 10.5, dt * 5.0)
		# Round 92: climb harder for rising ground or a tree ahead (they
		# flew into the hillside and through crowns). Trees are looked
		# for a few times a second, the ground every frame.
		var bp: Vector3 = g["p"]
		var ahead := bp + Vector3(hz.x, 0.0, hz.y) * 1.6
		var up := 1.1
		if ahead.y < _gy(ahead.x, ahead.z) + 8.0:
			up = 4.5
		g["chk"] = float(g.get("chk", 0.0)) - dt
		if float(g["chk"]) <= 0.0:
			g["chk"] = 0.25
			g["climb"] = _tree_ahead(ahead)
		if g.get("climb", false):
			up = 5.0
		v = Vector3(hz.x, move_toward(v.y, up, dt * (6.0 if up > 1.1 else 1.4)), hz.y)
		g["v"] = v
		g["p"] = (g["p"] as Vector3) + v * dt
		_gb_mm.set_instance_custom_data(i, Color(g["ph"], 1.0, 1.0, 0.0))
		_gb_mm.set_instance_transform(i, _bird_xf(g["p"], v, 0.0, 3.0))
	if _gb_t > 12.0:
		_gb_state = 0
		_gb_mmi.visible = false
		_gb_t = rng.randf_range(35.0, 80.0)


## Round 92: a tree's crown at (or just below) p, for the birds flying off.
func _tree_ahead(p: Vector3) -> bool:
	for e in _trees_near(Vector2(p.x, p.z), 14.0):
		if e.get("hidden", false):
			continue
		var top: float = float(e["y"]) + float(e["h"]) + 3.0
		if p.y < top and Vector2(e["x"], e["z"]).distance_to(Vector2(p.x, p.z)) < float(e["r"]) + 3.0:
			return true
	return false


# --- every frame and twice a second -----------------------------------------

func _update_day(dt: float, cam: Camera3D, cfwd: Vector3) -> void:
	if cam:
		var vh := maxf(get_viewport().get_visible_rect().size.y, 1.0)
		_px = 2.0 * tan(deg_to_rad(cam.fov * 0.5)) / vh
	_update_balls(dt)
	if not _rakers.is_empty():
		_place_rakes()
	if _flock_mm:
		if _flock_on:
			_update_flock(dt)
		else:
			_flock_wait -= dt
			if _flock_wait <= 0.0:
				var f2 := Vector2(cfwd.x, cfwd.z)
				_spawn_flock(_cam_pos, f2.normalized() if f2.length() > 0.01 else Vector2(0, 1))
	if _gb_mm and _gb_state != 0:
		_update_ground_birds(dt)


func _slow_day() -> void:
	_slow_marshal()
	if _gb_mm and _gb_state == 0:
		_gb_t -= 0.5
		if _gb_t <= 0.0 and not _ball_flying():
			_place_ground_birds()
