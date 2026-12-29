extends SceneTree
## Round 92: a fourth sweep, over round 88's playing day, round 89's replays
## and trace card and round 87's save and resume.
##
## SWEEP=life (default): every hole of every course (or the one given), on
##   Balanced and Ultra, a pretend round of the player's (tee, fairway,
##   approach, green; lining up, then the ball in the air) while the course's
##   life runs for a few minutes. Counts:
##     people on foot standing in water, in a tree trunk, on this hole's
##     green, tee or fairway, in the player's line or right by the ball;
##     people on foot moving while the player lines up;
##     carts floating or sunk on a slope, in water, by the ball;
##     birds under the ground or inside a tree's crown;
##     the next-tee group and the group on the next hole vanishing or
##     appearing in plain view of the camera.
##   Run: SWEEP=life godot --headless --path . --script tools/sweep4_test.gd [-- course [quality]]
## SWEEP=sound: the clubhouse murmur and the mower don't carry on over the
##   next hole, which has neither.
## SWEEP=gallery: with a tournament gallery out the marshal's cart doesn't
##   drive through the spectators (High, Ultra).
## SWEEP=rpcam: every hole's replay cameras for a drive, an approach, a
##   chip and a putt: not inside a tree, the clubhouse or a cart, not under
##   water, and the ground doesn't hide where the ball finishes.
## SWEEP=caption: the replay captions name each score right.
## SWEEP=restart: restart the hole while the ball is in the air: the shot
##   trace card doesn't stay up over the reloaded hole.
##   Run: SWEEP=restart godot --headless --path . --script tools/sweep4_test.gd -- --quick --course 2 --holes 1 --quality 0 --autoplay
## Prints SWEEP4 lines and "SWEEP4 TEST DONE, fails: N".

var fails := 0
var stub: Node3D
var golfer: Node3D
var cam: Camera3D
var totals := {}


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	if OS.get_environment("SWEEP") == "restart":
		_run_restart()
		return
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nvar ball_pos := Vector3.ZERO\nvar state := 2\nvar ball = null\nvar golfer = null\nvar sfx = null\n"
	gs.reload()
	stub = Node3D.new()
	stub.set_script(gs)
	root.add_child(stub)
	golfer = Node3D.new()
	stub.add_child(golfer)
	stub.set("golfer", golfer)
	cam = Camera3D.new()
	cam.fov = 55.0
	root.add_child(cam)
	cam.make_current()
	await process_frame
	match OS.get_environment("SWEEP"):
		"sound":
			_run_sound()
		"gallery":
			_run_gallery()
		"rpcam":
			_run_rpcam()
		"caption":
			_run_caption()
		_:
			_run_life()


func _finish() -> void:
	print("SWEEP4 TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


func _build(c: int, h: int, q: int, sfx = null) -> Array:
	var lay := HoleLayout.new(c, h)
	var world := HoleWorld.create(lay, q)
	stub.add_child(world)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q, sfx)
	world.furniture.build()
	return [lay, world, life]


func _g3(world: HoleWorld, p: Vector2, up := 0.0) -> Vector3:
	return Vector3(p.x, world.terrain.height(p.x, p.y) + up, p.y)


## The player's spots on the hole: tee, drive, approach, on the green.
func _spots(lay: HoleLayout) -> Array:
	var total: float = lay.route_cum[lay.route_cum.size() - 1]
	var out: Array = [lay.tee_pos]
	if lay.par >= 4:
		out.append(lay.route_point(minf(230.0, total - 110.0)))
	if lay.par >= 5:
		out.append(lay.route_point(total - 90.0))
	out.append(lay.route_point(maxf(total - 35.0, total * 0.6)))
	out.append(lay.pin + (lay.route_point(total - 30.0) - lay.pin).normalized() * 6.0)
	return out


func _add(k: String, n: int) -> void:
	totals[k] = int(totals.get(k, 0)) + n


func _run_life() -> void:
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else range(CourseCatalog.course_count())
	var qs := [int(args[1])] if args.size() > 1 else [0, 2]
	for c in courses:
		for h in 18:
			for q in qs:
				await _life_hole(c, h, q)
	for k in totals:
		print("SWEEP4 total %s: %d" % [k, totals[k]])
	for k in ["person_water", "person_trunk", "person_on_hole", "person_in_line", "person_moved_still", "cart_float", "cart_water", "cart_by_ball", "bird_ground", "bird_tree", "pop_in_view"]:
		_check(int(totals.get(k, 0)) == 0, "%s: %d" % [k, int(totals.get(k, 0))])
	_finish()


func _life_hole(c: int, h: int, q: int) -> void:
	var b := _build(c, h, q)
	var lay: HoleLayout = b[0]
	var world: HoleWorld = b[1]
	var life: CourseLife = b[2]
	await process_frame
	var tag := "c%d h%d q%d" % [c, h + 1, q]
	var spots := _spots(lay)
	var bad := {}
	var first := {}
	var steps_per := 900          # 90 s at each spot
	var prev_p := {}
	var prev_stage := -1
	var prev_walk := {}
	var prev_gb := 0
	for si in spots.size():
		var ball2: Vector2 = spots[si]
		var tgt: Vector2 = spots[si + 1] if si + 1 < spots.size() else lay.pin
		if ball2.distance_to(tgt) < 1.0:
			tgt = lay.pin + lay.green_dir * 3.0
		var ball := _g3(world, ball2, BallPhysics.RADIUS)
		var dir := (tgt - ball2).normalized()
		stub.set("ball_pos", ball)
		var r := Vector2(-dir.y, dir.x)
		golfer.global_position = _g3(world, ball2 - r * 0.8)
		var cp := ball - Vector3(dir.x, 0, dir.y) * 5.6 + Vector3(r.x, 0, r.y) * 0.9 + Vector3.UP * 1.95
		cam.look_at_from_position(cp, _g3(world, tgt, 1.0), Vector3.UP)
		for k in steps_per:
			# Lining up for 25 s of every 45, otherwise the ball is away.
			var aiming := (k % 450) < 250
			stub.set("state", Game.S.AIM if aiming else Game.S.RESULT)
			life.set_still(aiming)
			life._process(0.1)
			var settled := aiming and (k % 450) > 15
			_life_checks(lay, world, life, ball2, tgt, cp, settled, prev_p, bad, first, tag)
			# Vanishing or appearing in view.
			var g = life._near_group
			if g != null:
				if (g.stage == 7 and prev_stage == 6) or (g.stage == 8 and prev_stage == 7):
					for m in g.members:
						var at := _g3(world, m.p, 1.2)
						var seen := life.debug_seen(cp, _g3(world, tgt, 1.0), at)
						if not seen.is_empty() and seen[0] == "seen" and int(seen[3]) < 260:
							_bad(bad, first, "pop_in_view", "%s next tee group %s at %s (%d m)" % [tag, "vanished" if g.stage == 7 else "appeared", at, seen[3]])
							break
				prev_stage = g.stage
			for wg in life._groups:
				if wg.mode != "walk":
					continue
				var was: int = prev_walk.get(wg, -1)
				if was == 4 and wg.stage == 0:
					for m in wg.members:
						var at := _g3(world, m.p, 1.2)
						var seen := life.debug_seen(cp, _g3(world, tgt, 1.0), at)
						if not seen.is_empty() and seen[0] == "seen" and int(seen[3]) < 260:
							_bad(bad, first, "pop_in_view", "%s next-hole group appeared at %s (%d m)" % [tag, at, seen[3]])
							break
				prev_walk[wg] = wg.stage
			# Birds on the fairway: put down, or gone after flying off, in
			# plain view and near.
			if life._gb_state != prev_gb:
				if (life._gb_state == 1 and prev_gb == 0) or (life._gb_state == 0 and prev_gb == 2):
					for gb in life._gbirds:
						var bp: Vector3 = gb["p"]
						var seen := life.debug_seen(cp, _g3(world, tgt, 1.0), bp)
						if not seen.is_empty() and seen[0] == "seen" and int(seen[3]) < (90 if life._gb_state == 1 else CourseLife.BIRD_RANGE[q]):
							_bad(bad, first, "pop_in_view", "%s ground birds %s at %s (%d m)" % [tag, "put down" if life._gb_state == 1 else "gone", bp, seen[3]])
							break
				prev_gb = life._gb_state
	var line := ""
	for k in bad:
		line += " %s=%d" % [k, bad[k]]
		_add(k, bad[k])
	print("SWEEP4 %s:%s" % [tag, line if line != "" else " clean"])
	for k in first:
		print("    first %s: %s" % [k, first[k]])
	world.free()


func _who(life: CourseLife, pr) -> String:
	for g in life._groups:
		if g.members.has(pr):
			return "%s group member (stage %d)" % [g.mode, g.stage]
	return "person"


func _bad(bad: Dictionary, first: Dictionary, k: String, msg: String) -> void:
	bad[k] = int(bad.get(k, 0)) + 1
	if not first.has(k):
		first[k] = msg


func _life_checks(lay: HoleLayout, world: HoleWorld, life: CourseLife, ball2: Vector2, tgt: Vector2, cp: Vector3, settled: bool, prev_p: Dictionary, bad: Dictionary, first: Dictionary, tag: String) -> void:
	for pr in life._people:
		if pr.vehicle != null or pr.hidden or pr.gone:
			prev_p.erase(pr)
			continue
		var p: Vector2 = pr.p
		if settled and prev_p.has(pr) and (prev_p[pr] as Vector2).distance_to(p) > 0.005 and pr.dodge_t <= 0.0:
			_bad(bad, first, "person_moved_still", "%s %s moved %.2f m while lining up" % [tag, p, (prev_p[pr] as Vector2).distance_to(p)])
		prev_p[pr] = p
		if not is_nan(pr.y):
			continue   # on the terrace
		var sf := world.terrain.surface_cell(p.x, p.y)
		if sf == HoleLayout.Surf.WATER or (lay.pond_count > 0 and lay.pond_sdf(p) < 0.3) or (lay.has_sea and lay.sea_sdf(p) > -0.5):
			_bad(bad, first, "person_water", "%s person in water at %s" % [tag, p])
		for e in life._trees_near(p, 2.0):
			if not e.get("hidden", false) and Vector2(e["x"], e["z"]).distance_to(p) < 0.45 and float(e["h"]) > 2.5:
				_bad(bad, first, "person_trunk", "%s %s in a tree (r %.1f h %.1f, %.2f m away) at %s" % [tag, _who(life, pr), float(e["r"]), float(e["h"]), Vector2(e["x"], e["z"]).distance_to(p), p])
				break
		if world.has_method("tree_hit") and not world.tree_hit(Vector3(p.x, life._gy(p.x, p.y) + 1.0, p.y)).is_empty():
			if world.tree_hit(Vector3(p.x, life._gy(p.x, p.y) + 1.0, p.y)).get("kind", "") == "wood":
				_bad(bad, first, "person_trunk", "%s %s in a trunk at %s" % [tag, _who(life, pr), p])
		if lay.green_sdf(p) < 0.0 or lay.fairway_sdf(p) < -1.0:
			_bad(bad, first, "person_on_hole", "%s person on this hole's %s at %s" % [tag, "green" if lay.green_sdf(p) < 0.0 else "fairway", p])
		if p.distance_to(ball2) < 6.0 or (CourseLife._seg_dist(p, ball2, tgt) < 3.0 and p.distance_to(ball2) > 2.0):
			_bad(bad, first, "person_in_line", "%s person %.1f m from the ball, %.1f m off its line at %s" % [tag, p.distance_to(ball2), CourseLife._seg_dist(p, ball2, tgt), p])
	for v in life._vehicles:
		if v.driven or v.node == null or not v.node.visible or not v.node.is_inside_tree():
			continue
		var o: Vector3 = v.xf.origin
		var gy := life._gy(o.x, o.z)
		var dy: float = o.y - v.lift - gy
		if dy > 0.6:
			_bad(bad, first, "cart_bridging", "%s cart's middle %.2f m over a dip at %s" % [tag, dy, o])
		elif dy < -0.05:
			_bad(bad, first, "cart_float", "%s %s %.2f m %s the ground at %s (s %.1f of %.1f)" % [tag, "marshal" if v == life._marshal else ("mower" if v == life._mower else ("parked" if v.park_t > 1e8 else "cart")), absf(dy), "above" if dy > 0 else "into", o, v.s, v.cum[v.cum.size() - 1]])
		var o2 := Vector2(o.x, o.z)
		var sf := world.terrain.surface_cell(o2.x, o2.y)
		if sf == HoleLayout.Surf.WATER or (lay.pond_count > 0 and lay.pond_sdf(o2) < 0.5):
			_bad(bad, first, "cart_water", "%s cart in water at %s" % [tag, o])
		if o2.distance_to(ball2) < 8.0 or (CourseLife._seg_dist(o2, ball2, tgt) < 4.0 and o2.distance_to(ball2) > 2.0):
			_bad(bad, first, "cart_by_ball", "%s cart %.1f m from the ball at %s" % [tag, o2.distance_to(ball2), o])
	# Birds.
	if life._flock_on:
		# (Worked out as course_life does: a MultiMesh keeps no transforms headless.)
		var along: float = life._flock_t * life._flock_speed
		for i in life._flock_n:
			var fb: Dictionary = life._flock[i]
			var off: Vector3 = fb["off"]
			var ph: float = fb["ph"]
			var wob := sin(life._flock_t * 0.55 + ph * 6.0)
			var p: Vector3 = life._flock_a + life._flock_dir * (along + off.x) + Vector3.UP * (off.y + wob * 1.3) + life._flock_side * (off.z + sin(life._flock_t * 0.37 + ph * 4.0) * 1.8)
			_bird_check(world, life, p, 2.0, bad, first, "%s flock" % tag)
	if life._gb_state == 2:
		for g in life._gbirds:
			if float(g["t"]) > 0.3:
				_bird_check(world, life, g["p"], 0.3, bad, first, "%s ground bird flying off" % tag)
	elif life._gb_state == 1:
		for g in life._gbirds:
			var p: Vector3 = g["p"]
			var p2 := Vector2(p.x, p.z)
			if lay.pond_count > 0 and lay.pond_sdf(p2) < 0.0:
				_bad(bad, first, "bird_ground", "%s ground bird in a pond at %s" % [tag, p])


func _bird_check(world: HoleWorld, life: CourseLife, p: Vector3, clear: float, bad: Dictionary, first: Dictionary, what: String) -> void:
	var gy := life._gy(p.x, p.z)
	if p.y < gy + clear:
		_bad(bad, first, "bird_ground", "%s %.1f m above the ground at %s" % [what, p.y - gy, p])
		return
	if not world.tree_hit(p).is_empty():
		_bad(bad, first, "bird_tree", "%s in a tree at %s" % [what, p])
		return
	for e in life._trees_near(Vector2(p.x, p.z), 12.0):
		if e.get("hidden", false):
			continue
		var base: float = e["y"]
		var hh: float = e["h"]
		var rr: float = e["r"]
		if Vector2(e["x"], e["z"]).distance_to(Vector2(p.x, p.z)) < rr * 0.75 and p.y > base + hh * 0.35 and p.y < base + hh * 0.95:
			_bad(bad, first, "bird_tree", "%s in a scenery tree at %s" % [what, p])
			return


# --- the far-away sounds don't follow you onto the next hole --------------------

func _run_sound() -> void:
	var sfx = load("res://scripts/sfx.gd").new()
	root.add_child(sfx)
	await process_frame
	stub.set("sfx", sfx)
	for c in CourseCatalog.course_count():
		# The first hole has the clubhouse by its tee.
		var b := _build(c, 0, 2, sfx)
		var lay: HoleLayout = b[0]
		var world: HoleWorld = b[1]
		var life: CourseLife = b[2]
		var club: Vector3 = life._club_centre
		var near := club if club != Vector3.INF else _g3(world, lay.tee_pos, 2.0)
		cam.look_at_from_position(near + Vector3(25, 6, 0), near, Vector3.UP)
		for k in 20:
			life._process(0.1)
		var club_lvl := float(sfx.life_target.get("club", 0.0))
		world.free()
		await process_frame
		# The second hole: no clubhouse.
		b = _build(c, 1, 2, sfx)
		world = b[1]
		life = b[2]
		lay = b[0]
		cam.look_at_from_position(_g3(world, lay.tee_pos, 2.0), _g3(world, lay.pin, 1.0), Vector3.UP)
		for k in 20:
			life._process(0.1)
		var has_club: bool = life._club_root != null
		var has_mower: bool = life._mower != null
		print("  c%d: clubhouse murmur by the first tee %.2f; on the second hole (clubhouse %s, mower %s): club %.2f, mower %.2f" % [c, club_lvl, has_club, has_mower, float(sfx.life_target.get("club", 0.0)), float(sfx.life_target.get("mower", 0.0))])
		if not has_club:
			_check(float(sfx.life_target.get("club", 0.0)) < 0.01, "c%d: no clubhouse murmur carried on over the second hole" % c)
		world.free()
		await process_frame
	_finish()


# --- the marshal's cart and the tournament gallery ------------------------------

func _run_gallery() -> void:
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else range(CourseCatalog.course_count())
	var through := 0
	var holes := 0
	for c in courses:
		for h in [0, 3, 6, 11, 15]:
			var b := _build(c, h, 2)
			var lay: HoleLayout = b[0]
			var world: HoleWorld = b[1]
			var life: CourseLife = b[2]
			var gal = load("res://scripts/gallery.gd").new()
			stub.add_child(gal)
			gal.setup(world, 2, null, 1.0)
			var tee := _g3(world, lay.tee_pos, BallPhysics.RADIUS)
			stub.set("ball_pos", tee)
			gal.on_new_shot(tee, tee + Vector3(0.6, 0, 0), _g3(world, lay.pin))
			cam.look_at_from_position(tee + Vector3(0, 2, 0) - Vector3(lay.route_dir(0).x, 0, lay.route_dir(0).y) * 6.0, _g3(world, lay.pin), Vector3.UP)
			var hits := 0
			var shown := 0
			for k in 1200:
				stub.set("state", Game.S.RESULT)
				life._process(0.1)
				var m = life._marshal
				if m == null or not life._marshal_ready or not m.node.visible:
					continue
				shown += 1
				var o: Vector3 = m.xf.origin
				if Gallery._crowded(gal._stand_taken, Vector2(o.x, o.z), 1.6):
					hits += 1
			holes += 1
			through += hits
			print("  c%d h%d: marshal shown %d steps, %d of them on top of spectators" % [c, h + 1, shown, hits])
			world.free()
			gal.free()
			await process_frame
	_check(through == 0, "the marshal's cart never drives through the gallery (%d steps on %d holes)" % [through, holes])
	_finish()


# --- replay cameras -----------------------------------------------------------

func _run_rpcam() -> void:
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else range(CourseCatalog.course_count())
	var rig := CameraRig.new()
	root.add_child(rig)
	var bad := 0
	var n := 0
	for c in courses:
		for h in 18:
			var b := _build(c, h, 0)
			var lay: HoleLayout = b[0]
			var world: HoleWorld = b[1]
			var life: CourseLife = b[2]
			rig.world = world
			rig.terrain = world.terrain
			rig.solid = life.cam_blocked
			var total: float = lay.route_cum[lay.route_cum.size() - 1]
			var pin := _g3(world, lay.pin, BallPhysics.RADIUS)
			var shots: Array = []
			var land := lay.route_point(minf(240.0, total - 40.0)) if lay.par >= 4 else lay.pin + lay.green_dir * 2.0
			shots.append(["drive", lay.tee_pos, land, false])
			if lay.par >= 4:
				shots.append(["approach", lay.route_point(total - 135.0), lay.pin + lay.green_dir * 1.5, false])
			var gd := lay.green_dir
			for side in [-1.0, 1.0]:
				var q: Vector2 = lay.pin - gd * 18.0 + Vector2(-gd.y, gd.x) * side * 9.0
				shots.append(["chip", q, lay.pin + (lay.pin - q).normalized() * 1.0, true])
			shots.append(["putt", lay.pin - gd.rotated(0.8) * 7.0, lay.pin, true])
			for s in shots:
				var f2: Vector2 = s[1]
				var t2: Vector2 = s[2]
				var from := _g3(world, f2, BallPhysics.RADIUS)
				var end := _g3(world, t2, BallPhysics.RADIUS)
				var to := end
				if Vector2(to.x - pin.x, to.z - pin.z).length() < 5.0:
					to = pin
				var dir := (t2 - f2).normalized()
				var short: bool = s[3] or f2.distance_to(t2) < 40.0
				var k := rig.start_replay(from, to, end, dir, short)
				for i in k:
					n += 1
					var cp: Vector3 = rig._rp_cams[i]
					for u in [0.0, 1.0]:
						var p: Vector3 = cp + (rig._rp_drift[i] as Vector3) * u
						var gy := world.terrain.height(p.x, p.z)
						p.y = maxf(p.y, gy + 0.6)
						var why := ""
						if not world.tree_hit(p).is_empty():
							why = "in a tree"
						elif life.cam_blocked(p, true):
							why = "in the clubhouse or a cart"
						else:
							var wl := lay.water_level_at(Vector2(p.x, p.z), gy)
							if wl > gy and p.y < wl + 0.3:
								why = "under water"
						if why == "" and i == k - 1:
							# The ground between the last camera and where the
							# ball finishes (the first one cuts away before it
							# comes down).
							var look: Vector3 = end + Vector3.UP * 0.1
							for j in range(1, 20):
								var q: Vector3 = p.lerp(look, j / 20.0)
								if q.y < world.terrain.height(q.x, q.z) - 0.05:
									why = "the ground hides the ball"
									break
						if why != "":
							bad += 1
							print("  c%d h%d %s camera %d%s at %s: %s" % [c, h + 1, s[0], i, " (moved)" if u > 0.0 else "", p, why])
							break
			world.free()
			await process_frame
	_check(bad == 0, "replay cameras clear (%d bad of %d)" % [bad, n])
	_finish()


func _run_caption() -> void:
	_check(Game.holed_caption(2, -3, false, 210.0) == "HOLED FROM 230 YDS FOR ALBATROSS", "a holed second on a par 5: '%s'" % Game.holed_caption(2, -3, false, 210.0))
	_check(Game.holed_caption(2, -2, false, 120.0) == "HOLED FROM 131 YDS FOR EAGLE", "a holed second on a par 4: '%s'" % Game.holed_caption(2, -2, false, 120.0))
	_check(Game.holed_caption(4, 0, true, 9.5) == "31 FT PUTT FOR PAR", "a long par putt: '%s'" % Game.holed_caption(4, 0, true, 9.5))
	_check(Game.holed_caption(5, 1, true, 10.0) == "33 FT PUTT", "a bogey putt says no score: '%s'" % Game.holed_caption(5, 1, true, 10.0))
	_finish()


# --- restart in the middle of a shot ---------------------------------------------

func _run_restart() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var game: Game = null
	var t0 := Time.get_ticks_msec()
	var flying := false
	while Time.get_ticks_msec() - t0 < 240000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.FLIGHT and game.hud.flight_trace.visible and game.hud.flight_trace.shown:
			flying = true
			break
	_check(flying, "the trace card is up with the tee shot in the air")
	if not flying:
		_finish()
		return
	game._set_paused(true)
	game._on_menu("restart_hole")
	var ft: FlightTrace = game.hud.flight_trace
	var left_up := false
	var loaded := false
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		await process_frame
		if game.state == Game.S.LOADING:
			continue
		loaded = true
		left_up = ft.visible or ft.running
		break
	_check(loaded and not left_up, "after the restart the trace card is gone (visible %s, running %s)" % [ft.visible, ft.running])
	_finish()
