class_name StartMenu
extends Node3D
## The first screen. Pick Free play or Championship at the top.
## Free play: a course, how many holes, the time of day (light) and the
## graphics level, then Play.
## Championship: one of the four championships (the Four Crowns), the
## length and the strength of the field; the card on the right shows which
## crowns you have won. Behind it the first hole of the course slowly turns.
## Keyboard: up/down to move, left/right to change, Enter or Space to play.
## Gamepad: D-pad or stick, A to play. Mouse: click the arrows or rows.

signal play(course: int, mode: int, quality: int, light: int)
signal practice(course: int, quality: int, light: int)     # round 43
signal challenge(course: int, quality: int, light: int, kind: int)   # round 53
signal match_play(course: int, mode: int, quality: int, light: int, rival: int)   # round 47
signal play_championship(event: int, length: int, level: int, quality: int, light: int)
signal resume(kind: String, quality: int)   # round 23: carry on the saved round
signal roam(course: int, quality: int, light: int)   # round 66: Free roam
signal driving_range(course: int, quality: int, light: int)   # round 112

const MODES := ["18 holes", "Front 9", "Back 9"]
## Round 108: "Low" draws the 3D picture at a lower resolution and scales it
## up (menus and text stay sharp), for slow laptops; it is quality -1, so
## QUALITY[quality + 1] names the setting. Balanced, High and Ultra are 0-2.
const QUALITY := ["Low", "Balanced", "High", "Ultra"]
const Q_MIN := -1
const Q_MAX := 2
const LIGHT := WorldEnv.LIGHTS   # Midday, Morning, Golden hour

## Round 112: the pages, in the order the MODE row steps through them.
## Free play is named for what it is (a round); the Driving range (long
## game) and Short game (100 yards and in) are the two practice pages.
const MENU_MODES := ["Free play: play a round", "Championship", "Driving range", "Short game", "Match play", "Challenges", "Free roam", "Records"]
const PLAY_PAGE := 0
const CHAMP_PAGE := 1
const RANGE_PAGE := 2        # round 112
const SHORT_PAGE := 3        # round 43's Practice, now the short game only
const MATCH_PAGE := 4
const CHALLENGE_PAGE := 5
const ROAM_PAGE := 6         # round 66
const RECORDS_PAGE := 7
## One short line under the MODE row saying what the page's mode is.
const MODE_INFO := [
	"A round of 9 or 18 holes on any course, for 1 to 4 players. Scored for your records.",
	"Win the Four Crowns: four championships against a full field.",
	"Long game: hit as many balls as you like, any club, at targets 50 to 300 yards out.",
	"Chips, pitches and putts from 100 yards in, around any green on the course.",
	"One against one, hole by hole, with a computer rival.",
	"Five balls at one target: closest to the pin or the longest drive.",
	"Drive a cart round the course and play any hole you like. Nothing is scored.",
	"Your bests on every course, your career, the championships and achievements.",
]

var course_i := 0
var mode := 0
var quality := 1
var light := 0                # time of day, see WorldEnv.LIGHTS
var menu_mode := 0            # 0 free play, 1 championship
var champ_event := 0
var champ_length := 0
var champ_level := 1
var swing := 1                # round 32: swing setting, see Game.SWING_LEVELS
var wind := 1                 # round 36: free play wind, see Game.WIND_LEVELS
var weather := 0              # round 98: WorldEnv.WEATHER_CHOICES (Random last)
var tees := 0                 # round 46: which tees, see Game.TEE_LEVELS
var rival := 1                # round 47: match play rival, see Game.MATCH_RIVALS
var scoring := 0              # round 49: stroke play or Stableford (free play)
var players := 0              # round 50: 1 to 4 players taking turns (free play)
var ch_kind := 0              # round 53: which challenge
var progress := {}            # championship progress, see Championship.load_progress
var detail: Label
var mode_info: Label            # round 112: what the chosen mode is, under the MODE row
var crowns_panel: PanelContainer
var crowns_view: CrownsCard
var quit_btn: Button
var controls_btn: Button        # round 100
var help_dim: ColorRect         # round 100: behind the controls card
var info_panel: PanelContainer  # round 100: records, the round in progress or first-round tips
var info_title: Label
var help_open := false
var _tips_text := ""
var settings_btn: Button        # round 54: sound and rumble before a round
var hud: Hud           # only used for fonts and button styling
var ui: CanvasLayer
var rows: Array[MenuRow] = []
var course_title: Label
var course_tag: Label
var course_info: Label
var records_label: Label   # round 20: personal bests and career line
var resume_label: Label    # round 23: the round in progress, if there is one
var resume_btn: Button
var _saved := {}           # round 23: "play" / "champ" -> the saved round
var _records := {}
var names_box: HBoxContainer   # round 63: a name for each player
var name_edits: Array[LineEdit] = []
var play_btn: Button
var cam: CameraRig
var world: HoleWorld
var env: WorldEnv
var built_course := -1
var built_light := -1
var built_weather := -1
var rebuild_t := -1.0
var fade: ColorRect
var sfx: Sfx


func _ready() -> void:
	swing = Game.load_swing_level()
	wind = Game.load_wind_level()
	weather = Game.load_weather()
	tees = Game.load_tee_level()
	scoring = Game.load_scoring()
	players = Game.load_players()
	sfx = Sfx.new()
	add_child(sfx)
	hud = Hud.new()
	add_child(hud)
	hud.show_play(false)
	cam = CameraRig.new()
	cam.mode = CameraRig.Mode.ORBIT
	add_child(cam)
	cam.current = true
	_build_ui()
	_refresh()
	_build_background()


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	# Soft dark gradient on the left so the text reads over the scenery.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.03, 0.04, 0.045, 0.88))
	grad.set_color(1, Color(0.03, 0.04, 0.045, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.0, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 256
	gt.height = 8
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.anchor_bottom = 1.0
	shade.anchor_right = 0.62
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)

	var v := VBoxContainer.new()
	v.anchor_top = 0.5
	v.anchor_bottom = 0.5
	v.offset_left = 110
	v.offset_top = -470
	v.offset_right = 860
	v.offset_bottom = 400
	v.add_theme_constant_override("separation", 6)
	ui.add_child(v)

	var kicker := hud.label("A GOLF GAME", hud.f_cond_semi, 24, Hud.ACCENT)
	v.add_child(kicker)
	var title := hud.label("OPEN FAIRWAYS", hud.f_cond, 112)
	v.add_child(title)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	v.add_child(gap)

	course_title = hud.label("", hud.f_cond, 46)
	v.add_child(course_title)
	course_tag = hud.label("", hud.f_med, 23, Hud.DIM)
	v.add_child(course_tag)
	course_info = hud.label("", hud.f_cond_semi, 23, Hud.ACCENT)
	v.add_child(course_info)
	_records = Records.load_all()
	for k in ["play", "champ"]:
		_saved[k] = SavedRound.load_round(k)
	detail = hud.label("", hud.f_reg, 21, Color(0.8, 0.83, 0.83))     # round 100: a touch larger and brighter, it sits on the scenery
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size = Vector2(740, 0)
	v.add_child(detail)
	for spec in [["MODE", "menu_mode"], ["COURSE", "course"], ["RIVAL", "rival"], ["CHALLENGE", "ch_kind"], ["HOLES", "mode"], ["PLAYERS", "players"], ["SCORING", "scoring"], ["EVENT", "event"], ["LENGTH", "length"], ["FIELD", "level"], ["TIME OF DAY", "light"], ["WEATHER", "weather"], ["TEES", "tees"], ["WIND", "wind"], ["SWING", "swing"], ["GRAPHICS", "quality"]]:
		var r := MenuRow.new()
		r.menu = self
		r.key = spec[1]
		r.caption = spec[0]
		r.custom_minimum_size = Vector2(640, 38)     # rounds 46, 49, 50: 36 (was 54); round 100: 38, the records moved to their own card
		r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN     # the arrows stay put from page to page
		v.add_child(r)
		r.setup()
		rows.append(r)
		if spec[1] == "menu_mode":
			# Round 112: one line saying what this mode is, right under it.
			mode_info = hud.label("", hud.f_med, 19, Color(Hud.ACCENT, 0.92))
			mode_info.custom_minimum_size = Vector2(740, 26)
			mode_info.clip_text = true
			var mpad := MarginContainer.new()
			mpad.add_theme_constant_override("margin_left", 24)
			mpad.add_child(mode_info)
			v.add_child(mpad)

	_build_names(v)
	v.move_child(names_box, rows[5].get_index() + 1)     # right under PLAYERS

	var gap3 := Control.new()
	gap3.custom_minimum_size = Vector2(0, 4)
	v.add_child(gap3)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	v.add_child(hb)
	play_btn = hud.button("Play", "play", hb, true)
	play_btn.custom_minimum_size = Vector2(260, 62)
	resume_btn = hud.button("Resume", "resume", hb)
	resume_btn.custom_minimum_size = Vector2(170, 62)
	settings_btn = hud.button("Settings", "settings", hb)
	settings_btn.custom_minimum_size = Vector2(170, 62)
	controls_btn = hud.button("Controls", "controls", hb)     # round 100: the controls card from the menu
	controls_btn.custom_minimum_size = Vector2(170, 62)
	quit_btn = hud.button("Quit", "quit", hb)
	quit_btn.custom_minimum_size = Vector2(130, 62)
	hud.menu_action.connect(_on_action)

	_build_info_card()

	# The Four Crowns card (championship page only), bottom right.
	crowns_panel = hud.panel(Hud.PANEL, 8, 22, true)
	crowns_panel.anchor_left = 1.0
	crowns_panel.anchor_right = 1.0
	crowns_panel.anchor_top = 1.0
	crowns_panel.anchor_bottom = 1.0
	crowns_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	crowns_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	crowns_panel.offset_right = -80
	crowns_panel.offset_bottom = -110
	ui.add_child(crowns_panel)
	crowns_view = CrownsCard.new()
	crowns_view.menu = self
	crowns_view.custom_minimum_size = Vector2(500, 300)
	crowns_panel.add_child(crowns_view)
	_update_focus()

	# Round 86: the keys in the same slim bar as the in-game hint line.
	var help_bar := PanelContainer.new()
	help_bar.add_theme_stylebox_override("panel", Hud.pill_style(Color(Hud.PANEL, 0.62), Color(0, 0, 0, 0), 22.0, 5.0))
	help_bar.anchor_top = 1.0
	help_bar.anchor_bottom = 1.0
	help_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	help_bar.offset_left = 96
	help_bar.offset_bottom = -40
	help_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(help_bar)
	var help := hud.label("UP / DOWN  CHOOSE   ·   LEFT / RIGHT  CHANGE   ·   ENTER OR A  SELECT   ·   H  CONTROLS   ·   F11  FULLSCREEN", hud.f_cond_semi, 20, Color(Hud.TEXT, 0.75))
	help_bar.add_child(help)

	# Round 100: the controls card opens over a dimmed menu.
	help_dim = ColorRect.new()
	help_dim.color = Color(0.02, 0.03, 0.03, 0.8)
	help_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	help_dim.visible = false
	ui.add_child(help_dim)

	fade = ColorRect.new()
	fade.color = Color(0.035, 0.045, 0.05)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(fade)
	play_btn.grab_focus()


## Round 100: a card at the top right with your records on this course,
## your career and the round in progress, or, before your first round, a
## few things to know. It took these lines out of the left-hand column,
## which no longer runs into the key bar with eleven rows showing.
func _build_info_card() -> void:
	info_panel = hud.panel(Hud.PANEL, 8, 22, true)
	info_panel.anchor_left = 1.0
	info_panel.anchor_right = 1.0
	info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	info_panel.offset_right = -80
	info_panel.offset_top = 96
	ui.add_child(info_panel)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 6)
	info_panel.add_child(iv)
	info_title = hud.label("", hud.f_cond, 30, Hud.TEXT)
	iv.add_child(info_title)
	records_label = hud.label("", hud.f_med, 20, Hud.DIM)
	records_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	records_label.custom_minimum_size = Vector2(500, 0)
	iv.add_child(records_label)
	resume_label = hud.label("", hud.f_cond_semi, 22, Hud.GOOD)
	resume_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resume_label.custom_minimum_size = Vector2(500, 0)
	iv.add_child(resume_label)


## What the card shows on this page.
func _refresh_info() -> void:
	if info_panel == null:
		return
	var page_has := menu_mode in [PLAY_PAGE, CHAMP_PAGE, SHORT_PAGE, MATCH_PAGE]
	var recs := records_label.visible and records_label.text != "" and records_label.text != _tips_text
	var res := resume_label.visible and resume_label.text != ""
	if not page_has:
		info_panel.visible = false
		return
	if not recs and not res and Records.career_line(_records) == "" and menu_mode != CHAMP_PAGE:
		# No rounds yet: what to know for the first one.
		info_title.text = "YOUR FIRST ROUND"
		var tips: Array = []
		for i in 3:
			tips.append("%d   %s" % [i + 1, Hud.FIRST_ROUND[i]])
		_tips_text = "\n".join(tips) + "\nControls shows every key and button."
		records_label.text = _tips_text
		records_label.visible = true
		info_panel.visible = true
		return
	info_title.text = "YOUR RECORDS" if recs else "ROUND IN PROGRESS"
	if menu_mode == CHAMP_PAGE and recs:
		info_title.text = "YOUR CAREER"
	info_panel.visible = recs or res


## Round 63: a box for each player's name, under the PLAYERS row, shown on the
## free play page for two or more players. Typing saves as you go; Enter
## moves to the next box, and from the last back to Play.
func _build_names(v: VBoxContainer) -> void:
	names_box = HBoxContainer.new()
	names_box.add_theme_constant_override("separation", 10)
	names_box.custom_minimum_size = Vector2(580, 40)
	v.add_child(names_box)
	var cap := hud.label("NAMES", hud.f_cond_semi, 22, Hud.DIM)
	cap.custom_minimum_size = Vector2(176, 0)
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_child(cap)
	names_box.add_child(pad)
	var saved := Game.load_names()
	for i in Game.PLAYER_COUNTS.size():
		var e := LineEdit.new()
		e.custom_minimum_size = Vector2(128, 38)
		e.max_length = Game.NAME_MAX
		e.placeholder_text = "Player %d" % (i + 1)
		e.text = saved[i]
		e.add_theme_font_override("font", hud.f_cond_semi)
		e.add_theme_font_size_override("font_size", 21)
		e.add_theme_color_override("font_color", Hud.TEXT)
		e.add_theme_color_override("font_placeholder_color", Color(1, 1, 1, 0.38))
		e.add_theme_color_override("caret_color", Hud.ACCENT)
		for s in ["normal", "focus", "read_only"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(1, 1, 1, 0.10 if s == "focus" else 0.05)
			sb.set_corner_radius_all(Hud.RADIUS)
			sb.content_margin_left = 10
			sb.content_margin_right = 8
			if s == "focus":
				sb.border_width_bottom = 2
				sb.border_color = Hud.ACCENT
			e.add_theme_stylebox_override(s, sb)
		var idx := i
		e.text_changed.connect(func(t: String): Game.save_name(idx, t))
		e.text_submitted.connect(func(_t: String): _name_submitted(idx))
		e.focus_entered.connect(func(): sfx.play("ui_move", -10))
		names_box.add_child(e)
		name_edits.append(e)


func _name_submitted(i: int) -> void:
	var next := i + 1
	if next <= players and next < name_edits.size():
		name_edits[next].grab_focus()
		name_edits[next].caret_column = name_edits[next].text.length()
	else:
		play_btn.grab_focus()


## Only the rows that belong to the current page are shown; up/down skips the rest.
func _row_visible(key: String) -> bool:
	if menu_mode == RECORDS_PAGE:
		return key == "menu_mode"     # round 56: the Records page only reads
	match key:
		"course", "wind":
			return menu_mode != CHAMP_PAGE
		"tees":
			# Round 112: the range has its own tee line; the short game never uses a tee.
			return menu_mode in [PLAY_PAGE, MATCH_PAGE, CHALLENGE_PAGE, ROAM_PAGE]
		"mode":
			return menu_mode == PLAY_PAGE or menu_mode == MATCH_PAGE
		"rival":
			return menu_mode == MATCH_PAGE
		"ch_kind":
			return menu_mode == CHALLENGE_PAGE
		"players":
			return menu_mode == PLAY_PAGE
		"scoring":
			return menu_mode == PLAY_PAGE and players == 0     # Stableford is for one player
		"event", "length", "level":
			return menu_mode == CHAMP_PAGE
	return true


func _update_focus() -> void:
	var vis: Array[MenuRow] = []
	for r in rows:
		r.visible = _row_visible(r.key)
		if r.visible:
			vis.append(r)
	play_btn.visible = menu_mode != RECORDS_PAGE
	var first_btn: Control = play_btn if play_btn.visible else settings_btn
	names_box.visible = menu_mode == PLAY_PAGE and players > 0
	for i in name_edits.size():
		name_edits[i].visible = i <= players
		if not name_edits[i].visible and name_edits[i].has_focus():
			rows[5].grab_focus()
	if not play_btn.visible and play_btn.has_focus():
		vis[0].grab_focus()
	for i in vis.size():
		var prev: Control = vis[i - 1] if i > 0 else quit_btn
		var next: Control = vis[i + 1] if i < vis.size() - 1 else first_btn
		vis[i].focus_neighbor_top = vis[i].get_path_to(prev)
		vis[i].focus_neighbor_bottom = vis[i].get_path_to(next)
	if names_box.visible:
		# Down from PLAYERS goes to the first name, down from a name to the row after.
		var pi := vis.find(rows[5])
		if pi >= 0 and pi < vis.size() - 1:
			vis[pi].focus_neighbor_bottom = vis[pi].get_path_to(name_edits[0])
			vis[pi + 1].focus_neighbor_top = vis[pi + 1].get_path_to(name_edits[0])
			for i in players + 1:
				var e: LineEdit = name_edits[i]
				e.focus_neighbor_top = e.get_path_to(vis[pi])
				e.focus_neighbor_bottom = e.get_path_to(vis[pi + 1])
				e.focus_next = e.get_path_to(name_edits[i + 1] if i < players else vis[pi + 1])
				e.focus_previous = e.get_path_to(name_edits[i - 1] if i > 0 else vis[pi])
	play_btn.focus_neighbor_top = play_btn.get_path_to(vis[-1])
	quit_btn.focus_neighbor_top = quit_btn.get_path_to(vis[-1])
	play_btn.focus_neighbor_bottom = play_btn.get_path_to(vis[0])
	resume_btn.focus_neighbor_top = resume_btn.get_path_to(vis[-1])
	resume_btn.focus_neighbor_bottom = resume_btn.get_path_to(vis[0])
	settings_btn.focus_neighbor_top = settings_btn.get_path_to(vis[-1])
	settings_btn.focus_neighbor_bottom = settings_btn.get_path_to(vis[0])
	controls_btn.focus_neighbor_top = controls_btn.get_path_to(vis[-1])
	controls_btn.focus_neighbor_bottom = controls_btn.get_path_to(vis[0])
	# Left and right run along the buttons and wrap round.
	var btns: Array[Control] = []
	for b in [play_btn, resume_btn, settings_btn, controls_btn, quit_btn]:
		if b.visible:
			btns.append(b)
	for i in btns.size():
		btns[i].focus_neighbor_left = btns[i].get_path_to(btns[i - 1])
		btns[i].focus_neighbor_right = btns[i].get_path_to(btns[(i + 1) % btns.size()])
	quit_btn.focus_neighbor_bottom = quit_btn.get_path_to(vis[0])
	crowns_panel.visible = menu_mode == CHAMP_PAGE
	if mode_info:
		mode_info.text = MODE_INFO[menu_mode]
	_refresh_resume()


## Round 23: a Resume button and a line about the round when one is saved
## for this page (free play or championship).
func _refresh_resume() -> void:
	var d: Dictionary = {} if menu_mode > CHAMP_PAGE else _saved.get("champ" if menu_mode == CHAMP_PAGE else "play", {})
	resume_btn.visible = not d.is_empty()
	resume_label.visible = not d.is_empty()
	if not d.is_empty():
		resume_label.text = ("In progress: " + SavedRound.summary(d)).to_upper()
	if not resume_btn.visible and resume_btn.has_focus():
		play_btn.grab_focus()
	_refresh_info()


## Round 98: the weather shown behind the menu (Random shows clear).
func _bg_weather() -> int:
	return 0 if weather == WorldEnv.RANDOM_WEATHER else weather


## The course shown behind the menu.
func _bg_course() -> int:
	if menu_mode == CHAMP_PAGE:
		return int(Championship.EVENTS[champ_event]["course"])
	return course_i


func _refresh() -> void:
	_refresh_page()
	_refresh_info()


func _refresh_page() -> void:
	if menu_mode == CHAMP_PAGE:
		_refresh_championship()
		return
	if menu_mode == RECORDS_PAGE:
		_refresh_records()
		return
	detail.text = ""
	detail.visible = false
	var c := CourseCatalog.get_course(course_i)
	course_title.text = String(c["name"]).to_upper()
	course_tag.text = c["tagline"]
	var par := 0
	var yds := 0
	var hs: Array = c["holes"]
	var first := 9 if mode == 2 else 0
	var count := 18 if mode == 0 else 9
	for i in range(first, first + count):
		par += int(hs[i]["p"])
		yds += int(hs[i]["y"])
	course_info.text = ("PAR %d  ·  %s YARDS  ·  %s" % [par, _thousands(yds), MODES[mode]]).to_upper()
	if menu_mode == ROAM_PAGE:
		# Round 66: drive the course in a cart and play any hole you like.
		var p18 := 0
		var y18 := 0
		for hh in hs:
			p18 += int(hh["p"])
			y18 += int(hh["y"])
		course_info.text = "PAR %d  ·  %s YARDS  ·  18 HOLES" % [p18, _thousands(y18)]
		detail.visible = true
		detail.text = "Pull up at a tee to play the hole. Hold G and the cart drives itself to your ball; M opens the map to pick any hole."
		records_label.visible = false
		for r in rows:
			r.queue_redraw()
		return
	if menu_mode == RANGE_PAGE:
		# Round 112: the course's practice range.
		course_title.text = "DRIVING RANGE"
		course_tag.text = "%s practice ground" % c["name"]
		course_info.text = "TARGETS AT 50, 100, 150, 200, 250 AND 300 YARDS"
		records_label.visible = false
		for r in rows:
			r.queue_redraw()
		return
	if menu_mode == SHORT_PAGE:
		course_info.text = "100 YARDS  ·  50 YARDS  ·  CHIP  ·  PUTT  ·  ANY HOLE"
	if menu_mode == CHALLENGE_PAGE:
		# Round 53: the challenge's hole and your best there.
		var hk := Game.challenge_hole(c, ch_kind)
		course_info.text = ("Hole %d  ·  %s  ·  par %d  ·  %d yards" % [hk + 1, hs[hk]["n"], int(hs[hk]["p"]), int(hs[hk]["y"])]).to_upper()
		var cb := Records.challenge_best(ch_kind, course_i)
		detail.visible = true
		detail.text = ("Five balls from the tee. The closest to the pin counts; a ball has to finish on the green or the fringe." if ch_kind == 0 else "Five drives. The longest counts; a drive has to finish in the fairway or the first cut.") + ("  Your best here: %s." % Records.challenge_text(ch_kind, cb) if cb >= 0 else "")
		records_label.visible = false
		for r in rows:
			r.queue_redraw()
		return
	var lines: Array = []
	var cl: String = Records.course_line(_records, course_i)
	if cl != "":
		lines.append(cl)
	var career: String = Records.career_line(_records)
	if career != "":
		lines.append("Career: " + career)
	records_label.text = "\n".join(lines)
	records_label.visible = not lines.is_empty()
	for r in rows:
		r.queue_redraw()


## Round 56: everything you have done so far, on one page.
func _refresh_records() -> void:
	course_title.text = "RECORDS"
	course_tag.text = "Your best on every course, your career and the championships"
	var career: String = Records.career_line(_records)
	course_info.text = ("Career: " + career).to_upper() if career != "" else "NO ROUNDS YET"
	var lines: Array = []
	for i in CourseCatalog.course_count():
		var c := CourseCatalog.get_course(i)
		var bits: Array = []
		var cl: String = Records.course_line(_records, i)
		if cl != "":
			bits.append(cl)
		for k in Game.CHALLENGES.size():
			var cb := Records.challenge_best(k, i)
			if cb >= 0:
				bits.append("%s: %s" % [Game.CHALLENGES[k], Records.challenge_text(k, cb)])
		lines.append("%s:  %s" % [c["name"], "  ·  ".join(bits) if not bits.is_empty() else "nothing yet"])
	var rb := Records.range_best()     # round 112
	if rb > 0:
		lines.append("Driving range:  longest carry %d yds" % rb)
	lines.append("")
	var won: Array = progress.get("won", [])
	var best: Array = progress.get("best", [])
	for e in Championship.EVENTS.size():
		var w := int(won[e]) if e < won.size() else 0
		var b := int(best[e]) if e < best.size() else 0
		var t := "not played yet"
		if w > 0:
			t = "won %s" % ("once" if w == 1 else "%d times" % w)
		elif b == 999:
			t = "missed the cut"
		elif b > 0:
			t = "best finish %s" % _ordinal(b)
		lines.append("%s:  %s" % [Championship.EVENTS[e]["short"], t])
	if bool(progress.get("four_crowns", false)):
		lines.append("All Four Crowns won")
	# Round 62: achievements, the ones earned first.
	var got: Array = Records.achievements()
	var have: Array = []
	var todo: Array = []
	for a in Records.ACHIEVEMENTS:
		(have if got.has(a[0]) else todo).append(a[1])
	lines.append("")
	lines.append("Achievements: %d of %d" % [have.size(), Records.ACHIEVEMENTS.size()] + ("  ·  " + ", ".join(have) if not have.is_empty() else ""))
	if not todo.is_empty():
		lines.append("Still to earn: " + ", ".join(todo))
	detail.visible = true
	detail.text = "\n".join(lines)
	records_label.visible = false
	for r in rows:
		r.queue_redraw()


static func _ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suf]


func _refresh_championship() -> void:
	var ev: Dictionary = Championship.EVENTS[champ_event]
	var c := CourseCatalog.get_course(int(ev["course"]))
	course_title.text = String(ev["name"]).to_upper()
	course_tag.text = ev["tagline"]
	var par := 0
	var yds := 0
	for h in c["holes"]:
		par += int(h["p"])
		yds += int(h["y"])
	course_info.text = ("%s  ·  PAR %d  ·  %s YARDS" % [c["name"], par, _thousands(yds)]).to_upper()
	var career2: String = Records.career_line(_records)
	records_label.text = "Career: " + career2 if career2 != "" else ""
	records_label.visible = career2 != ""
	detail.visible = true
	detail.text = "%s %s" % [Championship.LENGTH_INFO[champ_length], Championship.LEVEL_INFO[champ_level]]
	for r in rows:
		r.queue_redraw()
	crowns_view.queue_redraw()


static func _thousands(n: int) -> String:
	var s := str(n)
	if s.length() > 3:
		s = s.substr(0, s.length() - 3) + "," + s.substr(s.length() - 3)
	return s


func value_text(key: String) -> String:
	match key:
		"course":
			return CourseCatalog.get_course(course_i)["name"]
		"mode":
			return MODES[mode]
		"quality":
			return QUALITY[quality + 1]
		"light":
			return LIGHT[light]
		"swing":
			return Game.SWING_LEVELS[swing]
		"wind":
			return Game.WIND_LEVELS[wind]
		"weather":
			return WorldEnv.WEATHER_CHOICES[weather]
		"tees":
			return ["Back (blue)", "Middle (white)", "Forward (red)"][tees]
		"rival":
			return Game.MATCH_RIVALS[rival][0]
		"ch_kind":
			return Game.CHALLENGES[ch_kind]
		"scoring":
			return Game.SCORING[scoring]
		"players":
			return Game.PLAYER_COUNTS[players]
		"menu_mode":
			return MENU_MODES[menu_mode]
		"event":
			return Championship.EVENTS[champ_event]["short"]
		"length":
			return Championship.LENGTHS[champ_length]
		"level":
			return Championship.LEVELS[champ_level]
	return ""


func change(key: String, step: int) -> void:
	match key:
		"course":
			course_i = (course_i + step + CourseCatalog.course_count()) % CourseCatalog.course_count()
			rebuild_t = 0.7
		"mode":
			mode = (mode + step + MODES.size()) % MODES.size()
		"quality":
			quality = (quality + 1 + step + QUALITY.size()) % QUALITY.size() - 1
		"rival":
			rival = (rival + step + Game.MATCH_RIVALS.size()) % Game.MATCH_RIVALS.size()
		"ch_kind":
			ch_kind = (ch_kind + step + Game.CHALLENGES.size()) % Game.CHALLENGES.size()
		"players":
			players = (players + step + Game.PLAYER_COUNTS.size()) % Game.PLAYER_COUNTS.size()
			var pcfg := ConfigFile.new()
			pcfg.load(Championship.SETTINGS)
			pcfg.set_value("play", "players", players)
			pcfg.save(Championship.SETTINGS)
			_update_focus()
		"scoring":
			scoring = (scoring + 1) % Game.SCORING.size()
			var scfg := ConfigFile.new()
			scfg.load(Championship.SETTINGS)
			scfg.set_value("play", "scoring", scoring)
			scfg.save(Championship.SETTINGS)
		"tees":
			tees = (tees + step + Game.TEE_LEVELS.size()) % Game.TEE_LEVELS.size()
			var tcfg := ConfigFile.new()
			tcfg.load(Championship.SETTINGS)
			tcfg.set_value("play", "tees", tees)
			tcfg.save(Championship.SETTINGS)
		"wind":
			wind = (wind + step + Game.WIND_LEVELS.size()) % Game.WIND_LEVELS.size()
			var wcfg := ConfigFile.new()
			wcfg.load(Championship.SETTINGS)
			wcfg.set_value("play", "wind", wind)
			wcfg.save(Championship.SETTINGS)
		"swing":
			swing = (swing + step + Game.SWING_LEVELS.size()) % Game.SWING_LEVELS.size()
			var cfg := ConfigFile.new()
			cfg.load(Championship.SETTINGS)
			cfg.set_value("play", "swing", swing)
			cfg.save(Championship.SETTINGS)
		"weather":
			var nw := WorldEnv.WEATHER_CHOICES.size()
			weather = (weather + step + nw) % nw
			Game.save_weather(weather)
			# The scenery behind the menu shows the chosen weather (Random: clear).
			rebuild_t = 0.7
		"light":
			light = (light + step + LIGHT.size()) % LIGHT.size()
			# The scenery behind the menu shows the chosen time of day.
			rebuild_t = 0.7
		"menu_mode":
			menu_mode = (menu_mode + step + MENU_MODES.size()) % MENU_MODES.size()
			_update_focus()
			if _bg_course() != built_course:
				rebuild_t = 0.7
		"event":
			var n := Championship.EVENTS.size()
			champ_event = (champ_event + step + n) % n
			rebuild_t = 0.7
		"length":
			champ_length = (champ_length + step + Championship.LENGTHS.size()) % Championship.LENGTHS.size()
		"level":
			champ_level = (champ_level + step + Championship.LEVELS.size()) % Championship.LEVELS.size()
	sfx.play("ui_move", -6)
	_refresh()


func _on_action(id: String) -> void:
	if id == "play":
		if menu_mode == RECORDS_PAGE:
			return
		sfx.play("ui_select", -4)
		if menu_mode == CHAMP_PAGE:
			play_championship.emit(champ_event, champ_length, champ_level, quality, light)
		elif menu_mode == RANGE_PAGE:
			driving_range.emit(course_i, quality, light)
		elif menu_mode == SHORT_PAGE:
			practice.emit(course_i, quality, light)
		elif menu_mode == MATCH_PAGE:
			match_play.emit(course_i, mode, quality, light, rival)
		elif menu_mode == CHALLENGE_PAGE:
			challenge.emit(course_i, quality, light, ch_kind)
		elif menu_mode == ROAM_PAGE:
			roam.emit(course_i, quality, light)
		else:
			play.emit(course_i, mode, quality, light)
	elif id == "resume":
		sfx.play("ui_select", -4)
		resume.emit("champ" if menu_mode == CHAMP_PAGE else "play", quality)
	elif id == "quit":
		get_tree().quit()
	elif id == "settings":
		sfx.play("ui_select", -4)
		hud.show_settings(true, true)
	elif id == "settings_back":
		sfx.play("ui_select", -4)
		hud.show_settings(false, true)
		settings_btn.grab_focus()
	elif id == "controls":
		_show_help(true)
	elif hud.apply_setting(id) >= 0:
		# Round 100: a Settings line (cart rides, replays, putting aids,
		# caddie tips, window, rumble); left and right step it either way.
		sfx.play("ui_select", -4)
	elif id.begins_with("vol:"):
		sfx.change_volume(id, hud)


## Round 54: Esc (or B / Back on a pad) leaves the Settings page.
## Round 100: and closes the controls card; on the menu itself it moves to
## Quit (press it to leave). H or X opens the controls card, F11 switches
## between fullscreen and a window.
func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("fullscreen"):
		hud.toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if hud.settings_open and (e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause")):
		_on_action("settings_back")
		get_viewport().set_input_as_handled()
		return
	if hud.settings_open or help_open:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return     # typing a name: H and X are letters
	if e.is_action_pressed("help"):
		_show_help(true)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause"):
		quit_btn.grab_focus()
		sfx.play("ui_move", -6)
		get_viewport().set_input_as_handled()


## While the controls card is up it takes every key and button: Esc, B,
## H, X, Enter, A or a click closes it.
func _input(e: InputEvent) -> void:
	if not help_open:
		return
	var close := e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause") or e.is_action_pressed("help") or e.is_action_pressed("ui_accept")
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
		close = true
	if close:
		_show_help(false)
	if e is InputEventKey or e is InputEventJoypadButton or e is InputEventMouseButton or e is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()


func _show_help(on: bool) -> void:
	if on == help_open:
		return
	help_open = on
	sfx.play("ui_select", -4)
	hud.layer = 20 if on else 5      # above the menu (10)
	help_dim.visible = on
	hud.show_help(on)
	if not on:
		controls_btn.grab_focus()


func _process(dt: float) -> void:
	if rebuild_t > 0.0:
		rebuild_t -= dt
		if rebuild_t <= 0.0:
			_build_background()


func _build_background() -> void:
	var bc := _bg_course()
	var bw := _bg_weather()
	if built_course == bc and built_light == light and built_weather == bw:
		return
	fade.visible = true
	var tw := create_tween()
	tw.tween_property(fade, "modulate:a", 1.0, 0.25)
	await tw.finished
	await get_tree().process_frame
	if world:
		world.queue_free()
	if env:
		env.queue_free()
	built_course = bc
	built_light = light
	built_weather = bw
	var c := CourseCatalog.get_course(bc)
	var lay := HoleLayout.new(bc, 0)
	world = HoleWorld.create(lay, 0)
	add_child(world)
	env = WorldEnv.create(c["theme"], 0, light, bw)
	add_child(env)
	sfx.set_rain(1.0 if bw == 3 else 0.0)
	world.set_wind(Vector2(0.6, 0.8), 6.0)
	sfx.set_daypart(light)   # round 96
	sfx.set_ambience(c["theme"]["ambience"])
	cam.terrain = world.terrain
	var g := lay.green_c
	cam.orbit_center = Vector3(g.x, world.terrain.height(g.x, g.y), g.y)
	cam.orbit_r = 70.0
	cam.orbit_h = 24.0
	cam.orbit_a = atan2(-lay.green_dir.y, -lay.green_dir.x) + 0.6
	cam.snap()
	await get_tree().process_frame
	var tw2 := create_tween()
	tw2.tween_property(fade, "modulate:a", 0.0, 0.8)
	tw2.tween_callback(func(): fade.visible = false)


class MenuRow extends Button:
	## One "CAPTION    < value >" line. Left/right (or clicking the arrows)
	## changes the value.
	var menu: StartMenu
	var key := ""
	var caption := ""

	func setup() -> void:
		focus_mode = Control.FOCUS_ALL
		flat = true
		var empty := StyleBoxEmpty.new()
		for s in ["normal", "hover", "pressed", "focus", "disabled"]:
			add_theme_stylebox_override(s, empty)
		# Round 63: hovering a row doesn't pull the cursor out of a name being typed.
		mouse_entered.connect(func(): if not get_viewport().gui_get_focus_owner() is LineEdit: grab_focus())
		focus_entered.connect(func(): queue_redraw())
		focus_exited.connect(func(): queue_redraw())

	func _gui_input(e: InputEvent) -> void:
		if e.is_action_pressed("ui_left") or e.is_action_pressed("ui_left2"):
			menu.change(key, -1)
			accept_event()
		elif e.is_action_pressed("ui_right") or e.is_action_pressed("ui_right2"):
			menu.change(key, 1)
			accept_event()
		elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			menu.change(key, -1 if e.position.x < size.x * 0.62 else 1)
			accept_event()
		elif e.is_action_pressed("ui_accept"):
			menu.change(key, 1)
			accept_event()
		elif e.is_action_pressed("ui_up2") or e.is_action_pressed("ui_down2"):
			# Round 100: W and S move between the rows too, like the arrows.
			var n := get_node_or_null(focus_neighbor_top if e.is_action_pressed("ui_up2") else focus_neighbor_bottom) as Control
			if n:
				n.grab_focus()
			accept_event()

	func _draw() -> void:
		var hud := menu.hud
		var focused := has_focus()
		if focused:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(1, 1, 1, 0.08)
			sb.set_corner_radius_all(Hud.RADIUS)
			draw_style_box(sb, Rect2(Vector2.ZERO, size))
			draw_rect(Rect2(0, 0, 4, size.y), Hud.ACCENT)
		var y := size.y * 0.5 + 9
		draw_string(hud.f_cond_semi, Vector2(24, y), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Hud.ACCENT if focused else Hud.DIM)
		var val := menu.value_text(key)
		var x0 := 200.0
		var x1 := size.x - 24.0
		var col := Hud.TEXT if focused else Color(1, 1, 1, 0.8)
		draw_string(hud.f_cond, Vector2(x0, y + 1), "<", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(col, 0.6))
		draw_string(hud.f_cond, Vector2(x0 + 26, y + 1), val.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, x1 - x0 - 52, 28, col)
		draw_string(hud.f_cond, Vector2(x1 - 14, y + 1), ">", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(col, 0.6))


class CrownsCard extends Control:
	## The Four Crowns: one crown per championship, gold once you have won it,
	## with your best finish. The selected event is highlighted.
	var menu: StartMenu

	func _draw() -> void:
		var hud := menu.hud
		var prog: Dictionary = menu.progress
		var won: Array = prog.get("won", [0, 0, 0, 0])
		var best: Array = prog.get("best", [0, 0, 0, 0])
		var held := 0
		for w in won:
			if int(w) > 0:
				held += 1
		draw_string(hud.f_cond, Vector2(0, 34), "THE FOUR CROWNS", HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Hud.TEXT)
		var status := "GRAND SLAM: ALL FOUR HELD" if held == 4 else "%d OF 4 WON" % held
		draw_string(hud.f_cond_semi, Vector2(0, 34), status, HORIZONTAL_ALIGNMENT_RIGHT, size.x, 21, Hud.ACCENT if held > 0 else Hud.DIM)
		for i in Championship.EVENTS.size():
			var y := 62.0 + i * 58.0
			var ev: Dictionary = Championship.EVENTS[i]
			var sel := i == menu.champ_event
			if sel:
				var sb := StyleBoxFlat.new()
				sb.bg_color = Color(1, 1, 1, 0.07)
				sb.set_corner_radius_all(Hud.RADIUS)
				draw_style_box(sb, Rect2(-8, y - 4, size.x + 16, 54))
			var w := int(won[i]) if i < won.size() else 0
			BroadcastHud.draw_crown(self, Vector2(26, y + 23), 38.0, w > 0)
			draw_string(hud.f_cond_semi, Vector2(62, y + 22), String(ev["name"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 62, 22, Hud.TEXT if sel else Color(1, 1, 1, 0.8))
			var line := "%s  ·  %s" % [CourseCatalog.get_course(int(ev["course"]))["name"], Championship.best_text(int(best[i]) if i < best.size() else 0)]
			if w > 1:
				line += " ×%d" % w
			draw_string(hud.f_reg, Vector2(62, y + 44), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 62, 17, Hud.ACCENT if w > 0 else Hud.DIM)
