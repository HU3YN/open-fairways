extends SceneTree
# Renders close views of the course furniture (tee sign, tee complex,
# stakes, cart path, plates, rakes, divots) to PNG.
#   xvfb-run -a godot --path . --resolution 960x540 --windowed --script tools/detail_shot.gd -- <course> <hole> [views]
# Env: SHOT_Q quality (default 1), SHOT_DIR output folder (default /tmp/shots).
var frames := 0
var cam: Camera3D
var world: HoleWorld
var lay: HoleLayout
var views: Array = []
var vi := 0
var out_dir := OS.get_environment("SHOT_DIR") if OS.has_environment("SHOT_DIR") else "/tmp/shots"
var keep: PackedStringArray = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var c := int(args[0]) if args.size() > 0 else 0
	var h := int(args[1]) if args.size() > 1 else 0
	if args.size() > 2:
		keep = args[2].split(",")
	DirAccess.make_dir_recursive_absolute(out_dir)
	lay = HoleLayout.new(c, h)
	if OS.has_environment("SHOT_FLAG"):
		lay.spec[OS.get_environment("SHOT_FLAG")] = true
	var q := int(OS.get_environment("SHOT_Q")) if OS.has_environment("SHOT_Q") else 1
	world = HoleWorld.create(lay, q)
	var we := WorldEnv.create(lay.theme, q, 0)
	root.add_child(we)
	root.add_child(world)
	world.set_wind(Vector2(0.7, 0.7), 8.0)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 6000
	root.add_child(cam)


func _g(p: Vector2) -> Vector3:
	return Vector3(p.x, world.terrain.height(p.x, p.y), p.y)


func _make_views() -> void:
	var f: CourseFurniture = world.furniture
	print("furniture stats: ", f.stats, " side ", f.side, " boxes ", f.tee_boxes, " sets ", f.tee_sets.size())
	var d := lay.route_dir(0.0)
	var r := HoleLayout.right_of(d)
	var out := r * f.side
	var tee := _g(lay.tee_pos)
	var d3 := Vector3(d.x, 0, d.y)
	var r3 := Vector3(r.x, 0, r.y)
	var o3 := Vector3(out.x, 0, out.y)
	views.append(["teecam", tee - d3 * 5.6 + r3 * 0.9 + Vector3.UP * 1.95, tee + d3 * 30.0 + Vector3.UP * 2.5])
	views.append(["faceon", tee + r3 * 3.4 + d3 * 3.2 + Vector3.UP * 1.25, tee - r3 * 0.7 + Vector3.UP * 1.05])
	views.append(["complex", tee + d3 * 9.0 + o3 * 3.0 + Vector3.UP * 2.6, tee - d3 * 3.0 + o3 * 7.5])
	for n in f.get_children():
		if n.name.begins_with("TeeSign"):
			var s: Node3D = n
			var fz := s.global_transform.basis.z
			views.append(["sign", s.global_position + fz * 1.6 + Vector3.UP * 1.25, s.global_position + Vector3.UP * 0.8])
			break
	if f.path_line.size() > 20:
		var p0 := _g(f.path_line[6])
		var p1 := _g(f.path_line[30])
		views.append(["path", p0 + (p0 - p1).normalized() * 6.0 + Vector3.UP * 2.2, p1])
		var pe := _g(f.path_line[f.path_line.size() - 8])
		views.append(["pathgreen", pe + Vector3.UP * 14.0 + (pe - _g(lay.green_c)).normalized() * 12.0, _g(lay.green_c)])
	var total := lay.route_cum[lay.route_cum.size() - 1]
	var s150 := total
	while s150 > 0.0 and lay.route_point(s150).distance_to(lay.green_c) < 150.0 / 1.0936:
		s150 -= 1.0
	var c150 := _g(lay.route_point(s150))
	var dd := lay.route_dir(s150)
	views.append(["plate", c150 - Vector3(dd.x, 0, dd.y) * 6.0 + Vector3.UP * 2.0, c150])
	var land := _g(lay.route_point(minf(250.0, total * 0.6)))
	var dl := lay.route_dir(minf(250.0, total * 0.6))
	views.append(["landing", land - Vector3(dl.x, 0, dl.y) * 8.0 + Vector3.UP * 1.6, land + Vector3(dl.x, 0, dl.y) * 10.0])
	for n in f.get_children():
		if n.name.begins_with("Rake"):
			var rk: Node3D = n
			var to := (rk.global_position - _g(lay.green_c)).normalized()
			views.append(["rake", rk.global_position + Vector3(to.x, 0, to.z) * 4.0 + Vector3.UP * 2.0, rk.global_position])
			break
	views.append(["aerial", _g(lay.route_point(total * 0.5)) + Vector3.UP * 220.0 - d3 * 60.0, _g(lay.route_point(total * 0.5))])
	# A stake view: nearest stake MultiMesh instance to the tee.
	for n in f.get_children():
		if n is MultiMeshInstance3D and String(n.name).begins_with("MM_stake"):
			var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
			var best := Vector3.INF
			for i in mm.instance_count:
				var col := mm.get_instance_color(i)
				var p := mm.get_instance_transform(i).origin
				if col.b < 0.5 and (best == Vector3.INF or p.distance_to(tee) < best.distance_to(tee)):
					best = p
			if best != Vector3.INF:
				var away := (best - _g(lay.route_point(lay.route_project(Vector2(best.x, best.z)).x))).normalized()
				views.append(["stakes", best - Vector3(away.x, 0, away.z) * 10.0 + Vector3.UP * 2.5, best])
				break
	# Landmarks of the classic hole types.
	var gc := _g(lay.green_c)
	var gd3 := Vector3(lay.green_dir.x, 0, lay.green_dir.y)
	for n in f.get_children():
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		var ctr := mi.global_transform * mi.get_aabb().get_center()
		match String(n.name):
			"FlowerBed":
				views.append(["flowers", gc - gd3 * 30.0 + Vector3.UP * 5.0, gc + gd3 * 14.0])
				views.append(["flowers_far", gc - gd3 * 110.0 + Vector3.UP * 9.0, gc + gd3 * 10.0])
			"SeaWall":
				views.append(["wall", ctr + (Vector3(ctr.x, 0, ctr.z) - Vector3(gc.x, 0, gc.z)).normalized() * -14.0 + Vector3.UP * 3.0, ctr])
			"Cottage":
				var lp := _g(lay.route_point(lay.route_project(Vector2(ctr.x, ctr.z)).x))
				views.append(["cottage", lp + (ctr - lp) * 0.35 + Vector3.UP * 4.0, ctr])
			"Bulkhead":
				views.append(["island", gc - gd3 * 55.0 + Vector3.UP * 10.0, gc])
			"Footbridge":
				var r3b := Vector3(-gd3.z, 0, gd3.x)
				views.append(["bridge_%d" % views.size(), ctr + r3b * 12.0 + gd3 * 6.0 + Vector3.UP * 3.5, ctr])
	# Round 95: the practice green by the clubhouse (PG_AT=x,z gives the
	# spot when there is none, for a before picture).
	var pgc := Vector3.INF
	var pgn := f.get_node_or_null("PracticeGreen") as MeshInstance3D
	if pgn:
		pgc = pgn.get_aabb().get_center()
	elif OS.has_environment("PG_AT"):
		var xz := OS.get_environment("PG_AT").split(",")
		pgc = _g(Vector2(float(xz[0]), float(xz[1])))
	var club := world.get_node_or_null("CourseLife/Clubhouse") as Node3D
	if pgc != Vector3.INF and club:
		var tc := club.global_position - pgc
		tc.y = 0.0
		tc = tc.normalized()
		var sd := tc.cross(Vector3.UP)
		views.append(["practice", pgc + tc * 16.0 + sd * 6.0 + Vector3.UP * 4.0, pgc])
		views.append(["practiceclose", pgc - tc * 1.0 + sd * 7.0 + Vector3.UP * 1.3, pgc + sd * 1.5])
		views.append(["practiceclub", pgc - tc * 22.0 + Vector3.UP * 3.0, club.global_position + Vector3.UP * 4.0])
	if not keep.is_empty():
		views = views.filter(func(v): return keep.has(v[0]) or keep.has(String(v[0]).get_slice("_", 0)))
	if views.is_empty():
		views.append(["teecam", tee - d3 * 5.6 + Vector3.UP * 1.95, tee + d3 * 30.0])


func _process(_dt: float) -> bool:
	frames += 1
	if frames == 3:
		_make_views()
		var v: Array = views[0]
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
	if frames > 3 and (frames - 3) % 12 == 0:
		var img := root.get_viewport().get_texture().get_image()
		var args := OS.get_cmdline_user_args()
		img.save_png("%s/%s_%s_%s.png" % [out_dir, args[0] if args.size() > 0 else "0", args[1] if args.size() > 1 else "0", views[vi][0]])
		vi += 1
		if vi >= views.size():
			return true
		var v: Array = views[vi]
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
	return false
