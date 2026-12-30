extends SceneTree
## Round 98: checks the weather.
##  1. Clear is the course's own look, unchanged: theme_for_weather leaves
##     the theme as it is, and a WorldEnv made for clear weather has the
##     same sun, sky, fog and grade values as one made without a weather
##     (the call before round 98); the ground is dry and there is no rain.
##  2. Overcast and light rain: weaker sun, more sky light, faint soft
##     shadows, the cloud deck and thicker haze; light rain adds the rain
##     streaks (one mesh) and wets the ground; overcast adds nothing drawn.
##  3. The ball in light rain: slower greens (a putt rolls a little less
##     far) and softer fairways (less roll after landing); clear rolls
##     exactly as before (the course's own conditions).
##  5. Round 101: the photographic grey days of High and Ultra: the grey
##     grade table, the photographic deck, fainter shadows, the rain
##     details (puddles, splashes, glossy greens: the global
##     weather_rain_fx) and the raindrop rings on the water, each on only
##     in its weather on the full renderer; Balanced and clear weather
##     keep round 98's values exactly.
##  4. The weather is picked and kept: the menu's choice is saved, Random
##     gives one of the four, the computer player plays in clear weather,
##     and a saved round keeps its weather when it is resumed (through
##     the start menu's Resume, the whole way to the first shot).
## Run: godot --headless --path . --script tools/weather_test.gd
## Prints PASS / FAIL lines and "WEATHER TEST DONE, fails: N".
## (It keeps a copy of user://settings.cfg and puts it back at the end.)

var fails := 0
var _backup := ""
var _had := false


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	_had = FileAccess.file_exists(SavedRound.SETTINGS)
	if _had:
		_backup = FileAccess.get_file_as_string(SavedRound.SETTINGS)
	_clear_test()
	_grey_test()
	_ball_test()
	_photo_test()
	_pick_test()
	_resume_test()


func _restore() -> void:
	if _had:
		var f := FileAccess.open(SavedRound.SETTINGS, FileAccess.WRITE)
		f.store_string(_backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SavedRound.SETTINGS))


func _env_values(w: WorldEnv) -> Array:
	var e := w.env
	var s := w.sun
	return [e.ambient_light_color, e.ambient_light_energy, e.ambient_light_sky_contribution, e.tonemap_exposure,
		e.fog_density, e.fog_light_color, e.fog_sun_scatter, e.adjustment_saturation, e.adjustment_contrast,
		e.glow_intensity, s.light_color, s.light_energy, s.shadow_opacity, s.shadow_blur, s.light_angular_distance,
		s.rotation, w.sky_mat.get_shader_parameter("zenith_col"), w.sky_mat.get_shader_parameter("horizon_col"),
		w.sky_mat.get_shader_parameter("cloud_cover"), w.sky_mat.get_shader_parameter("overcast")]


func _clear_test() -> void:
	for c in CourseCatalog.course_count():
		var theme: Dictionary = CourseCatalog.get_course(c)["theme"]
		for light in WorldEnv.LIGHTS.size():
			var lit := WorldEnv.theme_for_light(theme, light)
			_check(WorldEnv.theme_for_weather(lit, 0) == lit, "clear leaves the sky of course %d, light %d as it was" % [c, light])
		for q in 3:
			var a := WorldEnv.create(theme, q, 0)
			var b := WorldEnv.create(theme, q, 0, 0)
			root.add_child(a)
			root.add_child(b)
			_check(_env_values(a) == _env_values(b), "clear weather builds the same light as before (course %d, quality %d)" % [c, q])
			_check(b.atmosphere.rain == null and b.atmosphere.get_node_or_null("Rain") == null, "no rain in clear weather (course %d, quality %d)" % [c, q])
			_check(float(b.lit.get("wet", 0.0)) == 0.0, "the ground is dry in clear weather")
			_check(b.atmosphere.cloud_mat.get_shader_parameter("overcast") == null, "the cloud dome is as before in clear weather")
			a.free()
			b.free()


func _grey_test() -> void:
	var theme: Dictionary = CourseCatalog.get_course(1)["theme"]
	for q in 3:
		var clear := WorldEnv.create(theme, q, 0, 0)
		root.add_child(clear)
		var cv := _env_values(clear)
		var kids_clear := clear.atmosphere.get_child_count()
		for w in [1, 2, 3]:
			var e := WorldEnv.create(theme, q, 0, w)
			root.add_child(e)
			var name: String = WorldEnv.WEATHERS[w]
			if w == 1:
				_check(float(e.sky_mat.get_shader_parameter("cloud_cover")) > float(cv[18]), "%s: more cloud (quality %d)" % [name, q])
				_check(e.sun.light_energy == clear.sun.light_energy and e.sun.shadow_opacity == 1.0, "%s: the sun as on a clear day" % name)
			else:
				_check(e.sun.light_energy < clear.sun.light_energy * 0.5, "%s: the sun is weak behind the cloud (%.2f vs %.2f)" % [name, e.sun.light_energy, clear.sun.light_energy])
				_check(e.env.ambient_light_energy > clear.env.ambient_light_energy, "%s: more of the light comes from the sky" % name)
				_check(e.sun.shadow_opacity < 0.5 and e.sun.shadow_blur > clear.sun.shadow_blur, "%s: faint, soft shadows" % name)
				_check(e.env.fog_density > clear.env.fog_density * 1.5, "%s: hazier distance" % name)
				_check(float(e.sky_mat.get_shader_parameter("overcast")) == 1.0, "%s: the cloud deck covers the sky" % name)
				_check(e.env.adjustment_saturation < clear.env.adjustment_saturation, "%s: less colour" % name)
			var wet := float(e.lit.get("wet", 0.0))
			if w == 3:
				var r: MeshInstance3D = e.atmosphere.rain
				_check(r != null and r.mesh.get_surface_count() == 1, "%s: rain is one mesh (one draw)" % name)
				if r:
					var n := (r.mesh as ArrayMesh).surface_get_array_len(0) / 4
					_check(n == int(Atmosphere.RAIN_STREAKS[q]), "%s: %d streaks on quality %d" % [name, n, q])
				_check(wet == 1.0, "%s: the ground is wet" % name)
			else:
				_check(e.atmosphere.rain == null and e.atmosphere.get_child_count() == kids_clear, "%s: nothing more drawn than on a clear day (quality %d)" % [name, q])
				_check(wet == 0.0, "%s: the ground is dry" % name)
			e.free()
		clear.free()


## Rolls putts and approach shots on a few holes in clear weather and in
## light rain and compares how far they go.
func _ball_test() -> void:
	var theme: Dictionary = CourseCatalog.get_course(1)["theme"]
	CourseCatalog.apply_conditions(theme)
	var gs0 := BallPhysics.green_speed
	var fm0 := BallPhysics.firmness
	_check(gs0 == float(theme["green_speed"]) and fm0 == float(theme["firm"]), "conditions as the course's own without a weather")
	CourseCatalog.apply_conditions(theme, 0)
	_check(BallPhysics.green_speed == gs0 and BallPhysics.firmness == fm0, "clear weather keeps the course's own conditions")
	_check(CourseCatalog.conditions_text(theme, 0) == CourseCatalog.conditions_text(theme), "clear weather: the same conditions line")
	CourseCatalog.apply_conditions(theme, 2)
	_check(BallPhysics.green_speed == gs0 and BallPhysics.firmness == fm0, "overcast plays as clear")
	CourseCatalog.apply_conditions(theme, 3)
	_check(BallPhysics.green_speed < gs0 and BallPhysics.firmness < fm0, "light rain: slower greens, softer fairways (%.2f %.2f)" % [BallPhysics.green_speed, BallPhysics.firmness])
	print("conditions: ", CourseCatalog.conditions_text(theme, 0), "  |  ", CourseCatalog.conditions_text(theme, 3))
	_check(CourseCatalog.conditions_text(theme, 3).ends_with("Light rain"), "the loading card names the rain")
	var putt := {0: 0.0, 3: 0.0}
	var roll := {0: 0.0, 3: 0.0}
	for w in [0, 3]:
		CourseCatalog.apply_conditions(theme, w)
		for h in [0, 4, 9, 13]:
			var lay := HoleLayout.new(1, h)
			var wld := HoleWorld.create_physics_only(lay)
			# Putts from beside the pin, away from it (so none drops).
			for k in 6:
				var a := TAU * k / 6.0
				var from2: Vector2 = lay.pin + Vector2.from_angle(a) * 2.0
				var pos := Vector3(from2.x, wld.terrain.height(from2.x, from2.y) + BallPhysics.RADIUS, from2.y)
				var b := BallPhysics.new(wld)
				b.wind = Vector3.ZERO
				b.launch(pos, Vector2.from_angle(a), 2.2, 0.0, 0.0, 0.0)
				var t := 0.0
				while b.is_moving() and t < 30.0:
					b.step(1.0 / 60.0)
					t += 1.0 / 60.0
				putt[w] += Vector2(b.pos.x, b.pos.z).distance_to(from2)
			# A pitch landing on the fairway: how far it runs after landing.
			var s := lay.route_cum[lay.route_cum.size() - 1] * 0.45
			var p2 := lay.route_point(s)
			var d2 := lay.route_dir(s)
			var from := p2 - d2 * 60.0
			var pos2 := Vector3(from.x, wld.terrain.height(from.x, from.y) + BallPhysics.RADIUS, from.y)
			var r := BallPhysics.predict(wld, pos2, d2, 24.0, 30.0, 3500.0, 0.0, Vector3.ZERO, 20.0)
			var carry: Vector3 = r["carry"]
			var rest: Vector3 = r["rest"]
			roll[w] += Vector2(carry.x, carry.z).distance_to(Vector2(rest.x, rest.z))
			wld.free()
	print("putt distance clear %.2f m, rain %.2f m; roll after landing clear %.2f m, rain %.2f m" % [putt[0] / 24.0, putt[3] / 24.0, roll[0] / 4.0, roll[3] / 4.0])
	_check(putt[3] < putt[0] * 0.98 and putt[3] > putt[0] * 0.8, "light rain: putts roll a little less far (%.0f%%)" % (100.0 * putt[3] / putt[0]))
	_check(roll[3] < roll[0] and roll[3] > roll[0] * 0.5, "light rain: less run on the fairway (%.0f%%)" % (100.0 * roll[3] / maxf(roll[0], 0.01)))
	CourseCatalog.apply_conditions(theme)


func _photo_test() -> void:
	var lay := HoleLayout.new(1, 10)
	if lay.pond_count == 0:
		for h in 18:
			lay = HoleLayout.new(1, h)
			if lay.pond_count > 0:
				break
	var theme: Dictionary = lay.theme
	var full := RenderingServer.get_current_rendering_method() == "forward_plus"
	print("photo test on ", RenderingServer.get_current_rendering_method())
	for q in 3:
		var world := HoleWorld.create(lay, q)
		root.add_child(world)
		_check(world.water_mats.size() > 0, "the hole has water (quality %d)" % q)
		for w in WorldEnv.WEATHERS.size():
			var e := WorldEnv.create(theme, q, 0, w)
			root.add_child(e)
			var photo := e.photo > 0
			var name: String = WorldEnv.WEATHERS[w]
			var want := 1.0 if photo and w == 3 else 0.0
			# (The headless renderer keeps no global shader values: it reads null.)
			var gv = RenderingServer.global_shader_parameter_get("weather_rain_fx")
			_check(e.rain_fx == want and (gv == null or float(gv) == want),
				"%s, quality %d: rain details %s" % [name, q, "on" if want > 0.0 else "off"])
			# (This test runs before the scene tree starts, so the sky's
			# node_added hook hasn't seen the hole: hand it over as the game's
			# tree does.)
			e.atmosphere._attach_world(world)
			var rings := 0.0
			for m in world.water_mats:
				var v = m.get_shader_parameter("rain_rings")
				rings = maxf(rings, float(v) if v != null else 0.0)
			_check(rings == want, "%s, quality %d: raindrop rings on the water %s" % [name, q, "on" if want > 0.0 else "off"])
			var deck = e.sky_mat.get_shader_parameter("deck_photo")
			var cdeck = e.atmosphere.cloud_mat.get_shader_parameter("deck_photo")
			var lut = e.env.adjustment_color_correction
			if photo and w >= 2:
				_check(int(deck) == w - 1 and int(cdeck) == w - 1, "%s, quality %d: the photographic deck" % [name, q])
				_check(lut == WorldEnv.grade_lut(0, w - 1) and lut != WorldEnv.grade_lut(0, 0), "%s, quality %d: the grey day's grade" % [name, q])
				_check(is_equal_approx(e.sun.shadow_opacity, WorldEnv.PHOTO_SHADOW[w]), "%s, quality %d: fainter shadows (%.2f)" % [name, q, e.sun.shadow_opacity])
				if e.atmosphere.rain:
					_check(e.atmosphere.rain_mat.get_shader_parameter("near_fade") != null, "%s, quality %d: the finer streaks" % [name, q])
			else:
				_check(deck == null and cdeck == null, "%s, quality %d: the deck as round 98 made it" % [name, q])
				if photo:
					_check(lut == WorldEnv.grade_lut(0, 0), "%s, quality %d: the clear-day grade" % [name, q])
				else:
					_check(lut == null, "%s, quality %d: no grade table" % [name, q])
				if w >= 2:
					_check(is_equal_approx(e.sun.shadow_opacity, float(e.lit["shadow_opacity"])), "%s, quality %d: round 98's shadows" % [name, q])
				if e.atmosphere.rain:
					_check(e.atmosphere.rain_mat.get_shader_parameter("near_fade") == null, "%s, quality %d: round 98's streaks" % [name, q])
			if q == 0:
				_check(not photo, "Balanced has no photographic look")
			elif full:
				_check(photo, "quality %d on the full renderer has the photographic look" % q)
			e.free()
		world.free()
	# The grey tables leave the clear one alone, and are flatter and cooler.
	var c := Color(0.85, 0.8, 0.7)
	var g1 := WorldEnv._grade_grey(c, 1)
	var g2 := WorldEnv._grade_grey(c, 2)
	_check(g1.b / g1.r > c.b / c.r and g2.b / g2.r > g1.b / g1.r, "the grey grade cools the highlights (rain more)")
	var dark := WorldEnv._grade_grey(Color(0.05, 0.06, 0.05), 1)
	_check(dark.g > 0.06 and WorldEnv._grade_grey(Color(0.98, 0.98, 0.98), 1).g < 0.98, "the grey grade lifts the shade and holds back the highlights")
	RenderingServer.global_shader_parameter_set("weather_wet", 0.0)
	RenderingServer.global_shader_parameter_set("weather_rain_fx", 0.0)


func _pick_test() -> void:
	Game.save_weather(2)
	_check(Game.load_weather() == 2, "the menu's weather is saved")
	Game.save_weather(9)
	_check(Game.load_weather() == WorldEnv.WEATHER_CHOICES.size() - 1, "a damaged value stays in range")
	var g := Game.new()
	g.weather_choice = 3
	_check(g.pick_weather() == 3, "--weather picks the weather")
	g.weather_choice = WorldEnv.RANDOM_WEATHER
	var seen := {}
	for i in 400:
		var w := g.pick_weather()
		seen[w] = true
		if w < 0 or w >= WorldEnv.WEATHERS.size():
			seen["bad"] = true
	_check(not seen.has("bad") and seen.size() == 4, "Random picks each of the four weathers (%s)" % str(seen.keys()))
	_check(Game.random_weather(0.0) == 0 and Game.random_weather(0.999) == 3, "Random's odds cover the four")
	g.weather_choice = -1
	g.autoplay = true
	Game.save_weather(3)
	if not OS.has_environment("WEATHER"):
		_check(g.pick_weather() == 0, "the computer player plays in clear weather")
	g.autoplay = false
	_check(g.pick_weather() == 3, "a player gets the menu's weather")
	g.resume_state = {"weather": 2}
	_check(g.pick_weather() == 2, "a resumed round keeps its own weather, whatever the menu says now")
	g.free()


func _resume_test() -> void:
	# Save a free-play round started in light rain, as the game does after a hole.
	SavedRound.clear("play")
	Game.save_weather(0)
	var g := Game.new()
	g.setup(1, 1, 0, 0)
	g.weather = 3
	g.save_progress = true
	g.scores = [4]
	for i in g.holes.size() - 1:
		g.scores.append(null)
	g._save_resume(1)
	g.free()
	var d := SavedRound.load_round("play")
	_check(not d.is_empty() and int(d.get("weather", -1)) == 3, "the saved round keeps its weather")
	# Resume it from the start menu (the menu now says clear).
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.call("resume_game", "play", 0)
	var game: Game = null
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 300000:
		await process_frame
		game = main.get("game")
		if game and game.state == Game.S.AIM:
			break
	_check(game != null and game.state == Game.S.AIM, "the resumed round is ready to play")
	if game:
		_check(game.weather == 3 and game.env.weather == 3, "the resumed round is in light rain again")
		_check(game.env.atmosphere.rain != null, "it rains in the resumed round")
		_check(game.sfx.rain_level == 1.0 and game.sfx.life_allowed.has("rain"), "the rain is heard")
		var theme: Dictionary = game.theme
		_check(is_equal_approx(BallPhysics.green_speed, float(theme["green_speed"]) * WorldEnv.WEATHER_GREEN[3]), "and the greens are wet")
		_check(game.hole_k == 1, "on the next hole")
	_restore()
	main.queue_free()
	await process_frame
	print("WEATHER TEST DONE, fails: %d" % fails)
	quit(1 if fails > 0 else 0)
