extends SceneTree
# Times hole generation. Run: godot --headless --script tools/bench.gd
func _init() -> void:
	for c in 3:
		for h in [0, 3]:
			var t0 := Time.get_ticks_msec()
			var lay := HoleLayout.new(c, h)
			var t1 := Time.get_ticks_msec()
			var ter := Terrain.new()
			ter.build(lay)
			var t2 := Time.get_ticks_msec()
			var chunks := ter.build_chunks()
			var t3 := Time.get_ticks_msec()
			var outer := ter.build_outer_mesh()
			var t4 := Time.get_ticks_msec()
			print("course %d hole %d: layout %d ms, grid %dx%d %d ms, chunks %d ms, outer %d ms, trees %d" % [c, h, t1 - t0, ter.nx, ter.nz, t2 - t1, t3 - t2, t4 - t3, lay.trees.size()])
	quit()
