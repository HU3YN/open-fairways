shader_type spatial;
// Round 88: birds (scripts/course_life.gd). One flat colour; the wings
// flap by how far out along the wing a vertex is (UV.x).
// INSTANCE_CUSTOM: r = phase (0..1), g = flapping (0 gliding .. 1),
// b = wings spread (0 folded on the ground .. 1), a = pecking (on the ground).
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 bird_col : source_color = vec3(0.11, 0.1, 0.1);
uniform float flap_rate = 15.0;

void vertex() {
	float w = UV.x;
	float ph = INSTANCE_CUSTOM.r * 6.2832;
	float flap = INSTANCE_CUSTOM.g;
	float spread = INSTANCE_CUSTOM.b;
	float peck = INSTANCE_CUSTOM.a;
	if (w > 0.001) {
		// Folded wings lie along the back.
		VERTEX.x *= mix(0.16, 1.0, spread);
		VERTEX.z -= w * 0.05 * (1.0 - spread);
		VERTEX.y += w * w * (0.02 * spread + flap * 0.15 * sin(TIME * flap_rate + ph));
	}
	// Feeding: the head dips now and then.
	float dip = peck * pow(max(sin(TIME * 2.3 + ph * 3.0), 0.0), 6.0);
	VERTEX.y -= dip * smoothstep(0.0, 0.12, VERTEX.z) * 0.045;
}

void fragment() {
	ALBEDO = bird_col;
}
