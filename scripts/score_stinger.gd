class_name ScoreStinger
extends Control
## Round 115: the short card that marks a birdie or better as the ball drops.
## Two thin rules draw out from the middle, the word settles in between them
## with its letters closing up, a line of detail fades in under it, and after
## a beat it all slides away. It lives in the HUD in place of the toast for
## these moments, draws only while it shows, and goes at once when anything
## else takes the screen (a replay, the next hole).

const T_IN := 0.5
const T_HOLD := 1.75
const T_OUT := 0.4
const RULE_W := 620.0

## Round 117: gone, by itself at the end (natural) or taken off early.
signal done(natural: bool)

var font: Font
var font_sub: Font
var _t := -1.0
var _title := ""
var _sub := ""
var _col := Color.WHITE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # round 120: full size, so the card is centred (it was 0 wide, drawn at the left edge)
	visible = false
	set_process(false)


func show_card(title: String, sub: String, col: Color) -> void:
	_title = title.to_upper()
	_sub = sub.to_upper()
	_col = col
	_t = 0.0
	visible = true
	set_process(true)
	queue_redraw()


func hide_now(natural := false) -> void:
	var was := _t >= 0.0
	_t = -1.0
	visible = false
	set_process(false)
	if was:
		done.emit(natural)


func showing() -> bool:
	return _t >= 0.0


## Round 117: still up in full (not yet sliding away).
func holding() -> bool:
	return _t >= 0.0 and _t < T_IN + T_HOLD


func _process(dt: float) -> void:
	_t += dt
	if _t > T_IN + T_HOLD + T_OUT:
		hide_now(true)
		return
	queue_redraw()


static func _ease_out(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)


func _draw() -> void:
	if _t < 0.0 or font == null:
		return
	var W := size.x
	var cy := 228.0
	var out := clampf((_t - T_IN - T_HOLD) / T_OUT, 0.0, 1.0)
	var a_all := 1.0 - out * out
	var rise := -26.0 * _ease_out(out)
	cy += rise
	# The soft band behind it, fading out to both sides.
	var band_a := 0.34 * _ease_out(_t / 0.3) * a_all
	var hw := RULE_W * 0.5 + 180.0
	var top := cy - 74.0
	var bot := cy + 62.0
	var c0 := Color(0.02, 0.03, 0.03, 0.0)
	var c1 := Color(0.02, 0.03, 0.03, band_a)
	var xs := [W * 0.5 - hw, W * 0.5 - hw * 0.45, W * 0.5 + hw * 0.45, W * 0.5 + hw]
	var cs := [c0, c1, c1, c0]
	for i in 3:
		draw_polygon(PackedVector2Array([Vector2(xs[i], top), Vector2(xs[i + 1], top), Vector2(xs[i + 1], bot), Vector2(xs[i], bot)]),
			PackedColorArray([cs[i], cs[i + 1], cs[i + 1], cs[i]]))
	# The rules draw out from the middle.
	var rw := RULE_W * _ease_out(_t / 0.32)
	var rc := Color(_col, 0.95 * a_all)
	draw_rect(Rect2(W * 0.5 - rw * 0.5, cy - 62.0, rw, 3.0), rc)
	draw_rect(Rect2(W * 0.5 - rw * 0.5, cy + 22.0, rw, 3.0), rc)
	# The word: its letters close up as it fades in.
	var k := _ease_out((_t - 0.08) / 0.42)
	var fs := 88
	while fs > 56 and font.get_string_size(_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > RULE_W - 40.0:
		fs -= 4
	var spacing := lerpf(34.0, 6.0, k)
	var widths: Array[float] = []
	var total := 0.0
	for ch in _title:
		var w := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		widths.append(w)
		total += w
	total += spacing * maxf(_title.length() - 1, 0)
	var x := W * 0.5 - total * 0.5
	var base := cy + 6.0
	var tc := Color(1.0, 1.0, 0.98, k * a_all)
	var sc := Color(0.0, 0.0, 0.0, 0.35 * k * a_all)
	for i in _title.length():
		var ch := _title[i]
		draw_string(font, Vector2(x, base + 3.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, sc)
		draw_string(font, Vector2(x, base), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)
		x += widths[i] + spacing
	# The detail line under the lower rule.
	if _sub != "" and font_sub:
		var ks := _ease_out((_t - 0.3) / 0.35) * a_all
		var sfs := 26
		var sw := font_sub.get_string_size(_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
		draw_string(font_sub, Vector2(W * 0.5 - sw * 0.5, cy + 56.0), _sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(_col.lerp(Color.WHITE, 0.55), ks))
