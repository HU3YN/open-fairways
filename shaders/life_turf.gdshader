// Flat ground pieces laid over the terrain by CourseLife: the neighbouring
// hole's striped fairway, its green, tee and bunker, and cart paths.
// Colour comes from the vertices (sRGB), broken up by a soft noise.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
#include "res://shaders/ground_ao.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	float n = texture(noise_tex, wpos.xz * 0.013).r;
	float n2 = texture(noise_tex, wpos.xz * 0.11).r;
	c *= 0.86 + 0.22 * n + 0.08 * (n2 - 0.5);
	c *= ground_ao(wpos.xz, length(wpos - CAMERA_POSITION_WORLD));   // round 75
	ALBEDO = c;
	ROUGHNESS = 0.92;
	SPECULAR = 0.11;
}
