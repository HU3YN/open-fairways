// Sky: gradient from a bright hazy horizon to a deep zenith, a soft sun,
// and a layer of fair-weather clouds made from noise.
// The clouds you see drift with the wind, so they are drawn by a dome that
// follows the camera (clouds.gdshader, see atmosphere.gd). This shader
// still draws them, standing still, into the radiance cubemap that lights
// and reflects the scene, and it stays free of TIME so that cubemap is not
// re-rendered every frame.
shader_type sky;

uniform vec3 zenith_col : source_color = vec3(0.2, 0.42, 0.78);
uniform vec3 horizon_col : source_color = vec3(0.7, 0.82, 0.92);
uniform vec3 ground_col : source_color = vec3(0.32, 0.38, 0.40);
uniform float cloud_cover = 0.4;
uniform float exposure = 1.0;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
// Colour of the sunlit side of the clouds and of their shaded underside.
// (Linear colours, no sRGB hint.)
uniform vec3 cloud_tint = vec3(1.0, 0.98, 0.95);
uniform vec3 cloud_shade = vec3(0.62, 0.68, 0.76);
// A wide warm glow low on the horizon around the sun (morning, evening).
uniform vec3 horizon_glow_col = vec3(1.0, 0.45, 0.15);
uniform float horizon_glow = 0.0;
// When true the visible clouds come from the moving cloud dome.
uniform bool dome_clouds = true;
// How quickly the horizon colour gives way to the zenith colour going up.
uniform float gradient_pow = 0.5;
// Optional middle colour of the gradient (golden hour: a clean pale gold
// between the warm horizon and the blue, instead of a greyish blend).
uniform vec3 mid_col : source_color = vec3(0.8, 0.8, 0.7);
uniform float mid_amount = 0.0;

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	float g = pow(clamp(h, 0.0, 1.0), gradient_pow);
	vec3 col = mix(horizon_col, zenith_col, g);
	if (mid_amount > 0.0) {
		vec3 three = g < 0.28 ? mix(horizon_col, mid_col, g / 0.28) : mix(mid_col, zenith_col, smoothstep(0.28, 0.85, g));
		col = mix(col, three, mid_amount);
	}
	// Warm haze toward the sun.
	float sd = 0.0;
	if (LIGHT0_ENABLED) {
		sd = max(dot(d, LIGHT0_DIRECTION), 0.0);
		col += LIGHT0_COLOR * (pow(sd, 6.0) * 0.18 + pow(sd, 64.0) * 0.35);
		if (horizon_glow > 0.0) {
			vec2 dh = normalize(d.xz + vec2(1e-5, 0.0));
			vec2 lh = normalize(LIGHT0_DIRECTION.xz + vec2(1e-5, 0.0));
			float az = max(dot(dh, lh), 0.0);
			float band = exp(-abs(h) * 7.0);
			col += horizon_glow_col * horizon_glow * band * (0.25 + 0.75 * pow(az, 3.0));
		}
	}
	if (h < 0.0) {
		col = mix(horizon_col * 0.95, ground_col, smoothstep(0.0, -0.25, h));
	}
	// Clouds on a flat layer high above.
	if (h > 0.0 && (AT_CUBEMAP_PASS || !dome_clouds)) {
		vec2 uv = d.xz / (h + 0.08) * 0.11;
		float c = texture(cloud_noise, uv).r * 0.62 + texture(cloud_noise, uv * 2.9 + 0.37).r * 0.28 + texture(cloud_noise, uv * 7.3).r * 0.1;
		float edge = 1.0 - cloud_cover;
		float cm = smoothstep(edge, edge + 0.22, c);
		cm *= smoothstep(0.0, 0.12, h);
		float thick = smoothstep(edge, edge + 0.5, c);
		vec3 lit = cloud_tint * (1.05 + 0.6 * pow(sd, 4.0));
		vec3 shade = mix(horizon_col, cloud_shade, 0.6);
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
