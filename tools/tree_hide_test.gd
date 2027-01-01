extends SceneTree
## Round 118: checks that every tree (and edge shrub) can still be hidden
## in every copy the game draws of it, now that Low and Balanced in laptop
## mode plant trees in fewer, merged MultiMeshes (HoleWorld._plant_lean,
## Landscape._plant_shrub_squares).
## For each course and setting it builds hole 1 with CourseLife (which
## clears trees for buildings and lawns), then checks:
##  - every tree entry's copies ("mm"/"i", "twin_mm"/"twin_i",
##    "shadow_mm"/"shadow_i") sit at the tree, or are all hidden;
##  - every instance of every tree MultiMesh belongs to exactly one entry
##    (so no copy or shadow is left behind when a tree is hidden);
##  - hiding more trees through CourseLife hides every copy.
## MultiMesh transforms read back only with a real renderer, so run it
## under xvfb:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --audio-driver Dummy --script tools/tree_hide_test.gd

var fails := 0


func _init() -> void:
	var probe := MultiMesh.new()
	probe.transform_format = MultiMesh.TRANSFORM_3D
	probe.instance_count = 1
	probe.set_instance_transform(0, Transform3D(Basis(), Vector3(1, 2, 3)))
	if not probe.get_instance_transform(0).origin.is_equal_approx(Vector3(1, 2, 3)):
		print("TREE HIDE TEST: needs a renderer (run it under xvfb, see the header)")
		quit(2)
		return
	var cam := Camera3D.new()
	root.add_child(cam)
	for c in 4:
		for q in [0, -1, 2]:
			_check_course(c, q)
	print("TREE HIDE TEST: %s (%d fails)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("  FAIL ", what)


func _copies(e: Dictionary) -> Array:
	var out := [[e["mm"], e["i"]]]
	if e.has("twin_mm"):
		out.append([e["twin_mm"], e.get("twin_i", e["i"])])
	if e.has("shadow_mm"):
		out.append([e["shadow_mm"], e["shadow_i"]])
	return out


func _check_course(c: int, q: int) -> void:
	Perf.laptop = q <= 0
	Perf.low = q < 0
	var lay := HoleLayout.new(c, 0)
	var world := HoleWorld.create(lay, q)
	root.add_child(world)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	# Every instance of every tree MultiMesh, and who claims it.
	var claims := {}    # MultiMesh -> PackedInt32Array of claim counts
	var nodes := 0
	for ch in world.get_children():
		if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).material_override == world.foliage_mat:
			nodes += 1
			var mm: MultiMesh = (ch as MultiMeshInstance3D).multimesh
			if not claims.has(mm):
				var a := PackedInt32Array()
				a.resize(mm.instance_count)
				claims[mm] = a
	var hidden := 0
	var off := 0
	for e in world.tree_entries:
		var gone: bool = e.get("hidden", false)
		hidden += int(gone)
		for cp in _copies(e):
			var mm: MultiMesh = cp[0]
			var i: int = cp[1]
			if claims.has(mm) and i < mm.instance_count:
				claims[mm][i] += 1
			else:
				off += 1
			var xf := mm.get_instance_transform(i)
			if gone:
				if xf.basis.get_scale().x > 0.01:
					off += 1
			elif Vector2(xf.origin.x - float(e["x"]), xf.origin.z - float(e["z"])).length() > 0.01:
				off += 1
	_check(off == 0, "course %d q%d: %d tree copies not at their tree (or not hidden with it)" % [c, q, off])
	var orphans := 0
	var doubles := 0
	for mm in claims:
		for n in claims[mm]:
			orphans += int(n == 0)
			doubles += int(n > 1)
	_check(orphans == 0 and doubles == 0, "course %d q%d: %d tree instances belong to no tree, %d to two" % [c, q, orphans, doubles])
	# Hide a few more through CourseLife: every copy must go.
	var more := 0
	for e in world.tree_entries:
		if more >= 25 or e.get("hidden", false):
			continue
		life._hide_tree(e)
		more += 1
		for cp in _copies(e):
			_check((cp[0] as MultiMesh).get_instance_transform(cp[1]).basis.get_scale().x < 0.01, "course %d q%d: a copy of a hidden tree still shows" % [c, q])
	# Edge shrubs (in squares on Low and Balanced in laptop mode).
	var ls := world.landscape
	var shrubs := 0
	var sbad := 0
	if ls and ls.shrub_mm:
		var at: Array = ls.shrub_at
		shrubs = ls.shrubs.size()
		if not at.is_empty():
			_check(at.size() == shrubs, "course %d q%d: shrub_at lists %d of %d shrubs" % [c, q, at.size(), shrubs])
			var seen := {}
			for i in mini(at.size(), shrubs):
				var o: Vector3 = ls.shrubs[i][0]
				var xf := (at[i][0] as MultiMesh).get_instance_transform(at[i][1])
				var key := "%d:%d" % [(at[i][0] as MultiMesh).get_instance_id(), at[i][1]]
				sbad += int(seen.has(key))
				seen[key] = true
				if xf.basis.get_scale().x > 0.01 and Vector2(xf.origin.x - o.x, xf.origin.z - o.z).length() > 0.01:
					sbad += 1
			var total := 0
			for ch in ls.get_children():
				if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).material_override == world.foliage_mat:
					total += (ch as MultiMeshInstance3D).multimesh.instance_count
			_check(total == shrubs, "course %d q%d: %d shrub instances for %d shrubs" % [c, q, total, shrubs])
		_check(sbad == 0, "course %d q%d: %d shrubs misplaced or listed twice" % [c, q, sbad])
	print("course %d q%2d: %d trees (%d hidden by CourseLife, %d more hidden here), %d tree nodes, %d MultiMeshes, %d shrubs%s" % [
		c, q, world.tree_entries.size(), hidden, more, nodes, claims.size(), shrubs, (" in %d squares" % _count_sq(ls)) if ls and not ls.shrub_at.is_empty() else ""])
	world.free()


func _count_sq(ls) -> int:
	var n := 0
	for ch in ls.get_children():
		if ch is MultiMeshInstance3D and ch.material_override == ls.world.foliage_mat:
			n += 1
	return n
