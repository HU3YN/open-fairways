extends Node3D
## Entry point. Shows the start menu, then starts a round with the chosen
## course and number of holes, or a championship. Remembers your last
## choices and your championship progress.
##
## Command line options (after `--`), mainly for testing:
##   --quick              skip the menu and start straight away
##   --course N           0, 1, 2 or 3 (Halcyon Bluffs, Cedar Hollow, Sunstone Canyon, Ironwood Ridge)
##   --holes M            0 = 18 holes, 1 = front 9, 2 = back 9
##   --match R            match play against rival R (0 weekend golfer, 1 club champion, 2 tour pro; round 47)
##   --players N          free play for N players taking turns (1 to 4; round 50)
##   --challenge K        challenge K on the course (0 closest to the pin, 1 long drive; round 53)
##   --practice           short game practice on the course (no score; round 43)
##   --range              the course's driving range (round 112)
##   --roam               Free roam on the course: drive a cart, play any hole (round 66)
##   --championship N     play championship N instead of free play (skips the menu):
##                        0 Founders Invitational, 1 Summit Championship,
##                        2 Seaboard Open, 3 Continental Championship
##   --length L           championship length: 0 = final round (18 holes),
##                        1 = quick 9, 2 = full event (4 rounds)
##   --field F            championship field: 0 = Amateur, 1 = Pro, 2 = Legend
##   --quality Q          graphics: 0 = Balanced, 1 = High, 2 = Ultra
##   --light L            time of day: 0 = Midday, 1 = Morning, 2 = Golden hour
##   --weather W          0 = Clear, 1 = Scattered cloud, 2 = Overcast, 3 = Light rain, 4 = Random
##                        (round 98; the computer player plays in clear weather unless asked)
##   --autoplay           the game plays itself
##   --shots DIR          save a screenshot every few seconds into DIR
##   --every S            seconds between those screenshots (default 3)
##   --menu-shot DIR      save a picture of the start menu and quit
##   --menu-mode M        start menu page: 0 free play, 1 championship, 2 driving range, 3 short game,
##                        4 match play, 5 challenges, 6 free roam, 7 records (round 112 order)
##   --seconds S          quit after S seconds
##   --frametimes         print frame times and draw counts (by game state) at quit
##   --audit              print AUDIT lines for things that look wrong (tests)
##   --human              with --autoplay: play at a person's pace
##   --spikes MS          with --frametimes, print every frame slower than MS
##   --laptop             laptop mode even on the full renderer
##   --desktop            no laptop mode, even on the lighter renderer
##   --no-auto-renderer   don't switch renderer by itself on laptop chips
##   --resume K           carry on the saved round: play or champ (skips the menu)
##   --save-resume        with --autoplay: still save the round in progress (tests)

const SETTINGS := Championship.SETTINGS   # user://settings.cfg

var menu: StartMenu
var game: Game
var opts := {}
var shot_dir := ""
var shot_t := 0.0
var shot_n := 0
var run_t := 0.0
var _last_frame_us := 0
var _res_us := 0
var frame_ms := {}     # game state name -> PackedFloat32Array of frame ms
var _camlog := PackedStringArray()   # --camlog FILE: camera and ball each frame (--jitterfps: uneven frame rate, 18 to 40 fps, like a struggling laptop)
var render_sum := {}   # game state name -> [frames, draw calls, primitives, objects]


func _ready() -> void:
	InputSetup.setup()
	Hud.apply_saved_window()     # round 100: fullscreen or a window, once chosen
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_args()
	# On a laptop chip, switch to the lighter renderer (restarts once).
	if Perf.pick_renderer(opts):
		get_tree().quit()
		return
	Perf.detect(opts)
	if opts.has("shots"):
		DirAccess.make_dir_recursive_absolute(opts["shots"])
	var cfg := _load_settings()
	if opts.has("resume"):
		resume_game(str(opts["resume"]), int(opts.get("quality", cfg["quality"])))
	elif opts.has("championship"):
		start_championship(int(opts["championship"]), int(opts.get("length", cfg["length"])), int(opts.get("field", cfg["level"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])))
	elif opts.has("match"):
		start_match(int(opts.get("course", cfg["course"])), int(opts.get("holes", cfg["mode"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])), int(opts["match"]))
	elif opts.has("challenge"):
		start_challenge(int(opts.get("course", cfg["course"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])), int(opts["challenge"]))
	elif opts.has("roam"):
		start_roam(int(opts.get("course", cfg["course"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])))
	elif opts.has("range"):
		start_range(int(opts.get("course", cfg["course"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])))
	elif opts.has("practice"):
		start_practice(int(opts.get("course", cfg["course"])), int(opts.get("quality", cfg["quality"])), int(opts.get("light", cfg["light"])))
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
	d["quality"] = clampi(d["quality"], StartMenu.Q_MIN, StartMenu.Q_MAX)
	d["light"] = clampi(d["light"], 0, StartMenu.LIGHT.size() - 1)
	d["menu_mode"] = clampi(d["menu_mode"], 0, StartMenu.MENU_MODES.size() - 1)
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
	# Round 108: the menu is always drawn at full resolution.
	Perf.low = false
	Perf.start_resolution(get_viewport())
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
		menu.menu_mode = clampi(int(opts["menu-mode"]), 0, StartMenu.MENU_MODES.size() - 1)
	add_child(menu)
	menu.play.connect(start_game)
	menu.practice.connect(start_practice)
	menu.roam.connect(start_roam)
	menu.driving_range.connect(start_range)
	menu.challenge.connect(start_challenge)
	menu.match_play.connect(start_match)
	menu.play_championship.connect(start_championship)
	menu.resume.connect(resume_game)
	if opts.has("menu-shot"):
		await get_tree().create_timer(6.0).timeout
		_save_shot(opts["menu-shot"], "menu")
		get_tree().quit()


func start_game(c: int, m: int, q: int, l: int = 0) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	m = clampi(m, 0, StartMenu.MODES.size() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	l = clampi(l, 0, StartMenu.LIGHT.size() - 1)
	_save_settings(c, m, q, l)
	var party := clampi(int(opts.get("players", Game.load_players() + 1)), 1, Game.PLAYER_COUNTS.size())
	if party == 1:
		SavedRound.clear("play")     # a new round replaces the one in progress (round 50: a multiplayer round isn't saved, so it keeps it)
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.setup(c, m, q, l)
	game.party_size = party
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = not game.autoplay or opts.has("save-resume")
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


## Round 43: practice on a course (no score, nothing saved; the round in
## progress, if any, is kept).
func start_practice(c: int, q: int, l: int = 0) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	if not opts.has("autoplay"):
		_save_values("play", {"menu_mode": StartMenu.SHORT_PAGE})     # round 112: back on this page afterwards
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.practice = true
	game.setup(c, 0, q, l)
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = false
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


## Round 112: the driving range of a course (nothing saved; the round in
## progress, if any, is kept). It plays like practice: one spot, the ball
## comes back.
func start_range(c: int, q: int, l: int = 0) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	if not opts.has("autoplay"):
		_save_values("play", {"menu_mode": StartMenu.RANGE_PAGE})     # back on the range page afterwards
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.practice = true
	game.driving_range = true
	game.setup(c, 0, q, l)
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = false
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


## Round 66: Free roam on a course (nothing saved).
func start_roam(c: int, q: int, l: int = 0) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	if not opts.has("autoplay"):
		_save_values("play", {"menu_mode": StartMenu.ROAM_PAGE})     # round 117: back on this page afterwards
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.roam = true
	game.setup(c, 0, q, l)
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = false
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


## Round 53: a challenge on a course (nothing saved but the best result).
func start_challenge(c: int, q: int, l: int, kind: int) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	if not opts.has("autoplay"):
		_save_values("play", {"menu_mode": StartMenu.CHALLENGE_PAGE})     # round 117: back on this page afterwards
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.practice = true
	game.challenge = clampi(kind, 0, Game.CHALLENGES.size() - 1)
	game.setup(c, 0, q, l)
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = false
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


## Round 47: match play against a computer rival (not saved to resume; a
## free-play round in progress is kept).
func start_match(c: int, m: int, q: int, l: int, rival: int) -> void:
	c = clampi(c, 0, CourseCatalog.course_count() - 1)
	m = clampi(m, 0, StartMenu.MODES.size() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	if not opts.has("autoplay"):
		_save_values("play", {"menu_mode": StartMenu.MATCH_PAGE})     # round 117: back on this page afterwards
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.match_level = clampi(rival, 0, Game.MATCH_RIVALS.size() - 1)
	game.setup(c, m, q, l)
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = false
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


## Round 23: carries on the saved round of this kind ("play" or "champ").
func resume_game(kind: String, q: int) -> void:
	var d := SavedRound.load_round(kind)
	if d.is_empty():
		show_menu()
		return
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	if kind == "champ":
		var c := Championship.new(int(d["event"]), int(d["length"]), int(d["level"]))
		if not c.load_save(d["champ"]):
			SavedRound.clear("champ")
			game.free()
			game = null
			show_menu()
			return
		var cfg := _load_settings()
		game.setup_championship(c, q, cfg["light"])
	else:
		game.setup(int(d["course"]), int(d["mode"]), q, clampi(int(d.get("light", 0)), 0, StartMenu.LIGHT.size() - 1))
	game.resume_state = d
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = not game.autoplay or opts.has("save-resume")
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


func start_championship(ev: int, length: int, level: int, q: int, l: int = 0) -> void:
	ev = clampi(ev, 0, Championship.EVENTS.size() - 1)
	length = clampi(length, 0, Championship.LENGTHS.size() - 1)
	level = clampi(level, 0, Championship.LEVELS.size() - 1)
	q = clampi(q, StartMenu.Q_MIN, StartMenu.Q_MAX)
	l = clampi(l, 0, StartMenu.LIGHT.size() - 1)
	_save_values("play", {"quality": q, "light": l, "menu_mode": 1})
	_save_values("championship", {"event": ev, "length": length, "level": level})
	SavedRound.clear("champ")    # a new event replaces the one in progress
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.setup_championship(Championship.new(ev, length, level), q, l)
	game.autoplay = opts.has("autoplay")
	game.weather_choice = int(opts.get("weather", -1))   # round 98
	game.hold_aim = opts.has("hold")
	game.human_pace = opts.has("human")
	game.save_progress = not game.autoplay or opts.has("save-resume")
	add_child(game)
	_add_audit()
	game.exit_to_menu.connect(show_menu)


func _process(dt: float) -> void:
	run_t += dt
	var now := Time.get_ticks_usec()
	if _res_us > 0 and not opts.has("breakdown"):
		Perf.update_resolution(get_viewport(), float(now - _res_us) / 1e6)
	_res_us = now
	if opts.has("frametimes"):
		_record_frame()
	if opts.has("jitterfps"):
		# Test only: uneven frame times like a struggling laptop.
		Engine.max_fps = randi_range(18, 40)
	if opts.has("camlog") and game and is_instance_valid(game) and game.cam:
		var c: Camera3D = game.cam
		var bp: Vector3 = game.ball.pos if game.state == Game.S.FLIGHT else game.ball_pos
		_camlog.append(("%.4f %.4f %s %.3f %.3f %.3f %.3f %.3f %.3f %.2f %.3f %.3f %.3f" % [Time.get_ticks_msec() / 1000.0, dt, Game.S.keys()[game.state],
			c.global_position.x, c.global_position.y, c.global_position.z, game.cam.look.x, game.cam.look.y, game.cam.look.z, c.fov, bp.x, bp.y, bp.z]) + (" %.2f" % (game.hud.dip.modulate.a if game.hud.dip.visible else 0.0)))
	if opts.has("hide") or opts.has("noshadow") or opts.has("msaa") or opts.has("scale"):
		_test_toggles(dt)
	if opts.has("breakdown") and game and is_instance_valid(game) and game.state == Game.S.AIM and game.state_t > 2.0:
		_breakdown_step()
	if opts.has("census") and game and is_instance_valid(game) and game.state == Game.S.AIM and game.state_t > 2.0 and not _census_done:
		_census_done = true
		_census()
	# Wall-clock seconds (frame deltas are capped, so on a very slow
	# machine run_t would lag far behind real time).
	if opts.has("seconds") and Time.get_ticks_msec() / 1000.0 > float(opts["seconds"]):
		if opts.has("frametimes"):
			_print_frame_stats()
		if opts.has("camlog"):
			var f := FileAccess.open(str(opts["camlog"]), FileAccess.WRITE)
			f.store_string("\n".join(_camlog))
			f.close()
		get_tree().quit()
	if shot_dir != "":
		shot_t += dt
		if shot_t > float(opts.get("every", 3.0)):
			shot_t = 0.0
			shot_n += 1
			var st: String = Game.S.keys()[game.state] if game and is_instance_valid(game) else "MENU"
			if game and is_instance_valid(game) and game.cam and game.cam.gliding():
				st += "_glide"
			# Round 115 (test only): --shotstates FLIGHT,HOLE_DONE keeps just those.
			if not opts.has("shotstates") or String(opts["shotstates"]).split(",").has(st.get_slice("_glide", 0)):
				_save_shot(shot_dir, "shot_%03d_%s" % [shot_n, st])


func _save_shot(dir: String, n: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [dir, n])


## Testing only: switch parts of the picture off to see what they cost.
##   --hide grass,crowd,foliage,...  hide everything drawn with those shaders
##   --noshadow  sun shadows off     --msaa 0|2|4     --scale 0.5..1
var _toggle_t := 0.0
func _test_toggles(dt: float) -> void:
	_toggle_t -= dt
	if _toggle_t > 0.0 or game == null or not is_instance_valid(game):
		return
	_toggle_t = 2.0
	if opts.has("msaa"):
		get_viewport().msaa_3d = {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X}.get(int(opts["msaa"]), Viewport.MSAA_2X)
	if opts.has("scale"):
		get_viewport().scaling_3d_scale = float(opts["scale"])
	if opts.has("noshadow") and game.env:
		game.env.sun.shadow_enabled = false
	if opts.has("hide"):
		var keys := String(opts["hide"]).split(",")
		for n in game.find_children("*", "GeometryInstance3D", true, false):
			var g := n as GeometryInstance3D
			var m := g.material_override
			if m == null and g is MeshInstance3D and (g as MeshInstance3D).mesh and (g as MeshInstance3D).mesh.get_surface_count() > 0:
				m = (g as MeshInstance3D).mesh.surface_get_material(0)
			var path := ""
			if m is ShaderMaterial and (m as ShaderMaterial).shader:
				path = (m as ShaderMaterial).shader.resource_path
			elif m is StandardMaterial3D:
				path = "standard"
			elif m == null:
				path = "none"
			for k in keys:
				if path.contains(k):
					g.visible = false


## Testing only: triangles in the scene by shader (all instances, before
## any culling), and how many of them cast shadows.
var _census_done := false
func _census() -> void:
	var by := {}
	for n in game.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.is_visible_in_tree():
			continue
		var mesh: Mesh = null
		var inst := 1
		if g is MeshInstance3D:
			mesh = (g as MeshInstance3D).mesh
		elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
			var mm := (g as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			inst = mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
		if mesh == null:
			continue
		var tris := 0
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var m := g.material_override
		if m == null and mesh.get_surface_count() > 0:
			m = mesh.surface_get_material(0)
		var path := "none"
		if m is ShaderMaterial and (m as ShaderMaterial).shader:
			path = (m as ShaderMaterial).shader.resource_path.get_file()
		elif m is StandardMaterial3D:
			path = "standard"
		var key := "%s%s" % [path, " (shadow)" if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else ""]
		if not by.has(key):
			by[key] = [0, 0, 0]
		by[key][0] += 1
		by[key][1] += inst
		by[key][2] += tris * inst
	var keys := by.keys()
	keys.sort_custom(func(a, b): return by[a][2] > by[b][2])
	for k in keys:
		print("CENSUS %-32s nodes=%5d instances=%7d tris=%8.0fk" % [k, by[k][0], by[k][1], by[k][2] / 1000.0])


## Testing only: switches one part of the picture off at a time while
## aiming, and prints what each part costs (draw calls, triangles, ms).
const BREAKDOWN := ["all", "noshadow", "foliage", "crowd", "grass", "flowers", "terrain", "standard", "water", "life_", "all"]
## Round 106: --bd-list a,b,c measures those stages instead ("builtin" is
## the shaders made in code, such as Balanced's ground; "shadowonly" the
## shadow-only stand-ins); --bd-skip N skips N more frames after a switch.
var _bd_names: Array = BREAKDOWN
var _bd_stage := -1
var _bd_frame := 0
var _bd_sum := [0.0, 0.0, 0.0, 0]
var _bd_us := 0
func _breakdown_step() -> void:
	var now := Time.get_ticks_usec()
	if _bd_stage < 0:
		# Round 106: hold the game still (camera, golfer, flight) so every
		# stage measures the very same view.
		get_tree().paused = true
		if opts.has("bd-list"):
			_bd_names = Array(String(opts["bd-list"]).split(","))
		_bd_stage = 0
		_bd_apply()
	else:
		_bd_frame += 1
		if _bd_frame >= 3 + int(opts.get("bd-skip", 0)):   # the first frames after a switch are skipped (shaders compiling)
			_bd_sum[0] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			_bd_sum[1] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			_bd_sum[2] += float(now - _bd_us) / 1000.0
			_bd_sum[3] += 1
		if _bd_frame >= 3 + int(opts.get("bd-skip", 0)) + int(opts.get("bd-frames", 4)):
			var k: float = maxf(_bd_sum[3], 1)
			print("BREAKDOWN %-10s draws=%5.0f prims=%7.0fk ms=%8.1f" % [_bd_names[_bd_stage], _bd_sum[0] / k, _bd_sum[1] / k / 1000.0, _bd_sum[2] / k])
			_bd_sum = [0.0, 0.0, 0.0, 0]
			_bd_frame = 0
			_bd_stage += 1
			if _bd_stage >= _bd_names.size():
				get_tree().quit()
				return
			_bd_apply()
	_bd_us = now


func _bd_apply() -> void:
	var what: String = _bd_names[_bd_stage]
	game.env.sun.shadow_enabled = what != "noshadow"
	# Round 106: stages that change a setting instead of hiding things:
	# scale:S (3D resolution), filter:N (sun shadow filter, 0 = hard),
	# msaa:N (0, 2 or 4).
	var vp := get_viewport()
	if not has_meta("bd_scale"):
		set_meta("bd_scale", vp.scaling_3d_scale)
		set_meta("bd_msaa", vp.msaa_3d)
	vp.scaling_3d_scale = float(what.get_slice(":", 1)) if what.begins_with("scale:") else float(get_meta("bd_scale"))
	vp.msaa_3d = ({0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X}.get(int(what.get_slice(":", 1)), Viewport.MSAA_2X) if what.begins_with("msaa:") else int(get_meta("bd_msaa"))) as Viewport.MSAA
	# (Otherwise the game's own filter, as Game sets it.)
	var own := RenderingServer.SHADOW_QUALITY_SOFT_LOW if Perf.laptop else (RenderingServer.SHADOW_QUALITY_SOFT_HIGH if game.quality >= 2 else RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	RenderingServer.directional_soft_shadow_filter_set_quality((int(what.get_slice(":", 1)) if what.begins_with("filter:") else own) as RenderingServer.ShadowQuality)
	if what.contains(":"):
		what = "all"
	for n in game.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.has_meta("bd_vis"):
			g.set_meta("bd_vis", g.visible)
		var path := _shader_name(g)
		var hide := what not in ["all", "noshadow"] and path.contains(what)
		if what == "shadowonly":
			# Round 106: the shadow-only stand-ins (light trees, terrain).
			hide = g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		g.visible = bool(g.get_meta("bd_vis")) and not hide


static func _shader_name(g: GeometryInstance3D) -> String:
	var m := g.material_override
	if m == null and g is MeshInstance3D and (g as MeshInstance3D).mesh and (g as MeshInstance3D).mesh.get_surface_count() > 0:
		m = (g as MeshInstance3D).mesh.surface_get_material(0)
	if m == null and g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh and (g as MultiMeshInstance3D).multimesh.mesh and (g as MultiMeshInstance3D).multimesh.mesh.get_surface_count() > 0:
		m = (g as MultiMeshInstance3D).multimesh.mesh.surface_get_material(0)
	if m is ShaderMaterial and (m as ShaderMaterial).shader:
		var f := (m as ShaderMaterial).shader.resource_path.get_file()
		return f if f != "" else "builtin"
	if m is StandardMaterial3D:
		return "standard"
	return "none"


func _record_frame() -> void:
	var st := "MENU"
	if game and is_instance_valid(game):
		st = Game.S.keys()[game.state]
	if not frame_ms.has(st):
		frame_ms[st] = PackedFloat32Array()
	var now := Time.get_ticks_usec()
	if _last_frame_us > 0:
		var ms := float(now - _last_frame_us) / 1000.0
		frame_ms[st].append(ms)
		if opts.has("spikes") and ms > float(opts["spikes"]):
			print("SPIKE %s t=%.2f %.1f ms" % [st, game.state_t if game and is_instance_valid(game) else 0.0, ms])
	if not render_sum.has(st):
		render_sum[st] = [0, 0.0, 0.0, 0.0]
	var r: Array = render_sum[st]
	r[0] += 1
	r[1] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	r[2] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	r[3] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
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
		if render_sum.has(st):
			var r: Array = render_sum[st]
			var n2: float = maxf(r[0], 1)
			print("RENDER %-10s draws=%.0f prims=%.0fk objects=%.0f" % [st, r[1] / n2, r[2] / n2 / 1000.0, r[3] / n2])


func _add_audit() -> void:
	if not opts.has("audit"):
		return
	var a: Node = load("res://tools/audit.gd").new()
	a.set("game", game)
	add_child(a)
