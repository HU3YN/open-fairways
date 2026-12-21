extends SceneTree
## Round 22: rolls putts at the cup from 1.5 to 4 m with small aim errors
## and a spread of strengths, and counts what happens at the hole:
## holed, lipped out, hopped (too fast through the middle) or missed.
## Run: godot --headless --path . --script tools/cup_probe.gd

func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var tot := {"putts": 0, "holed": 0, "lip": 0, "hop": 0, "lip_holed": 0, "missed": 0, "near": 0}
	for c in CourseCatalog.course_count():
		for h in [1, 4, 8, 12, 16]:
			var lay := HoleLayout.new(c, h)
			var w := HoleWorld.create_physics_only(lay)
			var ball := BallPhysics.new(w)
			ball.wind = Vector3.ZERO
			for k in 60:
				var a := rng.randf() * TAU
				var dist := rng.randf_range(1.5, 4.0)
				var from2: Vector2 = lay.pin + Vector2.from_angle(a) * dist
				if lay.green_sdf(from2) > 0.0:
					continue
				var pos := Vector3(from2.x, w.terrain.height(from2.x, from2.y) + BallPhysics.RADIUS, from2.y)
				var dir := (lay.pin - from2).normalized().rotated(rng.randf_range(-0.03, 0.03))
				# Strength: a trial roll sideways (along the slope's level, roughly)
				# shows how far half power goes; roll distance goes with power squared.
				var sp0 := ShotMaker.params(Clubs.PUTTER, 0.5, HoleLayout.Surf.GREEN, 0, 0.0, 0)
				ball.launch(pos, dir.orthogonal(), sp0["speed"], sp0["launch"], sp0["spin"], sp0["side"])
				var tt := 0.0
				while ball.is_moving() and tt < 30.0:
					ball.step(BallPhysics.DT)
					tt += BallPhysics.DT
				var d0 := maxf(Vector2(ball.pos.x - pos.x, ball.pos.z - pos.z).length(), 0.3)
				ball.events.clear()
				var p := clampf(0.5 * sqrt(dist * rng.randf_range(1.0, 1.9) / d0), 0.02, 1.0)
				var sp := ShotMaker.params(Clubs.PUTTER, p, HoleLayout.Surf.GREEN, 0, 0.0, 0)
				ball.launch(pos, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
				var t := 0.0
				var lipped := false
				var mind := 1e9
				while ball.is_moving() and t < 30.0:
					ball.step(BallPhysics.DT)
					t += BallPhysics.DT
					mind = minf(mind, Vector2(ball.pos.x - lay.pin.x, ball.pos.z - lay.pin.y).length())
					for e in ball.events:
						if e["type"] == "lip":
							lipped = true
							tot["hop" if e["hop"] else "lip"] += 1
					ball.events.clear()
				tot["putts"] += 1
				if ball.state == BallPhysics.State.HOLED:
					tot["holed"] += 1
					if lipped:
						tot["lip_holed"] += 1
				else:
					tot["missed"] += 1
					if mind < HoleLayout.CUP_RADIUS + 0.004:
						tot["near"] += 1
	print("CUP PROBE ", tot)
	quit()
