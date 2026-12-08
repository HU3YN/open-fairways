class_name StartMenu
extends Node3D
## The first screen: pick a course, how many holes and the graphics level,
## then Play. Behind it the first hole of the chosen course slowly turns.
## Keyboard: up/down to move, left/right to change, Enter or Space to play.
## Gamepad: D-pad or stick, A to play. Mouse: click the arrows or rows.

signal play(course: int, mode: int, quality: int)

const MODES := ["18 holes", "Front 9", "Back 9"]
const QUALITY := ["Balanced", "High", "Ultra"]

var course_i := 0
var mode := 0
var quality := 1
var hud: Hud           # only used for fonts and button styling
var ui: CanvasLayer
var rows: Array[MenuRow] = []
var course_title: Label
var course_tag: Label
var course_info: Label
var play_btn: Button
var cam: CameraRig
var world: HoleWorld
var env: WorldEnv
var built_course := -1
var rebuild_t := -1.0
var fade: ColorRect
var sfx: Sfx


func _ready() -> void:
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
	v.offset_top = -380
	v.offset_right = 860
	v.offset_bottom = 360
	v.add_theme_constant_override("separation", 10)
	ui.add_child(v)

	var kicker := hud.label("A GOLF GAME", hud.f_cond_semi, 24, Hud.ACCENT)
	v.add_child(kicker)
	var title := hud.label("OPEN FAIRWAYS", hud.f_cond, 112)
	v.add_child(title)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	v.add_child(gap)

	course_title = hud.label("", hud.f_cond, 46)
	v.add_child(course_title)
	course_tag = hud.label("", hud.f_med, 23, Hud.DIM)
	v.add_child(course_tag)
	course_info = hud.label("", hud.f_cond_semi, 23, Hud.ACCENT)
	v.add_child(course_info)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 18)
	v.add_child(gap2)

	for spec in [["COURSE", "course"], ["HOLES", "mode"], ["GRAPHICS", "quality"]]:
		var r := MenuRow.new()
		r.menu = self
		r.key = spec[1]
		r.caption = spec[0]
		r.custom_minimum_size = Vector2(580, 62)
		v.add_child(r)
		r.setup()
		rows.append(r)

	var gap3 := Control.new()
	gap3.custom_minimum_size = Vector2(0, 14)
	v.add_child(gap3)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	v.add_child(hb)
	play_btn = hud.button("Play", "play", hb, true)
	play_btn.custom_minimum_size = Vector2(280, 62)
	var quit_btn := hud.button("Quit", "quit", hb)
	quit_btn.custom_minimum_size = Vector2(160, 62)
	hud.menu_action.connect(_on_action)

	# Focus order: rows then Play.
	for i in rows.size():
		var prev: Control = rows[i - 1] if i > 0 else quit_btn
		var next: Control = rows[i + 1] if i < rows.size() - 1 else play_btn
		rows[i].focus_neighbor_top = rows[i].get_path_to(prev)
		rows[i].focus_neighbor_bottom = rows[i].get_path_to(next)
	play_btn.focus_neighbor_top = play_btn.get_path_to(rows[-1])
	quit_btn.focus_neighbor_top = quit_btn.get_path_to(rows[-1])
	play_btn.focus_neighbor_bottom = play_btn.get_path_to(rows[0])

	var help := hud.label("UP / DOWN  CHOOSE      LEFT / RIGHT  CHANGE      ENTER  PLAY      F11  FULLSCREEN", hud.f_cond_semi, 21, Color(1, 1, 1, 0.6))
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.offset_left = 110
	help.offset_top = -70
	ui.add_child(help)

	fade = ColorRect.new()
	fade.color = Color(0.035, 0.045, 0.05)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(fade)
	play_btn.grab_focus()


func _refresh() -> void:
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
	for r in rows:
		r.queue_redraw()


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
			return QUALITY[quality]
	return ""


func change(key: String, step: int) -> void:
	match key:
		"course":
			course_i = (course_i + step + CourseCatalog.course_count()) % CourseCatalog.course_count()
			rebuild_t = 0.7
		"mode":
			mode = (mode + step + MODES.size()) % MODES.size()
		"quality":
			quality = (quality + step + QUALITY.size()) % QUALITY.size()
	sfx.play("ui_move", -6)
	_refresh()


func _on_action(id: String) -> void:
	if id == "play":
		sfx.play("ui_select", -4)
		play.emit(course_i, mode, quality)
	elif id == "quit":
		get_tree().quit()


func _process(dt: float) -> void:
	if rebuild_t > 0.0:
		rebuild_t -= dt
		if rebuild_t <= 0.0:
			_build_background()


func _build_background() -> void:
	if built_course == course_i:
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
	built_course = course_i
	var c := CourseCatalog.get_course(course_i)
	var lay := HoleLayout.new(course_i, 0)
	world = HoleWorld.create(lay, 0)
	add_child(world)
	env = WorldEnv.create(c["theme"], 0)
	add_child(env)
	world.set_wind(Vector2(0.6, 0.8), 6.0)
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
		mouse_entered.connect(func(): grab_focus())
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

	func _draw() -> void:
		var hud := menu.hud
		var focused := has_focus()
		if focused:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(1, 1, 1, 0.08)
			sb.set_corner_radius_all(5)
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
