extends SceneTree
## Measures how smoothly the ball lands and rolls: counts tiny hops (the
## ball leaving the ground while rolling), small bounces, and sharp turns
## in the roll. Run: godot --headless --path . --script tools/bounce_probe.gd

func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tot := {"shots": 0, "bounces": 0, "small": 0, "takeoffs": 0, "kinks": 0, "roll_steps": 0, "putts": 0, "putt_takeoffs": 0, "putt_kinks": 0}
	for c in CourseCatalog.course_count():
		for h in [0, 3, 7, 11, 15]:
			var lay := HoleLayout.new(c, h)
			var w := HoleWorld.create_physics_only(lay)
			var ball := BallPhysics.new(w)
			ball.wind = Vector3.ZERO
			for k in 6:
				var from2: Vector2 = lay.tee_pos.lerp(lay.pin, rng.randf_range(0.0, 0.6))
				var pos := Vector3(from2.x, w.terrain.height(from2.x, from2.y) + BallPhysics.RADIUS, from2.y)
				var to := (lay.pin - from2).normalized().rotated(rng.randf_range(-0.12, 0.12))
				var club: int = [0, 2, 5, 8, 10][k % 5]
				var sp := ShotMaker.params(club, rng.randf_range(0.6, 1.0), HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
				ball.launch(pos, to, sp["speed"], sp["launch"], sp["spin"], sp["side"])
				_run(ball, tot, false)
			# Putts across the green.
			for k in 4:
				var a := rng.randf() * TAU
				var from2: Vector2 = lay.pin + Vector2.from_angle(a) * rng.randf_range(4.0, 12.0)
				if lay.green_sdf(from2) > 0.0:
					continue
				var pos := Vector3(from2.x, w.terrain.height(from2.x, from2.y) + BallPhysics.RADIUS, from2.y)
				var sp := ShotMaker.params(Clubs.PUTTER, rng.randf_range(0.5, 1.0), HoleLayout.Surf.GREEN, 0, 0.0, 2)
				ball.launch(pos, (lay.pin - from2).normalized(), sp["speed"], sp["launch"], sp["spin"], sp["side"])
				_run(ball, tot, true)
	print("PROBE ", tot)
	quit()


func _run(ball: BallPhysics, tot: Dictionary, putt: bool) -> void:
	tot["putts" if putt else "shots"] += 1
	var prev_state := ball.state
	var prev_dir := Vector2.ZERO
	var n_ev := 0
	var t := 0.0
	while ball.is_moving() and t < 60.0:
		ball.step(BallPhysics.DT)
		t += BallPhysics.DT
		if prev_state == BallPhysics.State.ROLLING and ball.state == BallPhysics.State.FLYING:
			tot["putt_takeoffs" if putt else "takeoffs"] += 1
		if ball.state == BallPhysics.State.ROLLING:
			tot["roll_steps"] += 1
			var d := Vector2(ball.vel.x, ball.vel.z)
			if d.length() > 0.3 and prev_dir != Vector2.ZERO:
				if absf(rad_to_deg(prev_dir.angle_to(d))) > 0.6:
					tot["putt_kinks" if putt else "kinks"] += 1
			prev_dir = d if d.length() > 0.3 else Vector2.ZERO
		prev_state = ball.state
		while n_ev < ball.events.size():
			var e: Dictionary = ball.events[n_ev]
			n_ev += 1
			if e["type"] == "bounce":
				tot["bounces"] += 1
				if float(e["speed"]) < 1.5:
					tot["small"] += 1
