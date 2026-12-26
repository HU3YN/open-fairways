// Other golfers, greenkeepers and cart drivers around the course
// (scripts/course_life.gd). Uses the spectator meshes from assets/crowd.glb,
// so it reads the same UV codes as shaders/crowd.gdshader: UV.x says what a
// face is (skin, shirt, trousers, hat, hair, shoes, trim) and UV.y which body
// part it belongs to (torso, head, arms, legs).
//
// INSTANCE_CUSTOM per person:
//   x, y  outfit palette numbers (as in the crowd shader)
//   z     a random seed (habits, timing)
//   w     what the person is doing:
//           0..1   standing (0) .. walking (1)
//           2..3   swinging a club; w - 2 is how far through the swing (0..1)
//           4..5   polite clapping; w - 4 is how hard
//
// The swing: the golfer bends forward from the hips, both arms hang to an
// address position with the hands together, then the arms swing round the
// chest about a tilted plane while the shoulders turn. scripts/course_life.gd
// (CourseLife.swing_pose / club_transform) does the same maths for the club,
// which is a separate mesh, so keep the two in step.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float now = 0.0;
uniform float body_drop = 0.0;   // seated people (cart and mower drivers) sit this much lower

uniform vec3 shirt_pal[16];
uniform vec3 pants_pal[8];
uniform vec3 hat_pal[16];
uniform vec3 skin_pal[6];
uniform vec3 hair_pal[6];

const vec3 SHOULDER = vec3(0.175, 1.43, -0.01);
const vec3 ELBOW = vec3(0.215, 1.15, -0.02);
const vec3 HIP = vec3(0.095, 0.93, 0.0);
const vec3 KNEE = vec3(0.10, 0.51, 0.02);
const float NECK_Y = 1.52;
// Swing geometry (unbent body frame). Keep in step with course_life.gd.
const vec3 BEND_PIVOT = vec3(0.0, 0.95, 0.0);
const vec3 SWING_PIVOT = vec3(0.0, 1.40, 0.0);
const vec3 SWING_AXIS = vec3(0.0, -0.7302, -0.6832);

const vec4 P_REST = vec4(3.0, 4.0, 8.0, 0.0);
const vec4 P_CLASP = vec4(0.5, -2.0, 45.0, 54.0);
const vec4 P_HIPS = vec4(-11.0, 37.0, 71.0, 78.0);
const vec4 P_CLAP = vec4(18.0, 1.0, 81.0, 40.0);
const vec4 P_ADDR = vec4(42.0, -28.0, 0.0, 0.0);

varying flat vec3 v_col;
varying flat float v_rough;
varying flat float v_rim;
varying float v_shade;

mat3 rot_x(float a) { float c = cos(a), s = sin(a); return mat3(vec3(1, 0, 0), vec3(0, c, s), vec3(0, -s, c)); }
mat3 rot_y(float a) { float c = cos(a), s = sin(a); return mat3(vec3(c, 0, -s), vec3(0, 1, 0), vec3(s, 0, c)); }
mat3 rot_z(float a) { float c = cos(a), s = sin(a); return mat3(vec3(c, s, 0), vec3(-s, c, 0), vec3(0, 0, 1)); }
// Rotation by angle a about the unit axis k (Rodrigues).
mat3 rot_axis(vec3 k, float a) {
	float c = cos(a), s = sin(a), t = 1.0 - c;
	return mat3(
		vec3(t * k.x * k.x + c, t * k.x * k.y + s * k.z, t * k.x * k.z - s * k.y),
		vec3(t * k.x * k.y - s * k.z, t * k.y * k.y + c, t * k.y * k.z + s * k.x),
		vec3(t * k.x * k.z + s * k.y, t * k.y * k.z - s * k.x, t * k.z * k.z + c));
}

float hash1(float n) { return fract(sin(n * 91.3458) * 47453.5453); }

// Swing progress u (0..1) -> x = arm swing angle, y = shoulder turn,
// z = forward bend, w = wrist hinge (all radians). Mirrors course_life.gd.
vec4 swing_angles(float u, out float weight) {
	float back = smoothstep(0.15, 0.55, u);
	float down = smoothstep(0.58, 0.68, u);
	float thru = smoothstep(0.68, 0.80, u);
	float relax = smoothstep(0.88, 0.97, u);
	weight = smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.93, 1.0, u));
	float k = 1.0 - relax;
	float sw = (1.9 * back * (1.0 - down) - 2.3 * thru) * k;
	float turn = (-0.9 * back * (1.0 - down) + 1.2 * thru) * k;
	float hinge = (1.3 * back * (1.0 - down) - 1.2 * thru) * k;
	float bend = 0.49 * (1.0 - 0.7 * thru * k) * weight;
	return vec4(sw * weight, turn * weight, bend, hinge * weight);
}

void vertex() {
	vec2 ids = floor(vec2(UV.x, 1.0 - UV.y) * vec2(8.0, 16.0));
	int region = int(ids.x);
	int part = int(ids.y);
	float seed = INSTANCE_CUSTOM.z;
	float state = INSTANCE_CUSTOM.w;
	float walk = state < 1.5 ? clamp(state, 0.0, 1.0) : 0.0;
	float swing_u = (state >= 1.99 && state < 3.5) ? clamp(state - 2.0, 0.0, 1.0) : -1.0;
	float clap_k = state >= 3.99 ? clamp(state - 4.0, 0.0, 1.0) : 0.0;

	// ---- colours ----------------------------------------------------------
	float cx = INSTANCE_CUSTOM.x;
	float cy = INSTANCE_CUSTOM.y;
	int i_shirt = int(mod(cx, 32.0));
	int i_pants = int(mod(floor(cx / 32.0), 8.0));
	int i_hat = int(mod(cy, 32.0));
	int i_skin = int(mod(floor(cy / 32.0), 8.0));
	int i_hair = int(mod(floor(cy / 256.0), 8.0));
	vec3 col = skin_pal[min(i_skin, 5)];
	float rough = 0.73;
	float rim = 0.012;
	if (region == 1) { col = shirt_pal[min(i_shirt, 15)]; rough = 0.93; rim = 0.028; }
	else if (region == 2) { col = pants_pal[min(i_pants, 7)]; rough = 0.92; rim = 0.018; }
	else if (region == 3) { col = hat_pal[min(i_hat, 15)]; rough = 0.91; rim = 0.024; }
	else if (region == 4) { col = hair_pal[min(i_hair, 5)]; rough = 0.76; rim = 0.036; }
	else if (region == 5) { col = mix(vec3(0.92, 0.91, 0.88), vec3(0.12, 0.1, 0.09), step(0.6, hash1(seed * 13.0))); rough = 0.79; }
	else if (region == 6) { col = vec3(0.035, 0.032, 0.03); rough = 0.59; }
	else if (region == 7) { col = vec3(0.9, 0.9, 0.88); rough = 0.85; }
	v_col = col;
	v_rough = rough;
	v_rim = rim;
	v_shade = COLOR.r;

	float tt = now + seed * 17.0;
	// Round 79: each person keeps their own tempo, so a group never sways,
	// glances or claps in time.
	float ti = tt * (0.72 + 0.56 * hash1(seed * 3.7));
	float habit = hash1(seed * 11.3);
	vec4 idle = P_REST;
	if (habit < 0.2) idle = P_CLASP;
	else if (habit < 0.3) idle = P_HIPS;
	idle.x += 2.5 * sin(ti * 0.7);
	idle = mix(idle, P_REST, walk);
	float phase = now * 6.0 + seed * 40.0;
	float swing = sin(phase) * walk;

	vec4 clap = P_CLAP;
	clap.w += -11.0 * (0.5 + 0.5 * sin(tt * (3.4 + 1.6 * hash1(seed * 2.3)) * 6.2832));
	float cw = smoothstep(0.0, 0.25, clap_k);

	float sw_weight = 0.0;
	vec4 sa = vec4(0.0);
	if (swing_u >= 0.0) {
		sa = swing_angles(swing_u, sw_weight);
	}
	vec4 pose_l = mix(mix(idle, clap, cw), P_ADDR, sw_weight);
	vec4 pose_r = pose_l;
	pose_l.x -= 18.0 * swing;
	pose_r.x += 18.0 * swing;
	pose_l = radians(pose_l);
	pose_r = radians(pose_r);

	vec3 v = VERTEX;
	vec3 n = NORMAL;
	vec3 drop = vec3(0.0, -body_drop, 0.0);
	if (part >= 2 && part <= 5) {
		bool left = part <= 3;
		float sx = left ? 1.0 : -1.0;
		vec4 p = left ? pose_l : pose_r;
		vec3 sh = vec3(SHOULDER.x * sx, SHOULDER.y, SHOULDER.z) + drop;
		vec3 el = vec3(ELBOW.x * sx, ELBOW.y, ELBOW.z) + drop;
		mat3 rs = rot_z(p.y * sx) * rot_x(-p.x);
		if (part == 3 || part == 5) {
			mat3 re = rot_y(-p.w * sx) * rot_x(-p.z);
			v = el + re * (v - el);
			n = re * n;
		}
		v = sh + rs * (v - sh);
		n = rs * n;
		if (swing_u >= 0.0) {
			mat3 rsw = rot_axis(SWING_AXIS, sa.x);
			v = SWING_PIVOT + rsw * (v - SWING_PIVOT);
			n = rsw * n;
		}
	} else if (part >= 6) {
		bool left = part <= 7;
		float sx = left ? 1.0 : -1.0;
		float s = left ? swing : -swing;
		vec3 hp = vec3(HIP.x * sx, HIP.y, HIP.z);
		vec3 kn = vec3(KNEE.x * sx, KNEE.y, KNEE.z);
		mat3 rh = rot_x(-0.42 * s);
		if (part == 7 || part == 9) {
			float kb = (0.12 + 0.6 * max(cos(phase + (left ? 0.0 : 3.1416) - 0.8), 0.0)) * walk + 0.25 * sw_weight;
			mat3 rk = rot_x(kb);
			v = kn + rk * (v - kn);
			n = rk * n;
		}
		v = hp + rh * (v - hp);
		n = rh * n;
	}

	// Glancing around (not while swinging).
	float ang = (0.35 * sin(ti * 0.23) + 0.2 * sin(ti * 0.071)) * (1.0 - walk) * (1.0 - sw_weight);
	float body_yaw = clamp(ang * 0.5, -0.5, 0.5);
	float head_yaw = ang - body_yaw;
	if (swing_u >= 0.0) {
		body_yaw = sa.y;
		// Eyes stay on the ball through the backswing, then follow the shot.
		head_yaw = -sa.y * 0.75 * (1.0 - smoothstep(0.66, 0.78, swing_u));
	}
	if (part == 1) {
		vec3 nk = vec3(0.0, NECK_Y, 0.0) + drop;
		float nod = 0.06 * sin(ti * 0.9) + 0.35 * sw_weight * (1.0 - smoothstep(0.66, 0.8, swing_u));
		mat3 rh = rot_y(head_yaw) * rot_x(-nod);
		v = nk + rh * (v - nk);
		n = rh * n;
	}
	if (part <= 5) {
		// Upper body turns (fully above the chest, fading out toward the hips).
		float tw = part == 0 ? clamp((v.y - 0.9 - drop.y) / 0.4, 0.0, 1.0) : 1.0;
		mat3 rb = rot_y(body_yaw * (swing_u >= 0.0 ? tw : 1.0));
		v = rb * v;
		n = rb * n;
		if (swing_u >= 0.0) {
			mat3 bend = rot_x(sa.z);
			v = BEND_PIVOT + bend * (v - BEND_PIVOT);
			n = bend * n;
		}
	} else if (swing_u < 0.0) {
		// Legs turn with a standing person's whole-body glance.
		mat3 rb = rot_y(body_yaw);
		v = rb * v;
		n = rb * n;
	}
	v.y += 0.025 * abs(sin(phase)) * walk;
	VERTEX = v;
	NORMAL = n;
}

void fragment() {
	ALBEDO = v_col * v_shade * 0.91;
	ROUGHNESS = v_rough;
	SPECULAR = 0.16;
	RIM = v_rim;
	RIM_TINT = 0.7;
}
