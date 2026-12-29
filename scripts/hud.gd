class_name Hud
extends CanvasLayer
## Everything drawn on top of the 3D view during play: hole info, wind,
## club, the swing meter, the minimap, messages, the scorecard, the
## controls card, the pause menu and the end-of-round screen.
## Built entirely in code (no scene files) so it is easy to read.

signal menu_action(id: String)

## Round 86: one broadcast-style look for every card and overlay. These
## are the only colours, sizes and spacings the HUD uses; hole_intro_card,
## broadcast_hud, course_map and the start menu read them from here.
const PANEL := Color(0.045, 0.056, 0.064, 0.9)        # deep slate card
const PANEL_SOFT := Color(0.045, 0.056, 0.064, 0.72)  # lighter card (caddie line)
const PANEL_DEEP := Color(0.035, 0.044, 0.05, 0.95)   # big overlays (scorecard, controls)
const HAIRLINE := Color(1, 1, 1, 0.1)                 # thin lines inside cards
const TEXT := Color(0.97, 0.97, 0.95)
const DIM := Color(0.68, 0.72, 0.72)
const ACCENT := Color(0.96, 0.76, 0.33)   # warm gold
const INK := Color(0.08, 0.07, 0.04)      # text on gold
const GOOD := Color(0.47, 0.89, 0.58)
const BAD := Color(0.98, 0.47, 0.40)
const RADIUS := 4         # every card's corners
const EDGE := 40.0        # gap from the screen edge (at 1920 x 1080)
const GAP := 12.0         # gap between stacked cards
# Type sizes (at 1920 x 1080): big numbers, card titles, values, small caps labels, body text.
const FS_BIG := 44
const FS_TITLE := 30
const FS_VALUE := 24
const FS_LABEL := 17
const FS_BODY := 20

var f_light: Font
var f_reg: Font
var f_med: Font
var f_semi: Font
var f_bold: Font
var f_cond: Font        # condensed bold: big numbers and titles
var f_cond_semi: Font   # condensed semibold: small caps-style labels

var root: Control
var dip: ColorRect
var _dip_tw: Tween
var hole_title: Label
var hole_sub: Label
var shot_label: Label
var score_label: Label
var wind_widget: WindWidget
var club_name: Label
var club_sub: Label
var lie_label: Label
var spin_label: Label
var meter: SwingMeter
var minimap: Minimap
var pin_label: Label
var toast_box: VBoxContainer
var toast_title: Label
var toast_sub: Label
var toast_t := 0.0
var hint_label: Label
var replay_badge: Label
var book_panel: PanelContainer
var book_grid: GridContainer
var book_sub: Label
var mulligan_btn: Button
var settings_box: VBoxContainer          # round 51: the pause menu's Settings page
var volume_btns := {}                    # key -> VolumeButton
var settings_open := false
var rumble_btn: Button
var rides_btn: Button     # round 67
var highlights_btn: Button     # round 89
var putt_aids_btn: Button      # round 94
var unplayable_btn: Button
var prac_spot_btn: Button
var prac_hole_btn: Button
var loading: ColorRect
var loading_title: Label
var loading_sub: Label
var loading_info: Label
var loading_tip: Label        # round 60: a tip at the foot of the loading screen
var _tip_k := -1

## Round 60: one at a time on the loading screen, in turn.
const TIPS := [
	"Hold V for the yardage book: every club's carry from this lie, in today's wind.",
	"Press C twice for a low look at how the ball is sitting.",
	"F switches to a low punch, or to a high, soft flop with the wedges.",
	"Stuck behind a tree or in a bush? U takes an unplayable drop for one stroke.",
	"The flag on the power bar marks the power that reaches the pin, wind included.",
	"Missed your power? Wait: the marker comes round again.",
	"From the rough a flier lie has little spin: it flies further and runs out.",
	"The wind shifts a little between shots, so check the dial before each one.",
	"Hold Space while the ball flies to speed it up.",
	"R plays your last shot back as a replay, even after you hole out.",
	"Inside 2 feet in free play, G taps the putt in for one stroke.",
	"Pause and pick Photo mode to freeze the moment and fly the camera round.",
	"On a slope the ball goes left when it's above your feet, right when it's below.",
	"T turns the caddie's tips on and off in free play.",
	"The Challenges page has Closest to the pin and Long drive, with your best saved.",
	"Tab shows the scorecard, with your putts on every hole.",
	"The Records page on the start menu keeps all your bests in one place.",
	"Settings, in the pause menu or on the start menu, sets each sound's volume.",
	"In match play your rival gives you any putt inside 3 feet.",
	"With the putter out, the club card reads the putt: uphill or downhill, how long it plays and how much it breaks.",
	"A shaped shot with a long club is harder to control: mistime a driver fade and it really slices.",
	"Some balls in the rough sit up nicely; now and then one on the fairway finishes in an old divot.",
	"Settings has Putting aids: the full read, the grid and read without the line, or nothing at all.",
]
var help_panel: PanelContainer
var score_panel: PanelContainer
var score_view: ScorecardView
var score_title: Label
var pause_panel: Control
var pause_box: VBoxContainer
var end_panel: Control
var end_title: Label
var end_sub: Label
var end_card: ScorecardView
var end_buttons: HBoxContainer
var end_stats: RoundStatsView
var end_stats_panel: PanelContainer
var play_ui: Control
var intro_card: HoleIntroCard
var shot_strip: ShotStrip
var flight_trace: FlightTrace     # round 89: live ball speed, height and carry in the air
var replay_caption: Label         # round 89: what a highlight replay is showing


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Barlow (SIL Open Font License, see fonts/OFL.txt): a clean grotesque
	# with a condensed cut that suits scoreboard-style numbers.
	f_light = load("res://fonts/Barlow-Regular.ttf")
	f_reg = load("res://fonts/Barlow-Regular.ttf")
	f_med = load("res://fonts/Barlow-Medium.ttf")
	f_semi = load("res://fonts/Barlow-SemiBold.ttf")
	f_bold = load("res://fonts/Barlow-Bold.ttf")
	f_cond = load("res://fonts/BarlowCondensed-Bold.ttf")
	f_cond_semi = load("res://fonts/BarlowCondensed-SemiBold.ttf")
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# Round 11: a soft dip to dark between shots, under the panels, so the
	# camera can cut to the next shot instead of whipping round to it.
	dip = ColorRect.new()
	dip.color = Color(0.02, 0.025, 0.03, 1.0)
	dip.set_anchors_preset(Control.PRESET_FULL_RECT)
	dip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dip.modulate.a = 0.0
	dip.visible = false
	root.add_child(dip)
	play_ui = Control.new()
	play_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	play_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(play_ui)
	_build_hole_card()
	_build_wind()
	_build_club_card()
	_build_meter()
	_build_minimap()
	_build_pin_label()
	_build_toast()
	_build_hint()
	_build_shot_strip()
	_build_flight_trace()
	_build_intro_card()
	_build_help()
	_build_book()
	_build_scorecard()
	_build_pause()
	_build_end()
	_build_loading()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func label(text: String, font: Font, size: int, col := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Text that sits straight on the 3D view gets a soft dark outline so it
## stays readable over bright sky or grass.
func outlined(l: Label, size := 6) -> Label:
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("outline_size", size)
	return l


## A dark card. With stripe on, a thin gold bar runs down its left edge.
func panel(col := PANEL, _radius := RADIUS, pad := 18, stripe := false) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := card_style(col, stripe)
	sb.content_margin_left = pad + (4 if stripe else 0)
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.65
	sb.content_margin_bottom = pad * 0.65
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Round 86: the one card style. Square-ish corners, a soft drop shadow
## and a faint light edge along the top, like a broadcast graphic.
static func card_style(col := PANEL, stripe := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(RADIUS)
	sb.border_width_top = 1
	sb.border_color = Color(1, 1, 1, 0.07 * col.a)
	if stripe:
		sb.border_width_top = 0
		sb.border_width_left = 4
		sb.border_color = ACCENT
	sb.shadow_color = Color(0, 0, 0, 0.28 * col.a)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	return sb


## Round 86: a pill (fully rounded) behind a short label.
static func pill_style(col: Color, border := Color(0, 0, 0, 0), pad_x := 12.0, pad_y := 3.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(64)
	if border.a > 0.0:
		sb.set_border_width_all(1)
		sb.border_color = border
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Round 86: overlays settle in (a short fade up from just under full
## size) and fade out, instead of popping on and off.
var _fades := {}
func fade_panel(c: Control, on: bool, t_in := 0.18, t_out := 0.14, zoom := true) -> void:
	var tw: Tween = _fades.get(c)
	if tw and tw.is_valid():
		tw.kill()
	if on:
		if not c.visible or c.modulate.a < 0.01:
			c.modulate.a = 0.0
			c.scale = Vector2(0.97, 0.97) if zoom else Vector2.ONE
		c.visible = true
		c.pivot_offset = c.size * 0.5
		tw = create_tween().set_parallel(true)
		tw.tween_property(c, "modulate:a", 1.0, t_in).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "scale", Vector2.ONE, t_in).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		if not c.visible:
			return
		if t_out <= 0.0:
			c.visible = false
			c.modulate.a = 1.0
			c.scale = Vector2.ONE
			_fades.erase(c)
			return
		tw = create_tween()
		tw.tween_property(c, "modulate:a", 0.0, t_out).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.tween_callback(func():
			c.visible = false
			c.modulate.a = 1.0
			c.scale = Vector2.ONE)
	_fades[c] = tw


func button(text: String, id: String, parent: Control, primary := false) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	_style_button(b, primary)
	b.pressed.connect(func(): menu_action.emit(id))
	parent.add_child(b)
	return b


func _style_button(b: Button, primary: bool) -> void:
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(320, 56)
	b.add_theme_font_override("font", f_cond_semi)
	b.add_theme_font_size_override("font_size", 25)
	# Round 86: dark slate buttons with a hairline edge (they read over
	# bright scenery), gold for the main one.
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(PANEL, 0.78) if not primary else ACCENT
	normal.set_corner_radius_all(RADIUS)
	if not primary:
		normal.set_border_width_all(1)
		normal.border_color = Color(1, 1, 1, 0.1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.16, 0.18, 0.19, 0.92) if not primary else ACCENT.lightened(0.15)
	var focus := hover.duplicate() as StyleBoxFlat
	focus.border_color = ACCENT if not primary else Color(1, 1, 1, 0.95)
	focus.set_border_width_all(2)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", focus)
	var tc := TEXT if not primary else INK
	b.add_theme_color_override("font_color", tc)
	b.add_theme_color_override("font_hover_color", tc)
	b.add_theme_color_override("font_focus_color", tc)
	b.add_theme_color_override("font_pressed_color", tc)


# ---------------------------------------------------------------------------
# Building
# ---------------------------------------------------------------------------

## Round 86: the hole "bug" in the top-left corner, in the same language as
## the hole intro card: a gold block with the hole number, then par and
## yards over a hairline, then the shot and the score.
var hole_card: PanelContainer
var club_card: PanelContainer
var hole_tag: Label


func _build_hole_card() -> void:
	hole_card = panel(PANEL, RADIUS, 0)
	var sb := hole_card.get_theme_stylebox("panel") as StyleBoxFlat
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	hole_card.position = Vector2(EDGE, EDGE)
	play_ui.add_child(hole_card)
	add_focus_item("info", hole_card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	hole_card.add_child(h)
	# Gold number block.
	var block := PanelContainer.new()
	var gb := StyleBoxFlat.new()
	gb.bg_color = ACCENT
	gb.corner_radius_top_left = RADIUS
	gb.corner_radius_bottom_left = RADIUS
	gb.content_margin_left = 14
	gb.content_margin_right = 14
	gb.content_margin_top = 8
	gb.content_margin_bottom = 6
	block.add_theme_stylebox_override("panel", gb)
	block.custom_minimum_size = Vector2(92, 0)
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(block)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", -8)
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	block.add_child(bv)
	hole_tag = label("HOLE", f_cond_semi, FS_LABEL, INK)
	hole_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(hole_tag)
	hole_title = label("1", f_cond, 54, INK)
	hole_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(hole_title)
	# Par and yards, then shot and score.
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 10)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	m.add_child(v)
	hole_sub = label("PAR 4  ·  412 YDS", f_cond, 28)
	v.add_child(hole_sub)
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 10)
	sep.add_theme_stylebox_override("separator", _line_style())
	v.add_child(sep)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 22)
	v.add_child(sh)
	shot_label = label("SHOT 1", f_cond_semi, FS_VALUE, DIM)
	sh.add_child(shot_label)
	score_label = label("TOTAL E", f_cond_semi, FS_VALUE, ACCENT)
	sh.add_child(score_label)


func _line_style() -> StyleBoxLine:
	var s := StyleBoxLine.new()
	s.color = HAIRLINE
	s.thickness = 1
	return s


func _build_wind() -> void:
	var p := panel(PANEL, RADIUS, 14)
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.offset_left = -EDGE - 164
	p.offset_right = -EDGE
	p.offset_top = EDGE
	play_ui.add_child(p)
	add_focus_item("info", p)
	wind_widget = WindWidget.new()
	wind_widget.hud = self
	wind_widget.custom_minimum_size = Vector2(136, 146)
	p.add_child(wind_widget)


func _build_club_card() -> void:
	var p := panel(PANEL, RADIUS, 20, true)
	club_card = p
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_left = EDGE
	p.offset_bottom = -EDGE
	p.custom_minimum_size = Vector2(270, 0)
	play_ui.add_child(p)
	add_focus_item("club", p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	club_name = label("7 IRON", f_cond, FS_BIG)
	v.add_child(club_name)
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 8)
	sep.add_theme_stylebox_override("separator", _line_style())
	v.add_child(sep)
	club_sub = label("CARRY 165 YDS", f_cond_semi, FS_VALUE)
	v.add_child(club_sub)
	lie_label = label("FAIRWAY  100%", f_cond_semi, FS_BODY, DIM)
	v.add_child(lie_label)
	spin_label = label("", f_cond_semi, FS_BODY, ACCENT)
	v.add_child(spin_label)


func _build_meter() -> void:
	# The vertical swing meter sits just right of the middle of the screen.
	# The golfer stands left of centre and the fairway runs up the middle, so
	# your eyes stay on the shot while you watch the bar.
	meter = SwingMeter.new()
	meter.hud = self
	meter.anchor_top = 0.5
	meter.anchor_bottom = 0.5
	meter.anchor_left = 0.6
	meter.anchor_right = 0.6
	# Round 8: smaller (about three quarters size) and see-through, so it
	# sits quietly beside the shot instead of in front of it.
	meter.offset_left = 0
	meter.offset_right = 210
	meter.offset_top = -257   # keeps the scaled bar where the full-size one was centred
	meter.offset_bottom = 303
	meter.scale = Vector2(METER_SCALE, METER_SCALE)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_ui.add_child(meter)
	add_focus_item("meter", meter)


func _build_minimap() -> void:
	var p := panel(PANEL, RADIUS, 10)
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = -EDGE - 184
	p.offset_right = -EDGE
	p.offset_top = -EDGE - 324
	p.offset_bottom = -EDGE
	play_ui.add_child(p)
	add_focus_item("info", p)
	minimap = Minimap.new()
	minimap.hud = self
	minimap.custom_minimum_size = Vector2(164, 304)
	p.add_child(minimap)


func _build_pin_label() -> void:
	# Round 86: a small dark tag with a gold edge instead of bare outlined
	# text, so the distance reads over sky, trees or the meter.
	pin_label = label("", f_cond_semi, FS_VALUE)
	pin_label.add_theme_stylebox_override("normal", pill_style(Color(PANEL, 0.82), Color(ACCENT, 0.7), 12.0, 1.0))
	pin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pin_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	play_ui.add_child(pin_label)
	add_focus_item("pin", pin_label)


var toast_rule: ColorRect
var toast_age := 0.0
const TOAST_IN := 0.24
const TOAST_OUT := 0.45


func _build_toast() -> void:
	toast_box = VBoxContainer.new()
	toast_box.anchor_left = 0.5
	toast_box.anchor_right = 0.5
	toast_box.offset_left = -480
	toast_box.offset_right = 480
	toast_box.offset_top = TOAST_Y
	toast_box.alignment = BoxContainer.ALIGNMENT_CENTER
	toast_box.add_theme_constant_override("separation", 6)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_box)
	# Round 86: a soft shadow instead of a heavy outline, a short rule in the
	# toast's colour between the lines, and a rise-and-fade in and out.
	toast_title = _shadowed(label("", f_cond, 64))
	toast_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_box.add_child(toast_title)
	toast_rule = ColorRect.new()
	toast_rule.custom_minimum_size = Vector2(96, 3)
	toast_rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	toast_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_child(toast_rule)
	toast_sub = _shadowed(label("", f_cond_semi, 28, TEXT))
	toast_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_box.add_child(toast_sub)
	toast_box.modulate.a = 0.0

const TOAST_Y := 150.0


## Text straight on the 3D view: a thin dark edge and a soft drop shadow.
func _shadowed(l: Label) -> Label:
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.32))
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.42))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.add_theme_constant_override("shadow_outline_size", 10)
	return l


## Round 21: the caddie's line in free play. The championship has its own
## (broadcast_hud.gd); this is the same card, built only for free play.
var caddie_panel: PanelContainer
var caddie_label: Label


func build_caddie_note() -> void:
	if caddie_panel:
		return
	caddie_panel = panel(PANEL_SOFT, RADIUS, 14)
	caddie_panel.anchor_top = 1.0
	caddie_panel.anchor_bottom = 1.0
	caddie_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	caddie_panel.offset_left = 40
	caddie_panel.offset_right = 40 + 560
	caddie_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_ui.add_child(caddie_panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	caddie_panel.add_child(h)
	var tag := label("CADDY", f_cond, 22, ACCENT)
	tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(tag)
	caddie_label = label("", f_med, 20, TEXT)
	caddie_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caddie_label.custom_minimum_size = Vector2(470, 0)
	h.add_child(caddie_label)
	caddie_panel.visible = false
	add_focus_item("info", caddie_panel)


func set_caddie_note(text: String) -> void:
	if caddie_panel == null:
		return
	var changed := text != caddie_label.text or not caddie_panel.visible
	caddie_label.text = text
	caddie_panel.visible = text != ""
	if caddie_panel.visible:
		_place_caddie_note()
		if changed:
			_fade_in_parts(caddie_panel)


## Round 86: fades a card in without touching its own modulate (the focus
## fades own that): the card's box and its contents fade up together.
func _fade_in_parts(p: Control, t := 0.25) -> void:
	var tw: Tween = _fades.get(p)
	if tw and tw.is_valid():
		tw.kill()
	var kid := p.get_child(0) as CanvasItem
	p.self_modulate.a = 0.0
	kid.modulate.a = 0.0
	tw = create_tween().set_parallel(true)
	tw.tween_property(p, "self_modulate:a", 1.0, t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(kid, "modulate:a", 1.0, t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fades[p] = tw


## Sits just above the club card (its height depends on the font).
func _place_caddie_note() -> void:
	if club_card == null:
		return
	caddie_panel.offset_bottom = -(get_viewport().get_visible_rect().size.y - club_card.get_global_rect().position.y) - 12.0
	caddie_panel.offset_top = caddie_panel.offset_bottom - caddie_panel.get_combined_minimum_size().y


## Round 86: the hint line is a slim bar at the foot of the screen. The
## first part (what to do now) is bright; the rest (the other keys) is
## smaller and dimmer, so the eye finds the action first.
var hint_bar: PanelContainer
var hint_more: Label
const HINT_SEP := "   ·   "


func _build_hint() -> void:
	hint_bar = PanelContainer.new()
	var sb := pill_style(Color(PANEL, 0.62), Color(0, 0, 0, 0), 22.0, 5.0)
	hint_bar.add_theme_stylebox_override("panel", sb)
	hint_bar.anchor_left = 0.5
	hint_bar.anchor_right = 0.5
	hint_bar.anchor_top = 1.0
	hint_bar.anchor_bottom = 1.0
	hint_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_bar.offset_bottom = -12
	hint_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_bar.visible = false
	play_ui.add_child(hint_bar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	hint_bar.add_child(h)
	hint_label = label("", f_semi, FS_BODY, TEXT)
	hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(hint_label)
	hint_more = label("", f_med, 18, DIM)
	hint_more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(hint_more)
	# Round 26: a broadcast-style tag while a shot replays (round 86: a red
	# tab with white letters, like a live/replay bug).
	replay_badge = label("REPLAY", f_cond, 26, Color(1, 1, 1))
	var rb := StyleBoxFlat.new()
	rb.bg_color = Color(0.82, 0.2, 0.18, 0.95)
	rb.set_corner_radius_all(RADIUS)
	rb.content_margin_left = 16
	rb.content_margin_right = 16
	rb.content_margin_top = 2
	rb.content_margin_bottom = 2
	rb.shadow_color = Color(0, 0, 0, 0.3)
	rb.shadow_size = 8
	replay_badge.add_theme_stylebox_override("normal", rb)
	replay_badge.anchor_left = 0.5
	replay_badge.anchor_right = 0.5
	replay_badge.grow_horizontal = Control.GROW_DIRECTION_BOTH
	replay_badge.offset_top = EDGE
	replay_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	replay_badge.visible = false
	play_ui.add_child(replay_badge)
	# Round 89: under the tab, what a highlight is ("8 FT FROM 164 YDS").
	replay_caption = label("", f_cond_semi, 24, TEXT)
	replay_caption.add_theme_stylebox_override("normal", pill_style(Color(PANEL, 0.82), Color(0, 0, 0, 0), 16.0, 3.0))
	replay_caption.anchor_left = 0.5
	replay_caption.anchor_right = 0.5
	replay_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	replay_caption.offset_top = EDGE + 46
	replay_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	replay_caption.visible = false
	play_ui.add_child(replay_caption)


func show_replay(on: bool, caption := "") -> void:
	if replay_badge:
		replay_badge.visible = on
		replay_badge.modulate.a = 1.0
	if replay_caption:
		replay_caption.text = caption.to_upper()
		replay_caption.visible = on and caption != ""


## Round 31: the yardage book. While V is held during aim, a card lists
## each club's full-swing carry from the current lie in the current wind,
## how far that is past (+) or short of (-) the pin, and the club in hand.
func _build_book() -> void:
	book_panel = panel(PANEL_DEEP, RADIUS, 22, true)
	# In the middle of the screen: it only shows while V is held.
	book_panel.anchor_left = 0.5
	book_panel.anchor_right = 0.5
	book_panel.anchor_top = 0.5
	book_panel.anchor_bottom = 0.5
	book_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	book_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	book_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_ui.add_child(book_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	book_panel.add_child(v)
	v.add_child(label("YARDAGE BOOK", f_cond, 28, ACCENT))
	book_sub = label("", f_cond_semi, 18, DIM)
	v.add_child(book_sub)
	book_grid = GridContainer.new()
	book_grid.columns = 3
	book_grid.add_theme_constant_override("h_separation", 26)
	book_grid.add_theme_constant_override("v_separation", 2)
	v.add_child(book_grid)
	book_panel.visible = false


## rows: [[club name, carry yds, carry minus the pin yds, in hand]]; sub:
## the line under the title.
func show_book(on: bool, rows: Array = [], sub := "") -> void:
	if not on:
		fade_panel(book_panel, false, 0.0, 0.1)
		return
	fade_panel(book_panel, true, 0.14)
	for c in book_grid.get_children():
		c.queue_free()
	book_sub.text = sub
	for h in ["CLUB", "CARRY", "VS PIN"]:
		book_grid.add_child(label(h, f_cond_semi, 16, DIM))
	for r in rows:
		var col := ACCENT if bool(r[3]) else TEXT
		book_grid.add_child(label(String(r[0]).to_upper(), f_cond, 21, col))
		book_grid.add_child(label("%d" % int(r[1]), f_cond, 21, col))
		var dv := int(r[2])
		book_grid.add_child(label(("+%d" % dv) if dv > 0 else str(dv), f_cond_semi, 21, col if bool(r[3]) else DIM))
	# Centre it on its new size once the rows have been laid out.
	await get_tree().process_frame
	if book_panel.visible:
		var sz := book_panel.get_combined_minimum_size()
		book_panel.offset_left = -sz.x * 0.5
		book_panel.offset_right = sz.x * 0.5
		book_panel.offset_top = -sz.y * 0.5
		book_panel.offset_bottom = sz.y * 0.5


func _build_help() -> void:
	help_panel = panel(PANEL_DEEP, RADIUS, 34, true)
	help_panel.anchor_left = 0.5
	help_panel.anchor_right = 0.5
	help_panel.anchor_top = 0.5
	help_panel.anchor_bottom = 0.5
	help_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	help_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(help_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	help_panel.add_child(v)
	v.add_child(label("CONTROLS", f_cond, 40, ACCENT))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 34)
	grid.add_theme_constant_override("v_separation", 9)
	v.add_child(grid)
	grid.add_child(label("", f_cond_semi, 21, DIM))
	grid.add_child(label("KEYBOARD / MOUSE", f_cond_semi, 21, DIM))
	grid.add_child(label("GAMEPAD", f_cond_semi, 21, DIM))
	var rows := [
		["Swing", "Click (Space or left mouse) to start, click to set power, click when the marker hits the line", "A, A, A"],
		["Aim", "A / D or arrow keys, or drag with right mouse", "Left stick / D-pad"],
		["Club", "Q / E or mouse wheel", "LB / RB"],
		["Spin", "W / S  (top spin, back spin)", "D-pad up / down"],
		["Shape", "Z draw / X fade  (press again for straight)", "LT / RT"],
		["Shot type", "F  (normal, low punch, or a high flop with the wedges)", "Right stick up"],
		["Landing view", "C (press again for a close look at the ball)", "Y"],
		["Caddie tips", "T  (free play)", "Right stick click"],
		["Mulligan", "M  (free play: take the last shot again)", "Pause menu"],
		["Replay", "R  (the last shot, also after holing out)", "B"],
		["Gimme", "G  (free play: tap in a putt inside 2 feet for one stroke)", "Left stick click"],
		["Yardage book", "Hold V  (every club's carry from this lie, in this wind)", "Hold right stick down"],
		["Unplayable", "U  (one-stroke drop, no nearer the hole)", "Pause menu"],
		["Pick up", "K  (Stableford, once a hole can't score)", ""],
		["Scorecard", "Tab", "Back / View"],
		["Speed up ball", "Hold Space while it flies", "Hold A"],
		["Pause", "Esc", "Start / Menu"],
		["Controls", "H", "X"],
		["Fullscreen", "F11", ""],
	]
	for r in rows:
		grid.add_child(label(String(r[0]).to_upper(), f_cond_semi, 22))
		var k := label(r[1], f_reg, 20, TEXT)
		k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		k.custom_minimum_size = Vector2(520, 0)
		grid.add_child(k)
		grid.add_child(label(r[2], f_reg, 20, DIM))
	var tip := label("Tip: the flag on the power bar shows the power that reaches the pin, allowing for the wind, and the aim arc shows where it lands in today's wind. If you miss your power, wait: the marker comes round again. From the rough a flier lie flies further and runs; a ball buried in a bunker comes out short. On a slope the ball flies higher uphill, lower downhill, left when it's above your feet and right when it's below them. A draw or fade with a long club is harder to time, and curves more if you miss. A ball sitting up in the rough plays almost like the fairway; one in a divot comes out lower with less spin. With the putter the club card reads the putt (uphill or downhill, how long it plays, how much it breaks); the putt line shows most of the roll on Easy, two thirds on Standard and less on Tour. Settings > Putting aids turns the grid, read and line down or off.", f_reg, 19, DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(900, 0)
	v.add_child(tip)
	help_panel.visible = false


func _build_scorecard() -> void:
	score_panel = panel(PANEL_DEEP, RADIUS, 30, true)
	score_panel.anchor_left = 0.5
	score_panel.anchor_right = 0.5
	score_panel.anchor_top = 0.5
	score_panel.anchor_bottom = 0.5
	score_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	score_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(score_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	score_panel.add_child(v)
	score_title = label("SCORECARD", f_cond, 40, ACCENT)
	v.add_child(score_title)
	score_view = ScorecardView.new()
	score_view.hud = self
	v.add_child(score_view)
	score_panel.visible = false


func _build_pause() -> void:
	pause_panel = ColorRect.new()
	(pause_panel as ColorRect).color = Color(0.02, 0.03, 0.03, 0.6)
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(pause_panel)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.add_child(c)
	pause_box = VBoxContainer.new()
	pause_box.add_theme_constant_override("separation", 12)
	c.add_child(pause_box)
	settings_box = VBoxContainer.new()
	settings_box.add_theme_constant_override("separation", 12)
	settings_box.visible = false
	c.add_child(settings_box)
	var t := label("PAUSED", f_cond, 64)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_box.add_child(t)
	pause_box.add_child(_rule())
	button("Resume", "resume", pause_box, true)
	button("Restart hole", "restart_hole", pause_box)
	button("Restart round", "restart_round", pause_box)
	button("Controls", "controls", pause_box)
	button("Photo mode", "photo", pause_box)      # round 59
	mulligan_btn = button("Mulligan", "mulligan", pause_box)   # round 24: free play only
	unplayable_btn = button("Unplayable lie", "unplayable", pause_box)   # round 39
	prac_spot_btn = button("Next practice spot", "prac_spot", pause_box)   # round 43: practice only
	prac_hole_btn = button("Next hole", "prac_hole", pause_box)
	prac_spot_btn.visible = false
	prac_hole_btn.visible = false
	button("Settings", "settings", pause_box)     # round 51: sound and rumble
	button("Main menu", "menu", pause_box)
	button("Quit game", "quit", pause_box)
	var st := label("SETTINGS", f_cond, 64)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_box.add_child(st)
	settings_box.add_child(_rule())
	for i in Sfx.VOLUME_KEYS.size():
		var vb := VolumeButton.new()
		vb.hud = self
		vb.key = Sfx.VOLUME_KEYS[i]
		vb.caption = Sfx.VOLUME_NAMES[i]
		_style_button(vb, false)
		vb.custom_minimum_size = Vector2(420, 56)
		settings_box.add_child(vb)
		volume_btns[vb.key] = vb
		set_volume_label(vb.key, Sfx.load_volume(vb.key))
	rumble_btn = button("Rumble: on", "rumble", settings_box)     # round 38: controller rumble
	rumble_btn.custom_minimum_size = Vector2(420, 56)
	rides_btn = button("Cart rides: on", "rides", settings_box)     # round 67: ride the cart between shots
	rides_btn.custom_minimum_size = Vector2(420, 56)
	highlights_btn = button("Replays: big shots", "highlights", settings_box)     # round 89: automatic highlight replays
	highlights_btn.custom_minimum_size = Vector2(420, 56)
	putt_aids_btn = button("Putting aids: full", "putt_aids", settings_box)     # round 94: grid, read and putt line
	putt_aids_btn.custom_minimum_size = Vector2(420, 56)
	var hint := label("Left and right change a level  ·  click raises it, right-click lowers it", f_cond_semi, 18, DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_box.add_child(hint)
	button("Back", "settings_back", settings_box, true)
	pause_panel.visible = false


## Round 86: a short gold rule under a page title (keeps the old 10 px gap).
func _rule() -> Control:
	var r := ColorRect.new()
	r.color = ACCENT
	r.custom_minimum_size = Vector2(72, 3)
	r.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 0)
	m.add_theme_constant_override("margin_bottom", 7)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(r)
	return m


func set_volume_label(key: String, v: int) -> void:
	var b: Button = volume_btns.get(key)
	if b:
		b.text = "%s     <  %d%%  >" % [String(b.get("caption")).to_upper(), v * 10]


func show_settings(on: bool, from_menu := false) -> void:
	settings_open = on
	settings_box.visible = on
	pause_box.visible = not on and not from_menu
	if from_menu:
		# Round 54: the start menu opens the same page on its own.
		pause_panel.visible = on
		layer = 20 if on else 5      # above the start menu's own layer (10)
		(pause_panel as ColorRect).color.a = 0.88 if on else 0.6   # the menu's rows don't show through
		if on:
			set_rumble_label(Game.load_rumble())
			set_rides_label(Game.load_rides())
			set_highlights_label(Game.load_highlights())
			set_putt_aids_label(Game.load_putt_aids())
	if on:
		(volume_btns["master"] as Button).grab_focus()
	elif not from_menu:
		(pause_box.get_child(pause_box.get_child_count() - 3) as Button).grab_focus()


## Round 51: a volume level as a button: left and right (keys, pad or
## stick) step it, a click raises it and a right-click lowers it.
class VolumeButton extends Button:
	var hud: Hud
	var key := ""
	var caption := ""

	func _ready() -> void:
		focus_mode = Control.FOCUS_ALL
		button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		pressed.connect(func(): hud.menu_action.emit("vol:%s:%d" % [key, -1 if _right else 1]))

	var _right := false

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_right = (e as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT
		elif e is InputEventKey or e is InputEventJoypadButton:
			_right = false
		if e.is_action_pressed("ui_left", true):
			hud.menu_action.emit("vol:%s:-1" % key)
			accept_event()
		elif e.is_action_pressed("ui_right", true):
			hud.menu_action.emit("vol:%s:1" % key)
			accept_event()


## Round 43: the pause menu in practice: spot and hole buttons instead of
## the round's restart, mulligan and unplayable.
func set_practice(on: bool) -> void:
	prac_spot_btn.visible = on
	prac_hole_btn.visible = on
	mulligan_btn.visible = not on
	unplayable_btn.visible = not on
	(pause_box.get_child(4) as Button).visible = not on      # Restart round
	(pause_box.get_child(3) as Button).text = "RESTART SPOT" if on else "RESTART HOLE"


func set_rides_label(on: bool) -> void:
	if rides_btn:
		rides_btn.text = "CART RIDES: ON" if on else "CART RIDES: OFF"


func set_highlights_label(v: int) -> void:
	if highlights_btn:
		highlights_btn.text = "REPLAYS: " + String(Game.HIGHLIGHT_NAMES[clampi(v, 0, Game.HIGHLIGHT_NAMES.size() - 1)]).to_upper()


func set_putt_aids_label(v: int) -> void:
	if putt_aids_btn:
		putt_aids_btn.text = "PUTTING AIDS: " + String(Game.PUTT_AID_NAMES[clampi(v, 0, Game.PUTT_AID_NAMES.size() - 1)]).to_upper()


func set_rumble_label(on: bool) -> void:
	if rumble_btn:
		rumble_btn.text = "RUMBLE: ON" if on else "RUMBLE: OFF"


func _build_end() -> void:
	end_panel = ColorRect.new()
	(end_panel as ColorRect).color = Color(0.02, 0.03, 0.03, 0.72)
	end_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(end_panel)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_panel.add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	c.add_child(v)
	end_title = label("ROUND COMPLETE", f_cond, 72)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(end_title)
	end_sub = label("", f_cond_semi, 28, DIM)
	end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(end_sub)
	var p := panel(PANEL_DEEP, RADIUS, 26, true)
	v.add_child(p)
	end_card = ScorecardView.new()
	end_card.hud = self
	p.add_child(end_card)
	end_stats_panel = panel(PANEL_DEEP, RADIUS, 22, true)
	v.add_child(end_stats_panel)
	end_stats = RoundStatsView.new()
	end_stats.hud = self
	end_stats_panel.add_child(end_stats)
	end_stats_panel.visible = false
	end_buttons = HBoxContainer.new()
	end_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	end_buttons.add_theme_constant_override("separation", 16)
	v.add_child(end_buttons)
	button("Play again", "restart_round", end_buttons, true)
	button("Main menu", "menu", end_buttons)
	end_panel.visible = false


func _build_loading() -> void:
	loading = ColorRect.new()
	loading.color = Color(0.035, 0.045, 0.05, 1.0)
	loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(loading)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 8)
	loading.add_child(v)
	loading_sub = label("", f_cond_semi, 24, ACCENT)
	loading_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(loading_sub)
	loading_title = label("", f_cond, 84)
	loading_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(loading_title)
	v.add_child(_rule())
	loading_info = label("", f_cond_semi, 26, DIM)
	loading_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(loading_info)
	loading_tip = label("", f_reg, 22, DIM)
	loading_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_tip.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	loading_tip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	loading_tip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	loading_tip.position.y -= 70
	loading.add_child(loading_tip)
	loading.visible = false


# ---------------------------------------------------------------------------
# Updating
# ---------------------------------------------------------------------------

func set_hole(hole_no: int, par: int, yards: int) -> void:
	hole_title.text = str(hole_no)
	hole_sub.text = "PAR %d  ·  %d YDS" % [par, yards]


func set_shot(n: int, to_par_total: int, played: int) -> void:
	shot_label.text = "SHOT %d" % n
	if played == 0:
		score_label.text = "TOTAL E"
	else:
		score_label.text = "TOTAL " + to_par_text(to_par_total)


static func to_par_text(v: int) -> String:
	if v == 0:
		return "E"
	return ("+%d" % v) if v > 0 else str(v)


func set_club(club: Dictionary, carry_yds: int, lie: int, lie_pct: int, spin_mode: int, putt_range_ft := 0, shape_mode := 0, slope_text := "", shot_type_name := "") -> void:
	club_name.text = String(club["name"]).to_upper()
	if club["kind"] == "putter":
		club_sub.text = "UP TO %d FT" % putt_range_ft
		spin_label.text = ""
	else:
		club_sub.text = "CARRY %d YDS" % carry_yds
		# Round 18: the shot shape shows next to the spin.
		var bits: Array = []
		if shot_type_name != "":
			bits.append(shot_type_name)     # round 41
		var sp: String = ["TOP SPIN", "", "BACK SPIN"][spin_mode + 1]
		if sp != "":
			bits.append(sp)
		if shape_mode != 0:
			bits.append("DRAW" if shape_mode < 0 else "FADE")
		spin_label.text = " · ".join(bits)
	var lname: String = HoleLayout.SURF_NAMES[lie]
	lie_label.text = "%s  %d%%" % [lname.to_upper(), lie_pct]
	# Round 18: a sloping lie is named under the lie.
	if slope_text != "":
		lie_label.text += "\n" + slope_text
	var warm := lie_pct < 95 or slope_text != ""
	lie_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.5) if warm else DIM)


func set_pin_label(screen: Vector2, on: bool, text: String) -> void:
	pin_label.visible = on and _focus_a["pin"] > 0.01
	if on:
		text = text.to_upper()
		if pin_label.text != text:
			pin_label.text = text
			pin_label.reset_size()
		var w := pin_label.size.x
		var pos := screen - Vector2(w * 0.5, 60)
		# Round 86: never under the swing meter's card; slide it off to the
		# side the flag is on.
		if meter.modulate.a > 0.05:
			var mp := meter.global_position
			var mr := Rect2(mp, Vector2(136.0, meter.size.y) * METER_SCALE)
			var tr := Rect2(pos, pin_label.size)
			if mr.intersects(tr):
				pos.x = mr.position.x - w - 10.0 if screen.x < mr.get_center().x else mr.end.x + 10.0
		pin_label.position = pos.round()


func toast(title: String, sub := "", col := TEXT, dur := 2.6) -> void:
	title = title.to_upper()
	toast_title.text = title
	toast_title.add_theme_color_override("font_color", col)
	# Round 86: long lines step down in size so they stay on one line.
	var fs := 64
	while fs > 40 and f_cond.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > 900.0:
		fs -= 4
	toast_title.add_theme_font_size_override("font_size", fs)
	toast_rule.color = col if col != DIM else Color(TEXT, 0.6)
	toast_rule.visible = sub != ""
	toast_sub.text = sub
	toast_sub.visible = sub != ""
	# A new toast over one already showing swaps in place, without the rise.
	toast_age = TOAST_IN if toast_t > 0.0 and toast_box.modulate.a > 0.5 else 0.0
	toast_t = dur
	_toast_anim()


## Round 89: the toast fades out now (a replay is starting over it).
func clear_toast() -> void:
	toast_t = minf(toast_t, TOAST_OUT)


func hint(text: String) -> void:
	var k := text.find(HINT_SEP)
	if k < 0:
		hint_label.text = text
		hint_more.text = ""
	else:
		hint_label.text = text.substr(0, k)
		hint_more.text = text.substr(k + HINT_SEP.length()).replace(HINT_SEP, "  ·  ")
	hint_more.visible = hint_more.text != ""
	hint_bar.visible = text != ""
	# Shrink the bar back to its text (it only ever grows by itself).
	hint_bar.reset_size()
	hint_bar.offset_left = 0
	hint_bar.offset_right = 0


func show_loading(top: String, title: String, info: String) -> void:
	loading.visible = true
	loading.modulate.a = 1.0
	loading_sub.text = top
	loading_title.text = title.to_upper()      # round 86: titles are in capitals everywhere
	loading_info.text = info
	if _tip_k < 0:
		_tip_k = randi() % TIPS.size()
	else:
		_tip_k = (_tip_k + 1) % TIPS.size()
	loading_tip.text = "TIP   " + TIPS[_tip_k]


## Fades the dark dip to `a` (0 clear, 1 dark) over `t` seconds.
func dip_to(a: float, t: float) -> void:
	if _dip_tw and _dip_tw.is_valid():
		_dip_tw.kill()
	dip.visible = true
	_dip_tw = create_tween()
	_dip_tw.tween_property(dip, "modulate:a", a, t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if a <= 0.0:
		_dip_tw.tween_callback(func(): dip.visible = false)


func hide_loading() -> void:
	var tw := create_tween()
	tw.tween_property(loading, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func(): loading.visible = false)


func show_help(on: bool) -> void:
	fade_panel(help_panel, on)


func show_scorecard(on: bool, data: Dictionary = {}) -> void:
	if on:
		score_title.text = String(data.get("title", "SCORECARD")).to_upper()
		score_view.data = data
		score_view.queue_redraw()
		score_view.update_size()
	fade_panel(score_panel, on)


func show_pause(on: bool) -> void:
	# Round 86: the pause menu fades in; it closes at once (so play resumes
	# with nothing over the view).
	if on and not pause_panel.visible:
		fade_panel(pause_panel, true, 0.16, 0.0, false)
	elif not on:
		fade_panel(pause_panel, false, 0.0, 0.0)
	settings_open = false
	settings_box.visible = false
	pause_box.visible = true
	if on:
		(pause_box.get_child(2) as Button).grab_focus()


func show_end(on: bool, data: Dictionary = {}) -> void:
	if on != end_panel.visible:
		fade_panel(end_panel, on, 0.3, 0.0, false)
	play_ui.visible = not on
	if on:
		var total: int = data.get("total", 0)
		var to_par: int = data.get("to_par", 0)
		end_title.text = "ROUND COMPLETE" if not data.has("challenge_lines") else "CHALLENGE COMPLETE"
		end_sub.text = "%s  ·  %d strokes  ·  %s" % [data.get("title", ""), total, to_par_text(to_par)]
		if data.has("others"):
			end_sub.text = String(data.get("title", ""))     # round 50: each player's total is on the next lines
		if data.has("challenge_lines"):
			end_sub.text = String(data.get("title", "")) + "\n" + "\n".join(data["challenge_lines"])
		# Round 20: new personal records, one to a line.
		var news: Array = data.get("records", [])
		if not news.is_empty():
			end_sub.text += "\n" + "\n".join(news)
		end_card.data = data
		# Round 57: with a putts row, points or more players, and lines about
		# records above it, the card shrinks to keep the buttons on screen.
		end_card.max_h = 516.0 - 38.0 * maxf(0.0, end_sub.text.count("\n") - 1)
		end_card.update_size()
		end_card.queue_redraw()
		(end_card.get_parent() as Control).visible = not data.has("challenge_lines")   # round 53: no card for a challenge
		end_stats.show_stats(data.get("stats", {}))
		end_stats_panel.visible = end_stats.visible
		(end_buttons.get_child(0) as Button).grab_focus()


func show_play(on: bool) -> void:
	play_ui.visible = on


func _build_shot_strip() -> void:
	shot_strip = ShotStrip.new()
	shot_strip.hud = self
	shot_strip.anchor_left = 0.5
	shot_strip.anchor_right = 0.5
	shot_strip.anchor_top = 1.0
	shot_strip.anchor_bottom = 1.0
	shot_strip.offset_left = -480
	shot_strip.offset_right = 480
	shot_strip.offset_top = -196
	shot_strip.offset_bottom = -128
	play_ui.add_child(shot_strip)


## Round 89: the live trace card, bottom left (where the club card sits
## while you aim; that card is faded out while the ball flies).
func _build_flight_trace() -> void:
	flight_trace = FlightTrace.new()
	flight_trace.hud = self
	flight_trace.anchor_top = 1.0
	flight_trace.anchor_bottom = 1.0
	flight_trace.offset_left = EDGE
	flight_trace.offset_right = EDGE + FlightTrace.W
	flight_trace.offset_top = -EDGE - FlightTrace.H
	flight_trace.offset_bottom = -EDGE
	play_ui.add_child(flight_trace)


func _build_intro_card() -> void:
	intro_card = HoleIntroCard.new()
	intro_card.setup(self)
	play_ui.add_child(intro_card)


## The broadcast-style stat line after a shot: a tag ("TEE SHOT") and
## [label, value] pairs (CARRY 268 YDS, BALL SPEED 162 MPH ...).
func show_shot_stats(tag: String, items: Array, dur := 5.0) -> void:
	shot_strip.tag = tag.to_upper()
	shot_strip.items = items
	shot_strip.t = 0.0
	shot_strip.dur = dur
	shot_strip.visible = true
	shot_strip.queue_redraw()


func hide_shot_stats() -> void:
	if shot_strip.visible and shot_strip.t < shot_strip.dur:
		shot_strip.t = maxf(shot_strip.t, shot_strip.dur)


## How much of the HUD shows (round 8). FULL while you line up a shot;
## INTRO while the camera flies over a new hole (only the hole card);
## SWING while you swing (the bar and your club, the rest fades away);
## FLIGHT while the ball is in the air (nothing but the ball).
enum Focus { FULL, INTRO, SWING, FLIGHT, DRIVE }
const METER_SCALE := 0.74
const METER_ALPHA := 0.8
const FOCUS_ALPHA := {
	Focus.FULL: {"info": 1.0, "club": 1.0, "meter": METER_ALPHA, "pin": 1.0},
	Focus.INTRO: {"info": 0.0, "club": 0.0, "meter": 0.0, "pin": 0.0},
	Focus.SWING: {"info": 0.0, "club": 0.85, "meter": METER_ALPHA, "pin": 0.0},
	Focus.FLIGHT: {"info": 0.0, "club": 0.0, "meter": 0.0, "pin": 0.0},
	Focus.DRIVE: {"info": 1.0, "club": 0.0, "meter": 0.0, "pin": 1.0},     # round 66: driving the cart
}
var focus := Focus.FULL
var _focus_items := {"info": [], "club": [], "meter": [], "pin": []}
var _focus_a := {"info": 1.0, "club": 1.0, "meter": METER_ALPHA, "pin": 1.0}
var _focus_delay := 0.0


## Puts a card in one of the focus groups, so it fades with that group.
func add_focus_item(group: String, item: CanvasItem) -> void:
	_focus_items[group].append(item)
	item.modulate.a = _focus_a[group]


## delay: seconds before the fade starts (FLIGHT waits a moment so the
## shot result on the bar can be read).
func set_focus(f: Focus, delay := 0.0, instant := false) -> void:
	focus = f
	_focus_delay = delay
	if instant:
		for g in _focus_a:
			_focus_a[g] = FOCUS_ALPHA[f][g]
		_apply_focus()


func _apply_focus() -> void:
	for g in _focus_items:
		for it in _focus_items[g]:
			if is_instance_valid(it):
				(it as CanvasItem).modulate.a = _focus_a[g]


func _update_focus(dt: float) -> void:
	if _focus_delay > 0.0:
		_focus_delay -= dt
		return
	var target: Dictionary = FOCUS_ALPHA[focus]
	var changed := false
	for g in _focus_a:
		var a: float = _focus_a[g]
		var tg: float = target[g]
		if absf(a - tg) > 0.001:
			# Fade out quickly, fade back in a little slower.
			# Round 9: eased (fast start, soft landing) rather than linear.
			var rate := 9.0 if tg < a else 5.5
			var na := lerpf(a, tg, 1.0 - exp(-rate * dt))
			_focus_a[g] = tg if absf(na - tg) < 0.004 else na
			changed = true
	if changed:
		_apply_focus()


func _process(dt: float) -> void:
	_update_focus(dt)
	if caddie_panel and caddie_panel.visible:
		_place_caddie_note()
	if replay_badge and replay_badge.visible:
		replay_badge.modulate.a = 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.005)
	if toast_t > 0.0:
		toast_t -= dt
		toast_age += dt
		_toast_anim()


## Round 86: the toast rises 16 px as it fades in, holds, then drifts up
## and fades out.
func _toast_anim() -> void:
	var k_in := clampf(toast_age / TOAST_IN, 0.0, 1.0)
	k_in = 1.0 - pow(1.0 - k_in, 3.0)
	var k_out := clampf(toast_t / TOAST_OUT, 0.0, 1.0)
	toast_box.modulate.a = minf(k_in, k_out)
	var dy := (1.0 - k_in) * 16.0 - (1.0 - k_out) * 10.0
	toast_box.offset_top = TOAST_Y + dy
	toast_rule.custom_minimum_size.x = 24.0 + 72.0 * k_in


# ===========================================================================
# Custom-drawn widgets
# ===========================================================================

class ShotStrip extends Control:
	## Stat line after a shot: a gold tag, then label / value pairs. Rises in,
	## holds, then fades.
	var hud: Hud
	var tag := ""
	var items: Array = []
	var t := 0.0
	var dur := 5.0
	const OUT := 0.4
	var _sb: StyleBoxFlat
	var _kb: StyleBoxFlat

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func _process(dt: float) -> void:
		if not visible:
			return
		t += dt
		if t > dur + OUT:
			visible = false
		queue_redraw()

	func _draw() -> void:
		var a_in := clampf(t / 0.35, 0.0, 1.0)
		var a_out := 1.0 - clampf((t - dur) / OUT, 0.0, 1.0)
		var a := minf(a_in, a_out)
		if a <= 0.0:
			return
		var rise := (1.0 - (1.0 - pow(1.0 - a_in, 3.0))) * 18.0
		var fl: Font = hud.f_cond_semi
		var fv: Font = hud.f_cond
		var tw := hud.f_cond.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 34.0
		var widths: Array[float] = []
		var total := tw
		for it in items:
			var w := fl.get_string_size(String(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			w = maxf(w, fv.get_string_size(String(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x)
			widths.append(w + 36.0)
			total += w + 36.0
		total += 8.0
		var h := size.y
		var x0 := (size.x - total) * 0.5
		var y0 := rise
		modulate.a = a
		# Round 86: styles made once, in the HUD's one card look.
		if _sb == null:
			_sb = Hud.card_style(Hud.PANEL)
			_kb = StyleBoxFlat.new()
			_kb.bg_color = ACCENT
			_kb.corner_radius_top_left = Hud.RADIUS
			_kb.corner_radius_bottom_left = Hud.RADIUS
		draw_style_box(_sb, Rect2(x0, y0, total, h))
		draw_style_box(_kb, Rect2(x0, y0, tw, h))
		draw_string(fv, Vector2(x0, y0 + h * 0.5 + 9), tag, HORIZONTAL_ALIGNMENT_CENTER, tw, 24, Hud.INK)
		var x := x0 + tw + 18.0
		for i in items.size():
			var it: Array = items[i]
			if i > 0:
				draw_line(Vector2(x - 18.0, y0 + 14), Vector2(x - 18.0, y0 + h - 14), Color(1, 1, 1, 0.12), 1.0)
			draw_string(fl, Vector2(x, y0 + 24), String(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, DIM)
			var vc: Color = it[2] if it.size() > 2 else TEXT
			draw_string(fv, Vector2(x, y0 + h - 12), String(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, vc)
			x += widths[i]


class WindWidget extends Control:
	var hud: Hud
	var angle := 0.0     # screen angle the wind blows toward (0 = up)
	var mph := 0.0

	func set_wind(a: float, speed: float) -> void:
		angle = a
		mph = speed
		queue_redraw()

	func _draw() -> void:
		# Round 86: a small caps caption over the dial, like the other cards.
		draw_string(hud.f_cond_semi, Vector2(0, 14), "WIND", HORIZONTAL_ALIGNMENT_CENTER, size.x, Hud.FS_LABEL, Hud.DIM)
		var c := Vector2(size.x * 0.5, 66)
		draw_circle(c, 40, Color(1, 1, 1, 0.04))
		draw_arc(c, 40, 0, TAU, 64, Color(1, 1, 1, 0.16), 2.0, true)
		for i in 8:
			var a := TAU * i / 8.0
			var d := Vector2(sin(a), -cos(a))
			draw_line(c + d * 30, c + d * (35 if i % 2 == 0 else 33), Color(1, 1, 1, 0.34 if i % 2 == 0 else 0.2), 2.0, true)
		if mph >= 0.5:
			var d := Vector2(sin(angle), -cos(angle))
			var side := Vector2(-d.y, d.x)
			var tip := c + d * 26
			var tail := c - d * 24
			draw_line(tail, tip - d * 8, Hud.ACCENT, 4.0, true)
			draw_colored_polygon(PackedVector2Array([tip, tip - d * 14 + side * 9, tip - d * 14 - side * 9]), Hud.ACCENT)
		else:
			draw_circle(c, 4, Hud.ACCENT)
		var txt := "%d MPH" % roundi(mph) if mph >= 0.5 else "CALM"
		var fs := Hud.FS_TITLE
		var w := hud.f_cond.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(hud.f_cond, Vector2(c.x - w * 0.5, size.y - 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Hud.TEXT)


class SwingMeter extends Control:
	## A vertical bar. Click once and a marker climbs the bar (that's your
	## power); it bounces between the top and bottom until you click again.
	## Then the marker drops toward the gold line at the bottom: click as it
	## crosses the line for a straight shot. Early goes right, late goes left.
	var hud: Hud
	var power := 0.0
	var locked_power := -1.0
	var needle := -1.0       # the falling accuracy marker, -1 = hidden
	var pin_power := -1.0
	var accuracy := 0.0      # result, shown after the click
	var show_result := false
	var putter := false
	const ZONE := 0.045      # half-height of the sweet spot (round 8: a little wider)
	var zone_scale := 1.0    # round 32: the swing setting widens or narrows it
	const LOW := -0.22       # bottom of the bar (the miss zone ends here)
	const TOP_PAD := 58.0
	const BOTTOM_PAD := 18.0
	const CX := 62.0         # centre of the bar
	const W := 30.0          # bar width
	var _pulse := 0.0        # round 9: a short flash when a click lands
	var _bg: StyleBoxFlat
	var _chip: StyleBoxFlat

	## A quick flash on the bar, so every click is seen as well as heard.
	func pulse() -> void:
		_pulse = 1.0

	func _process(dt: float) -> void:
		_pulse = maxf(0.0, _pulse - dt * 3.2)
		queue_redraw()

	func bar_y(v: float) -> float:
		var h := size.y - TOP_PAD - BOTTOM_PAD
		return TOP_PAD + (1.0 - v) / (1.0 - LOW) * h

	func _draw() -> void:
		var x0 := CX - W * 0.5
		var y_top := bar_y(1.0)
		var y_zero := bar_y(0.0)
		var y_low := bar_y(LOW)
		# Card behind the bar.
		# Round 86: the same card as the rest of the HUD (a little lighter so
		# the shot shows through), drawn from a style made once.
		if _bg == null:
			_bg = Hud.card_style(Color(Hud.PANEL, 0.62))
		draw_style_box(_bg, Rect2(0, 0, 136, size.y))
		# Track.
		draw_rect(Rect2(x0, y_top, W, y_low - y_top), Color(1, 1, 1, 0.1))
		draw_rect(Rect2(x0, y_top, W, y_low - y_top), Color(1, 1, 1, 0.16), false, 1.0)
		# Miss zone below the line, fading to red.
		for i in 12:
			var t0 := float(i) / 12.0
			var t1 := float(i + 1) / 12.0
			var ya := lerpf(y_zero, y_low, t0)
			var yb := lerpf(y_zero, y_low, t1)
			draw_rect(Rect2(x0, ya, W, yb - ya), Color(Hud.BAD, 0.08 + 0.3 * t1))
		# Ticks every 10 %, labels every 25 %.
		for i in range(1, 11):
			var ty := bar_y(i * 0.1)
			var major := i % 5 == 0 or i == 10
			draw_line(Vector2(x0 + W, ty), Vector2(x0 + W + (10 if major else 5), ty), Color(1, 1, 1, 0.45 if major else 0.25), 1.5)
		for v in [25, 50, 75, 100]:
			draw_string(hud.f_cond_semi, Vector2(x0 + W + 14, bar_y(v / 100.0) + 7), str(v), HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Hud.DIM)
		# Power fill.
		var p := locked_power if locked_power >= 0.0 else power
		if p > 0.0:
			var yp := bar_y(p)
			var steps := 16
			for i in steps:
				var t0 := float(i) / steps
				var t1 := float(i + 1) / steps
				if t0 * 1.0 > p:
					break
				var ya := bar_y(minf(t1, p))
				var yb := bar_y(t0)
				var col := Color(0.92, 0.94, 0.9).lerp(Hud.ACCENT, t1)
				draw_rect(Rect2(x0 + 3, ya, W - 6, yb - ya), Color(col, 0.92))
			if locked_power >= 0.0:
				if _pulse > 0.0:
					var e := _pulse * _pulse
					draw_rect(Rect2(x0 - 6 - 10 * e, yp - 2 - 6 * e, W + 12 + 20 * e, 4 + 12 * e), Color(Hud.ACCENT, 0.45 * e))
				draw_line(Vector2(x0 - 6, yp), Vector2(x0 + W + 6, yp), Hud.ACCENT, 3.0)
		# The sweet spot: a gold band with the line through it.
		var zy0 := bar_y(ZONE * zone_scale)
		var zy1 := bar_y(-ZONE * zone_scale)
		draw_rect(Rect2(x0 - 4, zy0, W + 8, zy1 - zy0), Color(Hud.ACCENT, 0.55))
		draw_line(Vector2(x0 - 10, y_zero), Vector2(x0 + W + 10, y_zero), Hud.ACCENT, 3.0)
		# Pin flag: the power that would reach the hole with no wind.
		if pin_power > 0.0 and pin_power <= 1.05:
			var py := bar_y(minf(pin_power, 1.0))
			var fx := x0 - 8.0
			draw_line(Vector2(fx, py - 16), Vector2(fx, py), Color(1, 1, 1, 0.95), 2.0)
			draw_colored_polygon(PackedVector2Array([Vector2(fx, py - 16), Vector2(fx - 14, py - 11), Vector2(fx, py - 6)]), Color(0.93, 0.3, 0.25))
			draw_line(Vector2(x0, py), Vector2(x0 + W, py), Color(1, 1, 1, 0.8), 1.5)
		# The moving marker: power while choosing, then the falling marker.
		var m := -10.0
		if locked_power < 0.0 and power > 0.0:
			m = power
		elif needle > -0.9:
			m = needle
		if m > -1.0:
			var my := bar_y(maxf(m, LOW))
			draw_rect(Rect2(x0 - 12, my - 4, W + 24, 8), Color(0.05, 0.05, 0.05, 0.85))
			draw_rect(Rect2(x0 - 10, my - 2, W + 20, 4), Color(1, 1, 1))
			draw_colored_polygon(PackedVector2Array([Vector2(x0 + W + 12, my), Vector2(x0 + W + 22, my - 7), Vector2(x0 + W + 22, my + 7)]), Color(1, 1, 1))
		# Power readout at the top.
		var pct := "%d%%" % roundi(p * 100.0) if p > 0.0 else "POWER"
		var fs := 34 if p > 0.0 else 22
		var w := hud.f_cond.get_string_size(pct, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(hud.f_cond, Vector2(68 - w * 0.5, 40), pct, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Hud.TEXT if p > 0.0 else Hud.DIM)
		# Shot result next to the line.
		if show_result:
			var txt := "PERFECT"
			var col := Hud.GOOD
			if absf(accuracy) > Hud.SwingMeter.ZONE * zone_scale:
				var bad := absf(accuracy) > 0.12 * zone_scale
				if putter:
					txt = ("PUSHED" if accuracy > 0 else "PULLED")
				else:
					txt = ("SLICE" if accuracy > 0 else "HOOK") if bad else ("FADE" if accuracy > 0 else "DRAW")
				if accuracy <= Game.MISS_AT + 0.001:
					txt = "MISHIT"
				col = Hud.BAD if bad else Hud.ACCENT
			if _chip == null:
				_chip = Hud.card_style(Hud.PANEL)
			var tw := hud.f_cond.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
			draw_style_box(_chip, Rect2(146, y_zero - 22, tw + 24, 42))
			draw_rect(Rect2(146, y_zero - 22, 4, 42), col)
			draw_string(hud.f_cond, Vector2(160, y_zero + 10), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, col)


class Minimap extends Control:
	## A top-down map of the hole, turned so the hole runs up the screen.
	var hud: Hud
	var tex: ImageTexture
	var layout: HoleLayout
	var origin := Vector2.ZERO   # world point at the map's bottom centre
	var up := Vector2(0, 1)      # world direction that points up on the map
	var scale_m := 1.0           # metres per pixel
	var ball := Vector2.ZERO
	var land := Vector2.ZERO
	var show_land := false
	var flight := PackedVector2Array()
	# Round 82 (Free roam only): the hole's cart path, your cart and, while
	# it drives itself, the way ahead. Empty / off in every other mode.
	var path := PackedVector2Array()       # world points
	var show_cart := false
	var cart := Vector2.ZERO
	var cart_dir := Vector2(0, 1)
	var ahead := PackedVector2Array()      # world points
	var _path_px := PackedVector2Array()   # path on the map, made once per hole

	const COLORS := {
		HoleLayout.Surf.ROUGH: Color(0.27, 0.40, 0.19),
		HoleLayout.Surf.FAIRWAY: Color(0.45, 0.62, 0.28),
		HoleLayout.Surf.GREEN: Color(0.55, 0.75, 0.35),
		HoleLayout.Surf.FRINGE: Color(0.5, 0.68, 0.32),
		HoleLayout.Surf.SAND: Color(0.88, 0.83, 0.68),
		HoleLayout.Surf.TEE: Color(0.45, 0.62, 0.28),
		HoleLayout.Surf.WATER: Color(0.22, 0.42, 0.55),
		HoleLayout.Surf.WASTE: Color(0.72, 0.6, 0.45),
		HoleLayout.Surf.OOB: Color(0.18, 0.25, 0.15),
	}

	func setup(p_layout: HoleLayout, terrain: Terrain) -> void:
		layout = p_layout
		var tee := layout.tee_pos
		var pin := layout.pin
		up = (pin - tee).normalized()
		var right := HoleLayout.right_of(up)
		var w := int(custom_minimum_size.x)
		var h := int(custom_minimum_size.y)
		# Fit the route in the map with a margin.
		var max_lat := 0.0
		for p in layout.route:
			max_lat = maxf(max_lat, absf((p - tee).dot(right)))
		var length := tee.distance_to(pin) + 40.0
		scale_m = maxf(length / (h - 16.0), (max_lat * 2.0 + 60.0) / w)
		origin = tee - up * 20.0 + Vector2.ZERO
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			for x in w:
				var wp := _to_world(Vector2(x, y))
				var s := terrain.surface_cell(wp.x, wp.y)
				var c: Color = COLORS.get(s, Color(0.2, 0.3, 0.15))
				# Trees as dark dots would be costly; keep it clean.
				img.set_pixel(x, y, c)
		tex = ImageTexture.create_from_image(img)
		path = PackedVector2Array()
		_path_px = PackedVector2Array()
		ahead = PackedVector2Array()
		show_cart = false
		queue_redraw()

	## Round 82: the cart path to draw (Free roam); mapped once here.
	func set_path(line: PackedVector2Array) -> void:
		path = line
		_path_px = PackedVector2Array()
		for q in line:
			_path_px.append(to_map(q))
		queue_redraw()

	func _to_world(px: Vector2) -> Vector2:
		var w := custom_minimum_size.x
		var h := custom_minimum_size.y
		var right := HoleLayout.right_of(up)
		var along := (h - 8.0 - px.y) * scale_m
		var lat := (px.x - w * 0.5) * scale_m
		return origin + up * along + right * lat

	func to_map(wp: Vector2) -> Vector2:
		var w := custom_minimum_size.x
		var h := custom_minimum_size.y
		var right := HoleLayout.right_of(up)
		var d := wp - origin
		return Vector2(w * 0.5 + d.dot(right) / scale_m, h - 8.0 - d.dot(up) / scale_m)

	func _draw() -> void:
		if tex == null:
			return
		draw_texture(tex, Vector2.ZERO)
		if _path_px.size() >= 2:
			draw_polyline(_path_px, Color(0.86, 0.82, 0.72, 0.75), 2.0, true)
		var pin := to_map(layout.pin)
		draw_line(pin, pin - Vector2(0, 14), Color(1, 1, 1), 1.5)
		draw_colored_polygon(PackedVector2Array([pin - Vector2(0, 14), pin - Vector2(-8, 11), pin - Vector2(0, 8)]), Color(0.92, 0.3, 0.25))
		var b := to_map(ball)
		if show_land:
			var l := to_map(land)
			draw_dashed_line(b, l, Color(1, 1, 1, 0.8), 1.5, 4.0)
			draw_arc(l, 4, 0, TAU, 16, Color(1, 1, 1, 0.9), 1.5, true)
		if flight.size() >= 2:
			var pts := PackedVector2Array()
			for p in flight:
				pts.append(to_map(p))
			draw_polyline(pts, Color(Hud.ACCENT, 0.95), 1.8, true)      # round 86: gold, like the tracer
		draw_circle(b, 4.0, Color(0.1, 0.1, 0.1))
		draw_circle(b, 3.0, Color(1, 1, 1))
		if show_cart:
			_draw_cart()

	## Round 82: the way ahead (dashed gold) and the cart, a small gold
	## arrow pointing the way it faces.
	func _draw_cart() -> void:
		var c := to_map(cart)
		c = c.clamp(Vector2(4, 4), custom_minimum_size - Vector2(4, 4))
		if ahead.size() >= 1:
			var prev := c
			for p in ahead:
				var q := to_map(p)
				draw_dashed_line(prev, q, Color(0.96, 0.76, 0.33, 0.95), 2.0, 5.0)
				prev = q
		var right := HoleLayout.right_of(up)
		var d := Vector2(cart_dir.dot(right), -cart_dir.dot(up)).normalized()
		if d == Vector2.ZERO:
			d = Vector2(0, -1)
		var sd := Vector2(-d.y, d.x)
		var tri := PackedVector2Array([c + d * 8.0, c - d * 5.0 + sd * 5.5, c - d * 2.5, c - d * 5.0 - sd * 5.5])
		var edge := PackedVector2Array([c + d * 9.5, c - d * 6.2 + sd * 6.8, c - d * 3.0, c - d * 6.2 - sd * 6.8])
		draw_colored_polygon(edge, Color(0.08, 0.08, 0.08, 0.9))
		draw_colored_polygon(tri, Color(0.96, 0.76, 0.33))


class ScorecardView extends Control:
	## Golf scorecard with the usual marks: circle = birdie, two circles =
	## eagle or better, square = bogey, two squares = double bogey or worse.
	var hud: Hud
	var data := {}
	var max_h := 0.0     # round 57: shrink to fit this height (0 = never)
	var zoom := 1.0
	const CW := 56.0
	const RH := 42.0
	const LW := 100.0

	func _nrows() -> int:
		if data.has("others"):
			return 4 + (data["others"] as Array).size()   # round 50: one row per other player
		if data.has("rival_name"):
			return 6        # round 48: match play adds the rival and the match
		return 4 + (1 if data.has("putts_row") else 0) + (1 if data.has("points") else 0)     # rounds 49, 57: points, putts

	func update_size() -> void:
		var holes: Array = data.get("holes", [])
		var halves := 2 if holes.size() > 9 else 1
		var per := mini(holes.size(), 9)
		var natural := Vector2(LW + (per + 1) * CW + (CW if halves == 2 else 0.0), RH * _nrows() * halves + (12.0 if halves == 2 else 0.0))
		zoom = minf(1.0, max_h / natural.y) if max_h > 0.0 and natural.y > 0.0 else 1.0
		custom_minimum_size = natural * zoom
		size = custom_minimum_size

	func _draw() -> void:
		var holes: Array = data.get("holes", [])
		if holes.is_empty():
			return
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(zoom, zoom))
		var halves := 2 if holes.size() > 9 else 1
		for half in halves:
			var part := holes.slice(half * 9, half * 9 + 9)
			var y0 := half * (RH * _nrows() + 12.0)
			_draw_half(part, y0, "OUT" if half == 0 else "IN", halves == 2 and half == 1, holes)

	func _draw_half(part: Array, y0: float, sum_name: String, with_total: bool, all: Array) -> void:
		var f: Font = hud.f_cond_semi
		var fb: Font = hud.f_cond
		var rows := ["HOLE", "YDS", "PAR", String(data.get("me_name", "SCORE"))]
		var others: Array = data.get("others", [])
		for o in others:
			rows.append(String(o["name"]))
		if data.has("rival_name"):
			rows.append(String(data["rival_name"]).substr(0, 9))
			rows.append("MATCH")
		else:
			if data.has("putts_row"):
				rows.append("PUTTS")     # round 57
			if data.has("points"):
				rows.append("POINTS")
		var pts_row := 5 if data.has("putts_row") else 4
		var full_w := LW + (part.size() + 1 + (1 if with_total else 0)) * CW
		for r in rows.size():
			var y := y0 + r * RH
			# Round 86: the hole row is a gold-tinted header band, your
			# score row is lit a little, the rest alternate faintly.
			if r == 0:
				draw_rect(Rect2(0, y, full_w, RH), Color(Hud.ACCENT, 0.13))
				draw_rect(Rect2(0, y + RH - 2, full_w, 2), Color(Hud.ACCENT, 0.5))
			elif r == 3:
				draw_rect(Rect2(0, y, full_w, RH), Color(1, 1, 1, 0.07))
			elif r % 2 == 0:
				draw_rect(Rect2(0, y, full_w, RH), Color(1, 1, 1, 0.035))
			_text(rows[r], Vector2(8, y), LW, f, 20, Hud.ACCENT if r == 0 else Hud.DIM, HORIZONTAL_ALIGNMENT_LEFT)
		# A hairline before the OUT / IN (and TOT) columns.
		var sx0 := LW + part.size() * CW
		draw_line(Vector2(sx0, y0 + 4), Vector2(sx0, y0 + RH * rows.size() - 4), Hud.HAIRLINE, 1.0)
		var sum_y := 0
		var sum_p := 0
		var sum_s := 0
		var all_played := true
		for i in part.size():
			var hd: Dictionary = part[i]
			var x := LW + i * CW
			_text(str(hd["n"]), Vector2(x, y0), CW, fb, 23, Hud.TEXT)
			_text(str(hd["yards"]), Vector2(x, y0 + RH), CW, f, 20, Hud.DIM)
			_text(str(hd["par"]), Vector2(x, y0 + RH * 2), CW, f, 23, Hud.TEXT)
			sum_y += int(hd["yards"])
			sum_p += int(hd["par"])
			var sc = hd.get("score", null)
			if sc != null:
				sum_s += int(sc)
				var cy := y0 + RH * 3 + RH * 0.5
				var cx := x + CW * 0.5
				var diff := int(sc) - int(hd["par"])
				var col := Hud.TEXT
				if diff <= -1:
					col = Hud.GOOD
					draw_arc(Vector2(cx, cy), 14, 0, TAU, 32, col, 1.5, true)
					if diff <= -2:
						draw_arc(Vector2(cx, cy), 17.5, 0, TAU, 32, col, 1.5, true)
				elif diff >= 1:
					col = Hud.ACCENT if diff == 1 else Hud.BAD
					draw_rect(Rect2(cx - 13, cy - 13, 26, 26), col, false, 1.5)
					if diff >= 2:
						draw_rect(Rect2(cx - 16.5, cy - 16.5, 33, 33), col, false, 1.5)
				_text(str(sc), Vector2(x, y0 + RH * 3), CW, fb, 25, col)
			else:
				all_played = false
				if hd.get("current", false):
					draw_rect(Rect2(x + 4, y0 + RH * 3 + 6, CW - 8, RH - 12), Color(Hud.ACCENT, 0.25))
			for oi in others.size():
				var osc = others[oi]["scores"][all.find(hd)]
				if osc != null:
					var od := int(osc) - int(hd["par"])
					_text(str(osc), Vector2(x, y0 + RH * (4 + oi)), CW, f, 23, Hud.GOOD if od < 0 else (Hud.DIM if od == 0 else Hud.ACCENT))
			if data.has("putts_row") and others.is_empty() and not data.has("rival_name") and hd.has("putts"):
				var pu := int(hd["putts"])
				_text(str(pu), Vector2(x, y0 + RH * 4), CW, f, 21, Hud.GOOD if pu <= 1 else (Hud.DIM if pu == 2 else Hud.ACCENT))
			if data.has("points") and not data.has("rival_name") and hd.has("points"):
				var pt := int(hd["points"])
				_text(str(pt), Vector2(x, y0 + RH * pts_row), CW, f, 23, Hud.GOOD if pt >= 3 else (Hud.TEXT if pt >= 1 else Hud.BAD))
			if data.has("rival_name"):
				var rv = hd.get("rival", null)
				if rv != null:
					_text(str(rv), Vector2(x, y0 + RH * 4), CW, f, 23, Hud.DIM)
				var ms: String = hd.get("match", "")
				if ms != "":
					var mcol := Hud.GOOD if ms.ends_with("UP") else (Hud.BAD if ms.ends_with("DN") else Hud.TEXT)
					_text(ms, Vector2(x, y0 + RH * 5), CW, f, 17, mcol)
		var sx := LW + part.size() * CW
		_text(sum_name, Vector2(sx, y0), CW, fb, 20, Hud.ACCENT)
		_text(str(sum_y), Vector2(sx, y0 + RH), CW, f, 19, Hud.DIM)
		_text(str(sum_p), Vector2(sx, y0 + RH * 2), CW, f, 23, Hud.TEXT)
		_text(str(sum_s) if sum_s > 0 else "-", Vector2(sx, y0 + RH * 3), CW, fb, 25, Hud.TEXT)
		for oi in others.size():
			var osc: Array = others[oi]["scores"]
			var so := 0
			for hd in part:
				var v = osc[all.find(hd)]
				if v != null:
					so += int(v)
			_text(str(so) if so > 0 else "-", Vector2(sx, y0 + RH * (4 + oi)), CW, f, 23, Hud.DIM)
			if with_total:
				var to := 0
				for v in osc:
					if v != null:
						to += int(v)
				_text(str(to) if to > 0 else "-", Vector2(sx + CW, y0 + RH * (4 + oi)), CW, f, 23, Hud.DIM)
		if data.has("putts_row") and others.is_empty() and not data.has("rival_name"):
			var sum_pu := 0
			var any_pu := false
			for hd in part:
				if hd.has("putts"):
					sum_pu += int(hd["putts"])
					any_pu = true
			_text(str(sum_pu) if any_pu else "-", Vector2(sx, y0 + RH * 4), CW, f, 21, Hud.DIM)
			if with_total:
				var tot_pu := 0
				var any_t := false
				for hd in all:
					if hd.has("putts"):
						tot_pu += int(hd["putts"])
						any_t = true
				_text(str(tot_pu) if any_t else "-", Vector2(sx + CW, y0 + RH * 4), CW, f, 21, Hud.DIM)
		if data.has("points") and not data.has("rival_name"):
			var sum_pt := 0
			for hd in part:
				sum_pt += int(hd.get("points", 0))
			_text(str(sum_pt), Vector2(sx, y0 + RH * pts_row), CW, f, 23, Hud.TEXT)
			if with_total:
				_text(str(int(data["points"])), Vector2(sx + CW, y0 + RH * pts_row), CW, fb, 25, Hud.GOOD)
		if data.has("rival_name"):
			var sum_r := 0
			for hd in part:
				if hd.get("rival", null) != null:
					sum_r += int(hd["rival"])
			_text(str(sum_r) if sum_r > 0 else "-", Vector2(sx, y0 + RH * 4), CW, f, 23, Hud.DIM)
			if with_total:
				var tr := 0
				for hd in all:
					if hd.get("rival", null) != null:
						tr += int(hd["rival"])
				_text(str(tr) if tr > 0 else "-", Vector2(sx + CW, y0 + RH * 4), CW, f, 23, Hud.DIM)
		if with_total:
			var tx := sx + CW
			var ty := 0
			var tp := 0
			var ts := 0
			for hd in all:
				ty += int(hd["yards"])
				tp += int(hd["par"])
				if hd.get("score", null) != null:
					ts += int(hd["score"])
			_text("TOT", Vector2(tx, y0), CW, fb, 20, Hud.ACCENT)
			_text(str(ty), Vector2(tx, y0 + RH), CW, f, 17, Hud.DIM)
			_text(str(tp), Vector2(tx, y0 + RH * 2), CW, f, 23, Hud.TEXT)
			_text(str(ts) if ts > 0 else "-", Vector2(tx, y0 + RH * 3), CW, fb, 25, Hud.TEXT)

	func _text(t: String, pos: Vector2, w: float, f: Font, fs: int, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
		var asc := f.get_ascent(fs)
		var desc := f.get_descent(fs)
		var baseline := pos.y + (ScorecardView.RH + asc - desc) * 0.5
		draw_string(f, Vector2(pos.x, baseline), t, align, w, fs, col)
