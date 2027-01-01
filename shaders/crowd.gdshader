// Tournament spectators (scripts/gallery.gd, meshes from tools/blender_crowd.py).
//
// One mesh per kind of person is drawn thousands of times with a MultiMesh.
// Everything that makes the crowd feel alive happens here, on the GPU,
// without any per-person script work:
//
//  * Colours. Each face's UV.x says what it is (skin, shirt, trousers, hat,
//    hair, shoes, dark trim, white trim). Each person's INSTANCE_CUSTOM holds
//    palette numbers for shirt, trousers, hat, skin and hair, so one mesh can
//    wear many outfits.
//  * Body parts. Each face's UV.y says which part it belongs to (torso, head,
//    upper/lower arm and leg, left and right). Parts are turned about their
//    joints (shoulder, elbow, neck, hip, knee) like a very small skeleton.
//  * Poses. Every arm pose (clapping, arms up, hands on head, folded arms,
//    hands on hips...) is four angles: raise forward, raise sideways, elbow
//    bend and forearm turn-in. They were found with a small fitting script so
//    the hands land in the right place (clap: hands together in front of the
//    chest). Poses blend smoothly into each other.
//  * Reactions. The game sets one reaction (what to do, where it started and
//    when). Each person starts a little later the further away they are, so
//    applause and groans ripple outward through the gallery.
//  * Looking. People turn their body and head toward `focus` (the golfer or
//    the ball in the air).
//  * Walking. INSTANCE_CUSTOM.w > 0 swings the legs and arms (the following
//    gallery); the script moves the person.
//  * Round 8: holding things. INSTANCE_CUSTOM.x / 256 says what the right
//    hand holds (1 beer, 2 water, 3 hot dog, 4 a marshal's QUIET sign). The
//    held item is its own mesh drawn with item_mode = 1: it is skinned to
//    the right forearm, so it follows the arm exactly. Drinkers take a sip
//    now and then. Marshals lift their signs with sign_up.
//  * Round 79: no two people move in time. Each has their own tempo for the
//    idle sway, glances and weight shifts, their own reaction time (most
//    react at once, a few are late), clap speed and how hard they clap,
//    and some follow the ball a beat behind the rest.
//  * Round 113: the hush. While a putt tracks at the hole the game raises
//    `tension`: people within about 70 m of the cup lean in, each joining
//    at their own moment; some bring their hands up to the chin, some clasp
//    them. It gives way at once to the reaction that follows.
//  * Round 8: shuffling. With shuffle > 0 about half the people take a small
//    step to a new spot every 9 to 18 seconds, so the crowd is never frozen.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float now = 0.0;               // seconds, set by the script every frame
uniform vec3 focus = vec3(0.0, 0.0, 100.0);
uniform vec3 focus_lag = vec3(0.0, 0.0, 100.0);   // round 79: focus eased more slowly (some people are slow to pick the ball up)
uniform float focus_on = 1.0;          // 0 = everyone looks straight ahead
uniform float body_drop = 0.0;         // seated people sit this much lower (m)
uniform float body_turn_max = 0.9;     // how far the whole body may turn (rad)
uniform float item_mode = 0.0;         // 1 = this mesh is a held item (vertex colours)
uniform float sign_up = 0.0;           // 0 = marshals hold signs low, 1 = raised
uniform float shuffle = 0.0;           // 1 = people take a small step now and then
uniform float shuffle_now = 0.0;       // round 13: the shuffle clock, paused while the player hits
uniform float move_k = 1.0;            // round 13: 0 while the player lines up and hits (everyone still)

// Reaction: kind mix (x = cheer share, y = clap share, z = groan share,
// w = hands-to-face share), where and when it started.
uniform vec4 react_mix = vec4(0.0);
uniform vec3 react_origin = vec3(0.0);
uniform float react_time = -100.0;
uniform float react_dur = 4.0;
uniform float react_radius = 200.0;    // people further away don't react
uniform float react_speed = 45.0;      // ripple speed (m/s)
uniform float react_energy = 1.0;      // how hard they clap / jump
uniform float tension = 0.0;           // round 113: 0..1, the hush as a putt tracks
uniform vec3 tension_origin = vec3(0.0);

uniform vec3 shirt_pal[16];
uniform vec3 pants_pal[8];
uniform vec3 hat_pal[16];
uniform vec3 skin_pal[6];
uniform vec3 hair_pal[6];

// Joints for a standing 1.76 m person (left side; the right is mirrored).
const vec3 SHOULDER = vec3(0.175, 1.43, -0.01);
const vec3 ELBOW = vec3(0.215, 1.15, -0.02);
const vec3 HIP = vec3(0.095, 0.93, 0.0);
const vec3 KNEE = vec3(0.10, 0.51, 0.02);
const float NECK_Y = 1.52;

varying flat vec3 v_col;
varying flat float v_rough;
varying flat float v_rim;
varying float v_shade;
varying vec3 pattern_pos;
varying flat float detail_kind;
varying flat float personality;
varying float detail_fade;
#ifdef FACE_HQ
// Round 107: High and Ultra only (Gallery defines FACE_HQ in its copy of this
// shader there): skin scatters light like skin, and eyes get a wet glint.
varying flat float v_skin;
#endif

mat3 rot_x(float a) { float c = cos(a), s = sin(a); return mat3(vec3(1, 0, 0), vec3(0, c, s), vec3(0, -s, c)); }
mat3 rot_y(float a) { float c = cos(a), s = sin(a); return mat3(vec3(c, 0, -s), vec3(0, 1, 0), vec3(s, 0, c)); }
mat3 rot_z(float a) { float c = cos(a), s = sin(a); return mat3(vec3(c, s, 0), vec3(-s, c, 0), vec3(0, 0, 1)); }

float hash1(float n) { return fract(sin(n * 91.3458) * 47453.5453); }
float walk_free(float w) { return 1.0 - clamp(w * 2.0, 0.0, 1.0); }

// Arm poses in degrees: forward raise, sideways raise, elbow bend, forearm turn-in.
const vec4 P_REST  = vec4(3.0, 4.0, 8.0, 0.0);
const vec4 P_CLASP = vec4(0.5, -2.0, 45.0, 54.0);
const vec4 P_FOLD  = vec4(25.0, -8.0, 76.0, 83.0);
const vec4 P_HIPS  = vec4(-11.0, 37.0, 71.0, 78.0);
const vec4 P_CLAP  = vec4(18.0, 1.0, 81.0, 40.0);
const vec4 P_CHEER = vec4(6.0, 162.0, 6.0, -31.0);
const vec4 P_HEAD  = vec4(9.0, 130.0, 109.0, -85.0);
const vec4 P_FACE  = vec4(78.0, 18.0, 116.0, 33.0);
// Round 8: holding a drink or a hot dog in front of the belt, taking a sip,
// and a marshal's sign held low or raised high. (Marshal poses are copied in
// scripts/gallery.gd, which places the sign on the hand.)
const vec4 P_HOLD  = vec4(10.0, 6.0, 82.0, 12.0);
const vec4 P_SIP   = vec4(38.0, -6.0, 138.0, 36.0);
const vec4 P_SIGN_DOWN = vec4(6.0, 8.0, 70.0, 0.0);
const vec4 P_SIGN_UP   = vec4(112.0, 10.0, 14.0, 0.0);

void vertex() {
	// glTF stores V flipped (1 - v), so the part is read from 1 - UV.y.
	vec2 ids = floor(vec2(UV.x, 1.0 - UV.y) * vec2(8.0, 16.0));
	int region = int(ids.x);
	int part = int(ids.y);
	float seed = INSTANCE_CUSTOM.z;
	float walk = clamp(INSTANCE_CUSTOM.w, 0.0, 1.0);
	vec3 origin = MODEL_MATRIX[3].xyz;
	int hold = int(mod(floor(INSTANCE_CUSTOM.x / 256.0), 8.0));
	bool marshal = hold == 4;

	// ---- shuffling: a small step to a new spot now and then ----------------
	vec2 sh_off = vec2(0.0);
	if (shuffle > 0.0 && !marshal && hash1(seed * 8.3) < 0.55) {
		float period = 9.0 + 9.0 * hash1(seed * 4.1);
		float tclk = shuffle_now + seed * 53.0;
		float k = floor(tclk / period);
		float tin = tclk - k * period;
		vec2 a0 = vec2(hash1(k * 1.7 + seed * 9.0), hash1(k * 2.9 + seed * 5.0)) - 0.5;
		vec2 a1 = vec2(hash1((k + 1.0) * 1.7 + seed * 9.0), hash1((k + 1.0) * 2.9 + seed * 5.0)) - 0.5;
		float m = smoothstep(0.0, 1.3, tin);
		sh_off = mix(a0, a1, m) * 0.55 * shuffle;
		walk = max(walk, sin(3.1416 * clamp(tin / 1.3, 0.0, 1.0)) * 0.7 * shuffle * move_k);
	}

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
	if (item_mode > 0.5) {
		col = COLOR.rgb;
		rough = COLOR.a;
		rim = 0.1;
	}
	// Rest-space features stay registered while the head turns or the arms move.
	pattern_pos = VERTEX + vec3(0.0, body_drop, 0.0);
	detail_kind = -1.0;
	personality = seed;
	detail_fade = 1.0 - smoothstep(5.0, 13.0, distance(CAMERA_POSITION_WORLD, origin));
	if (item_mode < 0.5) {
		if (part == 1 && (region == 0 || region == 4 || region == 6)) {
			detail_kind = float(region);
		}
		if (region == 1 || region == 2) {
			detail_kind = float(region);
			col = mix(col, vec3(dot(col, vec3(0.24, 0.64, 0.12))), 0.17) * 0.76;
		}
	}
	v_col = col;
#ifdef FACE_HQ
	v_skin = (item_mode < 0.5 && region == 0) ? 1.0 : 0.0;
#endif
	v_rough = rough;
	v_rim = rim;
	v_shade = item_mode > 0.5 ? 1.0 : COLOR.r;

	// ---- reaction for this person -------------------------------------------
	float dist_r = length(origin.xz - react_origin.xz);
	// Round 79: reaction time skewed: most people within a quarter second,
	// a few nearly a second late (they were looking elsewhere).
	float rt = hash1(seed * 3.1);
	float tr = now - react_time - dist_r / react_speed - (0.08 + 0.85 * rt * rt * rt);
	float dur = react_dur * (0.7 + 0.6 * hash1(seed * 5.7));
	float renv = smoothstep(0.0, 0.3, tr) * (1.0 - smoothstep(dur - 0.9, dur, tr));
	renv *= 1.0 - smoothstep(react_radius * 0.75, react_radius, dist_r);
	float pick = hash1(seed * 7.77);
	float w_cheer = step(pick, react_mix.x);
	float w_clap = step(react_mix.x, pick) * step(pick, react_mix.x + react_mix.y);
	float w_groan = step(react_mix.x + react_mix.y, pick) * step(pick, react_mix.x + react_mix.y + react_mix.z);
	float w_face = step(react_mix.x + react_mix.y + react_mix.z, pick) * step(pick, react_mix.x + react_mix.y + react_mix.z + react_mix.w);
	w_cheer *= renv; w_clap *= renv; w_groan *= renv; w_face *= renv;
	float tt = now + seed * 17.0;
	// Round 79: each person's own tempo for the idle motions.
	float tempo = 0.72 + 0.56 * hash1(seed * 3.7);
	float ti = tt * tempo;

	// ---- idle pose (each person has a habit) and walking ----------------------
	float habit = hash1(seed * 11.3);
	vec4 idle = P_REST;
	if (habit < 0.18) idle = P_CLASP;
	else if (habit < 0.30) idle = P_FOLD;
	else if (habit < 0.38) idle = P_HIPS;
	idle.x += 2.5 * sin(ti * 0.7);   // a little sway
	idle = mix(idle, P_REST, walk);
	float phase = now * 6.0 + seed * 40.0;   // ~0.95 steps per second per leg
	float swing = sin(phase) * walk;

	// Clap: forearms open and close a few times a second.
	vec4 clap = P_CLAP;
	float clap_rate = 3.3 + hash1(seed * 2.3) * 1.9;
	float clap_hard = 0.7 + 0.5 * hash1(seed * 4.9);
	clap.w += -11.0 * (0.5 + 0.5 * sin(tt * clap_rate * 6.2832)) * react_energy * clap_hard;
	vec4 cheer = P_CHEER;
	cheer.y += 9.0 * sin(tt * 4.5);
	cheer.z += 12.0 * (0.5 + 0.5 * sin(tt * 4.5));

	float w_idle = 1.0 - clamp(w_cheer + w_clap + w_groan + w_face, 0.0, 1.0);
	// Round 113: the hush (each person joins at their own level of it).
	float ten = 0.0;
	if (tension > 0.0 && !marshal) {
		ten = smoothstep(0.45 * rt, 0.45 * rt + 0.35, tension) * w_idle * walk_free(walk);
		ten *= 1.0 - smoothstep(50.0, 75.0, length(origin.xz - tension_origin.xz));
	}
	float tp = hash1(seed * 5.3);
	vec4 tpose = tp < 0.3 ? mix(idle, P_FACE, 0.8) : (tp < 0.55 ? P_CLASP : idle);
	vec4 pose_l = idle * w_idle + clap * w_clap + cheer * w_cheer + P_HEAD * w_groan + P_FACE * w_face;
	pose_l = mix(pose_l, tpose, ten);
	vec4 pose_r = pose_l;
	pose_l.x -= 18.0 * swing;   // arms swing against the legs when walking
	pose_r.x += 18.0 * swing;
	if (habit < 0.30 && habit >= 0.18) { pose_r.x += 4.0; }  // folded arms: one sits over the other
	if (marshal) {
		pose_r = mix(P_SIGN_DOWN, P_SIGN_UP, sign_up);
		pose_l = mix(P_REST, P_CLASP, 0.5);
	} else if (hold > 0) {
		// Drinks and hot dogs: held in front, a sip or a bite every so often,
		// lifted a little when the crowd cheers. Folded arms become a loose rest.
		float sip_period = 11.0 + 10.0 * hash1(seed * 6.6);
		float ts = mod(now + seed * 29.0, sip_period);   // (sip_period is already per person)
		float sip = smoothstep(0.0, 0.7, ts) * (1.0 - smoothstep(2.0, 2.8, ts)) * (1.0 - walk) * move_k;
		vec4 hp = mix(P_HOLD, P_SIP, sip);
		hp.x += 2.0 * sin(tt * 0.6) + 22.0 * w_cheer + 6.0 * swing;
		pose_r = hp;
		if (habit < 0.30 && habit >= 0.18) { pose_l = mix(P_REST, pose_l, w_clap + w_cheer); }
	}
	pose_l = radians(pose_l);
	pose_r = radians(pose_r);

	// ---- move the vertex ------------------------------------------------------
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
	} else if (part >= 6) {
		bool left = part <= 7;
		float sx = left ? 1.0 : -1.0;
		float s = left ? swing : -swing;
		vec3 hp = vec3(HIP.x * sx, HIP.y, HIP.z);
		vec3 kn = vec3(KNEE.x * sx, KNEE.y, KNEE.z);
		mat3 rh = rot_x(-0.42 * s);
		if (part == 7 || part == 9) {
			// Knee bends while the leg swings through behind the body.
			float kb = (0.12 + 0.6 * max(cos(phase + (left ? 0.0 : 3.1416) - 0.8), 0.0)) * walk;
			mat3 rk = rot_x(kb);
			v = kn + rk * (v - kn);
			n = rk * n;
		}
		v = hp + rh * (v - hp);
		n = rh * n;
	}

	// Looking: the body turns part of the way, the head the rest.
	vec3 fwd = normalize(vec3(MODEL_MATRIX[2].x, 0.0, MODEL_MATRIX[2].z));
	// Round 79: some heads pick up the ball later than others.
	vec3 to_f = mix(focus, focus_lag, hash1(seed * 2.9)) - origin;
	float fd = length(to_f.xz);
	float ang = 0.0;
	float pitch = 0.0;
	if (fd > 0.5 && focus_on > 0.0) {
		vec2 f2 = normalize(to_f.xz);
		ang = atan(fwd.x * f2.y - fwd.z * f2.x, dot(fwd.xz, f2));
		ang = -ang;   // +ang turns toward the person's left (+x)
		pitch = clamp(atan(to_f.y - 1.6, fd), -0.45, 0.6);
		ang *= focus_on;
		pitch *= focus_on;
	}
	ang += 0.18 * sin(ti * 0.23) * (1.0 - walk) * (0.25 + 0.75 * move_k);   // glancing around (less while the player hits)
	if (marshal) { ang = 0.0; pitch = 0.0; }        // marshals face the crowd, still
	float body_yaw = clamp(ang * 0.65, -body_turn_max, body_turn_max) * (1.0 - walk);
	float head_yaw = clamp(ang - body_yaw, -1.1, 1.1) * (1.0 - walk * 0.7);
	if (part == 1) {
		vec3 nk = vec3(0.0, NECK_Y, 0.0) + drop;
		// Groaning heads tip back, cheering heads lift.
		float nod = pitch * 0.8 + 0.25 * w_groan + 0.15 * w_cheer + 0.06 * sin(ti * 0.9);
		mat3 rh = rot_y(head_yaw) * rot_x(-nod);
		v = nk + rh * (v - nk);
		n = rh * n;
	}
	// Round 113: leaning in during the hush (seated people only a little).
	if (ten > 0.0) {
		mat3 rl = rot_x(0.11 * ten * (body_drop > 0.01 ? 0.35 : 1.0));
		v = rl * v;
		n = rl * n;
	}
	// Whole body: turn, weight shift, little bounce when cheering or walking.
	mat3 rb = rot_y(body_yaw) * rot_z(0.018 * sin(ti * 0.45) * (1.0 - walk) * (marshal ? 0.0 : 1.0));
	v = rb * v;
	n = rb * n;
	v.y += (0.05 * abs(sin(tt * 4.5)) * w_cheer + 0.025 * abs(sin(phase)) * walk) * react_energy;
	v.xz += sh_off;
	VERTEX = v;
	NORMAL = n;
}

void fragment() {
	vec3 dye = v_col;
#ifdef FACE_HQ
	float wet = 0.0;
#endif
	if (detail_fade > 0.0 && detail_kind >= 0.0) {
		vec3 p = pattern_pos;
		float x = abs(p.x);
		float y = p.y;
		vec3 c = dye;
		if (detail_kind == 1.0 || detail_kind == 2.0) {
			// Gather the shirt above the belt and pull the cloth towards the armholes.
			float pull = sin(26.0 * p.x + 9.0 * p.z + personality * 4.0);
			float waist = exp(-pow(abs(y - 1.136) * 9.2, 2.0));
			float axilla = smoothstep(0.06, 0.16, x) * exp(-pow(abs(y - 1.34) * 10.0, 2.0));
			float crease = sin(89.0 * y + 2.2 * pull + 12.0 * p.y * p.x + 0.8 * sin(43.0 * p.x));
			float shade = waist * crease * smoothstep(0.018, 0.14, x) + axilla * sin(68.0 * y - 47.0 * x + pull);
			if (detail_kind == 2.0) {
				float knee = exp(-pow(abs(y - 0.53) * 8.0, 2.0));
				shade = (knee + 0.5 * waist) * sin(76.0 * y + 30.0 * p.z + pull);
			}
			c *= 0.95 + 0.079 * shade - 0.071 * shade * shade;
		} else if (p.z > 0.045 && y > 1.55) {
			vec2 eye = vec2(x - 0.029, y - 1.650);
			vec2 mouth = vec2(p.x, y - 1.598 - 7.0 * p.x * p.x);
			if (detail_kind == 0.0) {
				vec2 socket = eye / vec2(0.021, 0.012);
				vec2 cheek = (eye + vec2(-0.009, 0.027)) / vec2(0.021, 0.016);
				c *= 1.0 - 0.25 * exp(-dot(socket,socket));
				c *= mix(vec3(1.0), vec3(1.01, 0.92, 0.91), exp(-dot(cheek,cheek)));
				c *= 1.0 - 0.4 * (1.0 - smoothstep(0.001, 0.004, length(vec2(x-0.006, y-1.618))));
				vec2 lips = mouth / vec2(0.023, 0.006);
				c *= mix(vec3(1.0), vec3(0.83, 0.62, 0.62), 1.0 - smoothstep(0.4,1.3,length(lips)));
				float chin = 1.0 - smoothstep(1.58, 1.635, y);
				c *= 1.0 - chin * smoothstep(0.57, 0.96, personality) * 0.24;
			} else if (detail_kind == 4.0 && abs(mouth.y) < 0.006 && x < 0.023) {
				c = vec3(0.24, 0.13, 0.105) * (OUTPUT_IS_SRGB ? 1.0 : 0.33);
			} else if (detail_kind == 6.0 && abs(eye.y) < 0.005 && abs(eye.x) < 0.012 && p.z > 0.09) {
				float iris = smoothstep(0.0033, 0.0054, length(eye));
				float lid = smoothstep(0.0014, 0.0039, abs(eye.y));
				c = mix(c, vec3(OUTPUT_IS_SRGB ? 0.53 : 0.26), iris * (1.0 - lid));
#ifdef FACE_HQ
				wet = (1.0 - lid) * detail_fade;
#endif
				c += 0.56 * (1.0 - smoothstep(0.0004, 0.0014, length(eye - vec2(0.001, 0.001))));
			}
		}
		dye = mix(dye, c, detail_fade);
	}
	ALBEDO = dye * v_shade * 0.91;
	ROUGHNESS = v_rough;
	SPECULAR = 0.16;
	RIM = v_rim;
	RIM_TINT = 0.7;
#ifdef FACE_HQ
	SSS_STRENGTH = 0.4 * v_skin;
	ROUGHNESS = mix(mix(v_rough, 0.64, v_skin), 0.14, wet);
	SPECULAR = mix(mix(0.16, 0.26, v_skin), 0.5, wet);
#endif
}
