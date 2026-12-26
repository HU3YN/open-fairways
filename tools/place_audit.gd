extends SceneTree
## Checks everything placed on every hole: each MultiMesh instance and each
## mesh against the ground under it (floating, buried), what it stands on
## (a tree or a spectator on a green, tee, fairway, bunker or in water) and
## spectators inside tree trunks or standing on top of each other.
## Needs a real renderer (MultiMesh data isn't kept headless):
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 64x64 --windowed --script tools/place_audit.gd -- <course> [quality]

var c := 0
var q := 1
var h := 0
var frames := 0
var world: HoleWorld
var lay: HoleLayout
var gallery: Node3D
var total := {}


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	c = int(a[0]) if a.size() > 0 else 0
	q = int(a[1]) if a.size() > 1 else 1


func _initialize() -> void:
	# Built here, not in _init: the gallery places its marshals' signs from
	# their global transforms, which need the nodes inside the tree.
	_build()


func _build() -> void:
	lay = HoleLayout.new(c, h)
	world = HoleWorld.create(lay, q)
	root.add_child(world)
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, q)
	gallery = load("res://scripts/gallery.gd").new()
	root.add_child(gallery)
	gallery.setup(world, q, null, 1.0)
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
	var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
	gallery.on_new_shot(tee, tee + Vector3(0.6, 0, 0), pin)
	frames = 0


func _process(_dt: float) -> bool:
	frames += 1
	if frames < 4:
		return false
	var groups := {}
	_walk(world, groups)
	_walk(gallery, groups)
	for k in groups:
		var g: Dictionary = groups[k]
		if g["float"] > 0 or g["buried"] > 0 or g["bad_surf"] > 0 or g["trunk"] > 0 or g["stack"] > 0:
			print("PLACE c%d h%d %s n=%d float=%d (max %.2f at %s) buried=%d (min %.2f at %s) bad_surf=%d %s in_trunk=%d (at %s) stacked=%d (at %s)" % [c, h + 1, k, g["n"], g["float"], g["maxf"], g["maxf_at"], g["buried"], g["minb"], g["minb_at"], g["bad_surf"], g["surfs"], g["trunk"], g["trunk_at"], g["stack"], g["stack_at"]])
	world.queue_free()
	gallery.queue_free()
	h += 1
	if h >= 18 or OS.has_environment("PLACE_ONE"):
		print("PLACE_DONE c%d" % c)
		return true
	_build()
	return false


func _h(x: float, z: float) -> float:
	return world.terrain.height(x, z)


func _water(x: float, z: float) -> bool:
	return lay.surface_at(Vector2(x, z), _h(x, z)) == HoleLayout.Surf.WATER


func _walk(n: Node, groups: Dictionary) -> void:
	for ch in n.get_children():
		if ch is MultiMeshInstance3D and ch.visible:
			_check_mm(ch, groups)
		elif ch is MeshInstance3D and ch.visible:
			_check_mesh(ch, groups)
		_walk(ch, groups)


func _key(n: Node) -> String:
	var p := n.get_parent()
	var nm := String(n.name)
	if n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
		var mn: String = n.multimesh.mesh.resource_name
		if mn != "":
			nm = mn
	elif n is MeshInstance3D and n.mesh and n.mesh.resource_name != "":
		nm = n.mesh.resource_name
	if nm.begins_with("@"):
		# Unnamed: tell them apart by shader (grass, drinks, foliage ...).
		var gi := n as GeometryInstance3D
		var mat: Material = gi.material_override if gi else null
		if mat is ShaderMaterial and (mat as ShaderMaterial).shader:
			nm = nm.rstrip("0123456789@_") + ":" + (mat as ShaderMaterial).shader.resource_path.get_file().get_basename()
	return "%s/%s" % [String(p.name).rstrip("0123456789@_") if p else "", nm.rstrip("0123456789@_")]


func _group(groups: Dictionary, k: String, n: Node = null) -> Dictionary:
	if not groups.has(k) and n != null and OS.has_environment("PLACE_EX"):
		var m: Mesh = n.multimesh.mesh if n is MultiMeshInstance3D else (n as MeshInstance3D).mesh
		var mat = n.material_override
		var sh = ""
		if mat is ShaderMaterial and mat.shader:
			sh = mat.shader.resource_path
		elif m.get_surface_count() > 0 and m.surface_get_material(0) is ShaderMaterial:
			sh = m.surface_get_material(0).shader.resource_path
		print("EX ", k, " path=", n.get_path(), " mesh=", m.get_class(), " aabb=", m.get_aabb().size.snapped(Vector3.ONE * 0.01), " shader=", sh, " mat=", mat)
	if not groups.has(k):
		groups[k] = {"n": 0, "float": 0, "buried": 0, "maxf": 0.0, "minb": 0.0, "maxf_at": "", "minb_at": "", "bad_surf": 0, "surfs": {}, "trunk": 0, "trunk_at": "", "stack": 0, "stack_at": ""}
	return groups[k]


func _check_mm(mi: MultiMeshInstance3D, groups: Dictionary) -> void:
	var mm := mi.multimesh
	if mm == null or mm.mesh == null or mm.transform_format != MultiMesh.TRANSFORM_3D:
		return
	var k := _key(mi)
	var kl := k.to_lower()
	var people := kl.contains("crowd") or kl.contains("man") or kl.contains("marshal") or kl.contains("seat")
	var tree := kl.contains("tree") or kl.contains("pine") or kl.contains("oak") or kl.contains("palm") or kl.contains("trunk") or kl.contains("cypress") or kl.contains("birch")
	var aabb := mm.mesh.get_aabb()
	if aabb.size.y < 0.05:
		return
	var cnt := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
	var g := _group(groups, k, mi)
	var base := mi.global_transform
	var seen := {}
	for i in cnt:
		var xf := base * mm.get_instance_transform(i)
		if xf.basis.get_scale().length_squared() < 1e-4 or xf.origin.y < -400.0:   # hidden (shrunk) instances
			continue
		var o := xf.origin
		if not world.terrain.in_grid(o.x, o.z):
			continue
		g["n"] += 1
		var waabb := xf * aabb
		var bottom := waabb.position.y
		var gh := _h(o.x, o.z)
		var lo := gh
		var hi := gh
		var foot := waabb
		if waabb.size.x > 2.0 or waabb.size.z > 2.0:
			# Big things: sample a smaller footprint around the origin.
			foot = AABB(o - Vector3(1, 0, 1), Vector3(2, 0, 2))
		for off in [Vector2(foot.position.x, foot.position.z), Vector2(foot.end.x, foot.position.z), Vector2(foot.position.x, foot.end.z), Vector2(foot.end.x, foot.end.z)]:
			var hh := _h(off.x, off.y)
			lo = minf(lo, hh)
			hi = maxf(hi, hh)
		var dy := bottom - gh
		if bottom > hi + 0.12 and waabb.size.y < 40.0 and not kl.contains("bird") and not kl.contains("cloud"):
			g["float"] += 1
			if OS.has_environment("PLACE_EX") and g["float"] <= 3:
				print("FX ", k, " o=", o, " gh=", gh, " hi=", hi, " bottom=", bottom, " aabb=", aabb, " basis=", xf.basis)
			if dy > g["maxf"]:
				g["maxf"] = dy
				g["maxf_at"] = str(o.snapped(Vector3.ONE * 0.1))
		elif waabb.end.y < lo + 0.03 or (bottom < lo - 0.5 and waabb.size.y < 3.0):
			if OS.has_environment("PLACE_EX") and g["buried"] <= 2:
				print("BX ", k, " o=", o, " gh=", gh, " lo=", lo, " end=", waabb.end.y, " aabb=", aabb)
			g["buried"] += 1
			if dy < g["minb"]:
				g["minb"] = dy
				g["minb_at"] = str(o.snapped(Vector3.ONE * 0.1))
		var s := lay.surface_at(Vector2(o.x, o.z), gh)
		var bad := false
		if s in [HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.TEE, HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.WATER]:
			bad = tree or people
		if bad:
			g["bad_surf"] += 1
			var sn: String = HoleLayout.SURF_NAMES[s]
			g["surfs"][sn] = g["surfs"].get(sn, 0) + 1
		if people:
			for tr in world.trunks:
				var t4: Vector4 = tr
				if Vector2(t4.x - o.x, t4.z - o.z).length() < t4.w + 0.2 and absf(t4.y - o.y) < 3.0:
					g["trunk"] += 1
					if OS.has_environment("PLACE_EX"):
						print("TX ", k, " path=", mi.get_path(), " i=", i, " o=", o, " trunk=", t4)
					g["trunk_at"] = str(o.snapped(Vector3.ONE * 0.1))
					break
			var cell := Vector2i(int(floor(o.x / 0.3)), int(floor(o.z / 0.3)))
			if seen.has(cell):
				if OS.has_environment("PLACE_EX"):
					print("SX ", k, " path=", mi.get_path(), " i=", i, " other=", seen[cell], " o=", o)
				g["stack"] += 1
				g["stack_at"] = str(o.snapped(Vector3.ONE * 0.1))
			seen[cell] = i


func _check_mesh(mi: MeshInstance3D, groups: Dictionary) -> void:
	if mi.mesh == null:
		return
	var waabb := mi.global_transform * mi.get_aabb()
	if waabb.size.x > 60.0 or waabb.size.z > 60.0 or waabb.size.y < 0.05:
		return
	var ctr := waabb.get_center()
	if not world.terrain.in_grid(ctr.x, ctr.z):
		return
	var k := _key(mi)
	var kl := k.to_lower()
	if kl.contains("bird") or kl.contains("cloud") or kl.contains("flag") or kl.contains("face") or kl.contains("plane") or kl.contains("balloon"):
		return
	var g := _group(groups, k, mi)
	g["n"] += 1
	var lo := 1e9
	var hi := -1e9
	for off in [Vector2(ctr.x, ctr.z), Vector2(waabb.position.x, waabb.position.z), Vector2(waabb.end.x, waabb.position.z), Vector2(waabb.position.x, waabb.end.z), Vector2(waabb.end.x, waabb.end.z)]:
		var hh := _h(off.x, off.y)
		lo = minf(lo, hh)
		hi = maxf(hi, hh)
	var bottom := waabb.position.y
	if bottom > hi + 0.12:
		g["float"] += 1
		if OS.has_environment("PLACE_EX"):
			print("FM ", k, " path=", mi.get_path(), " ctr=", ctr.snapped(Vector3.ONE * 0.01), " bottom=", snappedf(bottom, 0.01), " hi=", snappedf(hi, 0.01))
		if bottom - hi > g["maxf"]:
			g["maxf"] = bottom - hi
			g["maxf_at"] = str(ctr.snapped(Vector3.ONE * 0.1))
	elif waabb.end.y < lo + 0.03:
		g["buried"] += 1
		if OS.has_environment("PLACE_EX"):
			print("BM ", k, " path=", mi.get_path(), " ctr=", ctr.snapped(Vector3.ONE * 0.01), " end=", snappedf(waabb.end.y, 0.01), " lo=", snappedf(lo, 0.01))
		g["minb"] = minf(g["minb"], waabb.end.y - lo)
		g["minb_at"] = str(ctr.snapped(Vector3.ONE * 0.1))
