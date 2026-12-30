// Round 102: the snow-capped mountains far beyond the course
// (HoleWorld._build_peaks). Vertex colours are linear. Three to four
// kilometres of air are added here as in-scattered haze, so the sun still
// models the ridges and gullies; the default distance fog would bleach them
// to one flat white shape.
shader_type spatial;
render_mode fog_disabled, specular_disabled, diffuse_lambert;

uniform vec3 haze : source_color = vec3(0.72, 0.81, 0.90);
uniform float haze_k = 0.58;

void fragment() {
	ALBEDO = COLOR.rgb * (1.0 - haze_k);
	EMISSION = haze * haze_k;
	ROUGHNESS = 1.0;
}
