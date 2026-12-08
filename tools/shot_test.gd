extends SceneTree
# Renders a few views of a hole to PNG so the look can be checked.
# xvfb-run godot --path . --script tools/shot_test.gd -- <course> <hole>
var frames := 0
var cam: Camera3D
var world: HoleWorld
var views: Array = []
var vi := 0
var out_dir := OS.get_environment("SHOT_DIR") if OS.has_environment("SHOT_DIR") else "/tmp/shots"

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var c := int(args[0]) if args.size() > 0 else 0
	var h := int(args[1]) if args.size() > 1 else 0
	DirAccess.make_dir_recursive_absolute(out_dir)
	var lay := HoleLayout.new(c, h)
	if args.size() > 3 and args[3] == "nograss":
		lay.theme["grass"] = 0.0
	var t0 := Time.get_ticks_msec()
	var q := int(OS.get_environment("SHOT_Q")) if OS.has_environment("SHOT_Q") else 1
	RenderingServer.directional_shadow_atlas_set_size(8192 if q >= 2 else 4096, true)
	world = HoleWorld.create(lay, q)
	print("built in ", Time.get_ticks_msec() - t0, " ms")
	var light := int(OS.get_environment("SHOT_LIGHT")) if OS.has_environment("SHOT_LIGHT") else 0
	var we := WorldEnv.create(lay.theme, q, light)
	root.add_child(we)
	if args.size() > 3 and args[3] == "noshadow":
		we.sun.shadow_enabled = false
	if args.size() > 3 and args[3] == "noao":
		we.env.ssao_enabled = false
	root.add_child(world)
	world.set_wind(Vector2(0.7, 0.7), 8.0)
	if not OS.has_environment("SHOT_NOLIFE") and world.get_node_or_null("CourseLife") == null:
		var life := CourseLife.new()
		world.add_child(life)
		life.setup(world, q)
	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 6000
	root.add_child(cam)
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
	var d := lay.route_dir(0.0)
	var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
	var gd := lay.green_dir
	var mid := lay.route_point(lay.length_m * 0.55)
	var midv := Vector3(mid.x, world.terrain.height(mid.x, mid.y), mid.y)
	views = [
		["tee", tee - Vector3(d.x, 0, d.y) * 6.0 + Vector3(0, 2.2, 0), tee + Vector3(d.x, 0, d.y) * 100.0],
		["approach", pin - Vector3(gd.x, 0, gd.y) * 60.0 + Vector3(0, 4, 0), pin],
		["green", pin - Vector3(gd.x, 0, gd.y) * 12.0 + Vector3(0, 2.0, 0), pin],
		["aerial", midv + Vector3(0, 260, 0) - Vector3(d.x, 0, d.y) * 140.0, midv],
		["menu", pin + Vector3(50, 24, 40), pin],
	]
	# "sun": from the tee looking toward the sun, low over the horizon.
	var sd: Vector3 = we.sun.transform.basis.z
	var sflat := Vector3(sd.x, 0.0, sd.z).normalized()
	views.append(["sun", tee + Vector3(0, 2.5, 0), tee + Vector3(0, 2.5, 0) + sflat * 100.0 + Vector3(0, 9.0, 0)])
	# "sea": from the tee toward the nearest boat (holes by the ocean).
	var sl := world.get_node_or_null("SeaLife")
	if sl and not sl.boats.is_empty():
		var bt: Vector3 = sl.boats[0]["node"].position
		for b in sl.boats:
			var bp: Vector3 = b["node"].position
			if Vector2(bp.x, bp.z).distance_to(lay.tee_pos) < Vector2(bt.x, bt.z).distance_to(lay.tee_pos):
				bt = bp
		views.append(["sea", tee + Vector3(0, 3.0, 0), bt + Vector3(0, 4.0, 0)])
		var away := (bt - tee) * Vector3(1, 0, 1)
		views.append(["boat", bt - away.normalized() * 45.0 + Vector3(0, 9.0, 0), bt + Vector3(0, 3.0, 0)])
		views.append(["boattop", bt + Vector3(30.0, 55.0, 30.0), bt])
		# Along the sea toward the sun, for the glitter path.
		views.append(["glitter", bt - sflat * 60.0 + Vector3(0, 10.0, 0), bt + sflat * 300.0])
	if args.size() > 2:
		var keep: PackedStringArray = args[2].split(",")
		views = views.filter(func(v): return keep.has(v[0]))
	_set_view()

func _set_view() -> void:
	var v: Array = views[vi]
	cam.look_at_from_position(v[1], v[2], Vector3.UP)

func _process(_dt: float) -> bool:
	frames += 1
	if frames % 12 == 0:
		var img := root.get_viewport().get_texture().get_image()
		var args := OS.get_cmdline_user_args()
		var tag := "%s_%s" % [args[0] if args.size() > 0 else "0", args[1] if args.size() > 1 else "0"]
		if OS.has_environment("SHOT_LIGHT"):
			tag += "_L" + OS.get_environment("SHOT_LIGHT")
		img.save_png("%s/%s_%s.png" % [out_dir, tag, views[vi][0]])
		vi += 1
		if vi >= views.size():
			return true
		_set_view()
	return false
