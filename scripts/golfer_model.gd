class_name GolferModel
extends RefCounted
# Loads the golfer model (assets/golfer.glb, built by tools/build_golfer.py)
# and gives it its materials.
#
# The model has one surface per kind of material: Skin, Hair, Eyes, Shirt,
# Trousers, Belt, Shoes, Cap, Glove and Metal. Colours are stored in the mesh as
# vertex colours (painted by the build script). What makes each surface look
# like its material is:
#   * a small tiling "detail" normal map (skin pores, the knit of the polo,
#     the twill of the trousers, leather grain, hair strands), which catches
#     the light as tiny bumps without adding any triangles;
#   * roughness (how blurry the reflections are: skin is a bit shiny, cotton
#     is very matte);
#   * subsurface scattering on skin (light that enters the skin, spreads and
#     comes back out a little redder: it is what stops skin looking like
#     plastic);
#   * a rim / "sheen" term on fabric, the soft bright edge you see on cloth
#     when the light grazes it.
# All the surfaces share one small shader (written below as text) and only
# change its settings.

const MODEL := "res://assets/golfer.glb"
const TEX := "res://assets/golfer/"

# The shader. COLOR is the vertex colour; its alpha channel is used as a
# "shine" value (1 = normal, lower = glossier, e.g. lips and the T-zone).
const SHADER_CODE := """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale = 20.0;     // how many times the detail repeats per UV unit
uniform float detail_strength = 0.5;   // how deep the tiny bumps look
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform bool use_albedo_tex = false;   // the eyes use a real texture
uniform float roughness_base = 0.6;
uniform float shine_amount = 0.0;      // how much a low vertex alpha lowers roughness
uniform float specular_amount = 0.5;
uniform float metallic_amount = 0.0;
uniform float sss = 0.0;               // subsurface scattering strength
uniform float rim_amount = 0.0;        // fabric sheen at grazing angles
uniform float rim_tint_amount = 0.5;   // 0 = white sheen, 1 = sheen in the cloth's colour
uniform float clearcoat_amount = 0.0;  // a wet/varnished top layer (eyes, shoe leather)
uniform float anisotropy_amount = 0.0; // stretched highlights along hair strands
uniform float ao_floor = 1.0;          // darkens creases: vertex colour brightness below this

uniform float fade = 1.0;
// Round 105: a depth-only nudge toward the camera for the belt and buckle,
// which sit within millimetres of the trousers' waistband and flickered
// against it (see shaders/caddy.gdshader). Not in the sun's shadow pass.
uniform float depth_pull = 0.0;

#ifdef FACE_HQ
// Round 107: High and Ultra only; see shaders/face_hq.gdshaderinc.
#include "res://shaders/face_hq.gdshaderinc"
#endif

void vertex() {
#ifdef FACE_HQ
	v_brim = face_brim((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
#endif
	if (depth_pull > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
		vec3 cam = inverse(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
		VERTEX = mix(VERTEX, cam, depth_pull);
	}
}

void fragment() {
	// Round 13: fade the golfer in when he steps up to a new ball, with a
	// screen-space dither so it works in the opaque pass on every renderer.
	if (fade < 0.999) {
		float d = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (d >= fade) {
			discard;
		}
	}
	vec3 c = COLOR.rgb;
	if (use_albedo_tex) {
		c *= texture(albedo_tex, UV).rgb;
	}
	ALBEDO = c;
	NORMAL_MAP = texture(detail_normal, UV * detail_scale).rgb;
	NORMAL_MAP_DEPTH = detail_strength;
	ROUGHNESS = clamp(roughness_base - shine_amount * (1.0 - COLOR.a), 0.04, 1.0);
	SPECULAR = specular_amount;
	METALLIC = metallic_amount;
	if (sss > 0.0) {
		SSS_STRENGTH = sss;
	}
	if (rim_amount > 0.0) {
		RIM = rim_amount;
		RIM_TINT = rim_tint_amount;
	}
	if (clearcoat_amount > 0.0) {
		CLEARCOAT = clearcoat_amount;
		CLEARCOAT_ROUGHNESS = 0.15;
	}
	if (anisotropy_amount > 0.0) {
		ANISOTROPY = anisotropy_amount;
		ANISOTROPY_FLOW = vec2(0.0, 1.0);
	}
#ifdef FACE_HQ
#include "res://shaders/face_hq_fragment.gdshaderinc"
#endif
}
"""

static var _shader: Shader
static var _shader_2s: Shader
static var _shader_hq: Shader
static var _shader_hq_2s: Shader


## Round 107: the more realistic faces (and skin) are for High and Ultra on
## the full renderer only; Balanced, laptop mode and the lighter renderer
## keep the plain shader, unchanged.
static func faces_hq(quality: int) -> bool:
	return quality >= 1 and not Perf.laptop and RenderingServer.get_current_rendering_method() == "forward_plus"


## The golfer's model with its materials. `hq` (see faces_hq) picks the High
## and Ultra skin, eyes and brim shade, and adds a FaceRig that keeps the
## brim shade on the head.
static func instantiate(hq := false) -> Node3D:
	var scene: PackedScene = load(MODEL)
	var node: Node3D = scene.instantiate()
	var mi := find_mesh(node)
	if mi:
		mi.mesh = frame_fixed(mi.mesh)
		var sk := find_skeleton(node)
		var b := brim_of(mi, sk) if hq else Vector4.ZERO
		for s in mi.mesh.get_surface_count():
			var name := ""
			var m := mi.mesh.surface_get_material(s)
			if m:
				name = m.resource_name
			var mat := material_for(name, hq)
			if hq and name in ["Skin", "Eyes"]:
				if b != Vector4.ZERO:
					mat.set_shader_parameter("brim", b)
				else:
					mat.set_shader_parameter("brim_amount", 0.0)
			mi.set_surface_override_material(s, mat)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if hq and sk and b != Vector4.ZERO:
			var rig := FaceRig.new()
			rig.name = "FaceRig"
			rig.sk = sk
			rig.mi = mi
			rig.head = sk.find_bone("head")
			node.add_child(rig)
	return node


## Round 109: the model with every vertex's tangent at right angles to its
## normal. The belt's loops in assets/golfer.glb have UVs projected flat
## from above, so on their left and right side faces the UVs collapse to a
## line and the import makes a tangent pointing straight along the normal
## (24 vertices). Godot's own vertex shader takes
## normalize(cross(normal, tangent)) for the tangent frame's third axis:
## normalize(0), undefined in GLSL and NaN on most real GPUs, and since this
## shader uses a normal map and anisotropy the NaN goes into the lighting:
## white or flickering pixels on the belt that the bloom spreads, the
## "blinding" belt the player saw on the caddie (and the golfer, same mesh),
## on every graphics setting. Such a tangent is replaced by one at right
## angles to the normal (round the body, as the belt runs), once per run
## when the model first loads. Only the packed position/normal/tangent
## buffer of the surfaces concerned is rewritten, so every other vertex,
## the LODs, colours, UVs and skinning stay exactly as they were.
static var _frames_fixed := {}

static func frame_fixed(mesh: Mesh) -> Mesh:
	var am := mesh as ArrayMesh
	if am == null or _frames_fixed.has(am.get_rid().get_id()):
		return mesh
	_frames_fixed[am.get_rid().get_id()] = true
	for s in am.get_surface_count():
		var arr := am.surface_get_arrays(s)
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		if arr[Mesh.ARRAY_TANGENT] == null:
			continue
		var t: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
		if t.size() != n.size() * 4:
			continue
		var changed := 0
		for i in n.size():
			var nv := n[i]
			var tv := Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2])
			if tv.is_finite() and (tv - nv * nv.dot(tv)).length_squared() > 0.0004:
				continue
			# A tangent round the body: across the up axis and the normal.
			var o := (Vector3.UP.cross(nv) if absf(nv.y) < 0.95 else Vector3.RIGHT.cross(nv)).normalized()
			t[i * 4] = o.x
			t[i * 4 + 1] = o.y
			t[i * 4 + 2] = o.z
			t[i * 4 + 3] = -1.0 if t[i * 4 + 3] < 0.0 else 1.0
			changed += 1
		if changed == 0:
			continue
		arr[Mesh.ARRAY_TANGENT] = t
		# Let the engine pack the repaired arrays in the surface's own format,
		# then copy just that packed vertex buffer over the old one.
		var flags := am.surface_get_format(s) & ~(Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL
			| Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV
			| Mesh.ARRAY_FORMAT_TEX_UV2 | Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_WEIGHTS
			| Mesh.ARRAY_FORMAT_INDEX)
		var tmp := ArrayMesh.new()
		tmp.add_surface_from_arrays(am.surface_get_primitive_type(s), arr, [], {}, flags)
		var src := RenderingServer.mesh_get_surface(am.get_rid(), s)
		var dst := RenderingServer.mesh_get_surface(tmp.get_rid(), 0)
		var sv: PackedByteArray = src.get("vertex_data", PackedByteArray())
		var dv: PackedByteArray = dst.get("vertex_data", PackedByteArray())
		if src.get("format") == dst.get("format") and sv.size() == dv.size() and src.get("aabb") == dst.get("aabb"):
			am.surface_update_vertex_region(s, 0, dv)
		else:
			push_warning("GolferModel: could not repair the tangents of surface %d" % s)
	return mesh


## Round 107: where the cap's brim is, in the head bone's space (the face is
## toward -z): x = height of its underside, y = z of its tip, z = its half
## width, w = z of the forehead under it. Measured once from the model's
## Cap and Skin surfaces, so a new model or cap from Astra just works.
## Zero when there is no cap (then there is no brim shade).
static var _brim_cache := {}

static func brim_of(mi: MeshInstance3D, sk: Skeleton3D) -> Vector4:
	if mi == null or sk == null or sk.find_bone("head") < 0:
		return Vector4.ZERO
	var key := mi.mesh.get_rid().get_id()
	if _brim_cache.has(key):
		return _brim_cache[key]
	var inv := sk.get_bone_global_rest(sk.find_bone("head")).affine_inverse()
	var cap := PackedVector3Array()
	var skin := PackedVector3Array()
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		var nm := m.resource_name if m else ""
		if nm == "Cap" or nm == "Skin":
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var l := inv * v
				if l.length() < 0.35:
					(cap if nm == "Cap" else skin).append(l)
	var r := Vector4.ZERO
	if cap.size() > 0 and skin.size() > 0:
		# The forehead: the front-most skin near the middle, at eye height
		# and above.
		var cap_low := INF
		for l in cap:
			cap_low = minf(cap_low, l.y)
		var fore := INF
		for l in skin:
			if absf(l.x) < 0.03 and l.y > cap_low - 0.03 and l.y < cap_low + 0.03:
				fore = minf(fore, l.z)
		var under := INF
		var tip := INF
		var half := 0.0
		for l in cap:
			if l.z < fore - 0.01:
				under = minf(under, l.y)
				tip = minf(tip, l.z)
				half = maxf(half, absf(l.x))
		if fore < INF and tip < fore - 0.03:
			r = Vector4(under, tip, half, fore)
	_brim_cache[key] = r
	return r


static func find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r := find_mesh(c)
		if r:
			return r
	return null


static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r := find_skeleton(c)
		if r:
			return r
	return null


## The shader, compiled once and shared. Cloth (shirt, trousers, cap) is
## drawn from both sides, so a second copy has back-face culling off.
static func _get_shader(two_sided: bool, hq := false) -> Shader:
	if not _shader:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
		_shader_2s = Shader.new()
		_shader_2s.code = SHADER_CODE.replace("cull_back", "cull_disabled")
	if hq:
		if not _shader_hq:
			_shader_hq = Shader.new()
			_shader_hq.code = hq_code(SHADER_CODE)
			_shader_hq_2s = Shader.new()
			_shader_hq_2s.code = hq_code(SHADER_CODE.replace("cull_back", "cull_disabled"))
		return _shader_hq_2s if two_sided else _shader_hq
	return _shader_2s if two_sided else _shader


## Round 107: a shader's High/Ultra version: FACE_HQ switched on and skin's
## own scattering profile (red light travels further under the skin than
## green and blue) in place of the generic one.
static func hq_code(code: String) -> String:
	code = code.replace("shader_type spatial;", "shader_type spatial;\n#define FACE_HQ")
	return code.replace("render_mode cull_", "render_mode sss_mode_skin, cull_")


static func _tex(name: String) -> Texture2D:
	return load(TEX + name) as Texture2D


## Settings for each surface. detail_scale is "repeats per UV unit": the body
## UVs cover roughly 1.8 m of body per unit, the trousers' UVs about 20 m,
## and the shoes' UVs are in metres.
const MATTE := {
	"Skin": {"roughness_base": 0.73, "specular_amount": 0.17, "rim_amount": 0.012, "clearcoat_amount": 0.0, "shine_amount": 0.05},
	"Hair": {"roughness_base": 0.77, "specular_amount": 0.17, "rim_amount": 0.018, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Eyes": {"roughness_base": 0.27, "specular_amount": 0.38, "rim_amount": 0.0, "clearcoat_amount": 0.12, "shine_amount": 0.0},
	"Shirt": {"roughness_base": 0.94, "specular_amount": 0.105, "rim_amount": 0.015, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Trousers": {"roughness_base": 0.93, "specular_amount": 0.095, "rim_amount": 0.012, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Cap": {"roughness_base": 0.92, "specular_amount": 0.12, "rim_amount": 0.014, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Shoes": {"roughness_base": 0.8, "specular_amount": 0.15, "rim_amount": 0.0, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Belt": {"roughness_base": 0.76, "specular_amount": 0.16, "rim_amount": 0.0, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Glove": {"roughness_base": 0.84, "specular_amount": 0.14, "rim_amount": 0.01, "clearcoat_amount": 0.0, "shine_amount": 0.0},
	"Metal": {"roughness_base": 0.52, "specular_amount": 0.36, "rim_amount": 0.0, "clearcoat_amount": 0.0, "shine_amount": 0.0},
}


## Round 105: how far toward the camera (a fraction of the distance) the
## belt and the buckle on it are drawn in depth: 0.25% is 1.2 cm at 5 m,
## enough for a 16-bit depth buffer there, and less than a hand resting on
## the belt stands off it. The buckle a little more, so it stays on top.
const BELT_PULL := 0.0025
const BUCKLE_PULL := 0.0032



## Round 107: High and Ultra settings on top of the matte finishes, for the
## surfaces of the face. Skin: Godot's skin scattering, a little more of the
## soft sheen real skin has (still far from plastic: plastic is a sharp,
## even highlight), glossier lips and T-zone (from the vertex alpha), light
## through the ears when the sun is behind, and the brim shade. Eyes: a wet,
## sharp highlight (the catchlight that makes eyes read as alive) and the
## brim shade. Balanced never sees these.
const FACE_HQ := {
	"Skin": {"roughness_base": 0.62, "specular_amount": 0.3, "shine_amount": 0.2, "sss": 0.55,
		"transmit": 0.4, "transmit_depth": 0.06, "brim_amount": 0.5},
	"Eyes": {"roughness_base": 0.1, "specular_amount": 0.5, "clearcoat_amount": 0.6,
		"clearcoat_rough": 0.04, "brim_amount": 0.55},
}

## Round 107: optional maps Astra can add next to the other golfer textures,
## named after the surface in lower case: assets/golfer/skin_albedo.png,
## skin_normal.png, skin_rough.png, skin_ao.png, skin_sss.png (and the same
## for eyes_ or hair_). Used on High and Ultra only; see notes/ART_NOTES.md.
const MAPS := {"albedo": "map_albedo", "normal": "map_normal", "rough": "map_rough", "ao": "map_ao", "sss": "map_sss"}


static func material_for(name: String, hq := false) -> ShaderMaterial:
	var two_sided := name in ["Shirt", "Trousers", "Cap"]
	var m := ShaderMaterial.new()
	m.shader = _get_shader(two_sided, hq)
	var p := {}
	match name:
		"Skin":
			# Pores repeat every ~3 cm; skin is slightly glossy, more so on
			# the lips and the T-zone of the face.
			p = {"detail_normal": "skin_n.png", "detail_scale": 60.0, "detail_strength": 0.35,
				"roughness_base": 0.52, "shine_amount": 0.32, "specular_amount": 0.38,
				"sss": 0.32, "rim_amount": 0.08, "rim_tint_amount": 0.7}
		"Hair":
			p = {"detail_normal": "hair_n.png", "detail_scale": 70.0, "detail_strength": 0.8,
				"roughness_base": 0.45, "specular_amount": 0.45, "anisotropy_amount": 0.5,
				"rim_amount": 0.15, "rim_tint_amount": 0.6}
		"Eyes":
			p = {"detail_normal": "skin_n.png", "detail_scale": 1.0, "detail_strength": 0.0,
				"use_albedo_tex": true, "albedo_tex": "eye.png",
				"roughness_base": 0.06, "specular_amount": 0.6, "clearcoat_amount": 1.0}
		"Shirt":
			# Pique knit cells about 1.5 mm across; cotton is very matte with a
			# soft sheen at grazing angles.
			p = {"detail_normal": "pique_n.png", "detail_scale": 75.0, "detail_strength": 0.7,
				"roughness_base": 0.88, "specular_amount": 0.3,
				"rim_amount": 0.32, "rim_tint_amount": 0.75}
		"Trousers":
			p = {"detail_normal": "twill_n.png", "detail_scale": 900.0, "detail_strength": 0.55,
				"roughness_base": 0.84, "specular_amount": 0.3,
				"rim_amount": 0.22, "rim_tint_amount": 0.8}
		"Shoes":
			# Leather grain every ~4 cm, with a light clear finish.
			p = {"detail_normal": "leather_n.png", "detail_scale": 25.0, "detail_strength": 0.4,
				"roughness_base": 0.42, "specular_amount": 0.5, "clearcoat_amount": 0.25}
		"Belt":
			p = {"detail_normal": "leather_n.png", "detail_scale": 12.0, "detail_strength": 0.5,
				"roughness_base": 0.45, "specular_amount": 0.45, "clearcoat_amount": 0.2,
				"depth_pull": BELT_PULL}
		"Cap":
			p = {"detail_normal": "twill_n.png", "detail_scale": 110.0, "detail_strength": 0.5,
				"roughness_base": 0.85, "specular_amount": 0.3,
				"rim_amount": 0.25, "rim_tint_amount": 0.8}
		"Glove":
			p = {"detail_normal": "leather_n.png", "detail_scale": 140.0, "detail_strength": 0.45,
				"roughness_base": 0.6, "specular_amount": 0.4, "rim_amount": 0.1}
		"Metal":
			p = {"detail_normal": "leather_n.png", "detail_scale": 1.0, "detail_strength": 0.0,
				"roughness_base": 0.32, "specular_amount": 0.5, "metallic_amount": 0.85,
				"depth_pull": BUCKLE_PULL}
		_:
			p = {"detail_normal": "twill_n.png", "detail_strength": 0.0, "roughness_base": 0.8}
	# Round 16: Astra's matte finishes (notes/ART_NOTES.md, "Matte
	# finishes"): less gloss, softer rims. A zero for a setting the surface
	# didn't use is left out, so it keeps its default.
	var matte: Dictionary = MATTE.get(name, {})
	for k in matte:
		if float(matte[k]) == 0.0 and not p.has(k):
			continue
		p[k] = matte[k]
	if hq:
		var extra: Dictionary = FACE_HQ.get(name, {})
		for k in extra:
			p[k] = extra[k]
		for suffix in MAPS:
			var path: String = TEX + name.to_lower() + "_" + suffix + ".png"
			if name != "" and ResourceLoader.exists(path):
				p[MAPS[suffix]] = path.get_file()
				m.set_shader_parameter("use_" + MAPS[suffix], true)
	for k in p:
		var v: Variant = p[k]
		if v is String:
			v = _tex(v)
		m.set_shader_parameter(k, v)
	return m


## Round 107: tells the High/Ultra face materials where the head is, every
## frame, for the shade under the cap's brim (a matrix from the world into the
## head bone's space). Runs after the golfer's or caddie's pose is set
## (process priority 102: the golfer's late pose catch-up runs at 101), and
## also while paused (photo mode).
class FaceRig extends Node:
	var sk: Skeleton3D
	var mi: MeshInstance3D
	var head := -1
	var _mats: Array[ShaderMaterial] = []
	var _found := false
	var _last := Transform3D()

	func _init() -> void:
		process_priority = 102
		process_mode = Node.PROCESS_MODE_ALWAYS

	## The materials with brim shade (found on the first frame, after a
	## caddie has swapped in his own materials).
	func collect() -> void:
		_found = true
		_mats.clear()
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s) as ShaderMaterial
			if m == null:
				continue
			var v: Variant = m.get_shader_parameter("brim_amount")
			if v != null and float(v) > 0.0:
				_mats.append(m)

	func _process(_dt: float) -> void:
		if head < 0 or not is_instance_valid(sk) or not is_instance_valid(mi):
			return
		if not _found:
			collect()
		if _mats.is_empty() or not mi.is_visible_in_tree():
			return
		var inv := (sk.global_transform * sk.get_bone_global_pose(head)).affine_inverse()
		if inv.is_equal_approx(_last):
			return
		_last = inv
		var pj := Projection(inv)
		for m in _mats:
			m.set_shader_parameter("head_inv", pj)
