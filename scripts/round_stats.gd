class_name RoundStats
extends RefCounted
## Shot-by-shot record of your round, for the stats on the results screens:
## fairways hit, greens in regulation, putts, driving distance, penalties,
## and a simple "strokes gained" split (off the tee, approach, around the
## green, putting).
##
## Strokes gained compares each shot with how many strokes a strong player
## needs on average from where it started and from where it finished:
##     gained = expected(before) - expected(after) - 1 (- penalty strokes)
## The expected-strokes tables below are rounded figures of the kind
## published for professional golf (by distance and lie). Positive numbers
## mean better than that baseline.
##
## game.gd calls shot_start() at impact, shot_end() when the ball stops and
## hole_done() when the hole is finished.

const YD := 1.0936

# [yards, expected strokes] from each lie (green: [feet, strokes]).
const TEE := [[100, 2.92], [120, 2.99], [140, 2.97], [160, 2.99], [180, 3.05], [200, 3.12], [220, 3.17],
	[240, 3.25], [260, 3.45], [280, 3.65], [300, 3.71], [320, 3.79], [340, 3.86], [360, 3.92], [380, 3.96],
	[400, 3.99], [420, 4.02], [440, 4.08], [460, 4.17], [480, 4.28], [500, 4.41], [520, 4.54], [540, 4.65],
	[560, 4.69], [580, 4.74], [600, 4.82], [650, 5.0]]
const FAIRWAY := [[2, 1.75], [5, 1.95], [10, 2.18], [20, 2.40], [30, 2.52], [40, 2.60], [50, 2.66], [60, 2.70],
	[80, 2.75], [100, 2.80], [120, 2.85], [140, 2.91], [160, 2.98], [180, 3.08], [200, 3.19], [220, 3.32],
	[240, 3.45], [260, 3.58], [280, 3.69], [300, 3.78], [350, 3.95], [400, 4.11], [450, 4.29], [500, 4.50],
	[550, 4.68], [600, 4.85]]
const ROUGH := [[2, 1.9], [5, 2.15], [10, 2.34], [20, 2.59], [30, 2.70], [40, 2.78], [60, 2.91], [80, 2.96],
	[100, 3.02], [120, 3.08], [140, 3.15], [160, 3.23], [180, 3.31], [200, 3.42], [220, 3.53], [240, 3.64],
	[260, 3.74], [280, 3.83], [300, 3.90], [400, 4.27], [500, 4.62], [600, 4.95]]
const SAND := [[2, 2.3], [5, 2.37], [10, 2.43], [20, 2.53], [30, 2.66], [40, 2.82], [60, 3.15], [80, 3.24],
	[100, 3.23], [140, 3.22], [180, 3.40], [220, 3.70], [260, 3.93], [300, 4.04], [400, 4.4], [500, 4.8]]
const GREEN_FT := [[1, 1.0], [2, 1.01], [3, 1.04], [4, 1.13], [5, 1.23], [6, 1.34], [7, 1.42], [8, 1.50],
	[10, 1.61], [15, 1.78], [20, 1.87], [30, 1.98], [40, 2.06], [50, 2.14], [60, 2.21], [90, 2.40], [120, 2.55]]

## One entry per shot.
var shots: Array = []
## hole index -> {"par", "strokes"}
var holes := {}
var _cur := {}


func reset() -> void:
	shots.clear()
	holes.clear()
	_cur = {}


## A shot is struck. stroke_no counts penalty strokes already taken.
func shot_start(hole_k: int, par: int, stroke_no: int, dist_m: float, lie: int, from_tee: bool) -> void:
	_cur = {"hole": hole_k, "par": par, "n": stroke_no, "d": dist_m, "lie": lie, "tee": from_tee,
		"end_d": dist_m, "end_lie": lie, "moved": 0.0, "pen": 0, "holed": false}
	shots.append(_cur)


## The ball has stopped (or is in the hole, the water or out of bounds).
func shot_end(dist_m: float, lie: int, moved_m: float, penalty: int, holed: bool) -> void:
	if _cur.is_empty():
		return
	_cur["end_d"] = dist_m
	_cur["end_lie"] = lie
	_cur["moved"] = moved_m
	_cur["pen"] = penalty
	_cur["holed"] = holed


## Forget a hole's shots (the hole is being played again).
func drop_hole(hole_k: int) -> void:
	shots = shots.filter(func(x): return int(x["hole"]) != hole_k)
	holes.erase(hole_k)
	_cur = {}


func hole_done(hole_k: int, par: int, strokes: int) -> void:
	holes[hole_k] = {"par": par, "strokes": strokes}
	_cur = {}


static func _interp(table: Array, x: float) -> float:
	if x <= float(table[0][0]):
		return float(table[0][1])
	for i in table.size() - 1:
		var a: Array = table[i]
		var b: Array = table[i + 1]
		if x <= float(b[0]):
			return lerpf(float(a[1]), float(b[1]), (x - float(a[0])) / (float(b[0]) - float(a[0])))
	var l: Array = table[table.size() - 1]
	return float(l[1]) + (x - float(l[0])) * 0.0035


## Average strokes to hole out from dist_m metres on lie.
static func expected(dist_m: float, lie: int, from_tee := false) -> float:
	var yd := dist_m * YD
	if lie == HoleLayout.Surf.GREEN:
		return maxf(_interp(GREEN_FT, dist_m * 3.281), 1.0)
	if from_tee and yd >= 100.0:
		return _interp(TEE, yd)
	match lie:
		HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.TEE, HoleLayout.Surf.FRINGE:
			return _interp(FAIRWAY, yd)
		HoleLayout.Surf.SAND, HoleLayout.Surf.WASTE:
			return _interp(SAND, yd)
	return _interp(ROUGH, yd)


static func category(s: Dictionary) -> String:
	if int(s["lie"]) == HoleLayout.Surf.GREEN:
		return "putt"
	if s["tee"] and int(s["par"]) >= 4:
		return "ott"
	if float(s["d"]) * YD <= 30.0:
		return "arg"
	return "app"


## Everything the results screens show.
## Round 57: putts (strokes played from the green) on each hole finished.
func putts_per_hole() -> Dictionary:
	var d := {}
	for hk in holes:
		d[hk] = 0
	for s in shots:
		var hk := int(s["hole"])
		if holes.has(hk) and int(s["lie"]) == HoleLayout.Surf.GREEN:
			d[hk] = int(d[hk]) + 1
	return d


func summary() -> Dictionary:
	var sg := {"ott": 0.0, "app": 0.0, "arg": 0.0, "putt": 0.0}
	var fw_hit := 0
	var fw_of := 0
	var putts := 0
	var pen := 0
	var drives: Array[float] = []
	var gir := {}
	for i in shots.size():
		var s: Dictionary = shots[i]
		var e0 := expected(float(s["d"]), int(s["lie"]), s["tee"])
		var e1 := 0.0
		if not s["holed"]:
			var nxt: Dictionary = shots[i + 1] if i + 1 < shots.size() and int(shots[i + 1]["hole"]) == int(s["hole"]) else {}
			if nxt.is_empty():
				e1 = expected(float(s["end_d"]), int(s["end_lie"]))   # picked up
			else:
				e1 = expected(float(nxt["d"]), int(nxt["lie"]), nxt["tee"])
		sg[category(s)] += e0 - e1 - 1.0 - float(s["pen"])
		pen += int(s["pen"])
		var hk := int(s["hole"])
		var par := int(s["par"])
		if int(s["lie"]) == HoleLayout.Surf.GREEN:
			putts += 1
			if not gir.has(hk):
				gir[hk] = int(s["n"]) - 1 <= par - 2
		elif s["holed"] and not gir.has(hk):
			gir[hk] = int(s["n"]) <= par - 2
		if s["tee"] and par >= 4:
			fw_of += 1
			if int(s["end_lie"]) == HoleLayout.Surf.FAIRWAY and int(s["pen"]) == 0:
				fw_hit += 1
			if int(s["pen"]) == 0:
				drives.append(float(s["moved"]) * YD)
	var gir_hit := 0
	for hk in holes:
		if gir.get(hk, false):
			gir_hit += 1
	var total := 0.0
	for k in sg:
		total += sg[k]
	var avg := 0.0
	var longest := 0.0
	for d in drives:
		avg += d
		longest = maxf(longest, d)
	if not drives.is_empty():
		avg /= drives.size()
	return {
		"holes": holes.size(), "sg": sg, "sg_total": total,
		"fairways": [fw_hit, fw_of], "gir": [gir_hit, holes.size()], "putts": putts,
		"drive_avg": roundi(avg), "drive_long": roundi(longest), "penalties": pen,
	}


## Strokes gained as text: +1.2, -0.4, 0.0.
static func sg_text(v: float) -> String:
	var r := snappedf(v, 0.1)
	if absf(r) < 0.05:
		return "0.0"
	return ("+%.1f" % r) if r > 0.0 else ("%.1f" % r)
