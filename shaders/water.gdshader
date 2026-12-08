// Water for the ocean and the ponds.
// Gentle waves move the surface, two scrolling normal maps add ripples,
// and the depth buffer tells us how deep the water is under each pixel so
// shallow water is clear and greenish, deep water is dark, and a soft line
// of foam appears where the water meets the shore.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 deep_col : source_color = vec3(0.03, 0.12, 0.2);
uniform vec3 shallow_col : source_color = vec3(0.12, 0.35, 0.38);
uniform float wave_height = 0.25;
uniform float wave_speed = 1.0;
uniform float ripple_scale = 0.08;
uniform float foam_amount = 1.0;
uniform float clarity = 0.6;
uniform sampler2D ripple_nm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;

varying vec3 wpos;

float waves(vec2 p, float t) {
	float h = 0.0;
	h += sin(dot(p, vec2(0.031, 0.022)) + t * 0.9) * 0.55;
	h += sin(dot(p, vec2(-0.047, 0.036)) + t * 1.3) * 0.3;
	h += sin(dot(p, vec2(0.081, -0.067)) + t * 1.9) * 0.15;
	return h;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	float h = waves(wpos.xz, t) * wave_height;
	VERTEX.y += h;
	float e = 1.0;
	float hx = waves(wpos.xz + vec2(e, 0.0), t) * wave_height;
	float hz = waves(wpos.xz + vec2(0.0, e), t) * wave_height;
	NORMAL = normalize(vec3(h - hx, e, h - hz));
	TANGENT = normalize(cross(NORMAL, vec3(0.0, 0.0, 1.0)));
	BINORMAL = normalize(cross(TANGENT, NORMAL));
	wpos.y += h;
}

void fragment() {
	float t = TIME * wave_speed;
	vec2 uv1 = wpos.xz * ripple_scale + vec2(t * 0.012, t * 0.007);
	vec2 uv2 = wpos.xz * ripple_scale * 1.7 + vec2(-t * 0.009, t * 0.013);
	vec3 n1 = texture(ripple_nm, uv1).rgb;
	vec3 n2 = texture(ripple_nm, uv2).rgb;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.6;

	// How much water is behind this pixel.
	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw, 1.0);
	float scene_z = -v.z / v.w;
	float water_z = -VERTEX.z;
	float depth = max(scene_z - water_z, 0.0);

	float deep = 1.0 - exp(-depth * clarity);
	vec2 refr_uv = SCREEN_UV + (n1.xy - 0.5) * 0.02 * clamp(depth, 0.0, 1.0);
	vec3 behind = textureLod(screen_tex, refr_uv, 0.0).rgb;
	vec3 tint = mix(shallow_col, deep_col, deep);
	vec3 col = mix(behind * shallow_col * 2.2, tint, clamp(deep * 1.15, 0.0, 1.0));

	// Foam near the shore.
	float foam_n = texture(noise_tex, wpos.xz * 0.15 + vec2(t * 0.02, 0.0)).r;
	float foam = (1.0 - smoothstep(0.0, 0.9 + foam_n * 0.6, depth)) * foam_amount;
	foam *= smoothstep(0.35, 0.6, foam_n + 0.25 * sin(t * 1.5 + wpos.x * 0.3));
	col = mix(col, vec3(0.92, 0.95, 0.95), clamp(foam, 0.0, 1.0));

	ALBEDO = col;
	ROUGHNESS = mix(0.06, 0.6, foam);
	METALLIC = 0.0;
	SPECULAR = 0.6;
	// Fresnel: looking across the water at a low angle it turns into a
	// mirror of the sky, looking straight down you see into it.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALPHA = clamp(mix(0.65, 1.0, deep) + foam + fres * 0.45, 0.0, 1.0);
}
