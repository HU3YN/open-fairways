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
##
## How the body moves (golf biomechanics in a nutshell)
## -----------------------------------------------------
## * Address: the golfer is never perfectly still. He breathes, his weight
##   drifts a little between his feet, he waggles the club and glances down
##   the target line. All of that fades out the instant the swing starts.
## * Backswing: the shoulders turn about twice as far as the hips, weight
##   moves into the trail (right) side and the lead knee kicks in a little.
## * Downswing: the lower body goes first. The hips bump toward the target
##   and start to open while the shoulders are still turned away ("hips lead
##   shoulders"). The head stays back, behind the ball, until after impact.
##   At impact the hands are slightly ahead of the ball (forward shaft lean).
## * Finish: weight on the lead leg, trail heel up and the trail foot on its
##   toe, chest facing the target. He holds it for about 1.5 s, then relaxes.
##
## Every body number (hip turn, chest turn, sideways shift...) is worked out
## from smooth curves of time or swing angle, and each phase starts from
## exactly where the last one ended, so the pose never jumps.

signal impact

enum Phase { ADDRESS, BACKSWING, DOWNSWING, FOLLOW, FINISH, WALK }

var phase := Phase.ADDRESS
## Round 107: the game's quality (0 Balanced, 1 High, 2 Ultra), set before
## the golfer joins the tree; High and Ultra get the more realistic face
## (GolferModel.faces_hq). Tools that leave it at 0 get the Balanced look.
var quality := 0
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
var _ball_off_r := Vector3.ZERO     # trail ankle -> ball of the foot, in the rest pose
var _toe_r := {}                    # trail foot toe bones (first joint of each toe)
var _toe_l := {}                    # lead foot toe bones (round 71: kept flat while walking)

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
# Round 8: each hand points partway between its forearm and the shaft (the
# shaft runs across the palm, as in a real grip), so the wrist never bends
# more than a real wrist can. These hold last frame's forearm directions.
var _fore_l := Vector3.DOWN
var _fore_r := Vector3.DOWN
var _hd_axis_l := Vector3.ZERO   # round 79: the lead hand's last turn axis (see _hand_dir)
var HAND_BLEND := 0.5
const HAND_MAX_DEG := 42.0
var HAND_TWIST_L := -0.35
var HAND_TWIST_R := 1.4
var _foot_l := Vector3.ZERO
var _foot_r := Vector3.ZERO

# The body "state" for this frame. Every number here is set by
# _update_body() from the swing phase and then turned into bone rotations by
# _posture(). Keeping them in one place makes it easy to blend phases.
var b_hip := 0.0        # hip turn, radians (+ = open toward the target)
var b_chest := 0.0      # shoulder/chest turn, radians (+ = toward the target)
var b_shift := 0.0      # pelvis slide along the target line, metres (+ = toward target)
var b_side := 0.0       # side bend of the spine, radians (+ = lead shoulder up)
var b_stand := 0.0      # 0 = athletic address posture, 1 = standing tall (finish)
var b_heel := 0.0       # trail heel lift, 0..1 (1 = up on the toe)
var b_post := 0.0       # pelvis rises as the lead leg straightens ("posting"), metres
var b_knee_in := 0.0    # lead knee kicks in toward the ball in the backswing, 0..1
var b_hold := 1.0       # how firmly the head is held still, 0..1
var b_lean := 0.0       # forward shaft lean at impact, radians
var b_breath := 0.0     # chest rise from breathing, -1..1
var b_head_back := 0.0  # how far behind its address spot the head may drift, metres
var b_look_target := 0.0 # 0 = eyes on the ball, 1 = eyes down the target line

# Snapshots of the body at the top and at impact, so the next phase can start
# from exactly where the last one left off.
var _top := {}
var _imp := {}
var _fin := {}
var _neck_ref_x := 0.0   # where the neck sits along the target line at address
var _calibrating := false
var debug_reach := 0.0   # how far the lead wrist target is beyond the arm's length (m)
var _spine_chain: PackedInt32Array = []  # root -> ... -> neck01 bone indices
var _chains := {}                         # bone index -> its chain from the root
var _reach_target := Vector3.ZERO         # where the lead wrist must get to
var _reach_fix_w := 1.0                   # 0..1, bend over a little more if it can't

# Address idle: breathing, weight drift, waggles and glances.
var idle_w := 0.0        # 0..1, how much of the idle motion is shown
var _idle_rng := RandomNumberGenerator.new()
var _idle_event := ""    # "", "waggle" or "glance"
var _idle_event_t := 0.0 # seconds since the current event began
var _idle_next := 0.8    # idle_t at which the next event starts
var _idle_last := "glance"
var _idle_count := 0     # round 79: events since address; the gaps grow as he settles
var _glance := 0.0       # 0..1 head turn toward the target line
var _look_s := Vector3(0, -0.6, 1).normalized()  # smoothed head look (round 13)
var _look_dt := 0.0      # frame time for the head smoothing; 0 snaps it
const HEAD_MAX := 22.0   # degrees the chin may tuck below the chest's facing
var _wag_a := 0.0        # waggle: extra arm swing (rad)
var _wag_b := 0.0        # waggle: extra wrist hinge (rad)

# Finish and relax.
var _fin_alpha := 0.0
var _fin_beta := 0.0
const FINISH_HOLD := 1.5   # seconds the finish is held before relaxing
const RELAX_TIME := 1.4    # seconds to blend into the relaxed pose
const SETTLE_TIME := 1.6   # round 79: then the weight settles and the heel comes down

# Round 79: after the strike. A pure strike is held in the finish a moment
# longer (golfers pose a good one); a mishit is let go of early and the
# head drops with a small shake. The game reports the strike (set_strike)
# and, during the flight, where the ball is (watch) so the eyes follow it.
var _strike := 0.0           # -1 (mishit) .. 0 (ordinary) .. 1 (pure)
var _hold_s := FINISH_HOLD   # this shot's finish hold
var _relax_s := RELAX_TIME
var _watch := Vector3.INF    # the ball, in world space, while it flies
var _react := ""             # "", "bad" or "near_miss"
var _react_t := 0.0
var _react_at := 0.0         # _react_t at which the reaction starts

# Round 90: a little more life, all of it off the swing path. Nothing here
# runs between the first click of a swing and the finish, so the strike and
# the timing of input are untouched.
#  * Celebrations once the ball is in the hole: "pump" (a fist pump for a
#    birdie or better or a chip-in), "cap" (a long putt holed: he touches
#    the brim of his cap to the gallery), "touch" (a quick touch of the cap
#    for a putt holed for par). He straightens up out of his putting crouch
#    and holds the putter at his side.
#  * In the water or out of bounds: hands on hips while the head drops.
#  * The putting routine, before the first input on a putt of a few feet or
#    more: a look at the hole, two practice strokes beside the ball (the
#    putter head well inside the ball, never over it), another look.
#  * A pure strike holds the finish until the ball comes down.
#  * Taking his time over a full shot, he tugs the cuff of his glove with
#    the trail hand; the lead hand and the club head stay where they are.
## Round 113: "raise" (the fist thrust up high, a shake, then pulled down:
## an eagle, an ace, a long birdie putt), "point" (the arm straight out to
## the gallery in front of him, then a fist pump) and "wave" (a raised hand
## to the gallery, for a long putt holed for par) give the moments some
## variety.
const CELE_LEN := {"pump": 2.9, "cap": 3.3, "touch": 2.0, "raise": 3.6, "point": 3.1, "wave": 3.2}
var _cele := ""              # "", or a key of CELE_LEN
var _cele_t := 0.0
var _up_w := 0.0             # 0..1: straightened up after a celebration (until the next address)
var _hips := false           # the "bad" reaction puts the hands on the hips
var _arm_w := 0.0            # 0..1: how far the trail arm follows a gesture this frame
var _arm_wr := Vector3.ZERO  # the trail wrist's gesture target (golfer frame)
var _arm_hd := Vector3.UP    # the trail hand's direction in the gesture
var _glove_w := 0.0          # smoothed weight of the glove tug at address
var routine_putt := 0.0      # length (m) of the putt the routine is for; 0 = no routine
var _rt_t := -1.0            # seconds into the routine, -1 before it starts
var _rt_look := 0.0          # 0..1: looking at the hole
var _prac_w := 0.0           # 0..1: the putter is moved inside the ball for practice strokes
var routine_done := 0        # tests: routines played to the end
var _rt_dist := 0.0
var _hips_w := 0.0           # this frame's hands-on-hips weight


func _ready() -> void:
	model = GolferModel.instantiate(GolferModel.faces_hq(quality))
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
	# The trail foot pivots on the ball of the foot when the heel comes up.
	_ball_off_r = _rest_pos("toe3-1.R") - _rest_pos("foot.R")
	for f in range(1, 6):
		if bi.has("toe%d-1.R" % f):
			_toe_r[bi["toe%d-1.R" % f]] = true
		if bi.has("toe%d-1.L" % f):
			_toe_l[bi["toe%d-1.L" % f]] = true
	# Fingers wrap around the grip; thumbs bend less.
	for side in ["L", "R"]:
		for f in range(1, 6):
			for k in range(1, 4):
				var nm := "finger%d-%d.%s" % [f, k, side]
				if bi.has(nm):
					# Negative turns about the bone's X axis bend toward the palm.
					finger_curl[bi[nm]] = -(0.35 if f == 1 else [0.0, 1.05, 1.25, 0.95][k])
	# The chain of bones from the hips up to the neck, used to find where the
	# head is (so it can be held still through impact).
	for nm in ["root", "spine05", "spine04", "spine03", "spine02", "spine01", "neck01"]:
		_spine_chain.append(bi[nm])
	_make_roles()
	var seen := SeenCheck.new()
	seen.golfer = self
	seen.process_priority = 101
	# Round 104: also while the game is paused, where photo mode can turn
	# the camera round to him.
	seen.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(seen)
	_idle_rng.seed = 7151
	_make_club()
	set_club(club_index)
	_apply_pose()


func _rest_pos(name: String) -> Vector3:
	return rest_global[bi[name]].origin


# ---------------------------------------------------------------------------
# Club
# ---------------------------------------------------------------------------

## Round 13: dither the golfer (and his club) in or out; 1 = solid.
var fade := 1.0
var _fade_rate := 0.0
var _fade_delay := 0.0


## Fades the golfer in from nothing over `sec`, after `delay`.
func fade_in(sec: float, delay: float = 0.0) -> void:
	set_fade(0.0)
	_fade_delay = delay
	_fade_rate = 1.0 / maxf(sec, 0.05)


## Round 103: a fade-in still under way finishes within `sec` (the camera
## move into the stance was hurried); nothing happens if he is solid.
func hurry_fade(sec: float) -> void:
	if _fade_rate <= 0.0 or fade >= 1.0:
		return
	_fade_delay = 0.0
	_fade_rate = maxf(_fade_rate, (1.0 - fade) / maxf(sec, 0.05))


func set_fade(f: float) -> void:
	f = clampf(f, 0.0, 1.0)
	if is_equal_approx(f, fade):
		return
	fade = f
	var mi := GolferModel.find_mesh(model) if model else null
	if mi:
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s) as ShaderMaterial
			if m:
				m.set_shader_parameter("fade", f)
	if club_root:
		club_root.visible = f > 0.55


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
	# arms plus club just reach it. The idle motion is switched off while
	# measuring, so the ball is placed for the plain address pose.
	_calibrating = true
	_address_body()
	_posture()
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
	# Remember where the neck is at address: the head is held near here
	# until after impact.
	_neck_ref_x = _neck_point().x
	_calibrating = false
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
	t = 0.0
	impact_sent = false
	visible = true
	# Start the idle calm. Round 79: the first thing he does once set is
	# look down the line at the target, then the waggles follow.
	idle_w = 0.0
	_idle_event = ""
	_idle_next = idle_t + _idle_rng.randf_range(0.6, 1.1)
	_idle_last = "waggle"
	_idle_count = 0
	_strike = 0.0
	_hold_s = FINISH_HOLD
	_relax_s = RELAX_TIME
	_watch = Vector3.INF
	_react = ""
	_glance = 0.0
	_wag_a = 0.0
	_wag_b = 0.0
	_swivel = {"L": 0.0, "R": 0.0}
	_hand_push = Vector3.ZERO
	_tside = 0.0
	_torso_w = 0.0
	_cele = ""
	_up_w = 0.0
	_hips = false
	_glove_w = 0.0
	_rt_look = 0.0
	_prac_w = 0.0


func begin_backswing() -> void:
	phase = Phase.BACKSWING
	_alpha_v = 0.0
	_beta_v = 0.0
	impact_sent = false
	# The idle motion stops now; idle_w fades out over a few frames so the
	# head and club do not jump.
	_idle_event = ""
	stop_routine()


## Round 90: the putting routine for a putt of `dist` metres (call it once
## the golfer is placed for a new putt). It plays only until the player's
## first input; stop_routine() ends it at once.
func start_routine(dist: float) -> void:
	routine_putt = dist if is_putter else 0.0
	_rt_dist = dist
	_rt_t = -1.0


## Round 90: the player has touched something (aim, putt length, a swing):
## the routine ends here. Its weights fade out in a few frames with the
## idle, and the putter goes back behind the ball.
func stop_routine() -> void:
	if routine_putt > 0.0 and _rt_t >= 0.0:
		_idle_event = ""
		_idle_next = idle_t + 1.2
	routine_putt = 0.0
	_rt_t = -1.0


func routine_running() -> bool:
	return routine_putt > 0.0


## Round 90: a celebration once the ball is in the hole ("pump", "cap" or
## "touch"; see CELE_LEN). Only while he is in (or relaxing out of) his
## finish, so a hole finished some other way plays nothing.
func celebrate(kind: String) -> void:
	if phase != Phase.FINISH or not CELE_LEN.has(kind):
		return
	_cele = kind
	_cele_t = 0.0
	_react = ""


## During the backswing the power meter drives the pose directly.
func set_backswing(p: float) -> void:
	power = clampf(p, 0.0, 1.0)


func begin_downswing(finish_size: float) -> void:
	# Take a snapshot of the body at the top so the downswing starts exactly
	# from here (no jump), then start the downswing clock.
	_update_body()
	_top = _snapshot()
	phase = Phase.DOWNSWING
	t = 0.0
	down_from_alpha = alpha
	down_from_beta = beta
	follow_target = finish_size


## Round 79: how cleanly the ball was struck, -1 (well off the sweet spot)
## to 1 (pure). Call it at impact. A pure strike holds the finish longer;
## a poor one lets go of it early and the head drops.
func set_strike(q: float) -> void:
	_strike = 0.0 if is_putter else clampf(q, -1.0, 1.0)
	_hold_s = FINISH_HOLD + (0.9 * _strike if _strike > 0.0 else 0.95 * _strike)
	_relax_s = RELAX_TIME * (1.0 + 0.2 * minf(_strike, 0.0))
	_react = "bad" if _strike < -0.5 else ""
	_react_t = 0.0
	# It starts as he lets go of the finish (after the follow-through).
	_react_at = 0.6 + _hold_s


## Round 79: the ball in flight (world space). Once his head comes up after
## impact his eyes follow it instead of a fixed point down the line.
func watch(p: Vector3, airborne := false) -> void:
	_watch = p
	# Round 90: a pure full swing holds the finish while the ball is still
	# in the air (up to 7 s), then lets go of it as usual. Only extended
	# before the relax has begun, so the pose never jumps back.
	if airborne and _strike >= 0.4 and not is_putter and phase == Phase.FINISH and t < _hold_s:
		_hold_s = minf(maxf(_hold_s, t + 0.3), 7.0)


## Round 79: a reaction once the result is known while he still holds his
## finish: "near_miss" (a putt that just missed) tips the head back.
## Round 90: "water" (in the water or out of bounds) is the "bad" head drop
## with the hands on the hips; "bad" also comes after a missed short putt.
func react(kind: String) -> void:
	if phase != Phase.FINISH:
		return
	var hips := kind == "water"
	if hips:
		kind = "bad"
	if kind == "near_miss" or kind == "bad":
		if kind == _react and _react_t < _react_at + 4.0:
			_hips = _hips or hips
			return   # already reacting
		_react = kind
		_react_t = 0.0
		_react_at = 0.15
		_hips = hips


func top_alpha() -> float:
	return deg_to_rad(24.0) if is_putter else deg_to_rad(118.0)


## Freezes the golfer in one pose (used by tools/view_golfer.gd).
## For DOWNSWING the swing angle also sets how far through the downswing he
## is (a_deg = 0 is the moment of impact).
func debug_pose(a_deg: float, b_deg: float, ph := Phase.BACKSWING) -> void:
	frozen = true
	idle_w = 0.0
	_glance = 0.0
	_wag_a = 0.0
	_wag_b = 0.0
	if ph == Phase.DOWNSWING:
		phase = Phase.BACKSWING
		alpha = top_alpha()
		beta = 0.0 if is_putter else deg_to_rad(120.0)
		power = 1.0
		begin_downswing(1.0)
		t = clampf(1.0 - deg_to_rad(a_deg) / top_alpha(), 0.0, 1.0)
	phase = ph
	alpha = deg_to_rad(a_deg)
	beta = deg_to_rad(b_deg)
	if ph == Phase.FINISH:
		follow_target = 1.0
		t = 0.0
		_fin_alpha = alpha
		_fin_beta = beta
		_imp = _impact_body(1.0)
		_fin = _finish_body(1.0)
	# Twice, so the hands settle (they use the forearms of the last solve).
	_apply_pose()
	_apply_pose()


## Runs the golfer's clock forward by dt seconds without the scene tree.
## tools/view_golfer.gd uses it to render frames of the idle and the swing.
func debug_advance(dt: float) -> void:
	_tick(dt)


var _alpha_v := 0.0
var _beta_v := 0.0


## Critically damped spring for one number. Returns (new value, new speed).
static func _damp_f(cur: float, target: float, vel: float, smooth: float, dt: float) -> Vector2:
	var omega := 2.0 / maxf(smooth, 0.0001)
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - target
	var tmp := (vel + omega * change) * dt
	return Vector2(target + (change + tmp) * e, (vel - omega * tmp) * e)


func _process(dt: float) -> void:
	if _fade_rate > 0.0:
		if _fade_delay > 0.0:
			_fade_delay -= dt
		else:
			set_fade(fade + dt * _fade_rate)
			if fade >= 1.0:
				_fade_rate = 0.0
	if frozen:
		return
	_tick(dt)


func _tick(dt: float) -> void:
	idle_t += dt
	if _react != "":
		_react_t += dt
	if _cele != "":
		_cele_t += dt
		_up_w = move_toward(_up_w, 1.0, dt * 1.8)
		if _cele_t >= float(CELE_LEN[_cele]):
			_cele = ""
	# Fade the idle in slowly at address and out fast once the swing starts.
	if phase == Phase.ADDRESS:
		idle_w = move_toward(idle_w, 1.0, dt * 1.5)
	else:
		idle_w = lerpf(idle_w, 0.0, 1.0 - exp(-dt * 18.0))
	_update_idle(dt)
	_look_dt = dt
	_pose_dt = dt
	if phase == Phase.WALK:
		_walk_step(dt)
	match phase:
		Phase.WALK:
			alpha = 0.0
			beta = 0.0
		Phase.ADDRESS:
			# Only the waggle moves the club at address.
			alpha = _wag_a * idle_w
			beta = _wag_b * idle_w
		Phase.BACKSWING:
			var a_target := power * top_alpha()
			var b_target := 0.0 if is_putter else deg_to_rad(120.0) * smoothstep(0.15, 0.85, power)
			# Round 9: springs instead of a plain lag, so the club eases in
			# and out when the power marker turns at the top or bottom.
			var ra := _damp_f(alpha, a_target, _alpha_v, 0.11, dt)
			alpha = ra.x
			_alpha_v = ra.y
			var rb := _damp_f(beta, b_target, _beta_v, 0.13, dt)
			beta = rb.x
			_beta_v = rb.y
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
				_update_body()
				_imp = _snapshot()
				_fin = _finish_body(follow_target)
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
			alpha = lerpf(0.0, _follow_alpha(), e)
			beta = lerpf(0.0, _follow_beta(), smoothstep(0.1, 0.9, k))
			if k >= 1.0:
				phase = Phase.FINISH
				t = 0.0
				_fin_alpha = alpha
				_fin_beta = beta
		Phase.FINISH:
			# Hold the finish; _apply_pose() then blends into a relaxed pose.
			t += dt
			alpha = _fin_alpha
			beta = _fin_beta
	if _unseen:
		_pose_pending = true
		_skipped_dt += dt
	else:
		_apply_pose()


# Round 99: while he can't be seen (hidden, or well away from the picture)
# his pose isn't worked out every frame. It is brought up to date the
# moment he could be seen again, before that frame is drawn: by a check
# that runs after the camera has moved (process priority 101, the camera
# rig is 100), or as soon as he is shown.
const SEEN_R := 40.0      # metres round him: room for his shadow on a low sun
const SEEN_DROP := 15.0   # and for his reflection in water this far below him
var _unseen := false
var _pose_pending := false
var _skipped_dt := 0.0


class SeenCheck extends Node:
	var golfer: Golfer

	func _process(_dt: float) -> void:
		golfer._check_seen()


func _check_seen() -> void:
	_unseen = not _maybe_seen()
	if not _unseen and _pose_pending:
		_catch_up()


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


## The pose as it would be now: the eyes and hands that ease toward their
## targets ease over all the time he went unseen.
func _catch_up() -> void:
	_pose_pending = false
	_look_dt = _skipped_dt
	_pose_dt = _skipped_dt
	_skipped_dt = 0.0
	_apply_pose()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _pose_pending and is_visible_in_tree():
		_catch_up()


func _follow_alpha() -> float:
	return -(deg_to_rad(28.0) if is_putter else deg_to_rad(160.0)) * follow_target


func _follow_beta() -> float:
	return 0.0 if is_putter else -deg_to_rad(75.0) * follow_target


## 0..1: how far the golfer has relaxed out of his finish.
func _relax_k() -> float:
	if phase != Phase.FINISH:
		return 0.0
	return smoothstep(0.0, 1.0, (t - _hold_s) / _relax_s)


## Round 79: 0..1, how far he has settled after relaxing (heel down, weight
## back between the feet, hips and chest unwound a little more).
func _settle_k() -> float:
	if phase != Phase.FINISH or is_putter:
		return 0.0
	return smoothstep(0.0, 1.0, (t - _hold_s - _relax_s * 0.7) / SETTLE_TIME)


# ---------------------------------------------------------------------------
# Address idle
# ---------------------------------------------------------------------------

## Schedules the little things a golfer does while settling over the ball:
## a couple of waggles of the club, then a glance down the target line, and
## so on, with a random pause between them.
func _update_idle(dt: float) -> void:
	# Round 90: the glove tug and the routine's weights ease out quickly
	# (together with idle_w) whenever they are not wanted.
	var glove_want := 0.0
	if phase != Phase.ADDRESS or _calibrating:
		# Eyes back to the ball quickly but smoothly (about a tenth of a second).
		_glance = lerpf(_glance, 0.0, 1.0 - exp(-dt * 9.0))
		_wag_a = 0.0
		_wag_b = 0.0
		_glove_w = lerpf(_glove_w, 0.0, 1.0 - exp(-dt * 16.0))
		_rt_look = lerpf(_rt_look, 0.0, 1.0 - exp(-dt * 16.0))
		_prac_w = lerpf(_prac_w, 0.0, 1.0 - exp(-dt * 16.0))
		return
	if routine_putt > 0.0:
		_glance = 0.0
		_routine(dt)
		return
	_rt_look = lerpf(_rt_look, 0.0, 1.0 - exp(-dt * 10.0))
	_prac_w = lerpf(_prac_w, 0.0, 1.0 - exp(-dt * 10.0))
	if _idle_event == "" and idle_t >= _idle_next:
		_idle_event = "glance" if _idle_last == "waggle" else "waggle"
		# Round 90: after a few looks and waggles, now and then a tug at
		# the glove (full shots only: the putter grip is held throughout).
		if not is_putter and _idle_count >= 3 and _idle_count % 4 == 3:
			_idle_event = "glove"
		_idle_event_t = 0.0
	_glance = 0.0
	_wag_a = 0.0
	_wag_b = 0.0
	if _idle_event == "glove":
		var sg := _idle_event_t + dt
		glove_want = smoothstep(0.0, 0.4, sg) * (1.0 - smoothstep(1.5, 1.95, sg))
	_glove_w = lerpf(_glove_w, glove_want, 1.0 - exp(-dt * 16.0))
	if _idle_event == "":
		return
	_idle_event_t += dt
	var s := _idle_event_t
	var length := 0.0
	if _idle_event == "waggle":
		# Two waggles: mostly a hinge of the wrists that takes the club head
		# back a hand's width, with a little arm swing, then a small forward press.
		length = 1.5
		var w := 0.0
		if s < 1.3:
			w = pow(sin(PI * fmod(s, 0.65) / 0.65), 2.0)
		var press := sin(PI * clampf((s - 1.25) / 0.25, 0.0, 1.0)) * 0.6
		_wag_a = 0.03 * w - 0.015 * press
		_wag_b = (0.0 if is_putter else 0.2) * w
	elif _idle_event == "glove":
		length = 2.0
	else:
		# Turn the head (not lift it) to look down the target line, hold,
		# then look back at the ball.
		length = 2.0
		_glance = smoothstep(0.0, 0.6, s) * (1.0 - smoothstep(1.3, 1.95, s)) * idle_w
	if s >= length:
		_idle_last = _idle_event
		_idle_event = ""
		# Round 79: a look and a couple of waggles come quickly; after that
		# he is mostly still over the ball while the player takes their time.
		_idle_count += 1
		var gap := 1.0 + 0.45 * float(maxi(_idle_count - 2, 0))
		_idle_next = idle_t + _idle_rng.randf_range(1.2, 2.8) * minf(gap, 2.6)


## Round 90: the putting routine, played over the ball before the first
## input: a look at the hole, two practice strokes with the putter head
## moved well inside the ball (toward his feet), a second look at the hole,
## then the putter goes back behind the ball and the usual idle carries on.
## The practice strokes swing along the target line, sized to the putt.
const RT_LOOK1 := Vector2(0.35, 1.9)    # seconds: start and end of the first look
const RT_PRAC := Vector2(2.15, 4.75)    # practice strokes (the putter goes in and out)
const RT_LOOK2 := Vector2(4.95, 6.45)   # the second look
const RT_END := 6.7


func _routine(dt: float) -> void:
	_rt_t = maxf(_rt_t, 0.0) + dt
	var s := _rt_t
	var look := smoothstep(RT_LOOK1.x, RT_LOOK1.x + 0.45, s) * (1.0 - smoothstep(RT_LOOK1.y - 0.4, RT_LOOK1.y, s))
	look += smoothstep(RT_LOOK2.x, RT_LOOK2.x + 0.45, s) * (1.0 - smoothstep(RT_LOOK2.y - 0.4, RT_LOOK2.y, s))
	_rt_look = look
	_prac_w = smoothstep(RT_PRAC.x, RT_PRAC.x + 0.4, s) * (1.0 - smoothstep(RT_PRAC.y - 0.45, RT_PRAC.y, s))
	# Two strokes of 0.85 s once the putter is inside the ball: back, then
	# through, a little longer through than back.
	var amp := clampf(0.05 + 0.012 * routine_putt, 0.07, 0.24)
	var u := (s - RT_PRAC.x - 0.45) / 0.85
	var a := 0.0
	if u > 0.0 and u < 2.0:
		var f := fmod(u, 1.0)
		a = sin(TAU * f) * (1.0 if f < 0.5 else 1.25)
	_wag_a = amp * a * _prac_w
	_wag_b = 0.0
	if s >= RT_END:
		routine_putt = 0.0
		_rt_t = -1.0
		routine_done += 1
		_idle_event = ""
		_idle_last = "glance"
		_idle_next = idle_t + 1.4


# ---------------------------------------------------------------------------
# Body curves for each phase
# ---------------------------------------------------------------------------

func _snapshot() -> Dictionary:
	return {"hip": b_hip, "chest": b_chest, "shift": b_shift, "side": b_side,
		"stand": b_stand, "heel": b_heel, "post": b_post, "knee_in": b_knee_in,
		"lean": b_lean, "head_back": b_head_back}


func _set_body(d: Dictionary) -> void:
	b_hip = d["hip"]
	b_chest = d["chest"]
	b_shift = d["shift"]
	b_side = d["side"]
	b_stand = d["stand"]
	b_heel = d["heel"]
	b_post = d["post"]
	b_knee_in = d["knee_in"]
	b_lean = d["lean"]
	b_head_back = d["head_back"]


## Blends two body snapshots (w = 0 gives a, 1 gives b).
func _mix(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := {}
	for key in a:
		out[key] = lerpf(a[key], b[key], w)
	return out


func _address_body() -> void:
	b_hip = 0.0
	b_chest = 0.0
	b_shift = 0.0
	b_side = 0.0
	b_stand = 0.0
	b_heel = 0.0
	b_post = 0.0
	b_knee_in = 0.0
	b_hold = 1.0
	b_lean = 0.0
	b_breath = 0.0
	b_head_back = 0.0
	b_look_target = 0.0


## Body at the backswing angle a: the chest turns away about 0.74 times the
## arm swing, the hips about half as much, weight moves to the trail side.
func _backswing_body(a: float) -> void:
	var back_k := clampf(a / deg_to_rad(118.0), 0.0, 1.0)
	if is_putter:
		# Putting is a rocking of the shoulders; the hips stay quiet.
		b_chest = clampf(-a * 0.12, -0.1, 0.1)
		b_hip = 0.0
		b_shift = 0.0
		return
	b_chest = -a * 0.74
	b_hip = b_chest * 0.45
	# Pelvis slides a touch to the trail side; the pressure goes there too.
	b_shift = -0.022 * smoothstep(0.0, 0.8, back_k)
	# Upper body tilts away from the target at the top.
	b_side = 0.08 * back_k
	b_knee_in = smoothstep(0.1, 0.9, back_k)
	b_head_back = 0.025 * back_k


## Body at impact for a swing of size pw (0..1).
func _impact_body(pw: float) -> Dictionary:
	if is_putter:
		return {"hip": 0.0, "chest": 0.0, "shift": 0.0, "side": 0.0, "stand": 0.0,
			"heel": 0.0, "post": 0.0, "knee_in": 0.0, "lean": 0.03, "head_back": 0.0}
	return {
		"hip": 0.62 * pw,        # hips about 35 degrees open
		"chest": 0.2 * pw,       # shoulders only just open
		"shift": 0.085 * pw,     # pelvis bumped toward the target
		"side": -0.02 * pw,
		"stand": 0.0,
		"heel": 0.18 * pw,       # trail heel just starting to peel off the ground
		"post": 0.02 * pw,       # lead leg straightening
		"knee_in": 0.0,
		"lean": (0.05 if club_index == 0 else 0.11) * pw,  # hands ahead of the ball
		"head_back": 0.02 * pw,
	}


## Body at the finish for a finish size ft (0..1, small for chips).
func _finish_body(ft: float) -> Dictionary:
	if is_putter:
		var d := _impact_body(0.0)
		d["lean"] = 0.0
		return d
	return {
		"hip": 1.42 * ft,        # belt buckle facing the target
		"chest": 1.78 * ft,      # chest facing (a little past) the target
		"shift": 0.12 * ft,      # weight right over the lead foot
		"side": -0.03 * ft,
		"stand": ft,
		"heel": ft,              # up on the trail toe
		"post": 0.02 * ft,
		"knee_in": 0.0,
		"lean": 0.0,
		"head_back": 0.0,
	}


## Works out the body numbers for this frame from the phase and its clock.
func _update_body() -> void:
	b_hold = 1.0
	b_look_target = 0.0
	match phase:
		Phase.ADDRESS, Phase.WALK:
			_address_body()
		Phase.BACKSWING:
			_address_body()
			_backswing_body(alpha)
		Phase.DOWNSWING:
			var k := clampf(t, 0.0, 1.0)
			var pw := clampf(down_from_alpha / top_alpha(), 0.25, 1.0)
			var imp := _impact_body(pw)
			if _top.is_empty():
				_top = imp
			# How far the arms have come down (0 at the top, 1 at impact).
			var e_arms := 1.0 - alpha / maxf(down_from_alpha, 0.001)
			var d := _mix(_top, imp, e_arms)
			# The hips and the slide toward the target start first and get
			# there early; the chest only follows the arms.
			var e_hips := 1.0 - pow(1.0 - k, 2.5)
			var e_bump := 1.0 - pow(1.0 - k, 3.2)
			d["hip"] = lerpf(_top["hip"], imp["hip"], e_hips)
			d["shift"] = lerpf(_top["shift"], imp["shift"], e_bump)
			d["post"] = imp["post"] * smoothstep(0.5, 1.0, k)
			d["heel"] = imp["heel"] * smoothstep(0.6, 1.0, k)
			d["lean"] = imp["lean"] * smoothstep(0.45, 1.0, k)
			d["knee_in"] = _top["knee_in"] * (1.0 - e_hips)
			_set_body(d)
		Phase.FOLLOW:
			var k := clampf(t, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 2.4)
			var d := _mix(_imp, _fin, e)
			d["hip"] = lerpf(_imp["hip"], _fin["hip"], 1.0 - pow(1.0 - k, 2.8))
			d["stand"] = _fin["stand"] * smoothstep(0.25, 1.0, e)
			d["heel"] = lerpf(_imp["heel"], _fin["heel"], smoothstep(0.0, 0.7, k))
			d["lean"] = _imp["lean"] * (1.0 - smoothstep(0.0, 0.3, k))
			_set_body(d)
			# Head stays down through the strike, then turns to watch the ball.
			b_hold = 1.0 - smoothstep(0.08, 0.45, k)
			b_look_target = 0.0 if is_putter else smoothstep(0.15, 0.6, k)
		Phase.FINISH:
			_set_body(_fin)
			b_hold = 0.0
			b_look_target = 1.0
			if is_putter:
				# A putter's head stays down, then turns to follow the roll.
				b_hold = 1.0 - smoothstep(0.3, 0.8, t)
				b_look_target = smoothstep(0.3, 0.9, t)
			# Relax: the chest unwinds a little and the weight settles.
			var r := _relax_k()
			b_chest = lerpf(b_chest, b_chest * 0.82, r)
			b_hip = lerpf(b_hip, b_hip * 0.92, r)
			b_shift = lerpf(b_shift, b_shift * 0.85, r)
			b_heel = lerpf(b_heel, b_heel * 0.85, r)
			# Round 79: then he settles instead of standing frozen: the hips
			# and chest unwind a little more, the weight eases back between
			# the feet and the trail heel comes down onto the ground.
			var st := _settle_k()
			if st > 0.0:
				b_chest = lerpf(b_chest, b_chest * 0.8, st)
				b_hip = lerpf(b_hip, b_hip * 0.78, st)
				b_shift = lerpf(b_shift, b_shift * 0.6, st)
				b_heel = lerpf(b_heel, b_heel * 0.42, st)
				# Weight drifts slowly between the feet.
				b_shift += st * (0.006 * sin(idle_t * 0.5) + 0.003 * sin(idle_t * 1.21 + 0.7))
				b_chest += st * 0.025 * sin(idle_t * 0.37 + 1.1)
			# Round 90: a celebration straightens him up (out of the putting
			# crouch too) and he stays up until the next address.
			if _up_w > 0.0:
				var uw := smoothstep(0.0, 1.0, _up_w)
				b_stand = lerpf(b_stand, maxf(b_stand, 0.9), uw)
				b_heel = lerpf(b_heel, b_heel * 0.4, uw)
				b_hold = lerpf(b_hold, 0.0, uw)
	# Breathing: a slow rise and fall of the chest at address and while
	# holding the finish.
	var breath_w := idle_w
	if phase == Phase.FINISH:
		breath_w = smoothstep(0.2, 0.9, t)
	if _calibrating:
		breath_w = 0.0
	b_breath = sin(idle_t * TAU / 4.3) * breath_w
	# Tiny drift of weight between the feet at address.
	if not _calibrating:
		b_shift += idle_w * (0.0055 * sin(idle_t * 0.43) + 0.0025 * sin(idle_t * 1.13 + 1.3))


# ---------------------------------------------------------------------------
# Posing
# ---------------------------------------------------------------------------

## Turns the body numbers into a pelvis rotation, a chest rotation and a
## pelvis position.
func _posture() -> void:
	var x_hat := Vector3(1, 0, 0)
	var stand := smoothstep(0.35, 1.0, b_stand)
	# Bend from the hips at address, stand tall in the finish.
	var hinge := 0.36 if not is_putter else 0.46
	var chest_bend := 0.16 if not is_putter else 0.22
	hinge = lerpf(hinge, 0.04, stand)
	chest_bend = lerpf(chest_bend, -0.06, stand)
	# Breathing in lifts the chest: it straightens a touch.
	chest_bend -= 0.012 * b_breath
	_r_pelvis = Basis(x_hat, hinge) * Basis(Vector3.UP, b_hip)
	_r_chest = Basis(x_hat, hinge + chest_bend) * Basis(Vector3.UP, b_chest) * Basis(Vector3(0, 0, 1), b_side)
	var knee_drop := 0.05 if not is_putter else 0.04
	knee_drop = lerpf(knee_drop, 0.015, stand) - b_post
	_pelvis_pos = rest_global[0].origin + Vector3(b_shift, -knee_drop, -0.07 * (1.0 - stand) - 0.02)
	# Keep the head still: tilt the upper body sideways (in the world's
	# front-on plane) so the neck stays where it was at address, minus the
	# small drift allowed by b_head_back. Two quick secant steps solve it.
	if b_hold > 0.001 and not _calibrating:
		var want := _neck_ref_x - b_head_back
		var base := _r_chest
		var c0 := 0.0
		var x0 := _neck_point().x - want
		var c1 := 0.08
		_r_chest = Basis(Vector3(0, 0, 1), c1) * base
		var x1 := _neck_point().x - want
		for _i in 2:
			if absf(x1 - x0) < 1e-6:
				break
			var c2 := c1 - x1 * (c1 - c0) / (x1 - x0)
			c2 = clampf(c2, -0.35, 0.35)
			c0 = c1
			x0 = x1
			c1 = c2
			_r_chest = Basis(Vector3(0, 0, 1), c1) * base
			x1 = _neck_point().x - want
		_r_chest = Basis(Vector3(0, 0, 1), c1 * b_hold) * base
	# Keep the lead arm able to reach the club. Turning the hips open, the
	# slide toward the target and the tilt that keeps the head back all lift
	# the lead shoulder away from the hands. Golfers stay "in their posture"
	# through impact, so bend forward from the hips a little more until the
	# lead wrist target is within the arm's reach again.
	if _reach_fix_w > 0.0 and not _calibrating:
		var sh: int = bi["upperarm01.L"]
		# A few millimetres of slack: at address the arm is already as long
		# as it can be, and the club simply hangs from the hand.
		var arm := len_upper_arm + len_forearm + 0.006
		var e0 := _trunk_point(sh).distance_to(_reach_target) - arm
		if e0 > 0.0:
			var base2 := _r_chest
			var pel := _pelvis_pos
			# Bend about the hip joint line (world X) and drop the pelvis a
			# little (more knee flex), split between the two.
			var bend := func(k: float) -> void:
				_r_chest = Basis(Vector3(1, 0, 0), k) * base2
				_pelvis_pos = pel + Vector3(0, -0.25 * k, 0)
			var k0 := 0.0
			var k1 := 0.06
			bend.call(k1)
			var e1 := _trunk_point(sh).distance_to(_reach_target) - arm
			for _i in 3:
				if absf(e1 - e0) < 1e-6:
					break
				var k2 := clampf(k1 - e1 * (k1 - k0) / (e1 - e0), 0.0, 0.25)
				k0 = k1
				e0 = e1
				k1 = k2
				bend.call(k1)
				e1 = _trunk_point(sh).distance_to(_reach_target) - arm
			bend.call(k1 * _reach_fix_w)


## Where the neck (bottom of the head) is for the current pelvis and chest
## rotations.
func _neck_point() -> Vector3:
	return _trunk_point(_spine_chain[_spine_chain.size() - 1])


## Where bone i starts, for the current pelvis and chest rotations, found by
## walking down from the hips through its parents. Only the trunk is posed
## here (arms and legs hang as in the rest pose), which is all we need for
## the neck and the shoulders.
func _trunk_point(i: int) -> Vector3:
	if not _chains.has(i):
		var c: PackedInt32Array = []
		var j := i
		while j >= 0:
			c.insert(0, j)
			j = parent_of[j]
		_chains[i] = c
	var chain: PackedInt32Array = _chains[i]
	var qp := _r_pelvis.get_rotation_quaternion()
	var qc := _r_chest.get_rotation_quaternion()
	var g := Transform3D(_r_pelvis * rest_global[0].basis, _pelvis_pos)
	for n in range(1, chain.size()):
		var b := chain[n]
		var pos := g * rest_local[b].origin
		var w := _spine_weight(b)
		if w >= 0.0:
			g = Transform3D(Basis(qp.slerp(qc, w)) * rest_global[b].basis, pos)
		else:
			g = Transform3D(g.basis * rest_local[b].basis, pos)
	return g.origin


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
	return _spine_w[i]


const SPINE_W := {"spine05": 0.15, "spine04": 0.35, "spine03": 0.6, "spine02": 0.85, "spine01": 1.0}

## Round 99: what _solve() does with each bone, worked out once from the
## bone names (it used to look each name up and compare it with every case,
## for all 163 bones, every frame).
enum Role { PASS, ROOT, SPINE, FINGER, TOE_R, TOE_L, NECK, HEAD,
	UARM1_L, UARM2_L, LARM_L, WRIST_L, UARM1_R, UARM2_R, LARM_R, WRIST_R,
	ULEG1_L, ULEG2_L, LLEG_L, ULEG1_R, ULEG2_R, LLEG_R, FOOT_L, FOOT_R }
const ROLE_OF := {"neck01": Role.NECK, "head": Role.HEAD,
	"upperarm01.L": Role.UARM1_L, "upperarm02.L": Role.UARM2_L, "lowerarm01.L": Role.LARM_L, "lowerarm02.L": Role.LARM_L, "wrist.L": Role.WRIST_L,
	"upperarm01.R": Role.UARM1_R, "upperarm02.R": Role.UARM2_R, "lowerarm01.R": Role.LARM_R, "lowerarm02.R": Role.LARM_R, "wrist.R": Role.WRIST_R,
	"upperleg01.L": Role.ULEG1_L, "upperleg02.L": Role.ULEG2_L, "lowerleg01.L": Role.LLEG_L, "lowerleg02.L": Role.LLEG_L,
	"upperleg01.R": Role.ULEG1_R, "upperleg02.R": Role.ULEG2_R, "lowerleg01.R": Role.LLEG_R, "lowerleg02.R": Role.LLEG_R,
	"foot.L": Role.FOOT_L, "foot.R": Role.FOOT_R}
var _role := PackedInt32Array()
var _spine_w := PackedFloat32Array()
## The bone's local pose when it simply follows its parent (its rest pose,
## or the curled finger); _fixed[i] is 1 while the skeleton already holds it,
## so it is not written again every frame.
var _fixed_local: Array[Transform3D] = []
var _fixed := PackedByteArray()
var _skip := PackedByteArray()


func _make_roles() -> void:
	var n := sk.get_bone_count()
	_role.resize(n)
	_spine_w.resize(n)
	_fixed.resize(n)
	_fixed.fill(0)
	_fixed_local.resize(n)
	for i in n:
		var nm := sk.get_bone_name(i)
		_spine_w[i] = float(SPINE_W.get(nm, -1.0))
		_fixed_local[i] = rest_local[i]
		var r: int = ROLE_OF.get(nm, Role.PASS)
		if i == 0:
			r = Role.ROOT
		elif _spine_w[i] >= 0.0:
			r = Role.SPINE
		elif finger_curl.has(i):
			r = Role.FINGER
			_fixed_local[i] = Transform3D(rest_local[i].basis * Basis(Vector3(1, 0, 0), finger_curl[i]), rest_local[i].origin)
		elif _toe_r.has(i):
			r = Role.TOE_R
		elif _toe_l.has(i):
			r = Role.TOE_L
		_role[i] = r
	# Bones whose whole branch only follows along (the face, fingers, toe
	# tips): once written, nothing in them ever changes, and nothing reads
	# where they are, so _solve() skips them altogether.
	var moves := PackedByteArray()
	moves.resize(n)
	moves.fill(0)
	_skip.resize(n)
	for i in range(n - 1, -1, -1):
		if not (_role[i] == Role.PASS or _role[i] == Role.FINGER):
			moves[i] = 1
		if moves[i] == 1 and parent_of[i] >= 0:
			moves[parent_of[i]] = 1
		_skip[i] = 1 if moves[i] == 0 and parent_of[i] >= 0 else 0


func _apply_pose() -> void:
	if not sk:
		return
	var x_hat := Vector3(1, 0, 0)
	_update_body()

	# Swing plane: arms then club, both turning in the plane of d and the
	# target line. Forward shaft lean at impact: the arms run a little ahead
	# (toward the target) and the club tilts back by the matching amount so
	# the head still meets the ball.
	var d := (ball_local - aim_offset - pivot).normalized()
	var a_arms := alpha - b_lean
	var lean_club := asin(clampf(arm_reach / club_len * sin(b_lean), -1.0, 1.0))
	var a_club := alpha + beta + lean_club
	# Lengthen the reach very slightly so the head is not short of the ball.
	var reach := arm_reach
	if b_lean > 0.0:
		reach = (arm_reach + club_len - club_len * cos(lean_club)) / cos(b_lean)
	# Round 90: practice strokes in the putting routine: the plane is aimed
	# 12 cm inside the ball (toward his feet) and the arms bend a touch, so
	# the putter swings beside the ball, never over it. At address only
	# (it eases out with the idle in the first frames of a backswing).
	var pw := _prac_w * idle_w if (phase == Phase.ADDRESS or phase == Phase.BACKSWING) else 0.0
	if pw > 0.001:
		var bl := ball_local - aim_offset
		var pp := bl + Vector3(0.0, 0.012, -0.12)
		d = d.slerp((pp - pivot).normalized(), pw).normalized()
		reach -= ((bl - pivot).length() - (pp - pivot).length()) * pw
	_hands = pivot + reach * (cos(a_arms) * d - sin(a_arms) * x_hat)
	_cdir = cos(a_club) * d - sin(a_club) * x_hat

	# The body, made to keep the hands within reach (not needed once he is
	# relaxing after the finish, where the hands move to the body instead).
	_reach_target = _hands - _hand_dir(_fore_l, _cdir, true) * 0.07
	# It only matters near the ball: in the middle of the swing nobody can
	# see a centimetre, so the fix fades out as the arms swing up.
	_reach_fix_w = (1.0 - _relax_k()) * (1.0 - smoothstep(0.2, 0.7, absf(alpha)))
	_posture()
	var wk := _walk_on()
	if wk:
		_walk_trunk()

	# Relax after the finish: the hands come down in front of the belt and
	# the club hangs down toward the ground, held loosely. The hands travel
	# on a slight outward curve so they pass in front of the face, not
	# through it.
	var r := _relax_k()
	if r > 0.0 and not is_putter:
		var fwd := Basis(Vector3.UP, b_chest) * Vector3(0, 0, 1)   # where the chest faces
		var side := Basis(Vector3.UP, b_chest) * Vector3(1, 0, 0)  # his left
		var belt := _pelvis_pos + Vector3(0, 0.08, 0)
		var relax_hands := belt + fwd * 0.34 - side * 0.04
		var relax_club := (fwd * 0.42 + Vector3.DOWN * 0.86 - side * 0.28).normalized()
		# Round 79: settling, the arms hang looser: the hands drop closer in
		# front of the hips and the club head comes down near the grass
		# (it used to stay held out at arm's length).
		var st := _settle_k()
		if st > 0.0:
			relax_hands = relax_hands.lerp(belt + fwd * 0.2 - side * 0.03 + Vector3(0, -0.11, 0), st)
			relax_club = relax_club.slerp((fwd * 0.3 + Vector3.DOWN * 0.92 - side * 0.22).normalized(), st).normalized()
		_hands = _hands.lerp(relax_hands, r) + (fwd * 0.14 + side * 0.08) * sin(PI * r)   # round 26: round the lead shoulder, outside the body
		_cdir = _cdir.slerp(relax_club, r).normalized()
	elif r > 0.0:
		_hands = _hands.lerp(pivot + arm_reach * (ball_local - pivot).normalized(), r * 0.5)
		_cdir = _cdir.slerp((ball_local - pivot).normalized(), r * 0.5)
	# Round 90: celebrating, the lead hand holds the club easily at his side
	# (the putter no longer reaches down to the grass); hands on hips, it
	# rests on the lead hip with the club hanging beside the leg.
	if phase == Phase.FINISH and (_up_w > 0.0 or (_hips and _react == "bad")):
		var fwd3 := Basis(Vector3.UP, b_chest) * Vector3(0, 0, 1)
		var side3 := Basis(Vector3.UP, b_chest) * Vector3(1, 0, 0)
		var belt3 := _pelvis_pos + Vector3(0, 0.08, 0)
		var uw := smoothstep(0.0, 1.0, _up_w)
		if uw > 0.0:
			_hands = _hands.lerp(belt3 + fwd3 * 0.24 + side3 * 0.05 + Vector3(0, -0.07, 0), uw)
			_cdir = _cdir.slerp((fwd3 * 0.3 + Vector3.DOWN * 0.92 + side3 * 0.12).normalized(), uw).normalized()
		var hw := _hips_k()
		if hw > 0.0:
			_hands = _hands.lerp(belt3 + side3 * 0.2 + fwd3 * 0.06 + Vector3(0, 0.02, 0), hw)
			_cdir = _cdir.slerp((fwd3 * 0.32 + Vector3.DOWN * 0.9 + side3 * 0.2).normalized(), hw).normalized()
	_wrist_l_target = _hands - _hand_dir(_fore_l, _cdir, true) * 0.07

	# Feet: planted, toes turned out a little. The trail heel comes up after
	# impact and the foot rolls onto its toes; the ankle swings up and toward
	# the lead foot around the ball of the foot.
	var stance := 0.17 if is_putter else 0.23
	_foot_l = Vector3(stance, ankle_h, -0.02)
	# The trail foot turns about the ball of the foot, which stays planted:
	# find where the ball is at address, then put the ankle where the
	# rolled-up, turned foot needs it.
	var ankle0 := Vector3(-stance, ankle_h, -0.02)
	var ball_pt := ankle0 + Basis(Vector3.UP, _trail_yaw(0.0)) * _ball_off_r
	_foot_r = ball_pt - _trail_foot_basis() * _ball_off_r
	if wk:
		_walk_feet_local()

	# Where the eyes look: at the ball until after impact, then down the
	# target line. At address, a glance turns the head to look along the
	# target line too (golfers turn the head rather than lift it).
	var head_guess := pivot + Vector3(0, 0.28, 0.05)
	var to_ball := (ball_local - head_guess).normalized()
	# The glance turns the eyes about the (bent-over) spine, so the head
	# rotates toward the target instead of lifting up.
	var spine_up := _r_chest * Vector3.UP
	var glance_dir := Basis(spine_up.normalized(), deg_to_rad(50.0)) * to_ball
	# After a full swing the eyes follow the ball up into the sky; after a
	# putt they follow it along the ground toward the hole.
	var flight := Vector3(0.95, 0.12, 0.3).normalized()
	if is_putter:
		flight = glance_dir.normalized()
	# Round 79: follow the real ball while it flies or rolls.
	if _watch != Vector3.INF and is_inside_tree():
		var hp := head_guess.lerp(Vector3(0.1, 1.6, 0.02), smoothstep(0.35, 1.0, b_stand))
		var wv := to_local(_watch) - hp
		if wv.length() > 0.4:
			flight = wv.normalized()
	var want := to_ball.slerp(glance_dir.normalized(), _glance)
	want = want.lerp(flight, b_look_target).normalized()
	# Round 79: reactions. A mishit: as he lets go of the finish the head
	# drops to the grass in front of him with a slow shake. A putt that
	# just missed: the head tips back for a moment.
	if _react != "" and phase == Phase.FINISH:
		var fwd2 := Basis(Vector3.UP, b_chest) * Vector3(0, 0, 1)
		if _react == "bad":
			var u := _react_t - _react_at
			var e := smoothstep(0.0, 0.5, u) * (1.0 - smoothstep(3.2, 4.2, u))
			var down := (fwd2 * 0.55 + Vector3(0.15, -1.0, 0.0)).normalized()
			want = want.slerp(down, e * 0.85).normalized()
			var us := u - 0.45
			var shake := 0.3 * sin(TAU * 1.3 * us) * smoothstep(0.0, 0.25, us) * (1.0 - smoothstep(1.1, 1.7, us))
			want = (Basis(Vector3.UP, shake) * want).normalized()
		elif _react == "near_miss":
			var u2 := _react_t - _react_at
			var e2 := smoothstep(0.0, 0.35, u2) * (1.0 - smoothstep(1.5, 2.3, u2))
			var up := (fwd2 * 0.55 + Vector3(0.0, 0.85, 0.0)).normalized()
			want = want.slerp(up, e2 * 0.7).normalized()
	# Round 90: the putting routine looks along the line at the hole; a
	# celebration lifts the eyes (fist pump) or nods to the gallery (cap).
	if _rt_look > 0.001 and (phase == Phase.ADDRESS or phase == Phase.BACKSWING):
		var hole := ball_local + Vector3(clampf(_rt_dist, 1.0, 14.0), 0.0, 0.0)
		want = want.slerp((hole - head_guess).normalized(), _rt_look * idle_w).normalized()
	if _cele != "" and phase == Phase.FINISH:
		var cs := _cele_t
		if _cele == "pump":
			var lift := smoothstep(0.1, 0.5, cs) * (1.0 - smoothstep(2.0, 2.8, cs))
			want = want.slerp((want + Vector3(0, 0.45, 0)).normalized(), 0.6 * lift).normalized()
		elif _cele == "raise":
			# Round 113: the chin comes right up with the fist.
			var lift2 := smoothstep(0.1, 0.45, cs) * (1.0 - smoothstep(2.6, 3.4, cs))
			want = want.slerp((want + Vector3(0, 0.75, 0)).normalized(), 0.75 * lift2).normalized()
		else:
			# He turns to face the gallery in front of him, then nods.
			var face_w := smoothstep(0.0, 0.5, cs) * (1.0 - smoothstep(float(CELE_LEN[_cele]) - 1.0, float(CELE_LEN[_cele]) - 0.2, cs))
			var front := (Basis(Vector3.UP, b_chest) * Vector3(0, -0.15, 1)).normalized()
			want = want.slerp(front, 0.85 * face_w).normalized()
			var nod := _cele_nod()
			want = (want + Vector3(0, -0.55 * nod, 0)).normalized()
	if wk:
		want = want.slerp(_wk_look, _wk_w).normalized()
	# Round 13: a real neck only turns so far from the chest. Keep the chin
	# up (the eyes do the rest) and never let the head whip round.
	# Work in the chest's frame: the chin tucks at most HEAD_MAX below the
	# chest's facing, and the head turns at most 65 degrees either way.
	var cinv := _r_chest.orthonormalized().inverse()
	var v := cinv * want
	var yaw := atan2(v.x, v.z)
	var pitch := atan2(-v.y, Vector2(v.x, v.z).length())
	var yaw_max := deg_to_rad(65.0 + 25.0 * b_look_target)
	yaw = clampf(yaw, -yaw_max, yaw_max)
	pitch = clampf(pitch, deg_to_rad(-45.0), deg_to_rad(HEAD_MAX + 25.0 * b_look_target))
	v = Vector3(sin(yaw) * cos(pitch), -sin(pitch), cos(yaw) * cos(pitch))
	want = (_r_chest.orthonormalized() * v).normalized()
	# Ease the head toward where it wants to look instead of snapping.
	if _look_dt > 0.0:
		var rate := 14.0 if phase == Phase.ADDRESS else 22.0
		_look_s = _look_s.slerp(want, 1.0 - exp(-_look_dt * rate)).normalized()
	else:
		_look_s = want
	_look_dt = 0.0
	_look = _look_s
	# Round 90: the trail arm's gestures (celebrations, hands on hips, the
	# glove tug). Worked out only while one is showing.
	_trail_gesture()
	# Round 24: keep the hands clear of the head and cap after impact.
	_clear_hand_path()
	_wrist_l_target = _hands - _hand_dir(_fore_lead(), _cdir, true) * 0.07
	# Round 26: in the held finish and the relax (slow moves) the lead hand
	# eases to its target, so the near-straight lead arm can't make it shake.
	if _clearance_active() and phase == Phase.FINISH and _pose_dt > 0.0:
		_wl_s = _wl_s.lerp(_wrist_l_target, 1.0 - exp(-_pose_dt * 18.0))
		_wrist_l_target = _wl_s
	else:
		_wl_s = _wrist_l_target
	if wk:
		_wrist_l_target = _wrist_l_target.lerp(_wk_wl, _wk_w)

	_solve()
	_pose_dt = 0.0
	_place_club()


## Round 90: 0..1, how far the hands are on the hips (water or out of
## bounds), following the head drop's clock.
func _hips_k() -> float:
	if not _hips or _react != "bad" or phase != Phase.FINISH:
		return 0.0
	var u := _react_t - _react_at
	return smoothstep(0.2, 0.9, u) * (1.0 - smoothstep(3.7, 4.5, u))


## Round 90: 0..1, the nod that goes with a touch of the cap.
func _cele_nod() -> float:
	var cs := _cele_t
	if _cele == "cap":
		return smoothstep(0.8, 1.15, cs) * (1.0 - smoothstep(1.45, 1.9, cs))
	if _cele == "touch":
		return 0.6 * smoothstep(0.45, 0.7, cs) * (1.0 - smoothstep(0.8, 1.1, cs))
	return 0.0


## Round 90: where the trail wrist goes for a gesture, and how the hand
## points. Sets _arm_w (0 = the hand stays on the grip), _arm_wr, _arm_hd
## and _hips_w. Only the trail arm moves (the lead hand keeps the club), and
## nothing here runs from the first click of a swing to the finish.
func _trail_gesture() -> void:
	_arm_w = 0.0
	_hips_w = 0.0
	var at_ball := phase == Phase.ADDRESS or phase == Phase.BACKSWING
	if phase != Phase.FINISH and not at_ball:
		return
	if at_ball and _glove_w * idle_w < 0.001:
		return
	if phase == Phase.FINISH and _cele == "" and not _hips:
		return
	var fwd := Basis(Vector3.UP, b_chest) * Vector3(0, 0, 1)
	var side := Basis(Vector3.UP, b_chest) * Vector3(1, 0, 0)   # his left
	if at_ball:
		# The glove: the trail hand leaves the grip and takes the cuff of the
		# lead glove from the trail side, with two small tugs up the arm. A
		# backswing started meanwhile eases it back onto the grip at once.
		var wl: Vector3 = G[bi["wrist.L"]].origin
		var fl := _fore_l.normalized()
		var tug := 0.012 * sin(TAU * 2.2 * _idle_event_t) * smoothstep(0.45, 0.6, _idle_event_t) * (1.0 - smoothstep(1.25, 1.4, _idle_event_t))
		var cuff := wl - fl * (0.035 + tug)
		_arm_w = _glove_w * idle_w
		_arm_wr = cuff - side * 0.085 + fwd * 0.012 + Vector3(0, -0.015, 0)
		_arm_hd = (cuff + side * 0.02 - _arm_wr).normalized()
		return
	var hw := _hips_k()
	if hw > 0.0:
		_hips_w = hw
		var belt := _pelvis_pos + Vector3(0, 0.1, 0)
		_arm_w = hw
		_arm_wr = belt - side * 0.21 - fwd * 0.02
		_arm_hd = (Vector3.DOWN * 0.55 + fwd * 0.75 + side * 0.15).normalized()
	if _cele == "":
		return
	var sh := _trunk_point(bi["upperarm01.R"])
	var cs := _cele_t
	var len: float = CELE_LEN[_cele]
	if _cele == "pump":
		# Up, then two sharp pulls of the fist down to the belt; the second
		# is held a moment.
		var w := smoothstep(0.05, 0.35, cs) * (1.0 - smoothstep(len - 0.85, len, cs))
		var k1 := smoothstep(0.4, 0.55, cs) * (1.0 - smoothstep(0.6, 0.78, cs))
		var k2 := smoothstep(0.8, 0.95, cs) * (1.0 - smoothstep(1.65, 2.05, cs))
		var k := maxf(k1, k2)
		var up_pos := sh + fwd * 0.24 - side * 0.07 + Vector3(0, -0.08, 0)
		var down_pos := sh + fwd * 0.2 - side * 0.03 + Vector3(0, -0.37, 0)
		_arm_w = maxf(_arm_w, w)
		_arm_wr = up_pos.lerp(down_pos, k)
		_arm_hd = (Vector3.UP + fwd * lerpf(0.15, 0.55, k)).normalized()
		return
	if _cele == "raise":
		# Round 113: the fist goes straight up beside (never over) the head,
		# shakes twice at the top, then comes down into a pump at the belt.
		var wr := smoothstep(0.05, 0.62, cs) * (1.0 - smoothstep(len - 0.8, len, cs))
		var shake := 0.045 * sin(TAU * 2.4 * cs) * smoothstep(0.45, 0.6, cs) * (1.0 - smoothstep(1.5, 1.8, cs))
		var high := sh + Vector3(0, 0.5 + shake, 0) - side * 0.15 + fwd * 0.06
		var low := sh + fwd * 0.2 - side * 0.03 + Vector3(0, -0.37, 0)
		var kd := smoothstep(1.9, 2.55, cs)
		# On the way up the hand swings out to his side first, so the elbow
		# never has to flip over as the hand passes the shoulder.
		var side_out := sh + Vector3(0, 0.12, 0) - side * 0.3 + fwd * 0.22
		high = side_out.lerp(high, smoothstep(0.3, 0.75, cs))
		_arm_w = maxf(_arm_w, wr)
		_arm_wr = high.lerp(low, kd)
		_arm_hd = (Vector3.UP + fwd * lerpf(0.05, 0.55, kd)).normalized()
		return
	if _cele == "point":
		# Round 113: the arm out straight to the gallery in front of him
		# (on his trail side, never across his chest), then a quick pump.
		var wp := smoothstep(0.1, 0.45, cs) * (1.0 - smoothstep(len - 0.8, len, cs))
		var d := (fwd * 0.9 - side * 0.3 + Vector3(0, 0.18, 0)).normalized()
		var out := sh + d * 0.5
		var pump_pos := sh + fwd * 0.2 - side * 0.03 + Vector3(0, -0.37, 0)
		var kp := smoothstep(1.55, 1.85, cs) * (1.0 - smoothstep(2.25, 2.55, cs))
		_arm_w = maxf(_arm_w, wp)
		_arm_wr = out.lerp(pump_pos, kp)
		_arm_hd = d.slerp(Vector3.UP, kp).normalized()
		return
	if _cele == "wave":
		# Round 113: an open hand up to the gallery beside the head, waved
		# side to side twice.
		var ww2 := smoothstep(0.1, 0.65, cs) * (1.0 - smoothstep(len - 0.9, len - 0.1, cs))
		var sway := 0.08 * sin(TAU * 1.3 * (cs - 0.5)) * smoothstep(0.5, 0.8, cs) * (1.0 - smoothstep(2.0, 2.4, cs))
		_arm_w = maxf(_arm_w, ww2)
		# (Lower and further out to the side than the raised fist.)
		_arm_wr = sh + Vector3(0, 0.26, 0) - side * (0.3 + sway) + fwd * 0.16
		_arm_hd = (Vector3.UP + fwd * 0.15 - side * sway).normalized()
		return
	# A touch of the cap brim with the fingers, with a nod.
	var w2 := 0.0
	if _cele == "cap":
		w2 = smoothstep(0.15, 0.75, cs) * (1.0 - smoothstep(2.1, 2.9, cs))
	else:
		w2 = smoothstep(0.1, 0.45, cs) * (1.0 - smoothstep(0.95, 1.5, cs))
	if w2 <= 0.0:
		return
	_update_head_spheres()
	var face := _face_basis(_look)
	var brim: Vector3 = _spheres[3][0] if _spheres.size() > 3 else sh + Vector3(0.2, 0.35, 0.1)
	var ff := face * Vector3(0, 0, 1)
	var fr := face * Vector3(-1, 0, 0)    # his right
	# Fingers on the right-hand edge of the brim, the hand beside the face
	# (not over it), the wrist about level with the cheek.
	var tip := brim + ff * 0.02 + fr * 0.07
	_arm_w = w2
	_arm_wr = tip + fr * 0.05 - ff * 0.01 + Vector3(0, -0.1, 0) + ff * 0.02 * _cele_nod()
	_arm_hd = (tip - _arm_wr).normalized()


# ---------------------------------------------------------------------------
# Clearance (follow-through and finish): arms and gloves stay off the head
# and cap. The head and cap are a few spheres that turn with the head; each
# arm is three capsules (upper arm, forearm, hand). The hands are moved out
# first (only after impact, so the strike is untouched), then each elbow
# swings round the shoulder-to-wrist line until the arm is clear.
# ---------------------------------------------------------------------------

## [offset from the head bone in its rest frame, radius], metres.
const HEAD_SPHERES := [
	[Vector3(0.0, 0.041, -0.008), 0.100],   # cranium
	[Vector3(0.0, -0.012, 0.064), 0.078],   # face and chin
	[Vector3(0.0, 0.111, -0.028), 0.100],   # cap crown
	[Vector3(0.0, 0.074, 0.130), 0.082],    # cap brim
]
## Round 26: the torso, as three short capsules across the chest at belly,
## mid-chest and upper-chest height: [bone, left end, right end, radius] in
## the rest pose (metres). The forearms and hands are kept outside them.
const TORSO_SEGS := [
	["spine03", Vector3(-0.07, 1.15, 0.025), Vector3(0.07, 1.15, 0.025), 0.125],
	["spine02", Vector3(-0.07, 1.28, 0.025), Vector3(0.07, 1.28, 0.025), 0.13],
	["spine01", Vector3(-0.065, 1.42, 0.02), Vector3(0.065, 1.42, 0.02), 0.12],
]
const TORSO_GAP := 0.02
var _torso: Array = []                # this frame's torso capsules [a, b, radius]
var _pad := 0.0                       # extra room asked for while the elbow looks for a clear angle
var _torso_w := 0.0                   # 0..1: how much the torso is kept clear (0 near impact)
var _tside := 0.0                     # +1 hands go round in front of the chest, -1 behind; 0 = not chosen yet
const R_UPPER_ARM := 0.055
const R_FOREARM := 0.045
const R_HAND := 0.055
const HAND_LEN := 0.11
const CLEAR_GAP := 0.02
var _pose_dt := 0.0
var _swivel := {"L": 0.0, "R": 0.0}   # smoothed elbow swing (rad) for clearance
var _spheres: Array = []              # this frame's head spheres [centre, radius]
var _head_axis := [Vector3.ZERO, Vector3.UP]   # chin and cap-top points: the hands keep off this line
var _head_i := -1
var _neck_i := -1
var clearance_on := true              # tools can switch it off to compare


func _clearance_active() -> bool:
	return clearance_on and not is_putter and (phase == Phase.FOLLOW or phase == Phase.FINISH)


## The head bone's transform for this frame (the trunk, neck and head rules
## of _solve(), walked down the chain), and the head spheres from it.
func _update_head_spheres() -> void:
	_spheres.clear()
	if _head_i < 0:
		_head_i = sk.find_bone("head")
		_neck_i = sk.find_bone("neck01")
	if _head_i < 0:
		return
	if not _chains.has(_head_i):
		_trunk_point(_head_i)
	var chain: PackedInt32Array = _chains[_head_i]
	var qp := _r_pelvis.get_rotation_quaternion()
	var qc := _r_chest.get_rotation_quaternion()
	var g := Transform3D(_r_pelvis * rest_global[0].basis, _pelvis_pos)
	var face := _face_basis(_look)
	for n in range(1, chain.size()):
		var b := chain[n]
		var carried := g * rest_local[b]
		var w := _spine_weight(b)
		if w >= 0.0:
			g = Transform3D(Basis(qp.slerp(qc, w)) * rest_global[b].basis, carried.origin)
		elif b == _neck_i:
			var rel := (face * _r_chest.inverse()).get_rotation_quaternion()
			g = Transform3D(Basis(Quaternion.IDENTITY.slerp(rel, 0.55)) * carried.basis, carried.origin)
		elif b == _head_i:
			g = Transform3D(face * rest_global[b].basis, carried.origin)
		else:
			g = carried
	for s in HEAD_SPHERES:
		_spheres.append([g.origin + face * (s[0] as Vector3), float(s[1])])
	_head_axis = [g.origin + face * Vector3(0.0, -0.04, 0.05), g.origin + face * Vector3(0.0, 0.13, 0.02)]
	_update_torso()


## The torso capsules for this frame (the trunk turns with the hips and chest).
func _update_torso() -> void:
	_torso.clear()
	for seg in TORSO_SEGS:
		var i := sk.find_bone(String(seg[0]))
		if i < 0:
			continue
		var t := _trunk_xform(i) * rest_global[i].affine_inverse()
		_torso.append([t * (seg[1] as Vector3), t * (seg[2] as Vector3), float(seg[3])])


## Like _trunk_point(), but the whole transform of bone i.
func _trunk_xform(i: int) -> Transform3D:
	if not _chains.has(i):
		_trunk_point(i)
	var chain: PackedInt32Array = _chains[i]
	var qp := _r_pelvis.get_rotation_quaternion()
	var qc := _r_chest.get_rotation_quaternion()
	var g := Transform3D(_r_pelvis * rest_global[0].basis, _pelvis_pos)
	for n in range(1, chain.size()):
		var b := chain[n]
		var pos := g * rest_local[b].origin
		var w := _spine_weight(b)
		if w >= 0.0:
			g = Transform3D(Basis(qp.slerp(qc, w)) * rest_global[b].basis, pos)
		else:
			g = Transform3D(g.basis * rest_local[b].basis, pos)
	return g


## Closest distance between segments p1-q1 and p2-q2.
static func _seg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-9 and e <= 1e-9:
		return r.length()
	if a <= 1e-9:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-9:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var den := a * e - b * b
			s = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 1e-9 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return ((p1 + d1 * s) - (p2 + d2 * t)).length()


## How far a capsule (a-b, radius r) reaches into the torso (0 = clear).
func _torso_pen(a: Vector3, b: Vector3, r: float) -> float:
	var worst := 0.0
	for seg in _torso:
		worst = maxf(worst, float(seg[2]) + r + TORSO_GAP + _pad - _seg_dist(a, b, seg[0], seg[1]))
	return worst


## How far the capsule a-b of radius r reaches into the head (0 = clear),
## and the direction to push it out.
func _capsule_hit(a: Vector3, b: Vector3, r: float) -> Array:
	var worst := 0.0
	var push := Vector3.ZERO
	var ab := b - a
	var l2 := maxf(ab.length_squared(), 1e-8)
	for s in _spheres:
		var c: Vector3 = s[0]
		var k := clampf((c - a).dot(ab) / l2, 0.0, 1.0)
		var q := a + ab * k
		var d := q - c
		var pen := float(s[1]) + r + CLEAR_GAP + _pad - d.length()
		if pen > worst:
			worst = pen
			push = d.normalized() if d.length() > 1e-5 else Vector3.UP
	return [worst, push]


## Moves the hands (and so the grip and club) out of the head and cap:
## the lead wrist, both hands and the end of the grip are kept a hand's
## width from every head sphere. The push is eased so it never jumps,
## and it is only used after impact, so the strike is untouched.
var _hand_push := Vector3.ZERO


const HEAD_CLEAR_R := 0.135   # head and cap round the chin-to-cap-top line (the brim is checked by the arms)


## Round 26: the lead forearm as last solved, eased while the clearance is
## working. The hand's aim feeds back through the forearm, and with the arm
## nearly straight beside the head that loop could rock the hands from
## frame to frame; easing it keeps them steady. Untouched before impact.
var _fore_l_s := Vector3.DOWN
var _wl_s := Vector3.ZERO


func _fore_lead() -> Vector3:
	if not _clearance_active() or _pose_dt <= 0.0 or _torso_w <= 0.0:
		_fore_l_s = _fore_l
	else:
		_fore_l_s = _fore_l_s.slerp(_fore_l, 1.0 - exp(-_pose_dt * 12.0)).normalized()
	return _fore_l_s


func _clear_hand_path() -> void:
	var want := Vector3.ZERO
	if _clearance_active():
		_update_head_spheres()
		var hd := _hand_dir(_fore_lead(), _cdir, true)
		var a: Vector3 = _head_axis[0]
		var ab: Vector3 = (_head_axis[1] as Vector3) - a
		var l2 := maxf(ab.length_squared(), 1e-6)
		var axis := ab.normalized()
		# Always out the same way, toward his lead side and a little behind
		# the head (where the hands finish), so the hands slide round the
		# head instead of jumping from one side of it to the other.
		var fwd := _r_chest * Vector3(0, 0, 1)
		var u := _r_chest * Vector3(1, 0, 0) - fwd * 0.5
		u = (u - axis * u.dot(axis)).normalized()
		var rr := HEAD_CLEAR_R + R_HAND + CLEAR_GAP
		var tmax := 0.0
		for q in [_hands - hd * 0.07, _hands, _hands + _cdir * 0.07, _hands + _cdir * 0.12]:
			var k := clampf(((q as Vector3) - a).dot(ab) / l2, 0.0, 1.0)
			var w: Vector3 = (q as Vector3) - (a + ab * k)
			if k > 0.0 and k < 1.0:
				w -= axis * w.dot(axis)
			var wu := w.dot(u)
			var disc := rr * rr - w.length_squared() + wu * wu
			if w.length() < rr and disc > 0.0:
				tmax = maxf(tmax, -wu + sqrt(disc))
		want = u * tmax
		# Round 26: and out of the chest and back, straight out from the
		# chest (forward if the hands are in front, back if behind), so the
		# hands slide past the body as they come down from the finish.
		var fwd2 := (_r_chest * Vector3(0, 0, 1)).normalized()
		# Only once the arms are well up past the lead side (never near
		# impact, so the strike and the grip are untouched).
		_torso_w = 1.0 if phase == Phase.FINISH else smoothstep(0.6, 1.3, -alpha)
		var tw := Vector3.ZERO
		if _torso_w > 0.0 and not _torso.is_empty():
			var sh_r := _trunk_point(bi.get("upperarm01.R", 0))
			var sh_l := _trunk_point(bi.get("upperarm01.L", 0))
			var centre := (_torso[1][0] as Vector3).lerp(_torso[1][1], 0.5) if _torso.size() > 1 else _pelvis_pos
			# One side for the whole follow-through and finish: in front of
			# the chest or behind the back, whichever the hands are on when
			# the body first gets in the way. Never flipping keeps them
			# from jumping through the body.
			if _tside == 0.0:
				_tside = 1.0 if ((_hands + want) - centre).dot(fwd2) >= 0.0 else -1.0
			var uu := fwd2 * _tside
			var rt := R_HAND + TORSO_GAP
			for it in 6:
				var h := _hands + want + tw
				var worst := 0.0
				# The hands themselves...
				for q in [h - hd * 0.07, h, h + _cdir * 0.07]:
					for seg in _torso:
						var sa: Vector3 = seg[0]
						var sb: Vector3 = seg[1]
						var sab := sb - sa
						var kk := clampf(((q as Vector3) - sa).dot(sab) / maxf(sab.length_squared(), 1e-6), 0.0, 1.0)
						var w2: Vector3 = (q as Vector3) - (sa + sab * kk)
						var r2 := float(seg[2]) + rt
						if w2.length() >= r2:
							continue
						var wu2 := w2.dot(uu)
						worst = maxf(worst, -wu2 + sqrt(maxf(r2 * r2 - w2.length_squared() + wu2 * wu2, 0.0)))
				# ...and the reach from each shoulder to the grip (past the
				# shoulder itself), which leaves the elbows room outside the ribs.
				for sh in [sh_r, sh_l]:
					var a2: Vector3 = (sh as Vector3).lerp(h, 0.35)
					worst = maxf(worst, _torso_pen(a2, h, R_FOREARM + 0.035))
				if worst <= 0.0005:
					break
				tw += uu * (worst + 0.004)
		want += tw * _torso_w
		# Round 90: holding the club at his side to celebrate, or with the
		# hands on his hips, the lead hand is meant to be by the body.
		var keep_in := maxf(smoothstep(0.0, 1.0, _up_w), _hips_k())
		if keep_in > 0.0:
			want *= 1.0 - keep_in
	if _pose_dt > 0.0 and want.length() < _hand_push.length():
		_hand_push = _hand_push.lerp(want, 1.0 - exp(-_pose_dt * 8.0))
	elif _pose_dt > 0.0:
		# Round 26: out quickly but never in one jump (at most 2.4 m/s).
		_hand_push = _hand_push.move_toward(want, 2.4 * _pose_dt)
	else:
		_hand_push = want
	_hands += _hand_push


## Penetration of a whole arm for this elbow position.
func _arm_pen(sh: Vector3, el: Vector3, wr: Vector3, hd: Vector3) -> float:
	var head := maxf(maxf(float(_capsule_hit(sh, el, R_UPPER_ARM)[0]), float(_capsule_hit(el, wr, R_FOREARM)[0])),
		float(_capsule_hit(wr, wr + hd * HAND_LEN, R_HAND)[0]))
	# Round 26: the forearm and hand stay out of the chest and back (the
	# upper arm starts at the shoulder, so it always touches the torso).
	if _torso_w < 0.5:
		return head
	var body := maxf(_torso_pen(el.lerp(wr, 0.15), wr, R_FOREARM), _torso_pen(wr, wr + hd * HAND_LEN, R_HAND))
	return maxf(head, body)


## Swings the elbow round the shoulder-to-wrist line (the hand stays put)
## by the smallest angle that clears the head, eased from frame to frame.
func _clear_elbow(side: String, sh: Vector3, el: Vector3, wr: Vector3, hd: Vector3) -> Vector3:
	var want := 0.0
	# Look for room a little early (2.5 cm), so the elbow starts to move
	# before the arm reaches the body instead of jumping when it does.
	_pad = 0.025
	if _clearance_active() and not _spheres.is_empty() and not (side == "R" and _arm_w > 0.0):
		var axis := (wr - sh)
		if axis.length() > 1e-4:
			axis = axis.normalized()
			if _arm_pen(sh, el, wr, hd) > 0.0:
				# Of the angles that clear the head, take the one nearest
				# last frame's (so the elbow never flips side); if none
				# clears, the one that gets closest.
				var prev: float = _swivel[side]
				var best := 0.0
				var best_cost := 1e9
				for step in range(-12, 13):
					var ang: float = deg_to_rad(10.0) * step
					var e2 := sh + Basis(axis, ang) * (el - sh)
					var pen := _arm_pen(sh, e2, wr, hd)
					var cost := absf(ang - prev) * 0.3 + absf(ang) * 0.2 + maxf(pen, 0.0) * 100.0
					if cost < best_cost:
						best_cost = cost
						best = ang
				want = best
	_pad = 0.0
	var cur: float = _swivel[side]
	if _pose_dt > 0.0:
		# Out quickly, back gently.
		var rate := 40.0 if absf(want) > absf(cur) else 6.0
		cur = lerpf(cur, want, 1.0 - exp(-_pose_dt * rate))
	else:
		cur = want
	_swivel[side] = cur
	if absf(cur) < 1e-4:
		return el
	var ax := (wr - sh).normalized()
	return sh + Basis(ax, cur) * (el - sh)


func _solve() -> void:
	var n := sk.get_bone_count()
	if not _clearance_active():
		_spheres.clear()
	var lead_elbow := Vector3.ZERO
	var trail_elbow := Vector3.ZERO
	var knee_l := Vector3.ZERO
	var knee_r := Vector3.ZERO
	var wk := _walk_on()
	var ww := _wk_w if wk else 0.0
	var q_pelvis := _r_pelvis.get_rotation_quaternion()
	var q_chest := _r_chest.get_rotation_quaternion()
	for i in n:
		if _skip[i] == 1 and _fixed[i] == 1:
			continue
		var p := parent_of[i]
		var role := _role[i]
		# Round 99: a bone that just follows its parent (most of the face,
		# the toes and fingers) keeps the same local pose every frame: only
		# carry it along, and write it to the skeleton once.
		if p >= 0 and (role == Role.PASS or role == Role.FINGER or (role == Role.TOE_L and not wk)):
			G[i] = G[p] * _fixed_local[i]
			if _fixed[i] == 0:
				_fixed[i] = 1
				sk.set_bone_pose_position(i, _fixed_local[i].origin)
				sk.set_bone_pose_rotation(i, _fixed_local[i].basis.get_rotation_quaternion())
			continue
		_fixed[i] = 0
		var carried: Transform3D = rest_local[i] if p < 0 else G[p] * rest_local[i]
		var out := carried
		if role == Role.ROOT:
			out = Transform3D(_r_pelvis * rest_global[0].basis, _pelvis_pos)
		elif role == Role.SPINE:
			var q := q_pelvis.slerp(q_chest, _spine_w[i])
			out = Transform3D(Basis(q) * rest_global[i].basis, carried.origin)
		elif wk and (role == Role.TOE_R or role == Role.TOE_L):
			# Round 71: walking, both feet roll over flat toes.
			var fy: float = _wk_fyaw[1 if role == Role.TOE_R else 0]
			out = Transform3D(Basis(Vector3.UP, fy) * rest_global[i].basis, carried.origin)
		elif role == Role.TOE_R:
			# The toes stay flat on the ground while the heel is up, so the
			# shoe bends at the ball of the foot.
			out = Transform3D(Basis(Vector3.UP, _trail_yaw(_heel_k())) * rest_global[i].basis, carried.origin)
		else:
			match role:
				Role.NECK:
					var face := _face_basis(_look)
					var rel := (face * _r_chest.inverse()).get_rotation_quaternion()
					var q := Quaternion.IDENTITY.slerp(rel, 0.55)
					out = Transform3D(Basis(q) * carried.basis, carried.origin)
				Role.HEAD:
					out = Transform3D(_face_basis(_look) * rest_global[i].basis, carried.origin)
				Role.UARM1_L:
					debug_reach = carried.origin.distance_to(_wrist_l_target) - (len_upper_arm + len_forearm)
					var hint_l := Vector3.DOWN * 0.6 + _r_chest * Vector3(0.5, 0.0, -0.4)
					if _hips_w > 0.0:
						hint_l = hint_l.lerp(_r_chest * Vector3(1.0, -0.1, -0.7), _hips_w)
					lead_elbow = _ik(carried.origin, _wrist_l_target, len_upper_arm, len_forearm, hint_l)
					lead_elbow = _clear_elbow("L", carried.origin, lead_elbow, _wrist_l_target, _hand_dir(_fore_l, _cdir, true))
					out = _aim(carried, lead_elbow)
				Role.UARM2_L:
					out = _aim(carried, lead_elbow)
				Role.LARM_L:
					out = _aim(carried, _wrist_l_target)
				Role.WRIST_L:
					_fore_l = G[p].basis.y.normalized()
					var hd_l := _hand_dir(_fore_l, _cdir, true)
					var ax_l := _fore_l.cross(hd_l)
					if ax_l.length() > 1e-5:
						_hd_axis_l = ax_l.normalized()
					if ww > 0.0:
						hd_l = hd_l.slerp(_fore_l, ww).normalized()
					out = _aim_dir(carried, hd_l, lerpf(HAND_TWIST_L, WK_TWIST_L, ww))
					# The club hangs from where the lead hand really is (if the
					# arm could not quite reach, the club follows the hand).
					grip_point = out.origin + hd_l * 0.07
					club_dir = _cdir
					_wrist_r_target = grip_point + _cdir * 0.055 - _hand_dir(_fore_r, _cdir) * 0.07
					if ww > 0.0:
						_wrist_r_target = _wrist_r_target.lerp(_wk_wr, ww)
					if _arm_w > 0.0:
						_wrist_r_target = _wrist_r_target.lerp(_arm_wr, _arm_w)
				Role.UARM1_R:
					var hint_r := Vector3.DOWN + _r_chest * Vector3(-0.35, 0.0, -0.35)
					if _hips_w > 0.0:
						hint_r = hint_r.lerp(_r_chest * Vector3(-1.0, -0.1, -0.7), _hips_w)
					if _arm_w > 0.0 and (_cele == "raise" or _cele == "wave"):
						# Round 113: a hand raised high: the elbow out to his
						# side and a little forward (pointing down, the arm
						# could flip over as the hand passes the shoulder).
						hint_r = hint_r.lerp(_r_chest * Vector3(-1.0, -0.3, 0.35), _arm_w)
					trail_elbow = _ik(carried.origin, _wrist_r_target, len_upper_arm, len_forearm, hint_r)
					trail_elbow = _clear_elbow("R", carried.origin, trail_elbow, _wrist_r_target, _hand_dir(_fore_r, _cdir))
					out = _aim(carried, trail_elbow)
				Role.UARM2_R:
					out = _aim(carried, trail_elbow)
				Role.LARM_R:
					out = _aim(carried, _wrist_r_target)
				Role.WRIST_R:
					_fore_r = G[p].basis.y.normalized()
					if ww > 0.0:
						# Round 71: walking, this hand carries the club.
						var cd := _cdir.slerp(_wk_cdir, ww).normalized()
						var hd_r := _hand_dir(_fore_r, cd)
						out = _aim_dir(carried, hd_r, lerpf(HAND_TWIST_R, WK_TWIST_R, ww))
						grip_point = grip_point.lerp(out.origin + hd_r * 0.075 + cd * 0.02, ww)
						club_dir = cd
					elif _arm_w > 0.0:
						# Round 90: a gesture: the hand turns from the grip to its own aim.
						var hg := _hand_dir(_fore_r, _cdir).slerp(_arm_hd, _arm_w).normalized()
						out = _aim_dir(carried, hg, HAND_TWIST_R)
					else:
						out = _aim_dir(carried, _hand_dir(_fore_r, _cdir), HAND_TWIST_R)
				Role.ULEG1_L:
					# The lead knee kicks in toward the ball in the backswing.
					knee_l = _ik(carried.origin, _foot_l, len_thigh, len_shin, Vector3(0.25 - 0.75 * b_knee_in, 0.0, 1.0).lerp(Vector3(0.06, 0.0, 1.0), ww))
					out = _aim(carried, knee_l)
				Role.ULEG2_L:
					out = _aim(carried, knee_l)
				Role.LLEG_L:
					out = _aim(carried, _foot_l)
				Role.ULEG1_R:
					# In the finish the trail knee points at the lead knee.
					knee_r = _ik(carried.origin, _foot_r, len_thigh, len_shin, Vector3(-0.25 + _heel_k() * 0.9, 0.0, 1.0).lerp(Vector3(-0.06, 0.0, 1.0), ww))
					out = _aim(carried, knee_r)
				Role.ULEG2_R:
					out = _aim(carried, knee_r)
				Role.LLEG_R:
					out = _aim(carried, _foot_r)
				Role.FOOT_L:
					if wk:
						out = Transform3D(_wk_foot_basis(0) * rest_global[i].basis, carried.origin)
					else:
						out = Transform3D(Basis(Vector3.UP, 0.32) * rest_global[i].basis, carried.origin)
				Role.FOOT_R:
					# Heel up, toe down: the foot rolls forward onto the ball of the
					# foot and the toe turns to point toward the target.
					if wk:
						out = Transform3D(_wk_foot_basis(1) * rest_global[i].basis, carried.origin)
					else:
						out = Transform3D(_trail_foot_basis() * rest_global[i].basis, carried.origin)
		G[i] = out
		var local := out if p < 0 else G[p].affine_inverse() * out
		sk.set_bone_pose_position(i, local.origin)
		sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


## Where a hand points: turned from its forearm toward the shaft by about
## half the angle between them, and never more than HAND_MAX_DEG.
##
## Round 79: `lead` marks the lead hand. In the held finish and the relax the
## shaft can pass almost straight back along the lead forearm, where the axis
## between them swings right round in a frame or two and the hand flipped
## over (a 115 degree twist of the glove in four frames). There the hand
## keeps turning about the axis it used last frame and only changes over to
## the new side as the angle opens up again. Swings before the finish are
## untouched.
func _hand_dir(fore: Vector3, club: Vector3, lead := false) -> Vector3:
	var f := fore.normalized()
	var c := club.normalized()
	var ang := f.angle_to(c)
	if ang < 1e-4:
		return c
	var turn := minf(ang * HAND_BLEND, deg_to_rad(HAND_MAX_DEG))
	var axis := f.cross(c)
	var out := f
	if axis.length() >= 1e-6:
		out = (Basis(axis.normalized(), turn) * f).normalized()
	if lead and phase == Phase.FINISH and _hd_axis_l != Vector3.ZERO:
		var keep := smoothstep(deg_to_rad(60.0), deg_to_rad(160.0), ang)
		var prev := _hd_axis_l - f * _hd_axis_l.dot(f)
		if keep > 0.0 and prev.length() > 1e-3:
			var held := (Basis(prev.normalized(), turn) * f).normalized()
			out = out.slerp(held, keep).normalized()
	return out


## Trail heel lift, eased so the foot peels off the ground smoothly.
func _heel_k() -> float:
	return smoothstep(0.0, 1.0, b_heel)


## Which way the trail foot points: turned out a little at address, toward
## the target once the heel is up.
func _trail_yaw(hk: float) -> float:
	return -0.15 - 0.7 * hk


## Rotation of the trail foot: rolled forward onto its toes, then turned.
func _trail_foot_basis() -> Basis:
	var hk := _heel_k()
	return Basis(Vector3.UP, _trail_yaw(hk)) * Basis(Vector3(1, 0, 0), 1.05 * hk)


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


# ---------------------------------------------------------------------------
# Round 71: walking up to the ball. Between shots the golfer walks the last
# few metres to his ball (from the cart, or from behind along the line he
# came), then turns and settles into the same address stance as before.
# The feet are planted on the ground in world space and step from one plant
# to the next, so nothing slides; the gait is driven by distance walked, so
# a quicker or slower walk only changes the cadence. The stance numbers are
# blended in during the last 0.7 s and end exactly at address().
# ---------------------------------------------------------------------------

const WK_SPEED := 1.3        # m/s
const WK_STRIDE := 0.6       # metres per step
const WK_STANCE := 0.6       # part of each foot's cycle spent on the ground
const WK_SETTLE := 0.7       # seconds to turn and settle into the stance
const WK_EASE := 0.6         # slows down over the last this many metres
const WK_TWIST_L := 0.0
const WK_TWIST_R := 0.9
const WK_LIFT := 0.055       # how high a swinging foot is lifted

var walk_ball := Vector3.INF          # the ball he is walking to
var walk_target := Transform3D()      # the address stance he ends in
var walked := 0.0                     # metres walked in the current or last walk (tests)
var _wk_start := Vector2.ZERO
var _wk_dir := Vector2(0, 1)
var _wk_len := 0.0
var _wk_s := 0.0
var _wk_scale := 1.0
var _wk_settle := -1.0                # seconds into the settle, -1 while walking
var _wk_w := 0.0                      # 1 = walking pose, 0 = stance
var _wk_amp := 1.0                    # gait swing of hips, chest and arms
var _wk_ps := 0.0                     # steps taken (heel strikes at whole numbers)
var _wk_height: Callable
var _wk_from := Transform3D()
var _wk_fpos := [Vector3.ZERO, Vector3.ZERO]   # ankles, world
var _wk_fyw := [0.0, 0.0]                      # feet yaw, world
var _wk_fpitch := [0.0, 0.0]                   # + heel up, - toe up
var _wk_fyaw := [0.0, 0.0]                     # feet yaw in the golfer's frame
var _wk_s0 := []                               # feet when the settle began
var _wk_fl := Vector3.ZERO
var _wk_fr := Vector3.ZERO
var _wk_look := Vector3(0, -0.3, 1)
var _wk_wl := Vector3.ZERO
var _wk_wr := Vector3.ZERO
var _wk_cdir := Vector3.DOWN


func walking() -> bool:
	return phase == Phase.WALK


func _walk_on() -> bool:
	return phase == Phase.WALK and not _calibrating


## Seconds a walk of `dist` metres plus the settle takes at the usual pace.
static func walk_secs(dist: float) -> float:
	return _wk_walk_time(dist) + WK_SETTLE


## The longest walk that fits in `sec` seconds (0 if none does).
static func walk_dist_for(sec: float) -> float:
	var t := sec - WK_SETTLE - _wk_walk_time(WK_EASE)
	if t < 0.0:
		return 0.0
	return WK_EASE + t * WK_SPEED


static func _wk_walk_time(rem: float) -> float:
	var v := WK_SPEED
	if rem <= 0.0:
		return 0.0
	var ease := WK_EASE / (0.55 * v)
	if rem >= WK_EASE:
		return (rem - WK_EASE) / v + ease * log(1.0 / 0.45)
	return ease * log((0.45 + 0.55 * rem / WK_EASE) / 0.45)


## Starts a walk from `start` (world; its height is ignored) to the address
## stance `stance`. `height` gives the ground height for (x, z).
func walk_to(stance: Transform3D, start: Vector3, ball: Vector3, height: Callable) -> void:
	walk_target = stance
	walk_ball = ball
	_wk_height = height
	_wk_start = Vector2(start.x, start.z)
	var st2 := Vector2(stance.origin.x, stance.origin.z)
	_wk_dir = (st2 - _wk_start).normalized()
	_wk_len = maxf(0.0, (st2 - _wk_start).length() - 0.3)
	_wk_s = 0.0
	_wk_scale = 1.0
	_wk_settle = -1.0
	_wk_w = 1.0
	_wk_amp = 1.0
	walked = 0.0
	address()
	phase = Phase.WALK
	visible = true
	_walk_place()
	fade_in(0.4, 0.0)
	_apply_pose()


## The stance moved a little (the aim turned or the club changed) while he
## walks: end there instead.
func walk_retarget(stance: Transform3D) -> void:
	walk_target = stance
	if _wk_settle < 0.0:
		var st2 := Vector2(stance.origin.x, stance.origin.z)
		_wk_len = maxf(_wk_s, (st2 - _wk_start).dot(_wk_dir) - 0.3)


## Jumps to the end: standing at address in the stance.
func finish_walk() -> void:
	if phase != Phase.WALK:
		return
	address()
	_wk_w = 0.0
	_wk_settle = -1.0
	global_transform = walk_target
	_fade_rate = 0.0
	set_fade(1.0)
	_apply_pose()


## Makes the rest of the walk take about `sec` seconds (within a brisk or a
## slow walk), so he is in his stance as the camera arrives.
func walk_deadline(sec: float) -> void:
	if phase != Phase.WALK:
		return
	_wk_scale = clampf(_wk_left_nominal() / maxf(sec, 0.05), 0.75, 1.6)


func walk_time_left() -> float:
	if phase != Phase.WALK:
		return 0.0
	return _wk_left_nominal() / _wk_scale


func _wk_left_nominal() -> float:
	if _wk_settle < 0.0:
		return _wk_walk_time(_wk_len - _wk_s) + WK_SETTLE
	return maxf(WK_SETTLE - _wk_settle, 0.0)


func _wk_h(q: Vector2) -> float:
	if _wk_height.is_valid():
		return float(_wk_height.call(q.x, q.y))
	return walk_target.origin.y


func _wk_side(j: int) -> float:
	return 1.0 if j == 0 else -1.0


## Where a planted foot's ankle is for a pitch about the heel (pitch < 0)
## or the ball of the foot (pitch > 0). `plant` is the ground under the
## ankle with the foot flat.
func _wk_ankle(plant: Vector3, yaw: float, pitch: float, j: int) -> Vector3:
	var flat := plant + Vector3.UP * ankle_h
	if absf(pitch) < 1e-5:
		return flat
	var off := Vector3(0.0, -ankle_h, -0.07)
	if pitch > 0.0:
		off = Vector3(_ball_off_r.x * -_wk_side(j), -ankle_h, _ball_off_r.z)
	var yb := Basis(Vector3.UP, yaw)
	return flat + yb * off - yb * Basis(Vector3(1, 0, 0), pitch) * off


## Plant k of foot j: the ground point at the middle of its time on the ground.
func _wk_plant(k: int, j: int) -> Vector3:
	var o := 0.0 if j == 0 else 0.5
	var sk := (k + WK_STANCE * 0.5 - o) * 2.0 * WK_STRIDE
	var left := Vector2(_wk_dir.y, -_wk_dir.x)
	var q := _wk_start + _wk_dir * sk + left * _wk_side(j) * 0.095
	return Vector3(q.x, _wk_h(q), q.y)


func _wk_heading() -> float:
	return atan2(_wk_dir.x, _wk_dir.y)


func _walk_place() -> void:
	var q := _wk_start + _wk_dir * _wk_s
	var p := Vector3(q.x, _wk_h(q), q.y)
	global_transform = Transform3D(Basis(Vector3.UP, _wk_heading()), p)
	_wk_ps = _wk_s / WK_STRIDE
	_walk_feet_gait()


## Both feet from the distance walked: each is planted, then swings to its
## next plant one stride further on.
func _walk_feet_gait() -> void:
	var yaw := _wk_heading()
	for j in 2:
		var o := 0.0 if j == 0 else 0.5
		var c := _wk_s / (2.0 * WK_STRIDE) + o
		var k := floori(c)
		var f := c - k
		var fy := yaw + _wk_side(j) * 0.1
		_wk_fyw[j] = fy
		if f < WK_STANCE:
			var pitch := -0.22 * (1.0 - smoothstep(0.0, 0.08, f)) + 0.5 * smoothstep(WK_STANCE - 0.2, WK_STANCE, f)
			_wk_fpitch[j] = pitch
			_wk_fpos[j] = _wk_ankle(_wk_plant(k, j), fy, pitch, j)
		else:
			var u := (f - WK_STANCE) / (1.0 - WK_STANCE)
			var a0 := _wk_ankle(_wk_plant(k, j), fy, 0.5, j)
			var a1 := _wk_ankle(_wk_plant(k + 1, j), fy, -0.22, j)
			_wk_fpos[j] = a0.lerp(a1, smoothstep(0.0, 1.0, u)) + Vector3.UP * WK_LIFT * sin(PI * u)
			_wk_fpitch[j] = 0.5 * (1.0 - smoothstep(0.0, 0.45, u)) - 0.22 * smoothstep(0.55, 1.0, u)


## Where each foot ends in the stance (world ankle and yaw).
func _wk_stance_feet() -> Array:
	var st := 0.17 if is_putter else 0.23
	var ty := atan2(walk_target.basis.z.x, walk_target.basis.z.z)
	return [[walk_target * Vector3(st, ankle_h, -0.02), ty + 0.32],
		[walk_target * Vector3(-st, ankle_h, -0.02), ty + _trail_yaw(0.0)]]


func _walk_step(dt: float) -> void:
	if _wk_settle < 0.0:
		var left := _wk_len - _wk_s
		var v := WK_SPEED * _wk_scale * lerpf(0.45, 1.0, clampf(left / WK_EASE, 0.0, 1.0))
		_wk_s = minf(_wk_s + v * dt, _wk_len)
		walked = _wk_s
		_walk_place()
		_wk_w = 1.0
		_wk_amp = 1.0
		if _wk_s >= _wk_len - 1e-5:
			_wk_settle = 0.0
			_wk_from = global_transform
			_wk_s0 = [[_wk_fpos[0], _wk_fyw[0], _wk_fpitch[0]], [_wk_fpos[1], _wk_fyw[1], _wk_fpitch[1]]]
		return
	_wk_settle += dt * _wk_scale
	var u := clampf(_wk_settle / WK_SETTLE, 0.0, 1.0)
	if u >= 1.0:
		finish_walk()
		return
	var ty := atan2(walk_target.basis.z.x, walk_target.basis.z.z)
	var fy := atan2(_wk_from.basis.z.x, _wk_from.basis.z.z)
	var p := _wk_from.origin.lerp(walk_target.origin, smoothstep(0.0, 1.0, u))
	global_transform = Transform3D(Basis(Vector3.UP, lerp_angle(fy, ty, smoothstep(0.05, 0.85, u))), p)
	_wk_w = 1.0 - smoothstep(0.15, 1.0, u)
	_wk_amp = 1.0 - smoothstep(0.0, 0.5, u)
	# Step into the stance: the foot further from its spot goes first.
	var tgt := _wk_stance_feet()
	var d0: float = (_wk_s0[0][0] as Vector3).distance_to(tgt[0][0])
	var d1: float = (_wk_s0[1][0] as Vector3).distance_to(tgt[1][0])
	var first := 0 if d0 >= d1 else 1
	for j in 2:
		var win := Vector2(0.0, 0.55) if j == first else Vector2(0.35, 0.92)
		var e := smoothstep(win.x, win.y, u)
		var a: Vector3 = _wk_s0[j][0]
		var b: Vector3 = tgt[j][0]
		var lift := clampf(a.distance_to(b) * 0.35, 0.0, WK_LIFT)
		_wk_fpos[j] = a.lerp(b, e) + Vector3.UP * lift * sin(PI * e)
		_wk_fyw[j] = lerp_angle(float(_wk_s0[j][1]), float(tgt[j][1]), e)
		_wk_fpitch[j] = lerpf(float(_wk_s0[j][2]), 0.0, smoothstep(0.0, 0.6, e))


func _wk_foot_basis(j: int) -> Basis:
	return Basis(Vector3.UP, _wk_fyaw[j]) * Basis(Vector3(1, 0, 0), _wk_fpitch[j])


## The walking trunk, arms, club and eyes in the golfer's frame, then the
## stance numbers blended toward them by _wk_w.
func _walk_trunk() -> void:
	var xf := global_transform if is_inside_tree() else transform
	var inv := xf.affine_inverse()
	var gy := atan2(xf.basis.z.x, xf.basis.z.z)
	_wk_fl = inv * (_wk_fpos[0] as Vector3)
	_wk_fr = inv * (_wk_fpos[1] as Vector3)
	_wk_fyaw[0] = wrapf(float(_wk_fyw[0]) - gy, -PI, PI)
	_wk_fyaw[1] = wrapf(float(_wk_fyw[1]) - gy, -PI, PI)
	var x_hat := Vector3(1, 0, 0)
	var lf := cos(PI * _wk_ps) * _wk_amp           # +1 lead foot ahead, -1 trail foot ahead
	var pel := Basis(x_hat, 0.06) * Basis(Vector3.UP, -0.07 * lf)
	var ch := Basis(x_hat, 0.085) * Basis(Vector3.UP, 0.06 * lf)
	var ppos := rest_global[0].origin + Vector3(0.014 * sin(PI * _wk_ps) * _wk_amp, -0.04 - 0.014 * cos(TAU * _wk_ps) * _wk_amp, 0.0)
	# Keep both feet in reach (a slope, a long step): drop the hips if not.
	var drop := 0.0
	var root0 := rest_global[0].origin
	var reach := len_thigh + len_shin - 0.008
	for hf in [[_rest_pos("upperleg01.L"), _wk_fl], [_rest_pos("upperleg01.R"), _wk_fr]]:
		var hip: Vector3 = ppos + pel * ((hf[0] as Vector3) - root0)
		var dv: Vector3 = hip - (hf[1] as Vector3)
		var horiz := Vector2(dv.x, dv.z).length()
		if horiz < reach:
			var need := dv.y - sqrt(reach * reach - horiz * horiz)
			drop = maxf(drop, need)
	ppos.y -= drop
	# Shoulders for the walking trunk.
	var keep := [_r_pelvis, _r_chest, _pelvis_pos]
	_r_pelvis = pel
	_r_chest = ch
	_pelvis_pos = ppos
	var sh_l := _trunk_point(bi["upperarm01.L"])
	var sh_r := _trunk_point(bi["upperarm01.R"])
	var w := _wk_w
	_r_pelvis = Basis((keep[0] as Basis).get_rotation_quaternion().slerp(pel.get_rotation_quaternion(), w))
	_r_chest = Basis((keep[1] as Basis).get_rotation_quaternion().slerp(ch.get_rotation_quaternion(), w))
	_pelvis_pos = (keep[2] as Vector3).lerp(ppos, w)
	# Arms swing opposite to the legs; the trail hand carries the club, so
	# it swings less.
	var arm := (len_upper_arm + len_forearm) * 0.93
	var tl := -0.3 * lf
	var tr := 0.16 * lf
	_wk_wl = sh_l + Vector3(0.11, -cos(tl), sin(tl)).normalized() * arm
	_wk_wr = sh_r + Vector3(-0.09, -cos(tr), sin(tr) + 0.12).normalized() * arm
	# The club points ahead and down, its head kept well off the ground.
	var hand_y := _wk_wr.y - 0.08
	var cphi := clampf((hand_y - 0.34) / club_len, 0.15, 0.95)
	_wk_cdir = Vector3(-0.12, -cphi, sqrt(maxf(1.0 - cphi * cphi, 0.0))).normalized()
	# Eyes on the ball (or ahead, until it is in front).
	var bl := inv * walk_ball if walk_ball != Vector3.INF else Vector3(0, 0, 6)
	var head := Vector3(0.0, 1.62, 0.06)
	_wk_look = (bl - head).normalized()


func _walk_feet_local() -> void:
	_foot_l = _wk_fl
	_foot_r = _wk_fr
