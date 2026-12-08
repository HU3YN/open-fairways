// Birds circling over the course. Wings run along X; each vertex moves up
// and down by how far it is from the body, so the wingtips flap the most.
// Each bird (instance) flaps out of step with the others, and now and then
// glides with its wings still.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec3 body_col : source_color = vec3(0.12, 0.12, 0.13);
uniform float flap_rate = 8.0;

void vertex() {
	float id = float(INSTANCE_ID);
	float t = TIME * flap_rate + id * 1.73;
	// Glide: flapping fades in and out on a slow cycle.
	float glide = smoothstep(-0.2, 0.4, sin(TIME * 0.35 + id * 2.3));
	float w = abs(VERTEX.x);
	VERTEX.y += sin(t) * w * 0.9 * glide + w * 0.12;
}

void fragment() {
	ALBEDO = body_col;
	ROUGHNESS = 0.9;
}
