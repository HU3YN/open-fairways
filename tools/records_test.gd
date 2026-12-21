extends SceneTree
## Round 20: checks the personal records (scripts/records.gd). It saves the
## settings file first and puts it back afterwards, so real records are kept.
## Run: godot --headless --path . --script tools/records_test.gd

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var path := ProjectSettings.globalize_path(Records.SETTINGS)
	var had := FileAccess.file_exists(Records.SETTINGS)
	var backup := FileAccess.get_file_as_bytes(Records.SETTINGS) if had else PackedByteArray()
	# Start clean, but keep a menu value to show other sections survive.
	var cfg := ConfigFile.new()
	cfg.set_value("play", "course", 2)
	cfg.save(Records.SETTINGS)

	var holes := {}
	for k in 18:
		holes[k] = {"par": 4, "strokes": 4}
	holes[2] = {"par": 3, "strokes": 2}      # birdie
	holes[5] = {"par": 5, "strokes": 3}      # eagle
	holes[7] = {"par": 4, "strokes": 6}      # double
	var shots := [{"holed": true, "lie": HoleLayout.Surf.GREEN, "d": 6.0}]
	var news: Array = Records.record_round(1, holes, {"drive_long": 270}, shots)
	print("first round: ", news)
	var d := Records.load_all()
	check(int(d["rounds"]) == 1 and int(d["holes"]) == 18, "counts the round and its holes")
	check(int(d["birdies"]) == 1 and int(d["eagles"]) == 1 and int(d["aces"]) == 0, "counts birdie and eagle")
	check(int(d["best18_1"]) == -1, "best 18 on Cedar Hollow is -1")
	check(int(d["long_drive"]) == 270 and int(d["long_putt_ft"]) == 20, "long drive 270, long putt 20 ft")

	holes[7] = {"par": 4, "strokes": 4}
	holes[9] = {"par": 3, "strokes": 1}      # ace
	news = Records.record_round(1, holes, {"drive_long": 288}, shots)
	print("second round: ", news)
	d = Records.load_all()
	check(int(d["best18_1"]) == -5, "new best 18 is -5")
	check(int(d["aces"]) == 1, "counts the hole in one")
	check(news.size() == 3, "reports ace, long drive and course best")

	var worse := {}
	for k in 9:
		worse[k] = {"par": 4, "strokes": 5}
	news = Records.record_round(1, worse, {"drive_long": 200}, [])
	d = Records.load_all()
	check(int(d["best18_1"]) == -5 and int(d["best9_1"]) == 9, "9-hole best kept apart from 18")
	news = Records.record_round(-1, worse, {"drive_long": 200}, [])
	d = Records.load_all()
	check(int(d["rounds"]) == 4 and int(d["best9_1"]) == 9, "championship round counts for career only")
	print("course line: ", Records.course_line(d, 1))
	print("career line: ", Records.career_line(d))
	var c2 := ConfigFile.new()
	c2.load(Records.SETTINGS)
	check(int(c2.get_value("play", "course", -1)) == 2, "menu settings kept")

	# Put the real file back.
	if had:
		var f := FileAccess.open(Records.SETTINGS, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	else:
		DirAccess.remove_absolute(path)
	print("RECORDS TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
