class_name Terrain
extends RefCounted
## Height grid for one hole plus the meshes made from it.
##
## The detailed grid (1 m spacing) covers the playable corridor. The ball
## physics reads heights from this same grid, using the same triangles as
## the visible mesh, so the ball always sits exactly on what you see.
## A second, coarse grid draws the far-away land out to the horizon.

const STEP := 1.0
const CHUNK := 96           # cells per mesh chunk (lets the GPU skip off-screen chunks)
const OUTER_STEP := 16.0
const OUTER_HALF := 2592.0

var layout: HoleLayout
var origin := Vector2.ZERO  # world x/z of grid vertex (0, 0)
var nx := 0                 # vertices along x
var nz := 0                 # vertices along z
var heights := PackedFloat32Array()
var route_s := PackedFloat32Array()   # distance along the hole's route at each vertex
var route_lat := PackedFloat32Array() # signed distance from the route (+ = right)

# Per-vertex shape channels for the terrain shader (CUSTOM0), 4 floats per
# vertex: x = bunkers the shader can't hold as uniforms (signed distance),
# y = chipping areas, z = middle / forward tee pads, w = mowing band
# (follows the route round doglegs). Built only for the visible meshes.
var feat := PackedFloat32Array()
const FEAT_FAR := HoleLayout.FAR_SDF
## Round 102: 9 m bands read as a painted carpet from the tower cameras
## (and as a giant chessboard on the crosscut course). A fairway unit cuts
## about 3 m a pass; most crews mow two passes a stripe, so about 6 m.
const STRIPE_M := 6.0      # width of one mowing stripe

# Coarse map of ground types (2 m cells) for grass placement and the minimap.
const SURF_STEP := 2.0
var snx := 0
var snz := 0
var surf := PackedByteArray()


func build(p_layout: HoleLayout) -> void:
	layout = p_layout
	var r := layout.bbox
	origin = r.position
	nx = int(round(r.size.x / STEP)) + 1
	nz = int(round(r.size.y / STEP)) + 1
	heights.resize(nx * nz)
	route_s.resize(nx * nz)
	route_lat.resize(nx * nz)
	for j in nz:
		var z := origin.y + j * STEP
		var row := j * nx
		for i in nx:
			var p := Vector2(origin.x + i * STEP, z)
			heights[row + i] = layout.height_at(p)
			route_s[row + i] = layout.last_route_s
			route_lat[row + i] = layout.last_route_side


## Fill the per-vertex shape channels (see `feat`). Shapes are stamped into
## the grid one at a time, each only over its own small bounding box.
func build_features() -> void:
	var n := nx * nz
	feat.resize(n * 4)
	var k4 := 0
	var kw := PI / STRIPE_M
	# Each course mows its fairways in its own pattern (theme "mow").
	var mow: String = layout.theme.get("mow", "stripes")
	var mode := 0
	match mow:
		"diagonal":
			mode = 1
		"checker":
			mode = 2
		"chevron":
			mode = 3
	for k in n:
		feat[k4] = FEAT_FAR
		feat[k4 + 1] = FEAT_FAR
		feat[k4 + 2] = FEAT_FAR
		var su := route_s[k]
		var la := route_lat[k]
		var band: float
		match mode:
			1:
				band = sin((su + la) * kw * 0.8)
			2:
				band = sin(su * kw) * sin(la * kw) * 1.6
			3:
				band = sin((su - absf(la) * 0.85) * kw)
			_:
				band = sin(su * kw)
		feat[k4 + 3] = band
		k4 += 4
	for i in range(HoleLayout.SHADER_BUNKERS, layout.bunker_e.size()):
		var e: Vector4 = layout.bunker_e[i]
		_stamp(Vector2(e.x, e.y), maxf(e.z, e.w) + 3.0, 0, func(p: Vector2) -> float: return HoleLayout.ellipse_sdf(p, e, layout.bunker_a[i]))
	for i in layout.coll_e.size():
		var e: Vector4 = layout.coll_e[i]
		_stamp(Vector2(e.x, e.y), maxf(e.z, e.w) + 4.0, 1, func(p: Vector2) -> float: return HoleLayout.ellipse_sdf(p, e, layout.coll_a[i]))
	for i in range(1, layout.pad_box.size()):
		var b: Vector4 = layout.pad_box[i]
		_stamp(Vector2(b.x, b.y), Vector2(b.z, b.w).length() + 4.0, 2, func(p: Vector2) -> float: return HoleLayout.box_sdf(p, b, layout.pad_ang[i]))


func _stamp(c: Vector2, r: float, ch: int, sdf: Callable) -> void:
	var i0 := maxi(int(floor((c.x - r - origin.x) / STEP)), 0)
	var i1 := mini(int(ceil((c.x + r - origin.x) / STEP)), nx - 1)
	var j0 := maxi(int(floor((c.y - r - origin.y) / STEP)), 0)
	var j1 := mini(int(ceil((c.y + r - origin.y) / STEP)), nz - 1)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var k := (j * nx + i) * 4 + ch
			var d: float = sdf.call(Vector2(origin.x + i * STEP, origin.y + j * STEP))
			if d < feat[k]:
				feat[k] = d


func build_surface_grid() -> void:
	snx = int(layout.bbox.size.x / SURF_STEP)
	snz = int(layout.bbox.size.y / SURF_STEP)
	surf.resize(snx * snz)
	for j in snz:
		for i in snx:
			var x := origin.x + (i + 0.5) * SURF_STEP
			var z := origin.y + (j + 0.5) * SURF_STEP
			surf[j * snx + i] = layout.surface_at(Vector2(x, z), height(x, z))


func surface_cell(x: float, z: float) -> int:
	var i := int((x - origin.x) / SURF_STEP)
	var j := int((z - origin.y) / SURF_STEP)
	if i < 0 or j < 0 or i >= snx or j >= snz:
		return HoleLayout.Surf.OOB
	return surf[j * snx + i]


# ---------------------------------------------------------------------------
# Sampling (used by the ball, the golfer, trees and markers)
# ---------------------------------------------------------------------------

func in_grid(x: float, z: float) -> bool:
	return x >= origin.x and z >= origin.y and x <= origin.x + (nx - 1) * STEP and z <= origin.y + (nz - 1) * STEP


## Height at any world x/z. Matches the mesh triangles exactly inside the
## grid, and falls back to the far-terrain function outside it.
func height(x: float, z: float) -> float:
	var gx := (x - origin.x) / STEP
	var gz := (z - origin.y) / STEP
	if gx < 0.0 or gz < 0.0 or gx >= nx - 1 or gz >= nz - 1:
		return layout.outer_height(Vector2(x, z))
	var i := int(gx)
	var j := int(gz)
	var fx := gx - i
	var fz := gz - j
	var a := heights[j * nx + i]
	var b := heights[j * nx + i + 1]
	var c := heights[(j + 1) * nx + i]
	var d := heights[(j + 1) * nx + i + 1]
	# Same split as the mesh: triangles (a, b, c) and (b, d, c).
	if fx + fz <= 1.0:
		return a + (b - a) * fx + (c - a) * fz
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)


## Height read straight from the grid, clamped to its edges.
func grid_height(x: float, z: float) -> float:
	var gx := clampf((x - origin.x) / STEP, 0.0, nx - 1.001)
	var gz := clampf((z - origin.y) / STEP, 0.0, nz - 1.001)
	return height(origin.x + gx * STEP, origin.y + gz * STEP)


## Surface normal of the triangle under x/z.
func normal(x: float, z: float) -> Vector3:
	var gx := (x - origin.x) / STEP
	var gz := (z - origin.y) / STEP
	if gx < 0.0 or gz < 0.0 or gx >= nx - 1 or gz >= nz - 1:
		var e := 1.0
		var hl := layout.outer_height(Vector2(x - e, z))
		var hr := layout.outer_height(Vector2(x + e, z))
		var hd := layout.outer_height(Vector2(x, z - e))
		var hu := layout.outer_height(Vector2(x, z + e))
		return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()
	var i := int(gx)
	var j := int(gz)
	var fx := gx - i
	var fz := gz - j
	var a := heights[j * nx + i]
	var b := heights[j * nx + i + 1]
	var c := heights[(j + 1) * nx + i]
	var d := heights[(j + 1) * nx + i + 1]
	var dhdx: float
	var dhdz: float
	if fx + fz <= 1.0:
		dhdx = b - a
		dhdz = c - a
	else:
		dhdx = d - c
		dhdz = d - b
	return Vector3(-dhdx / STEP, 1.0, -dhdz / STEP).normalized()


## Smooth normal for lighting. Central differences on the grid, blended
## with a 3 x 3 (Sobel) average of the slopes around the point, so the
## light rolls smoothly over bunker lips and mounds instead of picking out
## each 1 m triangle. Only the lighting changes: the mesh and the heights
## the ball reads stay exactly the same.
func _smooth_normal(i: int, j: int) -> Vector3:
	var il := maxi(i - 1, 0)
	var ir := mini(i + 1, nx - 1)
	var jd := maxi(j - 1, 0)
	var ju := mini(j + 1, nz - 1)
	var dx := (heights[j * nx + ir] - heights[j * nx + il]) / ((ir - il) * STEP)
	var dz := (heights[ju * nx + i] - heights[jd * nx + i]) / ((ju - jd) * STEP)
	var sx := (heights[jd * nx + ir] - heights[jd * nx + il]) + (heights[ju * nx + ir] - heights[ju * nx + il])
	var sz := (heights[ju * nx + il] - heights[jd * nx + il]) + (heights[ju * nx + ir] - heights[jd * nx + ir])
	dx = dx * 0.75 + sx / ((ir - il) * STEP * 2.0) * 0.25
	dz = dz * 0.75 + sz / ((ju - jd) * STEP * 2.0) * 0.25
	return Vector3(-dx, 1.0, -dz).normalized()


# ---------------------------------------------------------------------------
# Meshes
# ---------------------------------------------------------------------------

## Detailed corridor mesh, split into chunks. Each chunk has a short skirt
## hanging down around its edge to hide hairline gaps against the far land.
func build_chunks() -> Array[ArrayMesh]:
	if feat.size() != nx * nz * 4:
		build_features()
	var out: Array[ArrayMesh] = []
	var ci := 0
	while ci < nx - 1:
		var cj := 0
		while cj < nz - 1:
			var w := mini(CHUNK, nx - 1 - ci)
			var h := mini(CHUNK, nz - 1 - cj)
			out.append(_chunk_mesh(ci, cj, w, h))
			cj += CHUNK
		ci += CHUNK
	return out


func _chunk_mesh(ci: int, cj: int, w: int, h: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cust := PackedFloat32Array()
	var idx := PackedInt32Array()
	var vw := w + 1
	var vh := h + 1
	verts.resize(vw * vh)
	norms.resize(vw * vh)
	cust.resize(vw * vh * 4)
	for j in vh:
		for i in vw:
			var gi := ci + i
			var gj := cj + j
			var k := j * vw + i
			verts[k] = Vector3(origin.x + gi * STEP, heights[gj * nx + gi], origin.y + gj * STEP)
			norms[k] = _smooth_normal(gi, gj)
			var g4 := (gj * nx + gi) * 4
			cust[k * 4] = feat[g4]
			cust[k * 4 + 1] = feat[g4 + 1]
			cust[k * 4 + 2] = feat[g4 + 2]
			cust[k * 4 + 3] = feat[g4 + 3]
	idx.resize(w * h * 6)
	var n := 0
	for j in h:
		for i in w:
			var a := j * vw + i
			var b := a + 1
			var c := a + vw
			var d := c + 1
			idx[n] = a
			idx[n + 1] = b
			idx[n + 2] = c
			idx[n + 3] = b
			idx[n + 4] = d
			idx[n + 5] = c
			n += 6
	# Skirt along the outer edges of the whole grid.
	var edge_loops: Array = []
	if cj == 0:
		edge_loops.append(_edge(ci, cj, w, 0, 1, 0))
	if cj + h == nz - 1:
		edge_loops.append(_edge(ci, cj + h, w, 0, 1, 0, true))
	if ci == 0:
		edge_loops.append(_edge(ci, cj, h, 1, 0, 1, true))
	if ci + w == nx - 1:
		edge_loops.append(_edge(ci + w, cj, h, 1, 0, 1))
	for loop in edge_loops:
		var base := verts.size()
		var cnt: int = loop.size()
		for p in loop:
			verts.append(p)
			norms.append(Vector3.UP)
			cust.append_array([FEAT_FAR, FEAT_FAR, FEAT_FAR, 0.0])
		for p in loop:
			verts.append(p - Vector3(0, 2.5, 0))
			norms.append(Vector3.UP)
			cust.append_array([FEAT_FAR, FEAT_FAR, FEAT_FAR, 0.0])
		for k in cnt - 1:
			var t0 := base + k
			var t1 := base + k + 1
			var b0 := base + cnt + k
			var b1 := base + cnt + k + 1
			idx.append_array([t0, t1, b0, t1, b1, b0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_CUSTOM0] = cust
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOM_FLAGS)
	return mesh


const CUSTOM_FLAGS := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT


## Round 106 (laptop mode): the ground as the sun's shadow passes see it, on
## a grid every `k` cells (a quarter of the triangles at k = 2) in the same
## chunks. Only for the shadow map: hills and mounds still shade the ground
## behind them, and the ground shader pushes it 0.3 m away from the sun
## there, far more than the coarse grid strays from the fine one.
func build_shadow_chunks(k := 2) -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	var ci := 0
	while ci < nx - 1:
		var cj := 0
		while cj < nz - 1:
			out.append(_coarse_chunk(ci, cj, mini(CHUNK, nx - 1 - ci), mini(CHUNK, nz - 1 - cj), k))
			cj += CHUNK
		ci += CHUNK
	return out


func _coarse_chunk(ci: int, cj: int, w: int, h: int, k: int) -> ArrayMesh:
	var xs := PackedInt32Array()
	var i := 0
	while i < w:
		xs.append(ci + i)
		i += k
	xs.append(ci + w)
	var zs := PackedInt32Array()
	var j := 0
	while j < h:
		zs.append(cj + j)
		j += k
	zs.append(cj + h)
	var vw := xs.size()
	var vh := zs.size()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(vw * vh)
	norms.resize(vw * vh)
	for b in vh:
		for a in vw:
			var gi := xs[a]
			var gj := zs[b]
			verts[b * vw + a] = Vector3(origin.x + gi * STEP, heights[gj * nx + gi], origin.y + gj * STEP)
			norms[b * vw + a] = _smooth_normal(gi, gj)
	var idx := PackedInt32Array()
	idx.resize((vw - 1) * (vh - 1) * 6)
	var n := 0
	for b in vh - 1:
		for a in vw - 1:
			var p0 := b * vw + a
			idx[n] = p0
			idx[n + 1] = p0 + 1
			idx[n + 2] = p0 + vw
			idx[n + 3] = p0 + 1
			idx[n + 4] = p0 + vw + 1
			idx[n + 5] = p0 + vw
			n += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _edge(si: int, sj: int, count: int, step_j: int, step_i: int, _axis: int, reverse := false) -> Array:
	var pts: Array = []
	for k in count + 1:
		var gi := si + k * step_i
		var gj := sj + k * step_j
		pts.append(Vector3(origin.x + gi * STEP, heights[gj * nx + gi], origin.y + gj * STEP))
	if reverse:
		pts.reverse()
	return pts


## Far land out to the horizon. The coarse grid is aligned with the edges
## of the detailed grid: vertices on the edge copy the exact edge height,
## vertices inside are pushed down so the detailed mesh always wins.
## Round 106: the far land in `tiles` x `tiles` pieces (same vertices and
## normals, so no seams), so the renderer skips the pieces behind the
## camera instead of drawing all 5 km of it every frame.
func build_outer_tiles(tiles := 6) -> Array[ArrayMesh]:
	return _outer(tiles)


func build_outer_mesh() -> ArrayMesh:
	return _outer(1)[0]


func _outer(tiles: int) -> Array[ArrayMesh]:
	var center := layout.bbox.get_center()
	var cx := floorf(center.x / OUTER_STEP) * OUTER_STEP
	var cz := floorf(center.y / OUTER_STEP) * OUTER_STEP
	var n := int(OUTER_HALF * 2.0 / OUTER_STEP) + 1
	var ox := cx - OUTER_HALF
	var oz := cz - OUTER_HALF
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	var bb := layout.bbox
	var x0 := bb.position.x
	var z0 := bb.position.y
	var x1 := bb.end.x
	var z1 := bb.end.y
	for j in n:
		for i in n:
			var px := ox + i * OUTER_STEP
			var pz := oz + j * OUTER_STEP
			var hh: float
			var inside_closed := px >= x0 - 0.01 and px <= x1 + 0.01 and pz >= z0 - 0.01 and pz <= z1 + 0.01
			var inside_open := px > x0 + 0.01 and px < x1 - 0.01 and pz > z0 + 0.01 and pz < z1 - 0.01
			if inside_open:
				hh = grid_height(px, pz) - 4.0
			elif inside_closed:
				hh = grid_height(px, pz)
			else:
				hh = layout.outer_height(Vector2(px, pz))
			hs[j * n + i] = hh
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cust := PackedFloat32Array()
	verts.resize(n * n)
	norms.resize(n * n)
	cust.resize(n * n * 4)
	for k in n * n:
		cust[k * 4] = FEAT_FAR
		cust[k * 4 + 1] = FEAT_FAR
		cust[k * 4 + 2] = FEAT_FAR
	for j in n:
		for i in n:
			var k := j * n + i
			verts[k] = Vector3(ox + i * OUTER_STEP, hs[k], oz + j * OUTER_STEP)
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, n - 1)
			var jd := maxi(j - 1, 0)
			var ju := mini(j + 1, n - 1)
			var dx := (hs[j * n + ir] - hs[j * n + il]) / ((ir - il) * OUTER_STEP)
			var dz := (hs[ju * n + i] - hs[jd * n + i]) / ((ju - jd) * OUTER_STEP)
			norms[k] = Vector3(-dx, 1.0, -dz).normalized()
	var idx := PackedInt32Array()
	idx.resize((n - 1) * (n - 1) * 6)
	var m := 0
	for j in n - 1:
		for i in n - 1:
			# Cells covered by the detailed terrain are left out.
			var cx0 := ox + i * OUTER_STEP
			var cz0 := oz + j * OUTER_STEP
			if cx0 >= x0 - 0.01 and cx0 + OUTER_STEP <= x1 + 0.01 and cz0 >= z0 - 0.01 and cz0 + OUTER_STEP <= z1 + 0.01:
				continue
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			idx[m] = a
			idx[m + 1] = b
			idx[m + 2] = c
			idx[m + 3] = b
			idx[m + 4] = d
			idx[m + 5] = c
			m += 6
	idx.resize(m)
	var result: Array[ArrayMesh] = []
	if tiles <= 1:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_CUSTOM0] = cust
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOM_FLAGS)
		result.append(mesh)
		return result
	# Each tile: its own rectangle of the grid (the vertices on a tile's
	# edge are shared copies, with the same normals).
	var cells := n - 1
	var per := int(ceil(float(cells) / tiles))
	for tj in tiles:
		for ti in tiles:
			var i0 := ti * per
			var j0 := tj * per
			var i1 := mini(i0 + per, cells)
			var j1 := mini(j0 + per, cells)
			if i0 >= i1 or j0 >= j1:
				continue
			var w := i1 - i0 + 1
			var tv := PackedVector3Array()
			var tn := PackedVector3Array()
			var tc := PackedFloat32Array()
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var k := j * n + i
					tv.append(verts[k])
					tn.append(norms[k])
					tc.append_array([FEAT_FAR, FEAT_FAR, FEAT_FAR, 0.0])
			var ti2 := PackedInt32Array()
			for j in range(j0, j1):
				for i in range(i0, i1):
					var cx0 := ox + i * OUTER_STEP
					var cz0 := oz + j * OUTER_STEP
					if cx0 >= x0 - 0.01 and cx0 + OUTER_STEP <= x1 + 0.01 and cz0 >= z0 - 0.01 and cz0 + OUTER_STEP <= z1 + 0.01:
						continue
					var a := (j - j0) * w + (i - i0)
					ti2.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
			if ti2.is_empty():
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = tv
			arrays[Mesh.ARRAY_NORMAL] = tn
			arrays[Mesh.ARRAY_CUSTOM0] = tc
			arrays[Mesh.ARRAY_INDEX] = ti2
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOM_FLAGS)
			result.append(mesh)
	return result
