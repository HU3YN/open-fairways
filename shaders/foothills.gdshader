// Material for Landscape._build_far_hills. Supply Textures.noise_tex.
// The two rings are over 2 km away. Their palette includes aerial haze
// so the default distance fog would bleach out all the remaining relief.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D land_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 haze : source_color = vec3(0.72, 0.80, 0.86);
uniform bool dry = false;
// Round 29: Ultra thins the distance fog, so it lets a little more of the
// hills' own relief through as well.
uniform float haze_base = 0.50;
varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = point.xz * 0.00042;
	float broad = texture(land_noise, p).r;
	vec2 q = p * 2.7 + vec2(0.0008, -0.00062) * point.y;
	float fold = texture(land_noise, q + broad * 0.11).r;
	float grain = texture(land_noise, q * 3.7 + fold * 0.15).r;
	float face = smoothstep(0.27, 0.72, 0.54 * broad + 0.34 * fold + 0.12 * grain);
	vec3 tint = dry ? vec3(1.0, 0.78, 0.64) : vec3(0.68, 0.90, 0.97);
	vec3 base = COLOR.rgb * tint * (0.62 + 0.6 * face);
	float valley = 1.0 - smoothstep(0.0, 134.0, point.y + 33.0 * (fold - 0.5));
	float warmth = smoothstep(0.0, 0.25, haze.r - haze.b);
	base = mix(base, base * vec3(1.23, 0.88, 0.71), warmth);
	ALBEDO = mix(base, haze, haze_base + 0.20 * valley);
}
