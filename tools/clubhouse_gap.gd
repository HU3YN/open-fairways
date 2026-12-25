extends SceneTree
## Round 64: how well each clubhouse sits on its ground. For every course,
## on the two holes that have one (1 and 10), samples the ground under the
## footprint and prints the widest gap under the plinth (positive = the
## plinth bottom stands above the ground) and how far the ground rises
## above the floor.
##   godot --headless --path . --script tools/clubhouse_gap.gd

func _init() -> void:
	var worst := 0.0
	for c in 4:
		for h in [0, 9]:
			var lay := HoleLayout.new(c, h)
			var world := HoleWorld.create(lay, 0)
			root.add_child(world)
			var life := CourseLife.new()
			world.add_child(life)
			life.setup(world, 0)
			var club: Node3D = life.get_node_or_null("Clubhouse")
			if club == null:
				print("CLUB c%d h%d none" % [c, h + 1])
			else:
				var xf := club.transform
				var gap := -1e9
				var rise := -1e9
				for ix in 9:
					for iz in 9:
						var lp := Vector3(lerpf(-16.0, 16.0, ix / 8.0), 0.0, lerpf(-7.0, 16.5, iz / 8.0))
						var wp := xf * lp
						var g: float = life._gy(wp.x, wp.z)
						gap = maxf(gap, (xf.origin.y - CourseLife.CLUB_SKIRT) - g)
						rise = maxf(rise, g - xf.origin.y)
				worst = maxf(worst, gap)
				print("CLUB c%d h%d gap %.2f m  ground above floor %.2f m" % [c, h + 1, gap, rise])
			world.free()
	print("CLUB_DONE worst gap %.2f" % worst)
	quit()
