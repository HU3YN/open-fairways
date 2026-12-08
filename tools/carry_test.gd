extends SceneTree
# Prints carry and total distance for each club on a flat-ish hole.
func _init() -> void:
	var lay := HoleLayout.new(1, 0)
	var w := HoleWorld.new()
	w.layout = lay
	w.theme = lay.theme
	w.terrain = Terrain.new()
	w.terrain.build(lay)
	var from := Vector3(lay.tee_pos.x, w.terrain.height(lay.tee_pos.x, lay.tee_pos.y) + BallPhysics.RADIUS, lay.tee_pos.y)
	var dir := lay.route_dir(0.0)
	for i in Clubs.count() - 1:
		var c := Clubs.get_club(i)
		var r := BallPhysics.predict(w, from, dir, c["speed"], c["launch"], c["spin"], 0.0, Vector3.ZERO, 30.0)
		var b: BallPhysics = r["ball"]
		var carry := Vector2(r["carry"].x - from.x, r["carry"].z - from.z).length() * 1.0936
		var total := Vector2(r["rest"].x - from.x, r["rest"].z - from.z).length() * 1.0936
		print("%-15s carry %5.1f (want %3d) total %5.1f apex %4.1f m  flight %.1fs  land %s" % [c["name"], carry, c["carry"], total, b.max_height - from.y, b.flight_time, HoleLayout.SURF_NAMES[r["surface"]]])
	# side spin test
	var c7 := Clubs.get_club(6)
	for sd in [-1500.0, 1500.0]:
		var r := BallPhysics.predict(w, from, dir, c7["speed"], c7["launch"], c7["spin"], sd)
		var off := Vector2(r["carry"].x - from.x, r["carry"].z - from.z)
		var right := HoleLayout.right_of(dir)
		print("7i side %d: lateral %.1f m (positive = right)" % [sd, off.dot(right)])
	quit()
