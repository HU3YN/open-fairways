extends Node3D
## Entry point. Shows the start menu, then starts a round with the chosen
## course and number of holes, or a championship. Remembers your last
## choices and your championship progress.
##
## Command line options (after `--`), mainly for testing:
##   --quick              skip the menu and start straight away
##   --course N           0, 1, 2 or 3 (Halcyon Bluffs, Cedar Hollow, Sunstone Canyon, Ironwood Ridge)
##   --holes M            0 = 18 holes, 1 = front 9, 2 = back 9
##   --championship N     play championship N instead of free play (skips the menu):
##                        0 Founders Invitational, 1 Summit Championship,
##                        2 Seaboard Open, 3 Continental Championship
##   --length L           championship length: 0 = final round (18 holes),
##                        1 = quick 9, 2 = full event (4 rounds)
##   --field F            championship field: 0 = Amateur, 1 = Pro, 2 = Legend
##   --quality Q          graphics: 0 = Balanced, 1 = High, 2 = Ultra
##   --light L            time of day: 0 = Midday, 1 = Morning, 2 = Golden hour
##   --autoplay           the game plays itself
##   --shots DIR          save a screenshot every few seconds into DIR
##   --every S            seconds between those screenshots (default 3)
##   --menu-shot DIR      save a picture of the start menu and quit
##   --menu-mode M        start menu page: 0 = free play, 1 = championship
##   --seconds S          quit after S seconds
##   --frametimes         print script time per frame (by game state) at quit

const SETTINGS := Championship.SETTINGS   # user://settings.cfg

var menu: StartMenu
var game: Game
var opts := {}
var shot_dir := ""
var shot_t := 0.0
var shot_n := 0
var run_t := 0.0
var _last_frame_us := 0
var frame_ms := {}     # game state name -> PackedFloat32Array of script ms per frame


func _ready() -> void:
	InputSetup.setup()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_args()
	if opts.has("shots"):
		DirAccess.make_dir_recursive_absolute(opts["shots"])
	var cfg := _load_settings()
	if opts.has("championship"):
		start_championship(int(opts["championship"]), int(opts.get("length", cfg["length"])), int(opts.get("field", cfg["level"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])))
	elif opts.has("quick") or opts.has("autoplay"):
		start_game(int(opts.get("course", cfg["course"])), int(opts.get("holes", cfg["mode"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])))
	else:
		show_menu()
	if opts.has("shots"):
		shot_dir = opts["shots"]
		DirAccess.make_dir_recursive_absolute(shot_dir)


func _parse_args() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a.begins_with("--"):
			var k := a.substr(2)
			if i + 1 < args.size() and not args[i + 1].begins_with("--"):
				opts[k] = args[i + 1]
				i += 1
			else:
				opts[k] = true
		i += 1


## Menu choices. [play] holds free play (and the menu page), [championship]
## holds the championship choices and progress (see championship.gd).
func _load_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	var d := {"course": 0, "mode": 0, "quality": 1, "light": 0, "menu_mode": 0}
	var c := {"event": 0, "length": 0, "level": 1}
	if cfg.load(SETTINGS) == OK:
		for k in d:
			d[k] = int(cfg.get_value("play", k, d[k]))
		for k in c:
			c[k] = int(cfg.get_value("championship", k, c[k]))
	# Keep every value in range, so a damaged settings file can't break the menu.
	d["course"] = clampi(d["course"], 0, CourseCatalog.course_count() - 1)
	d["mode"] = clampi(d["mode"], 0, StartMenu.MODES.size() - 1)
	d["quality"] = clampi(d["quality"], 0, StartMenu.QUALITY.size() - 1)
	d["light"] = clampi(d["light"], 0, StartMenu.LIGHT.size() - 1)
	d["menu_mode"] = clampi(d["menu_mode"], 0, 1)
	d["event"] = clampi(c["event"], 0, Championship.EVENTS.size() - 1)
	d["length"] = clampi(c["length"], 0, Championship.LENGTHS.size() - 1)
	d["level"] = clampi(c["level"], 0, Championship.LEVELS.size() - 1)
	d["progress"] = Championship.load_progress(cfg)
	return d


## Changes only the given keys; everything else in the file (such as the
## championship progress) is kept.
func _save_values(section: String, values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	for k in values:
		cfg.set_value(section, k, values[k])
	cfg.save(SETTINGS)


func _save_settings(c: int, m: int, q: int, l: int) -> void:
	_save_values("play", {"course": c, "mode": m, "quality": q, "light": l, "menu_mode": 0})


func show_menu() -> void:
	if game:
		game.queue_free()
		game = null
	get_tree().paused = false
	menu = StartMenu.new()
	var cfg := _load_settings()
	menu.course_i = cfg["course"]
	menu.mode = cfg["mode"]
	menu.quality = cfg["quality"]
	menu.light = cfg["light"]
	menu.menu_mode = cfg["menu_mode"]
	menu.champ_event = cfg["event"]
	menu.champ_length = cfg["length"]
	menu.champ_level = cfg["level"]
	menu.progress = cfg["progress"]
	if opts.has("menu-mode"):
		menu.menu_mode = clampi(int(opts["menu-mode"]), 0, 1)
	add_child(menu)
	menu.play.connect(start_game)
	menu.play_championship.connect(start_championship)
	if opts.has("menu-shot"):
		await get_tree().create_timer(6.0).timeout
		_save_shot(opts["menu-shot"], "menu")
		get_tree().quit()


func start_game(c: int, m: int, q: int, l: int = 0) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	m = clampi(m, 0, StartMenu.MODES.size() - 1)
	q = clampi(q, 0, StartMenu.QUALITY.size() - 1)
	l = clampi(l, 0, StartMenu.LIGHT.size() - 1)
	_save_settings(c, m, q, l)
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.setup(c, m, q, l)
	game.autoplay = opts.has("autoplay")
	add_child(game)
	game.exit_to_menu.connect(show_menu)


func start_championship(ev: int, length: int, level: int, q: int, l: int = 0) -> void:
	ev = clampi(ev, 0, Championship.EVENTS.size() - 1)
	length = clampi(length, 0, Championship.LENGTHS.size() - 1)
	level = clampi(level, 0, Championship.LEVELS.size() - 1)
	q = clampi(q, 0, StartMenu.QUALITY.size() - 1)
	l = clampi(l, 0, StartMenu.LIGHT.size() - 1)
	_save_values("play", {"quality": q, "light": l, "menu_mode": 1})
	_save_values("championship", {"event": ev, "length": length, "level": level})
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.setup_championship(Championship.new(ev, length, level), q, l)
	game.autoplay = opts.has("autoplay")
	add_child(game)
	game.exit_to_menu.connect(show_menu)


func _process(dt: float) -> void:
	run_t += dt
	if opts.has("frametimes"):
		_record_frame()
	if opts.has("seconds") and run_t > float(opts["seconds"]):
		if opts.has("frametimes"):
			_print_frame_stats()
		get_tree().quit()
	if shot_dir != "":
		shot_t += dt
		if shot_t > float(opts.get("every", 3.0)):
			shot_t = 0.0
			shot_n += 1
			_save_shot(shot_dir, "shot_%03d" % shot_n)


func _save_shot(dir: String, n: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [dir, n])


func _record_frame() -> void:
	var st := "MENU"
	if game and is_instance_valid(game):
		st = Game.S.keys()[game.state]
	if not frame_ms.has(st):
		frame_ms[st] = PackedFloat32Array()
	var now := Time.get_ticks_usec()
	if _last_frame_us > 0:
		frame_ms[st].append(float(now - _last_frame_us) / 1000.0)
	_last_frame_us = now


func _print_frame_stats() -> void:
	for st in frame_ms:
		var a: PackedFloat32Array = frame_ms[st]
		var v := Array(a)
		v.sort()
		var n := v.size()
		var tot := 0.0
		var over := 0
		for x in v:
			tot += x
			if x > 16.7:
				over += 1
		print("FRAMES %-10s n=%5d mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f over16ms=%d" % [st, n, tot / n, v[n / 2], v[mini(n - 1, int(n * 0.95))], v[mini(n - 1, int(n * 0.99))], v[n - 1], over])
