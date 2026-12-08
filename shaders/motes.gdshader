// Dust and pollen floating in the sunlight near the camera (atmosphere.gd).
// Each mote is a tiny soft glowing dot that always faces the camera. They
// light up most when you look toward the sun (light scatters forward off
// small particles), fade out right next to the lens and far away, and
// twinkle a little as they turn.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 sun_dir = vec3(0.35, 0.67, 0.65);
uniform vec3 sun_col = vec3(1.0, 0.95, 0.86);
uniform float strength = 1.0;

varying float vis;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float sc = length(MODEL_MATRIX[0].xyz);
	// Face the camera, keeping the particle's size.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sc, INV_VIEW_MATRIX[1] * sc, INV_VIEW_MATRIX[2] * sc, vec4(centre, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	vec3 to = centre - CAMERA_POSITION_WORLD;
	float dist = length(to);
	float fwd = max(dot(to / max(dist, 0.001), sun_dir), 0.0);
	float scatter = 0.12 + 1.6 * pow(fwd, 5.0) + 0.5 * pow(fwd, 40.0);
	float near_far = smoothstep(0.9, 3.0, dist) * (1.0 - smoothstep(14.0, 22.0, dist));
	float twinkle = 0.65 + 0.35 * sin(TIME * (1.7 + fract(float(INSTANCE_ID) * 0.618) * 2.5) + float(INSTANCE_ID) * 2.1);
	vis = scatter * near_far * twinkle * COLOR.a * strength;
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = exp(-r * r * 6.0) * (1.0 - smoothstep(0.7, 1.0, r));
	ALBEDO = sun_col * vis * a * 0.9;
}
