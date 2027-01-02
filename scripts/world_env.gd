class_name WorldEnv
extends Node3D
## Sun, sky, fog and colour grading for a course theme.
## Kept matte and natural: filmic (ACES) tone mapping, soft shadows,
## a little ambient occlusion and a light haze that pushes the
## distance back.
## The time of day ("light") changes the sun, sky and haze:
## 0 Midday (the course's own look), 1 Morning, 2 Golden hour.
## The moving parts of the sky (drifting clouds, dust in the sunlight,
## sun on the water) are in atmosphere.gd, which this adds as a child.

const LIGHTS := ["Midday", "Morning", "Golden hour"]
## Round 98: the weather. Clear is the course's own sky, exactly as before
## (the default). The menu adds Random, picked when the round starts.
const WEATHERS := ["Clear", "Scattered cloud", "Overcast", "Light rain"]
const WEATHER_CHOICES := ["Clear", "Scattered cloud", "Overcast", "Light rain", "Random"]
const RANDOM_WEATHER := 4
## How often Random picks each weather (fair days most often).
const WEATHER_ODDS := [0.4, 0.3, 0.18, 0.12]
## Round 98: what a wet course does to the ball (light rain only): the
## greens roll a little slower (about a foot on the stimpmeter) and the
## fairways are softer (less bounce and run). Small, as in real light rain.
const WEATHER_GREEN := [1.0, 1.0, 1.0, 0.92]
const WEATHER_FIRM := [1.0, 1.0, 1.0, 0.8]

var sun: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ShaderMaterial
var atmosphere: Atmosphere
var light := 0
var weather := 0              # round 98: WEATHERS
## Round 98: true while the last sky made is light rain (the course life
## then leaves the sprinklers off).
static var raining := false
var quality := 1
## Round 91: the photographic look of High (1) and Ultra (2) on the full
## renderer; 0 on Balanced and in laptop mode, which keep their look.
var photo := 0
## The theme after the time of day was applied.
var lit: Dictionary
## Round 101: 1 in light rain on High and Ultra (the photographic look),
## else 0: see the global shader parameter weather_rain_fx.
var rain_fx := 0.0


static func create(theme: Dictionary, quality: int, p_light: int = 0, p_weather: int = 0) -> WorldEnv:
	var w := WorldEnv.new()
	w.name = "WorldEnv"
	w.light = clampi(p_light, 0, LIGHTS.size() - 1)
	w.weather = clampi(p_weather, 0, WEATHERS.size() - 1)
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
	t["ambient"] = 1.06
	t["haze"] = 0.0
	t["gradient_pow"] = 0.60
	t["mid"] = Color(0.8, 0.8, 0.7)
	t["mid_amount"] = 0.0
	# Round 78: a camera opens up for the lower light of morning and
	# evening (the land is exposed, not the sky).
	t["exposure"] = 1.0
	match p_light:
		0:
			# Round 119: a richer midday: the sun a shade warmer (late-morning
			# gold rather than white), and a soft warm band low in the sky
			# under a slightly deeper blue overhead. Values only.
			t["sun_col"] = sun_col.lerp(Color(1.0, 0.88, 0.72), LUX["sun_warm"])
			t["horizon"] = hz.lerp(Color(0.98, 0.92, 0.84), LUX["horizon_warm"])
			t["zenith"] = zn.lerp(Color(0.12, 0.32, 0.72), LUX["zenith_deep"])
		1:
			# Morning: lower, fresher sun from the other side, pale sky and
			# a little mist lying in the low ground.
			t["sun_elev"] = minf(float(theme["sun_elev"]), 24.0)
			t["sun_az"] = float(theme["sun_az"]) - 95.0
			t["sun_col"] = sun_col.lerp(Color(1.0, 0.88, 0.74), 0.8)
			t["sun_energy"] = float(theme["sun_energy"]) * 0.9
			t["horizon"] = hz.lerp(Color(0.90, 0.88, 0.86), 0.4)
			t["zenith"] = zn.lerp(Color(0.38, 0.56, 0.84), 0.3)
			t["fog"] = fog.lerp(Color(0.92, 0.90, 0.88), 0.45)
			# Round 78: the mist was a white wall over the far half of the
			# course on Balanced; a lighter haze still lies in the distance.
			t["fog_density"] = float(theme["fog_density"]) * 1.25
			t["clouds"] = float(theme["clouds"]) * 0.85
			t["cloud_tint"] = Color(1.0, 0.93, 0.86)
			t["cloud_shade"] = Color(0.66, 0.66, 0.72)
			t["glow_col"] = Color(1.0, 0.62, 0.35)
			t["glow"] = 0.18
			t["ambient"] = 0.9
			t["haze"] = 1.0
			t["exposure"] = 1.1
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
			# Round 78: the low sun lights the ground weakly, so the whole open
			# sky fills the shade: shade stays open (it was near-black green)
			# and the land is exposed brighter, as in an evening photo.
			t["ambient"] = 1.7
			t["haze"] = 1.0
			t["exposure"] = 1.3
	# Scale once for the sun, cloud and water materials together.
	t["sun_energy"] = float(t["sun_energy"]) * 0.87
	return t


## Round 98: the sun, sky, haze and cloud for the weather, on top of the
## time of day. Clear returns the theme untouched. Every change is a value
## of something that is drawn anyway (no new pass, light or texture), so
## the grey days cost Balanced nothing.
## Extra keys: "overcast" (0..1, the sky's cloud deck), "wet" (0..1, the
## ground), "shadow_opacity", "shadow_soft" (how much softer), "cloud_ground"
## (the cloud shadows drifting over the ground), "grey" (colour grade, 0..1).
static func theme_for_weather(theme: Dictionary, p_weather: int) -> Dictionary:
	var t := theme
	if p_weather <= 0:
		return t
	t = theme.duplicate()
	t["overcast"] = 0.0
	t["wet"] = 0.0
	t["shadow_opacity"] = 1.0
	t["shadow_soft"] = 1.0
	t["grey"] = 0.0
	var clouds := float(theme["clouds"])
	if p_weather == 1:
		# Scattered cloud: big fair-weather clouds over a lot of the sky,
		# their shadows sailing over the course; a little more sky light.
		t["clouds"] = clampf(clouds + 0.14, 0.5, 0.58)
		t["cloud_ground"] = 0.7
		t["ambient"] = float(theme["ambient"]) * 1.05
		return t
	var rain := p_weather == 3
	# Overcast (and light rain under it): the sun is behind a grey deck, so
	# its light is weak and spread (soft, faint shadows); most of the light
	# comes from the whole bright sky instead, cool and even; less contrast,
	# less colour, and the distance greys out sooner.
	var sun_col: Color = theme["sun_col"]
	var grey := Color(0.80, 0.84, 0.90) if not rain else Color(0.74, 0.78, 0.84)
	var hz: Color = theme["horizon"]
	var zn: Color = theme["zenith"]
	var fog: Color = theme["fog"]
	t["overcast"] = 1.0
	t["sun_col"] = sun_col.lerp(Color(0.9, 0.92, 0.96), 0.7)
	t["sun_energy"] = float(theme["sun_energy"]) * (0.34 if not rain else 0.24)
	t["ambient"] = float(theme["ambient"]) * (1.45 if not rain else 1.38)
	t["horizon"] = hz.lerp(grey, 0.85)
	t["zenith"] = zn.lerp(grey * 0.78, 0.9)
	t["fog"] = fog.lerp(grey * (1.0 if not rain else 0.92), 0.75)
	t["fog_density"] = float(theme["fog_density"]) * (1.9 if not rain else 2.7)
	# The cloud deck's colours (sky shader) and the darker rolls drifting
	# under it (the cloud dome): grey, a little brighter overhead.
	t["clouds"] = 0.58 if not rain else 0.66
	t["cloud_tint"] = (Color(0.86, 0.88, 0.91) if not rain else Color(0.72, 0.75, 0.79))
	t["cloud_shade"] = (Color(0.58, 0.61, 0.66) if not rain else Color(0.46, 0.49, 0.54))
	t["glow"] = float(theme.get("glow", 0.0)) * 0.15
	t["mid_amount"] = 0.0
	t["haze"] = 0.0
	# Overcast photographs are exposed up (the land, not the bright sky).
	t["exposure"] = float(theme.get("exposure", 1.0)) * (1.12 if not rain else 1.16)
	t["shadow_opacity"] = 0.42 if not rain else 0.3
	t["shadow_soft"] = 2.6
	# Under a deck there are no sharp cloud shadows on the ground, only a
	# faint drifting unevenness in the light.
	t["cloud_ground"] = 0.14
	t["grey"] = 1.0 if not rain else 1.2
	t["wet"] = 1.0 if rain else 0.0
	return t


## True when the full Ultra look is on (bounce light and volumetric haze);
## the colour choices for Balanced and High apply otherwise.
static func ultra_look(p_quality: int) -> bool:
	return p_quality >= 2 and not Perf.laptop and RenderingServer.get_current_rendering_method() == "forward_plus"


## Round 70: the ground shader's colour shift for the first cut and the
## rough (round 78: on every level, Ultra included).
const TURF_DYE := {"fringe": Vector3(0.66, 0.72, 0.94), "rough": Vector3(0.78, 0.74, 0.92)}
## Round 93: the lighter renderer's rough (Balanced, laptop mode) a little
## darker and less acid yellow-lime in the sun.
const TURF_DYE_LITE := {"fringe": Vector3(0.66, 0.72, 0.94), "rough": Vector3(0.745, 0.71, 0.95)}


## The ground dye for the renderer in use.
static func turf_dye() -> Dictionary:
	return TURF_DYE_LITE if RenderingServer.get_current_rendering_method() == "gl_compatibility" else TURF_DYE


## Unit vector pointing toward the sun.
func sun_dir() -> Vector3:
	return sun.global_transform.basis.z.normalized() if sun.is_inside_tree() else sun.transform.basis.z.normalized()


func _build(theme: Dictionary, p_quality: int) -> void:
	Textures.ensure()
	quality = p_quality
	photo = photo_level(quality)
	lit = theme_for_weather(theme_for_light(theme, light), weather)
	var t := lit
	# Round 98: the wet ground (terrain, grass and path shaders); 0 unless
	# it is raining.
	RenderingServer.global_shader_parameter_set("weather_wet", float(t.get("wet", 0.0)))
	raining = weather == 3
	# Round 101: the photographic rain details of High and Ultra (puddles,
	# glossier greens, drops landing near the camera, rings on the water);
	# 0 on Balanced and in laptop mode, which skips every branch reading it.
	rain_fx = float(t.get("wet", 0.0)) if photo > 0 else 0.0
	RenderingServer.global_shader_parameter_set("weather_rain_fx", rain_fx)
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
	var gp := float(t["gradient_pow"])
	if light == 0 and not ultra_look(quality):
		# Round 70: a clear midday sky turns deep blue a short way above the
		# pale band on the horizon; the slower blend left the whole upper
		# sky a washed-out blue on Balanced and High.
		gp = 0.45
	sky_mat.set_shader_parameter("gradient_pow", gp)
	sky_mat.set_shader_parameter("mid_col", t["mid"])
	sky_mat.set_shader_parameter("mid_amount", float(t["mid_amount"]))
	# Round 25 (art notes): the skyline kind comes from the course, not from
	# its grass colour: dry ranges, alpine peaks, open sea or parkland hills.
	var kind: String = t.get("kind", "")
	var ck := Vector3.ZERO
	if kind == "desert":
		ck = Vector3(1, 0, 0)
	elif kind == "coastal":
		ck = Vector3(0, 0, 1)
	elif t.get("peaks", false):
		ck = Vector3(0, 1, 0)
	sky_mat.set_shader_parameter("course_kind", ck)
	sky_mat.set_shader_parameter("photo", photo)
	if weather > 0:
		sky_mat.set_shader_parameter("overcast", float(t["overcast"]))
	if weather >= 2 and photo > 0:
		# Round 101: High and Ultra's photographic deck (sky.gdshader).
		sky_mat.set_shader_parameter("deck_photo", weather - 1)
	if photo == 0:
		# Round 93 (Balanced, laptop mode): the sky you see deepens about 90
		# degrees from the sun (High and Ultra's photo_sky does this its own way).
		sky_mat.set_shader_parameter("sun_angle_k", BALANCED_SKY_ANGLE)

	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if quality >= 2 else Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# A diffuse fill keeps faces and shaded façades readable under the eaves.
	env.ambient_light_color = Color(0.72, 0.76, 0.81).lerp(t["sun_col"], LUX["fill_warm"])
	env.ambient_light_sky_contribution = 0.76
	env.ambient_light_energy = float(t["ambient"])
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96 * float(t["exposure"])
	env.tonemap_white = 6.0
	# Ambient occlusion darkens creases and contact points (golfer's feet,
	# under trees). Ultra adds indirect light bounce (SSIL): green light
	# bouncing off the turf onto the golfer and tree trunks.
	var full := not Perf.laptop and RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_enabled = full and quality >= 1
	# Round 75: where SSAO is off, GroundAO (ground_ao.gd) paints soft
	# contact shade into the ground and grass shaders instead.
	env.ssao_radius = 0.74
	env.ssao_intensity = 1.32
	env.ssao_power = 1.4
	env.ssao_detail = 0.6
	env.ssil_enabled = full and quality >= 2
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.7
	env.ssil_sharpness = 0.98
	if not env.ssil_enabled:
		# Round 65: without the bounce light (SSIL, Ultra only), shade was lit
		# almost only by the blue sky, so grass in a tree's or a person's
		# shadow read blue-teal. Real shade on turf also gets the green light
		# bouncing off the grass round it: less of the sky's colour, a
		# green-warm fill in its place, a touch more of it to keep the shade
		# as open as before.
		env.ambient_light_color = Color(0.70, 0.76, 0.62).lerp(t["sun_col"], LUX["fill_warm"])
		env.ambient_light_sky_contribution = 0.5
		env.ambient_light_energy *= 1.12

	env.glow_enabled = true
	env.glow_intensity = 0.13
	env.glow_strength = 0.9
	env.glow_bloom = 0.0  # Only HDR highlights bleed, keeping matte surfaces clear.
	env.glow_hdr_threshold = 1.18
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	var fc: Color = t["fog"]
	env.fog_light_color = fc
	env.fog_light_energy = 0.87
	env.fog_sun_scatter = 0.25
	env.fog_density = float(t["fog_density"]) * 0.84
	# Aerial perspective: far hills and tree lines take on the sky colour,
	# which is what makes distance read as distance.
	env.fog_aerial_perspective = 0.8
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.91
	env.adjustment_contrast = 1.025
	if not ultra_look(quality):
		# Round 70: with the rough no longer pushed teal (TURF_DYE), the
		# overall colour no longer needs damping that hard: the sky
		# overhead keeps a clear blue instead of going grey.
		env.adjustment_saturation = 0.96
	if light == 2:
		env.adjustment_saturation = 1.01
		env.glow_intensity = 0.18
	if photo == 0 and not ultra_look(quality):
		_balanced_grade(t)
	_build_haze(t)
	if quality >= 2 and not Perf.laptop:
		_ultra_grade()
	if photo > 0:
		_photo_grade()
	_lux_grade()
	if weather >= 2:
		# Round 98: a grey day reads flatter and less colourful.
		var g := float(t["grey"])
		env.adjustment_saturation *= 1.0 - 0.11 * g
		env.glow_intensity *= 1.0 - 0.4 * minf(g, 1.0)
		# No bright glow round a sun you can't see.
		env.fog_sun_scatter *= 0.3
		if not ultra_look(quality):
			# The fill under a grey sky is neutral-cool, not the green-warm
			# bounce of a sunny day (most of the light is the sky now).
			env.ambient_light_color = Color(0.72, 0.76, 0.78)
			env.ambient_light_sky_contribution = 0.62
		if photo > 0:
			_photo_weather(t)
	if photo >= 2:
		_ultra_extras()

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
	sun.shadow_blur = 1.65
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 0.84
	sun.light_angular_distance = 0.53 if full else 0.0
	if weather >= 2:
		# Round 98: the light comes through a cloud deck: soft, faint shadows
		# (only the shadow filter's reach and its strength change, not its
		# number of samples, so this costs nothing).
		sun.shadow_opacity = float(t["shadow_opacity"])
		sun.shadow_blur = 1.65 * float(t["shadow_soft"])
		if full:
			sun.light_angular_distance = 0.53 * float(t["shadow_soft"])
		if photo > 0:
			# Round 101 (High, Ultra): under a real deck the sun barely casts a
			# shadow at all; the ambient occlusion shapes things instead.
			sun.shadow_opacity = PHOTO_SHADOW[weather]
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
	if quality < 2 or Perf.laptop or RenderingServer.get_current_rendering_method() != "forward_plus":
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


## Round 29: Ultra's lighting pass. The other levels keep their look.
## A firmer filmic curve and a little more colour give the turf, shadows
## and sky some depth; the distance haze is thinned (Ultra already has the
## volumetric light in the air, so the plain fog was doubling up and
## washing the far hills out); a touch less flat fill light lets the sun
## shape the golfer, trees and slopes.
func _ultra_grade() -> void:
	env.adjustment_contrast = ULTRA["contrast"]
	env.adjustment_saturation = maxf(env.adjustment_saturation, ULTRA["saturation"])
	env.fog_density *= ULTRA["fog"]
	env.volumetric_fog_density *= ULTRA["vol_fog"]
	env.fog_aerial_perspective = ULTRA["aerial"]
	env.ambient_light_energy *= ULTRA["ambient"]
	env.sky.radiance_size = Sky.RADIANCE_SIZE_512


## Round 93: Balanced and laptop mode (the lighter renderer). Only values
## of passes that already run: the tone mapping pass's saturation and the
## ambient fill's colour. Golden hour: less saturation (the low orange sun
## on the yellow-green rough clipped to a game-like acid yellow) and a
## cooler fill in the shade (same strength), so lit turf glows warm against
## cooler shadows as in an evening photo. (This renderer applies the
## contrast before tone mapping, so raising it crushed the shade: left as
## it was.)
func _balanced_grade(t: Dictionary) -> void:
	if light == 2:
		env.adjustment_saturation = 0.95
		env.ambient_light_color = Color(0.64, 0.70, 0.70).lerp(t["sun_col"], 0.12)


## Round 119: the premium grade, on every setting (the tone mapping pass's
## own saturation and contrast, and the glow that already runs; no new pass
## or light). A little more colour and snap, highlights that bloom a touch
## more softly (the threshold is unchanged, so matte cloth such as the
## caddie's bib and belt doesn't start to glow), the exposure a hair down so
## the richer colour doesn't push the bright turf toward white.
const LUX := {"sun_warm": 0.22, "horizon_warm": 0.14, "zenith_deep": 0.12, "fill_warm": 0.24,
	"saturation": 1.06, "contrast": 1.02, "glow": 1.15, "exposure": 0.98}


func _lux_grade() -> void:
	env.adjustment_saturation *= LUX["saturation"]
	env.adjustment_contrast *= LUX["contrast"]
	env.glow_intensity *= LUX["glow"]
	env.tonemap_exposure *= LUX["exposure"]


## Round 93: Balanced's sky term (gain with the angle to the sun, darkening).
const BALANCED_SKY_ANGLE := Vector2(0.26, 0.18)


const ULTRA := {"contrast": 1.03, "saturation": 0.97, "fog": 0.6, "vol_fog": 0.45, "aerial": 0.62, "ambient": 0.88}


## Round 91: 1 (High) or 2 (Ultra) when the photographic look is on, which
## needs the full renderer; 0 on Balanced and in laptop mode.
static func photo_level(p_quality: int) -> int:
	if p_quality < 1 or Perf.laptop or RenderingServer.get_current_rendering_method() != "forward_plus":
		return 0
	return mini(p_quality, 2)


## Round 91: High and Ultra grade the picture like a photo, for each time of
## day, with a small colour lookup table applied in the existing tone
## mapping pass (no extra pass): see _grade.
func _photo_grade() -> void:
	env.adjustment_color_correction = grade_lut(light, GREY_KEY[weather])
	# A wider, fainter bloom round the sun and its glints, as a camera lens
	# spreads very bright light (one more of the glow's small downsampled
	# levels, 1/32 of the screen; no new full-screen pass).
	env.set_glow_level(4, 0.3)


static var _luts := {}
const LUT_N := 32
## Round 101: which grade each weather takes: 0 the time of day's own (clear
## and scattered cloud, exactly as before), 1 overcast, 2 light rain.
const GREY_KEY := [0, 0, 1, 2]


## The lookup table for a time of day and a grey day (made once, then
## shared). p_grey 0 is the table of round 91, unchanged.
static func grade_lut(p_light: int, p_grey: int = 0) -> ImageTexture3D:
	var key := p_light + 10 * p_grey
	if _luts.has(key):
		return _luts[key]
	var n := LUT_N
	var imgs: Array[Image] = []
	var data := PackedByteArray()
	data.resize(n * n * 3)
	for b in n:
		var i := 0
		for g in n:
			for r in n:
				# The tone mapping pass reads the table at the colour itself, so
				# each texel holds the grade of the colour at its centre.
				var c := _grade(Color((r + 0.5) / n, (g + 0.5) / n, (b + 0.5) / n), p_light)
				if p_grey > 0:
					c = _grade_grey(c, p_grey)
				data[i] = clampi(roundi(c.r * 255.0), 0, 255)
				data[i + 1] = clampi(roundi(c.g * 255.0), 0, 255)
				data[i + 2] = clampi(roundi(c.b * 255.0), 0, 255)
				i += 3
		imgs.append(Image.create_from_data(n, n, false, Image.FORMAT_RGB8, data))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, n, n, n, false, imgs)
	_luts[key] = tex
	return tex


## The grade, on display (sRGB) colours. A camera and its film don't see
## colour the way a game renderer does:
## * vivid pure greens (lit turf) turn a little toward yellow-olive and
##   lose some of their excess saturation, as real grass photographs;
## * shadows and highlights take slightly different tints (split toning):
##   midday nearly neutral, a cool morning with pale warm highlights,
##   golden hour warm highlights over cooler shade;
## * the deepest shadows open a touch (lens flare and air in a photo).
static func _grade(c: Color, p_light: int) -> Color:
	var shadow_t: Vector3 = [Vector3(0.985, 1.0, 1.02), Vector3(0.965, 0.995, 1.045), Vector3(0.95, 0.985, 1.04)][p_light]
	var high_t: Vector3 = [Vector3(1.015, 1.0, 0.98), Vector3(1.025, 1.0, 0.975), Vector3(1.05, 1.0, 0.92)][p_light]
	var lift: float = [0.008, 0.016, 0.012][p_light]
	var green_turn: float = [0.012, 0.008, 0.018][p_light]
	var green_sat: float = [0.9, 0.92, 0.94][p_light]
	var h := c.h
	var s := c.s
	var v := c.v
	# Greens: hue about 0.2-0.45 (yellow-green to green).
	var gw := smoothstep(0.17, 0.25, h) * (1.0 - smoothstep(0.42, 0.5, h)) * smoothstep(0.25, 0.6, s)
	if gw > 0.0:
		h -= green_turn * gw
		s *= lerpf(1.0, green_sat, gw)
		c = Color.from_hsv(h, s, v)
	var luma := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	var hw := smoothstep(0.35, 0.95, luma)
	var sw := 1.0 - smoothstep(0.05, 0.5, luma)
	var tint := Vector3.ONE.lerp(shadow_t, sw).lerp(high_t, hw)
	var o := Vector3(c.r * tint.x, c.g * tint.y, c.b * tint.z)
	o = o * (1.0 - lift) + Vector3.ONE * lift
	return Color(clampf(o.x, 0.0, 1.0), clampf(o.y, 0.0, 1.0), clampf(o.z, 0.0, 1.0))


## Round 101: the grade of a grey day (High, Ultra), on top of the time of
## day's. Under a cloud deck a camera sees flat, slightly cool light:
## * the warm tint the clear-day grade gives the highlights is taken back
##   out, and the highlights lean a touch cool-neutral instead;
## * lower contrast: the tone curve is flattened round the middle (lifted
##   shade, the brightest tones held back a little), as damp air and the
##   even light from the whole sky do;
## * greens lose more of their saturation and turn a little olive (wet
##   turf under grey light photographs darker and duller, not vivid);
## * light rain goes a little further than overcast in all of these.
## (Applied in the same lookup table, so it costs nothing extra.)
static func _grade_grey(c: Color, p_grey: int) -> Color:
	var k := 1.0 if p_grey == 1 else 1.25
	var h := c.h
	var s := c.s
	var v := c.v
	var gw := smoothstep(0.15, 0.24, h) * (1.0 - smoothstep(0.47, 0.55, h)) * smoothstep(0.15, 0.5, s)
	if gw > 0.0:
		# (Blue-green turf, which the cool sky light pushes it toward, is
		# turned back the most.)
		h -= (0.012 + 0.02 * smoothstep(0.36, 0.46, h)) * k * gw
		s *= 1.0 - 0.09 * k * gw
	# Everything a little less saturated still (less than the greens).
	s *= 1.0 - 0.04 * k
	c = Color.from_hsv(h, s, v)
	var luma := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	var hw := smoothstep(0.35, 0.95, luma)
	var sw := 1.0 - smoothstep(0.05, 0.5, luma)
	# Cool-neutral highlights (undoing the clear-day warmth), cool shade.
	var tint := Vector3.ONE.lerp(Vector3(0.992, 1.0, 1.012), hw).lerp(Vector3(0.99, 1.0, 1.012), sw * k)
	var o := Vector3(c.r * tint.x, c.g * tint.y, c.b * tint.z)
	# Flatter: pull every tone a share of the way toward a mid grey, more
	# in the deep shade (lift) than at the top (a soft shoulder).
	var flat := 0.05 * k
	var mid := Vector3.ONE * 0.46
	o = o.lerp(mid, flat * (0.6 + 0.4 * sw))
	return Color(clampf(o.x, 0.0, 1.0), clampf(o.y, 0.0, 1.0), clampf(o.z, 0.0, 1.0))


## Round 101: the sun's shadow strength on High and Ultra for each weather
## (only overcast and light rain read it).
const PHOTO_SHADOW := [1.0, 1.0, 0.3, 0.2]


## Round 101: High and Ultra under a grey sky (overcast and light rain).
## Only values of passes that already run on these levels (no new pass,
## light, texture or sample count):
## * fainter sun shadows (the light comes from the whole sky: set with the
##   sun in _build); ambient occlusion carries the shape instead, a little
##   stronger and wider;
## * a touch less fill-light energy, so the picture keeps some depth;
## * Ultra: the volumetric haze turns from sunbeams into a grey mist lit
##   by the sky (little forward scattering, more sky light in it, denser
##   in the rain); High: a little more of the plain distance haze.
func _photo_weather(t: Dictionary) -> void:
	var rain := weather == 3
	env.ssao_intensity = 1.32 * (1.25 if not rain else 1.3)
	env.ssao_radius = 0.74 * 1.15
	env.ambient_light_energy *= 0.96
	if env.volumetric_fog_enabled:
		env.volumetric_fog_anisotropy = 0.25
		env.volumetric_fog_ambient_inject = 0.7
		env.volumetric_fog_density *= 1.5 if not rain else 2.3
		var fc: Color = t["fog"]
		env.volumetric_fog_albedo = fc.lerp(Color(1, 1, 1), 0.15)
	else:
		env.fog_density *= 1.08 if not rain else 1.15


## Round 116: Ultra on a gaming card only (High and the rest keep theirs).
## Morning and golden hour in fair weather: the sunbeams in the haze a
## little stronger, more forward-scattered (they show most looking toward
## the low sun, through the trees) and reaching further, with the plain
## distance fog thinned by about as much so the far hills keep the same
## depth. game.gd gives the haze a finer grid on Ultra, so the beams keep
## clean edges.
func _ultra_extras() -> void:
	if light > 0 and weather < 2 and env.volumetric_fog_enabled:
		env.volumetric_fog_density *= ULTRA_SHAFTS["density"]
		env.volumetric_fog_anisotropy = ULTRA_SHAFTS["anisotropy"]
		env.volumetric_fog_length = ULTRA_SHAFTS["length"]
		env.fog_density *= ULTRA_SHAFTS["fog"]


const ULTRA_SHAFTS := {"density": 1.5, "anisotropy": 0.8, "length": 200.0, "fog": 0.9}


static func _vec(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
