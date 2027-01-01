class_name Records
extends RefCounted
## Round 20: personal records, kept between sessions in the [records] section
## of user://settings.cfg (the same file as the menu choices).
##
## Per course: the best 18-hole and best 9-hole score to par in free play.
## Career (free play and championships): rounds and holes played, birdies,
## eagles, holes in one, the longest drive and the longest putt holed.
##
## game.gd calls record_round() when a round ends; the start menu shows
## course_line() and career_line().

const SETTINGS := "user://settings.cfg"
const NONE := 99   # no score yet

const CAREER_KEYS := ["rounds", "holes", "birdies", "eagles", "aces", "long_drive", "long_putt_ft"]


static func load_all() -> Dictionary:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	var d := {}
	for k in CAREER_KEYS:
		d[k] = _int(cfg.get_value("records", k, 0), 0)
	for i in CourseCatalog.course_count():
		d["best18_%d" % i] = _int(cfg.get_value("records", "best18_%d" % i, NONE), NONE)
		d["best9_%d" % i] = _int(cfg.get_value("records", "best9_%d" % i, NONE), NONE)
	return d


## Round 53: the best result in a challenge on a course: Closest to the pin
## in inches (0 is a hole in one), Long drive in yards; -1 when none yet.
static func challenge_best(kind: int, course_i: int) -> int:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	return _int(cfg.get_value("records", "ch%d_%d" % [kind, course_i], -1), -1)


static func set_challenge_best(kind: int, course_i: int, v: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("records", "ch%d_%d" % [kind, course_i], v)
	cfg.save(SETTINGS)


## Round 112: the longest carry hit on the driving range (yards), any
## course, any club; 0 before the first.
static func range_best() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	return _int(cfg.get_value("records", "range_carry", 0), 0)


static func set_range_best(v: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("records", "range_carry", v)
	cfg.save(SETTINGS)


static func challenge_text(kind: int, v: int) -> String:
	if kind == 0:
		return "in the hole" if v == 0 else "%d ft %d in" % [v / 12, v % 12]
	return "%d yds" % v


## Round 62: achievements, kept in the [achievements] section as a list of
## the keys earned. [key, name, how you earn it].
const ACHIEVEMENTS := [
	["birdie", "Birdie", "Make a birdie"],
	["eagle", "Eagle", "Make an eagle"],
	["ace", "Hole in one", "Hole your tee shot"],
	["long_putt", "From downtown", "Hole a putt from 40 feet or more"],
	["chip_in", "Chip-in", "Hole out from off the green with a club other than the putter"],
	["break_80", "Breaking 80", "Finish 18 holes in fewer than 80 strokes"],
	["under_par", "Under par", "Finish 18 holes under par"],
	["clean_card", "Clean card", "Finish 9 or 18 holes without a bogey"],
	["match_win", "Match winner", "Win a match"],
	["beat_champ", "Club champion beaten", "Win a match against the club champion"],
	["beat_pro", "Tour pro beaten", "Win a match against the tour pro"],
	["dart", "Darts", "Finish inside 10 feet in Closest to the pin"],
	["big_hitter", "Big hitter", "Hit a 300 yard drive in the Long drive challenge"],
	["champion", "Champion", "Win a championship"],
	["four_crowns", "The Four Crowns", "Win all four championships"],
]


static func achievements() -> Array:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	var v = cfg.get_value("achievements", "earned", [])
	return v if v is Array else []


## Marks one earned; true when it is new.
static func earn(key: String) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	var v = cfg.get_value("achievements", "earned", [])
	var got: Array = v if v is Array else []
	if got.has(key):
		return false
	got.append(key)
	cfg.set_value("achievements", "earned", got)
	cfg.save(SETTINGS)
	return true


static func achievement(key: String) -> Array:
	for a in ACHIEVEMENTS:
		if a[0] == key:
			return a
	return [key, key, ""]


static func _int(v, dflt: int) -> int:
	return int(v) if (v is int or v is float) else dflt


static func save_all(d: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)   # keep the menu and championship sections
	for k in d:
		cfg.set_value("records", k, d[k])
	cfg.save(SETTINGS)


## Adds a finished round. course_i < 0 means a championship round (career
## totals only). holes: {hole_k: {"par", "strokes"}}; stats: RoundStats
## summary; shots: RoundStats.shots. Returns the lines to show for anything
## new ("New best on Cedar Hollow: 71 (-1)").
static func record_round(course_i: int, holes: Dictionary, stats: Dictionary, shots: Array) -> Array:
	var d := load_all()
	var news: Array = []
	var n := holes.size()
	if n == 0:
		return news
	var to_par := 0
	var strokes := 0
	var birdies := 0
	var eagles := 0
	var aces := 0
	for hk in holes:
		var h: Dictionary = holes[hk]
		var diff := int(h["strokes"]) - int(h["par"])
		to_par += diff
		strokes += int(h["strokes"])
		if int(h["strokes"]) == 1:
			aces += 1
		elif diff <= -2:
			eagles += 1
		elif diff == -1:
			birdies += 1
	d["rounds"] += 1
	d["holes"] += n
	d["birdies"] += birdies
	d["eagles"] += eagles
	d["aces"] += aces
	if aces > 0:
		news.append("Hole in one! %d in your career" % d["aces"])
	var drive := int(stats.get("drive_long", 0))
	if drive > int(d["long_drive"]):
		if int(d["long_drive"]) > 0:
			news.append("Career long drive: %d yds (was %d)" % [drive, d["long_drive"]])
		d["long_drive"] = drive
	var putt := 0
	for s in shots:
		if s["holed"] and int(s["lie"]) == HoleLayout.Surf.GREEN:
			putt = maxi(putt, roundi(float(s["d"]) * 3.281))
	if putt > int(d["long_putt_ft"]):
		if int(d["long_putt_ft"]) > 0:
			news.append("Career long putt holed: %d ft (was %d)" % [putt, d["long_putt_ft"]])
		d["long_putt_ft"] = putt
	if course_i >= 0 and (n == 18 or n == 9):
		var key := "best%d_%d" % [n, course_i]
		var old := int(d[key])
		if to_par < old:
			var cname: String = CourseCatalog.get_course(course_i)["name"]
			if old == NONE:
				news.append("First %d-hole score on %s: %d (%s)" % [n, cname, strokes, Hud.to_par_text(to_par)])
			else:
				news.append("New best on %s: %d (%s), was %s" % [cname, strokes, Hud.to_par_text(to_par), Hud.to_par_text(old)])
			d[key] = to_par
	save_all(d)
	return news


## "Best 18: +2  ·  Best 9: -1" for a course, or "" before any round there.
static func course_line(d: Dictionary, course_i: int) -> String:
	var bits: Array = []
	var b18 := int(d.get("best18_%d" % course_i, NONE))
	var b9 := int(d.get("best9_%d" % course_i, NONE))
	if b18 != NONE:
		bits.append("Best 18: %s" % Hud.to_par_text(b18))
	if b9 != NONE:
		bits.append("Best 9: %s" % Hud.to_par_text(b9))
	return "  ·  ".join(bits)


## "12 rounds  ·  Long drive 287 yds  ·  1 ace" or "" before any round.
static func career_line(d: Dictionary) -> String:
	if int(d.get("rounds", 0)) <= 0:
		return ""
	var bits: Array = ["%d round%s" % [d["rounds"], "" if int(d["rounds"]) == 1 else "s"]]
	if int(d["birdies"]) > 0:
		bits.append("%d birdie%s" % [d["birdies"], "" if int(d["birdies"]) == 1 else "s"])
	if int(d["eagles"]) > 0:
		bits.append("%d eagle%s" % [d["eagles"], "" if int(d["eagles"]) == 1 else "s"])
	if int(d["aces"]) > 0:
		bits.append("%d hole%s in one" % [d["aces"], "" if int(d["aces"]) == 1 else "s"])
	if int(d["long_drive"]) > 0:
		bits.append("long drive %d yds" % d["long_drive"])
	if int(d["long_putt_ft"]) > 0:
		bits.append("long putt %d ft" % d["long_putt_ft"])
	return "  ·  ".join(bits)
