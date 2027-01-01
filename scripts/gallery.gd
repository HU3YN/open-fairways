class_name Gallery
extends Node3D
## Tournament atmosphere for one hole: spectators lining both sides of the
## hole behind gallery ropes (deepest around the tee, the landing area and the
## green), grandstands by the green, a TV camera tower and a leaderboard, and
## a "following gallery" that walks along the ropes to wherever the player's
## ball is.
##
## Usage (once per hole, after the HoleWorld is built):
##     var g := Gallery.new()
##     add_child(g)
##     g.setup(world, quality, sfx, 1.0)
##     g.on_new_shot(ball_pos, golfer_pos, pin_pos)   # before every shot
##     g.set_focus(ball_pos)                          # every frame / while the ball flies
##     g.react("great")                               # after a shot
##
## How it stays cheap
## ------------------
## People are not nodes. Each kind of person (see tools/blender_crowd.py) is
## one mesh drawn many times with a MultiMesh, and all motion (looking,
## clapping, cheering, walking legs) is done in shaders/crowd.gdshader. The
## crowd is cut into 48 m squares; each square has a near, a middle and a far
## version of every mesh, and Godot's visibility ranges pick one by distance.
## A reaction is just a few shader settings (what, where, when): each person
## works out from their own distance when to start, so it ripples outward.
##
## Where people may stand
## ----------------------
## Two rope lines run from beside the tee, along both sides of the hole and
## around the green, meeting behind it. Each line keeps a safe distance from
## the fairway, tee, green, bunkers and water (using the hole's own shape
## functions), so the crowd is never in the ball's likely path. People stand
## in rows behind the rope; the rows nearest the rope are left free for the
## following gallery. Spots on sand, water, tees, greens or steep ground, and
## spots near tree trunks, are skipped.

const CROWD_GLB := "res://assets/crowd.glb"
const PROPS_GLB := "res://assets/gallery_props.glb"
const STANDING := ["ManCapShorts", "ManVisorTrousers", "ManBareTrousers", "WomanVisorSkirt", "WomanSunhatTrousers", "ManBucketShorts"]
const STANDING_WEIGHT := [1.2, 1.0, 0.8, 0.9, 0.8, 0.7]
const FEMALE := [false, false, false, true, true, false]
const SEATED := ["SeatManCap", "SeatWomanSunhat", "SeatManBare"]
const LODS := ["_hi", "_mid", "_far"]
const SEAT_DROP := 0.87

## Spectators per quality (Balanced, High, Ultra) at density 1.
const COUNTS := [330, 900, 1600]
const FOLLOWERS := [24, 40, 60]
## Grandstand numbers, as modelled in tools/blender_crowd.py.
const BAY_W := 4.0
const ROWS := 8
const RISE := 0.45
const TREAD := 0.85
const DECK0 := 0.45
const BOARD_W := 6.0
const BOARD_H := 3.2
const BOARD_Y := 1.3
## Crowd squares and level-of-detail distances [near end, middle end, far end].
const CELL := 48.0
const LOD_RANGES := [[28.0, 95.0, 330.0], [40.0, 135.0, 460.0], [55.0, 175.0, 620.0]]
## Rows behind the rope: the following gallery uses FRONT_MIN..FRONT_MAX,
## everyone else stands from STATIC_MIN back.
const FRONT_MIN := 0.55
const FRONT_MAX := 1.7
const STATIC_MIN := 2.0
const ROW_GAP := 0.78
const ROPE_H := 0.86

## Shirt, trouser, hat, skin and hair colours (sRGB). Original mixes, no
## team or brand colours.
const SHIRT_PAL := [Color(0.95, 0.95, 0.93), Color(0.12, 0.17, 0.35), Color(0.45, 0.68, 0.88), Color(0.78, 0.15, 0.16),
	Color(0.93, 0.55, 0.68), Color(0.55, 0.78, 0.3), Color(0.95, 0.83, 0.3), Color(0.1, 0.1, 0.11),
	Color(0.55, 0.56, 0.58), Color(0.95, 0.5, 0.18), Color(0.12, 0.52, 0.52), Color(0.68, 0.6, 0.85),
	Color(0.15, 0.48, 0.25), Color(0.45, 0.12, 0.18), Color(0.98, 0.78, 0.8), Color(0.85, 0.78, 0.62)]
const PANTS_PAL := [Color(0.72, 0.64, 0.48), Color(0.13, 0.16, 0.28), Color(0.92, 0.91, 0.88), Color(0.42, 0.43, 0.45),
	Color(0.08, 0.08, 0.09), Color(0.38, 0.4, 0.28), Color(0.8, 0.76, 0.68), Color(0.25, 0.33, 0.48)]
const HAT_PAL := [Color(0.95, 0.95, 0.93), Color(0.12, 0.16, 0.3), Color(0.08, 0.08, 0.09), Color(0.75, 0.14, 0.15),
	Color(0.78, 0.7, 0.52), Color(0.5, 0.7, 0.88), Color(0.92, 0.6, 0.7), Color(0.86, 0.78, 0.55),
	Color(0.5, 0.5, 0.52), Color(0.16, 0.42, 0.24), Color(0.95, 0.95, 0.93), Color(0.12, 0.16, 0.3),
	Color(0.9, 0.82, 0.6), Color(0.95, 0.95, 0.93), Color(0.3, 0.3, 0.32), Color(0.86, 0.8, 0.62)]
const SKIN_PAL := [Color(0.94, 0.78, 0.66), Color(0.87, 0.68, 0.54), Color(0.76, 0.56, 0.42), Color(0.6, 0.42, 0.3),
	Color(0.44, 0.3, 0.21), Color(0.3, 0.2, 0.14)]
const HAIR_PAL := [Color(0.05, 0.04, 0.035), Color(0.17, 0.11, 0.07), Color(0.33, 0.22, 0.13), Color(0.72, 0.58, 0.36),
	Color(0.6, 0.6, 0.58), Color(0.42, 0.18, 0.09)]
## Round 8: what people hold (share of each group, then beer / water /
## hot dog weights), people walking between holes behind the crowd, and the
## marshals with QUIET signs.
const HOLD_SHARE_STATIC := 0.22
const HOLD_SHARE_FOLLOW := 0.3
const HOLD_SHARE_PASSER := 0.45
const HOLD_WEIGHTS := [0.42, 0.3, 0.28]
const PASSERS := [6, 12, 18]
const MARSHALS := [2, 4, 4]
## The marshal's arm poses, copied from shaders/crowd.gdshader (degrees:
## forward raise, sideways raise, elbow bend, forearm turn-in).
const P_SIGN_DOWN := Vector4(6.0, 8.0, 70.0, 0.0)
const P_SIGN_UP := Vector4(112.0, 10.0, 14.0, 0.0)
const SHOULDER_R := Vector3(-0.175, 1.43, -0.01)
const ELBOW_R := Vector3(-0.215, 1.15, -0.02)
const HAND_R := Vector3(-0.212, 0.845, 0.0)
const ITEM_UV := Vector2(0.06, 1.0 - 5.5 / 16.0)   # region 0, part 5 (right forearm)

## Made-up names for the leaderboard until the game sets its own.
const BOARD_NAMES := ["MARLOWE", "OKAFOR", "LINDQVIST", "TANAKA", "REYES", "DUBOIS"]

static var _meshes := {}
static var _shader: Shader
static var _shader_hq: Shader   # round 107: High/Ultra (GolferModel.faces_hq)

var world: HoleWorld
var layout: HoleLayout
var terrain: Terrain
var sfx: Sfx
var quality := 1
var density := 1.0
var rng := RandomNumberGenerator.new()

var mat_stand: ShaderMaterial
var mat_seat: ShaderMaterial
var mat_item: ShaderMaterial
static var _item_meshes: Array = []   # [beer, water, hot dog], skinned to the right forearm
var _mats: Array[ShaderMaterial] = []
var _now := 0.0
var _focus := Vector3.ZERO
var _focus_target := Vector3.ZERO
var _focus_init := false
var _focus_lag := Vector3.ZERO   # round 79: eased more slowly, for slow heads
var _last_ball := Vector3.ZERO

## Rope lines: each is {"p": PackedVector2Array, "n": PackedVector2Array
## (outward, away from the hole), "u": PackedFloat32Array (distance along)}.
var lines: Array = []
## Keep-out rectangles for stands, tower and board: [centre Vector2, half size Vector2, angle].
var _blocks: Array = []
var _trunk_cells := {}
var _stand_taken := {}   # Round 12: 1 m cells -> standing spectators' spots

## Static crowd, by square: key -> {"mms": [MultiMesh per level], "xf": Array[Transform3D]}
## per (square, variant) group.
var _groups: Array = []
var _hidden: Array = []   # [group, index] pairs currently hidden around the golfer

## The following gallery.
var _followers: Array = []
var _fol_mms: Array = []          # MultiMesh per standing variant
var _fol_index: Array = []        # follower -> [variant, index in that MultiMesh]

## Round 8: marshals ([{"xf", "sign"}]) and their QUIET signs.
var _marshal_mm: MultiMesh
var _marshals: Array = []
var _quiet := false
var _sign_up := 0.0
var _quiet_delay := 0.0
var _last_golfer := Vector3.ZERO
## Round 8: for each rope line, how far behind the rope people can walk
## between holes, every 3 m along it (-1 where there is no way through).
var _back_d: Array = []

var board: Node3D            # the leaderboard (null if there was no room)
var board_labels: Array[Label3D] = []
var stats := {}


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func setup(p_world: HoleWorld, p_quality: int, p_sfx: Sfx, p_density: float) -> void:
	var t0 := Time.get_ticks_usec()
	world = p_world
	layout = world.layout
	terrain = world.terrain
	sfx = p_sfx
	quality = clampi(p_quality, 0, 2)
	density = clampf(p_density, 0.0, 1.0)
	rng.seed = layout.rng.seed + 4242
	if density <= 0.0:
		return
	_load()
	_make_materials()
	_index_trunks()
	_build_lines()
	var t_lines := Time.get_ticks_usec()
	var seated := _build_structures()
	_build_ropes()
	var standing := _place_standing(int(COUNTS[quality] * density) - seated.size() - int(FOLLOWERS[quality] * density))
	_build_static(standing, seated)
	_build_followers(int(FOLLOWERS[quality] * density))
	_build_back_paths()
	_build_passers(int(PASSERS[quality] * density))
	_build_marshals(MARSHALS[quality])
	var tee3 := _ground3(layout.tee_pos)
	_focus = tee3
	_focus_target = tee3
	_focus_lag = tee3
	_set_all("focus", _focus)
	_set_all("focus_lag", _focus_lag)
	if sfx:
		sfx.set_crowd_ambience(density)
		sfx.set_meta("crowd_owner", get_instance_id())
	stats = {"standing": standing.size(), "seated": seated.size(), "followers": _followers.size(),
		"groups": _groups.size(), "ms_lines": (t_lines - t0) / 1000.0, "ms_total": (Time.get_ticks_usec() - t0) / 1000.0}


## A new shot is about to be played from ball_pos. The following gallery
## walks to the rope near the ball, and anyone standing where the golfer,
## the swing or the camera need to be steps aside (is hidden).
func on_new_shot(ball_pos: Vector3, golfer_pos: Vector3, pin_pos: Vector3) -> void:
	if lines.is_empty():
		return
	_last_ball = ball_pos
	_clear_around(ball_pos, golfer_pos, pin_pos)
	var b2 := Vector2(ball_pos.x, ball_pos.z)
	var g2 := Vector2(golfer_pos.x, golfer_pos.z)
	_last_golfer = golfer_pos
	_place_marshals(ball_pos, golfer_pos, pin_pos)
	var by_line := [[], []]
	for f in _followers:
		if f.get("passer", false):
			continue
		by_line[f["line"]].append(f)
	# Round 69: spots already given to the other line's followers (the two
	# lines run close together behind the tee).
	var claimed := {}
	for li in 2:
		var group: Array = by_line[li]
		if group.is_empty():
			continue
		var ub := _project(li, b2)
		var L: Dictionary = lines[li]
		var umax: float = L["u"][L["u"].size() - 1]
		# Gather a little behind the ball (toward the tee), spread along the rope.
		var centre := clampf(ub - 4.0, 8.0, umax - 8.0)
		var spread := 9.0 + group.size() * 0.35
		var slots := []
		var tries := 0
		while slots.size() < group.size() and tries < group.size() * 12:
			tries += 1
			var u := centre + rng.randf_range(-spread, spread)
			var d := rng.randf_range(FRONT_MIN, FRONT_MAX)
			if u < 2.0 or u > umax - 2.0:
				continue
			var p := _line_pos(li, u, d)
			if p.distance_to(b2) < 5.0 or p.distance_to(g2) < 5.0 or not _spot_ok(p, 0.6) or _crowded(_stand_taken, p, 0.58) or _crowded(claimed, p, 0.6):
				continue
			var close := false
			for s in slots:
				if absf(float(s[0]) - u) < 0.7 and absf(float(s[1]) - d) < 0.55:
					close = true
					break
			if not close:
				slots.append([u, d])
				var cell := Vector2i(floori(p.x), floori(p.y))
				if not claimed.has(cell):
					claimed[cell] = []
				claimed[cell].append(p)
		slots.sort_custom(func(a, b): return a[0] < b[0])
		group.sort_custom(func(a, b): return a["u"] < b["u"])
		for i in group.size():
			var f: Dictionary = group[i]
			if i >= slots.size():
				f["target"] = f["u"]
				# Round 69: no spot left for this one; if someone else was
				# just sent to where it stands, it moves off somewhere free.
				if _crowded(claimed, _line_pos(li, f["u"], f["d"]), 0.6):
					_wander(f)
				continue
			var ut: float = slots[i][0]
			f["target"] = ut
			# Round 69: step across to the new distance from the rope while
			# walking (setting it outright made them jump sideways).
			f["d_to"] = slots[i][1]
			# Far away: arrive walking from a little way back along the rope
			# (the jump happens while the camera is following the ball).
			# Round 13: pick a starting point the camera can't see, so
			# nobody appears out of thin air.
			if absf(ut - f["u"]) > 30.0:
				var back := -1.0 if ut > f["u"] else 1.0
				var start := clampf(ut + back * 30.0, 0.0, umax)
				for k in [rng.randf_range(5.0, 8.0), rng.randf_range(9.0, 13.0), 16.0, 22.0]:
					var uk := clampf(ut + back * float(k), 0.0, umax)
					if not _in_view(_line_pos(li, uk, f["d"])):
						start = uk
						break
				f["u"] = start
				f["d"] = f["d_to"]
			f["speed"] = rng.randf_range(1.35, 1.75)
			f["walking"] = absf(ut - f["u"]) > 0.3 or absf(float(f["d_to"]) - float(f["d"])) > 0.05
			f["face_to"] = golfer_pos
			_update_follower(f, 0.0)


## Round 13: hold still while the player lines up and hits. Walkers slow to
## a stop over a few tenths of a second and carry on after the strike.
var _still := false
var _move_k := 1.0
var _shuffle_now := 0.0


func set_still(on: bool) -> void:
	_still = on


## True when the point can be seen by the camera now (for arrivals that
## should happen out of sight).
func _in_view(p: Vector2) -> bool:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		return false
	var g := _ground3(p)
	return cam.is_position_in_frustum(g + Vector3(0, 0.1, 0)) or cam.is_position_in_frustum(g + Vector3(0, 1.7, 0))


## Where the crowd should look (the golfer, or the ball in flight).
func set_focus(p: Vector3) -> void:
	_focus_target = p
	if not _focus_init:
		_focus = p
		_focus_lag = p
		_focus_init = true


## Round 113: the hush while a putt or chip tracks at the hole, 0 (none) to 1.
## People near the green lean in; some bring their hands up to their chin,
## others clasp them. It is eased here and only passed to the shaders while
## it changes, so a still crowd costs nothing.
var _tension := 0.0
var _tension_to := 0.0


func set_tension(k: float, at := Vector3.INF) -> void:
	_tension_to = clampf(k, 0.0, 1.0)
	if at != Vector3.INF and _mats.size() > 0:
		_set_all("tension_origin", at)


## A crowd reaction that ripples out through nearby spectators, with sound.
## kinds: tee_off, good, great, miss, water, near_miss, holed, birdie, eagle,
## par, bogey.
func react(kind: String) -> void:
	# [cheer share, clap share, groan share, hands-to-face share], duration,
	# radius, energy, sound intensity
	var table := {
		"tee_off": [Vector4(0.0, 0.55, 0.0, 0.0), 3.0, 110.0, 0.8, 0.6],
		"good": [Vector4(0.0, 0.6, 0.0, 0.0), 3.5, 170.0, 0.9, 0.8],
		"great": [Vector4(0.3, 0.62, 0.0, 0.0), 4.8, 280.0, 1.0, 1.0],
		"miss": [Vector4(0.0, 0.0, 0.3, 0.12), 2.6, 130.0, 0.8, 0.7],
		"water": [Vector4(0.0, 0.0, 0.55, 0.25), 3.2, 220.0, 1.0, 1.0],
		"near_miss": [Vector4(0.0, 0.0, 0.45, 0.4), 3.2, 180.0, 1.0, 1.0],
		"holed": [Vector4(0.45, 0.5, 0.0, 0.0), 5.0, 320.0, 1.1, 1.0],
		"birdie": [Vector4(0.55, 0.43, 0.0, 0.0), 5.5, 420.0, 1.15, 1.0],
		"eagle": [Vector4(0.85, 0.15, 0.0, 0.0), 6.5, 650.0, 1.3, 1.0],
		"par": [Vector4(0.0, 0.75, 0.0, 0.0), 3.5, 300.0, 0.9, 0.8],
		# Round 113: scaled to the moment.
		"green": [Vector4(0.0, 0.55, 0.0, 0.0), 3.5, 180.0, 0.85, 0.8],
		"par_save": [Vector4(0.2, 0.75, 0.0, 0.0), 4.5, 320.0, 1.05, 0.9],
		"birdie_big": [Vector4(0.75, 0.25, 0.0, 0.0), 7.0, 560.0, 1.3, 1.0],
		"bogey": [Vector4(0.0, 0.35, 0.0, 0.0), 2.6, 200.0, 0.6, 0.5],
	}
	if not table.has(kind):
		return
	_tension_to = 0.0     # round 113: the reaction takes over from the hush
	var e: Array = table[kind]
	if _mats.size() > 0:
		var origin := _focus_target if _focus_init else _last_ball
		_set_all("react_mix", e[0])
		_set_all("react_origin", origin)
		_set_all("react_time", _now)
		_set_all("react_dur", e[1])
		_set_all("react_radius", e[2])
		_set_all("react_energy", e[3])
	if sfx and density > 0.0:
		sfx.crowd_react(kind, float(e[4]) * lerpf(0.5, 1.0, density))


## Optional: what the leaderboard by the green shows. rows: up to 6 arrays of
## [position, name, score], e.g. [["1", "YOU", "-4"], ["T2", "OKAFOR", "-3"]].
func set_leaderboard(rows: Array, title := "LEADERS") -> void:
	if board_labels.is_empty():
		return
	board_labels[0].text = title
	for i in 6:
		var r: Array = rows[i] if i < rows.size() else ["", "", ""]
		board_labels[2 + i * 3].text = str(r[0])
		board_labels[3 + i * 3].text = str(r[1])
		board_labels[4 + i * 3].text = str(r[2])


func _process(dt: float) -> void:
	if _mats.is_empty():
		return
	_now += dt
	_focus = _focus.lerp(_focus_target, 1.0 - exp(-dt * 5.0))
	_focus_lag = _focus_lag.lerp(_focus_target, 1.0 - exp(-dt * 1.7))
	_set_all("now", _now)
	_set_all("focus", _focus)
	_set_all("focus_lag", _focus_lag)
	_move_k = move_toward(_move_k, 0.0 if _still else 1.0, dt * 3.0)
	_shuffle_now += dt * _move_k
	_set_all("shuffle_now", _shuffle_now)
	_set_all("move_k", _move_k)
	if _tension != _tension_to:
		# In quickly as the ball closes in, out as fast as a reaction starts.
		_tension = move_toward(_tension, _tension_to, dt * (2.5 if _tension_to > _tension else 4.0))
		_set_all("tension", _tension)
	for f in _followers:
		if f.get("passer", false):
			_update_passer(f, dt)
			continue
		if not f["walking"] and not _still:
			f["idle_t"] = float(f["idle_t"]) - dt
			if f["idle_t"] <= 0.0:
				_wander(f)
		if f["walking"] or f["blend"] > 0.0:
			_update_follower(f, dt)
	_update_signs(dt)


func _exit_tree() -> void:
	if sfx and is_instance_valid(sfx) and sfx.get_meta("crowd_owner", 0) == get_instance_id():
		sfx.set_crowd_ambience(0.0)
		sfx.remove_meta("crowd_owner")


# ---------------------------------------------------------------------------
# Assets and materials
# ---------------------------------------------------------------------------

static func _load() -> void:
	if not _meshes.is_empty():
		return
	for path in [CROWD_GLB, PROPS_GLB]:
		var ps: PackedScene = load(path)
		if ps == null:
			push_error("Gallery: cannot load " + path)
			continue
		var scene: Node = ps.instantiate()
		for c in scene.find_children("*", "MeshInstance3D", true, false):
			_meshes[str(c.name)] = (c as MeshInstance3D).mesh
		scene.free()
	_shader = load("res://shaders/crowd.gdshader")


## A mesh from the gallery assets by its Blender object name.
static func mesh(name: String) -> Mesh:
	_load()
	return _meshes.get(name)


func _make_materials() -> void:
	var sh := _shader
	if GolferModel.faces_hq(quality):
		# Round 107: the same shader with skin scattering and wet eyes.
		if _shader_hq == null:
			_shader_hq = Shader.new()
			_shader_hq.code = GolferModel.hq_code(_shader.code)
		sh = _shader_hq
	mat_stand = ShaderMaterial.new()
	mat_stand.shader = sh
	mat_seat = ShaderMaterial.new()
	mat_seat.shader = sh
	mat_seat.set_shader_parameter("body_drop", SEAT_DROP)
	mat_seat.set_shader_parameter("body_turn_max", 0.3)
	mat_item = ShaderMaterial.new()
	mat_item.shader = sh
	mat_item.set_shader_parameter("item_mode", 1.0)
	for m in [mat_stand, mat_item]:
		m.set_shader_parameter("shuffle", 1.0)
	_mats = [mat_stand, mat_seat, mat_item]
	var pals := {"shirt_pal": SHIRT_PAL, "pants_pal": PANTS_PAL, "hat_pal": HAT_PAL, "skin_pal": SKIN_PAL, "hair_pal": HAIR_PAL}
	for k in pals:
		var arr := PackedVector3Array()
		for c in pals[k]:
			var l: Color = Perf.palette_color(c)
			arr.append(Vector3(l.r, l.g, l.b))
		_set_all(k, arr)


func _set_all(param: String, v: Variant) -> void:
	for m in _mats:
		m.set_shader_parameter(param, v)


## Per-person data for the shader: outfit palette numbers and a random seed.
func _outfit(female: bool, hold_share := 0.0) -> Color:
	var shirt := rng.randi_range(0, 15)
	var pants := rng.randi_range(0, 7)
	if rng.randf() < 0.45:
		pants = [0, 1, 3, 6][rng.randi_range(0, 3)]   # khaki, navy, grey, stone are most common
	var hat := rng.randi_range(0, 15)
	var skin := rng.randi_range(0, 5)
	var hair := rng.randi_range(0, 5)
	if female and rng.randf() < 0.4:
		hair = 3
	var hold := 0
	if rng.randf() < hold_share:
		var r := rng.randf()
		hold = 1 if r < HOLD_WEIGHTS[0] else (2 if r < HOLD_WEIGHTS[0] + HOLD_WEIGHTS[1] else 3)
	return Color(shirt + 32 * pants + 256 * hold, hat + 32 * skin + 256 * hair, rng.randf(), 0.0)


## What a person's custom data says they hold (0 nothing, 1 beer, 2 water,
## 3 hot dog, 4 QUIET sign).
static func held(custom: Color) -> int:
	return int(floor(custom.r / 256.0)) % 8


# ---------------------------------------------------------------------------
# Rope lines
# ---------------------------------------------------------------------------

## Route point that keeps going straight past either end of the route.
func _route_pt(s: float) -> Vector2:
	var total := layout.route_cum[layout.route_cum.size() - 1]
	if s < 0.0:
		return layout.route[0] + layout.route_dir(0.0) * s
	if s > total:
		return layout.route[layout.route.size() - 1] + layout.route_dir(total) * (s - total)
	return layout.route_point(s)


## True where a rope (and the crowd behind it) can go.
func _rope_clear(p: Vector2, green_m: float) -> bool:
	if layout.fairway_sdf(p) < 7.0:
		return false
	if layout.tee_sdf(p) < 4.5:
		return false
	if layout.green_sdf(p) < green_m:
		return false
	if layout.bunker_sdf(p) < 3.5:
		return false
	if layout.pond_count > 0 and layout.pond_sdf(p) < 4.0:
		return false
	if layout.has_sea and layout.sea_sdf(p) > -8.0:
		return false
	return true


func _build_lines() -> void:
	var L := layout.length_m
	var total := layout.route_cum[layout.route_cum.size() - 1]
	var gd := layout.green_dir
	# How far the green reaches back toward the tee along the route.
	var front := 0.0
	while front < 40.0 and layout.green_sdf(layout.green_c - gd * front) < 0.0:
		front += 1.0
	var s_end := total - front - 6.0
	var step := 3.0
	for side: float in [-1.0, 1.0]:
		# 1. Along the hole: distance from the centre line at each station.
		var ss := PackedFloat32Array()
		var offs := PackedFloat32Array()
		var s := -20.0
		while s <= s_end:
			var c := _route_pt(s)
			var r := HoleLayout.right_of(layout.route_dir(clampf(s, 0.0, total))) * side
			var min_lat := lerpf(11.0, layout.hw + 6.0, smoothstep(10.0, 45.0, s))
			var off := min_lat
			while off < layout.oob - 3.0 and not _rope_clear(c + r * off, 10.0):
				off += 1.5
			ss.append(s)
			offs.append(off)
			s += step
		# Smooth: widen around bulges first (running max), then average.
		var n := offs.size()
		var mx := PackedFloat32Array()
		mx.resize(n)
		for i in n:
			var m := 0.0
			for j in range(maxi(i - 5, 0), mini(i + 6, n)):
				m = maxf(m, offs[j])
			mx[i] = m
		var pts := PackedVector2Array()
		for i in n:
			var a := 0.0
			var cnt := 0
			for j in range(maxi(i - 4, 0), mini(i + 5, n)):
				a += mx[j]
				cnt += 1
			var o := a / cnt
			var si := ss[i]
			var r := HoleLayout.right_of(layout.route_dir(clampf(si, 0.0, total))) * side
			pts.append(_route_pt(si) + r * o)
		# 2. Around the green, from the side round to the back.
		var rr := HoleLayout.right_of(gd) * side
		var last_s := layout.route_project(pts[pts.size() - 1]).x
		var ring := PackedVector2Array()
		var ring_r := PackedFloat32Array()
		var a := -60.0
		while a <= 90.0:
			var dir := (rr * cos(deg_to_rad(a)) + gd * sin(deg_to_rad(a))).normalized()
			var rad := 10.0
			while rad < 70.0 and not _rope_clear(layout.green_c + dir * rad, 10.5):
				rad += 1.0
			ring.append(dir)
			ring_r.append(rad)
			a += 7.5
		# Smooth the ring radius too.
		var rn := ring.size()
		for i in rn:
			var m := 0.0
			for j in range(maxi(i - 2, 0), mini(i + 3, rn)):
				m = maxf(m, ring_r[j])
			var p := layout.green_c + ring[i] * m
			if layout.route_project(p).x > last_s + 2.0 or i == rn - 1:
				pts.append(p)
		# 3. Drop points that double back (inside of doglegs), round the
		# corners off, then make sure every point is still clear.
		var clean := PackedVector2Array([pts[0]])
		for i in range(1, pts.size()):
			var prev := clean[clean.size() - 1]
			var d := pts[i] - prev
			if d.length() < 1.0:
				continue
			if clean.size() > 1:
				var pd := prev - clean[clean.size() - 2]
				if pd.dot(d) < 0.0:
					continue
			clean.append(pts[i])
		for it in 3:
			clean = _chaikin(clean)
		var line := _finish_line(clean, side)
		lines.append(line)


static func _chaikin(p: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([p[0]])
	for i in p.size() - 1:
		out.append(p[i].lerp(p[i + 1], 0.25))
		out.append(p[i].lerp(p[i + 1], 0.75))
	out.append(p[p.size() - 1])
	return out


## Resample a line every metre, work out outward normals and distances,
## and push any point that ended up too close to something back out.
func _finish_line(p: PackedVector2Array, side: float) -> Dictionary:
	var res := PackedVector2Array([p[0]])
	var acc := 0.0
	for i in p.size() - 1:
		var a := p[i]
		var b := p[i + 1]
		var seg := a.distance_to(b)
		var t := 1.0 - acc
		while t <= seg:
			res.append(a.lerp(b, t / seg))
			t += 1.0
		acc = seg - (t - 1.0)
	var nrm := PackedVector2Array()
	var m := res.size()
	for i in m:
		var tdir := (res[mini(i + 1, m - 1)] - res[maxi(i - 1, 0)]).normalized()
		nrm.append(HoleLayout.right_of(tdir) * side)
	for i in m:
		var k := 0
		while k < 12 and not _rope_clear(res[i], 9.5):
			res[i] += nrm[i] * 1.0
			k += 1
	var u := PackedFloat32Array([0.0])
	for i in range(1, m):
		u.append(u[i - 1] + res[i].distance_to(res[i - 1]))
	return {"p": res, "n": nrm, "u": u, "side": side}


## Point on line li at distance u along it, d metres behind the rope.
func _line_pos(li: int, u: float, d: float) -> Vector2:
	var L: Dictionary = lines[li]
	var P: PackedVector2Array = L["p"]
	var N: PackedVector2Array = L["n"]
	var U: PackedFloat32Array = L["u"]
	var i := clampi(U.bsearch(u) - 1, 0, P.size() - 2)
	var t := clampf((u - U[i]) / maxf(U[i + 1] - U[i], 0.001), 0.0, 1.0)
	return P[i].lerp(P[i + 1], t) + N[i].lerp(N[i + 1], t).normalized() * d


func _line_dir(li: int, u: float) -> Vector2:
	return (_line_pos(li, u + 0.5, 0.0) - _line_pos(li, u - 0.5, 0.0)).normalized()


## Distance along line li of the point nearest to p.
func _project(li: int, p: Vector2) -> float:
	var L: Dictionary = lines[li]
	var P: PackedVector2Array = L["p"]
	var best := 1e18
	var bi := 0
	for i in P.size():
		var d := P[i].distance_squared_to(p)
		if d < best:
			best = d
			bi = i
	return L["u"][bi]


# ---------------------------------------------------------------------------
# Spot checks
# ---------------------------------------------------------------------------

func _index_trunks() -> void:
	_trunk_cells.clear()
	for t in world.trunks:
		var k := Vector2i(floori(t.x / 4.0), floori(t.z / 4.0))
		if not _trunk_cells.has(k):
			_trunk_cells[k] = []
		_trunk_cells[k].append(Vector3(t.x, t.z, t.w))


func _near_trunk(p: Vector2, r: float) -> bool:
	var kx := floori(p.x / 4.0)
	var kz := floori(p.y / 4.0)
	for i in range(kx - 1, kx + 2):
		for j in range(kz - 1, kz + 2):
			var k := Vector2i(i, j)
			if not _trunk_cells.has(k):
				continue
			for t in _trunk_cells[k]:
				var tt: Vector3 = t
				if Vector2(tt.x, tt.y).distance_to(p) < tt.z + r:
					return true
	return false


## p moved out to at least clear from the edge of any trunk it is inside.
const NO_TRUNKS := []   # round 99: one shared empty cell (no new array per look-up)


func _round_trunks(p: Vector2, clear: float) -> Vector2:
	var kx := floori(p.x / 4.0)
	var kz := floori(p.y / 4.0)
	for i in range(kx - 1, kx + 2):
		for j in range(kz - 1, kz + 2):
			for t in _trunk_cells.get(Vector2i(i, j), NO_TRUNKS):
				var tt: Vector3 = t
				var off := p - Vector2(tt.x, tt.y)
				var need := tt.z + clear
				if off.length() < need:
					p = Vector2(tt.x, tt.y) + (off.normalized() if off.length() > 0.001 else Vector2.RIGHT) * need
	return p


func _blocked(p: Vector2, margin: float) -> bool:
	for b in _blocks:
		var q: Vector2 = (p - b[0]).rotated(-float(b[2]))
		var h: Vector2 = b[1]
		if absf(q.x) < h.x + margin and absf(q.y) < h.y + margin:
			return true
	return false


## Can a person stand here?
func _spot_ok(p: Vector2, trunk_r: float) -> bool:
	var s := terrain.surface_cell(p.x, p.y)
	if not (s == HoleLayout.Surf.ROUGH or s == HoleLayout.Surf.WASTE or s == HoleLayout.Surf.OOB):
		return false
	if terrain.normal(p.x, p.y).y < 0.84:
		return false
	if layout.has_sea and terrain.height(p.x, p.y) < 0.4:
		return false
	if layout.pond_count > 0 and layout.pond_sdf(p) < 1.5:
		return false
	if _near_trunk(p, trunk_r):
		return false
	if _blocked(p, 0.6):
		return false
	if _on_path(p):
		return false
	return true


func _ground3(p: Vector2) -> Vector3:
	return Vector3(p.x, terrain.height(p.x, p.y), p.y)


## Basis that turns a model's front (+Z) toward dir (on the ground plane).
static func _face(dir: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(dir.x, dir.y))


# ---------------------------------------------------------------------------
# Grandstands, camera tower, leaderboard
# ---------------------------------------------------------------------------

## Footprint test for a rectangle (centre c, half size h, angle a): clear
## ground, no trees, not too steep. Returns the highest ground, or NAN.
func _footprint(c: Vector2, h: Vector2, a: float, green_m: float) -> float:
	var top := -1e9
	var low := 1e9
	var x := -h.x
	while x <= h.x + 0.01:
		var z := -h.y
		while z <= h.y + 0.01:
			var p := c + Vector2(x, z).rotated(a)
			if not _rope_clear(p, green_m):
				return NAN
			var s := terrain.surface_cell(p.x, p.y)
			if s == HoleLayout.Surf.WATER or s == HoleLayout.Surf.SAND:
				return NAN
			var y := terrain.height(p.x, p.y)
			top = maxf(top, y)
			low = minf(low, y)
			z += 2.0
		x += 2.0
	if top - low > 2.6:
		return NAN
	# Round 12: every trunk is checked against the rectangle. The quick
	# "any trunk near the centre" test only looked about 8 m out, so a wide
	# grandstand could be built around a tree further along it, with the
	# trunk coming up through the seats.
	for k in _trunk_cells:
		for t in _trunk_cells[k]:
			var tt: Vector3 = t
			var q := (Vector2(tt.x, tt.y) - c).rotated(-a)
			if absf(q.x) < h.x + tt.z + 1.5 and absf(q.y) < h.y + tt.z + 1.5:
				return NAN
	# Round 12: and every tree crown. A stand clear of trunks could still be
	# built right under a big tree, with its back rows and the people on
	# them up in the leaves.
	var stand_top := top + ROWS * RISE + 3.0
	for cr: Vector4 in world.crowns:
		var q := (Vector2(cr.x, cr.z) - c).rotated(-a)
		if absf(q.x) < h.x + cr.w and absf(q.y) < h.y + cr.w and cr.y - cr.w < stand_top:
			return NAN
	if _blocked(c, maxf(h.x, h.y) * 0.5):
		return NAN
	return top


## Returns the list of seated spectators [Transform3D, variant, custom].
func _build_structures() -> Array:
	var seated: Array = []
	var gd := layout.green_dir
	var gc := layout.green_c
	var n_stands := 1 if quality == 0 or density < 0.5 else 2
	var bays: int = [3, 4, 5][quality]
	var fill := clampf(density * [0.5, 0.62, 0.8][quality], 0.0, 1.0)
	var width := bays * BAY_W
	var depth := ROWS * TREAD + 0.8
	var placed: Array = []
	# Candidate directions from the green: straight behind first, then the sides.
	var angles := [0.0, 35.0, -35.0, 70.0, -70.0, 100.0, -100.0]
	for ang: float in angles:
		if placed.size() >= n_stands:
			break
		var dir := gd.rotated(deg_to_rad(ang))
		# Edge of the green in that direction.
		var edge := 0.0
		while edge < 40.0 and layout.green_sdf(gc + dir * edge) < 0.0:
			edge += 1.0
		for extra: float in [15.0, 20.0, 26.0]:
			var front := gc + dir * (edge + extra)
			var c := front + dir * (depth * 0.5)
			var a := atan2(dir.x, dir.y)
			var hsz := Vector2(width * 0.5 + 0.6, depth * 0.5)
			# Rectangle angle: local x across the stand, local y along dir.
			var ra := -a
			var ok := true
			for pc in placed:
				if (pc as Vector2).distance_to(c) < width + 6.0:
					ok = false
			if not ok:
				continue
			var top := _footprint(c, hsz, ra, 12.0)
			if is_nan(top):
				continue
			_add_stand(front, -dir, bays, top, fill, seated)
			_blocks.append([c, hsz + Vector2(1.0, 1.0), ra])
			placed.append(c)
			break
	# TV tower: beside the green, looking at it.
	var towers := 1 if quality == 0 else 2
	var tower_spots := [[gc, gd, [55.0, -55.0, 125.0, -125.0], 14.0]]
	if towers > 1 and layout.par >= 4:
		var land := layout.route_point(minf(250.0, layout.length_m * 0.6))
		tower_spots.append([land, layout.route_dir(minf(250.0, layout.length_m * 0.6)), [90.0, -90.0], 9.0])
	for ts in tower_spots:
		var centre: Vector2 = ts[0]
		var axis: Vector2 = ts[1]
		for ang: float in ts[2]:
			var dir := axis.rotated(deg_to_rad(ang))
			var dist := 0.0
			var ok := false
			for k in 30:
				dist = 18.0 + k * 2.0
				var p := centre + dir * dist
				if not is_nan(_footprint(p, Vector2(1.8, 1.8), 0.0, ts[3])):
					ok = true
					break
			if not ok:
				continue
			var p2 := centre + dir * (dist + 2.0)
			var tower := _prop("CamTower")
			tower.transform = Transform3D(_face(-dir), _ground3(p2) + Vector3(0, -0.05, 0))
			add_child(tower)
			_blocks.append([p2, Vector2(2.2, 2.2), 0.0])
			# A camera operator on the platform.
			var op := Transform3D(_face(-dir).scaled(Vector3.ONE * 0.98), tower.transform * Vector3(-0.3, 5.04, -0.2))
			seated.append([op, -1, _outfit(false)])
			break
	_build_board()
	return seated


func _add_stand(front: Vector2, facing: Vector2, bays: int, base_y: float, fill: float, seated: Array) -> void:
	var root := Node3D.new()
	root.name = "Grandstand"
	root.transform = Transform3D(_face(facing), Vector3(front.x, base_y + 0.02, front.y))
	add_child(root)
	for i in bays:
		var b := _prop("StandBay")
		b.position = Vector3((i - (bays - 1) * 0.5) * BAY_W, 0, 0)
		root.add_child(b)
	for sx: float in [-1.0, 1.0]:
		var e := _prop("StandEnd")
		e.position = Vector3(sx * bays * BAY_W * 0.5, 0, 0)
		root.add_child(e)
	var seats_per_bay := 6
	for k in ROWS:
		var yseat := DECK0 + k * RISE + 0.435
		var z := -k * TREAD - 0.60
		for i in bays:
			for j in seats_per_bay:
				if rng.randf() > fill * (1.0 - 0.25 * float(k) / ROWS):
					continue
				var x := (i - (bays - 1) * 0.5) * BAY_W + (j - (seats_per_bay - 1) * 0.5) * 0.6 + rng.randf_range(-0.05, 0.05)
				var local := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.12, 0.12)).scaled(Vector3.ONE * rng.randf_range(0.94, 1.05)), Vector3(x, yseat + 0.01, z))
				var v := rng.randi_range(0, SEATED.size() - 1)
				seated.append([root.transform * local, v, _outfit(v == 1)])


func _build_board() -> void:
	var gd := layout.green_dir
	var gc := layout.green_c
	for ang: float in [-60.0, 60.0, -40.0, 40.0, -80.0, 80.0]:
		# Beside the green, a little in front of it, facing back down the hole.
		var dir := (-gd).rotated(deg_to_rad(ang))
		var edge := 0.0
		while edge < 40.0 and layout.green_sdf(gc + dir * edge) < 0.0:
			edge += 1.0
		for extra: float in [16.0, 22.0, 28.0]:
			var p := gc + dir * (edge + extra)
			var face := (-gd).rotated(deg_to_rad(ang * 0.35))
			var a := atan2(face.x, face.y)
			if is_nan(_footprint(p, Vector2(BOARD_W * 0.5 + 0.5, 1.0), -a, 12.0)):
				continue
			board = _prop("Board")
			board.transform = Transform3D(_face(face), _ground3(p) + Vector3(0, -0.1, 0))
			add_child(board)
			_blocks.append([p, Vector2(BOARD_W * 0.5 + 0.5, 1.2), -a])
			_board_text(board)
			return


func _board_text(board: Node3D) -> void:
	var font: Font = load("res://fonts/BarlowCondensed-Bold.ttf")
	var fz := 0.115
	var top := BOARD_Y + BOARD_H
	var mk := func(txt: String, pos: Vector3, size: int, col: Color, align: int) -> Label3D:
		var l := Label3D.new()
		l.text = txt
		l.font = font
		l.font_size = size
		l.pixel_size = 0.004
		l.modulate = col
		l.outline_size = 0
		l.horizontal_alignment = align
		l.double_sided = false
		l.shaded = true
		l.position = pos
		board.add_child(l)
		board_labels.append(l)
		return l
	var navy := Color(0.06, 0.15, 0.1)
	var white := Color(0.96, 0.96, 0.92)
	var gold := Color(0.98, 0.84, 0.36)
	var red := Color(0.95, 0.35, 0.3)
	mk.call("LEADERS", Vector3(0, top - 0.38, fz), 110, navy, HORIZONTAL_ALIGNMENT_CENTER)
	mk.call("HOLE %d   PAR %d   %d YDS" % [layout.hole_index + 1, layout.par, layout.yards], Vector3(0, top - 0.72, fz), 60, gold, HORIZONTAL_ALIGNMENT_CENTER)
	for i in 6:
		var y := top - 1.05 - i * 0.37
		var score := -6 + i + (1 if i > 2 else 0)
		mk.call(str(i + 1), Vector3(-BOARD_W * 0.5 + 0.35, y, fz), 64, white, HORIZONTAL_ALIGNMENT_LEFT)
		mk.call(BOARD_NAMES[i], Vector3(-BOARD_W * 0.5 + 0.8, y, fz), 64, white, HORIZONTAL_ALIGNMENT_LEFT)
		mk.call(("%d" % score) if score != 0 else "E", Vector3(BOARD_W * 0.5 - 0.35, y, fz), 64, red if score < 0 else white, HORIZONTAL_ALIGNMENT_RIGHT)


## A gallery prop (as modelled, with its Blender materials).
func _prop(name: String) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = _meshes.get(name)
	if quality == 0:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if name != "Stake" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Round 114 (Balanced, Low): stands, camera towers and boards of
		# several parts are drawn as one part from a distance (by size).
		if mi.mesh:
			Perf.add_far_proxy(mi, clampf(mi.mesh.get_aabb().size.length() * 20.0, 60.0, 160.0))
	return mi


# ---------------------------------------------------------------------------
# Ropes and stakes
# ---------------------------------------------------------------------------

func _build_ropes() -> void:
	var stakes: Array[Transform3D] = []
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gap := 4.5
	for li in lines.size():
		var L: Dictionary = lines[li]
		var umax: float = L["u"][L["u"].size() - 1]
		var u := 0.0
		var prev := Vector3.ZERO
		var have_prev := false
		while u <= umax:
			var p := _line_pos(li, u, 0.0)
			var ok := not _near_trunk(p, 0.4) and terrain.surface_cell(p.x, p.y) != HoleLayout.Surf.WATER and not _blocked(p, 0.3)
			var g := _ground3(p)
			if ok:
				stakes.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), g + Vector3(0, -0.03, 0)))
				var top := g + Vector3(0, ROPE_H, 0)
				if have_prev and prev.distance_to(top) < gap * 2.5:
					_rope_span(st, prev, top)
				prev = top
				have_prev = true
			else:
				have_prev = false
			u += gap
	var rope := MeshInstance3D.new()
	rope.name = "Ropes"
	rope.mesh = st.commit()
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.95, 0.88, 0.5)
	rm.roughness = 0.8
	rope.material_override = rm
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rope)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _meshes.get("Stake")
	mm.instance_count = stakes.size()
	for i in stakes.size():
		mm.set_instance_transform(i, stakes[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Stakes"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if quality == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)
	stats["stakes"] = stakes.size()


## A sagging rope between two stake tops: a thin four-sided tube.
func _rope_span(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var segs := 6
	var r := 0.013
	var pts: Array[Vector3] = []
	for i in segs + 1:
		var t := float(i) / segs
		pts.append(a.lerp(b, t) + Vector3(0, -0.07 * 4.0 * t * (1.0 - t), 0))
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	var ring := [up, side, -up, -side]
	for i in segs:
		for k in 4:
			var n0: Vector3 = ring[k]
			var n1: Vector3 = ring[(k + 1) % 4]
			var q := [pts[i] + n0 * r, pts[i] + n1 * r, pts[i + 1] + n1 * r, pts[i + 1] + n0 * r]
			var nn := [n0, n1, n1, n0]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_normal(nn[idx])
				st.add_vertex(q[idx])


# ---------------------------------------------------------------------------
# Standing spectators
# ---------------------------------------------------------------------------

## How busy each part of the rope is: [rows, weight].
func _zone(p: Vector2) -> Vector2:
	var rp := layout.route_project(p)
	var s := rp.x
	var to_green := p.distance_to(layout.green_c)
	if to_green < 55.0:
		return Vector2(9, 1.0)
	if s < 30.0:
		return Vector2(7, 1.0)
	if layout.par >= 4 and s > 205.0 and s < 300.0 and s < layout.length_m - 90.0:
		return Vector2(6, 0.75)
	return Vector2(4, 0.22)


func _place_standing(want: int) -> Array:
	var cand: Array = []
	var wsum := 0.0
	for li in lines.size():
		var L: Dictionary = lines[li]
		var umax: float = L["u"][L["u"].size() - 1]
		var u := 0.0
		while u < umax:
			var base := _line_pos(li, u, 0.0)
			var z := _zone(base)
			var tdir := _line_dir(li, u)
			for k in int(z.x):
				var d := STATIC_MIN + k * ROW_GAP + rng.randf_range(-0.15, 0.15)
				var p := _line_pos(li, u + rng.randf_range(-0.2, 0.2) + (0.37 if k % 2 == 1 else 0.0), d)
				# Back rows thin out.
				var w := z.y * (1.0 - 0.45 * float(k) / z.x)
				cand.append([p, w, tdir, li])
				wsum += w
			u += 0.74
	if cand.is_empty() or want <= 0:
		return []
	var k := float(want) / wsum
	var out: Array = []
	# Round 12: where the two rope lines meet behind the green, beside the
	# tee and on the inside of a bend, rows from different stretches land
	# on the same ground and two people could stand inside each other.
	# Keep everyone at least a shoulder's width apart.
	var taken := {}
	_stand_taken = taken
	for c in cand:
		if out.size() >= want:
			break
		if rng.randf() > float(c[1]) * k * 1.12:
			continue
		var p: Vector2 = c[0]
		if not _spot_ok(p, 0.7):
			continue
		if _crowded(taken, p, 0.58):
			continue
		var cell := Vector2i(floori(p.x), floori(p.y))
		if not taken.has(cell):
			taken[cell] = []
		taken[cell].append(p)
		out.append([p, c[2], c[3]])
	# Face the hole: inward from the rope (90 degrees from the rope direction).
	var res: Array = []
	for o in out:
		var p: Vector2 = o[0]
		var tdir: Vector2 = o[1]
		var side: float = lines[o[2]]["side"]
		var face := -HoleLayout.right_of(tdir) * side
		face = face.rotated(rng.randf_range(-0.35, 0.35))
		var v := _pick_standing()
		var sc := rng.randf_range(0.88, 0.98) if FEMALE[v] else rng.randf_range(0.95, 1.08)
		var xf := Transform3D(_face(face).scaled(Vector3.ONE * sc), _ground3(p) + Vector3(0, -0.015, 0))
		res.append([xf, v, _outfit(FEMALE[v], HOLD_SHARE_STATIC)])
	return res


## Is anyone already standing within r of p? (cells of 1 m)
static func _crowded(taken: Dictionary, p: Vector2, r: float) -> bool:
	var kx := floori(p.x)
	var kz := floori(p.y)
	for i in range(kx - 1, kx + 2):
		for j in range(kz - 1, kz + 2):
			for q in taken.get(Vector2i(i, j), []):
				if (q as Vector2).distance_to(p) < r:
					return true
	return false


func _pick_standing() -> int:
	var total := 0.0
	for w in STANDING_WEIGHT:
		total += w
	var r := rng.randf() * total
	for i in STANDING_WEIGHT.size():
		r -= STANDING_WEIGHT[i]
		if r <= 0.0:
			return i
	return 0


## Builds the MultiMeshes for the static crowd, in 48 m squares.
## Standing variants are 0..5; seated are encoded as 100 + index; the TV
## camera operator (variant -1) uses a standing mesh.
func _build_static(standing: Array, seated: Array) -> void:
	var buckets := {}
	for e in standing:
		_bucket(buckets, e[0], int(e[1]), e[2])
	for e in seated:
		var v: int = e[1]
		_bucket(buckets, e[0], 0 if v < 0 else 100 + v, e[2])
	var ranges: Array = LOD_RANGES[quality]
	for key in buckets:
		var b: Dictionary = buckets[key]
		var v: int = b["v"]
		var base_name: String = SEATED[v - 100] if v >= 100 else STANDING[v]
		var xf: Array = b["xf"]
		var cu: Array = b["cu"]
		var g := {"mms": [], "xf": xf}
		for lvl in 3:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.use_colors = true  # Round 12: see Perf.white_instances
			mm.mesh = _meshes.get(base_name + LODS[lvl])
			mm.instance_count = xf.size()
			Perf.white_instances(mm)
			for i in xf.size():
				mm.set_instance_transform(i, xf[i])
				mm.set_instance_custom_data(i, cu[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mat_seat if v >= 100 else mat_stand
			mmi.visibility_range_begin = 0.0 if lvl == 0 else float(ranges[lvl - 1])
			mmi.visibility_range_end = float(ranges[lvl])
			mmi.visibility_range_begin_margin = 0.0 if lvl == 0 else 4.0
			mmi.visibility_range_end_margin = 4.0
			var shadows := lvl == 0 or (lvl == 1 and quality >= 1) or (lvl == 2 and quality >= 2)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
			g["mms"].append(mm)
		if v < 100:
			g["items"] = _make_items(xf, cu, float(ranges[0]) * 1.5)
		_groups.append(g)


## Round 75: for the ground's contact shade (GroundAO). Where the standing
## spectators' feet are, leaving out the ones hidden round the golfer and
## anyone off the ground (grandstand seats, the camera tower).
func ao_crowd_spots() -> PackedVector2Array:
	var hidden := {}
	for h in _hidden:
		for gi in _groups.size():
			if is_same(_groups[gi], h[0]):
				hidden[gi * 1000000 + int(h[1])] = true
				break
	var out := PackedVector2Array()
	for gi in _groups.size():
		var xf: Array = _groups[gi]["xf"]
		for i in xf.size():
			var o: Vector3 = (xf[i] as Transform3D).origin
			if hidden.has(gi * 1000000 + i) or absf(o.y - terrain.height(o.x, o.z)) > 0.5:
				continue
			out.append(Vector2(o.x, o.z))
	return out


## Round 75: the following gallery and the marshals near the camera (x, z).
func ao_moving_spots(cam: Vector2, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var r2 := reach * reach
	for f in _followers:
		# Round 99: most of them stand still; their spot is kept until
		# they move.
		if f.get("ao_u", NAN) != f["u"] or f.get("ao_d", NAN) != f["d"]:
			f["ao_u"] = f["u"]
			f["ao_d"] = f["d"]
			f["ao_p"] = _line_pos(f["line"], f["u"], f["d"])
		var p: Vector2 = f["ao_p"]
		if p.distance_squared_to(cam) < r2:
			out.append(p)
	for m in _marshals:
		var o: Vector3 = (m["xf"] as Transform3D).origin
		var p2 := Vector2(o.x, o.z)
		if o.y > -100.0 and p2.distance_squared_to(cam) < r2:
			out.append(p2)
	return out


## Round 75: the grandstands, camera towers and the leaderboard.
func ao_structures() -> Array:
	var out: Array = []
	for c in get_children():
		var nm := String(c.name)
		if c is Node3D and (nm.begins_with("Grandstand") or nm.begins_with("CamTower") or c == board):
			out.append(c)
	return out


## Held items for one group of people: one MultiMesh per kind, skinned to
## each holder's right forearm by the crowd shader (so they share the
## person's transform and custom data). Only drawn up close.
func _make_items(xf: Array, cu: Array, range_end: float) -> Array:
	_load_items()
	var out := []
	for kind in range(1, 4):
		var idx := []
		for i in cu.size():
			if held(cu[i]) == kind:
				idx.append(i)
		if idx.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true  # Round 12: see Perf.white_instances
		mm.mesh = _item_meshes[kind - 1]
		mm.instance_count = idx.size()
		Perf.white_instances(mm)
		var map := {}
		for j in idx.size():
			var i: int = idx[j]
			mm.set_instance_transform(j, xf[i])
			mm.set_instance_custom_data(j, cu[i])
			map[i] = j
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat_item
		mmi.visibility_range_end = range_end
		mmi.visibility_range_end_margin = 4.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		out.append({"mm": mm, "map": map})
	return out


func _bucket(buckets: Dictionary, xf: Transform3D, v: int, custom: Color) -> void:
	var key := Vector3i(floori(xf.origin.x / CELL), floori(xf.origin.z / CELL), v)
	if not buckets.has(key):
		buckets[key] = {"v": v, "xf": [], "cu": []}
	buckets[key]["xf"].append(xf)
	buckets[key]["cu"].append(custom)


## Hide (scale to nothing) static spectators who would stand on the
## golfer, in the swing, or in the camera's view down the target line.
func _clear_around(ball: Vector3, golfer: Vector3, pin: Vector3) -> void:
	var zero := Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO)
	for h in _hidden:
		var g: Dictionary = h[0]
		var i: int = h[1]
		for mm in g["mms"]:
			(mm as MultiMesh).set_instance_transform(i, g["xf"][i])
		for it in g.get("items", []):
			if it["map"].has(i):
				(it["mm"] as MultiMesh).set_instance_transform(it["map"][i], g["xf"][i])
	_hidden.clear()
	var b := Vector2(ball.x, ball.z)
	var gp := Vector2(golfer.x, golfer.z)
	var aim := (Vector2(pin.x, pin.z) - b).normalized()
	for g in _groups:
		var xf: Array = g["xf"]
		for i in xf.size():
			var o: Vector3 = (xf[i] as Transform3D).origin
			var p := Vector2(o.x, o.z)
			if p.distance_to(b) > 40.0:
				continue
			var q := p - b
			var along := q.dot(aim)
			var lat := absf(q.dot(HoleLayout.right_of(aim)))
			var hide := p.distance_to(b) < 4.5 or p.distance_to(gp) < 4.0
			# Behind the ball (camera) and in front along the target line.
			if along < 0.0 and along > -14.0 and lat < 4.0:
				hide = true
			if along >= 0.0 and along < 35.0 and lat < 3.0 + along * 0.08:
				hide = true
			if hide:
				for mm in g["mms"]:
					(mm as MultiMesh).set_instance_transform(i, zero)
				for it in g.get("items", []):
					if it["map"].has(i):
						(it["mm"] as MultiMesh).set_instance_transform(it["map"][i], zero)
				_hidden.append([g, i])


# ---------------------------------------------------------------------------
# The following gallery
# ---------------------------------------------------------------------------

func _build_followers(count: int) -> void:
	if count <= 0 or lines.size() < 2:
		return
	var per_var: Array = []
	for v in STANDING.size():
		per_var.append([])
	for i in count:
		var li := i % 2
		var v := _pick_standing()
		var umax: float = lines[li]["u"][lines[li]["u"].size() - 1]
		var u := clampf(rng.randf_range(4.0, 34.0), 0.0, umax)
		var d := rng.randf_range(FRONT_MIN, FRONT_MAX)
		# Round 12: don't start two followers on the same spot by the tee.
		for _try in 12:
			var clash := false
			var here := _line_pos(li, u, d)
			for o in _followers:
				if o["line"] == li and absf(float(o["u"]) - u) < 0.7 and absf(float(o["d"]) - d) < 0.55:
					clash = true
					break
				# Round 69: behind the tee the two rope lines run close
				# together, so check the other line's followers too.
				if _line_pos(o["line"], o["u"], o["d"]).distance_to(here) < 0.6:
					clash = true
					break
			if not clash:
				break
			u = clampf(rng.randf_range(4.0, 34.0 + _try * 3.0), 0.0, umax)
			d = rng.randf_range(FRONT_MIN, FRONT_MAX)
		var f := {"line": li, "u": u, "target": u, "d": d,
			"speed": 1.5, "walking": false, "blend": 0.0, "variant": v,
			"scale": rng.randf_range(0.88, 0.98) if FEMALE[v] else rng.randf_range(0.95, 1.08),
			"custom": _outfit(FEMALE[v], HOLD_SHARE_FOLLOW), "yaw": 0.0, "face_to": _ground3(layout.tee_pos),
			"idle_t": rng.randf_range(4.0, 20.0)}
		f["index"] = per_var[v].size()
		per_var[v].append(f)
		_followers.append(f)
	var lvl := 0 if quality >= 1 else 1
	for v in STANDING.size():
		var list: Array = per_var[v]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true  # Round 12: see Perf.white_instances
		mm.mesh = _meshes.get(STANDING[v] + LODS[lvl])
		mm.instance_count = list.size()
		Perf.white_instances(mm)
		# They move around the whole hole, so give the MultiMesh a box that
		# covers it (it is then never culled by mistake).
		var bb := layout.bbox
		mm.custom_aabb = AABB(Vector3(bb.position.x, -200.0, bb.position.y), Vector3(bb.size.x, 600.0, bb.size.y))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Following_%d" % v
		mmi.multimesh = mm
		mmi.material_override = mat_stand
		add_child(mmi)
		_fol_mms.append(mm)
		for f in list:
			f["mm"] = mm
			_update_follower(f, 0.0)
	_attach_items(_followers)
	# They start standing behind the tee, facing it.
	for f in _followers:
		f["yaw"] = _yaw_to(f, f["face_to"])
		_update_follower(f, 0.0)


func _yaw_to(f: Dictionary, target: Vector3) -> float:
	var p := _line_pos(f["line"], f["u"], f["d"])
	var d := Vector2(target.x, target.z) - p
	return atan2(d.x, d.y)


func _update_follower(f: Dictionary, dt: float) -> void:
	var mm: MultiMesh = f.get("mm")
	if mm == null:
		return
	var li: int = f["line"]
	if f["walking"]:
		var du: float = f["target"] - f["u"]
		var stepu := minf(absf(du), float(f["speed"]) * dt * _move_k)
		f["u"] = float(f["u"]) + signf(du) * stepu
		var d_to: float = f.get("d_to", f["d"])
		f["d"] = move_toward(float(f["d"]), d_to, float(f["speed"]) * 0.6 * dt * _move_k)
		var dir := _line_dir(li, f["u"]) * signf(du)
		if dir.length() > 0.1:
			f["yaw"] = lerp_angle(float(f["yaw"]), atan2(dir.x, dir.y), 1.0 - exp(-dt * 8.0))
		f["blend"] = minf(float(f["blend"]) + dt * 3.0, _move_k)
		if absf(du) < 0.05 and absf(float(f["d"]) - d_to) < 0.02:
			f["walking"] = false
	else:
		f["blend"] = maxf(float(f["blend"]) - dt * 2.5, 0.0)
		var want := _yaw_to(f, f["face_to"])
		f["yaw"] = lerp_angle(float(f["yaw"]), want, 1.0 - exp(-dt * 3.0)) if dt > 0.0 else want
	# Spots are checked for trunks, the way between them isn't: step round.
	var p := _round_trunks(_line_pos(li, f["u"], f["d"]), 0.4)
	var xf := Transform3D(Basis(Vector3.UP, f["yaw"]).scaled(Vector3.ONE * float(f["scale"])), _ground3(p) + Vector3(0, -0.015, 0))
	mm.set_instance_transform(f["index"], xf)
	var c: Color = f["custom"]
	c.a = f["blend"]
	mm.set_instance_custom_data(f["index"], c)
	if f.has("item_mm"):
		(f["item_mm"] as MultiMesh).set_instance_transform(f["item_i"], xf)
		(f["item_mm"] as MultiMesh).set_instance_custom_data(f["item_i"], c)


## Where the followers are now (for tests).
func follower_positions() -> Array:
	var out := []
	for f in _followers:
		out.append(_ground3(_line_pos(f["line"], f["u"], f["d"])))
	return out


# ---------------------------------------------------------------------------
# Round 8: held items, wandering, people between holes, marshals
# ---------------------------------------------------------------------------

## Meshes for a beer cup, a water bottle and a hot dog, built in the crowd
## mesh's rest pose at the right hand (arm hanging down), so that after the
## elbow bends the drink stands upright. Vertex colour = albedo, alpha =
## roughness; the UVs put every vertex on the right forearm.
static func _load_items() -> void:
	if not _item_meshes.is_empty():
		return
	var up := Vector3(0, 0, 1)        # "up" once the forearm points forward
	var out := Vector3(1, 0, 0)       # across the body
	var palm := HAND_R + Vector3(0.012, 0.0, 0.0)
	# Beer: a tall plastic cup of amber beer with a white head.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cyl(st, palm + up * -0.055, palm + up * 0.06, 0.036, 0.043, Color(0.86, 0.58, 0.14, 0.25), true)
	_cyl(st, palm + up * 0.06, palm + up * 0.078, 0.043, 0.044, Color(0.96, 0.94, 0.86, 0.6), true)
	_item_meshes.append(st.commit())
	# Water: a clear blue bottle with a white cap.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cyl(st, palm + up * -0.07, palm + up * 0.08, 0.031, 0.031, Color(0.62, 0.8, 0.95, 0.15), true)
	_cyl(st, palm + up * 0.08, palm + up * 0.11, 0.031, 0.014, Color(0.62, 0.8, 0.95, 0.15), false)
	_cyl(st, palm + up * 0.11, palm + up * 0.128, 0.015, 0.015, Color(0.95, 0.95, 0.95, 0.5), true)
	_item_meshes.append(st.commit())
	# Hot dog: a bun across the hand with the sausage and a line of mustard.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := palm + up * 0.02
	_cyl(st, c - out * 0.085, c + out * 0.085, 0.03, 0.03, Color(0.86, 0.62, 0.33, 0.8), true)
	_cyl(st, c + up * 0.022 - out * 0.1, c + up * 0.022 + out * 0.1, 0.015, 0.015, Color(0.62, 0.24, 0.14, 0.45), true)
	_cyl(st, c + up * 0.037 - out * 0.07, c + up * 0.037 + out * 0.07, 0.004, 0.004, Color(0.95, 0.78, 0.12, 0.5), false)
	_item_meshes.append(st.commit())


## A capped cylinder (cone if the radii differ) from a to b.
static func _cyl(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, col: Color, caps: bool) -> void:
	var ax := (b - a).normalized()
	var u := ax.cross(Vector3(0, 1, 0) if absf(ax.y) < 0.9 else Vector3(1, 0, 0)).normalized()
	var w := ax.cross(u)
	var n := 10
	for i in n:
		var t0 := TAU * i / n
		var t1 := TAU * (i + 1) / n
		var d0 := u * cos(t0) + w * sin(t0)
		var d1 := u * cos(t1) + w * sin(t1)
		var quad := [[a + d0 * ra, d0], [b + d0 * rb, d0], [b + d1 * rb, d1], [a + d1 * ra, d1]]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_color(col)
			st.set_uv(ITEM_UV)
			st.set_normal(quad[k][1])
			st.add_vertex(quad[k][0])
		if caps:
			for cap in [[a, -ax, ra, false], [b, ax, rb, true]]:
				var cc: Vector3 = cap[0]
				var cn: Vector3 = cap[1]
				var r: float = cap[2]
				var tri := [cc, cc + d0 * r, cc + d1 * r] if cap[3] else [cc, cc + d1 * r, cc + d0 * r]
				for q in tri:
					st.set_color(col)
					st.set_uv(ITEM_UV)
					st.set_normal(cn)
					st.add_vertex(q)


## Gives followers and passers who hold something an item instance.
func _attach_items(people: Array) -> void:
	_load_items()
	var by_kind := [[], [], []]
	for f in people:
		var k := held(f["custom"])
		if k >= 1 and k <= 3:
			by_kind[k - 1].append(f)
	var bb := layout.bbox
	for k in 3:
		if by_kind[k].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true  # Round 12: see Perf.white_instances
		mm.mesh = _item_meshes[k]
		mm.instance_count = by_kind[k].size()
		Perf.white_instances(mm)
		mm.custom_aabb = AABB(Vector3(bb.position.x - 200.0, -200.0, bb.position.y - 200.0), Vector3(bb.size.x + 400.0, 600.0, bb.size.y + 400.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat_item
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		for j in by_kind[k].size():
			by_kind[k][j]["item_mm"] = mm
			by_kind[k][j]["item_i"] = j


## A follower who has been standing a while shuffles along the rope a few
## steps, or now and then wanders further down it to see something else.
func _wander(f: Dictionary) -> void:
	f["idle_t"] = rng.randf_range(7.0, 24.0)
	var li: int = f["line"]
	var umax: float = lines[li]["u"][lines[li]["u"].size() - 1]
	var b2 := Vector2(_last_ball.x, _last_ball.z)
	var g2 := Vector2(_last_golfer.x, _last_golfer.z)
	for _try in 6:
		var far := rng.randf() < 0.15
		var du := rng.randf_range(12.0, 35.0) if far else rng.randf_range(1.0, 4.5)
		var u := clampf(float(f["u"]) + du * (1.0 if rng.randf() < 0.5 else -1.0), 3.0, umax - 3.0)
		var d := rng.randf_range(FRONT_MIN, FRONT_MAX)
		var p := _line_pos(li, u, d)
		if p.distance_to(b2) < 6.0 or p.distance_to(g2) < 6.0 or not _spot_ok(p, 0.6):
			continue
		# Round 69: not onto someone already standing (or headed) there.
		if _crowded(_stand_taken, p, 0.58) or _follower_near(p, f, 0.6):
			continue
		f["target"] = u
		f["d_to"] = d
		f["speed"] = rng.randf_range(1.2, 1.5) if far else rng.randf_range(0.7, 1.0)
		f["walking"] = true
		return


## Is another follower standing at p, or on the way to a spot near p?
func _follower_near(p: Vector2, me: Dictionary, r: float) -> bool:
	for o in _followers:
		if is_same(o, me) or o.get("passer", false):
			continue
		var li: int = o["line"]
		if _line_pos(li, o["target"], o.get("d_to", o["d"])).distance_to(p) < r:
			return true
		if not o["walking"] and _line_pos(li, o["u"], o["d"]).distance_to(p) < r:
			return true
	return false


## The way behind the crowd that people take between holes: for every 3 m
## along each rope line, a distance behind the rope that is clear ground.
func _build_back_paths() -> void:
	_back_d.clear()
	for li in lines.size():
		var L: Dictionary = lines[li]
		var umax: float = L["u"][L["u"].size() - 1]
		var arr := PackedFloat32Array()
		var u := 0.0
		while u <= umax + 3.0:
			var got := -1.0
			for d in [10.5, 12.5, 9.0, 14.5, 7.6]:
				if _spot_ok(_line_pos(li, u, d), 0.8):
					got = d
					break
			arr.append(got)
			u += 3.0
		_back_d.append(arr)


func _back_at(li: int, u: float) -> float:
	var arr: PackedFloat32Array = _back_d[li]
	var i := clampi(int(round(u / 3.0)), 0, arr.size() - 1)
	var i2 := clampi(int(floor(u / 3.0)), 0, arr.size() - 2)
	var a := arr[i2]
	var b := arr[i2 + 1]
	if a < 0.0 or b < 0.0:
		return arr[i]
	return lerpf(a, b, clampf(u / 3.0 - i2, 0.0, 1.0))


## People on their way between holes: they walk the length of the hole
## behind the gallery, some in twos, carrying drinks and food, and come back
## a while after they leave.
func _build_passers(count: int) -> void:
	if count <= 0 or lines.size() < 2:
		return
	var per_var: Array = []
	for v in STANDING.size():
		per_var.append([])
	var list := []
	var i := 0
	while i < count:
		var li := i % 2
		var umax: float = lines[li]["u"][lines[li]["u"].size() - 1]
		var u := rng.randf_range(0.0, umax)
		var to_end := rng.randf() < 0.5
		var pair := 2 if rng.randf() < 0.35 and i + 1 < count else 1
		for k in pair:
			var v := _pick_standing()
			var f := {"line": li, "u": clampf(u - k * 1.1, 0.0, umax), "target": umax + 6.0 if to_end else -6.0,
				"d": 0.0, "lat": k * 0.7, "speed": 1.25, "walking": true, "blend": 1.0, "variant": v,
				"scale": rng.randf_range(0.88, 0.98) if FEMALE[v] else rng.randf_range(0.95, 1.08),
				"custom": _outfit(FEMALE[v], HOLD_SHARE_PASSER), "yaw": 0.0, "face_to": Vector3.ZERO,
				"passer": true, "wait": 0.0}
			f["speed"] = rng.randf_range(1.1, 1.4)
			f["index"] = per_var[v].size()
			per_var[v].append(f)
			list.append(f)
			i += 1
	var lvl := 0 if quality >= 1 else 1
	var bb := layout.bbox
	for v in STANDING.size():
		if per_var[v].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true  # Round 12: see Perf.white_instances
		mm.mesh = _meshes.get(STANDING[v] + LODS[lvl])
		mm.instance_count = per_var[v].size()
		Perf.white_instances(mm)
		mm.custom_aabb = AABB(Vector3(bb.position.x - 200.0, -200.0, bb.position.y - 200.0), Vector3(bb.size.x + 400.0, 600.0, bb.size.y + 400.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Passers_%d" % v
		mmi.multimesh = mm
		mmi.material_override = mat_stand
		add_child(mmi)
		for f in per_var[v]:
			f["mm"] = mm
	_attach_items(list)
	for f in list:
		_followers.append(f)
		f["passer_mm"] = f["mm"]
		_update_passer(f, 0.0)


func _update_passer(f: Dictionary, dt: float) -> void:
	var mm: MultiMesh = f["mm"]
	var li: int = f["line"]
	var umax: float = lines[li]["u"][lines[li]["u"].size() - 1]
	var zero := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0))
	if float(f["wait"]) > 0.0:
		f["wait"] = float(f["wait"]) - dt * _move_k
		if f["wait"] <= 0.0:
			# Back from another hole, from one end or the other.
			var from_start := rng.randf() < 0.5
			f["u"] = -6.0 if from_start else umax + 6.0
			f["target"] = umax + 6.0 if from_start else -6.0
		else:
			# Round 99: hidden once while away (it was every frame).
			if not f.get("away_hidden", false):
				f["away_hidden"] = true
				mm.set_instance_transform(f["index"], zero)
				if f.has("item_mm"):
					(f["item_mm"] as MultiMesh).set_instance_transform(f["item_i"], zero)
			return
	f["away_hidden"] = false
	var du: float = float(f["target"]) - float(f["u"])
	f["u"] = float(f["u"]) + signf(du) * minf(absf(du), float(f["speed"]) * dt * _move_k)
	if absf(du) < 0.1:
		# Gone to another hole; back in a while.
		f["wait"] = rng.randf_range(12.0, 50.0)
		return
	var u: float = f["u"]
	var uc := clampf(u, 0.0, umax)
	var d := _back_at(li, uc)
	var xf := zero
	if d >= 0.0:
		var dir := _line_dir(li, uc) * signf(du)
		var p := _line_pos(li, uc, d + float(f["lat"])) + dir * (u - uc) * signf(du)
		# Round 69: the back path is checked every 3 m only, so a trunk
		# between two checks stood in the way; step round it.
		p = _round_trunks(p, 0.5)
		if dir.length() > 0.1 and dt > 0.0:
			f["yaw"] = lerp_angle(float(f["yaw"]), atan2(dir.x, dir.y), 1.0 - exp(-dt * 6.0))
		elif dir.length() > 0.1:
			f["yaw"] = atan2(dir.x, dir.y)
		xf = Transform3D(Basis(Vector3.UP, f["yaw"]).scaled(Vector3.ONE * float(f["scale"])), _ground3(p) + Vector3(0, -0.015, 0))
	mm.set_instance_transform(f["index"], xf)
	var c: Color = f["custom"]
	# Round 79: the shader's full stride carries a person 1.45 m/s (times
	# their size); slower walkers take shorter steps so their feet don't slide.
	c.a = _move_k * clampf(float(f["speed"]) / (1.45 * float(f["scale"])), 0.5, 1.0)
	mm.set_instance_custom_data(f["index"], c)
	if f.has("item_mm"):
		(f["item_mm"] as MultiMesh).set_instance_transform(f["item_i"], xf)
		(f["item_mm"] as MultiMesh).set_instance_custom_data(f["item_i"], c)


## Marshals in green shirts at the ropes, each with a QUIET sign on a pole.
## They raise the signs while the player gets ready to hit.
func _build_marshals(count: int) -> void:
	if count <= 0 or lines.size() < 2:
		return
	_marshal_mm = MultiMesh.new()
	_marshal_mm.transform_format = MultiMesh.TRANSFORM_3D
	_marshal_mm.use_custom_data = true
	_marshal_mm.use_colors = true  # Round 12: see Perf.white_instances
	_marshal_mm.mesh = _meshes.get(STANDING[1] + LODS[0])
	_marshal_mm.instance_count = count
	Perf.white_instances(_marshal_mm)
	var bb := layout.bbox
	_marshal_mm.custom_aabb = AABB(Vector3(bb.position.x - 200.0, -200.0, bb.position.y - 200.0), Vector3(bb.size.x + 400.0, 600.0, bb.size.y + 400.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Marshals"
	mmi.multimesh = _marshal_mm
	mmi.material_override = mat_stand
	add_child(mmi)
	for i in count:
		# Green shirt and cap, khaki trousers; marshal = holds item 4.
		var skin := rng.randi_range(0, 5)
		var custom := Color(12 + 32 * 0 + 256 * 4, 9 + 32 * skin + 256 * rng.randi_range(0, 5), rng.randf(), 0.0)
		var sign := _make_sign()
		add_child(sign)
		var m := {"custom": custom, "sign": sign, "xf": Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0))}
		_marshals.append(m)
		_marshal_mm.set_instance_custom_data(i, custom)
		_marshal_mm.set_instance_transform(i, m["xf"])
		sign.visible = false


## A white paddle with QUIET on both faces, on a wooden pole. Local +Y runs
## up the pole from the hand, +Z is the front face.
func _make_sign() -> Node3D:
	var root := Node3D.new()
	root.name = "QuietSign"
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.55, 0.42, 0.28)
	wood.roughness = 0.8
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.013
	cm.bottom_radius = 0.013
	cm.height = 0.95
	cm.radial_segments = 8
	pole.mesh = cm
	pole.material_override = wood
	pole.position = Vector3(0, 0.38, 0)
	root.add_child(pole)
	var board_m := StandardMaterial3D.new()
	board_m.albedo_color = Color(0.96, 0.96, 0.93)
	board_m.roughness = 0.6
	var paddle := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.56, 0.3, 0.02)
	paddle.mesh = bm
	paddle.material_override = board_m
	paddle.position = Vector3(0, 0.92, 0)
	root.add_child(paddle)
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.1, 0.33, 0.2)
	var frame := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.6, 0.34, 0.012)
	frame.mesh = fm
	frame.material_override = rim
	frame.position = Vector3(0, 0.92, 0)
	root.add_child(frame)
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = "QUIET"
		l.font = load("res://fonts/BarlowCondensed-Bold.ttf")
		l.font_size = 96
		l.pixel_size = 0.0021
		l.modulate = Color(0.08, 0.3, 0.18)
		l.outline_size = 0
		l.double_sided = false
		l.shaded = true
		l.position = Vector3(0, 0.92, 0.0115 * side)
		if side < 0.0:
			l.rotation = Vector3(0, PI, 0)
		root.add_child(l)
	for c in root.get_children():
		if c is GeometryInstance3D:
			(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root


## Puts the marshals at the ropes a little ahead of the ball, facing the
## crowd, so they are in view down the shot.
func _place_marshals(ball: Vector3, golfer: Vector3, pin: Vector3) -> void:
	if _marshals.is_empty():
		return
	var b2 := Vector2(ball.x, ball.z)
	var g2 := Vector2(golfer.x, golfer.z)
	var per_line := int(ceil(_marshals.size() / 2.0))
	var mi := 0
	for li in 2:
		var L: Dictionary = lines[li]
		var umax: float = L["u"][L["u"].size() - 1]
		var u0 := _project(li, b2)
		# Toward the green along this line.
		var ahead := 1.0 if _line_pos(li, minf(u0 + 5.0, umax), 0.0).distance_to(Vector2(pin.x, pin.z)) < _line_pos(li, maxf(u0 - 5.0, 0.0), 0.0).distance_to(Vector2(pin.x, pin.z)) else -1.0
		for k in per_line:
			if mi >= _marshals.size():
				break
			var placed := false
			for off in [11.0, 15.0, 7.0, 19.0, 24.0]:
				var u := clampf(u0 + ahead * (off + k * 7.0), 1.0, umax - 1.0)
				var p := _line_pos(li, u, 0.3)
				if p.distance_to(b2) < 7.0 or p.distance_to(g2) < 7.0 or not _spot_ok(p, 0.5):
					continue
				var outward: Vector2 = L["n"][clampi(L["u"].bsearch(u) - 1, 0, L["n"].size() - 1)]
				var xf := Transform3D(_face(outward), _ground3(p) + Vector3(0, -0.015, 0))
				_marshals[mi]["xf"] = xf
				placed = true
				break
			if not placed:
				_marshals[mi]["xf"] = Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -500, 0))
			_marshal_mm.set_instance_transform(mi, _marshals[mi]["xf"])
			(_marshals[mi]["sign"] as Node3D).visible = placed
			mi += 1
	_place_signs()


## QUIET signs up (the player is getting ready) or down (after the shot).
func set_quiet(on: bool) -> void:
	if on == _quiet:
		return
	_quiet = on
	_quiet_delay = 0.35 if not on else 0.0
	if sfx and density > 0.0:
		sfx.set_crowd_ambience(density * (0.3 if on else 1.0))


func _update_signs(dt: float) -> void:
	if _marshals.is_empty():
		return
	if _quiet_delay > 0.0:
		_quiet_delay -= dt
		return
	var tgt := 1.0 if _quiet else 0.0
	if absf(_sign_up - tgt) < 0.0005:
		return
	_sign_up = move_toward(_sign_up, tgt, dt * 1.6)
	var e := smoothstep(0.0, 1.0, _sign_up)
	for m in _mats:
		m.set_shader_parameter("sign_up", e)
	_place_signs()


## The sign sits in the marshal's right hand. The arm is turned exactly as
## the crowd shader turns it (shoulder, then elbow), so the pole stays in
## the hand.
func _place_signs() -> void:
	var e := smoothstep(0.0, 1.0, _sign_up)
	var pose := P_SIGN_DOWN.lerp(P_SIGN_UP, e)
	var px := deg_to_rad(pose.x)
	var py := deg_to_rad(pose.y)
	var pz := deg_to_rad(pose.z)
	var pw := deg_to_rad(pose.w)
	var sx := -1.0
	var rs := _rz(py * sx) * _rx(-px)
	var re := _ry(-pw * sx) * _rx(-pz)
	var te := Transform3D(re, ELBOW_R - re * ELBOW_R)
	var ts := Transform3D(rs, SHOULDER_R - rs * SHOULDER_R)
	var s0 := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), HAND_R + Vector3(0.012, 0, 0))
	for m in _marshals:
		var sign: Node3D = m["sign"]
		if sign.visible:
			sign.global_transform = global_transform * (m["xf"] as Transform3D) * ts * te * s0


static func _rx(a: float) -> Basis:
	var c := cos(a)
	var s := sin(a)
	return Basis(Vector3(1, 0, 0), Vector3(0, c, s), Vector3(0, -s, c))


static func _ry(a: float) -> Basis:
	var c := cos(a)
	var s := sin(a)
	return Basis(Vector3(c, 0, -s), Vector3(0, 1, 0), Vector3(s, 0, c))


static func _rz(a: float) -> Basis:
	var c := cos(a)
	var s := sin(a)
	return Basis(Vector3(c, s, 0), Vector3(-s, c, 0), Vector3(0, 0, 1))


## Round 115: may a TV camera stand at p? Not in a stand, the tower or the
## board, and on the inside of the rope lines (the crowd is behind them).
func cam_spot_ok(p: Vector3) -> bool:
	var q := Vector2(p.x, p.z)
	if _blocked(q, 1.5):
		return false
	for li in lines.size():
		var u := _project(li, q)
		var lp := _line_pos(li, u, 0.0)
		var off := q - lp
		if off.length() > 45.0:
			continue
		if off.dot(_line_pos(li, u, 1.0) - lp) > -1.0:
			return false
	return true


## Round 117: is anyone of the gallery (standing, following, passing, a
## marshal) or a stand within about a metre of p? For the ride camera, which
## sweeps along beside the cart path and went straight through the people
## lining it.
func crowd_at(p: Vector3, r := 0.9) -> bool:
	var q := Vector2(p.x, p.z)
	if _crowded(_stand_taken, q, r) or _blocked(q, 0.4):
		return true
	var r2 := r * r
	for f in _followers:
		if _line_pos(f["line"], f["u"], f["d"]).distance_squared_to(q) < r2:
			return true
	for m in _marshals:
		var o: Vector3 = (m["xf"] as Transform3D).origin
		if o.y > -100.0 and Vector2(o.x, o.z).distance_squared_to(q) < r2:
			return true
	return false


## Round 117: the paved cart ways, which nobody stands on (see keep_off_path).
var _path_segs: Array = []          # [a, b] pairs
var _path_cells := {}               # 1 m cell -> indices into _path_segs
const PATH_CLEAR := 1.7             # metres from the path's centre line


func _on_path(p: Vector2) -> bool:
	var cell: Array = _path_cells.get(Vector2i(floori(p.x), floori(p.y)), [])
	for si in cell:
		var a: Vector2 = _path_segs[si][0]
		var b: Vector2 = _path_segs[si][1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if (a + ab * t).distance_to(p) < PATH_CLEAR:
			return true
	return false


## Round 117: the course furniture lays the cart paths after the gallery is
## placed. Since round 111 the player's cart drives them in a championship
## too, and it drove straight through the spectators standing on them (and
## the ride camera through their heads). Called once, as the hole loads:
## anyone standing on a path is left out, a follower on one moves along
## the rope, and no one walks onto a path afterwards (_spot_ok).
func keep_off_path(paths: Array) -> void:
	for line in paths:
		var l: PackedVector2Array = line
		for i in l.size() - 1:
			var a := l[i]
			var b := l[i + 1]
			var si := _path_segs.size()
			_path_segs.append([a, b])
			var lo := Vector2i(floori(minf(a.x, b.x) - PATH_CLEAR - 1.0), floori(minf(a.y, b.y) - PATH_CLEAR - 1.0))
			var hi := Vector2i(floori(maxf(a.x, b.x) + PATH_CLEAR + 1.0), floori(maxf(a.y, b.y) + PATH_CLEAR + 1.0))
			var ab := b - a
			for cx in range(lo.x, hi.x + 1):
				for cz in range(lo.y, hi.y + 1):
					var c := Vector2(cx + 0.5, cz + 0.5)
					var t := clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
					if (a + ab * t).distance_to(c) < PATH_CLEAR + 0.75:
						var k := Vector2i(cx, cz)
						if not _path_cells.has(k):
							_path_cells[k] = []
						_path_cells[k].append(si)
	if _path_segs.is_empty():
		return
	var gone := 0
	for g in _groups:
		var xf: Array = g["xf"]
		for i in xf.size():
			var o: Vector3 = (xf[i] as Transform3D).origin
			if absf(o.y - terrain.height(o.x, o.z)) > 0.5 or not _on_path(Vector2(o.x, o.z)):
				continue     # seated in a stand, or off the path
			var z := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(o.x, -500.0, o.z))
			xf[i] = z
			for mm in g["mms"]:
				(mm as MultiMesh).set_instance_transform(i, z)
			for it in g.get("items", []):
				if it["map"].has(i):
					(it["mm"] as MultiMesh).set_instance_transform(it["map"][i], z)
			gone += 1
	for k in _stand_taken:
		var keep := []
		for q in _stand_taken[k]:
			if not _on_path(q):
				keep.append(q)
		_stand_taken[k] = keep
	for f in _followers:
		if f.get("passer", false) or not _on_path(_line_pos(f["line"], f["u"], f["d"])):
			continue
		var umax: float = lines[f["line"]]["u"][lines[f["line"]]["u"].size() - 1]
		for k in 16:
			var u := clampf(float(f["u"]) + (floorf(k * 0.5) + 1.0) * 2.0 * (1.0 if k % 2 == 0 else -1.0), 0.0, umax)
			var d: float = FRONT_MAX if k % 4 < 2 else FRONT_MIN
			if not _on_path(_line_pos(f["line"], u, d)):
				f["u"] = u
				f["target"] = u
				f["d"] = d
				f.erase("d_to")
				_update_follower(f, 0.0)
				break
	stats["off_path"] = gone
