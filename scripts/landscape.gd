class_name Landscape
extends Node3D
## Extra life for the land around each hole: tall fescue, wildflowers,
## rocks, shrubs at the edges of the woods, a ring of distant hills on the
## horizon, and birds circling overhead.
##
## None of this changes how the ball plays. It is all scenery, built once
## when a hole loads. Better graphics settings draw more of it and further.
##
## Everything small is split into square chunks (like the rough grass) so
## the GPU only draws the chunks that are on screen, and far chunks fade.

const CHUNK := 40.0

var world: HoleWorld
var layout: HoleLayout
var terrain: Terrain
var theme: Dictionary
var quality := 1
var kind := "parkland"

var fescue_mat: ShaderMaterial
var flower_mat: ShaderMaterial
var bird_mm: MultiMesh
var birds: Array = []   # [{centre, radius, height, speed, angle, dir}]


func setup(w: HoleWorld) -> void:
	world = w
	layout = w.layout
	terrain = w.terrain
	theme = w.theme
	quality = clampi(w.quality, 0, 2)
	kind = theme["kind"]
	_build_fescue_and_flowers()
	_build_rocks()
	_build_edge_shrubs()
	_build_far_hills()
	_build_birds()


## How much of each thing a course gets. Links-style coast is full of tall
## fescue; parkland has the most flowers; the desert is sparse and dry.
func _amount(what: String) -> float:
	var table := {
		"coastal": {"fescue": 1.0, "flowers": 0.55, "rocks": 0.6},
		"parkland": {"fescue": 0.45, "flowers": 1.0, "rocks": 0.35},
		"desert": {"fescue": 0.3, "flowers": 0.45, "rocks": 1.0},
	}
	var row: Dictionary = table.get(kind, table["parkland"])
	return float(row[what]) * [0.4, 0.75, 1.0][quality]


## True where scenery may grow: in the rough, well away from anything the
## player hits from or aims at.
func _open_ground(p: Vector2, fair_gap: float) -> bool:
	var surf := terrain.surface_cell(p.x, p.y)
	# In the desert the open sand (waste area) gets stones and dry plants too.
	if surf != HoleLayout.Surf.ROUGH and not (surf == HoleLayout.Surf.WASTE and kind == "desert"):
		return false
	if layout.fairway_sdf(p) < fair_gap or layout.green_sdf(p) < fair_gap + 4.0:
		return false
	if layout.tee_sdf(p) < 8.0 or layout.bunker_sdf(p) < 3.0:
		return false
	if layout.pond_count > 0 and layout.pond_sdf(p) < 3.0:
		return false
	return terrain.normal(p.x, p.y).y > 0.8


func _add_chunked(chunks: Dictionary, mesh: Mesh, mat: Material, view_end: float, shadows: bool) -> void:
	for key in chunks:
		var list: Array = chunks[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_color(i, list[i][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = view_end
		mmi.visibility_range_end_margin = 20.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


static func _put(chunks: Dictionary, p: Vector3, xf: Transform3D, col: Color) -> void:
	var key := Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))
	if not chunks.has(key):
		chunks[key] = []
	chunks[key].append([xf, col])


# ---------------------------------------------------------------------------
# Tall fescue and wildflowers
# ---------------------------------------------------------------------------

func _build_fescue_and_flowers() -> void:
	var fes_amt := _amount("fescue")
	var flo_amt := _amount("flowers")
	var gb: Color = theme["grass_base"]
	var gt: Color = theme["grass_tip"]
	# Fescue uses the same wind-swayed blade shader as the rough, with
	# straw-gold tips: the wispy look of long, unmown links grass.
	fescue_mat = ShaderMaterial.new()
	fescue_mat.shader = load("res://shaders/grass.gdshader")
	fescue_mat.set_shader_parameter("base_col", gb.lerp(gt, 0.25))
	fescue_mat.set_shader_parameter("tip_col", gt.lerp(Color(0.9, 0.78, 0.45), 0.8))
	fescue_mat.set_shader_parameter("fade_start", [60.0, 100.0, 150.0][quality])
	fescue_mat.set_shader_parameter("fade_end", [110.0, 170.0, 240.0][quality])
	world._cloud_params(fescue_mat)
	flower_mat = ShaderMaterial.new()
	flower_mat.shader = load("res://shaders/flowers.gdshader")
	flower_mat.set_shader_parameter("fade_start", [40.0, 70.0, 100.0][quality])
	flower_mat.set_shader_parameter("fade_end", [70.0, 110.0, 150.0][quality])
	world._cloud_params(flower_mat)

	var palette := _flower_palette()
	var flower_meshes: Array[ArrayMesh] = []
	for i in palette.size():
		flower_meshes.append(_flower_mesh(palette[i], 50 + i))
	var fes_chunks := {}
	var flo_chunks: Array = []
	for i in palette.size():
		flo_chunks.append({})

	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 911
	var b := layout.bbox
	var step := 1.9
	var z := b.position.y
	while z < b.end.y:
		var x := b.position.x
		while x < b.end.x:
			var p := Vector2(x + rng.randf_range(0.0, step), z + rng.randf_range(0.0, step))
			x += step
			# Big soft patches: fescue and flowers grow in drifts, not evenly.
			var patch := layout.noise2.get_noise_2d(p.x * 0.9 + 300.0, p.y * 0.9) * 0.5 + 0.5
			var bloom := layout.noise2.get_noise_2d(p.x * 1.6 - 200.0, p.y * 1.6 + 70.0) * 0.5 + 0.5
			var want_fes := rng.randf() < fes_amt * smoothstep(0.36, 0.6, patch)
			var want_flo := rng.randf() < flo_amt * smoothstep(0.44, 0.62, bloom) * 0.8
			if not want_fes and not want_flo:
				continue
			if not _open_ground(p, 7.0 if want_fes else 4.0):
				continue
			var y := terrain.height(p.x, p.y)
			var pos := Vector3(p.x, y - 0.03, p.y)
			if want_fes:
				var s := rng.randf_range(0.8, 1.25)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s))
				var t := lerpf(0.85, 1.08, patch) * rng.randf_range(0.94, 1.06)
				_put(fes_chunks, pos, Transform3D(basis, pos), Color(t, t, t * 0.96))
			elif want_flo:
				var pi := rng.randi() % palette.size()
				var s2 := rng.randf_range(0.8, 1.2)
				var basis2 := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s2)
				var t2 := rng.randf_range(0.9, 1.08)
				_put(flo_chunks[pi], pos, Transform3D(basis2, pos), Color(t2, t2, t2))
				# Flowers spread in little drifts of the same kind.
				for k in 2:
					var q := p + Vector2(rng.randf_range(-0.9, 0.9), rng.randf_range(-0.9, 0.9))
					var qp := Vector3(q.x, terrain.height(q.x, q.y) - 0.03, q.y)
					_put(flo_chunks[pi], qp, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), qp), Color(t2, t2, t2))
		z += step
	_add_chunked(fes_chunks, _fescue_mesh(), fescue_mat, [110.0, 170.0, 240.0][quality], false)
	for i in palette.size():
		_add_chunked(flo_chunks[i], flower_meshes[i], flower_mat, [70.0, 110.0, 150.0][quality], false)


## Petal colours per course: coastal sea pinks and daisies, parkland
## clover, buttercups and violets, desert poppies and brittlebush yellow.
func _flower_palette() -> Array[Color]:
	match kind:
		"coastal":
			return [Color(0.95, 0.94, 0.9), Color(0.92, 0.6, 0.72), Color(0.97, 0.85, 0.3)]
		"desert":
			return [Color(0.98, 0.62, 0.18), Color(0.98, 0.86, 0.25), Color(0.82, 0.55, 0.85)]
		_:
			return [Color(0.96, 0.95, 0.9), Color(0.98, 0.85, 0.22), Color(0.62, 0.48, 0.88)]


## A tuft of long thin blades with seed heads, 0.45 to 0.8 m tall.
## UV.y runs root (0) to tip (1) so the grass shader can colour and sway it.
func _fescue_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 16:
		var ang := rng.randf() * TAU
		var out := Vector3(cos(ang), 0.0, sin(ang))
		var off := out * rng.randf_range(0.0, 0.3)
		var h := rng.randf_range(0.55, 1.0)
		var w := rng.randf_range(0.008, 0.014)
		var side := Vector3(-out.z, 0.0, out.x) * w
		# Each blade arcs outward, more near the tip.
		var lean := rng.randf_range(0.12, 0.35)
		var n := (out * 0.3 + Vector3.UP).normalized()
		var prev_l := off - side
		var prev_r := off + side
		var segs := 4
		for k in range(1, segs + 1):
			var t := float(k) / segs
			var c := off + out * lean * t * t + Vector3(0, h * t, 0)
			var wf := 1.0 - t * 0.75
			var l := c - side * wf
			var r := c + side * wf
			var t0 := float(k - 1) / segs
			for v in [[prev_l, t0], [prev_r, t0], [r, t], [prev_l, t0], [r, t], [l, t]]:
				st.set_color(Color.WHITE)
				st.set_normal(n)
				st.set_uv(Vector2(0.5, v[1]))
				st.add_vertex(v[0])
			prev_l = l
			prev_r = r
	return st.commit()


## A small clump of stems, each topped with a flower: two crossed petal
## cards and a darker centre. Vertex alpha marks petals (1) and stems (0).
func _flower_mesh(petal: Color, seed_v: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var stem_col := Color(0.28, 0.42, 0.16, 0.0)
	for i in 7:
		var base := Vector3(rng.randf_range(-0.18, 0.18), 0.0, rng.randf_range(-0.18, 0.18))
		var h := rng.randf_range(0.2, 0.45)
		var top := base + Vector3(rng.randf_range(-0.04, 0.04), h, rng.randf_range(-0.04, 0.04))
		var sw := Vector3(0.004, 0.0, 0.0).rotated(Vector3.UP, rng.randf() * TAU)
		_quad(st, base - sw, base + sw, top + sw, top - sw, stem_col, 0.0, h)
		# Leaves near the base.
		var la := rng.randf() * TAU
		var ld := Vector3(cos(la), 0.0, sin(la))
		_quad(st, base, base + ld * 0.06 + Vector3(0, 0.03, 0), base + ld * 0.09 + Vector3(0, 0.06, 0), base + Vector3(0, 0.05, 0), stem_col, 0.0, 0.3)
		var r := rng.randf_range(0.032, 0.05)
		var pc := petal * rng.randf_range(0.9, 1.05)
		pc.a = 1.0
		for k in 2:
			var a := rng.randf() * PI + k * PI * 0.5
			var u := Vector3(cos(a), 0.0, sin(a)) * r
			var v := Vector3(-sin(a), 0.35, cos(a)).normalized() * r
			_quad(st, top - u - v, top + u - v, top + u + v, top - u + v, pc, 1.0, 1.0)
		# Centre dot.
		var cc := Color(0.75, 0.55, 0.12, 1.0) if petal.b < 0.8 else Color(0.95, 0.78, 0.2, 1.0)
		var e := r * 0.35
		_quad(st, top + Vector3(-e, 0.004, -e), top + Vector3(e, 0.004, -e), top + Vector3(e, 0.004, e), top + Vector3(-e, 0.004, e), cc, 1.0, 1.0)
	return st.commit()


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, uv0: float, uv1: float) -> void:
	for v in [[a, uv0], [b, uv0], [c, uv1], [a, uv0], [c, uv1], [d, uv1]]:
		st.set_color(col)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.5, v[1]))
		st.add_vertex(v[0])


# ---------------------------------------------------------------------------
# Rocks
# ---------------------------------------------------------------------------

func _build_rocks() -> void:
	var amt := _amount("rocks")
	var rock: Color = theme["rock"]
	var meshes: Array[ArrayMesh] = []
	for i in 4:
		meshes.append(_rock_mesh(rock, 200 + i))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.88
	mat.metallic_specular = 0.35
	# Weathered stone catches a soft sheen where the light grazes it.
	mat.rim_enabled = true
	mat.rim = 0.12
	mat.rim_tint = 0.8
	var chunk_sets: Array = [{}, {}, {}, {}]
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 433
	var b := layout.bbox
	var step := 9.0
	var z := b.position.y
	while z < b.end.y:
		var x := b.position.x
		while x < b.end.x:
			var p := Vector2(x + rng.randf_range(0.0, step), z + rng.randf_range(0.0, step))
			x += step
			var f := layout.noise.get_noise_2d(p.x * 3.1 + 40.0, p.y * 3.1) * 0.5 + 0.5
			if rng.randf() > amt * smoothstep(0.45, 0.8, f) * 0.8:
				continue
			if not _open_ground(p, 8.0):
				continue
			var rp := layout.route_project(p)
			# Small stones in play, bigger boulders only out of bounds.
			var big := rp.y > layout.oob
			var s := rng.randf_range(0.9, 2.6) if big else rng.randf_range(0.18, 0.5)
			var y := terrain.height(p.x, p.y)
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25))
			basis = basis.scaled(Vector3(s * rng.randf_range(0.8, 1.3), s * rng.randf_range(0.55, 0.9), s))
			# Sink each rock a little so it sits in the ground.
			var pos := Vector3(p.x, y - s * 0.25, p.y)
			var t := rng.randf_range(0.85, 1.12)
			_put(chunk_sets[rng.randi() % 4], pos, Transform3D(basis, pos), Color(t, t, t))
			# Rocks come in little groups.
			if rng.randf() < 0.5:
				var q := p + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5)) * s
				var s3 := s * rng.randf_range(0.35, 0.6)
				var pos3 := Vector3(q.x, terrain.height(q.x, q.y) - s3 * 0.25, q.y)
				var bs3 := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s3, s3 * 0.7, s3))
				_put(chunk_sets[rng.randi() % 4], pos3, Transform3D(bs3, pos3), Color(t, t, t))
		z += step
	for i in 4:
		_add_chunked(chunk_sets[i], meshes[i], mat, [160.0, 260.0, 380.0][quality], quality >= 1)


## A smooth, rounded, weathered stone about 1 m across with mottled colour:
## a subdivided sphere pushed in and out by layered noise, with a few soft
## flattened faces (like worn bedding planes) and a flat underside, shaded
## with smooth normals. Ultra uses a finer sphere for rounder outlines.
func _rock_mesh(col: Color, seed_v: int) -> ArrayMesh:
	var ico: Array = TreeFactory._icosphere(3 if quality >= 2 else 2)
	var verts: PackedVector3Array = ico[0]
	var tris: PackedInt32Array = ico[1]
	var noise := FastNoiseLite.new()
	noise.seed = seed_v
	noise.frequency = 1.3
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var squash := Vector3(rng.randf_range(0.8, 1.2), 1.0, rng.randf_range(0.8, 1.2))
	# Two or three worn flat faces, each a plane the stone is softly pressed
	# against.
	var planes: Array[Vector4] = []
	for k in 3:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 1.0), rng.randf_range(-1, 1)).normalized()
		planes.append(Vector4(dir.x, dir.y, dir.z, rng.randf_range(0.36, 0.44)))
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	for v in verts:
		var d: Vector3 = v
		var r := 0.5 * (1.0 + noise.get_noise_3dv(d * 1.7) * 0.32 + noise.get_noise_3dv(d * 4.3 + Vector3(5, 1, 3)) * 0.06)
		var p := d * r * squash
		for pl in planes:
			var n := Vector3(pl.x, pl.y, pl.z)
			var over := p.dot(n) - pl.w
			if over > 0.0:
				# Soft clamp: squeezed toward the plane, never a hard edge.
				p -= n * (over - 0.05 * (1.0 - exp(-over / 0.05)))
		# Flatter underside, eased in so there is no crease.
		if p.y < -0.1:
			p.y = -0.1 + (p.y + 0.1) * 0.3
		pts.append(p)
		var m := 0.82 + 0.3 * (noise.get_noise_3dv(d * 5.0 + Vector3(9, 0, 0)) * 0.5 + 0.5)
		var c := col * m
		# A hint of lichen on top and darker, damper rock near the ground.
		c = c.lerp(Color(0.55, 0.58, 0.42), 0.12 * smoothstep(0.1, 0.5, d.y) * (0.6 + 0.8 * (noise.get_noise_3dv(d * 3.0 + Vector3(0, 7, 0)) * 0.5 + 0.5)))
		c = c * lerpf(0.75, 1.0, smoothstep(-0.2, 0.25, d.y))
		c.a = 1.0
		cols.append(c)
	# Smooth normals: each vertex averages the faces around it.
	var nrm := PackedVector3Array()
	nrm.resize(pts.size())
	for t in range(0, tris.size(), 3):
		var a := pts[tris[t]]
		var b := pts[tris[t + 1]]
		var c := pts[tris[t + 2]]
		var fn := (b - a).cross(c - a)
		if fn.dot(a + b + c) < 0.0:
			fn = -fn
		for k in 3:
			nrm[tris[t + k]] += fn
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in pts.size():
		st.set_color(cols[i])
		st.set_normal(nrm[i].normalized())
		st.add_vertex(pts[i])
	for t in tris:
		st.add_index(t)
	return st.commit()


# ---------------------------------------------------------------------------
# Shrubs at the edge of the woods
# ---------------------------------------------------------------------------

## Real tree lines have an understorey: bushes in front of the trunks.
## These sit out of bounds, so they need no collision.
func _build_edge_shrubs() -> void:
	var types: Array = theme["tree_types"]
	var shrub := ""
	for t in types:
		if String(t).contains("shrub"):
			shrub = t
	if shrub == "":
		return
	var leaf: Color = theme["leaf"]
	var bark: Color = theme["bark"]
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 1201
	var list: Array = []
	var b := layout.bbox.grow(120.0)
	var step: float = [16.0, 11.0, 8.0][quality]
	var z := b.position.y
	while z < b.end.y:
		var x := b.position.x
		while x < b.end.x:
			var p := Vector2(x + rng.randf_range(0.0, step), z + rng.randf_range(0.0, step))
			x += step
			var rp := layout.route_project(p)
			if rp.y < layout.oob + 4.0 or rp.y > layout.oob + 150.0:
				continue
			var f := layout.noise.get_noise_2d(p.x * 2.1 - 90.0, p.y * 2.1) * 0.5 + 0.5
			if rng.randf() > 0.55 * smoothstep(0.35, 0.65, f):
				continue
			var y := terrain.height(p.x, p.y)
			if y < 1.5 or terrain.normal(p.x, p.y).y < 0.8:
				continue
			if layout.has_sea and layout.sea_sdf(p) > -10.0:
				continue
			list.append([Vector3(p.x, y - 0.1, p.y), rng.randf_range(0.6, 1.4), rng.randf() * TAU, rng.randf_range(0.8, 1.12)])
		z += step
	if list.is_empty():
		return
	var mesh := TreeFactory.build_mesh(shrub, 1, leaf.lerp(Color(0.3, 0.35, 0.15), 0.15), bark, false)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = list.size()
	for i in list.size():
		var it: Array = list[i]
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, it[2]).scaled(Vector3.ONE * float(it[1])), it[0]))
		var t: float = it[3]
		mm.set_instance_color(i, Color(t, t * 1.02, t * 0.95, 1.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = world.foliage_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ---------------------------------------------------------------------------
# Distant hills
# ---------------------------------------------------------------------------

## Two rings of hills far beyond the course, so the horizon is never a flat
## line. The fog's aerial perspective turns them hazy and blue with
## distance, which is what sells the depth.
func _build_far_hills() -> void:
	var centre := layout.bbox.get_center()
	var leaf: Color = theme["leaf"]
	var rock: Color = theme["rock"]
	var near_col: Color
	var far_col: Color
	var tall := 1.0
	match kind:
		"desert":
			near_col = rock * 0.85
			far_col = rock.lerp(Color(0.55, 0.5, 0.6), 0.35)
			tall = 1.6
		"coastal":
			near_col = leaf.lerp(Color(0.42, 0.45, 0.3), 0.45)
			far_col = leaf.lerp(Color(0.45, 0.5, 0.55), 0.5)
			tall = 0.8
		_:
			near_col = leaf * 0.9
			far_col = leaf.lerp(Color(0.35, 0.42, 0.5), 0.45)
			tall = 1.15
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_hill_ring(st, centre, 2350.0, 90.0 * tall, near_col, 41)
	_hill_ring(st, centre, 2560.0, 170.0 * tall, far_col, 97)
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _hill_ring(st: SurfaceTool, centre: Vector2, radius: float, height: float, col: Color, seed_v: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_v
	noise.frequency = 2.2
	noise.fractal_octaves = 4
	# More points round the ring on better settings: rounder crests.
	var n: int = [360, 540, 720][quality]
	var tops: Array[Vector3] = []
	var bots: Array[Vector3] = []
	var cols: Array[Color] = []
	var hs := PackedFloat32Array()
	for i in n + 1:
		var a := TAU * float(i % n) / n
		var d := Vector2(cos(a), sin(a))
		var p := centre + d * radius
		var ground := layout.outer_height(p)
		var h := (noise.get_noise_1d(float(i % n) / n * 7.0) * 0.5 + 0.5)
		h = pow(h, 1.4) * height + height * 0.12
		# Over the sea, drop the hills out of sight.
		if layout.has_sea and layout.sea_sdf(p) > -150.0:
			h *= clampf((-layout.sea_sdf(p) - 0.0) / 150.0, 0.0, 1.0)
			ground = minf(ground, -5.0)
		tops.append(Vector3(p.x, ground + h, p.y))
		bots.append(Vector3(p.x, ground - 60.0, p.y))
		hs.append(h)
		var c := col * (0.85 + 0.25 * (noise.get_noise_1d(float(i % n) / n * 324.0 + 33.0) * 0.5 + 0.5))
		c.a = 1.0
		cols.append(c)
	# Each hill is a rounded bank, not a flat wall: rows part-way up bulge
	# out toward the course (convex shoulders), and the normals tilt with
	# the slope along the ring so ridges and valleys catch the light.
	var rows := [0.0, 0.55, 0.85, 1.0]     # fraction of the way up
	var bulge := [0.0, 0.05, 0.035, 0.0]   # fraction of the height, toward the course
	var seg := TAU * radius / n
	var grid: Array = []   # per row: [positions, normals, colours]
	for ri in rows.size():
		var f: float = rows[ri]
		var ps: Array[Vector3] = []
		var ns: Array[Vector3] = []
		var cs: Array[Color] = []
		for i in n + 1:
			var inward := Vector3(centre.x - tops[i].x, 0.0, centre.y - tops[i].z).normalized()
			var p := bots[i].lerp(tops[i], f) if ri > 0 else bots[i]
			p += inward * hs[i] * float(bulge[ri])
			ps.append(p)
			var h0 := hs[(i - 1 + n) % n]
			var h1 := hs[(i + 1) % n]
			var along := Vector3(-inward.z, 0.0, inward.x)
			var tilt := clampf((h1 - h0) / (2.0 * seg), -1.5, 1.5)
			# Steeper toward the crest, flatter at the foot.
			var nrm := (inward * lerpf(0.45, 0.75, f) + Vector3.UP - along * tilt * 0.6 * f).normalized()
			ns.append(nrm)
			# Darker at the foot of each hill, lighter on the crest.
			var c := cols[i] * lerpf(0.7, 1.0, f)
			c.a = 1.0
			cs.append(c)
		grid.append([ps, ns, cs])
	for ri in rows.size() - 1:
		var lo: Array = grid[ri]
		var hi: Array = grid[ri + 1]
		for i in n:
			var quad := [[lo, i], [hi, i + 1], [hi, i], [lo, i], [lo, i + 1], [hi, i + 1]]
			for q in quad:
				var row: Array = q[0]
				var k: int = q[1]
				st.set_color(row[2][k])
				st.set_normal(row[1][k])
				st.add_vertex(row[0][k])


# ---------------------------------------------------------------------------
# Birds
# ---------------------------------------------------------------------------

func _build_birds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = layout.rng.seed + 77
	var count := 9
	var col := Color(0.12, 0.12, 0.13)
	var span := 0.7
	var flap := 9.0
	match kind:
		"coastal":
			col = Color(0.93, 0.93, 0.92)
			span = 1.0
			flap = 5.5
		"desert":
			count = 3
			col = Color(0.32, 0.24, 0.17)
			span = 1.3
			flap = 3.0
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/bird.gdshader")
	mat.set_shader_parameter("body_col", col)
	mat.set_shader_parameter("flap_rate", flap)
	bird_mm = MultiMesh.new()
	bird_mm.transform_format = MultiMesh.TRANSFORM_3D
	bird_mm.mesh = _bird_mesh(span)
	bird_mm.instance_count = count
	var centre := layout.bbox.get_center()
	for i in count:
		# Birds share a few loose circling groups.
		var group := i % 3
		var gc := centre + Vector2(sin(group * 2.1) * 120.0, cos(group * 1.7) * 160.0)
		birds.append({
			"centre": gc + Vector2(rng.randf_range(-20, 20), rng.randf_range(-20, 20)),
			"radius": rng.randf_range(40.0, 110.0),
			"height": rng.randf_range(28.0, 60.0) + (25.0 if kind == "desert" else 0.0),
			"speed": rng.randf_range(7.0, 11.0) * (0.6 if kind == "desert" else 1.0),
			"angle": rng.randf() * TAU,
			"dir": 1.0 if rng.randf() < 0.7 else -1.0,
		})
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = bird_mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Birds move every frame, so give them a fixed generous bounding box.
	mmi.custom_aabb = AABB(Vector3(centre.x - 600, -200, centre.y - 600), Vector3(1200, 800, 1200))
	add_child(mmi)
	_update_birds(0.0)


## A simple bird: a slim body and two swept wings along X. The shader flaps
## the wings by how far each vertex is from the body.
func _bird_mesh(span: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := span * 0.5
	var body := [Vector3(0, 0, -0.22 * span), Vector3(0.04 * span, 0, 0.12 * span), Vector3(-0.04 * span, 0, 0.12 * span)]
	for v in body:
		st.set_normal(Vector3.UP)
		st.add_vertex(v)
	for sgn in [-1.0, 1.0]:
		var root_f := Vector3(0, 0, -0.06 * span)
		var root_b := Vector3(0, 0, 0.08 * span)
		var tip := Vector3(sgn * h, 0.02, 0.06 * span)
		var mid := Vector3(sgn * h * 0.5, 0.01, -0.05 * span)
		for v in [root_f, mid, root_b, mid, tip, root_b]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()


func _process(dt: float) -> void:
	if bird_mm:
		_update_birds(dt)


func _update_birds(dt: float) -> void:
	for i in birds.size():
		var bd: Dictionary = birds[i]
		var r: float = bd["radius"]
		var spd: float = bd["speed"]
		bd["angle"] = float(bd["angle"]) + float(bd["dir"]) * spd / r * dt
		var a: float = bd["angle"]
		var c: Vector2 = bd["centre"]
		var p := c + Vector2(cos(a), sin(a)) * r
		var y := layout.outer_height(c) + float(bd["height"]) + sin(a * 2.0 + i) * 4.0
		var fwd := Vector3(-sin(a), 0.0, cos(a)) * float(bd["dir"])
		var basis := Basis.looking_at(fwd, Vector3.UP)
		# Lean into the turn.
		basis = basis * Basis(Vector3.FORWARD, -0.35 * float(bd["dir"]))
		bird_mm.set_instance_transform(i, Transform3D(basis, Vector3(p.x, y, p.y)))
