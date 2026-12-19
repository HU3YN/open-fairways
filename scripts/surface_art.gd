class_name SurfaceArt
extends RefCounted
## Loads the art team's ground textures (res://assets/terrain/<surface>/)
## into three texture arrays for the ground shader, which adds each
## texture's fine detail on top of the course's own colours (mowing stripes
## and course tints stay).
##
## Layer order matches terrain.gdshader: green, fairway, fringe, rough,
## bunker, dirt, rock.

const LAYERS := ["green", "fairway", "fringe", "rough", "bunker", "dirt", "rock"]
## Metres one texture repeat covers on the ground (from notes/ART_NOTES.md).
const REPEAT := [0.65, 1.1, 1.1, 1.4, 1.6, 1.5, 2.4]
## How much of each texture's pattern shows. Greens and fairways are kept
## finer, so the short mown turf doesn't read as rough or as a grid.
const STRENGTH := [0.55, 0.7, 0.85, 1.0, 1.0, 1.0, 1.0]

static var albedo: Texture2DArray
static var normal: Texture2DArray
static var rough: Texture2DArray
static var _tried := false


## True when the textures loaded (otherwise the ground stays procedural).
static func ensure() -> bool:
	if _tried:
		return albedo != null
	_tried = true
	var alb_imgs: Array[Image] = []
	var nrm_imgs: Array[Image] = []
	var rgh_imgs: Array[Image] = []
	for layer in LAYERS:
		var base := "res://assets/terrain/%s/" % layer
		var a := _image(base + "albedo.png")
		var n := _image(base + "normal.png")
		var r := _image(base + "roughness.png")
		if a == null or n == null or r == null:
			push_warning("SurfaceArt: missing textures for " + layer)
			return false
		alb_imgs.append(a)
		nrm_imgs.append(n)
		rgh_imgs.append(r)
	albedo = _array(alb_imgs)
	normal = _array(nrm_imgs)
	rough = _array(rgh_imgs)
	if albedo == null or normal == null or rough == null:
		albedo = null
		return false
	return true


static func _image(path: String) -> Image:
	if not ResourceLoader.exists(path):
		return null
	var t := load(path) as Texture2D
	return t.get_image() if t else null


static func _array(imgs: Array[Image]) -> Texture2DArray:
	var fmt := imgs[0].get_format()
	for im in imgs:
		if im.get_format() != fmt or im.get_size() != imgs[0].get_size():
			push_warning("SurfaceArt: textures differ in size or format")
			return null
	var arr := Texture2DArray.new()
	if arr.create_from_images(imgs) != OK:
		return null
	return arr


static func apply(mat: ShaderMaterial, quality: int) -> void:
	if not ensure():
		mat.set_shader_parameter("art_on", false)
		return
	mat.set_shader_parameter("art_on", true)
	mat.set_shader_parameter("art_albedo", albedo)
	mat.set_shader_parameter("art_normal", normal)
	mat.set_shader_parameter("art_rough", rough)
	var inv := PackedFloat32Array()
	for r in REPEAT:
		inv.append(1.0 / float(r))
	mat.set_shader_parameter("art_scale", inv)
	mat.set_shader_parameter("art_strength", PackedFloat32Array(STRENGTH))
	# How far the fine detail is drawn. Past this the texture's mip levels
	# have already averaged out to its mean colour, so nothing is lost.
	var far: float = [40.0, 70.0, 110.0][clampi(quality, 0, 2)]
	if Perf.laptop:
		far = minf(far, 28.0)
	mat.set_shader_parameter("art_lite", Perf.laptop)
	mat.set_shader_parameter("art_far", far)
