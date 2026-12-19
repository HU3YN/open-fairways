class_name Textures
extends RefCounted
## Procedural textures made once at start-up (no image files needed):
## tiling noise for colour variation, a matching normal map for surface
## detail, cloud noise for the sky and ripples for water.

static var noise_tex: ImageTexture
static var detail_nm: ImageTexture
static var cloud_tex: ImageTexture
static var ripple_nm: ImageTexture
static var leaf_tex: ImageTexture
static var needle_tex: ImageTexture


static func ensure() -> void:
	if noise_tex != null:
		return
	var n := FastNoiseLite.new()
	n.seed = 7
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.012
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 4
	noise_tex = _tex(n.get_seamless_image(512, 512))

	var d := FastNoiseLite.new()
	d.seed = 11
	d.noise_type = FastNoiseLite.TYPE_CELLULAR
	d.frequency = 0.06
	d.fractal_type = FastNoiseLite.FRACTAL_FBM
	d.fractal_octaves = 2
	detail_nm = _normal_tex(d.get_seamless_image(256, 256), 2.0)

	var c := FastNoiseLite.new()
	c.seed = 23
	c.noise_type = FastNoiseLite.TYPE_PERLIN
	c.frequency = 0.008
	c.fractal_type = FastNoiseLite.FRACTAL_FBM
	c.fractal_octaves = 5
	cloud_tex = _tex(c.get_seamless_image(512, 512))

	var r := FastNoiseLite.new()
	r.seed = 31
	r.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	r.frequency = 0.03
	r.fractal_type = FastNoiseLite.FRACTAL_FBM
	r.fractal_octaves = 3
	ripple_nm = _normal_tex(r.get_seamless_image(256, 256), 3.0)
	leaf_tex = _leaf_texture()
	needle_tex = _needle_texture()


## A square patch of overlapping leaves on a clear background. Grey levels
## vary a little per leaf; the foliage shader multiplies in the tree colour.
static func _leaf_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for k in 46:
		var cx := rng.randf_range(14, size - 14)
		var cy := rng.randf_range(14, size - 14)
		# Keep the patch roughly round so card corners stay empty.
		var off := Vector2(cx, cy) - Vector2(size, size) * 0.5
		if off.length() > size * 0.42:
			continue
		var ang := rng.randf() * TAU
		var ln := rng.randf_range(9.0, 15.0)
		var wd := ln * rng.randf_range(0.36, 0.5)
		var shade := rng.randf_range(0.72, 1.12)
		var ca := cos(ang)
		var sa := sin(ang)
		var rr := int(ln) + 1
		for y in range(int(cy) - rr, int(cy) + rr + 1):
			for x in range(int(cx) - rr, int(cx) + rr + 1):
				if x < 0 or y < 0 or x >= size or y >= size:
					continue
				var dx := x - cx
				var dy := y - cy
				var lx := dx * ca + dy * sa
				var ly := -dx * sa + dy * ca
				# Leaf shape: pointed ellipse.
				var t := lx / ln
				var half := wd * (1.0 - t * t) * (1.0 - 0.25 * t)
				if absf(t) < 1.0 and absf(ly) < half:
					# Lighter midrib, darker edges.
					var edge := absf(ly) / maxf(half, 0.01)
					var g := shade * (1.0 - 0.25 * edge) * (1.08 if absf(ly) < 0.8 else 1.0)
					img.set_pixel(x, y, Color(g, g, g, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## A conifer spray for the round 15 pines and cypresses: a twig up the
## middle (V runs from the twig's base to its tip) with needles slanting
## forward on both sides, on a clear background. The inner part is filled
## in darker so the spray keeps its mass when the mip levels thin the
## needles out at a distance.
static func _needle_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	var c := size * 0.5
	# Dark inner mass.
	for y in size:
		var v := y / float(size)
		var env := 44.0 * (1.0 - 0.75 * v) * smoothstep(0.0, 0.08, v) * (1.0 - smoothstep(0.9, 1.0, v))
		for x in size:
			if absf(x - c) < env * 0.5:
				var g := rng.randf_range(0.5, 0.62)
				img.set_pixel(x, y, Color(g, g, g, 1.0))
	# Needles.
	var y0 := 5.0
	while y0 < size - 6:
		var v := y0 / float(size)
		var ln := 44.0 * (1.0 - 0.75 * v) * rng.randf_range(0.85, 1.1)
		for sgn: float in [-1.0, 1.0]:
			var shade := rng.randf_range(0.78, 1.15)
			var ang := deg_to_rad(rng.randf_range(38.0, 55.0))
			var steps := int(ln * 1.5)
			for k in steps:
				var t := k / float(steps)
				var px := c + sgn * sin(ang) * ln * t
				var py := y0 + cos(ang) * ln * t
				var g := shade * (0.88 + 0.12 * t)
				for o: Vector2 in [Vector2(0, 0), Vector2(0.5 * sgn, 0.6)]:
					var ix := int(px + o.x)
					var iy := int(py + o.y)
					if ix >= 0 and iy >= 0 and ix < size and iy < size:
						img.set_pixel(ix, iy, Color(g, g, g, 1.0))
		y0 += rng.randf_range(1.8, 2.6)
	# Twig.
	for y in size:
		for x: int in [int(c) - 1, int(c)]:
			img.set_pixel(x, y, Color(0.42, 0.36, 0.3, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _tex(img: Image) -> ImageTexture:
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Turn a grey height image into a tangent-space normal map.
static func _normal_tex(img: Image, strength: float) -> ImageTexture:
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var l := img.get_pixel((x - 1 + w) % w, y).r
			var rr := img.get_pixel((x + 1) % w, y).r
			var u := img.get_pixel(x, (y - 1 + h) % h).r
			var dn := img.get_pixel(x, (y + 1) % h).r
			var nrm := Vector3((l - rr) * strength, (u - dn) * strength, 1.0).normalized()
			out.set_pixel(x, y, Color(nrm.x * 0.5 + 0.5, nrm.y * 0.5 + 0.5, nrm.z * 0.5 + 0.5))
	out.generate_mipmaps()
	return ImageTexture.create_from_image(out)
