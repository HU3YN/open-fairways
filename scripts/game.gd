class_name Game
extends Node3D
## One round of golf: loads each hole, runs aiming, the swing meter, the
## ball flight and the scoring. The HUD, camera, golfer and ball visuals
## are separate scripts; this one ties them together.
##
## Flow of a hole:
##   LOADING -> FLYOVER -> AIM -> BACKSWING (power) -> RETURN (accuracy)
##   -> SWING -> FLIGHT
##   -> RESULT -> (next shot: AIM) ... -> HOLED -> next hole / round over
##
## Championship mode (champ != null) adds: the simulated field and its
## leaderboard (championship.gd), broadcast captions (broadcast_hud.gd),
## the crowd and the caddy (gallery.gd and caddy.gd, loaded only if they
## exist), caddy advice for each shot, tougher pins, a playoff, and the
## results screen with the trophy (results_screen.gd, trophies.gd).

signal exit_to_menu

enum S { LOADING, FLYOVER, AIM, BACKSWING, RETURN, SWING, FLIGHT, RESULT, HOLE_DONE, ROUND_DONE, REPLAY, DRIVE }

const MAX_STROKES := 10
const FILL_TIME := 1.65     # seconds for the power marker to climb the whole bar (round 8: slower)
const NEEDLE_SPEED := 0.95  # how fast the marker comes back down (bars per second; round 8: slower)
const MISS_AT := -0.2       # marker position where a missed tap becomes a mishit
## Round 103: the falling marker never reaches the line sooner than this
## after the power click. On a short chip or putt (a low power) it used to
## get there in a tenth of a second, faster than anyone can react and
## inside the click debounce, so a well-timed tap could be thrown away and
## the shot became a mishit. Now it hangs at the top for the difference
## (the moment at the top of the backswing), then falls at the same speed
## as before, so the sweet spot lasts exactly as long as it did.
const RETURN_MIN_T := 0.32
var _return_hold := 0.0      # seconds the marker still hangs before falling
var return_rate := 0.0       # bars per second the marker falls this swing
var timing_ms := 0.0         # round 103: the tap's distance from the line, ms (+ early)

var course_i := 0
var holes: Array[int] = []
var hole_k := 0               # index into holes
var scores: Array = []        # strokes per hole (null until played)
var quality := 1
var light := 0                # time of day: 0 Midday, 1 Morning, 2 Golden hour
var weather := 0              # round 98: WorldEnv.WEATHERS, picked in _ready
var weather_choice := -1      # round 98: --weather from the command line; -1 = the menu's choice
var autoplay := false         # the game swings by itself (used for testing)
var roam := false             # round 66: Free roam (drive a cart, play any hole)
var hold_aim := false         # with autoplay: stay at the first aim (frame-time tests)
const DIP_OUT := 0.28     # seconds to dip to dark between shots
const DIP_IN := 0.45      # seconds to fade back in
var _dipping := false
var _skip_at := -1.0      # when the flyover skip was pressed (state time)
var human_pace := false       # with autoplay: play at a person's pace (feel tests)
var round_title := ""

var course: Dictionary
var theme: Dictionary
var layout: HoleLayout
var world: HoleWorld
var env: WorldEnv
var golfer: Golfer
var cam: CameraRig
var vis: ShotVisuals
var fx: ShotFx                     # round 85: divots, sand, splashes, marks (per hole)
var _fx_landed := false            # round 85: the shot's first landing has been shown
var hud: Hud
var sfx: Sfx
var ball: BallPhysics

var state := S.LOADING
var state_t := 0.0
var ball_pos := Vector3.ZERO
var lie := HoleLayout.Surf.TEE
var strokes := 0
var club := 0
var putt_range := 2
var spin_mode := 0
var shot_type := 0           # round 41: ShotMaker.ShotType (normal, punch, flop)
var shape_mode := 0          # round 18: -1 draw, 0 straight, +1 fade
var lie_slope := Vector2.ZERO  # round 18: ground at the ball (see ShotMaker.slope_at)
var lie_mod := ""              # round 19: "", "flier" or "buried" (see ShotMaker.lie_mod_at)
var plays_yds := -1           # round 19: "plays like" distance for the pin label, or -1
var _round_recorded := false  # round 20: this round's records are saved
var aim_dir := Vector2(0, 1)
var power := 0.0
var power_dir := 1.0          # +1 while the power marker climbs, -1 while it falls
var locked_power := 0.0
var needle := 0.0
var accuracy := 0.0
var wind := Vector3.ZERO
var wind_mph := 0.0
var preview_dirty := true
var preview_t := 0.0
var pin_power := -1.0
var landing_view := false
var lie_view := false        # round 55: the low look at the ball


## Round 55: what the ball view says about the lie: [head, line].
func _lie_words() -> Array:
	var nm: String = HoleLayout.SURF_NAMES[lie]
	var line := ""
	if lie_mod == "buried":
		line = "Buried in the sand: it comes out short and low"
	elif lie_mod == "flier":
		line = "A flier: little spin, it flies further and runs"
	elif lie_mod == "divot":
		line = "In an old divot: it comes out lower, with less spin"
	elif lie_mod == "sitting":
		line = "Sitting up on the grass: a good lie for the rough"
	else:
		match lie:
			HoleLayout.Surf.TEE:
				line = "On the tee box"
			HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.GREEN:
				line = "A clean lie"
			HoleLayout.Surf.FIRST_CUT, HoleLayout.Surf.COLLECTION, HoleLayout.Surf.FRINGE:
				line = "Sitting up nicely"
			HoleLayout.Surf.ROUGH:
				line = "Down in the grass: less spin, less control"
			HoleLayout.Surf.SAND:
				line = "Sitting on top of the sand"
			HoleLayout.Surf.WASTE:
				line = "On hard, sandy ground"
	var sl := ShotMaker.slope_words(lie_slope)
	if sl != "" and lie != HoleLayout.Surf.GREEN:
		line += "  ·  " + sl.to_lower()
	if _stance_wet:
		line += "  ·  feet in the water"
	return [nm, line]
var shot_from := Vector3.ZERO
var flight_track := PackedVector2Array()
var result_wait := 0.0
var pending_result := ""
var help_shown_once := false
var scorecard_open := false
var help_open := false
var paused := false
var last_bounce_sound := 0.0
var fast_forward := false
var rmb_drag := false
var hole_rng := RandomNumberGenerator.new()

# Round 9: swing clicks are read as input events, not polled once a frame.
# Each press is time-stamped, so the power and accuracy are taken where the
# marker was at the moment you clicked, even when the frame rate is low.
# A second press within SWING_DEBOUNCE of the last one (a mouse that
# chatters, or a double click) is ignored, and so are clicks that open or
# close menus.
const SWING_DEBOUNCE_US := 140000   # 0.14 s between accepted swing clicks
const SWING_BUFFER_US := 150000     # a press waits this long to be used
var _press_us := -1                 # time of the waiting press, or -1
var _last_press_us := -10000000
var _input_block_us := 0            # ignore swing presses before this time
var _marker_us := 0                 # time the swing marker was last moved

# Championship mode
const GALLERY_PATH := "res://scripts/gallery.gd"
const CADDY_PATH := "res://scripts/caddy.gd"
const TROPHY_PATH := "res://scripts/trophies.gd"
var champ: Championship = null
var bcast: BroadcastHud
var results: ResultsScreen
var gallery: Node3D           # the crowd (another script; may not exist)
var caddy3d: Node3D           # the caddy walking with you (may not exist)
var podium: Node3D
var spinners: Array[Node3D] = []
var min_pin_d := 1e9          # closest the rolling ball came to the cup
var shot_dist0 := 0.0         # distance to the pin before the shot
var recorded_k := -1          # hole index already sent to the field
var waiting_next_round := false

# Shot and round stats (round_stats.gd, the stat line after tee shots).
var round_stats := RoundStats.new()
var shot_speed := 0.0         # ball speed at impact, m/s
var shot_apex := 0.0          # highest point above where it was hit, m


var _mode := 0


func setup(p_course: int, mode: int, p_quality: int, p_light: int = 0) -> void:
	course_i = p_course
	_mode = mode
	quality = Perf.take_quality(p_quality)
	light = p_light
	course = CourseCatalog.get_course(course_i)
	theme = course["theme"]
	CourseCatalog.apply_conditions(theme)
	holes.clear()
	var first := 0
	var count := 18
	if mode == 1:
		count = 9
	elif mode == 2:
		first = 9
		count = 9
	for i in count:
		holes.append(first + i)
	round_title = "%s  ·  %s" % [course["name"], ["18 holes", "Front 9", "Back 9"][mode]]


## Championship instead of free play: the event decides course and holes.
func setup_championship(c: Championship, p_quality: int, p_light: int = 0) -> void:
	champ = c
	course_i = c.course_index()
	quality = Perf.take_quality(p_quality)
	light = p_light
	course = CourseCatalog.get_course(course_i)
	theme = course["theme"]
	CourseCatalog.apply_conditions(theme)
	holes = champ.round_holes()
	round_title = "%s  ·  %s" % [champ.event["name"], champ.round_title()]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	sfx = Sfx.new()
	add_child(sfx)
	hud = Hud.new()
	add_child(hud)
	hud.menu_action.connect(_on_menu)
	cam = CameraRig.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(cam)
	cam.current = true
	vis = ShotVisuals.new()
	vis.process_mode = Node.PROCESS_MODE_PAUSABLE
	vis.camera = cam
	add_child(vis)
	golfer = Golfer.new()
	golfer.process_mode = Node.PROCESS_MODE_PAUSABLE
	golfer.quality = quality
	add_child(golfer)
	golfer.impact.connect(_on_impact)
	weather = pick_weather()
	CourseCatalog.apply_conditions(theme, weather)
	env = WorldEnv.create(theme, quality, light, weather)
	add_child(env)
	# Edge smoothing: 4x MSAA on High and Ultra; Ultra also smooths the thin
	# grass blades and leaf edges with alpha-to-coverage style screen AA.
	get_viewport().msaa_3d = Viewport.MSAA_4X if quality >= 1 else Viewport.MSAA_2X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality >= 2 else Viewport.SCREEN_SPACE_AA_DISABLED
	# Sharper sun shadows on Ultra (bigger shadow map).
	RenderingServer.directional_shadow_atlas_set_size(8192 if quality >= 2 else 4096, true)
	Perf.shadow_atlas = 8192 if quality >= 2 else 4096
	RenderingServer.environment_glow_set_use_bicubic_upscale(true)
	# Round 29: Ultra filters the sun's shadow edges more finely (softer,
	# cleaner penumbras); the other levels keep the project's setting.
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH if quality >= 2 and not Perf.laptop else RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	if Perf.laptop:
		# Laptop mode: 2x edge smoothing (4x costs a built-in chip a lot of
		# memory traffic at full HD) and a 4096 shadow map, which is plenty
		# for the shorter shadow range set in WorldEnv.
		get_viewport().msaa_3d = Viewport.MSAA_2X
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		RenderingServer.directional_shadow_atlas_set_size(4096, true)
		# Round 106: the lighter shadow filter (5 samples a pixel instead of
		# 13 on the lighter renderer). Every lit pixel of turf, trees and
		# people pays for those samples, leaves several times over where
		# they overlap; the edges stay soft at laptop shadow detail.
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		Perf.shadow_atlas = 4096
		if RenderingServer.get_current_rendering_method() != "gl_compatibility" and quality <= 0:
			# Round 114: Balanced (and Low) in laptop mode on the full renderer
			# (Apple chips on macOS, which stay on Metal). MSAA there multiplies the memory
			# traffic of every pass at the Mac's sharp screen resolution;
			# the cheap edge filter (one pass, no extra memory) smooths the
			# edges instead. The glow's softer scaling is cheaper too.
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			RenderingServer.environment_glow_set_use_bicubic_upscale(false)
	# Round 108: the Low setting draws the 3D picture at a lower resolution
	# (scaled up; menus and text stay sharp), with no edge smoothing (the
	# upscale softens edges anyway) and a smaller sun shadow map. Every
	# other setting starts at full resolution (laptop mode lowers it again
	# only if the chip falls behind).
	if Perf.low:
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		Perf.shadow_atlas = 2048
	_fancy_view(env.photo)
	Perf.start_resolution(get_viewport())
	print(Perf.settings_line(get_viewport(), env.env))
	sfx.set_daypart(light)   # round 96: dawn chorus, midday insects, evening crickets
	sfx.set_rain(1.0 if weather == 3 else 0.0)
	sfx.set_ambience(theme["ambience"])
	if champ:
		bcast = BroadcastHud.new()
		bcast.setup(hud, champ.event["name"])
		hud.play_ui.add_child(bcast)
		results = ResultsScreen.new()
		results.setup(hud)
		hud.root.add_child(results)
		(hud.pause_box.get_child(4) as Button).text = "RESTART EVENT"
		hud.mulligan_btn.visible = false
		_sfx_call("set_crowd_ambience", [0.7])
		sfx.far_cheers = true   # round 96: galleries on other holes roar now and then
	else:
		# Round 21: the caddie reads each shot in free play too (T hides it).
		hud.build_caddie_note()
		caddie_tips = _load_tips() and not driving_range
		# Round 113: other groups' few spectators clap or cheer now and then.
		sfx.far_life = not practice and not driving_range
	if practice:
		save_progress = false
		hud.set_practice(true)
		if challenge < 0 and not driving_range:
			_prac_k = SHORT_SPOTS[2]     # round 112: the short game starts with a chip
	if driving_range:
		# Round 112: one range "hole"; the pause menu steps the target.
		holes.clear()
		holes.append(0)
		round_title = "Driving range  ·  %s" % course["name"]
		hud.prac_spot_btn.text = "NEXT TARGET"
		hud.prac_hole_btn.visible = false
		(hud.pause_box.get_child(3) as Button).visible = false     # nothing to restart
		(hud.minimap.get_parent() as Control).visible = false     # the range needs no hole map
	if challenge >= 0:
		practice = true
		holes.clear()
		holes.append(challenge_hole(course, challenge))
		round_title = "%s  ·  %s" % [CHALLENGES[challenge], course["name"]]
		hud.prac_spot_btn.visible = false
		hud.prac_hole_btn.visible = false
		(hud.pause_box.get_child(3) as Button).visible = false
		(hud.pause_box.get_child(4) as Button).visible = true
		(hud.pause_box.get_child(4) as Button).text = "RESTART CHALLENGE"
	# (Round 81: not in Free roam, which is for one player with nothing scored.)
	# (Round 87: nor in a resumed round, which was saved by one player: the
	# players row on the free play page set to 2 to 4 since then made it a
	# party round, which wiped the saved scores and stopped saving.)
	if party_size <= 1 and not autoplay and champ == null and match_level < 0 and not practice and not roam and resume_state.is_empty():
		party_size = load_players() + 1
	if match_level >= 0 or party_size > 1:
		save_progress = false
	if match_level >= 0:
		hud.mulligan_btn.visible = false      # round 50: no mulligans against a rival
	swing_level = 1 if autoplay else load_swing_level()
	rumble_on = load_rumble()
	hud.set_rumble_label(rumble_on)
	highlights = load_highlights()
	hud.set_highlights_label(highlights)
	putt_aids = load_putt_aids()
	hud.set_putt_aids_label(putt_aids)
	HoleWorld.read_grid = putt_aids >= 1
	# Round 67: cart rides between shots (Settings, saved): free play and
	# match play for one player; the computer player walks unless a test asks.
	# Round 111: championships too (they had been left out since round 67,
	# so a championship was always walked), with the caddie riding along.
	rides = (not autoplay or OS.has_environment("RIDES")) and rides_for_you()
	hud.set_rides_label(load_rides())
	wind_level = 1 if autoplay or champ != null else load_wind_level()
	tee_level = 0 if autoplay or champ != null else load_tee_level()
	stableford = not autoplay and champ == null and match_level < 0 and not practice and not roam and party_size <= 1 and load_scoring() == 1
	# Round 87: a resumed round keeps the tees, wind and scoring it was
	# started with, whatever the free play page says now (a Stableford round
	# carried on as stroke play could set a course best with its picked-up
	# holes; one begun from the forward tees could finish from the back).
	if champ == null and resume_state.has("tees"):
		tee_level = clampi(int(resume_state["tees"]), 0, TEE_LEVELS.size() - 1)
		wind_level = clampi(int(resume_state.get("wind", 1)), 0, WIND_LEVELS.size() - 1)
		stableford = int(resume_state.get("scoring", 0)) == 1 and party_size <= 1
	hud.meter.zone_scale = SWING_ZONE[swing_level]
	start_round()


func start_round() -> void:
	_career = {}     # round 45: read the records fresh each round
	if champ:
		holes = champ.round_holes()
		round_title = "%s  ·  %s" % [champ.event["name"], champ.round_title()]
		recorded_k = -1
		waiting_next_round = false
		if results:
			results.visible = false
		_clear_podium()
		_update_board()
	scores.clear()
	for i in holes.size():
		scores.append(null)
	hole_k = 0
	round_stats.reset()
	_ch_results.clear()
	_round_recorded = false
	mulligans = 0
	_mull = {}
	_apply_resume()
	hud.show_end(false)
	if match_level >= 0:
		_match_setup()
	if party_size > 1:
		_party_setup()
	load_hole()


## Round 23: carry on a saved round (see saved_round.gd). main.gd sets
## resume_state before the game starts; it is used once, by the first round.
var resume_state := {}
var save_progress := true      # main.gd turns this off for test runs that play themselves


func _apply_resume() -> void:
	if resume_state.is_empty():
		return
	var d := resume_state
	resume_state = {}
	var saved: Array = d["holes"]
	if saved.size() != holes.size():
		return
	for i in holes.size():
		if int(saved[i]) != holes[i]:
			return
	hole_k = int(d["hole_k"])
	scores = (d["scores"] as Array).duplicate()
	round_stats.shots = (d["stats_shots"] as Array).duplicate(true)
	round_stats.holes = (d["stats_holes"] as Dictionary).duplicate(true)
	mulligans = int(d.get("mulligans", 0))


## Saves the round so it can be resumed from hole next_k.
func _save_resume(next_k: int) -> void:
	if not save_progress:
		return
	var d := {
		"holes": Array(holes), "hole_k": next_k, "scores": scores.duplicate(),
		"stats_shots": round_stats.shots.duplicate(true), "stats_holes": round_stats.holes.duplicate(true),
		"mulligans": mulligans,
	}
	if champ:
		d["kind"] = "champ"
		d["event"] = champ.event_i
		d["length"] = champ.length_i
		d["level"] = champ.level_i
		d["champ"] = champ.to_save()
		d["weather"] = weather        # round 98: the resumed round keeps its weather
	else:
		d["kind"] = "play"
		d["course"] = course_i
		d["mode"] = _mode
		d["light"] = light
		d["tees"] = tee_level         # round 87: kept for the resumed round
		d["wind"] = wind_level
		d["weather"] = weather
		d["scoring"] = 1 if stableford else 0
	SavedRound.save(d)


# ---------------------------------------------------------------------------
# Loading a hole
# ---------------------------------------------------------------------------

func load_hole() -> void:
	_set_state(S.LOADING)
	_mull = {}
	_hole_shots.clear()
	var h: int = holes[hole_k]
	var spec: Dictionary = course["holes"][h]
	round_stats.drop_hole(hole_k)
	hud.hide_shot_stats()
	hud.show_scorecard(false)
	# Round 87: a restart from the pause menu in the middle of a replay
	# left the REPLAY badge up over the new hole (the replay's own ending,
	# which takes it down, no longer runs once the state has moved on).
	hud.show_replay(false)
	_rp_t = -1.0
	_rp_auto = false
	_hl_pending = ""
	# Round 92: nor the shot-trace card of a ball still in the air (or in a
	# replay) when the hole was restarted: it stayed up, its numbers frozen,
	# through the next hole's flyover until the first aim.
	hud.flight_trace.hide_now()
	hud.show_play(false)
	hud.set_focus(Hud.Focus.INTRO, 0.0, true)
	hud.toast_t = 0.0
	hud.toast_box.modulate.a = 0.0
	if champ:
		# Round header on the first hole of a round, hole card after that.
		var top := "%s  ·  %s" % [String(champ.event["name"]).to_upper(), champ.round_label()]
		if hole_k == 0:
			var t := "Sudden-death playoff" if champ.in_playoff else champ.round_title()
			hud.show_loading(top, t, "Hole %d  ·  %s  ·  Par %d  ·  %d yards  ·  %s" % [h + 1, spec["n"], spec["p"], spec["y"], CourseCatalog.conditions_text(theme, weather)])
		else:
			hud.show_loading(top, "Hole %d  ·  %s" % [h + 1, spec["n"]], "Par %d  ·  %d yards  ·  %s" % [spec["p"], spec["y"], course["name"]])
	elif driving_range:
		hud.show_loading(course["name"].to_upper(), "Driving range", "Targets from 50 to 300 yards  ·  %s" % CourseCatalog.conditions_text(theme, weather))
	else:
		hud.show_loading(course["name"].to_upper(), "Hole %d  ·  %s" % [h + 1, spec["n"]], "Par %d  ·  %d yards  ·  %s" % [spec["p"], spec["y"], CourseCatalog.conditions_text(theme, weather)])
	vis.hide_aim()
	vis.clear_tracer()
	vis.tracer_alpha = 0.0
	# Let the loading card draw before the (slow) build starts.
	await get_tree().process_frame
	await get_tree().process_frame
	_free_crowd()
	_clear_podium()
	# Round 81: a cart from the last load (a restart mid-ride, or rides
	# switched off since) goes with its world: no leftover cart, ride or
	# motor sound on the new load. Rides and Free roam spawn a fresh one.
	_riding = false
	cart = null
	cart_v = null
	sfx.cart_stop()
	if world:
		world.queue_free()
		world = null
	layout = HoleLayout.new(course_i, h, driving_range)
	if champ:
		# A new tough pin every round (and every playoff hole).
		var pin_round := champ.round_no + (10 + champ.playoff_holes if champ.in_playoff else 0)
		layout.set_championship_pin(pin_round, champ.toughness())
	world = HoleWorld.create(layout, quality)
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	cam.terrain = world.terrain
	# Round 85: shot effects live in the hole's world and go with it.
	fx = ShotFx.new()
	fx.name = "ShotFx"
	world.add_child(fx)
	fx.setup(theme, world.terrain, layout, quality)
	fx.prewarm(cam)
	vis.terrain = world.terrain
	cam.world = world
	ball = BallPhysics.new(world)
	hole_rng.randomize()
	var wdir := Vector2.from_angle(hole_rng.randf() * TAU)
	var wadd := champ.wind_add() if champ else 0.0
	wind_mph = hole_rng.randf_range(float(theme["wind_min"]) + wadd, float(theme["wind_max"]) + wadd)
	if champ == null:
		wind_mph *= WIND_SCALE[wind_level]     # round 36: free play's wind setting
	wind = Vector3(wdir.x, 0.0, wdir.y) * wind_mph * 0.447
	world.set_wind(wdir, wind_mph)
	_wind_base_dir = wdir
	_wind_base_mph = wind_mph
	range_node = null
	if driving_range:
		# Round 112: target greens, flags, boards, mats and nets.
		range_node = DrivingRange.new()
		world.add_child(range_node)
		range_node.setup(world)
		layout.pin = range_node.targets[_range_t]["pos"]
	# Other golfers, carts, greenkeepers, the clubhouse, houses, a far town,
	# butterflies and the layered ambience around this hole.
	var life := CourseLife.new()
	world.add_child(life)
	life.setup(world, quality, sfx)
	_life = life
	# Round 77: the camera's lens depends on the distance to the pin, and in
	# Free roam the cart camera stays out of the clubhouse and parked carts.
	cam.pin2 = layout.pin
	cam.solid = life.cam_blocked
	_crowd_prepped = false
	strokes = 0
	var t := layout.tee_pos
	_hole_yards = layout.yards
	if tee_level > 0:
		var ts := _tee_spot()
		t = ts["pos"]
		_hole_yards = int(ts["yards"])
	ball_pos = Vector3(t.x, world.terrain.height(t.x, t.y) + BallPhysics.RADIUS, t.y)
	if practice:
		_prac_spot = _prac_pos(_prac_k)
		ball_pos = _prac_spot
		_prac_club = -1
	shot_from = ball_pos
	hud.set_hole(h + 1, layout.par, _hole_yards)
	if driving_range:
		_range_hole_card()
	hud.minimap.setup(layout, world.terrain)
	hud.minimap.flight = PackedVector2Array()
	_update_score_label()
	_spawn_crowd()
	_update_board()
	_new_shot()
	_dipping = false
	hud.dip.modulate.a = 0.0
	hud.dip.visible = false
	await _warm_up()
	_bake_ground_ao()
	hud.hide_loading()
	hud.show_play(true)
	if roam:
		_roam_start_hole()
	elif driving_range:
		# Round 112: no flyover on the range; straight to the first ball.
		golfer.visible = true
		_enter_aim()
		cam.snap()
	else:
		if rides:
			_spawn_cart()
			_park_cart_by_ball()
		_start_flyover()


## Round 116: the extra picture quality of High (1) and Ultra (2) on a
## gaming card (the full renderer, not laptop mode; 0 everywhere else,
## which only puts back the engine's own settings, so Low and Balanced draw
## exactly as before even after a game on Ultra).
## * Edge smoothing: SMAA in place of FXAA (Ultra) or nothing (High). It
##   finds edges in the finished picture, so it also smooths the cut-out
##   edges of grass blades, leaves and fescue that 4x MSAA misses, and it
##   keeps texture detail sharp where FXAA softened the whole picture.
## * Ultra: the detailed versions of models stay on further away (trees,
##   people, carts), full-resolution ambient occlusion at the high setting
##   (crisper contact shade under feet, trees and bunker lips), finer
##   bounce light, and a finer grid for the volumetric haze so the light
##   shafts in the morning and at golden hour have clean edges.
## * Depth of field on replays and the hole flyover (camera_rig.gd).
func _fancy_view(level: int) -> void:
	var vp := get_viewport()
	cam.cine_dof = level
	var ultra := level >= 2
	if level > 0:
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	vp.mesh_lod_threshold = 0.5 if ultra else float(ProjectSettings.get_setting("rendering/mesh_lod/lod_change/threshold_pixels", 1.0))
	# Otherwise the engine's own (medium, half resolution) settings.
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH if ultra else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, not ultra, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_HIGH if ultra else RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true, 0.5, 4, 50.0, 300.0)
	RenderingServer.environment_set_volumetric_fog_volume_size(128 if ultra else 64, 96 if ultra else 64)


## Round 75: soft contact shade where people, carts, props and trunks meet
## the ground, on the settings without SSAO (see ground_ao.gd). Built after
## the warm-up, when the furniture (which waits a frame) is in place.
var ground_ao: GroundAO = null


func _bake_ground_ao() -> void:
	if world == null:
		return
	ground_ao = GroundAO.new()
	ground_ao.name = "GroundAO"
	ground_ao.process_mode = Node.PROCESS_MODE_ALWAYS
	world.add_child(ground_ao)
	ground_ao.bake(self, world, _life, gallery, not (env and env.env and env.env.ssao_enabled))


## Repaints the standing gallery's shade after it hides people round the golfer.
func _ground_ao_crowd() -> void:
	if ground_ao and is_instance_valid(ground_ao):
		ground_ao.refresh_crowd()


## Round 11: the laptop renderer (OpenGL) prepares each shader the first time
## it is drawn, which froze the first second of the flyover, the first aim
## and the first ball flight. Behind the loading screen, draw the hole from
## above and from the tee with the aim arc, landing ring, putt line, ball
## tracer and putting grid all showing, so that work is done before play.
func _warm_up() -> void:
	golfer.visible = true
	var d3 := Vector3(aim_dir.x, 0.0, aim_dir.y)
	# From the tee, with every shot line on screen.
	cam.mode = CameraRig.Mode.AIM
	cam.set_aim(ball_pos, aim_dir, false)
	cam.snap()
	_update_preview()
	var pl := PackedVector3Array()
	var tr := PackedVector3Array()
	for i in 12:
		var p := ball_pos + d3 * (1.0 + i * 0.5)
		pl.append(p + Vector3.UP * 0.02)
		tr.append(ball_pos + d3 * (2.0 + i * 3.0) + Vector3.UP * (i * 0.8))
	vis.set_putt_line(pl)
	vis.clear_tracer()
	for p in tr:
		vis.add_tracer_point(p)
	world.set_grid(true, Vector2(ball_pos.x, ball_pos.z), 12.0)
	for i in 3:
		await get_tree().process_frame
	# From above the middle of the hole, looking at the green.
	var mid := _v3(layout.route_point(layout.length_m * 0.5)) + Vector3.UP * 60.0
	cam.start_flyover([mid] as Array[Vector3], [_v3(layout.pin)] as Array[Vector3], 1.0)
	for i in 3:
		await get_tree().process_frame
	# Leave everything as a new shot expects it.
	vis.hide_aim()
	vis.clear_tracer()
	vis.tracer_alpha = 0.0
	world.set_grid(lie == HoleLayout.Surf.GREEN or club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(_dist_to_pin() + 4.0, 8.0))
	preview_dirty = true


func _start_flyover() -> void:
	# Round 105: the path is planned by the camera rig (also used by
	# tools/flyover_check.gd).
	var plan := cam.flyover_plan(layout, ball_pos, aim_dir, champ != null)
	var dur: float = plan[2]
	cam.start_flyover(plan[0], plan[1], dur, plan[3], plan[4])
	hud.intro_card.present(layout, world.terrain, holes[hole_k] + 1, champ != null, {"wind": wind_mph, "hold": dur + 1.5, "yards": _hole_yards})
	_set_state(S.FLYOVER)
	hud.hint("Space~A|Skip flyover")
	golfer.visible = true
	vis.hide_aim()


func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, world.terrain.height(p.x, p.y), p.y)


# ---------------------------------------------------------------------------
# A new shot: choose club, aim and place the golfer
# ---------------------------------------------------------------------------

## Round 58: the wind shifts a little between shots (up to about 15
## degrees and a fifth of its strength either way, around the hole's own
## wind), so each shot needs a fresh look at the dial. The field and a
## match play rival play the hole's own wind. Not when the game plays
## itself, so the test rounds stay comparable.
const WIND_SWING := 0.26
const WIND_GUST := 0.2
var _wind_base_dir := Vector2.RIGHT
var _wind_base_mph := 0.0


func _shift_wind() -> void:
	if _wind_base_mph < 0.5:
		return
	var was := wind_mph
	var dir := _wind_base_dir.rotated(hole_rng.randf_range(-WIND_SWING, WIND_SWING))
	wind_mph = _wind_base_mph * hole_rng.randf_range(1.0 - WIND_GUST, 1.0 + WIND_GUST)
	wind = Vector3(dir.x, 0.0, dir.y) * wind_mph * 0.447
	world.set_wind(dir, wind_mph, false)
	if range_node:
		range_node.follow_wind(world)
	_update_wind_widget()
	var change := roundi(wind_mph) - roundi(was)
	if absi(change) >= 2 and not practice and ball.surface_at(ball_pos) != HoleLayout.Surf.GREEN:
		hud.toast("The wind has picked up" if change > 0 else "The wind has eased", "%d mph now" % roundi(wind_mph), Hud.DIM, 2.2)


func _new_shot() -> void:
	if strokes > 0 and not autoplay:
		_shift_wind()
	lie = ball.surface_at(ball_pos)
	if lie == HoleLayout.Surf.OOB or lie == HoleLayout.Surf.WATER:
		lie = HoleLayout.Surf.ROUGH
	var dist := _dist_to_pin()
	var near_green := layout.green_sdf(Vector2(ball_pos.x, ball_pos.z)) < 6.0
	lie_mod = ShotMaker.lie_mod_at(lie, ball_pos, ball != null and ball.plugged and ball.pos.distance_to(ball_pos) < 0.05)
	club = ShotMaker.auto_club(dist, lie, near_green, lie_mod)
	putt_range = Clubs.best_putt_range(dist)
	spin_mode = 0
	shape_mode = 0
	shot_type = 0
	landing_view = false
	lie_view = false
	_default_aim()
	_refresh_slope()
	_place_golfer()
	# Round 90: on a putt of five feet or more he reads it first: a look at
	# the hole and two practice strokes beside the ball, until the first input.
	if club == Clubs.PUTTER and dist >= 1.5:
		golfer.start_routine(dist)
	else:
		golfer.stop_routine()
	preview_dirty = true
	pin_power = -1.0
	_update_club_hud()
	if _stance_wet and not autoplay and strokes > 0:
		var unpl := lie != HoleLayout.Surf.GREEN and lie != HoleLayout.Surf.TEE
		hud.toast("Feet in the water", "U takes an unplayable drop for one stroke" if unpl else "Play it from here", Hud.DIM, 3.0)
	elif lie_mod != "" and not autoplay and strokes > 0 and hud.toast_t <= 0.0:
		# Round 94: a lie worth knowing about gets a short card (unless the
		# last shot's result is still on screen; the club card names it too).
		hud.toast(ShotMaker.lie_mod_name(lie_mod), _lie_words()[1], Hud.DIM, 2.4)
	var on_green := lie == HoleLayout.Surf.GREEN
	world.set_grid(on_green or club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(dist + 4.0, 8.0))
	if champ:
		# Round 13: the crowd and caddie usually set off for this spot as
		# soon as the last shot stopped; only send them now if they didn't.
		if not _crowd_prepped:
			_crowd_new_shot()
		_crowd_prepped = false
		_caddy_later()
		if club == Clubs.PUTTER and dist >= 3.0:
			_caddy_point_later()
	elif caddie_tips:
		_caddy_later()


## Round 18: the slope under the ball for the current aim.
func _refresh_slope() -> void:
	lie_slope = Vector2.ZERO
	if club != Clubs.PUTTER and lie != HoleLayout.Surf.GREEN:
		lie_slope = ShotMaker.slope_at(world, ball_pos, aim_dir)


func _dist_to_pin() -> float:
	return Vector2(ball_pos.x - layout.pin.x, ball_pos.z - layout.pin.y).length()


func _default_aim() -> void:
	var from := Vector2(ball_pos.x, ball_pos.z)
	var target := layout.pin
	if club != Clubs.PUTTER and not driving_range:     # round 112: on the range, straight at the target
		var carry_m := ShotMaker.carry_yards(club, lie, lie_mod) / ShotMaker.YD
		target = layout.aim_point(from, carry_m)
	aim_dir = (target - from).normalized()


const STANCE_WET_DEPTH := 0.1
var _stance_wet := false


func _place_golfer() -> void:
	golfer.set_club(club)
	var xf := _stance_xf()
	# Round 71: walking up to this ball: end in the new stance instead.
	if golfer.walking():
		if golfer.walk_ball.distance_to(ball_pos) < 0.05:
			golfer.walk_retarget(xf)
			return
		golfer.finish_walk()
	golfer.address()
	golfer.global_transform = xf
	golfer.visible = true


## The address stance for the ball, aim and club (sets _stance_wet).
func _stance_xf() -> Transform3D:
	var target3 := Vector3(aim_dir.x, 0, aim_dir.y)
	var r := HoleLayout.right_of(aim_dir)
	var facing := Vector3(r.x, 0, r.y)
	var off := golfer.ball_offset()
	var p := ball_pos - facing * off - target3 * golfer.ball_local.x
	p.y = world.terrain.height(p.x, p.z)
	# Round 52: on a pond bank the stance can be in the water. Keep the feet
	# just under the surface (the bank shelves there), not knee or waist deep
	# and not standing on top of the water.
	var wl := layout.water_level_at(Vector2(p.x, p.z), p.y)
	_stance_wet = wl > -1e9
	# Stand level with the ball if the ground slopes a lot.
	p.y = lerpf(p.y, ball_pos.y - BallPhysics.RADIUS, 0.5)
	if _stance_wet:
		p.y = clampf(p.y, wl - STANCE_WET_DEPTH, wl - 0.03)   # in the water, never on top of it
	return Transform3D(Basis(target3, Vector3.UP, facing), p)


func _update_club_hud() -> void:
	var c := Clubs.get_club(club)
	var lf := ShotMaker.lie_factor(lie, club, lie_mod)
	var ft := int(Clubs.PUTT_RANGES[putt_range] * 3.281)
	var note := ShotMaker.slope_words(lie_slope)
	# Round 19: a flier or buried lie is named with the slope.
	if lie_mod != "" and club != Clubs.PUTTER:
		var lm := ShotMaker.lie_mod_name(lie_mod)
		note = lm if note == "" else lm + " · " + note
	# Round 94: on the putter the card reads the putt instead: how far the
	# hole sits above or below, how long it plays and how much it breaks.
	if club == Clubs.PUTTER:
		note = "\n".join(_putt_words()) if putt_aids >= 1 else ""
	var carry_yd := ShotMaker.carry_yards(club, lie, lie_mod)
	if shot_type != 0 and club != Clubs.PUTTER:
		carry_yd = roundi(carry_yd * _shot_type_ratio())
	hud.set_club(c, carry_yd, lie, int(round(float(lf["power"]) * 100.0)), spin_mode, ft, shape_mode, note, ShotMaker.SHOT_TYPE_NAMES[shot_type])
	golfer.set_club(club)


# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------

func _set_state(s: S) -> void:
	state = s
	state_t = 0.0
	_skip_at = -1.0
	if s != S.FLIGHT and sfx:
		sfx.set_roll(0.0)


func _process(dt: float) -> void:
	if paused or state == S.LOADING:
		return
	state_t += dt
	sfx.set_duck(_duck_db())
	match state:
		S.FLYOVER:
			if cam.flyover_done() or (autoplay and not human_pace):
				_enter_aim()
			elif _skip_at < 0.0 and state_t > 0.3 and _take_press() >= 0:
				# Round 11: skipping dips to dark and cuts to the tee, instead
				# of the camera racing across the whole hole.
				_skip_at = state_t
				hud.dip_to(1.0, DIP_OUT)
			elif _skip_at >= 0.0 and state_t - _skip_at >= DIP_OUT:
				_enter_aim()
				cam.snap()
				hud.intro_card.dismiss()
				hud.dip_to(0.0, DIP_IN)
		S.AIM:
			_aim_update(dt)
		S.BACKSWING:
			_backswing_update(dt)
		S.RETURN:
			_return_update(dt)
		S.SWING:
			pass
		S.FLIGHT:
			_flight_update(dt)
		S.REPLAY:
			_replay_update(dt)
		S.DRIVE:
			_drive_update(dt)
		S.RESULT:
			# Round 103: a tap moves on: no waiting for the result to sit,
			# and a big-shot replay that hasn't begun yet is left out.
			if state_t > RESULT_SKIP_AFTER and not _dipping and result_wait > 0.0 and _take_press() >= 0:
				_hl_pending = ""
				result_skipped += 1
				var cut := not roam and _next_shot_needs_cut() and not (rides and cart != null and _ride_wanted())
				result_wait = minf(result_wait, DIP_OUT if cut else 0.0)
			if _hl_pending != "" and state_t >= HL_AFTER and not _dipping:
				_start_highlight()
				return
			result_wait -= dt
			vis.fade_tracer(dt)
			if not roam and not _dipping and result_wait <= DIP_OUT and _next_shot_needs_cut() and not (rides and cart != null and _ride_wanted()):
				_dipping = true
				hud.dip_to(1.0, DIP_OUT)
			if result_wait <= 0.0:
				if roam:
					_roam_after_shot()
				elif rides and cart != null and _ride_wanted():
					_start_ride()
				else:
					_after_result()
		S.HOLE_DONE:
			if not autoplay and _replay_pressed() and _replay_ready():
				_start_replay()
			elif state_t > HOLE_DONE_WAIT or (state_t > 0.8 and _take_press() >= 0) or (autoplay and state_t > 1.5):
				if roam:
					_roam_hole_over()
				else:
					_next_hole()
		S.ROUND_DONE:
			if autoplay and waiting_next_round and state_t > 2.0:
				_on_menu("next_round")
	_update_people_still()
	# Round 79: the golfer's eyes follow his ball while it is in the air or rolling.
	if state == S.FLIGHT and (golfer.phase == Golfer.Phase.FINISH or golfer.phase == Golfer.Phase.FOLLOW):
		golfer.watch(ball.pos, ball.state == BallPhysics.State.FLYING)
	if champ and state != S.ROUND_DONE:
		# The crowd and the caddy watch the ball in flight, the golfer otherwise.
		var focus := ball.pos if state == S.FLIGHT else golfer.global_position
		for n in [gallery, caddy3d]:
			if n != null and is_instance_valid(n) and n.has_method("set_focus"):
				n.call("set_focus", focus)
	for t in spinners:
		if is_instance_valid(t):
			t.rotate_y(dt * 0.55)
	_update_pin_label()
	_update_wind_widget()
	# Round 85: no contact shadow once the ball is in the water or the cup.
	var ball_down := state == S.FLIGHT and (ball.state == BallPhysics.State.WATER or ball.state == BallPhysics.State.HOLED)
	_update_tee_peg()
	var drawn := ball_pos if state != S.FLIGHT else ball.pos
	if state == S.REPLAY:
		drawn = _rp_pos
	elif state == S.RESULT and _range_rest != Vector3.INF:
		drawn = _range_rest
	if range_node != null and state != S.AIM and state != S.BACKSWING and state != S.RETURN and state != S.SWING:
		drawn.y += range_node.ground_lift(Vector2(drawn.x, drawn.z))     # round 119: on top of a target green
	vis.set_ball(drawn, not ball_down)


## Round 103: a tap after this long skips the rest of the shot's result.
const RESULT_SKIP_AFTER := 0.3
var result_skipped := 0      # for the flow test


## Round 102: off the tee the ball is teed up: a driver about an inch off
## the turf, a fairway wood a little lower, an iron or wedge barely above
## the grass. The peg of an iron stays in the ground after the shot, a
## wood's flies away; both go when the result comes up.
const TEE_LIFT := {"wood": 0.022, "iron": 0.006, "wedge": 0.004}


## Round 102: and a ball at rest sits down into longer grass: about a
## third of it hidden in the rough (less when it sits up, more for a flier),
## a little into the first cut and the sand, deeper when plugged.
const LIE_DROP := {
	HoleLayout.Surf.ROUGH: 0.011, HoleLayout.Surf.FIRST_CUT: 0.005, HoleLayout.Surf.FRINGE: 0.002,
	HoleLayout.Surf.SAND: 0.005, HoleLayout.Surf.WASTE: 0.003, HoleLayout.Surf.FAIRWAY: 0.001,
}
const LIE_MOD_DROP := {"sitting": 0.003, "flier": 0.008, "buried": 0.015, "divot": 0.007}


func _update_tee_peg() -> void:
	var lift := 0.0
	var keep := false
	var kind: String = Clubs.BAG[club]["kind"]
	var addressing := state in [S.AIM, S.BACKSWING, S.RETURN, S.SWING]
	if lie == HoleLayout.Surf.TEE and club != Clubs.PUTTER and addressing:
		lift = TEE_LIFT.get(kind, 0.0)
		if club != Clubs.DRIVER and kind == "wood":
			lift = 0.012
	elif state == S.FLIGHT and lie == HoleLayout.Surf.TEE and kind != "wood":
		keep = true
	elif addressing:
		lift = -float(LIE_MOD_DROP.get(lie_mod, LIE_DROP.get(lie, 0.0)))
	if lift != vis.tee_lift or (not keep and vis.peg.visible and lift == 0.0):
		vis.set_tee(lift, keep)


## Round 8: marshals raise QUIET signs while the player sets up.
func _crowd_quiet(on: bool) -> void:
	if gallery and is_instance_valid(gallery) and gallery.has_method("set_quiet"):
		gallery.call("set_quiet", on)


func _enter_aim() -> void:
	if match_level >= 0 and match_played == 0 and strokes == 0 and not _match_told:
		_match_told = true
		hud.toast("Match play", "vs %s (%s)" % [rival_name, String(MATCH_RIVALS[match_level][0]).to_lower()], Hud.TEXT, 3.0)
	if party_size > 1 and cur_player == 0 and strokes == 0 and _party_told_k != hole_k:
		_party_told_k = hole_k
		hud.toast("%s's turn" % players[0]["name"], "Hole %d  ·  %s" % [holes[hole_k] + 1, _party_line(0)], Hud.TEXT, 2.6)
	_set_state(S.AIM)
	_block_input(0.2)
	hud.set_focus(Hud.Focus.FULL)
	hud.flight_trace.fade()     # round 89: the club card comes back where it was
	# Round 86: the last swing's PERFECT / FADE tag doesn't come back with
	# the bar for the next shot (it was read at impact).
	hud.meter.show_result = false
	_crowd_quiet(true)
	vis.tracer_alpha = 0.0
	cam.mode = CameraRig.Mode.AIM
	cam.water_y = -1e6
	cam.set_aim(ball_pos, aim_dir, club == Clubs.PUTTER)
	# Round 110: no controls card at the start of every round any more;
	# the very first round shows one short tip that fades by itself.
	if not help_shown_once and not autoplay:
		help_shown_once = true
		if not load_seen_tip():
			save_seen_tip()
			hud.show_first_tip()
	_update_hint()
	preview_dirty = true


## Round 110: only what this moment needs (two or three prompts); every
## other key is on the controls card (H).
func _update_hint() -> void:
	if _can_pick_up():
		hud.hint("No points left on this hole   ·   K~|Pick up   ·   Space~A|Play on")
	elif _can_gimme():
		hud.hint("Inside 2 feet   ·   G~L3|Tap in   ·   Space~A|Putt")
	elif driving_range:
		hud.hint("Driving range   ·   Q/E~LB/RB|Club   ·   A/D~Left stick|Aim   ·   N~L3|Next target")
	elif challenge >= 0:
		hud.hint("%s   ·   Ball %d of %d   ·   Space~A|Swing   ·   Q/E~LB/RB|Club" % [CHALLENGES[challenge], mini(_ch_results.size() + 1, CH_BALLS), CH_BALLS])
	elif practice:
		hud.hint("Short game   ·   Space~A|%s   ·   1-4~|Pick a spot   ·   Q/E~LB/RB|%s" % ["Putt" if club == Clubs.PUTTER else "Swing", "Length" if club == Clubs.PUTTER else "Club"])
	elif club == Clubs.PUTTER:
		hud.hint("Space~A|Putt   ·   A/D~Left stick|Aim   ·   Q/E~LB/RB|Length")
	else:
		hud.hint("Space~A|Swing   ·   A/D~Left stick|Aim   ·   Q/E~LB/RB|Club")


## Round 103: the aim's turning speed starts at AIM_FINE of full and
## reaches full after AIM_RAMP_T seconds of holding.
const AIM_FINE := 0.35
const AIM_RAMP_T := 0.5
var _aim_hold := 0.0


func _aim_update(dt: float) -> void:
	var turn := Input.get_axis("aim_left", "aim_right")
	if absf(turn) > 0.05:
		var rate := 0.22 if club == Clubs.PUTTER else 0.45
		# Round 103: a tap nudges the aim a fraction of a degree; holding
		# the key (or the stick) comes up to the full turning speed.
		_aim_hold += dt
		rate *= lerpf(AIM_FINE, 1.0, smoothstep(0.0, AIM_RAMP_T, _aim_hold))
		aim_dir = aim_dir.rotated(turn * rate * dt)
		preview_dirty = true
		pin_power = -1.0
		var was := ShotMaker.slope_words(lie_slope)
		_refresh_slope()
		if ShotMaker.slope_words(lie_slope) != was:
			_update_club_hud()
		golfer.stop_routine()   # round 90: the first input ends his routine
		_place_golfer()
	else:
		_aim_hold = 0.0
	if Input.is_action_just_pressed("club_prev"):
		_change_club(-1)
	if Input.is_action_just_pressed("club_next"):
		_change_club(1)
	if Input.is_action_just_pressed("spin_up") and club != Clubs.PUTTER:
		spin_mode = clampi(spin_mode - 1, -1, 1)
		sfx.play("ui_move", -6)
		preview_dirty = true
		pin_power = -1.0
		_update_club_hud()
	if Input.is_action_just_pressed("spin_down") and club != Clubs.PUTTER:
		spin_mode = clampi(spin_mode + 1, -1, 1)
		sfx.play("ui_move", -6)
		preview_dirty = true
		pin_power = -1.0
		_update_club_hud()
	# Round 18: shape the shot. Press again to hit it straight.
	if club != Clubs.PUTTER and (Input.is_action_just_pressed("shape_draw") or Input.is_action_just_pressed("shape_fade")):
		var want := -1 if Input.is_action_just_pressed("shape_draw") else 1
		shape_mode = 0 if shape_mode == want else want
		sfx.play("ui_move", -6)
		preview_dirty = true
		pin_power = -1.0
		_update_club_hud()
	if Input.is_action_just_pressed("shot_type"):
		_cycle_shot_type()
	if champ == null and Input.is_action_just_pressed("caddie_tips"):
		_toggle_tips()
	if champ == null and Input.is_action_just_pressed("mulligan"):
		_take_mulligan()
	_update_book()
	if Input.is_action_just_pressed("gimme"):
		if _can_gimme():
			_take_gimme()
			return
	if Input.is_action_just_pressed("pick_up") and _can_pick_up():
		hud.toast("Picked up", "No points on this hole.", Hud.DIM, 2.4)
		strokes = layout.par + 2
		_hole_finished(true)
		return
	if Input.is_action_just_pressed("unplayable"):
		_take_unplayable()
		return
		hud.hint("Gimmes are for putts inside 2 feet in free play")
	if _replay_pressed():
		if _replay_ready():
			_start_replay()
			return
		hud.hint("No shot to replay yet")
	if Input.is_action_just_pressed("landing_view"):
		# Round 55: C (Y) goes aim -> landing -> the ball -> aim; with the
		# putter, aim -> the ball -> aim.
		if lie_view:
			lie_view = false
			cam.mode = CameraRig.Mode.AIM
			preview_dirty = true
		elif landing_view or club == Clubs.PUTTER:
			landing_view = false
			lie_view = true
			cam.mode = CameraRig.Mode.LIE
			vis.hide_aim()
			var lw := _lie_words()
			hud.toast(lw[0], lw[1], Hud.TEXT, 2.6)
		else:
			landing_view = true
			cam.mode = CameraRig.Mode.LANDING
	cam.set_aim(ball_pos, aim_dir, club == Clubs.PUTTER)
	preview_t -= dt
	if preview_dirty and preview_t <= 0.0:
		_update_preview()
	if not help_open and not scorecard_open and _take_press() >= 0:
		if golfer.walking():
			golfer.finish_walk()   # round 71: never swing before he is in his stance
		else:
			_start_backswing()
	if autoplay and not hold_aim and not _conceding and not cam.gliding() and not golfer.walking() and state_t > (2.0 if human_pace else 0.6):
		_auto_shot()


## Round 41: F (or right stick up) cycles the shot type the club allows.
func _cycle_shot_type() -> void:
	if club == Clubs.PUTTER:
		return
	var st := shot_type
	for i in 3:
		st = (st + 1) % 3
		if ShotMaker.shot_type_ok(st, club):
			break
	if st == shot_type:
		return
	shot_type = st
	sfx.play("ui_move", -6)
	preview_dirty = true
	pin_power = -1.0
	_update_club_hud()
	_update_hint()
	_book_open = false              # round 44: the book follows the shot type
	if champ or caddie_tips:
		_caddy_later()


## Carry of this shot type against a normal swing with this club, from
## here in still air (a quick flight each way, cached per spot).
var _st_cache := {}


func _shot_type_ratio() -> float:
	var key := "%d|%d|%d|%.1f|%.1f" % [club, shot_type, lie, ball_pos.x, ball_pos.z]
	if _st_cache.has(key):
		return _st_cache[key]
	if _st_cache.size() > 64:
		_st_cache.clear()
	var a := ShotMaker.carry_point(world, ball_pos, aim_dir, ShotMaker.params(club, 1.0, lie, 0, 0.0, 0, 0, Vector2.ZERO, lie_mod, 0))
	var b := ShotMaker.carry_point(world, ball_pos, aim_dir, ShotMaker.params(club, 1.0, lie, 0, 0.0, 0, 0, Vector2.ZERO, lie_mod, shot_type))
	var da := Vector2(a.x - ball_pos.x, a.z - ball_pos.z).length()
	var db := Vector2(b.x - ball_pos.x, b.z - ball_pos.z).length()
	var r := clampf(db / maxf(da, 1.0), 0.3, 1.2) if da > 1.0 else float(ShotMaker.SHOT_TYPE_CARRY[shot_type])
	_st_cache[key] = r
	return r


func _change_club(step: int) -> void:
	golfer.stop_routine()   # round 90
	var was_club := club
	if club == Clubs.PUTTER and lie == HoleLayout.Surf.GREEN:
		putt_range = clampi(putt_range + step, 0, Clubs.PUTT_RANGES.size() - 1)
	else:
		var c := club
		for i in Clubs.count():
			c = (c + step + Clubs.count()) % Clubs.count()
			if Clubs.allowed(lie, c):
				break
		club = c
		if not ShotMaker.shot_type_ok(shot_type, club):
			shot_type = 0
		if club == Clubs.PUTTER:
			putt_range = Clubs.best_putt_range(_dist_to_pin())
			shape_mode = 0
		_refresh_slope()
		_place_golfer()
	sfx.play("ui_move", -6)
	preview_dirty = true
	pin_power = -1.0
	_update_club_hud()
	_update_hint()
	if driving_range:
		_range_score()     # round 112: the best carry with this club
	world.set_grid(club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(_dist_to_pin() + 4.0, 8.0))
	# Round 90: the caddie sees to the bag when the club changes.
	if club != was_club and caddy3d and is_instance_valid(caddy3d) and caddy3d.has_method("react"):
		caddy3d.call("react", "bag")
	if club == Clubs.PUTTER and landing_view:
		landing_view = false
		cam.mode = CameraRig.Mode.AIM


func _update_preview() -> void:
	preview_dirty = false
	preview_t = 0.08
	if lie_view:
		vis.hide_aim()     # round 55: nothing drawn over the ball view
		return
	var sp := ShotMaker.params(club, 1.0, lie, spin_mode, 0.0, putt_range, shape_mode, lie_slope, lie_mod, shot_type)
	var dist := _dist_to_pin()
	# Round 19: the aim arc, its landing ring and the flag on the power bar
	# all allow for today's wind.
	var w_now := wind if club != Clubs.PUTTER else Vector3.ZERO
	if pin_power < 0.0:
		pin_power = ShotMaker.power_for(world, ball_pos, aim_dir, club, lie, spin_mode, dist, putt_range, shape_mode, lie_slope, lie_mod, w_now, shot_type)
		_update_plays_like(sp, dist)
	hud.meter.pin_power = pin_power
	hud.meter.putter = club == Clubs.PUTTER
	if club == Clubs.PUTTER:
		vis.set_arc(PackedVector3Array(), ball_pos, 1.0, false)
		if putt_aids >= 2:
			vis.set_putt_line(_putt_read(dist))
		else:
			vis.show_putt = false      # round 94: Putting aids set without the line
		hud.minimap.show_land = false
		return
	vis.show_putt = false
	# Round 18: the arc shows the shaped flight (start line and curve).
	var r := BallPhysics.predict(world, ball_pos, ShotMaker.rotate_dir(aim_dir, sp["dir_deg"]), sp["speed"], sp["launch"], sp["spin"], sp["side"], w_now, 0.0)
	var pts: PackedVector3Array = r["points"]
	var land: Vector3 = r["carry"]
	# Dots every few metres along the arc.
	var dots := PackedVector3Array()
	var acc := 0.0
	for i in range(1, pts.size()):
		acc += pts[i].distance_to(pts[i - 1])
		if acc >= 3.0 or i == pts.size() - 1:
			dots.append(pts[i])
			acc = 0.0
	dots.insert(0, ball_pos)
	var ring_size := clampf(ball_pos.distance_to(land) * 0.06, 2.0, 14.0)
	vis.set_arc(dots, land, ring_size, true)
	cam.landing = land
	hud.minimap.land = Vector2(land.x, land.z)
	hud.minimap.ball = Vector2(ball_pos.x, ball_pos.z)
	hud.minimap.show_land = true
	hud.minimap.queue_redraw()


## Round 19: how long the shot plays. The wind's effect on this club's full
## carry (with and without it) scales the distance, and each metre the pin
## sits above or below the ball adds or takes off a metre.
func _update_plays_like(sp: Dictionary, dist: float) -> void:
	plays_yds = -1
	if club == Clubs.PUTTER or lie == HoleLayout.Surf.GREEN or dist < 30.0:
		return
	var calm := ShotMaker.carry_point(world, ball_pos, aim_dir, sp)
	var windy := ShotMaker.carry_point(world, ball_pos, aim_dir, sp, wind)
	var dc := Vector2(calm.x - ball_pos.x, calm.z - ball_pos.z).length()
	var dw := Vector2(windy.x - ball_pos.x, windy.z - ball_pos.z).length()
	if dw < 5.0:
		return
	var pin_h := world.terrain.height(layout.pin.x, layout.pin.y)
	var rise := pin_h - (ball_pos.y - BallPhysics.RADIUS)
	plays_yds = roundi((dist * dc / dw + rise) * ShotMaker.YD)


## Round 18: the putt line follows the green (see ShotMaker.putt_read).
func _putt_read(_dist: float) -> PackedVector3Array:
	var pw := clampf(pin_power if pin_power >= 0.0 else 0.6, 0.05, 1.0)
	return ShotMaker.putt_read(world, ball_pos, aim_dir, lie, putt_range, pw, ShotMaker.PUTT_SHOW[swing_level])


## Round 94: the putt read for the club card, worked out once for each
## ball position and putt length (not every frame).
var _pread_key := ""
var _pread: Array = []


func _putt_words() -> Array:
	if world == null or layout == null:
		return []
	var key := "%.2f|%.2f|%d|%.2f|%.2f" % [ball_pos.x, ball_pos.z, lie, layout.pin.x, layout.pin.y]
	if key != _pread_key:
		_pread_key = key
		_pread = ShotMaker.putt_words(ShotMaker.putt_info(world, ball_pos, layout.pin, lie))
	return _pread


## Round 94: the Putting aids setting (Settings, saved): 0 off (no grid,
## no read, no line), 1 grid and read (no line), 2 full (as before).
const PUTT_AID_NAMES := ["Off", "Grid and read", "Full"]
var putt_aids := 2


static func load_putt_aids() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 2
	return clampi(int(cfg.get_value("play", "putt_aids", 2)), 0, PUTT_AID_NAMES.size() - 1)


static func save_putt_aids(v: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "putt_aids", v)
	cfg.save(Championship.SETTINGS)


# ---------------------------------------------------------------------------
# The swing
# ---------------------------------------------------------------------------

func _start_backswing() -> void:
	# First click: the power marker starts climbing the bar.
	_set_state(S.BACKSWING)
	_marker_us = Time.get_ticks_usec()
	power = 0.0
	power_dir = 1.0
	hud.meter.power = 0.0
	hud.meter.locked_power = -1.0
	hud.meter.needle = -1.0
	hud.meter.show_result = false
	golfer.begin_backswing()
	hud.set_focus(Hud.Focus.SWING)
	hud.intro_card.dismiss()
	if bcast:
		bcast.hide_lower_third()
	hud.hint("Space~A|Set power")
	hud.hide_first_tip()
	if landing_view or lie_view:
		var was_lie := lie_view
		landing_view = false
		lie_view = false
		cam.mode = CameraRig.Mode.AIM
		if was_lie:
			_update_preview()


func _move_power(t: float) -> void:
	power += power_dir * t / FILL_TIME
	if power >= 1.0:
		power = 2.0 - power
		power_dir = -1.0
	elif power <= 0.0:
		power = -power
		power_dir = 1.0
	power = clampf(power, 0.0, 1.0)


func _backswing_update(dt: float) -> void:
	# The marker climbs to the top, then falls back to the bottom, and keeps
	# going up and down until you click. Missing the spot you wanted just
	# means waiting for it to come round again.
	var now := Time.get_ticks_usec()
	var press := _take_press()
	var clicked := false
	if press >= 0 and state_t > 0.05:
		# Move the marker only up to the moment of the click and lock there.
		_move_power(clampf(float(press - _marker_us) / 1e6, 0.0, dt))
		clicked = true
	else:
		_move_power(dt)
	_marker_us = now
	hud.meter.power = power
	golfer.set_backswing(power)
	if autoplay:
		clicked = power_dir > 0.0 and power >= _auto_target_power()
	if clicked and power > 0.02:
		# Second click: power is locked and the marker drops toward the line.
		locked_power = power
		hud.meter.locked_power = power
		_rumble(0.12, 0.0, 0.04)
		needle = power
		hud.meter.needle = needle
		return_rate = _return_rate()
		_return_hold = maxf(0.0, RETURN_MIN_T - locked_power / return_rate)
		_set_state(S.RETURN)
		sfx.play("ui_move", -10, 1.25)
		hud.meter.pulse()
		hud.hint("Space~A|Stop on the line")


func _return_update(dt: float) -> void:
	# The marker falls from the chosen power toward the line at the bottom.
	# Clicking above the line is early (the ball goes right), below it is
	# late (the ball goes left). No click at all is a bad mishit.
	var rate := return_rate
	var now := Time.get_ticks_usec()
	var press := _take_press()
	var tapped := press >= 0
	var run := clampf(float(press - _marker_us) / 1e6, 0.0, dt) if tapped else dt
	# Round 103: the hang at the top (short swings) comes off first.
	var hang := minf(_return_hold, run)
	_return_hold -= hang
	needle -= rate * (run - hang)
	_marker_us = now
	hud.meter.needle = needle
	if autoplay:
		tapped = needle <= _auto_accuracy
	if tapped:
		accuracy = needle
		_begin_downswing()
	elif needle <= MISS_AT:
		accuracy = MISS_AT
		_begin_downswing()


## How fast the accuracy marker falls (bars per second) for this club and power.
func _return_rate() -> float:
	var speed := NEEDLE_SPEED * (0.8 if club == Clubs.PUTTER else 1.0)
	return speed * (0.75 + 0.5 * locked_power)


func _begin_downswing() -> void:
	_set_state(S.SWING)
	hud.meter.accuracy = accuracy
	# Round 103: how early or late the tap was, in milliseconds, shown under
	# the result (none for a swing with no tap at all).
	# (A tap while the marker still hangs at the top is early by the rest
	# of the hang as well.)
	timing_ms = (accuracy / maxf(return_rate, 0.01) + _return_hold) * 1000.0
	hud.meter.timing_ms = timing_ms if accuracy > MISS_AT + 0.001 else INF
	hud.meter.show_result = true
	hud.meter.pulse()
	var finish := 1.0 if locked_power > 0.6 else lerpf(0.45, 1.0, locked_power / 0.6)
	if shot_type == ShotMaker.ShotType.PUNCH:
		finish = minf(finish, 0.55)     # round 41: a punch holds a short, low finish
	golfer.begin_downswing(finish)
	if club != Clubs.PUTTER and locked_power > 0.3:
		_whoosh_later(-8.0 + locked_power * 4.0, 0.9 + locked_power * 0.2)
	hud.hint("")


## Round 103: the swish of the club peaks just before the strike, as the
## clubhead is fastest at the ball. It used to start with the downswing and
## peak a tenth of a second early (the downswing takes DOWNSWING_T; the
## sound's loudest moment is WHOOSH_PEAK into it, sooner at a higher pitch).
const DOWNSWING_T := 0.26
const WHOOSH_PEAK := 0.176
var _whoosh_token := 0


func _whoosh_later(vol: float, pitch: float) -> void:
	_whoosh_token += 1
	var tok := _whoosh_token
	var wait := DOWNSWING_T - WHOOSH_PEAK / pitch - 0.015
	if wait > 0.005:
		await get_tree().create_timer(wait, false).timeout
	if tok == _whoosh_token and (state == S.SWING or state == S.FLIGHT):
		sfx.play("whoosh", vol, pitch)


func _on_impact() -> void:
	if state != S.SWING:
		return
	var sp := ShotMaker.params(club, locked_power, lie, spin_mode, accuracy * SWING_CURVE[swing_level], putt_range, shape_mode, lie_slope, lie_mod, shot_type)
	var dir := ShotMaker.rotate_dir(aim_dir, sp["dir_deg"])
	# Round 24: free play keeps the spot, so the shot can be taken again.
	if champ == null:
		_mull = {"pos": ball_pos, "lie": lie, "lie_mod": lie_mod, "strokes": strokes, "n_shots": round_stats.shots.size(),
			"aim": aim_dir, "club": club, "spin": spin_mode, "shape": shape_mode, "plugged": ball.plugged, "hole": hole_k, "stype": shot_type}
	shot_from = ball_pos
	shot_dist0 = _dist_to_pin()
	min_pin_d = 1e9
	hush_seen = false
	_hush_prev_sp = -1.0
	_hl_pending = ""
	strokes += 1
	shot_speed = float(sp["speed"])
	shot_apex = 0.0
	_shot_launch = float(sp["launch"])     # round 112: the range's read-out
	_shot_dir = dir
	round_stats.shot_start(hole_k, layout.par, strokes, shot_dist0, lie, lie == HoleLayout.Surf.TEE)
	hud.intro_card.dismiss()
	hud.hide_shot_stats()
	if bcast:
		bcast.hide_booth()
	_caddy_token += 1
	_show_caddy("")
	_lipped = false
	_felt_land = false
	drama_k = 1.0
	drama_seen = false
	if champ:
		bcast.hide_lower_third()
		bcast.hide_booth()
		if strokes == 1 and lie == HoleLayout.Surf.TEE:
			_react("tee_off")
	ball.wind = wind if club != Clubs.PUTTER else Vector3.ZERO
	ball.launch(ball_pos, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
	_rec = {"from": ball_pos, "dir": dir, "putt": club == Clubs.PUTTER, "hole": hole_k,
		"snd": [], "water_y": -1e6, "fx": [], "speed": shot_speed, "tag": _trace_tag()}
	# Round 89: the live trace card (full shots; a putt never shows it).
	if club != Clubs.PUTTER:
		hud.flight_trace.begin(_rec["tag"], shot_speed, ball_pos)
	else:
		hud.flight_trace.hide_now()
	_rec_p = PackedVector3Array([ball.pos])
	_rec_ts = PackedFloat32Array([0.0])
	_rec_fly = PackedByteArray([1])
	_rec_t = 0.0
	_play_hit_sound()
	_impact_fx(dir)
	# Round 79: the golfer feels the strike: holds a pure one, lets go of a mishit.
	var zone: float = Hud.SwingMeter.ZONE * SWING_ZONE[swing_level]
	var acc_a := absf(accuracy)
	golfer.set_strike(1.0 - smoothstep(0.3 * zone, zone, acc_a) - smoothstep(1.2 * zone, 3.0 * zone, acc_a))
	if club != Clubs.PUTTER:
		cam.impact_kick(locked_power * (1.0 if _in_zone() else 0.6))
	if _in_zone() and club != Clubs.PUTTER:
		sfx.play("perfect", -10)
	_rumble_strike()
	vis.hide_aim()
	vis.clear_tracer()
	world.set_grid(false, Vector2.ZERO)
	cam.ball = ball.pos
	cam.putting = club == Clubs.PUTTER
	cam.start_flight(ball.pos, dir)
	# Round 115: where it should come down, for the landing camera.
	cam.plan_from_launch(world, ball_pos, dir, sp, ball.wind, _v3(layout.pin))
	flight_track = PackedVector2Array([Vector2(ball_pos.x, ball_pos.z)])
	hud.minimap.show_land = false
	_update_score_label()
	hud.set_focus(Hud.Focus.FLIGHT, 0.7)
	_crowd_quiet(false)
	hud.hint("")
	_set_state(S.FLIGHT)
	last_bounce_sound = 0.0


## Round 72: the strike by club, lie and contact. The driver off a tee
## cracks and pings, a fairway wood is the same crack with less ping, an
## iron is a tight click and a compressed knock, a wedge lighter still, the
## putter a soft tock. Off the grass an iron or wedge takes a divot you hear
## just after the ball; from the rough the club rips through long grass and
## the strike is muffled. A strike outside the swing meter's zone is a
## mishit: early (above the line) catches it thin, a clack and a sting up
## the shaft; late (below it, or no click at all) hits the ground first, a
## heavy thump. The cleaner the strike, the less of either you hear.
func _play_hit_sound() -> void:
	var c := Clubs.get_club(club)
	var kind: String = c["kind"]
	var vol := lerpf(-12.0, 0.0, locked_power)
	var jitter := randf_range(0.98, 1.02)
	if kind == "putter":
		_esfx("strike_putt", lerpf(-15.0, -5.0, locked_power), jitter)
		return
	var zone: float = Hud.SwingMeter.ZONE * SWING_ZONE[swing_level]
	var off := clampf((absf(accuracy) - zone) / 0.2, 0.0, 1.0)
	var rough := lie == HoleLayout.Surf.ROUGH or lie == HoleLayout.Surf.OOB
	var main_vol := vol - 5.0 * off - (3.0 if rough else 0.0)
	if lie == HoleLayout.Surf.SAND:
		_esfx("strike_sand", vol)
		return
	match kind:
		"wood":
			_esfx("strike_driver" if club == 0 and lie == HoleLayout.Surf.TEE else "strike_wood", main_vol, jitter)
		"wedge":
			_esfx("strike_wedge", main_vol, jitter)
		_:
			# Longer irons a touch deeper, shorter ones a touch brighter.
			_esfx("strike_iron", main_vol, jitter * lerpf(0.96, 1.03, clampf((club - 3) / 5.0, 0.0, 1.0)))
	# Round 113: flushed (well inside the sweet spot, a full swing, off a
	# good lie): a crisp compressed crack on top of the club's own sound.
	if off == 0.0 and absf(accuracy) < zone * 0.4 and locked_power > 0.7 and not rough:
		_esfx("strike_pure", vol - (4.0 if kind == "wood" else 6.0), jitter)
	if off > 0.05:
		# (The heavy thump is long and low, so it sits further down to match.)
		_esfx("strike_thin" if accuracy > 0.0 else "strike_heavy", vol + linear_to_db(off) - (3.0 if accuracy > 0.0 else 9.0), jitter)
	if rough:
		_esfx("turf_rough", vol - 3.0, randf_range(0.95, 1.05))
	elif lie == HoleLayout.Surf.WASTE:
		_esfx("land_bunker", vol - 8.0)
	elif kind != "wood" or lie != HoleLayout.Surf.TEE:
		# A divot: full off the fairway for irons and wedges, a brush for a
		# wood off the deck, a little nick of turf off a tee peg.
		var turf := -5.0 if kind != "wood" else -12.0
		if lie == HoleLayout.Surf.TEE:
			turf = -14.0
		_esfx("turf_fairway", vol + turf, randf_range(0.95, 1.05))


## Round 85: what the club throws up: a divot off the short grass, a
## spray from the rough, a blast of sand. A fat strike (late on the meter)
## digs a bigger divot, a thin one barely brushes the turf.
func _impact_fx(dir: Vector2) -> void:
	_fx_landed = false
	if fx == null or club == Clubs.PUTTER:
		return
	var kind: String = Clubs.get_club(club)["kind"]
	var zone: float = Hud.SwingMeter.ZONE * SWING_ZONE[swing_level]
	var off := clampf((absf(accuracy) - zone) / 0.2, 0.0, 1.0)
	var heavy := off if accuracy < 0.0 else 0.0
	var pw := locked_power * (1.0 - 0.6 * off if accuracy > 0.0 else 1.0)
	fx.impact(ball_pos, lie, kind, dir, pw, heavy)
	_rec_fx(["impact", ball_pos, lie, kind, dir, pw, heavy])


## Round 85: keeps an effect for the replay, like _esfx does for sounds.
func _rec_fx(e: Array) -> void:
	if not _rec.is_empty() and _rec.has("fx"):
		(_rec["fx"] as Array).append([_rec_t, e])


## Round 85: where a ball that went into the water crossed its surface
## (the water event comes when it reaches the bed).
func _water_entry(wp: Vector3) -> Vector3:
	var wl := layout.water_level_at(Vector2(wp.x, wp.z), world.terrain.height(wp.x, wp.z))
	if wl < -1e8:
		return Vector3(wp.x, wp.y, wp.z)
	var at := wp
	var i := _rec_p.size() - 1
	while i > 0 and _rec_p[i].y < wl:
		at = _rec_p[i - 1]
		i -= 1
	return Vector3(at.x, wl, at.z)


## Round 26: plays a shot sound and keeps it for the replay.
func _esfx(n: String, vol: float, pitch := 1.0) -> void:
	sfx.play(n, vol, pitch)
	if state == S.FLIGHT or state == S.SWING:
		if not _rec.is_empty():
			(_rec["snd"] as Array).append([_rec_t, n, vol, pitch])


# ---------------------------------------------------------------------------
# Ball in motion
# ---------------------------------------------------------------------------

func _flight_update(dt: float) -> void:
	fast_forward = Input.is_action_pressed("swing") and state_t > 0.4
	var mult := 3.0 if fast_forward else 1.0
	if autoplay and not human_pace:
		mult = 4.0
	mult *= _drama_scale(dt, mult)
	_sim_dt = dt * mult
	ball.step(dt * mult)
	_rec_t += dt * mult
	cam.ball_t = _rec_t
	cam.drama = (1.0 - drama_k) / (1.0 - DRAMA_SLOW)
	if not _rec.is_empty() and _rec_p.size() < 6000:
		_rec_p.append(ball.pos)
		_rec_ts.append(_rec_t)
		_rec_fly.append(1 if ball.state == BallPhysics.State.FLYING else 0)
	_update_roll_sound()
	_update_hush()
	cam.ball = ball.pos
	cam.ball_vel = ball.vel
	hud.flight_trace.follow(ball.pos, ball.state == BallPhysics.State.FLYING, dt * mult)
	if ball.state == BallPhysics.State.FLYING:
		vis.add_tracer_point(ball.pos)
		shot_apex = maxf(shot_apex, ball.pos.y - shot_from.y)
	elif ball.state == BallPhysics.State.ROLLING:
		min_pin_d = minf(min_pin_d, Vector2(ball.pos.x - layout.pin.x, ball.pos.z - layout.pin.y).length())
	var p2 := Vector2(ball.pos.x, ball.pos.z)
	if flight_track[-1].distance_to(p2) > 3.0:
		flight_track.append(p2)
		hud.minimap.flight = flight_track
		hud.minimap.ball = p2
		hud.minimap.queue_redraw()
	_handle_events()
	if not ball.is_moving():
		_on_ball_stopped()


## Round 40: the last few feet of a putt or chip that's tracking at the
## hole play out in slow motion, the way TV lingers on it, then snap back
## to full speed when it drops or slides by. Only for a ball rolling on
## the green from more than 10 feet that will pass within a ball's width
## of the cup; holding Space to hurry the ball skips it.
const DRAMA_SLOW := 0.45
const DRAMA_FROM := 0.9            # metres from the cup
var drama_k := 1.0
var drama_seen := false            # this shot had a slow-motion finish (for the test)


func _drama_scale(dt: float, mult: float) -> float:
	var want := 1.0
	if mult == 1.0 and ball.state == BallPhysics.State.ROLLING and shot_dist0 > 3.0 and ball.surface == HoleLayout.Surf.GREEN:
		var to_cup := Vector2(layout.pin.x - ball.pos.x, layout.pin.y - ball.pos.z)
		var d := to_cup.length()
		var v := Vector2(ball.vel.x, ball.vel.z)
		var sp := v.length()
		if d < DRAMA_FROM and d > 0.03 and sp > 0.05 and sp < 2.2 and v.dot(to_cup) > 0.0:
			# How close the ball's line passes to the middle of the cup.
			var miss := absf(v.normalized().cross(to_cup))
			if miss < HoleLayout.CUP_RADIUS + BallPhysics.RADIUS:
				want = DRAMA_SLOW
	if want < 1.0:
		drama_seen = true
	# Ease in, snap out a little quicker.
	drama_k = move_toward(drama_k, want, dt * (3.0 if want < drama_k else 6.0))
	return drama_k


## Round 22: the ball rolling. Louder and a touch higher the faster it
## goes; clearest on the green, softer on the fairway, silent in the rough.
var _lipped := false


func _update_roll_sound() -> void:
	if ball.state != BallPhysics.State.ROLLING:
		sfx.set_roll(0.0, 1.0)
		return
	var sp := Vector3(ball.vel.x, 0.0, ball.vel.z).length()
	var k := 0.0
	match ball.surface:
		HoleLayout.Surf.GREEN:
			k = 1.0
		HoleLayout.Surf.FRINGE, HoleLayout.Surf.COLLECTION:
			k = 0.75
		HoleLayout.Surf.FAIRWAY, HoleLayout.Surf.TEE, HoleLayout.Surf.FIRST_CUT:
			k = 0.55
		HoleLayout.Surf.WASTE:
			k = 0.8
	sfx.set_roll(k * clampf(sp / 3.0, 0.0, 1.0), 0.85 + clampf(sp / 6.0, 0.0, 0.35))


func _handle_events() -> void:
	for e in ball.events:
		match e["type"]:
			"bounce":
				var sp: float = e["speed"]
				# Round 85: what the landing throws up (not for putts).
				if fx != null and club != Clubs.PUTTER and sp > 3.0:
					var es: int = e["surface"]
					var first := not _fx_landed
					_fx_landed = true
					var paved := false
					if sp >= 5.0 and es != HoleLayout.Surf.SAND and es != HoleLayout.Surf.GREEN and es != HoleLayout.Surf.ROUGH \
							and es != HoleLayout.Surf.OOB and es != HoleLayout.Surf.WASTE:
						paved = _on_paving(e["pos"])
					fx.land(e["pos"], es, sp, ball.vel, first, paved)
					_rec_fx(["land", e["pos"], es, sp, ball.vel, first, paved])
				if not _felt_land and club != Clubs.PUTTER and sp > 3.0:
					# Round 38: feel the first landing, softer in sand.
					_felt_land = true
					var k := clampf((sp - 3.0) / 25.0, 0.0, 1.0)
					var sand: bool = e["surface"] == HoleLayout.Surf.SAND
					_rumble(0.0 if sand else 0.12 + 0.2 * k, 0.1 + 0.25 * k, 0.07)
				if sp > 1.5 and state_t - last_bounce_sound > 0.15:
					last_bounce_sound = state_t
					var s: int = e["surface"]
					var v := clampf(-24.0 + sp * 1.2, -24.0, -4.0)
					# Round 72: each surface its own landing, a little different each bounce.
					var pj := randf_range(0.94, 1.06)
					if s == HoleLayout.Surf.SAND:
						_esfx("land_bunker", v, pj)
					elif s == HoleLayout.Surf.WASTE:
						_esfx("land_hard", v + 2.0, pj)
					elif s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.FRINGE:
						_esfx("land_green", v, pj)
					elif _on_paving(e["pos"]):
						_esfx("land_path", v + 6.0, pj)
					elif s == HoleLayout.Surf.ROUGH or s == HoleLayout.Surf.OOB:
						_esfx("land_rough", v - 2.0, pj)
					else:
						_esfx("land_fairway", v, pj)
			"tree":
				# Round 72: a trunk knocks, thin branches crack and shed leaves.
				if e.get("wood", false):
					_esfx("tree_hit" if randf() < 0.5 else "tree_branch", -6, randf_range(0.92, 1.08))
				else:
					_esfx("leaves", -6, randf_range(0.9, 1.1))
				if e.get("wood", false):
					_rumble(0.3, 0.45, 0.1)
			"water":
				_esfx("splash", -4)
				if fx != null:
					var we := _water_entry(e["pos"])
					var wsp := maxf(ball.vel.length(), 4.0 if ball.landed else 12.0)
					fx.splash(we, we.y, wsp)
					_rec_fx(["splash", we, wsp])
				_rumble(0.0, 0.3, 0.3)
				var wp: Vector3 = e["pos"]
				cam.water_y = wp.y
				if not _rec.is_empty():
					_rec["water_y"] = wp.y
			"pin":
				# Round 37: off the flagstick.
				var ps: float = e["speed"]
				_rumble(clampf(0.15 + ps * 0.06, 0.15, 0.5), 0.0, 0.08)
				_esfx("pin", clampf(-14.0 + ps * 1.5, -14.0, -1.0))
			"holed":
				# Round 113: a firm putt or a dunk hits the back of the cup and
				# rattles round the bottom; a dying putt just drops.
				var rattle := float(e.get("speed", 0.0)) > 0.75
				_esfx("cup_rattle" if rattle else "cup", -3.0 if rattle else -2.0, randf_range(0.96, 1.04))
				_hush_end(true)
				_rumble(0.5, 0.35, 0.12)
				_rumble_later(0.22, 0.75, 0.6, 0.28)
			"lip":
				# Round 22: the rim catches it (or it hops a too-fast putt).
				var ls: float = e["speed"]
				_esfx("lip", clampf(-12.0 + ls * 3.0, -12.0, -2.0), 0.95 if e.get("hop", false) else 1.0)
				_lipped = true
	ball.events.clear()


## Round 72: is a point on the paved cart path (the hole's own or the
## clubhouse ways)? Only asked when the ball bounces, so a plain scan is fine.
func _on_paving(p: Vector3) -> bool:
	if world == null or world.furniture == null:
		return false
	var lines: Array = [world.furniture.path_line]
	lines.append_array(world.furniture.extra_paths)
	return CartDrive.near_lines(Vector2(p.x, p.z), lines, 1.4)


func _on_ball_stopped() -> void:
	_hush_end(ball.state == BallPhysics.State.HOLED)
	_walked_to = Vector3.INF
	hud.flight_trace.finish()
	_track_shot()
	if not _rec.is_empty():
		_rec["holed"] = ball.state == BallPhysics.State.HOLED
		_rec["p"] = _rec_p
		_rec["t"] = _rec_ts
		_rec["fly"] = _rec_fly
		_replay = _rec
		_rec = {}
	var prev := ball_pos
	match ball.state:
		BallPhysics.State.HOLED:
			ball_pos = ball.pos
			if practice:
				# Round 97: he celebrates a holed practice ball too (a fist
				# pump for a chip-in, a touch of the cap for a putt).
				golfer.celebrate(holed_celebration(0, club == Clubs.PUTTER, shot_dist0, 2))
				hud.toast("In the hole!", "Another from the same spot.", Hud.GOOD, 2.2)
				sfx.play("clap_small", -10)
				if challenge >= 0:
					sfx.play("clap", -6)
					_challenge_ball(0 if challenge == 0 else roundi(Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length() * ShotMaker.YD), "")
					return
				_practice_next()
				return
			round_stats.shot_end(0.0, HoleLayout.Surf.GREEN, Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length(), 0, true)
			_hole_finished(false)
			return
		BallPhysics.State.WATER:
			strokes += 1
			ball_pos = _drop_point(ball.last_dry, prev)
			round_stats.shot_end(_dist_to_pin(), HoleLayout.Surf.ROUGH, Vector2(ball.last_dry.x - shot_from.x, ball.last_dry.z - shot_from.z).length(), 1, false)
			pending_result = "water"
			hud.toast("Water hazard", "One-stroke penalty. Drop near where it crossed.", Hud.BAD, 2.8)
		BallPhysics.State.OOB:
			strokes += 1
			ball_pos = prev
			round_stats.shot_end(_dist_to_pin(), lie, 0.0, 1, false)
			pending_result = "oob"
			hud.toast("Out of bounds", "Stroke and distance. Play again from the same spot.", Hud.BAD, 2.8)
		_:
			ball_pos = ball.pos
			ball_pos.y = world.terrain.height(ball_pos.x, ball_pos.z) + BallPhysics.RADIUS
			pending_result = "stopped"
			var s := ball.surface_at(ball_pos)
			var d := _dist_to_pin()
			var dist_txt := "%d ft to the pin" % roundi(d * 3.281) if d < 30.0 else "%d yds to the pin" % roundi(d * ShotMaker.YD)
			var carry := Vector2(ball.carry_point.x - shot_from.x, ball.carry_point.z - shot_from.z).length()
			var total := Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length()
			var sub := dist_txt
			var head: String = HoleLayout.SURF_NAMES[s]
			if _lipped and d < 3.0:
				head = "Lipped out"
			elif ball.pin_hit:
				head = "Off the pin"
			if club != Clubs.PUTTER:
				sub = "Carry %d  ·  Total %d yds  ·  %s" % [roundi(carry * ShotMaker.YD), roundi(total * ShotMaker.YD), dist_txt]
			if driving_range:
				_range_result(carry, total, d)
			else:
				hud.toast(head, sub, Hud.TEXT, 2.4)
			round_stats.shot_end(d, s, total, 0, false)
			# Round 89: a shot worth seeing again plays back once it settles.
			if highlights >= 2 and not autoplay and not practice and not roam:
				_hl_pending = big_shot_caption(club == Clubs.PUTTER, lie == HoleLayout.Surf.TEE, shot_dist0, d, total,
					s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.FRINGE, ball.pin_hit, _lipped)
			if driving_range:
				pass     # round 112: the range has its own read-out (_range_result)
			elif (lie == HoleLayout.Surf.TEE or practice) and club != Clubs.PUTTER:
				_show_shot_stats(carry, total)
			if lie == HoleLayout.Surf.TEE and club != Clubs.PUTTER:
				var dy := roundi(total * ShotMaker.YD)
				var was := _check_long_drive(dy)
				if was > 0:
					hud.toast("Career long drive!", "%d yds, beating your %d" % [dy, was], Hud.GOOD, 3.0)
					sfx.play("perfect", -8)
					sfx.play("clap_small" if champ == null else "clap", -10)
					if champ:
						_say(booth.line("record_drive", {"ft": dy}))
	_update_score_label()
	# Round 79: in the water or out of bounds, the golfer's head drops; a
	# putt that just slid by, his head tips back.
	# Round 90: in the water or out of bounds the hands go to the hips too;
	# a missed putt from inside about seven feet drops the head.
	if (pending_result == "water" or pending_result == "oob") and golfer.phase == Golfer.Phase.FINISH:
		golfer.react("water")
	elif pending_result == "stopped" and club == Clubs.PUTTER and golfer.phase == Golfer.Phase.FINISH:
		var dpin := _dist_to_pin()
		if min_pin_d < 0.11 or (dpin < 0.45 and shot_dist0 > 2.0):
			golfer.react("near_miss")
		elif shot_dist0 < 2.1 and dpin > 0.2:
			golfer.react("bad")
	if champ:
		_react(_shot_reaction())
		_say(_booth_line())
	if practice and challenge >= 0:
		var cv := -1
		var why := "In the water" if pending_result == "water" else ("Out of bounds" if pending_result == "oob" else "")
		if pending_result == "stopped":
			var sf := ball.surface_at(ball_pos)
			if challenge == 0:
				if sf == HoleLayout.Surf.GREEN or sf == HoleLayout.Surf.FRINGE:
					cv = roundi(_dist_to_pin() * 39.37)
				else:
					why = "Missed the green"
			else:
				if sf == HoleLayout.Surf.FAIRWAY or sf == HoleLayout.Surf.FIRST_CUT:
					cv = roundi(Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length() * ShotMaker.YD)
				else:
					why = "Missed the fairway"
		_challenge_ball(cv, why)
		return
	if practice:
		if pending_result == "water" or pending_result == "oob":
			hud.toast("In the water" if pending_result == "water" else "Out of bounds", "Another from the same spot.", Hud.BAD, 2.2)
		_practice_next()
		return
	if strokes >= MAX_STROKES:
		hud.toast("Picked up", "Maximum of %d strokes on a hole." % MAX_STROKES, Hud.DIM, 2.6)
		_hole_finished(true)
		return
	_set_state(S.RESULT)
	if champ:
		_crowd_prep()
	result_wait = 1.6 if pending_result == "stopped" else 2.6
	hud.hint("Space~A|Continue")     # round 103
	if autoplay and not human_pace:
		result_wait = 0.4
	_walk_early()


## Round 32: the swing setting (start menu, saved). Easy widens the sweet
## spot on the meter and takes some of the curve out of a mistimed tap;
## Tour narrows it and adds curve. Standard is the game as it was. Rounds on
## Easy aren't saved to the records. The computer player always plays
## Standard, so the test rounds don't change.
const SWING_LEVELS := ["Easy", "Standard", "Tour"]
const SWING_ZONE := [1.7, 1.0, 0.7]     # sweet spot size
const SWING_CURVE := [0.6, 1.0, 1.25]   # how much a mistimed tap curves
var swing_level := 1


static func load_swing_level() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 1
	return clampi(int(cfg.get_value("play", "swing", 1)), 0, SWING_LEVELS.size() - 1)


## Round 50: local multiplayer. 2 to 4 players take turns on one machine:
## each plays the hole from the tee in turn, then everyone moves on. The
## HUD names whose turn it is, the scorecard lists everyone, and the end
## screen ranks the players. Not saved to resume or to the records.
var party_size := 1
var players: Array = []          # [{"name", "scores", "stats"}]
var cur_player := 0
var _party_told_k := -1


func _party_setup() -> void:
	players.clear()
	var names := load_names()
	for i in party_size:
		var sc: Array = []
		sc.resize(holes.size())
		players.append({"name": player_name(names, i), "scores": sc, "stats": RoundStats.new()})
	cur_player = 0
	_party_told_k = -1
	scores = players[0]["scores"]
	round_stats = players[0]["stats"]


func _party_switch(to: int) -> void:
	players[cur_player]["scores"] = scores
	players[cur_player]["stats"] = round_stats
	cur_player = to
	scores = players[to]["scores"]
	round_stats = players[to]["stats"]


## The next player tees off on the same hole (no reload: same world).
func _party_next_tee() -> void:
	_party_switch(cur_player + 1)
	strokes = 0
	var t := layout.tee_pos
	if tee_level > 0:
		t = _tee_spot()["pos"]
	ball_pos = Vector3(t.x, world.terrain.height(t.x, t.y) + BallPhysics.RADIUS, t.y)
	shot_from = ball_pos
	ball.plugged = false
	_mull = {}
	_replay = {}
	_hole_shots.clear()
	_lipped = false
	hud.intro_card.dismiss()
	hud.minimap.flight = PackedVector2Array()
	flight_track = PackedVector2Array([Vector2(ball_pos.x, ball_pos.z)])
	hud.minimap.ball = Vector2(ball_pos.x, ball_pos.z)
	hud.minimap.queue_redraw()
	_set_state(S.RESULT)
	result_wait = 1e9
	hud.dip_to(1.0, 0.2)
	await get_tree().create_timer(0.25).timeout
	_new_shot()
	_update_score_label()
	_enter_aim()
	cam.snap()
	hud.dip_to(0.0, 0.35)
	hud.toast("%s's turn" % players[cur_player]["name"], "Hole %d  ·  %s" % [holes[hole_k] + 1, _party_line(cur_player)], Hud.TEXT, 2.6)


func _party_total(i: int) -> Array:
	var sc: Array = players[i]["scores"] if i != cur_player else scores
	var strokes_t := 0
	var to_par := 0
	var played := 0
	for k in holes.size():
		if sc[k] != null:
			strokes_t += int(sc[k])
			to_par += int(sc[k]) - int(course["holes"][holes[k]]["p"])
			played += 1
	return [strokes_t, to_par, played]


func _party_line(i: int) -> String:
	var t := _party_total(i)
	return "%s thru %d" % [Hud.to_par_text(int(t[1])), int(t[2])] if int(t[2]) > 0 else "first hole"


func _party_results() -> Array:
	var order: Array = range(players.size())
	order.sort_custom(func(a, b): return int(_party_total(a)[0]) < int(_party_total(b)[0]))
	var lines: Array = []
	var best := int(_party_total(order[0])[0])
	var tied := order.filter(func(i): return int(_party_total(i)[0]) == best).size() > 1
	lines.append(("Tie for first at %d" % best) if tied else ("%s wins with %d (%s)" % [players[order[0]]["name"], best, Hud.to_par_text(int(_party_total(order[0])[1]))]))
	var parts: Array = []
	for i in order:
		var t := _party_total(i)
		parts.append("%s %d (%s)" % [players[i]["name"], int(t[0]), Hud.to_par_text(int(t[1]))])
	lines.append("  ·  ".join(parts))
	return lines


## Round 49: Stableford scoring (free play, start menu, saved). Each hole
## scores points against par: 1 for a bogey, 2 for par, 3 for a birdie,
## 4 for an eagle and so on, nothing for double bogey or worse. Once a hole
## can't score, K picks the ball up and moves on. A Stableford round
## counts for the career totals but not the course best.
const SCORING := ["Stroke play", "Stableford"]
var stableford := false


const PLAYER_COUNTS := ["1 player", "2 players", "3 players", "4 players"]


## Round 63: the names typed on the start menu for a round with several
## players (play/names, four strings); an empty one reads "Player N".
const NAME_MAX := 12


static func load_names() -> Array:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	var v = cfg.get_value("play", "names", [])
	var out: Array = []
	for i in PLAYER_COUNTS.size():
		out.append(String(v[i]).strip_edges().left(NAME_MAX) if v is Array and i < v.size() else "")
	return out


static func save_name(i: int, text: String) -> void:
	var names := load_names()
	names[i] = text.strip_edges().left(NAME_MAX)
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "names", names)
	cfg.save(Championship.SETTINGS)


static func player_name(names: Array, i: int) -> String:
	var n: String = String(names[i]) if i < names.size() else ""
	return n if n != "" else "Player %d" % (i + 1)


## The short form on the scorecard: P2 for Player 2, otherwise the name
## in capitals, cut to fit the card's first column.
static func card_name(n: String) -> String:
	return n.to_upper().replace("PLAYER ", "P").left(9)


static func load_players() -> int:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	return clampi(int(cfg.get_value("play", "players", 0)), 0, PLAYER_COUNTS.size() - 1)


static func load_scoring() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 0
	return clampi(int(cfg.get_value("play", "scoring", 0)), 0, SCORING.size() - 1)


static func points_for(strokes_n: int, par_n: int) -> int:
	return maxi(0, 2 + par_n - strokes_n)


func _points_total() -> int:
	var t := 0
	for i in holes.size():
		if scores[i] != null:
			t += points_for(int(scores[i]), int(course["holes"][holes[i]]["p"]))
	return t


func _can_pick_up() -> bool:
	return stableford and state == S.AIM and strokes >= layout.par + 2


## Round 47: match play (start menu). You play each hole against a computer
## rival, who plays the same hole off screen; the lower score wins the
## hole. The score is holes up or down, and the match ends as soon as one
## side is more holes up than there are holes left ("3 & 2"). Gimmes work
## as in free play. Not saved to resume; the stroke round still counts for
## the career totals (and a course best only if every hole was played).
const MATCH_RIVALS := [["Weekend golfer", 0.42], ["Club champion", 0.17], ["Tour pro", -0.12]]
var match_level := -1           # -1: not match play
var match_up := 0               # holes up (+) or down (-)
var match_played := 0
var match_over := false
var _match_told := false
var rival_name := ""
var rival_scores: Array = []
var _match_rng := RandomNumberGenerator.new()


func _match_setup() -> void:
	_match_rng.randomize()
	var f: Array = Championship.FIELD[_match_rng.randi() % Championship.FIELD.size()]
	rival_name = "%s %s" % [f[0], f[1]]
	match_up = 0
	match_played = 0
	match_over = false
	conceded = 0
	rival_scores = []
	rival_scores.resize(holes.size())


## The rival plays the hole you just finished. Returns the line for the hole card.
func _match_hole(picked_up: bool) -> String:
	if match_over:
		return ""
	var spec: Dictionary = course["holes"][holes[hole_k]]
	var mu := float(MATCH_RIVALS[match_level][1]) + Championship.hole_difficulty(spec, _wind_base_mph, 0.0)
	var x := mu + _match_rng.randfn(0.0, Championship.HOLE_SD)
	var d := clampi(roundi(x), -2, 4)
	if d == -2 and layout.par < 5 and _match_rng.randf() > 0.06:
		d = -1
	var rs := layout.par + d
	rival_scores[hole_k] = rs
	match_played += 1
	var res := "Halved"
	if picked_up or strokes > rs:
		match_up -= 1
		res = "Hole lost"
	elif strokes < rs:
		match_up += 1
		res = "Hole won"
	var left := holes.size() - (hole_k + 1)
	if absi(match_up) > left or left == 0:
		match_over = true
	var first: String = rival_name.split(" ")[0]
	return "%s made %d  ·  %s  ·  %s" % [first, rs, res, _match_status()]


func _match_status() -> String:
	var left := holes.size() - (hole_k + 1) if state == S.HOLE_DONE or match_over else holes.size() - hole_k
	if match_over:
		return _match_result_text().to_upper()
	if match_up == 0:
		return "ALL SQUARE"
	var s := "%d UP" % absi(match_up) if match_up > 0 else "%d DOWN" % absi(match_up)
	if absi(match_up) == left and left > 0:
		s += " (DORMIE)"
	return s


func _match_result_text() -> String:
	var left := holes.size() - match_played
	var first: String = rival_name.split(" ")[0]
	if match_up == 0:
		return "Match halved with %s" % first
	var margin := "%d & %d" % [absi(match_up), left] if left > 0 else "%d up" % absi(match_up)
	return ("You beat %s %s" % [first, margin]) if match_up > 0 else ("%s wins %s" % [first, margin])


## Round 46: which tees free play and practice start from (start menu,
## saved): the back tees (blue markers, the card's yardage), or the middle
## (white) or forward (red) tee pads every hole already has, which make it
## shorter and, on doglegs, a little straighter. A round from shorter tees
## counts for the career totals but not for the course best. Championships
## and the computer player always play the back tees.
const TEE_LEVELS := ["Back", "Middle", "Forward"]
var tee_level := 0
var _hole_yards := 0


static func load_tee_level() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 0
	return clampi(int(cfg.get_value("play", "tees", 0)), 0, TEE_LEVELS.size() - 1)


## The chosen tee's spot (between its markers) and the hole's yardage from
## it. Falls back to the next tee back when a hole has no such pad.
func _tee_spot() -> Dictionary:
	var want := ["back", "middle", "forward"]
	for lv in range(tee_level, 0, -1):
		for pd in layout.tee_pads:
			if String(pd.get("kind", "")) == want[lv]:
				var pc: Vector2 = pd["pos"]
				var pdir: Vector2 = pd["dir"]
				var half: Vector2 = pd["half"]
				var c := pc + pdir * minf(1.0, half.y * 0.3)
				var along := layout.route_project(c).x
				return {"pos": c, "yards": layout.yards - roundi(maxf(along - 1.5, 0.0) * 1.0936)}
	return {"pos": layout.tee_pos, "yards": layout.yards}


## Round 98: the weather for this round (WorldEnv.WEATHERS). A resumed
## round keeps the weather it was started in; otherwise the menu's choice
## (saved, [play] weather), where Random picks one now. The computer player
## (tests) plays in clear weather unless --weather or WEATHER asks.
func pick_weather() -> int:
	if resume_state.has("weather"):
		return clampi(int(resume_state["weather"]), 0, WorldEnv.WEATHERS.size() - 1)
	var c := weather_choice
	if c < 0:
		if autoplay:
			c = int(OS.get_environment("WEATHER")) if OS.has_environment("WEATHER") else 0
		else:
			c = load_weather()
	c = clampi(c, 0, WorldEnv.WEATHER_CHOICES.size() - 1)
	if c == WorldEnv.RANDOM_WEATHER:
		c = random_weather(randf())
	return c


## Random weather from a number 0..1 (WorldEnv.WEATHER_ODDS).
static func random_weather(r: float) -> int:
	var acc := 0.0
	for i in WorldEnv.WEATHER_ODDS.size():
		acc += float(WorldEnv.WEATHER_ODDS[i])
		if r < acc:
			return i
	return WorldEnv.WEATHERS.size() - 1


## The menu's weather choice (WorldEnv.WEATHER_CHOICES, Random included).
static func load_weather() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 0
	return clampi(int(cfg.get_value("play", "weather", 0)), 0, WorldEnv.WEATHER_CHOICES.size() - 1)


static func save_weather(w: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "weather", clampi(w, 0, WorldEnv.WEATHER_CHOICES.size() - 1))
	cfg.save(Championship.SETTINGS)


## Round 36: free play's wind setting (start menu, saved): Calm, Course
## (each course's own breeze, as before) or Windy. Championships keep their
## own weather. Rounds in Calm aren't saved to the records.
const WIND_LEVELS := ["Calm", "Course", "Windy"]
const WIND_SCALE := [0.35, 1.0, 1.7]
var wind_level := 1


static func load_wind_level() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 1
	return clampi(int(cfg.get_value("play", "wind", 1)), 0, WIND_LEVELS.size() - 1)


## Round 38: controller rumble. You feel the strike through the pad (a
## crisp knock from the sweet spot, a long buzzy sting from a mishit),
## the first bounce on a firm landing, the ball clattering a tree or the
## pin, and a double thump when it drops. Only the pad you last used
## shakes; the pause menu turns it off (saved).
var rumble_on := true
var _pad := -1


static func load_rumble() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return true
	return bool(cfg.get_value("play", "rumble", true))


static func save_rumble(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "rumble", on)
	cfg.save(Championship.SETTINGS)


## weak = high-frequency motor, strong = low-frequency motor (0..1).
func _rumble(weak: float, strong: float, sec: float, force := false) -> void:
	if not force and (not rumble_on or autoplay):
		return
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var dev: int = _pad if pads.has(_pad) else pads[0]
	Input.start_joy_vibration(dev, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), sec)
	last_rumble = Vector3(weak, strong, sec)


var last_rumble := Vector3.ZERO     # for the input test
var _felt_land := false


func _rumble_later(delay: float, weak: float, strong: float, sec: float) -> void:
	get_tree().create_timer(delay).timeout.connect(func() -> void: _rumble(weak, strong, sec))


func _rumble_strike() -> void:
	if club == Clubs.PUTTER:
		_rumble(0.18 + 0.15 * locked_power, 0.0, 0.05)
	elif _in_zone():
		_rumble(0.35, 0.35 + 0.6 * locked_power, 0.11)
	else:
		var off := clampf(absf(accuracy) / 0.25, 0.0, 1.0)
		_rumble(0.4 + 0.45 * off, 0.15 + 0.25 * locked_power, 0.16 + 0.18 * off)


func _in_zone() -> bool:
	return absf(accuracy) <= Hud.SwingMeter.ZONE * SWING_ZONE[swing_level]


## Round 31: the yardage book (hold V while aiming). Worked out once each
## time it opens: every club except the putter at full power, from this
## ball with this lie, slope and wind, along the current aim.
var _book_open := false


func _update_book() -> void:
	var want := state == S.AIM and club != Clubs.PUTTER and Input.is_action_pressed("yardages") and not help_open and not scorecard_open
	if want == _book_open:
		return
	_book_open = want
	if not want:
		hud.show_book(false)
		return
	var rows: Array = []
	var pin_yd := _dist_to_pin() * ShotMaker.YD
	for i in Clubs.count():
		var c := Clubs.get_club(i)
		if c["kind"] == "putter" or not ShotMaker.shot_type_ok(shot_type, i):
			continue
		var land := _carry_with_wind(i, 1.0, aim_dir, shot_type)
		var carry := Vector2(land.x - ball_pos.x, land.z - ball_pos.z).length() * ShotMaker.YD
		rows.append([c["name"], roundi(carry), roundi(carry - pin_yd), i == club])
	var sub := "%d yds to the pin  ·  full swing, this lie and wind" % roundi(pin_yd)
	if shot_type != 0:
		sub = "%d yds to the pin  ·  full %s, this lie and wind" % [roundi(pin_yd), String(ShotMaker.SHOT_TYPE_NAMES[shot_type]).to_lower()]
	hud.show_book(true, rows, sub)


## Round 28: gimmes (free play only). A putt inside 2 feet can be tapped
## in with G for one stroke, as friends do. It counts as a holed putt.
const GIMME_M := 0.61


## Round 39: unplayable lie. U (or the pause menu) while lining up a shot
## takes a one-stroke penalty and drops the ball within two club lengths,
## no nearer the hole, on the best open spot: clear of trees and water,
## level ground, and the kindest grass in reach (a ball in a bunker stays
## in the bunker). Handy under a tree, in a bush or on a pond bank. Not on
## the tee or the green.
const UNPLAYABLE_R := 2.3


func _can_unplayable() -> bool:
	return state == S.AIM and not autoplay and lie != HoleLayout.Surf.GREEN and lie != HoleLayout.Surf.TEE and strokes > 0


func _unplayable_spot() -> Vector3:
	var from := Vector2(ball_pos.x, ball_pos.z)
	var d0 := _dist_to_pin()
	var in_sand := lie == HoleLayout.Surf.SAND
	var rank := {HoleLayout.Surf.FAIRWAY: 0.0, HoleLayout.Surf.COLLECTION: 0.0, HoleLayout.Surf.FRINGE: 0.2,
		HoleLayout.Surf.FIRST_CUT: 0.4, HoleLayout.Surf.ROUGH: 1.0, HoleLayout.Surf.WASTE: 1.6, HoleLayout.Surf.SAND: 3.0}
	var best := Vector3.INF
	var best_score := INF
	for ring in [0.8, 1.3, 1.8, UNPLAYABLE_R]:
		for k in 20:
			var q: Vector2 = from + Vector2.from_angle(TAU * k / 20.0) * float(ring)
			if (q - layout.pin).length() < d0 - 0.01:
				continue
			var h := world.terrain.height(q.x, q.y)
			var s := layout.surface_at(q, h)
			if s == HoleLayout.Surf.WATER or s == HoleLayout.Surf.OOB or s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.TEE:
				continue
			if in_sand != (s == HoleLayout.Surf.SAND):
				continue
			if layout.pond_sdf(q) < 1.2 or (layout.has_sea and layout.sea_sdf(q) > -3.0):
				continue
			if world.terrain.normal(q.x, q.y).y < 0.9:
				continue
			var sc: float = _drop_score(q, s, rank) + float(ring) * 0.05
			if sc < best_score:
				best_score = sc
				best = Vector3(q.x, h + BallPhysics.RADIUS, q.y)
	return best


## Lower is better: the grass, room for the golfer and a swing, and an open
## line toward the hole.
func _drop_score(q: Vector2, s: int, rank: Dictionary) -> float:
	var h := world.terrain.height(q.x, q.y)
	var sc: float = rank.get(s, 1.0)
	for y in [0.3, 1.0, 1.8, 2.6]:
		if not world.tree_hit(Vector3(q.x, h + float(y), q.y)).is_empty():
			sc += 2.0
	var to_pin := (layout.pin - q).normalized()
	var stance := q - to_pin.orthogonal() * 0.75
	for y in [0.5, 1.6]:
		if not world.tree_hit(Vector3(stance.x, world.terrain.height(stance.x, stance.y) + float(y), stance.y)).is_empty():
			sc += 1.5
	if layout.pond_sdf(stance) < 0.4:
		sc += 2.0
	# Room for the backswing behind the ball.
	for b in [0.5, 1.0]:
		var bp: Vector2 = q - to_pin * float(b)
		var bh := world.terrain.height(bp.x, bp.y)
		for y in [0.6, 1.3]:
			if not world.tree_hit(Vector3(bp.x, bh + float(y), bp.y)).is_empty():
				sc += 1.0
	for t in [2.0, 4.0, 6.0, 9.0]:
		var p: Vector2 = q + to_pin * float(t)
		if not world.tree_hit(Vector3(p.x, world.terrain.height(p.x, p.y) + 1.0 + float(t) * 0.25, p.y)).is_empty():
			sc += 0.5
	return sc


func _take_unplayable() -> void:
	if not _can_unplayable():
		if state == S.AIM and not autoplay:
			hud.hint("Unplayable is for a lie off the tee and off the green")
		return
	var spot := _unplayable_spot()
	if spot == Vector3.INF:
		hud.hint("No spot to drop within two club lengths. Play it as it lies.")
		return
	var from := ball_pos
	strokes += 1
	if not round_stats.shots.is_empty() and int(round_stats.shots[-1]["hole"]) == hole_k:
		round_stats.shots[-1]["pen"] = int(round_stats.shots[-1]["pen"]) + 1
	var moved := Vector2(spot.x - from.x, spot.z - from.z).length()
	_hole_shots.append({"n": strokes, "club": "Unplayable", "club_short": "--",
		"track": PackedVector2Array([Vector2(from.x, from.z), Vector2(spot.x, spot.z)]),
		"dist": "%d ft" % maxi(1, roundi(moved * 3.281)), "res": "One-stroke drop", "pen": 1, "hole": hole_k})
	_mull = {}
	_replay = {}
	_set_state(S.RESULT)
	result_wait = 1e9
	hud.dip_to(1.0, 0.18)
	await get_tree().create_timer(0.2).timeout
	ball_pos = spot
	ball.plugged = false
	_new_shot()
	flight_track = PackedVector2Array([Vector2(ball_pos.x, ball_pos.z)])
	hud.minimap.flight = flight_track
	hud.minimap.ball = Vector2(ball_pos.x, ball_pos.z)
	hud.minimap.queue_redraw()
	_update_score_label()
	_enter_aim()
	cam.snap()
	hud.dip_to(0.0, 0.3)
	hud.toast("Unplayable lie", "One-stroke penalty. Dropped %d ft away, no nearer the hole." % maxi(1, roundi(moved * 3.281)), Hud.BAD, 2.6)
	sfx.play("land_grass", -16)


func _can_gimme() -> bool:
	return champ == null and state == S.AIM and lie == HoleLayout.Surf.GREEN and _dist_to_pin() <= GIMME_M


func _take_gimme() -> void:
	var d := _dist_to_pin()
	var pin3 := _v3(layout.pin)
	strokes += 1
	# Round 97: the gimme is the hole's last stroke, at its own length: the
	# hole is not finished as if the long putt before it had dropped (no
	# long-putt achievement or career long putt, cap or highlight for it).
	shot_dist0 = d
	shot_from = ball_pos
	round_stats.shot_start(hole_k, layout.par, strokes, d, lie, false)
	round_stats.shot_end(0.0, HoleLayout.Surf.GREEN, d, 0, true)
	_hole_shots.append({"n": strokes, "club": "Gimme", "club_short": "PT",
		"track": PackedVector2Array([Vector2(ball_pos.x, ball_pos.z), layout.pin]),
		"dist": "%d ft" % maxi(1, roundi(d * 3.281)), "res": "Tapped in", "pen": 0, "hole": hole_k})
	_mull = {}
	_replay = {}
	sfx.play("cup", -8)
	vis.hide_aim()
	world.set_grid(false, Vector2.ZERO)
	cam.shot_start = ball_pos
	ball_pos = pin3 + Vector3(0, -0.07, 0)
	hud.hint("")
	_hole_finished(false)


## Round 27: the shots of the hole being played, for the shot tracker
## that shows when the hole is finished.
var _hole_shots: Array = []


func _track_shot() -> void:
	var tr := flight_track.duplicate()
	var end := Vector2(ball.pos.x, ball.pos.z)
	if tr.is_empty() or tr[-1].distance_to(end) > 0.3:
		tr.append(end)
	var c := Clubs.get_club(club)
	var moved := Vector2(ball.pos.x - shot_from.x, ball.pos.z - shot_from.z).length()
	var dist := "%d yds" % roundi(moved * ShotMaker.YD)
	if club == Clubs.PUTTER or moved < 25.0:
		dist = "%d ft" % roundi(moved * 3.281)
	var res := ""
	var pen := 0
	match ball.state:
		BallPhysics.State.HOLED:
			res = "Holed"
		BallPhysics.State.WATER:
			res = "Water"
			pen = 1
		BallPhysics.State.OOB:
			res = "Out of bounds"
			pen = 1
		_:
			res = HoleLayout.SURF_NAMES[ball.surface_at(ball.pos)]
			var d := Vector2(ball.pos.x - layout.pin.x, ball.pos.z - layout.pin.y).length()
			if d < 30.0 and club != Clubs.PUTTER:
				res += ", %d ft" % roundi(d * 3.281)
	_hole_shots.append({"n": strokes, "club": String(c["name"]), "club_short": String(c["short"]), "track": tr,
		"dist": dist, "res": res, "pen": pen, "hole": hole_k})


## Round 26: replay the last shot. R (or B) while lining up the next shot,
## or after holing out, plays it back from broadcast-style cameras with its
## sounds and tracer: behind the player down the line, then a cut to a
## camera beyond where it finished, looking back as it comes in. Hold Space
## to speed it up; R again skips. A holed shot slows down at the cup.
## Nothing about the round changes.
var _rec := {}
var _rec_p := PackedVector3Array()
var _rec_ts := PackedFloat32Array()
var _rec_fly := PackedByteArray()
var _rec_t := 0.0
var _replay := {}
var _rp_t := -1.0         # replay clock; below 0 while dipping in or out
var _rp_i := 0
var _rp_snd := 0
var _rp_fx := 0
var _rp_cams := 1
var _rp_cut_t := 0.0
var _rp_pos := Vector3.ZERO
var _rp_back := S.AIM
var _rp_golfer := true
var _rp_chase := Vector3.FORWARD
var _rp_shot_start := Vector3.ZERO
const RP_HOLD := 0.9      # seconds to hold on the ball once it stops
const RP_SLOW := 1.3      # a holed shot plays its last seconds at half speed


func _replay_ready() -> bool:
	if _replay.is_empty() or int(_replay["hole"]) != hole_k:
		return false
	return (_replay["p"] as PackedVector3Array).size() >= 2 and (state == S.AIM or state == S.HOLE_DONE)


var _replays_started := 0      # round 97: replays begun so far


func _start_replay() -> void:
	_replays_started += 1
	golfer.finish_walk()
	_rp_back = state
	_rp_t = -1.0
	_set_state(S.REPLAY)
	if _rp_back == S.HOLE_DONE:
		_open_scorecard(false)
		hud.intro_card.dismiss()
	_rp_golfer = golfer.visible
	_rp_cam_mode = cam.mode
	_rp_chase = cam.chase_dir
	_rp_shot_start = cam.shot_start
	sfx.set_roll(0.0)
	hud.clear_toast()       # round 89: no result line left over the replay
	hud.hide_shot_stats()
	hud.dip_to(1.0, 0.18)
	await get_tree().create_timer(0.2).timeout
	if state != S.REPLAY:
		return
	var pts: PackedVector3Array = _replay["p"]
	var ts: PackedFloat32Array = _replay["t"]
	var fly: PackedByteArray = _replay["fly"]
	var from: Vector3 = _replay["from"]
	var to := pts[-1]
	# Near the hole the second camera looks past the cup, wherever the
	# ball stopped, so a putt or chip is seen running at the hole.
	var pin3 := _v3(layout.pin)
	if Vector2(to.x - pin3.x, to.z - pin3.z).length() < 5.0:
		to = pin3
	var span := Vector2(to.x - from.x, to.z - from.z).length()
	# The first camera (down the line) only for a shot that really flies.
	var flies := 0
	for f in fly:
		flies += int(f)
	var short: bool = bool(_replay["putt"]) or span < 40.0 or flies < 8
	golfer.visible = false
	vis.hide_aim()
	world.set_grid(false, Vector2.ZERO)
	vis.clear_tracer()
	hud.set_focus(Hud.Focus.FLIGHT, 0.0, true)
	hud.hide_shot_stats()
	_caddy_token += 1
	_show_caddy("")
	hud.show_replay(true, _rp_caption if _rp_auto else "")
	hud.hint("Space~A|Skip" if _rp_auto else "Hold Space~Hold A|Speed up   ·   R~B|Skip")
	# Round 89: the trace card runs again with the replay.
	if not bool(_replay["putt"]):
		hud.flight_trace.begin(String(_replay.get("tag", "REPLAY")), float(_replay.get("speed", 0.0)), from)
	else:
		hud.flight_trace.hide_now()
	_rp_cams = cam.start_replay(from, to, pts[-1], _replay["dir"], short)
	cam.water_y = float(_replay["water_y"])
	# Cut to the second camera once the ball has come down past the
	# middle of its flight (or after it lands, if that is sooner).
	_rp_cut_t = ts[-1]
	if _rp_cams > 1:
		var carry_i := fly.find(0)
		if carry_i < 0:
			carry_i = pts.size() - 1
		var carry := Vector2(pts[carry_i].x - from.x, pts[carry_i].z - from.z).length()
		_rp_cut_t = ts[carry_i]
		for i in range(carry_i):
			if Vector2(pts[i].x - from.x, pts[i].z - from.z).length() >= carry * 0.58:
				_rp_cut_t = maxf(ts[i], 1.1)
				break
	_rp_i = 0
	_rp_snd = 0
	_rp_fx = 0
	_rp_pos = pts[0]
	cam.ball = _rp_pos
	cam.ball_vel = Vector3.ZERO
	cam.snap()
	hud.dip_to(0.0, 0.3)
	_rp_t = 0.0


func _replay_update(dt: float) -> void:
	if _rp_t < 0.0:
		return
	var pts: PackedVector3Array = _replay["p"]
	var ts: PackedFloat32Array = _replay["t"]
	var fly: PackedByteArray = _replay["fly"]
	var end_t := ts[-1]
	if _replay_pressed() and _rp_t > 0.3:
		_end_replay()
		return
	if _rp_auto and _rp_t > 0.3 and _take_press() >= 0:
		_end_replay()      # a highlight: a tap skips it
		return
	var speed := 1.0
	if bool(_replay["holed"]) and _rp_t > end_t - RP_SLOW:
		speed = 0.5
	if Input.is_action_pressed("swing") and _rp_t > 0.3 and not _rp_auto:
		speed = 3.0
	_rp_t += dt * speed
	_rp_dt = dt * speed
	if _rp_cams > 1 and cam._rp_cam == 0 and _rp_t >= _rp_cut_t:
		cam.replay_cut(1)
	while _rp_i < pts.size() - 2 and ts[_rp_i + 1] <= _rp_t:
		_rp_i += 1
	var a := ts[_rp_i]
	var b := ts[_rp_i + 1] if _rp_i + 1 < ts.size() else a
	var u := clampf((_rp_t - a) / maxf(b - a, 1e-4), 0.0, 1.0) if b > a else 1.0
	var nxt := pts[mini(_rp_i + 1, pts.size() - 1)]
	var p := pts[_rp_i].lerp(nxt, u)
	cam.ball_vel = (nxt - pts[_rp_i]) / maxf(b - a, 1e-4)
	_rp_pos = p
	cam.ball = p
	hud.flight_trace.follow(p, fly[_rp_i] == 1 and _rp_t < end_t, _rp_dt)
	if _rp_t >= end_t:
		hud.flight_trace.finish()
	if fly[_rp_i] == 1:
		vis.add_tracer_point(p)
	var snd: Array = _replay["snd"]
	while _rp_snd < snd.size() and float(snd[_rp_snd][0]) <= _rp_t:
		var e: Array = snd[_rp_snd]
		sfx.play(e[1], e[2], e[3])
		_rp_snd += 1
	# Round 85: the divot, the sand, the splash again (the marks are already down).
	var rfx: Array = _replay.get("fx", [])
	while _rp_fx < rfx.size() and float(rfx[_rp_fx][0]) <= _rp_t:
		_replay_fx(rfx[_rp_fx][1])
		_rp_fx += 1
	if _rp_t >= end_t + RP_HOLD:
		_end_replay()


func _replay_fx(e: Array) -> void:
	if fx == null:
		return
	match String(e[0]):
		"impact":
			fx.impact(e[1], e[2], e[3], e[4], e[5], e[6], false)
		"land":
			fx.land(e[1], e[2], e[3], e[4], e[5], e[6], false)
		"splash":
			fx.splash(e[1], (e[1] as Vector3).y, e[2])


func _end_replay() -> void:
	_rp_t = -1.0
	_rp_auto = false
	hud.dip_to(1.0, 0.2)
	await get_tree().create_timer(0.22).timeout
	if state != S.REPLAY:
		return
	hud.show_replay(false)
	hud.flight_trace.hide_now()
	_rp_caption = ""
	vis.clear_tracer()
	vis.tracer_alpha = 0.0
	golfer.visible = _rp_golfer
	cam.water_y = -1e6
	cam.chase_dir = _rp_chase
	cam.shot_start = _rp_shot_start
	if _rp_back == S.HOLE_DONE:
		_set_state(S.HOLE_DONE)
		cam.react_at = Vector3.INF
		cam.mode = CameraRig.Mode.HOLED
		cam.ball = ball_pos
		cam.snap()
		hud.hint("Space~A|Continue   ·   R~B|Watch again")
		# The shot tracker comes back, then the scorecard as usual.
		_show_tracker(_hole_picked)
		_scorecard_later()
	elif _rp_back == S.RESULT:
		# Round 89: a big-shot highlight: back on the ball where it lies,
		# then on to the next shot the usual way.
		_set_state(S.RESULT)
		result_wait = HL_BACK
		cam.mode = _rp_cam_mode
		cam.ball = ball_pos
		cam.ball_vel = Vector3.ZERO
		cam.snap()
		hud.hint("")
	else:
		landing_view = false
		world.set_grid(lie == HoleLayout.Surf.GREEN or club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(_dist_to_pin() + 4.0, 8.0))
		_enter_aim()
		cam.snap()
		hud.set_focus(Hud.Focus.FULL, 0.0, true)
		if champ or caddie_tips:
			_caddy_later()
		# Round 81: a replay watched while the rival was about to give the
		# putt no longer loses it.
		if match_level >= 0 and not match_over and not _conceding and lie == HoleLayout.Surf.GREEN and _dist_to_pin() <= CONCEDE_M:
			_concede_later()
	_block_input(0.3)
	hud.dip_to(0.0, 0.35)


## Round 24: mulligans (free play only). Take the last shot again from
## the same spot, with the same club and aim; the stroke and any penalty
## come off. A round with a mulligan isn't saved to the records.
var _mull := {}
var mulligans := 0


func _can_mulligan() -> bool:
	return champ == null and match_level < 0 and not _mull.is_empty() and state == S.AIM and int(_mull["hole"]) == hole_k


func _take_mulligan() -> void:
	if not _can_mulligan():
		hud.hint("No mulligans in a championship" if champ else ("No mulligans in match play" if match_level >= 0 else "No shot to take again yet"))
		return
	var m := _mull
	_mull = {}
	_replay = {}      # round 26: that shot no longer counts, so nothing to replay
	if not _hole_shots.is_empty() and int(_hole_shots[-1]["hole"]) == hole_k:
		_hole_shots.pop_back()
	mulligans += 1
	_set_state(S.RESULT)        # nothing moves while the screen dips
	result_wait = 1e9
	hud.dip_to(1.0, 0.18)
	await get_tree().create_timer(0.2).timeout
	strokes = int(m["strokes"])
	round_stats.shots.resize(int(m["n_shots"]))
	round_stats._cur = {}
	ball_pos = m["pos"]
	ball.plugged = bool(m["plugged"])
	if rides and cart != null and not roam:
		_park_cart_by_ball()     # round 81: the cart had driven on to the ball taken back
	_new_shot()
	lie = m["lie"]
	lie_mod = m["lie_mod"]
	club = m["club"]
	putt_range = Clubs.best_putt_range(_dist_to_pin())
	aim_dir = m["aim"]
	spin_mode = m["spin"]
	shape_mode = m["shape"]
	shot_type = int(m.get("stype", 0))
	_refresh_slope()
	_place_golfer()
	_update_club_hud()
	vis.clear_tracer()
	flight_track = PackedVector2Array([Vector2(ball_pos.x, ball_pos.z)])
	hud.minimap.flight = flight_track
	hud.minimap.ball = Vector2(ball_pos.x, ball_pos.z)
	hud.minimap.queue_redraw()
	_update_score_label()
	_enter_aim()
	cam.snap()
	hud.dip_to(0.0, 0.3)
	hud.toast("Mulligan", "Take that one again. The stroke comes off.", Hud.DIM, 2.0)


## Round 43: Practice mode (start menu). Hit as many balls as you like
## from one spot on any hole of the course: the tee, 150, 100 or 50
## yards out along the fairway, a chip from just off the green, or a
## 20-foot putt. Every ball comes back to the same spot with the club you
## last used; nothing is counted or saved. Keys 1 to 6 pick the spot and N
## the next hole (both also in the pause menu).
const PRAC_SPOTS := ["Tee", "150 yards", "100 yards", "50 yards", "Chip", "Putt"]
## Round 112: the short game practice offers the spots from 100 yards in
## (keys 1 to 4); the long game moved to the driving range. The tee spot
## is still what the challenges play from.
const SHORT_SPOTS := [2, 3, 4, 5]

## Round 53: Challenges (start menu). Five balls from one tee: Closest to
## the pin on the course's par 3 nearest 160 yards (a ball has to finish on
## the green or the fringe to count), or Long drive on its longest par 5
## (only drives that finish in the fairway or the first cut count). The best on each course
## is saved. It plays like practice: one spot, the ball comes back.
const CHALLENGES := ["Closest to the pin", "Long drive"]
const CH_BALLS := 5
var challenge := -1
var _ch_results: Array = []      # per ball: inches or yards, or -1 for no score


static func challenge_hole(c: Dictionary, kind: int) -> int:
	var best := -1
	var bv := 1e9
	var hs: Array = c["holes"]
	for i in hs.size():
		var p := int(hs[i]["p"])
		var y := int(hs[i]["y"])
		var v := 1e9
		if kind == 0 and p == 3:
			v = absf(y - 160)
		elif kind == 1 and p == 5:
			v = -y
		if v < bv:
			bv = v
			best = i
	return maxi(best, 0)


func _challenge_ball(v: int, why: String) -> void:
	_ch_results.append(v)
	var n := _ch_results.size()
	var head := ("Ball %d of %d:  " % [n, CH_BALLS]) + (Records.challenge_text(challenge, v) if v >= 0 else "no score")
	var best := _challenge_best_now()
	var sub := why if v < 0 else ""
	if best >= 0:
		sub = (sub + "   ·   " if sub != "" else "") + "Best so far " + Records.challenge_text(challenge, best)
	var good := v >= 0 and v == best
	hud.toast(head, sub, Hud.GOOD if good else (Hud.TEXT if v >= 0 else Hud.BAD), 2.4)
	if good and n > 1:
		sfx.play("clap_small", -12)
	_update_score_label()
	if n >= CH_BALLS:
		_challenge_done()
	else:
		_practice_next()


func _challenge_best_now() -> int:
	var best := -1
	for v in _ch_results:
		if v < 0:
			continue
		if best < 0 or (challenge == 0 and v < best) or (challenge == 1 and v > best):
			best = v
	return best


func _challenge_done() -> void:
	_set_state(S.ROUND_DONE)
	hud.hint("")
	var best := _challenge_best_now()
	var lines: Array = []
	var parts: Array = []
	for v in _ch_results:
		parts.append(Records.challenge_text(challenge, v) if v >= 0 else "missed")
	lines.append(("Your best: " + Records.challenge_text(challenge, best)) if best >= 0 else "No ball counted this time")
	lines.append("Balls:  " + "  ·  ".join(parts))
	var counts := not autoplay and swing_level != 0 and wind_level != 0
	if counts and best >= 0:
		if challenge == 0 and best <= 120:
			_achieve("dart")
		elif challenge == 1 and best >= 300:
			_achieve("big_hitter")
	var was := Records.challenge_best(challenge, course_i)
	if best >= 0 and counts:
		var better := was < 0 or (challenge == 0 and best < was) or (challenge == 1 and best > was)
		if better:
			Records.set_challenge_best(challenge, course_i, best)
			lines.append(("New best on %s!" % course["name"]) + ("" if was < 0 else "  (was %s)" % Records.challenge_text(challenge, was)))
			sfx.play("perfect", -8)
		elif was >= 0:
			lines.append("Your best on %s: %s" % [course["name"], Records.challenge_text(challenge, was)])
	elif best >= 0 and not counts and not autoplay:
		lines.append("Easy swing or calm wind, so not saved as a best")
	hud.show_end(true, {"title": "%s  ·  %s, hole %d" % [CHALLENGES[challenge], course["name"], holes[0] + 1], "challenge_lines": lines, "holes": []})
	cam.mode = CameraRig.Mode.ORBIT
	cam.orbit_center = _v3(layout.pin) if challenge == 0 else ball_pos
	cam.orbit_r = 45.0
	cam.orbit_h = 16.0
var practice := false
var _prac_k := 0
var _prac_spot := Vector3.ZERO
var _prac_club := -1
var _prac_type := 0


func _prac_pos(k: int) -> Vector3:
	var t2: Vector2 = _tee_spot()["pos"] if tee_level > 0 else layout.tee_pos
	var p := t2
	var total: float = layout.route_cum[layout.route_cum.size() - 1]
	match k:
		1, 2, 3:
			# The point on the route that far from the pin in a straight line.
			var back_m: float = [0.0, 150.0, 100.0, 50.0][k] / ShotMaker.YD
			var s_at := 0.0
			var lo := 0.0
			var hi := total
			if _route_at(0.0).distance_to(layout.pin) > back_m:
				for i in 24:
					var mid := (lo + hi) * 0.5
					if _route_at(mid).distance_to(layout.pin) > back_m:
						lo = mid
					else:
						hi = mid
				s_at = lo
			p = _route_at(s_at)
			# Slide back along the route out of water or sand.
			for i in 40:
				var sf := layout.surface_at(p, world.terrain.height(p.x, p.y))
				if sf != HoleLayout.Surf.WATER and sf != HoleLayout.Surf.OOB and sf != HoleLayout.Surf.SAND:
					break
				s_at -= 3.0
				p = _route_at(maxf(s_at, 0.0))
		4:
			# Just off the green, on the way in.
			var s_at := total
			p = layout.pin
			for i in 80:
				s_at -= 1.0
				p = _route_at(maxf(s_at, 0.0))
				if layout.green_sdf(p) > 2.5:
					break
			for i in 20:
				var sf := layout.surface_at(p, world.terrain.height(p.x, p.y))
				if sf != HoleLayout.Surf.WATER and sf != HoleLayout.Surf.SAND:
					break
				s_at -= 1.5
				p = _route_at(maxf(s_at, 0.0))
		5:
			var back := (_route_at(total - 12.0) - layout.pin).normalized()
			p = layout.pin + back * 6.1
			for i in 8:
				if layout.green_sdf(p) < -0.4:
					break
				p = layout.pin + back * (6.1 - 0.6 * (i + 1))
	return Vector3(p.x, world.terrain.height(p.x, p.y) + BallPhysics.RADIUS, p.y)


func _route_at(s: float) -> Vector2:
	var r := layout.route
	var c := layout.route_cum
	for i in r.size() - 1:
		if s <= c[i + 1]:
			var seg := c[i + 1] - c[i]
			return r[i].lerp(r[i + 1], (s - c[i]) / maxf(seg, 0.001))
	return r[r.size() - 1]


## The ball comes back to the practice spot for the next one.
func _practice_next() -> void:
	_prac_club = club
	_prac_type = shot_type
	strokes = 0
	ball.plugged = false
	_mull = {}
	_hole_shots.clear()
	# Round 119: on the range the ball stays where it finished (with a ring
	# round it) through the result beat, so you watch it land, roll out and
	# stop; the next ball appears at the tee after that (a tap skips).
	if driving_range and pending_result == "stopped":
		_range_rest = ball_pos
		vis.ring.global_position = ball_pos + Vector3.UP * (0.005 + range_node.ground_lift(Vector2(ball_pos.x, ball_pos.z)) if range_node else 0.005)
		vis.ring.scale = Vector3.ONE * 2.2
		vis.ring.visible = true
	ball_pos = _prac_spot
	_set_state(S.RESULT)
	result_wait = (3.0 if driving_range else 1.8) if not autoplay else 0.4


func _practice_restore() -> void:
	if _prac_club >= 0 and Clubs.allowed(lie, _prac_club) and (lie == HoleLayout.Surf.GREEN) == (_prac_club == Clubs.PUTTER):
		club = _prac_club
		if ShotMaker.shot_type_ok(_prac_type, club):
			shot_type = _prac_type
		_default_aim()
		_refresh_slope()
		_place_golfer()
		preview_dirty = true
		pin_power = -1.0
		_update_club_hud()
		_update_hint()


func _practice_go(k: int) -> void:
	if not practice or state != S.AIM:
		return
	_prac_k = k
	_prac_spot = _prac_pos(k)
	_prac_club = -1
	ball_pos = _prac_spot
	_new_shot()
	_enter_aim()
	cam.snap()
	hud.toast("Practice: " + PRAC_SPOTS[k], "%d yds to the pin" % roundi(_dist_to_pin() * ShotMaker.YD) if k < 5 else "%d ft to the pin" % roundi(_dist_to_pin() * 3.281), Hud.TEXT, 1.8)


# ---------------------------------------------------------------------------
# Round 112: the driving range
# ---------------------------------------------------------------------------
## The range plays like practice from one spot on the tee line (practice is
## on too): every ball comes back with the club you used, nothing is
## scored. N (the left stick click, or Next target in the pause menu)
## steps through the targets, aims at the new one and picks the club for
## it. After each ball a small read-out gives carry, total, ball speed,
## launch, peak height, curve and where it finished off the line.
var driving_range := false
var range_node: DrivingRange = null
var _range_t := 2                # target index (150 yards to start)
var _range_balls := 0
var _range_best := {}            # club -> longest carry this session (yards)
var _shot_launch := 0.0          # launch angle of the last shot (degrees)
var _shot_dir := Vector2.ZERO    # its start direction
var _range_rest := Vector3.INF   # round 119: where the last ball stopped (drawn there until the next ball)


func _range_hole_card() -> void:
	if range_node == null:
		return
	var t: Dictionary = range_node.targets[_range_t]
	hud.hole_tag.text = "TARGET"
	hud.hole_title.text = str(t["yards"])
	hud.hole_sub.text = "DRIVING RANGE  ·  %s" % String(course["name"]).to_upper()


func _range_score() -> void:
	hud.shot_label.text = "BALL %d" % (_range_balls + 1)
	var best := int(_range_best.get(club, 0))
	hud.score_label.text = "BEST %s %d YDS" % [Clubs.get_club(club)["short"], best] if best > 0 else ""


func _range_next_target() -> void:
	if range_node == null or state != S.AIM:
		return
	_range_t = (_range_t + 1) % range_node.targets.size()
	layout.pin = range_node.targets[_range_t]["pos"]
	_prac_club = -1
	_new_shot()           # aims at the new target with the club for it
	_enter_aim()
	cam.snap()
	_range_hole_card()
	_update_score_label()
	hud.toast("Target: %d yards" % int(range_node.targets[_range_t]["yards"]), Clubs.get_club(club)["name"], Hud.TEXT, 1.6)


## The ball has stopped on the range: the read-out, and a word when it
## finished on or near the target green.
func _range_result(carry: float, total: float, to_flag: float) -> void:
	_range_balls += 1
	var carry_y := roundi(carry * ShotMaker.YD)
	var was := int(_range_best.get(club, 0))
	if club != Clubs.PUTTER and carry_y > was:
		_range_best[club] = carry_y
	var right := HoleLayout.right_of(aim_dir)
	var land := Vector2(ball.carry_point.x - shot_from.x, ball.carry_point.z - shot_from.z)
	var end := Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z)
	# Curve: how far the ball bent away from the line it started on (at the
	# landing spot); side: where it finished against the aim line.
	var curve := land.dot(HoleLayout.right_of(_shot_dir)) * ShotMaker.YD if _shot_dir != Vector2.ZERO else 0.0
	var off := end.dot(right) * ShotMaker.YD
	var items: Array = [["CARRY", "%d" % carry_y], ["TOTAL", "%d" % roundi(total * ShotMaker.YD)],
		["SPEED", "%d MPH" % roundi(shot_speed * 2.237)], ["LAUNCH", "%.1f°" % _shot_launch],
		["PEAK", "%d FT" % roundi(shot_apex * 3.281)],
		["CURVE", "STRAIGHT" if absf(curve) < 1.5 else "%d %s" % [roundi(absf(curve)), "R" if curve > 0.0 else "L"], Hud.DIM],
		["SIDE", "ON LINE" if absf(off) < 1.5 else "%d %s" % [roundi(absf(off)), "R" if off > 0.0 else "L"], Hud.DIM]]
	hud.flight_trace.hide_now()     # one card: the read-out has the same numbers and more
	hud.show_shot_stats(Clubs.get_club(club)["short"], items, 7.0)
	var t: Dictionary = range_node.targets[_range_t] if range_node else {}
	var r: float = float(t.get("r", 0.0))
	if r <= 0.0:
		r = maxf(layout.green_e[0].z, layout.green_e[0].w) * 0.8
	if to_flag < r:
		hud.toast("On the %d green" % int(t.get("yards", 0)), "%d ft from the flag" % roundi(to_flag * 3.281), Hud.GOOD, 2.2)
		sfx.play("clap_small", -16)
	elif carry_y > was and was > 0:
		hud.toast("Longest %s today" % String(Clubs.get_club(club)["name"]).to_lower(), "%d yards carry" % carry_y, Hud.TEXT, 2.0)
	if not autoplay and swing_level != 0 and club != Clubs.PUTTER and carry_y > Records.range_best():
		Records.set_range_best(carry_y)


func _after_result() -> void:
	if _range_rest != Vector3.INF:
		_range_rest = Vector3.INF
		vis.ring.visible = false
	var from_shot_view := cam.in_shot_view()
	var far := cam.global_position.distance_to(ball_pos) > 60.0
	var came := cam.chase_dir
	_new_shot()
	if practice:
		_practice_restore()
	_enter_aim()
	if _dipping and (far or not from_shot_view):
		# A drop or re-tee far away: the screen is dark, so cut and fade in.
		_dipping = false
		golfer.finish_walk()
		cam.snap()
		hud.dip_to(0.0, DIP_IN)
	else:
		if from_shot_view:
			# Round 115: from the landing or green-side camera, which looks
			# back up the line: through dark to just behind the ball, the
			# way the chase used to finish, then the usual glide in while
			# he walks up (never a half-circle swing round him).
			cam.place_behind(ball_pos, came)
			if not _dipping:
				hud.dip.visible = true
				hud.dip.modulate.a = 1.0
			_dipping = false
			hud.dip_to(0.0, DIP_IN)
		# Round 13: ease round to the spot behind the golfer on one steady
		# side, while he fades in at the ball, instead of a dip and a cut.
		var dur := cam.glide_to_aim()
		var blk := maxf(0.2, dur - 0.25)
		# Round 71: he walks up to the ball and settles in as the camera
		# arrives (the walk may have begun as the ball stopped).
		if golfer.walking():
			golfer.walk_deadline(dur - 0.3)
			blk = maxf(blk, golfer.walk_time_left() + 0.05)
		elif _walked_to.distance_to(ball_pos) < 0.05:
			pass   # he already walked up (and Space skipped the rest)
		elif _start_walk(dur - 0.3):
			blk = maxf(blk, golfer.walk_time_left() + 0.05)
		else:
			golfer.fade_in(dur * 0.45, dur * 0.1)
		_block_input(blk)
	if match_level >= 0 and not match_over and lie == HoleLayout.Surf.GREEN and _dist_to_pin() <= CONCEDE_M:
		_concede_later()


## Round 61: in match play the rival gives you a putt inside 3 feet.
const CONCEDE_M := 0.92
var conceded := 0


var _conceding := false


func _concede_later() -> void:
	_conceding = true
	await _concede_wait()
	_conceding = false


func _concede_wait() -> void:
	var k := hole_k
	var s := strokes
	await get_tree().create_timer(0.7).timeout
	while paused:     # round 81: pausing just then no longer loses the putt
		await get_tree().process_frame
	if state != S.AIM or hole_k != k or strokes != s:
		return
	hud.toast("%s gives you the putt" % rival_name.split(" ")[0], "%d ft  ·  that's good" % maxi(1, roundi(_dist_to_pin() * 3.281)), Hud.TEXT, 2.0)
	_block_input(1.3)
	await get_tree().create_timer(1.2).timeout
	if state != S.AIM or hole_k != k or strokes != s:
		return
	while paused:
		await get_tree().process_frame
	conceded += 1
	_take_gimme()


## Round 11 dipped to dark and cut for any big move between shots; round 13
## glides instead (CameraRig.glide_to_aim) and keeps the cut for far drops.
func _next_shot_needs_cut() -> bool:
	# Round 13: only a drop or re-tee far from where the camera is gets a
	# dip and a cut; every other move into the stance is an eased glide.
	# Round 115: and from the landing or green-side camera, which looks back
	# up the line: a cut rather than a half-circle swing round the golfer.
	return cam.global_position.distance_to(ball_pos) > 60.0 or cam.in_shot_view()


## Where to drop after the ball went in the water: near where it last
## crossed dry ground, not closer to the hole if possible.
func _drop_point(last_dry: Vector3, prev: Vector3) -> Vector3:
	var p := Vector2(last_dry.x, last_dry.z)
	var back := (Vector2(prev.x, prev.z) - p)
	var dist := back.length()
	var dir := back.normalized() if dist > 0.1 else Vector2.ZERO
	var step := 0.0
	while step <= dist:
		var q := p + dir * step
		var h := world.terrain.height(q.x, q.y)
		var s := layout.surface_at(q, h)
		if s != HoleLayout.Surf.WATER and s != HoleLayout.Surf.OOB and layout.pond_sdf(q) > 2.5 and (not layout.has_sea or layout.sea_sdf(q) < -4.0):
			# Make sure the ground here is not steep (cliff faces).
			if world.terrain.normal(q.x, q.y).y > 0.85:
				return Vector3(q.x, h + BallPhysics.RADIUS, q.y)
		step += 1.0
	return prev


func _hole_finished(picked_up: bool) -> void:
	scores[hole_k] = strokes
	round_stats.hole_done(hole_k, layout.par, strokes)
	_set_state(S.HOLE_DONE)
	var match_line := _match_hole(picked_up) if match_level >= 0 else ""
	cam.react_at = Vector3.INF
	_react_cut_pending = false
	cam.mode = CameraRig.Mode.HOLED
	cam.ball = ball_pos
	var par := layout.par
	var diff := strokes - par
	if not picked_up:
		var names := {-3: "Albatross", -2: "Eagle", -1: "Birdie", 0: "Par", 1: "Bogey", 2: "Double bogey", 3: "Triple bogey"}
		var title: String = names.get(diff, "+%d" % diff)
		if strokes == 1:
			title = "Hole in one!"
		var col := Hud.GOOD if diff < 0 else (Hud.TEXT if diff == 0 else Hud.ACCENT)
		var sub := "%d strokes  ·  Total %s" % [strokes, Hud.to_par_text(_to_par())]
		if stableford:
			var pts := points_for(strokes, par)
			sub = "%d point%s  ·  %d in total" % [pts, "" if pts == 1 else "s", _points_total()]
		if (diff <= -1 or strokes == 1) and match_line == "":
			# Round 115: a birdie or better gets its own card as it drops.
			hud.show_stinger(title, sub, col)
		else:
			hud.toast(title, match_line if match_line != "" else sub, col, 3.6)
		var cele := holed_celebration(diff, club == Clubs.PUTTER, shot_dist0, strokes)
		# Round 113: not the same celebration every time.
		cele = celebration_variant(cele, diff, club == Clubs.PUTTER, shot_dist0, strokes, randf())
		golfer.celebrate(cele)
		if cele == "" and diff >= 1 and strokes < MAX_STROKES:
			# Round 113: a bogey stings: the head drops (a double or worse,
			# the hands go to the hips too).
			golfer.react("water" if diff >= 2 else "bad")
		_caddy_mood = _mood_after(diff, randf())
		# Round 90: from far off the camera is behind the ball and can't see
		# him, so cut to him for the celebration, as the broadcast does.
		if cele != "" and not autoplay and golfer.visible and golfer.phase == Golfer.Phase.FINISH \
				and Vector2(shot_from.x - ball_pos.x, shot_from.z - ball_pos.z).length() >= 6.0:
			_react_cut_pending = true
			_reaction_shot()
		if strokes == 1:
			_achieve("ace")
		elif diff <= -2:
			_achieve("eagle")
		elif diff == -1:
			_achieve("birdie")
		if strokes > 1 and lie != HoleLayout.Surf.GREEN and club != Clubs.PUTTER:
			_achieve("chip_in")
		if club == Clubs.PUTTER and lie == HoleLayout.Surf.GREEN and shot_dist0 * 3.281 >= 39.5:
			_achieve("long_putt")
		if club == Clubs.PUTTER and lie == HoleLayout.Surf.GREEN and shot_dist0 > 1.0:
			var pft := roundi(shot_dist0 * 3.281)
			var pwas := _check_long_putt(pft)
			if pwas > 0:
				_career_toast_later("Career long putt!", "%d ft holed, beating your %d" % [pft, pwas])
				if champ:
					_say(booth.line("record_putt", {"ft": pft}))
		if champ:
			# The crowd and caddy cheer (their scripts play the crowd sound).
			# Round 113: one reaction sized to the moment (it used to be a
			# roar for any holed ball with the score's reaction over it).
			_say(_booth_holed(diff))
			_react(holed_moment(diff, club == Clubs.PUTTER, shot_dist0, strokes))
		elif diff < 0:
			sfx.play("clap", -6)
		else:
			sfx.play("clap_small", -12)
		# (Round 117: not under a championship gallery, whose roar and
		# applause are sized to the moment since round 113; the extra clap
		# at -6 dB stacked on top of them.)
	if picked_up and match_line != "":
		hud.toast("Picked up", match_line, Hud.DIM, 3.6)
	_update_score_label()
	_show_tracker(picked_up)
	hud.hint("Space~A|Continue   ·   R~B|Replay" if _replay_ready() else "Space~A|Continue")
	if champ:
		_champ_after_hole()
	# Round 23: keep the round so far, ready to carry on from the next hole.
	if hole_k + 1 < holes.size() and not (champ and champ.in_playoff):
		_save_resume(hole_k + 1)
	if autoplay:
		return
	# Round 33: an ace, a chip-in, a long putt or an eagle plays its replay
	# straight away, like a broadcast highlight (Space or R skips it).
	if highlights >= 1 and not picked_up and _highlight_worthy(diff) and _replay_ready():
		var cap := holed_caption(strokes, diff, club == Clubs.PUTTER, shot_dist0)
		var seen := _replays_started
		# Round 90: after the reaction shot, if there is one.
		await get_tree().create_timer(HIGHLIGHT_DELAY + (REACT_HOLD if _react_cut_pending else 0.0)).timeout
		# Round 97: not again if R already played it meanwhile (the wait is
		# long enough for a short putt's replay since round 90).
		if state == S.HOLE_DONE and hole_done_k == hole_k and _replay_ready() and _replays_started == seen:
			_rp_auto = true
			_rp_caption = cap
			_start_replay()
			return
		if _replays_started != seen:
			return      # the end of that replay brings the scorecard on
	_scorecard_later()


## Round 27: the shot tracker first, then the scorecard in its place.
func _scorecard_later() -> void:
	var k := hole_k
	await get_tree().create_timer(TRACKER_TIME).timeout
	if state == S.HOLE_DONE and hole_done_k == k:
		hud.intro_card.dismiss()
		_open_scorecard(true)


## Round 90: the cut to the golfer's celebration after a ball holed from
## six metres or more: once the ball has dropped, the camera cuts to him from
## in front, toward the hole, and holds while he celebrates (a highlight
## replay waits for it).
const REACT_CUT := 1.0
const REACT_HOLD := 2.4
var _react_cut_pending := false


func _reaction_shot() -> void:
	var k := hole_k
	await get_tree().create_timer(REACT_CUT).timeout
	if state != S.HOLE_DONE or hole_done_k != k or cam.mode != CameraRig.Mode.HOLED or not golfer.visible:
		return
	var b := golfer.global_transform.basis
	var dir := b.z + b.x      # in front of him, toward the hole
	dir.y = 0.0
	cam.react_dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	cam.react_at = golfer.global_position
	cam.snap()


## Round 33: holes worth an automatic highlight replay.
const HIGHLIGHT_DELAY := 1.4
var _rp_auto := false


## Round 89: the Replays setting (Settings, saved): 0 off, 1 holed shots
## only (round 33's highlights), 2 big shots too: an approach stuffed close,
## a ball off the flagstick, a lip-out, a huge drive. R still replays any
## shot by hand whatever it is set to.
const HIGHLIGHT_NAMES := ["Off", "Holed shots", "Big shots"]
const HL_AFTER := 0.9      # seconds after the ball stops before a big shot replays
const HL_BACK := 0.9       # seconds on the ball after it, before the next shot
var highlights := 2
var _hl_pending := ""      # the caption of a big shot waiting to replay
var _rp_caption := ""
var _rp_cam_mode := CameraRig.Mode.LANDING
var _rp_dt := 0.0


static func load_highlights() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return 2
	return clampi(int(cfg.get_value("play", "highlights", 2)), 0, HIGHLIGHT_NAMES.size() - 1)


static func save_highlights(v: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "highlights", v)
	cfg.save(Championship.SETTINGS)


## Round 89: a shot that stayed out but is worth a replay, as a broadcast
## would show it: its caption, or "" for none. Distances in metres.
static func big_shot_caption(putt: bool, from_tee: bool, start_m: float, end_m: float, total_m: float, near_green: bool, pin_hit: bool, lipped: bool) -> String:
	if lipped and end_m < 1.2 and start_m * 3.281 >= (15.0 if putt else 25.0):
		return "LIPPED OUT FROM %d FT" % roundi(start_m * 3.281) if putt else "LIPPED OUT FROM %d YDS" % roundi(start_m * ShotMaker.YD)
	if putt:
		return ""
	if pin_hit and start_m >= 15.0:
		return "OFF THE FLAGSTICK FROM %d YDS" % roundi(start_m * ShotMaker.YD)
	if near_green and start_m >= 45.0 and end_m <= 2.0:
		return "%d FT FROM %d YDS" % [maxi(1, roundi(end_m * 3.281)), roundi(start_m * ShotMaker.YD)]
	if from_tee and total_m * ShotMaker.YD >= 310.0:
		return "%d YARD DRIVE" % roundi(total_m * ShotMaker.YD)
	return ""


## Round 89: the caption on a holed shot's highlight.
## Round 90: how the golfer celebrates a holed ball: "pump" for a birdie or
## better or a chip-in, "cap" (a touch of the cap to the gallery) for a long
## putt, "touch" (a quick one) for a putt of a few feet holed for par or
## bogey, nothing for a tap-in or a double bogey.
static func holed_celebration(diff: int, putt: bool, start_m: float, n: int) -> String:
	if diff <= -1 or (not putt and n > 1):
		return "pump"
	if putt and start_m >= 6.0:
		return "cap"
	if putt and diff <= 1 and start_m >= 1.5:
		return "touch"
	return ""


## Round 113: the celebration picked for the moment, with some variety
## (r is a random number 0..1): an ace or an eagle or better gets the fist
## thrust up high; a birdie putt from 20 feet or more is pointed in or
## pumped; a chip-in is now and then the big one; a long par putt is a cap
## touch or a wave to the gallery.
static func celebration_variant(base: String, diff: int, putt: bool, start_m: float, n: int, r: float) -> String:
	if base == "":
		return ""
	if n == 1 or diff <= -2:
		return "raise"
	if base == "pump":
		if putt and start_m >= 6.0:
			return "point" if r < 0.5 else ("raise" if r < 0.7 else "pump")
		if not putt:
			return "raise" if r < 0.35 else "pump"
		return "point" if r < 0.2 else "pump"
	if base == "cap":
		return "wave" if r < 0.5 else "cap"
	return base


## Round 113: how big the gallery's reaction to a holed ball is.
static func holed_moment(diff: int, putt: bool, start_m: float, n: int) -> String:
	if n == 1 or diff <= -2:
		return "eagle"
	if diff == -1:
		return "birdie_big" if not putt or start_m >= 6.0 else "birdie"
	if diff == 0:
		return "par_save" if not putt or start_m >= 3.0 else "par"
	return "bogey"


## Round 113: what the caddie says on the next tee after a hole (r is a
## random number 0..1), before his read of the shot. Nothing after most
## pars, or an ordinary bogey half the time.
const MOOD_BAD := ["Shake it off. Plenty of golf left.", "Forget that one. Fresh hole.",
	"Deep breath. Let's go get one back.", "That's behind us. Nice and smooth here."]
const MOOD_BOGEY := ["No harm done. Good swing here.", "Just one. We'll get it back."]
const MOOD_GOOD := ["Great stuff. Same again.", "Love it. Keep that rhythm going.", "That's the way. Stay patient."]
var _caddy_mood := ""


static func _mood_after(diff: int, r: float) -> String:
	if diff >= 2:
		return MOOD_BAD[int(r * MOOD_BAD.size()) % MOOD_BAD.size()]
	if diff == 1:
		return "" if r < 0.5 else MOOD_BOGEY[int((r - 0.5) * 2.0 * MOOD_BOGEY.size()) % MOOD_BOGEY.size()]
	if diff <= -1:
		return "" if r < 0.35 else MOOD_GOOD[int((r - 0.35) / 0.65 * MOOD_GOOD.size()) % MOOD_GOOD.size()]
	return ""


static func holed_caption(n: int, diff: int, putt: bool, start_m: float) -> String:
	if n == 1:
		return "HOLE IN ONE FROM %d YDS" % roundi(start_m * ShotMaker.YD)
	# Round 92: three under par (a holed second on a par 5) is an
	# albatross; it was captioned as an eagle.
	var for_what := " FOR ALBATROSS" if diff <= -3 else (" FOR EAGLE" if diff == -2 else (" FOR BIRDIE" if diff == -1 else (" FOR PAR" if diff == 0 else "")))
	if putt:
		return "%d FT PUTT%s" % [roundi(start_m * 3.281), for_what]
	return "HOLED FROM %d YDS%s" % [roundi(start_m * ShotMaker.YD), for_what]


## Round 89: plays the waiting big-shot highlight (from RESULT, the ball at rest).
func _start_highlight() -> void:
	var cap := _hl_pending
	_hl_pending = ""
	if _replay.is_empty() or int(_replay["hole"]) != hole_k or (_replay["p"] as PackedVector3Array).size() < 2:
		return
	_rp_auto = true
	_rp_caption = cap
	_start_replay()


## Round 89: the trace card's tag for the shot about to be hit.
func _trace_tag() -> String:
	if driving_range:
		return Clubs.get_club(club)["name"]     # round 112
	if practice:
		return "SHORT GAME" if challenge < 0 else "PRACTICE"
	if lie == HoleLayout.Surf.TEE:
		return "TEE SHOT"
	var n := strokes
	var suf := "TH"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["TH", "ST", "ND", "RD", "TH", "TH", "TH", "TH", "TH", "TH"][n % 10]
	return "%d%s SHOT" % [n, suf]


func _highlight_worthy(diff: int) -> bool:
	if strokes == 1 or diff <= -2:
		return true
	if club != Clubs.PUTTER and shot_dist0 > 3.0:
		return true      # holed from off the green
	return club == Clubs.PUTTER and shot_dist0 > 9.0     # about 30 feet or more


## Round 27: the shot tracker card for the hole just finished.
const TRACKER_TIME := 3.2      # seconds before the scorecard takes its place
const HOLE_DONE_WAIT := 7.0    # seconds before the next hole starts by itself
var hole_done_k := -1


var _hole_picked := false


func _show_tracker(picked_up: bool) -> void:
	hole_done_k = hole_k
	_hole_picked = picked_up
	var shots := _hole_shots.filter(func(x): return int(x["hole"]) == hole_k)
	if shots.is_empty():
		return
	var diff := strokes - layout.par
	var names := {-3: "ALBATROSS", -2: "EAGLE", -1: "BIRDIE", 0: "PAR", 1: "BOGEY", 2: "DOUBLE BOGEY", 3: "TRIPLE BOGEY"}
	var title: String = names.get(diff, "+%d" % diff)
	if strokes == 1 and not picked_up:
		title = "HOLE IN ONE"
	if picked_up:
		title = "PICKED UP"
	var col := Hud.GOOD if diff < 0 else (Hud.TEXT if diff == 0 else Hud.ACCENT)
	var line := "%s  ·  %d %s" % [title, strokes, "STROKE" if strokes == 1 else "STROKES"]
	hud.intro_card.present_tracker(layout, world.terrain, holes[hole_k] + 1, champ != null, shots, line, col)


func _next_hole() -> void:
	hud.stinger.hide_now()
	_open_scorecard(false)
	hud.intro_card.dismiss()
	if party_size > 1:
		if cur_player + 1 < players.size():
			_party_next_tee()
			return
		_party_switch(0)
	if hole_k + 1 >= holes.size() or (match_level >= 0 and match_over):
		if champ:
			_champ_round_done()
		else:
			_round_done()
		return
	hole_k += 1
	load_hole()


func _round_done() -> void:
	_set_state(S.ROUND_DONE)
	if save_progress:
		SavedRound.clear("champ" if champ else "play")
	hud.hint("")
	var data := _score_data()
	data["stats"] = round_stats.summary()
	data["records"] = _record_round(course_i)
	_round_achievements()
	if stableford:
		data["records"].push_front("Stableford: %d points" % _points_total())
	if party_size > 1:
		var pr := _party_results()
		data["records"].push_front(pr[1])
		data["records"].push_front(pr[0])
		hud.toast(pr[0], "", Hud.GOOD, 4.0)
	if match_level >= 0:
		data["records"].push_front(_match_result_text())
		hud.toast(_match_result_text(), "", Hud.GOOD if match_up > 0 else (Hud.TEXT if match_up == 0 else Hud.ACCENT), 4.0)
	hud.show_end(true, data)
	cam.mode = CameraRig.Mode.ORBIT
	cam.orbit_center = _v3(layout.pin)
	cam.orbit_r = 45.0
	cam.orbit_h = 16.0


## Round 20: saves the round to the personal records (not when the game is
## playing itself) and returns the lines about anything new.
## Round 45: career records called the moment they happen, not only on
## the results screen: a drive or a holed putt longer than any before gets
## its own card, a cheer, and a line from the TV booth in a championship.
## Only in a round that will be saved to the records.
var _career := {}


func _career_toast_later(head: String, sub: String) -> void:
	await get_tree().create_timer(2.4).timeout
	if is_instance_valid(self) and hud:
		hud.toast(head, sub, Hud.GOOD, 3.0)
		sfx.play("perfect", -8)


## Round 62: earns an achievement (not when the game plays itself, in
## practice or with several players) and shows it, one at a time.
var _ach_queue: Array = []
var _ach_busy := false


func _achieve(key: String) -> void:
	if autoplay or practice and challenge < 0 or party_size > 1 or roam:
		return
	if not Records.earn(key):
		return
	_ach_queue.append(key)
	if not _ach_busy:
		_show_achievements()


func _show_achievements() -> void:
	_ach_busy = true
	await get_tree().create_timer(2.6).timeout
	while not _ach_queue.is_empty() and is_instance_valid(self):
		var a: Array = Records.achievement(_ach_queue.pop_front())
		hud.toast("Achievement: " + String(a[1]), a[2], Hud.GOOD, 3.0)
		sfx.play("perfect", -8)
		await get_tree().create_timer(3.2).timeout
	_ach_busy = false


func _round_achievements() -> void:
	if match_level >= 0:
		if match_up > 0:
			_achieve("match_win")
			if match_level == 1:
				_achieve("beat_champ")
			elif match_level == 2:
				_achieve("beat_pro")
		return
	if mulligans > 0 or swing_level == 0 or stableford or tee_level > 0 or wind_level == 0:
		return
	var played := 0
	var total := 0
	var clean := true
	for i in holes.size():
		if scores[i] == null:
			continue
		played += 1
		total += int(scores[i])
		if int(scores[i]) > int(course["holes"][holes[i]]["p"]):
			clean = false
	if played == 18 and holes.size() == 18:
		if total < 80:
			_achieve("break_80")
		if _to_par() < 0:
			_achieve("under_par")
	if played >= 9 and played == holes.size() and clean:
		_achieve("clean_card")


func _records_count() -> bool:
	return not autoplay and not roam and not practice and party_size <= 1 and mulligans == 0 and swing_level != 0 and not (wind_level == 0 and champ == null)


func _career_value(key: String) -> int:
	if _career.is_empty():
		_career = Records.load_all()
	return int(_career.get(key, 0))


## A drive (tee shot on a par 4 or 5, no penalty) of `yds`: a new career
## best? Returns the old best, or -1.
func _check_long_drive(yds: int) -> int:
	if not _records_count() or layout.par < 4:
		return -1
	var old := _career_value("long_drive")
	if old > 0 and yds > old:
		_career["long_drive"] = yds
		return old
	if old == 0:
		_career["long_drive"] = maxi(yds, 0)
	return -1


func _check_long_putt(ft: int) -> int:
	if not _records_count():
		return -1
	var old := _career_value("long_putt_ft")
	if old > 0 and ft > old:
		_career["long_putt_ft"] = ft
		return old
	if old == 0:
		_career["long_putt_ft"] = maxi(ft, 0)
	return -1


func _record_round(course_for_best: int) -> Array:
	if autoplay or _round_recorded:
		return []
	if party_size > 1:
		_round_recorded = true
		return ["%d-player round, not saved to the records" % party_size]
	if (tee_level > 0 or stableford) and champ == null and mulligans == 0 and swing_level != 0 and wind_level != 0:
		# Round 46: from shorter tees the round counts for the career totals
		# but not for the course best.
		_round_recorded = true
		var news: Array = Records.record_round(-1, round_stats.holes, round_stats.summary(), round_stats.shots)
		news.append("Stableford, so no course best" if stableford else "From the %s tees, so no course best" % String(TEE_LEVELS[tee_level]).to_lower())
		return news
	_round_recorded = true
	if mulligans > 0:
		return ["%s, so this round isn't saved to your records" % ("One mulligan" if mulligans == 1 else "%d mulligans" % mulligans)]
	if swing_level == 0:
		return ["Easy swing, so this round isn't saved to your records"]
	if wind_level == 0 and champ == null:
		return ["Calm wind, so this round isn't saved to your records"]
	return Records.record_round(course_for_best, round_stats.holes, round_stats.summary(), round_stats.shots)


func _to_par() -> int:
	var t := 0
	for i in holes.size():
		if scores[i] != null:
			t += int(scores[i]) - int(course["holes"][holes[i]]["p"])
	return t


func _score_data() -> Dictionary:
	var rows: Array = []
	var total := 0
	for i in holes.size():
		var spec: Dictionary = course["holes"][holes[i]]
		rows.append({"n": holes[i] + 1, "par": spec["p"], "yards": spec["y"], "score": scores[i], "current": i == hole_k})
		if scores[i] != null:
			total += int(scores[i])
	var d := {"holes": rows, "total": total, "to_par": _to_par(), "title": round_title}
	if party_size > 1 and not players.is_empty():
		var others: Array = []
		for p in players.size():
			if p != cur_player:
				others.append({"name": card_name(String(players[p]["name"])), "scores": players[p]["scores"]})
		d["others"] = others
		d["me_name"] = card_name(String(players[cur_player]["name"]))
	if match_level < 0 and party_size <= 1:
		# Round 57: putts on each hole, like a real card.
		var pph := round_stats.putts_per_hole()
		for i in holes.size():
			if scores[i] != null and pph.has(i):
				rows[i]["putts"] = int(pph[i])
		d["putts_row"] = true
	if stableford:
		for i in holes.size():
			if scores[i] != null:
				rows[i]["points"] = points_for(int(scores[i]), int(rows[i]["par"]))
		d["points"] = _points_total()
	if match_level >= 0:
		# Round 48: the rival's scores and the match score, hole by hole.
		var up := 0
		for i in holes.size():
			var rv = rival_scores[i] if i < rival_scores.size() else null
			rows[i]["rival"] = rv
			if rv != null and scores[i] != null:
				up += 1 if int(scores[i]) < int(rv) else (-1 if int(scores[i]) > int(rv) else 0)
				rows[i]["match"] = "AS" if up == 0 else ("%dUP" % up if up > 0 else "%dDN" % -up)
		d["rival_name"] = rival_name.split(" ")[-1].to_upper()
	return d


## The broadcast stat line after a tee shot: carry, total, ball speed,
## height and how far off the aim line it finished.
func _show_shot_stats(carry: float, total: float) -> void:
	var items: Array = [["CARRY", "%d YDS" % roundi(carry * ShotMaker.YD)], ["TOTAL", "%d YDS" % roundi(total * ShotMaker.YD)],
		["BALL SPEED", "%d MPH" % roundi(shot_speed * 2.237)], ["HEIGHT", "%d FT" % roundi(shot_apex * 3.281)]]
	var off := Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).dot(HoleLayout.right_of(aim_dir)) * ShotMaker.YD
	if absf(off) >= 2.0:
		items.append(["OFFLINE", "%d %s" % [roundi(absf(off)), "R" if off > 0.0 else "L"], Hud.DIM])
	hud.show_shot_stats("TEE SHOT", items)


func _update_score_label() -> void:
	if driving_range:
		_range_score()
		return
	var played := 0
	for s in scores:
		if s != null:
			played += 1
	var tot := _to_par()
	# Round 12: in a championship the leaderboard shows your score for the
	# whole event (a quick 9 starts with the front nine already played), so
	# the HUD's TOTAL says the same instead of only this session's holes.
	if champ:
		tot = int(champ.player()["total"])
		played = maxi(played, 1) if tot != 0 else played
	hud.set_shot(strokes + 1 if state != S.HOLE_DONE else strokes, tot, played)
	if party_size > 1 and not players.is_empty():
		hud.score_label.text = "%s  %s" % [String(players[cur_player]["name"]).to_upper(), Hud.to_par_text(int(_party_total(cur_player)[1]))]
	if match_level >= 0:
		hud.score_label.text = "MATCH " + _match_status()
	elif stableford:
		hud.score_label.text = "POINTS %d" % _points_total()
	if challenge >= 0:
		hud.shot_label.text = "BALL %d OF %d" % [mini(_ch_results.size() + 1, CH_BALLS), CH_BALLS]
		var b := _challenge_best_now()
		hud.score_label.text = "BEST " + (Records.challenge_text(challenge, b).to_upper() if b >= 0 else "-")


# ---------------------------------------------------------------------------
# HUD helpers
# ---------------------------------------------------------------------------

func _update_pin_label() -> void:
	if layout == null or state == S.LOADING or state == S.ROUND_DONE:
		hud.set_pin_label(Vector2.ZERO, false, "")
		return
	var top := _v3(layout.pin) + Vector3.UP * 2.5
	var on := not cam.is_position_behind(top) and state in [S.AIM, S.BACKSWING, S.RETURN]
	var d := _dist_to_pin()
	var txt := "%d ft" % roundi(d * 3.281) if d < 30.0 else "%d yds" % roundi(d * ShotMaker.YD)
	# Round 19: and how long it plays, when wind or height change it.
	if plays_yds > 0 and d >= 30.0 and absi(plays_yds - roundi(d * ShotMaker.YD)) >= 3:
		txt += "  ·  plays %d" % plays_yds
	hud.set_pin_label(cam.unproject_position(top), on, txt)


func _update_wind_widget() -> void:
	if layout == null:
		return
	var fwd := -cam.global_transform.basis.z
	var f2 := Vector2(fwd.x, fwd.z).normalized()
	var r2 := HoleLayout.right_of(f2)
	var w2 := Vector2(wind.x, wind.z)
	var a := atan2(w2.dot(r2), w2.dot(f2)) if w2.length() > 0.01 else 0.0
	hud.wind_widget.set_wind(a, wind_mph)


# ---------------------------------------------------------------------------
# Menus and toggles
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_pad = event.device
		# Round 110: the prompts follow the last thing you used (a stick
		# only counts once it is pushed well over, not for drift).
		if hud and (event is InputEventJoypadButton or absf((event as InputEventJoypadMotion).axis_value) > 0.6):
			hud.set_pad(true)
	elif hud and hud.pad_prompts and (event is InputEventKey or event is InputEventMouseButton):
		hud.set_pad(false)
	if not event.is_action_pressed("swing"):
		return
	var now := Time.get_ticks_usec()
	if paused or help_open or scorecard_open:
		return
	# Round 71: Space while he walks up skips to his stance.
	# Round 103: in AIM it hurries the camera's glide too; while the shot's
	# result is up the same press goes on to cut the wait short.
	if golfer and golfer.walking() and (state == S.RESULT or state == S.AIM):
		golfer.finish_walk()
		if state == S.AIM:
			_hurry_glide(now)
			return
	elif state == S.AIM and cam and cam.gliding() and now < _input_block_us:
		# Round 103: Space while the camera swings round to the stance
		# hurries the rest of the move (it never starts the swing).
		_hurry_glide(now)
		return
	if now < _input_block_us:
		return
	if event is InputEventMouseButton:
		# Clicks on a button (menus, results) are not swings.
		var hov := get_viewport().gui_get_hovered_control()
		if hov is BaseButton:
			return
	if now - _last_press_us < SWING_DEBOUNCE_US:
		return
	_last_press_us = now
	_press_us = now


## Round 103: the rest of the glide into the stance in about GLIDE_HURRY
## seconds, the golfer solid by then, and the swing ready as it lands.
const GLIDE_HURRY := 0.3
var glide_hurried := 0       # for the flow test


func _hurry_glide(now: int) -> void:
	if not cam.gliding():
		return
	var left := cam.hurry_glide(GLIDE_HURRY)
	golfer.hurry_fade(left * 0.8)
	glide_hurried += 1
	_press_us = -1
	_input_block_us = mini(_input_block_us, now + int(maxf(left - 0.12, 0.12) * 1e6))


## Takes the waiting swing press, if there is a fresh one. Returns its time
## (microseconds) or -1.
func _take_press() -> int:
	if _press_us < 0:
		return -1
	var t := _press_us
	_press_us = -1
	if Time.get_ticks_usec() - t > SWING_BUFFER_US:
		return -1
	return t


func _block_input(sec: float) -> void:
	_press_us = -1
	_input_block_us = Time.get_ticks_usec() + int(sec * 1e6)


func _unhandled_input(event: InputEvent) -> void:
	if driving_range and state == S.AIM and not paused:
		# Round 112: N (or a click of the left stick) moves to the next target.
		var key_n: bool = event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_N
		if key_n or (event is InputEventJoypadButton and event.is_action_pressed("gimme")):
			_range_next_target()
			get_viewport().set_input_as_handled()
			return
	elif practice and challenge < 0 and not driving_range and not paused and state == S.AIM and event is InputEventKey and event.pressed and not event.echo:
		var kc: int = (event as InputEventKey).physical_keycode
		if kc >= KEY_1 and kc < KEY_1 + SHORT_SPOTS.size():
			_practice_go(SHORT_SPOTS[kc - KEY_1])
			return
		if kc == KEY_N:
			hole_k = (hole_k + 1) % holes.size()
			load_hole()
			return
	if event.is_action_pressed("fullscreen"):
		hud.toggle_fullscreen()     # round 100: remembered, and shown in Settings
		return
	if state == S.LOADING or state == S.ROUND_DONE:
		return
	# Round 82: the Free roam course map takes the keys while it is open.
	if _map and _map.visible:
		if _map.handle(event):
			get_viewport().set_input_as_handled()
		return
	if roam and state == S.DRIVE and not paused and not _riding and event.is_action_pressed("roam_map"):
		get_viewport().set_input_as_handled()
		if help_open:
			_toggle_help(false)
		_open_map()
		return
	# Round 100: B (or Esc) on a pad backs out of the pause menu too.
	if event.is_action_pressed("pause") or (paused and event.is_action_pressed("ui_cancel")):
		if paused and hud.settings_open:
			hud.show_settings(false)
			get_viewport().set_input_as_handled()
			return
		if help_open and not paused:
			_toggle_help(false)
		else:
			_set_paused(not paused)
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	# Round 66: N (or Y on a pad, while driving) moves on to the next hole
	# in Free roam, finished or not.
	if roam and (state == S.DRIVE or state == S.AIM or state == S.HOLE_DONE):
		var nk: bool = event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_N
		if nk or (state == S.DRIVE and event.is_action_pressed("landing_view")):
			get_viewport().set_input_as_handled()
			_roam_next()
			return
	# Round 110: tap H to open or close the controls card, or hold it to
	# look and let go to close it.
	if event.is_action_pressed("help"):
		_toggle_help(not help_open)
		_help_down_us = Time.get_ticks_usec() if help_open else 0
	elif event.is_action_released("help"):
		if help_open and _help_down_us > 0 and Time.get_ticks_usec() - _help_down_us > HELP_HOLD_US:
			_toggle_help(false)
		_help_down_us = 0
	elif event.is_action_pressed("scorecard"):
		_open_scorecard(not scorecard_open)
	elif help_open and event.is_action_pressed("swing"):
		_toggle_help(false)
		get_viewport().set_input_as_handled()
	# Right mouse drag to aim.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		rmb_drag = event.pressed
	elif event is InputEventMouseMotion and rmb_drag and state == S.AIM:
		var rate := 0.0012 if club == Clubs.PUTTER else 0.0025
		aim_dir = aim_dir.rotated(event.relative.x * rate)
		preview_dirty = true
		_place_golfer()


const HELP_HOLD_US := 350000
var _help_down_us := 0


## Round 110: whether the first-round tip has been shown (once ever).
static func load_seen_tip() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return false
	return bool(cfg.get_value("play", "first_tip_seen", false))


static func save_seen_tip() -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "first_tip_seen", true)
	cfg.save(Championship.SETTINGS)


func _toggle_help(on: bool) -> void:
	if on != help_open:
		_block_input(0.25)
	help_open = on
	hud.show_help(on)


func _open_scorecard(on: bool) -> void:
	if on != scorecard_open:
		_block_input(0.25)
	scorecard_open = on
	if on:
		var d := _score_data()
		d["title"] = course["name"]
		if champ:
			d["title"] = "%s  ·  %s" % [champ.event["short"], champ.round_title()]
		hud.show_scorecard(true, d)
	else:
		hud.show_scorecard(false)


## Round 51: "vol:<key>:<step>" from the Settings page. A click past full
## wraps to off; the keys and the stick stop at the ends. A short sound on
## that bus lets you hear the new level.
func _change_volume(id: String) -> void:
	sfx.change_volume(id, hud)


var photo: PhotoMode


func _photo_done() -> void:
	_block_input(0.3)
	hud.show_pause(true)


## Round 100: B also backs out of the pause menu; the press that closes it
## doesn't start a replay as well.
var _unpaused_frame := -10


func _replay_pressed() -> bool:
	return Input.is_action_just_pressed("replay") and Engine.get_process_frames() > _unpaused_frame + 1


func _set_paused(on: bool) -> void:
	_block_input(0.3)
	if paused and not on:
		_unpaused_frame = Engine.get_process_frames()
	paused = on
	get_tree().paused = on
	hud.show_pause(on)
	if on:
		_toggle_help(false)


func _on_menu(id: String) -> void:
	if id.begins_with("vol:"):
		_change_volume(id)
		return
	sfx.play("ui_select", -6)
	match Hud.split_step(id)[0]:
		"resume":
			_set_paused(false)
		"prac_spot":
			_set_paused(false)
			if driving_range:
				_range_next_target()
			else:
				_practice_go(SHORT_SPOTS[(SHORT_SPOTS.find(_prac_k) + 1) % SHORT_SPOTS.size()])
		"prac_hole":
			_set_paused(false)
			if state == S.AIM:
				hole_k = (hole_k + 1) % holes.size()
				load_hole()
		"restart_hole":
			_set_paused(false)
			if champ and recorded_k == hole_k:
				hud.toast("Hole finished", "The field has played it too. Carry on to the next hole.", Hud.DIM, 2.6)
				return
			# Round 81: in match play a hole once decided stays decided
			# (playing it again counted it twice in the match).
			if match_level >= 0 and hole_k < rival_scores.size() and rival_scores[hole_k] != null:
				hud.toast("Hole finished", "%s has played it too. Carry on to the next hole." % rival_name.split(" ")[0], Hud.DIM, 2.6)
				return
			scores[hole_k] = null
			load_hole()
		"restart_round", "restart_event":
			_set_paused(false)
			if champ:
				champ.reset()
				_update_board()
			# Round 87: starting over replaces the saved round, as a new round
			# from the menu does (quitting before the first hole was done
			# offered to resume the round you had just thrown away).
			if save_progress:
				SavedRound.clear("champ" if champ else "play")
			start_round()
		"next_round":
			if champ and waiting_next_round:
				waiting_next_round = false
				start_round()
		"controls":
			_set_paused(false)
			_toggle_help(true)
		"photo":
			# Round 59: the moment stays frozen while the camera flies free.
			if photo == null:
				photo = PhotoMode.new()
				add_child(photo)
				photo.done.connect(_photo_done)
			hud.show_pause(false)
			photo.start(cam, world.terrain, hud)
		"mulligan":
			_set_paused(false)
			_take_mulligan()
		"unplayable":
			_set_paused(false)
			_take_unplayable()
		"settings":
			hud.show_settings(true)
		"settings_back":
			hud.show_settings(false)
		"rides":
			var on := hud.apply_setting(id) == 1
			if rides_for_you() == on and not autoplay:
				rides = on
				if rides and cart == null and world != null and state != S.LOADING:
					_spawn_cart()
					_park_cart_by_ball()
		"highlights":
			highlights = hud.apply_setting(id)
		"putt_aids":
			putt_aids = hud.apply_setting(id)
			HoleWorld.read_grid = putt_aids >= 1
			if world != null and state != S.LOADING:
				world.set_grid(state == S.AIM and club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(_dist_to_pin() + 4.0, 8.0))
				preview_dirty = true
				_update_club_hud()
		"rumble":
			rumble_on = hud.apply_setting(id) == 1
			if rumble_on:
				_rumble(0.4, 0.2, 0.15, true)
		"tips":
			# Round 100: the caddie's tips from Settings, as T does in free play.
			var ton := hud.apply_setting(id) == 1
			if champ == null:
				caddie_tips = ton
				if not ton:
					_caddy_token += 1
					_show_caddy("")
		"window":
			hud.apply_setting(id)
		"menu":
			_set_paused(false)
			exit_to_menu.emit()
		"quit":
			get_tree().quit()


# ---------------------------------------------------------------------------
# Autoplay (testing): picks power for the pin and swings with small errors
# ---------------------------------------------------------------------------

var _auto_accuracy := 0.0
var _auto_power := 1.0


func _auto_target_power() -> float:
	return _auto_power


func _auto_shot() -> void:
	if pin_power < 0.0:
		_update_preview()
	_auto_power = clampf(pin_power, 0.08, 0.98)
	_auto_accuracy = randf_range(-0.04, 0.04)
	_start_backswing()


# ===========================================================================
# Championship mode
# ===========================================================================

## Round 96: how far the course's sounds are turned down (dB) right now:
## a little while you line up, more through the swing, and a putt stays
## hushed until it stops rolling.
func _duck_db() -> float:
	var putt := club == Clubs.PUTTER
	match state:
		S.AIM:
			return -5.0 if putt else -2.0
		S.BACKSWING, S.RETURN, S.SWING:
			return -10.0 if putt else -8.0
		S.FLIGHT:
			return -6.0 if putt else 0.0
	return 0.0


## Calls an optional Sfx method (crowd sounds are added by another script).
func _sfx_call(m: String, args: Array) -> void:
	if sfx and sfx.has_method(m):
		sfx.callv(m, args)


## The crowd and the caddy are separate scripts that may not exist yet,
## so they are loaded by path and called by name.
func _load_node3d(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var scr = load(path)
	if scr == null or not (scr is Script) or not scr.can_instantiate():
		return null
	var inst = scr.new()
	if inst is Node3D:
		return inst
	if inst is Node:
		inst.queue_free()
	return null


func _spawn_crowd() -> void:
	if champ == null:
		return
	gallery = _load_node3d(GALLERY_PATH)
	if gallery:
		gallery.name = "Gallery"
		gallery.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(gallery)
		if gallery.has_method("setup"):
			gallery.call("setup", world, quality, sfx, 1.0)
		# Round 115: the landing cameras stand inside the ropes.
		cam.crowd_ok = Callable(gallery, "cam_spot_ok") if gallery.has_method("cam_spot_ok") else Callable()
		cam.crowd_at = Callable(gallery, "crowd_at") if gallery.has_method("crowd_at") else Callable()     # round 117: the ride camera
	caddy3d = _load_node3d(CADDY_PATH)
	if caddy3d:
		caddy3d.name = "Caddy"
		caddy3d.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(caddy3d)
		if caddy3d.has_method("setup"):
			caddy3d.call("setup", world, quality)
	# Louder galleries on the closing holes of the final round.
	var h: int = holes[hole_k]
	var level := 0.7
	if champ.round_no == 4 and (h >= 13 or champ.in_playoff):
		level = 1.0
	_sfx_call("set_crowd_ambience", [level])


func _free_crowd() -> void:
	for n in [gallery, caddy3d]:
		if n != null and is_instance_valid(n):
			# Out of the tree now, so a new crowd never overlaps the old one.
			if n.get_parent():
				n.get_parent().remove_child(n)
			n.queue_free()
	gallery = null
	caddy3d = null
	if cam:
		cam.crowd_ok = Callable()
		cam.crowd_at = Callable()


## Round 13: people only walk while the ball is in the air or settling, never
## while you line up and hit. So as soon as the ball stops, send the crowd
## and the caddie to where the next shot will be played from, using the
## club and line the next shot will start with.
var _crowd_prepped := false
var _life: Node = null
var _people_still := false


func _crowd_prep() -> void:
	var keep_club := club
	var keep_lie := lie
	var keep_aim := aim_dir
	lie = ball.surface_at(ball_pos)
	if lie == HoleLayout.Surf.OOB or lie == HoleLayout.Surf.WATER:
		lie = HoleLayout.Surf.ROUGH
	var near_green := layout.green_sdf(Vector2(ball_pos.x, ball_pos.z)) < 6.0
	club = ShotMaker.auto_club(_dist_to_pin(), lie, near_green)
	_default_aim()
	var r := HoleLayout.right_of(aim_dir)
	var spot := ball_pos - Vector3(r.x, 0.0, r.y) * (0.55 if club == Clubs.PUTTER else 0.8)
	spot.y = world.terrain.height(spot.x, spot.z)
	var pin3 := _v3(layout.pin)
	if gallery and is_instance_valid(gallery) and gallery.has_method("on_new_shot"):
		gallery.call("on_new_shot", ball_pos, spot, pin3)
		_ground_ao_crowd()
	if caddy3d and is_instance_valid(caddy3d) and caddy3d.has_method("stand_by"):
		caddy3d.call("stand_by", spot, Vector3(aim_dir.x, 0.0, aim_dir.y))
	club = keep_club
	lie = keep_lie
	aim_dir = keep_aim
	_crowd_prepped = true


## Everyone holds still from when the camera has settled behind you until
## the ball is struck.
func _update_people_still() -> void:
	var still := (state == S.AIM or state == S.BACKSWING or state == S.RETURN or state == S.SWING) and not cam.gliding()
	if still == _people_still:
		return
	_people_still = still
	for n in [gallery, caddy3d, _life]:
		if n != null and is_instance_valid(n) and n.has_method("set_still"):
			n.call("set_still", still)


func _crowd_new_shot() -> void:
	var pin3 := _v3(layout.pin)
	var spot := golfer.walk_target.origin if golfer.walking() else golfer.global_position
	if gallery and is_instance_valid(gallery) and gallery.has_method("on_new_shot"):
		gallery.call("on_new_shot", ball_pos, spot, pin3)
		_ground_ao_crowd()
	if caddy3d and is_instance_valid(caddy3d) and caddy3d.has_method("stand_by"):
		caddy3d.call("stand_by", spot, Vector3(aim_dir.x, 0.0, aim_dir.y))


## Round 113: before a putt of ten feet or more the caddie points out the
## line once the camera has settled behind it.
func _caddy_point_later() -> void:
	var k := hole_k
	var s0 := strokes
	await get_tree().create_timer(1.1).timeout
	if not is_instance_valid(self) or state != S.AIM or hole_k != k or strokes != s0:
		return
	if caddy3d and is_instance_valid(caddy3d) and caddy3d.visible and caddy3d.has_method("point_to"):
		caddy3d.call("point_to", _v3(layout.pin))


## Round 113: the hush. While a putt or a chip is rolling on the green at
## the hole, on a line that will reach it, the gallery holds its breath and
## an "ooooh" builds the closer it gets; it ends the moment the ball drops
## (the roar takes over) or slides by (the "awww"). Tournament gallery only.
const HUSH_FROM := 7.0       # metres from the cup
var _sim_dt := 0.016
var _hush_on := false
var _hush_prev_sp := -1.0
var _hush_decel := 0.6
var hush_seen := false       # this shot built an "ooh" (for the tests)


func _update_hush() -> void:
	if gallery == null or not is_instance_valid(gallery) or practice:
		return
	if ball.state != BallPhysics.State.ROLLING:
		_hush_prev_sp = -1.0
		return
	var to_cup := Vector2(layout.pin.x - ball.pos.x, layout.pin.y - ball.pos.z)
	var d := to_cup.length()
	var v := Vector2(ball.vel.x, ball.vel.z)
	var sp := v.length()
	# How fast it is slowing (measured, so it fits this green's speed and slope).
	if _hush_prev_sp > 0.0 and _sim_dt > 0.0:
		var a := (_hush_prev_sp - sp) / _sim_dt
		if a > 0.05 and a < 6.0:
			_hush_decel = lerpf(_hush_decel, a, 0.15)
	_hush_prev_sp = sp
	if _hush_on and v.dot(to_cup) < 0.0 and d > 0.3:
		_hush_end(false)     # it has run by
		return
	var on_green := ball.surface == HoleLayout.Surf.GREEN or ball.surface == HoleLayout.Surf.FRINGE
	if not on_green or shot_dist0 < 2.5 or d > HUSH_FROM or d < 0.02 or sp < 0.05 or v.dot(to_cup) <= 0.0:
		return
	var miss := absf(v.normalized().cross(to_cup))
	var reach := sp * sp / (2.0 * maxf(_hush_decel, 0.15))
	var tracking := miss < 0.3 and reach > d - 0.3
	if not tracking and not _hush_on:
		return
	var k := clampf(1.0 - d / HUSH_FROM, 0.0, 1.0) * (1.0 - clampf(miss / 0.3, 0.0, 1.0) * 0.5)
	if not _hush_on:
		_hush_on = true
		hush_seen = true
		if autoplay:
			print("HUSH: tracking from %.1f m (putt of %.1f m)" % [d, shot_dist0])
		gallery.call("set_tension", 0.0, _v3(layout.pin))
	sfx.crowd_ooh(0.2 + 0.8 * k)
	gallery.call("set_tension", 0.35 + 0.65 * k)


func _hush_end(dropped: bool) -> void:
	if not _hush_on:
		return
	_hush_on = false
	sfx.crowd_ooh_stop(dropped)
	if gallery and is_instance_valid(gallery):
		gallery.call("set_tension", 0.0)


func _react(kind: String) -> void:
	if kind == "":
		return
	if autoplay and champ:
		print("CROWD: ", kind)
	for n in [gallery, caddy3d]:
		if n != null and is_instance_valid(n) and n.has_method("react"):
			n.call("react", kind)


## How the crowd should react to the shot that just came to rest.
func _shot_reaction() -> String:
	if pending_result == "water":
		return "water"
	if pending_result == "oob":
		return "miss"
	var s := ball.surface_at(ball_pos)
	var d := _dist_to_pin()
	if club == Clubs.PUTTER:
		# Lipped out, or a long putt that just stopped short.
		if min_pin_d < 0.11 or (d < 0.45 and shot_dist0 > 2.0):
			return "near_miss"
		if d < 0.9 and shot_dist0 > 9.0:
			return "good"
		return ""
	if strokes == 1 and layout.par >= 4:
		var total_yd := Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length() * ShotMaker.YD
		if s == HoleLayout.Surf.FAIRWAY:
			return "great" if total_yd >= 280.0 else "good"
		if s == HoleLayout.Surf.SAND or s == HoleLayout.Surf.WASTE:
			return "miss"
		return ""
	if s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.FRINGE:
		if min_pin_d < 0.11:
			return "near_miss"
		if d < 3.0:
			return "great"
		return "green" if s == HoleLayout.Surf.GREEN or d < 6.0 else ""
	if s == HoleLayout.Surf.SAND:
		return "miss"
	return ""


## Round 30: the commentary booth's line for the shot that just stopped
## (championships). Empty when there is nothing worth saying.
var booth := Commentary.new()


func _say(text: String) -> void:
	if text == "" or bcast == null:
		return
	bcast.show_booth(text)
	if autoplay:
		print("BOOTH: ", text)


func _booth_line() -> String:
	if pending_result == "water":
		return booth.line("water")
	if pending_result == "oob":
		return booth.line("oob")
	var s := ball.surface_at(ball_pos)
	var d := _dist_to_pin()
	var ft := roundi(d * 3.281)
	if club == Clubs.PUTTER:
		if _lipped and d < 1.0:
			return booth.line("lip_out")
		if d < 0.9 and shot_dist0 > 9.0:
			return booth.line("lag_good")
		if shot_dist0 < 2.0 and d > 0.15:
			return booth.line("putt_short_miss")
		return ""
	if strokes == 1 and layout.par >= 4:
		var total_yd := Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length() * ShotMaker.YD
		if s == HoleLayout.Surf.FAIRWAY:
			return booth.line("drive_great" if total_yd >= 285.0 else "drive_good")
		if s == HoleLayout.Surf.SAND or s == HoleLayout.Surf.WASTE:
			return booth.line("tee_sand")
		if s == HoleLayout.Surf.ROUGH:
			return booth.line("tee_rough")
		return ""
	if s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.FRINGE:
		if _lipped and d < 1.0:
			return booth.line("lip_out")
		if ball.pin_hit:
			return booth.line("pin_out")
		if d < 3.0:
			return booth.line("approach_close", {"ft": ft})
		if s == HoleLayout.Surf.GREEN and shot_dist0 > 60.0:
			return booth.line("approach_green")
		return ""
	if s == HoleLayout.Surf.SAND and shot_dist0 < 120.0:
		return booth.line("approach_sand")
	return ""


## The booth's line when the ball drops: an ace, a chip-in or a long putt
## first, otherwise the score on the hole.
func _booth_holed(diff: int) -> String:
	if strokes == 1:
		return booth.line("ace")
	if ball.pin_hit and club != Clubs.PUTTER and shot_dist0 > 3.0:
		return booth.line("pin_in")
	if club != Clubs.PUTTER and shot_dist0 > 3.0:
		return booth.line("chip_in")
	if club == Clubs.PUTTER and shot_dist0 > 9.0:
		return booth.line("long_putt", {"ft": roundi(shot_dist0 * 3.281)})
	if diff <= -2:
		return booth.line("eagle")
	if diff == -1:
		return booth.line("birdie")
	if diff == 0 and shot_dist0 > 1.5:
		return booth.line("par_save")
	if diff == 1:
		return booth.line("bogey")
	if diff >= 2:
		return booth.line("worse")
	return ""


## The field plays the hole you just finished; the leaderboard moves.
func _champ_after_hole() -> void:
	if recorded_k == hole_k:
		return
	recorded_k = hole_k
	var h: int = holes[hole_k]
	if champ.in_playoff:
		var res := champ.playoff_hole(strokes, _wind_base_mph)
		var parts: Array = []
		for sc in res["scores"]:
			parts.append("%s %s" % [sc[0], Hud.to_par_text(sc[1])])
		var head := "Still tied"
		var col := Hud.TEXT
		if res["result"] == "win":
			head = "You win the playoff!"
			col = Hud.GOOD
		elif res["result"] == "lose":
			head = "Playoff lost"
			col = Hud.BAD
		hud.toast(head, "  ·  ".join(parts), col, 4.0)
		_update_board()
		if autoplay:
			print("CHAMPIONSHIP playoff hole %d: %s (%s)" % [champ.playoff_holes, res["result"], ", ".join(parts)])
		return
	var r := champ.record_hole(h, strokes, _wind_base_mph)
	_update_board()
	if autoplay:
		print("CHAMPIONSHIP hole %d: %d strokes (par %d), position %s -> %s, total %s, nodes %d, mem %d MB" % [h + 1, strokes, layout.par, r["old_pos"], r["pos_text"], Hud.to_par_text(champ.player()["total"]), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), OS.get_static_memory_usage() / 1048576])
	bcast.show_move(r["old_pos"], r["new_pos"], r["pos_text"], int(champ.player()["total"]))
	bcast.push_news(r["news"])


func _thru_text(e: Dictionary) -> String:
	if e["cut"]:
		return "CUT"
	if champ.in_playoff or champ.finished:
		return "F"
	var t := int(e["thru"])
	if t >= 18:
		return "F"
	if t == 0:
		return "-"
	return str(t)


func _board_rows() -> Array:
	var rows: Array = []
	for e in champ.standings():
		rows.append({
			"pos_text": e["pos_text"], "name": e["name"], "full": e["full"], "cc": e["cc"],
			"total": e["total"], "thru": _thru_text(e), "player": e["player"],
			"rounds": e["rounds"].duplicate(), "cut": e["cut"],
		})
	return rows


func _update_board() -> void:
	if bcast == null:
		return
	var rows := _board_rows()
	var prow := {}
	for r in rows:
		if r["player"]:
			prow = r
	var lab := "PLAYOFF" if champ.in_playoff else "ROUND %d" % champ.round_no
	bcast.set_board(rows, lab, prow)
	# The big leaderboard by the green (part of the gallery, if it has one).
	if gallery and is_instance_valid(gallery) and gallery.has_method("set_leaderboard"):
		var top: Array = []
		for r in rows.slice(0, 6):
			top.append([r["pos_text"], String(r["name"]).get_slice(" ", 1 if not r["player"] else 0).to_upper(), Hud.to_par_text(r["total"])])
		gallery.call("set_leaderboard", top, "LEADERS")


## "T3 at -5, two behind" for the lower third.
func _standing_line() -> String:
	var p := champ.player()
	var st := champ.standings()
	var best_other := 999
	for e in st:
		if not e["player"] and not e["cut"]:
			best_other = mini(best_other, int(e["total"]))
	var me := int(p["total"])
	var gap := me - best_other
	var rel := "tied for the lead"
	if gap > 0:
		rel = "%d behind the leader" % gap if gap > 1 else "one behind the leader"
	elif gap < 0:
		rel = "leads by %d" % -gap if gap < -1 else "leads by one"
	var pt: String = p["pos_text"]
	var where := ("tied %s" % Championship.ordinal(int(p["pos"]))) if pt.begins_with("T") else Championship.ordinal(int(p["pos"]))
	return "You: %s at %s  ·  %s" % [where, Hud.to_par_text(me), rel]


func _show_tee_caption() -> void:
	var line2 := "%s  ·  %s  ·  %s" % [champ.event["name"], champ.round_label(), course["name"]]
	bcast.show_lower_third(holes[hole_k] + 1, layout.hole_name, layout.par, layout.yards, line2, _standing_line())


## All holes of a round (or a playoff hole) are done.
func _champ_round_done() -> void:
	# Round 20: a championship round counts toward the career records (not
	# the course bests, which are for free play).
	var news: Array = []
	if not champ.in_playoff and round_stats.holes.size() >= 9:
		news = _record_round(-1)
	if not news.is_empty():
		hud.toast("New record", "  ·  ".join(news), Hud.GOOD, 5.0)
	if champ.finished:
		_event_done()
		return
	if champ.in_playoff:
		_start_playoff_hole()
		return
	var more := champ.end_round()
	_update_board()
	if more:
		_show_round_summary()
		return
	if champ.player()["cut"]:
		champ.finish_without_player()
		_event_done()
		return
	var r := champ.finish_regulation()
	if r == "playoff":
		hud.toast("Sudden-death playoff", "Tied for the lead after %d holes. Back to the 18th tee." % (champ.last_round * 18 if champ.length_i == 2 else holes.size()), Hud.ACCENT, 3.6)
		_start_playoff_hole()
	else:
		_event_done()


func _start_playoff_hole() -> void:
	holes = champ.round_holes()
	scores.clear()
	scores.append(null)
	hole_k = 0
	recorded_k = -1
	_update_board()
	load_hole()


func _end_camera() -> void:
	cam.mode = CameraRig.Mode.ORBIT
	cam.orbit_center = _v3(layout.pin)
	cam.orbit_r = 45.0
	cam.orbit_h = 16.0
	cam.orbit_look_h = 2.0
	cam.orbit_look_side = 9.0
	cam.orbit_speed = 0.035


## Between rounds of a full event: standings and the cut.
func _show_round_summary() -> void:
	_set_state(S.ROUND_DONE)
	hud.hint("")
	hud.show_play(false)
	_end_camera()
	waiting_next_round = true
	# Round 23: the next round can be started later from the menu.
	if save_progress:
		var next_holes := champ.round_holes()
		var empty: Array = []
		for i in next_holes.size():
			empty.append(null)
		SavedRound.save({"kind": "champ", "event": champ.event_i, "length": champ.length_i, "level": champ.level_i,
			"champ": champ.to_save(), "holes": Array(next_holes), "hole_k": 0, "scores": empty,
			"stats_shots": [], "stats_holes": {}})
	var done_round := champ.round_no - 1
	var p := champ.player()
	var sub := "You are %s at %s after %d holes." % [Championship.position_words(int(p["pos"]), p["pos_text"]), Hud.to_par_text(p["total"]), done_round * 18]
	if done_round == 2:
		sub += " You made the cut (%s)." % champ.cut_line_text()
	results.show_results({
		"kicker": "%s  ·  %s" % [champ.event["name"], course["name"]],
		"title": "End of round %d" % done_round,
		"sub": sub,
		"rows": _board_rows(),
		"player_row": _player_row(),
		"stats": round_stats.summary(),
		"buttons": [["Play %s" % champ.round_title(), "next_round", true], ["Main menu", "menu", false]],
	})


func _player_row() -> Dictionary:
	for r in _board_rows():
		if r["player"]:
			return r
	return {}


## The event is over: save the result, show the standings and the trophy.
func _event_done() -> void:
	_set_state(S.ROUND_DONE)
	if save_progress:
		SavedRound.clear("champ" if champ else "play")
	waiting_next_round = false
	hud.hint("")
	hud.show_play(false)
	_update_board()
	var res := champ.result_summary()
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	var prog := Championship.load_progress(cfg)
	var four_new := Championship.record_result(prog, champ.event_i, res)
	if res["won"]:
		_achieve("champion")
	if bool(prog.get("four_crowns", false)):
		_achieve("four_crowns")
	Championship.save_progress(cfg, prog)
	cfg.save(Championship.SETTINGS)
	var lit: Array = []
	var names: Array = []
	for i in Championship.EVENTS.size():
		lit.append(int(prog["won"][i]) > 0)
		names.append(String(Championship.EVENTS[i]["short"]).split(" ")[0])
	var title := "Champion"
	var col := Hud.ACCENT
	var sub := ""
	var tname: String = champ.event["trophy_name"]
	if res["won"]:
		sub = "You win %s at %s. %s" % [tname, Hud.to_par_text(res["total"]), "Your name goes on it beside the greats." if not four_new else ""]
	elif res["cut"]:
		title = "Missed the cut"
		col = Hud.BAD
		sub = "%s wins %s at %s." % [res["winner"], tname, Hud.to_par_text(res["winner_total"])]
	else:
		title = "Finished %s" % res["pos_text"]
		col = Hud.TEXT
		sub = "%s wins %s at %s. You finished %s." % [res["winner"], tname, Hud.to_par_text(res["winner_total"]), Hud.to_par_text(res["total"])]
	results.show_results({
		"kicker": "%s  ·  Final results" % champ.event["name"],
		"title": title, "title_col": col, "sub": sub.strip_edges(),
		"rows": _board_rows(), "player_row": _player_row(),
		"crowns": lit, "crown_names": names, "four_new": four_new,
		"stats": round_stats.summary(),
		"buttons": [["Play again", "restart_event", true], ["Main menu", "menu", false]],
	})
	if res["won"]:
		_present_trophy(four_new)
		sfx.play("clap", -2)
		_react("birdie")
	else:
		_end_camera()
	print("CHAMPIONSHIP RESULT: %s | %s | %s | you %s (%s) | winner %s %s | four crowns: %s%s" % [
		champ.event["name"], Championship.LENGTHS[champ.length_i], Championship.LEVELS[champ.level_i],
		res["pos_text"], Hud.to_par_text(res["total"]), res["winner"], Hud.to_par_text(res["winner_total"]),
		prog["four_crowns"], " (NEW)" if four_new else ""])
	print("CHAMPIONSHIP PROGRESS SAVED: won=%s best=%s best_to_par=%s played=%s" % [prog["won"], prog["best"], prog["best_to_par"], prog["played"]])


# ---------------------------------------------------------------------------
# Trophy presentation
# ---------------------------------------------------------------------------

func _clear_podium() -> void:
	if podium and is_instance_valid(podium):
		podium.queue_free()
	podium = null
	spinners.clear()


## The trophy spins slowly on a podium by the green while the camera
## circles it. With the Four Crowns all four trophies stand together.
func _present_trophy(four: bool) -> void:
	_clear_podium()
	podium = Node3D.new()
	podium.name = "Podium"
	add_child(podium)
	# On the green, a few metres short of the hole, on the approach side.
	var p2 := layout.pin - layout.green_dir * 4.5
	podium.position = Vector3(p2.x, world.terrain.height(p2.x, p2.y), p2.y)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.06, 0.16, 0.11)
	cloth.roughness = 0.85
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.85, 0.66, 0.28)
	trim.metallic = 1.0
	trim.roughness = 0.3
	var list: Array = [champ.event_i]
	if four:
		list = [0, 1, 2, 3]
	for k in list.size():
		var ev: int = list[k]
		var main := ev == champ.event_i
		var h := 1.05 if main else 0.8
		var off := Vector3.ZERO
		if four and not main:
			# The others stand in an arc behind the one just won.
			var others: Array = list.filter(func(x): return x != champ.event_i)
			var idx := others.find(ev)
			var a := PI + (idx - 1) * 0.75
			var back := Vector3(layout.green_dir.x, 0.0, layout.green_dir.y)
			var side := Vector3(-back.z, 0.0, back.x)
			off = back * (1.6 - absf(idx - 1) * 0.4) + side * sin(a - PI) * 2.2
		var ped := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.27
		cm.bottom_radius = 0.32
		cm.height = h
		ped.mesh = cm
		ped.material_override = cloth
		ped.position = off + Vector3(0, h * 0.5, 0)
		podium.add_child(ped)
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.285
		rm.bottom_radius = 0.285
		rm.height = 0.04
		ring.mesh = rm
		ring.material_override = trim
		ring.position = off + Vector3(0, h - 0.06, 0)
		podium.add_child(ring)
		var t := _make_trophy(String(Championship.EVENTS[ev]["trophy"]), 0.72 if main else 0.58)
		t.position = off + Vector3(0, h, 0)
		podium.add_child(t)
		spinners.append(t)
	_add_confetti(podium)
	golfer.visible = false     # keeps the circling camera clear
	cam.mode = CameraRig.Mode.ORBIT
	cam.orbit_center = podium.position
	cam.orbit_r = 5.2 if four else 3.7
	cam.orbit_h = 1.75 if four else 1.6
	cam.orbit_look_h = 1.15 if four else 1.38
	cam.orbit_look_side = 2.0 if four else 1.2
	cam.orbit_speed = 0.16
	var gd := layout.green_dir
	cam.orbit_a = atan2(-gd.y, -gd.x)
	cam.snap()


## A trophy from trophies.gd (another script, loaded by path), scaled to
## the given height. Falls back to a simple gold cup if it isn't there.
func _make_trophy(model: String, height: float) -> Node3D:
	var n: Node3D = null
	if ResourceLoader.exists(TROPHY_PATH):
		var T = load(TROPHY_PATH)
		if T is GDScript:
			var has_make := false
			for m in (T as GDScript).get_script_method_list():
				if m["name"] == "make":
					has_make = true
			if has_make:
				var made = T.make(model)
				if made is Node3D:
					n = made
	if n != null and _aabb_of(n, Transform3D.IDENTITY).size.y <= 0.001:
		n.queue_free()
		n = null
	if n == null:
		n = _placeholder_trophy()
	var holder := Node3D.new()
	holder.add_child(n)
	# Fit to the wanted height and stand it on the podium.
	var box := _aabb_of(n, Transform3D.IDENTITY)
	if box.size.y > 0.001:
		var k := height / box.size.y
		n.scale *= k
		n.position = Vector3(-box.get_center().x * k, -box.position.y * k, -box.get_center().z * k)
	return holder


func _aabb_of(node: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	var t := xf
	if node is Node3D:
		t = xf * (node as Node3D).transform
	if node is VisualInstance3D:
		var b: AABB = t * (node as VisualInstance3D).get_aabb()
		out = b
		first = false
	for c in node.get_children():
		var cb := _aabb_of(c, t)
		if cb.size == Vector3.ZERO and cb.position == Vector3.ZERO:
			continue
		if first:
			out = cb
			first = false
		else:
			out = out.merge(cb)
	return out


func _placeholder_trophy() -> Node3D:
	var root := Node3D.new()
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.92, 0.72, 0.30)
	gold.metallic = 1.0
	gold.roughness = 0.22
	var parts := [
		[0.14, 0.16, 0.06, 0.03],    # base
		[0.035, 0.05, 0.18, 0.15],   # stem
		[0.17, 0.06, 0.2, 0.34],     # bowl
	]
	for pa in parts:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = pa[0]
		cm.bottom_radius = pa[1]
		cm.height = pa[2]
		mi.mesh = cm
		mi.material_override = gold
		mi.position.y = pa[3]
		root.add_child(mi)
	return root


func _add_confetti(parent: Node3D) -> void:
	var p := CPUParticles3D.new()
	p.amount = 220 if quality >= 1 else 120
	p.lifetime = 5.0
	p.preprocess = 2.0
	p.position = Vector3(0, 6.0, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(3.0, 0.3, 3.0)
	p.direction = Vector3(0, -1, 0)
	p.spread = 30.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 1.0
	p.gravity = Vector3(0, -1.1, 0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	p.particle_flag_align_y = false
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.04)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.6
	q.material = m
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(0.96, 0.76, 0.33))
	g.set_color(1, Color(0.97, 0.97, 0.95))
	g.add_point(0.5, Color(0.85, 0.2, 0.18))
	g.add_point(0.75, Color(0.2, 0.55, 0.3))
	p.color_initial_ramp = g
	parent.add_child(p)


# ---------------------------------------------------------------------------
# Caddy advice: distance, how it plays, which club and how hard
# ---------------------------------------------------------------------------

const CLUB_WORDS := ["driver", "3-wood", "5-wood", "4-iron", "5-iron", "6-iron", "7-iron", "8-iron",
	"9-iron", "pitching wedge", "gap wedge", "sand wedge", "lob wedge", "putter"]


## Carry in metres with this club and power toward dir, with the wind and
## the real ground (an uphill green catches the ball earlier).
func _carry_with_wind(c: int, power: float, dir: Vector2, st := 0) -> Vector3:
	var sp := ShotMaker.params(c, power, lie, 0, 0.0, 0, 0, ShotMaker.slope_at(world, ball_pos, dir), lie_mod, st)
	return ShotMaker.carry_point(world, ball_pos, dir, sp, wind)


func _flat(p: Vector3) -> float:
	return Vector2(p.x - ball_pos.x, p.z - ball_pos.z).length()


## Round 9: the caddie works out the advice over a few frames (it flies the
## ball with every club), so the camera never stalls when a shot starts.
var _caddy_token := 0
var _work_us := 0


func _caddy_later() -> void:
	_caddy_token += 1
	var tok := _caddy_token
	_show_caddy("")
	await get_tree().process_frame     # round 42: let the shot finish setting up first
	if tok != _caddy_token:
		return
	var txt: String = await _caddy_advice()
	if tok == _caddy_token and is_instance_valid(self) and state <= S.BACKSWING:
		# Round 113: on the next tee, a word about the last hole first.
		if strokes == 0 and _caddy_mood != "" and party_size <= 1 and match_level < 0:
			txt = _caddy_mood + ("  " + txt if txt != "" else "")
		_caddy_mood = ""
		_show_caddy(txt)


## The caddie's card: the broadcast one in a championship, the HUD's in free play.
func _show_caddy(txt: String) -> void:
	if bcast and is_instance_valid(bcast):
		bcast.set_caddy(txt)
	elif hud:
		hud.set_caddie_note(txt)


## Round 21: free play remembers whether you want the caddie's tips.
var caddie_tips := true


func _load_tips() -> bool:
	return load_tips_setting()


## Round 100: also on the Settings page.
static func load_tips_setting() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return true
	return bool(cfg.get_value("play", "tips", true))


static func save_tips_setting(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "tips", on)
	cfg.save(Championship.SETTINGS)


func _toggle_tips() -> void:
	caddie_tips = not caddie_tips
	sfx.play("ui_move", -6)
	if caddie_tips:
		hud.hint("Caddie tips on  (T to hide)")
		if state == S.AIM:
			_caddy_later()
	else:
		_caddy_token += 1
		_show_caddy("")
		hud.hint("Caddie tips off  (T to show)")
	if autoplay:
		return
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "tips", caddie_tips)
	cfg.save(Championship.SETTINGS)


## Lets a frame go by once this bit of work has taken about 4 ms.
func _spread() -> void:
	if Time.get_ticks_usec() - _work_us > 4000:
		await get_tree().process_frame
		_work_us = Time.get_ticks_usec()


func _caddy_advice() -> String:
	_work_us = Time.get_ticks_usec()
	var dist := _dist_to_pin()
	var from2 := Vector2(ball_pos.x, ball_pos.z)
	var to_pin := (layout.pin - from2).normalized()
	var right := HoleLayout.right_of(to_pin)
	var wv := Vector2(wind.x, wind.z) / 0.447       # mph
	var help := wv.dot(to_pin)                       # + = helping
	var cross := wv.dot(right)                       # + = blowing to the right
	var pin_h := world.terrain.height(layout.pin.x, layout.pin.y)
	var dy := pin_h - (ball_pos.y - BallPhysics.RADIUS)
	if club == Clubs.PUTTER or lie == HoleLayout.Surf.GREEN:
		return _caddy_putt(dist, from2, right, dy)
	var yds := roundi(dist * ShotMaker.YD)
	# Round 42: a tree in the way or a short-sided pin over sand changes
	# the shot, so the caddie says that first.
	var st := shot_type     # round 44: advice for the shot type you've picked
	var trouble: String = await _caddy_trouble(from2, aim_dir, to_pin, dist)
	if trouble != "":
		return "%d to the pin. %s" % [yds, trouble]
	# Shortest club that carries to the pin with this wind, lie and ground.
	var pick := -1
	var pick_carry := 0.0
	var longest := -1
	var far_c := -1          # round 46: the farthest-carrying club for this shot type
	var far_m := 0.0
	for i in range(Clubs.PUTTER - 1, -1, -1):
		if not Clubs.allowed(lie, i):
			continue
		longest = i
		if not ShotMaker.shot_type_ok(st, i):
			continue
		var c := _flat(_carry_with_wind(i, 1.0, to_pin, st))
		await _spread()
		if c > far_m:
			far_m = c
			far_c = i
		if c >= dist * 0.97:
			pick = i
			pick_carry = c
			break
	var lie_note := ""
	if lie_mod == "flier":
		lie_note = " from a flier lie"
	elif lie_mod == "divot":
		lie_note = " out of a divot"
	elif lie_mod == "sitting":
		lie_note = " sitting up in the rough"
	elif lie == HoleLayout.Surf.ROUGH:
		lie_note = " from the rough"
	elif lie == HoleLayout.Surf.SAND:
		lie_note = " plugged in the sand" if lie_mod == "buried" else " from the sand"
	elif lie == HoleLayout.Surf.WASTE:
		lie_note = " off the hardpan"
	if pick < 0 and st != 0 and far_c >= 0:
		# Round 46: the punch or flop you picked can't carry it from here.
		if st == ShotMaker.ShotType.PUNCH:
			return "%d to the pin%s. A punch won't carry it from here. Punch %s, about %d, and let it run up." % [yds, lie_note, _a_club(far_c), roundi(far_m * ShotMaker.YD)]
		return "%d to the pin%s. A flop won't carry it from here. The %s flops about %d; switch back to a full swing." % [yds, lie_note, CLUB_WORDS[far_c], roundi(far_m * ShotMaker.YD)]
	if pick < 0:
		# Out of range: a tee shot or a long second. Talk about the hole.
		var w := _wind_mph_words(help, cross)
		var c_name: String = CLUB_WORDS[club]
		var plan := ""
		if lie == HoleLayout.Surf.TEE and layout.par >= 4:
			# Round 21: read the bend from the hole itself, the same way
			# the hole card does, so the two never disagree.
			var shape := HoleIntroCard.shape_text(layout)
			var water: String = layout.spec.get("w", "")
			if shape == "DOGLEG LEFT":
				plan = "the fairway bends left"
			elif shape == "DOGLEG RIGHT":
				plan = "the fairway bends right"
			elif shape == "DOUBLE DOGLEG":
				plan = "it snakes both ways, keep it in the fairway"
			else:
				plan = "straight away, just find the fairway"
			if water == "side_l" or water == "side_r":
				plan += ", water down the %s" % ("left" if water == "side_l" else "right")
		elif lie == HoleLayout.Surf.SAND:
			# Round 21: no fairway wood out of a bunker. Name a sensible club.
			c_name = "sand wedge" if lie_mod == "buried" else "7-iron"
			plan = "just get it out" if lie_mod == "buried" else "pick it clean and get it back in play"
		else:
			if longest >= 0:
				c_name = CLUB_WORDS[longest]
			plan = "lay it up somewhere flat"
			var water2: String = layout.spec.get("w", "")
			if water2 == "front" or water2 == "creek":
				plan = "lay up short of the water"
		return "%d to the pin%s%s. %s, %s." % [yds, lie_note, w, _cap(c_name), plan]
	var listed := float(ShotMaker.carry_yards(pick, lie, lie_mod)) / ShotMaker.YD
	var plays := roundi(yds * listed / maxf(pick_carry, 1.0))
	# Power that carries the pin with the wind, found the same way the
	# game finds the flag on the power bar (halving the gap 7 times).
	var lo := 0.0
	var hi := 1.0
	for k in 7:
		var mid := (lo + hi) * 0.5
		var cm := _flat(_carry_with_wind(pick, mid, to_pin, st))
		await _spread()
		if cm < dist:
			lo = mid
		else:
			hi = mid
	var pw := (lo + hi) * 0.5
	var land := _carry_with_wind(pick, pw, to_pin, st)
	var drift := Vector2(land.x - from2.x, land.z - from2.y).dot(right)   # + = lands right
	var why: Array = []
	if help < -2.5:
		why.append("into the wind")
	elif help > 2.5:
		why.append("downwind")
	if dy > 2.5:
		why.append("uphill")
	elif dy < -2.5:
		why.append("downhill")
	var head := "%d to the pin%s" % [yds, lie_note]
	if absi(plays - yds) <= 3:
		head += ", plays about that"
	else:
		head += ", plays %d" % plays
		if not why.is_empty():
			head += " " + " and ".join(why)
	var strength := "Full" if pw >= 0.96 else ("Smooth" if pw >= 0.85 else "Easy")
	var tip := "%s %s" % [strength, CLUB_WORDS[pick]]
	if st == ShotMaker.ShotType.PUNCH:
		tip = "Punch %s" % _a_club(pick)       # round 44: name the shot you picked
	elif st == ShotMaker.ShotType.FLOP:
		tip = "Flop the %s" % CLUB_WORDS[pick]
	if pw < 0.96:
		tip += ", about %d%%" % roundi(pw * 100.0)
	var aim := ""
	var drift_yd := roundi(absf(drift) * ShotMaker.YD)
	if drift_yd >= 3:
		aim = " Aim %d yards %s, the wind moves it." % [drift_yd, "left" if drift > 0.0 else "right"]
	return "%s. %s.%s" % [head, tip, aim]


## Round 42: trouble the caddie calls out before the yardage plan.
## - No room to swing (a trunk or branches where you stand or swing back):
##   suggest the unplayable drop.
## - Branches across the normal flight: suggest a punch with a club that
##   keeps it under them, if one does.
## - A bunker between the ball and a pin tucked just behind it, close in:
##   suggest a flop with the lob wedge.
func _caddy_trouble(from2: Vector2, aim: Vector2, to_pin: Vector2, dist: float) -> String:
	if lie == HoleLayout.Surf.TEE or lie == HoleLayout.Surf.GREEN or club == Clubs.PUTTER:
		return ""
	var g := world.terrain.height(from2.x, from2.y)
	# Room to stand and swing.
	var blocked := 0
	var stance := from2 - aim.orthogonal() * 0.75
	var sh := world.terrain.height(stance.x, stance.y)
	for y in [0.5, 1.2, 1.7]:
		if not world.tree_hit(Vector3(stance.x, sh + float(y), stance.y)).is_empty():
			blocked += 1
	for b in [0.5, 1.0]:
		var bp: Vector2 = from2 - aim * float(b)
		var bh := world.terrain.height(bp.x, bp.y)
		for y in [0.6, 1.3]:
			if not world.tree_hit(Vector3(bp.x, bh + float(y), bp.y)).is_empty():
				blocked += 1
	if blocked >= 2:
		return "No room to swing here. Take an unplayable (U) and drop clear for a stroke."
	# Branches across the flight, along the line you're aiming (which on a
	# long hole follows the fairway, not the straight line to the pin).
	# Once you've picked a punch that gets under them, nothing to add.
	if shot_type == ShotMaker.ShotType.PUNCH and _flight_clear(club, ShotMaker.ShotType.PUNCH, aim, dist):
		return ""
	if dist > 25.0 and not _flight_clear(club, 0, aim, dist):
		await _spread()
		for c in [club, club - 1, club - 2]:
			if c < 1 or not Clubs.allowed(lie, c):
				continue
			if _flight_clear(c, ShotMaker.ShotType.PUNCH, aim, dist):
				return "Branches in the way. Punch %s under them (F), it'll run out." % _a_club(c)
			await _spread()
		return "Branches in the way. Keep it low with a punch (F), or chip out to the fairway."
	# A pin tucked just over a bunker, close in.
	if shot_type != ShotMaker.ShotType.FLOP and dist > 12.0 and dist < 45.0 and lie != HoleLayout.Surf.SAND and Clubs.allowed(lie, 12):
		var last_sand := -1.0
		var t := 1.0
		while t < dist - 1.0:
			var q := from2 + to_pin * t
			if layout.surface_at(q, world.terrain.height(q.x, q.y)) == HoleLayout.Surf.SAND:
				last_sand = t
			t += 0.75
		if last_sand > 0.0 and dist - last_sand < 9.0:
			return "Bunker in the way and the pin's tucked behind it. Flop it with the lob wedge (F)."
	return ""


## Whether a shot with this club and type, hit to carry about `dist` (or
## as far as it goes), stays out of the trees for the first two thirds of
## its flight.
func _flight_clear(c: int, st: int, dir: Vector2, dist: float) -> bool:
	var full := ShotMaker.params(c, 1.0, lie, 0, 0.0, 0, 0, Vector2.ZERO, lie_mod, st)
	var r := BallPhysics.predict(world, ball_pos, dir, full["speed"], full["launch"], full["spin"], 0.0, Vector3.ZERO, 0.0)
	var carry := Vector2(r["carry"].x - ball_pos.x, r["carry"].z - ball_pos.z).length()
	var sp := full
	if carry > dist * 1.05:
		var pw := clampf(sqrt(dist / maxf(carry, 1.0)), 0.3, 1.0)
		sp = ShotMaker.params(c, pw, lie, 0, 0.0, 0, 0, Vector2.ZERO, lie_mod, st)
		r = BallPhysics.predict(world, ball_pos, dir, sp["speed"], sp["launch"], sp["spin"], 0.0, Vector3.ZERO, 0.0)
	var pts: PackedVector3Array = r["points"]
	var n := int(pts.size() * 0.67)
	for i in range(1, n):
		if not world.tree_hit(pts[i]).is_empty():
			return false
	return true


func _a_club(c: int) -> String:
	var w: String = CLUB_WORDS[c]
	return ("an " if w.begins_with("8") else "a ") + w


func _cap(t: String) -> String:
	return t.substr(0, 1).to_upper() + t.substr(1)


func _wind_mph_words(help: float, cross: float) -> String:
	var mph := Vector2(help, cross).length()
	if mph < 3.0:
		return ", hardly any wind"
	if absf(help) >= absf(cross) * 0.8:
		return ", %d mph %s" % [roundi(mph), "into you" if help < 0.0 else "helping"]
	return ", %d mph off the %s" % [roundi(mph), "left" if cross > 0.0 else "right"]


func _caddy_putt(dist: float, from2: Vector2, right: Vector2, dy: float) -> String:
	var ft := maxi(roundi(dist * 3.281), 1)
	if ft <= 2:
		return "Tap-in. Knock it in."
	var mid := from2.lerp(layout.pin, 0.5)
	var n := world.terrain.normal(mid.x, mid.y)
	var side := Vector2(n.x, n.z).dot(right)     # the slope pulls this way: + = right
	var slope := "flat"
	if dy > 0.12:
		slope = "uphill"
	elif dy > 0.04:
		slope = "slightly uphill"
	elif dy < -0.12:
		slope = "downhill"
	elif dy < -0.04:
		slope = "slightly downhill"
	var brk := "straight"
	if absf(side) >= 0.012:
		brk = "breaks %s" % ("right" if side > 0.0 else "left")
	elif absf(side) >= 0.005:
		brk = "a touch %s" % ("right" if side > 0.0 else "left")
	var tip := "Firm enough to hold the line."
	if dist > 18.0:
		tip = "Just lag it close."
	elif dy > 0.12:
		tip = "Be firm, it'll hold up."
	elif dy < -0.12:
		tip = "Gentle, let it die in."
	if lie == HoleLayout.Surf.FRINGE:
		tip = "From the fringe, give it a bit extra."
	return "%d ft, %s, %s. %s" % [ft, slope, brk, tip]


# ---------------------------------------------------------------------------
# Round 66: Free roam. You drive a golf cart round the hole (CartDrive), pull
# up at the tee or by your ball and press Space to play the shot, then drive
# on. N goes to the next hole whenever you like. Nothing counts for records.
# ---------------------------------------------------------------------------

const ROAM_REACH := 14.0         # how close the cart has to be to play the ball
var cart: CartDrive = null
var cart_v = null                 # CourseLife.Vehicle drawn for the cart
var _roam_done := false           # the current hole is finished
var _roam_hint_t := 0.0
var _roam_hint := ""
var _auto_stuck := 0.0            # autoplay: time without getting closer
var _auto_best := 1e9
var _auto_back := 0.0


func _roam_start_hole() -> void:
	_roam_done = false
	_spawn_cart()
	var h: int = holes[hole_k]
	hud.toast("Hole %d  ·  %s" % [h + 1, course["holes"][h]["n"]], "Par %d  ·  %d yards  ·  drive up to the tee to play" % [layout.par, _hole_yards], Hud.TEXT, 3.2)
	_auto_drive = false
	_auto_parked = false
	_enter_drive()
	cam.snap()
	# Round 82: the cart path and your cart on the minimap.
	hud.minimap.set_path(cart.path_line)
	_minimap_cart()


## The cart starts at the near end of the hole's cart path, by the tee,
## pointing along it; a hole without a path gets it beside the tee.
func _spawn_cart() -> void:
	var line: PackedVector2Array = world.furniture.path_line if world.furniture else PackedVector2Array()
	var at := layout.tee_pos + HoleLayout.right_of(layout.route_dir(0.0)) * 9.0
	var face := layout.route_dir(0.0)
	if line.size() >= 4:
		at = line[0]
		face = (line[3] - line[0]).normalized()
	cart = CartDrive.new(world, at, face)
	cart.path_line = line
	cart.more_paths = world.furniture.extra_paths if world.furniture else []
	cart.extra_block = _cart_extra_block
	# Round 111: the golfer at the wheel in his own colours, and his caddie
	# beside him when he has one (a championship).
	var outfits := [GOLFER_OUTFIT]
	if caddy3d and is_instance_valid(caddy3d):
		outfits.append(CADDIE_OUTFIT)
	cart_v = _life.player_cart(cart.xf(), outfits) if _life else null
	_auto_best = 1e9
	_auto_stuck = 0.0
	_auto_back = 0.0


## What of the course's life or furniture is in the cart's way at q (its
## front), or "". Round 97: the practice green and the upright furniture
## (benches, signs, posts) stop it as the greens and the clubhouse do.
func _cart_extra_block(q: Vector2) -> String:
	var e := ""
	if _life and is_instance_valid(_life):
		e = _life.cart_blocked(q, cart_v)
	if e == "" and world and world.furniture:
		e = world.furniture.cart_blocked(q)
	return e


func _enter_drive() -> void:
	golfer.finish_walk()
	_set_state(S.DRIVE)
	_crowd_quiet(false)
	if golfer.visible:
		_cart_seat_sound()     # round 72: climbing in
	golfer.visible = false
	vis.hide_aim()
	vis.tracer_alpha = 0.0
	hud.set_focus(Hud.Focus.DRIVE)
	cam.water_y = -1e6
	var far := cam.global_position.distance_to(cart.pos3()) > 60.0 or cam.in_shot_view()
	cam.start_drive(cart.xf(), cart.speed)
	if far and state_t >= 0.0 and world != null:
		# Back to a cart far from where the ball finished: cut, don't swoop.
		cam.snap()
		hud.dip.visible = true
		hud.dip.modulate.a = 1.0
		hud.dip_to(0.0, DIP_IN)
	_cart_riders(true)
	_roam_hint = ""
	_roam_hint_t = 0.0
	_block_input(0.3)


func _drive_update(dt: float) -> void:
	var throttle := 0.0
	var turn := 0.0
	if _riding:
		var r := _ride_pilot(dt)
		throttle = r.x
		turn = r.y
	elif autoplay:
		var r := _autopilot(dt)
		throttle = r.x
		turn = r.y
	elif _map and _map.visible:
		_auto_drive = false     # round 82: the cart rolls to a stop while you look at the map
	else:
		throttle = Input.get_action_strength("spin_up") + Input.get_action_strength("shape_fade") - Input.get_action_strength("spin_down") - Input.get_action_strength("shape_draw")
		turn = Input.get_action_strength("aim_left") - Input.get_action_strength("aim_right")
		# Round 82: hold G (RB) and the cart drives itself to your ball
		# along the cart path; touch the pedals or the wheel, or let go,
		# and it's yours again.
		var want := roam and not _roam_done and Input.is_action_pressed("cart_auto")
		if want and absf(throttle) < 0.2 and absf(turn) < 0.2 and not _auto_parked:
			var r := _cart_auto(dt)
			throttle = r.x
			turn = r.y
		else:
			if _auto_drive:
				_auto_drive = false
				_roam_hint_t = 0.0
			if not want:
				_auto_parked = false
		if Input.is_action_just_pressed("horn"):
			_honk()
	_horn_t = maxf(0.0, _horn_t - dt)
	var was_blocked := cart.blocked_by
	var was_speed := cart.speed
	cart.step(dt, clampf(throttle, -1.0, 1.0), clampf(turn, -1.0, 1.0), false)
	_cart_throttle = throttle
	if cart.blocked_by != "" and was_blocked == "" and absf(was_speed) > 1.0:
		_cart_hit(cart.blocked_by, absf(was_speed))
	if cart_v:
		cart_v.xf = cart.xf()
	cam.cart_xf = cart.xf()
	cam.cart_speed = cart.speed
	if roam:
		_drove_m += absf(cart.speed) * minf(dt, 0.05)
		_mm_t -= dt
		if _mm_t <= 0.0:
			_mm_t = 0.1
			_minimap_cart()
	_engine_sound(dt)
	var near := _cart_to_ball() < _reach() and not _roam_done
	_roam_hint_t -= dt
	if _roam_hint_t <= 0.0:
		_roam_hint_t = 0.25
		var t := "Space~A|Skip the ride" if _riding else _drive_hint(near)
		if t != _roam_hint:
			_roam_hint = t
			hud.hint(t)
	var press := _take_press() >= 0
	if _map and _map.visible:
		press = false
	if _riding:
		_ride_check(press)
		return
	if near and (press or (autoplay and absf(cart.speed) < 0.3)) or (autoplay and not _roam_done and state_t > 40.0):
		_leave_cart()
	elif _roam_done and autoplay and state_t > 1.0:
		_roam_next()


## How close the cart has to be before you can walk to the ball: on or by
## a green, in a bunker, or wherever the cart has just been stopped short
## (trees, a slope, water) you park and walk further.
func _reach() -> float:
	var sf := ball.surface_at(ball_pos)
	if sf in [HoleLayout.Surf.GREEN, HoleLayout.Surf.FRINGE, HoleLayout.Surf.SAND, HoleLayout.Surf.COLLECTION]:
		return 36.0
	if cart.blocked_by != "":
		return 40.0
	return ROAM_REACH


func _cart_to_ball() -> float:
	return cart.pos.distance_to(Vector2(ball_pos.x, ball_pos.z))


## Round 110: one line of news (why the cart stopped, or how far the
## ball is) and at most three prompts.
func _drive_hint(near: bool) -> String:
	var why := ""
	match cart.blocked_by:
		"green", "bunker":
			why = "Carts stay off the greens and bunkers"
		"water":
			why = "Too wet for the cart"
		"tree", "clubhouse", "cart", "person", "bench", "sign", "ball washer", "post":
			why = "Mind the %s" % cart.blocked_by
		"furniture":
			why = "Mind the tee furniture"
		"slope":
			why = "Too steep for the cart"
		"edge":
			why = "That's the edge of the course"
	if _roam_done:
		return (why if why != "" else "Hole finished") + "   ·   N~Y|Next hole   ·   M~L3|Course map"
	if near:
		var go := "Space~A|Tee off" if strokes == 0 else "Space~A|Walk to your ball"
		return (why + "   ·   " + go) if why != "" else (go if strokes == 0 else _ball_words() + "   ·   " + go)
	var d := _cart_to_ball()
	if _auto_drive:
		return "Driving to your ball, %d yds   ·   G~RB|Let go to steer" % roundi(d * ShotMaker.YD)
	var news := why if why != "" else "Ball %d yds" % roundi(d * ShotMaker.YD)
	# Round 82: the driving keys until you've got going, then the map.
	if _drove_m < 60.0:
		return news + "   ·   W/S~RT/LT|Drive   ·   A/D~Left stick|Steer   ·   Hold G~Hold RB|Drive to ball"
	return news + "   ·   Hold G~Hold RB|Drive to ball   ·   M~L3|Map   ·   N~Y|Next hole"


func _ball_words() -> String:
	var d := _dist_to_pin()
	return ("%d ft to the pin" % roundi(d * 3.281)) if d < 30.0 else ("%d yds to the pin" % roundi(d * ShotMaker.YD))


## Round 72: the cart's sounds (scripts/sfx.gd cart_drive): the electric
## motor's whine rising with speed, the tyres on grass or on the paved path,
## the beeper in reverse, a short brake squeal when it is pulled up hard from speed, and a thump
## with the clubs rattling in the bag when it runs into something.
var _cart_throttle := 0.0
var _cart_paved := false
var _cart_paved_t := 0.0
var _brake_from := 0.0      # fastest speed in the current hard stop, m/s


func _engine_sound(dt: float) -> void:
	var k := clampf(absf(cart.speed) / CartDrive.TOP, 0.0, 1.0) if state == S.DRIVE else 0.0
	_cart_paved_t -= dt
	if _cart_paved_t <= 0.0:
		_cart_paved_t = 0.2
		_cart_paved = cart.on_paving()
	sfx.cart_drive(k, _cart_paved, clampf(absf(_cart_throttle), 0.0, 1.0), dt, state == S.DRIVE and cart.speed < -0.3)
	# The brakes: pressing against the way the cart is rolling.
	var braking := _cart_throttle * signf(cart.speed) < -0.3 and absf(cart.speed) > 0.2
	if braking:
		_brake_from = maxf(_brake_from, absf(cart.speed))
	elif absf(cart.speed) < 0.5 and _brake_from > 2.5:
		sfx.play("cart_brake", lerpf(-24.0, -15.0, clampf((_brake_from - 2.5) / 4.0, 0.0, 1.0)), randf_range(0.95, 1.05))
		_brake_from = 0.0
	elif not braking and absf(cart.speed) > 0.5:
		_brake_from = 0.0


## The cart ran into something at speed (m/s): a thump and the bag's
## clubs rattling for a tree, the clubhouse or another cart; a quick stop
## with a squeal at a green, a bunker, water, a slope or a person.
func _cart_hit(what: String, speed: float) -> void:
	var k := clampf(speed / CartDrive.TOP, 0.0, 1.0)
	if what in ["tree", "clubhouse", "cart", "bench", "sign", "ball washer", "post", "furniture"]:
		sfx.play("cart_bump", lerpf(-20.0, -10.0, k), randf_range(0.94, 1.06))
	elif speed > 2.5:
		sfx.play("cart_brake", lerpf(-22.0, -15.0, k), randf_range(0.95, 1.05))
	_brake_from = 0.0


## Getting in or out of the cart: the seat creaks and the springs settle.
func _cart_seat_sound() -> void:
	sfx.play("cart_seat", -15.0, randf_range(0.94, 1.06))


func _leave_cart() -> void:
	_auto_drive = false
	_auto_parked = false
	if roam:
		_minimap_cart()
	cart.speed = 0.0
	_cart_riders(false)
	sfx.cart_stop()
	_cart_seat_sound()
	golfer.visible = true
	_after_result()


func _roam_after_shot() -> void:
	if _cart_to_ball() < 9.0:
		_after_result()
	else:
		_enter_drive()


func _roam_hole_over() -> void:
	_open_scorecard(false)
	hud.intro_card.dismiss()
	_roam_done = true
	_enter_drive()
	# Round 82: how the session is going.
	var ss := _session()
	var sub := "%d strokes (%s)" % [int(ss["strokes"]), Hud.to_par_text(int(ss["to_par"]))]
	if int(ss["best_k"]) >= 0:
		sub += "   ·   best: hole %d, %s" % [holes[int(ss["best_k"])] + 1, CourseMap._rel_word(int(ss["best_rel"])).to_lower()]
	sub += "   ·   %s in the cart" % CourseMap._miles_text(_drove_m).to_lower()
	hud.toast("%d hole%s played this session" % [int(ss["played"]), "" if int(ss["played"]) == 1 else "s"], sub, Hud.TEXT, 3.6)


func _roam_next() -> void:
	_roam_go((hole_k + 1) % holes.size())


## Round 82: off to the k-th hole of the round (the next one, or one
## picked on the course map), starting in the cart by its tee.
func _roam_go(k: int) -> void:
	if _map:
		_map.close()
	_open_scorecard(false)
	hud.intro_card.dismiss()
	sfx.cart_stop()
	_auto_drive = false
	cart = null
	cart_v = null
	hole_k = k
	load_hole()


# ---------------------------------------------------------------------------
# Round 82: Free roam extras. The course map (M), the horn (B), the cart
# driving itself to your ball while G is held, your cart and the cart path
# on the minimap, and the session's tally (holes, strokes, best hole, how
# far you've driven). Free roam still counts nothing for records.
# ---------------------------------------------------------------------------

var _map: CourseMap = null
var _drove_m := 0.0               # metres driven in the cart this session
var _mm_t := 0.0
var _horn_t := 0.0
var _auto_drive := false          # the cart is driving itself to the ball
var _auto_parked := false         # it got there (or gave up): G again after letting go
var _auto_tries := 0
var honks := 0                    # how many times the horn sounded (tests)


func _open_map() -> void:
	if _map == null:
		_map = CourseMap.new()
		_map.name = "CourseMap"
		_map.hud = hud
		_map.sfx = sfx
		hud.root.add_child(_map)
		_map.picked.connect(_roam_pick)
		_map.closed.connect(func() -> void: _block_input(0.25))
	var cards: Array = []
	for i in holes.size():
		var h: int = holes[i]
		var spec: Dictionary = course["holes"][h]
		cards.append({"spec": spec, "hole": h, "yards": int(spec["y"]), "score": scores[i]})
	_map.open(course_i, String(course["name"]), cards, hole_k, _session())
	sfx.play("ui_select", -8)
	_block_input(0.2)


func _roam_pick(k: int) -> void:
	sfx.play("ui_select", -6)
	_roam_go(k)


## The session so far: holes finished (a hole played twice counts its
## latest score), strokes and strokes against par, the best hole against
## its par, and the distance driven in the cart.
func _session() -> Dictionary:
	var played := 0
	var total := 0
	var rel_sum := 0
	var best_k := -1
	var best_rel := 99
	for i in holes.size():
		if scores[i] == null:
			continue
		var rel := int(scores[i]) - int(course["holes"][holes[i]]["p"])
		played += 1
		total += int(scores[i])
		rel_sum += rel
		if rel < best_rel:
			best_rel = rel
			best_k = i
	return {"played": played, "strokes": total, "to_par": rel_sum, "best_k": best_k, "best_rel": best_rel, "drove_m": _drove_m}


## The horn: a short double beep, and people nearby look round (anyone
## right in front of the cart steps aside). Returns how many reacted, or
## -1 if it was pressed again too soon.
func _honk() -> int:
	if _horn_t > 0.0 or cart == null:
		return -1
	_horn_t = 0.55
	honks += 1
	sfx.play("cart_horn", -9.0, randf_range(0.98, 1.02))
	if _life and is_instance_valid(_life) and _life.has_method("honk"):
		return int(_life.honk(cart.pos, cart.forward()))
	return 0


## The way to the ball for the cart to drive itself: from where it is,
## along the cart path (as a ride does) to beside the ball.
func _auto_route() -> PackedVector2Array:
	var plan := _ride_plan()
	var pts := PackedVector2Array([cart.pos])
	for q in plan:
		if pts.size() == 1 and q.distance_to(cart.pos) < 5.0:
			continue
		pts.append(q)
	if pts.size() < 2 and plan.size() > 0:
		pts.append(plan[plan.size() - 1])
	# A ride parks on the path and you walk the rest; in Free roam the cart
	# has to be within reach of the ball, so carry on across the grass
	# toward it where the ground allows (never onto a green, into sand or
	# water, or through a tree).
	var bp := Vector2(ball_pos.x, ball_pos.z)
	var end := pts[pts.size() - 1]
	var gap := end.distance_to(bp)
	if gap > ROAM_REACH * 0.75:
		var dir := (bp - end) / gap
		var d := 3.0
		while d < gap - 7.0:
			var q := end + dir * d
			var h := world.terrain.height(q.x, q.y)
			var sf := layout.surface_at(q, h)
			if sf in [HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.WATER, HoleLayout.Surf.FRINGE] or not world.tree_hit(Vector3(q.x, h + 0.7, q.y)).is_empty():
				break
			d += 3.0
		if d > 3.0:
			pts.append(end + dir * (d - 3.0))
	return pts


## One step of driving itself (throttle, turn): the ride's pilot at full
## speed on the straights, easing off in the bends; backing up and trying
## again when something is in the way, and giving up after a few tries.
func _cart_auto(dt: float) -> Vector2:
	if not _auto_drive:
		_auto_drive = true
		_ride_pts = _auto_route()
		_ride_i = 1
		_auto_best = 1e9
		_auto_stuck = 0.0
		_auto_back = 0.0
		_auto_tries = 0
		_roam_hint_t = 0.0
	if _ride_pts.size() < 2:
		_auto_end(false)
		return Vector2.ZERO
	var left := cart.pos.distance_to(_ride_pts[_ride_pts.size() - 1])
	if (left < 2.2 and absf(cart.speed) < 0.6) or (_cart_to_ball() < _reach() and absf(cart.speed) < 0.6 and _ride_i >= _ride_pts.size() - 1):
		_auto_end(true)
		return Vector2(-1.0, 0.0)
	if left < _auto_best - 0.4:
		_auto_best = left
		_auto_stuck = 0.0
	else:
		_auto_stuck += dt
	if _auto_stuck > 2.0:
		_auto_tries += 1
		_auto_stuck = 0.0
		_auto_best = left
		_auto_back = 1.3
		if _auto_tries > 4:
			_auto_end(false)
			return Vector2.ZERO
	var r := _ride_pilot(dt)
	if _auto_back > 0.0:
		_auto_back -= dt
		return Vector2(-0.8, -r.y)
	if r.x > 0.0:
		r.x = minf(r.x / 0.85, 1.0) * lerpf(1.0, 0.5, absf(r.y))
	return r


func _auto_end(arrived: bool) -> void:
	_auto_drive = false
	_auto_parked = true
	_roam_hint_t = 0.0
	if not arrived:
		hud.toast("Can't get through", "Take the wheel: W/S drive, A/D steer", Hud.DIM, 2.4)


## Your cart on the minimap, and the way ahead while it drives itself.
func _minimap_cart() -> void:
	var mm := hud.minimap
	mm.show_cart = cart != null
	if cart == null:
		return
	mm.cart = cart.pos
	mm.cart_dir = cart.forward()
	var ahead := PackedVector2Array()
	if _auto_drive:
		for i in range(_ride_i, _ride_pts.size()):
			ahead.append(_ride_pts[i])
	mm.ahead = ahead
	mm.queue_redraw()


## Autoplay (tests): drive at the ball, backing off and turning when stuck.
## Returns (throttle, turn).
func _autopilot(dt: float) -> Vector2:
	var to := Vector2(ball_pos.x, ball_pos.z) - cart.pos
	var d := to.length()
	if d < _auto_best - 0.5:
		_auto_best = d
		_auto_stuck = 0.0
	else:
		_auto_stuck += dt
	if _auto_stuck > 2.5:
		_auto_back = 1.6
		_auto_stuck = 0.0
		_auto_best = d
	var f := cart.forward()
	var side := f.y * to.x - f.x * to.y       # >0: ball is to the left
	var turn := clampf(side / maxf(d, 1.0) * 3.0, -1.0, 1.0)
	if _auto_back > 0.0:
		_auto_back -= dt
		return Vector2(-0.8, -turn)
	return Vector2(clampf(d / 12.0, 0.25, 1.0), turn)


# ---------------------------------------------------------------------------
# Round 67: cart rides between shots (free play and match play, Settings).
# The cart waits by the tee; after a shot that goes a fair way the picture
# cuts to it pulling up near the ball along the cart path (or across the
# grass when the ball is far from the path), the driver parks, and you walk
# up and line up as before. Space skips the ride. Greens and bunkers stay
# off limits, so for a ball on the green the cart stops on the path by it.
# ---------------------------------------------------------------------------

var rides := false
var _riding := false
## Round 111: how much of a ride is shown (the last metres of the route,
## about eight seconds at the cart's pace; it was 32 m, a glimpse of some
## six seconds), the longest it may take, and how soon a press skips it (a
## second tap from hurrying the result on no longer skips it unseen).
const RIDE_SHOWN := 42.0
const RIDE_MAX_T := 12.0
const RIDE_SKIP_AFTER := 0.7
## Round 111: the seated riders' outfits (people shader palette numbers,
## see CourseLife._outfit: shirt + 32 * trousers, cap + 32 * skin + 256 *
## hair): the golfer's teal shirt, stone trousers and navy cap, and the
## caddie's white bib, khaki trousers and white cap.
const GOLFER_OUTFIT := Color(10 + 32 * 6, 1 + 32 * 2 + 256 * 0, 0.0, 0.0)
const CADDIE_OUTFIT := Color(0 + 32 * 0, 0 + 32 * 1 + 256 * 1, 0.0, 0.0)
var _ride_pts := PackedVector2Array()   # where the ride goes, the last point is where it parks
var _ride_i := 0
var _skip_ride := false


static func load_rides() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(Championship.SETTINGS) != OK:
		return true
	return bool(cfg.get_value("play", "rides", true))


static func save_rides(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("play", "rides", on)
	cfg.save(Championship.SETTINGS)


## Round 111: would you (not the computer) ride in this round? Free play,
## match play and championships for one player, when Settings says Ride
## (the default). Practice, Free roam (its own cart) and party rounds don't.
func rides_for_you() -> bool:
	return load_rides() and not practice and not roam and party_size <= 1


var rides_taken := 0     # round 111: counted for the tests
var rides_skipped := 0


## Round 111: the people in the cart shown (driving) or not (parked, or
## the cart waiting while you play).
func _cart_riders(on: bool) -> void:
	if cart_v == null:
		return
	for pr in cart_v.riders:
		pr.hidden = not on


## Worth a ride: the ball went far enough from the cart that you'd drive.
## (Round 111: nearer than this you walk, about 50 yards.)
func _ride_wanted() -> bool:
	# Round 121: rides only until the ball reaches the green; from the green,
	# its collar or the collection area round it you walk.
	var s := ball.surface
	if s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.FRINGE or s == HoleLayout.Surf.COLLECTION:
		return false
	return pending_result != "holed" and _cart_to_ball() > 45.0


## The cart parked a few metres from the ball, on the path if it runs
## close by, facing the hole (the start of a hole: by the tee).
func _park_cart_by_ball() -> void:
	var plan := _ride_plan()
	if plan.size() >= 2:
		var a := plan[plan.size() - 2]
		var b := plan[plan.size() - 1]
		cart.pos = b
		cart.yaw = atan2((b - a).x, (b - a).y)
		cart.speed = 0.0
		cart.settle_now()
		if cart_v:
			cart_v.xf = cart.xf()
		_cart_riders(false)


## The route for a ride to the ball: along the cart path from the point
## nearest the cart to the point nearest the ball, then (if the ball lies
## far from the path) across to it. The ride shown is only its last 30 m
## or so: the picture cuts to the cart already on its way.
func _ride_plan() -> PackedVector2Array:
	var line: PackedVector2Array = cart.path_line
	var bp := Vector2(ball_pos.x, ball_pos.z)
	var pts := PackedVector2Array()
	if line.size() >= 4:
		var ib := _nearest(line, bp)
		var ic := _nearest(line, cart.pos)
		var step := 1 if ib >= ic else -1
		var i := ic
		while i != ib:
			pts.append(line[i])
			i += step
		pts.append(line[ib])
		var gap := line[ib].distance_to(bp)
		if gap > 26.0:
			# Leave the path and cross toward the ball where the ground allows.
			var dir := (bp - line[ib]).normalized()
			var reach := gap - 9.0
			var d := 3.0
			while d < reach:
				var q := line[ib] + dir * d
				var h := world.terrain.height(q.x, q.y)
				var sf := layout.surface_at(q, h)
				if sf in [HoleLayout.Surf.GREEN, HoleLayout.Surf.SAND, HoleLayout.Surf.WATER, HoleLayout.Surf.FRINGE] or not world.tree_hit(Vector3(q.x, h + 0.7, q.y)).is_empty():
					break
				# Round 117: nor through a championship's gallery.
				if cam.crowd_at.is_valid() and cam.crowd_at.call(Vector3(q.x, h, q.y), 1.6):
					break
				pts.append(q)
				d += 3.0
		else:
			# Pull in a little past the point beside the ball, so it ends
			# up level with it rather than short.
			var nxt := clampi(ib + step * 2, 0, line.size() - 1)
			if nxt != ib:
				pts.append(line[nxt])
	else:
		var dir := (bp - cart.pos).normalized()
		pts.append(cart.pos)
		pts.append(bp - dir * 8.0 + Vector2(dir.y, -dir.x) * 4.0)
	return pts


static func _nearest(line: PackedVector2Array, p: Vector2) -> int:
	var best := 0
	var bd := 1e18
	for i in line.size():
		var d := line[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best


func _start_ride() -> void:
	var plan := _ride_plan()
	if plan.size() < 2:
		_after_result()
		return
	# Keep the last RIDE_SHOWN metres of the route; the cart starts there.
	var keep := PackedVector2Array([plan[plan.size() - 1]])
	var run := 0.0
	var i := plan.size() - 2
	while i >= 0 and run < RIDE_SHOWN:
		run += plan[i].distance_to(keep[0])
		keep.insert(0, plan[i])
		i -= 1
	_ride_pts = keep
	_ride_i = 1
	var a := keep[0]
	var b := keep[mini(1, keep.size() - 1)]
	cart.pos = a
	cart.yaw = atan2((b - a).x, (b - a).y)
	cart.speed = CartDrive.TOP * 0.8
	cart.settle_now()
	_riding = true
	_skip_ride = false
	rides_taken += 1
	golfer.visible = false
	if caddy3d and is_instance_valid(caddy3d):
		caddy3d.visible = false     # round 111: he rides beside you
	_enter_drive()
	cam.ride_view = true
	# Cut to it (a dip), not a long camera swoop from where the ball stopped.
	cam.snap()
	hud.dip.visible = true
	hud.dip.modulate.a = 1.0
	hud.dip_to(0.0, DIP_IN)


## Follows the ride's points; slows to park at the last one.
func _ride_pilot(_dt: float) -> Vector2:
	while _ride_i < _ride_pts.size() - 1 and cart.pos.distance_to(_ride_pts[_ride_i]) < 4.0:
		_ride_i += 1
	var target := _ride_pts[_ride_i]
	var to := target - cart.pos
	var f := cart.forward()
	var side := f.y * to.x - f.x * to.y
	var turn := clampf(side / maxf(to.length(), 1.0) * 2.5, -1.0, 1.0)
	var left := cart.pos.distance_to(_ride_pts[_ride_pts.size() - 1])
	var throttle := clampf(left / 10.0, 0.0, 0.85)
	if left < 1.6:
		throttle = -1.0
	return Vector2(throttle, turn)


func _ride_check(press: bool) -> void:
	var left := cart.pos.distance_to(_ride_pts[_ride_pts.size() - 1])
	var done := (left < 1.8 and absf(cart.speed) < 0.4) or cart.blocked_by != "" or state_t > RIDE_MAX_T
	if press and state_t > RIDE_SKIP_AFTER:
		_skip_ride = true
		done = true
	if not done:
		return
	_riding = false
	if _skip_ride:
		_park_cart_by_ball()
		rides_skipped += 1
	cart.speed = 0.0
	_cart_riders(false)
	if caddy3d and is_instance_valid(caddy3d):
		caddy3d.visible = true
	sfx.cart_stop()
	if not _skip_ride:
		_cart_seat_sound()
	golfer.visible = true
	if _skip_ride or cam.global_position.distance_to(ball_pos) > 60.0:
		_dipping = true
		hud.dip.visible = true
		hud.dip.modulate.a = 1.0
	_after_result()


# ---------------------------------------------------------------------------
# Round 71: the golfer walks up to his ball. Between shots he walks the last
# few metres (from the cart if there is one nearby, otherwise from behind
# along the line he came) and settles into his stance as the camera glides
# in behind him, instead of fading in at the ball. The walk starts as the
# ball stops, so it fits the time the result and the glide already take:
# nothing waits longer than before. No walk on the green, for a move of a
# few metres, a far drop (the dip and cut), or when the way is blocked by a
# tree, water, a bunker face, the cart, the caddie or anyone else.
# ---------------------------------------------------------------------------

const WALK_MIN := 1.2      # a shorter walk than this just fades in, as before
const WALK_MAX := 7.5
const WALK_TREE_GAP := 0.55  # metres kept from a trunk
var _walked_to := Vector3.INF  # the ball the last walk went to


func _walk_wanted(from_cart: bool) -> bool:
	if autoplay and not human_pace:
		return false
	if practice or golfer == null:
		return false
	if ball.surface_at(ball_pos) == HoleLayout.Surf.GREEN:
		return false
	var moved := Vector2(ball_pos.x - shot_from.x, ball_pos.z - shot_from.z).length()
	return moved >= 3.0 or (from_cart and strokes == 0)


## The cart's door (beside the driver's seat), if the cart is near the stance.
func _walk_door(st2: Vector2) -> Vector2:
	if cart == null:
		return Vector2.INF
	var door := cart.xf() * Vector3(1.1, 0.0, -0.12)
	var d2 := Vector2(door.x, door.z)
	return d2 if d2.distance_to(st2) < 30.0 else Vector2.INF


## As the ball stops: start walking to where the next shot will be played.
func _walk_early() -> void:
	if pending_result != "stopped" and pending_result != "water":
		return
	if roam or _dipping or state != S.RESULT:
		return
	if rides and cart != null and _ride_wanted():
		return
	if cam.global_position.distance_to(ball_pos) > 60.0:
		return      # (round 115: from the landing camera he still walks up)
	var keep := [club, lie, aim_dir, lie_mod]
	lie = ball.surface_at(ball_pos)
	if lie == HoleLayout.Surf.OOB or lie == HoleLayout.Surf.WATER:
		lie = HoleLayout.Surf.ROUGH
	lie_mod = ShotMaker.lie_mod_at(lie, ball_pos, ball != null and ball.plugged and ball.pos.distance_to(ball_pos) < 0.05)
	var near_green := layout.green_sdf(Vector2(ball_pos.x, ball_pos.z)) < 6.0
	club = ShotMaker.auto_club(_dist_to_pin(), lie, near_green, lie_mod)
	_default_aim()
	var ok := _walk_wanted(false)
	if ok:
		golfer.set_club(club)
		var xf := _stance_xf()
		var est := cam.glide_estimate(ball_pos, aim_dir, club == Clubs.PUTTER)
		_start_walk_xf(xf, result_wait + est - 0.3)
	club = keep[0]
	lie = keep[1]
	aim_dir = keep[2]
	lie_mod = keep[3]


## In _after_result: walk up now if there is time in the camera glide.
func _start_walk(budget: float) -> bool:
	var xf := _stance_xf()
	var from_cart := _walk_door(Vector2(xf.origin.x, xf.origin.z)) != Vector2.INF
	if not _walk_wanted(from_cart):
		return false
	return _start_walk_xf(xf, budget)


## Picks a clear straight approach to the stance xf that can be walked in
## `budget` seconds, and starts it. False if there is none.
func _start_walk_xf(xf: Transform3D, budget: float) -> bool:
	var lw := minf(Golfer.walk_dist_for(budget), WALK_MAX)
	if lw < WALK_MIN:
		return false
	var st2 := Vector2(xf.origin.x, xf.origin.z)
	var facing := Vector2(xf.basis.z.x, xf.basis.z.z).normalized()
	var src := _walk_door(st2)
	var from_cart := src != Vector2.INF
	if not from_cart:
		src = Vector2(shot_from.x, shot_from.z)
	var base := src - st2
	if base.length() < 0.5:
		return false
	base = base.normalized()
	var src_len := st2.distance_to(src) - 0.3
	var trunks := []
	for t in world.trunks:
		if Vector2(t.x, t.z).distance_to(st2) < lw + t.w + 2.0:
			trunks.append(Vector3(t.x, t.z, t.w))
	for len_k in [1.0, 0.7, 0.5]:
		var want: float = lw * len_k
		if want < WALK_MIN:
			break
		for deg in [0.0, 20.0, -20.0, 40.0, -40.0, 65.0, -65.0, 90.0, -90.0]:
			var dir := base.rotated(deg_to_rad(deg))
			if dir.dot(facing) > 0.35:
				continue   # from the ball's side: he'd walk over it
			var l := want
			if from_cart and deg == 0.0:
				l = minf(want, src_len)
			if l < WALK_MIN:
				continue
			var start := st2 + dir * (l + 0.3)
			if _walk_clear(start, st2, trunks):
				golfer.walk_to(xf, Vector3(start.x, xf.origin.y, start.y), ball_pos, world.terrain.height)
				_walked_to = ball_pos
				return true
	return false


## Is the straight walk from start to the stance st2 clear?
func _walk_clear(start: Vector2, st2: Vector2, trunks: Array) -> bool:
	var total := start.distance_to(st2)
	var h := (st2 - start) / maxf(total, 0.001)
	var ball2 := Vector2(ball_pos.x, ball_pos.z)
	var in_sand := ball.surface_at(ball_pos) == HoleLayout.Surf.SAND
	var cad_a := Vector2.INF
	var cad_b := Vector2.INF
	if caddy3d and is_instance_valid(caddy3d) and caddy3d.visible:
		cad_a = Vector2(caddy3d.global_position.x, caddy3d.global_position.z)
		var tg = caddy3d.get("_target")
		cad_b = Vector2(tg.x, tg.z) if tg is Vector3 else cad_a
	var n := int(ceil((total + 0.15) / 0.2))
	for i in n + 1:
		var q := start + h * minf(i * 0.2, total + 0.15)
		if not world.terrain.in_grid(q.x, q.y):
			return false
		var near := q.distance_to(st2) < 1.2
		for t in trunks:
			if Vector2(t.x, t.y).distance_to(q) < t.z + WALK_TREE_GAP:
				return false
		var gy := world.terrain.height(q.x, q.y)
		var sf := layout.surface_at(q, gy)
		if not near and (sf == HoleLayout.Surf.WATER or layout.water_level_at(q, gy) > -1e9):
			return false
		var steep := world.terrain.normal(q.x, q.y).y
		if sf == HoleLayout.Surf.SAND and not (in_sand and steep >= 0.86):
			return false
		if not near and steep < 0.8:
			return false
		if q.distance_to(ball2) < 0.45:
			return false
		if not near:
			var hit := world.tree_hit(Vector3(q.x, gy + 1.0, q.y))
			if not hit.is_empty():
				return false
		if cart != null:
			var f := cart.forward()
			var r := Vector2(f.y, -f.x)
			var dq := q - cart.pos
			if absf(dq.dot(f)) < CartDrive.HALF_L + 0.35 and absf(dq.dot(r)) < CartDrive.HALF_W + 0.35:
				return false
		if _life and is_instance_valid(_life) and _life.cart_blocked(q, cart_v) != "":
			return false
		if cad_a != Vector2.INF:
			var cp := Geometry2D.get_closest_point_to_segment(q, cad_a, cad_b)
			if cp.distance_to(q) < 0.75:
				return false
	return true
