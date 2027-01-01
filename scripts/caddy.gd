class_name Caddy
extends Node3D
## The player's caddie: stands a few metres behind the golfer with the tour
## bag beside him, walks to his spot, and reacts to shots (fist pump, claps,
## head drop).
##
## He reuses the golfer's model and skeleton (GolferModel.instantiate()) with
## his own colours: a dark shirt under a white caddie bib, khaki trousers, a
## white cap, no glove (see shaders/caddy.gdshader). Like the golfer, there
## are no animation files: every frame a few target points (where each hand,
## elbow and foot should be, where to look) are worked out, and each bone is
## turned the shortest way to point at its target.
##
## Usage:
##     var c := Caddy.new()
##     add_child(c)
##     c.setup(world, quality)
##     c.stand_by(golfer_pos, aim_dir)   # before each shot
##     c.react("great")                  # after it
##
## Local frame: +Z is where he faces, +X is his left, +Y up (same as the
## golfer model).

const WALK_SPEED := 1.45
## Round 79: the gait. A step rate of about two steps a second at this
## speed, and a stride worked out from the speed so the planted foot moves
## back exactly as fast as he moves forward (his feet used to slide along
## the ground: the old stride covered 0.93 m/s against a 1.45 m/s walk).
const GAIT_RATE := 6.1                                  # radians of gait phase per second
const STRIDE := WALK_SPEED * PI / (2.0 * GAIT_RATE)    # half a step length, metres
const BAG_SIDE := Vector3(-0.46, 0.0, 0.08)   # bag stands at his right side

var world: HoleWorld
var quality := 1
var model: Node3D
var sk: Skeleton3D
var bag: Node3D

var rest_local: Array[Transform3D] = []
var rest_global: Array[Transform3D] = []
var parent_of := PackedInt32Array()
var G: Array[Transform3D] = []
var bi := {}
var len_upper_arm := 0.27
var len_forearm := 0.28
var len_thigh := 0.44
var len_shin := 0.46
var ankle_h := 0.1
var _fingers := {}            # bone index -> base curl
var _hip_y := 0.99

# Where he is and where he is going.
var _target := Vector3.ZERO
var _face_point := Vector3.ZERO
var _walking := false
## Points to keep clear of while walking: (x, radius, z).
var _avoid: Array = []
var _walk_t := 0.0
var _walk_w := 0.0
var _yaw := 0.0
var _placed := false

# Gesture after a shot.
var _gesture := ""
var _gesture_t := 0.0
var _idle_t := 0.0
var look_at_point := Vector3.ZERO   # where he looks (the golfer by default)
var _look_set := false

static var _shader: Shader
static var _shader_2s: Shader


func setup(p_world: HoleWorld, p_quality: int) -> void:
	world = p_world
	quality = p_quality
	_hq = GolferModel.faces_hq(quality)
	model = GolferModel.instantiate(_hq)
	model.scale = Vector3.ONE * 0.97
	add_child(model)
	sk = GolferModel.find_skeleton(model)
	_recolour()
	var n := sk.get_bone_count()
	for i in n:
		bi[sk.get_bone_name(i)] = i
		parent_of.append(sk.get_bone_parent(i))
		rest_local.append(sk.get_bone_rest(i))
	for i in n:
		var p := parent_of[i]
		rest_global.append(rest_local[i] if p < 0 else rest_global[p] * rest_local[i])
	G.resize(n)
	len_upper_arm = _rest_pos("upperarm01.L").distance_to(_rest_pos("lowerarm01.L"))
	len_forearm = _rest_pos("lowerarm01.L").distance_to(_rest_pos("wrist.L"))
	len_thigh = _rest_pos("upperleg01.L").distance_to(_rest_pos("lowerleg01.L"))
	len_shin = _rest_pos("lowerleg01.L").distance_to(_rest_pos("foot.L"))
	ankle_h = _rest_pos("foot.L").y
	_hip_y = rest_global[0].origin.y
	for side in ["L", "R"]:
		for f in range(1, 6):
			for k in range(1, 4):
				var nm := "finger%d-%d.%s" % [f, k, side]
				if bi.has(nm):
					_fingers[bi[nm]] = f
	_make_roles()
	var seen := SeenCheck.new()
	seen.caddy = self
	seen.process_priority = 101
	# Round 104: also while the game is paused, where photo mode can turn
	# the camera round to him.
	seen.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(seen)
	bag = _make_bag()
	add_child(bag)
	visible = false


## Round 99: what _solve() does with each bone, worked out once from the
## bone names instead of comparing every bone's name every frame.
enum Role { PASS, ROOT, FINGER, WORLD_REST, NECK, HEAD,
	UARM1_L, UARM2_L, LARM_L, UARM1_R, UARM2_R, LARM_R, WRIST,
	ULEG1_L, ULEG2_L, LLEG_L, ULEG1_R, ULEG2_R, LLEG_R, FOOT_L, FOOT_R }
const ROLE_OF := {"neck01": Role.NECK, "head": Role.HEAD,
	"upperarm01.L": Role.UARM1_L, "upperarm02.L": Role.UARM2_L, "lowerarm01.L": Role.LARM_L, "lowerarm02.L": Role.LARM_L,
	"upperarm01.R": Role.UARM1_R, "upperarm02.R": Role.UARM2_R, "lowerarm01.R": Role.LARM_R, "lowerarm02.R": Role.LARM_R,
	"wrist.L": Role.WRIST, "wrist.R": Role.WRIST,
	"upperleg01.L": Role.ULEG1_L, "upperleg02.L": Role.ULEG2_L, "lowerleg01.L": Role.LLEG_L, "lowerleg02.L": Role.LLEG_L,
	"upperleg01.R": Role.ULEG1_R, "upperleg02.R": Role.ULEG2_R, "lowerleg01.R": Role.LLEG_R, "lowerleg02.R": Role.LLEG_R,
	"foot.L": Role.FOOT_L, "foot.R": Role.FOOT_R}
var _role := PackedInt32Array()
var _left := PackedByteArray()      # 1 for a bone of the left hand
## 1 while the skeleton already holds the bone's rest pose (bones that just
## follow their parent), so it is not written again every frame.
var _fixed := PackedByteArray()
var _skip := PackedByteArray()
## The finger curl last written to each finger bone (NAN: none yet).
var _curl_set := PackedFloat32Array()


func _make_roles() -> void:
	var n := sk.get_bone_count()
	_role.resize(n)
	_left.resize(n)
	_fixed.resize(n)
	_fixed.fill(0)
	_curl_set.resize(n)
	_curl_set.fill(NAN)
	for i in n:
		var nm := sk.get_bone_name(i)
		var r: int = ROLE_OF.get(nm, Role.PASS)
		if i == 0:
			r = Role.ROOT
		elif _fingers.has(i):
			r = Role.FINGER
		elif r == Role.PASS and (nm.begins_with("spine") or nm.begins_with("clavicle") or nm.begins_with("shoulder") or nm.begins_with("pelvis")):
			r = Role.WORLD_REST
		_role[i] = r
		_left[i] = 1 if nm.ends_with(".L") else 0
	# Bones whose whole branch keeps its rest pose (the face, the toes):
	# once written nothing in them changes and nothing reads where they
	# are, so _solve() skips them altogether.
	var moves := PackedByteArray()
	moves.resize(n)
	moves.fill(0)
	_skip.resize(n)
	for i in range(n - 1, -1, -1):
		if _role[i] != Role.PASS:
			moves[i] = 1
		if moves[i] == 1 and parent_of[i] >= 0:
			moves[parent_of[i]] = 1
		_skip[i] = 1 if moves[i] == 0 and parent_of[i] >= 0 else 0


## Walk to (or appear at) a spot a few metres behind the golfer, on the side
## of his back, out of the swing and out of the camera's line down the
## target, then face him with the bag beside.
func stand_by(golfer_pos: Vector3, aim_dir: Vector3) -> void:
	if world == null:
		return
	var aim := Vector2(aim_dir.x, aim_dir.z)
	aim = aim.normalized() if aim.length() > 0.01 else Vector2(0, 1)
	var right := HoleLayout.right_of(aim)  # the golfer faces this way (toward the ball)
	var g2 := Vector2(golfer_pos.x, golfer_pos.z)
	# Candidate spots: [metres toward the golfer's back, metres back along the line].
	var cands := [[3.1, 0.5], [2.6, 1.4], [3.4, -0.3], [2.0, 2.4], [3.6, 1.2], [2.8, -0.9]]
	var spot := g2 - right * 3.1 - aim * 0.5
	for c in cands:
		var p: Vector2 = g2 - right * float(c[0]) - aim * float(c[1])
		if _spot_ok(p) and _spot_ok(p + _bag_offset2(p, g2)):
			spot = p
			break
	var y := world.terrain.height(spot.x, spot.y)
	_target = Vector3(spot.x, y, spot.y)
	_face_point = golfer_pos
	# Walk round the golfer's spot and the ball, not through them.
	_avoid = [Vector3(golfer_pos.x, 1.3, golfer_pos.z), Vector3(golfer_pos.x + right.x * 0.8, 0.9, golfer_pos.z + right.y * 0.8)]
	if not _look_set:
		look_at_point = golfer_pos + Vector3(0, 1.0, 0)
	var dist := Vector2(position.x, position.z).distance_to(spot)
	if not _placed or dist > 30.0 or not is_inside_tree():
		position = _target
		_yaw = _yaw_toward(golfer_pos, _target)
		_walking = false
		_walk_w = 0.0
		if _placed and is_inside_tree():
			# Round 13: a long way to go: walk in the last few metres from
			# out of shot, off to the side away from the line of play.
			var away := spot - g2
			away = away.normalized() if away.length() > 0.1 else -right
			for k in [7.0, 10.0, 14.0]:
				var p2: Vector2 = spot + away * k
				if _spot_ok(p2) and not _in_view(p2):
					position = Vector3(p2.x, world.terrain.height(p2.x, p2.y), p2.y)
					_yaw = atan2(-away.x, -away.y)
					_walking = true
					break
		_placed = true
	else:
		_walking = dist > 0.25
	visible = true
	_apply()


## Round 13: stand still while the player lines up and hits.
var _still := false
var _move_k := 1.0


func set_still(on: bool) -> void:
	_still = on


func _in_view(p: Vector2) -> bool:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		return false
	var g := Vector3(p.x, world.terrain.height(p.x, p.y), p.y)
	return cam.is_position_in_frustum(g + Vector3(0, 0.1, 0)) or cam.is_position_in_frustum(g + Vector3(0, 1.8, 0))


## Where he looks (defaults to the golfer). Pass the ball in flight to make
## him follow it.
func set_focus(p: Vector3) -> void:
	look_at_point = p
	_look_set = true


## Small gestures after a shot: "great", "birdie", "eagle", "holed" (fist
## pump), "good", "par", "tee_off" (claps), "miss", "water", "bogey" (head
## drops, hands on hips), "near_miss" (hands on head).
## Round 90: "bag" (the club changed: his hand on the bag lifts a club and
## slides it back in, and he glances down at it).
## Round 113: "eagle" and "birdie_big" put both arms up; a birdie is a fist
## pump or a raised hand held up for a high five; "bogey" is two slow claps
## and a nod ("come on"), "green" and "par_save" clap; "point" (see
## point_to) points the line of a putt.
func react(kind: String) -> void:
	match kind:
		"bag":
			if _gesture != "" and _gesture != "bag":
				return   # a cheer or a groan carries on
			_gesture = "bag"
		"eagle", "birdie_big":
			_gesture = "arms"
		"birdie":
			_gesture = "pump" if randf() < 0.5 else "high5"
		"great", "holed":
			_gesture = "pump"
		"good", "par", "tee_off", "green", "par_save":
			_gesture = "clap"
		"bogey":
			_gesture = "encourage"
		"miss", "water":
			_gesture = "drop"
		"near_miss":
			_gesture = "head"
		_:
			return
	_gesture_t = 0.0


## Round 113: before a long putt he points out the line: his left arm out
## toward p (the hole), and he looks along it. Only while nothing else is
## showing.
var _point_at := Vector3.INF


func point_to(p: Vector3) -> void:
	if _gesture != "" or _walking:
		return
	_point_at = p
	_gesture = "point"
	_gesture_t = 0.0


func _process(dt: float) -> void:
	if not visible or sk == null:
		return
	_idle_t += dt
	if _gesture != "":
		_gesture_t += dt
		if _gesture_t > (1.7 if _gesture == "bag" else (2.4 if _gesture == "point" else 3.2)):
			_gesture = ""
	_move_k = move_toward(_move_k, 0.0 if _still else 1.0, dt * 3.0)
	if _walking and _move_k <= 0.0:
		# Holding still mid-walk: set the bag down and face the golfer.
		_walk_w = maxf(_walk_w - dt * 3.0, 0.0)
		_yaw = lerp_angle(_yaw, _face_yaw(dt), 1.0 - exp(-dt * 4.0))
	elif _walking:
		var to := _target - position
		to.y = 0.0
		var d := to.length()
		var stepm := minf(d, WALK_SPEED * dt * _move_k)
		if d > 0.001:
			var dir := to / d
			# Steer out round the golfer and the ball.
			for av in _avoid:
				var a3: Vector3 = av
				var v := Vector3(position.x - a3.x, 0.0, position.z - a3.z)
				var dv := v.length()
				if dv < a3.y and d > 0.3:
					var out := v / dv if dv > 0.01 else Vector3(dir.z, 0.0, -dir.x)
					# Push out, and slide round towards the target so he
					# can't stall head-on behind the golfer.
					var tan := Vector3(-out.z, 0.0, out.x)
					if tan.dot(to) < 0.0:
						tan = -tan
					dir += (out * 2.5 + tan * 1.5) * (a3.y - dv) / a3.y
			dir = dir.normalized()
			position += dir * stepm
			_yaw = lerp_angle(_yaw, atan2(dir.x, dir.z), 1.0 - exp(-dt * 8.0))
		position.y = world.terrain.height(position.x, position.z)
		_walk_t += dt * _move_k
		_walk_w = minf(_walk_w + dt * 3.0, _move_k)
		if d < 0.03:
			_walking = false
	else:
		_walk_w = maxf(_walk_w - dt * 3.0, 0.0)
		_yaw = lerp_angle(_yaw, _face_yaw(dt), 1.0 - exp(-dt * (4.0 if _turn_k < 0.01 else 2.2)))
	if _unseen:
		rotation = Vector3(0, _yaw, 0)
		_pose_pending = true
	else:
		_apply()


# Round 99: well away from the picture his pose (and the bag) isn't worked
# out every frame; it is brought up to date as soon as he could be seen
# again, by a check that runs after the camera has moved (priority 101,
# the camera rig is 100), before that frame is drawn. His pose depends only
# on the clocks and where he is, so nothing is lost meanwhile.
const SEEN_R := 40.0      # metres round him: room for his shadow on a low sun
const SEEN_DROP := 15.0   # and for his reflection in water this far below him
var _unseen := false
var _pose_pending := false


class SeenCheck extends Node:
	var caddy: Caddy

	func _process(_dt: float) -> void:
		caddy._check_seen()


func _check_seen() -> void:
	_unseen = not _maybe_seen()
	if not _unseen and _pose_pending:
		_pose_pending = false
		_apply()


func _maybe_seen() -> bool:
	if not is_visible_in_tree():
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	var c := global_position + Vector3(0.0, -SEEN_DROP, 0.0)
	for pl: Plane in cam.get_frustum():
		if pl.distance_to(c) > SEEN_R:
			return false
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _pose_pending and is_visible_in_tree():
		_pose_pending = false
		_apply()


## Round 90: he faces the golfer, but while the ball is in the air (the
## game points his eyes at it) he turns his body most of the way after it,
## like a caddie watching the shot, then back to the golfer.
var _turn_k := 0.0


func _face_yaw(dt: float) -> float:
	var base := _yaw_toward(_face_point, position)
	var far := _look_set and Vector2(look_at_point.x - _face_point.x, look_at_point.z - _face_point.z).length() > 6.0
	_turn_k = move_toward(_turn_k, 1.0 if far else 0.0, dt * 1.5)
	if _turn_k <= 0.0:
		return base
	return lerp_angle(base, _yaw_toward(look_at_point, position), 0.7 * smoothstep(0.0, 1.0, _turn_k))


func _yaw_toward(p: Vector3, from: Vector3) -> float:
	var d := Vector2(p.x - from.x, p.z - from.z)
	return atan2(d.x, d.y) if d.length() > 0.01 else _yaw


func _spot_ok(p: Vector2) -> bool:
	var s := world.terrain.surface_cell(p.x, p.y)
	if s == HoleLayout.Surf.WATER or s == HoleLayout.Surf.SAND or s == HoleLayout.Surf.GREEN:
		return false
	if world.terrain.normal(p.x, p.y).y < 0.85:
		return false
	for t in world.trunks:
		if Vector2(t.x, t.z).distance_to(p) < t.w + 0.7:
			return false
	return true


func _bag_offset2(p: Vector2, g2: Vector2) -> Vector2:
	# His left (+X) on the ground is (f.y, -f.x) when he faces f.
	var f := (g2 - p).normalized()
	return Vector2(f.y, -f.x) * BAG_SIDE.x


# ---------------------------------------------------------------------------
# Look
# ---------------------------------------------------------------------------

func _rest_pos(name: String) -> Vector3:
	return rest_global[bi[name]].origin


static func _get_shader(two_sided: bool, hq := false) -> Shader:
	if _shader == null:
		var base: Shader = load("res://shaders/caddy.gdshader")
		_shader = base
		_shader_2s = Shader.new()
		_shader_2s.code = base.code.replace("cull_back", "cull_disabled")
	if hq:
		# Round 107: High/Ultra faces (see GolferModel.faces_hq).
		if _shader_hq == null:
			_shader_hq = Shader.new()
			_shader_hq.code = GolferModel.hq_code(_shader.code)
			_shader_hq_2s = Shader.new()
			_shader_hq_2s.code = GolferModel.hq_code(_shader_2s.code)
		return _shader_hq_2s if two_sided else _shader_hq
	return _shader_2s if two_sided else _shader

static var _shader_hq: Shader
static var _shader_hq_2s: Shader
var _hq := false


func _recolour() -> void:
	var mi := GolferModel.find_mesh(model)
	if mi == null:
		return
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s)
		var name: String = src.resource_name if src else ""
		# Round 107: start from the material GolferModel gave this surface
		# (on High/Ultra it carries the measured brim).
		var m := mi.get_surface_override_material(s) as ShaderMaterial
		if m == null:
			m = GolferModel.material_for(name, _hq)
		# Copy the golfer's settings onto the caddie shader.
		var params := {}
		for u in m.shader.get_shader_uniform_list():
			var un: String = u["name"]
			params[un] = m.get_shader_parameter(un)
		var cm := ShaderMaterial.new()
		cm.shader = _get_shader(name in ["Shirt", "Trousers", "Cap"], _hq)
		for k in params:
			if params[k] != null:
				cm.set_shader_parameter(k, params[k])
		match name:
			"Shirt":
				cm.set_shader_parameter("tint", Color(0.1, 0.14, 0.24))
				cm.set_shader_parameter("tint_mix", 1.0)
				cm.set_shader_parameter("bib", true)
				# Round 117: an off-white bib (it was a near-pure white that,
				# with the khakis, clipped to a glaring band round his belt
				# whenever he faced a low sun).
				cm.set_shader_parameter("bib_col", Color(0.82, 0.82, 0.78))
			"Trousers":
				cm.set_shader_parameter("tint", Color(0.58, 0.51, 0.38))     # round 117: was 0.66, 0.58, 0.43
				cm.set_shader_parameter("tint_mix", 1.0)
			"Cap":
				cm.set_shader_parameter("tint", Color(0.94, 0.94, 0.91))
				cm.set_shader_parameter("tint_mix", 0.92)
			"Glove":
				# No glove: the gloved hand gets a skin colour.
				cm.set_shader_parameter("tint", Color(0.78, 0.58, 0.45))
				cm.set_shader_parameter("tint_mix", 1.0)
				cm.set_shader_parameter("roughness_base", 0.55)
			"Skin":
				cm.set_shader_parameter("color_mul", Vector3(0.88, 0.84, 0.8))
			"Hair":
				cm.set_shader_parameter("color_mul", Vector3(1.9, 1.85, 1.8))
			"Shoes":
				cm.set_shader_parameter("tint", Color(0.2, 0.15, 0.1))
				cm.set_shader_parameter("tint_mix", 0.85)
		mi.set_surface_override_material(s, cm)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _make_bag() -> Node3D:
	var root := Node3D.new()
	root.name = "Bag"
	var mi := MeshInstance3D.new()
	mi.mesh = Gallery.mesh("GolfBag")
	root.add_child(mi)
	_tone_bag(mi)
	return root


## Round 117: the brightest thing at his waist was the bag, not a belt:
## the iron heads (polished chrome, metallic 1.0 at roughness 0.48) caught
## the sun and the sky and clipped to white, and the cream cuff round the
## top of the bag (and the crown of the tan head cover) nearly did in full
## sun. On his bag only (the gallery's bags keep the art as it is): satin
## heads a little darker, softer shafts, a duller and rougher cream cuff.
## [share of the art's brightness kept (linear), roughness]. Same cost.
const BAG_TONE := {
	"Chrome": [0.6, 0.62],
	"Shaft": [0.7, 0.58],
	"BagTrim": [0.5, 0.9],
	"Cover2": [0.7, 0.93],
}


func _tone_bag(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if src == null or not BAG_TONE.has(src.resource_name):
			continue
		var t: Array = BAG_TONE[src.resource_name]
		var m := src.duplicate() as BaseMaterial3D
		var lin := src.albedo_color.srgb_to_linear()
		m.albedo_color = Color(lin.r * t[0], lin.g * t[0], lin.b * t[0], lin.a).linear_to_srgb()
		m.roughness = maxf(src.roughness, t[1])
		mi.set_surface_override_material(s, m)


# ---------------------------------------------------------------------------
# Pose
# ---------------------------------------------------------------------------

func _apply() -> void:
	rotation = Vector3(0, _yaw, 0)
	var t := _idle_t
	var w := _walk_w
	var ph := _walk_t * GAIT_RATE
	var swing := sin(ph) * w
	# Pelvis: a little sway when standing (round 79: and a slow shift of
	# weight from foot to foot), a bob when walking, lowest as each heel
	# strikes, and a side-to-side sway over the standing foot.
	var pelvis := Vector3((0.012 * sin(t * 0.5) + 0.006 * sin(t * 0.21 + 1.7)) * (1.0 - w) + 0.018 * sin(ph) * w,
		_hip_y - 0.012 - 0.025 * absf(sin(ph)) * w, 0.0)
	var torso_turn := 0.0
	# Feet: planted, or stepping. Round 79: the foot on the ground moves
	# back at a steady walking speed, the swinging foot eases forward on an
	# arc (see _gait_foot).
	var gl := _gait_foot(ph)
	var gr := _gait_foot(ph + PI)
	var foot_l := Vector3(0.11, ankle_h, 0.02 + STRIDE * gl.x * w)
	var foot_r := Vector3(-0.11, ankle_h, 0.02 + STRIDE * gr.x * w)
	foot_l.y += 0.075 * gl.y * w
	foot_r.y += 0.075 * gr.y * w

	# Arms: relaxed at the sides, right hand resting on the bag.
	var sh_l := Vector3(0.19, 1.47, 0.02)
	var sh_r := Vector3(-0.19, 1.47, 0.02)
	var wr_l := Vector3(0.24, 0.93, 0.06 - 0.12 * swing)
	var el_l := Vector3(0.24, 1.18, -0.02)
	var wr_r := Vector3(-0.41, 0.97, 0.06)
	var el_r := Vector3(-0.33, 1.2, -0.06)
	var fist_l := 0.2
	var fist_r := 0.25
	var head_pitch := 0.0
	if w > 0.0:
		# Walking: the bag is on his shoulder, the right hand holds the strap.
		# Round 25: the hand grips the strap low on the chest (it used to sit
		# up by the shoulder, which read as a raised fist).
		wr_r = wr_r.lerp(Vector3(-0.15, 1.2, 0.17), w)
		el_r = el_r.lerp(Vector3(-0.3, 1.0, 0.04), w)
		wr_l = wr_l.lerp(Vector3(0.24, 0.94, 0.06 - 0.16 * swing), w)
		fist_r = lerpf(fist_r, 0.9, w)
	# Gesture blend: in over 0.25 s, out over the last 0.6 s.
	var gw := 0.0
	if _gesture == "bag":
		gw = smoothstep(0.0, 0.3, _gesture_t) * (1.0 - smoothstep(1.15, 1.65, _gesture_t)) * (1.0 - w)
	elif _gesture == "point":
		gw = smoothstep(0.0, 0.35, _gesture_t) * (1.0 - smoothstep(1.8, 2.35, _gesture_t)) * (1.0 - w)
	elif _gesture != "":
		gw = smoothstep(0.0, 0.25, _gesture_t) * (1.0 - smoothstep(2.6, 3.2, _gesture_t)) * (1.0 - w)
	if gw > 0.0:
		match _gesture:
			"bag":
				# Lift a club a hand's width out of the bag and slide it home.
				var lift := sin(PI * clampf((_gesture_t - 0.2) / 0.9, 0.0, 1.0))
				wr_r = wr_r.lerp(Vector3(-0.44, 0.99 + 0.16 * lift, 0.09), gw)
				el_r = el_r.lerp(Vector3(-0.36, 1.2, -0.04), gw)
				fist_r = lerpf(fist_r, 0.85, gw)
				head_pitch = lerpf(0.0, 0.3, gw)
			"pump":
				# Two quick fist pumps with the right hand.
				var pump := absf(sin(clampf(_gesture_t - 0.2, 0.0, 1.6) * PI * 1.9))
				wr_r = wr_r.lerp(Vector3(-0.24, 1.32 + 0.22 * pump, 0.3), gw)
				el_r = el_r.lerp(Vector3(-0.3, 1.13, 0.12), gw)
				fist_r = lerpf(fist_r, 1.0, gw)
				head_pitch = lerpf(0.0, -0.12, gw)
			"clap":
				var c := 0.5 + 0.5 * sin(_gesture_t * 5.5 * TAU)
				wr_l = wr_l.lerp(Vector3(0.03 + 0.05 * c, 1.2, 0.3), gw)
				wr_r = wr_r.lerp(Vector3(-0.03 - 0.05 * c, 1.2, 0.3), gw)
				el_l = el_l.lerp(Vector3(0.26, 1.12, 0.06), gw)
				el_r = el_r.lerp(Vector3(-0.26, 1.12, 0.06), gw)
				fist_l = lerpf(fist_l, 0.05, gw)
				fist_r = lerpf(fist_r, 0.05, gw)
			"drop":
				wr_l = wr_l.lerp(Vector3(0.2, 1.02, -0.02), gw)
				wr_r = wr_r.lerp(Vector3(-0.2, 1.02, -0.02), gw)
				el_l = el_l.lerp(Vector3(0.36, 1.18, -0.08), gw)
				el_r = el_r.lerp(Vector3(-0.36, 1.18, -0.08), gw)
				head_pitch = lerpf(0.0, 0.55, gw)
				torso_turn = 0.0
			"arms":
				# Round 113: both fists up high, bouncing, then a clap.
				var bob := 0.04 * sin(_gesture_t * 2.2 * TAU)
				var down := smoothstep(1.9, 2.3, _gesture_t)
				var c2 := 0.5 + 0.5 * sin(_gesture_t * 5.0 * TAU)
				wr_l = wr_l.lerp(Vector3(0.3, 2.02 + bob, 0.12).lerp(Vector3(0.03 + 0.05 * c2, 1.2, 0.3), down), gw)
				wr_r = wr_r.lerp(Vector3(-0.3, 2.02 - bob, 0.12).lerp(Vector3(-0.03 - 0.05 * c2, 1.2, 0.3), down), gw)
				el_l = el_l.lerp(Vector3(0.36, 1.72, 0.02).lerp(Vector3(0.26, 1.12, 0.06), down), gw)
				el_r = el_r.lerp(Vector3(-0.36, 1.72, 0.02).lerp(Vector3(-0.26, 1.12, 0.06), down), gw)
				fist_l = lerpf(fist_l, lerpf(1.0, 0.05, down), gw)
				fist_r = lerpf(fist_r, lerpf(1.0, 0.05, down), gw)
				head_pitch = lerpf(0.0, -0.2 * (1.0 - down), gw)
			"high5":
				# Round 113: an open right hand held up toward the golfer.
				var push := smoothstep(0.35, 0.6, _gesture_t) * (1.0 - smoothstep(0.75, 1.1, _gesture_t))
				wr_r = wr_r.lerp(Vector3(-0.27, 1.9, 0.28 + 0.08 * push), gw)
				el_r = el_r.lerp(Vector3(-0.36, 1.58, 0.1), gw)
				fist_r = lerpf(fist_r, 0.0, gw)
				head_pitch = lerpf(0.0, -0.08, gw)
			"encourage":
				# Round 113: two slow claps and a nod: "come on, next one".
				var c3 := 0.5 + 0.5 * cos(clampf(_gesture_t - 0.3, 0.0, 1.2) * 1.7 * TAU)
				wr_l = wr_l.lerp(Vector3(0.03 + 0.07 * c3, 1.17, 0.28), gw)
				wr_r = wr_r.lerp(Vector3(-0.03 - 0.07 * c3, 1.17, 0.28), gw)
				el_l = el_l.lerp(Vector3(0.26, 1.1, 0.05), gw)
				el_r = el_r.lerp(Vector3(-0.26, 1.1, 0.05), gw)
				fist_l = lerpf(fist_l, 0.05, gw)
				fist_r = lerpf(fist_r, 0.05, gw)
				head_pitch = lerpf(0.0, 0.18 * smoothstep(1.4, 1.7, _gesture_t) * (1.0 - smoothstep(1.9, 2.3, _gesture_t)), gw)
			"point":
				# Round 113: the left arm out along the line of the putt.
				var dl := Vector3(0, -0.15, 1)
				if _point_at != Vector3.INF and is_inside_tree():
					var lp2 := to_local(_point_at) - sh_l
					lp2.y = clampf(lp2.y, -1.2, 0.2)
					if lp2.length() > 0.5:
						dl = lp2.normalized()
				# Keep it on his left and in front of him (no reaching across).
				if dl.x < 0.05:
					dl.x = 0.05
				if dl.z < 0.1:
					dl.z = 0.1
				dl = dl.normalized()
				wr_l = wr_l.lerp(sh_l + dl * 0.55, gw)
				el_l = el_l.lerp(sh_l + dl * 0.27 + Vector3(0, -0.03, 0), gw)
				fist_l = lerpf(fist_l, 0.6, gw)
			"head":
				wr_l = wr_l.lerp(Vector3(0.08, 1.78, 0.02), gw)
				wr_r = wr_r.lerp(Vector3(-0.08, 1.78, 0.02), gw)
				el_l = el_l.lerp(Vector3(0.36, 1.62, 0.03), gw)
				el_r = el_r.lerp(Vector3(-0.36, 1.62, 0.03), gw)
				head_pitch = lerpf(0.0, -0.25, gw)
	# Where to look: the golfer (or what set_focus gave), in his own frame.
	var look := Vector3(0, -0.2, 1)
	var lp := to_local(look_at_point) if is_inside_tree() else Vector3(0, 1.2, 3)
	if _gesture == "point" and _point_at != Vector3.INF and is_inside_tree():
		lp = lp.lerp(to_local(_point_at), gw)   # round 113: he looks along the line
	var head_pos := Vector3(0, 1.65, 0.05)
	if (lp - head_pos).length() > 0.3:
		look = (lp - head_pos).normalized()
	# Keep the head turn human (no owl turns), and add the nod/drop.
	var yaw := clampf(atan2(look.x, look.z), -1.2, 1.2)
	var pitch := clampf(asin(clampf(look.y, -1.0, 1.0)), -0.6, 0.5) - head_pitch
	look = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	_solve(pelvis, foot_l, foot_r, el_l, wr_l, el_r, wr_r, look, fist_l, fist_r, torso_turn)
	_place_bag(w)


## Round 79: where a foot is in the gait at phase ph: x = -1 (back) .. 1
## (front), y = 0..1 how high it is lifted. From ph = -PI/2 to PI/2 the foot
## swings forward; for the other half it is planted and moves back in a
## straight line at walking speed.
func _gait_foot(ph: float) -> Vector2:
	var a := fposmod(ph + PI * 0.5, TAU)
	if a < PI:
		var k := a / PI
		return Vector2(-cos(PI * k), sin(PI * k))
	return Vector2(1.0 - 2.0 * (a - PI) / PI, 0.0)


func _place_bag(w: float) -> void:
	if bag == null:
		return
	# Standing: upright at his right side, leaning a touch. Walking: on the
	# right shoulder, slanting down behind him.
	var stand := Transform3D(Basis(Vector3(0, 0, 1), 0.08) * Basis(Vector3.UP, 0.4), BAG_SIDE)
	# Round 13: the carried bag used to sit at a fixed spot in the air behind
	# him. Now its strap rides on his right shoulder, so it bobs and sways
	# with his walk, slung diagonally across his back (heads up behind the
	# right shoulder, base by the left hip) and swinging a little each step.
	var strap := Vector3(-0.2, 1.37, -0.27)
	if w > 0.0 and sk and is_inside_tree() and bi.has("shoulder01.R"):
		var i: int = bi["shoulder01.R"]
		var now := to_local(sk.to_global(sk.get_bone_global_pose(i).origin))
		var rest := to_local(sk.to_global(rest_global[i].origin))
		strap += now - rest
	var ph := _walk_t * GAIT_RATE
	var axis := Vector3(-0.42, 0.91, -0.06).normalized()
	axis = Basis(Vector3(0, 0, 1), 0.07 * sin(ph)) * Basis(Vector3(1, 0, 0), 0.05 * cos(ph * 2.0)) * axis
	var bx := axis.cross(Vector3(0, 0, -1)).normalized()
	var bz := bx.cross(axis).normalized()
	var cb := Basis(bx, axis, bz) * Basis(Vector3.UP, 1.4)
	# The strap clips on about 72% of the way up the bag.
	var carry := Transform3D(cb, strap - axis * 0.95)
	var b := stand.basis.get_rotation_quaternion().slerp(carry.basis.get_rotation_quaternion(), w)
	var tr := Transform3D(Basis(b), stand.origin.lerp(carry.origin, w))
	if w <= 0.0 and world:
		# Sit the bag on the ground where it stands.
		var gp := to_global(BAG_SIDE) if is_inside_tree() else position + BAG_SIDE
		tr.origin.y = world.terrain.height(gp.x, gp.z) - position.y
	bag.transform = tr
	_place_strap(w, strap)


## Round 25 (art notes): while he carries the bag, his right hand holds the
## strap at his chest. Without a strap that read as a fist raised for no
## reason beside the bag, so draw the strap from the shoulder to his hand.
var _strap: MeshInstance3D


func _place_strap(w: float, shoulder: Vector3) -> void:
	if not (sk and is_inside_tree() and bi.has("wrist.R")):
		return
	if _strap == null:
		_strap = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.042, 1.0, 0.007)
		_strap.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.09, 0.12, 0.19)
		m.roughness = 0.8
		_strap.material_override = m
		_strap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_strap)
	_strap.visible = w > 0.35
	if not _strap.visible:
		return
	var wt := sk.get_bone_global_pose(bi["wrist.R"])
	var hand := to_local(sk.to_global(wt.origin + wt.basis.y.normalized() * 0.05 * model.scale.x)) + Vector3(0, 0, 0.02)
	# Over the top of the shoulder, then down the front of the chest.
	var top := shoulder + Vector3(0.03, 0.07, 0.42)
	var d := hand - top
	if d.length() < 0.05:
		_strap.visible = false
		return
	var y := d.normalized()
	var x := y.cross(Vector3(0, 0, 1)).normalized()
	if x.length() < 0.1:
		x = Vector3(1, 0, 0)
	var z := x.cross(y).normalized()
	_strap.transform = Transform3D(Basis(x, y * d.length(), z), (top + hand) * 0.5)


func _solve(pelvis: Vector3, foot_l: Vector3, foot_r: Vector3, el_l: Vector3, wr_l: Vector3, el_r: Vector3, wr_r: Vector3, look: Vector3, fist_l: float, fist_r: float, _turn: float) -> void:
	var n := sk.get_bone_count()
	var knee_l := Vector3.ZERO
	var knee_r := Vector3.ZERO
	var elbow_l := Vector3.ZERO
	var elbow_r := Vector3.ZERO
	var sc := model.scale.x
	# Targets are in metres for him; the skeleton is in model units (scaled).
	pelvis /= sc
	foot_l /= sc
	foot_r /= sc
	el_l /= sc
	wr_l /= sc
	el_r /= sc
	wr_r /= sc
	for i in n:
		if _skip[i] == 1 and _fixed[i] == 1:
			continue
		var p := parent_of[i]
		var role := _role[i]
		# Round 99: a bone that just follows its parent (face, toes) keeps
		# its rest pose: only carry it along, and write it to the skeleton once.
		if role == Role.PASS and p >= 0:
			G[i] = G[p] * rest_local[i]
			if _fixed[i] == 0:
				_fixed[i] = 1
				sk.set_bone_pose_position(i, rest_local[i].origin)
				sk.set_bone_pose_rotation(i, rest_local[i].basis.get_rotation_quaternion())
			continue
		_fixed[i] = 0
		if role == Role.FINGER:
			# Fingers too are only written when their curl changes.
			var f: int = _fingers[i]
			var curl := (fist_l if _left[i] == 1 else fist_r)
			var a := (0.25 + 1.15 * curl) * (0.45 if f == 1 else 1.0)
			var lf := Transform3D(rest_local[i].basis * Basis(Vector3(1, 0, 0), -a), rest_local[i].origin)
			G[i] = G[p] * lf
			if _curl_set[i] != a:
				_curl_set[i] = a
				sk.set_bone_pose_position(i, lf.origin)
				sk.set_bone_pose_rotation(i, lf.basis.get_rotation_quaternion())
			continue
		var carried: Transform3D = rest_local[i] if p < 0 else G[p] * rest_local[i]
		var out := carried
		if role == Role.ROOT:
			out = Transform3D(rest_global[0].basis, pelvis)
		else:
			match role:
				Role.NECK:
					var face := _face_basis(look)
					var q := Quaternion.IDENTITY.slerp(face.get_rotation_quaternion(), 0.4)
					out = Transform3D(Basis(q) * carried.basis, carried.origin)
				Role.HEAD:
					out = Transform3D(_face_basis(look) * rest_global[i].basis, carried.origin)
				Role.UARM1_L:
					elbow_l = _ik(carried.origin, wr_l, len_upper_arm, len_forearm, el_l - carried.origin)
					out = _aim(carried, elbow_l)
				Role.UARM2_L:
					out = _aim(carried, elbow_l)
				Role.LARM_L:
					out = _aim(carried, wr_l)
				Role.UARM1_R:
					elbow_r = _ik(carried.origin, wr_r, len_upper_arm, len_forearm, el_r - carried.origin)
					out = _aim(carried, elbow_r)
				Role.UARM2_R:
					out = _aim(carried, elbow_r)
				Role.LARM_R:
					out = _aim(carried, wr_r)
				Role.WRIST:
					# Hands hang on from the forearm, palms in.
					var fore := carried.origin - G[p].origin
					out = _aim_dir(carried, fore, 0.0)
				Role.ULEG1_L:
					knee_l = _ik(carried.origin, foot_l, len_thigh, len_shin, Vector3(0.05, 0.0, 1.0))
					out = _aim(carried, knee_l)
				Role.ULEG2_L:
					out = _aim(carried, knee_l)
				Role.LLEG_L:
					out = _aim(carried, foot_l)
				Role.ULEG1_R:
					knee_r = _ik(carried.origin, foot_r, len_thigh, len_shin, Vector3(-0.05, 0.0, 1.0))
					out = _aim(carried, knee_r)
				Role.ULEG2_R:
					out = _aim(carried, knee_r)
				Role.LLEG_R:
					out = _aim(carried, foot_r)
				Role.FOOT_L:
					out = Transform3D(Basis(Vector3.UP, 0.18) * rest_global[i].basis, carried.origin)
				Role.FOOT_R:
					out = Transform3D(Basis(Vector3.UP, -0.18) * rest_global[i].basis, carried.origin)
				Role.WORLD_REST:
					# The spine, collarbones and hips keep their rest
					# orientation relative to the world, carried by its parent.
					out = Transform3D(rest_global[i].basis, carried.origin)
		G[i] = out
		var local := out if p < 0 else G[p].affine_inverse() * out
		sk.set_bone_pose_position(i, local.origin)
		sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


static func _face_basis(f: Vector3) -> Basis:
	var left := Vector3.UP.cross(f).normalized()
	return Basis(left, f.cross(left).normalized(), f.normalized())


static func _aim(carried: Transform3D, target: Vector3) -> Transform3D:
	return _aim_dir(carried, target - carried.origin, 0.0)


static func _aim_dir(carried: Transform3D, dir: Vector3, twist: float) -> Transform3D:
	var from := carried.basis.y.normalized()
	var to := dir.normalized()
	var b := carried.basis
	if from.dot(to) < 0.9999:
		var axis := from.cross(to)
		if axis.length() < 1e-6:
			axis = carried.basis.x.normalized()
		b = Basis(axis.normalized(), from.angle_to(to)) * b
	if twist != 0.0:
		b = Basis(to, twist) * b
	return Transform3D(b.orthonormalized(), carried.origin)


## Two-bone IK: where the middle joint (elbow, knee) goes. hint points the
## way it should bend.
static func _ik(a: Vector3, c: Vector3, l1: float, l2: float, hint: Vector3) -> Vector3:
	var ac := c - a
	var dist := clampf(ac.length(), 0.01, l1 + l2 - 0.001)
	var dir := ac.normalized()
	var x := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var bend := hint - dir * hint.dot(dir)
	if bend.length() < 1e-4:
		bend = Vector3.UP.cross(dir)
	return a + dir * x + bend.normalized() * h
