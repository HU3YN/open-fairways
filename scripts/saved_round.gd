class_name SavedRound
extends RefCounted
## Round 23: the round in progress, so you can quit to the menu (or close
## the game) and carry on later from the next hole. Two slots, one for free
## play and one for the championship, kept in the [resume] section of
## user://settings.cfg (the same file as the menu choices).
##
## Saved after every finished hole (and between championship rounds):
##   kind        "play" (free play) or "champ"
##   course, mode, light          free play: what the menu chose
##   tees, wind, scoring          free play (round 87): kept so the resumed round plays the same
##   weather                      round 98, both kinds: the weather the round was started in
##   event, length, level, champ  championship: the event and the whole field
##   holes, hole_k, scores        the round, and the next hole to play
##   stats_shots, stats_holes     the round's shot stats so far

const SETTINGS := "user://settings.cfg"
const VERSION := 1


static func save(d: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	var out := d.duplicate(true)
	out["version"] = VERSION
	out["saved_unix"] = int(Time.get_unix_time_from_system())
	cfg.set_value("resume", String(d["kind"]), out)
	cfg.save(SETTINGS)


## kind: "play" or "champ".
static func clear(kind: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK:
		return
	if cfg.has_section_key("resume", kind):
		cfg.erase_section_key("resume", kind)
		cfg.save(SETTINGS)


## The saved round of this kind, checked, or {} when there is none (or it is damaged).
static func load_round(kind: String) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK:
		return {}
	var d = cfg.get_value("resume", kind, {})
	if not (d is Dictionary) or int(d.get("version", 0)) != VERSION or d.get("kind", "") != kind:
		return {}
	if not _valid(d):
		return {}
	return d


static func _valid(d: Dictionary) -> bool:
	var kind = d.get("kind", "")
	if kind != "play" and kind != "champ":
		return false
	for k in ["holes", "scores", "stats_shots"]:
		if not (d.get(k) is Array):
			return false
	if not (d.get("stats_holes") is Dictionary):
		return false
	var holes: Array = d["holes"]
	var k := int(d.get("hole_k", -1))
	if holes.is_empty() or k < 0 or k >= holes.size() or (d["scores"] as Array).size() != holes.size():
		return false
	for h in holes:
		if not (h is int) or h < 0 or h > 17:
			return false
	if kind == "play":
		var c := int(d.get("course", -1))
		return c >= 0 and c < CourseCatalog.course_count() and int(d.get("mode", -1)) in [0, 1, 2]
	var ev := int(d.get("event", -1))
	return ev >= 0 and ev < Championship.EVENTS.size() and d.get("champ") is Dictionary


## "Cedar Hollow · 18 holes · thru 7 · +2" for the start menu.
static func summary(d: Dictionary) -> String:
	var holes: Array = d["holes"]
	var scores: Array = d["scores"]
	var played := 0
	var to_par := 0
	var course_i := int(d["course"]) if d["kind"] == "play" else int(Championship.EVENTS[int(d["event"])]["course"])
	var c := CourseCatalog.get_course(course_i)
	for i in holes.size():
		if scores[i] != null:
			played += 1
			to_par += int(scores[i]) - int(c["holes"][int(holes[i])]["p"])
	if d["kind"] == "play":
		# Round 87: a Stableford round says so, with its points.
		if int(d.get("scoring", 0)) == 1:
			var pts := 0
			for i in holes.size():
				if scores[i] != null:
					pts += Game.points_for(int(scores[i]), int(c["holes"][int(holes[i])]["p"]))
			return "%s  ·  %s  ·  thru %d  ·  Stableford %d point%s" % [c["name"], StartMenu.MODES[int(d["mode"])], played, pts, "" if pts == 1 else "s"]
		return "%s  ·  %s  ·  thru %d  ·  %s" % [c["name"], StartMenu.MODES[int(d["mode"])], played, Hud.to_par_text(to_par)]
	var ch: Dictionary = d["champ"]
	var rd := int(ch.get("round_no", 1))
	var total := 0
	for e in ch.get("entries", []):
		if e.get("player", false):
			total = int(e.get("total", 0))
	var where := "round %d, next hole %d" % [rd, int(holes[int(d["hole_k"])]) + 1]
	return "%s  ·  %s  ·  %s" % [Championship.EVENTS[int(d["event"])]["short"], where, Hud.to_par_text(total)]
