extends SceneTree
## Round 77: a repeatable check that the game camera never sits inside a
## tree, the ground, the clubhouse or a parked cart. For every hole it
## puts the ball at spots around the trees near the line of play and runs
## the camera through what happens there in a round, frame by frame:
##   GLIDE  - from where the flight camera ended up, round to the aim view
##   AIM    - the aim view while the player swings the aim about
##   FLIGHT - chasing a ball hit from that spot
## and on holes with a clubhouse (1 and 10) the Free roam cart camera:
##   DRIVE  - along the cart paths both ways, away from the clubhouse
##            walls and from parked carts
## Frames run at 30 fps, and again at uneven 18 to 40 fps like a slow laptop.
##   godot --headless --path . --script tools/cam_check.gd [-- --course C] [--quick]
## Prints CAMCHECK lines, "CAMCHECK_DONE tree=N low=N club=N cart=N" (frames
## with the camera inside each) and CAMCHECK_SMOOTH (biggest step, pops).

var tot := {"tree": 0, "low": 0, "club": 0, "cart": 0}
var by_kind := {}
var rng := RandomNumberGenerator.new()
var life: CourseLife = null
var world: HoleWorld = null
# Smoothness: the biggest step the camera makes in one frame for each kind
# of move, and how many pops (a step over 5 cm and three times the steps
# either side of it, a visible jump) there are.
var acc_max := {}
var jolts := {}
var _prev_p := Vector3.INF
var _prev_v := Vector3.INF
var _prev_kind := ""


var _ran := false


func _process(_d: float) -> bool:
	if _ran:
		return false
	_ran = true
	var args := OS.get_cmdline_user_args()
	var courses := [0, 1, 2, 3]
	var ci := args.find("--course")
	if ci >= 0 and ci + 1 < args.size():
		courses = [int(args[ci + 1])]
	var quick := args.has("--quick")
	for c in courses:
		for h in 18:
			if quick and h % 3 != 0 and h != 9:
				continue
			_hole(c, h)
	var s := "CAMCHECK_DONE tree=%d low=%d club=%d cart=%d" % [tot["tree"], tot["low"], tot["club"], tot["cart"]]
	for k in by_kind:
		s += "  %s=%d" % [k, by_kind[k]]
	print(s)
	var sm := "CAMCHECK_SMOOTH"
	for k in acc_max:
		sm += "  %s max_step=%.2f pops=%d" % [k, acc_max[k], jolts.get(k, 0)]
	print(sm)
	quit()
	return false


func _hole(c: int, h: int) -> void:
	rng.seed = c * 100 + h
	var lay := HoleLayout.new(c, h)
	world = HoleWorld.create(lay, 0)
	root.add_child(world)
	life = null
	if h == 0 or h == 9:
		life = CourseLife.new()
		world.add_child(life)
		life.setup(world, 0)
	var cam := CameraRig.new()
	root.add_child(cam)
	cam.set_process(false)
	cam.terrain = world.terrain
	cam.world = world
	cam.set("pin2", lay.pin)
	if life and life.has_method("cam_blocked"):
		cam.set("solid", Callable(life, "cam_blocked"))
	var before := tot.duplicate()
	var pin3 := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
	var tee := Vector3(lay.tee_pos.x, 0.0, lay.tee_pos.y)
	# Spots round the trees nearest the line of play.
	var spots: Array[Vector3] = []
	var cand: Array = []
	for t in world.trunks:
		var q := Vector2(t.x, t.z)
		var off := absf(lay.route_project(q).y)
		if off < 45.0:
			cand.append(t)
	for i in range(cand.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = cand[i]
		cand[i] = cand[j]
		cand[j] = tmp
	for t in cand.slice(0, 14):
		for k in 3:
			var a := rng.randf() * TAU
			var r := rng.randf_range(1.2, 5.5)
			var p2 := Vector2(t.x, t.z) + Vector2.from_angle(a) * r
			var y := world.terrain.height(p2.x, p2.y) + BallPhysics.RADIUS
			spots.append(Vector3(p2.x, y, p2.y))
	for jitter in [false, true]:
		for b in spots:
			var dir := Vector2(pin3.x - b.x, pin3.z - b.z).normalized()
			var putting := Vector2(pin3.x - b.x, pin3.z - b.z).length() < 12.0
			var came := Vector3(b.x - tee.x, 0.0, b.z - tee.z).normalized()
			if came.length() < 0.5:
				came = Vector3(0, 0, 1)
			# Where the flight camera ends: behind the ball along the shot, up a bit.
			cam.mode = CameraRig.Mode.FLIGHT
			for tries in 12:
				cam.global_position = b - came.rotated(Vector3.UP, rng.randf_range(-0.4, 0.4)) * rng.randf_range(4.0, 12.0) + Vector3.UP * rng.randf_range(1.5, 4.0)
				cam.global_position.y = maxf(cam.global_position.y, world.terrain.height(cam.global_position.x, cam.global_position.z) + 1.3)
				if world.tree_hit(cam.global_position).is_empty():
					break
			cam.look = b
			cam.mode = CameraRig.Mode.AIM
			cam.set_aim(b, dir, putting)
			var dur := cam.glide_to_aim()
			_prev_kind = ""
			_run(cam, "GLIDE", dur + 0.4, jitter, c, h)
			# Swing the aim about while lining up.
			var t0 := 0.0
			while t0 < 2.0:
				var dt := _dt(jitter)
				t0 += dt
				cam.set_aim(b, dir.rotated(sin(t0 * 2.0) * 0.5), putting)
				cam._process(dt)
				_check(cam, "AIM", c, h, dt)
			# A shot from here.
			cam.set_aim(b, dir, putting)
			cam.start_flight(b, dir)
			_prev_kind = ""
			var v := Vector3(dir.x, 0.0, dir.y) * (2.0 if putting else 55.0) + Vector3.UP * (0.0 if putting else 22.0)
			var bp := b
			t0 = 0.0
			while t0 < 3.0:
				var dt := _dt(jitter)
				t0 += dt
				v.y -= 9.8 * dt * (0.0 if putting else 1.0)
				bp += v * dt
				var g := world.terrain.height(bp.x, bp.z) + BallPhysics.RADIUS
				if bp.y < g:
					bp.y = g
					v.y = 0.0
					v *= 0.97
				cam.ball = bp
				cam.ball_vel = v
				cam._process(dt)
				_check(cam, "FLIGHT", c, h, dt)
	if life:
		_drive_checks(cam, lay, c, h)
	var s := "CAMCHECK c%d h%d spots=%d" % [c, h + 1, spots.size()]
	for k in tot:
		s += " %s=%d" % [k, tot[k] - before[k]]
	print(s)
	cam.free()
	world.free()


func _drive_checks(cam: CameraRig, _lay: HoleLayout, c: int, h: int) -> void:
	var lines: Array = []
	if world.furniture:
		lines.append(world.furniture.path_line)
		lines.append_array(world.furniture.extra_paths)
	for jitter in [false, true]:
		for ln: PackedVector2Array in lines:
			if ln.size() < 2:
				continue
			for back in [false, true]:
				var pts := ln.duplicate()
				if back:
					pts.reverse()
				cam.start_drive(_pose(pts[0], (pts[1] - pts[0]).normalized()), 0.0)
				cam.snap()
				_prev_kind = ""
				for i in pts.size() - 1:
					var a := pts[i]
					var b := pts[i + 1]
					var L := a.distance_to(b)
					var s := 0.0
					while s < L:
						var dt := _dt(jitter)
						s += 6.0 * dt
						var p := a.lerp(b, minf(s / L, 1.0))
						cam.cart_xf = _pose(p, (b - a).normalized())
						cam.cart_speed = 6.0
						cam._process(dt)
						_check(cam, "DRIVE", c, h, dt)
		# Pull away from the clubhouse walls and from parked carts.
		var starts: Array = []
		var club: Node3D = life.get_node_or_null("Clubhouse")
		if club:
			for k in 24:
				var a := TAU * k / 24.0
				var lp := Vector3(sin(a) * 19.0, 0.0, 4.75 + cos(a) * 14.0)
				var wp := club.transform * lp
				var out := Vector2(wp.x - club.position.x, wp.z - club.position.z).normalized()
				starts.append([Vector2(wp.x, wp.z), out])
				starts.append([Vector2(wp.x, wp.z), out.rotated(PI * 0.5)])
		for v in life._vehicles:
			if v.driven:
				continue
			var o: Vector3 = v.xf.origin
			var f := Vector2(v.xf.basis.z.x, v.xf.basis.z.z).normalized()
			starts.append([Vector2(o.x, o.z) + f * 2.6, f])
			starts.append([Vector2(o.x, o.z) - f * 2.6, -f])
		for st in starts:
			var p: Vector2 = st[0]
			var f: Vector2 = st[1]
			if life.cart_blocked(p, life._player_cart) != "":
				continue
			cam.start_drive(_pose(p, f), 0.0)
			cam.snap()
			_prev_kind = ""
			var t0 := 0.0
			while t0 < 2.5:
				var dt := _dt(jitter)
				t0 += dt
				cam.cart_xf = _pose(p + f * 4.0 * t0, f)
				cam.cart_speed = 4.0
				cam._process(dt)
				_check(cam, "DRIVE", c, h, dt)


func _pose(p: Vector2, f: Vector2) -> Transform3D:
	var y := world.terrain.height(p.x, p.y) + 0.05
	return Transform3D(Basis(Vector3.UP, atan2(f.x, f.y)), Vector3(p.x, y, p.y))


func _dt(jitter: bool) -> float:
	return 1.0 / rng.randf_range(18.0, 40.0) if jitter else 1.0 / 30.0


func _run(cam: CameraRig, kind: String, secs: float, jitter: bool, c: int, h: int) -> void:
	var t := 0.0
	while t < secs:
		var dt := _dt(jitter)
		t += dt
		cam._process(dt)
		_check(cam, kind, c, h, dt)


func _bad(kind: String, what: String, c: int, h: int, p: Vector3) -> void:
	tot[what] += 1
	var key := kind + "_" + what
	by_kind[key] = by_kind.get(key, 0) + 1
	if by_kind[key] <= 6:
		var cam: CameraRig = root.get_child(root.get_child_count() - 1) as CameraRig
		var extra := ""
		if cam:
			var anc := cam.ball + Vector3.UP * 1.2
			extra = " ball %s d=%.1f anchor_in_tree=%s mode=%d" % [str(cam.ball.snapped(Vector3.ONE * 0.1)), p.distance_to(cam.ball), str(not world.tree_hit(anc).is_empty()), cam.mode]
		print("CAMCHECK_BAD %s %s c%d h%d at %s%s" % [kind, what, c, h + 1, str(p.snapped(Vector3.ONE * 0.1)), extra])


func _check(cam: CameraRig, kind: String, c: int, h: int, dt := 1.0 / 30.0) -> void:
	var p := cam.global_position
	if kind != _prev_kind:
		_prev_p = Vector3.INF
		_prev_v = Vector3.INF
		_prev_kind = kind
	# A pop: one frame's step much bigger than the steps either side of it
	# (a smooth move, however fast, changes its step only a little a frame).
	if _prev_p != Vector3.INF:
		var d := p.distance_to(_prev_p)
		if _prev_v != Vector3.INF:
			var d1 := _prev_v.x    # the step before the last
			var d0 := _prev_v.y    # the last step
			if d0 > 0.05 and d0 > 3.0 * maxf(d1, d):
				jolts[kind] = jolts.get(kind, 0) + 1
			acc_max[kind] = maxf(acc_max.get(kind, 0.0), d)
			_prev_v = Vector3(d0, d, 0.0)
		else:
			_prev_v = Vector3(0.0, d, 0.0)
	_prev_p = p
	if not world.tree_hit(p).is_empty():
		_bad(kind, "tree", c, h, p)
	if p.y < world.terrain.height(p.x, p.z) + 0.3:
		_bad(kind, "low", c, h, p)
	if life:
		var club: Node3D = life.get_node_or_null("Clubhouse")
		if club:
			var lp := club.transform.affine_inverse() * p
			if CourseLife.CLUB_FOOT.has_point(Vector2(lp.x, lp.z)) and lp.y < 8.0:
				_bad(kind, "club", c, h, p)
		for v in life._vehicles:
			if v.driven:
				continue
			var o: Vector3 = v.xf.origin
			if Vector2(p.x - o.x, p.z - o.z).length() < 1.2 and p.y < o.y + 2.0 and p.y > o.y - 0.2:
				_bad(kind, "cart", c, h, p)
