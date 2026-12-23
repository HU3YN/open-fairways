extends SceneTree
## Round 41: carry, total and peak height of each shot type for a few
## clubs, from a flat fairway with no wind.
## Run: godot --headless --path . --script tools/shot_type_probe.gd

func _init() -> void:
	var lay := HoleLayout.new(1, 1)
	var w := HoleWorld.create_physics_only(lay)
	var from := Vector3(lay.tee_pos.x, w.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + BallPhysics.RADIUS, lay.tee_pos.y)
	var dir := (lay.pin - lay.tee_pos).normalized()
	var ratios := [[], [], []]
	for ci in [3, 5, 7, 9, 10, 11, 12]:
		var line := "%-15s" % Clubs.get_club(ci)["name"]
		var base := 0.0
		for st in 3:
			if not ShotMaker.shot_type_ok(st, ci):
				line += "   -                     "
				continue
			var sp := ShotMaker.params(ci, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0, 0, Vector2.ZERO, "", st)
			var r := BallPhysics.predict(w, from, dir, sp["speed"], sp["launch"], sp["spin"], 0.0, Vector3.ZERO, 20.0)
			var carry := Vector2(r["carry"].x - from.x, r["carry"].z - from.z).length() * ShotMaker.YD
			var total := Vector2(r["rest"].x - from.x, r["rest"].z - from.z).length() * ShotMaker.YD
			var apex := 0.0
			for p in r["points"]:
				apex = maxf(apex, p.y - from.y)
			if st == 0:
				base = carry
			else:
				ratios[st].append(carry / base)
			line += "  %s c%3d t%3d h%2dm" % [["NORM", "PNCH", "FLOP"][st], roundi(carry), roundi(total), roundi(apex)]
		print(line)
	for st in [1, 2]:
		var s := 0.0
		for x in ratios[st]:
			s += x
		print("TYPE %d mean carry ratio %.3f" % [st, s / ratios[st].size()])
	quit()
