// Shared by the grass, flower and tree shaders: gusts. Broad bands of
// stronger wind roll across the course in the wind direction, so the rough
// ripples like a field and the trees lean and toss as each band passes.
// Every surface uses the same world-space pattern, so a gust that combs
// through the fescue reaches the trees next to it at the same moment.
// Returns 0 (calm) to about 1 (the middle of a strong gust).
float wind_gust(vec2 xz, vec2 dir, float strength) {
	vec2 d = dot(dir, dir) > 0.0001 ? normalize(dir) : vec2(1.0, 0.0);
	vec2 side = vec2(-d.y, d.x);
	float along = dot(xz, d);
	float across = dot(xz, side);
	// Gusts travel faster in a stronger wind (metres per second).
	float speed = 3.5 + strength * 8.0;
	// Wavy fronts, so the bands are not ruler straight, and they slowly
	// change shape as they go.
	float bend = sin(across * 0.041 + TIME * 0.13) * 9.0 + sin(across * 0.13 - TIME * 0.27) * 2.5;
	float ph = (along - bend - TIME * speed) / 58.0;
	float k = floor(ph);
	float b = fract(ph);
	// Quick rise, slower fall.
	float g = smoothstep(0.0, 0.14, b) * (1.0 - smoothstep(0.16, 0.62, b));
	// Each band is strong in some places and weak in others along its
	// length; which places changes from one gust to the next.
	g *= 0.5 + 0.5 * sin(across * 0.027 + k * 2.39 + sin(k * 1.7) * 2.0);
	// A second, weaker set of smaller gusts at a slight angle.
	vec2 d2 = normalize(d + side * 0.35);
	float ph2 = (dot(xz, d2) - TIME * speed * 1.15) / 23.0;
	float b2 = fract(ph2);
	float g2 = smoothstep(0.0, 0.2, b2) * (1.0 - smoothstep(0.22, 0.7, b2));
	g2 *= 0.5 + 0.5 * sin(dot(xz, side) * 0.06 + floor(ph2) * 1.31);
	return clamp(g + g2 * 0.45, 0.0, 1.0);
}
