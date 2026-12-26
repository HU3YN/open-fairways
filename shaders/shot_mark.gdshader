shader_type spatial;
// Round 85: marks a shot leaves on the ground, drawn on one quad lying on
// the slope (scripts/shot_fx.gd). UV x runs across the shot, UV y along it
// (y = 1 is the far end).
//   0  a divot scar: bare soil in a ragged strip, a torn rim of turf
//   1  a bunker shot's scar: a scooped-out dish of disturbed sand, the
//      thrown sand piled lighter at the front
//   2  a plugged ball's crater in the sand: a shadowed hole, a raised rim
//   3  a pitch mark on the green: a dented, darker disc with a lip of torn
//      turf on the far side
//   4  a ring spreading over water after a splash (age 0..1)
//   5  the soft contact shadow under a resting ball (age = strength)
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform int kind = 0;
uniform float age = 0.0;
uniform vec3 sand_col : source_color = vec3(0.88, 0.82, 0.68);
uniform vec3 grass_col : source_color = vec3(0.37, 0.56, 0.17);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 lin(vec3 c) {
	return OUTPUT_IS_SRGB ? c : c * c;
}

void fragment() {
	// Each mark looks a little different: seeded by where it lies.
	vec3 wp = MODEL_MATRIX[3].xyz;
	float seed = hash21(wp.xz * 0.37 + 3.1) * 50.0;
	vec2 q = (UV - 0.5) * 2.0;
	float ang = atan(q.y, q.x);
	float r = length(q);
	float aa = max(fwidth(r), 0.02);
	vec3 col = vec3(0.5);
	float a = 0.0;
	float rough = 0.95;
	if (kind == 0) {
		float edge = 0.82 + 0.12 * vnoise(vec2(ang * 2.5 + seed, seed)) + 0.06 * sin(ang * 7.0 + seed);
		float inside = 1.0 - smoothstep(edge - aa, edge + aa, r);
		float rim = smoothstep(edge - 0.25, edge, r) * inside;
		// Bare soil, darker and damper where the club dug deepest (the far
		// end), crumbs of lighter soil and a few torn roots.
		float depth = smoothstep(-0.8, 0.6, q.y) * (1.0 - r * 0.6);
		float n = vnoise(q * vec2(9.0, 5.0) + seed);
		vec3 soil = lin(vec3(0.31, 0.26, 0.2)) * (0.75 + 0.4 * n) * (1.0 - 0.35 * depth);
		vec3 turf = lin(grass_col) * 0.55 + lin(vec3(0.12, 0.09, 0.05));
		col = mix(soil, turf, rim * 0.85);
		a = inside;
		// A faint shade just round the outside, where the turf was lifted.
		a = max(a, (1.0 - smoothstep(edge, edge + 0.14, r)) * 0.18);
		col = mix(col, vec3(0.0), step(edge, r));
	} else if (kind == 1) {
		float edge = 0.86 + 0.1 * vnoise(vec2(ang * 2.0 + seed, seed));
		float inside = 1.0 - smoothstep(edge - 0.18, edge, r);
		// Streaks along the swing, the dish shadowed toward the back wall,
		// thrown sand heaped lighter at the front.
		float streak = vnoise(vec2(q.x * 14.0 + seed, q.y * 2.0));
		float dish = (1.0 - r) * smoothstep(0.6, -0.4, q.y);
		vec3 sd = lin(sand_col) * 0.7;
		col = sd * (0.86 - 0.18 * dish + 0.1 * streak);
		float heap = smoothstep(0.3, 0.8, q.y) * (1.0 - smoothstep(0.75, 1.0, r));
		col = mix(col, sd * 1.06, heap);
		a = inside * 0.85;
		rough = 1.0;
	} else if (kind == 2) {
		float edge = 1.0 - 0.08 * vnoise(vec2(ang * 3.0 + seed, seed));
		vec3 sd = lin(sand_col) * 0.7;
		// The ball's hole (in shadow, darkest down at the far side), a
		// raised rim catching the light, then fading into the bunker.
		float hole = 1.0 - smoothstep(0.32, 0.42, r);
		float rimv = smoothstep(0.32, 0.5, r) * (1.0 - smoothstep(0.55, edge, r));
		col = sd * mix(1.0, 0.45 + 0.12 * q.y, hole);
		col = mix(col, sd * 1.08, rimv);
		a = max(hole, rimv * 0.8) * (1.0 - smoothstep(edge - 0.1, edge, r));
		a = max(a, (1.0 - smoothstep(0.4, edge, r)) * 0.35);
		rough = 1.0;
	} else if (kind == 3) {
		vec3 gc = lin(grass_col);
		// Compressed turf: a darker dent, shaded more toward its back wall;
		// a crescent lip of torn turf and a bit of soil on the far side.
		float dent = 1.0 - smoothstep(0.55 - aa, 0.62 + aa, r);
		float lip = smoothstep(0.45, 0.65, r) * (1.0 - smoothstep(0.8, 0.95, r)) * smoothstep(0.0, 0.6, q.y);
		col = gc * mix(0.5, 0.7, smoothstep(-0.6, 0.6, q.y));
		col = mix(col, mix(gc * 1.18, lin(vec3(0.35, 0.27, 0.18)), 0.35), lip);
		a = max(dent * 0.85, lip);
	} else if (kind == 5) {
		// Dark right under the ball, soft out to the edge of the quad.
		float t = clamp(1.0 - r, 0.0, 1.0);
		a = t * t * (0.35 + 0.65 * t) * age;
		col = vec3(0.0);
		rough = 1.0;
	} else {
		// A ring of ripples, spreading and fading.
		float rr = 0.12 + 0.84 * sqrt(age);
		float w = 0.035 + 0.06 * age;
		float ring = exp(-pow((r - rr) / w, 2.0));
		float ring2 = exp(-pow((r - rr * 0.62) / (w * 0.8), 2.0)) * 0.55;
		a = (ring + ring2) * pow(1.0 - age, 1.4) * 0.8 * (1.0 - smoothstep(0.92, 1.0, r));
		col = vec3(0.85, 0.9, 0.92);
		rough = 0.2;
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
	ROUGHNESS = rough;
	SPECULAR = kind == 5 ? 0.0 : 0.25;
}
