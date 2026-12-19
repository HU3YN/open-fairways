// Wildflowers. Colours come from the mesh's vertex colours (green stems,
// coloured petals); vertex alpha marks petals (1) and stems (0). They sway
// with the wind like the grass and shrink away with distance.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wind_strength = 0.4;
uniform float fade_start = 70.0;
uniform float fade_end = 110.0;

#include "res://shaders/cloud_shadow.gdshaderinc"
#include "res://shaders/wind_gust.gdshaderinc"

varying vec3 fl_wpos;
varying float petal;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	fl_wpos = wp;
	petal = COLOR.a;
	float growth = smoothstep(0.01, 0.32, VERTEX.y);
	COLOR.rgb *= mix(vec3(0.71, 0.78, 0.67), vec3(1.0), max(growth, petal));
	COLOR.rgb *= mix(vec3(1.0), vec3(1.0, 0.95, 0.84), petal * (1.0 - growth));
	float h = clamp(VERTEX.y / 0.35, 0.0, 1.0);
	float d = length(wp - CAMERA_POSITION_WORLD);
	float keep = 1.0 - smoothstep(fade_start, fade_end, d);
	float ph = wp.x * 0.4 + wp.z * 0.31;
	float sway = sin(TIME * 2.3 + ph) * 0.6 + sin(TIME * 4.1 + ph * 1.9) * 0.25 + 0.4;
	float g = wind_gust(wp.xz, wind_dir, wind_strength) * keep;
	sway += g * sin(TIME * 6.1 + ph * 1.7) * 0.4;
	float bend = sway * (0.02 + wind_strength * 0.06) + g * (0.03 + wind_strength * 0.1);
	vec3 push = vec3(wind_dir.x, 0.0, wind_dir.y) * bend * h * h;
	push.y = -bend * bend * h * 0.8;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * push;
	VERTEX.xz *= mix(0.3, 1.0, keep);
	VERTEX.y = VERTEX.y * keep - (1.0 - keep) * 0.2;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	vec3 c = OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb);
	c *= cloud_light(fl_wpos);
	ALBEDO = c;
	ROUGHNESS = mix(0.91, 0.81, petal);
	SPECULAR = 0.11;
	// Petals are thin and glow when backlit.
	BACKLIGHT = c * mix(0.35, 0.7, petal);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
