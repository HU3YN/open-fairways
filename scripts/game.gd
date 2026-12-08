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

signal exit_to_menu

enum S { LOADING, FLYOVER, AIM, BACKSWING, RETURN, SWING, FLIGHT, RESULT, HOLE_DONE, ROUND_DONE }

const MAX_STROKES := 10
const FILL_TIME := 1.1      # seconds for the power marker to climb the whole bar
const NEEDLE_SPEED := 1.35  # how fast the marker comes back down (bars per second)
const MISS_AT := -0.2       # marker position where a missed tap becomes a mishit

var course_i := 0
var holes: Array[int] = []
var hole_k := 0               # index into holes
var scores: Array = []        # strokes per hole (null until played)
var quality := 1
var autoplay := false         # the game swings by itself (used for testing)
var round_title := ""

var course: Dictionary
var theme: Dictionary
var layout: HoleLayout
var world: HoleWorld
var env: WorldEnv
var golfer: Golfer
var cam: CameraRig
var vis: ShotVisuals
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


func setup(p_course: int, mode: int, p_quality: int) -> void:
	course_i = p_course
	quality = p_quality
	course = CourseCatalog.get_course(course_i)
	theme = course["theme"]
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
	add_child(golfer)
	golfer.impact.connect(_on_impact)
	env = WorldEnv.create(theme, quality)
	add_child(env)
	# Edge smoothing: 4x MSAA on High and Ultra; Ultra also smooths the thin
	# grass blades and leaf edges with alpha-to-coverage style screen AA.
	get_viewport().msaa_3d = Viewport.MSAA_4X if quality >= 1 else Viewport.MSAA_2X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality >= 2 else Viewport.SCREEN_SPACE_AA_DISABLED
	# Sharper sun shadows on Ultra (bigger shadow map).
	RenderingServer.directional_shadow_atlas_set_size(8192 if quality >= 2 else 4096, true)
	sfx.set_ambience(theme["ambience"])
	start_round()


func start_round() -> void:
	scores.clear()
	for i in holes.size():
		scores.append(null)
	hole_k = 0
	hud.show_end(false)
	load_hole()


# ---------------------------------------------------------------------------
# Loading a hole
# ---------------------------------------------------------------------------

func load_hole() -> void:
	_set_state(S.LOADING)
	var h: int = holes[hole_k]
	var spec: Dictionary = course["holes"][h]
	hud.show_scorecard(false)
	hud.show_play(false)
	hud.toast_t = 0.0
	hud.toast_box.modulate.a = 0.0
	hud.show_loading(course["name"].to_upper(), "Hole %d  ·  %s" % [h + 1, spec["n"]], "Par %d  ·  %d yards" % [spec["p"], spec["y"]])
	vis.hide_aim()
	vis.clear_tracer()
	vis.tracer_alpha = 0.0
	# Let the loading card draw before the (slow) build starts.
	await get_tree().process_frame
	await get_tree().process_frame
	if world:
		world.queue_free()
		world = null
	layout = HoleLayout.new(course_i, h)
	world = HoleWorld.create(layout, quality)
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	cam.terrain = world.terrain
	ball = BallPhysics.new(world)
	hole_rng.randomize()
	var wdir := Vector2.from_angle(hole_rng.randf() * TAU)
	wind_mph = hole_rng.randf_range(float(theme["wind_min"]), float(theme["wind_max"]))
	wind = Vector3(wdir.x, 0.0, wdir.y) * wind_mph * 0.447
	world.set_wind(wdir, wind_mph)
	strokes = 0
	var t := layout.tee_pos
	ball_pos = Vector3(t.x, world.terrain.height(t.x, t.y) + BallPhysics.RADIUS, t.y)
	shot_from = ball_pos
	hud.set_hole(h + 1, layout.par, layout.yards)
	hud.minimap.setup(layout, world.terrain)
	hud.minimap.flight = PackedVector2Array()
	_update_score_label()
	_new_shot()
	await get_tree().process_frame
	hud.hide_loading()
	hud.show_play(true)
	_start_flyover()


func _start_flyover() -> void:
	var gd := layout.green_dir
	var pin := _v3(layout.pin)
	var d0 := layout.route_dir(0.0)
	var pts: Array[Vector3] = []
	var looks: Array[Vector3] = []
	pts.append(pin + Vector3(gd.x, 0, gd.y) * 25.0 + Vector3.UP * 30.0)
	looks.append(pin)
	var L := layout.length_m
	for u in [0.7, 0.4]:
		var p := layout.route_point(L * u)
		pts.append(_v3(p) + Vector3.UP * 45.0)
		looks.append(_v3(layout.route_point(L * (u - 0.25))))
	var d3 := Vector3(aim_dir.x, 0, aim_dir.y)
	pts.append(ball_pos - Vector3(d0.x, 0, d0.y) * 10.0 + Vector3.UP * 7.0)
	looks.append(ball_pos + d3 * 20.0)
	var r3 := Vector3(-d3.z, 0.0, d3.x)
	pts.append(ball_pos - d3 * 5.6 + r3 * 0.9 + Vector3.UP * 1.95)
	looks.append(ball_pos + d3 * 30.0 + Vector3.UP * 2.5)
	cam.start_flyover(pts, looks, 5.0)
	_set_state(S.FLYOVER)
	hud.hint("Press Space to skip")
	golfer.visible = true
	vis.hide_aim()


func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, world.terrain.height(p.x, p.y), p.y)


# ---------------------------------------------------------------------------
# A new shot: choose club, aim and place the golfer
# ---------------------------------------------------------------------------

func _new_shot() -> void:
	lie = ball.surface_at(ball_pos)
	if lie == HoleLayout.Surf.OOB or lie == HoleLayout.Surf.WATER:
		lie = HoleLayout.Surf.ROUGH
	var dist := _dist_to_pin()
	var near_green := layout.green_sdf(Vector2(ball_pos.x, ball_pos.z)) < 6.0
	club = ShotMaker.auto_club(dist, lie, near_green)
	putt_range = Clubs.best_putt_range(dist)
	spin_mode = 0
	landing_view = false
	_default_aim()
	_place_golfer()
	preview_dirty = true
	pin_power = -1.0
	_update_club_hud()
	var on_green := lie == HoleLayout.Surf.GREEN
	world.set_grid(on_green or club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(dist + 4.0, 8.0))


func _dist_to_pin() -> float:
	return Vector2(ball_pos.x - layout.pin.x, ball_pos.z - layout.pin.y).length()


func _default_aim() -> void:
	var from := Vector2(ball_pos.x, ball_pos.z)
	var target := layout.pin
	if club != Clubs.PUTTER:
		var carry_m := ShotMaker.carry_yards(club, lie) / ShotMaker.YD
		target = layout.aim_point(from, carry_m)
	aim_dir = (target - from).normalized()


func _place_golfer() -> void:
	golfer.set_club(club)
	golfer.address()
	var target3 := Vector3(aim_dir.x, 0, aim_dir.y)
	var r := HoleLayout.right_of(aim_dir)
	var facing := Vector3(r.x, 0, r.y)
	var off := golfer.ball_offset()
	var p := ball_pos - facing * off - target3 * golfer.ball_local.x
	p.y = world.terrain.height(p.x, p.z)
	# Stand level with the ball if the ground slopes a lot.
	p.y = lerpf(p.y, ball_pos.y - BallPhysics.RADIUS, 0.5)
	golfer.global_transform = Transform3D(Basis(target3, Vector3.UP, facing), p)
	golfer.visible = true


func _update_club_hud() -> void:
	var c := Clubs.get_club(club)
	var lf := Clubs.lie_factor(lie, club)
	var ft := int(Clubs.PUTT_RANGES[putt_range] * 3.281)
	hud.set_club(c, ShotMaker.carry_yards(club, lie), lie, int(round(float(lf["power"]) * 100.0)), spin_mode, ft)
	golfer.set_club(club)


# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------

func _set_state(s: S) -> void:
	state = s
	state_t = 0.0


func _process(dt: float) -> void:
	if paused or state == S.LOADING:
		return
	state_t += dt
	match state:
		S.FLYOVER:
			if cam.flyover_done() or (state_t > 0.3 and Input.is_action_just_pressed("swing")) or autoplay:
				_enter_aim()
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
		S.RESULT:
			result_wait -= dt
			vis.fade_tracer(dt)
			if result_wait <= 0.0:
				_after_result()
		S.HOLE_DONE:
			if state_t > 4.0 or (state_t > 0.8 and Input.is_action_just_pressed("swing")) or (autoplay and state_t > 1.5):
				_next_hole()
	_update_pin_label()
	_update_wind_widget()
	vis.set_ball(ball_pos if state != S.FLIGHT else ball.pos)


func _enter_aim() -> void:
	_set_state(S.AIM)
	vis.tracer_alpha = 0.0
	cam.mode = CameraRig.Mode.AIM
	cam.set_aim(ball_pos, aim_dir, club == Clubs.PUTTER)
	if not help_shown_once and not autoplay:
		help_shown_once = true
		_toggle_help(true)
	_update_hint()
	preview_dirty = true


func _update_hint() -> void:
	if club == Clubs.PUTTER:
		hud.hint("Click to start, click to set power, click on the line   ·   A/D aim   ·   Q/E putt length   ·   H controls")
	else:
		hud.hint("Click to start, click to set power, click on the line   ·   A/D aim   ·   Q/E club   ·   W/S spin   ·   C landing view")


func _aim_update(dt: float) -> void:
	var turn := Input.get_axis("aim_left", "aim_right")
	if absf(turn) > 0.05:
		var rate := 0.22 if club == Clubs.PUTTER else 0.45
		aim_dir = aim_dir.rotated(turn * rate * dt)
		preview_dirty = true
		_place_golfer()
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
	if Input.is_action_just_pressed("landing_view") and club != Clubs.PUTTER:
		landing_view = not landing_view
		cam.mode = CameraRig.Mode.LANDING if landing_view else CameraRig.Mode.AIM
	cam.set_aim(ball_pos, aim_dir, club == Clubs.PUTTER)
	preview_t -= dt
	if preview_dirty and preview_t <= 0.0:
		_update_preview()
	if Input.is_action_just_pressed("swing") and not help_open and not scorecard_open:
		_start_backswing()
	if autoplay and state_t > 0.6:
		_auto_shot()


func _change_club(step: int) -> void:
	if club == Clubs.PUTTER and lie == HoleLayout.Surf.GREEN:
		putt_range = clampi(putt_range + step, 0, Clubs.PUTT_RANGES.size() - 1)
	else:
		var c := club
		for i in Clubs.count():
			c = (c + step + Clubs.count()) % Clubs.count()
			if Clubs.allowed(lie, c):
				break
		club = c
		if club == Clubs.PUTTER:
			putt_range = Clubs.best_putt_range(_dist_to_pin())
		_place_golfer()
	sfx.play("ui_move", -6)
	preview_dirty = true
	pin_power = -1.0
	_update_club_hud()
	_update_hint()
	world.set_grid(club == Clubs.PUTTER, Vector2(ball_pos.x, ball_pos.z), maxf(_dist_to_pin() + 4.0, 8.0))
	if club == Clubs.PUTTER and landing_view:
		landing_view = false
		cam.mode = CameraRig.Mode.AIM


func _update_preview() -> void:
	preview_dirty = false
	preview_t = 0.08
	var sp := ShotMaker.params(club, 1.0, lie, spin_mode, 0.0, putt_range)
	var dist := _dist_to_pin()
	if pin_power < 0.0:
		pin_power = ShotMaker.power_for(world, ball_pos, aim_dir, club, lie, spin_mode, dist, putt_range)
	hud.meter.pin_power = pin_power
	hud.meter.putter = club == Clubs.PUTTER
	if club == Clubs.PUTTER:
		vis.set_arc(PackedVector3Array(), ball_pos, 1.0, false)
		var pts := PackedVector3Array()
		var reach: float = minf(Clubs.PUTT_RANGES[putt_range], dist * 1.15 + 1.0)
		var n := int(reach / 0.4)
		for i in n + 1:
			var p := Vector2(ball_pos.x, ball_pos.z) + aim_dir * (0.3 + i * 0.4)
			pts.append(Vector3(p.x, world.terrain.height(p.x, p.y) + 0.02, p.y))
		vis.set_putt_line(pts)
		hud.minimap.show_land = false
		return
	vis.show_putt = false
	var r := BallPhysics.predict(world, ball_pos, aim_dir, sp["speed"], sp["launch"], sp["spin"], 0.0, Vector3.ZERO, 0.0)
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


# ---------------------------------------------------------------------------
# The swing
# ---------------------------------------------------------------------------

func _start_backswing() -> void:
	# First click: the power marker starts climbing the bar.
	_set_state(S.BACKSWING)
	power = 0.0
	power_dir = 1.0
	hud.meter.power = 0.0
	hud.meter.locked_power = -1.0
	hud.meter.needle = -1.0
	hud.meter.show_result = false
	golfer.begin_backswing()
	hud.hint("Click to set the power")
	if landing_view:
		landing_view = false
		cam.mode = CameraRig.Mode.AIM


func _backswing_update(dt: float) -> void:
	# The marker climbs to the top, then falls back to the bottom, and keeps
	# going up and down until you click. Missing the spot you wanted just
	# means waiting for it to come round again.
	power += power_dir * dt / FILL_TIME
	if power >= 1.0:
		power = 1.0
		power_dir = -1.0
	elif power <= 0.0:
		power = 0.0
		power_dir = 1.0
	hud.meter.power = power
	golfer.set_backswing(power)
	var clicked := Input.is_action_just_pressed("swing") and state_t > 0.05
	if autoplay:
		clicked = power_dir > 0.0 and power >= _auto_target_power()
	if clicked and power > 0.02:
		# Second click: power is locked and the marker drops toward the line.
		locked_power = power
		hud.meter.locked_power = power
		needle = power
		hud.meter.needle = needle
		_set_state(S.RETURN)
		hud.hint("Click when the marker hits the line")


func _return_update(dt: float) -> void:
	# The marker falls from the chosen power toward the line at the bottom.
	# Clicking above the line is early (the ball goes right), below it is
	# late (the ball goes left). No click at all is a bad mishit.
	var speed := NEEDLE_SPEED * (0.8 if club == Clubs.PUTTER else 1.0)
	needle -= dt * speed * (0.75 + 0.5 * locked_power)
	hud.meter.needle = needle
	var tapped := Input.is_action_just_pressed("swing")
	if autoplay:
		tapped = needle <= _auto_accuracy
	if tapped:
		accuracy = needle
		_begin_downswing()
	elif needle <= MISS_AT:
		accuracy = MISS_AT
		_begin_downswing()


func _begin_downswing() -> void:
	_set_state(S.SWING)
	hud.meter.accuracy = accuracy
	hud.meter.show_result = true
	var finish := 1.0 if locked_power > 0.6 else lerpf(0.45, 1.0, locked_power / 0.6)
	golfer.begin_downswing(finish)
	if club != Clubs.PUTTER and locked_power > 0.3:
		sfx.play("whoosh", -8.0 + locked_power * 4.0, 0.9 + locked_power * 0.2)
	hud.hint("")


func _on_impact() -> void:
	if state != S.SWING:
		return
	var sp := ShotMaker.params(club, locked_power, lie, spin_mode, accuracy, putt_range)
	var dir := ShotMaker.rotate_dir(aim_dir, sp["dir_deg"])
	shot_from = ball_pos
	strokes += 1
	ball.wind = wind if club != Clubs.PUTTER else Vector3.ZERO
	ball.launch(ball_pos, dir, sp["speed"], sp["launch"], sp["spin"], sp["side"])
	_play_hit_sound()
	if absf(accuracy) <= Hud.SwingMeter.ZONE and club != Clubs.PUTTER:
		sfx.play("perfect", -10)
	vis.hide_aim()
	vis.clear_tracer()
	world.set_grid(false, Vector2.ZERO)
	cam.ball = ball.pos
	cam.putting = club == Clubs.PUTTER
	cam.start_flight(ball.pos, dir)
	flight_track = PackedVector2Array([Vector2(ball_pos.x, ball_pos.z)])
	hud.minimap.show_land = false
	_update_score_label()
	_set_state(S.FLIGHT)
	last_bounce_sound = 0.0


func _play_hit_sound() -> void:
	var c := Clubs.get_club(club)
	var vol := lerpf(-12.0, 0.0, locked_power)
	if c["kind"] == "putter":
		sfx.play("hit_putt", lerpf(-14.0, -4.0, locked_power))
	elif lie == HoleLayout.Surf.SAND:
		sfx.play("hit_sand", vol)
	elif c["kind"] == "wood":
		sfx.play("hit_driver", vol, randf_range(0.97, 1.03))
	elif c["kind"] == "wedge":
		sfx.play("hit_wedge", vol, randf_range(0.97, 1.03))
	else:
		sfx.play("hit_iron", vol, randf_range(0.97, 1.03))


# ---------------------------------------------------------------------------
# Ball in motion
# ---------------------------------------------------------------------------

func _flight_update(dt: float) -> void:
	fast_forward = Input.is_action_pressed("swing") and state_t > 0.4
	var mult := 3.0 if fast_forward else 1.0
	if autoplay:
		mult = 4.0
	ball.step(dt * mult)
	cam.ball = ball.pos
	cam.ball_vel = ball.vel
	if ball.state == BallPhysics.State.FLYING:
		vis.add_tracer_point(ball.pos)
	var p2 := Vector2(ball.pos.x, ball.pos.z)
	if flight_track[-1].distance_to(p2) > 3.0:
		flight_track.append(p2)
		hud.minimap.flight = flight_track
		hud.minimap.ball = p2
		hud.minimap.queue_redraw()
	_handle_events()
	if not ball.is_moving():
		_on_ball_stopped()


func _handle_events() -> void:
	for e in ball.events:
		match e["type"]:
			"bounce":
				var sp: float = e["speed"]
				if sp > 1.5 and state_t - last_bounce_sound > 0.15:
					last_bounce_sound = state_t
					var s: int = e["surface"]
					var v := clampf(-24.0 + sp * 1.2, -24.0, -4.0)
					if s == HoleLayout.Surf.SAND:
						sfx.play("land_sand", v)
					elif s == HoleLayout.Surf.GREEN or s == HoleLayout.Surf.FRINGE:
						sfx.play("land_green", v)
					else:
						sfx.play("land_grass", v)
			"tree":
				sfx.play("tree_hit" if e.get("wood", false) else "leaves", -6)
			"water":
				sfx.play("splash", -4)
			"holed":
				sfx.play("cup", -2)
	ball.events.clear()


func _on_ball_stopped() -> void:
	var prev := ball_pos
	match ball.state:
		BallPhysics.State.HOLED:
			ball_pos = ball.pos
			_hole_finished(false)
			return
		BallPhysics.State.WATER:
			strokes += 1
			ball_pos = _drop_point(ball.last_dry, prev)
			pending_result = "water"
			hud.toast("Water hazard", "One-stroke penalty. Drop near where it crossed.", Hud.BAD, 2.8)
		BallPhysics.State.OOB:
			strokes += 1
			ball_pos = prev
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
			if club != Clubs.PUTTER:
				sub = "Carry %d  ·  Total %d yds  ·  %s" % [roundi(carry * ShotMaker.YD), roundi(total * ShotMaker.YD), dist_txt]
			hud.toast(HoleLayout.SURF_NAMES[s], sub, Hud.TEXT, 2.4)
	_update_score_label()
	if strokes >= MAX_STROKES:
		hud.toast("Picked up", "Maximum of %d strokes on a hole." % MAX_STROKES, Hud.DIM, 2.6)
		_hole_finished(true)
		return
	_set_state(S.RESULT)
	result_wait = 1.6 if pending_result == "stopped" else 2.6
	if autoplay:
		result_wait = 0.4


func _after_result() -> void:
	_new_shot()
	_enter_aim()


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
	_set_state(S.HOLE_DONE)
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
		hud.toast(title, "%d strokes  ·  Total %s" % [strokes, Hud.to_par_text(_to_par())], col, 3.6)
		if diff < 0:
			sfx.play("clap", -6)
		else:
			sfx.play("clap_small", -12)
	_update_score_label()
	hud.hint("Press Space to continue")
	if not autoplay:
		await get_tree().create_timer(1.6).timeout
		if state == S.HOLE_DONE:
			_open_scorecard(true)


func _next_hole() -> void:
	_open_scorecard(false)
	if hole_k + 1 >= holes.size():
		_round_done()
		return
	hole_k += 1
	load_hole()


func _round_done() -> void:
	_set_state(S.ROUND_DONE)
	hud.hint("")
	var data := _score_data()
	hud.show_end(true, data)
	cam.mode = CameraRig.Mode.ORBIT
	cam.orbit_center = _v3(layout.pin)
	cam.orbit_r = 45.0
	cam.orbit_h = 16.0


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
	return {"holes": rows, "total": total, "to_par": _to_par(), "title": round_title}


func _update_score_label() -> void:
	var played := 0
	for s in scores:
		if s != null:
			played += 1
	hud.set_shot(strokes + 1 if state != S.HOLE_DONE else strokes, _to_par(), played)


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

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if state == S.LOADING or state == S.ROUND_DONE:
		return
	if event.is_action_pressed("pause"):
		if help_open and not paused:
			_toggle_help(false)
		else:
			_set_paused(not paused)
		get_viewport().set_input_as_handled()
		return
	if paused:
		return
	if event.is_action_pressed("help"):
		_toggle_help(not help_open)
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


func _toggle_help(on: bool) -> void:
	help_open = on
	hud.show_help(on)


func _open_scorecard(on: bool) -> void:
	scorecard_open = on
	if on:
		var d := _score_data()
		d["title"] = course["name"]
		hud.show_scorecard(true, d)
	else:
		hud.show_scorecard(false)


func _set_paused(on: bool) -> void:
	paused = on
	get_tree().paused = on
	hud.show_pause(on)
	if on:
		_toggle_help(false)


func _on_menu(id: String) -> void:
	sfx.play("ui_select", -6)
	match id:
		"resume":
			_set_paused(false)
		"restart_hole":
			_set_paused(false)
			scores[hole_k] = null
			load_hole()
		"restart_round":
			_set_paused(false)
			start_round()
		"controls":
			_set_paused(false)
			_toggle_help(true)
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
