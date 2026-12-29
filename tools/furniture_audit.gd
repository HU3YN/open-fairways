extends SceneTree
## Round 95: checks the course furniture (course_furniture.gd) on every hole
## of every course, headless:
##   * each hole is dressed: tee markers for every set of tees, a tee sign,
##     ball washer and bench, yardage posts on par 4s and 5s, stakes where
##     there is water, a rake by the bunkers, the practice green by the
##     clubhouse on the first and tenth holes;
##   * nothing floats above or sinks into the ground (each prop's footprint
##     corners against the drawn ground);
##   * nothing stands in water, on a green, in sand (rakes may lie in it),
##     on a tee (markers and plates are on it), upright on a fairway, on a
##     cart path or inside a tree trunk;
##   * the furniture is scenery: it has no colliders, so the ball passes
##     through it (everything upright is off the line of play, see above).
## Run: godot --headless --path . --script tools/furniture_audit.gd [-- course [quality]]
## Prints FURN lines and "FURNITURE AUDIT DONE, fails: N".

const FLOAT_TOL := 0.06       # a corner standing this far above the ground
const BURY_TOL := 0.25        # a corner this far into the ground
const FLAT := ["plate", "sprinkler", "wear", "GroundPlate"]
const ON_TEE := ["teemarker", "GroundPlate", "wear", "plate"]
const ON_FAIRWAY := ["plate", "sprinkler", "wear", "Rake", "GroundPlate"]

var fails := 0
var totals := {}
var stub: Node3D


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL " + what)
		fails += 1


func _initialize() -> void:
	stub = Node3D.new()
	root.add_child(stub)
	var cam := Camera3D.new()
	root.add_child(cam)
	await process_frame
	var args := OS.get_cmdline_user_args()
	var courses := [int(args[0])] if args.size() > 0 else range(CourseCatalog.course_count())
	var q := int(args[1]) if args.size() > 1 else 0
	for c in courses:
		for h in 18:
			_hole(c, h, q)
			await process_frame
	for k in totals:
		print("FURN total %s: %d" % [k, totals[k]])
	print("FURNITURE AUDIT DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)


func _add(k: String, n := 1) -> void:
	totals[k] = int(totals.get(k, 0)) + n


func _hole(c: int, h: int, q: int) -> void:
	var lay := HoleLayout.new(c, h)
	var world := HoleWorld.create(lay, q)
	stub.add_child(world)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	var fur: CourseFurniture = world.furniture
	_check(fur != null, "c%d h%d: no furniture" % [c, h + 1])
	if fur == null:
		world.free()
		return
	fur.record = true
	fur.build()
	var tag := "c%d h%d" % [c, h + 1]
	var counts := {}
	var bad := 0
	for r in fur.placed:
		var k: String = r["kind"]
		counts[k] = int(counts.get(k, 0)) + 1
		var why := _judge(world, life, fur, r)
		if why != "":
			bad += 1
			_add("bad " + k)
			if bad <= 12:
				var o: Vector3 = (r["xf"] as Transform3D).origin
				print("FURN %s %s at (%.1f, %.1f, %.1f): %s" % [tag, k, o.x, o.y, o.z, why])
	_check(bad == 0, "%s: %d props badly placed" % [tag, bad])
	# Every hole dressed.
	_check(int(counts.get("teemarker", 0)) == 2 * fur.tee_sets.size() and fur.tee_sets.size() >= 2,
			"%s: tee markers %d for %d sets" % [tag, int(counts.get("teemarker", 0)), fur.tee_sets.size()])
	for k in ["TeeSignStone|TeeSignWood", "BallWasher", "Bench"]:
		var n := 0
		for kk in k.split("|"):
			n += int(counts.get(kk, 0))
		_check(n >= 1, "%s: no %s" % [tag, k])
	if lay.par >= 4:
		_check(int(counts.get("YardagePost", 0)) >= 1, "%s: no yardage post on a par %d" % [tag, lay.par])
	if lay.pond_count > 0 or lay.has_sea:
		_check(int(fur.stats.get("stakes", 0)) >= 2, "%s: water but %d stakes" % [tag, int(fur.stats.get("stakes", 0))])
	if lay.bunker_e.size() > 0:
		_check(int(fur.stats.get("rakes", 0)) >= 1, "%s: %d bunkers, no rake" % [tag, lay.bunker_e.size()])
	if h == 0 or h == 9:
		var club: Node3D = life.get_node_or_null("Clubhouse")
		if club != null:
			_check(fur.stats.has("practice_green"), "%s: clubhouse but no practice green (%s)" % [tag, fur.stats.get("practice_green_why", "?")])
	# Scenery: the ball passes through.
	var colliders: int = fur.find_children("*", "CollisionObject3D", true, false).size()
	_check(colliders == 0, "%s: furniture has %d colliders" % [tag, colliders])
	_add("props", fur.placed.size())
	_add("holes")
	print("FURN %s par %d sets %d markers %d sign %d washer %d bench %d posts %d stakes %d rakes %d pg %s cart_signs %d" % [tag, lay.par,
			fur.tee_sets.size(), int(counts.get("teemarker", 0)), int(counts.get("TeeSignStone", 0)) + int(counts.get("TeeSignWood", 0)),
			int(counts.get("BallWasher", 0)), int(counts.get("Bench", 0)), int(counts.get("YardagePost", 0)),
			int(fur.stats.get("stakes", 0)), int(fur.stats.get("rakes", 0)), str(fur.stats.get("practice_green", "-")), int(counts.get("CartSign", 0))])
	world.free()


## What is wrong with one placed thing, or "".
func _judge(world: HoleWorld, life: CourseLife, fur: CourseFurniture, r: Dictionary) -> String:
	var k: String = r["kind"]
	var xf: Transform3D = r["xf"]
	var box: AABB = r["aabb"]
	var lay := world.layout
	var o := xf.origin
	var p := Vector2(o.x, o.z)
	var g: float = life._gy(o.x, o.z)
	var flat := k in FLAT or box.size.y < 0.05
	# Ground: flat things lie on it; the rest stand on it with every corner
	# of their footprint near it.
	if flat:
		if absf(o.y - g) > 0.035:
			return "flat thing %.3f m off the ground" % (o.y - g)
	else:
		var hi := -1e9
		var lo := 1e9
		var b := box.position
		var e := box.end
		var corners := [Vector3(b.x, b.y, b.z), Vector3(e.x, b.y, b.z), Vector3(b.x, b.y, e.z), Vector3(e.x, b.y, e.z)]
		if k == "stake" or k == "teemarker":
			corners = [Vector3((b.x + e.x) * 0.5, b.y, (b.z + e.z) * 0.5)]
		for lc in corners:
			var w: Vector3 = xf * lc
			var gap := w.y - float(life._gy(w.x, w.z))
			hi = maxf(hi, gap)
			lo = minf(lo, gap)
		if hi > FLOAT_TOL and not (k == "stake" and hi < 0.0):
			return "floats %.2f m" % hi
		if lo < -BURY_TOL:
			return "sunk %.2f m" % -lo
	# What it stands on.
	var s := lay.surface_at(p, g)
	if s == HoleLayout.Surf.WATER:
		return "in water"
	if s == HoleLayout.Surf.GREEN or lay.green_sdf(p) < -0.3:
		return "on a green"
	if (s == HoleLayout.Surf.SAND or lay.bunker_sdf(p) < -0.2) and k != "Rake":
		return "in a bunker"
	if (s == HoleLayout.Surf.TEE or lay.tee_sdf(p) < -0.2) and not (k in ON_TEE):
		return "on a tee"
	if (s == HoleLayout.Surf.FAIRWAY or lay.fairway_sdf(p) < -0.3) and not (k in ON_FAIRWAY):
		return "on the fairway (in the line of play)"
	if not flat:
		var reach := 1.25 + 0.15
		for line in [fur.path_line] + fur.extra_paths:
			if _dist_to_line(p, line) < reach:
				return "on a cart path"
		for t in lay.trees:
			var tp: Vector2 = t["pos"]
			if absf(tp.x - p.x) < 3.0 and absf(tp.y - p.y) < 3.0 and tp.distance_to(p) < 0.55 * float(t.get("scale", 1.0)) + 0.1:
				return "inside a tree trunk"
	return ""


func _dist_to_line(p: Vector2, line: PackedVector2Array) -> float:
	var best := 1e9
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		if absf(a.x - p.x) > 30.0 and absf(b.x - p.x) > 30.0:
			continue
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best
