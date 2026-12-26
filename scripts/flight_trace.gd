class_name FlightTrace
extends Control
## Round 89: the live shot-trace readout a TV golf broadcast puts up while
## the ball is in the air, in the HUD's one card look (round 86): a gold tag,
## then BALL SPEED, HEIGHT (APEX once the ball starts down) and CARRY
## counting up as it flies. When the ball lands the carry stops counting;
## when it stops the card holds a moment and fades. Replays show it too.
## It only redraws when a shown number changes, so it costs next to nothing.

var hud: Hud
var tag := ""
var speed_mph := 0
var height_ft := 0
var apex_ft := 0
var carry_yds := 0
var past_apex := false
var landed := false
var shown := false          # the ball has really flown (not a bump or a putt)
var running := false        # following a ball
var hold_t := -1.0          # seconds left before it fades (after the ball stops)
var a := 0.0                # card alpha
var _origin := Vector3.ZERO
var _air := 0.0
var _apex_m := 0.0
var _last := -1
var _sb: StyleBoxFlat
var _kb: StyleBoxFlat
const W := 520.0
const H := 68.0
const HOLD := 1.3
const SHOW_AIR := 0.3       # seconds in the air ...
const SHOW_HEIGHT := 2.0    # ... and metres up before it shows


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## A new shot from `origin` at `speed` m/s.
func begin(p_tag: String, speed: float, origin: Vector3) -> void:
	tag = p_tag.to_upper()
	speed_mph = roundi(speed * 2.237)
	_origin = origin
	_air = 0.0
	_apex_m = 0.0
	height_ft = 0
	apex_ft = 0
	carry_yds = 0
	past_apex = false
	landed = false
	shown = false
	running = true
	hold_t = -1.0
	a = 0.0
	modulate.a = 0.0
	_last = -1
	visible = false


## The ball is at `pos`; `flying` until its first bounce. `dt` is the
## game time that passed (a replay or a fast-forward runs it faster).
func follow(pos: Vector3, flying: bool, dt: float) -> void:
	if not running:
		return
	if flying and not landed:
		_air += dt
		var hm := pos.y - _origin.y
		if hm > _apex_m:
			_apex_m = hm
		elif hm < _apex_m - 0.6:
			past_apex = true
		height_ft = maxi(0, roundi(hm * 3.281))
		apex_ft = roundi(_apex_m * 3.281)
		carry_yds = roundi(Vector2(pos.x - _origin.x, pos.z - _origin.z).length() * ShotMaker.YD)
		if not shown and _air >= SHOW_AIR and _apex_m >= SHOW_HEIGHT:
			shown = true
			visible = true
	elif not flying:
		landed = true
	_redraw_if_changed()


## The ball has stopped: hold a moment, then fade.
func finish() -> void:
	if running:
		running = false
		hold_t = HOLD
		_redraw_if_changed()


## Fade out now (the next aim is coming up).
func fade() -> void:
	running = false
	hold_t = 0.0


## Gone at once (a new shot, a skip, the hole over).
func hide_now() -> void:
	running = false
	shown = false
	hold_t = -1.0
	a = 0.0
	visible = false


func _process(dt: float) -> void:
	if not visible:
		return
	var want := 1.0 if shown and (running or hold_t > 0.0) else 0.0
	if not running and hold_t > 0.0:
		hold_t -= dt
	if a != want:
		a = move_toward(a, want, dt / (0.22 if want > a else 0.35))
		modulate.a = a
		if a <= 0.0 and want <= 0.0:
			visible = false


func _redraw_if_changed() -> void:
	# One number for everything shown (no string built each frame).
	var k := ((((height_ft if not (past_apex or landed) else apex_ft) * 4096 + carry_yds) * 2 + int(past_apex)) * 2 + int(landed)) * 512 + speed_mph
	if k != _last:
		_last = k
		queue_redraw()


func items() -> Array:
	var h_lab := "APEX" if past_apex or landed else "HEIGHT"
	var h_val := apex_ft if past_apex or landed else height_ft
	return [["BALL SPEED", "%d MPH" % speed_mph], [h_lab, "%d FT" % h_val], ["CARRY", "%d YDS" % carry_yds, Hud.TEXT if landed else Hud.ACCENT]]


func _draw() -> void:
	if hud == null:
		return
	if _sb == null:
		_sb = Hud.card_style(Hud.PANEL)
		_kb = StyleBoxFlat.new()
		_kb.bg_color = Hud.ACCENT
		_kb.corner_radius_top_left = Hud.RADIUS
		_kb.corner_radius_bottom_left = Hud.RADIUS
	var fl: Font = hud.f_cond_semi
	var fv: Font = hud.f_cond
	var tw := fv.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 30.0
	draw_style_box(_sb, Rect2(0, 0, W, H))
	draw_style_box(_kb, Rect2(0, 0, tw, H))
	draw_string(fv, Vector2(0, H * 0.5 + 8), tag, HORIZONTAL_ALIGNMENT_CENTER, tw, 22, Hud.INK)
	var its := items()
	var col_w := (W - tw - 12.0) / its.size()
	var x := tw + 16.0
	for i in its.size():
		var it: Array = its[i]
		if i > 0:
			draw_line(Vector2(x - 12.0, 14), Vector2(x - 12.0, H - 14), Color(1, 1, 1, 0.12), 1.0)
		draw_string(fl, Vector2(x, 24), String(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Hud.DIM)
		var vc: Color = it[2] if it.size() > 2 else Hud.TEXT
		draw_string(fv, Vector2(x, H - 12), String(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 28, vc)
		x += col_w
