class_name RoundStatsView
extends Control
## Draws a RoundStats summary: the strokes-gained split with a small bar for
## each part (green when you gained, red when you lost) and a line of the
## classic stats. Used on the free-play end screen (hud.gd) and the
## championship results card (results_screen.gd).

const W := 780.0
const H := 168.0

var hud: Hud
var data := {}
var t := 0.0      # grows from 0 when shown: the bars sweep out


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_stats(d: Dictionary) -> void:
	data = d
	t = 0.0
	visible = not d.is_empty() and int(d.get("holes", 0)) > 0
	queue_redraw()


func _process(dt: float) -> void:
	if visible and t < 1.0:
		t = minf(t + dt * 1.6, 1.0)
		queue_redraw()


func _draw() -> void:
	if data.is_empty():
		return
	var f: Font = hud.f_cond_semi
	var fb: Font = hud.f_cond
	draw_string(fb, Vector2(0, 22), "YOUR ROUND", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Hud.ACCENT)
	var hw := fb.get_string_size("YOUR ROUND", HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	draw_string(f, Vector2(hw + 14, 21), "STROKES GAINED  ·  VS THE FIELD'S AVERAGE", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Hud.DIM)
	var sg: Dictionary = data.get("sg", {})
	var cols := [["OFF THE TEE", sg.get("ott", 0.0)], ["APPROACH", sg.get("app", 0.0)],
		["AROUND GREEN", sg.get("arg", 0.0)], ["PUTTING", sg.get("putt", 0.0)], ["TOTAL", data.get("sg_total", 0.0)]]
	var cw := W / cols.size()
	var ease := 1.0 - pow(1.0 - t, 3.0)
	for i in cols.size():
		var x := i * cw
		var v: float = cols[i][1]
		var last := i == cols.size() - 1
		if last:
			draw_rect(Rect2(x - 6, 32, cw + 6, 82), Color(1, 1, 1, 0.05))
		draw_string(f, Vector2(x, 52), String(cols[i][0]), HORIZONTAL_ALIGNMENT_LEFT, cw - 10, 16, Hud.DIM)
		var col := Hud.GOOD if v > 0.05 else (Hud.BAD if v < -0.05 else Hud.TEXT)
		draw_string(fb, Vector2(x, 86), RoundStats.sg_text(v), HORIZONTAL_ALIGNMENT_LEFT, -1, 32 if last else 30, col)
		# Bar: centre line, then out to the right (gained) or left (lost).
		var bx := x + cw * 0.5 - 8.0
		var half := cw * 0.5 - 14.0
		var by := 100.0
		draw_rect(Rect2(x, by, cw - 16.0, 5), Color(1, 1, 1, 0.08))
		draw_rect(Rect2(bx - 0.5, by - 2, 1, 9), Color(1, 1, 1, 0.35))
		var len := clampf(absf(v) / 3.0, 0.0, 1.0) * half * ease
		if v >= 0.0:
			draw_rect(Rect2(bx, by, len, 5), col)
		else:
			draw_rect(Rect2(bx - len, by, len, 5), col)
	draw_line(Vector2(0, 124), Vector2(W, 124), Color(1, 1, 1, 0.12), 1.0)
	var fw: Array = data.get("fairways", [0, 0])
	var gi: Array = data.get("gir", [0, 0])
	var items := [
		["FAIRWAYS", "%d/%d" % [fw[0], fw[1]] if int(fw[1]) > 0 else "-"],
		["GREENS", "%d/%d" % [gi[0], gi[1]]],
		["PUTTS", str(data.get("putts", 0))],
		["DRIVING", ("%d YDS" % int(data.get("drive_avg", 0))) if int(data.get("drive_avg", 0)) > 0 else "-"],
		["LONGEST", ("%d YDS" % int(data.get("drive_long", 0))) if int(data.get("drive_long", 0)) > 0 else "-"],
		["PENALTIES", str(data.get("penalties", 0))],
	]
	var x := 0.0
	for it in items:
		var lw := f.get_string_size(String(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(f, Vector2(x, 154), String(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Hud.DIM)
		draw_string(fb, Vector2(x + lw + 7, 155), String(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Hud.TEXT)
		x += lw + 7 + fb.get_string_size(String(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 22.0
