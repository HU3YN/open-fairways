extends SceneTree
## Round 24: head and cap clearance in the follow-through and finish.
## Plays a full swing for the driver, a 6-iron and the putter on a fixed
## 60 Hz clock, with the clearance fix off and on, and prints:
##   - frames where an arm, forearm or hand comes within the head and cap
##     shapes (the same spheres golfer.gd keeps them out of), and the worst
##   - round 26: frames where a forearm or hand comes inside the chest and
##     back shapes (after the follow-through starts), and the deepest
##   - the biggest jump of a wrist, elbow or the head between two frames
##     (so pushing the hands clear never makes them pop)
##   - where the club head is at impact (must not change)
## Run: godot --headless --path . --script tools/head_clearance.gd
## For the full mesh check (Blender), see notes/clearance on the art branch.

func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	# Lakeside integration: ALL_CLUBS=1 runs the whole bag (0 to 13).
	for club in (range(14) if OS.get_environment("ALL_CLUBS") == "1" else [0, 6, 13]):
		for on in [false, true]:
			var g := Golfer.new()
			root.add_child(g)
			g.set_club(club)
			g.frozen = true
			g.clearance_on = on
			g.address()
			var power := 0.0
			var prev := {}
			var jump := 0.0
			var jump_at := ""
			var hit_frames := 0
			var worst := 0.0
			var t_frames := 0
			var t_worst := 0.0
			var impact := Vector3.ZERO
			var was := g.phase
			for frame in range(720):
				if frame == 360:
					g.begin_backswing()
				if frame == 444:
					g.begin_downswing(1.0)
				if g.phase == Golfer.Phase.BACKSWING:
					power = minf(power + 1.0 / 66.0, 1.0)
					g.set_backswing(power)
				g.debug_advance(1.0 / 60.0)
				if was == Golfer.Phase.DOWNSWING and g.phase == Golfer.Phase.FOLLOW:
					impact = g.club_head_global()
				was = g.phase
				if frame < 440:
					continue
				for n in ["wrist.L", "wrist.R", "lowerarm01.L", "lowerarm01.R", "head"]:
					var p: Vector3 = g.G[g.sk.find_bone(n)].origin
					if prev.has(n) and p.distance_to(prev[n]) > jump:
						jump = p.distance_to(prev[n])
						jump_at = "%s @%d" % [n, frame]
					prev[n] = p
				if club == 13:
					continue
				g._update_head_spheres()
				var pen := 0.0
				for side in ["L", "R"]:
					var sh: Vector3 = g.G[g.sk.find_bone("upperarm01." + side)].origin
					var el: Vector3 = g.G[g.sk.find_bone("lowerarm01." + side)].origin
					var wb: Transform3D = g.G[g.sk.find_bone("wrist." + side)]
					pen = maxf(pen, g._arm_pen(sh, el, wb.origin, wb.basis.y) - Golfer.CLEAR_GAP)
				if pen > 0.0:
					hit_frames += 1
					worst = maxf(worst, pen)
				if g.phase == Golfer.Phase.FINISH or (g.phase == Golfer.Phase.FOLLOW and g.alpha < -1.3):
					var tp := 0.0
					for side in ["L", "R"]:
						var el: Vector3 = g.G[g.sk.find_bone("lowerarm01." + side)].origin
						var wb: Transform3D = g.G[g.sk.find_bone("wrist." + side)]
						tp = maxf(tp, maxf(g._torso_pen(el.lerp(wb.origin, 0.15), wb.origin, Golfer.R_FOREARM), g._torso_pen(wb.origin, wb.origin + wb.basis.y * Golfer.HAND_LEN, Golfer.R_HAND)) - Golfer.TORSO_GAP)
					if tp > 0.0:
						t_frames += 1
						t_worst = maxf(t_worst, tp)
			print("club %2d  clearance %-5s  head %3d frames (deepest %.3f m)  chest/back %3d frames (deepest %.3f m)  biggest jump %.3f m (%s)  impact head %s" % [
				club, "on" if on else "off", hit_frames, worst, t_frames, t_worst, jump, jump_at, str(impact.snapped(Vector3.ONE * 0.001))])
			g.free()
	quit()
