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
	ALBEDO = flag_col * (0.92 + 0.08 * sin(UV.x * 20.0));
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	BACKLIGHT = flag_col * 0.5;
}
