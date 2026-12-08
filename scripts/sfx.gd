class_name Sfx
extends Node
## Plays the game's sound effects and the looping background ambience.
## All sounds are WAV files made by tools/make_sounds.py.

const NAMES := ["hit_driver", "hit_iron", "hit_wedge", "hit_putt", "hit_sand", "whoosh",
	"land_grass", "land_green", "land_sand", "tree_hit", "leaves", "splash", "cup",
	"clap", "clap_small", "ui_move", "ui_select", "perfect", "meter_tick"]

var streams := {}
var players: Array[AudioStreamPlayer] = []
var ambience: AudioStreamPlayer
var next_player := 0
var muted := false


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


func stop_ambience() -> void:
	ambience.stop()
