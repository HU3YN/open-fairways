// Trees and shrubs. Leaves are matte, glow slightly when the sun is behind
// them and sway in the wind; bark does not move.
// Vertex colour alpha = 1 for leaves, 0 for bark.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;

uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wind_strength = 0.4;
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap;
// Leaves closer than this to the camera dissolve so the view never ends up
// inside a dark canopy.
uniform bool bark_detail = false;
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_roughness : filter_linear_mipmap, repeat_enable;

uniform float near_fade = 6.0;
// Where the leaf texture on crown cores fades out (Claude, round 16: the
// laptop renderer brings this in closer to save fill cost).
uniform vec2 core_detail = vec2(52.0, 155.0);

varying float cam_dist;
varying vec3 plant_pos;
varying vec3 fwpos;

#include "res://shaders/cloud_shadow.gdshaderinc"
#include "res://shaders/wind_gust.gdshaderinc"

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	plant_pos = VERTEX;
	float leaf = COLOR.a;
	// A little yellow in sun-grown shoots, cooler inner growth.
	float shoot = smoothstep(-0.3, 0.8, NORMAL.y);
	COLOR.rgb *= mix(vec3(1.0), mix(vec3(0.90, 0.95, 1.02), vec3(1.09, 1.04, 0.92), shoot), leaf);
	// A few leaf vertices have no usable normal; lighting them gave NaN
	// pixels that the glow blew up into small black squares.
	if (!(dot(NORMAL, NORMAL) > 1e-8)) {
		NORMAL = vec3(0.0, 1.0, 0.0);
	}
	// Break the repeated spherical crown outlines without moving wood.
	if (leaf > 0.5) {
		float phase = dot(VERTEX, vec3(2.3, 3.52, 1.18));
		float amplitude = min(1.0, max(0.0, VERTEX.y) * 0.28);
		if (UV.x < 0.0) {
			VERTEX += NORMAL * (sin(phase) * 0.22 - 0.13) * amplitude;
		}
		float tint = sin(dot(MODEL_MATRIX[3].xz, vec2(0.971, 0.367)));
		COLOR.rgb *= mix(vec3(0.72, 0.89, 1.04), vec3(1.15, 1.02, 0.78), tint * 0.5 + 0.5);
		COLOR.rgb *= 1.0 + 0.12 * sin(phase);
	}
	// Break up repeated crowns. Keep the trunk fixed and ease the
	// displacement in above the lower limbs, matching both LODs.
	vec2 seed = MODEL_MATRIX[3].xz;
	vec2 lean = sin(vec2(dot(seed, vec2(0.33, 0.72)), dot(seed, vec2(0.57, -0.23))));
	float crown_height = max(0.0, VERTEX.y - 1.6);
	// Keep each tree's growing habit stable across the near/far swap.
	// Move branches and leaf cards together while leaving the trunk base fixed.
	float habit = sin(dot(seed, vec2(1.73, 0.814)) + 1.1);
	float crown = smoothstep(0.0, 3.8, crown_height);
	vec2 branch = VERTEX.xz;
	float lobe = sin(dot(branch, vec2(0.86, 0.41)) + lean.x * 3.0)
			* cos(dot(branch, vec2(0.26, -0.77)) + lean.y * 2.8);
	VERTEX.xz *= 1.0 + crown * (vec2(0.12, -0.065) * habit + lobe * 0.065);
	VERTEX.y += crown * (0.57 * lobe - 0.085 * habit * (VERTEX.y - 4.8));
	float underside = smoothstep(2.0, 8.0, VERTEX.y + 1.1 * lobe);
	COLOR.rgb *= mix(vec3(1.0), mix(vec3(0.67, 0.73, 0.72), vec3(1.03, 1.01, 0.92), underside), leaf * smoothstep(1.7, 3.6, VERTEX.y));
	VERTEX.xz += lean * (0.084 * crown_height);
	VERTEX.y += 0.067 * dot(lean, VERTEX.xz) * smoothstep(0.0, 2.0, crown_height);
	float hfac = max(VERTEX.y, 0.0);
	float ph = wp.x * 0.21 + wp.z * 0.17;
	float sway = sin(TIME * 1.3 + ph) * 0.6 + sin(TIME * 2.7 + ph * 2.1) * 0.25;
	// Gusts use the tree's base position, so the whole crown leans together
	// as a band of wind passes, and the leaves toss harder.
	vec3 base = MODEL_MATRIX[3].xyz;
	float g = wind_gust(base.xz, wind_dir, wind_strength);
	vec3 push = vec3(wind_dir.x, 0.0, wind_dir.y) * ((0.4 + sway) * wind_strength * 0.012 + g * (0.006 + wind_strength * 0.02)) * hfac;
	push += vec3(sin(TIME * 3.1 + VERTEX.y * 3.0 + ph), 0.0, cos(TIME * 2.5 + VERTEX.x * 3.0)) * 0.025 * leaf * wind_strength * (1.0 + g * 1.8);
	// Convert the world-space push into the instance's local space.
	VERTEX += (inverse(mat3(MODEL_MATRIX)) * push) * (0.3 + leaf * 0.7);
	fwpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	cam_dist = length(fwpos - CAMERA_POSITION_WORLD);
}

// Vertex colours are stored as normal (sRGB) colours, but lighting works in
// linear space, so convert them first. Without this, leaves look pale.
vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	// Normals that cancel out across a leaf card (cull is off) can come out
	// as NaN here; face the camera instead.
	// (Round 25, from the art notes: written as "not long enough" rather
	// than isnan, since a NaN fails every comparison and some shader
	// compilers drop isnan as never true. A NaN that got through broke the
	// screen-space light into coloured squares in far tree lines on Ultra.)
	if (!(dot(NORMAL, NORMAL) > 0.25)) {
		NORMAL = VIEW;
	}
	// The laptop renderer works in sRGB already (OUTPUT_IS_SRGB), so the
	// conversion there would darken the leaves to brown.
	vec3 base = OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb);
	// Leaf cards have UVs in 0..1; everything else has UV = -1 (solid).
	float a = 1.0;
	float rough = mix(0.95, 0.88, COLOR.a);
	float cavity = 1.0;
	if (UV.x >= 0.0) {
		vec4 t = texture(leaf_tex, UV);
		// Undo the black border in partially covered leaf mips.
		base *= min(t.rgb / max(t.a, 0.38), vec3(1.0));
		base *= mix(0.90, 1.05, UV.y);
		a = t.a;
	} else if (COLOR.a > 0.5) {
		// Project the leaf clusters onto the canopy core. Open small
		// gaps at grazing angles to break the hard edge of the hull.
		float detail_fade = 1.0 - smoothstep(core_detail.x, core_detail.y, cam_dist);
		// (Claude, round 16: same look, but the two leaf lookups are
		// skipped past core_detail.y where detail_fade is 0 and they add nothing.)
		if (detail_fade > 0.0) {
			vec2 crown = vec2(plant_pos.x + plant_pos.z * 0.72, plant_pos.y + plant_pos.z * 0.39);
			float scale = 1.16;
			vec2 uv = crown * scale;
			vec4 leaves = textureGrad(leaf_tex, fract(uv), dFdx(uv), dFdy(uv));
			vec2 other = vec2(crown.y - crown.x, crown.y + crown.x) * 0.36;
			float clump = textureGrad(leaf_tex, fract(other), dFdx(other), dFdy(other)).a;
			float density = leaves.a + clump * 0.76;
			float edge = 1.0 - smoothstep(0.08, 0.65, abs(dot(NORMAL, VIEW)));
			a = 1.0 - edge * detail_fade * (1.0 - smoothstep(0.03, 0.37, density));
			base *= mix(vec3(0.95), vec3(0.82, 0.89, 0.89) + vec3(0.52, 0.44, 0.29) * density, detail_fade);
		} else {
			base *= 0.95;
		}
	} else if (bark_detail && cam_dist < 32.0) {
		// Two vertical projections keep the grain upright around the trunk.
		vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float k = (1.0 - smoothstep(12.0, 32.0, cam_dist)) * (1.0 - smoothstep(0.77, 1.0, abs(n.y)));
		float side = smoothstep(0.25, 0.75, n.x * n.x);
		vec2 u = fwpos.xy * vec2(0.92, -0.64);
		vec2 v = fwpos.zy * vec2(0.92, -0.64);
		vec3 bark = mix(texture(bark_albedo, u).rgb, texture(bark_albedo, v).rgb, side);
		vec3 mean = OUTPUT_IS_SRGB ? vec3(0.35, 0.27, 0.20) : vec3(0.105, 0.066, 0.038);
		vec3 detail = clamp(bark / mean, vec3(0.28), vec3(1.85));
		base *= mix(vec3(1.0), detail, k * 0.76);
		cavity -= k * 0.31 * (1.0 - smoothstep(0.35, 0.97, detail.g));
		vec2 a_xy = texture(bark_normal, u).rg * 2.0 - 1.0;
		vec2 b_xy = texture(bark_normal, v).rg * 2.0 - 1.0;
		vec3 slope = mix(vec3(a_xy, 0.0), vec3(0.0, b_xy.y, b_xy.x), side);
		slope -= n * dot(n, slope);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * slope * (0.65 * k));
		float r = mix(texture(bark_roughness, u).r, texture(bark_roughness, v).r, side);
		rough = mix(rough, clamp(r, 0.73, 1.0), k);
	} else if (cam_dist < 18.0) {
		// Trunk-local fluting for unwrapped solid bark.
		float phase = dot(plant_pos.xz, vec2(78.0, 51.0)) + 1.7 * sin(plant_pos.y * 3.0 + plant_pos.z * 9.0);
		float furrow = abs(sin(phase) + 0.35 * cos(phase * 2.7));
		base *= 1.0 - 0.26 * (1.0 - smoothstep(0.02, 0.35, furrow)) * (1.0 - smoothstep(5.0, 18.0, cam_dist));
	}
	// Screen-door fade: a fixed dither pattern drops more pixels the closer
	// the leaves are, which keeps the cheap alpha-scissor (no sorting).
	float fade = smoothstep(near_fade * 0.4, near_fade, cam_dist);
	float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	a *= step(dith, fade) * step(0.5, COLOR.a) + (1.0 - step(0.5, COLOR.a));
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	// Never hand the lighting a NaN colour (see the normal check above).
	if (!(dot(base, base) >= 0.0)) {
		base = vec3(0.05, 0.08, 0.04);
	}
	ALBEDO = base * cloud_light(fwpos);
	ROUGHNESS = rough;
	AO = cavity;
	// Light through thin leaves is strongest on the grazing edge.
	float grazing = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	RIM = grazing * COLOR.a * 0.11;
	RIM_TINT = 0.82;
	SPECULAR = mix(0.09, 0.14, COLOR.a);
	BACKLIGHT = base * 0.36 * COLOR.a;
}
