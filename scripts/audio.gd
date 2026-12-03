extends Node
## Sound: ambiences that follow where you are, footsteps that follow what
## you walk on, music now and then, and a whoosh through doors.
##
## Every sound file is made with alea from the .alea works in assets/audio/
## (see build.sh there). Nothing here is positional: ambiences and music are
## plain stereo, which is what suits a wide landscape.

const WorldGen := preload("res://scripts/world_gen.gd")
const Player := preload("res://scripts/player.gd")
const Interiors := preload("res://scripts/interiors.gd")

const DIR := "res://assets/audio/"
const AMBIENCES := ["country", "city", "indoor", "water"]
const STEP_VARIANTS := 4
const WALK_STRIDE := 1.5           # metres between two footsteps (walking is brisk: 4 m/s)
const RUN_STRIDE := 2.6
const MUSIC_GAP := Vector2(25.0, 70.0)    # seconds of silence between two pieces

## Overall loudness, 0 to 1.
@export_range(0.0, 1.0) var volume := 0.8
## Loudness of the music alone, 0 to 1. 0 turns it off.
@export_range(0.0, 1.0) var music_volume := 0.6

var gen: WorldGen
var player: Player
var interiors: Interiors

## For tests and tuning: footsteps played so far, and on what.
var steps_played := 0
var last_step_surface := ""

var _ambience := {}                # name -> AudioStreamPlayer
var _level := {}                   # name -> current loudness, 0 to 1
var _target := {}                  # name -> wanted loudness
var _steps := {}                   # surface -> Array of AudioStream
var _step_players: Array[AudioStreamPlayer] = []
var _next_step_player := 0
var _whoosh: Array[AudioStream] = []
var _whoosh_player: AudioStreamPlayer
var _music_player: AudioStreamPlayer
var _music := {"country": [], "city": []}
var _music_wait := 8.0
var _music_level := 0.0
var _city := 0.0
var _survey := 0.0
var _last := Vector2.ZERO
var _has_last := false
var _walked := 0.0
var _rng := RandomNumberGenerator.new()


func setup(p_gen: WorldGen, p_player: Player, p_interiors: Interiors) -> void:
	gen = p_gen
	player = p_player
	interiors = p_interiors
	_rng.randomize()

	for name: String in AMBIENCES:
		var stream := _load("amb_%s.ogg" % name)
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		if stream != null:
			if stream is AudioStreamOggVorbis:
				(stream as AudioStreamOggVorbis).loop = true
			p.stream = stream
		add_child(p)
		_ambience[name] = p
		_level[name] = 0.0
		_target[name] = 0.0

	for surface: String in ["grass", "hard", "wood"]:
		var list: Array = []
		for k in range(1, STEP_VARIANTS + 1):
			var stream := _load("step_%s_%d.wav" % [surface, k])
			if stream != null:
				list.append(stream)
		_steps[surface] = list
	for k in 3:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_step_players.append(p)

	for k in range(1, 3):
		var stream := _load("whoosh_%d.wav" % k)
		if stream != null:
			_whoosh.append(stream)
	_whoosh_player = AudioStreamPlayer.new()
	add_child(_whoosh_player)
	interiors.transition.connect(_on_transition)

	for kind: String in _music:
		var list: Array = _music[kind]
		for k in range(1, 9):
			if ResourceLoader.exists(DIR + "music_%s_%d.ogg" % [kind, k]):
				list.append(_load("music_%s_%d.ogg" % [kind, k]))
	_music_player = AudioStreamPlayer.new()
	add_child(_music_player)


func _ready() -> void:
	for name: String in _ambience:
		var p: AudioStreamPlayer = _ambience[name]
		if p.stream != null:
			p.play()


func _exit_tree() -> void:
	for child in get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()


func _load(file: String) -> AudioStream:
	if not ResourceLoader.exists(DIR + file):
		push_warning("Dérive: missing sound " + file)
		return null
	return load(DIR + file) as AudioStream


## Call every frame, indoors and outdoors.
func update(delta: float) -> void:
	_survey -= delta
	if _survey <= 0.0:
		_survey = 0.3
		_look_around()

	for name: String in _ambience:
		var want: float = _target[name]
		var now: float = move_toward(_level[name], want, delta * 0.7)
		_level[name] = now
		var p: AudioStreamPlayer = _ambience[name]
		p.volume_db = linear_to_db(maxf(now * volume, 0.0001))

	_footsteps()
	_play_music(delta)


## Decides how loud each ambience should be, from where the player is.
func _look_around() -> void:
	if interiors.active:
		_target["indoor"] = 0.9
		_target["country"] = 0.0
		_target["city"] = 0.0
		_target["water"] = 0.0
		return
	var p := player.world_position()
	var ground := gen.height(p.x, p.y)
	var above := maxf(player.position.y - ground, 0.0)

	# how much town there is around: 1 in the streets, 0 from 200 m away
	_city = 0.0
	var town := gen.town_at(p.x, p.y)
	if town != null:
		_city = 1.0 - smoothstep(0.0, 200.0, gen.town_distance(p.x, p.y, town))
		if not town.city:
			_city *= 0.6

	# how close a lake is: the lowest ground within 30 m
	var lowest := ground
	for k in 4:
		var a := k * TAU / 4.0
		lowest = minf(lowest, gen.height(p.x + cos(a) * 30.0, p.y + sin(a) * 30.0))
	var shore := 1.0 - smoothstep(-0.3, 5.0, lowest)

	# from high up the town fades and the wind takes over
	var height_fade := 1.0 - smoothstep(60.0, 300.0, above)
	_target["indoor"] = 0.0
	_target["city"] = _city * (0.35 + 0.65 * height_fade)
	_target["country"] = clampf((1.0 - _city) * 0.8 + smoothstep(20.0, 200.0, above) * 0.5, 0.0, 1.0)
	_target["water"] = shore * 0.8 * height_fade


func _footsteps() -> void:
	var indoor := interiors.active
	var here := interiors.local_position() if indoor else player.world_position()
	if not _has_last:
		_last = here
		_has_last = true
		return
	var moved := here.distance_to(_last)
	_last = here
	if moved > 3.0:
		_walked = 0.0          # a door, an elevator or a jump: not a step
		return
	var on_ground := indoor
	if not indoor and not player.flying:
		on_ground = player.position.y - gen.height(here.x, here.y) < 0.35
	if not on_ground:
		_walked = 0.0
		return
	_walked += moved
	var running := moved > 0.0 and moved / maxf(get_process_delta_time(), 0.001) > 6.0
	if _walked < (RUN_STRIDE if running else WALK_STRIDE):
		return
	_walked = 0.0

	var surface := "grass"
	if indoor:
		surface = "wood"
	else:
		var town := gen.town_at(here.x, here.y)
		if town != null and gen.town_distance(here.x, here.y, town) <= 0.0:
			surface = "hard"
		elif gen.road_distance(here.x, here.y) <= WorldGen.ROAD_HALF:
			surface = "hard"
	var list: Array = _steps[surface]
	if list.is_empty():
		return
	var p := _step_players[_next_step_player]
	_next_step_player = (_next_step_player + 1) % _step_players.size()
	p.stream = list[_rng.randi() % list.size()]
	p.pitch_scale = _rng.randf_range(0.92, 1.08)
	p.volume_db = linear_to_db(volume * _rng.randf_range(0.30, 0.42))
	p.play()
	last_step_surface = surface
	steps_played += 1


func _on_transition() -> void:
	if _whoosh.is_empty():
		return
	_whoosh_player.stream = _whoosh[_rng.randi() % _whoosh.size()]
	_whoosh_player.pitch_scale = _rng.randf_range(0.9, 1.1)
	_whoosh_player.volume_db = linear_to_db(volume * 0.5)
	_whoosh_player.play()


## A piece of music, then a long silence, then another: city pieces in
## town, country pieces elsewhere. Quieter indoors.
func _play_music(delta: float) -> void:
	var want := music_volume * volume * (0.35 if interiors.active else 0.55)
	_music_level = move_toward(_music_level, want, delta * 0.4)
	_music_player.volume_db = linear_to_db(maxf(_music_level, 0.0001))
	if _music_player.playing or music_volume <= 0.0:
		return
	_music_wait -= delta
	if _music_wait > 0.0:
		return
	_music_wait = _rng.randf_range(MUSIC_GAP.x, MUSIC_GAP.y)
	var list: Array = _music["city" if _city > 0.5 else "country"]
	if list.is_empty():
		return
	_music_player.stream = list[_rng.randi() % list.size()]
	_music_player.play()
