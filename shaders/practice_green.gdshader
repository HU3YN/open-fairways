// Round 95: the practice putting green by the clubhouse (course_furniture.gd).
// As life_turf.gdshader (vertex colour, sRGB, soft noise, ground AO), with
// straight mowing stripes across the green drawn here: UV.x is 1 on the
// green and 0 on the collar round it, which is left unstriped.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 stripe_axis = vec2(1.0, 0.0);
uniform float stripe_w = 1.6;
#include "res://shaders/ground_ao.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	float n = texture(noise_tex, wpos.xz * 0.013).r;
	float n2 = texture(noise_tex, wpos.xz * 0.11).r;
	c *= 0.84 + 0.26 * n + 0.1 * (n2 - 0.5);
	float u = dot(wpos.xz, stripe_axis) / stripe_w;
	float aa = max(fwidth(u), 1e-4);
	float band = smoothstep(0.5 - aa, 0.5 + aa, abs(fract(u) - 0.5) * 2.0);
	c *= 1.0 + (band - 0.5) * 0.075 * clamp(UV.x, 0.0, 1.0);
	c *= ground_ao(wpos.xz, length(wpos - CAMERA_POSITION_WORLD));
	ALBEDO = c;
	ROUGHNESS = 0.88;
	SPECULAR = 0.14;
}
