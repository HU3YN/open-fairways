// Wildflowers. Colours come from the mesh's vertex colours (green stems,
// coloured petals); vertex alpha marks petals (1) and stems (0). They sway
// with the wind like the grass and shrink away with distance.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wind_strength = 0.4;
uniform float fade_start = 70.0;
uniform float fade_end = 110.0;
// Round 80: direction toward the sun (world), set by Atmosphere.
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);

#include "res://shaders/cloud_shadow.gdshaderinc"
#include "res://shaders/wind_gust.gdshaderinc"

varying vec3 fl_wpos;
varying float petal;
varying flat float part;
varying flat float lobes;
varying float close_detail;
uniform float accent_near = 16.0;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	fl_wpos = wp;
	petal = COLOR.a;
	// Landscape._flower_mesh emits five unindexed quads per stalk.
	// Imported FieldDaisy has negative UVs and already has sculpted petals.
	part = -1.0;
	lobes = 0.0;
	if (UV.x == 0.5) {
		int corner = VERTEX_ID % 6;
		part = float((VERTEX_ID / 6) % 5);
		UV = vec2(corner == 1 || corner == 2 || corner == 4 ? 1.0 : -1.0,
				corner == 2 || corner >= 4 ? 1.0 : -1.0);
		// Narrow daisy rays, buttercup lobes, or broad violet petals.
		lobes = COLOR.b < 0.48 ? 5.0 : (COLOR.g > 0.77 ? 11.0 : 6.0);
		if (part == 3.0) {
			COLOR.rgb *= vec3(0.85, 0.81, 0.83);
		}
	}
	float growth = smoothstep(0.01, 0.32, VERTEX.y);
	COLOR.rgb *= mix(vec3(0.71, 0.78, 0.67), vec3(1.0), max(growth, petal));
	COLOR.rgb *= mix(vec3(1.0), vec3(1.0, 0.95, 0.84), petal * (1.0 - growth));
	float h = clamp(VERTEX.y / 0.35, 0.0, 1.0);
	float d = length(wp - CAMERA_POSITION_WORLD);
	close_detail = 1.0 - smoothstep(3.5, 13.0, d);
	float keep = 1.0 - smoothstep(fade_start, fade_end, d);
	float ph = wp.x * 0.4 + wp.z * 0.31;
	float sway = sin(TIME * 2.3 + ph) * 0.6 + sin(TIME * 4.1 + ph * 1.9) * 0.25 + 0.4;
	float g = wind_gust(wp.xz, wind_dir, wind_strength) * keep;
	sway += g * sin(TIME * 6.1 + ph * 1.7) * 0.4;
	float bend = sway * (0.02 + wind_strength * 0.06) + g * (0.03 + wind_strength * 0.1);
	vec3 push = vec3(wind_dir.x, 0.0, wind_dir.y) * bend * h * h;
	push.y = -bend * bend * h * 0.8;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * push;
	VERTEX.xz *= mix(0.3, 1.0, keep);
	VERTEX.y = VERTEX.y * keep - (1.0 - keep) * 0.2;
	NORMAL = vec3(0.0, 1.0, 0.0);
	// Claude (lakeside integration): Astra's BentFescue / FieldDaisy swap in
	// for some procedural plants close to the camera, per plant. The
	// instance's custom data says which side it is: 1 = procedural stand-in
	// (hidden inside accent_near), 2 = the model (hidden beyond it).
	// Batches without custom data read 0 and are untouched.
	if (INSTANCE_CUSTOM.r > 0.5) {
		float ad = length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD);
		float far_side = smoothstep(accent_near - 1.5, accent_near, ad);
		VERTEX *= INSTANCE_CUSTOM.r > 1.5 ? 1.0 - far_side : far_side;
	}
}

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	// Round 84: with edge smoothing (MSAA) a pixel on the edge of a petal or
	// stem is shaded at its centre, which can lie outside the triangle; the
	// vertex values are then extrapolated, and on the sliver-thin triangles
	// of stems, of plants shrinking away in the distance and of stand-ins
	// shrinking as a daisy model takes over, far out of range. On Ultra
	// (HDR) a negative colour made the sRGB curve below return NaN (black
	// specks along the flower drifts) and a huge one bloomed into a soft
	// white disc near the camera. Pull them back into range first; pixels
	// inside a triangle never reach these limits, so they look the same.
	vec3 vcol = clamp(COLOR.rgb, vec3(0.0), vec3(2.0));
	vec2 uv = clamp(UV, vec2(-1.0), vec2(1.0));
	float pet = clamp(petal, 0.0, 1.0);
	float near_d = clamp(close_detail, 0.0, 1.0);
	vec3 wpos = clamp(fl_wpos, CAMERA_POSITION_WORLD - vec3(1000.0), CAMERA_POSITION_WORLD + vec3(1000.0));
	vec3 c = OUTPUT_IS_SRGB ? vcol : srgb_to_linear(vcol);
	float coverage = 1.0;
	if (part >= 0.0) {
		float r = length(uv);
		if (part > 3.5) {
			// Seed disk with a darker edge and small flecks of pollen.
			coverage = step(r, 0.87);
			float grain = fract(52.982 * fract(dot(floor(uv * 8.0), vec2(0.0671, 0.00584))));
			c *= vec3(0.79, 0.59, 0.36) * (1.0 - 0.47 * smoothstep(0.42, 0.88, r));
			c *= 1.0 + near_d * (grain - 0.5) * 0.48;
		} else if (part > 1.5) {
			float reach = part < 2.5 ? 0.98 : 0.78;
			float outline = 0.81;
			float vein = 0.0;
			if (near_d > 0.0) {
				float angle = atan(uv.y, uv.x + 0.00001);
				float ray = fract(angle * lobes / TAU + 0.5) - 0.5;
				float width = abs(ray) * 2.0;
				float tip = sqrt(max(0.0, 1.0 - width * width));
				float scallop = mix(0.27, reach, tip) + 0.042 * sin(angle * 3.0);
				outline = mix(outline, scallop, near_d);
				vein = near_d * (0.13 * cos(ray * TAU) - 0.09 * exp(-width * 14.0));
			}
			coverage = step(r, outline);
			float throat = smoothstep(0.20, 0.83, r);
			c *= mix(vec3(0.46, 0.34, 0.20), vec3(0.78, 0.79, 0.80), throat) * (1.0 + vein);
		} else if (part > 0.5) {
			float width = 1.0 - uv.x * uv.x;
			coverage = step(abs(uv.y), width);
			c *= 0.70 + 0.20 * uv.x + 0.24 * exp(-abs(uv.y) * 15.0);
		} else {
			c *= 0.78 + 0.20 * (1.0 - uv.x * uv.x);
		}
	}
	ALPHA = coverage;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	c *= cloud_light(wpos);
	ALBEDO = c;
	ROUGHNESS = mix(0.91, 0.81, pet);
	SPECULAR = 0.11;
	// Petals are thin and glow when backlit.
	vec3 sun_v = mat3(VIEW_MATRIX) * sun_dir;
	float toward = max(dot(-VIEW, sun_v), 0.0);
	BACKLIGHT = c * (mix(0.27, 0.37, pet) + toward * toward * toward * mix(0.5, 0.8, pet));
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = clamp(ALBEDO, vec3(0.0), vec3(2.0));
	BACKLIGHT = clamp(BACKLIGHT, vec3(0.0), vec3(2.0));
}
