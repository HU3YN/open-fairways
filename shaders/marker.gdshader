// Landing target ring drawn flat on the ground. UV runs 0..1 across a quad.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 ring_col : source_color = vec3(1.0, 1.0, 1.0);
uniform float opacity = 0.9;

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float pulse = 0.5 + 0.5 * sin(TIME * 3.0);
	float ring = smoothstep(0.80, 0.86, r) * (1.0 - smoothstep(0.92, 0.98, r));
	float inner = (1.0 - smoothstep(0.08, 0.14, r));
	float fill = (1.0 - smoothstep(0.0, 0.86, r)) * 0.12;
	float wave = smoothstep(0.0, 0.03, 0.03 - abs(r - fract(TIME * 0.6) * 0.86)) * 0.4;
	ALBEDO = ring_col;
	ALPHA = clamp(ring * (0.75 + 0.25 * pulse) + inner * 0.9 + fill + wave, 0.0, 1.0) * opacity;
}
