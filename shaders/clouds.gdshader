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
	vec2 uv = d.xz / (h + 0.08) * 0.11;
	vec2 off = TIME * drift;
	float c = density(uv, off);
	float edge = 1.0 - cloud_cover;
	// Wind stretches the smaller curls. Fade high frequencies at the horizon.
	vec2 curls = (uv - off * 1.62) * vec2(13.2, 19.0);
	float tufts = texture(cloud_noise, curls + c * 0.42).r - 0.5;
	float strands = texture(cloud_noise, curls * vec2(1.85, 3.7) + tufts * 0.3).r - 0.5;
	c += (0.16 * tufts + 0.068 * strands) * smoothstep(0.03, 0.23, h);
	float cm = smoothstep(edge + 0.014, edge + 0.155, c);
	cm *= smoothstep(0.0, 0.12, h);
	if (cm < 0.003) {
		discard;
	}
	float thick = smoothstep(edge, edge + 0.5, c);
	float sd = max(dot(d, sun_dir), 0.0);
	vec3 lit = cloud_tint * (1.05 + 0.6 * pow(sd, 4.0));
	vec3 shade = mix(horizon_col, cloud_shade, 0.6);
	float shading = thick * 0.55;
	vec3 extra = vec3(0.0);
	if (detail > 0) {
		// Self-shading: look a little way toward the sun across the layer.
		// If the cloud is thicker there, this part is in its shadow.
		vec2 to_sun = sun_dir.xz / max(length(sun_dir.xz), 0.001);
		float c2 = density(uv + to_sun * 0.035, off);
		float occl = smoothstep(-0.02, 0.12, c2 - c);
		shading = clamp(shading + occl * 0.28 - (1.0 - occl) * 0.08, 0.0, 0.85);
		// Silver lining: thin edges glow when the sun is just behind them.
		float rim = (1.0 - thick) * cm;
		extra = sun_col * rim * (pow(sd, 12.0) * 1.6 + pow(sd, 3.0) * 0.25);
	}
	vec3 ccol = mix(lit, shade, shading) + extra;
	ALBEDO = ccol * exposure;
	ALPHA = cm * 0.92;
}
