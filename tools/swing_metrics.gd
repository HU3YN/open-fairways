extends SceneTree
# Measures the golfer's swing on a fixed clock, with no rendering, and prints
# the numbers a coach looks at (round 17):
#   godot --headless --path . --script tools/swing_metrics.gd -- <club> [power]
# Address: hip hinge (spine tilt from vertical), knee flex.
# Top: shoulder and hip turn, lead arm bend.
# Impact: hands ahead of the ball, lead arm bend, hip and shoulder turn,
#   trail heel height, club head miss.
# Finish: lead leg lean, trail heel and toe heights, chest turn.
# Through the whole shot: planted feet sliding, hands passing through the
# body, and "snaps" (a bone whose speed jumps between two frames).

const DT := 1.0 / 60.0
var g: Golfer
var sk: Skeleton3D
var clock := 0.0
var prev := PackedVector3Array()
var prev_v := PackedFloat32Array()
var snaps := []
var lead_ankle0 := Vector3.INF
var trail_toe0 := Vector3.INF
var slide := {"lead_ankle": 0.0, "trail_toe": 0.0}
var clip := {"hand_body": 9.0, "club_body": 9.0, "elbow_body": 9.0}
var impact_seen := false
var trace := OS.get_environment("TRACE")
var trace_from := float(OS.get_environment("TFROM")) if OS.get_environment("TFROM") != "" else 0.0
var trace_to := float(OS.get_environment("TTO")) if OS.get_environment("TTO") != "" else 0.0
var clip_t := {}
var slide_t := {}


func bp(n: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(n)).origin


func ang(a: Vector3, b: Vector3, c: Vector3) -> float:
	return rad_to_deg((a - b).angle_to(c - b))


func flat_yaw(v: Vector3) -> float:
	return rad_to_deg(atan2(v.z, v.x))


func spine_tilt() -> float:
	var v := bp("neck01") - bp("spine05")
	return rad_to_deg(v.angle_to(Vector3.UP))


func knee_flex(side: String) -> float:
	return 180.0 - ang(bp("upperleg01." + side), bp("lowerleg01." + side), bp("foot." + side))


func arm_bend(side: String) -> float:
	return 180.0 - ang(bp("upperarm01." + side), bp("lowerarm01." + side), bp("wrist." + side))


func shoulder_turn() -> float:
	return flat_yaw(bp("upperarm01.L") - bp("upperarm01.R"))


func hip_turn() -> float:
	return flat_yaw(bp("upperleg01.L") - bp("upperleg01.R"))


func report(label: String) -> void:
	var w := bp("wrist.L")
	var heel_r := bp("foot.R").y - g.ankle_h
	var line := "%-8s t=%5.2f tilt=%5.1f knee L/R=%5.1f/%5.1f sh_turn=%6.1f hip_turn=%6.1f lead_arm_bend=%5.1f trail_arm_bend=%5.1f" % [
		label, clock, spine_tilt(), knee_flex("L"), knee_flex("R"), shoulder_turn(), hip_turn(), arm_bend("L"), arm_bend("R")]
	line += " hands_ahead=%+.3f hands_y=%.2f trail_heel=%.3f hipR=%s" % [w.x - g.ball_local.x, w.y, heel_r, str(bp("upperleg01.R").snapped(Vector3.ONE * 0.001))]
	var lead_leg := bp("foot.L") - bp("upperleg01.L")
	line += " lead_leg_lean=%+.1f" % rad_to_deg(atan2(lead_leg.x, -lead_leg.y))
	if g.club_head:
		line += " head_miss=%.3f" % (g.club_head_global() - g.ball_local).length()
	print(line)


func step() -> void:
	g.debug_advance(DT)
	clock += DT
	var n := sk.get_bone_count()
	var biggest := 0.0
	var who := ""
	for i in n:
		var p := sk.get_bone_global_pose(i).origin
		if prev.size() == n:
			var v := p.distance_to(prev[i]) / DT
			var pv := prev_v[i]
			# A snap: speed jumps by more than 2.5 m/s in one frame and to more
			# than twice what it was (smooth fast motion builds up over frames).
			if v - pv > 2.5 and v > pv * 2.0 and v - pv > biggest:
				biggest = v - pv
				who = sk.get_bone_name(i)
			prev_v[i] = v
			prev[i] = p
	if prev.size() != n:
		prev.resize(n)
		prev_v.resize(n)
		for i in n:
			prev[i] = sk.get_bone_global_pose(i).origin
			prev_v[i] = 0.0
	if trace != "" and clock > trace_from and clock < trace_to:
		var tp := bp(trace)
		print("TRACE t=%.3f %s %s phase=%s alpha=%.3f beta=%.3f" % [clock, trace, str(tp.snapped(Vector3.ONE * 0.001)), Golfer.Phase.keys()[g.phase], g.alpha, g.beta])
	if biggest > 0.0:
		snaps.append([clock, who, biggest, Golfer.Phase.keys()[g.phase]])
	# Planted feet.
	var la := bp("foot.L")
	var tt := bp("toe3-1.R")
	if lead_ankle0 == Vector3.INF:
		lead_ankle0 = la
		trail_toe0 = tt
	var dl := la.distance_to(lead_ankle0)
	if dl > slide["lead_ankle"]:
		slide["lead_ankle"] = dl
		slide_t["lead_ankle"] = "t=%.2f %s" % [clock, Golfer.Phase.keys()[g.phase]]
	var dtt := Vector2(tt.x, tt.z).distance_to(Vector2(trail_toe0.x, trail_toe0.z))
	if dtt > slide["trail_toe"]:
		slide["trail_toe"] = dtt
		slide_t["trail_toe"] = "t=%.2f %s" % [clock, Golfer.Phase.keys()[g.phase]]
	# Hands, elbows and the club head against the trunk (a capsule from the
	# pelvis to the neck, about 0.15 m round).
	var a := bp("spine05")
	var b := bp("spine01")
	for nm in ["wrist.L", "wrist.R"]:
		_clip("hand_body", _seg_dist(bp(nm), a, b), nm)
	for nm in ["lowerarm01.L", "lowerarm01.R"]:
		_clip("elbow_body", _seg_dist(bp(nm), a, b), nm)
	if g.club_head:
		_clip("club_body", _seg_dist(g.club_head_global(), a, b), "head")


func _clip(k: String, d: float, who: String) -> void:
	if d < clip[k]:
		clip[k] = d
		clip_t[k] = "%s t=%.2f %s" % [who, clock, Golfer.Phase.keys()[g.phase]]


func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var club := int(args[0]) if args.size() > 0 else 6
	var pw := float(args[1]) if args.size() > 1 else 1.0
	g = Golfer.new()
	root.add_child(g)
	g.set_club(club)
	g.frozen = true
	g.address()
	g.impact.connect(func(): impact_seen = true)
	_pw = pw


var _pw := 1.0
var _done := false


func _process(_d: float) -> bool:
	if _done:
		return true
	_done = true
	sk = g.sk
	var pw := _pw
	# Settle at address.
	for i in 120:
		step()
	print("BONES %d ball_local %s" % [sk.get_bone_count(), str(g.ball_local.snapped(Vector3.ONE * 0.001))])
	report("ADDRESS")
	var p := 0.0
	g.begin_backswing()
	while p < pw:
		p = minf(p + DT / 1.1, pw)
		g.set_backswing(p)
		step()
	for i in 18:
		g.set_backswing(pw)
		step()
	report("TOP")
	g.begin_downswing(1.0)
	while not impact_seen:
		step()
	report("IMPACT")
	while g.phase != Golfer.Phase.FINISH:
		step()
	for i in 30:
		step()
	report("FINISH")
	for i in int((Golfer.FINISH_HOLD + Golfer.RELAX_TIME + 0.5) / DT):
		step()
	report("RELAXED")
	for k in slide:
		print("SLIDE %s %.3f m (%s)" % [k, slide[k], slide_t.get(k, "")])
	for k in clip:
		print("CLEAR %s %.3f m (%s)" % [k, clip[k], clip_t.get(k, "")])
	snaps.sort_custom(func(x, y): return x[2] > y[2])
	print("SNAPS %d" % snaps.size())
	for s in snaps.slice(0, 8):
		print("  t=%.2f %s +%.1f m/s (%s)" % [s[0], s[1], s[2], s[3]])
	return true
