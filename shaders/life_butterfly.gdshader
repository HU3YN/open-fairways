// Butterflies drawn by CourseLife: two wings that flap about the body.
// INSTANCE_CUSTOM.x = phase, .y = flap speed. UV.x = distance from the body (0..1).
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

void vertex() {
	float ph = INSTANCE_CUSTOM.x * 6.2832;
	float sp = INSTANCE_CUSTOM.y;
	// Quick flaps with now and then a glide with the wings held up.
	float glide = smoothstep(0.6, 0.9, sin(TIME * 0.7 * sp + ph * 3.0));
	float flap = mix(sin(TIME * 17.0 * sp + ph), 0.55, glide);
	float a = (0.25 + 0.95 * flap);
	float s = sign(VERTEX.x);
	float r = abs(VERTEX.x);
	VERTEX = vec3(s * r * cos(a), r * sin(a), VERTEX.z);
}

void fragment() {
	vec3 c = COLOR.rgb;
	float edge = smoothstep(0.75, 1.0, UV.x);
	ALBEDO = mix(c, c * 0.25, edge);
	BACKLIGHT = c * 0.6;
	ROUGHNESS = 0.9;
}
