extends Node
## Test helper for --audit: watches a running game and prints "AUDIT" lines
## for things that look wrong. Not used in normal play.
##
## Every frame: ball under or floating over the ground, camera under the
## ground or water or inside a tree, golfer floating, sunk, in water or far
## from the ball at address, caddy floating or walking through the golfer,
## a game state that never ends.
## Once per hole (and again every few seconds for moving things): every
## MultiMesh instance and every placed mesh is checked against the ground
## under it (floating, buried), what ground it stands on (a tree on a green,
## a person in a bunker) and whether people stand inside tree trunks.

var game: Game
var counts := {}
var _hole_seen := -1
var _scan_t := 0.0
var _last_state := -1


func _process(_dt: float) -> void:
	if game == null or game.world == null or game.state == Game.S.LOADING:
		return
	var w := game.world
	if not is_instance_valid(w) or w.terrain == null:
		return
	if game.hole_k != _hole_seen and game.state in [Game.S.FLYOVER, Game.S.AIM]:
		_hole_seen = game.hole_k
		_scan_t = 0.0
		_static_scan()
	_scan_t += _dt
	if _scan_t > 4.0:
		_scan_t = 0.0
		_moving_scan()
	_frame_checks()
	_still_check(_dt)


## Round 13: nobody may walk while the player lines up and hits.
var _still_t := 0.0
var _prev_pos := {}


func _still_check(dt: float) -> void:
	if not game._people_still:
		_still_t = 0.0
		_prev_pos.clear()
		return
	_still_t += dt
	var now := {}
	if game.gallery and is_instance_valid(game.gallery):
		for f in game.gallery._followers:
			now["f%d_%s" % [f["index"], str(f.get("passer", false))] + str(f.get("mm"))] = Vector2(float(f["u"]), float(f["blend"]) if not f.get("passer", false) else 0.0)
	if game.caddy3d and is_instance_valid(game.caddy3d):
		now["caddy"] = Vector2(game.caddy3d.position.x, game.caddy3d.position.z)
	if game._life and is_instance_valid(game._life):
		var k := 0
		for pr in game._life._people:
			if pr.vehicle == null:
				now["life%d" % k] = pr.p
			k += 1
	if _still_t > 0.5:
		var moved := 0
		var first := ""
		for key in now:
			if _prev_pos.has(key) and (now[key] as Vector2).distance_to(_prev_pos[key]) > 0.002:
				moved += 1
				if first == "":
					first = key
		if moved > 0:
			report("people_walk_while_aiming", "%d moving, e.g. %s" % [moved, first])
	_prev_pos = now


func _hole() -> int:
	return game.holes[game.hole_k] + 1 if game.hole_k < game.holes.size() else -1


func report(kind: String, msg: String) -> void:
	var key := "%s|%d" % [kind, _hole()]
	counts[key] = counts.get(key, 0) + 1
	if counts[key] <= 3:
		print("AUDIT %s c%d h%d %s t=%.2f %s" % [kind, game.course_i, _hole(), Game.S.keys()[game.state], game.state_t, msg])


func _h(x: float, z: float) -> float:
	return game.world.terrain.height(x, z)


func _surf(p: Vector3) -> int:
	return game.world.terrain.surface_cell(p.x, p.z)


func _frame_checks() -> void:
	var w := game.world
	var st := game.state
	# Ball.
	var bp: Vector3 = game.ball.pos if st == Game.S.FLIGHT else game.ball_pos
	if not (is_finite(bp.x) and is_finite(bp.y) and is_finite(bp.z)):
		report("BALL_NAN", str(bp))
		return
	var bh := _h(bp.x, bp.z)
	var bs := game.ball.surface_at(bp)
	var resting := st in [Game.S.AIM, Game.S.BACKSWING, Game.S.RETURN, Game.S.SWING] or (st == Game.S.FLIGHT and game.ball.state == BallPhysics.State.ROLLING)
	if resting and bs != HoleLayout.Surf.WATER:
		var dy := bp.y - BallPhysics.RADIUS - bh
		if dy < -0.03:
			report("BALL_SUNK", "dy=%.3f surf=%s" % [dy, HoleLayout.SURF_NAMES[bs]])
		elif dy > 0.12 and not (st == Game.S.AIM and game.lie == HoleLayout.Surf.TEE):
			report("BALL_FLOAT", "dy=%.3f surf=%s" % [dy, HoleLayout.SURF_NAMES[bs]])
	# Camera.
	var cam3: Camera3D = game.get_viewport().get_camera_3d()
	if cam3:
		var c := cam3.global_position
		var ch := _h(c.x, c.z)
		if c.y < ch + 0.3:
			report("CAM_LOW", "cam %.2f above ground" % (c.y - ch))
		var ws := game.ball.surface_at(Vector3(c.x, ch, c.z))
		if ws == HoleLayout.Surf.WATER and c.y < maxf(ch, 0.0) + 0.3 and game.layout.has_sea:
			report("CAM_WATER", "cam y %.2f" % c.y)
		var dark: bool = game.hud.dip.visible and game.hud.dip.modulate.a > 0.9
		if st != Game.S.FLYOVER and not dark and not w.tree_hit(c).is_empty():
			report("CAM_IN_TREE", "cam at %s" % str(c.snapped(Vector3.ONE * 0.1)))
	# Golfer at address.
	if st == Game.S.AIM and game.state_t > 0.2 and game.golfer.visible:
		var g := game.golfer.global_position
		var gh := _h(g.x, g.z)
		if absf(g.y - gh) > 0.3:
			report("GOLFER_HEIGHT", "feet %.2f from ground" % (g.y - gh))
		var gs := _surf(g)
		if game.ball.surface_at(Vector3(g.x, gh, g.z)) == HoleLayout.Surf.WATER:
			report("GOLFER_IN_WATER", "surf water")
		var d := Vector2(g.x - bp.x, g.z - bp.z).length()
		if d > 1.6 or d < 0.15:
			report("GOLFER_BALL", "golfer %.2f m from ball" % d)
		if not w.tree_hit(g + Vector3.UP * 1.2).is_empty():
			report("GOLFER_IN_TREE", "trunk or crown at chest")
		var _unused := gs
	# Caddy.
	if game.caddy3d and is_instance_valid(game.caddy3d) and game.caddy3d.visible:
		var k := game.caddy3d.global_position
		var kh := _h(k.x, k.z)
		if absf(k.y - kh) > 0.35:
			report("CADDY_HEIGHT", "feet %.2f from ground" % (k.y - kh))
		if game.golfer.visible and st in [Game.S.AIM, Game.S.BACKSWING, Game.S.SWING]:
			var g2 := game.golfer.global_position
			if Vector2(k.x - g2.x, k.z - g2.z).length() < 0.9:
				report("CADDY_CLIP", "caddy %.2f m from golfer" % Vector2(k.x - g2.x, k.z - g2.z).length())
			if Vector2(k.x - bp.x, k.z - bp.z).length() < 0.8:
				report("CADDY_ON_BALL", "caddy %.2f m from ball" % Vector2(k.x - bp.x, k.z - bp.z).length())
		if game.ball.surface_at(Vector3(k.x, kh, k.z)) == HoleLayout.Surf.WATER:
			report("CADDY_IN_WATER", "")
	# Stuck.
	var limit := 45.0
	if st == Game.S.AIM:
		limit = 20.0
	if st not in [Game.S.ROUND_DONE] and game.state_t > limit and not game.hold_aim:
		report("STUCK", "")


## Placed things: every MultiMesh instance and every mesh, checked against
## the ground under it.
func _static_scan() -> void:
	var t0 := Time.get_ticks_msec()
	var groups := {}
	_walk(game.world, groups, false)
	if game.gallery and is_instance_valid(game.gallery) and not game.world.is_ancestor_of(game.gallery):
		_walk(game.gallery, groups, false)
	for k in groups:
		var g: Dictionary = groups[k]
		if g["float"] > 0 or g["buried"] > 0 or g["bad_surf"] > 0 or g["trunk"] > 0:
			report("PLACED", "%s n=%d float=%d (max %.2f at %s) buried=%d (min %.2f at %s) bad_surf=%d %s in_trunk=%d" % [k, g["n"], g["float"], g["maxf"], g["maxf_at"], g["buried"], g["minb"], g["minb_at"], g["bad_surf"], g["surfs"], g["trunk"]])
	print("AUDIT_SCAN c%d h%d groups=%d %d ms" % [game.course_i, _hole(), groups.size(), Time.get_ticks_msec() - t0])


func _moving_scan() -> void:
	if game.gallery and is_instance_valid(game.gallery):
		var groups := {}
		_walk(game.gallery, groups, true)
		for k in groups:
			var g: Dictionary = groups[k]
			if g["float"] > 0 or g["buried"] > 0 or g["bad_surf"] > 0 or g["trunk"] > 0:
				report("MOVING", "%s n=%d float=%d (max %.2f) buried=%d (min %.2f) bad_surf=%d %s in_trunk=%d" % [k, g["n"], g["float"], g["maxf"], g["buried"], g["minb"], g["bad_surf"], g["surfs"], g["trunk"]])


func _walk(n: Node, groups: Dictionary, people_only: bool) -> void:
	for c in n.get_children():
		if c is MultiMeshInstance3D and c.visible:
			_check_mm(c, groups, people_only)
		elif c is MeshInstance3D and c.visible and not people_only:
			_check_mesh(c, groups)
		_walk(c, groups, people_only)


func _key(n: Node) -> String:
	var p := n.get_parent()
	var nm := String(n.name)
	if n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
		var mn: String = n.multimesh.mesh.resource_name
		if mn != "":
			nm = mn
	return "%s/%s" % [String(p.name) if p else "", nm.rstrip("0123456789@_")]


func _group(groups: Dictionary, k: String) -> Dictionary:
	if not groups.has(k):
		groups[k] = {"n": 0, "float": 0, "buried": 0, "maxf": 0.0, "minb": 0.0, "maxf_at": "", "minb_at": "", "bad_surf": 0, "surfs": {}, "trunk": 0}
	return groups[k]


func _check_mm(mi: MultiMeshInstance3D, groups: Dictionary, people_only: bool) -> void:
	var mm := mi.multimesh
	if mm == null or mm.mesh == null or mm.transform_format != MultiMesh.TRANSFORM_3D:
		return
	var k := _key(mi)
	var people := k.to_lower().contains("man") or k.to_lower().contains("woman") or k.to_lower().contains("marshal") or k.to_lower().contains("seat")
	if people_only and not people:
		return
	var aabb := mm.mesh.get_aabb()
	if aabb.size.y < 0.05:
		return   # flat decals (shadows, leaves on the ground)
	var cnt := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
	var g := _group(groups, k)
	var base := mi.global_transform
	var tree := k.to_lower().contains("tree") or k.to_lower().contains("pine") or k.to_lower().contains("oak") or k.to_lower().contains("palm") or k.to_lower().contains("trunk")
	for i in cnt:
		var xf := base * mm.get_instance_transform(i)
		if xf.basis.get_scale().length_squared() < 1e-6:
			continue   # hidden instance
		var o := xf.origin
		if not game.world.terrain.in_grid(o.x, o.z):
			continue
		g["n"] += 1
		var waabb := xf * aabb
		var bottom := waabb.position.y
		var gh := _h(o.x, o.z)
		var dy := bottom - gh
		# Ground under the whole footprint, for things on slopes.
		var lo := gh
		var hi := gh
		for off in [Vector2(waabb.position.x, waabb.position.z), Vector2(waabb.end.x, waabb.position.z), Vector2(waabb.position.x, waabb.end.z), Vector2(waabb.end.x, waabb.end.z)]:
			var hh := _h(off.x, off.y)
			lo = minf(lo, hh)
			hi = maxf(hi, hh)
		if bottom > hi + 0.25 and waabb.size.y < 30.0:
			g["float"] += 1
			if dy > g["maxf"]:
				g["maxf"] = dy
				g["maxf_at"] = str(o.snapped(Vector3.ONE * 0.1))
		elif waabb.end.y < lo + 0.05 or (bottom < lo - 0.6 and waabb.size.y < 4.0):
			g["buried"] += 1
			if dy < g["minb"]:
				g["minb"] = dy
				g["minb_at"] = str(o.snapped(Vector3.ONE * 0.1))
				if OS.has_environment("AUDIT_XF"):
					print("AUDIT_XF ", k, " ", mm.get_instance_transform(i), " cnt ", cnt, " i ", i, " mmi ", mi.get_path())
		var s := game.world.terrain.surface_cell(o.x, o.z)
		var bad := false
		if s in [HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.TEE, HoleLayout.Surf.FAIRWAY]:
			bad = tree or people
		if game.ball.surface_at(Vector3(o.x, gh, o.z)) == HoleLayout.Surf.WATER and (tree or people):
			bad = true
			s = HoleLayout.Surf.WATER
		if bad:
			g["bad_surf"] += 1
			var sn: String = HoleLayout.SURF_NAMES[s]
			g["surfs"][sn] = g["surfs"].get(sn, 0) + 1
		if people:
			for tr in game.world.trunks:
				var t4: Vector4 = tr
				if Vector2(t4.x - o.x, t4.z - o.z).length() < t4.w + 0.15:
					g["trunk"] += 1
					break


func _check_mesh(mi: MeshInstance3D, groups: Dictionary) -> void:
	if mi.mesh == null:
		return
	var waabb := mi.global_transform * mi.get_aabb()
	if waabb.size.x > 60.0 or waabb.size.z > 60.0 or waabb.size.y < 0.05:
		return   # ground, water, sky, far scenery, flat decals
	var c := waabb.get_center()
	if not game.world.terrain.in_grid(c.x, c.z):
		return
	var k := _key(mi)
	var g := _group(groups, k)
	g["n"] += 1
	var lo := 1e9
	var hi := -1e9
	for off in [Vector2(c.x, c.z), Vector2(waabb.position.x, waabb.position.z), Vector2(waabb.end.x, waabb.position.z), Vector2(waabb.position.x, waabb.end.z), Vector2(waabb.end.x, waabb.end.z)]:
		var hh := _h(off.x, off.y)
		lo = minf(lo, hh)
		hi = maxf(hi, hh)
	var bottom := waabb.position.y
	if bottom > hi + 0.25:
		g["float"] += 1
		if bottom - hi > g["maxf"]:
			g["maxf"] = bottom - hi
			g["maxf_at"] = str(c.snapped(Vector3.ONE * 0.1))
	elif waabb.end.y < lo + 0.05:
		g["buried"] += 1
		g["minb"] = minf(g["minb"], waabb.end.y - lo)
		g["minb_at"] = str(c.snapped(Vector3.ONE * 0.1))
