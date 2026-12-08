extends SceneTree
## Close-up renders of CourseLife: golfers on the next tee at points of the
## swing, the clubhouse, the neighbouring hole, a cart.
## xvfb-run godot --path . --script tools/life_view.gd -- <course> <hole> [views]
## views: swing,club,fair,cart (default all). SHOT_DIR, SHOT_Q as shot_test.
var frames := 0
var cam: Camera3D
var world: HoleWorld
var life: CourseLife
var views: Array = []
var vi := 0
var out_dir := OS.get_environment("SHOT_DIR") if OS.has_environment("SHOT_DIR") else "/tmp/shots"
var tag := ""

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var c := int(args[0]) if args.size() > 0 else 0
	var h := int(args[1]) if args.size() > 1 else 0
	tag = "%d_%d" % [c, h]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var lay := HoleLayout.new(c, h)
	var q := int(OS.get_environment("SHOT_Q")) if OS.has_environment("SHOT_Q") else 1
	world = HoleWorld.create(lay, q)
	root.add_child(WorldEnv.create(lay.theme, q, 0))
	root.add_child(world)
	world.set_wind(Vector2(0.7, 0.7), 8.0)
	life = CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	cam = Camera3D.new()
	cam.fov = 40
	cam.far = 6000
	root.add_child(cam)
	var want: PackedStringArray = (args[2] if args.size() > 2 else "swing,club,fair,cart").split(",")
	var g = life._near_group
	if want.has("swing") and g != null:
		for u in [0.05, 0.45, 0.62, 0.75, 0.9]:
			views.append(["swing%02d" % int(u * 100), u])
	if want.has("club") and life._club_root:
		views.append(["club", -1.0])
	if want.has("fair") and not life._fair.is_empty():
		views.append(["fair", -1.0])
	if want.has("cart"):
		views.append(["cart", -1.0])

func _setup_view() -> void:
	var v: Array = views[vi]
	var nm: String = v[0]
	if nm.begins_with("swing"):
		var g = life._near_group
		var pr = g.members[0]
		pr.p = g.tee
		pr.target = g.tee
		pr.face = Vector2(-g.shot_dir.y, g.shot_dir.x)
		pr.yaw = atan2(pr.face.x, pr.face.y)
		g.stage = 99
		pr.swing_t = float(v[1]) * CourseLife.SWING_TIME
		var p := life._g3(g.tee)
		# From in front of the golfer, a little to the side.
		var f := Vector3(pr.face.x, 0, pr.face.y)
		var sd := Vector3(g.shot_dir.x, 0, g.shot_dir.y)
		cam.look_at_from_position(p + f * 5.5 - sd * 2.0 + Vector3(0, 1.6, 0), p + Vector3(0, 1.0, 0), Vector3.UP)
	elif nm == "club":
		var cr: Node3D = life._club_root
		var fwd := cr.global_transform.basis.z
		var c := cr.global_position
		cam.look_at_from_position(c + fwd * 45.0 + cr.global_transform.basis.x * 18.0 + Vector3(0, 7, 0), c + Vector3(0, 3, 0), Vector3.UP)
	elif nm == "fair":
		var g = null
		for gg in life._groups:
			if gg.mode == "walk":
				g = gg
		var m = g.members[0] if g else null
		var tp: Vector2 = m.p if m else life._fair["line"][int(life._fair["line"].size() * 0.6)]
		var tv := life._g3(tp)
		var line: PackedVector2Array = life._fair["line"]
		var d := (line[line.size() - 1] - line[0]).normalized()
		var r := Vector2(-d.y, d.x)
		var cp := tp - d * 40.0 + r * 25.0
		cam.look_at_from_position(life._g3(cp) + Vector3(0, 9, 0), tv + Vector3(0, 1, 0), Vector3.UP)
	elif nm == "cart":
		var best = null
		for vh in life._vehicles:
			if vh != life._mower and vh.riders.size() > 0:
				best = vh
		if best == null:
			best = life._vehicles[0]
		var x: Transform3D = best.xf
		cam.look_at_from_position(x.origin + x.basis.z * 6.0 + x.basis.x * 4.0 + Vector3(0, 2.0, 0), x.origin + Vector3(0, 0.8, 0), Vector3.UP)

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 3:
		_setup_view()
	if frames >= 3 and views.size() > 0 and views[vi][0].begins_with("swing"):
		# Hold the pose: undo this frame's advance.
		var pr = life._near_group.members[0]
		pr.swing_t = float(views[vi][1]) * CourseLife.SWING_TIME
	if frames % 10 == 0:
		if views.is_empty():
			return true
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/life_%s_%s.png" % [out_dir, tag, views[vi][0]])
		vi += 1
		if vi >= views.size():
			return true
		_setup_view()
	return false
