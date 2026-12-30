// Grass blades scattered in the rough. UV.y runs from the root (0) to the
// tip (1). Blades use an upward normal so they light like the ground under
// them, shrink away with distance, and sway in the wind.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_col : source_color = vec3(0.2, 0.3, 0.1);
uniform vec3 tip_col : source_color = vec3(0.55, 0.6, 0.28);
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wind_strength = 0.4;
uniform float fade_start = 45.0;
uniform float fade_end = 85.0;
// Round 80: direction toward the sun (world), set by Atmosphere.
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
// Round 91: morning dew on the blades (High and Ultra only; 0 elsewhere).
uniform float dew = 0.0;
// Round 98: 1 in light rain, else 0 (the branch below is skipped).
global uniform float weather_wet;
// Round 101: 1 in light rain on High and Ultra only, else 0.
global uniform float weather_rain_fx;

#include "res://shaders/cloud_shadow.gdshaderinc"
#include "res://shaders/wind_gust.gdshaderinc"
#include "res://shaders/ground_ao.gdshaderinc"

varying vec3 gwpos;
varying float gust;
varying float tuft;
varying float blade_seed;
varying float plume;
varying float gao;
uniform float accent_near = 12.0;
// Round 83 (laptop mode): near chunks draw every clump, far chunks every
// third. The clumps a far chunk leaves out carry a stagger value below 1 in
// their instance alpha (the kept ones carry 1) and shrink away one by one
// over these bands, so the change from near to far chunk no longer pops:
// x..y of the plant's own distance, and z..w of its chunk's centre distance
// (the chunk's bounding box is its whole grid cell of chunk_size, so the
// centre is known here). By w every left-out clump is gone, which is before
// the near chunk hands over to the far one. x < 0: off.
uniform vec4 thin_bands = vec4(-1.0, 0.0, 0.0, 0.0);
uniform float chunk_size = 40.0;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	gwpos = wp;
	// Vary the colour of neighbouring clumps without another texture.
	float straw = smoothstep(0.3, 0.95, sin(wp.x * 1.9 + sin(wp.z * 2.6)) * cos(wp.z * 1.1));
	COLOR.rgb *= mix(vec3(0.97, 1.0, 0.99), vec3(1.25, 1.08, 0.84), straw * UV.y);
	float h = UV.y;
	float d = length(wp - CAMERA_POSITION_WORLD);
	float keep = 1.0 - smoothstep(fade_start, fade_end, d);
	// Round 75: blades share the ground's contact shade (read once per vertex).
	gao = ground_ao_vertex(wp.xz, d);
	// HoleWorld._grass_clump emits nine unindexed corners per stalk,
	// with a constant width UV. Spread the lower two triangles into a
	// small fan up close. The four-segment fescue has upward normals.
	tuft = 0.0;
	blade_seed = 0.0;
	plume = 0.0;
	// The procedural fescue uses a 0.3 outward tilt, four six-corner
	// segments and constant U. Leave indexed plants and short grass alone.
	if (UV.x == 0.5 && abs(NORMAL.y - 0.957826) < 0.001 && d < 16.0) {
		int corner = VERTEX_ID % 6;
		float side = (corner == 1 || corner == 2 || corner == 4) ? 1.0 : -1.0;
		float near_blade = 1.0 - smoothstep(6.0, 16.0, d);
		float seed = fract(float(VERTEX_ID / 24) * 0.618 + MODEL_MATRIX[3].z * 0.33);
		plume = step(0.67, seed) * near_blade;
		vec2 across = normalize(vec2(-NORMAL.z, NORMAL.x));
		float width = plume * smoothstep(0.62, 0.75, h) * 0.010;
		VERTEX.xz += across * (side * width + (seed - 0.5) * 0.094 * h * h * near_blade);
		VERTEX.y -= h * h * h * (1.0 - seed) * 0.12 * near_blade;
		UV.x = 0.5 + 0.5 * side * near_blade;
		COLOR.rgb *= mix(vec3(1.0), mix(vec3(0.64, 0.76, 0.75), vec3(1.11, 1.03, 0.82), seed), near_blade);
	}
	if (NORMAL.y < 0.50 && UV.x == 0.5) {
		int k = VERTEX_ID % 9;
		float side = (k == 8) ? 0.0 : ((k == 0 || k == 3 || k == 5 || k == 6) ? -1.0 : 1.0);
		tuft = 1.0 - smoothstep(9.0, 24.0, d);
		blade_seed = fract(float(VERTEX_ID / 9) * 0.618 + MODEL_MATRIX[3].x * 0.41);
		UV.x = 0.5 + side * 0.5;
		vec2 across = normalize(vec2(NORMAL.z, -NORMAL.x));
		VERTEX.xz += across * side * tuft * (0.105 - 0.054 * h);
	}
	float ph = wp.x * 0.35 + wp.z * 0.27;
	float sway = sin(TIME * 2.1 + ph) * 0.5 + sin(TIME * 4.3 + ph * 1.7) * 0.2 + 0.5;
	// A passing gust lays the blades over and makes them shiver.
	float g = wind_gust(wp.xz, wind_dir, wind_strength) * keep;
	gust = g;
	sway += g * sin(TIME * 7.3 + ph * 2.3) * 0.35;
	float bend = sway * (0.04 + wind_strength * 0.1) + g * (0.05 + wind_strength * 0.2);
	vec3 push = vec3(wind_dir.x, 0.0, wind_dir.y) * bend * h * h;
	push.y = -bend * bend * h * 0.9;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * push;
	// Far away, shrink the clump and sink it under the ground so it vanishes.
	VERTEX.xz *= mix(0.3, 1.0, keep);
	VERTEX.y = VERTEX.y * mix(0.52, 0.81, smoothstep(0.36, 0.70, VERTEX.y)) * keep - (1.0 - keep) * 0.25;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.8));
	// Claude (lakeside integration): Astra's BentFescue / FieldDaisy swap in
	// for some procedural plants close to the camera, per plant. The
	// instance's custom data says which side it is: 1 = procedural stand-in
	// (hidden inside accent_near), 2 = the model (hidden beyond it).
	// Batches without custom data read 0 and are untouched.
	if (INSTANCE_CUSTOM.r > 0.5) {
		float ad = length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD);
		float far_side = smoothstep(accent_near - 1.5, accent_near, ad);
		VERTEX *= INSTANCE_CUSTOM.r > 1.5 ? 1.0 - far_side : far_side;
	} else if (thin_bands.x >= 0.0 && COLOR.a < 0.99) {
		vec3 o = MODEL_MATRIX[3].xyz;
		vec2 cell = (floor(o.xz / chunk_size) + 0.5) * chunk_size;
		float dc = length(vec3(cell.x, o.y, cell.y) - CAMERA_POSITION_WORLD);
		float dp = length(o - CAMERA_POSITION_WORLD);
		const float ramp = 4.0;
		float s0 = mix(thin_bands.x, thin_bands.y - ramp, COLOR.a);
		float c0 = mix(thin_bands.z, thin_bands.w - ramp, COLOR.a);
		float gone = max(smoothstep(s0, s0 + ramp, dp), smoothstep(c0, c0 + ramp, dc));
		VERTEX *= 1.0 - gone;
		VERTEX.y -= gone * 0.1;
	}
}

void fragment() {
	// Base to tip colour, with the roots darkened (they sit in the shade of
	// the rest of the clump) and a slightly bleached tip.
	vec3 c = mix(base_col, tip_col, smoothstep(0.0, 1.0, UV.y)) * COLOR.rgb;
	c *= mix(0.81, 1.0, smoothstep(0.0, 0.55, UV.y));
	c = mix(c, c * vec3(1.06, 1.04, 0.9), smoothstep(0.8, 1.0, UV.y) * 0.35);
	// Bent-over tips catch the light: this is what makes a gust visible as
	// a lighter band rolling through the rough.
	c *= 1.0 + gust * 0.22 * smoothstep(0.3, 1.0, UV.y);
	// Individual blades bow across the fan. Blend out the gaps before
	// they fall below one pixel, leaving the original distant silhouette.
	float coverage = 1.0;
	if (tuft > 0.0) {
		float line = UV.x * 7.0 + (blade_seed - 0.5) * UV.y * UV.y;
		float seed = fract((floor(line) + blade_seed) * 0.618);
		float taper = smoothstep(0.19, 0.96, UV.y);
		float half_width = mix(0.44, 0.035, taper);
		float blade = half_width - abs(fract(line) - 0.5);
		float resolved = 1.0 - smoothstep(0.35, 1.1, fwidth(line));
		coverage = mix(1.0, step(0.0, min(blade, 0.69 + 0.34 * seed - UV.y)), resolved * tuft);
		c *= mix(1.0, 0.77 + seed * 0.42 + blade * 0.19, tuft * resolved);
	}
	// Stagger the seeds on opposite sides of a thin central stalk.
	if (plume > 0.0 && UV.y > 0.62) {
		float x = UV.x * 2.0 - 1.0;
		float t = clamp((UV.y - 0.62) / 0.38, 0.0, 1.0);
		float rows = t * 6.0 - 0.55 * abs(x) + step(0.0, x) * 0.5;
		float spike = 1.0 - abs(fract(rows) * 2.0 - 1.0);
		float taper = smoothstep(0.0, 0.2, t) * (1.0 - smoothstep(0.48, 1.0, t));
		float edge = 0.15 + taper * (0.25 + 0.6 * spike);
		float resolved = 1.0 - smoothstep(0.035, 0.14, fwidth(t));
		coverage = mix(1.0, step(abs(x), edge), plume * resolved);
		vec3 straw = OUTPUT_IS_SRGB ? vec3(0.79, 0.63, 0.36) : vec3(0.49, 0.31, 0.10);
		c = mix(c, straw * (0.72 + 0.35 * spike * resolved), plume * smoothstep(0.0, 0.26, t));
	}
	ALPHA = coverage;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	c *= 1.0 - 0.16 * abs(2.0 * UV.x - 1.0);
	c *= cloud_light(gwpos);
	c *= gao;
	ALBEDO = c * vec3(0.79, 0.78, 0.94);
	ROUGHNESS = 0.92;
	SPECULAR = 0.11;
	if (dew > 0.0) {
		ROUGHNESS = mix(0.92, 0.72, dew * 0.6);
		SPECULAR = mix(0.11, 0.2, dew * 0.7);
	}
	if (weather_wet > 0.0) {
		// Round 98: wet blades, a little darker and with a soft sheen, to
		// match the wet turf under them.
		ALBEDO *= 1.0 - 0.14 * weather_wet;
		ROUGHNESS = mix(ROUGHNESS, 0.7, weather_wet * 0.5);
		SPECULAR = mix(SPECULAR, 0.2, weather_wet * 0.6);
		// Round 101 (High, Ultra): beaded with water, the blades catch a
		// little more of the bright grey sky.
		ROUGHNESS -= 0.08 * weather_rain_fx;
		SPECULAR += 0.05 * weather_rain_fx;
	}
	// Thin blades glow when the sun is behind them, most when looking
	// toward it (round 80: light scatters forward through a blade).
	vec3 sun_v = mat3(VIEW_MATRIX) * sun_dir;
	float toward = max(dot(-VIEW, sun_v), 0.0);
	BACKLIGHT = c * (vec3(0.31) + toward * toward * toward * vec3(0.95, 0.9, 0.5));
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	// Round 29: keep the colours in range. Some GPUs produced a stray bad
	// value on a few blade pixels, which edge smoothing (MSAA) turned into
	// scattered black specks across the rough.
	ALBEDO = clamp(ALBEDO, vec3(0.0), vec3(1.0));
	BACKLIGHT = clamp(BACKLIGHT, vec3(0.0), vec3(1.0));
}
