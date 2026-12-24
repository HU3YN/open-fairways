extends SceneTree
## Lakeside integration: the Ultra water reflection (shaders/planar.gd)
## with replay cameras, photo mode and moving between holes and courses.
## Needs Forward+ and a display:
## xvfb-run -a godot --path . --rendering-method forward_plus --resolution 800x450 --windowed --script tools/reflection_test.gd -- --quick --course 1 --quality 2 --autoplay

var fails := 0
const PLANAR := "res://shaders/planar.gd"


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what, "   [", Time.get_ticks_msec() / 1000, " s]")
	if not ok:
		fails += 1


var _main: Node
var _frame := 0
var _lightened: Object


func _init() -> void:
	# Keep the software-rendered run tractable (as notes/lighting/pond.gd
	# does): a smaller shadow atlas, and the post effects that don't touch
	# the reflection logic turned down on this machine only.
	if "llvmpipe" in RenderingServer.get_video_adapter_name().to_lower():
		RenderingServer.directional_shadow_atlas_set_size(1024, true)
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	_run(_main)


func _process(_dt: float) -> bool:
	_frame += 1
	var g = _main.get("game") if _main else null
	if g and is_instance_valid(g) and g.env and g.env != _lightened and "llvmpipe" in RenderingServer.get_video_adapter_name().to_lower():
		_lightened = g.env
		var e: Environment = g.env.env
		e.sky.radiance_size = Sky.RADIANCE_SIZE_64
		e.volumetric_fog_enabled = false
		e.ssil_enabled = false
		e.ssao_enabled = false
		e.sdfgi_enabled = false
		e.ssr_enabled = false
	# Also hide the instanced plants (grass, flowers, trees) on this machine:
	# they don't take part in the reflection logic and cost most of the
	# software-rendered frame.
	if g and is_instance_valid(g) and g.world and "llvmpipe" in RenderingServer.get_video_adapter_name().to_lower() and _frame % 20 == 0:
		for n in g.world.find_children("*", "MultiMeshInstance3D", true, false):
			(n as Node3D).visible = false
	if _frame % 100 == 0:
		print("  frame ", _frame, " at ", Time.get_ticks_msec() / 1000, " s, state ", (g.state if g and is_instance_valid(g) else -1))
	return false


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _mirrors() -> Array:
	var out: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.get_script() and (n.get_script() as Script).resource_path == PLANAR:
			out.append(n)
		stack.append_array(n.get_children())
	return out


func _wait_aim(main: Node) -> Game:
	for i in 200000:
		await process_frame
		var g: Game = main.get("game")
		if g and is_instance_valid(g) and g.state == Game.S.AIM:
			return g
	return null


## True when the mirror camera is the main camera bounced in the water.
func _follows(m: Node, cam: Camera3D) -> bool:
	if m.active == null:
		return false
	var level: float = m.active.global_position.y
	var mp: Vector3 = m.mirror.global_position
	var cp := cam.global_position
	return absf(mp.x - cp.x) < 0.02 and absf(mp.z - cp.z) < 0.02 and absf(mp.y - (2.0 * level - cp.y)) < 0.02


func _look_at_pond(g: Game, m: Node) -> Camera3D:
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var pool: MeshInstance3D = m.surfaces[0]
	var c := pool.global_transform * pool.get_aabb().get_center()
	cam.global_position = c + Vector3(18.0, 7.0, 18.0)
	cam.look_at(c, Vector3.UP)
	return cam


func _run(main: Node) -> void:
	var g: Game = await _wait_aim(main)
	print("  first hole ready at ", Time.get_ticks_msec() / 1000, " s")
	_check(RenderingServer.get_current_rendering_method() == "forward_plus" and g.quality == 2, "Ultra on Forward+")
	# Find a hole with water.
	var water_k := -1
	for k in g.holes.size():
		if g.hole_k != k:
			g.hole_k = k
			g.load_hole()
			g = await _wait_aim(main)
		var ms := _mirrors()
		print("  hole ", k + 1, " loaded at ", Time.get_ticks_msec() / 1000, " s, reflections ", ms.size())
		var wants: bool = g.world._mirror_wanted()
		var variant: bool = g.world.terrain_mat.shader.code.contains("#define WATER_MIRROR")
		if ms.size() != (1 if wants else 0) or variant != wants:
			_check(false, "hole %d: %d reflections, mirror wanted %s, ground variant %s" % [k + 1, ms.size(), wants, variant])
		if wants:
			water_k = k
			break
	_check(water_k >= 0, "found a hole with water (hole %d)" % (water_k + 1))
	var m: Node = _mirrors()[0]
	_check(m.process_mode == Node.PROCESS_MODE_ALWAYS, "the reflection keeps running while paused")
	# Normal play: the camera rig frozen and pointed at the pond.
	g.autoplay = false
	g.cam.set_frozen(true)
	var cam := _look_at_pond(g, m)
	await _frames(4)
	_check(_follows(m, cam), "in play the mirror camera is the shot camera bounced in the water")
	g.cam.set_frozen(false)
	# Photo mode: paused, the free camera moves, the mirror follows.
	g._set_paused(true)
	g._on_menu("photo")
	await _frames(3)
	var before: Vector3 = m.mirror.global_position
	cam = _look_at_pond(g, m)
	cam.global_position += Vector3(-6.0, 3.0, 4.0)
	cam.look_at(m.surfaces[0].global_transform * m.surfaces[0].get_aabb().get_center(), Vector3.UP)
	await _frames(4)
	_check(get_root().get_tree().paused and _follows(m, cam) and m.mirror.global_position.distance_to(before) > 1.0, "photo mode: paused, the free camera moved %.1f m and the mirror followed" % m.mirror.global_position.distance_to(before))
	g.photo.stop()
	g._set_paused(false)
	await _frames(3)
	# Replay: let the computer hit one shot, then watch the replay.
	g.autoplay = true
	var s0: int = g.strokes
	for i in 200000:
		await process_frame
		if g.strokes > s0 and (g.state == Game.S.AIM or g.state == Game.S.HOLE_DONE):
			break
	g.autoplay = false
	await _frames(2)
	var ready: bool = g._replay_ready()
	g._start_replay()
	var seen := 0
	var followed := 0
	for i in 2400:
		await process_frame
		if g.state != Game.S.REPLAY:
			break
		var c3 := root.get_viewport().get_camera_3d()
		if m.active:
			seen += 1
			if _follows(m, c3):
				followed += 1
	_check(ready and (seen == 0 or followed >= seen - 1), "replay: the mirror followed the replay cameras on %d of %d frames with water in view" % [followed, seen])
	if g.state == Game.S.REPLAY:
		g._replay_update(0.0)
	# Next holes: the old reflection goes, a new one only with water.
	var old: WeakRef = weakref(m)
	var count_ok := true
	for step in 3:
		g.hole_k = (g.hole_k + 1) % g.holes.size()
		g.load_hole()
		g = await _wait_aim(main)
		await _frames(3)
		var ms := _mirrors()
		var wants: bool = g.world._mirror_wanted()
		if ms.size() != (1 if wants else 0):
			count_ok = false
			print("  hole %d: %d reflections, water %s" % [g.hole_k + 1, ms.size(), wants])
	_check(count_ok and old.get_ref() == null, "moving hole to hole: the old reflection is freed and each hole has one only if it has water")
	# Another course from the menu path.
	var other: int = (int(g.course_i) + 1) % CourseCatalog.course_count()
	# The way a player gets there: back to the menu (which frees the round),
	# then another course.
	main.show_menu()
	await _frames(3)
	main.start_game(other, 1, 2, 0)
	g = await _wait_aim(main)
	await _frames(3)
	var ms2 := _mirrors()
	for mm in ms2:
		print("  reflection under ", (mm as Node).get_path())
	_check(g.course_i == other and ms2.size() == (1 if g.world._mirror_wanted() else 0), "a new course: %d reflection(s), water %s, none left from the last course" % [ms2.size(), g.world._mirror_wanted()])
	print("REFLECTION TEST DONE, fails: %d" % fails)
	quit()
