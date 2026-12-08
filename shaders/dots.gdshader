// Small soft dots used for the aim arc. The quads are built facing the
// camera on the CPU, so this shader only shapes and colours them.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec3 dot_col : source_color = vec3(1.0);

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float a = 1.0 - smoothstep(0.55, 1.0, r);
	ALBEDO = dot_col * COLOR.rgb;
	ALPHA = a * COLOR.a;
}
