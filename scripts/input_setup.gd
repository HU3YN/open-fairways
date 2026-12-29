class_name InputSetup
extends RefCounted
## Creates every input action in code so keyboard, mouse and gamepad all
## work without editing project settings.

static func setup() -> void:
	_action("swing", [_key(KEY_SPACE), _mouse(MOUSE_BUTTON_LEFT), _pad(JOY_BUTTON_A)])
	_action("aim_left", [_key(KEY_A), _key(KEY_LEFT), _pad(JOY_BUTTON_DPAD_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_action("aim_right", [_key(KEY_D), _key(KEY_RIGHT), _pad(JOY_BUTTON_DPAD_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)])
	_action("club_prev", [_key(KEY_Q), _mouse(MOUSE_BUTTON_WHEEL_UP), _pad(JOY_BUTTON_LEFT_SHOULDER)])
	_action("club_next", [_key(KEY_E), _mouse(MOUSE_BUTTON_WHEEL_DOWN), _pad(JOY_BUTTON_RIGHT_SHOULDER)])
	_action("spin_up", [_key(KEY_W), _key(KEY_UP), _pad(JOY_BUTTON_DPAD_UP)])
	_action("spin_down", [_key(KEY_S), _key(KEY_DOWN), _pad(JOY_BUTTON_DPAD_DOWN)])
	_action("landing_view", [_key(KEY_C), _pad(JOY_BUTTON_Y)])
	_action("caddie_tips", [_key(KEY_T), _pad(JOY_BUTTON_RIGHT_STICK)])
	_action("mulligan", [_key(KEY_M)])
	_action("replay", [_key(KEY_R), _pad(JOY_BUTTON_B)])
	_action("gimme", [_key(KEY_G), _pad(JOY_BUTTON_LEFT_STICK)])
	_action("yardages", [_key(KEY_V), _axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_action("unplayable", [_key(KEY_U)])
	_action("pick_up", [_key(KEY_K)])
	_action("shot_type", [_key(KEY_F), _axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_action("shape_draw", [_key(KEY_Z), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_action("shape_fade", [_key(KEY_X), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_action("scorecard", [_key(KEY_TAB), _pad(JOY_BUTTON_BACK)])
	_action("help", [_key(KEY_H), _key(KEY_F1), _pad(JOY_BUTTON_X)])
	_action("pause", [_key(KEY_ESCAPE), _key(KEY_P), _pad(JOY_BUTTON_START)])
	_action("fullscreen", [_key(KEY_F11)])
	# Round 82: Free roam, while driving the cart: the course map, the
	# horn, and hold to have the cart drive itself to your ball. (The pad
	# buttons are the club buttons and the gimme click, which do nothing
	# while you drive.)
	_action("roam_map", [_key(KEY_M), _pad(JOY_BUTTON_LEFT_STICK)])
	_action("horn", [_key(KEY_B), _pad(JOY_BUTTON_LEFT_SHOULDER)])
	_action("cart_auto", [_key(KEY_G), _pad(JOY_BUTTON_RIGHT_SHOULDER)])
	# Round 100: A presses the focused menu button and B backs out, as on
	# any console (Godot's own ui_accept and ui_cancel have no pad buttons).
	_action("ui_accept", [_pad(JOY_BUTTON_A)])
	_action("ui_cancel", [_pad(JOY_BUTTON_B)])
	_action("ui_left2", [_key(KEY_A), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_action("ui_right2", [_key(KEY_D), _axis(JOY_AXIS_LEFT_X, 1.0)])
	_action("ui_up2", [_key(KEY_W), _axis(JOY_AXIS_LEFT_Y, -1.0)])
	_action("ui_down2", [_key(KEY_S), _axis(JOY_AXIS_LEFT_Y, 1.0)])


static func _action(n: String, events: Array) -> void:
	if not InputMap.has_action(n):
		InputMap.add_action(n, 0.35)
	for e in events:
		InputMap.action_add_event(n, e)


static func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


static func _mouse(b: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = b
	return e


static func _pad(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


static func _axis(a: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	return e
