// Round 107 (Claude): the more realistic faces, for High and Ultra on the
// full renderer only. Included by the golfer's shader (scripts/golfer_model.gd)
// and shaders/caddy.gdshader inside "#ifdef FACE_HQ", which only their
// High/Ultra versions define (GolferModel.hq_code), so Balanced compiles
// none of it. The statements that write the material are in
// face_hq_fragment.gdshaderinc.
//
//   * Optional maps for a surface, in its own UVs (MakeHuman's layout for the
//     body): base colour (replaces the vertex colour), normal map (blended
//     with the tiling detail normal), roughness (green channel), cavity AO
//     (red) and a scatter mask (red: white = thin skin that light shines
//     through, black = none). GolferModel.material_for() finds them by name.
//   * Light shining through thin skin (ears, nostrils, fingers) when the sun
//     is behind, using the shadow map as the thickness (Godot's
//     "transmittance").
//   * Shade under the cap's brim: the brim keeps most of the sky's light off
//     the eyes and upper face. The brim's size comes from the model
//     (GolferModel.brim_of()); head_inv (world to head-bone space) is set
//     every frame by GolferModel.FaceRig.
uniform sampler2D map_albedo : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D map_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D map_rough : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D map_ao : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D map_sss : hint_default_white, filter_linear_mipmap_anisotropic;
uniform bool use_map_albedo = false;
uniform bool use_map_normal = false;
uniform bool use_map_rough = false;
uniform bool use_map_ao = false;
uniform bool use_map_sss = false;
uniform float map_normal_strength = 1.0;
uniform float transmit = 0.0;          // 0 = off, else how strongly light comes through
uniform float transmit_depth = 0.08;   // how thick (m, roughly) skin can be and still let light through
uniform float clearcoat_rough = 0.15;
uniform float brim_amount = 0.0;       // 0 = no brim shade, 1 = the brim blocks all the sky it covers
uniform mat4 head_inv;
uniform vec4 brim = vec4(0.056, -0.19, 0.1, -0.09);  // underside height, tip z, half width, forehead z (head-bone space; the face is toward -z)
varying float v_brim;

// How much sky a point of the face (world position) still sees past the
// brim: 1 = all of it.
float face_brim(vec3 world) {
	// No brim, or the head's matrix not set yet (FaceRig sets it each frame).
	if (brim_amount <= 0.0 || head_inv[3][3] == 0.0) {
		return 1.0;
	}
	vec3 h = (head_inv * vec4(world, 1.0)).xyz;
	float below = brim.x - h.y;
	float reach = max(h.z - brim.y, 0.01);
	// Seen from a point under the brim, the sky above e = atan(below / reach)
	// is behind the brim. For a face looking forward, sky light counts by
	// cos^2 of its height, so the low sky the brim leaves open matters most:
	// the share blocked is 1 - (e/2 + sin(2e)/4) / (pi/4). Away from the
	// middle and toward the back of the head there is no brim overhead.
	float e = atan(max(below, 0.0), reach);
	float cover = 1.0 - (0.5 * e + 0.25 * sin(2.0 * e)) / 0.7854;
	cover *= smoothstep(-0.012, 0.004, below);
	cover *= 1.0 - smoothstep(brim.z * 0.65, brim.z + 0.035, abs(h.x));
	cover *= 1.0 - smoothstep(brim.w + 0.05, brim.w + 0.11, h.z);
	return 1.0 - brim_amount * clamp(cover, 0.0, 1.0);
}
