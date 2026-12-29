// Water for the ocean and the ponds.
// Gentle waves move the surface, scrolling normal maps add ripples (a finer
// set runs with the wind), and the depth buffer tells us how deep the
// water is under each pixel so shallow water is clear and greenish, deep
// water is dark, and foam appears where the water meets the shore: on the
// ocean, lines of surf keep washing in. The sun throws moving glints off
// the ripples, ponds get the odd ring where an insect or fish touches the
// surface, and a stronger wind raises a few whitecaps out at sea.
// atmosphere.gd sends the sun, wind and cloud-shadow values.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 deep_col : source_color = vec3(0.03, 0.12, 0.2);
uniform vec3 shallow_col : source_color = vec3(0.12, 0.35, 0.38);
uniform float wave_height = 0.25;
uniform float wave_speed = 1.0;
uniform float ripple_scale = 0.08;
uniform float foam_amount = 1.0;
uniform float clarity = 0.6;
// 1 on the ocean: surf lines and whitecaps. 0 on ponds.
uniform float ocean = 0.0;
// 1 on ponds: little rings now and then.
uniform float pond_rings = 0.0;
// How strong the ripples are (ponds are calmer than the sea).
uniform float ripple_amount = 1.0;
uniform sampler2D ripple_nm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
// Set by atmosphere.gd. sun_dir points toward the sun; sun_light is its
// colour times energy (zero until set, so no glints without a sun).
uniform vec3 sun_dir = vec3(0.35, 0.67, 0.65);
uniform vec3 sun_light = vec3(0.0);
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind_strength = 0.4;
// 0 Balanced, 1 High, 2 Ultra.
uniform int sparkle_detail = 1;
uniform bool use_caustics = false;
uniform bool use_planar = false;
uniform sampler2D planar_tex : filter_linear, repeat_disable;
// Round 74: without the mirror (Balanced and High), a short march through
// the depth buffer finds the banks, trees and flags above the water and
// reflects what is already on screen. 0 = off (the sea, and Ultra).
uniform int ssr_steps = 0;
// Round 101: light rain on High and Ultra (atmosphere.gd sets it from the
// weather_rain_fx global): 1 = raindrops ring the surface close to the
// camera and roughen its reflections further off; 0 (every other weather,
// Balanced, laptop mode) skips it.
uniform float rain_rings = 0.0;

#include "res://shaders/cloud_shadow.gdshaderinc"

varying vec3 wpos;
varying vec3 wnorm;
varying float crest;

float waves(vec2 p, float t) {
	float h = 0.0;
	h += sin(dot(p, vec2(0.031, 0.022)) + t * 0.9) * 0.55;
	h += sin(dot(p, vec2(-0.047, 0.036)) + t * 1.3) * 0.3;
	h += sin(dot(p, vec2(0.081, -0.067)) + t * 1.9) * 0.15;
	return h;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	float w0 = waves(wpos.xz, t);
	float h = w0 * wave_height;
	crest = w0;
	VERTEX.y += h;
	float e = 1.0;
	float hx = waves(wpos.xz + vec2(e, 0.0), t) * wave_height;
	float hz = waves(wpos.xz + vec2(0.0, e), t) * wave_height;
	NORMAL = normalize(vec3(h - hx, e, h - hz));
	wnorm = NORMAL;
	TANGENT = normalize(cross(NORMAL, vec3(0.0, 0.0, 1.0)));
	BINORMAL = normalize(cross(TANGENT, NORMAL));
	wpos.y += h;
}

// Ripple-map slope (-1..1) at uv.
vec2 slope(vec2 uv) {
	return texture(ripple_nm, uv).rg * 2.0 - 1.0;
}

// View-space depth (positive, metres) of the opaque scene at uv.
float scene_depth(sampler2D dt, vec2 uv, mat4 inv_proj, float clip_far) {
	float cz = mix(clip_far, 1.0, textureLod(dt, uv, 0.0).r);
	float vz = inv_proj[2][2] * cz + inv_proj[3][2];
	float vw = inv_proj[2][3] * cz + inv_proj[3][3];
	return -vz / vw;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Small rings spreading out from random spots on a pond.
vec2 ring_slope(vec2 p) {
	float cell_size = 8.0;
	vec2 cell = floor(p / cell_size);
	float r1 = hash12(cell);
	float r2 = hash12(cell + 17.3);
	vec2 centre = (cell + 0.25 + 0.5 * vec2(r1, r2)) * cell_size;
	float period = 6.0 + r1 * 9.0;
	float age = mod(TIME + r2 * 40.0, period);
	float rad = age * 0.55;
	vec2 dp = p - centre;
	float r = length(dp);
	float x = r - rad;
	float env = exp(-x * x * 5.0) * exp(-age * 0.8) * smoothstep(0.0, 0.15, age);
	float w = sin(x * 10.0) * env;
	return dp / max(r, 0.001) * w * 0.7;
}

// Round 101: one layer of raindrop rings. The surface is cut into cells
// (cell metres across); now and then a drop lands somewhere in each cell's
// middle and a ring, a couple of centimetres wide, spreads from it and
// fades before it reaches the cell's edge (so one cell is all a pixel
// needs to look at). Returns the slope the rings give the surface there.
vec2 rain_ring_layer(vec2 p, float cell, float seed) {
	vec2 q = p / cell;
	vec2 id = floor(q);
	float r1 = hash12(id + seed);
	float r2 = hash12(id + seed + 17.3);
	float r3 = hash12(id + seed + 41.9);
	vec2 c = id + 0.3 + 0.4 * vec2(r1, r2);
	// Each cell gets a drop every 0.7 to 1.5 seconds, at its own moment.
	float period = 0.7 + 0.8 * r3;
	float ph = fract(TIME / period + r1 * 7.0);
	float rad = 0.04 + ph * 0.28;
	vec2 dp = q - c;
	float r = length(dp);
	float x = (r - rad) * cell;
	// A crest and trough about 3 cm apart, fading as the ring grows.
	float env = exp(-x * x * 2400.0) * (1.0 - ph) * (1.0 - ph);
	return dp / max(r, 1e-4) * sin(x * 190.0) * env;
}

void fragment() {
	float t = TIME * wave_speed;
	vec2 wd = dot(wind_dir, wind_dir) > 0.0001 ? normalize(wind_dir) : vec2(0.8, 0.6);
	float wind = clamp(wind_strength, 0.0, 1.2);
	vec2 uv1 = wpos.xz * ripple_scale + vec2(t * 0.012, t * 0.007);
	vec2 uv2 = wpos.xz * ripple_scale * 1.7 + vec2(-t * 0.009, t * 0.013);
	vec3 n1 = texture(ripple_nm, uv1).rgb;
	vec2 s1 = n1.xy * 2.0 - 1.0;
	vec2 s2 = slope(uv2);
	// Fine catspaw ripples running with the wind.
	vec2 uv3 = wpos.xz * ripple_scale * 3.3 - wd * TIME * (0.035 + wind * 0.06);
	vec2 s3 = slope(uv3) * (0.25 + 0.55 * wind);
	vec2 s = ((s1 + s2) * 0.5 + s3 * 0.6) * ripple_amount;
	if (pond_rings > 0.0) {
		s += ring_slope(wpos.xz) * pond_rings;
	}
	// Round 101: rain. Close up the drops' rings; once a pixel covers more
	// ground than a ring is wide they fade out (they would only flicker as
	// single pixels) and the reflections are a little rougher instead,
	// which is how a rain-pocked pond reads from further off.
	float rain_far = 0.0;
	if (rain_rings > 0.0) {
		float foot_r = length(fwidth(wpos.xz));
		float near_r = 1.0 - smoothstep(0.012, 0.045, foot_r);
		rain_far = rain_rings * (1.0 - near_r);
		if (near_r > 0.0) {
			vec2 rr = rain_ring_layer(wpos.xz, 0.55, 3.1) + rain_ring_layer(wpos.xz + 0.27, 0.55, 8.7);
			s += rr * 0.55 * rain_rings * near_r;
		}
	}
	NORMAL_MAP = vec3(clamp(s * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = 0.6;

	// How much water is behind this pixel.
	float raw = texture(depth_tex, SCREEN_UV).r;
	// Compatibility uses -1..1 clip depth, Forward+ uses 0..1.
	float clip_z = mix(CLIP_SPACE_FAR, 1.0, raw);
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, clip_z, 1.0);
	float scene_z = -v.z / v.w;
	float water_z = -VERTEX.z;
	float depth = max(scene_z - water_z, 0.0);

	float deep = 1.0 - exp(-depth * clarity);
	vec2 refr_uv = SCREEN_UV + (n1.xy - 0.5) * 0.02 * clamp(depth, 0.0, 1.0);
	vec3 behind = textureLod(screen_tex, refr_uv, 0.0).rgb;
	vec3 tint = mix(shallow_col, deep_col, deep);
	vec3 col = mix(behind * shallow_col * 2.2, tint, clamp(deep * 1.15, 0.0, 1.0));

	// Sunlight focused by crossing waves. Anchor the pattern on the
	// submerged ground so it stays put as the shot camera moves.
	if (use_caustics && depth < 4.0 && water_z < 58.0 && sun_dir.y > 0.0) {
		vec3 bed = (INV_VIEW_MATRIX * vec4(v.xyz / v.w, 1.0)).xyz;
		float column = max(0.0, wpos.y - bed.y);
		vec2 q = bed.xz + column * sun_dir.xz / max(0.4, sun_dir.y);
		vec2 drift = wd * TIME * 0.043;
		vec2 bend = slope(q * 0.19 + drift) * 0.055;
		float a = texture(noise_tex, q * 0.34 + bend - drift).r;
		float b = texture(noise_tex, q.yx * 0.47 - bend + drift * 0.63).r;
		float lace = 1.0 - smoothstep(0.0, 0.054, min(abs(a - 0.5), abs(b - 0.5)));
		float focus = smoothstep(0.02, 0.22, column) * (1.0 - smoothstep(0.45, 2.4, column));
		focus *= (1.0 - smoothstep(24.0, 58.0, water_z)) * (1.0 - smoothstep(2.0, 4.0, depth));
		col *= 1.0 + (lace - 0.18) * focus * 0.46 * sun_dir.y * cloud_light(bed);
	}

	// Foam right at the water's edge.
	float foam_n = texture(noise_tex, wpos.xz * 0.15 + vec2(t * 0.02, 0.0)).r;
	float foam = (1.0 - smoothstep(0.0, 0.9 + foam_n * 0.6, depth));
	foam *= smoothstep(0.35, 0.6, foam_n + 0.25 * sin(t * 1.5 + wpos.x * 0.3));
	float dist = length(CAMERA_POSITION_WORLD - wpos);
	if (ocean > 0.0) {
		// Lines of surf that keep washing in toward the shore and fade as
		// they reach it.
		float foam_n2 = texture(noise_tex, wpos.xz * 0.05 - wd * TIME * 0.004).r;
		float wash = sin(depth * 2.4 + t * 1.25 + foam_n * 5.0);
		float lines = smoothstep(0.7, 0.97, wash) * (1.0 - smoothstep(0.4, 2.4 + foam_n * 1.5, depth));
		lines *= smoothstep(0.38, 0.6, foam_n2 + foam_n * 0.3);
		foam = max(foam, lines * 0.7);
		// Whitecaps on the wave crests in a fresh wind, near enough to see.
		float caps_n = texture(noise_tex, wpos.xz * 0.23 - wd * TIME * 0.05).r;
		caps_n *= texture(noise_tex, wpos.xz * 0.61 + wd * TIME * 0.02).r * 1.6;
		float caps = smoothstep(0.5, 0.9, crest) * smoothstep(0.62, 0.78, caps_n);
		caps *= smoothstep(0.5, 1.0, wind) * (1.0 - smoothstep(250.0, 700.0, dist));
		foam = max(foam, caps * 0.6);
	}
	foam = clamp(foam * foam_amount, 0.0, 1.0);
	col = mix(col, vec3(0.92, 0.95, 0.95), foam);

	// Sun glints: tiny mirrors on the ripples catch the sun and twinkle as
	// the ripples move. Brightest in the path of the sun.
	vec3 glint = vec3(0.0);
	if (sun_light.x + sun_light.y > 0.0 && sun_dir.y > 0.0) {
		float fine = ripple_scale * (sparkle_detail >= 1 ? 5.5 : 3.5);
		vec2 g = s * 0.6 + slope(wpos.xz * fine + wd * TIME * 0.09) * 0.8;
		if (sparkle_detail >= 1) {
			g += slope(wpos.xz * fine * 0.73 - vec2(TIME * 0.06, -TIME * 0.045)) * 0.7;
		}
		vec3 nw = normalize(wnorm + vec3(g.x, 0.0, g.y) * 0.32);
		vec3 vdir = normalize(CAMERA_POSITION_WORLD - wpos);
		vec3 rdir = reflect(-vdir, nw);
		float rs = max(dot(rdir, sun_dir), 0.0);
		float twk = texture(noise_tex, wpos.xz * 0.7 + TIME * vec2(0.13, 0.08)).r * texture(noise_tex, wpos.xz * 0.53 - TIME * vec2(0.09, 0.14)).r;
		float mask = smoothstep(0.24, 0.36, twk);
		// Sharp glints only where a pixel is small next to the ripples;
		// further off they would flash on and off as single pixels (and
		// bloom into blobs), so the broad shimmer takes over.
		float foot = length(fwidth(wpos.xz));
		float sharp = 1.0 - smoothstep(0.08, 0.5, foot);
		float sp = (pow(rs, 700.0) * 6.0 + pow(rs, 120.0) * mask * 1.6) * sharp + pow(rs, 24.0) * mask * 0.22;
		sp = 1.65 * sp / (1.65 + sp);
		glint = sun_light * sp * (1.0 - foam) * cloud_light(wpos);
	}

	ALBEDO = col;
	EMISSION = glint;
	ROUGHNESS = mix(0.105 + wind * 0.092 + 0.04 * rain_rings + 0.06 * rain_far, 0.72, foam);
	METALLIC = 0.0;
	SPECULAR = 0.32;
	// Fresnel: looking across the water at a low angle it turns into a
	// mirror of the sky, looking straight down you see into it.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	// (Skipped where the reflection would be too faint to see: looking
	// almost straight down, or on foam.)
	if (ssr_steps > 0 && !use_planar && fres * (1.0 - foam) > 0.02) {
		// Reflect the view ray off the (gently rippled) surface and walk it
		// across the screen, perspective-correct, until it passes behind
		// something drawn there. Misses keep the sky's reflection.
		vec3 up_v = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		vec3 n_v = normalize(up_v + (VIEW_MATRIX * vec4(s.x, 0.0, s.y, 0.0)).xyz * 0.05);
		vec3 rv = reflect(normalize(VERTEX), n_v);
		float len = 140.0;
		if (rv.z > 0.0) {
			len = min(len, (-0.2 - VERTEX.z) / rv.z);
		}
		vec4 c0 = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
		vec4 c1 = PROJECTION_MATRIX * vec4(VERTEX + rv * len, 1.0);
		float k0 = 1.0 / c0.w;
		float k1 = 1.0 / c1.w;
		vec2 u0 = c0.xy * k0 * 0.5 + 0.5;
		vec2 u1 = c1.xy * k1 * 0.5 + 0.5;
		float zk0 = -VERTEX.z * k0;
		float zk1 = -(VERTEX.z + rv.z * len) * k1;
		float n_steps = float(ssr_steps);
		float f_prev = 0.0;
		float f_hit = -1.0;
		for (int i = 1; i <= ssr_steps; i++) {
			float f = pow(float(i) / n_steps, 1.4);
			vec2 uv = mix(u0, u1, f);
			if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
				break;
			}
			float rz = mix(zk0, zk1, f) / mix(k0, k1, f);
			float sz = scene_depth(depth_tex, uv, INV_PROJECTION_MATRIX, CLIP_SPACE_FAR);
			float rz_prev = mix(zk0, zk1, f_prev) / mix(k0, k1, f_prev);
			if (rz > sz && rz - sz < max(1.0, (rz - rz_prev) * 2.0 + sz * 0.02)) {
				f_hit = f;
				break;
			}
			f_prev = f;
		}
		if (f_hit > 0.0) {
			// Three halvings home in on the edge of what was hit.
			float a = f_prev;
			float b = f_hit;
			for (int j = 0; j < 3; j++) {
				float m = (a + b) * 0.5;
				vec2 uvm = mix(u0, u1, m);
				float rz = mix(zk0, zk1, m) / mix(k0, k1, m);
				if (rz > scene_depth(depth_tex, uvm, INV_PROJECTION_MATRIX, CLIP_SPACE_FAR)) {
					b = m;
				} else {
					a = m;
				}
			}
			vec2 huv = mix(u0, u1, b);
			vec2 bd = min(huv, 1.0 - huv);
			// Fade out toward the screen's edges, where the ray would soon have
			// left what was drawn, so the reflection never ends in a hard line.
			float conf = smoothstep(0.0, 0.15, bd.x) * smoothstep(0.0, 0.12, bd.y);
			conf *= 1.0 - smoothstep(0.6, 1.0, b);
			vec3 hit = textureLod(screen_tex, huv, 0.0).rgb;
			float weight = conf * (1.0 - foam) * mix(0.05, 0.62, fres);
			ALBEDO *= 1.0 - weight;
			SPECULAR *= 1.0 - weight;
			EMISSION += hit * weight;
		}
	}
	if (use_planar) {
		vec2 uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y);
		vec2 border = min(uv, 1.0 - uv);
		float edge = smoothstep(0.0, 0.045, min(border.x, border.y));
		uv += s * vec2(0.015, 0.033) * edge;
		float weight = edge * (1.0 - foam) * mix(0.055, 0.68, fres);
		ALBEDO *= 1.0 - weight;
		SPECULAR *= 1.0 - weight;
		EMISSION += texture(planar_tex, uv).rgb * weight;
	}
	ALPHA = clamp(mix(0.65, 1.0, deep) + foam + fres * 0.45, 0.0, 1.0);
	// Round 74: the last few centimetres fade out, so the water meets the
	// bank in a soft wet line instead of a hard cut.
	ALPHA *= mix(smoothstep(0.0, 0.14, depth), 1.0, foam);
}
