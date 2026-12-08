class_name Sfx
extends Node
## Plays the game's sound effects and the looping background ambience.
## All sounds are WAV files made by tools/make_sounds.py.

const NAMES := ["hit_driver", "hit_iron", "hit_wedge", "hit_putt", "hit_sand", "whoosh",
	"land_grass", "land_green", "land_sand", "tree_hit", "leaves", "splash", "cup",
	"clap", "clap_small", "ui_move", "ui_select", "perfect", "meter_tick"]

## Ambient bird calls for each course kind (WAVs made by tools/make_bird_sounds.py).
## A name listed twice is picked twice as often, a cheap way to weight the choice.
const BIRDS := {
	"coast": ["bird_gull", "bird_gull", "bird_gull_laugh", "bird_gull_laugh", "bird_robin", "bird_chirps"],
	"forest": ["bird_robin", "bird_trill", "bird_whistle", "bird_chirps"],
	"desert": ["bird_hawk", "bird_hawk", "bird_dove", "bird_dove", "bird_desert", "bird_desert", "bird_chirps"],
}
## Seconds between bird calls: picked at random each time so it never sounds like a loop.
const BIRD_GAP_MIN := 4.0
const BIRD_GAP_MAX := 14.0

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


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in NAMES:
		streams[n] = load("res://audio/%s.wav" % n)
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	ambience = AudioStreamPlayer.new()
	ambience.volume_db = -14.0
	add_child(ambience)
	_setup_birds()


func play(n: String, volume_db := 0.0, pitch := 1.0) -> void:
	if muted or not streams.has(n):
		return
	var p := players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = streams[n]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func set_ambience(kind: String) -> void:
	var s: AudioStreamWAV = load("res://audio/amb_%s.wav" % kind)
	if s == null:
		return
	s = s.duplicate()
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = s.data.size() / 2
	ambience.stream = s
	ambience.play()
	_start_birds(kind)


func stop_ambience() -> void:
	ambience.stop()
	_stop_birds()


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
			p.volume_db = randf_range(-20.0, -14.0)
			p.pitch_scale = randf_range(0.92, 1.08)
			p.play()
	bird_timer.start(randf_range(BIRD_GAP_MIN, BIRD_GAP_MAX))
