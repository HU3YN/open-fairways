class_name ShotVisuals
extends Node3D
## Things drawn in the world to help you play:
##   - the ball itself (grows a little when far away so you can follow it)
##   - a tracer line behind the ball in flight
##   - the dotted preview arc and the landing ring while aiming
##   - a short aim line on the green when putting

var ball_mesh: MeshInstance3D
var ball_shadow: MeshInstance3D
var _shadow_mat: ShaderMaterial
var _shadow_k := -1.0
var terrain: Terrain              # round 85: for the ball's contact shadow
var tracer: MeshInstance3D
var tracer_mesh := ImmediateMesh.new()
var tracer_pts := PackedVector3Array()
var tracer_head := Vector3.ZERO   # round 9: the line always reaches the ball
var _has_head := false
var arc: MeshInstance3D
var arc_mesh := ImmediateMesh.new()
var arc_pts := PackedVector3Array()
var ring: MeshInstance3D
var ring_mat: ShaderMaterial
var putt_line: MeshInstance3D
var putt_mesh := ImmediateMesh.new()
var putt_pts := PackedVector3Array()
var camera: Camera3D
var show_arc := false
var show_putt := false
var tracer_alpha := 0.0
## Round 102: off the tee the ball sits up on a peg (a driver's ball about
## an inch up, so half of it shows above the clubface; irons barely off the
## grass). Only the drawn ball is lifted; the flight starts as before.
var tee_lift := 0.0
var peg: MeshInstance3D
var _peg_keep := false


func _ready() -> void:
	ball_mesh = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = BallPhysics.RADIUS
	s.height = BallPhysics.RADIUS * 2.0
	# Round 85: round enough for the close cameras (photo mode, replays).
	s.radial_segments = 32
	s.rings = 16
	ball_mesh.mesh = s
	# Round 85: a dimpled, glossy white cover (shaders/golf_ball.gdshader).
	var bm := ShaderMaterial.new()
	bm.shader = load("res://shaders/golf_ball.gdshader")
	ball_mesh.material_override = bm
	add_child(ball_mesh)
	# Round 85: a soft contact shadow under the ball while it sits or rolls
	# on the ground (one tiny quad; hidden in the air).
	ball_shadow = MeshInstance3D.new()
	var sq := QuadMesh.new()
	sq.size = Vector2(1, 1)
	sq.orientation = PlaneMesh.FACE_Y
	ball_shadow.mesh = sq
	_shadow_mat = ShaderMaterial.new()
	_shadow_mat.shader = load("res://shaders/shot_mark.gdshader")
	_shadow_mat.set_shader_parameter("kind", 5)
	_shadow_mat.set_shader_parameter("age", 0.0)
	ball_shadow.material_override = _shadow_mat
	ball_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball_shadow.visible = false
	add_child(ball_shadow)

	# Round 102: the tee peg: a tapered white wooden peg, its cupped head
	# just under the ball. One tiny mesh, no shadow, only seen off a tee.
	peg = MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.0062
	pm.bottom_radius = 0.0016
	pm.height = PEG_LEN
	pm.radial_segments = 8
	pm.rings = 1
	peg.mesh = pm
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.9, 0.89, 0.84)
	pmat.roughness = 0.7
	peg.material_override = pmat
	peg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	peg.visible = false
	add_child(peg)

	tracer = _ribbon_node(tracer_mesh, Color(1.0, 0.97, 0.9))
	arc = _ribbon_node(arc_mesh, Color(1, 1, 1))
	putt_line = _ribbon_node(putt_mesh, Color(1, 1, 1))

	ring = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.orientation = PlaneMesh.FACE_Y
	ring.mesh = q
	ring_mat = ShaderMaterial.new()
	ring_mat.shader = load("res://shaders/marker.gdshader")
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.visible = false


func _ribbon_node(m: ImmediateMesh, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = c
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


const PEG_LEN := 0.054


## Round 102: lift > 0 tees the ball up that far (metres from the turf to
## the bottom of the ball) with the peg under it; 0 takes the ball off the
## peg, and keep_peg leaves the peg standing where it was (an iron's tee
## stays in the ground; a driver knocks its tee away).
## A negative lift sinks a resting ball into long grass or sand instead.
func set_tee(lift: float, keep_peg := false) -> void:
	tee_lift = lift
	_peg_keep = keep_peg and peg.visible
	if lift <= 0.0 and not _peg_keep and peg.visible:
		peg.visible = false


func set_ball(p: Vector3, on_ground := true) -> void:
	ball_mesh.global_position = p + Vector3.UP * tee_lift
	if tee_lift > 0.0:
		# Head just under the ball, the rest pushed into the turf.
		peg.global_position = p + Vector3.UP * (tee_lift - BallPhysics.RADIUS * 0.12 - PEG_LEN * 0.5 - BallPhysics.RADIUS + 0.004)
		if not peg.visible:
			peg.visible = true
	p += Vector3.UP * tee_lift
	var s := 1.0
	if camera:
		var d := camera.global_position.distance_to(p)
		s = maxf(1.0, d * 0.0055 * _zoom())
		ball_mesh.scale = Vector3.ONE * s
	_place_shadow(p, s, on_ground)


## Round 85: the contact shadow fades in over the last few centimetres
## above the ground and out with distance (the ground's own shading takes
## over there), and hides under water, in the cup or buried.
func _place_shadow(p: Vector3, s: float, on_ground: bool) -> void:
	var k := 0.0
	var h := 0.0
	if on_ground and terrain != null and terrain.in_grid(p.x, p.z) and ball_mesh.visible:
		h = terrain.height(p.x, p.z)
		var gap := p.y - BallPhysics.RADIUS - h
		if gap > -0.012 and gap < 0.25:
			k = 1.0 - clampf(gap / 0.25, 0.0, 1.0)
			if camera:
				k *= 1.0 - smoothstep(40.0, 90.0, camera.global_position.distance_to(p))
	if k < 0.02:
		if ball_shadow.visible:
			ball_shadow.visible = false
		return
	var n := terrain.normal(p.x, p.z)
	var side := n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	var fwd := side.cross(n).normalized()
	var w := BallPhysics.RADIUS * 4.2 * s
	ball_shadow.global_transform = Transform3D(Basis(side * w, n, fwd * w), Vector3(p.x, h, p.z) + n * 0.004)
	ball_shadow.visible = true
	k = snappedf(k * 0.6, 0.02)
	if k != _shadow_k:
		_shadow_k = k
		_shadow_mat.set_shader_parameter("age", k)


func clear_tracer() -> void:
	tracer_pts.clear()
	_has_head = false
	tracer_alpha = 1.0


func add_tracer_point(p: Vector3) -> void:
	tracer_head = p
	_has_head = true
	if tracer_pts.is_empty() or tracer_pts[-1].distance_to(p) > 0.6:
		tracer_pts.append(p)


func set_arc(points: PackedVector3Array, landing: Vector3, ring_size: float, visible_arc: bool) -> void:
	arc_pts = points
	show_arc = visible_arc
	ring.visible = visible_arc
	ring.global_position = landing + Vector3.UP * 0.08
	ring.scale = Vector3.ONE * ring_size


func hide_aim() -> void:
	show_arc = false
	ring.visible = false
	show_putt = false


func set_putt_line(points: PackedVector3Array) -> void:
	putt_pts = points
	show_putt = true


func _process(dt: float) -> void:
	if camera == null:
		return
	var cam := camera.global_position
	var zs := _zoom()
	# Tracer: a fading ribbon, wider when far so it stays visible.
	var tp := PackedVector3Array()
	if tracer_alpha > 0.01 and tracer_pts.size() >= 1:
		tp = tracer_pts
		if _has_head and tp[-1].distance_squared_to(tracer_head) > 1e-6:
			tp = tracer_pts.duplicate()
			tp.append(tracer_head)
	# Round 86: a broadcast tracer: warm gold along the flight,
	# brightening to near white at the ball, a touch wider and
	# stronger so it reads against a pale sky (same vertex count).
	_draw(0, tracer_mesh, tp, cam, 0.0042 * zs, Color(1.0, 0.97, 0.88, 0.95 * tracer_alpha), true, false, Color(1.0, 0.72, 0.26, 0.9 * tracer_alpha))
	_draw(1, arc_mesh, arc_pts if show_arc else PackedVector3Array(), cam, 0.0028 * zs, Color(1, 1, 1, 0.75), false, true)
	_draw(2, putt_mesh, putt_pts if show_putt else PackedVector3Array(), cam, 0.0022 * zs, Color(1, 1, 1, 0.6), false, false)


## Round 99: what each line was last built from. A line is only built again
## when its points, the camera, its width or its colour change (it used to
## be built from scratch every frame, also while nothing moved).
var _built: Array = [null, null, null]


func _draw(k: int, m: ImmediateMesh, pts: PackedVector3Array, cam: Vector3, width: float, col: Color, taper_start: bool, dashed: bool, tail_col := Color(0, 0, 0, 0)) -> void:
	var what: Variant = null
	if pts.size() >= 2:
		what = [pts, cam, width, col, tail_col]
	if what == _built[k]:
		return
	_built[k] = what
	m.clear_surfaces()
	if what != null:
		_ribbon(m, pts, cam, width, col, taper_start, dashed, tail_col)


## Round 77: how much narrower the lens is than the usual 52 degrees, so
## the lines keep the same thickness on screen when the camera zooms in.
func _zoom() -> float:
	return tan(deg_to_rad(clampf(camera.fov, 10.0, 90.0) * 0.5)) / tan(deg_to_rad(26.0))


func fade_tracer(dt: float) -> void:
	tracer_alpha = maxf(0.0, tracer_alpha - dt * 0.35)


## Builds a camera-facing strip through the points. `width` is relative to
## the distance from the camera, so lines look the same thickness on screen.
## tail_col (round 86): if set, the colour at the start of the line, blending
## to col at its end.
func _ribbon(m: ImmediateMesh, pts: PackedVector3Array, cam: Vector3, width: float, col: Color, taper_start: bool, dashed: bool, tail_col := Color(0, 0, 0, 0)) -> void:
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	# A zero-size triangle so the surface is never empty.
	for k in 3:
		m.surface_set_color(Color(0, 0, 0, 0))
		m.surface_add_vertex(pts[0])
	var n := pts.size()
	for i in n - 1:
		if dashed and i % 2 == 1:
			continue
		var a := pts[i]
		var b := pts[i + 1]
		var seg := b - a
		if seg.length() < 0.001:
			continue
		var wa := width * maxf(a.distance_to(cam), 1.0)
		var wb := width * maxf(b.distance_to(cam), 1.0)
		var sa := seg.cross(a - cam).normalized() * wa
		var sb := seg.cross(b - cam).normalized() * wb
		var ca := col
		var cb := col
		if tail_col.a > 0.0:
			ca = tail_col.lerp(col, pow(float(i) / (n - 1), 3.0))
			cb = tail_col.lerp(col, pow(float(i + 1) / (n - 1), 3.0))
		if taper_start:
			ca.a *= clampf(float(i) / 8.0, 0.0, 1.0)
			cb.a *= clampf(float(i + 1) / 8.0, 0.0, 1.0)
		if dashed:
			var f := float(i) / n
			ca.a *= 1.0 - f * 0.5
			cb.a *= 1.0 - f * 0.5
		# Two triangles (written out: no arrays made per segment).
		m.surface_set_color(ca)
		m.surface_add_vertex(a - sa)
		m.surface_add_vertex(a + sa)
		m.surface_set_color(cb)
		m.surface_add_vertex(b + sb)
		m.surface_set_color(ca)
		m.surface_add_vertex(a - sa)
		m.surface_set_color(cb)
		m.surface_add_vertex(b + sb)
		m.surface_add_vertex(b - sb)
	m.surface_end()
