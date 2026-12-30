// The caddie: the golfer's model and surfaces (see scripts/golfer_model.gd)
// with the same lighting settings, recoloured so he reads as a caddie.
// It takes the same settings as the golfer's shader (detail normal map,
// roughness, sheen...) plus a colour override:
//   tint_mix 0 = the model's own colour, 1 = `tint` (keeps a little of the
//   original shading), and on the shirt the "bib": a sleeveless white vest
//   over the chest and back (found from the vertex position, so it follows
//   the body), with a coloured trim at its edges.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 20.0;
uniform float detail_strength = 0.5;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform bool use_albedo_tex = false;
uniform float roughness_base = 0.6;
uniform float shine_amount = 0.0;
uniform float specular_amount = 0.5;
uniform float metallic_amount = 0.0;
uniform float sss = 0.0;
uniform float rim_amount = 0.0;
uniform float rim_tint_amount = 0.5;
uniform float clearcoat_amount = 0.0;
uniform float anisotropy_amount = 0.0;

uniform vec3 tint : source_color = vec3(1.0);
uniform float tint_mix = 0.0;
uniform vec3 color_mul = vec3(1.0);   // multiplies the model's own colour (skin tone, hair)
uniform bool bib = false;
uniform vec3 bib_col : source_color = vec3(0.93, 0.93, 0.9);
uniform vec3 trim_col : source_color = vec3(0.1, 0.4, 0.22);
uniform float bib_half_width = 0.155;   // metres either side of the spine
uniform float bib_bottom = 0.93;        // metres above the feet

// Round 105: the belt and buckle sit within a few millimetres of the
// trousers' waistband (some of the waistband even pokes through the belt),
// so the two took turns being drawn from frame to frame: the light trousers
// flashing through the dark belt, worst far away and on laptop GPUs with
// less depth precision. depth_pull moves the surface a fraction of the way
// toward the camera along its own line of sight: exactly the same place on
// screen, only nearer in depth, so it always wins. (Not in the sun's
// orthographic shadow pass, where that would shift it.)
uniform float depth_pull = 0.0;

varying vec3 v_model;

#ifdef FACE_HQ
// Round 107: High and Ultra faces (GolferModel.hq_code defines FACE_HQ).
#include "res://shaders/face_hq.gdshaderinc"
#define FACE_ALBEDO_MUL color_mul
#endif

void vertex() {
	v_model = VERTEX;
#ifdef FACE_HQ
	v_brim = face_brim((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
#endif
	if (depth_pull > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
		vec3 cam = inverse(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
		VERTEX = mix(VERTEX, cam, depth_pull);
	}
}

void fragment() {
	vec3 c = COLOR.rgb * color_mul;
	if (use_albedo_tex) {
		c *= texture(albedo_tex, UV).rgb;
	}
	float lum = dot(COLOR.rgb, vec3(0.3, 0.55, 0.15));
	vec3 t = tint * mix(0.85, 1.05, smoothstep(0.02, 0.5, lum));
	c = mix(c, t, tint_mix);
	float rough_add = 0.0;
	if (bib) {
		float ax = abs(v_model.x);
		float in_bib = (1.0 - smoothstep(bib_half_width - 0.004, bib_half_width + 0.004, ax)) * smoothstep(bib_bottom - 0.004, bib_bottom + 0.004, v_model.y);
		float trim = in_bib * (smoothstep(bib_half_width - 0.022, bib_half_width - 0.016, ax) + 1.0 - smoothstep(bib_bottom + 0.016, bib_bottom + 0.022, v_model.y));
		// Contrasting binding with an inset narrow tape on the bib.
		float inset = 1.0 - smoothstep(0.001, 0.0035, abs(ax - (bib_half_width - 0.029)));
		vec3 cotton = bib_col * mix(0.59, 0.78, smoothstep(0.0, 0.34, lum));
		c = mix(c, mix(cotton, trim_col, inset * 0.72), in_bib);
		c = mix(c, trim_col, clamp(trim, 0.0, 1.0));
		rough_add = 0.045 * in_bib;
	}
	ALBEDO = c * (use_albedo_tex ? 1.0 : 0.90);
	NORMAL_MAP = texture(detail_normal, UV * detail_scale).rgb;
	NORMAL_MAP_DEPTH = detail_strength;
	ROUGHNESS = clamp(roughness_base + rough_add - shine_amount * (1.0 - COLOR.a), use_albedo_tex ? 0.26 : 0.7, 1.0);
	SPECULAR = min(specular_amount, use_albedo_tex ? 0.36 : 0.18);
	METALLIC = metallic_amount;
	if (sss > 0.0) {
		SSS_STRENGTH = sss;
	}
	if (rim_amount > 0.0) {
		RIM = min(rim_amount, 0.026);
		RIM_TINT = rim_tint_amount;
	}
	if (clearcoat_amount > 0.0) {
		CLEARCOAT = use_albedo_tex ? 0.12 : 0.0;
		CLEARCOAT_ROUGHNESS = 0.3;
	}
	if (anisotropy_amount > 0.0) {
		ANISOTROPY = anisotropy_amount;
		ANISOTROPY_FLOW = vec2(0.0, 1.0);
	}
#ifdef FACE_HQ
	if (sss > 0.0) {
		// Skin: the golfer's skin finish rather than the caddie's extra-matte
		// clamp (which is there to keep his cloth from glinting).
		ROUGHNESS = clamp(roughness_base - shine_amount * (1.0 - COLOR.a), 0.45, 1.0);
		SPECULAR = min(specular_amount, 0.32);
	}
	if (use_albedo_tex && clearcoat_amount > 0.0) {
		CLEARCOAT = min(clearcoat_amount, 0.5);
	}
#include "res://shaders/face_hq_fragment.gdshaderinc"
#endif
}
