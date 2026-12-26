shader_type spatial;
// Round 85: the golf ball. A glossy white cover dimpled all over: the
// dimples are worked out from the ball's own surface (a 3D cell pattern
// with about the spacing of a real ball's ~330 dimples), so there is no
// texture. Each dimple tilts the light inwards like a shallow cup, which
// breaks the sheen up into the fine sparkle a ball shows on TV. Once a
// dimple is smaller than a pixel the pattern fades to a plain gloss, so it
// never shimmers. A touch of light of its own keeps it readable in shade.
render_mode specular_schlick_ggx;

uniform float glow = 0.045;

varying vec3 obj_n;

void vertex() {
	obj_n = VERTEX;
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

void fragment() {
	vec3 u = normalize(obj_n);
	// Cells of 0.17 ball radii: about 330 over the whole ball.
	float cell = 0.17;
	vec3 p = u / cell;
	float pix = length(fwidth(p));
	float detail = 1.0 - smoothstep(0.18, 0.45, pix);
	vec3 bend = vec3(0.0);
	float cav = 0.0;
	if (detail > 0.001) {
		vec3 ip = floor(p);
		vec3 fp = p - ip;
		float d1 = 8.0;
		float d2 = 8.0;
		vec3 c1 = vec3(0.0);
		for (int z = -1; z <= 1; z++) {
			for (int y = -1; y <= 1; y++) {
				for (int x = -1; x <= 1; x++) {
					vec3 g = vec3(float(x), float(y), float(z));
					vec3 o = g + 0.5 + 0.32 * (hash33(ip + g) - 0.5) - fp;
					float d = dot(o, o);
					if (d < d1) {
						d2 = d1;
						d1 = d;
						c1 = o;
					} else if (d < d2) {
						d2 = d;
					}
				}
			}
		}
		// Round dimples a little smaller than their cells, so a narrow
		// land runs between neighbours (sqrt(d2) - sqrt(d1) is the gap to
		// the next one). Inside, the surface is a shallow cup: it leans
		// toward the dimple's middle, more toward the rim.
		float r1 = sqrt(d1);
		float rad = 0.43;
		float inside = (1.0 - smoothstep(rad - 0.05, rad, r1)) * smoothstep(0.03, 0.1, sqrt(d2) - r1);
		vec3 toward = c1 - u * dot(c1, u);
		bend = toward * (0.42 / rad) * inside * detail;
		cav = inside * (1.0 - r1 / rad) * detail;
	}
	vec3 n_obj = normalize(u + bend);
	vec3 n_view = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(n_obj, 0.0))).xyz);
	NORMAL = n_view;
	vec3 white = OUTPUT_IS_SRGB ? vec3(0.91, 0.91, 0.89) : vec3(0.81, 0.81, 0.78);
	ALBEDO = white * (1.0 - 0.1 * cav);
	ROUGHNESS = mix(0.32, 0.24, detail);
	SPECULAR = 0.55;
	AO = 1.0 - 0.4 * cav;
	EMISSION = white * glow;
}
