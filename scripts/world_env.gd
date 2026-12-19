class_name WorldEnv
extends Node3D
## Sun, sky, fog and colour grading for a course theme.
## Kept matte and natural: filmic (AgX) tone mapping, soft shadows,
## a little ambient occlusion and a light haze that pushes the
## distance back.
## The time of day ("light") changes the sun, sky and haze:
## 0 Midday (the course's own look), 1 Morning, 2 Golden hour.
## The moving parts of the sky (drifting clouds, dust in the sunlight,
## sun on the water) are in atmosphere.gd, which this adds as a child.

const LIGHTS := ["Midday", "Morning", "Golden hour"]

var sun: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ShaderMaterial
var atmosphere: Atmosphere
var light := 0
var quality := 1
## The theme after the time of day was applied.
var lit: Dictionary


static func create(theme: Dictionary, quality: int, p_light: int = 0) -> WorldEnv:
	var w := WorldEnv.new()
	w.name = "WorldEnv"
	w.light = clampi(p_light, 0, LIGHTS.size() - 1)
	w.quality = quality
	w._build(theme, quality)
	return w


## The theme's sun, sky and haze for a time of day. Midday is the theme
## itself; the others start from it so each course keeps its character.
static func theme_for_light(theme: Dictionary, p_light: int) -> Dictionary:
	var t := theme.duplicate()
	var sun_col: Color = theme["sun_col"]
	var hz: Color = theme["horizon"]
	var zn: Color = theme["zenith"]
	var fog: Color = theme["fog"]
	t["cloud_tint"] = Color(1.0, 0.98, 0.95)
	t["cloud_shade"] = Color(0.62, 0.68, 0.76)
	t["glow_col"] = Color(1.0, 0.45, 0.15)
	t["glow"] = 0.0
	# Round 15: less flat fill light, so the sun reads: firmer shadows
	# under the golfer, trees and bunker lips (shadow fill still comes from
	# the blue sky, so shade stays cool).
	t["ambient"] = 0.42
	t["sun_energy"] = float(theme["sun_energy"]) * 1.12
	t["haze"] = 0.0
	t["gradient_pow"] = 0.5
	t["mid"] = Color(0.8, 0.8, 0.7)
	t["mid_amount"] = 0.0
	match p_light:
		1:
			# Morning: lower, fresher sun from the other side, pale sky and
			# a little mist lying in the low ground.
			t["sun_elev"] = minf(float(theme["sun_elev"]), 24.0)
			t["sun_az"] = float(theme["sun_az"]) - 95.0
			t["sun_col"] = sun_col.lerp(Color(1.0, 0.88, 0.74), 0.55)
			t["sun_energy"] = float(theme["sun_energy"]) * 0.9
			t["horizon"] = hz.lerp(Color(0.90, 0.88, 0.86), 0.4)
			t["zenith"] = zn.lerp(Color(0.38, 0.56, 0.84), 0.3)
			t["fog"] = fog.lerp(Color(0.92, 0.90, 0.88), 0.45)
			t["fog_density"] = float(theme["fog_density"]) * 1.7
			t["clouds"] = float(theme["clouds"]) * 0.85
			t["cloud_tint"] = Color(1.0, 0.93, 0.86)
			t["cloud_shade"] = Color(0.66, 0.66, 0.72)
			t["glow_col"] = Color(1.0, 0.62, 0.35)
			t["glow"] = 0.18
			t["ambient"] = 0.42
			t["haze"] = 1.0
		2:
			# Golden hour: the sun low and warm, long shadows, a warm sky
			# around the sun and a golden haze in the distance.
			t["sun_elev"] = 12.0
			t["sun_az"] = float(theme["sun_az"]) + 30.0
			t["sun_col"] = Color(1.0, 0.68, 0.40)
			t["sun_energy"] = float(theme["sun_energy"]) * 1.1
			t["horizon"] = hz.lerp(Color(1.0, 0.70, 0.42), 0.5)
			t["zenith"] = zn.lerp(Color(0.18, 0.36, 0.68), 0.2)
			t["fog"] = fog.lerp(Color(1.0, 0.70, 0.45), 0.65)
			t["fog_density"] = float(theme["fog_density"]) * 1.5
			t["clouds"] = float(theme["clouds"]) * 0.9
			t["cloud_tint"] = Color(1.0, 0.70, 0.46)
			t["cloud_shade"] = Color(0.50, 0.38, 0.44)
			t["glow_col"] = Color(1.0, 0.46, 0.14)
			t["glow"] = 1.4
			t["gradient_pow"] = 0.42
			t["mid"] = Color(0.96, 0.84, 0.62)
			t["mid_amount"] = 0.75
			t["ambient"] = 0.42
			t["haze"] = 1.0
	return t


## Unit vector pointing toward the sun.
func sun_dir() -> Vector3:
	return sun.global_transform.basis.z.normalized() if sun.is_inside_tree() else sun.transform.basis.z.normalized()


func _build(theme: Dictionary, p_quality: int) -> void:
	Textures.ensure()
	quality = p_quality
	lit = theme_for_light(theme, light)
	var t := lit
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var z: Color = t["zenith"]
	var h: Color = t["horizon"]
	sky_mat.set_shader_parameter("zenith_col", z)
	sky_mat.set_shader_parameter("horizon_col", h)
	var gr: Color = t["rough"]
	sky_mat.set_shader_parameter("ground_col", gr.darkened(0.2))
	sky_mat.set_shader_parameter("cloud_cover", float(t["clouds"]))
	sky_mat.set_shader_parameter("cloud_noise", Textures.cloud_tex)
	sky_mat.set_shader_parameter("cloud_tint", _vec(t["cloud_tint"]))
	sky_mat.set_shader_parameter("cloud_shade", _vec(t["cloud_shade"]))
	sky_mat.set_shader_parameter("horizon_glow_col", _vec(t["glow_col"]))
	sky_mat.set_shader_parameter("horizon_glow", float(t["glow"]))
	sky_mat.set_shader_parameter("dome_clouds", true)
	sky_mat.set_shader_parameter("gradient_pow", float(t["gradient_pow"]))
	sky_mat.set_shader_parameter("mid_col", t["mid"])
	sky_mat.set_shader_parameter("mid_amount", float(t["mid_amount"]))

	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if quality >= 2 else Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = float(t["ambient"])
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.tonemap_white = 9.0
	# Ambient occlusion darkens creases and contact points (golfer's feet,
	# under trees). Ultra adds indirect light bounce (SSIL): green light
	# bouncing off the turf onto the golfer and tree trunks.
	env.ssao_enabled = quality >= 1
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.6
	env.ssil_enabled = quality >= 2
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.7
	env.ssil_sharpness = 0.98

	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.4
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	var fc: Color = t["fog"]
	env.fog_light_color = fc
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.25
	env.fog_density = float(t["fog_density"])
	# Aerial perspective: far hills and tree lines take on the sky colour,
	# which is what makes distance read as distance.
	env.fog_aerial_perspective = 0.8
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.98
	env.adjustment_contrast = 1.08
	# Round 15 grade: a broadcast-camera look rather than a bright cartoon
	# green (see _grade_lut).
	env.adjustment_color_correction = grade_lut()
	env.adjustment_contrast = 1.14
	if light == 2:
		env.adjustment_saturation = 1.12
		env.glow_intensity = 0.45
	_build_haze(t)

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.light_color = t["sun_col"]
	sun.light_energy = float(t["sun_energy"])
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = [160.0, 260.0, 340.0][clampi(quality, 0, 2)]
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	if Perf.laptop:
		# Laptop mode: two shadow passes instead of four, and sun shadows
		# end at 150 m (trees and people further away are still drawn, just
		# without a shadow on the ground). Shadows close to the golfer keep
		# their sharpness: the first pass still covers the nearest 15 m.
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 150.0
		sun.directional_shadow_split_1 = 0.1
	sun.shadow_blur = 1.2
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.5
	if float(t["sun_elev"]) < 15.0:
		# A low sun grazes the ground: a touch more bias keeps the long
		# shadows clean.
		sun.shadow_bias = 0.06
		sun.shadow_normal_bias = 1.6
	var el := deg_to_rad(float(t["sun_elev"]))
	var az := deg_to_rad(float(t["sun_az"]))
	sun.rotation = Vector3(-el, az, 0.0)
	add_child(sun)

	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	atmosphere.setup(self, t, quality)


## Sun shafts and haze. Balanced: none (plain distance fog).
## High: the distance haze glows around the sun. Ultra: also real light shafts (volumetric fog lit and shadowed
## by the sun, very thin, so it shows as beams through the trees).
func _build_haze(t: Dictionary) -> void:
	if quality < 1:
		return
	var fc: Color = t["fog"]
	var haze := float(t["haze"])
	# The haze lights up toward the sun (a soft glow around it that
	# washes over hills and trees on that side).
	env.fog_sun_scatter = 0.45 + 0.25 * haze
	if quality < 2:
		return
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0016 + 0.0012 * haze
	env.volumetric_fog_albedo = fc.lerp(Color(1, 1, 1), 0.3)
	env.volumetric_fog_emission = Color(0, 0, 0)
	env.volumetric_fog_anisotropy = 0.72
	env.volumetric_fog_length = 140.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_gi_inject = 0.0
	env.volumetric_fog_ambient_inject = 0.25
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	# The volumetric haze takes over part of the plain fog's job.
	env.fog_density *= 0.8


static var _lut: ImageTexture3D


## Colour grade as a 3D look-up table, made once. Real turf on camera is a
## deeper, slightly blue-leaning green: yellow-greens lose a little
## saturation and move toward green, bright greens come down a touch,
## highlights warm slightly and shadows cool slightly. Skin, sky, sand and
## shirts are nearly untouched (the change is weighted by how green a
## colour is).
static func grade_lut() -> ImageTexture3D:
	if _lut != null:
		return _lut
	const N := 33
	var imgs: Array[Image] = []
	for bz in N:
		var img := Image.create(N, N, false, Image.FORMAT_RGB8)
		for gy in N:
			for rx in N:
				var c := Color(rx / float(N - 1), gy / float(N - 1), bz / float(N - 1))
				img.set_pixel(rx, gy, _grade(c))
		imgs.append(img)
	_lut = ImageTexture3D.new()
	_lut.create(Image.FORMAT_RGB8, N, N, N, false, imgs)
	return _lut


static func _grade(c: Color) -> Color:
	var h := c.h * 360.0
	var s := c.s
	var v := c.v
	# How "foliage green" the colour is: hue 55-150 degrees, with saturation.
	var g := smoothstep(45.0, 70.0, h) * (1.0 - smoothstep(140.0, 165.0, h)) * smoothstep(0.12, 0.35, s)
	h += 11.0 * g * (1.0 - smoothstep(100.0, 135.0, h))   # yellow-green toward green
	s *= 1.0 - 0.1 * g
	v *= 1.0 - 0.2 * g * smoothstep(0.25, 0.75, v)
	var o := Color.from_hsv(fposmod(h, 360.0) / 360.0, clampf(s, 0.0, 1.0), clampf(v, 0.0, 1.0))
	# Split tone: warm light, cool shade, very gently.
	var lum := 0.3 * o.r + 0.59 * o.g + 0.11 * o.b
	var warm := smoothstep(0.55, 1.0, lum) * 0.025
	var cool := (1.0 - smoothstep(0.0, 0.35, lum)) * 0.02
	o.r = clampf(o.r + warm - cool * 0.6, 0.0, 1.0)
	o.b = clampf(o.b - warm * 0.8 + cool, 0.0, 1.0)
	return o


static func _vec(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
