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
// Round 80: the sun (direction toward it, world space; colour x energy),
// set by Atmosphere. With no sun given the leaves light as before.
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_light = vec3(0.0);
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
	COLOR.rgb *= mix(vec3(1.0), mix(vec3(0.76, 0.82, 0.80), vec3(1.03, 1.01, 0.92), underside), leaf * smoothstep(1.7, 3.6, VERTEX.y));
	VERTEX.xz += lean * (0.084 * crown_height);
	VERTEX.y += 0.067 * dot(lean, VERTEX.xz) * smoothstep(0.0, 2.0, crown_height);
	// Round 80: wind in three layers, all after the crown shaping above
	// (TreeFactory.crown_bend mirrors only that shaping, not the sway, so
	// the ball's crown spheres still match):
	// 1. the whole tree sways slowly and a little, bending like a
	//    cantilever (nothing at the root, most at the top), leaning
	//    downwind with the wind's strength and further in each gust;
	// 2. limbs bob at about half a second, each part of the crown in its own
	//    rhythm, more the further it reaches from the trunk (wood and the
	//    leaves on it move together, so leaves stay on their branches);
	// 3. leaves flutter fast and small, and their normals shimmer with it,
	//    so the light twinkles across a crown in a breeze.
	// Even on a still day the air moves a little.
	float hfac = max(VERTEX.y, 0.0);
	vec3 base = MODEL_MATRIX[3].xyz;
	float air = 0.06 + wind_strength;
	float ph = dot(base.xz, vec2(0.21, 0.17));
	// Gusts use the tree's base position, so the whole crown leans together
	// as a band of wind passes, and the leaves toss harder.
	float g = wind_gust(base.xz, wind_dir, wind_strength);
	vec3 down_wind = vec3(wind_dir.x, 0.0, wind_dir.y);
	vec3 cross_wind = vec3(-wind_dir.y, 0.0, wind_dir.x);
	float hn = hfac * 0.125;
	float bend = hn * hn;
	float slow = sin(TIME * 0.62 + ph) * 0.65 + sin(TIME * 1.17 + ph * 1.6) * 0.35;
	float tree_lean = air * (0.05 + 0.035 * slow) + g * (0.03 + 0.15 * wind_strength);
	vec3 push = (down_wind * tree_lean + cross_wind * (sin(TIME * 0.83 + ph * 1.3) * air * 0.018)) * bend;
	float reach = min(length(VERTEX.xz) * 0.333, 1.4);
	float bph = dot(VERTEX, vec3(0.47, 0.31, 0.39)) + ph * 2.0;
	float limb = sin(TIME * 2.6 + bph) * 0.7 + sin(TIME * 4.3 + bph * 1.4) * 0.3;
	// Shrubs have no trunk: their whole clump tosses like a crown.
	float limber = max(crown, 0.6 * smoothstep(0.3, 1.2, hfac));
	push += (vec3(0.0, 0.7, 0.0) + down_wind * 0.5) * (limb * limber * reach * air * (0.045 + 0.06 * g));
	// Convert the world-space push into the instance's local space.
	VERTEX += inverse(mat3(MODEL_MATRIX)) * push;
	if (leaf > 0.5) {
		float fph = dot(VERTEX, vec3(4.7, 3.9, 5.3)) + ph * 5.0;
		float flick = sin(TIME * 9.0 + fph) * 0.6 + sin(TIME * 14.3 + fph * 1.7) * 0.4;
		float flutter = min(air, 1.0) * (1.0 + 1.6 * g);
		VERTEX += NORMAL * (flick * flutter * (UV.x >= 0.0 ? 0.022 : 0.008));
		vec3 tilt = vec3(sin(fph * 1.31), cos(fph * 0.77), sin(fph * 0.53 + 1.0));
		NORMAL = normalize(NORMAL + tilt * (flick * flutter * 0.2));
	}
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
	// Round 80: leaf normals point out of the crown. With culling off, the
	// renderer turns a card's normal round when its back faces the camera,
	// so about half the cards lit as if they faced into the crown: random
	// dark cards on the sunny side, and a black underside. Keep the
	// crown's own normal on both sides of a leaf.
	if (COLOR.a > 0.5 && !FRONT_FACING) {
		NORMAL = -NORMAL;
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
	// Round 80: far tree lines take on the air's tone: a little lighter and
	// less saturated with distance (the sky's light on many leaf tops),
	// instead of the same dark green as a tree at the tee.
	float far = smoothstep(90.0, 420.0, cam_dist);
	float lum = dot(base, vec3(0.30, 0.59, 0.11));
	base = mix(base, vec3(lum) * vec3(0.94, 1.0, 1.05), far * 0.28) * (1.0 + 0.2 * far);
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
	// Round 83: seen from under a crown, its leaves sat at about black (RGB
	// near (0,2,0)): the dark core colour (TreeFactory shades the lower
	// crown and the core darker), the underside tint above, and almost no
	// sky light on a leaf facing down. Real undersides are shaded but still
	// green, lit by the sunny grass and the light through the leaves above.
	// So only when looking up into a crown, raise its darkest leaves to a
	// shaded-green floor (brighter ones keep their colour) and give them a
	// soft green glow of their own below (with the bounce further down),
	// most on leaves facing down. From the side or above nothing changes,
	// so a crown keeps its dark core and its depth in normal views.
	vec3 nw = mat3(INV_VIEW_MATRIX) * NORMAL;
	float below = clamp(-nw.y, 0.0, 1.0);
	float look_up = smoothstep(0.15, 0.6, -(mat3(INV_VIEW_MATRIX) * VIEW).y);
	float under = look_up * (0.4 + 0.6 * below) * COLOR.a;
	float lum0 = dot(base, vec3(0.30, 0.59, 0.11));
	float floor_lum = OUTPUT_IS_SRGB ? 0.12 : 0.014;
	base *= mix(1.0, clamp(floor_lum / max(lum0, 0.003), 1.0, 2.6), under);
	ALBEDO = base * cloud_light(fwpos);
	ROUGHNESS = rough;
	AO = cavity;
	// Light through thin leaves is strongest on the grazing edge.
	float grazing = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	RIM = grazing * COLOR.a * 0.11;
	RIM_TINT = 0.82;
	// Round 80: leaves are translucent. Looking toward the sun, the
	// crown's thin edges on its sunny side glow yellow-green with light
	// coming through them, while the near side (in the crown's own shade)
	// stays dark. The waxy sheen is turned down then, so the edges glow
	// green instead of grey.
	vec3 sun_v = mat3(VIEW_MATRIX) * sun_dir;
	float toward = max(dot(-VIEW, sun_v), 0.0);
	SPECULAR = mix(0.09, 0.14, COLOR.a) * (1.0 - 0.75 * toward * COLOR.a);
	BACKLIGHT = base * 0.36 * COLOR.a;
	float edge = 1.0 - abs(dot(NORMAL, VIEW));
	float sunny_side = smoothstep(-0.25, 0.45, dot(nw, sun_dir));
	float through = toward * toward * toward * (0.2 + edge * edge) * sunny_side;
	// The underside of a crown is lit by the sunny grass around it, not
	// only by the sky (which a down-facing leaf barely sees), so it is
	// dark green, not black: a soft bounce of the leaf's own hue at a
	// fixed fraction of the sunlight, strongest on leaves facing down.
	float alb_lum = dot(ALBEDO, vec3(0.30, 0.59, 0.11));
	vec3 hue = min(ALBEDO / max(alb_lum, 0.004), vec3(2.5)) * vec3(0.92, 1.04, 0.7);
	float sun_lum = dot(sun_light, vec3(0.30, 0.59, 0.11)) * max(sun_dir.y, 0.0);
	vec3 bounce = hue * (sun_lum * (OUTPUT_IS_SRGB ? 0.05 : 0.009) * (0.15 + 0.85 * below + 1.6 * under));
	// Round 83: and from below, a shaded-green floor of its own: the leaf's
	// hue half-desaturated (the bounce above alone came out as pure, nearly
	// black green), in step with the sun so a dim sky keeps it dim.
	vec3 shade = mix(vec3(1.0), hue, 0.5);
	bounce += shade * (sun_lum * (OUTPUT_IS_SRGB ? 0.16 : 0.16 * 0.14) * under);
	EMISSION = COLOR.a * (bounce + ALBEDO * sun_light * (through * vec3(0.95, 0.85, 0.32)));
}
