// Pin flag cloth that ripples in the wind. UV.x runs from the pole (0) out.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec3 flag_col : source_color = vec3(0.9, 0.2, 0.15);
uniform float wind_strength = 0.5;

void vertex() {
	float a = UV.x;
	// Gusts come and go: the cloth snaps harder for a few seconds, then eases.
	float gust = smoothstep(0.3, 1.0, sin(TIME * 0.45) * 0.6 + sin(TIME * 0.17 + 1.3) * 0.5);
	float t = TIME * (4.0 + wind_strength * 5.0) + gust * sin(TIME * 0.9) * 2.0;
	VERTEX.z += sin(t - a * 7.0) * 0.07 * a * (0.3 + wind_strength) * (1.0 + gust * 0.6);
	VERTEX.z += sin(t * 1.9 - a * 13.0) * 0.018 * a * a * (0.2 + gust);
	VERTEX.y -= a * a * 0.06 * (1.0 - wind_strength);
}

void fragment() {
	// Bound hoist, double fold on the fly, and a stitched perimeter.
	float edge = min(1.0 - UV.x, min(UV.y, 1.0 - UV.y));
	float aa = max(fwidth(edge), 0.001);
	float fold = 1.0 - smoothstep(0.017, 0.017 + aa, edge);
	float stitch = 1.0 - smoothstep(0.001, 0.001 + aa, abs(edge - 0.026));
	float hoist = 1.0 - smoothstep(0.042, 0.042 + fwidth(UV.x) + 0.001, UV.x);
	vec3 cloth = mix(flag_col, vec3(0.87, 0.83, 0.70), hoist);
	// Indigo binding gives the white desert pennant a readable edge.
	float pale = smoothstep(0.62, 0.85, min(flag_col.r, min(flag_col.g, flag_col.b)));
	float piping = 1.0 - smoothstep(0.048, 0.048 + aa, edge);
	cloth = mix(cloth, vec3(0.016, 0.063, 0.105), pale * piping);
	ALBEDO = cloth * (1.0 - 0.19 * fold - 0.13 * stitch) * (0.93 + 0.07 * sin(UV.x * 20.0));
	ROUGHNESS = 0.92;
	SPECULAR = 0.10;
	BACKLIGHT = cloth * 0.5;
}
