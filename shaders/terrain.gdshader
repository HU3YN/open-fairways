// Ground shader for every hole.
//
// The hole's shapes (fairway, green, bunkers, tee, ponds) are passed in as
// uniform arrays. Each pixel works out how far it is from every shape and
// picks the ground colour from that, which gives perfectly crisp, smooth
// edges at any distance. The maths matches HoleLayout in GDScript, so the
// ball physics and the colours agree.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 fair[32];
uniform int fair_n = 0;
uniform vec4 green_e[2];
uniform vec2 green_cs[2];   // cos and sin of each green's angle (worked out once on the CPU, not per pixel)
uniform vec4 bunker_e[24];
uniform vec2 bunker_cs[24];
uniform int bunker_n = 0;
uniform vec4 pond_e[6];
uniform vec2 pond_cs[6];
uniform int pond_n = 0;
uniform vec4 tee_box;
uniform float tee_angle;
uniform vec2 pin;
uniform vec2 hole_dir = vec2(0.0, 1.0);
uniform bool waste_on = false;
uniform float fringe_w = 1.4;

uniform vec3 rough_col : source_color;
uniform vec3 rough2_col : source_color;
uniform vec3 fairway_col : source_color;
uniform vec3 green_col : source_color;
uniform vec3 sand_col : source_color;
uniform vec3 rock_col : source_color;
uniform vec3 waste_col : source_color;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_nm : hint_normal, filter_linear_mipmap, repeat_enable;

// Putting read: grid with dots that flow downhill.
uniform bool grid_on = false;
uniform vec2 grid_center;
uniform float grid_radius = 18.0;

#include "res://shaders/cloud_shadow.gdshaderinc"
#include "res://shaders/ground_ao.gdshaderinc"

// Art ground textures (SurfaceArt): fine detail laid over the course
// colours. Layers: 0 green, 1 fairway, 2 fringe, 3 rough, 4 bunker,
// 5 dirt, 6 rock.
uniform bool art_on = false;
uniform sampler2DArray art_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray art_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray art_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform float art_scale[7];
uniform float art_strength[7];
uniform float art_far = 70.0;
// Laptop: colour detail only (one texture read per ground type, not three).
uniform bool art_lite = false;

// Off when the 3D cup model is placed at the pin.
uniform bool draw_cup = true;
// Round 70: the colour shift of the first cut and the rough (see "dye"
// below). HoleWorld sets them per graphics level; Ultra keeps these.
uniform vec3 fringe_dye = vec3(0.57, 0.68, 1.06);
uniform vec3 rough_dye = vec3(0.568, 0.58, 1.17);

varying vec3 wpos;
varying vec3 wnorm;
// Per-vertex shape channels baked by Terrain (CUSTOM0): x = extra bunkers,
// y = chipping areas, z = middle/forward tee pads (signed distances in
// metres, 50 = far away), w = mowing band that follows the route.
varying vec4 feat;

// cs = (cos, sin) of the ellipse's angle.
float ellipse_sdf(vec2 p, vec4 e, vec2 cs) {
	vec2 d = p - e.xy;
	vec2 q = vec2(cs.x * d.x + cs.y * d.y, -cs.y * d.x + cs.x * d.y) / e.zw;
	float k0 = length(q);
	float k1 = length(q / e.zw);
	return k1 < 1e-6 ? -min(e.z, e.w) : k0 * (k0 - 1.0) / k1;
}

float fairway_sdf(vec2 p) {
	float best = 1e9;
	for (int i = 0; i < 31; i++) {
		if (i >= fair_n - 1) break;
		vec4 a = fair[i];
		vec4 b = fair[i + 1];
		vec2 ab = b.xy - a.xy;
		float t = clamp(dot(p - a.xy, ab) / dot(ab, ab), 0.0, 1.0);
		best = min(best, length(p - a.xy - ab * t) - mix(a.z, b.z, t));
	}
	if (fair_n == 1) best = length(p - fair[0].xy) - fair[0].z;
	return best;
}

float tee_sdf(vec2 p) {
	vec2 d = p - tee_box.xy;
	float c = cos(tee_angle);
	float s = sin(tee_angle);
	vec2 q = abs(vec2(c * d.x + s * d.y, -s * d.x + c * d.y));
	float r = 2.5;
	vec2 b = tee_box.zw - vec2(r);
	vec2 o = max(q - b, vec2(0.0));
	return length(o) + min(max(q.x - b.x, q.y - b.y), 0.0) - r;
}

// Must match HoleLayout.first_cut_width().
float first_cut_width(vec2 p) {
	return 1.9 + 0.35 * sin(p.x * 0.13 + p.y * 0.07) * cos(p.y * 0.11 - p.x * 0.05);
}

float waste_threshold(vec2 p) {
	return 15.0 + 5.0 * sin(p.x * 0.045) * cos(p.y * 0.038) + 3.0 * sin(p.x * 0.11 + p.y * 0.07);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	feat = CUSTOM0;
	// The ground has no UVs, so build a tangent frame for the detail normal map.
	TANGENT = normalize(cross(NORMAL, vec3(0.0, 0.0, 1.0)));
	BINORMAL = normalize(cross(TANGENT, NORMAL));
}

// Mix with an antialiased edge: 1 inside the shape, 0 outside.
float inside(float sdf) {
	float w = max(fwidth(sdf), 0.02);
	return 1.0 - smoothstep(-w, w, sdf);
}

// Moves amt of every layer's weight onto one layer (same blend as the
// colours, so each pixel's texture follows its ground type).
void art_mix(inout float w[7], int layer, float amt) {
	for (int i = 0; i < 7; i++) {
		w[i] *= 1.0 - amt;
	}
	w[layer] += amt;
}

uniform float reflection_level = -10000.0;
void fragment() {
	// Only the mirror camera excludes layer 20. Hide the submerged
	// ground that would otherwise block its view of the far shore.
#ifdef WATER_MIRROR
	// Claude: compiled only where the reflection runs (Ultra on Forward+
	// with water on the hole), so the other settings keep an opaque ground
	// shader with no discard.
	if ((CAMERA_VISIBLE_LAYERS & 524288u) == 0u && wpos.y < reflection_level) {
		discard;
	}
#endif
	vec2 p = wpos.xz;
	float aw[7] = float[7](0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0);
	// Screen-space derivatives, taken here so textures read inside the
	// branches below still pick the right mip level.
	vec2 dpx = dFdx(p);
	vec2 dpy = dFdy(p);
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);

	// Shared noise.
	float n_big = texture(noise_tex, p * 0.0071).r;
	float n_mid = texture(noise_tex, p * 0.041 + vec2(0.3, 0.7)).r;
	float n_fine = texture(noise_tex, p * 0.37).r;
	float n_tiny = texture(noise_tex, p * 2.3).r;
	float n_huge = texture(noise_tex, p * 0.0023 + vec2(0.61, 0.17)).r;

	// Shape distances. The fairway edge gets a little noise so the mown
	// line isn't a perfect vector curve, as real mowing never is.
	float fw = fairway_sdf(p) + (n_fine - 0.5) * 0.35 + (n_mid - 0.5) * 0.5;
	float gd = min(ellipse_sdf(p, green_e[0], green_cs[0]), ellipse_sdf(p, green_e[1], green_cs[1]));
	// Bunker and pond distances only matter within a few metres of their
	// edge (every use below saturates by then), so a pixel far from one
	// takes the cheap circle distance, a safe lower bound, and skips the
	// ellipse maths. Same picture, much less work per pixel.
	float bd = 1e9;
	for (int i = 0; i < 24; i++) {
		if (i >= bunker_n) break;
		vec4 e = bunker_e[i];
		float lb = length(p - e.xy) - max(e.z, e.w);
		bd = min(bd, lb > 8.0 ? lb : ellipse_sdf(p, e, bunker_cs[i]));
	}
	bd = min(bd, feat.x);
	float pd = 1e9;
	for (int i = 0; i < 6; i++) {
		if (i >= pond_n) break;
		vec4 e = pond_e[i];
		float lb = length(p - e.xy) - max(e.z, e.w);
		pd = min(pd, lb > 8.0 ? lb : ellipse_sdf(p, e, pond_cs[i]));
	}
	float td = min(tee_sdf(p), feat.z);
	float cd = feat.y;


	// Rough: patchy, two tones.
	vec3 col = mix(rough_col, rough2_col, smoothstep(0.35, 0.75, n_big));
	col *= 0.86 + 0.22 * n_mid + 0.08 * (n_tiny - 0.5);
	// Broad dry and lush patches, tens of metres across, like real turf
	// that gets uneven water. Dry leans straw-yellow, lush leans deep green.
	float dry = smoothstep(0.55, 0.78, n_huge);
	float lush = 1.0 - smoothstep(0.22, 0.42, n_huge);
	col = mix(col, col * vec3(1.1, 1.04, 0.76), dry * 0.3);
	col = mix(col, col * vec3(0.86, 0.96, 0.84), lush * 0.4);
	// Tussocks: a mid-sized mottle of darker and lighter clumps so unmown
	// ground reads as long grass from a distance, not a smooth carpet.
	float tuss = texture(noise_tex, p * 0.16 + vec2(0.13, 0.41)).r;
	col *= 0.91 + 0.16 * tuss;
	float rough_amt = 1.0;

	// Desert waste areas.
	if (waste_on) {
		float wt = waste_threshold(p);
		float wm = smoothstep(wt - 1.5, wt + 1.5, fw) * smoothstep(10.0, 13.0, gd) * smoothstep(6.0, 9.0, td);
		// Dry washes collect darker gravel in branching streaks. Keep
		// the raked bunkers distinct from the iron-rich waste ground.
		float wash = abs(2.0 * n_mid - 1.0 + 0.19 * (tuss - 0.5));
		float gravel = 1.0 - smoothstep(0.02, 0.42, wash);
		vec3 oxide = mix(vec3(0.89, 0.81, 0.75), vec3(0.68, 0.49, 0.38),
			0.18 * gravel + 0.82 * smoothstep(0.21, 0.72, n_big));
		vec3 wc = waste_col * (OUTPUT_IS_SRGB ? oxide : oxide * oxide);
		wc *= 0.91 + 0.145 * (n_fine - 0.5) + 0.12 * (n_tiny - 0.5);
		// Scattered dry tufts on the sand.
		wc = mix(wc, rough2_col * 0.8, smoothstep(0.62, 0.7, n_fine) * 0.6);
		col = mix(col, wc, wm);
		art_mix(aw, 5, wm);
	}

	// Mowing stripes: bands across the hole. Real stripes look light or dark
	// depending on which way you look at them, so we use the view direction.
	vec2 sdir = normalize(hole_dir);
	vec2 sperp = vec2(-sdir.y, sdir.x);
	// The pattern (stripes, diagonal, checkerboard or chevron, per course)
	// is baked per vertex by Terrain and follows the hole round doglegs.
	float band = feat.w;
	vec3 view_dir = normalize(wpos - CAMERA_POSITION_WORLD);
	float vlook = dot(normalize(view_dir.xz + vec2(1e-4)), sdir);
	float stripe = smoothstep(-0.15, 0.15, band) * 2.0 - 1.0;
	float stripe_fade = 1.0 - smoothstep(120.0, 400.0, dist_cam) * 0.5;

	// First cut (a slightly shorter ring of rough around the fairway and
	// around each green's collar). Same widths as the ball physics.
	float first_cut = max(inside(fw - first_cut_width(p)), inside(gd - fringe_w - 1.6));
	vec3 fc_col = mix(rough_col, fairway_col, 0.55) * (0.93 + 0.12 * n_mid);
	// Ring cuts: the first cut round a green is mown in laps that follow
	// its outline, so it shows concentric light and dark bands.
	float gring = sin(gd * 3.14159 / 1.6);
	fc_col *= 1.0 + 0.05 * (smoothstep(-0.3, 0.3, gring) * 2.0 - 1.0) * inside(gd - fringe_w - 1.6) * stripe_fade;
	col = mix(col, fc_col, first_cut * 0.9);
	art_mix(aw, 2, first_cut * 0.6);
	// Where the longer first cut meets the fairway it stands up in a crisp,
	// darker line.
	float cut_edge = inside(fw - 0.4) * (1.0 - inside(fw)) * (1.0 - smoothstep(60.0, 220.0, dist_cam) * 0.6);
	col *= 1.0 - 0.16 * cut_edge;

	// Fairway.
	float fm = inside(fw);
	vec3 fcol = fairway_col * (0.948 + 0.074 * n_mid + 0.08 * (n_fine - 0.5) + 0.06 * (n_tiny - 0.5));
	// Mown turf is a touch less saturated than the raw paint colour.
	fcol = mix(vec3(dot(fcol, vec3(0.3, 0.59, 0.11))), fcol, 0.93) * 0.96;
	fcol *= 1.0 + 0.101 * stripe * (0.5 + 0.5 * vlook) * stripe_fade;
	// Slightly darker, longer grass along the fairway edge.
	fcol *= mix(0.9, 1.0, smoothstep(0.0, 1.6, -fw));
	// Fairways get the same broad watering patches, more gently.
	fcol = mix(fcol, fcol * vec3(1.08, 1.03, 0.8), dry * 0.3);
	fcol = mix(fcol, fcol * vec3(0.9, 0.97, 0.88), lush * 0.3);
	col = mix(col, fcol, fm);
	art_mix(aw, 1, fm);
	rough_amt = mix(rough_amt, 0.0, max(fm, first_cut * 0.5));

	// Chipping areas: shaved like a fairway, mown in a looser diagonal
	// pattern and a touch paler where they run off the green.
	float cm = inside(cd) * (1.0 - fm);
	float cband = sin(dot(p, normalize(sdir + sperp)) * 3.14159 / 3.5);
	vec3 ccol = mix(fairway_col, green_col, 0.3) * (0.95 + 0.1 * n_mid + 0.05 * (n_fine - 0.5));
	ccol = mix(vec3(dot(ccol, vec3(0.3, 0.59, 0.11))), ccol, 0.92) * 0.98;
	ccol *= 1.0 + 0.06 * (smoothstep(-0.2, 0.2, cband) * 2.0 - 1.0) * stripe_fade;
	ccol = mix(ccol, ccol * vec3(1.06, 1.03, 0.85), dry * 0.3);
	col = mix(col, ccol, cm);
	art_mix(aw, 1, cm);
	rough_amt = mix(rough_amt, 0.0, cm);

	// Tee box.
	float tm = inside(td);
	vec3 tcol = fairway_col * (0.97 + 0.06 * n_mid) * (1.0 + 0.015 * sin(dot(p, sperp) * 1.6));
	col = mix(col, tcol, tm);
	art_mix(aw, 1, tm);
	rough_amt = mix(rough_amt, 0.0, tm);

	// Fringe and green, with finer stripes the other way.
	float frm = inside(gd - fringe_w);
	// Collar: a lighter, slightly longer ring around the green, mown in
	// two laps (an inner and an outer ring of different shade).
	float collar_lap = smoothstep(-0.1, 0.1, gd - fringe_w * 0.5) * 2.0 - 1.0;
	vec3 collar_col = mix(fairway_col, green_col, 0.4) * 1.04 * (0.96 + 0.08 * n_mid);
	collar_col *= 1.0 + 0.045 * collar_lap * (0.5 + 0.5 * vlook) * stripe_fade;
	col = mix(col, collar_col, frm);
	art_mix(aw, 2, frm);
	float gm = inside(gd);
	float gband = sin(dot(p, sperp) * 3.14159 / 2.6);
	float gstripe = smoothstep(-0.2, 0.2, gband) * 2.0 - 1.0;
	float glook = dot(normalize(view_dir.xz + vec2(1e-4)), sperp);
	vec3 gcol = green_col * (0.95 + 0.07 * n_mid + 0.05 * (n_fine - 0.5) + 0.04 * (n_tiny - 0.5));
	gcol = mix(vec3(dot(gcol, vec3(0.3, 0.59, 0.11))), gcol, 0.93) * 0.95;
	gcol *= 1.0 + 0.049 * gstripe * (0.45 + 0.55 * glook);
	// Clean-up lap: the outermost pass of the greens mower runs round the
	// edge, so a thin ring hides the straight stripes there.
	float cleanup = 1.0 - smoothstep(-1.3, -0.9, gd);
	gcol = mix(gcol, green_col * 0.95 * (0.97 + 0.06 * n_mid) * (1.0 - 0.04 * (0.5 + 0.5 * glook)), (1.0 - cleanup) * 0.8);
	col = mix(col, gcol, gm);
	art_mix(aw, 0, gm);
	rough_amt = mix(rough_amt, 0.0, frm);

	// Bunkers: sand with a darker, firmer edge.
	float bm = inside(bd);
	// Grass lip: a shadowed ring just outside the sand.
	float lip = (1.0 - smoothstep(0.0, 0.7, bd)) * (1.0 - bm);
	col *= 1.0 - 0.34 * lip;
	vec3 scol = sand_col * 0.88 * (0.9 + 0.14 * n_fine + 0.08 * (n_tiny - 0.5) + 0.08 * (n_mid - 0.5));
	// The face under the lip is in shade; the floor is bright.
	scol *= mix(0.62, 1.0, smoothstep(0.0, 2.2, -bd));
	// A narrow cut of exposed soil under the turf and a damp sand toe.
	// Vary the exposed height without shifting the playable boundary.
	float face = 1.0 - smoothstep(0.04, 0.11 + n_fine * 0.15, -bd);
	float toe = 1.0 - smoothstep(0.10, 0.56, -bd);
	scol *= mix(vec3(1.0), vec3(0.89, 0.80, 0.67), toe);
	scol *= mix(vec3(1.0), vec3(0.61, 0.49, 0.35), face);
	// Curved rake passes follow the sand perimeter. Fade the teeth
	// as their spacing shrinks to a couple of pixels.
	float rake = bd * 23.0 + n_mid * 4.0;
	float teeth = 1.0 - smoothstep(0.15, 0.48, fwidth(rake));
	scol *= 1.0 + 0.055 * teeth * sin(TAU * rake) * (1.0 - face);
	// Rake lines and footprint-like dimples.
	scol *= 1.0 + 0.024 * sin(bd * 8.6 + n_mid * 2.0) * (1.0 - smoothstep(20.0, 70.0, dist_cam));
	if (bm > 0.0) {
		scol *= 1.0 - 0.06 * smoothstep(0.62, 0.72, textureGrad(noise_tex, p * 0.9, dpx * 0.9, dpy * 0.9).r);
	}
	col = mix(col, scol, bm);
	art_mix(aw, 4, bm);

	// Pond banks: darker damp ground near the water.
	float wet = (1.0 - smoothstep(-1.0, 2.5, pd)) * (1.0 - bm);
	// The dry land of an island green sits inside its pond's ellipse.
	wet *= 1.0 - inside(gd - 7.3) * (1.0 - smoothstep(-4.0, -2.0, pd));
	col = mix(col, col * vec3(0.55, 0.6, 0.5), wet * 0.7);

	// Steep slopes become rock (cliffs), unless it is a prepared surface.
	float steep = 1.0 - smoothstep(0.58, 0.78, wnorm.y);
	steep *= (1.0 - gm) * (1.0 - fm) * (1.0 - bm) * (1.0 - cm) * smoothstep(2.0, 4.5, bd) * (1.0 - first_cut);
	vec2 ruv = vec2(p.x * 0.05, wpos.y * 0.35);
	vec2 rdx = dFdx(ruv);
	vec2 rdy = dFdy(ruv);
	if (steep > 0.0) {
		vec3 rcol = rock_col * (0.75 + 0.35 * n_mid) * (0.85 + 0.3 * smoothstep(0.3, 0.7, textureGrad(noise_tex, ruv, rdx, rdy).r));
		col = mix(col, rcol, steep);
		art_mix(aw, 6, steep);
	}
	// Low coastal ground near sea level turns into beach sand and rock.
	float beach = (1.0 - smoothstep(0.6, 2.2, wpos.y)) * (1.0 - steep);
	col = mix(col, sand_col * 0.92 * (0.9 + 0.15 * n_fine), beach * 0.85);
	art_mix(aw, 4, beach * 0.85);
	float wet_beach = 1.0 - smoothstep(-0.2, 0.5, wpos.y);
	col = mix(col, col * 0.55, wet_beach);

	// Colour comes from the cut and the cultivar. Keep the local course
	// variation, but separate shaded long grass from the clipped surfaces.
	float turf = aw[0] + aw[1] + aw[2] + aw[3];
	vec3 dye = aw[0] * vec3(0.803, 0.792, 1.24)
		+ aw[1] * vec3(0.651, 0.64, 1.261)
		+ aw[2] * fringe_dye
		+ aw[3] * rough_dye;
	dye += aw[4] * vec3(1.08, 1.065, 1.01) + vec3(aw[5] + aw[6]);
	// In Forward+ the surface colour is linear, so apply the equivalent
	// reflectance ratio there. Preserve the course's sand and rock masks.
	col *= OUTPUT_IS_SRGB ? dye : dye * dye;

	// Irrigated turf stays cooler than the perimeter. Blend broad
	// drainage patterns with finer patches of dry, seeded rough.
	float stress = smoothstep(0.43, 0.69, 0.53 * n_big + 0.32 * n_mid + 0.15 * tuss);
	vec3 straw = mix(vec3(0.92, 0.98, 1.01), vec3(1.24, 1.07, 0.89), stress);
	col *= mix(vec3(1.0), OUTPUT_IS_SRGB ? straw : straw * straw,
		aw[3] + 0.32 * aw[2] + 0.12 * aw[1]);

	// A reel mower makes overlapping passes. The tee is cut diagonally
	// in two directions, with a narrow clean-up lap around its apron.
	vec2 along = vec2(dot(p - tee_box.xy, sperp), dot(p - tee_box.xy, sdir));
	vec2 row = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80)) * along;
	vec2 pitch = row / 1.48 + 0.016 * (n_fine - 0.5);
	vec2 footprint = max(fwidth(pitch), vec2(0.012));
	vec2 blade = sin(pitch * 3.14159265);
	vec2 cut = smoothstep(-3.0 * footprint, 3.0 * footprint, blade) * 2.0 - 1.0;
	cut *= 1.0 - smoothstep(vec2(0.22), vec2(0.80), footprint);
	float lap = smoothstep(0.34, 0.41, -td);
	float weave = dot(cut, vec2(0.073, 0.026));
	float roller = 1.0 - smoothstep(0.008, 0.022 + footprint.x, abs(fract(pitch.x) - 0.5));
	roller *= 1.0 - smoothstep(0.025, 0.13, footprint.x);
	float cut_lay = tm * mix(-0.105, weave - roller * 0.052, lap);
	cut_lay += (1.0 - tm) * fm * (1.0 - frm) * stripe * stripe_fade * 0.014;
	cut_lay += gm * gstripe * cleanup * 0.018;
	cut_lay -= (1.0 - smoothstep(0.0, 0.16, abs(gd - fringe_w))) * 0.12;
	// Irregular tufts at three scales keep the surface legible beyond
	// the distance where the individual blades average into a single mip.
	float nap = (n_tiny - 0.5) * 0.22 + (n_fine - 0.5) * 0.17 + (tuss - 0.5) * 0.19;
	float variation = mix(0.30, 0.66, rough_amt) * (1.0 - 0.55 * gm);
	col *= 1.0 + turf * (cut_lay + nap * variation) * (OUTPUT_IS_SRGB ? 1.0 : 1.65);

	// Reel tracks follow individual passes. Thin overlaps at each side
	// and slightly different lay along each pass keep the cut directional.
	float tracks = row.x * 0.676 + 0.008 * n_mid;
	float tracks_px = fwidth(tracks);
	float seam = abs(fract(tracks) - 0.5);
	float pass_edge = 1.0 - smoothstep(0.01, 0.028 + tracks_px, seam);
	float tread = 1.0 - smoothstep(0.006, 0.018 + tracks_px, abs(seam - 0.094));
	float track_vis = 1.0 - smoothstep(0.02, 0.13, tracks_px);
	col *= 1.0 - tm * lap * track_vis * (pass_edge * 0.084 + tread * 0.042);

	// Distinct cool and dry areas across larger slopes, still using the
	// course's surface weights so the palette stops at paths and hazards.
	float moisture = smoothstep(0.28, 0.68, n_big * 0.63 + n_huge * 0.37);
	vec3 growth = mix(vec3(0.89, 0.964, 1.04), vec3(1.09, 1.027, 0.90), moisture);
	col *= mix(vec3(1.0), OUTPUT_IS_SRGB ? growth : growth * growth, turf);

	// Art textures: each ground type's own grass blades, sand grains or
	// stone, as a brightness pattern around its average colour, so the
	// course's colours, stripes and patches stay as they are.
	vec3 art_n = vec3(0.5, 0.5, 1.0);
	float art_r = -1.0;
	float art_k = 0.0;
	if (art_on && dist_cam < art_far) {
		art_k = 1.0 - smoothstep(art_far * 0.55, art_far, dist_cam);
		vec3 det = vec3(0.0);
		vec3 nsum = vec3(0.0);
		float rsum = 0.0;
		float wsum = 0.0;
		for (int i = 0; i < 7; i++) {
			if (aw[i] < 0.02) continue;
			// Stretch the turf's native microtexture to keep blade clusters
			// visible at address. Offset the repeat with broad ground noise.
			float tile = art_scale[i] * (i < 4 ? 0.82 : 1.0);
			vec2 uv = (p + vec2(n_mid, n_big) * 0.34) * tile;
			vec2 ux = dpx * tile;
			vec2 uy = dpy * tile;
			if (i == 6) {
				// Cliffs: wrap round the face (horizontal by x+z, vertical by height).
				uv = vec2(p.x + p.y, -wpos.y) * art_scale[i];
				ux = dFdx(uv);
				uy = dFdy(uv);
			}
			vec3 t = textureGrad(art_albedo, vec3(uv, float(i)), ux, uy).rgb;
			// The blade-scale mip loses contrast at shallow camera angles.
			// Layer a rotated broader sample with matching UV derivatives
			// through that transition. Keep the close normals at native scale.
			if (i < 4 && dist_cam > 1.6) {
				mat2 shift = mat2(vec2(0.168, 0.126), vec2(-0.126, 0.168));
				vec2 patch_uv = shift * uv + vec2(n_mid, n_big) * 0.37;
				vec3 patch_rgb = textureGrad(art_albedo, vec3(patch_uv, float(i)),
					shift * ux, shift * uy).rgb;
				float blend = smoothstep(1.6, 11.0, dist_cam) * 0.45;
				t = mix(t, patch_rgb, blend);
			}
			// The texture's average is its smallest mip level, read here so
			// it is in the same colour space as t on every renderer (the
			// laptop renderer may hand back sRGB values for this array).
			vec3 tavg = textureLod(art_albedo, vec3(0.5, 0.5, float(i)), 12.0).rgb;
			// Mostly brightness (keeps the course's colour saturated), a
			// little of the texture's own colour variation.
			// In the rough, offset the tips against a darker underlayer at
			// low viewing angles. Reuse the albedo for coverage on laptops.
			if (i == 3 && dist_cam < 14.0) {
				vec2 offset = view_dir.xz * 0.037 * tile;
				vec3 roots = textureGrad(art_albedo, vec3(uv + offset, 3.0), ux, uy).rgb;
				float gap = 1.0 - smoothstep(0.54, 1.16, t.g / max(tavg.g, 0.01));
				t = mix(t, 0.67 * roots, gap * (1.0 - smoothstep(5.0, 14.0, dist_cam)) * 0.64);
			}
			vec3 ratio = t / max(tavg, vec3(0.01));
			float lr = dot(t, vec3(0.3, 0.59, 0.11)) / max(dot(tavg, vec3(0.3, 0.59, 0.11)), 0.01);
			det += aw[i] * mix(vec3(1.0), clamp(mix(vec3(lr), ratio, 0.3), vec3(0.35), vec3(2.0)), art_strength[i] * (i < 4 ? 0.99 : 1.0));
			if (!art_lite) {
				nsum += aw[i] * textureGrad(art_normal, vec3(uv, float(i)), ux, uy).rgb;
				rsum += aw[i] * textureGrad(art_rough, vec3(uv, float(i)), ux, uy).r;
			}
			wsum += aw[i];
		}
		if (wsum > 0.0) {
			det /= wsum;
			col *= mix(vec3(1.0), det, art_k);
			if (!art_lite) {
				art_n = nsum / wsum;
				art_r = rsum / wsum;
			}
		}
	}

	// The cup: dark hole with a white liner ring (only when there's no
	// 3D cup model sitting on top).
	if (draw_cup) {
		float cd = length(p - pin);
		col = mix(col, vec3(0.92), (1.0 - smoothstep(0.054, 0.058, cd)) * smoothstep(0.044, 0.048, cd));
		col = mix(col, vec3(0.02), 1.0 - smoothstep(0.044, 0.047, cd));
	}
	col *= cloud_light(wpos);
	// Round 75: soft contact shade around trunks, props, people and carts
	// where there is no SSAO (see ground_ao.gdshaderinc).
	col *= ground_ao(p, dist_cam);

	// Putting read overlay.
	vec3 emission = vec3(0.0);
	if (grid_on) {
		float gr = length(p - grid_center);
		float fade = (1.0 - smoothstep(grid_radius * 0.75, grid_radius, gr)) * inside(gd - fringe_w - 3.0);
		vec2 cell = fract(p) - 0.5;
		// Thin anti-aliased grid lines, one per metre.
		vec2 gl = abs(fract(p - 0.5) - 0.5) / max(fwidth(p), vec2(1e-4));
		float line = (1.0 - clamp(min(gl.x, gl.y) - 0.5, 0.0, 1.0)) * (1.0 - smoothstep(10.0, 30.0, dist_cam));
		vec2 down = wnorm.xz;
		float sl = length(down) / max(wnorm.y, 0.01); // slope as rise/run
		vec2 ddir = sl > 1e-4 ? normalize(down) : vec2(0.0);
		float k = clamp(sl / 0.035, 0.0, 1.0);
		vec3 gcolr = mix(vec3(0.45, 0.85, 1.0), mix(vec3(1.0, 0.86, 0.3), vec3(1.0, 0.35, 0.25), smoothstep(0.5, 1.0, k)), smoothstep(0.1, 0.5, k));
		float ph = fract(TIME * (0.35 + 0.9 * k) + dot(floor(p), vec2(0.13, 0.27)));
		vec2 dotpos = ddir * (ph - 0.5) * 0.8;
		float dt = 1.0 - smoothstep(0.045, 0.075, length(cell - dotpos));
		dt *= smoothstep(0.0, 0.2, ph) * (1.0 - smoothstep(0.8, 1.0, ph));
		float a = (line * 0.14 + dt * 0.75) * fade;
		col = mix(col, gcolr, a * 0.75);
		emission = gcolr * a * 0.35;
	}

	ALBEDO = col;
	EMISSION = emission;
	// Greens are cut very short and catch a soft sheen; sand and rough
	// stay matte.
	ROUGHNESS = mix(mix(0.86, 0.97, rough_amt), 0.88, gm);
	SPECULAR = mix(0.085, 0.12, gm);
	// Fine surface detail from a noise normal map, stronger in the rough.
	// (It has faded out completely by 150 m, so far ground skips the read.)
	vec3 nm = vec3(0.5, 0.5, 1.0);
	if (dist_cam < 150.0) {
		nm = textureGrad(detail_nm, p * 0.55, dpx * 0.55, dpy * 0.55).rgb;
	}
	if (art_r >= 0.0) {
		// Near the camera the art's normal map takes over from the noise one.
		nm = mix(nm, art_n, art_k);
		// Only a little of the art's roughness: the course's own values keep
		// the turf matte (more sheen read as a grey haze in the sun).
		ROUGHNESS = mix(ROUGHNESS, max(art_r, ROUGHNESS - 0.04), art_k * 0.35);
	}
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = mix(mix(0.25, 0.9, max(rough_amt, bm)), 0.7, art_k * 0.5) * (1.0 - smoothstep(40.0, 150.0, dist_cam) * (1.0 - art_k));
}
