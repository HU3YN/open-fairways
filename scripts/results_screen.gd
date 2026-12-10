class_name ResultsScreen
extends Control
## The card shown at the end of a championship round or event: final
## standings, your finish and, if you won, the trophy (the trophy itself is
## a 3D model on a podium that game.gd puts in the world; this card sits on
## the left so the trophy shows on the right). Winning all four events
## adds the Four Crowns banner.

var hud: Hud
var box: VBoxContainer
var kicker: Label
var title: Label
var sub: Label
var table: Standings
var crowns: CrownStrip
var stats_panel: PanelContainer
var stats: RoundStatsView
var banner: PanelContainer
var banner_sub: Label
var buttons: HBoxContainer


func setup(p_hud: Hud) -> void:
	hud = p_hud
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Dark fade on the left so the card reads over the course.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.03, 0.04, 0.045, 0.85))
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
	shade.anchor_right = 0.6
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	box = VBoxContainer.new()
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = 90
	box.offset_right = 900
	box.offset_top = -470
	box.offset_bottom = 470
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	kicker = hud.label("", hud.f_cond_semi, 24, Hud.ACCENT)
	box.add_child(kicker)
	title = hud.outlined(hud.label("", hud.f_cond, 84), 8)
	box.add_child(title)
	sub = hud.label("", hud.f_cond_semi, 27, Hud.TEXT)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(780, 0)
	box.add_child(sub)
	banner = hud.panel(Color(Hud.ACCENT, 0.95), 6, 16)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 0)
	banner.add_child(bv)
	bv.add_child(hud.label("THE FOUR CROWNS", hud.f_cond, 44, Color(0.08, 0.07, 0.04)))
	banner_sub = hud.label("", hud.f_cond_semi, 23, Color(0.12, 0.1, 0.05))
	bv.add_child(banner_sub)
	box.add_child(banner)
	var tp := hud.panel(Color(0.05, 0.06, 0.065, 0.92), 8, 18, true)
	box.add_child(tp)
	table = Standings.new()
	table.hud = hud
	tp.add_child(table)
	# Your round in numbers (round_stats.gd): strokes gained and the classic
	# stats, under the standings.
	stats_panel = hud.panel(Color(0.05, 0.06, 0.065, 0.92), 8, 16, true)
	stats = RoundStatsView.new()
	stats.hud = hud
	stats_panel.add_child(stats)
	box.add_child(stats_panel)
	crowns = CrownStrip.new()
	crowns.hud = hud
	crowns.custom_minimum_size = Vector2(780, 92)
	box.add_child(crowns)
	buttons = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 14)
	box.add_child(buttons)
	visible = false


## data: kicker, title, title_col, sub, rows, player_row, crowns (Array of
## bools), crown_names, four_new (bool), buttons ([[text, id, primary], ...]).
func show_results(data: Dictionary) -> void:
	kicker.text = String(data.get("kicker", "")).to_upper()
	title.text = String(data.get("title", "")).to_upper()
	title.add_theme_color_override("font_color", data.get("title_col", Hud.TEXT))
	sub.text = data.get("sub", "")
	stats.show_stats(data.get("stats", {}))
	stats_panel.visible = stats.visible
	# Keep the card inside a 16:9 screen: fewer standings rows with the stats.
	table.max_rows = 7 if stats.visible else 10
	table.rows = data.get("rows", [])
	table.player_row = data.get("player_row", {})
	table.update_size()
	table.queue_redraw()
	crowns.lit = data.get("crowns", [])
	crowns.names = data.get("crown_names", [])
	crowns.visible = not crowns.lit.is_empty()
	crowns.queue_redraw()
	banner.visible = data.get("four_new", false)
	banner_sub.text = "Grand slam! You have won all four championships."
	for c in buttons.get_children():
		c.queue_free()
	var first: Button = null
	for b in data.get("buttons", []):
		var btn := hud.button(b[0], b[1], buttons, b[2])
		btn.custom_minimum_size = Vector2(300, 58)
		if first == null:
			first = btn
	visible = true
	if first:
		first.grab_focus()


class Standings extends Control:
	var hud: Hud
	var rows: Array = []
	var player_row: Dictionary = {}
	var max_rows := 10
	const RH := 36.0
	const W := 760.0

	func _shown() -> Array:
		var s: Array = rows.slice(0, max_rows)
		if not player_row.is_empty() and not s.has(player_row):
			s.append(player_row)
		return s

	func update_size() -> void:
		custom_minimum_size = Vector2(W, 40.0 + _shown().size() * RH + 6.0)
		size = custom_minimum_size

	func _draw() -> void:
		var f: Font = hud.f_cond_semi
		var fb: Font = hud.f_cond
		draw_string(f, Vector2(8, 26), "POS", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Hud.DIM)
		draw_string(f, Vector2(86, 26), "PLAYER", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Hud.DIM)
		var cols := ["R1", "R2", "R3", "R4", "TOT"]
		for i in cols.size():
			draw_string(f, Vector2(W - 330 + i * 66, 26), cols[i], HORIZONTAL_ALIGNMENT_CENTER, 60, 18, Hud.ACCENT if i == 4 else Hud.DIM)
		var y := 40.0
		var shown := _shown()
		for i in shown.size():
			var r: Dictionary = shown[i]
			var me: bool = r.get("player", false)
			if i == shown.size() - 1 and i >= max_rows:
				draw_line(Vector2(0, y + 1), Vector2(W, y + 1), Color(1, 1, 1, 0.14), 1.0)
			if me:
				draw_rect(Rect2(0, y, W, RH), Color(Hud.ACCENT, 0.2))
			elif i % 2 == 0:
				draw_rect(Rect2(0, y, W, RH), Color(1, 1, 1, 0.035))
			var base := y + RH * 0.5 + 8.0
			var col := Hud.ACCENT if me else Hud.TEXT
			draw_string(fb, Vector2(8, base), String(r["pos_text"]), HORIZONTAL_ALIGNMENT_LEFT, 70, 23, col)
			var nm := String(r.get("full", r["name"])).to_upper()
			draw_string(f, Vector2(86, base), nm, HORIZONTAL_ALIGNMENT_LEFT, W - 430, 23, col)
			var cc := String(r.get("cc", ""))
			if cc != "":
				draw_string(f, Vector2(W - 380, base), cc, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Hud.DIM)
			var rd: Array = r.get("rounds", [])
			for k in 4:
				var t := "-"
				if k < rd.size():
					t = Hud.to_par_text(int(rd[k]))
				draw_string(f, Vector2(W - 330 + k * 66, base), t, HORIZONTAL_ALIGNMENT_CENTER, 60, 21, Hud.DIM)
			var tot := int(r["total"])
			var tcol := Color(0.98, 0.42, 0.36) if tot < 0 else Hud.TEXT
			draw_string(fb, Vector2(W - 330 + 4 * 66, base), Hud.to_par_text(tot), HORIZONTAL_ALIGNMENT_CENTER, 60, 25, tcol)
			y += RH


class CrownStrip extends Control:
	## Four crowns in a row, gold for each championship won.
	var hud: Hud
	var lit: Array = []
	var names: Array = []

	func _draw() -> void:
		if lit.is_empty():
			return
		var n := lit.size()
		var held := 0
		for l in lit:
			if l:
				held += 1
		draw_string(hud.f_cond_semi, Vector2(0, 20), "THE FOUR CROWNS  ·  %d OF %d" % [held, n], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Hud.ACCENT if held == n else Hud.DIM)
		var cw := 190.0
		for i in n:
			var cx := i * cw + 30.0
			BroadcastHud.draw_crown(self, Vector2(cx, 56), 40.0, lit[i])
			var nm := String(names[i]) if i < names.size() else ""
			draw_string(hud.f_cond_semi, Vector2(cx + 28, 52), nm.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, cw - 60, 17, Hud.TEXT if lit[i] else Hud.DIM)
			draw_string(hud.f_cond_semi, Vector2(cx + 28, 72), "WON" if lit[i] else "NOT YET", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Hud.ACCENT if lit[i] else Color(1, 1, 1, 0.35))
