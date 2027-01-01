class_name Sfx
extends Node
## Plays the game's sound effects and the looping background ambience.
## All sounds are WAV files made by tools/make_sounds.py and the other
## tools/make_*_sounds.py generators (round 72: make_shot_sounds.py).

## (Round 72: the old hit_* strikes and land_sand are replaced by the
## strike_* and land_* sounds below, so they are no longer loaded.)
const NAMES := ["whoosh",
	"land_grass", "land_green", "tree_hit", "leaves", "splash", "cup",
	"clap", "clap_small", "ui_move", "ui_select", "perfect", "meter_tick", "lip", "land_hard", "pin",
	# Round 72 (tools/make_shot_sounds.py): strikes by club and contact, the
	# turf, landings by surface, and the player's cart.
	"strike_driver", "strike_wood", "strike_iron", "strike_wedge", "strike_putt", "strike_sand",
	"strike_thin", "strike_heavy", "turf_fairway", "turf_rough",
	"land_fairway", "land_rough", "land_bunker", "land_path", "tree_branch",
	"cart_brake", "cart_seat", "cart_bump",
	"cart_horn",   # round 82: the Free roam cart's horn
	# Round 113 (tools/make_moment_sounds.py): the ball rattling into the
	# cup, and a crisp layer for a flushed strike.
	"cup_rattle", "strike_pure"]

## Ambient bird calls for each course kind (WAVs made by tools/make_bird_sounds.py).
## A name listed twice is picked twice as often, a cheap way to weight the choice.
const BIRDS := {
	"coast": ["bird_gull", "bird_gull", "bird_gull_laugh", "bird_gull_laugh", "bird_robin", "bird_chirps"],
	"forest": ["bird_robin", "bird_trill", "bird_whistle", "bird_chirps"],
	"desert": ["bird_hawk", "bird_hawk", "bird_dove", "bird_dove", "bird_desert", "bird_desert", "bird_chirps"],
	# Round 96: the mountain course (Ironwood Ridge) has its own sound:
	# whistles and a hawk over the pines, fewer of the parkland's robins.
	"ridge": ["bird_whistle", "bird_whistle", "bird_hawk", "bird_trill", "bird_robin", "bird_chirps"],
}
## Seconds between bird calls: picked at random each time so it never sounds
## like a loop (round 96: by time of day, see BIRD_GAPS).

var streams := {}
var players: Array[AudioStreamPlayer] = []
var ambience: AudioStreamPlayer
var next_player := 0
var muted := false
## Birds get their own players, so a call never steals a player from a shot sound.
var bird_streams := {}
var bird_players: Array[AudioStreamPlayer] = []
var next_bird_player := 0
var bird_timer: Timer
var bird_kind := ""
var ambience_kind := ""
var ambience_file := ""   # round 96: the bed now playing (for the tests)

## Round 96: the time of day (0 Midday, 1 Morning, 2 Golden hour, as
## WorldEnv.LIGHTS) changes the birds and the day layer: a dawn chorus in
## the morning, insects in the heat of midday, crickets and only a few
## calls at golden hour. Set it before set_ambience().
var daypart := 0
## Seconds between bird calls [min, max] and their level [min, max] dB.
const BIRD_GAPS := [[4.0, 14.0], [2.2, 7.0], [7.0, 20.0]]
const BIRD_DB := [[-20.0, -14.0], [-18.0, -12.0], [-23.0, -16.0]]
## The bed itself: a little quieter early and late, when the air is still.
const BED_DB := [-14.0, -15.0, -16.5]
## The one day layer each course kind has at each time of day, with its
## level (0..1): [midday, morning, golden hour]. "" = none.
const DAY_LAYERS := {
	"coast": [["", 0.0], ["chorus", 0.5], ["crickets", 0.45]],
	"forest": [["meadow", 0.8], ["chorus", 1.0], ["crickets", 1.0]],
	"ridge": [["meadow", 0.55], ["chorus", 0.75], ["crickets", 0.7]],
	"desert": [["insects", 1.0], ["chorus", 0.4], ["crickets", 0.8]],
}
## How exposed each kind is to the wind (dB on the wind layer): the open
## clifftop and the ridge catch it, the tree-lined parkland is sheltered.
const KIND_WIND_DB := {"coast": 2.0, "ridge": 2.5, "forest": -2.0, "desert": 0.0}

## Round 51: sound settings. Shot sounds, the gallery and the course's
## nature and life each play on their own bus under Master, so each has a
## volume in the pause menu's Settings page (saved, 0 to 10).
const BUSES := ["Effects", "Crowd", "Nature"]
const VOLUME_KEYS := ["master", "effects", "crowd", "nature"]
const VOLUME_NAMES := ["Master volume", "Shot sounds", "Crowd", "Nature and course"]


static func ensure_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")


static func load_volume(key: String) -> int:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	return clampi(int(cfg.get_value("audio", key, 10)), 0, 10)


static func save_volume(key: String, v: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Championship.SETTINGS)
	cfg.set_value("audio", key, clampi(v, 0, 10))
	cfg.save(Championship.SETTINGS)


## Sets every bus from the saved levels. Loudness follows the square of the
## level, so 5 of 10 sounds about half as loud rather than barely quieter.
static func apply_volumes() -> void:
	ensure_buses()
	for k in VOLUME_KEYS:
		var i := 0 if k == "master" else AudioServer.get_bus_index(BUSES[VOLUME_KEYS.find(k) - 1])
		var v := load_volume(k)
		AudioServer.set_bus_mute(i, v == 0)
		var db := linear_to_db(pow(v / 10.0, 2.0)) if v > 0 else -80.0
		if k == "nature":
			_nature_db = db
			db += duck_db
		AudioServer.set_bus_volume_db(i, db)


## Round 96: the course goes quiet while you swing and putt. The Nature bus
## (ambience, birds, course life) is turned down by duck_db on top of the
## player's own Nature volume, so the setting is kept; the game sets the
## wanted duck every frame (set_duck) and it eases there and back.
static var duck_db := 0.0
static var _nature_db := 0.0
var _duck_want := 0.0


func set_duck(db: float) -> void:
	_duck_want = clampf(db, -30.0, 0.0)


func _update_duck(dt: float) -> void:
	if is_equal_approx(duck_db, _duck_want):
		return
	# Hushes in about half a second, comes back over two.
	duck_db = move_toward(duck_db, _duck_want, dt * (18.0 if _duck_want < duck_db else 5.0))
	_apply_duck()


static func _apply_duck() -> void:
	var i := AudioServer.get_bus_index("Nature")
	if i >= 0 and _nature_db > -79.0:
		AudioServer.set_bus_volume_db(i, _nature_db + duck_db)


func _exit_tree() -> void:
	# Back to the menu or quitting: never leave the next scene hushed.
	duck_db = 0.0
	_duck_want = 0.0
	_apply_duck()


## A looping copy of a WAV. Round 72: the loop now ends at the sound's
## last sample. It used to end at data.size() / 2, which is the sample count
## only for plain 16-bit audio; the WAVs are imported QOA-compressed (about
## 0.4 bytes a sample), so every loop played only its first fifth and jumped
## back mid-sound, a click each time round (the ball roll every 0.6 s, the
## course ambience every 5 s, the cart hum every 1.2 s). The end is one
## sample short of the length because the player reads the sample after the
## loop end to smooth between samples, and past the last one it reads junk
## (checked by capturing the mix in tools/sound_test.gd). The loops are made
## seamless by their generators, so skipping that one sample is inaudible.
static func looped(st: AudioStream) -> AudioStreamWAV:
	if not st is AudioStreamWAV:
		return null
	var s: AudioStreamWAV = (st as AudioStreamWAV).duplicate()
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = maxi(roundi(s.get_length() * s.mix_rate) - 1, 1)
	return s


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Round 80: the first Sfx is made at start-up (start menu, or the game
	# straight away with --quick), just before the first frame is drawn,
	# which is where the shaders' TIME starts.
	if _field_t0 < 0:
		_field_t0 = Time.get_ticks_msec()
	apply_volumes()
	for n in NAMES:
		streams[n] = load("res://audio/%s.wav" % n)
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Effects"
		add_child(p)
		players.append(p)
	ambience = AudioStreamPlayer.new()
	ambience.volume_db = -14.0
	ambience.bus = "Nature"
	add_child(ambience)
	_setup_birds()
	_setup_roll()
	_setup_far()


## Round 72: tools/sound_test.gd sets log_plays and reads which sounds were
## asked for, since the tests run with no audio device to listen to.
var log_plays := false
var played: Array[String] = []


func play(n: String, volume_db := 0.0, pitch := 1.0) -> void:
	if log_plays:
		played.append(n)
	if muted or not streams.has(n):
		return
	var p := players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = streams[n]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


## Round 22: one looping player for the ball rolling along the ground.
## game.gd sets a level (0..1) and pitch every frame; it eases toward them.
var roll: AudioStreamPlayer
var _roll_level := 0.0
var _roll_target := 0.0


func _setup_roll() -> void:
	var s := looped(load("res://audio/roll.wav"))
	if s == null:
		return
	roll = AudioStreamPlayer.new()
	roll.stream = s
	roll.volume_db = -80.0
	roll.bus = "Effects"
	add_child(roll)


func set_roll(level: float, pitch := 1.0) -> void:
	_roll_target = 0.0 if muted else clampf(level, 0.0, 1.0)
	if roll:
		roll.pitch_scale = lerpf(roll.pitch_scale, pitch, 0.2)


func _update_roll(dt: float) -> void:
	if roll == null:
		return
	var target := 0.0 if get_tree().paused else _roll_target
	# Quick to start (the ball touches down), slower to fade (it slows).
	var rate := 18.0 if target > _roll_level else 6.0
	_roll_level = lerpf(_roll_level, target, 1.0 - exp(-rate * dt))
	if _roll_level < 0.01:
		if roll.playing:
			roll.stop()
		return
	if not roll.playing:
		roll.play(randf() * 2.5)
	roll.volume_db = linear_to_db(_roll_level) - 13.0


## Starts the background for a course kind ("coast", "forest", "desert"): the
## main ambience loop, the bird calls and the course-life layers (wind gusts
## and the kind's own layer: waves, leaves or insects). quality (0 Balanced,
## 1 High, 2 Ultra; -1 = keep the last one) sets how many layers may play.
## Calling it again with the same kind does not restart what is playing, so
## scripts/course_life.gd can call it on every hole.
func set_ambience(kind: String, quality := -1) -> void:
	if quality >= 0:
		life_quality = clampi(quality, 0, 2)
	if kind == ambience_kind and ambience.playing:
		_setup_life(kind)
		return
	var s := looped(load("res://audio/amb_%s.wav" % kind))
	if s == null:
		return
	ambience.stream = s
	ambience_file = "amb_%s" % kind
	ambience.volume_db = BED_DB[clampi(daypart, 0, 2)]
	ambience.play(randf() * s.get_length())
	ambience_kind = kind
	_start_birds(kind)
	_setup_life(kind)
	_start_far()


## Round 96: the time of day for the sound (see daypart). Applies at once
## to a course that is already playing.
func set_daypart(light: int) -> void:
	daypart = clampi(light, 0, 2)
	if ambience_kind != "":
		ambience.volume_db = BED_DB[daypart]
		_setup_life(ambience_kind)


func stop_ambience() -> void:
	ambience.stop()
	ambience_kind = ""
	_stop_birds()
	_stop_far()
	for n in life_players:
		(life_players[n] as AudioStreamPlayer).stop()
		life_target[n] = 0.0
		life_level[n] = 0.0
	# Round 96: and nothing may start again (the wind's level comes from the
	# wind, not its target, so it used to come straight back the next frame).
	life_allowed.clear()
	day_layer = ""


## Loads every bird call once and makes the players and the timer that spaces the calls out.
func _setup_birds() -> void:
	for kind in BIRDS:
		for n in BIRDS[kind]:
			if not bird_streams.has(n):
				var st: AudioStream = load("res://audio/%s.wav" % n)
				if st != null:
					bird_streams[n] = st
	## Two players, used in turn, so a new call can start while the last one's echo fades.
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Nature"
		add_child(p)
		bird_players.append(p)
	bird_timer = Timer.new()
	bird_timer.one_shot = true
	bird_timer.timeout.connect(_on_bird_timer)
	add_child(bird_timer)


## Starts the bird loop for a course kind ("coast", "forest", "desert").
func _start_birds(kind: String) -> void:
	_stop_birds()
	if not BIRDS.has(kind):
		return
	bird_kind = kind
	## The first call comes a little sooner, so the course sounds alive right away.
	bird_timer.start(randf_range(2.0, 6.0))


func _stop_birds() -> void:
	bird_kind = ""
	bird_timer.stop()
	for p in bird_players:
		p.stop()


## Plays one random call, then sets the timer for the next one.
func _on_bird_timer() -> void:
	if bird_kind == "":
		return
	## While muted we skip the call but keep the timer going, so birds return on unmute.
	if not muted:
		var choices: Array = BIRDS[bird_kind]
		var n: String = choices.pick_random()
		if bird_streams.has(n):
			var p := bird_players[next_bird_player]
			next_bird_player = (next_bird_player + 1) % bird_players.size()
			p.stream = bird_streams[n]
			## Quiet and a little different every time: birds are background, not effects.
			var lv: Array = BIRD_DB[daypart]
			p.volume_db = randf_range(lv[0], lv[1])
			p.pitch_scale = randf_range(0.92, 1.08)
			p.play()
	var gap: Array = BIRD_GAPS[daypart]
	bird_timer.start(randf_range(gap[0], gap[1]))


## Round 51: "vol:<key>:<step>" from a Settings page (the pause menu's, or
## the start menu's since round 54). A click past full wraps to off; the
## keys and the stick stop at the ends. A short sound on that bus lets you
## hear the new level.
func change_volume(id: String, hud: Hud) -> void:
	var parts := id.split(":")
	var key := parts[1]
	var step := int(parts[2])
	var v := load_volume(key) + step
	if step > 0 and v > 10 and not Input.is_action_pressed("ui_right"):
		v = 0
	v = clampi(v, 0, 10)
	save_volume(key, v)
	apply_volumes()
	hud.set_volume_label(key, v)
	match key:
		"crowd":
			crowd_react("good", 0.6)
		"nature":
			play_bird_now()
		_:
			play("ui_select", -6)


## Round 51: one bird call now, at an audible level, so the Nature volume
## can be heard while it is changed in the pause menu.
func play_bird_now() -> void:
	var choices: Array = BIRDS.get(bird_kind, BIRDS["forest"])
	var n: String = choices.pick_random()
	if bird_streams.has(n):
		var p := bird_players[next_bird_player]
		next_bird_player = (next_bird_player + 1) % bird_players.size()
		p.stream = bird_streams[n]
		p.volume_db = -12.0
		p.pitch_scale = 1.0
		p.play()


# ---------------------------------------------------------------------------
# Tournament crowd (WAVs made by tools/make_crowd_sounds.py). Set up the first
# time they are used, so ordinary rounds load nothing extra.
# ---------------------------------------------------------------------------

const CROWD_SOUNDS := ["crowd_applause_polite", "crowd_applause_big", "crowd_roar", "crowd_ooh", "crowd_groan",
	# Round 113 (tools/make_moment_sounds.py).
	"crowd_aww", "crowd_gasp", "crowd_roar2", "crowd_roar_big", "crowd_applause_warm"]
## What the gallery does for each kind of moment: [sound, volume dB, delay s], ...
## Kept below the club hits (0 to -4 dB) so the strike still cuts through.
## Round 113: "a|b" picks one of the two at random, so two birdies in a row
## don't sound the same; the new kinds scale the noise to the moment:
## "green" (an approach that finds the green), "par_save" (a par putt of a
## few feet or more), "birdie_big" (a long birdie putt or a chip-in), and
## "near_miss" is now the lip-out's "OH... awww".
const CROWD_REACTIONS := {
	"tee_off": [["crowd_applause_polite", -17.0, 0.0]],
	"good": [["crowd_applause_polite", -14.0, 0.0]],
	"green": [["crowd_applause_polite|crowd_applause_warm", -14.0, 0.0]],
	"great": [["crowd_applause_big|crowd_applause_warm", -12.0, 0.0], ["crowd_roar|crowd_roar2", -18.0, 0.2]],
	"miss": [["crowd_groan", -19.0, 0.0]],
	"water": [["crowd_gasp", -15.0, 0.0], ["crowd_groan", -13.0, 0.45]],
	"near_miss": [["crowd_aww", -12.0, 0.0]],
	"holed": [["crowd_roar|crowd_roar2", -11.0, 0.0], ["crowd_applause_big", -13.0, 0.3]],
	"birdie": [["crowd_roar|crowd_roar2", -9.5, 0.0], ["crowd_applause_big|crowd_applause_warm", -12.0, 0.4]],
	"birdie_big": [["crowd_roar_big", -8.0, 0.0], ["crowd_applause_big", -12.5, 0.7]],
	"eagle": [["crowd_roar_big", -6.5, 0.0], ["crowd_roar|crowd_roar2", -11.0, 0.25], ["crowd_applause_big", -10.0, 0.5]],
	"par_save": [["crowd_applause_warm", -11.0, 0.0], ["crowd_roar2", -20.0, 0.1]],
	"par": [["crowd_applause_polite|crowd_applause_warm", -13.0, 0.0]],
	"bogey": [["crowd_applause_polite", -19.0, 0.0]],
}
## Round 113: after these the gallery keeps buzzing for a while (the murmur
## swells by this many dB and settles over about six seconds).
const CROWD_BUZZ := {"great": 2.5, "holed": 3.0, "birdie": 4.0, "birdie_big": 6.0, "eagle": 7.5, "par_save": 2.5, "near_miss": 3.0, "water": 2.0}
const CROWD_MURMUR_DB := -27.0

var crowd_streams := {}
var crowd_players: Array[AudioStreamPlayer] = []
var next_crowd_player := 0
var crowd_murmur: AudioStreamPlayer
var _crowd_tween: Tween


func _ensure_crowd() -> void:
	if not crowd_players.is_empty():
		return
	for n in CROWD_SOUNDS:
		var st: AudioStream = load("res://audio/%s.wav" % n)
		if st != null:
			crowd_streams[n] = st
	## Six players, so a roar and the applause after it can overlap
	## (round 113: six, for the eagle's three layers over a lip-out's tail).
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "Crowd"
		add_child(p)
		crowd_players.append(p)
	crowd_murmur = AudioStreamPlayer.new()
	crowd_murmur.bus = "Crowd"
	add_child(crowd_murmur)


## The gallery reacts to a moment ("tee_off", "good", "great", "miss", "water",
## "near_miss", "holed", "birdie", "eagle", "par", "bogey"). intensity 0..1
## scales the volume (a thinner crowd sounds quieter).
func crowd_react(kind: String, intensity := 1.0) -> void:
	if log_plays and CROWD_REACTIONS.has(kind):
		played.append("crowd:" + kind)
	if muted or intensity <= 0.0 or not CROWD_REACTIONS.has(kind) or not is_inside_tree():
		return
	_ensure_crowd()
	var gain := linear_to_db(clampf(intensity, 0.05, 1.5))
	if CROWD_BUZZ.has(kind):
		_crowd_buzz(float(CROWD_BUZZ[kind]) + minf(gain, 0.0))
	for e in CROWD_REACTIONS[kind]:
		var alts := String(e[0]).split("|")
		var n: String = alts[randi() % alts.size()]
		var vol: float = float(e[1]) + gain
		var delay: float = e[2]
		if delay <= 0.0:
			_crowd_play(n, vol)
		else:
			get_tree().create_timer(delay).timeout.connect(_crowd_play.bind(n, vol))


func _crowd_play(n: String, volume_db: float) -> void:
	if muted or not crowd_streams.has(n) or not is_inside_tree():
		return
	var p := crowd_players[next_crowd_player]
	next_crowd_player = (next_crowd_player + 1) % crowd_players.size()
	p.stream = crowd_streams[n]
	p.volume_db = volume_db + randf_range(-1.0, 1.0)
	p.pitch_scale = randf_range(0.96, 1.04)
	p.play()


## Round 113: the gallery's "ooooh" building while a putt or a chip tracks
## at the hole. level 0..1 (how close and how true it is); call it as often
## as you like (it only sets a volume). crowd_ooh_stop() ends it: quickly
## when the ball drops (the roar takes over), a little slower otherwise.
var crowd_ooh_player: AudioStreamPlayer
var _ooh_tween: Tween
var ooh_level := 0.0


func crowd_ooh(level: float) -> void:
	if muted or not is_inside_tree():
		return
	_ensure_crowd()
	level = clampf(level, 0.0, 1.0)
	if crowd_ooh_player == null:
		crowd_ooh_player = AudioStreamPlayer.new()
		crowd_ooh_player.bus = "Crowd"
		add_child(crowd_ooh_player)
		var st: AudioStream = load("res://audio/crowd_ooh_build.wav")
		crowd_ooh_player.stream = st
	if crowd_ooh_player.stream == null:
		return
	if not crowd_ooh_player.playing or ooh_level <= 0.0:
		if level < 0.05:
			return
		if _ooh_tween:
			_ooh_tween.kill()
		if log_plays:
			played.append("crowd:ooh_build")
		crowd_ooh_player.pitch_scale = randf_range(0.97, 1.03)
		# The file's first second is people only starting to join in.
		crowd_ooh_player.play(1.1)
	ooh_level = maxf(ooh_level, level)    # it only builds
	crowd_ooh_player.volume_db = lerpf(-24.0, -9.5, ooh_level)


func crowd_ooh_stop(dropped := false) -> void:
	if crowd_ooh_player == null or not crowd_ooh_player.playing:
		ooh_level = 0.0
		return
	ooh_level = 0.0
	if _ooh_tween:
		_ooh_tween.kill()
	_ooh_tween = create_tween()
	_ooh_tween.tween_property(crowd_ooh_player, "volume_db", -60.0, 0.18 if dropped else 0.45)
	_ooh_tween.tween_callback(crowd_ooh_player.stop)


## Round 113: the murmur swells after a big moment and settles again.
var _buzz_tween: Tween
var _murmur_db := -80.0


func _crowd_buzz(db: float) -> void:
	if crowd_murmur == null or not crowd_murmur.playing or db <= 0.0:
		return
	if _crowd_tween and _crowd_tween.is_running():
		return     # fading in or out: leave it be
	if _buzz_tween:
		_buzz_tween.kill()
	crowd_murmur.volume_db = _murmur_db
	_buzz_tween = create_tween()
	_buzz_tween.tween_interval(1.2)
	_buzz_tween.tween_property(crowd_murmur, "volume_db", _murmur_db + db, 1.0)
	_buzz_tween.tween_interval(1.5)
	_buzz_tween.tween_property(crowd_murmur, "volume_db", _murmur_db, 4.0).set_trans(Tween.TRANS_SINE)


## Low murmur of a gallery under everything else. level 0 = off, 1 = a full
## tournament crowd. Fades in and out over a second or so.
func set_crowd_ambience(level: float) -> void:
	if not is_inside_tree():
		return
	_ensure_crowd()
	if _crowd_tween:
		_crowd_tween.kill()
	if level <= 0.0:
		if _buzz_tween:
			_buzz_tween.kill()
		if crowd_murmur.playing:
			_crowd_tween = create_tween()
			_crowd_tween.tween_property(crowd_murmur, "volume_db", -60.0, 1.2)
			_crowd_tween.tween_callback(crowd_murmur.stop)
		return
	if _buzz_tween:
		_buzz_tween.kill()
	var target := CROWD_MURMUR_DB + linear_to_db(clampf(level, 0.05, 1.5))
	_murmur_db = target
	if not crowd_murmur.playing:
		var s := looped(load("res://audio/crowd_murmur.wav"))
		if s == null:
			return
		crowd_murmur.stream = s
		crowd_murmur.volume_db = -60.0
		crowd_murmur.play(randf() * 10.0)
	_crowd_tween = create_tween()
	_crowd_tween.tween_property(crowd_murmur, "volume_db", target, 1.5)


# ---------------------------------------------------------------------------
# Course life: layered ambience (WAVs made by tools/make_life_sounds.py).
# Each layer is a quiet loop whose level (0..1) is eased toward a target.
# The kind's own layers start with set_ambience(); the far-away sounds
# (mower, clubhouse, sprinkler, cart) are turned up and down by
# scripts/course_life.gd from how far the camera is from them.
# ---------------------------------------------------------------------------

## name: [file, volume dB at level 1]. Kept well under the shot sounds.
const LIFE_LAYERS := {
	"wind": ["life_wind", -25.0],
	"leaves": ["life_leaves", -19.0],
	"waves": ["life_waves", -19.0],
	"insects": ["life_insects", -25.0],
	"mower": ["life_mower", -31.0],
	"club": ["life_club", -21.0],
	"sprinkler": ["life_sprinkler", -24.0],
	"cart": ["life_cart", -31.0],
	# Round 96 (tools/make_ambience_sounds.py): the time-of-day layers and
	# a creek babbling near the creek holes.
	"chorus": ["life_chorus", -22.0],
	"meadow": ["life_meadow", -24.0],
	"crickets": ["life_crickets", -25.0],
	"creek": ["life_creek", -21.0],
	"rain": ["life_rain", -17.0],      # round 98 (tools/make_rain_sounds.py)
}
## Layers each ambience kind always has (Balanced gets only the first).
## The creek is only heard near a creek (course_life sets its level).
const LIFE_BY_KIND := {"coast": ["wind", "waves", "creek"], "forest": ["wind", "leaves", "creek"],
	"desert": ["wind", "insects"], "ridge": ["wind", "creek"]}
## Far-away layers course_life drives; Balanced gets none, High the first two.
const LIFE_FAR := ["mower", "club", "sprinkler", "cart"]
## One-shots: another group's club strike and their polite clapping, and
## (round 88) birds flying up off the fairway.
const LIFE_SHOTS := {"strike": "life_strike", "clap": "life_clap", "flap": "bird_flap"}

var life_quality := 1
var day_layer := ""      # round 96: the time of day's layer now playing
var _wind_db := 0.0
var life_players := {}   # name -> AudioStreamPlayer
var life_target := {}    # name -> wanted level 0..1
var life_level := {}     # name -> current level 0..1
var life_allowed := {}   # name -> true when this kind and quality may play it
var life_shot_streams := {}
var life_shot_players: Array[AudioStreamPlayer3D] = []
var next_life_shot := 0
## Wind: overall strength 0..1 (set from the hole's wind) and the current
## gust, 0 (calm) .. 1 (full gust). Readable by anything that wants to sway.
var wind_strength := 0.5
var gust := 0.0
var _gust_stage := 0     # 0 calm, 1 swelling, 2 holding, 3 fading
var _gust_t := 0.0
var _gust_len := 6.0
var _gust_peak := 1.0
## Round 80: where the gusts are. When set (set_wind_field), the gust you
## hear is the one the grass and trees show around the camera: the same
## bands of wind (shaders/wind_gust.gdshaderinc) on the same clock, so a
## swell of sound arrives with the ripple through the rough. Otherwise the
## gusts come at random, as before.
var _field_on := false
var _field_dir := Vector2(1, 0)
var _field_strength := 0.4
var _field_pos := Vector2.ZERO
static var _field_t0 := -1


## Round 98: light rain on the course, 0 (none) to 1. Plays on every
## graphics level (a sound costs the graphics nothing).
var rain_level := 0.0


func set_rain(level: float) -> void:
	rain_level = clampf(level, 0.0, 1.0)
	if rain_level > 0.0:
		life_allowed["rain"] = true
	life_target["rain"] = rain_level


func _setup_life(kind: String) -> void:
	life_allowed.clear()
	if rain_level > 0.0:
		life_allowed["rain"] = true
	var own: Array = LIFE_BY_KIND.get(kind, ["wind"])
	for i in own.size():
		if i == 0 or life_quality >= 1:
			life_allowed[own[i]] = true
	if life_quality >= 1:
		for i in LIFE_FAR.size():
			if i < 2 or life_quality >= 2:
				life_allowed[LIFE_FAR[i]] = true
	for n in LIFE_LAYERS:
		if not life_allowed.has(n):
			life_target[n] = 0.0
	for n in own:
		if life_allowed.has(n):
			if n == "creek":
				life_target[n] = life_target.get(n, 0.0)
			elif n == "leaves" or n == "waves":
				life_target[n] = life_target.get(n, 0.6)
			else:
				life_target[n] = 1.0
	# Round 96: the time of day's layer, on every quality (one quiet loop).
	day_layer = ""
	var day: Array = DAY_LAYERS.get(kind, DAY_LAYERS["forest"])[daypart]
	if day[0] != "":
		day_layer = day[0]
		life_allowed[day_layer] = true
		life_target[day_layer] = float(day[1])
	if kind == "desert" and life_allowed.has("insects") and daypart != 0:
		life_target["insects"] = 0.35     # cicadas sing in the heat
	_wind_db = float(KIND_WIND_DB.get(kind, 0.0))
	if life_shot_players.is_empty():
		for n in LIFE_SHOTS:
			var st: AudioStream = load("res://audio/%s.wav" % LIFE_SHOTS[n])
			if st:
				life_shot_streams[n] = st
		for i in 2:
			life_shot_players.append(_far_player("Nature"))


## Sets how loud a course-life layer should be (0 = off, 1 = full). The level
## eases there over a second or two. Unknown or disallowed layers are ignored.
func set_life_level(n: String, level: float) -> void:
	if not LIFE_LAYERS.has(n) or not life_allowed.has(n):
		return
	life_target[n] = clampf(level, 0.0, 1.5)


## Overall wind strength 0..1 (about mph / 15). Gusts swell on top of it.
func set_wind_strength(s: float) -> void:
	wind_strength = clampf(s, 0.0, 1.3)


## Round 80: the hole's wind (unit direction and the shaders' strength,
## mph / 15) and the camera's ground position, so gusts follow the
## visible ones. Cheap: called twice a second.
func set_wind_field(dir: Vector2, strength: float, cam_xz: Vector2) -> void:
	_field_on = dir.length() > 0.01
	_field_dir = dir.normalized() if _field_on else Vector2(1, 0)
	_field_strength = strength
	_field_pos = cam_xz


## The shaders' wind_gust() on the CPU (keep the two in step). t is the
## shaders' TIME.
static func gust_at(xz: Vector2, dir: Vector2, strength: float, t: float) -> float:
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector2(1, 0)
	var side := Vector2(-d.y, d.x)
	var along := xz.dot(d)
	var across := xz.dot(side)
	var speed := 3.5 + strength * 8.0
	var bend := sin(across * 0.041 + t * 0.13) * 9.0 + sin(across * 0.13 - t * 0.27) * 2.5
	var ph := (along - bend - t * speed) / 58.0
	var k := floorf(ph)
	var b := ph - k
	var g := smoothstep(0.0, 0.14, b) * (1.0 - smoothstep(0.16, 0.62, b))
	g *= 0.5 + 0.5 * sin(across * 0.027 + k * 2.39 + sin(k * 1.7) * 2.0)
	var d2 := (d + side * 0.35).normalized()
	var ph2 := (xz.dot(d2) - t * speed * 1.15) / 23.0
	var b2 := ph2 - floorf(ph2)
	var g2 := smoothstep(0.0, 0.2, b2) * (1.0 - smoothstep(0.22, 0.7, b2))
	g2 *= 0.5 + 0.5 * sin(xz.dot(side) * 0.06 + floorf(ph2) * 1.31)
	return clampf(g + g2 * 0.45, 0.0, 1.0)


## A far-away one-shot ("strike" or "clap") at volume_db (already quiet).
## Round 96: at = where it happens, so it is heard from that side.
func life_event(n: String, volume_db: float, at := Vector3.INF) -> void:
	if log_plays:
		played.append("life:%s:%.2f" % [n, volume_db])
	if muted or not life_shot_streams.has(n) or volume_db < -60.0:
		return
	var p := life_shot_players[next_life_shot]
	next_life_shot = (next_life_shot + 1) % life_shot_players.size()
	p.stream = life_shot_streams[n]
	p.volume_db = volume_db
	p.pitch_scale = randf_range(0.94, 1.06)
	_aim_far(p, at)
	p.play()


func _process(dt: float) -> void:
	_update_roll(dt)
	_update_duck(dt)
	if life_allowed.is_empty():
		return
	_update_gust(dt)
	for n in LIFE_LAYERS:
		var want: float = life_target.get(n, 0.0)
		if n == "wind":
			# Round 96: a calm day is nearly still, a strong one roars.
			want = (0.2 + 0.8 * wind_strength) * (0.35 + 0.8 * gust)
		elif n == "leaves":
			want *= 0.35 + 0.65 * gust * clampf(0.4 + wind_strength, 0.0, 1.2)
		if muted or not life_allowed.has(n):
			want = 0.0
		var cur: float = life_level.get(n, 0.0)
		cur = move_toward(cur, want, dt * 0.5)
		life_level[n] = cur
		var p: AudioStreamPlayer = life_players.get(n)
		if cur <= 0.002:
			if p and p.playing:
				p.stop()
			continue
		if p == null:
			p = _make_life_player(n)
			if p == null:
				continue
		if not p.playing:
			p.play(randf() * 4.0)
		p.volume_db = float(LIFE_LAYERS[n][1]) + linear_to_db(cur)
		if n == "wind":
			# Stronger air sounds higher and hissier, a gust most of all.
			p.volume_db += _wind_db
			p.pitch_scale = 0.9 + 0.1 * clampf(wind_strength, 0.0, 1.3) + 0.12 * gust


func _make_life_player(n: String) -> AudioStreamPlayer:
	var s := looped(load("res://audio/%s.wav" % LIFE_LAYERS[n][0]))
	if s == null:
		life_allowed.erase(n)
		return null
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = -60.0
	p.bus = "Nature"
	add_child(p)
	life_players[n] = p
	return p


## Gusts: calm for a while, swell over a few seconds, hold, then fade.
func _update_gust(dt: float) -> void:
	if _field_on:
		# The shaders' TIME runs from the first frame drawn (see _ready)
		# and wraps every hour.
		if _field_t0 < 0:
			_field_t0 = 0
		var t := fmod((Time.get_ticks_msec() - _field_t0) * 0.001, 3600.0)
		# Wind is heard from all round: the camera's spot and two spots
		# across the wind 25 m away, the nearest band counting most.
		var side := Vector2(-_field_dir.y, _field_dir.x) * 25.0
		var g0 := gust_at(_field_pos, _field_dir, _field_strength, t)
		var g1 := gust_at(_field_pos + side, _field_dir, _field_strength, t)
		var g2 := gust_at(_field_pos - side, _field_dir, _field_strength, t)
		var want := clampf(g0 * 0.6 + maxf(g1, g2) * 0.4, 0.0, 1.0)
		gust = move_toward(gust, want, dt * 0.8)
		return
	_gust_t += dt
	var f := clampf(_gust_t / _gust_len, 0.0, 1.0)
	match _gust_stage:
		0:
			gust = move_toward(gust, 0.0, dt * 0.2)
		1:
			gust = _gust_peak * smoothstep(0.0, 1.0, f)
		2:
			gust = _gust_peak * (0.9 + 0.1 * sin(_gust_t * 2.3))
		3:
			gust = _gust_peak * (1.0 - smoothstep(0.0, 1.0, f))
	if f >= 1.0:
		_gust_stage = (_gust_stage + 1) % 4
		_gust_t = 0.0
		match _gust_stage:
			0:
				_gust_len = randf_range(4.0, 12.0) * (1.4 - wind_strength * 0.6)
			1:
				_gust_len = randf_range(2.0, 4.5)
				_gust_peak = randf_range(0.45, 1.0)
			2:
				_gust_len = randf_range(0.8, 3.0)
			3:
				_gust_len = randf_range(3.0, 5.5)


# ---------------------------------------------------------------------------
# Round 72: the player's golf cart (Free roam and the rides between shots).
# Three loops made by tools/make_shot_sounds.py: the electric motor's whine,
# which rises in pitch and level with speed (silent when the cart stands, as
# a real electric cart is), and the tyres, on grass or on the paved path,
# crossfaded by where the cart is. Players are made the first time a cart
# moves, and stopped whenever it is parked, so a round without the cart
# mixes nothing extra.
# ---------------------------------------------------------------------------

const CART_LOOPS := {"motor": "cart_motor", "grass": "cart_grass", "path": "cart_path", "reverse": "cart_reverse"}
var _cart_players := {}
var _cart_mix := 0.0     # 0 on grass .. 1 on the path, eased


## speed_k 0..1 of top speed, on_path: tyres on paving, effort 0..1: throttle
## pressed (the motor works harder, a touch louder), dt: frame time,
## backing: in reverse (the beeper sounds).
func cart_drive(speed_k: float, on_path: bool, effort: float, dt: float, backing := false) -> void:
	if muted:
		speed_k = 0.0
	if _cart_players.is_empty():
		if speed_k < 0.02:
			return
		for n in CART_LOOPS:
			var p := AudioStreamPlayer.new()
			p.stream = looped(load("res://audio/%s.wav" % CART_LOOPS[n]))
			p.bus = "Effects"
			p.volume_db = -80.0
			# Sfx itself runs while paused (menus click); the cart should not.
			p.process_mode = Node.PROCESS_MODE_PAUSABLE
			add_child(p)
			_cart_players[n] = p
	_cart_mix = move_toward(_cart_mix, 1.0 if on_path else 0.0, dt * 2.5)
	var k := clampf(speed_k, 0.0, 1.0)
	var e := 1.0 - exp(-dt * 8.0)
	var want := {
		"motor": lerpf(-38.0, -18.0, k) + 3.0 * clampf(effort, 0.0, 1.0) * (1.0 - k),
		"grass": lerpf(-42.0, -21.0, k) + linear_to_db(maxf(1.0 - _cart_mix, 0.001)),
		"path": lerpf(-44.0, -23.0, k) + linear_to_db(maxf(_cart_mix, 0.001)),
		"reverse": -24.0,
	}
	for n in _cart_players:
		var p: AudioStreamPlayer = _cart_players[n]
		if n == "reverse":
			if backing and not muted and not p.playing:
				p.volume_db = float(want[n])
				p.play()
			elif not backing and p.playing:
				p.stop()
			continue
		if k < 0.02:
			p.volume_db = lerpf(p.volume_db, -60.0, e)
			if p.playing and p.volume_db < -55.0:
				p.stop()
			continue
		if not p.playing:
			p.volume_db = -60.0
			p.play(randf() * 2.0)
		p.volume_db = lerpf(p.volume_db, float(want[n]), e)
		p.pitch_scale = lerpf(0.72, 1.28, k) if n == "motor" else lerpf(0.75, 1.2, k)


## Silences the cart at once (getting out, the next hole, a cut).
func cart_stop() -> void:
	for n in _cart_players:
		var p: AudioStreamPlayer = _cart_players[n]
		p.volume_db = -80.0
		p.stop()


## Which cart loops are sounding (for tools/sound_test.gd).
func cart_playing() -> Array:
	var out := []
	for n in _cart_players:
		if (_cart_players[n] as AudioStreamPlayer).playing:
			out.append(n)
	return out


# ---------------------------------------------------------------------------
# Round 96: far-off sounds now and then, each from a direction (made by
# tools/make_ambience_sounds.py): a bell buoy off the cliffs, a woodpecker
# in the woods, a raven over the ridge, a quail in the canyon, a jet high
# overhead, and in a championship a roar from a gallery on another hole.
# Two 3D players with no distance fall-off: the level is set here, the
# direction only pans. Nothing runs per frame; a timer spaces them out.
# ---------------------------------------------------------------------------

## name: [file, bus, volume dB]
const FAR_SOUNDS := {
	"cheer": ["far_cheer", "Crowd", -21.0],
	"applause": ["far_applause", "Crowd", -24.0],   # round 113
	"plane": ["far_plane", "Nature", -25.0],
	"bell": ["far_bell", "Nature", -25.0],
	"woodpecker": ["far_woodpecker", "Nature", -22.0],
	"raven": ["far_raven", "Nature", -22.0],
	"quail": ["far_quail", "Nature", -21.0],
}
## What each kind may hear (a name listed twice is picked twice as often).
const FAR_BY_KIND := {
	"coast": ["bell", "bell", "plane"],
	"forest": ["woodpecker", "woodpecker", "plane"],
	"ridge": ["raven", "raven", "woodpecker", "plane"],
	"desert": ["quail", "quail", "plane"],
}
const FAR_GAP := [30.0, 80.0]
const PLANE_EVERY := 240.0     # at most one jet in four minutes
## Set by the game in a championship: other holes' galleries roar now and then.
var far_cheers := false
## Round 113: set in free play: now and then another group's few
## spectators clap a good shot somewhere out on the course, or cheer one.
var far_life := false
var far_streams := {}
var far_players: Array[AudioStreamPlayer3D] = []
var next_far := 0
var far_timer: Timer
var _last_plane := -1e9
var _plane_tween: Tween
var _plane_player: AudioStreamPlayer3D


func _setup_far() -> void:
	far_timer = Timer.new()
	far_timer.one_shot = true
	far_timer.timeout.connect(_on_far_timer)
	add_child(far_timer)


func _far_player(bus_name: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.attenuation_filter_db = 0.0
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	p.bus = bus_name
	add_child(p)
	return p


## Puts a far player where its sound comes from; with no place, just in
## front of the listener, so it is heard from the middle.
func _aim_far(p: AudioStreamPlayer3D, at: Vector3) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		p.position = at if at != Vector3.INF else Vector3.ZERO
		return
	if at == Vector3.INF:
		p.global_position = cam.global_position - cam.global_transform.basis.z
	else:
		p.global_position = at


func _start_far() -> void:
	if far_timer == null:
		return
	if far_players.is_empty():
		for i in 2:
			far_players.append(_far_player("Nature"))
	far_timer.start(randf_range(15.0, 35.0))


func _stop_far() -> void:
	if far_timer:
		far_timer.stop()
	for p in far_players:
		p.stop()


## Which far sound comes next (and none while the course is hushed).
func _pick_far() -> String:
	var choices: Array = FAR_BY_KIND.get(ambience_kind, []).duplicate()
	if far_cheers:
		choices.append_array(["cheer", "cheer", "cheer", "applause"])
	elif far_life:
		choices.append_array(["applause", "applause", "cheer"])
	var now := Time.get_ticks_msec() * 0.001
	if now - _last_plane < PLANE_EVERY:
		choices.erase("plane")
		choices.erase("plane")
	if choices.is_empty():
		return ""
	return choices.pick_random()


func _on_far_timer() -> void:
	if ambience_kind == "":
		return
	# Never over the swing or a putt, or while the game is paused: wait a little.
	if muted or duck_db < -1.0 or _duck_want < -1.0 or get_tree().paused:
		far_timer.start(4.0)
		return
	play_far(_pick_far())
	var gap := randf_range(FAR_GAP[0], FAR_GAP[1]) * (0.7 if far_cheers else 1.0)
	far_timer.start(gap)


## Plays one far sound now, from a random direction (the jet crosses the sky).
func play_far(n: String) -> void:
	if log_plays and n != "":
		played.append("far:" + n)
	if n == "" or not FAR_SOUNDS.has(n) or muted:
		return
	var e: Array = FAR_SOUNDS[n]
	if not far_streams.has(n):
		var st: AudioStream = load("res://audio/%s.wav" % e[0])
		if st == null:
			return
		far_streams[n] = st
	if far_players.is_empty():
		for i in 2:
			far_players.append(_far_player("Nature"))
	# Take a free player if there is one, so a crossing jet is not cut off.
	if far_players[next_far].playing and not far_players[(next_far + 1) % far_players.size()].playing:
		next_far = (next_far + 1) % far_players.size()
	var p := far_players[next_far]
	next_far = (next_far + 1) % far_players.size()
	p.stop()
	if p == _plane_player and _plane_tween and _plane_tween.is_valid():
		_plane_tween.kill()     # a jet still crossing on this player stops moving it
	p.bus = e[1]
	p.stream = far_streams[n]
	p.volume_db = float(e[2]) + randf_range(-2.0, 1.0)
	p.pitch_scale = randf_range(0.95, 1.04) if n != "plane" else 1.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var c := cam.global_position if cam else Vector3.ZERO
	var dir := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
	if n == "plane":
		_last_plane = Time.get_ticks_msec() * 0.001
		var side := dir.cross(Vector3.UP)
		p.global_position = c + side * -900.0 + Vector3.UP * 1000.0
		_plane_player = p
		_plane_tween = create_tween()
		_plane_tween.tween_property(p, "global_position", c + side * 900.0 + Vector3.UP * 1000.0, p.stream.get_length())
	else:
		p.global_position = c + dir * randf_range(250.0, 500.0) + Vector3.UP * 10.0
	p.play()
