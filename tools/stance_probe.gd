extends SceneTree
## Round 52: balls resting within 1.2 m of water on every hole with a pond or
## the sea: how often the golfer's stance (0.8 m to the side, facing the
## pin) is in the water, and how deep the feet are before and after the
## ankle-deep limit. Run: godot --headless --path . --script tools/stance_probe.gd

func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var n := 0
	var wet := 0
	var depths: Array = []
	var after: Array = []
	var above: Array = []
	for c in CourseCatalog.course_count():
		for h in 18:
			var lay := HoleLayout.new(c, h)
			if lay.pond_count == 0 and not lay.has_sea:
				continue
			var w := HoleWorld.create_physics_only(lay)
			for k in 4000:
				var p := Vector2(rng.randf_range(lay.bbox.position.x, lay.bbox.end.x), rng.randf_range(lay.bbox.position.y, lay.bbox.end.y))
				var hh := w.terrain.height(p.x, p.y)
				var s := lay.surface_at(p, hh)
				if s == HoleLayout.Surf.WATER or s == HoleLayout.Surf.OOB:
					continue
				var near := false
				for a in 8:
					var q := p + Vector2.from_angle(a * TAU / 8.0) * 1.2
					if lay.surface_at(q, w.terrain.height(q.x, q.y)) == HoleLayout.Surf.WATER:
						near = true
				if not near:
					continue
				n += 1
				var aim := (lay.pin - p).normalized()
				var r := HoleLayout.right_of(aim)
				var st := p - r * 0.8
				var sh := w.terrain.height(st.x, st.y)
				if lay.surface_at(st, sh) == HoleLayout.Surf.WATER:
					wet += 1
					var lv := 0.0
					if lay.pond_count > 0:
						var idv := [0]
						lay.pond_sdf(st, idv)
						if idv[0] >= 0:
							lv = lay.pond_level[idv[0]]
					depths.append(snappedf(lv - sh, 0.05))
					var by := hh + BallPhysics.RADIUS
					var wl := lay.water_level_at(st, sh)
					var fy := clampf(lerpf(sh, by - BallPhysics.RADIUS, 0.5), wl - Game.STANCE_WET_DEPTH, wl - 0.03)
					after.append(snappedf(wl - fy, 0.01))
					above.append(snappedf(by - fy, 0.05))
	depths.sort()
	after.sort()
	above.sort()
	print("near-water balls %d, stance in water %d" % [n, wet])
	if depths.size() > 0:
		print("ground under the water at the stance: median %.2f  p90 %.2f  max %.2f m" % [depths[depths.size() / 2], depths[int(depths.size() * 0.9)], depths[-1]])
		print("feet under the water now: min %.2f  median %.2f  max %.2f m" % [after[0], after[after.size() / 2], after[-1]])
		print("ball above the feet: min %.2f  median %.2f  max %.2f m" % [above[0], above[above.size() / 2], above[-1]])
	quit()
