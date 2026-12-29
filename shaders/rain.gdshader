// Round 98: light rain round the camera (see atmosphere.gd _build_rain).
// Each streak is a quad whose four corners share a random spot (COLOR);
// the streak falls and drifts with the wind over TIME and is wrapped into
// a box that moves with the camera, so the rain is always round you with
// nothing for the CPU to do. Thin and faint: light rain reads as fine
// grey lines against the darker trees and hills, almost nothing against
// the sky.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords;

uniform vec3 rain_col : source_color = vec3(0.75, 0.78, 0.82);
uniform float opacity = 0.26;
// The drops' drift with the wind (m/s, x and z).
uniform vec2 wind = vec2(0.0, 0.0);
uniform float fall_speed = 7.5;
// The box round the camera the streaks wrap in (m).
uniform vec3 box = vec3(34.0, 18.0, 34.0);
uniform float streak_len = 0.7;
uniform float streak_w = 0.007;
// Round 101: where the streaks fade in from the lens (m); High and Ultra
// keep them further off (a drop right by the lens is out of focus).
uniform vec2 near_fade = vec2(0.8, 2.2);

varying float v_alpha;

void vertex() {
	vec3 seed = COLOR.rgb;
	float spd = fall_speed * (0.8 + 0.4 * COLOR.a);
	vec3 vel = vec3(wind.x, -spd, wind.y);
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 p = seed * box + vel * TIME;
	vec3 rel = mod(p - cam + box * 0.5, box) - box * 0.5;
	// Slightly more of the box below the eye than above (rain you see is
	// mostly in front of the ground).
	rel.y -= 2.0;
	vec3 centre = cam + rel;
	vec3 dir = normalize(vel);
	vec3 to_cam = cam - centre;
	float dist = length(to_cam);
	vec3 side = normalize(cross(dir, to_cam / max(dist, 0.001)));
	// Far streaks get a little wider (so they stay about a pixel) and fade.
	float w = streak_w * (1.0 + dist * 0.06);
	VERTEX = centre + dir * (UV.y - 0.5) * streak_len * (0.7 + 0.6 * COLOR.a) + side * UV.x * w;
	// None right on the lens, and fade toward the edge of the box.
	v_alpha = smoothstep(near_fade.x, near_fade.y, dist) * (1.0 - smoothstep(box.x * 0.32, box.x * 0.5, dist));
}

void fragment() {
	float across = 1.0 - abs(UV.x);
	float along = sin(UV.y * 3.14159);
	ALBEDO = rain_col;
	ALPHA = opacity * v_alpha * across * along;
}
