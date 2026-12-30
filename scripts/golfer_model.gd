class_name GolferModel
extends RefCounted
# Loads the golfer model (assets/golfer.glb, built by tools/build_golfer.py)
# and gives it its materials.
#
# The model has one surface per kind of material: Skin, Hair, Eyes, Shirt,
# Trousers, Belt, Shoes, Cap, Glove and Metal. Colours are stored in the mesh as
# vertex colours (painted by the build script). What makes each surface look
# like its material is:
#   * a small tiling "detail" normal map (skin pores, the knit of the polo,
#     the twill of the trousers, leather grain, hair strands), which catches
#     the light as tiny bumps without adding any triangles;
#   * roughness (how blurry the reflections are: skin is a bit shiny, cotton
#     is very matte);
#   * subsurface scattering on skin (light that enters the skin, spreads and
#     comes back out a little redder: it is what stops skin looking like
#     plastic);
#   * a rim / "sheen" term on fabric, the soft bright edge you see on cloth
#     when the light grazes it.
# All the surfaces share one small shader (written below as text) and only
# change its settings.

const MODEL := "res://assets/golfer.glb"
const TEX := "res://assets/golfer/"

# The shader. COLOR is the vertex colour; its alpha channel is used as a
# "shine" value (1 = normal, lower = glossier, e.g. lips and the T-zone).
const SHADER_CODE := """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 20.0;     // how many times the detail repeats per UV unit
uniform float detail_strength = 0.5;   // how deep the tiny bumps look
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform bool use_albedo_tex = false;   // the eyes use a real texture
uniform float roughness_base = 0.6;
uniform float shine_amount = 0.0;      // how much a low vertex alpha lowers roughness
uniform float specular_amount = 0.5;
uniform float metallic_amount = 0.0;
uniform float sss = 0.0;               // subsurface scattering strength
uniform float rim_amount = 0.0;        // fabric sheen at grazing angles
uniform float rim_tint_amount = 0.5;   // 0 = white sheen, 1 = sheen in the cloth's colour
uniform float clearcoat_amount = 0.0;  // a wet/varnished top layer (eyes, shoe leather)
uniform float anisotropy_amount = 0.0; // stretched highlights along hair strands
uniform float ao_floor = 1.0;          // darkens creases: vertex colour brightness below this

uniform float fade = 1.0;
// Round 105: a depth-only nudge toward the camera for the belt and buckle,
// which sit within millimetres of the trousers' waistband and flickered
// against it (see shaders/caddy.gdshader). Not in the sun's shadow pass.
uniform float depth_pull = 0.0;

void vertex() {
	if (depth_pull > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
		vec3 cam = inverse(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
		VERTEX = mix(VERTEX, cam, depth_pull);
	}
}

void fragment() {
	// Round 13: fade the golfer in when he steps up to a new ball, with a
	// screen-space dither so it works in the opaque pass on every renderer.
	if (fade < 0.999) {
		float d = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (d >= fade) {
			discard;
		}
	}
	vec3 c = COLOR.rgb;
	if (use_albedo_tex) {
		c *= texture(albedo_tex, UV).rgb;
	}
	ALBEDO = c;
	NORMAL_MAP = texture(detail_normal, UV * detail_scale).rgb;
	NORMAL_MAP_DEPTH = detail_strength;
	ROUGHNESS = clamp(roughness_base - shine_amount * (1.0 - COLOR.a), 0.04, 1.0);
	SPECULAR = specular_amount;
	METALLIC = metallic_amount;
	if (sss > 0.0) {
		SSS_STRENGTH = sss;
	}
	if (rim_amount > 0.0) {
		RIM = rim_amount;
		RIM_TINT = rim_tint_amount;
	}
	if (clearcoat_amount > 0.0) {
		CLEARCOAT = clearcoat_amount;
		CLEARCOAT_ROUGHNESS = 0.15;
	}
	if (anisotropy_amount > 0.0) {
		ANISOTROPY = anisotropy_amount;
		ANISOTROPY_FLOW = vec2(0.0, 1.0);
	}
}
"""

static var _shader: Shader
static var _shader_2s: Shader


static func instantiate() -> Node3D:
	var scene: PackedScene = load(MODEL)
	var node: Node3D = scene.instantiate()
	var mi := find_mesh(node)
	if mi:
		for s in mi.mesh.get_surface_count():
			var name := ""
			var m := mi.mesh.surface_get_material(s)
			if m:
				name = m.resource_name
			mi.set_surface_override_material(s, material_for(name))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return node


static func find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r := find_mesh(c)
		if r:
			return r
	return null


static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r := find_skeleton(c)
		if r:
			return r
	return null


## The shader, compiled once and shared. Cloth (shirt, trousers, cap) is
## drawn from both sides, so a second copy has back-face culling off.
static func _get_shader(two_sided: bool) -> Shader:
	if not _shader:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
		_shader_2s = Shader.new()
		_shader_2s.code = SHADER_CODE.replace("cull_back", "cull_disabled")
	return _shader_2s if two_sided else _shader


static func _tex(name: String) -> Texture2D:
	return load(TEX + name) as Texture2D


## Settings for each surface. detail_scale is "repeats per UV unit": the body
## UVs cover roughly 1.8 m of body per unit, the trousers' UVs about 20 m,
## and the shoes' UVs are in metres.
const MATTE := {
	"Skin": {"roughness_base": 0.73, "specular_amount": 0.17, "rim_amount": 0.012, "clearcoat_amount": 0.0, "shine_amount": 0.05},
	"Hair": {"roughness_base": 0.77, "specular_amount": 0.17, "rim_amount": 0.018, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Eyes": {"roughness_base": 0.27, "specular_amount": 0.38, "rim_amount": 0.0, "clearcoat_amount": 0.12, "shine_amount": 0.0},
	"Shirt": {"roughness_base": 0.94, "specular_amount": 0.105, "rim_amount": 0.015, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Trousers": {"roughness_base": 0.93, "specular_amount": 0.095, "rim_amount": 0.012, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Cap": {"roughness_base": 0.92, "specular_amount": 0.12, "rim_amount": 0.014, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Shoes": {"roughness_base": 0.8, "specular_amount": 0.15, "rim_amount": 0.0, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Belt": {"roughness_base": 0.76, "specular_amount": 0.16, "rim_amount": 0.0, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Glove": {"roughness_base": 0.84, "specular_amount": 0.14, "rim_amount": 0.01, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Metal": {"roughness_base": 0.52, "specular_amount": 0.36, "rim_amount": 0.0, "clearcoat_amount": 0.0, "shine_amount": 0.0},
}


## Round 105: how far toward the camera (a fraction of the distance) the
## belt and the buckle on it are drawn in depth: 0.25% is 1.2 cm at 5 m,
## enough for a 16-bit depth buffer there, and less than a hand resting on
## the belt stands off it. The buckle a little more, so it stays on top.
const BELT_PULL := 0.0025
const BUCKLE_PULL := 0.0032


static func material_for(name: String) -> ShaderMaterial:
	var two_sided := name in ["Shirt", "Trousers", "Cap"]
	var m := ShaderMaterial.new()
	m.shader = _get_shader(two_sided)
	var p := {}
	match name:
		"Skin":
			# Pores repeat every ~3 cm; skin is slightly glossy, more so on
			# the lips and the T-zone of the face.
			p = {"detail_normal": "skin_n.png", "detail_scale": 60.0, "detail_strength": 0.35,
				"roughness_base": 0.52, "shine_amount": 0.32, "specular_amount": 0.38,
				"sss": 0.32, "rim_amount": 0.08, "rim_tint_amount": 0.7}
		"Hair":
			p = {"detail_normal": "hair_n.png", "detail_scale": 70.0, "detail_strength": 0.8,
				"roughness_base": 0.45, "specular_amount": 0.45, "anisotropy_amount": 0.5,
				"rim_amount": 0.15, "rim_tint_amount": 0.6}
		"Eyes":
			p = {"detail_normal": "skin_n.png", "detail_scale": 1.0, "detail_strength": 0.0,
				"use_albedo_tex": true, "albedo_tex": "eye.png",
				"roughness_base": 0.06, "specular_amount": 0.6, "clearcoat_amount": 1.0}
		"Shirt":
			# Pique knit cells about 1.5 mm across; cotton is very matte with a
			# soft sheen at grazing angles.
			p = {"detail_normal": "pique_n.png", "detail_scale": 75.0, "detail_strength": 0.7,
				"roughness_base": 0.88, "specular_amount": 0.3,
				"rim_amount": 0.32, "rim_tint_amount": 0.75}
		"Trousers":
			p = {"detail_normal": "twill_n.png", "detail_scale": 900.0, "detail_strength": 0.55,
				"roughness_base": 0.84, "specular_amount": 0.3,
				"rim_amount": 0.22, "rim_tint_amount": 0.8}
		"Shoes":
			# Leather grain every ~4 cm, with a light clear finish.
			p = {"detail_normal": "leather_n.png", "detail_scale": 25.0, "detail_strength": 0.4,
				"roughness_base": 0.42, "specular_amount": 0.5, "clearcoat_amount": 0.25}
		"Belt":
			p = {"detail_normal": "leather_n.png", "detail_scale": 12.0, "detail_strength": 0.5,
				"roughness_base": 0.45, "specular_amount": 0.45, "clearcoat_amount": 0.2,
				"depth_pull": BELT_PULL}
		"Cap":
			p = {"detail_normal": "twill_n.png", "detail_scale": 110.0, "detail_strength": 0.5,
				"roughness_base": 0.85, "specular_amount": 0.3,
				"rim_amount": 0.25, "rim_tint_amount": 0.8}
		"Glove":
			p = {"detail_normal": "leather_n.png", "detail_scale": 140.0, "detail_strength": 0.45,
				"roughness_base": 0.6, "specular_amount": 0.4, "rim_amount": 0.1}
		"Metal":
			p = {"detail_normal": "leather_n.png", "detail_scale": 1.0, "detail_strength": 0.0,
				"roughness_base": 0.32, "specular_amount": 0.5, "metallic_amount": 0.85,
				"depth_pull": BUCKLE_PULL}
		_:
			p = {"detail_normal": "twill_n.png", "detail_strength": 0.0, "roughness_base": 0.8}
	# Round 16: Astra's matte finishes (notes/ART_NOTES.md, "Matte
	# finishes"): less gloss, softer rims. A zero for a setting the surface
	# didn't use is left out, so it keeps its default.
	var matte: Dictionary = MATTE.get(name, {})
	for k in matte:
		if float(matte[k]) == 0.0 and not p.has(k):
			continue
		p[k] = matte[k]
	for k in p:
		var v: Variant = p[k]
		if v is String:
			v = _tex(v)
		m.set_shader_parameter(k, v)
	return m
