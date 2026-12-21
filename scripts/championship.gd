class_name Championship
extends RefCounted
## Championship mode: four original major-style events, "the Four Crowns".
## Win all four and you hold the Four Crowns.
##
## This script holds the event data and runs the field: about forty
## invented golfers whose scores are simulated hole by hole as you play.
## It knows nothing about 3D or the HUD; game.gd asks it what to play and
## tells it your score after each hole.
##
## How the field is simulated:
##   Every golfer has a skill: the strokes over or under par he or she
##   expects on an average hole. Each hole has a difficulty from its par,
##   its length, water, the wind and the championship pin. A golfer's score
##   on a hole is par + round(skill + difficulty + form + random), where the
##   random part has the spread real hole scores have (about 0.65 strokes),
##   so good players make more birdies and fewer bogeys, but anyone can have
##   a hot or a cold day. "Form" is a small per-round boost or slump.
##   The field level (Amateur / Pro / Legend) shifts every golfer's skill.

const EVENTS := [
	{
		"name": "The Founders Invitational", "short": "Founders Invitational", "course": 1,
		"trophy": "FoundersBowl", "trophy_name": "the Founders Bowl",
		"tagline": "Spring at Cedar Hollow. The season opens among the pines.",
		"history": "First played in 1934 by the twelve members who built Cedar Hollow, and still played where it began.",
		"wind_add": 1.0, "tough": 1.0,
	},
	{
		"name": "The Summit Championship", "short": "Summit Championship", "course": 3,
		"trophy": "SummitShield", "trophy_name": "the Summit Shield",
		"tagline": "Thin air, long drives and greens that run away from you.",
		"history": "Born in 1951 as a mountain proving ground; nobody has won it at Ironwood Ridge without a hot putter.",
		"wind_add": 2.0, "tough": 1.0,
	},
	{
		"name": "The Seaboard Open", "short": "Seaboard Open", "course": 0,
		"trophy": "LighthouseTrophy", "trophy_name": "the Lighthouse Trophy",
		"tagline": "Open to all comers, and to every wind off the ocean.",
		"history": "The oldest of the four, first played on the Halcyon cliffs in 1898 for a lighthouse keeper's lamp.",
		"wind_add": 4.0, "tough": 0.8,
	},
	{
		"name": "The Continental Championship", "short": "Continental Championship", "course": 2,
		"trophy": "ContinentalSpire", "trophy_name": "the Continental Spire",
		"tagline": "The season's last crown, decided among the red rock.",
		"history": "Played since 1962 at Sunstone Canyon, where the heat and the waste areas punish every miss.",
		"wind_add": 2.0, "tough": 1.0,
	},
]

const SETTINGS := "user://settings.cfg"   # same file main.gd keeps the menu choices in

const LENGTHS := ["Final round", "Quick 9", "Full event"]
const LENGTH_INFO := [
	"18 holes on Championship Sunday. You start two shots off the lead.",
	"The back nine on Sunday, one or two shots off the lead.",
	"All four rounds, 72 holes, with a cut after round two.",
]
const LEVELS := ["Amateur", "Pro", "Legend"]
const LEVEL_INFO := ["A friendly field. Around par wins.", "A strong field. Expect a few under to win.", "The best there is. Go low or go home."]
const ROUND_NAMES := ["Opening Round", "Second Round", "Moving Day", "Championship Sunday"]

## Expected strokes to par per hole for the best and the weakest golfer in
## the field, for each level. Pro: about -3 a round for the best, +2 for the weakest.
const LEVEL_SKILL := [[0.0, 0.40], [-0.16, 0.11], [-0.27, 0.0]]
## How far behind the leader you start a Final round or Quick 9 event.
const START_BEHIND := [[1, 2], [2, 2], [2, 3]]
const CUT_TOP := 24          # full events: the top 24 and ties play the weekend
const HOLE_SD := 0.66        # spread of a single hole score

## The invented field (first name, surname, country code).
const FIELD := [
	["Henrik", "Dalberg", "SWE"], ["Rhys", "Okafor", "ENG"], ["Mateo", "Varga", "ARG"],
	["Kenji", "Morimoto", "JPN"], ["Tobias", "Wren", "AUS"], ["Luca", "Ferrante", "ITA"],
	["Declan", "Marsh", "IRL"], ["Ravi", "Sethi", "IND"], ["Owen", "Pritchard", "WAL"],
	["Santiago", "Velarde", "ESP"], ["Jonah", "Kessler", "USA"], ["Felix", "Arendt", "GER"],
	["Marcus", "Thorne", "USA"], ["Elliot", "Vance", "CAN"], ["Nico", "Brambilla", "ITA"],
	["Hamish", "Dunmore", "SCO"], ["Theo", "Lindqvist", "SWE"], ["Jasper", "Quill", "NZL"],
	["Arjun", "Mehra", "IND"], ["Bastien", "Roux", "FRA"], ["Wade", "Calloway", "USA"],
	["Soren", "Haldane", "DEN"], ["Dmitri", "Volkan", "BUL"], ["Isaac", "Penhallow", "ENG"],
	["Kai", "Tanabe", "JPN"], ["Brody", "Sutcliffe", "AUS"], ["Emeka", "Obiora", "NGR"],
	["Cormac", "Fennell", "IRL"], ["Pablo", "Insausti", "ESP"], ["Lachlan", "Byrne", "AUS"],
	["Jae-won", "Seo", "KOR"], ["Viktor", "Stahl", "AUT"], ["Ruben", "Castellano", "MEX"],
	["Niall", "Carberry", "NIR"], ["Tomas", "Ekholm", "FIN"], ["Gideon", "Hartwell", "RSA"],
	["Aidan", "Mercer", "USA"], ["Silas", "Drummond", "SCO"], ["Joaquin", "Arrieta", "CHI"],
]

var event_i := 0
var length_i := 0
var level_i := 1
var event: Dictionary
var course: Dictionary
var rng := RandomNumberGenerator.new()
var entries: Array = []      # one Dictionary per golfer, see _make_entry
var round_no := 1            # 1..4
var last_round := 4
var finished := false
var in_playoff := false
var playoff_ids: Array = []  # entries still in the playoff
var playoff_holes := 0
var winner = null            # the winning entry once decided
var player_name := "You"


func _init(p_event: int, p_length: int, p_level: int, seed_v := 0) -> void:
	event_i = clampi(p_event, 0, EVENTS.size() - 1)
	length_i = clampi(p_length, 0, LENGTHS.size() - 1)
	level_i = clampi(p_level, 0, LEVELS.size() - 1)
	event = EVENTS[event_i]
	course = CourseCatalog.get_course(int(event["course"]))
	if seed_v == 0:
		rng.randomize()
	else:
		rng.seed = seed_v
	reset()


## Starts the event again from the beginning with a fresh field.
func reset() -> void:
	finished = false
	in_playoff = false
	playoff_ids.clear()
	playoff_holes = 0
	winner = null
	_build_field()
	if length_i == 2:
		round_no = 1
	else:
		round_no = 4
		_presimulate()
	begin_round()


## Round 23: everything needed to carry on the event later (see saved_round.gd).
func to_save() -> Dictionary:
	return {
		"entries": entries.duplicate(true), "round_no": round_no, "last_round": last_round,
		"finished": finished, "in_playoff": in_playoff, "rng_seed": rng.seed, "rng_state": rng.state,
	}


## Puts back an event saved by to_save(). Returns false (and leaves a fresh
## event) if the save doesn't fit this event.
func load_save(d: Dictionary) -> bool:
	var es = d.get("entries", [])
	if not (es is Array) or es.size() != FIELD.size() + 1:
		return false
	var n_player := 0
	for e in es:
		if not (e is Dictionary):
			return false
		for k in ["name", "full", "cc", "skill", "form", "player", "total", "today", "thru", "rounds", "cut", "pos", "pos_text"]:
			if not e.has(k):
				return false
		if e["player"]:
			n_player += 1
	if n_player != 1 or bool(d.get("finished", false)) or bool(d.get("in_playoff", false)):
		return false
	entries = es.duplicate(true)
	round_no = clampi(int(d.get("round_no", 1)), 1, 4)
	last_round = clampi(int(d.get("last_round", 4)), 1, 4)
	finished = false
	in_playoff = false
	playoff_ids.clear()
	playoff_holes = 0
	winner = null
	rng.seed = int(d.get("rng_seed", 1))
	rng.state = int(d.get("rng_state", 0))
	_rank()
	return true


func course_index() -> int:
	return int(event["course"])


func wind_add() -> float:
	return float(event["wind_add"])


func toughness() -> float:
	return float(event["tough"])


## The holes (0..17) the player plays this round.
func round_holes() -> Array[int]:
	var out: Array[int] = []
	if in_playoff:
		out.append(17)
		return out
	var first := 9 if length_i == 1 else 0
	for h in range(first, 18):
		out.append(h)
	return out


func round_title() -> String:
	if in_playoff:
		return "Playoff"
	return ROUND_NAMES[round_no - 1]


func round_label() -> String:
	if in_playoff:
		return "SUDDEN-DEATH PLAYOFF"
	return "ROUND %d  ·  %s" % [round_no, ROUND_NAMES[round_no - 1].to_upper()]


func player() -> Dictionary:
	for e in entries:
		if e["player"]:
			return e
	return entries[0]


# ---------------------------------------------------------------------------
# Building the field
# ---------------------------------------------------------------------------

func _make_entry(first: String, last: String, cc: String, skill: float, is_player: bool) -> Dictionary:
	var short := last if is_player else "%s. %s" % [first.substr(0, 1), last]
	return {
		"name": short, "full": ("%s %s" % [first, last]).strip_edges(), "cc": cc,
		"skill": skill, "form": 0.0, "player": is_player,
		"total": 0, "today": 0, "thru": 0, "rounds": [], "cut": false,
		"pos": 1, "pos_text": "1",
	}


func _build_field() -> void:
	entries.clear()
	var lo: float = LEVEL_SKILL[level_i][0]
	var hi: float = LEVEL_SKILL[level_i][1]
	# A fresh order every time, so the same names don't always lead.
	var order: Array = range(FIELD.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	for r in order.size():
		var f: Array = FIELD[order[r]]
		var u := float(r) / float(order.size() - 1)
		# More golfers near the top than a straight line would give.
		var skill := lerpf(lo, hi, pow(u, 1.25)) + rng.randfn(0.0, 0.025)
		entries.append(_make_entry(f[0], f[1], f[2], skill, false))
	entries.append(_make_entry("", player_name, "", 0.0, true))


## Difficulty of a hole in strokes over par for an average field golfer
## (0 = plays exactly to the skill number). Par 5s play easiest.
static func hole_difficulty(spec: Dictionary, wind_mph: float, tough: float) -> float:
	var par := int(spec["p"])
	var yds := float(spec["y"])
	var d := 0.0
	match par:
		3:
			d = 0.10 + (yds - 185.0) / 100.0 * 0.18
		4:
			d = 0.12 + (yds - 410.0) / 100.0 * 0.22
		_:
			d = -0.22 + (yds - 545.0) / 100.0 * 0.20
	var w: String = spec.get("w", "")
	var s: String = spec.get("s", "")
	if w != "" or s != "":
		d += 0.05
	d += absf(float(spec.get("e", 0.0))) * 0.004
	d += maxf(wind_mph - 6.0, 0.0) * 0.012
	d += 0.05 * tough      # championship pins and greens
	return d


func _sample(par: int, mu: float) -> int:
	var x := mu + rng.randfn(0.0, HOLE_SD)
	var d := clampi(roundi(x), -2, 4)
	if d == -2 and par < 5 and rng.randf() > 0.06:
		d = -1     # eagles on par 4s and aces are rare
	if d == -2 and par == 5 and rng.randf() > 0.55:
		d = -1
	return d


func _avg_wind() -> float:
	var t: Dictionary = course["theme"]
	return (float(t["wind_min"]) + float(t["wind_max"])) * 0.5 + wind_add()


## Plays one hole for one AI golfer and returns strokes to par.
func _sim_one(e: Dictionary, hole_i: int, wind_mph: float) -> int:
	var spec: Dictionary = course["holes"][hole_i]
	var mu := float(e["skill"]) + float(e["form"]) + hole_difficulty(spec, wind_mph, toughness())
	return _sample(int(spec["p"]), mu)


## Final round and Quick 9: the first three rounds (and for Quick 9 the
## front nine of Sunday) are simulated, and you start just behind the lead.
func _presimulate() -> void:
	var wind := _avg_wind()
	for rd in 3:
		for e in entries:
			if e["player"]:
				continue
			e["form"] = rng.randfn(0.0, 0.06)
			var r := 0
			for h in 18:
				r += _sim_one(e, h, wind + rng.randf_range(-3.0, 3.0))
			e["rounds"].append(r)
			e["total"] = int(e["total"]) + r
	var front_today := 0
	if length_i == 1:
		for e in entries:
			if e["player"]:
				continue
			e["form"] = rng.randfn(0.0, 0.06)
			var r := 0
			for h in 9:
				r += _sim_one(e, h, wind + rng.randf_range(-3.0, 3.0))
			e["today"] = r
			e["thru"] = 9
			e["total"] = int(e["total"]) + r
		front_today = rng.randi_range(-2, 0)
	var lead := 99
	for e in entries:
		if not e["player"]:
			lead = mini(lead, int(e["total"]))
	var behind: Array = START_BEHIND[level_i]
	var target := lead + rng.randi_range(int(behind[0]), int(behind[1]))
	if length_i == 1:
		target = lead + rng.randi_range(1, 2)
	var p := player()
	var pre := target - front_today
	# Split the 54-hole score into three believable rounds.
	var a := roundi(pre / 3.0 + rng.randi_range(-2, 2))
	var b := roundi(pre / 3.0 + rng.randi_range(-2, 2))
	p["rounds"] = [a, b, pre - a - b]
	p["total"] = target
	p["today"] = front_today
	p["thru"] = 9 if length_i == 1 else 0
	_rank()


# ---------------------------------------------------------------------------
# Playing
# ---------------------------------------------------------------------------

## Called at the start of every round (not for the playoff).
func begin_round() -> void:
	for e in entries:
		if e["cut"]:
			continue
		if not e["player"]:
			e["form"] = rng.randfn(0.0, 0.06)
		if length_i == 1:
			continue   # Quick 9: today and thru were set by _presimulate
		e["today"] = 0
		e["thru"] = 0
	_rank()


## Your score on a hole. The rest of the field plays the same hole.
## Returns {"old_pos", "new_pos", "pos_text", "news": [[title, text], ...]}.
func record_hole(hole_i: int, strokes: int, wind_mph: float) -> Dictionary:
	var spec: Dictionary = course["holes"][hole_i]
	var par := int(spec["p"])
	var p := player()
	var old_pos := int(p["pos"])
	var old_leader := _leader()
	var news: Array = []
	p["total"] = int(p["total"]) + strokes - par
	p["today"] = int(p["today"]) + strokes - par
	p["thru"] = int(p["thru"]) + 1
	for e in entries:
		if e["player"] or e["cut"]:
			continue
		var was_pos := int(e["pos"])
		var d := _sim_one(e, hole_i, wind_mph + rng.randf_range(-2.5, 2.5))
		e["total"] = int(e["total"]) + d
		e["today"] = int(e["today"]) + d
		e["thru"] = int(e["thru"]) + 1
		if d <= -2:
			news.append([3, "EAGLE", "%s at the %s, now %s" % [e["name"], ordinal(hole_i + 1), Hud.to_par_text(e["total"])]])
		elif d == -1 and was_pos <= 8:
			news.append([2, "BIRDIE", "%s at the %s, now %s" % [e["name"], ordinal(hole_i + 1), Hud.to_par_text(e["total"])]])
		elif d >= 1 and was_pos <= 3:
			news.append([1, "BOGEY" if d == 1 else "DOUBLE BOGEY", "%s drops %s at the %s, %s" % [e["name"], "a shot" if d == 1 else "%d shots" % d, ordinal(hole_i + 1), Hud.to_par_text(e["total"])]])
	_rank()
	var lead := _leader()
	if lead != old_leader and not lead["player"]:
		var shared := _count_total(int(lead["total"])) > 1
		news.append([4, "NEW LEADER" if not shared else "LEAD SHARED", "%s %s at %s" % [lead["name"], "shares the lead" if shared else "leads", Hud.to_par_text(lead["total"])]])
	news.sort_custom(func(x, y): return x[0] > y[0])
	var out_news: Array = []
	for n in news.slice(0, 3):
		out_news.append([n[1], n[2]])
	return {"old_pos": old_pos, "new_pos": int(p["pos"]), "pos_text": p["pos_text"], "news": out_news}


## The round is over. Records round scores, makes the cut after round 2 of
## a full event. Returns true if there is another round for you to play.
func end_round() -> bool:
	for e in entries:
		if not e["cut"]:
			e["rounds"].append(int(e["today"]))
	if round_no == 2 and length_i == 2:
		_make_cut()
	if round_no >= last_round or player()["cut"]:
		return false
	round_no += 1
	begin_round()
	return true


## You missed the cut: the rest of the field plays out the weekend.
func finish_without_player() -> void:
	var wind := _avg_wind()
	while round_no < last_round:
		round_no += 1
		begin_round()
		for h in 18:
			for e in entries:
				if e["player"] or e["cut"]:
					continue
				var d := _sim_one(e, h, wind + rng.randf_range(-3.0, 3.0))
				e["total"] = int(e["total"]) + d
				e["today"] = int(e["today"]) + d
				e["thru"] = int(e["thru"]) + 1
		for e in entries:
			if not e["cut"] and not e["player"]:
				e["rounds"].append(int(e["today"]))
	finish_regulation()


func _make_cut() -> void:
	var st := standings()
	var line := 999
	if st.size() > CUT_TOP:
		line = int(st[CUT_TOP - 1]["total"])
	for e in entries:
		if int(e["total"]) > line:
			e["cut"] = true
	_rank()


func cut_line_text() -> String:
	var worst := -999
	for e in entries:
		if not e["cut"]:
			worst = maxi(worst, int(e["total"]))
	return Hud.to_par_text(worst)


## Who is tied for the lead at the end. If you are one of several, a
## playoff starts; AI-only ties are settled straight away.
func finish_regulation() -> String:
	_rank()
	var best := 999
	for e in entries:
		if not e["cut"]:
			best = mini(best, int(e["total"]))
	var tied: Array = []
	for e in entries:
		if not e["cut"] and int(e["total"]) == best:
			tied.append(e)
	var p := player()
	if tied.size() > 1 and tied.has(p):
		in_playoff = true
		playoff_ids = tied
		playoff_holes = 0
		return "playoff"
	if tied.size() > 1:
		winner = _settle_ai_playoff(tied)
	else:
		winner = tied[0]
	finished = true
	return "done"


func _settle_ai_playoff(tied: Array) -> Dictionary:
	var left := tied.duplicate()
	var guard := 0
	while left.size() > 1 and guard < 30:
		guard += 1
		var best := 99
		var scores := {}
		for e in left:
			var s := _sim_one(e, 17, _avg_wind())
			scores[e["full"]] = s
			best = mini(best, s)
		left = left.filter(func(e): return scores[e["full"]] == best)
	return left[0]


## One playoff hole: your strokes against the simulated scores of the others.
## Returns {"result": "win" | "lose" | "continue", "scores": [[name, to par]]}.
func playoff_hole(strokes: int, wind_mph: float) -> Dictionary:
	playoff_holes += 1
	var par := int(course["holes"][17]["p"])
	var mine := strokes - par
	var best_ai := 99
	var shown: Array = []
	var ai_scores := {}
	for e in playoff_ids:
		if e["player"]:
			continue
		var s := _sim_one(e, 17, wind_mph)
		ai_scores[e["full"]] = s
		best_ai = mini(best_ai, s)
		shown.append([e["name"], s])
	shown.append([player()["name"], mine])
	if mine < best_ai:
		winner = player()
		finished = true
		in_playoff = false
		return {"result": "win", "scores": shown}
	if mine > best_ai:
		var still := playoff_ids.filter(func(e): return not e["player"] and ai_scores[e["full"]] == best_ai)
		winner = _settle_ai_playoff(still)
		finished = true
		in_playoff = false
		return {"result": "lose", "scores": shown}
	playoff_ids = playoff_ids.filter(func(e): return e["player"] or ai_scores[e["full"]] == best_ai)
	return {"result": "continue", "scores": shown}


# ---------------------------------------------------------------------------
# Standings
# ---------------------------------------------------------------------------

func _leader() -> Dictionary:
	var st := standings()
	return st[0]


## Entries in leaderboard order: by total, golfers who missed the cut last.
func standings() -> Array:
	var st := entries.duplicate()
	st.sort_custom(func(a, b):
		if a["cut"] != b["cut"]:
			return not a["cut"]
		if int(a["total"]) != int(b["total"]):
			return int(a["total"]) < int(b["total"])
		if a["player"] != b["player"]:
			return a["player"]
		return String(a["name"]) < String(b["name"]))
	return st


func _rank() -> void:
	var st := standings()
	var i := 0
	while i < st.size():
		var j := i
		while j + 1 < st.size() and int(st[j + 1]["total"]) == int(st[i]["total"]) and st[j + 1]["cut"] == st[i]["cut"]:
			j += 1
		for k in range(i, j + 1):
			var e: Dictionary = st[k]
			e["pos"] = i + 1
			if e["cut"]:
				e["pos_text"] = "CUT"
			else:
				e["pos_text"] = ("T%d" % (i + 1)) if j > i else str(i + 1)
		i = j + 1
	if winner != null:
		for e in entries:
			if e == winner:
				e["pos"] = 1
				e["pos_text"] = "1"
			elif int(e["pos"]) == 1 and not e["cut"]:
				e["pos"] = 2
				e["pos_text"] = "T2" if _count_total(int(e["total"])) > 2 else "2"


func _count_total(t: int) -> int:
	var n := 0
	for e in entries:
		if int(e["total"]) == t and not e["cut"]:
			n += 1
	return n


## Final position of the player as a word: "Champion", "T3", "Missed cut".
func result_summary() -> Dictionary:
	_rank()
	var p := player()
	var won: bool = winner != null and winner["player"]
	return {
		"won": won, "pos": int(p["pos"]), "pos_text": p["pos_text"], "total": int(p["total"]),
		"cut": p["cut"], "winner": winner["full"] if winner != null else "",
		"winner_total": int(winner["total"]) if winner != null else 0,
	}


static func ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1: suf = "st"
			2: suf = "nd"
			3: suf = "rd"
	return "%d%s" % [n, suf]


## "T3" -> "a tie for 3rd", "2" -> "2nd".
static func position_words(pos: int, pos_text: String) -> String:
	if pos_text.begins_with("T"):
		return "a tie for %s" % ordinal(pos)
	return ordinal(pos)


# ---------------------------------------------------------------------------
# Saved progress (section [championship] of user://settings.cfg)
#   won         Array[int]  titles won at each of the four events
#   best        Array[int]  best finishing position at each event (0 = never finished)
#   best_to_par Array[int]  best winning or finishing total to par (99 = none)
#   played      Array[int]  events completed at each event
#   four_crowns bool        all four won at least once
# ---------------------------------------------------------------------------

static func load_progress(cfg: ConfigFile) -> Dictionary:
	var n := EVENTS.size()
	var d := {"won": [], "best": [], "best_to_par": [], "played": [], "four_crowns": false}
	for k in ["won", "best", "best_to_par", "played"]:
		var v = cfg.get_value("championship", k, [])
		var arr: Array = []
		for i in n:
			var dflt := 99 if k == "best_to_par" else 0
			var x = v[i] if v is Array and i < v.size() else dflt
			arr.append(int(x) if (x is int or x is float) else dflt)
		d[k] = arr
	d["four_crowns"] = bool(cfg.get_value("championship", "four_crowns", false))
	return d


static func crowns_held(progress: Dictionary) -> int:
	var c := 0
	for w in progress["won"]:
		if int(w) > 0:
			c += 1
	return c


## Adds one finished event to the progress. Returns true if this win
## completed the Four Crowns for the first time.
static func record_result(progress: Dictionary, ev: int, res: Dictionary) -> bool:
	var had := bool(progress["four_crowns"])
	progress["played"][ev] = int(progress["played"][ev]) + 1
	var pos: int = 999 if res["cut"] else int(res["pos"])
	if int(progress["best"][ev]) == 0 or pos < int(progress["best"][ev]):
		progress["best"][ev] = pos
	if res["won"]:
		progress["won"][ev] = int(progress["won"][ev]) + 1
		progress["best_to_par"][ev] = mini(int(progress["best_to_par"][ev]), int(res["total"]))
	progress["four_crowns"] = crowns_held(progress) == EVENTS.size()
	return progress["four_crowns"] and not had


static func save_progress(cfg: ConfigFile, progress: Dictionary) -> void:
	for k in ["won", "best", "best_to_par", "played"]:
		cfg.set_value("championship", k, progress[k])
	cfg.set_value("championship", "four_crowns", progress["four_crowns"])


static func best_text(best: int) -> String:
	if best <= 0:
		return "Not played"
	if best >= 999:
		return "Missed cut"
	if best == 1:
		return "Champion"
	return "Best: %s" % ordinal(best)
