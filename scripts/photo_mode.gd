class_name PhotoMode
extends Node
## Round 59: photo mode. From the pause menu: the moment stays frozen (the
## game is still paused), the HUD hides and the camera flies free.
##   Keys:  WASD or arrows move, Q / E down and up, Shift faster,
##          drag with the mouse (either button) to look, wheel to zoom,
##          H hides the help line, Esc (or Start / B) goes back.
##   Pad:   left stick moves, right stick looks, LT / RT down and up,
##          LB / RB zoom.
## It stays within reach of where it started and above the ground.

signal done

const SPEED := 6.0          # metres a second
const FAST := 3.0           # Shift multiplies by this
const LOOK := 0.0035        # radians per pixel of mouse
const PAD_LOOK := 1.8       # radians a second at full stick
const REACH := 80.0         # metres from the start, along the ground
const TOP := 60.0           # metres above the start
const FOV_MIN := 15.0
const FOV_MAX := 80.0

var cam: Camera3D
var terrain: Terrain
var hud: Hud
var active := false
var _start := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _fov0 := 52.0
var _xf0 := Transform3D.IDENTITY
var _layer: CanvasLayer
var _hint: PanelContainer
var _keys: Label
const KEYS_SHORT := "WASD  move   ·   drag  look   ·   Esc  back   ·   H  more"
const KEYS_PAD := "Sticks  move, look   ·   LB/RB  zoom   ·   B  back"
const KEYS_ALL := "WASD move  ·  drag to look  ·  Q/E down and up  ·  wheel zoom  ·  Shift faster  ·  H hide this  ·  Esc back"
var _drag := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 30
	_layer.visible = false
	add_child(_layer)
	# Round 86: the HUD's hint bar look (Barlow, a soft dark pill), with the
	# mode's name in gold ahead of its keys.
	_hint = PanelContainer.new()
	_hint.add_theme_stylebox_override("panel", Hud.pill_style(Color(Hud.PANEL, 0.62), Color(0, 0, 0, 0), 22.0, 5.0))
	_hint.anchor_left = 0.5
	_hint.anchor_right = 0.5
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -12
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	_hint.add_child(h)
	var t := Label.new()
	t.text = "PHOTO MODE"
	t.add_theme_font_override("font", load("res://fonts/BarlowCondensed-Bold.ttf"))
	t.add_theme_font_size_override("font_size", 22)
	t.add_theme_color_override("font_color", Hud.ACCENT)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(t)
	var k := Label.new()
	k.text = KEYS_SHORT
	k.add_theme_font_override("font", load("res://fonts/Barlow-Medium.ttf"))
	k.add_theme_font_size_override("font_size", 18)
	k.add_theme_color_override("font_color", Color(Hud.TEXT, 0.88))
	k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(k)
	_keys = k
	_layer.add_child(_hint)


func start(p_cam: Camera3D, p_terrain: Terrain, p_hud: Hud) -> void:
	cam = p_cam
	terrain = p_terrain
	hud = p_hud
	active = true
	_xf0 = cam.global_transform
	_fov0 = cam.fov
	_start = cam.global_position
	var fwd := -cam.global_transform.basis.z
	_yaw = atan2(-fwd.x, -fwd.z)
	_pitch = asin(clampf(fwd.y, -1.0, 1.0))
	if cam.has_method("set_frozen"):
		cam.call("set_frozen", true)
	hud.visible = false
	_layer.visible = true
	_hint.visible = true
	_keys.text = KEYS_PAD if hud.pad_prompts else KEYS_SHORT     # round 110
	_hint.reset_size()
	_hint.offset_left = 0
	_hint.offset_right = 0
	_apply()


func stop() -> void:
	if not active:
		return
	active = false
	_drag = false
	cam.global_transform = _xf0
	cam.fov = _fov0
	if cam.has_method("set_frozen"):
		cam.call("set_frozen", false)
	hud.visible = true
	_layer.visible = false
	done.emit()


func _unhandled_input(e: InputEvent) -> void:
	if not active:
		return
	if e.is_action_pressed("pause") or e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		stop()
		return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_drag = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam.fov = clampf(cam.fov - 2.5, FOV_MIN, FOV_MAX)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam.fov = clampf(cam.fov + 2.5, FOV_MIN, FOV_MAX)
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseMotion and _drag:
		var mm := e as InputEventMouseMotion
		_yaw -= mm.relative.x * LOOK
		_pitch = clampf(_pitch - mm.relative.y * LOOK, -1.45, 1.45)
		_apply()
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_H:
		# Round 110: H steps from the short line to every key, then to
		# nothing, then back.
		if not _hint.visible:
			_hint.visible = true
			_keys.text = KEYS_SHORT
		elif _keys.text == KEYS_SHORT:
			_keys.text = KEYS_ALL
		else:
			_hint.visible = false
		_hint.reset_size()
		_hint.offset_left = 0
		_hint.offset_right = 0
		get_viewport().set_input_as_handled()
	elif e is InputEventKey or e is InputEventJoypadButton:
		get_viewport().set_input_as_handled()     # nothing else reacts while it's up


func _process(dt: float) -> void:
	if not active:
		return
	dt = minf(dt, 0.1)
	var mv := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		mv.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		mv.z += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		mv.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		mv.x += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		mv.y += 1.0
	if Input.is_physical_key_pressed(KEY_Q):
		mv.y -= 1.0
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var p: int = pads[0]
		var lx := _dz(Input.get_joy_axis(p, JOY_AXIS_LEFT_X))
		var ly := _dz(Input.get_joy_axis(p, JOY_AXIS_LEFT_Y))
		mv.x += lx
		mv.z += ly
		mv.y += Input.get_joy_axis(p, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(p, JOY_AXIS_TRIGGER_LEFT)
		_yaw -= _dz(Input.get_joy_axis(p, JOY_AXIS_RIGHT_X)) * PAD_LOOK * dt
		_pitch = clampf(_pitch - _dz(Input.get_joy_axis(p, JOY_AXIS_RIGHT_Y)) * PAD_LOOK * dt, -1.45, 1.45)
		if Input.is_joy_button_pressed(p, JOY_BUTTON_LEFT_SHOULDER):
			cam.fov = clampf(cam.fov + 30.0 * dt, FOV_MIN, FOV_MAX)
		if Input.is_joy_button_pressed(p, JOY_BUTTON_RIGHT_SHOULDER):
			cam.fov = clampf(cam.fov - 30.0 * dt, FOV_MIN, FOV_MAX)
		if Input.is_joy_button_pressed(p, JOY_BUTTON_B) or Input.is_joy_button_pressed(p, JOY_BUTTON_START):
			if _pad_armed:
				stop()
				return
		else:
			_pad_armed = true
	if mv != Vector3.ZERO:
		var fast := FAST if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0
		var basis := Basis(Vector3.UP, _yaw)
		move(basis * Vector3(mv.x, 0.0, mv.z) * SPEED * fast * dt + Vector3.UP * mv.y * SPEED * 0.6 * fast * dt)
	_apply()


var _pad_armed := false


func _dz(v: float) -> float:
	return 0.0 if absf(v) < 0.18 else v


## Moves the camera by d, kept near the start and above the ground.
func move(d: Vector3) -> void:
	var p := cam.global_position + d
	var flat := Vector2(p.x - _start.x, p.z - _start.z)
	if flat.length() > REACH:
		flat = flat.normalized() * REACH
		p.x = _start.x + flat.x
		p.z = _start.z + flat.y
	var g := terrain.height(p.x, p.z) if terrain else -1e9
	p.y = clampf(p.y, g + 0.3, _start.y + TOP)
	cam.global_position = p


func _apply() -> void:
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	cam.global_transform = Transform3D(b, cam.global_position)
