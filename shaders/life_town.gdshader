// Far-away town on the hills (scripts/landscape.gd add_town()).
// Walls carry UV in metres (along the wall, up the wall) and COLOR.a = 1;
// roofs and trees have COLOR.a = 0. Windows are a grid drawn here: most are
// dark glass, a few glow warm, as if lamps were on inside. UV2.x is a
// per-building number so each building lights different windows.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform float lit_share = 0.14;
uniform float lit_energy = 1.6;

varying vec4 v_col;
varying vec2 v_wall;
varying float v_seed;

float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	v_col = COLOR;
	v_wall = UV;
	v_seed = UV2.x;
}

void fragment() {
	vec3 col = OUTPUT_IS_SRGB ? v_col.rgb : pow(v_col.rgb, vec3(2.2));
	vec3 emit = vec3(0.0);
	if (v_col.a > 0.5 && v_wall.y > 1.0) {
		vec2 cell = floor(vec2(v_wall.x / 3.4, v_wall.y / 3.2));
		vec2 f = fract(vec2(v_wall.x / 3.4, v_wall.y / 3.2));
		float win = step(0.28, f.x) * step(f.x, 0.72) * step(0.3, f.y) * step(f.y, 0.75);
		float lit = step(1.0 - lit_share, hash2(cell + v_seed * 97.0));
		col = mix(col, vec3(0.05, 0.06, 0.08), win * 0.75);
		emit = vec3(1.0, 0.72, 0.4) * win * lit * lit_energy;
	}
	ALBEDO = col;
	EMISSION = emit;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
