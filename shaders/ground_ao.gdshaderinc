// Round 75: contact shading where things meet the ground, for the settings
// without screen-space ambient occlusion (Balanced, and High on the laptop
// renderer). Without it people, carts, benches and tree trunks looked pasted
// onto the grass.
//
// scripts/ground_ao.gd paints a soft darkening around everything that stands
// still (trunks and the shade under each crown, props, parked carts, the
// clubhouse, the standing gallery) into one small greyscale texture over the
// hole, about two texels a metre. Things that move (the golfer, the caddie,
// carts, people walking) are up to eight soft discs, sent every frame.
// The ground, the grass, cart paths and the laid turf pieces all read the
// same values, so they darken together. No extra draw calls or passes: one
// texture read, plus eight cheap disc tests near the camera.
//
// The values are global shader parameters (project.godot, [shader_globals]),
// so they are set once for every material. ground_ao_rect.z <= 0 = off.
global uniform sampler2D ground_ao_tex : filter_linear_mipmap, repeat_disable;
global uniform vec4 ground_ao_rect;     // origin x, origin z, 1 / width (m), 1 / depth (m)
global uniform mat4 ground_ao_dyn_a;    // four discs, one per column: x, z, radius, strength
global uniform mat4 ground_ao_dyn_b;    // four more

float ground_ao_disc(vec4 d, vec2 p) {
	vec2 q = (p - d.xy) / max(d.z, 0.001);
	float t = clamp(1.0 - dot(q, q), 0.0, 1.0);
	return 1.0 - d.w * t * t;
}

// Light multiplier at world x/z p: 1 in the open, lower beside things.
float ground_ao(vec2 p, float dist_cam) {
	if (ground_ao_rect.z <= 0.0) {
		return 1.0;
	}
	float o = 1.0;
	vec2 uv = (p - ground_ao_rect.xy) * ground_ao_rect.zw;
	if (uv.x > 0.0 && uv.y > 0.0 && uv.x < 1.0 && uv.y < 1.0) {
		o = texture(ground_ao_tex, uv).r;
	}
	if (dist_cam < 70.0) {
		float k = 1.0;
		for (int i = 0; i < 4; i++) {
			k *= ground_ao_disc(ground_ao_dyn_a[i], p) * ground_ao_disc(ground_ao_dyn_b[i], p);
		}
		o *= mix(k, 1.0, smoothstep(50.0, 70.0, dist_cam));
	}
	return o;
}

// The same for a vertex shader (no screen derivatives, so no mipmaps).
float ground_ao_vertex(vec2 p, float dist_cam) {
	if (ground_ao_rect.z <= 0.0) {
		return 1.0;
	}
	float o = 1.0;
	vec2 uv = (p - ground_ao_rect.xy) * ground_ao_rect.zw;
	if (uv.x > 0.0 && uv.y > 0.0 && uv.x < 1.0 && uv.y < 1.0) {
		o = textureLod(ground_ao_tex, uv, 0.0).r;
	}
	if (dist_cam < 70.0) {
		float k = 1.0;
		for (int i = 0; i < 4; i++) {
			k *= ground_ao_disc(ground_ao_dyn_a[i], p) * ground_ao_disc(ground_ao_dyn_b[i], p);
		}
		o *= mix(k, 1.0, smoothstep(50.0, 70.0, dist_cam));
	}
	return o;
}
