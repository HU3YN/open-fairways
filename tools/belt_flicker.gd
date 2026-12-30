extends SceneTree
# Round 105: does the caddie's (or golfer's) belt flicker? Renders a run of
# consecutive frames of him close up and from a game-like distance, standing
# and walking, and measures frame-to-frame brightness changes in a box
# round his belt buckle.
#   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility \
#     --resolution 960x540 --windowed --audio-driver Dummy --script tools/belt_flicker.gd -- \
#     --quality 0 --light 0 --tag bal_mid [--who golfer] [--save /tmp/dir] [--near 0.0005] [--nopull]
# Prints one BELT line per clip: max change of any pixel between two frames
# (0..1), the mean of the per-frame 99th-percentile change, and how many
# pixels ever got brighter than 0.92.
var world: HoleWorld
var who: Node3D
var cam: Camera3D
var quality := 0
var light := 0
var tag := "x"
var save_dir := ""
var who_name := "caddy"
var near := 0.05
var nopull := false
var step := 0
var clip := 0
var frames: Array = []
const CLIPS := [["stand_near", 2.2], ["stand_far", 7.5], ["walk_far", 8.0]]
const N := 10


func _args() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		match a[i]:
			"--quality": quality = int(a[i + 1])
			"--light": light = int(a[i + 1])
			"--tag": tag = a[i + 1]
			"--save": save_dir = a[i + 1]
			"--who": who_name = a[i + 1]
			"--near": near = float(a[i + 1])
			"--nopull": nopull = true


func _build() -> void:
	_args()
	var lay := HoleLayout.new(1, 0)
	world = HoleWorld.create(lay, quality)
	root.add_child(WorldEnv.create(lay.theme, quality, light))
	root.add_child(world)
	root.get_viewport().msaa_3d = Viewport.MSAA_4X if quality >= 1 else Viewport.MSAA_2X
	root.get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality >= 2 else Viewport.SCREEN_SPACE_AA_DISABLED
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
	var d := lay.route_dir(0.0)
	cam = Camera3D.new()
	cam.fov = 30
	# A very small near plane stands in for a laptop's coarser depth
	# buffer (--near 0.0005 at 24 bits is about 16 bits at 0.05).
	cam.near = near
	root.add_child(cam)
	if who_name == "golfer":
		var g := Golfer.new()
		root.add_child(g)
		g.global_position = tee
		g.rotation.y = atan2(d.x, d.y)
		g.address()
		who = g
	else:
		var c := Caddy.new()
		root.add_child(c)
		c.setup(world, quality)
		c.stand_by(tee, Vector3(d.x, 0, d.y))
		who = c
	if nopull:
		# Round 105's depth nudge off, to compare.
		var mi := GolferModel.find_mesh(who)
		for k in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(k)
			if m is ShaderMaterial:
				(m as ShaderMaterial).set_shader_parameter("depth_pull", 0.0)


func _belt_point() -> Vector3:
	# The front of the belt, about 1.11 m up, following the hips.
	var sk := GolferModel.find_skeleton(who)
	var hip := sk.global_transform * sk.get_bone_global_pose(0).origin
	var f := who.global_transform.basis.z.normalized()
	return Vector3(hip.x, who.global_position.y + 1.08, hip.z) + f * 0.13


func _place_cam(dist: float) -> void:
	var f := who.global_transform.basis.z.normalized()
	var side := f.cross(Vector3.UP).normalized()
	var c := _belt_point()
	# Three-quarter front, a little above, with the sun somewhere behind.
	var dir := (f * 0.8 + side * 0.6).normalized()
	cam.global_position = c + dir * dist + Vector3(0, 0.35 * dist / 2.2, 0)
	cam.look_at(c, Vector3.UP)


func _measure(name: String) -> void:
	var vp := root.get_viewport()
	var sz := vp.get_visible_rect().size
	var maxd := 0.0
	var p99s := 0.0
	var hot := 0
	var half := 40 if name.ends_with("near") else 14
	var prev: PackedFloat32Array
	for k in frames.size():
		var img: Image = frames[k][0]
		var ctr: Vector2 = frames[k][1]
		var cur := PackedFloat32Array()
		for y in range(-half, half):
			for x in range(-half, half):
				var px := clampi(int(ctr.x) + x, 0, int(sz.x) - 1)
				var py := clampi(int(ctr.y) + y, 0, int(sz.y) - 1)
				var col := img.get_pixel(px, py)
				var l := col.r * 0.3 + col.g * 0.55 + col.b * 0.15
				cur.append(l)
				if l > 0.92:
					hot += 1
		if k > 0:
			var ds := PackedFloat32Array()
			for i in cur.size():
				var dd := absf(cur[i] - prev[i])
				ds.append(dd)
				maxd = maxf(maxd, dd)
			ds.sort()
			p99s += ds[int(ds.size() * 0.99)]
		prev = cur
	print("BELT %s %s %s max=%.3f p99=%.3f hot=%d" % [tag, who_name, name, maxd, p99s / maxf(frames.size() - 1, 1), hot])


func _process(_dt: float) -> bool:
	step += 1
	if step == 1:
		_build()
		return false
	if step < 30:
		_place_cam(CLIPS[0][1])
		return false
	var c: Array = CLIPS[clip]
	var walking: bool = String(c[0]).begins_with("walk")
	if walking and who is Golfer:
		_measure(c[0] + "_skip")
		clip += 1
		step = 30
		if clip >= CLIPS.size():
			quit()
			return true
		return false
	if frames.is_empty() and walking and who is Caddy and not who.get("_walking"):
		var f := who.global_transform.basis.z
		var tgt := who.global_position + Vector3(f.x, 0, f.z).normalized() * 25.0
		(who as Caddy).stand_by(tgt, Vector3(f.x, 0, f.z))
		return false
	# The picture of the frame drawn after the last _place_cam().
	if step > 31:
		var img := root.get_viewport().get_texture().get_image()
		frames.append([img, cam.unproject_position(_belt_point())])
		if save_dir != "":
			img.save_png("%s/%s_%s_%s_%02d.png" % [save_dir, tag, who_name, c[0], frames.size() - 1])
	_place_cam(float(c[1]))
	if frames.size() >= N:
		_measure(c[0])
		frames.clear()
		clip += 1
		step = 30
		if clip >= CLIPS.size():
			quit()
			return true
	return false
