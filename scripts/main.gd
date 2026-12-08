extends Node3D
## Entry point. Shows the start menu, then starts a round with the chosen
## course and number of holes. Remembers your last choices.
##
## Command line options (after `--`), mainly for testing:
##   --quick              skip the menu and start straight away
##   --course N           0, 1 or 2
##   --holes M            0 = 18 holes, 1 = front 9, 2 = back 9
##   --autoplay           the game plays itself
##   --shots DIR          save a screenshot every few seconds into DIR
##   --menu-shot DIR      save a picture of the start menu and quit
##   --seconds S          quit after S seconds

const SETTINGS := "user://settings.cfg"

var menu: StartMenu
var game: Game
var opts := {}
var shot_dir := ""
var shot_t := 0.0
var shot_n := 0
var run_t := 0.0


func _ready() -> void:
	InputSetup.setup()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_args()
	if opts.has("quick") or opts.has("autoplay"):
		var cfg := _load_settings()
		start_game(int(opts.get("course", cfg["course"])), int(opts.get("holes", cfg["mode"])), int(opts.get("quality", cfg["quality"])))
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


func _load_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	var d := {"course": 0, "mode": 0, "quality": 1}
	if cfg.load(SETTINGS) == OK:
		for k in d:
			d[k] = int(cfg.get_value("play", k, d[k]))
	# Keep every value in range, so a damaged settings file can't break the menu.
	d["course"] = clampi(d["course"], 0, CourseCatalog.course_count() - 1)
	d["mode"] = clampi(d["mode"], 0, StartMenu.MODES.size() - 1)
	d["quality"] = clampi(d["quality"], 0, StartMenu.QUALITY.size() - 1)
	return d


func _save_settings(c: int, m: int, q: int) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("play", "course", c)
	cfg.set_value("play", "mode", m)
	cfg.set_value("play", "quality", q)
	cfg.save(SETTINGS)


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
	add_child(menu)
	menu.play.connect(start_game)
	if opts.has("menu-shot"):
		await get_tree().create_timer(6.0).timeout
		_save_shot(opts["menu-shot"], "menu")
		get_tree().quit()


func start_game(c: int, m: int, q: int) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	m = clampi(m, 0, StartMenu.MODES.size() - 1)
	q = clampi(q, 0, StartMenu.QUALITY.size() - 1)
	_save_settings(c, m, q)
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.setup(c, m, q)
	game.autoplay = opts.has("autoplay")
	add_child(game)
	game.exit_to_menu.connect(show_menu)


func _process(dt: float) -> void:
	run_t += dt
	if opts.has("seconds") and run_t > float(opts["seconds"]):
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
