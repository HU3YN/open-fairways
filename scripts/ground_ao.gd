class_name GroundAO
extends Node
## Round 75: soft contact shade where things meet the ground, for the
## settings without screen-space ambient occlusion (SSAO): Balanced, and High
## on the laptop renderer. Without it the golfer's feet, people, carts,
## benches, tree trunks and the clubhouse looked as if they floated on, or
## were pasted onto, the grass.
##
## Two parts, both read by shaders/ground_ao.gdshaderinc (the ground, the
## grass, cart paths and laid turf), so no extra draw calls:
##
## * Still things are painted once per hole into one small greyscale texture
##   over the hole's detailed grid (two texels a metre): a tight dark ring
##   round each trunk and a faint shade under its crown, each prop, parked
##   cart and building by its own footprint, and each standing spectator.
##   Spectators the gallery hides round the golfer are painted out again on
##   the next shot.
## * Things that move (the golfer, the caddie, carts, the mower, people on
##   foot) are up to eight soft discs, the nearest to the camera, sent each
##   frame as two global matrices.
##
## Ultra (with SSAO) leaves all of this off.

const TEXEL := 0.5                 # metres per texel
const MAX_SIZE := 2048             # texels along either side
const DYN := 8                     # moving discs
const DYN_RANGE := 60.0            # only things this close to the camera

var game: Node
var world: HoleWorld
var life: Node
var gallery: Node
var on := false
var stats := {}

var _origin := Vector2.ZERO
var _texel := TEXEL
var _w := 0
var _h := 0
var _static: Image                 # trees, props, buildings (RGBA8, white = open)
var _img: Image                    # _static plus the standing gallery
var _tex: ImageTexture
var _stamps := {}                  # quantised shape -> Image (black, alpha = shade)
var _crowd_key := PackedInt64Array()
var _last_dyn: Array = []
var _cart_shape := {}              # mesh -> [centre (local), half length axis, half width]


## Paints the still things. Call once the hole, its life, the furniture and
## the gallery are built (the furniture waits a frame after the hole).
func bake(p_game: Node, p_world: HoleWorld, p_life: Node, p_gallery: Node, enabled: bool) -> void:
	game = p_game
	world = p_world
	life = p_life
	gallery = p_gallery
	on = enabled
	if not on:
		_set_off()
		return
	var t0 := Time.get_ticks_usec()
	var t := world.terrain
	var size := Vector2((t.nx - 1) * Terrain.STEP, (t.nz - 1) * Terrain.STEP)
	_texel = maxf(TEXEL, maxf(size.x, size.y) / MAX_SIZE)
	_w = int(ceil(size.x / _texel))
	_h = int(ceil(size.y / _texel))
	_origin = t.origin
	_static = Image.create_empty(_w, _h, false, Image.FORMAT_RGBA8)
	_static.fill(Color.WHITE)
	var n_trees := _paint_trees()
	var n_props := 0
	if world.furniture:
		for c in world.furniture.get_children():
			if c is Node3D and not (c is MultiMeshInstance3D) and not String(c.name).begins_with("Cart") and String(c.name) != "Curbs":
				n_props += _paint_node(c as Node3D, 0.5)
	n_props += _paint_shrubs()
	if life and is_instance_valid(life) and life.has_method("ao_still_nodes"):
		for n in life.call("ao_still_nodes"):
			n_props += _paint_node(n, 0.6)
	if gallery and is_instance_valid(gallery) and gallery.has_method("ao_structures"):
		for n in gallery.call("ao_structures"):
			n_props += _paint_node(n, 0.5)
	_img = _static.duplicate()
	var n_crowd := _paint_crowd(true)
	_upload()
	RenderingServer.global_shader_parameter_set("ground_ao_rect", Vector4(_origin.x, _origin.y, 1.0 / (_w * _texel), 1.0 / (_h * _texel)))
	stats = {"size": Vector2i(_w, _h), "trees": n_trees, "props": n_props, "crowd": n_crowd,
		"stamps": _stamps.size(), "ms": (Time.get_ticks_usec() - t0) / 1000.0}


## Turns the shade off and on again without repainting (tools compare
## matched shots with it).
func set_shown(shown: bool) -> void:
	if _tex == null:
		return
	on = shown
	if shown:
		RenderingServer.global_shader_parameter_set("ground_ao_rect", Vector4(_origin.x, _origin.y, 1.0 / (_w * _texel), 1.0 / (_h * _texel)))
		_last_dyn = []
		_process(0.0)
	else:
		_set_off()


func _set_off() -> void:
	RenderingServer.global_shader_parameter_set("ground_ao_rect", Vector4.ZERO)
	var z := Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("ground_ao_dyn_a", z)
	RenderingServer.global_shader_parameter_set("ground_ao_dyn_b", z)
	_last_dyn = []


func _exit_tree() -> void:
	# A new hole bakes its own; until then nothing points at this one.
	if on:
		_set_off()


## Re-paints the standing gallery when the people hidden round the golfer
## change (Game calls this after each Gallery.on_new_shot).
func refresh_crowd() -> void:
	if not on or _static == null:
		return
	var t0 := Time.get_ticks_usec()
	if _paint_crowd(false) >= 0:
		_upload()
		stats["refresh_ms"] = (Time.get_ticks_usec() - t0) / 1000.0


func _upload() -> void:
	var img := _img.duplicate() as Image
	img.convert(Image.FORMAT_R8)
	img.generate_mipmaps()
	if _tex == null:
		_tex = ImageTexture.create_from_image(img)
		RenderingServer.global_shader_parameter_set("ground_ao_tex", _tex)
	else:
		_tex.update(img)


# ---------------------------------------------------------------------------
# Painting
# ---------------------------------------------------------------------------

## A soft shade round a rounded box: half sizes hx (along ang) and hz,
## full strength s inside, fading to nothing f metres outside its edge.
func _stamp(target: Image, p: Vector2, hx: float, hz: float, ang: float, f: float, s: float, contact := true) -> void:
	if s <= 0.01:
		return
	# Shapes are quantised so the many trunks and people share a few images.
	var qhx := maxi(int(round(hx / 0.1)), 0)
	var qhz := maxi(int(round(hz / 0.1)), 0)
	var qf := maxi(int(round(f / 0.1)), 1)
	var qs := clampi(int(round(s / 0.04)), 1, 25)
	var qa := 0
	if qhx != qhz:
		qa = posmod(int(round(ang / (PI / 16.0))), 16)   # a box looks the same turned half round
	var key := Vector4i(qhx | (qhz << 10), qf, qs, qa + (16 if contact else 0))
	var st: Image = _stamps.get(key)
	if st == null:
		st = _make_stamp(qhx * 0.1, qhz * 0.1, qa * PI / 16.0, qf * 0.1, qs * 0.04, contact)
		_stamps[key] = st
	var c := (p - _origin) / _texel - Vector2(0.5, 0.5)
	var half := st.get_width() >> 1
	target.blend_rect(st, Rect2i(0, 0, st.get_width(), st.get_height()), Vector2i(int(round(c.x)) - half, int(round(c.y)) - half))


func _make_stamp(hx: float, hz: float, ang: float, f: float, s: float, contact: bool) -> Image:
	var reach := sqrt(hx * hx + hz * hz) + f
	var n := int(ceil(reach / _texel)) + 1
	var size := n * 2 + 1
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var ca := cos(ang)
	var sa := sin(ang)
	var rc := minf(hx, hz)
	var bx := hx - rc
	var bz := hz - rc
	var inner := minf(f * 0.3, 0.25)
	# A wide soft falloff plus (contact) a tight dark line right where the
	# thing meets the turf, what SSAO gives up close.
	var ft := minf(0.25, f * 0.4)
	var sw := 0.75 * s if contact else s
	var st := s if contact else 0.0
	for j in size:
		for i in size:
			var dx := (i - n) * _texel
			var dz := (j - n) * _texel
			# Into the shape's own frame (x along ang).
			var lx := absf(dx * ca + dz * sa) - bx
			var lz := absf(-dx * sa + dz * ca) - bz
			var d := Vector2(maxf(lx, 0.0), maxf(lz, 0.0)).length() + minf(maxf(lx, lz), 0.0) - rc
			var u := clampf((d + inner) / (f + inner), 0.0, 1.0)
			var ut := clampf((d + 0.05) / (ft + 0.05), 0.0, 1.0)
			var a := 1.0 - (1.0 - sw * (1.0 - u) * (1.0 - u)) * (1.0 - st * (1.0 - ut) * (1.0 - ut))
			img.set_pixel(i, j, Color(0, 0, 0, a))
	return img


## Trunks: a tight dark ring where the bark meets the turf. Crowns: a faint
## shade under the canopy (the sky is hidden there), stronger under low,
## wide crowns.
func _paint_trees() -> int:
	var n := 0
	var t := world.terrain
	for e in world.tree_entries:
		if e.get("hidden", false) or not t.in_grid(e["x"], e["z"]):
			continue
		var r: float = e["r"]
		var h: float = e["h"]
		if r < 0.4:
			continue
		var low := clampf(1.6 - h / 12.0, 0.6, 1.2)
		_stamp(_static, Vector2(e["x"], e["z"]), r * 0.5, r * 0.5, 0.0, r * 0.6, 0.2 * low, false)
		n += 1
	for tr: Vector4 in world.trunks:
		if not t.in_grid(tr.x, tr.z):
			continue
		var rr := clampf(tr.w, 0.08, 0.8)
		_stamp(_static, Vector2(tr.x, tr.z), rr, rr, 0.0, 0.55 + rr * 1.6, 0.48)
	return n


## Shrubs at the edges of the woods (Landscape), unless the clubhouse or a
## house cleared them.
func _paint_shrubs() -> int:
	var ls = world.landscape
	if ls == null or not ("shrub_mm" in ls) or ls.get("shrub_mm") == null:
		return 0
	var smm: MultiMesh = ls.get("shrub_mm")
	var ab := smm.mesh.get_aabb() if smm.mesh else AABB(Vector3(-1, 0, -1), Vector3(2, 1.5, 2))
	var r0 := maxf(ab.size.x, ab.size.z) * 0.5
	var n := 0
	var t := world.terrain
	var list: Array = ls.get("shrubs")
	var at: Array = ls.get("shrub_at") if "shrub_at" in ls else []
	for i in (list.size() if not at.is_empty() else mini(list.size(), smm.instance_count)):
		var o: Vector3 = list[i][0]
		if not t.in_grid(o.x, o.z):
			continue
		# Round 118: in squares on Low and Balanced (Landscape.shrub_at).
		var xf: Transform3D = (at[i][0] as MultiMesh).get_instance_transform(at[i][1]) if not at.is_empty() else smm.get_instance_transform(i)
		if xf.basis.get_scale().x < 0.01:
			continue
		var r := r0 * float(list[i][1])
		_stamp(_static, Vector2(o.x, o.z), r * 0.55, r * 0.55, 0.0, 0.4 + r * 0.4, 0.3)
		n += 1
	return n


## Every mesh of a still node by its own footprint (so a flag pole beside
## the clubhouse doesn't widen the clubhouse's shade). Meshes that don't
## reach down to the ground (signs, roofs, the upper deck) are skipped.
func _paint_node(root: Node3D, strength: float) -> int:
	if not root.is_inside_tree() or not root.is_visible_in_tree():
		return 0
	var n := 0
	var list: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		list.append(root)
	var t := world.terrain
	for c in list:
		var mi := c as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var xf := mi.global_transform
		var ab := mi.mesh.get_aabb()
		var wb := xf * ab
		var ctr := xf * ab.get_center()
		if not t.in_grid(ctr.x, ctr.z):
			continue
		var ax := Vector2(xf.basis.x.x, xf.basis.x.z)
		var az := Vector2(xf.basis.z.x, xf.basis.z.z)
		var hx := ax.length() * ab.size.x * 0.5
		var hz := az.length() * ab.size.z * 0.5
		if (hx < 0.02 and hz < 0.02) or hx > 30.0 or hz > 30.0:
			continue
		# Ground under the middle and the four corners: a piece laid on the
		# turf (a draped path or tee) rises with the slope but never stands
		# clear of it, so it is skipped.
		var g_lo := t.height(ctr.x, ctr.z)
		var g_hi := g_lo
		var ux := ax.normalized() * hx if hx > 0.0 else Vector2.ZERO
		var uz := az.normalized() * hz if hz > 0.0 else Vector2.ZERO
		for k: Vector2 in [ux + uz, ux - uz, -ux + uz, -ux - uz]:
			var gy := t.height(ctr.x + k.x, ctr.z + k.y)
			g_lo = minf(g_lo, gy)
			g_hi = maxf(g_hi, gy)
		var tall := wb.end.y - g_hi
		if wb.position.y > g_lo + 0.35 or tall < 0.15:
			continue
		var f := clampf(0.3 + tall * 0.22, 0.3, 1.6)
		var s := strength * clampf(tall / 1.1, 0.3, 1.0)
		_stamp(_static, Vector2(ctr.x, ctr.z), hx * 0.92, hz * 0.92, atan2(ax.y, ax.x), f, s)
		n += 1
	return n


## The standing gallery. Returns how many were painted, or -1 if nothing
## changed since last time (first = true always paints).
func _paint_crowd(first: bool) -> int:
	if gallery == null or not is_instance_valid(gallery) or not gallery.has_method("ao_crowd_spots"):
		return 0 if first else -1
	var spots: PackedVector2Array = gallery.call("ao_crowd_spots")
	var key := PackedInt64Array()
	key.resize(spots.size())
	for i in spots.size():
		key[i] = int(spots[i].x * 64.0) * 1000003 + int(spots[i].y * 64.0)
	if not first and key == _crowd_key:
		return -1
	_crowd_key = key
	if not first:
		_img.blit_rect(_static, Rect2i(0, 0, _w, _h), Vector2i.ZERO)
	var t := world.terrain
	var n := 0
	for p in spots:
		if t.in_grid(p.x, p.y):
			_stamp(_img, p, 0.16, 0.16, 0.0, 0.5, 0.42)
			n += 1
	return n


# ---------------------------------------------------------------------------
# Moving things
# ---------------------------------------------------------------------------

func _process(_dt: float) -> void:
	if not on:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var c2 := Vector2(cp.x, cp.z)
	_near_d.clear()
	_near_v.clear()
	var g = game
	if g and is_instance_valid(g):
		var golfer: Node3D = g.get("golfer")
		if golfer and golfer.is_visible_in_tree():
			var gp := golfer.global_position
			# A wide soft disc and a tighter one under the stance.
			_cand(c2, Vector2(gp.x, gp.z), 0.8, 0.34)
			_cand(c2, Vector2(gp.x, gp.z), 0.45, 0.4)
		var cad: Node3D = g.get("caddy3d")
		if cad and is_instance_valid(cad) and cad.is_visible_in_tree():
			var kp := cad.global_position
			_cand(c2, Vector2(kp.x, kp.z), 0.7, 0.45)
	if life and is_instance_valid(life) and life.has_method("ao_moving"):
		for it in life.call("ao_moving", c2, DYN_RANGE):
			if it[0] == "cart":
				_cart_cands(c2, it[1], it[2])
			else:
				_cand(c2, it[1], 0.55, 0.42)
	if gallery and is_instance_valid(gallery) and gallery.has_method("ao_moving_spots"):
		for p in gallery.call("ao_moving_spots", c2, DYN_RANGE):
			_cand(c2, p, 0.5, 0.4)
	var v: Array = _near_v.duplicate()
	while v.size() < DYN:
		v.append(Vector4.ZERO)
	if v == _last_dyn:
		return
	_last_dyn = v
	RenderingServer.global_shader_parameter_set("ground_ao_dyn_a", Projection(v[0], v[1], v[2], v[3]))
	RenderingServer.global_shader_parameter_set("ground_ao_dyn_b", Projection(v[4], v[5], v[6], v[7]))


## Round 99: the DYN nearest discs so far, nearest first (kept as they come
## in, instead of collecting every disc and sorting them all each frame).
var _near_d := PackedFloat64Array()
var _near_v: Array = []


func _cand(c2: Vector2, p: Vector2, r: float, s: float) -> void:
	var d2 := c2.distance_squared_to(p)
	if d2 >= DYN_RANGE * DYN_RANGE:
		return
	var n := _near_d.size()
	if n == DYN and d2 >= _near_d[n - 1]:
		return
	var i := n
	while i > 0 and _near_d[i - 1] > d2:
		i -= 1
	_near_d.insert(i, d2)
	# Rounded to a centimetre so a still scene sends nothing new.
	_near_v.insert(i, Vector4(snappedf(p.x, 0.01), snappedf(p.y, 0.01), r, s))
	if n + 1 > DYN:
		_near_d.resize(DYN)
		_near_v.resize(DYN)


## A cart is two discs along its length.
func _cart_cands(c2: Vector2, node: Node3D, mesh: Mesh) -> void:
	if mesh == null:
		return
	if not _cart_shape.has(mesh):
		var ab := mesh.get_aabb()
		var long_x := ab.size.x >= ab.size.z
		var half_l := (ab.size.x if long_x else ab.size.z) * 0.5
		var half_w := (ab.size.z if long_x else ab.size.x) * 0.5
		_cart_shape[mesh] = [ab.get_center(), Vector3(1, 0, 0) if long_x else Vector3(0, 0, 1), half_l, half_w]
	var sh: Array = _cart_shape[mesh]
	var xf := node.global_transform
	var ctr: Vector3 = xf * (sh[0] as Vector3)
	var ax: Vector3 = xf.basis * (sh[1] as Vector3)
	ax.y = 0.0
	if ax.length_squared() < 1e-6:
		return
	ax = ax.normalized()
	var off: float = maxf(float(sh[2]) - float(sh[3]), 0.0) * 0.8
	var r: float = float(sh[3]) + 0.45
	for k: float in [-1.0, 1.0]:
		var q := ctr + ax * off * k
		_cand(c2, Vector2(q.x, q.z), r, 0.45)
