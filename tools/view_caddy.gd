extends SceneTree
# Round 13: pictures of the caddie walking with the bag on his shoulder.
#   xvfb-run -a -s "-screen 0 800x800x24" godot --path . --rendering-method gl_compatibility \
#     --resolution 640x640 --windowed --script tools/view_caddy.gd
# Writes /tmp/caddy_walk_NN.png (side, back and front views at several steps).
var world: HoleWorld
var caddy: Caddy
var cam: Camera3D
var built := false
var frames := 0
var shot := 0
const VIEWS := ["side", "side", "side", "back", "front", "side2", "stand"]


func _build() -> void:
	var lay := HoleLayout.new(1, 0)
	world = HoleWorld.create(lay, 0)
	root.add_child(WorldEnv.create(lay.theme, 0))
	root.add_child(world)
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
	var d := lay.route_dir(0.0)
	caddy = Caddy.new()
	root.add_child(caddy)
	caddy.setup(world, 0)
	caddy.stand_by(tee, Vector3(d.x, 0, d.y))
	for k in 10:
		caddy._process(0.05)
	var far := tee + Vector3(d.x, 0, d.y) * 25.0
	caddy.stand_by(far, Vector3(d.x, 0, d.y))
	for k in 20:
		caddy._process(0.05)
	cam = Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	_place_cam()


func _place_cam() -> void:
	var f := caddy.global_transform.basis.z.normalized()
	var side := f.cross(Vector3.UP).normalized()
	var c := caddy.global_position + Vector3(0, 1.0, 0)
	var v: String = VIEWS[shot]
	var p := c - side * 3.6 + Vector3(0, 0.4, 0)
	match v:
		"back":
			p = c - f * 3.6 + Vector3(0, 0.5, 0)
		"front":
			p = c + f * 3.6 + Vector3(0, 0.3, 0)
		"side2":
			p = c + side * 3.6 + Vector3(0, 0.4, 0)
	cam.global_position = p
	cam.look_at(c, Vector3.UP)


func _process(_dt: float) -> bool:
	if not built:
		built = true
		_build()
		return false
	frames += 1
	if frames % 6 == 0:
		root.get_viewport().get_texture().get_image().save_png("/tmp/caddy_walk_%02d.png" % shot)
		shot += 1
		if shot >= VIEWS.size():
			quit()
			return true
		var steps := 3 if shot < 5 else 1
		if VIEWS[shot] == "stand":
			steps = 200
		for k in steps:
			caddy._process(0.05)
		_place_cam()
	return false
