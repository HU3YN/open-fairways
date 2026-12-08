class_name Props
extends RefCounted
## Small course props: tee markers, flagstick, cup, yardage posts, a bench,
## a ball washer and sprinkler-head covers.
##
## The shapes are modelled in Blender by tools/blender_props.py and saved in
## assets/props.glb. This script loads that file once, keeps each mesh in a
## dictionary by its name, and builds ready-to-use Node3D props from them.
## The materials are made here in Godot (not taken from Blender) so the
## colours, gloss and special shaders can be tuned in one place.
##
## Every prop's origin is on the ground at its base, with +Y up. Props that
## have a "front" (the bench seat, the yardage number) face +Z.
##
## Example:
##     var m := Props.tee_marker(Color.WHITE)
##     m.position = Vector3(x, ground_y, z)
##     add_child(m)

## Height of the flagstick above the green (7 ft) and where its two flag
## clips are, in metres above the green. Hang the flag cloth between them.
const FLAG_HEIGHT := 2.13
const FLAG_TOP := 2.105
const FLAG_BOTTOM := 1.745
## Real hole size: 108 mm across (4.25 inches).
const CUP_RADIUS := 0.054

# Meshes from assets/props.glb, by node name ("TeeMarker", "Bench", ...).
static var _meshes := {}
# Materials made so far, by a key such as "Dark" or "Paint:ff0000".
static var _mats := {}


# ---------------------------------------------------------------------------
# Public functions: each returns a new Node3D ready to add to the scene.
# ---------------------------------------------------------------------------

## A tee marker painted in colour col (white, blue, red, gold ...).
## About 17 cm across and 10 cm tall. Round, so it has no facing.
static func tee_marker(col: Color) -> Node3D:
	return _make("TeeMarker", {"Paint": _paint(col, 0.18, true)})


## A 7 ft white fibreglass flagstick. Origin at green level; the pole goes
## up +Y to FLAG_HEIGHT. The bottom 10 cm (the metal ferrule) is below the
## origin, where it would sit in the cup.
##
## The pole is only 12.7 mm thick, which is far thinner than one pixel when
## seen from the tee. Its material swells the pole a little with distance so
## it always stays about one pixel wide, the way TV broadcasts and golf games
## keep the pin visible. Up close it is its true size.
static func flagstick() -> Node3D:
	var n := _make("Flagstick", {
		"White": _pole_mat("White", Color(0.93, 0.93, 0.9), 0.0, 0.25),
		"Dark": _pole_mat("Dark", Color(0.03, 0.03, 0.035), 0.0, 0.5),
		"Iron": _pole_mat("Iron", Color(0.12, 0.12, 0.12), 0.8, 0.4),
	})
	return n


## The hole. Origin at green level. It is a flat disc of the real hole size
## lying 3 mm above the turf; a shader paints a 3D-looking hole on it (cut
## turf edge, soil wall, the white plastic liner 25 mm down, a dark bottom)
## that changes correctly with the viewing angle.
## grass = colour of the green's turf, for the thin grass edge at the lip.
## pin_in = true draws the flagstick going down into the hole.
static func cup(grass: Color = Color(0.2, 0.42, 0.14), pin_in: bool = true) -> Node3D:
	var mat := ShaderMaterial.new()
	mat.shader = _cup_shader()
	mat.set_shader_parameter("grass_col", grass)
	mat.set_shader_parameter("pin_in", pin_in)
	mat.set_shader_parameter("radius", CUP_RADIUS)
	var n := _make("Cup", {"Hole": mat})
	(n.get_child(0) as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


## A short yardage post (about 0.28 m tall) with the distance on a dark plate.
## The number faces +Z, so turn the post so +Z points back toward the tee
## (for example: post.look_at(a point further toward the green) makes -Z
## face the green and +Z face the player). Colour follows a common simple
## code: 100 red, 150 white, 200 blue, 250 black.
static func yardage_marker(yards: int) -> Node3D:
	var n := _make("YardagePost", {"Paint": _paint(yardage_color(yards), 0.35, false)})
	var label := Label3D.new()
	label.text = str(yards)
	label.font = load("res://fonts/BarlowCondensed-Bold.ttf")
	label.font_size = 64
	# pixel_size = metres per font pixel; 64 px * 0.00085 = 5.4 cm text size.
	label.pixel_size = 0.00085
	label.outline_size = 0
	label.modulate = Color(0.95, 0.95, 0.92)
	label.shaded = true
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	# The dark plate's front face is 5.7 cm in front of the post's centre.
	label.position = Vector3(0.0, 0.18, 0.0585)
	n.add_child(label)
	return n


## Paint colour used for a yardage post.
static func yardage_color(yards: int) -> Color:
	if yards <= 100:
		return Color(0.72, 0.08, 0.07)
	if yards <= 150:
		return Color(0.9, 0.9, 0.87)
	if yards <= 200:
		return Color(0.08, 0.2, 0.55)
	return Color(0.05, 0.05, 0.05)


## A 1.5 m tee-box bench: dark cast-metal ends, hardwood slats.
## People sit facing +Z, so point +Z at the view (usually down the hole).
static func bench() -> Node3D:
	return _make("Bench", {})


## A ball washer on a post, about 1.15 m tall. col = paint colour.
## The towel hook sticks out toward +X.
static func ball_washer(col: Color = Color(0.08, 0.22, 0.14)) -> Node3D:
	return _make("BallWasher", {"Paint": _paint(col, 0.35, false)})


## A sprinkler-head cover: an 11 cm dark disc flush with the turf.
static func sprinkler() -> Node3D:
	return _make("Sprinkler", {})


# ---------------------------------------------------------------------------
# Loading and building
# ---------------------------------------------------------------------------

## Load assets/props.glb the first time, remembering each mesh by node name.
static func _load() -> void:
	if not _meshes.is_empty():
		return
	var scene: Node = (load("res://assets/props.glb") as PackedScene).instantiate()
	for c in scene.find_children("*", "MeshInstance3D", true, false):
		_meshes[str(c.name)] = (c as MeshInstance3D).mesh
	scene.free()


## Make a Node3D with one MeshInstance3D child holding the named mesh.
## Each surface of the mesh carries the name of its Blender material; we
## give it our own material of that name, or one from `overrides`.
static func _make(mesh_name: String, overrides: Dictionary) -> Node3D:
	_load()
	var root := Node3D.new()
	root.name = mesh_name
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	var mesh: Mesh = _meshes.get(mesh_name)
	if mesh == null:
		push_error("Props: no mesh called %s in props.glb" % mesh_name)
		return root
	mi.mesh = mesh
	for i in mesh.get_surface_count():
		var src := mesh.surface_get_material(i)
		var mname: String = src.resource_name if src else ""
		var mat: Material = overrides.get(mname, null)
		if mat == null:
			mat = _std(mname)
		mi.set_surface_override_material(i, mat)
	root.add_child(mi)
	return root


## Shared ordinary materials, by the Blender material name.
static func _std(mname: String) -> Material:
	if _mats.has(mname):
		return _mats[mname]
	var m := StandardMaterial3D.new()
	m.resource_name = mname
	match mname:
		"Dark":       # black rubber / plastic
			m.albedo_color = Color(0.035, 0.035, 0.04)
			m.roughness = 0.7
		"White":
			m.albedo_color = Color(0.92, 0.92, 0.9)
			m.roughness = 0.35
		"Metal":      # brushed stainless steel
			m.albedo_color = Color(0.62, 0.63, 0.65)
			m.metallic = 0.9
			m.roughness = 0.32
		"Iron":       # dark powder-coated cast metal
			m.albedo_color = Color(0.07, 0.075, 0.07)
			m.metallic = 0.5
			m.roughness = 0.55
		"Plate":      # matte dark-green number plate
			m.albedo_color = Color(0.04, 0.07, 0.05)
			m.roughness = 0.6
		"Wood":
			_wood(m)
		_:
			m.albedo_color = Color(0.5, 0.5, 0.5)
	_mats[mname] = m
	return m


## Glossy painted surface in colour col. clearcoat adds the thin, shiny
## varnish layer that makes paint look like paint and not like clay.
static func _paint(col: Color, rough: float, coat: bool) -> StandardMaterial3D:
	var key := "Paint:%s:%s" % [col.to_html(false), coat]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if coat:
		m.clearcoat_enabled = true
		m.clearcoat = 0.6
		m.clearcoat_roughness = 0.15
	_mats[key] = m
	return m


## Oiled hardwood: a noise texture stretched along the slats looks like
## wood grain. "Triplanar" mapping projects the texture from the three axes,
## so the slats need no hand-made UV layout. The X scale is small so the
## grain runs long along X, the length of the bench.
static func _wood(m: StandardMaterial3D) -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = 0.03
	noise.fractal_octaves = 3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.27, 0.15, 0.08))
	ramp.set_color(1, Color(0.55, 0.34, 0.19))
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	tex.color_ramp = ramp
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.5, 9.0, 9.0)
	m.roughness = 0.55


# ---------------------------------------------------------------------------
# Shaders
# ---------------------------------------------------------------------------

## Flagstick material: an ordinary lit surface, plus a vertex step that
## widens the thin pole when it is far away so it never drops below about
## one pixel on screen.
static func _pole_mat(key: String, col: Color, metal: float, rough: float) -> ShaderMaterial:
	key = "Pole:" + key
	if _mats.has(key):
		return _mats[key]
	if not _mats.has("_pole_shader"):
		var sh := Shader.new()
		sh.code = POLE_SHADER
		_mats["_pole_shader"] = sh
	var m := ShaderMaterial.new()
	m.shader = _mats["_pole_shader"]
	m.set_shader_parameter("albedo", col)
	m.set_shader_parameter("metallic", metal)
	m.set_shader_parameter("roughness", rough)
	_mats[key] = m
	return m


const POLE_SHADER := """
shader_type spatial;
// Flagstick: lit like a normal surface, but the pole gets fatter with
// distance so it stays about one pixel wide on screen.
uniform vec3 albedo : source_color = vec3(0.93);
uniform float metallic = 0.0;
uniform float roughness = 0.3;
uniform float true_radius = 0.00635;   // real pole radius in metres
uniform float min_pixels = 1.2;        // narrowest the pole may look on screen

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = length(world - CAMERA_POSITION_WORLD);
	// Height of one pixel, in metres, at that distance:
	// screen height covers 2 * dist / P[1][1] metres, spread over VIEWPORT_SIZE.y pixels.
	float pixel = 2.0 * dist / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float want = pixel * min_pixels * 0.5;
	// At most 25x (16 cm wide, only seen far away as a 1-pixel line).
	float grow = clamp(want / true_radius, 1.0, 25.0);
	// The sun's shadow map is drawn with an orthographic camera (that
	// matrix entry is 1.0 for orthographic, 0.0 for a normal perspective
	// camera). Keep the real size there so the pole's shadow stays thin.
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		grow = 1.0;
	}
	VERTEX.xz *= grow;
}

void fragment() {
	ALBEDO = albedo;
	METALLIC = metallic;
	ROUGHNESS = roughness;
}
"""


static func _cup_shader() -> Shader:
	if _mats.has("_cup_shader"):
		return _mats["_cup_shader"]
	var sh := Shader.new()
	sh.code = CUP_SHADER
	_mats["_cup_shader"] = sh
	return sh


## The hole shader. This is "interior mapping", a trick games use to show
## rooms behind flat windows: for every pixel of the flat disc we follow the
## view ray down into an imaginary cylinder (the hole) and work out what it
## would hit: the far wall, the bottom, or the flagstick. Then we colour the
## pixel with whatever is there, darker the deeper it is, because little
## light gets down a narrow hole.
const CUP_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform vec3 grass_col : source_color = vec3(0.2, 0.42, 0.14);
uniform float radius = 0.054;     // hole radius (108 mm across)
uniform float liner_top = 0.025;  // the white liner starts 25 mm down
uniform float depth = 0.11;       // to the bottom of the cup
uniform bool pin_in = true;       // draw the flagstick going down the hole
uniform float pin_radius = 0.00635;

varying vec3 local_pos;
varying vec3 local_cam;

void vertex() {
	local_pos = VERTEX;
	local_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

// Cheap repeatable noise so the soil wall is not one flat colour.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 p = vec3(local_pos.x, 0.0, local_pos.z);   // the hole's lip is at y = 0
	vec3 d = normalize(local_pos - local_cam);       // view ray, in the cup's space
	float r2 = dot(p.xz, p.xz);
	if (r2 > radius * radius * 1.002) {
		discard;
	}
	d.y = min(d.y, -0.0005);   // a ray must go down into the hole

	// Where the ray leaves the cylinder (hits the far wall)...
	float a = max(dot(d.xz, d.xz), 1e-8);
	float b = dot(p.xz, d.xz);
	float c = r2 - radius * radius;
	float t_wall = (-b + sqrt(max(b * b - a * c, 0.0))) / a;
	// ...and where it would hit the bottom.
	float t_floor = -depth / d.y;
	float t = min(t_wall, t_floor);

	// Does it hit the flagstick (a thin cylinder in the middle) first?
	bool hit_pin = false;
	if (pin_in) {
		float c2 = r2 - pin_radius * pin_radius;
		float disc = b * b - a * c2;
		if (disc > 0.0) {
			float tp = (-b - sqrt(disc)) / a;
			if (tp > 0.0 && tp < t) {
				t = tp;
				hit_pin = true;
			}
		}
	}

	vec3 h = p + d * t;
	float down = -h.y;   // how far below the lip the ray ended up, in metres
	vec3 col;
	if (hit_pin) {
		col = down > depth - 0.055 ? vec3(0.1) : vec3(0.9, 0.9, 0.88);
	} else if (t_floor <= t_wall) {
		col = vec3(0.05, 0.04, 0.03);      // the bottom of the cup
	} else if (down < 0.004) {
		col = grass_col * 0.8;             // turf cut at the lip
	} else if (down < liner_top) {
		// Soil with root streaks: noise by angle around the wall and depth.
		float ang = atan(h.z, h.x);
		float n = hash(vec2(floor(ang * 40.0), floor(down * 400.0)));
		col = mix(vec3(0.19, 0.13, 0.08), vec3(0.3, 0.22, 0.13), n);
		col = mix(col, grass_col * 0.5, smoothstep(0.012, 0.004, down) * 0.6);
	} else {
		// The white plastic liner, with a dark gap just above it.
		col = vec3(0.86, 0.86, 0.83);
		col *= smoothstep(liner_top, liner_top + 0.002, down) * 0.85 + 0.15;
	}
	// Less light reaches deeper down a narrow hole: fade quickly to near
	// black, so only the top of the liner shows as a bright ring.
	float ao = mix(1.0, 0.05, smoothstep(0.012, 0.055, down));
	ALBEDO = col * ao;
	ROUGHNESS = 0.95;
}
"""
