// Round 107 (Claude): High/Ultra face material, the statements at the end of
// fragment() (see face_hq.gdshaderinc). FACE_ALBEDO_MUL tints a base colour
// map (the caddie's skin tone); plain white when the shader doesn't set it.
#ifndef FACE_ALBEDO_MUL
#define FACE_ALBEDO_MUL vec3(1.0)
#endif
{
	if (use_map_albedo) {
		ALBEDO = texture(map_albedo, UV).rgb * FACE_ALBEDO_MUL;
	}
	if (use_map_normal) {
		// Whiteout blend of the surface's own normal map and the tiling detail.
		vec3 a = texture(map_normal, UV).rgb * 2.0 - 1.0;
		vec3 b = texture(detail_normal, UV * detail_scale).rgb * 2.0 - 1.0;
		a.xy *= map_normal_strength;
		b.xy *= detail_strength;
		NORMAL_MAP = normalize(vec3(a.xy + b.xy, a.z * b.z)) * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 1.0;
	}
	if (use_map_rough) {
		ROUGHNESS = clamp(texture(map_rough, UV).g - shine_amount * (1.0 - COLOR.a), 0.04, 1.0);
	}
	float scatter = use_map_sss ? texture(map_sss, UV).r : 1.0;
	if (sss > 0.0) {
		SSS_STRENGTH = sss * scatter;
	}
	if (transmit > 0.0) {
		SSS_TRANSMITTANCE_COLOR = vec4(1.0, 0.42, 0.3, transmit * scatter);
		SSS_TRANSMITTANCE_DEPTH = transmit_depth;
		SSS_TRANSMITTANCE_BOOST = 0.0;
	}
	if (clearcoat_amount > 0.0) {
		CLEARCOAT_ROUGHNESS = clearcoat_rough;
	}
	AO = v_brim * (use_map_ao ? texture(map_ao, UV).r : 1.0);
	AO_LIGHT_AFFECT = 0.0;
}
