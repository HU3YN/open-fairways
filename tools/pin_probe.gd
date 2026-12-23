extends SceneTree
## Round 37: hits pitches and short irons at the flag from 25 to 110 m with
## small aim and strength errors, and counts what happens at the pin:
## shots that hit the flagstick, ones that then dropped, and dunks (landed
## in the cup on the fly). Run: godot --headless --path . --script tools/pin_probe.gd

func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tot := {"shots": 0, "pin_hit": 0, "pin_in": 0, "holed": 0, "within_1m": 0, "low_hits": 0}
	for c in CourseCatalog.course_count():
		for h in [2, 5, 9, 13, 17]:
			var lay := HoleLayout.new(c, h)
			var w := HoleWorld.create_physics_only(lay)
			var ball := BallPhysics.new(w)
			ball.wind = Vector3.ZERO
			for k in 60:
				var dist := rng.randf_range(25.0, 110.0)
				var from2: Vector2 = lay.pin - (lay.pin - lay.tee_pos).normalized().rotated(rng.randf_range(-0.4, 0.4)) * dist
				var pos := Vector3(from2.x, w.terrain.height(from2.x, from2.y) + BallPhysics.RADIUS, from2.y)
				var lie := HoleLayout.Surf.FAIRWAY
				var dir := (lay.pin - from2).normalized()
				var club := ShotMaker.auto_club(dist, lie, false)
				var target := dist * rng.randf_range(0.93, 1.0)
				var pw := ShotMaker.power_for(w, pos, dir, club, lie, 0, target, 0)
				var sp := ShotMaker.params(club, minf(pw, 1.0), lie, 0, 0.0, 0)
				var d2 := dir.rotated(deg_to_rad(rng.randf_range(-0.5, 0.5) + float(sp.get("dir_deg", 0.0))))
				ball.launch(pos, d2, sp["speed"], sp["launch"], sp["spin"], sp["side"])
				var t := 0.0
				while ball.is_moving() and t < 30.0:
					ball.step(BallPhysics.DT)
					t += BallPhysics.DT
				for e in ball.events:
					if e["type"] == "pin" and e["pos"].y < w.terrain.height(lay.pin.x, lay.pin.y) + 0.15:
						tot["low_hits"] += 1

				ball.events.clear()
				tot["shots"] += 1
				if ball.pin_hit:
					tot["pin_hit"] += 1
				if ball.state == BallPhysics.State.HOLED:
					tot["holed"] += 1
					if ball.pin_hit:
						tot["pin_in"] += 1
				elif Vector2(ball.pos.x - lay.pin.x, ball.pos.z - lay.pin.y).length() < 1.0:
					tot["within_1m"] += 1
	print("PIN PROBE ", tot)
	quit()
