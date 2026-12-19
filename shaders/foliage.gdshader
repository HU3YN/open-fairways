// Trees and shrubs. Leaves are matte, glow slightly when the sun is behind
// them and sway in the wind; bark does not move.
// Vertex colour alpha = 1 for leaves, 0 for bark.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;

uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wind_strength = 0.4;
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap;
// Conifer sprays (UV v below 0; see tools/blender_conifers.py).
uniform sampler2D needle_tex : source_color, filter_linear_mipmap;
// Leaves closer than this to the camera dissolve so the view never ends up
// inside a dark canopy.
uniform float near_fade = 6.0;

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
	// (Written as "not long enough" rather than isnan: a NaN fails every
	// comparison, and some shader compilers drop isnan as never true. A
	// NaN that got through broke the screen-space light into coloured
	// squares in far tree lines on Ultra.)
	if (!(dot(NORMAL, NORMAL) > 0.25)) {
		NORMAL = VIEW;
	}
	// The laptop renderer works in sRGB already (OUTPUT_IS_SRGB), so the
	// conversion there would darken the leaves to brown.
	vec3 base = OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb);
	// Leaf cards have UVs in 0..1; everything else has UV = -1 (solid).
	float a = 1.0;
	if (UV.x >= 0.0 && UV.y < 0.0) {
		vec4 t = texture(needle_tex, vec2(UV.x, -UV.y));
		base *= t.rgb;
		a = t.a;
	} else if (UV.x >= 0.0) {
		vec4 t = texture(leaf_tex, UV);
		base *= t.rgb;
		base *= mix(0.90, 1.05, UV.y);
		a = t.a;
	} else if (COLOR.a < 0.5 && cam_dist < 18.0) {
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
	ROUGHNESS = mix(0.9, 0.78, COLOR.a);
	SPECULAR = mix(0.15, 0.25, COLOR.a);
	BACKLIGHT = base * 0.55 * COLOR.a;
}
