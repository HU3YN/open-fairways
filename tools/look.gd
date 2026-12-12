extends SceneTree
# Renders views of one hole to PNG, for checking things the audit found.
#   xvfb-run -a godot --path . --resolution 960x540 --windowed --script tools/look.gd -- <course> <hole> "name:x,y,z:tx,ty,tz" ...
# A view may give "name:@x,z:d" to look at ground point x,z from d metres away
# (from the south-west, 35 degrees down).
# Env: SHOT_Q quality (default 0), SHOT_DIR output folder (default /tmp/look).
var frames := 0
var cam: Camera3D
var world: HoleWorld
var lay: HoleLayout
var views: Array = []
var vi := 0
var out_dir := OS.get_environment("SHOT_DIR") if OS.has_environment("SHOT_DIR") else "/tmp/look"
var args: PackedStringArray


func _init() -> void:
	args = OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(out_dir)
	lay = HoleLayout.new(int(args[0]), int(args[1]))
	var q := int(OS.get_environment("SHOT_Q")) if OS.has_environment("SHOT_Q") else 0
	world = HoleWorld.create(lay, q)
	root.add_child(WorldEnv.create(lay.theme, q, 0))
	root.add_child(world)
	world.set_wind(Vector2(0.7, 0.7), 8.0)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	if OS.has_environment("LOOK_GALLERY"):
		var g: Node3D = load("res://scripts/gallery.gd").new()
		root.add_child(g)
		g.setup(world, q, null, 1.0)
		var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
		var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
		g.on_new_shot(tee, tee + Vector3(0.6, 0, 0), pin)
	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 6000
	root.add_child(cam)


func _v(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _process(_dt: float) -> bool:
	frames += 1
	if frames == 3:
		for i in range(2, args.size()):
			var parts := args[i].split(":")
			if parts[1].begins_with("@"):
				var xz := parts[1].substr(1).split(",")
				var x := float(xz[0])
				var z := float(xz[1])
				var d := float(parts[2])
				var t := Vector3(x, world.terrain.height(x, z) + 0.3, z)
				views.append([parts[0], t + Vector3(-0.6, 0.7, -0.6).normalized() * d, t])
			else:
				views.append([parts[0], _v(parts[1]), _v(parts[2])])
	if frames < 8 or views.is_empty():
		return false
	var k := frames - 8
	if k % 6 == 0:
		if vi >= views.size():
			return true
		var v: Array = views[vi]
		cam.global_position = v[1]
		cam.look_at(v[2])
	elif k % 6 == 5:
		var v2: Array = views[vi]
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out_dir, v2[0]])
		print("saved ", v2[0])
		vi += 1
	return false
