// The cloud layer you see. Drawn on a big dome that follows the camera
// (atmosphere.gd), so it can move: the clouds drift with the wind, in the
// same direction as their shadows on the ground. Hills and trees in front
// hide it through the depth test.
// Keep the broad density, cover and palette of the sky. Shape only
// the visible dome with smaller wisps around the large cloud masses.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform vec3 horizon_col : source_color = vec3(0.7, 0.82, 0.92);
uniform float cloud_cover = 0.4;
uniform float exposure = 1.0;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
// Linear colours (no sRGB hint), the same values the sky gets.
uniform vec3 cloud_tint = vec3(1.0, 0.98, 0.95);
uniform vec3 cloud_shade = vec3(0.62, 0.68, 0.76);
// Direction toward the sun (world space) and its colour times energy.
uniform vec3 sun_dir = vec3(0.35, 0.67, 0.65);
uniform vec3 sun_col = vec3(1.0, 0.95, 0.86);
// Drift in noise-texture units per second (x, z).
uniform vec2 drift = vec2(0.002, 0.001);
// 0 = Balanced (plain), 1 = lit edges and self-shading.
uniform int detail = 1;
// Round 98: 0 clear (as before), 1 under an overcast deck: the clouds are
// darker rolls under it, with no sunlit edges.
uniform float overcast = 0.0;
// Round 101: High and Ultra under a deck (1 overcast, 2 light rain; 0 on
// Balanced, laptop mode and in other weathers): the rolls drifting under
// the deck are grey like it (round 98's came out near white on the full
// renderer) and a little thinner, so the deck's own structure shows
// between them; darker in the rain.
uniform int deck_photo = 0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float density(vec2 uv, vec2 off) {
	// The big shapes move with the wind; the finer detail moves a little
	// faster, so the clouds slowly change shape as they go.
	vec2 a = uv - off;
	vec2 b = uv - off * 1.35;
	vec2 c = uv - off * 1.8;
	return texture(cloud_noise, a).r * 0.62 + texture(cloud_noise, b * 2.9 + 0.37).r * 0.28 + texture(cloud_noise, c * 7.3).r * 0.1;
}

void fragment() {
	vec3 d = normalize(wpos - CAMERA_POSITION_WORLD);
	float h = d.y;
	if (h <= 0.002) {
		discard;
	}
	vec2 uv = d.xz / (h + 0.17) * 0.093;
	vec2 off = TIME * drift;
	float c = density(uv, off);
	float edge = 1.0 - cloud_cover;
	// Wind stretches the smaller curls. Fade high frequencies at the horizon.
	vec2 curls = (uv - off * 1.62) * vec2(13.2, 19.0);
	float tufts = texture(cloud_noise, curls + c * 0.42).r - 0.5;
	float strands = texture(cloud_noise, curls * vec2(1.85, 3.7) + tufts * 0.3).r - 0.5;
	c += (0.16 * tufts + 0.068 * strands) * smoothstep(0.03, 0.23, h);
	// Higher fragments of the same cloud bank swell above its flatter base.
	// Use the projected sun offset to put the grey underside on the lee side.
	vec2 light_uv = sun_dir.xz / max(length(sun_dir.xz), 0.001);
	float crown = texture(cloud_noise, uv * 1.19 - off + light_uv * 0.018).r;
	float pile = smoothstep(0.38, 0.68, crown) * smoothstep(0.33, 0.59, c);
	float shape = c + pile * 0.124 - 0.037;
	float cm = smoothstep(edge - 0.024, edge + 0.123, shape);
	// Leave clear air between the distant range and the cloud base.
	cm *= smoothstep(0.15, 0.30, h);
	if (cm < 0.003) {
		discard;
	}
	float sd = max(dot(d, sun_dir), 0.0);
	float sunward = texture(cloud_noise, uv - off + light_uv * 0.046).r;
	float shade = smoothstep(-0.14, 0.16, sunward - shape);
	if (detail > 0) {
		shade = mix(shade, smoothstep(-0.115, 0.12, density(uv + light_uv * 0.021, off) - shape), 0.48);
	}
	float thick = smoothstep(edge, edge + 0.245, shape);
	float shadow = clamp(0.56 * shade + 0.64 * thick - 0.34 * pile + 0.07 * strands, 0.0, 1.0);
	vec3 underside = mix(cloud_shade, horizon_col, 0.18) * vec3(0.78, 0.83, 0.89);
	vec3 ccol = mix(cloud_tint * 1.08, underside, shadow);
	ccol += sun_col * (1.0 - thick) * (0.075 + pow(sd, 9.0) * 1.4) * (1.0 - overcast);
	float a = 0.97;
	if (deck_photo > 0) {
		ccol *= deck_photo >= 2 ? 0.58 : 0.68;
		a = deck_photo >= 2 ? 0.85 : 0.75;
	}
	ALBEDO = mix(horizon_col, ccol, smoothstep(0.10, 0.34, h)) * exposure;
	ALPHA = cm * a;
}
