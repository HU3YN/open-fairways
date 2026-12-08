// Shared by the ground, grass and tree shaders: big soft cloud shadows that
// drift across the course with the wind. Directional lights in Godot can't
// take a projected texture, so each surface darkens itself by the same
// world-space pattern instead, which keeps them all in step.
uniform sampler2D cloud_shadow_tex : filter_linear_mipmap, repeat_enable;
uniform float cloud_shadow_amount = 0.0;
uniform vec2 cloud_shadow_vel = vec2(1.2, 0.5);
uniform float cloud_shadow_scale = 0.0028;

// Returns a light multiplier: 1 in sun, lower under a cloud.
float cloud_light(vec3 wp) {
	if (cloud_shadow_amount <= 0.0) {
		return 1.0;
	}
	vec2 uv = (wp.xz - TIME * cloud_shadow_vel) * cloud_shadow_scale;
	float c = texture(cloud_shadow_tex, uv).r;
	float cov = mix(0.7, 0.5, cloud_shadow_amount);
	float sh = smoothstep(cov - 0.06, cov + 0.1, c);
	return 1.0 - sh * 0.32 * clamp(cloud_shadow_amount * 1.6, 0.0, 1.0);
}
