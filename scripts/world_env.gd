class_name WorldEnv
extends Node3D
## Sun, sky, fog and colour grading for a course theme.
## Kept matte and natural: filmic (AgX) tone mapping, soft shadows,
## a little ambient occlusion and a light haze that pushes the
## distance back.

var sun: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ShaderMaterial


static func create(theme: Dictionary, quality: int) -> WorldEnv:
	var w := WorldEnv.new()
	w.name = "WorldEnv"
	w._build(theme, quality)
	return w


func _build(theme: Dictionary, quality: int) -> void:
	Textures.ensure()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var z: Color = theme["zenith"]
	var h: Color = theme["horizon"]
	sky_mat.set_shader_parameter("zenith_col", z)
	sky_mat.set_shader_parameter("horizon_col", h)
	var gr: Color = theme["rough"]
	sky_mat.set_shader_parameter("ground_col", gr.darkened(0.2))
	sky_mat.set_shader_parameter("cloud_cover", float(theme["clouds"]))
	sky_mat.set_shader_parameter("cloud_noise", Textures.cloud_tex)

	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if quality >= 2 else Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.9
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
	var fc: Color = theme["fog"]
	env.fog_light_color = fc
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.25
	env.fog_density = float(theme["fog_density"])
	# Aerial perspective: far hills and tree lines take on the sky colour,
	# which is what makes distance read as distance.
	env.fog_aerial_perspective = 0.8
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.98
	env.adjustment_contrast = 1.08

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.light_color = theme["sun_col"]
	sun.light_energy = float(theme["sun_energy"])
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = [160.0, 260.0, 340.0][clampi(quality, 0, 2)]
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.2
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.5
	var el := deg_to_rad(float(theme["sun_elev"]))
	var az := deg_to_rad(float(theme["sun_az"]))
	sun.rotation = Vector3(-el, az, 0.0)
	add_child(sun)
