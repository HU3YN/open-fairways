class_name DrivingRange
extends Node3D
## Round 112: the driving range's own scenery, added to the range "hole"
## (HoleLayout built with is_range): target greens with coloured flags at
## 50 to 250 yards (the 300-yard target is the layout's real green, with its
## flag and cup), a distance board beside each, hitting mats down the grass
## tee line, a pyramid of balls by your spot and a few more down the line,
## a bench, and tall side nets along the tee area.
##
## Cheap on purpose (the player's laptop has built-in graphics): all the
## target greens are one mesh, the mats, balls, posts and boards are one
## multimesh each, nothing casts a shadow but the boards, and no light is
## added. About 20 draw calls in all.

## yards, lateral offset in metres (+ is toward +X), green radius in metres, flag colour
const TARGETS := [
	[50, -7.0, 6.0, Color(0.96, 0.62, 0.12)],
	[100, 9.0, 7.5, Color(0.85, 0.12, 0.1)],
	[150, -10.0, 9.0, Color(0.93, 0.93, 0.9)],
	[200, 8.0, 10.5, Color(0.1, 0.24, 0.62)],
	[250, -6.0, 12.0, Color(0.96, 0.82, 0.12)],
]
const MAT_STEP := 3.6        # metres between hitting bays along the tee line
const MAT_SIZE := 1.6
const NET_H := 11.0

var layout: HoleLayout
var terrain: Terrain
var quality := 0
var theme: Dictionary
## Every target, nearest first: {"yards", "pos": Vector2 (the flag), "r": green radius}.
## The last one is the layout's own green (its pin).
var targets: Array = []
var _flags: Array[Node3D] = []


func setup(world: HoleWorld) -> void:
	name = "DrivingRange"
	layout = world.layout
	terrain = world.terrain
	quality = world.quality
	theme = world.theme
	var fwd := layout.route_dir(0.0)
	var side := HoleLayout.right_of(fwd)
	for t in TARGETS:
		var p: Vector2 = layout.tee_pos + fwd * (float(t[0]) / ShotMaker.YD) - side * float(t[1])
		targets.append({"yards": int(t[0]), "pos": p, "r": float(t[2]), "col": t[3]})
	targets.append({"yards": int(roundi(layout.tee_pos.distance_to(layout.pin) * ShotMaker.YD)), "pos": layout.pin, "r": 0.0, "col": theme["flag"]})
	_build_greens()
	for i in TARGETS.size():
		_build_flag(world, targets[i])
	_build_boards(fwd, side)
	_build_tee_line(fwd, side)
	_build_nets(fwd, side)


## Round 119: the target greens are laid GREEN_Y over the field, but the
## ball rolls on the field itself, so a ball that finished on one was drawn
## under the green (you saw the flag but never the ball). How far to lift
## the drawn ball (and its ring) at `p` so it sits on top: GREEN_LIFT on a
## green and its collar, easing to 0 over the last 30 cm past the edge.
const GREEN_Y := 0.06
const GREEN_LIFT := 0.066


func ground_lift(p: Vector2) -> float:
	for i in TARGETS.size():
		var edge: float = float(targets[i]["r"]) + 1.3 + 0.3
		var d := p.distance_to(targets[i]["pos"])
		if d < edge:
			return GREEN_LIFT * clampf((edge - d) / 0.3, 0.0, 1.0)
	return 0.0


## Nearest target to `yards`.
func target_near(yards: float) -> int:
	var best := 0
	for i in targets.size():
		if absf(float(targets[i]["yards"]) - yards) < absf(float(targets[best]["yards"]) - yards):
			best = i
	return best


func _h(p: Vector2) -> float:
	return terrain.height(p.x, p.y)


## All the nearer target greens in one mesh: a putting surface with soft
## mown rings and a lighter collar, laid a few centimetres over the field.
func _build_greens() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gcol: Color = theme["green"]
	var fcol: Color = theme["fairway"]
	var seg := 28
	for i in TARGETS.size():
		var c: Vector2 = targets[i]["pos"]
		var r: float = targets[i]["r"]
		# Radii of the rings, and the shade of each (1 = the green's colour).
		var radii := [0.0, r * 0.3, r * 0.55, r * 0.8, r, r + 1.3]
		# (Toned down: flat vertex colour reads brighter than the textured turf.)
		var shade := [0.8, 0.85, 0.76, 0.84, 0.78, 0.0]
		var rings: Array = []
		for k in radii.size():
			var ring := []
			var col: Color = gcol * shade[k] if k < radii.size() - 1 else fcol.lerp(gcol, 0.5) * 0.9
			col.a = 1.0
			for j in seg:
				var a := TAU * j / seg
				var p := c + Vector2(cos(a), sin(a)) * float(radii[k])
				ring.append([Vector3(p.x, _h(p) + GREEN_Y, p.y), col])
				if k == 0:
					break
			rings.append(ring)
		for k in range(1, rings.size()):
			var inner: Array = rings[k - 1]
			var outer: Array = rings[k]
			for j in seg:
				var j2 := (j + 1) % seg
				var i0: Array = inner[0] if inner.size() == 1 else inner[j]
				var i1: Array = inner[0] if inner.size() == 1 else inner[j2]
				for v in [i0, outer[j], outer[j2]]:
					st.set_color(v[1])
					st.set_normal(Vector3.UP)
					st.add_vertex(v[0])
				if inner.size() > 1:
					for v in [i0, outer[j2], i1]:
						st.set_color(v[1])
						st.set_normal(Vector3.UP)
						st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.name = "TargetGreens"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.92
	m.cull_mode = BaseMaterial3D.CULL_BACK
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## A flagstick and a coloured cloth that flies with the wind like the pin's.
func _build_flag(world: HoleWorld, t: Dictionary) -> void:
	var p: Vector2 = t["pos"]
	var root := Node3D.new()
	root.position = Vector3(p.x, _h(p) + 0.06, p.y)
	root.add_child(Props.flagstick())
	var cloth := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	var ch := Props.FLAG_TOP - Props.FLAG_BOTTOM
	plane.size = Vector2(ch * 1.45, ch)
	plane.subdivide_width = 8
	plane.subdivide_depth = 2
	plane.orientation = PlaneMesh.FACE_Z
	cloth.mesh = plane
	cloth.position = Vector3(ch * 1.45 * 0.5 + 0.012, (Props.FLAG_TOP + Props.FLAG_BOTTOM) * 0.5, 0.0)
	var mat := world.flag_mat.duplicate() as ShaderMaterial
	mat.set_shader_parameter("flag_col", t["col"])
	cloth.material_override = mat
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(cloth)
	if world.flag_root:
		root.rotation.y = world.flag_root.rotation.y
	add_child(root)
	_flags.append(root)


## The wind changed: the flags turn with the pin's (HoleWorld.set_wind).
func follow_wind(world: HoleWorld) -> void:
	if world.flag_root == null:
		return
	for f in _flags:
		f.rotation.y = world.flag_root.rotation.y


## A distance board beside each target green, facing the tee.
func _build_boards(fwd: Vector2, side: Vector2) -> void:
	var board_mm := _multimesh(_box(Vector3(3.4, 1.7, 0.12), Color(0.06, 0.17, 0.11), 0.6), TARGETS.size() + 1)
	var post_mm := _multimesh(_box(Vector3(0.14, 2.6, 0.14), Color(0.32, 0.26, 0.19), 0.85), (TARGETS.size() + 1) * 2)
	var font_col := Color(0.97, 0.95, 0.86)
	var n := 0
	for i in targets.size():
		var t: Dictionary = targets[i]
		# On the far side of the green from the middle of the range.
		var lat: float = float(TARGETS[i][1]) if i < TARGETS.size() else 0.0
		var out := 1.0 if lat >= 0.0 else -1.0
		var r: float = t["r"] if i < TARGETS.size() else maxf(layout.green_e[0].z, layout.green_e[0].w)
		var p: Vector2 = t["pos"] - side * out * (r + 7.0)
		var y := _h(p)
		var to_tee := (layout.tee_pos - p).normalized()
		var yaw := atan2(to_tee.x, to_tee.y)
		var b := Basis(Vector3.UP, yaw)
		board_mm.multimesh.set_instance_transform(n, Transform3D(b, Vector3(p.x, y + 2.05, p.y)))
		for s: float in [-1.0, 1.0]:
			var q := Vector3(p.x, y + 1.0, p.y) + b.x * 1.25 * s - b.z * 0.1
			post_mm.multimesh.set_instance_transform(n * 2 + (0 if s < 0.0 else 1), Transform3D(Basis(), q))
		var l := Props.label3d(str(t["yards"]), 120, 0.0105, font_col)
		l.transform = Transform3D(b, Vector3(p.x, y + 2.05, p.y) + b.z * 0.065)
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(l)
		n += 1
	board_mm.multimesh.visible_instance_count = n
	post_mm.multimesh.visible_instance_count = n * 2
	post_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Hitting mats in the bays either side of yours, a pyramid of balls by
## your spot and by the nearest bays, and a bench behind your bay.
func _build_tee_line(fwd: Vector2, side: Vector2) -> void:
	var bays := int(floor((HoleLayout.RANGE_TEE_HALF.x - 1.5) / MAT_STEP))
	var mats := _multimesh(_box(Vector3(MAT_SIZE, 0.025, MAT_SIZE), Color(0.13, 0.3, 0.12), 1.0), bays * 2)
	mats.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var yaw := atan2(fwd.x, fwd.y)
	var b := Basis(Vector3.UP, yaw)
	var n := 0
	var piles: Array[Vector2] = []
	for k in range(1, bays + 1):
		for s: float in [-1.0, 1.0]:
			var c: Vector2 = layout.tee_pos + side * s * k * MAT_STEP
			mats.multimesh.set_instance_transform(n, Transform3D(b, Vector3(c.x, _h(c) + 0.0125, c.y)))
			n += 1
			if k <= 2:
				piles.append(c + side * 1.1 - fwd * 0.7)
	# Your pile sits on the far side of the ball from where you stand.
	piles.append(layout.tee_pos + side * 1.2 - fwd * 0.9)
	var sphere := SphereMesh.new()
	sphere.radius = BallPhysics.RADIUS
	sphere.height = BallPhysics.RADIUS * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.93, 0.93, 0.9)
	bm.roughness = 0.35
	sphere.material = bm
	var per := 30            # 4x4 + 3x3 + 2x2 + 1
	var balls := _multimesh(sphere, piles.size() * per)
	balls.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	balls.visibility_range_end = 70.0
	var d := BallPhysics.RADIUS * 2.0
	var bi := 0
	for c in piles:
		var y0 := _h(c) + BallPhysics.RADIUS
		for layer in 4:
			var w := 4 - layer
			for ix in w:
				for iz in w:
					var off := (Vector2(ix, iz) - Vector2(w - 1, w - 1) * 0.5) * d
					var q := c + side * off.x + fwd * off.y
					balls.multimesh.set_instance_transform(bi, Transform3D(Basis(), Vector3(q.x, y0 + layer * d * 0.82, q.y)))
					bi += 1
	var bench := Props.bench()
	var bp := layout.tee_pos - fwd * 5.5 - side * 1.5
	bench.position = Vector3(bp.x, _h(bp), bp.y)
	bench.rotation.y = yaw
	add_child(bench)


## Tall nets down both sides of the tee area, as at a real range: a post
## every 12 m and a fine dark mesh that fades to a haze at a distance.
func _build_nets(fwd: Vector2, side: Vector2) -> void:
	var x := HoleLayout.RANGE_TEE_HALF.x + 4.0
	var z0 := -10.0
	var z1 := 50.0
	var posts := 6
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.09
	cyl.bottom_radius = 0.11
	cyl.height = NET_H + 0.4
	cyl.radial_segments = 8
	cyl.rings = 1
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.2, 0.21, 0.2)
	pm.metallic = 0.4
	pm.roughness = 0.55
	cyl.material = pm
	var pole_mm := _multimesh(cyl, posts * 2)
	var net_tex := _net_texture()
	var nm := StandardMaterial3D.new()
	nm.albedo_texture = net_tex
	nm.albedo_color = Color(0.08, 0.09, 0.08)
	nm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	nm.cull_mode = BaseMaterial3D.CULL_DISABLED
	nm.roughness = 1.0
	nm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	nm.uv1_scale = Vector3((z1 - z0) / 0.3, NET_H / 0.3, 1.0)
	if quality <= 0:
		# Round 114 (Balanced, Low): the nets cover much of the screen on
		# both sides of the tee, so every one of their pixels counts. A flat,
		# matte, near-black mesh lights the same per corner as per pixel, and
		# the faint shadows of the posts on it don't show: lit per corner,
		# with no shadow lookups, they look the same for far less work.
		nm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		nm.disable_receive_shadows = true
	var n := 0
	for s: float in [-1.0, 1.0]:
		var a: Vector2 = layout.tee_pos + side * s * x + fwd * z0
		var bpt: Vector2 = layout.tee_pos + side * s * x + fwd * z1
		var base := minf(_h(a), _h(bpt))
		for k in posts:
			var q := a.lerp(bpt, float(k) / (posts - 1))
			pole_mm.multimesh.set_instance_transform(n, Transform3D(Basis(), Vector3(q.x, _h(q) + NET_H * 0.5, q.y)))
			n += 1
		var quad := QuadMesh.new()
		quad.size = Vector2(z1 - z0, NET_H)
		var net := MeshInstance3D.new()
		net.mesh = quad
		net.material_override = nm
		net.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mid := (a + bpt) * 0.5
		# The quad faces +Z; turn it so it runs along the range.
		net.transform = Transform3D(Basis(Vector3.UP, atan2(side.x, side.y)), Vector3(mid.x, base + NET_H * 0.5, mid.y))
		add_child(net)
	pole_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _net_texture() -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0.0))
	for i in 16:
		img.set_pixel(i, 0, Color(1, 1, 1, 0.85))
		img.set_pixel(0, i, Color(1, 1, 1, 0.85))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _box(size: Vector3, col: Color, rough: float) -> BoxMesh:
	var bx := BoxMesh.new()
	bx.size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	bx.material = m
	return bx


func _multimesh(mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mmi
