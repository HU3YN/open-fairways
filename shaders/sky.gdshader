// Sky: gradient from a bright hazy horizon to a deep zenith, a soft sun,
// and a layer of fair-weather clouds made from noise.
shader_type sky;

uniform vec3 zenith_col : source_color = vec3(0.2, 0.42, 0.78);
uniform vec3 horizon_col : source_color = vec3(0.7, 0.82, 0.92);
uniform vec3 ground_col : source_color = vec3(0.32, 0.38, 0.40);
uniform float cloud_cover = 0.4;
uniform float exposure = 1.0;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col = mix(horizon_col, zenith_col, pow(clamp(h, 0.0, 1.0), 0.5));
	// Warm haze toward the sun.
	float sd = 0.0;
	if (LIGHT0_ENABLED) {
		sd = max(dot(d, LIGHT0_DIRECTION), 0.0);
		col += LIGHT0_COLOR * (pow(sd, 6.0) * 0.18 + pow(sd, 64.0) * 0.35);
	}
	if (h < 0.0) {
		col = mix(horizon_col * 0.95, ground_col, smoothstep(0.0, -0.25, h));
	}
	// Clouds on a flat layer high above.
	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.08) * 0.11;
		float c = texture(cloud_noise, uv).r * 0.62 + texture(cloud_noise, uv * 2.9 + 0.37).r * 0.28 + texture(cloud_noise, uv * 7.3).r * 0.1;
		float edge = 1.0 - cloud_cover;
		float cm = smoothstep(edge, edge + 0.22, c);
		cm *= smoothstep(0.0, 0.12, h);
		float thick = smoothstep(edge, edge + 0.5, c);
		vec3 lit = vec3(1.0, 0.98, 0.95) * (1.05 + 0.6 * pow(sd, 4.0));
		vec3 shade = mix(horizon_col, vec3(0.62, 0.68, 0.76), 0.6);
		vec3 ccol = mix(lit, shade, thick * 0.55);
		col = mix(col, ccol, cm * 0.92);
	}
	// Sun disk (drawn last so clouds don't hide all of it, sunlight is strong).
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS) {
		float disk = smoothstep(0.99985, 0.99995, sd);
		col += LIGHT0_COLOR * disk * 40.0;
	}
	COLOR = col * exposure;
}
