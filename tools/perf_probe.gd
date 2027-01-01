extends SceneTree
## Round 114: counts what a view costs, for the optimisation stops.
## Starts the game with the options given after `--` (as main.gd reads
## them), lets the computer play, and at each view prints:
##   PROBE <view> draws=.. (scene/shadow) objects=.. prims=..k script=..ms physics=..ms
## Views: tee, approach, green (first aim of a hole, the next aim, the
## first putt), or drive (Free roam, in the cart, rolling forward), or
## range (the driving range's tee). With --bd it also hides one group of
## things at a time (by shader) and prints what each group adds:
##   PARTS <view> <group> draws=.. prims=..k
## With --trees it splits the course's trees the same way (drawn trees,
## shadow-only stand-ins, edge shrubs):
##   TREES <view> <part> nodes=.. draws=.. prims=..k
## --shot <dir> saves a picture of each view; with --still it is taken
## from a fixed camera with the clouds and leaves held still, for before
## and after comparisons.
## Draw counts need a real renderer (run under xvfb with
## --rendering-method gl_compatibility); headless gives script time only.
## Examples:
##   godot --headless --path . --script tools/perf_probe.gd -- --quick --course 0 --holes 1 --quality 0 --autoplay
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 1280x720 --windowed --audio-driver Dummy --script tools/perf_probe.gd -- --roam --course 1 --quality 0 --bd

var opts := {}
var views := {}      # view name -> done
var FRAMES := 45
var _t_first := 0
var _t_last := 0
var _phys_first := 0
var _phys_last := 0
var proc_us := PackedInt64Array()    # script time of each frame (_process of every node)
var phys_us := PackedInt64Array()    # physics-step script time, summed per frame
var _phys_acc := 0


## Runs first and last in every process (and physics) step, so the time
## between the two is the time every node's _process took that frame.
class Stamp extends Node:
	var probe
	var first := true
	func _init(p, f: bool) -> void:
		probe = p
		first = f
		process_priority = -1000000 if f else 1000000
		process_physics_priority = -1000000 if f else 1000000
		process_mode = Node.PROCESS_MODE_ALWAYS
	func _process(_dt: float) -> void:
		var now := Time.get_ticks_usec()
		if first:
			probe._t_first = now
		else:
			probe.proc_us.append(now - probe._t_first)
			probe.phys_us.append(probe._phys_acc)
			probe._phys_acc = 0
	func _physics_process(_dt: float) -> void:
		var now := Time.get_ticks_usec()
		if first:
			probe._phys_first = now
		else:
			probe._phys_acc += now - probe._phys_first


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i].begins_with("--"):
			opts[args[i].substr(2)] = args[i + 1] if i + 1 < args.size() and not args[i + 1].begins_with("--") else true
	FRAMES = int(opts.get("frames", 45))
	root.add_child(Stamp.new(self, true))
	root.add_child(Stamp.new(self, false))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run(main)


## At least n frames and one second.
func _frames(n: int) -> void:
	var t := Time.get_ticks_msec()
	for i in n:
		await process_frame
	while Time.get_ticks_msec() - t < 1000:
		await process_frame


func _wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < int(s * 1000.0):
		await process_frame


func _run(main: Node) -> void:
	var game: Game = null
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 240000:
		await process_frame
		game = main.get("game")
		if game and (game.state == Game.S.AIM or game.state == Game.S.DRIVE):
			break
	if game == null:
		print("PROBE no game")
		quit(1)
		return
	if game.help_open:
		game._toggle_help(false)
	game.hold_aim = true
	await _frames(30)
	if game.roam:
		await _frames(30)
		Input.action_press("spin_up")
		await _sample(game, "drive")
		Input.action_release("spin_up")
	elif game.driving_range:
		await _sample(game, "range")
	else:
		await _sample(game, "tee")
		# Then from 150 yards and on the green (the same hole, placed there).
		for v in [[1, "approach"], [5, "green"]]:
			game.ball_pos = game._prac_pos(v[0])
			game._new_shot()
			game._enter_aim()
			game.cam.snap()
			await _frames(40)
			await _sample(game, v[1])
	print("PROBE done")
	quit(0)


func _info(vp: Viewport) -> Array:
	var r := []
	for ty in [Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_TYPE_SHADOW]:
		r.append(vp.get_render_info(ty, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		r.append(vp.get_render_info(ty, Viewport.RENDER_INFO_OBJECTS_IN_FRAME))
		r.append(vp.get_render_info(ty, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
	return r


func _sample(game: Game, view: String) -> void:
	var vp := root.get_viewport()
	var sum := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	proc_us.clear()
	phys_us.clear()
	for f in FRAMES:
		await process_frame
		var r := _info(vp)
		for i in 6:
			sum[i] += r[i]
	var k := float(FRAMES)
	print("PROBE %-8s draws=%4.0f (scene %4.0f / shadow %4.0f) objects=%4.0f (shadow %4.0f) prims=%6.0fk (shadow %5.0fk) script=%.2fms (median %.2f, worst %.2f) physics=%.2fms scale=%.2f msaa=%d proxies=%d" % [
		view, (sum[0] + sum[3]) / k, sum[0] / k, sum[3] / k, sum[1] / k, sum[4] / k, (sum[2] + sum[5]) / k / 1000.0, sum[5] / k / 1000.0,
		_mean(proc_us), _median(proc_us), _max(proc_us), _mean(phys_us), vp.scaling_3d_scale, vp.msaa_3d, Perf.proxies_added])
	if opts.has("shot") and not opts.has("still"):
		var img := vp.get_texture().get_image()
		if img:
			DirAccess.make_dir_recursive_absolute(str(opts["shot"]))
			img.save_png("%s/%s.png" % [opts["shot"], view])
	if opts.has("bd"):
		await _parts(game, view)
	if opts.has("sd"):
		await _script_parts(game, view)
	if opts.has("trees"):
		await _tree_parts(game, view)
	if opts.has("shot") and opts.has("still"):
		await _still_shot(game, view)


## Round 118 (--still with --shot): a picture that two builds can be
## compared by: a fixed camera behind the ball looking at the pin (not the
## aim, which follows the random wind), no HUD, the cloud shadows held in
## one place and the leaves still. Taken after the counts.
func _still_shot(game: Game, view: String) -> void:
	var w = game.world
	var mats: Array = [w.terrain_mat, w.foliage_mat, w.grass_mat]
	if w.landscape:
		mats.append_array([w.landscape.fescue_mat, w.landscape.flower_mat])
	for m in mats:
		if m:
			m.set_shader_parameter("cloud_shadow_vel", Vector2.ZERO)
			m.set_shader_parameter("cloud_shadow_amount", 0.0)
	w.foliage_mat.set_shader_parameter("wind_strength", 0.0)
	var pin := Vector3(w.layout.pin.x, 0.0, w.layout.pin.y)
	var b := game.ball_pos
	var d := Vector3(pin.x - b.x, 0.0, pin.z - b.z).normalized()
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 7000.0
	game.add_child(cam)
	cam.look_at_from_position(b - d * 7.0 + Vector3(0, 2.4, 0), b + d * 60.0 + Vector3(0, 1.0, 0), Vector3.UP)
	cam.make_current()
	var hv = game.hud.visible
	game.hud.visible = false
	paused = true
	for i in 6:
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	if img:
		DirAccess.make_dir_recursive_absolute(str(opts["shot"]))
		img.save_png("%s/%s.png" % [opts["shot"], view])
	paused = false
	game.hud.visible = hv
	cam.queue_free()
	game.cam.make_current()


## Round 118 (--trees): what the course's trees cost, split into the
## trees that are drawn and their shadow-only stand-ins:
##   TREES <view> <part> nodes=.. draws=.. (scene/shadow) prims=..k (scene/shadow)
func _tree_parts(game: Game, view: String) -> void:
	var vp := root.get_viewport()
	var w = game.world
	if w == null or not ("foliage_mat" in w):
		return
	var parts := {"drawn": [], "shadow-only": [], "shrubs": []}
	var order := ["all trees", "drawn", "shadow-only", "shrubs"]
	for n in w.find_children("*", "MultiMeshInstance3D", true, false):
		var g := n as MultiMeshInstance3D
		if g.material_override != w.foliage_mat or not g.is_visible_in_tree():
			continue
		if g.get_parent() != w:
			parts["shrubs"].append(g)
		elif g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			parts["shadow-only"].append(g)
		else:
			parts["drawn"].append(g)
		if g.has_meta("tree_part"):
			var tp := "part:" + str(g.get_meta("tree_part"))
			if not parts.has(tp):
				parts[tp] = []
				order.append(tp)
			parts[tp].append(g)
	parts["all trees"] = parts["drawn"] + parts["shadow-only"]
	paused = true
	await process_frame
	await process_frame
	var base := _info(vp)
	for key in order:
		for g in parts[key]:
			g.visible = false
		await process_frame
		await process_frame
		await process_frame
		var r := _info(vp)
		for g in parts[key]:
			g.visible = true
		print("TREES %-8s %-12s nodes=%4d draws=%4d (scene %4d / shadow %4d) prims=%7.1fk (scene %7.1fk / shadow %6.1fk)" % [view, key, parts[key].size(),
			(base[0] + base[3]) - (r[0] + r[3]), base[0] - r[0], base[3] - r[3],
			((base[2] + base[5]) - (r[2] + r[5])) / 1000.0, (base[2] - r[2]) / 1000.0, (base[5] - r[5]) / 1000.0])
	paused = false
	await process_frame


## Switches off one node's processing at a time (its whole subtree) and
## prints how much script time per frame it was taking.
func _script_parts(game: Game, view: String) -> void:
	var nodes := []
	for n in game.find_children("*", "Node", true, false):
		if n.get_script() and (n.is_processing() or n.is_physics_processing()) and n != game:
			nodes.append(n)
	var by := {}
	for n in nodes:
		var key: String = (n.get_script() as Script).resource_path.get_file().get_basename()
		if key == "":
			key = "inner:" + String(n.get_parent().get_script().resource_path.get_file().get_basename() if n.get_parent().get_script() else "?")
		if not by.has(key):
			by[key] = []
		by[key].append(n)
	var base := await _proc_avg(60)
	var res := []
	for key in by:
		for n in by[key]:
			n.set_process(false)
		var t := await _proc_avg(60)
		for n in by[key]:
			n.set_process(true)
		res.append([key, base - t, by[key].size()])
	res.sort_custom(func(a, b): return a[1] > b[1])
	print("SCRIPT %-8s all=%.3fms" % [view, base])
	for e in res:
		print("SCRIPT %-8s %-24s nodes=%3d ms=%.3f" % [view, e[0], e[2], e[1]])


func _proc_avg(frames: int) -> float:
	await process_frame
	await process_frame
	proc_us.clear()
	for f in frames:
		await process_frame
	return _median(proc_us)


static func _mean(a: PackedInt64Array) -> float:
	var t := 0.0
	for x in a:
		t += x
	return t / maxf(a.size(), 1) / 1000.0


static func _median(a: PackedInt64Array) -> float:
	if a.is_empty():
		return 0.0
	var v := Array(a)
	v.sort()
	return v[v.size() / 2] / 1000.0


static func _max(a: PackedInt64Array) -> float:
	var m := 0
	for x in a:
		m = maxi(m, x)
	return m / 1000.0


## Hides one group at a time (held still) and prints what it adds.
func _parts(game: Game, view: String) -> void:
	var vp := root.get_viewport()
	var groups := {}
	for n in game.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.is_visible_in_tree():
			continue
		var key := _group(g)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(g)
	paused = true
	await process_frame
	await process_frame
	var base := _info(vp)
	var res := []
	for key in groups:
		for g in groups[key]:
			g.visible = false
		await process_frame
		await process_frame
		await process_frame
		var r := _info(vp)
		for g in groups[key]:
			g.visible = true
		res.append([key, (base[0] + base[3]) - (r[0] + r[3]), (base[5] - r[5]) / 1000.0, ((base[2] + base[5]) - (r[2] + r[5])) / 1000.0, groups[key].size()])
	res.sort_custom(func(a, b): return a[1] > b[1])
	for e in res:
		if e[1] > 0 or e[3] > 1.0:
			print("PARTS %-8s %-28s nodes=%4d draws=%4d prims=%6.1fk (shadow %5.1fk)" % [view, e[0], e[4], e[1], e[3], e[2]])
	paused = false
	await process_frame


static func _group(g: GeometryInstance3D) -> String:
	var m := g.material_override
	var mesh: Mesh = null
	if g is MeshInstance3D:
		mesh = (g as MeshInstance3D).mesh
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
		mesh = (g as MultiMeshInstance3D).multimesh.mesh
	if m == null and g is MeshInstance3D and mesh and mesh.get_surface_count() > 0:
		m = (g as MeshInstance3D).get_active_material(0)
	if m == null and mesh and mesh.get_surface_count() > 0:
		m = mesh.surface_get_material(0)
	var s := "none"
	if m is ShaderMaterial and (m as ShaderMaterial).shader:
		s = (m as ShaderMaterial).shader.resource_path.get_file().get_basename()
		if s == "":
			s = "builtin"
	elif m is StandardMaterial3D:
		s = "standard"
	# The node's owner script (which builder made it) helps tell groups apart.
	var p := g.get_parent()
	var who := ""
	while p and who == "":
		var sc = p.get_script()
		if sc and (sc as Script).resource_path != "":
			who = (sc as Script).resource_path.get_file().get_basename()
		p = p.get_parent()
	return "%s/%s" % [who, s]
