class_name Golfer
extends Node3D
## The golfer: a skinned human model (assets/golfer.glb) posed by code every
## frame. There are no animation files: the swing is worked out from a few
## numbers and then the skeleton's bones are turned to match.
##
## Local frame: +X points at the target (the golfer's left side), +Y is up,
## +Z points from the golfer toward the ball (the way he faces at address).
## The model is built in the same frame, so no extra rotation is needed.
##
## How a pose is made
## ------------------
## 1. The swing-plane model gives the hands and the club. Picture the arms
##    and club as two rods hinged at the wrists, turning in one tilted plane:
##      alpha = how far the arms have turned back (0 = address, + = back)
##      beta  = how much the wrists have hinged the club up
## 2. The body follows: the hips and chest turn and tilt, the pelvis shifts
##    toward the target in the downswing, the head watches the ball.
## 3. Arms and legs use two-bone inverse kinematics (IK): given a shoulder
##    and a wrist target, find where the elbow must be. Same for the knees.
## 4. Each bone is turned the shortest way from where its parent carried it
##    to point at its target. That keeps the twist natural.

signal impact

enum Phase { ADDRESS, BACKSWING, DOWNSWING, FOLLOW, FINISH, WALK }

var phase := Phase.ADDRESS
var club_len := 0.95
var is_putter := false
var power := 0.0          # 0..1, how far back the backswing goes
var alpha := 0.0
var beta := 0.0
var t := 0.0
var down_from_alpha := 0.0
var down_from_beta := 0.0
var follow_target := 1.0  # finish size (short for chips and putts)
var impact_sent := false
var idle_t := 0.0
var frozen := false       # set by debug_pose() for test renders
var club_index := 6

var pivot := Vector3(0.0, 1.30, 0.20)
var ball_local := Vector3(0.0, 0.02, 0.8)
var arm_reach := 0.55

# Model and skeleton.
var model: Node3D
var sk: Skeleton3D
var rest_local: Array[Transform3D] = []
var rest_global: Array[Transform3D] = []
var parent_of: PackedInt32Array = []
var G: Array[Transform3D] = []      # this frame's bone transforms (golfer frame)
var bi := {}                        # bone name -> index
var len_upper_arm := 0.27
var len_forearm := 0.28
var len_thigh := 0.44
var len_shin := 0.46
var ankle_h := 0.095
var finger_curl := {}               # bone index -> curl angle (rad)

# Club.
var club_root: Node3D
var club_head: MeshInstance3D
var club_shaft: MeshInstance3D
var club_grip: MeshInstance3D
var mat_shaft: StandardMaterial3D
var mat_head: StandardMaterial3D
var mat_face: StandardMaterial3D
var mat_grip: StandardMaterial3D
var grip_point := Vector3.ZERO      # where the lead hand holds the club
var club_dir := Vector3.DOWN        # unit vector from the grip to the head
var head_attach := Vector3.ZERO     # top of the hosel, in head mesh space
var head_sweet := Vector3.ZERO      # middle of the face, in head mesh space
var head_sole_y := 0.0              # bottom of the head, in head mesh space
var head_lie := 0.0                 # shaft angle above the ground at address
var aim_offset := Vector3.ZERO      # ball minus the point the shaft aims at

# Per-frame body numbers, shared between the posing helpers.
var _r_pelvis := Basis()
var _r_chest := Basis()
var _pelvis_pos := Vector3.ZERO
var _look := Vector3(0, -0.6, 1)
var _hands := Vector3.ZERO
var _cdir := Vector3.DOWN
var _wrist_l_target := Vector3.ZERO
var _wrist_r_target := Vector3.ZERO
var _foot_l := Vector3.ZERO
var _foot_r := Vector3.ZERO
var _finish_k := 0.0
var _turn := 0.0


func _ready() -> void:
	model = GolferModel.instantiate()
	add_child(model)
	sk = GolferModel.find_skeleton(model)
	var n := sk.get_bone_count()
	for i in n:
		bi[sk.get_bone_name(i)] = i
		parent_of.append(sk.get_bone_parent(i))
		rest_local.append(sk.get_bone_rest(i))
		if parent_of[i] >= 0 and parent_of[i] > i:
			push_error("Golfer: bone parents must come before children")
	for i in n:
		var p := parent_of[i]
		rest_global.append(rest_local[i] if p < 0 else rest_global[p] * rest_local[i])
	G.resize(n)
	# Limb lengths come from the model itself.
	len_upper_arm = _rest_pos("upperarm01.L").distance_to(_rest_pos("lowerarm01.L"))
	len_forearm = _rest_pos("lowerarm01.L").distance_to(_rest_pos("wrist.L"))
	len_thigh = _rest_pos("upperleg01.L").distance_to(_rest_pos("lowerleg01.L"))
	len_shin = _rest_pos("lowerleg01.L").distance_to(_rest_pos("foot.L"))
	ankle_h = _rest_pos("foot.L").y
	# Fingers wrap around the grip; thumbs bend less.
	for side in ["L", "R"]:
		for f in range(1, 6):
			for k in range(1, 4):
				var nm := "finger%d-%d.%s" % [f, k, side]
				if bi.has(nm):
					# Negative turns about the bone's X axis bend toward the palm.
					finger_curl[bi[nm]] = -(0.35 if f == 1 else [0.0, 1.05, 1.25, 0.95][k])
	_make_club()
	set_club(club_index)
	_apply_pose()


func _rest_pos(name: String) -> Vector3:
	return rest_global[bi[name]].origin


# ---------------------------------------------------------------------------
# Club
# ---------------------------------------------------------------------------

func _make_club() -> void:
	mat_shaft = _mat(Color(0.78, 0.79, 0.81), 0.25, 0.9)
	mat_head = _mat(Color(0.22, 0.23, 0.25), 0.3, 0.85)
	mat_face = _mat(Color(0.72, 0.73, 0.75), 0.35, 0.9)
	mat_grip = _mat(Color(0.07, 0.07, 0.075), 0.75)
	club_root = Node3D.new()
	add_child(club_root)
	club_shaft = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0065
	cm.bottom_radius = 0.0045
	cm.height = 1.0
	cm.radial_segments = 8
	club_shaft.mesh = cm
	club_shaft.material_override = mat_shaft
	club_root.add_child(club_shaft)
	club_grip = MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.0125
	gm.bottom_radius = 0.0095
	gm.height = 0.26
	gm.radial_segments = 10
	club_grip.mesh = gm
	club_grip.material_override = mat_grip
	club_root.add_child(club_grip)
	club_head = MeshInstance3D.new()
	club_root.add_child(club_head)


func _mat(c: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


## Pick the club in hand. Changes the shaft length, the head shape and how
## far the ball sits from the feet.
func set_club(index: int) -> void:
	club_index = index
	if not club_head:
		return  # not in the tree yet; _ready() picks the club up
	var c: Dictionary = Clubs.get_club(index)
	var kind: String = c["kind"]
	is_putter = kind == "putter"
	var lengths := [1.12, 1.06, 1.03, 0.99, 0.97, 0.955, 0.94, 0.925, 0.91, 0.9, 0.89, 0.885, 0.88, 0.86]
	club_len = lengths[index]
	club_head.mesh = _head_mesh(kind, index)
	if not sk:
		return
	# Work out where the shoulders are at address, then put the ball where
	# arms plus club just reach it.
	_posture(0.0, 0.0)
	_solve_trunk_only()
	var sl := G[bi["upperarm01.L"]].origin
	var sr := G[bi["upperarm01.R"]].origin
	pivot = (sl + sr) * 0.5 + Vector3(0, -0.03, 0)
	var half := sl.distance_to(sr) * 0.5
	var arm := len_upper_arm + len_forearm
	# Distance pivot -> lead wrist that leaves the arm nearly straight.
	var wrist_reach := sqrt(maxf(pow(arm * (0.9 if is_putter else 0.965), 2.0) - half * half, 0.04))
	arm_reach = wrist_reach + 0.07
	var reach := arm_reach + club_len
	var dy := pivot.y - 0.02
	var dz := sqrt(maxf(reach * reach - dy * dy, 0.05))
	ball_local = Vector3(0.0, 0.02, pivot.z + dz)
	if is_putter:
		ball_local.x = 0.05
	# Refine: pose the address for real and put the ball where the club
	# head actually sits (the arms do not reach exactly as estimated).
	var keep := [alpha, beta, phase]
	alpha = 0.0
	beta = 0.0
	phase = Phase.ADDRESS
	head_lie = 0.0
	aim_offset = Vector3.ZERO
	for _i in 8:
		_apply_pose()
		# Sole the club: lengthen or shorten it until the bottom of the head
		# rests on the ground, and lay the head flat for the shaft's angle.
		head_lie = asin(clampf(-club_dir.y, 0.0, 1.0))
		var sole := club_head.position + club_head.basis * Vector3(head_sweet.x, head_sole_y, head_sweet.z)
		if club_dir.y < -0.1:
			club_len = clampf(club_len + sole.y / -club_dir.y, 0.7, 1.3)
		# The ball sits just in front of the sweet spot of the face. The shaft
		# itself aims a little short of the ball, at the hosel.
		var hb := club_head.basis
		var tip := club_head.position + hb * head_attach
		var h := club_head.position + hb * head_sweet - hb.z * 0.022
		aim_offset = Vector3(h.x - tip.x, 0.0, h.z - tip.z)
		ball_local = Vector3(h.x if not is_putter else maxf(h.x, 0.0), 0.02, h.z)
	alpha = keep[0]
	beta = keep[1]
	phase = keep[2]
	_apply_pose()


static var _club_meshes := {}


## Club heads come from assets/clubs.glb, modelled in Blender with bevelled,
## subdivided edges (see tools/blender_clubs.py).
func _head_mesh(kind: String, index: int) -> Mesh:
	if _club_meshes.is_empty():
		var scene: Node = (load("res://assets/clubs.glb") as PackedScene).instantiate()
		for c in scene.find_children("*", "MeshInstance3D", true, false):
			_club_meshes[str(c.name)] = (c as MeshInstance3D).mesh
		scene.free()
	var key := "Iron"
	match kind:
		"wood":
			key = "Driver" if index == 0 else "Wood"
		"wedge":
			key = "Wedge"
		"putter":
			key = "Putter"
	var m: Mesh = _club_meshes.get(key)
	head_attach = _hosel_top(m)
	head_sweet = _face_centre(m)
	head_sole_y = m.get_aabb().position.y
	return m


## Middle of the hitting face (the head's -Z side), ignoring the hosel.
static func _face_centre(m: Mesh) -> Vector3:
	var aabb := m.get_aabb()
	var zmin := aabb.position.z
	var sum := Vector3.ZERO
	var n := 0
	for si in m.get_surface_count():
		for v: Vector3 in m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
			if v.z < zmin + 0.004 and v.x > aabb.position.x + 0.02:
				sum += v
				n += 1
	return sum / maxf(n, 1)


## The shaft plugs into the top of the hosel: the mean of the few highest
## vertices on the heel side of the head.
static func _hosel_top(m: Mesh) -> Vector3:
	var top := -1e9
	var pts: Array[Vector3] = []
	var heel := m.get_aabb().position.x + 0.03
	for si in m.get_surface_count():
		for v: Vector3 in m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
			if v.x < heel:
				pts.append(v)
				top = maxf(top, v.y)
	var sum := Vector3.ZERO
	var n := 0
	for v in pts:
		if v.y > top - 0.004:
			sum += v
			n += 1
	return sum / maxf(n, 1)


## How far in front of the feet the ball sits for this club.
func ball_offset() -> float:
	return ball_local.z


# ---------------------------------------------------------------------------
# Swing control (called by the game)
# ---------------------------------------------------------------------------

func address() -> void:
	phase = Phase.ADDRESS
	alpha = 0.0
	beta = 0.0
	power = 0.0
	impact_sent = false
	visible = true


func begin_backswing() -> void:
	phase = Phase.BACKSWING
	impact_sent = false


## During the backswing the power meter drives the pose directly.
func set_backswing(p: float) -> void:
	power = clampf(p, 0.0, 1.0)


func begin_downswing(finish_size: float) -> void:
	phase = Phase.DOWNSWING
	t = 0.0
	down_from_alpha = alpha
	down_from_beta = beta
	follow_target = finish_size


func top_alpha() -> float:
	return deg_to_rad(24.0) if is_putter else deg_to_rad(118.0)


## Freezes the golfer in one pose (used by tools/view_golfer.gd).
func debug_pose(a_deg: float, b_deg: float, ph := Phase.BACKSWING) -> void:
	frozen = true
	phase = ph
	alpha = deg_to_rad(a_deg)
	beta = deg_to_rad(b_deg)
	if ph == Phase.FINISH:
		follow_target = 1.0
		t = 1.0
	_apply_pose()


func _process(dt: float) -> void:
	if frozen:
		return
	idle_t += dt
	match phase:
		Phase.ADDRESS:
			# A small waggle so he doesn't look frozen.
			alpha = sin(idle_t * 1.3) * 0.015
			beta = 0.0
		Phase.BACKSWING:
			var a_target := power * top_alpha()
			var b_target := 0.0 if is_putter else deg_to_rad(120.0) * smoothstep(0.15, 0.85, power)
			alpha = lerpf(alpha, a_target, 1.0 - exp(-dt * 14.0))
			beta = lerpf(beta, b_target, 1.0 - exp(-dt * 11.0))
		Phase.DOWNSWING:
			var dur := 0.3 if is_putter else 0.26
			t += dt / dur
			var k := clampf(t, 0.0, 1.0)
			var e := k * k * (1.6 - 0.6 * k)   # speeds up into impact
			alpha = lerpf(down_from_alpha, 0.0, e)
			# Wrists hold their hinge, then release late ("lag").
			beta = down_from_beta * (1.0 - smoothstep(0.45, 1.0, k))
			if k >= 1.0:
				alpha = 0.0
				beta = 0.0
				phase = Phase.FOLLOW
				t = 0.0
				if not impact_sent:
					impact_sent = true
					impact.emit()
		Phase.FOLLOW:
			var dur := 0.45 if is_putter else 0.6
			t += dt / dur
			var k := clampf(t, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 2.4)
			var fa := -(deg_to_rad(28.0) if is_putter else deg_to_rad(160.0)) * follow_target
			var fb := 0.0 if is_putter else -deg_to_rad(75.0) * follow_target
			alpha = lerpf(0.0, fa, e)
			beta = lerpf(0.0, fb, smoothstep(0.1, 0.9, k))
			if k >= 1.0:
				phase = Phase.FINISH
		Phase.FINISH:
			# A slow breath while holding the finish.
			pass
	_apply_pose()


# ---------------------------------------------------------------------------
# Posing
# ---------------------------------------------------------------------------

## Body numbers for a swing position: hip and chest rotation, pelvis place.
func _posture(a: float, b: float) -> void:
	var x_hat := Vector3(1, 0, 0)
	# Finish: 0 until the follow-through, 1 at a full finish.
	_finish_k = 0.0 if is_putter else clampf(-a / deg_to_rad(160.0), 0.0, 1.0)
	var back_k := clampf(a / deg_to_rad(118.0), 0.0, 1.0)
	# Turning away from the target is a negative angle about +Y.
	var turn := -a * (0.12 if is_putter else 0.74)
	turn = clampf(turn, -1.6, 1.75)
	if is_putter:
		turn = clampf(turn, -0.1, 0.1)
	_turn = turn
	var hip_turn := turn * (0.45 if a > 0.0 else 0.8)
	# Bend from the hips at address, stand tall in the finish.
	var hinge := 0.36 if not is_putter else 0.46
	var chest_bend := 0.16 if not is_putter else 0.22
	var stand := smoothstep(0.35, 1.0, _finish_k)
	hinge = lerpf(hinge, 0.04, stand)
	chest_bend = lerpf(chest_bend, -0.06, stand)
	# A little side bend: away from the target at the top, toward the trail
	# side through impact (the "reverse C" is avoided on purpose).
	var side := 0.08 * back_k - 0.1 * clampf(-a / 1.2, 0.0, 1.0) * (1.0 - stand)
	_r_pelvis = Basis(x_hat, hinge) * Basis(Vector3.UP, hip_turn)
	_r_chest = Basis(x_hat, hinge + chest_bend) * Basis(Vector3.UP, turn) * Basis(Vector3(0, 0, 1), side)
	var shift := 0.0 if is_putter else clampf(-a * 0.045, -0.025, 0.09)
	var knee_drop := 0.05 if not is_putter else 0.04
	knee_drop = lerpf(knee_drop, 0.015, stand)
	_pelvis_pos = rest_global[0].origin + Vector3(shift, -knee_drop, -0.07 * (1.0 - stand) - 0.02)


## Poses the trunk only (no limbs). Used to measure the shoulders.
func _solve_trunk_only() -> void:
	for i in sk.get_bone_count():
		var p := parent_of[i]
		G[i] = rest_local[i] if p < 0 else G[p] * rest_local[i]
		if i == 0:
			G[0] = Transform3D(_r_pelvis * rest_global[0].basis, _pelvis_pos)
		elif _spine_weight(i) >= 0.0:
			var w := _spine_weight(i)
			var q := _r_pelvis.get_rotation_quaternion().slerp(_r_chest.get_rotation_quaternion(), w)
			G[i] = Transform3D(Basis(q) * rest_global[i].basis, G[i].origin)


func _spine_weight(i: int) -> float:
	match sk.get_bone_name(i):
		"spine05": return 0.15
		"spine04": return 0.35
		"spine03": return 0.6
		"spine02": return 0.85
		"spine01": return 1.0
	return -1.0


func _apply_pose() -> void:
	if not sk:
		return
	var x_hat := Vector3(1, 0, 0)
	_posture(alpha, beta)

	# Swing plane: arms then club, both turning in the plane of d and the target line.
	var d := (ball_local - aim_offset - pivot).normalized()
	_hands = pivot + arm_reach * (cos(alpha) * d - sin(alpha) * x_hat)
	_cdir = cos(alpha + beta) * d - sin(alpha + beta) * x_hat
	# The swing plane flattens a touch at the top and in the finish so the
	# hands go up over the shoulder instead of straight back.
	_wrist_l_target = _hands - _cdir * 0.07

	# Feet: planted, toes turned out a little. The trail heel comes up in
	# the finish and the foot rolls onto its toes.
	var stance := 0.17 if is_putter else 0.23
	_foot_l = Vector3(stance, ankle_h, -0.02)
	_foot_r = Vector3(-stance, ankle_h, -0.02) + Vector3(0.07, 0.09, 0.03) * _finish_k

	# Where the eyes look: at the ball until after impact, then down the
	# target line.
	var head_guess := pivot + Vector3(0, 0.28, 0.05)
	var to_ball := (ball_local - head_guess).normalized()
	var follow_k := 0.0
	if phase == Phase.FOLLOW:
		follow_k = smoothstep(0.15, 0.6, t)
	elif phase == Phase.FINISH:
		follow_k = 1.0
	if is_putter:
		follow_k *= 0.0
	_look = to_ball.lerp(Vector3(0.95, 0.12, 0.3).normalized(), follow_k).normalized()

	_solve()
	_place_club()


func _solve() -> void:
	var n := sk.get_bone_count()
	var lead_elbow := Vector3.ZERO
	var trail_elbow := Vector3.ZERO
	var knee_l := Vector3.ZERO
	var knee_r := Vector3.ZERO
	for i in n:
		var p := parent_of[i]
		var carried: Transform3D = rest_local[i] if p < 0 else G[p] * rest_local[i]
		var nm := sk.get_bone_name(i)
		var out := carried
		var w := _spine_weight(i)
		if i == 0:
			out = Transform3D(_r_pelvis * rest_global[0].basis, _pelvis_pos)
		elif w >= 0.0:
			var q := _r_pelvis.get_rotation_quaternion().slerp(_r_chest.get_rotation_quaternion(), w)
			out = Transform3D(Basis(q) * rest_global[i].basis, carried.origin)
		elif finger_curl.has(i):
			out = G[p] * Transform3D(rest_local[i].basis * Basis(Vector3(1, 0, 0), finger_curl[i]), rest_local[i].origin)
		else:
			match nm:
				"neck01":
					var face := _face_basis(_look)
					var rel := (face * _r_chest.inverse()).get_rotation_quaternion()
					var q := Quaternion.IDENTITY.slerp(rel, 0.45)
					out = Transform3D(Basis(q) * carried.basis, carried.origin)
				"head":
					out = Transform3D(_face_basis(_look) * rest_global[i].basis, carried.origin)
				"upperarm01.L":
					lead_elbow = _ik(carried.origin, _wrist_l_target, len_upper_arm, len_forearm,
						Vector3.DOWN * 0.6 + _r_chest * Vector3(0.5, 0.0, -0.4))
					out = _aim(carried, lead_elbow)
				"upperarm02.L":
					out = _aim(carried, lead_elbow)
				"lowerarm01.L", "lowerarm02.L":
					out = _aim(carried, _wrist_l_target)
				"wrist.L":
					out = _aim_dir(carried, _cdir, -0.35)
					# The club hangs from where the lead hand really is (if the
					# arm could not quite reach, the club follows the hand).
					grip_point = out.origin + _cdir * 0.07
					club_dir = _cdir
					_wrist_r_target = grip_point + _cdir * 0.055
				"upperarm01.R":
					trail_elbow = _ik(carried.origin, _wrist_r_target, len_upper_arm, len_forearm,
						Vector3.DOWN + _r_chest * Vector3(-0.35, 0.0, -0.35))
					out = _aim(carried, trail_elbow)
				"upperarm02.R":
					out = _aim(carried, trail_elbow)
				"lowerarm01.R", "lowerarm02.R":
					out = _aim(carried, _wrist_r_target)
				"wrist.R":
					out = _aim_dir(carried, _cdir, 0.35)
				"upperleg01.L":
					knee_l = _ik(carried.origin, _foot_l, len_thigh, len_shin, Vector3(0.25, 0.0, 1.0))
					out = _aim(carried, knee_l)
				"upperleg02.L":
					out = _aim(carried, knee_l)
				"lowerleg01.L", "lowerleg02.L":
					out = _aim(carried, _foot_l)
				"upperleg01.R":
					knee_r = _ik(carried.origin, _foot_r, len_thigh, len_shin, Vector3(-0.25 + _finish_k * 0.9, 0.0, 1.0))
					out = _aim(carried, knee_r)
				"upperleg02.R":
					out = _aim(carried, knee_r)
				"lowerleg01.R", "lowerleg02.R":
					out = _aim(carried, _foot_r)
				"foot.L":
					out = Transform3D(Basis(Vector3.UP, 0.32) * rest_global[i].basis, carried.origin)
				"foot.R":
					var roll := Basis(Vector3(1, 0, 0), 1.0 * _finish_k)
					out = Transform3D(Basis(Vector3.UP, -0.15 - 0.7 * _finish_k) * roll * rest_global[i].basis, carried.origin)
		G[i] = out
		var local := out if p < 0 else G[p].affine_inverse() * out
		sk.set_bone_pose_position(i, local.origin)
		sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


## Basis for the head looking along `f`: +Z forward, +X to his left.
func _face_basis(f: Vector3) -> Basis:
	var left := Vector3.UP.cross(f).normalized()
	return Basis(left, f.cross(left).normalized(), f.normalized())


## Turns a bone the shortest way so its Y axis points at `target`.
func _aim(carried: Transform3D, target: Vector3) -> Transform3D:
	return _aim_dir(carried, target - carried.origin, 0.0)


func _aim_dir(carried: Transform3D, dir: Vector3, twist: float) -> Transform3D:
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


## Two-bone IK: returns the middle joint (elbow/knee) position.
func _ik(a: Vector3, c: Vector3, l1: float, l2: float, hint: Vector3) -> Vector3:
	var ac := c - a
	var dist := clampf(ac.length(), 0.01, l1 + l2 - 0.001)
	var dir := ac.normalized()
	var x := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var bend := hint - dir * hint.dot(dir)
	if bend.length() < 1e-4:
		bend = Vector3.UP.cross(dir)
	return a + dir * x + bend.normalized() * h


func _place_club() -> void:
	var x_hat := Vector3(1, 0, 0)
	var top := grip_point - club_dir * 0.09
	var head := grip_point + club_dir * (club_len - 0.02)
	club_shaft.position = (top + head) * 0.5
	club_shaft.basis = _basis_along(head - top, (head - top).length())
	club_grip.position = top + club_dir * 0.13
	club_grip.basis = _basis_along(club_dir, 1.0)
	# Head: local X runs from heel to toe (out from the hosel, about level
	# with the ground at address), local Z is the face, looking at the target.
	var hx := x_hat - club_dir * x_hat.dot(club_dir)
	if hx.length() < 0.05:
		hx = Vector3(0, 0, 1) - club_dir * club_dir.z
	hx = hx.normalized()
	var hz := hx.cross(club_dir).normalized()
	# Turning the shaft by its address angle gives a toe that lies level
	# with the ground at address, so the sole sits flat.
	var toe := (club_dir * cos(head_lie) - hz * sin(head_lie)).normalized()
	var face := (hx - toe * hx.dot(toe)).normalized()
	# The Blender heads have toe +X, sole down and the face on -Z.
	var hb := Basis(toe, toe.cross(face), -face)
	club_head.basis = hb
	club_head.position = head - hb * head_attach


## Basis whose Y axis points along v and is scaled to `length`.
func _basis_along(v: Vector3, length: float) -> Basis:
	var y := v.normalized()
	var ref := Vector3(0, 0, 1) if absf(y.z) < 0.9 else Vector3(1, 0, 0)
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y * length, z)


## Where the club head is in world space (used for the swoosh trail).
func club_head_global() -> Vector3:
	return club_head.global_position
