class_name Botany
extends RefCounted
## The art team's tree and plant models (res://assets/botany.glb), ready
## for the game's MultiMeshes and foliage material.
##
## Each model is recoloured to the course's own leaf and bark colours: a
## vertex keeps its brightness and tone relative to the model's average,
## so the art's shading survives and every course keeps its palette. It is
## also scaled to the size of the tree it stands in for, so the ball's
## collision shapes (TreeFactory.collision) still match.

const PATHS := ["res://assets/botany.glb", "res://assets/conifers.glb"]
## Game tree type -> [near model, far model, scale]. The pine and cypress
## come from tools/blender_conifers.py (round 15).
const STAND_IN := {
	"oak": ["RidgeOak_near", "RidgeOak_far", 0.88],
	"shrub": ["Myrtle_near", "Myrtle_far", 1.2],
	"pine": ["Pine_near", "Pine_far", 1.0],
	"cypress": ["Cypress_near", "Cypress_far", 1.0],
}

static var _src := {}      # model name -> ArrayMesh as imported
static var _cache := {}    # key -> recoloured ArrayMesh
static var _tried := false


static func has(type: String) -> bool:
	return STAND_IN.has(type) and _load() and _src.has(String(STAND_IN[type][0]))


static func _load() -> bool:
	if not _tried:
		_tried = true
		for path in PATHS:
			if not ResourceLoader.exists(path):
				continue
			var scene := load(path) as PackedScene
			if scene:
				var root := scene.instantiate()
				for c in root.get_children():
					if c is MeshInstance3D and (c as MeshInstance3D).mesh is ArrayMesh:
						_src[String(c.name)] = (c as MeshInstance3D).mesh
				root.free()
	return not _src.is_empty()


## A plant from the art (BentFescue, FieldDaisy) as imported, or null.
static func plant(name: String) -> Mesh:
	if not _load():
		return null
	return _src.get(name)


## far: the lighter model (scenery and distant cells).
static func mesh(type: String, far: bool, leaf: Color, bark: Color) -> ArrayMesh:
	if not _load():
		return null
	var spec: Array = STAND_IN[type]
	var name: String = spec[1] if far else spec[0]
	var key := "%s|%s|%s" % [name, leaf.to_html(), bark.to_html()]
	if _cache.has(key):
		return _cache[key]
	var src: ArrayMesh = _src.get(name)
	if src == null:
		return null
	var out := _recolour(src, leaf, bark, float(spec[2]))
	_cache[key] = out
	return out


static func _recolour(src: ArrayMesh, leaf: Color, bark: Color, s: float) -> ArrayMesh:
	var a := src.surface_get_arrays(0)
	var cols: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	# Average leaf and wood colour of the model.
	var la := Vector3.ZERO
	var wa := Vector3.ZERO
	var nl := 0
	var nw := 0
	for c in cols:
		if c.a >= 0.5:
			la += Vector3(c.r, c.g, c.b)
			nl += 1
		else:
			wa += Vector3(c.r, c.g, c.b)
			nw += 1
	la /= maxf(nl, 1)
	wa /= maxf(nw, 1)
	var out_cols := PackedColorArray()
	out_cols.resize(cols.size())
	for i in cols.size():
		var c := cols[i]
		var ref := la if c.a >= 0.5 else wa
		var tgt := leaf if c.a >= 0.5 else bark
		out_cols[i] = Color(tgt.r * c.r / maxf(ref.x, 0.01), tgt.g * c.g / maxf(ref.y, 0.01),
			tgt.b * c.b / maxf(ref.z, 0.01), c.a)
	for i in verts.size():
		verts[i] *= s
	a[Mesh.ARRAY_COLOR] = out_cols
	a[Mesh.ARRAY_VERTEX] = verts
	# Drop the art's own material and tangents: the game's foliage material
	# (material_override on the MultiMesh) does the shading.
	a[Mesh.ARRAY_TANGENT] = null
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m
