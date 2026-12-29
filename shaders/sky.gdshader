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
// Round 91: the photographic sky of High (1) and Ultra (2) on the full
// renderer. 0 (Balanced, laptop mode) leaves the sky exactly as it was.
// It only changes the sky you see, never the cubemap that lights the scene.
uniform int photo = 0;
// Round 93 (Balanced, laptop mode; zero on High and Ultra, whose photo_sky
// does this): a clear sky is deepest about 90 degrees from the sun and
// paler toward it and opposite it. x = the gain with the angle, y = the
// darkening; scaled by the existing horizon-to-zenith blend.
uniform vec2 sun_angle_k = vec2(0.0, 0.0);
// Round 98: an overcast sky (overcast and light rain): 0 = the clear
// sky exactly as before; 1 = a grey cloud deck over the whole sky that
// hides the sun (its colours are cloud_tint above, cloud_shade in the
// rolls underneath, horizon_col low down).
uniform float overcast = 0.0;

// Round 101: the photographic deck of High and Ultra (photo > 0) under an
// overcast sky: 1 overcast, 2 light rain. 0 (Balanced, laptop mode, and
// every other weather) leaves round 98's deck exactly as it was.
uniform int deck_photo = 0;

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

// Round 91 (High, Ultra): how a real clear sky's light varies with the
// angle to the sun. Air scatters blue light most strongly toward and away
// from the sun, so the sky is deepest about 90 degrees from it; a bright
// white aureole hugs the sun (haze and dust scatter forward); the sky goes
// pale and milky in a thin band along the horizon, where you look through
// the most air; and with a low sun the sky opposite it picks up a faint
// rose band above a bluer horizon.
vec3 photo_sky(vec3 d, vec3 col, vec3 sun, vec3 sun_col) {
	float h = max(d.y, 0.0);
	float mu = dot(d, sun);
	float upper = smoothstep(0.03, 0.45, h);
	float ray = (mu * mu);
	col *= mix(1.0, 0.86 + 0.2 * ray, upper);
	// High overhead the clear sky deepens to a richer blue than the blend
	// from the horizon gives.
	col = mix(col, zenith_col * 0.92, upper * upper * 0.3);
	// The milky band low on the horizon.
	float band = exp(-h * 26.0);
	vec3 milk = mix(horizon_col, vec3(dot(horizon_col, vec3(0.333))), 0.35) * 1.07;
	col = mix(col, milk, band * 0.45);
	// Forward scattering: a wide soft glow and a tight bright aureole.
	float fwd = max(mu, 0.0);
	col += sun_col * (pow(fwd, 220.0) * 0.55 + pow(fwd, 2600.0) * 2.4);
	// A low sun: rose band opposite it.
	float low = 1.0 - smoothstep(0.06, 0.42, sun.y);
	float away = max(-mu, 0.0);
	float rose = exp(-abs(h - 0.06) * 14.0) * away * low;
	col = mix(col, col * vec3(1.12, 0.93, 1.0), rose * 0.55);
	return col;
}

// Round 101 (High, Ultra): an overcast deck as a camera sees it with the
// land exposed. The linear-light deck of round 98 came out near white on
// the full renderer, with its rolls washed away; here it is a mid to light
// grey with structure: broad soft masses of thicker cloud (darker) and
// thinner patches (lighter), torn a little at their edges, all on a layer
// seen in perspective (bigger overhead, packed toward the horizon). As
// under a real deck the sky is brightest high up and fades into the haze
// low down. In light rain the deck is lower and darker, and grey veils of
// rain hang under it in the distance. Only the sky you see (never the
// cubemap that lights the scene).
vec3 photo_deck(vec3 d, float h, vec3 col, float sd, vec3 sun_c) {
	float hh = max(h, 0.0);
	bool rain = deck_photo >= 2;
	vec2 uv = d.xz / (hh + 0.07) * (rain ? 0.034 : 0.028);
	float warp = textureLod(cloud_noise, uv * 0.43 + 0.17, 0.0).r;
	float n1 = textureLod(cloud_noise, uv + warp * 0.3, 0.0).r;
	float n2 = textureLod(cloud_noise, uv * 2.6 + 0.31 + warp * 0.12, 0.0).r;
	float n3 = textureLod(cloud_noise, uv * 7.1 + 0.77, 0.0).r;
	float dens = n1 * 0.58 + n2 * 0.3 + n3 * 0.12;
	// The fine detail fades toward the horizon, where it would only shimmer.
	dens = mix(n1 * 0.7 + 0.15, dens, smoothstep(0.02, 0.2, hh));
	float thick = smoothstep(0.32, 0.72, dens);
	vec3 lite = cloud_tint * (rain ? 0.6 : 0.7);
	vec3 dark = cloud_shade * (rain ? 0.5 : 0.6);
	vec3 deck = mix(lite, dark, thick);
	// Brighter high overhead, where the deck is thinnest to the light.
	deck *= 0.84 + 0.3 * smoothstep(0.05, 0.85, hh);
	// The sun's place shows as a faint brighter patch through thin cloud.
	deck += sun_c * (sd * sd * sd * sd * 0.035 + pow(sd, 32.0) * 0.06) * (1.0 - thick * 0.7);
	if (rain) {
		// Veils of rain: soft vertical streaks of grey under the deck, low
		// round the horizon, coming and going round the sky.
		float az = atan(d.z, d.x) * 0.159155;
		float veil = textureLod(cloud_noise, vec2(az * 9.0, hh * 0.35 + 0.5), 0.0).r;
		veil = smoothstep(0.45, 0.75, veil + 0.25 * (textureLod(cloud_noise, vec2(az * 3.0, 0.21), 0.0).r - 0.5));
		float low = 1.0 - smoothstep(0.02, 0.2, hh);
		deck = mix(deck, horizon_col * 0.78, veil * low * 0.5);
	}
	// Into the haze toward the horizon.
	deck = mix(horizon_col, deck, smoothstep(0.0, rain ? 0.2 : 0.16, hh));
	return mix(col, deck, smoothstep(-0.03, 0.05, h));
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
		float mu = dot(d, LIGHT0_DIRECTION);
		sd = max(mu, 0.0);
		// Round 93: sd^6 as three multiplies (the same value as pow(), without
		// its log and exp), which pays for the angle term below.
		float s2 = sd * sd;
		col += LIGHT0_COLOR * (s2 * s2 * s2 * 0.18 + pow(sd, 64.0) * 0.35) * (1.0 - overcast);
		if (!AT_CUBEMAP_PASS) {
			// Only the sky you see: the cubemap that lights the scene is unchanged.
			col *= 1.0 + g * (sun_angle_k.x * mu * mu - sun_angle_k.y);
		}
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
	if (overcast > 0.0) {
		// Round 98: the deck. Broad soft rolls of thicker and thinner cloud
		// (no sharp edges), lighter overhead and a little lighter where the
		// sun is behind it, opening to the paler band of light low down.
		float hh = max(h, 0.0);
		vec2 duv = d.xz / (hh + 0.1) * 0.045;
		float n = textureLod(cloud_noise, duv, 0.0).r * 0.65 + textureLod(cloud_noise, duv * 3.3 + 0.41, 0.0).r * 0.35;
		vec3 deck = mix(cloud_shade, cloud_tint, clamp(smoothstep(0.0, 0.7, hh) * 0.55 + (n - 0.3) * 0.9, 0.0, 1.0));
		deck = mix(horizon_col, deck, smoothstep(0.0, 0.22, hh));
		if (LIGHT0_ENABLED) {
			deck += LIGHT0_COLOR * (sd * sd * sd * 0.05 + pow(sd, 24.0) * 0.08);
		}
		col = mix(col, deck, overcast * smoothstep(-0.03, 0.05, h));
		if (deck_photo > 0 && !AT_CUBEMAP_PASS) {
			col = mix(col, photo_deck(d, h, col, sd, LIGHT0_ENABLED ? LIGHT0_COLOR : vec3(0.0)), overcast);
		}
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
	if (photo > 0 && LIGHT0_ENABLED && !AT_CUBEMAP_PASS && h > -0.02) {
		if (overcast > 0.0) {
			// Round 98: no clear-sky scattering under a deck of cloud.
			col = mix(photo_sky(d, col, LIGHT0_DIRECTION, LIGHT0_COLOR), col, overcast);
		} else {
			col = photo_sky(d, col, LIGHT0_DIRECTION, LIGHT0_COLOR);
		}
	}
	// Sun disk (drawn last so clouds don't hide all of it, sunlight is strong).
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS && overcast < 1.0) {
		float disk = smoothstep(0.99985, 0.99995, sd);
		if (photo > 0) {
			// A smaller, crisper disk (about the real sun's size) whose edge
			// is a little darker and redder than its middle (limb darkening);
			// the glow round it is photo_sky's aureole and the camera's bloom.
			float r = clamp(acos(clamp(dot(d, LIGHT0_DIRECTION), -1.0, 1.0)) / 0.0082, 0.0, 1.0);
			disk = 1.0 - smoothstep(0.82, 1.0, r);
			float mu_l = sqrt(max(1.0 - r * r, 0.0));
			vec3 limb = vec3(0.45, 0.38, 0.30) + vec3(0.55, 0.62, 0.70) * mu_l;
			col += LIGHT0_COLOR * disk * limb * 70.0 * (1.0 - overcast);
		} else {
			col += LIGHT0_COLOR * disk * 40.0 * (1.0 - overcast);
		}
	}
	// Keep the scene's ambient radiance unchanged.
	if (!AT_CUBEMAP_PASS && h > 0.0 && h < 0.43) {
		vec3 sun = vec3(0.4, 0.8, 0.4);
		if (LIGHT0_ENABLED) { sun = LIGHT0_DIRECTION; }
		col = mountains(d, col, sun);
	}
	// Round 93: exposure is never set (always 1.0): the multiply is gone.
	COLOR = col;
}
