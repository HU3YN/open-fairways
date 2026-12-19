extends SceneTree
# Renders the game's procedural trees next to the art team's stand-ins
# (Botany) with the real foliage material and course lighting.
#   xvfb-run -a godot --path . --resolution 960x540 --windowed --script tools/view_botany.gd -- [course]
# Writes /tmp/botany_<view>.png. Env SHOT_Q quality (default 2).
var frames := 0
var cam: Camera3D
var views := []
var vi := 0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var course := int(args[0]) if args.size() > 0 else 1
	var q := int(OS.get_environment("SHOT_Q")) if OS.has_environment("SHOT_Q") else 2
	var theme: Dictionary = CourseCatalog.get_course(course)["theme"]
	root.add_child(WorldEnv.create(theme, q, 0))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = theme["rough"]
	ground.material_override = gm
	root.add_child(ground)
	Textures.ensure()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/foliage.gdshader")
	mat.set_shader_parameter("leaf_tex", Textures.leaf_tex)
	mat.set_shader_parameter("needle_tex", Textures.needle_tex)
	var leaf: Color = theme["leaf"]
	var bark: Color = theme["bark"]
	var tt := OS.get_environment("TREE") if OS.has_environment("TREE") else "oak"
	var row := [
		[TreeFactory.build_mesh(tt, 0, leaf, bark, true), Vector3(-7, 0, 0)],
		[Botany.mesh(tt, false, leaf, bark), Vector3(7, 0, 0)],
		[TreeFactory.build_mesh("shrub", 0, leaf, bark, true), Vector3(-3, 0, 12)],
		[Botany.mesh("shrub", false, leaf, bark), Vector3(3, 0, 12)],
		[Botany.mesh(tt, true, leaf, bark), Vector3(21, 0, 0)],
	]
	for r in row:
		var mi := MeshInstance3D.new()
		mi.mesh = r[0]
		mi.material_override = mat
		mi.position = r[1]
		root.add_child(mi)
	cam = Camera3D.new()
	cam.fov = 55
	root.add_child(cam)
	views = [
		["trees", Vector3(4, 5, 30), Vector3(4, 4.5, 0)],
		["near", Vector3(8, 2.5, 10), Vector3(7, 4.5, 0)],
		["shrubs", Vector3(0, 1.8, 19), Vector3(0, 0.8, 12)],
		["trees_b", Vector3(4, 5, -30), Vector3(4, 4.5, 0)],
		["near_b", Vector3(6, 2.5, -10), Vector3(7, 4.5, 0)],
		["shrubs_b", Vector3(0, 1.8, 5), Vector3(0, 0.8, 12)],
		["far", Vector3(4, 4, 160), Vector3(4, 4, 0)],
		["far2", Vector3(30, 6, 240), Vector3(4, 4, 0)],
	]
	if OS.has_environment("VIEWS"):
		var keep := OS.get_environment("VIEWS").split(",")
		views = views.filter(func(v): return keep.has(v[0]))


func _set_view() -> void:
	var v: Array = views[vi]
	cam.position = v[1]
	cam.look_at(v[2])
	frames = 0


func _process(_d: float) -> bool:
	if frames == 0 and vi == 0 and cam.position == Vector3.ZERO:
		_set_view()
	frames += 1
	if frames == 12:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("/tmp/botany_%s.png" % views[vi][0])
		vi += 1
		if vi >= views.size():
			return true
		_set_view()
	return false
