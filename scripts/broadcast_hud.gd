class_name BroadcastHud
extends Control
## The championship layer of the HUD, styled like a TV golf broadcast but
## in the game's own look (same fonts, dark cards and gold accent as hud.gd):
##   - a compact live leaderboard (top five, plus your line if you are lower)
##   - a "moving" strip under it when your position changes
##   - a lower-third caption on each tee: hole, par, yards, event and round
##   - a news ticker at the top with birdies, bogeys and lead changes
##   - the caddy's line for the current shot
##   - round 30: a caption from the commentary booth after each shot
## Everything is drawn in code. game.gd feeds it; it never touches the game.

var hud: Hud
var board: Board
var mover: Control
var mover_text := ""
var mover_up := true
var mover_t := 0.0
var lower: LowerThird
var lower_t := 0.0
var ticker: Ticker
var caddy_panel: PanelContainer
var caddy_label: Label
var event_name := ""
var booth: PanelContainer
var booth_label: Label
var booth_t := 0.0
const BOOTH_TIME := 3.6


func setup(p_hud: Hud, p_event_name: String) -> void:
	hud = p_hud
	event_name = p_event_name
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	board = Board.new()
	board.hud = hud
	board.position = Vector2(40, 210)
	board.size = Vector2(380, 300)
	add_child(board)
	mover = Control.new()
	mover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mover.size = Vector2(380, 44)
	mover.draw.connect(_draw_mover)
	mover.modulate.a = 0.0
	add_child(mover)
	lower = LowerThird.new()
	lower.hud = hud
	lower.anchor_top = 1.0
	lower.anchor_bottom = 1.0
	lower.offset_left = 560
	lower.offset_right = 560 + 860
	lower.offset_top = -214
	lower.offset_bottom = -100
	lower.modulate.a = 0.0
	add_child(lower)
	ticker = Ticker.new()
	ticker.hud = hud
	ticker.anchor_left = 0.5
	ticker.anchor_right = 0.5
	ticker.offset_left = -470
	ticker.offset_right = 470
	ticker.offset_top = 36
	ticker.offset_bottom = 84
	add_child(ticker)
	caddy_panel = hud.panel(Hud.PANEL_SOFT, Hud.RADIUS, 14)
	caddy_panel.anchor_top = 1.0
	caddy_panel.anchor_bottom = 1.0
	caddy_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	caddy_panel.offset_left = 40
	caddy_panel.offset_right = 40 + 560
	add_child(caddy_panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	caddy_panel.add_child(h)
	var tag := hud.label("CADDY", hud.f_cond, 22, Hud.ACCENT)
	tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(tag)
	caddy_label = hud.label("", hud.f_med, 20, Hud.TEXT)
	caddy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caddy_label.custom_minimum_size = Vector2(470, 0)
	h.add_child(caddy_label)
	caddy_panel.visible = false
	# Round 30: the commentary caption, bottom centre above the hint line.
	booth = hud.panel(Hud.PANEL, Hud.RADIUS, 12)
	booth.anchor_left = 0.5
	booth.anchor_right = 0.5
	booth.anchor_top = 1.0
	booth.anchor_bottom = 1.0
	booth.grow_horizontal = Control.GROW_DIRECTION_BOTH
	booth.grow_vertical = Control.GROW_DIRECTION_BEGIN
	booth.offset_bottom = -64
	booth.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(booth)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 12)
	booth.add_child(bh)
	bh.add_child(hud.label("BOOTH", hud.f_cond, 20, Hud.ACCENT))
	booth_label = hud.label("", hud.f_med, 22, Hud.TEXT)
	bh.add_child(booth_label)
	booth.modulate.a = 0.0
	booth.visible = false
	# Round 8: the leaderboard, ticker and caddy line fade away while you
	# swing and while the ball is in the air (see Hud.set_focus).
	for it in [board, ticker, caddy_panel]:
		hud.add_focus_item("info", it)


## Positions that depend on the HUD's own cards (their size depends on the font).
func _process(dt: float) -> void:
	var hole_card := hud.hole_card
	if hole_card:
		board.position.y = hole_card.position.y + hole_card.size.y + Hud.GAP
	mover.position = board.position + Vector2(0, board.size.y + 8.0)
	var club_card := hud.club_card
	if club_card:
		caddy_panel.offset_bottom = -(get_viewport_rect().size.y - club_card.get_global_rect().position.y) - 12.0
		caddy_panel.offset_top = caddy_panel.offset_bottom - caddy_panel.get_combined_minimum_size().y
	if not is_visible_in_tree():
		return     # hidden while a hole loads: keep the moving strip for later
	if mover_t > 0.0:
		mover_t -= dt
		mover.modulate.a = clampf(minf(mover_t, 4.6 - mover_t) / 0.35, 0.0, 1.0)
		if mover_t > 3.7:
			mover.queue_redraw()     # round 115: the flash across it as it comes in
		if mover_t <= 0.0:
			board.player_arrow = 0
			board.queue_redraw()
	if booth_t > 0.0:
		booth_t -= dt
		booth.modulate.a = clampf(minf(booth_t, BOOTH_TIME - booth_t) / 0.3, 0.0, 1.0)
		if booth_t <= 0.0:
			booth.visible = false
	if lower_t > 0.0:
		lower_t -= dt
		var a := clampf(minf(lower_t, 7.0 - lower_t) / 0.45, 0.0, 1.0)
		lower.modulate.a = a
		lower.slide = 1.0 - a
		lower.queue_redraw()


# ---------------------------------------------------------------------------
# Feeding it
# ---------------------------------------------------------------------------

## rows: [{pos_text, name, total, thru, player, cut}], already in order.
func set_board(rows: Array, round_label: String, player_row: Dictionary) -> void:
	board.title = event_name
	board.round_label = round_label
	board.rows = rows
	board.player_row = player_row
	board.queue_redraw()


## Your position changed: an arrow on your line and a strip under the board.
func show_move(old_pos: int, new_pos: int, pos_text: String, to_par: int) -> void:
	if old_pos == new_pos:
		return
	mover_up = new_pos < old_pos
	board.player_arrow = 1 if mover_up else -1
	board.queue_redraw()
	var words := Championship.position_words(new_pos, pos_text).to_upper()
	if new_pos == 1 and not pos_text.begins_with("T"):
		mover_text = "TAKES THE LEAD AT %s" % Hud.to_par_text(to_par)
	elif new_pos == 1:
		mover_text = "SHARES THE LEAD AT %s" % Hud.to_par_text(to_par)
	elif mover_up:
		mover_text = "MOVES UP TO %s" % words
	else:
		mover_text = "SLIPS TO %s" % words
	mover_t = 4.6
	mover.queue_redraw()


func show_lower_third(hole_no: int, hole_name: String, par: int, yards: int, line2: String, line3: String) -> void:
	lower.hole_no = hole_no
	lower.hole_name = hole_name
	lower.par = par
	lower.yards = yards
	lower.line2 = line2
	lower.line3 = line3
	lower_t = 7.0
	lower.queue_redraw()


func hide_lower_third() -> void:
	if lower_t > 0.6:
		lower_t = 0.6


func push_news(items: Array) -> void:
	for it in items:
		ticker.queue.append(it)
	# Only fresh news: drop the oldest if the ticker falls behind.
	while ticker.queue.size() > 4:
		ticker.queue.pop_front()


## Round 30: a line from the commentary booth, shown for a few seconds.
func show_booth(text: String) -> void:
	if text == "":
		return
	booth_label.text = "\u201c%s\u201d" % text
	booth.visible = true
	booth_t = BOOTH_TIME
	booth.reset_size()


func hide_booth() -> void:
	if booth_t > 0.3:
		booth_t = 0.3


func set_caddy(text: String) -> void:
	caddy_label.text = text
	caddy_panel.visible = text != ""


func _draw_mover() -> void:
	if mover_text == "":
		return
	var col := Hud.GOOD if mover_up else Hud.BAD
	var w := hud.f_cond.get_string_size(mover_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 64.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Hud.PANEL
	sb.set_corner_radius_all(Hud.RADIUS)
	mover.draw_style_box(sb, Rect2(0, 0, w, 40))
	# Round 115: the move flashes in: the edge in its colour swells and a
	# soft band of light runs across the strip once.
	var fl := clampf((4.6 - mover_t) / 0.9, 0.0, 1.0)
	mover.draw_rect(Rect2(0, 0, lerpf(10.0, 4.0, fl), 40), col)
	BroadcastHud.draw_arrow(mover, Vector2(24, 20), mover_up, col, 9.0)
	mover.draw_string(hud.f_cond, Vector2(44, 29), mover_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Hud.TEXT)
	if fl < 1.0:
		var sx := lerpf(-40.0, w + 10.0, fl)
		var x0 := clampf(sx, 0.0, w)
		var x1 := clampf(sx + 40.0, 0.0, w)
		if x1 > x0:
			mover.draw_rect(Rect2(x0, 0, x1 - x0, 40), Color(col.lerp(Color.WHITE, 0.6), 0.28 * (1.0 - fl)))


# ---------------------------------------------------------------------------
# Small drawing helpers (also used by the start menu and results screen)
# ---------------------------------------------------------------------------

static func draw_arrow(ci: CanvasItem, c: Vector2, up: bool, col: Color, s: float) -> void:
	var k := -1.0 if up else 1.0
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, k * s), c + Vector2(s, -k * s * 0.6), c + Vector2(-s, -k * s * 0.6)]), col)


## A simple crown: band with five points and jewels. lit = won.
static func draw_crown(ci: CanvasItem, c: Vector2, s: float, lit: bool) -> void:
	var gold := Hud.ACCENT if lit else Color(1, 1, 1, 0.18)
	var w := s
	var h := s * 0.72
	var base_y := c.y + h * 0.5
	var band := h * 0.26
	var pts := PackedVector2Array([
		Vector2(c.x - w * 0.5, base_y), Vector2(c.x - w * 0.5, c.y - h * 0.5),
		Vector2(c.x - w * 0.28, c.y - h * 0.02), Vector2(c.x - w * 0.14, c.y - h * 0.62),
		Vector2(c.x, c.y - h * 0.1), Vector2(c.x + w * 0.14, c.y - h * 0.62),
		Vector2(c.x + w * 0.28, c.y - h * 0.02), Vector2(c.x + w * 0.5, c.y - h * 0.5),
		Vector2(c.x + w * 0.5, base_y),
	])
	ci.draw_colored_polygon(pts, gold)
	ci.draw_rect(Rect2(c.x - w * 0.5, base_y - band, w, band), gold.darkened(0.25) if lit else Color(1, 1, 1, 0.12))
	if lit:
		for x in [-0.5, -0.14, 0.14, 0.5]:
			var top_y := c.y - h * (0.5 if absf(x) > 0.3 else 0.62)
			ci.draw_circle(Vector2(c.x + w * x, top_y), s * 0.06, Color(1, 0.97, 0.85))
		ci.draw_circle(Vector2(c.x, base_y - band * 0.5), s * 0.06, Color(0.85, 0.2, 0.2))


# ===========================================================================
# Leaderboard
# ===========================================================================

class Board extends Control:
	var hud: Hud
	var title := ""
	var round_label := ""
	var rows: Array = []
	var player_row: Dictionary = {}
	var player_arrow := 0     # +1 moved up, -1 moved down, 0 none
	const HEAD := 66.0
	const RH := 34.0
	const W := 380.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var show: Array = rows.slice(0, 5)
		var extra := false
		if not player_row.is_empty() and not show.has(player_row):
			extra = true
		var n := show.size() + (1 if extra else 0)
		var hgt := HEAD + n * RH + (8.0 if extra else 0.0) + 8.0
		size = Vector2(W, hgt)
		draw_style_box(Hud.card_style(Hud.PANEL, true), Rect2(0, 0, W, hgt))
		draw_string(hud.f_cond, Vector2(18, 30), "LEADERBOARD", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Hud.TEXT)
		draw_string(hud.f_cond_semi, Vector2(18, 30), round_label, HORIZONTAL_ALIGNMENT_RIGHT, W - 34, 18, Hud.ACCENT)
		draw_string(hud.f_cond_semi, Vector2(18, 54), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, W - 150, 17, Hud.DIM)
		draw_string(hud.f_cond_semi, Vector2(W - 112, 54), "TOT", HORIZONTAL_ALIGNMENT_CENTER, 50, 16, Hud.DIM)
		draw_string(hud.f_cond_semi, Vector2(W - 62, 54), "THRU", HORIZONTAL_ALIGNMENT_CENTER, 50, 16, Hud.DIM)
		var y := HEAD
		for i in show.size():
			_row(show[i], y, i)
			y += RH
		if extra:
			draw_line(Vector2(18, y + 4), Vector2(W - 14, y + 4), Color(1, 1, 1, 0.14), 1.0)
			_row(player_row, y + 8, 9)

	func _row(r: Dictionary, y: float, i: int) -> void:
		var me: bool = r.get("player", false)
		if me:
			draw_rect(Rect2(4, y, W - 4, RH), Color(Hud.ACCENT, 0.2))
		elif i % 2 == 0:
			draw_rect(Rect2(4, y, W - 4, RH), Color(1, 1, 1, 0.035))
		var base := y + RH * 0.5 + 8.0
		var col := Hud.ACCENT if me else Hud.TEXT
		draw_string(hud.f_cond, Vector2(16, base), String(r["pos_text"]), HORIZONTAL_ALIGNMENT_LEFT, 44, 22, col)
		var nm := String(r["name"]).to_upper()
		if me and player_arrow != 0:
			BroadcastHud.draw_arrow(self, Vector2(70, y + RH * 0.5), player_arrow > 0, Hud.GOOD if player_arrow > 0 else Hud.BAD, 6.0)
		draw_string(hud.f_cond_semi, Vector2(84, base), nm, HORIZONTAL_ALIGNMENT_LEFT, W - 84 - 120, 22, col)
		var cc := String(r.get("cc", ""))
		if cc != "":
			var nw := hud.f_cond_semi.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
			if 84 + nw + 40 < W - 120:
				draw_string(hud.f_cond_semi, Vector2(84 + nw + 8, base - 1), cc, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Hud.DIM)
		var tot := int(r["total"])
		# Under par in red, the old leaderboard habit; over par dimmed.
		var tcol := Color(0.98, 0.42, 0.36) if tot < 0 else (Hud.TEXT if tot == 0 else Hud.DIM)
		draw_string(hud.f_cond, Vector2(W - 112, base), Hud.to_par_text(tot), HORIZONTAL_ALIGNMENT_CENTER, 50, 23, tcol)
		var thru := String(r["thru"])
		draw_string(hud.f_cond_semi, Vector2(W - 62, base), thru, HORIZONTAL_ALIGNMENT_CENTER, 50, 20, Hud.DIM)


# ===========================================================================
# Lower third
# ===========================================================================

class LowerThird extends Control:
	var hud: Hud
	var hole_no := 1
	var hole_name := ""
	var par := 4
	var yards := 400
	var line2 := ""
	var line3 := ""
	var slide := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var x0 := -60.0 * slide
		var h := size.y
		var w := size.x
		draw_style_box(Hud.card_style(Hud.PANEL_DEEP), Rect2(x0, 0, w, h))
		# Gold hole-number block on the left.
		var bw := 128.0
		var gold := StyleBoxFlat.new()
		gold.bg_color = Hud.ACCENT
		gold.corner_radius_top_left = Hud.RADIUS
		gold.corner_radius_bottom_left = Hud.RADIUS
		draw_style_box(gold, Rect2(x0, 0, bw, h))
		var dark := Hud.INK
		draw_string(hud.f_cond_semi, Vector2(x0, 30), "HOLE", HORIZONTAL_ALIGNMENT_CENTER, bw, 20, dark)
		draw_string(hud.f_cond, Vector2(x0, 92), str(hole_no), HORIZONTAL_ALIGNMENT_CENTER, bw, 66, dark)
		var tx := x0 + bw + 24.0
		draw_string(hud.f_cond, Vector2(tx, 42), hole_name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, w - bw - 260, 38, Hud.TEXT)
		var info := "PAR %d   ·   %d YDS" % [par, yards]
		draw_string(hud.f_cond, Vector2(x0 + w - 250, 42), info, HORIZONTAL_ALIGNMENT_RIGHT, 226, 28, Hud.ACCENT)
		draw_line(Vector2(tx, 56), Vector2(x0 + w - 24, 56), Color(1, 1, 1, 0.14), 1.0)
		draw_string(hud.f_cond_semi, Vector2(tx, 82), line2.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, w - bw - 48, 20, Hud.DIM)
		draw_string(hud.f_cond_semi, Vector2(tx, 106), line3.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, w - bw - 48, 20, Hud.TEXT)


# ===========================================================================
# News ticker
# ===========================================================================

class Ticker extends Control:
	var hud: Hud
	var queue: Array = []       # [[kind, text], ...]
	var cur: Array = []
	var t := 0.0
	const SHOW := 4.2

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = 0.0

	func _process(dt: float) -> void:
		if not is_visible_in_tree():
			return
		if t > 0.0:
			t -= dt
			modulate.a = clampf(minf(t, SHOW - t) / 0.3, 0.0, 1.0)
		elif not queue.is_empty():
			cur = queue.pop_front()
			t = SHOW
			queue_redraw()
		else:
			modulate.a = 0.0

	func _draw() -> void:
		if cur.is_empty():
			return
		var kind := String(cur[0])
		var text := String(cur[1]).to_upper()
		var kw := hud.f_cond.get_string_size(kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 28.0
		var tw := hud.f_cond_semi.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 28.0
		var w := minf(kw + tw, size.x)
		var x0 := (size.x - w) * 0.5
		var sb := StyleBoxFlat.new()
		sb.bg_color = Hud.PANEL
		sb.set_corner_radius_all(Hud.RADIUS)
		draw_style_box(sb, Rect2(x0, 0, w, size.y))
		var col := Hud.ACCENT
		if kind.begins_with("BOGEY") or kind.begins_with("DOUBLE"):
			col = Hud.BAD
		elif kind == "BIRDIE" or kind == "EAGLE":
			col = Hud.GOOD
		var kb := StyleBoxFlat.new()
		kb.bg_color = col
		kb.corner_radius_top_left = Hud.RADIUS
		kb.corner_radius_bottom_left = Hud.RADIUS
		draw_style_box(kb, Rect2(x0, 0, kw, size.y))
		var base := size.y * 0.5 + 8.0
		draw_string(hud.f_cond, Vector2(x0, base), kind, HORIZONTAL_ALIGNMENT_CENTER, kw, 22, Hud.INK)
		draw_string(hud.f_cond_semi, Vector2(x0 + kw + 14, base), text, HORIZONTAL_ALIGNMENT_LEFT, w - kw - 20, 22, Hud.TEXT)
