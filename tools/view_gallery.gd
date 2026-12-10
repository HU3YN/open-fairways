extends SceneTree
# Test renders of the tournament gallery (scripts/gallery.gd) and the caddie
# (scripts/caddy.gd) on a real hole.
#
#   xvfb-run -a -s "-screen 0 960x540x24" godot --path . --script tools/view_gallery.gd -- <course> <hole> [views]
#   godot --headless --path . --script tools/view_gallery.gd -- time     (setup timings only)
#
# env SHOT_Q = quality 0..2 (default 1), SHOT_DIR = output folder
# (default /tmp/r5_crowd). Views: tee, close, caddy, walk, follow, green,
# stands, aerial.
var frames := 0
var cam: Camera3D
var world: HoleWorld
var gallery: Gallery
var caddy: Caddy
var golfer: Node3D
var lay: HoleLayout
var views: Array = []
var vi := 0
var out_dir := OS.get_environment("SHOT_DIR") if OS.has_environment("SHOT_DIR") else "/tmp/r5_crowd"
var q := 1
var tag := ""
const FRAMES_PER_VIEW := 8


func _init() -> void:
	pass


func _build() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "time":
		_timings()
		return
	var c := int(args[0]) if args.size() > 0 else 1
	var h := int(args[1]) if args.size() > 1 else 0
	tag = "%d_%d" % [c, h]
	DirAccess.make_dir_recursive_absolute(out_dir)
	q = int(OS.get_environment("SHOT_Q")) if OS.has_environment("SHOT_Q") else 1
	lay = HoleLayout.new(c, h)
	RenderingServer.directional_shadow_atlas_set_size(8192 if q >= 2 else 4096, true)
	world = HoleWorld.create(lay, q)
	var we := WorldEnv.create(lay.theme, q)
	root.add_child(we)
	root.add_child(world)
	world.set_wind(Vector2(0.7, 0.7), 6.0)
	var sfx := Sfx.new()
	root.add_child(sfx)
	gallery = Gallery.new()
	root.add_child(gallery)
	var t0 := Time.get_ticks_usec()
	gallery.setup(world, q, sfx, 1.0)
	print("gallery setup ", (Time.get_ticks_usec() - t0) / 1000.0, " ms  ", gallery.stats)

	# Golfer at the tee, set up like game.gd does it.
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
	var d := lay.route_dir(0.0)
	var aim3 := Vector3(d.x, 0, d.y)
	golfer = Golfer.new()
	root.add_child(golfer)
	_place_golfer(tee, d)
	caddy = Caddy.new()
	root.add_child(caddy)
	caddy.setup(world, q)
	caddy.stand_by(golfer.global_position, aim3)
	var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
	gallery.on_new_shot(tee, golfer.global_position, pin)
	gallery.set_focus(golfer.global_position + Vector3(0, 1, 0))
	# Round 8: marshals raise their QUIET signs (env QUIET=0 keeps them down).
	gallery.set_quiet(OS.get_environment("QUIET") != "0")
	_advance(9.0)
	gallery.react("great")
	caddy.react("great")
	_advance(1.1)

	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 6000
	root.add_child(cam)
	var r := HoleLayout.right_of(d)
	var r3 := Vector3(r.x, 0, r.y)
	var gp := golfer.global_position
	views = [
		["tee", tee - aim3 * 6.0 + Vector3(0, 2.2, 0), tee + aim3 * 100.0],
		["close", gp - r3 * 9.0 + aim3 * 4.0 + Vector3(0, 1.7, 0), gp - r3 * 2.0 - aim3 * 1.0 + Vector3(0, 1.0, 0)],
		["caddy", caddy.global_position + (gp - caddy.global_position).normalized() * 3.2 + Vector3(0, 1.5, 0) - aim3 * 0.8, caddy.global_position + Vector3(0, 1.0, 0)],
		["people", tee + aim3 * 14.0 - r3 * 6.0 + Vector3(0, 1.6, 0), tee + aim3 * 18.0 - r3 * 20.0 + Vector3(0, 1.2, 0)],
		["sideline", tee + aim3 * 25.0 + Vector3(0, 1.7, 0), tee + aim3 * 25.0 - r3 * 30.0 + Vector3(0, 1.0, 0)],
		["marshal", Vector3.ZERO, Vector3.ZERO],
		["marshal_back", Vector3.ZERO, Vector3.ZERO],
		["holders", Vector3.ZERO, Vector3.ZERO],
		["walk", Vector3.ZERO, Vector3.ZERO],
		["follow", Vector3.ZERO, Vector3.ZERO],
		["green", Vector3.ZERO, Vector3.ZERO],
		["stands", Vector3.ZERO, Vector3.ZERO],
		["aerial", Vector3.ZERO, Vector3.ZERO],
		["board", Vector3.ZERO, Vector3.ZERO],
	]
	if args.size() > 2:
		var keep: PackedStringArray = args[2].split(",")
		views = views.filter(func(v): return keep.has(v[0]))
	_set_view()


func _place_golfer(ball: Vector3, aim: Vector2) -> void:
	var g := golfer as Golfer
	g.address()
	var target3 := Vector3(aim.x, 0, aim.y)
	var r := HoleLayout.right_of(aim)
	var facing := Vector3(r.x, 0, r.y)
	var p := ball - facing * g.ball_offset() - target3 * g.ball_local.x
	p.y = world.terrain.height(p.x, p.z)
	g.global_transform = Transform3D(Basis(target3, Vector3.UP, facing), p)


## Run the gallery and caddie forward in time without rendering.
func _advance(sec: float) -> void:
	var t := 0.0
	while t < sec:
		gallery._process(0.05)
		caddy._process(0.05)
		t += 0.05


var _second_done := false


func _second_shot() -> void:
	# A drive down the middle of the fairway, then the next shot from there.
	if _second_done:
		return
	_second_done = true
	var s := minf(lay.length_m * 0.62, 250.0)
	if lay.par == 3:
		s = lay.length_m - 8.0
	var b2 := lay.route_point(s) + HoleLayout.right_of(lay.route_dir(s)) * 4.0
	var ball := Vector3(b2.x, world.terrain.height(b2.x, b2.y), b2.y)
	var aim := (lay.pin - b2).normalized()
	_place_golfer(ball, aim)
	caddy.stand_by(golfer.global_position, Vector3(aim.x, 0, aim.y))
	var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
	gallery.on_new_shot(ball, golfer.global_position, pin)
	gallery.set_focus(golfer.global_position + Vector3(0, 1, 0))
	_advance(2.0)
	var a3 := Vector3(aim.x, 0, aim.y)
	var r := HoleLayout.right_of(aim)
	var r3 := Vector3(r.x, 0, r.y)
	var gd3 := Vector3(lay.green_dir.x, 0, lay.green_dir.y)
	for v in views:
		match v[0]:
			"walk":
				v[1] = ball - a3 * 7.0 + Vector3(0, 2.3, 0)
				v[2] = ball + a3 * 60.0
			"follow":
				v[1] = ball - a3 * 9.0 + r3 * 5.0 + Vector3(0, 2.2, 0)
				v[2] = ball - r3 * 16.0 + a3 * 2.0
			"green":
				v[1] = pin - gd3 * 75.0 + Vector3(0, 5.0, 0)
				v[2] = pin + Vector3(0, 2, 0)
			"stands":
				v[1] = pin - gd3 * 14.0 + Vector3(0, 1.8, 0)
				v[2] = pin + gd3 * 30.0 + Vector3(0, 3.0, 0)
			"board":
				if gallery.board:
					var bt: Transform3D = gallery.board.global_transform
					v[1] = bt.origin + bt.basis.z * 9.0 + Vector3(0, 2.6, 0)
					v[2] = bt.origin + Vector3(0, 2.6, 0)
			"aerial":
				var mid := lay.route_point(lay.length_m * 0.5)
				var mv := Vector3(mid.x, world.terrain.height(mid.x, mid.y), mid.y)
				var dd := lay.route_dir(0.0)
				v[1] = mv + Vector3(0, 300, 0) - Vector3(dd.x, 0, dd.y) * 120.0
				v[2] = mv


func _set_view() -> void:
	var v: Array = views[vi]
	if v[0] in ["marshal", "marshal_back"] and not gallery._marshals.is_empty():
		var m: Transform3D = gallery._marshals[0]["xf"]
		var f := m.basis.z.normalized()
		f.y = 0.0
		var side := f.cross(Vector3.UP).normalized()
		if v[0] == "marshal":
			v[1] = m.origin + f * 4.5 + side * 1.2 + Vector3(0, 1.6, 0)
		else:
			v[1] = m.origin - f * 4.5 + side * 1.2 + Vector3(0, 1.7, 0)
		v[2] = m.origin + Vector3(0, 1.5, 0)
	if v[0] == "holders":
		# The nearest static holder to the tee.
		var best := 1e9
		var bp := Vector3.ZERO
		var bf := Vector3.FORWARD
		for g in gallery._groups:
			for it in g.get("items", []):
				for i in it["map"]:
					var xf: Transform3D = g["xf"][i]
					var dd: float = xf.origin.distance_to(golfer.global_position)
					if dd < best and dd > 8.0:
						best = dd
						bp = xf.origin
						bf = xf.basis.z.normalized()
		v[1] = bp + bf * 2.6 + Vector3(0, 1.5, 0) + bf.cross(Vector3.UP) * 0.8
		v[2] = bp + Vector3(0, 1.1, 0)
	if v[0] in ["walk", "follow", "green", "stands", "aerial", "board"] and not _second_done:
		_second_shot()
		if v[0] != "walk":
			_advance(7.0)
	if v[0] == "follow":
		_advance(7.0)
		gallery.react("good")
		_advance(0.9)
	cam.look_at_from_position(v[1], v[2], Vector3.UP)


var _built := false


func _process(_dt: float) -> bool:
	if not _built:
		_built = true
		_build()
		return false
	if views.is_empty():
		return true
	frames += 1
	if frames % FRAMES_PER_VIEW == 0:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/%s_q%d_%s.png" % [out_dir, tag, q, views[vi][0]])
		print("saved ", views[vi][0])
		vi += 1
		if vi >= views.size():
			quit()
			return true
		_set_view()
	return false


func _timings() -> void:
	for spec in [[1, 0], [0, 2], [2, 4]]:
		var l := HoleLayout.new(spec[0], spec[1])
		for qq in 3:
			var w := HoleWorld.create(l, qq)
			root.add_child(w)
			var g := Gallery.new()
			root.add_child(g)
			var t0 := Time.get_ticks_usec()
			g.setup(w, qq, null, 1.0)
			var t1 := Time.get_ticks_usec()
			var tee := Vector3(l.tee_pos.x, 0, l.tee_pos.y)
			var pin := Vector3(l.pin.x, 0, l.pin.y)
			g.on_new_shot(tee, tee, pin)
			var t2 := Time.get_ticks_usec()
			print("course %d hole %d q%d: setup %.0f ms, on_new_shot %.1f ms  %s" % [spec[0], spec[1], qq, (t1 - t0) / 1000.0, (t2 - t1) / 1000.0, g.stats])
			w.queue_free()
			g.queue_free()
	quit()
