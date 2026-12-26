shader_type spatial;
// Round 85: the bits a shot throws up (turf, soil, sand, grass, water
// drops; scripts/shot_fx.gd), drawn as small ragged cut-outs that face the
// camera and spin. They are lit as if they lay flat on the ground, so they
// take the same light as the grass and sand around them whichever way the
// sun is: a plain camera-facing card is dark with the sun behind it, which
// turned a bunker blast grey.
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D shape : filter_linear_mipmap, repeat_disable;
uniform float gloss = 0.0;          // water drops: wet and shiny

void vertex() {
	// Face the camera, turn by the particle's angle, keep its size.
	mat4 m = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	m = m * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float s = texture(shape, UV).a;
	// Colours are given as seen (sRGB); the full renderer lights in linear.
	ALBEDO = OUTPUT_IS_SRGB ? COLOR.rgb : COLOR.rgb * COLOR.rgb;
	ALPHA = s;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// Lit like the ground under them, tipped a little toward the camera.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz + vec3(0.0, 0.0, 0.35));
	ROUGHNESS = mix(0.9, 0.15, gloss);
	SPECULAR = mix(0.2, 0.6, gloss);
	EMISSION = ALBEDO * 0.25 * gloss;
}
