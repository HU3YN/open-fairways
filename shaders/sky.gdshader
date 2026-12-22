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
// Round 25: (arid, alpine, coast) for the skyline; x < 0 = work it out from ground_col.
uniform vec3 course_kind = vec3(-1.0, 0.0, 0.0);

// A distant watershed beyond the course's two geometric hill rings.
// Follow a circle through the noise field to avoid a seam at north.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
const bool SRGB_SKY = true;
#else
const bool SRGB_SKY = false;
#endif

float relief(vec2 p) {
	return textureLod(cloud_noise, p, 0.0).r - 0.5;
}

vec3 mountains(vec3 ray, vec3 sky_col, vec3 sun) {
	vec2 az = normalize(ray.xz);
	vec2 east = vec2(-az.y, az.x);
	float h = ray.y;
	float side = dot(east, sun.xz);
	// The existing terrain palette is constant across weather and time of day.
	vec3 grass = SRGB_SKY ? ground_col : 1.055 * pow(ground_col, vec3(1.0 / 2.4)) - vec3(0.055);
	float ratio = grass.r / max(grass.g, 0.001);
	float arid = smoothstep(0.79, 0.85, ratio);
	float alpine = 1.0 - smoothstep(0.571, 0.60, ratio);
	float coast = smoothstep(0.66, 0.70, ratio) * (1.0 - arid);
	// Round 25: WorldEnv passes the course kind, so a new course or a palette
	// change can't pick the wrong skyline (the colour guess stays as a fallback).
	if (course_kind.x >= 0.0) {
		arid = course_kind.x;
		alpine = course_kind.y;
		coast = course_kind.z;
	}
	if (coast > 0.99) { return sky_col; }
	float height_scale = 1.0 + 0.32 * arid + 0.24 * alpine - 0.94 * coast;
	// Wide saddles interrupt the ridgeline between groups of peaks.
	float saddle = dot(az, vec2(0.87, 0.49));
	float basin = sin(7.0 * saddle + 1.3) * sin(4.2 * az.y + az.x);
	height_scale *= 0.83 + 0.31 * basin;
	float y = h / height_scale;
	if (y > 0.29 || y <= 0.018) { return sky_col; }
	vec3 haze = mix(horizon_col, sky_col, 0.45);
	vec3 rock = mix(vec3(0.22, 0.32, 0.43), vec3(0.52, 0.32, 0.26), arid);
	if (!SRGB_SKY) {
		rock = pow(rock, vec3(2.2));
	}
	for (int i = 0; i < 3; i++) {
		float layer = float(i);
		vec2 p = az * (0.205 + 0.079 * layer) + vec2(0.21, 0.59) * layer;
		p += vec2(0.46, 0.31) * arid + vec2(0.19, 0.84) * alpine;
		float bulk = relief(p);
		float ridge = 0.146 - 0.042 * layer + bulk * 0.138;
		ridge += (0.14 - abs(relief(p * 3.13))) * 0.077 + relief(p * 9.7) * 0.022;
		// Broad table tops and broken sandstone shoulders in dry country.
		float shelf = floor(ridge * 29.0);
		float ledge = (shelf + smoothstep(0.24, 0.76, fract(ridge * 29.0))) / 29.0;
		ridge = mix(ridge, ledge, 0.78 * arid);
		ridge += 0.009 * relief(az * 14.0 + layer);
		float depth = ridge - y;
		if (depth < -0.002) { continue; }
		// Offset the rock strata down the face to draw branching gullies.
		vec2 q = az * 2.9 + layer + east * (y * (0.6 + 2.3 * bulk) + bulk * 0.19) + az * y * 1.7;
		float slope = relief(q);
		float crags = relief(q * 3.9 + slope * 0.31);
		float grain = relief(q * 12.8 + crags * 0.5);
		float facing = (relief(q + east * 0.031) - slope) * side;
		float light = smoothstep(-0.072, 0.08, facing + crags * 0.12);
		vec3 base = mix(rock, rock * vec3(0.67, 0.98, 0.79),
			(1.0 - arid) * (1.0 - smoothstep(0.077, 0.141, y + slope * 0.04)));
		vec3 face = base * (0.72 + slope * 0.38 + crags * 0.54 + grain * 0.25);
		face += cloud_tint * vec3(0.19, 0.16, 0.135) * light;
		float snow = smoothstep(0.145, 0.172, y + 0.055 * crags + 0.035 * grain);
		face = mix(face, cloud_tint * (0.67 + light * 0.32), snow * alpine);
		float bench = relief(vec2(y * 13.8 + slope * 0.045, 0.48));
		face *= 1.0 + arid * bench * 0.32;
		float opacity = (0.335 + layer * 0.115) * smoothstep(0.018, 0.092, y);
		vec3 range_col = mix(haze, face, opacity);
		sky_col = mix(sky_col, range_col, smoothstep(-0.0014, 0.0014, depth));
	}
	return sky_col;
}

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
	// Keep the scene's ambient radiance unchanged.
	if (!AT_CUBEMAP_PASS && h > 0.0 && h < 0.43) {
		vec3 sun = vec3(0.4, 0.8, 0.4);
		if (LIGHT0_ENABLED) { sun = LIGHT0_DIRECTION; }
		col = mountains(d, col, sun);
	}
	COLOR = col * exposure;
}
