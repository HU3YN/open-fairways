class_name HoleIntroCard
extends Control
## The hole card that slides in from the right as each hole starts, like a
## TV broadcast's hole graphic: the hole number, name, par and yardage, the
## hole drawn from above (HoleMap) with the line of play and the yardage of
## each leg, a few facts (elevation, shape, hazards, wind) and a one-line
## playing tip. Championship mode shows the full card; free play a smaller
## one with the same look.
##
##     card = HoleIntroCard.new()
##     card.setup(hud)
##     hud.play_ui.add_child(card)
##     card.present(layout, terrain, hole_no, true, {"wind": 9.0})
##     card.dismiss()   # e.g. when the first shot is struck
##
## Round 27: the same card comes back when the hole is finished as a shot
## tracker (present_tracker): every shot's path on the hole map, numbered,
## with a line per shot (club, distance, where it finished) and the score.

const BIG := Vector2(470, 500)
const SMALL := Vector2(380, 404)
const IN_TIME := 0.5
const OUT_TIME := 0.35

var hud: Hud
var big := true
var layout: HoleLayout
var map: HoleMap
var hole_no := 1
var hole_name := ""
var par := 4
var yards := 400
var facts: Array = []          # [[label, value], ...]
var tip := ""
var legs: Array = []           # [[from Vector2, to Vector2, yards], ...]
var t := 0.0
var hold := 7.0
var leaving := false
var out_t := 0.0
var slide_px := 0.0
var _tip_lines: PackedStringArray = []
var tracker := false
var shots: Array = []          # tracker: [{"n", "club", "track", "dist", "res", "pen"}, ...]
var result := ""
var result_col := Color.WHITE
var _sb: StyleBoxFlat
var _gold: StyleBoxFlat


func setup(p_hud: Hud) -> void:
	hud = p_hud
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	visible = false


## Show the card for a new hole. extra: {"wind": mph, "hold": seconds}.
func present(p_layout: HoleLayout, terrain: Terrain, p_hole_no: int, p_big: bool, extra := {}) -> void:
	layout = p_layout
	big = p_big
	hole_no = p_hole_no
	hole_name = layout.hole_name
	par = layout.par
	yards = int(extra.get("yards", layout.yards))     # round 46: from the tees you chose
	var sz := BIG if big else SMALL
	var mw := 150 if big else 118
	var mh := 296 if big else 228
	map = HoleMap.make(layout, terrain, mw, mh)
	offset_right = -Hud.EDGE
	offset_left = offset_right - sz.x
	offset_top = Hud.EDGE + 164.0 + Hud.GAP     # under the wind card
	offset_bottom = offset_top + sz.y
	size = sz
	facts = _facts(terrain, float(extra.get("wind", -1.0)))
	tip = tip_for(layout, terrain)
	legs = _legs()
	hold = float(extra.get("hold", 7.5 if big else 6.0))
	t = 0.0
	leaving = false
	out_t = 0.0
	_tip_lines = PackedStringArray()
	tracker = false
	visible = true
	modulate.a = 0.0
	queue_redraw()


## Round 27: the shot tracker for a finished hole. p_shots as in `shots`;
## p_result is the line under the map (e.g. "BIRDIE  ·  3 STROKES").
func present_tracker(p_layout: HoleLayout, terrain: Terrain, p_hole_no: int, p_big: bool, p_shots: Array, p_result: String, p_col: Color) -> void:
	present(p_layout, terrain, p_hole_no, p_big, {"hold": 60.0})
	tracker = true
	shots = p_shots
	result = p_result
	result_col = p_col
	queue_redraw()


## Fades the HUD minimap panel (which sits under the card) to alpha a.
func _fade_minimap(_a: float) -> void:
	# Round 8: the HUD's focus modes hide the minimap while this card shows.
	pass


## Slide away (if showing).
func dismiss() -> void:
	if visible and not leaving:
		leaving = true
		out_t = 0.0


func _process(dt: float) -> void:
	if not visible:
		return
	t += dt
	if not leaving and t > IN_TIME + hold:
		dismiss()
	var k := 0.0
	if leaving:
		out_t += dt
		k = clampf(out_t / OUT_TIME, 0.0, 1.0)
		k = k * k
		if out_t >= OUT_TIME:
			visible = false
			_fade_minimap(1.0)
			return
	else:
		var u := clampf(t / IN_TIME, 0.0, 1.0)
		k = pow(1.0 - u, 3.0)   # ease out
	modulate.a = 1.0 - k
	# The card carries its own hole map, so the minimap under it steps aside.
	_fade_minimap(k)
	# Slide in from (and out to) the right edge.
	slide_px = k * (size.x * 0.5 + 40.0)
	queue_redraw()


# ---------------------------------------------------------------------------
# Content
# ---------------------------------------------------------------------------

func _legs() -> Array:
	var out: Array = []
	var pts: Array[Vector2] = [layout.tee_pos]
	if layout.par >= 4:
		for i in range(1, layout.route.size() - 1):
			pts.append(layout.route[i])
	pts.append(layout.pin)
	for i in pts.size() - 1:
		out.append([pts[i], pts[i + 1], roundi(pts[i].distance_to(pts[i + 1]) * ShotMaker.YD)])
	return out


func _facts(terrain: Terrain, wind: float) -> Array:
	var f: Array = []
	var th := terrain.height(layout.tee_pos.x, layout.tee_pos.y)
	var gh := terrain.height(layout.pin.x, layout.pin.y)
	var dz := (gh - th) * 3.281
	if absf(dz) < 6.0:
		f.append(["ELEVATION", "LEVEL"])
	else:
		f.append(["ELEVATION", "%s %d FT" % ["UP" if dz > 0.0 else "DOWN", roundi(absf(dz))]])
	f.append(["SHAPE", shape_text(layout)])
	var hz: Array = []
	if layout.has_sea:
		hz.append("SEA")
	elif layout.pond_count > 0:
		hz.append("WATER")
	var nb := bunker_count(layout)
	if nb > 0:
		hz.append("%d BUNKER%s" % [nb, "S" if nb > 1 else ""])
	f.append(["HAZARDS", " · ".join(hz) if not hz.is_empty() else "NONE"])
	if wind >= 0.0:
		f.append(["WIND", "%d MPH" % roundi(wind) if wind >= 1.0 else "CALM"])
	return f


static func shape_text(l: HoleLayout) -> String:
	if l.par == 3:
		return "PAR 3"
	var d0 := l.route_dir(0.0)
	var bend := HoleLayout.right_of(d0).dot(l.green_dir)
	if l.route.size() > 3:
		var mid := l.route_dir(l.route_cum[1] + 1.0)
		var b1 := HoleLayout.right_of(d0).dot(mid)
		var b2 := HoleLayout.right_of(mid).dot(l.green_dir)
		if absf(b1) > 0.15 and absf(b2) > 0.15 and signf(b1) != signf(b2):
			return "DOUBLE DOGLEG"
	if bend > 0.2:
		return "DOGLEG RIGHT"
	if bend < -0.2:
		return "DOGLEG LEFT"
	return "STRAIGHT"


## Bunker count, grouping the overlapping shapes of one bunker.
static func bunker_count(l: HoleLayout) -> int:
	var seen: Array[Vector2] = []
	for e in l.bunker_e:
		var c := Vector2(e.x, e.y)
		var dup := false
		for q in seen:
			if q.distance_to(c) < maxf(e.z, e.w) * 1.2:
				dup = true
		if not dup:
			seen.append(c)
	return seen.size()


## A one-line playing tip from what the hole has.
static func tip_for(l: HoleLayout, terrain: Terrain) -> String:
	var spec := l.spec
	var w: String = spec.get("w", "")
	var sea: String = spec.get("s", "")
	var d0 := l.route_dir(0.0)
	var bend := HoleLayout.right_of(d0).dot(l.green_dir)
	var dz := terrain.height(l.pin.x, l.pin.y) - terrain.height(l.tee_pos.x, l.tee_pos.y)
	match l.green_tpl:
		"island":
			return "An island green: commit to the club that carries the middle. Short or long is wet."
		"stamp":
			return "A tiny green ringed by trouble. Aim for the heart of it and take your par."
		"redan":
			return "The green falls away to the back left: land it short right and let it feed toward the pin."
		"biarritz":
			return "A deep swale splits the green. Know which tier the pin is on before you choose a club."
		"punchbowl":
			return "The green sits in a bowl and feeds the ball to the middle. Use the slopes."
	match l.feature:
		"cape":
			return "Bite off as much water as you dare: every yard you carry makes the approach shorter."
		"drivable":
			return "Drivable for the brave. A layup to full wedge distance is the safer way to a birdie."
		"blind":
			return "Blind tee shot over the ridge: pick a line on the far trees and commit to it."
	if w == "front":
		return "Water guards the front of the green. Take enough club to carry it, even into the wind."
	if w == "carry":
		return "It's all carry over the water. Play to the middle of the green and don't be short."
	if w == "creek":
		return "A creek crosses short of the green. Lay up short of it or take enough to clear it."
	if w == "side_l":
		return "Water runs down the left side. Favour the right of the fairway off the tee."
	if w == "side_r":
		return "Water runs down the right side. Favour the left of the fairway off the tee."
	if sea == "left":
		return "The sea runs down the left. Start it at the right half of the fairway and let the wind work."
	if sea == "right":
		return "The sea runs down the right. Hold your line up the left side of the fairway."
	if sea == "carry":
		return "Carry the cove to the green. Anything short finds the ocean."
	if absf(dz) > 7.0 and l.par == 3:
		return "Plays well %s: take %s club than the yardage says." % ["uphill" if dz > 0 else "downhill", "more" if dz > 0 else "less"]
	if l.par == 5:
		return "Reachable in two after a big drive. Otherwise lay up to your favourite wedge distance."
	if bend > 0.2:
		return "Dogleg right: a fade off the tee shortens the hole. Don't run through the corner."
	if bend < -0.2:
		return "Dogleg left: a draw off the tee shortens the hole. Don't run through the corner."
	if absf(dz) > 7.0:
		return "Plays %s to the green: take %s club on the approach." % ["uphill" if dz > 0 else "downhill", "one more" if dz > 0 else "one less"]
	if l.par == 3:
		return "Take dead aim at the middle of the green and make your par."
	return "Find the fairway and the green is there for the taking."


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	if map == null:
		return
	var W := size.x
	var H := size.y
	var s := 1.0 if big else 0.84
	draw_set_transform(Vector2(slide_px, 0.0))
	# Card and shadow.
	# Round 86: the HUD's one card style, made once.
	if _sb == null:
		_sb = Hud.card_style(Hud.PANEL_DEEP)
		_gold = StyleBoxFlat.new()
		_gold.bg_color = Hud.ACCENT
		_gold.corner_radius_top_left = Hud.RADIUS
	draw_style_box(_sb, Rect2(0, 0, W, H))
	# Header: gold number block, then name and par / yards.
	var hh := 92.0 * s
	var bw := 104.0 * s
	draw_style_box(_gold, Rect2(0, 0, bw, hh))
	var dark := Hud.INK
	draw_string(hud.f_cond_semi, Vector2(0, 26 * s), "HOLE", HORIZONTAL_ALIGNMENT_CENTER, bw, int(19 * s), dark)
	draw_string(hud.f_cond, Vector2(0, 80 * s), str(hole_no), HORIZONTAL_ALIGNMENT_CENTER, bw, int(60 * s), dark)
	var tx := bw + 18.0 * s
	var tw := W - tx - 16.0
	var fs := int(34 * s)
	var name_u := hole_name.to_upper()
	while fs > 20 and hud.f_cond.get_string_size(name_u, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > tw:
		fs -= 2
	draw_string(hud.f_cond, Vector2(tx, 44 * s), name_u, HORIZONTAL_ALIGNMENT_LEFT, tw, fs, Hud.TEXT)
	draw_string(hud.f_cond, Vector2(tx, 78 * s), "PAR %d" % par, HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * s), Hud.ACCENT)
	var pw := hud.f_cond.get_string_size("PAR %d" % par, HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * s)).x
	draw_string(hud.f_cond_semi, Vector2(tx + pw + 14 * s, 78 * s), "%d YDS" % yards, HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * s), Hud.TEXT)
	draw_rect(Rect2(0, hh, W, 2), Color(Hud.ACCENT, 0.55))
	# Map on the left.
	var mp := Vector2(16, hh + 14)
	var msz := Vector2(map.width, map.height)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.02, 0.03, 0.03)
	frame.set_corner_radius_all(4)
	draw_style_box(frame, Rect2(mp - Vector2(3, 3), msz + Vector2(6, 6)))
	draw_texture_rect(map.texture, Rect2(mp, msz), false)
	_draw_overlay(mp, s)
	# Facts on the right.
	var fx := mp.x + msz.x + 20.0
	var fy := hh + 18.0
	var fw := W - fx - 14.0
	if tracker:
		_draw_shot_list(fx, fy, fw, mp.y + msz.y, s)
		_draw_result(W, mp.y + msz.y + 16.0, s)
		return
	for f in facts:
		draw_string(hud.f_cond_semi, Vector2(fx, fy + 16 * s), String(f[0]), HORIZONTAL_ALIGNMENT_LEFT, fw, int(17 * s), Hud.DIM)
		var vs := int(25 * s)
		var v := String(f[1])
		while vs > 16 and hud.f_cond.get_string_size(v, HORIZONTAL_ALIGNMENT_LEFT, -1, vs).x > fw:
			vs -= 1
		draw_string(hud.f_cond, Vector2(fx, fy + 42 * s), v, HORIZONTAL_ALIGNMENT_LEFT, fw, vs, Hud.TEXT)
		fy += 58.0 * s
		draw_line(Vector2(fx, fy - 8 * s), Vector2(W - 14, fy - 8 * s), Color(1, 1, 1, 0.08), 1.0)
	# The tip, under the map (full width).
	var ty := mp.y + msz.y + 16.0
	var tsz := int(19 * s)
	if _tip_lines.is_empty():
		_tip_lines = _wrap(tip, W - 48.0, hud.f_med, tsz)  # Round 12: wrap to the width it is drawn in (the end of the line was cut off)
	draw_rect(Rect2(16, ty - 2, 3, 22.0 * s * _tip_lines.size() + 4), Hud.ACCENT)
	var ly := ty + 15.0 * s
	for line in _tip_lines:
		draw_string(hud.f_med, Vector2(28, ly), line, HORIZONTAL_ALIGNMENT_LEFT, W - 44.0, tsz, Color(0.9, 0.91, 0.88))
		ly += 22.0 * s


## Round 27: one line per shot beside the map: number, club, distance and
## where it finished. Long holes switch to one short line per shot.
func _draw_shot_list(fx: float, fy: float, fw: float, bottom: float, s: float) -> void:
	var rows := shots.size()
	var two_line := rows * 54.0 * s <= bottom - fy
	var row_h := 54.0 * s if two_line else minf(30.0 * s, (bottom - fy) / maxf(rows, 1.0))
	var fs_small := int(clampf(row_h * 0.62, 12.0, 18.0 * s)) if not two_line else int(17 * s)
	for sh in shots:
		var n := str(int(sh["n"]))
		var tail := "%s  ·  %s" % [String(sh["dist"]), String(sh["res"])]
		var bad: bool = int(sh["pen"]) > 0
		var col := Hud.BAD if bad else Hud.TEXT
		if two_line:
			draw_string(hud.f_cond, Vector2(fx, fy + 22 * s), n, HORIZONTAL_ALIGNMENT_LEFT, -1, int(23 * s), Hud.ACCENT)
			draw_string(hud.f_cond, Vector2(fx + 22 * s, fy + 22 * s), String(sh["club"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, fw - 22 * s, int(23 * s), Hud.TEXT)
			draw_string(hud.f_cond_semi, Vector2(fx + 22 * s, fy + 43 * s), tail, HORIZONTAL_ALIGNMENT_LEFT, fw - 22 * s, fs_small, col if bad else Hud.DIM)
		else:
			draw_string(hud.f_cond_semi, Vector2(fx, fy + row_h * 0.72), n, HORIZONTAL_ALIGNMENT_LEFT, -1, fs_small, Hud.ACCENT)
			draw_string(hud.f_cond_semi, Vector2(fx + 18 * s, fy + row_h * 0.72), "%s  %s" % [String(sh["club_short"]), tail], HORIZONTAL_ALIGNMENT_LEFT, fw - 18 * s, fs_small, col)
		fy += row_h
		draw_line(Vector2(fx, fy - 3 * s), Vector2(fx + fw, fy - 3 * s), Color(1, 1, 1, 0.07), 1.0)


func _draw_result(W: float, ty: float, s: float) -> void:
	draw_rect(Rect2(16, ty - 2, 3, 30.0 * s), result_col)
	var fs := int(28 * s)
	while fs > 16 and hud.f_cond.get_string_size(result, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > W - 48.0:
		fs -= 2
	draw_string(hud.f_cond, Vector2(28, ty + 24 * s), result, HORIZONTAL_ALIGNMENT_LEFT, W - 44.0, fs, result_col)


## Round 27: each shot's path on the map, numbered where it was struck.
func _draw_tracks(mp: Vector2, s: float) -> void:
	for sh in shots:
		var tr: PackedVector2Array = sh["track"]
		if tr.size() < 2:
			continue
		var pts := PackedVector2Array()
		for p in tr:
			pts.append(mp + map.to_map(p))
		var putt: bool = String(sh["club_short"]) == "PT"
		var col := Color(1, 1, 1, 0.95) if putt else Hud.ACCENT
		if int(sh["pen"]) > 0:
			col = Hud.BAD
		draw_polyline(pts, Color(0, 0, 0, 0.45), 3.6, true)
		draw_polyline(pts, col, 1.8, true)
	# Numbers on top of the lines.
	for sh in shots:
		var tr: PackedVector2Array = sh["track"]
		if tr.is_empty():
			continue
		var a := mp + map.to_map(tr[0])
		var r := 7.5 * s
		draw_circle(a, r + 1.2, Color(0, 0, 0, 0.55))
		draw_circle(a, r, Color(0.05, 0.06, 0.06))
		draw_arc(a, r, 0.0, TAU, 20, Hud.ACCENT, 1.2, true)
		var fsz := int(12 * s)
		draw_string(hud.f_cond, Vector2(a.x - r, a.y + fsz * 0.38), str(int(sh["n"])), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fsz, Hud.TEXT)
	if not shots.is_empty():
		var tr: PackedVector2Array = shots[-1]["track"]
		if not tr.is_empty():
			var e := mp + map.to_map(tr[-1])
			draw_circle(e, 3.4, Color(0, 0, 0, 0.6))
			draw_circle(e, 2.4, Color.WHITE)


## Line of play, yardage of each leg, the tee and the flag, on the map.
func _draw_overlay(mp: Vector2, s: float) -> void:
	var white := Color(1, 1, 1, 0.92)
	if tracker:
		_draw_tracks(mp, s)
		var pp0 := mp + map.to_map(layout.pin)
		draw_line(pp0, pp0 - Vector2(0, 16), Color(0, 0, 0, 0.5), 3.0)
		draw_line(pp0, pp0 - Vector2(0, 16), white, 1.6)
		draw_colored_polygon(PackedVector2Array([pp0 - Vector2(0, 16), pp0 - Vector2(-10, 12.5), pp0 - Vector2(0, 9)]), Color(0.92, 0.25, 0.2))
		return
	for lg in legs:
		var a: Vector2 = mp + map.to_map(lg[0])
		var b: Vector2 = mp + map.to_map(lg[1])
		draw_dashed_line(a, b, Color(0, 0, 0, 0.35), 3.0, 6.0, true)
		draw_dashed_line(a, b, white, 1.6, 6.0, true)
	for i in legs.size():
		var lg: Array = legs[i]
		var a: Vector2 = mp + map.to_map(lg[0])
		var b: Vector2 = mp + map.to_map(lg[1])
		if i < legs.size() - 1:
			draw_circle(b, 4.0, Color(0, 0, 0, 0.5))
			draw_circle(b, 3.0, Hud.ACCENT)
		# Yardage pill at the middle of the leg.
		var txt := str(int(lg[2]))
		var fsz := int(16 * s)
		var tw := hud.f_cond.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		var c := (a + b) * 0.5
		var r := Rect2(c - Vector2(tw * 0.5 + 6, 10 * s), Vector2(tw + 12, 20 * s))
		var pill := StyleBoxFlat.new()
		pill.bg_color = Color(0.04, 0.05, 0.05, 0.85)
		pill.set_corner_radius_all(int(10 * s))
		pill.border_color = Color(Hud.ACCENT, 0.8)
		pill.set_border_width_all(1)
		draw_style_box(pill, r)
		draw_string(hud.f_cond, Vector2(r.position.x, r.position.y + 15.5 * s), txt, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fsz, Hud.TEXT)
	# Tee.
	var tp := mp + map.to_map(layout.tee_pos)
	draw_circle(tp, 5.0, Color(0, 0, 0, 0.5))
	draw_circle(tp, 3.6, white)
	# Flag.
	var pp := mp + map.to_map(layout.pin)
	draw_line(pp, pp - Vector2(0, 16), Color(0, 0, 0, 0.5), 3.0)
	draw_line(pp, pp - Vector2(0, 16), white, 1.6)
	draw_colored_polygon(PackedVector2Array([pp - Vector2(0, 16), pp - Vector2(-10, 12.5), pp - Vector2(0, 9)]), Color(0.92, 0.25, 0.2))
	draw_circle(pp, 2.2, Color(0.05, 0.05, 0.05))


static func _wrap(text: String, width: float, font: Font, fs: int) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for word in text.split(" "):
		var test := word if cur == "" else cur + " " + word
		if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width and cur != "":
			out.append(cur)
			cur = word
		else:
			cur = test
	if cur != "":
		out.append(cur)
	return out
