class_name CourseMap
extends Control
## Round 82: the course map in Free roam (M, or the left stick click on a
## pad, while you drive the cart). Every hole of the round as a small card,
## like a page of a yardage book: its number, name, par and length, a little
## drawing of the hole (fairway, green, bunkers and water, tee at the
## bottom) and your score on it this session. Across the top, the session:
## holes played, strokes against par, your best hole and how far you've
## driven the cart. Pick a card (arrows / stick and Space / A, or click it)
## to drive straight to that hole's tee; M, Esc or B (pad) closes the map.
##
## Drawn in one _draw call; the hole drawings are made from each hole's own
## layout (HoleLayout), one hole per frame the first time the map opens, and
## kept for the rest of the session.

signal picked(k: int)
signal closed

var hud: Hud
var sfx: Sfx
var course_i := 0
var course_name := ""
var specs: Array = []          # per card: the catalogue spec {n, p, y, ...}
var hole_ids: Array = []       # per card: hole index on the course
var yards: Array = []          # per card: yards from the tees in play
var scores: Array = []         # per card: strokes or null
var current := 0               # the card of the hole you are on
var sel := 0                   # the highlighted card
var session := {}              # {played, strokes, to_par, best_k, best_rel, drove_m}

## course|hole -> {fair, green, bunkers, ponds, len}: shapes in hole space
## (x across, y along from the tee, metres).
static var _sketch := {}

var _cards: Array[Rect2] = []
var _cols := 6
var _opened_t := 0.0
var _stick_held := false

const BACK := Color(0.02, 0.03, 0.03, 0.72)
const WIDEN := 1.8             # how much wider than true the hole drawings are
const CARD := Color(0.09, 0.11, 0.11, 0.96)
const CARD_SEL := Color(0.16, 0.18, 0.17, 0.98)
const ROUGH := Color(0.20, 0.33, 0.17)
const FAIR := Color(0.43, 0.64, 0.29)
const GREEN := Color(0.58, 0.82, 0.39)
const SAND := Color(0.93, 0.87, 0.69)
const WATER := Color(0.23, 0.47, 0.66)


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


## Shows the map. cards: [{spec, hole, yards, score}], cur: the card you're on.
func open(p_course_i: int, p_name: String, cards: Array, cur: int, p_session: Dictionary) -> void:
	course_i = p_course_i
	course_name = p_name
	specs.clear()
	hole_ids.clear()
	yards.clear()
	scores.clear()
	for c in cards:
		specs.append(c["spec"])
		hole_ids.append(int(c["hole"]))
		yards.append(int(c["yards"]))
		scores.append(c["score"])
	current = clampi(cur, 0, maxi(cards.size() - 1, 0))
	sel = current
	session = p_session
	_cols = 6 if cards.size() > 9 else 5
	_opened_t = 0.0
	_stick_held = true      # let go of the stick (from driving) first
	visible = true
	queue_redraw()


func close() -> void:
	if visible:
		visible = false
		closed.emit()


func card_count() -> int:
	return specs.size()


func sketched() -> int:
	var n := 0
	for h in hole_ids:
		if _sketch.has("%d|%d" % [course_i, h]):
			n += 1
	return n


## Keys and pad from Game while the map is open. Returns true if used.
func handle(e: InputEvent) -> bool:
	if not visible:
		return false
	var n := specs.size()
	if e.is_action_pressed("roam_map") or e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause") or e.is_action_pressed("replay"):
		close()
		return true
	if e is InputEventJoypadMotion:
		return true      # the stick is read in _process, one card per push
	var step := 0
	if e.is_action_pressed("ui_left", true) or e.is_action_pressed("aim_left", true):
		step = -1
	elif e.is_action_pressed("ui_right", true) or e.is_action_pressed("aim_right", true):
		step = 1
	elif e.is_action_pressed("ui_up", true) or e.is_action_pressed("spin_up", true) or e.is_action_pressed("ui_up2", true):
		step = -_cols
	elif e.is_action_pressed("ui_down", true) or e.is_action_pressed("spin_down", true) or e.is_action_pressed("ui_down2", true):
		step = _cols
	if step != 0:
		_move(step)
		return true
	if (e.is_action_pressed("swing") or e.is_action_pressed("ui_accept")) and not (e is InputEventMouseButton) and _opened_t > 0.15:
		picked.emit(sel)
		return true
	# Everything else is swallowed while the map is up.
	return e is InputEventKey or e is InputEventJoypadButton


func _move(step: int) -> void:
	var n := specs.size()
	if n == 0:
		return
	var to := sel + step
	if absi(step) == 1:
		to = (to + n) % n
	elif to < 0 or to >= n:
		to = sel
	if to != sel:
		sel = to
		_tick()
		queue_redraw()


## A pad's left stick: one card per push, like a key press.
func _read_stick() -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var v := Vector2(Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_X), Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_Y))
	if _stick_held:
		_stick_held = v.length() > 0.3
		return
	if v.length() < 0.6:
		return
	_stick_held = true
	if absf(v.x) > absf(v.y):
		_move(1 if v.x > 0.0 else -1)
	else:
		_move(_cols if v.y > 0.0 else -_cols)


func _tick() -> void:
	if sfx:
		sfx.play("ui_move", -8)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var k := _card_at(e.position)
		if k >= 0 and k != sel:
			sel = k
			queue_redraw()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var k := _card_at(e.position)
		if k >= 0:
			sel = k
			picked.emit(k)
		accept_event()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
		close()
		accept_event()


func _card_at(p: Vector2) -> int:
	for i in _cards.size():
		if _cards[i].has_point(p):
			return i
	return -1


func _process(dt: float) -> void:
	if not visible:
		return
	_opened_t += dt
	_read_stick()
	# One hole drawing per frame until they're all made.
	for h in hole_ids:
		var key := "%d|%d" % [course_i, h]
		if not _sketch.has(key):
			_sketch[key] = _make_sketch(course_i, h)
			queue_redraw()
			break


## The hole's shapes turned so the tee is at the bottom and the green at
## the top: x across the hole, y along it from the tee (metres).
static func _make_sketch(ci: int, h: int) -> Dictionary:
	var lay := HoleLayout.new(ci, h)
	var up := (lay.pin - lay.tee_pos).normalized()
	var right := HoleLayout.right_of(up)
	var tee := lay.tee_pos
	var to_l := func(p: Vector2) -> Vector2:
		var d := p - tee
		return Vector2(d.dot(right), d.dot(up))
	var fair := PackedVector3Array()
	for f in lay.fair:
		var q: Vector2 = to_l.call(Vector2(f.x, f.y))
		fair.append(Vector3(q.x, q.y, f.z))
	var ell := func(list: Array, angs: PackedFloat32Array) -> Array:
		var out: Array = []
		for i in list.size():
			var e: Vector4 = list[i]
			var a := angs[i] if i < angs.size() else 0.0
			var c := cos(a)
			var s := sin(a)
			var poly := PackedVector2Array()
			for k in 14:
				var t := TAU * k / 14.0
				var qx := e.z * cos(t)
				var qz := e.w * sin(t)
				poly.append(to_l.call(Vector2(e.x + c * qx - s * qz, e.y + s * qx + c * qz)))
			out.append(poly)
		return out
	var route := PackedVector2Array()
	for p in lay.route:
		route.append(to_l.call(p))
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for f in fair:
		lo = lo.min(Vector2(f.x - f.z, f.y))
		hi = hi.max(Vector2(f.x + f.z, f.y))
	var greens: Array = ell.call(lay.green_e, lay.green_a)
	for g in greens:
		for q in g:
			lo = lo.min(q)
			hi = hi.max(q)
	lo = lo.min(Vector2(-6, -6))
	return {"fair": fair, "green": greens, "bunkers": ell.call(lay.bunker_e, lay.bunker_a),
		"ponds": ell.call(lay.pond_e, lay.pond_a), "route": route, "pin": to_l.call(lay.pin),
		"lo": lo, "hi": hi}


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	if hud == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	var pw := minf(size.x - 120.0, 1600.0)
	var ph := minf(size.y - 70.0, 1000.0)
	var pr := Rect2((size - Vector2(pw, ph)) * 0.5, Vector2(pw, ph))
	_box(pr, Color(0.05, 0.06, 0.065, 0.95), 10)
	draw_rect(Rect2(pr.position, Vector2(5, pr.size.y)), Hud.ACCENT)
	var x0 := pr.position.x + 40.0
	var y := pr.position.y + 58.0
	draw_string(hud.f_cond, Vector2(x0, y), "COURSE MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Hud.ACCENT)
	draw_string(hud.f_cond_semi, Vector2(x0 + 260, y), course_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Hud.DIM)
	# The session, top right.
	var st := [
		["HOLES PLAYED", str(int(session.get("played", 0)))],
		["STROKES", _strokes_text()],
		["BEST HOLE", _best_text()],
		["CART DRIVEN", _miles_text(float(session.get("drove_m", 0.0)))],
	]
	var sx := pr.end.x - 40.0
	for i in range(st.size() - 1, -1, -1):
		var v: String = st[i][1]
		var w := maxf(hud.f_cond.get_string_size(v, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x, hud.f_cond_semi.get_string_size(st[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
		sx -= w
		draw_string(hud.f_cond_semi, Vector2(sx, y - 30), st[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Hud.DIM)
		draw_string(hud.f_cond, Vector2(sx, y + 4), v, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Hud.TEXT)
		sx -= 40.0
	# The cards.
	var n := specs.size()
	var rows := int(ceil(n / float(_cols)))
	var gap := 16.0
	var top := y + 34.0
	var foot := 46.0
	var cw := (pw - 80.0 - gap * (_cols - 1)) / _cols
	var ch := minf((pr.end.y - foot - top - gap * (rows - 1)) / maxf(rows, 1), cw * 1.25)
	_cards.clear()
	for i in n:
		var r := Rect2(x0 + (i % _cols) * (cw + gap), top + (i / _cols) * (ch + gap), cw, ch)
		_cards.append(r)
		_draw_card(i, r)
	var help := "Arrows / stick to choose   ·   Space / A or click to drive there   ·   M, Esc or B to close"
	draw_string(hud.f_med, Vector2(pr.position.x, pr.end.y - 18.0), help, HORIZONTAL_ALIGNMENT_CENTER, pw, 20, Hud.DIM)


func _box(r: Rect2, col: Color, rad: int, border := Color(0, 0, 0, 0), bw := 0) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(rad)
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	draw_style_box(sb, r)


func _draw_card(i: int, r: Rect2) -> void:
	var on := i == sel
	_box(r, CARD_SEL if on else CARD, 7, Hud.ACCENT if on else Color(1, 1, 1, 0.06), 3 if on else 1)
	var spec: Dictionary = specs[i]
	var x := r.position.x + 14.0
	var y := r.position.y + 40.0
	var num := str(int(hole_ids[i]) + 1)
	draw_string(hud.f_cond, Vector2(x, y), num, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Hud.ACCENT if on else Hud.TEXT)
	var nx := x + hud.f_cond.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x + 10.0
	var nw := r.end.x - 10.0 - nx
	draw_string(hud.f_cond_semi, Vector2(nx, y - 17), String(spec.get("n", "")).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, nw, 19, Hud.TEXT)
	draw_string(hud.f_cond_semi, Vector2(nx, y + 2), "PAR %d  ·  %d YDS" % [int(spec.get("p", 4)), int(yards[i])], HORIZONTAL_ALIGNMENT_LEFT, nw, 17, Hud.DIM)
	# The drawing of the hole.
	var foot := 36.0
	var area := Rect2(r.position.x + 10.0, y + 12.0, r.size.x - 20.0, r.end.y - foot - (y + 12.0))
	if area.size.y > 20.0:
		_box(area, ROUGH, 4)
		var key := "%d|%d" % [course_i, int(hole_ids[i])]
		if _sketch.has(key):
			_draw_sketch(_sketch[key], area)
	# Score, and where you are.
	var by := r.end.y - 11.0
	var sc = scores[i]
	if sc == null:
		draw_string(hud.f_cond_semi, Vector2(x, by), "NOT PLAYED", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(Hud.DIM, 0.75))
	else:
		var rel := int(sc) - int(spec.get("p", 4))
		var col := Hud.GOOD if rel < 0 else (Hud.TEXT if rel == 0 else Hud.BAD)
		draw_string(hud.f_cond, Vector2(x, by + 2), str(int(sc)), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, col)
		draw_string(hud.f_cond_semi, Vector2(x + 26, by), "ACE" if int(sc) == 1 else _rel_word(rel), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)
	if i == current:
		draw_string(hud.f_cond_semi, Vector2(r.position.x, by), "YOU ARE HERE", HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 14.0, 17, Hud.ACCENT)


func _draw_sketch(sk: Dictionary, area: Rect2) -> void:
	var lo: Vector2 = sk["lo"]
	var hi: Vector2 = sk["hi"]
	var span := hi - lo
	# Along the hole: the same scale for every hole up to a long par 4, so
	# a par 3 looks short. Across it the drawing is stretched a little, as
	# course guides do, so fairways and bunkers read at this size.
	var sc := (area.size.y - 16.0) / maxf(span.y, 250.0)
	var sx := minf(sc * WIDEN, (area.size.x - 16.0) / maxf(span.x, 40.0))
	var mid := Vector2((lo.x + hi.x) * 0.5, lo.y)
	var base := Vector2(area.position.x + area.size.x * 0.5, area.end.y - 8.0)
	var m := func(q: Vector2) -> Vector2:
		return base + Vector2((q.x - mid.x) * sx, -(q.y - mid.y) * sc)
	var wk := (sx + sc) * 0.5
	var fair: PackedVector3Array = sk["fair"]
	for k in fair.size():
		var f := fair[k]
		var p: Vector2 = m.call(Vector2(f.x, f.y))
		draw_circle(p, maxf(f.z * wk, 1.5), FAIR)
		if k > 0:
			var g := fair[k - 1]
			draw_line(m.call(Vector2(g.x, g.y)), p, FAIR, (g.z * sx + f.z * sx))
	for poly in sk["ponds"]:
		_poly(_mapped(poly, m, area), WATER)
	for poly in sk["green"]:
		_poly(_mapped(poly, m, area), GREEN)
	for poly in sk["bunkers"]:
		_poly(_mapped(poly, m, area), SAND)
	var tee: Vector2 = m.call(Vector2.ZERO)
	var pin: Vector2 = m.call(sk["pin"])
	# The line of play, dotted, as in a yardage book.
	var route: PackedVector2Array = sk["route"]
	var prev := tee
	for k in range(1, route.size()):
		var q: Vector2 = m.call(route[k]) if k < route.size() - 1 else pin
		draw_dashed_line(prev, q, Color(1, 1, 1, 0.55), 1.5, 4.0)
		prev = q
	draw_rect(Rect2(tee - Vector2(4, 3), Vector2(8, 6)), Color(0.9, 0.92, 0.88))
	draw_line(pin, pin - Vector2(0, 11), Color(1, 1, 1), 1.5)
	draw_colored_polygon(PackedVector2Array([pin - Vector2(0, 11), pin - Vector2(-7, 8.5), pin - Vector2(0, 6)]), Color(0.92, 0.3, 0.25))


## The polygon on the card, kept inside the drawing; one whose middle is
## off the drawing is left out (empty).
func _mapped(poly: PackedVector2Array, m: Callable, area: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var lo := area.position + Vector2(2, 2)
	var hi := area.end - Vector2(2, 2)
	var c := Vector2.ZERO
	for q in poly:
		var p: Vector2 = m.call(q)
		c += p
		p = p.clamp(lo, hi)
		if out.is_empty() or out[out.size() - 1].distance_squared_to(p) > 0.04:
			out.append(p)
	if poly.size() > 0 and not Rect2(lo, hi - lo).has_point(c / poly.size()):
		return PackedVector2Array()
	return out


func _poly(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() >= 3:
		draw_colored_polygon(pts, col)


func _strokes_text() -> String:
	if int(session.get("played", 0)) == 0:
		return "—"
	return "%d  (%s)" % [int(session.get("strokes", 0)), Hud.to_par_text(int(session.get("to_par", 0)))]


func _best_text() -> String:
	var k := int(session.get("best_k", -1))
	if k < 0 or k >= hole_ids.size():
		return "—"
	return "%d  ·  %s" % [int(hole_ids[k]) + 1, _rel_word(int(session.get("best_rel", 0)))]


static func _rel_word(rel: int) -> String:
	match rel:
		-3:
			return "ALBATROSS"
		-2:
			return "EAGLE"
		-1:
			return "BIRDIE"
		0:
			return "PAR"
		1:
			return "BOGEY"
		2:
			return "DOUBLE"
	return ("+%d" % rel) if rel > 0 else str(rel)


static func _miles_text(m: float) -> String:
	if m < 1609.0 * 0.25:
		return "%d YDS" % roundi(m * 1.0936)
	return "%.1f MI" % (m / 1609.34)
