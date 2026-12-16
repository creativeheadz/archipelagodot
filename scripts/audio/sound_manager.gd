class_name SoundManager
extends Node
## Period acoustic music & coastal soundscape (Design Bible Section 16).
## Uses the bundled CC0 .ogg loops from res://assets/sounds/ plus subtle
## procedurally synthesized wood/brass/parchment UI clicks — never synthetic beeps.

var music_player: AudioStreamPlayer
var ambience_player: AudioStreamPlayer
var sfx_player: AudioStreamPlayer

var music_volume: float = 0.55
var ambience_volume: float = 0.45
var sfx_volume: float = 0.65
var muted: bool = false

var _day_tracks: Array[String] = [
	"res://assets/sounds/music_market_day.ogg",
	"res://assets/sounds/music_harvest_season.ogg",
	"res://assets/sounds/music_old_tower_inn.ogg",
	"res://assets/sounds/music_bards_tale.ogg",
	"res://assets/sounds/music_exploration.ogg",
]
var _dusk_tracks: Array[String] = [
	"res://assets/sounds/music_rising_moon.ogg",
	"res://assets/sounds/music_old_tower_inn.ogg",
]
var _track_idx: int = 0
var _cur_track_name: String = "Market Day"
var _is_dusk_mood: bool = false
var _sfx_wood_click: AudioStreamWAV
var _sfx_place_thump: AudioStreamWAV
var _sfx_brass_chime: AudioStreamWAV


func setup() -> void:
	music_player = AudioStreamPlayer.new()
	music_player.finished.connect(_on_music_finished)
	add_child(music_player)

	ambience_player = AudioStreamPlayer.new()
	add_child(ambience_player)

	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)

	_sfx_wood_click = _gen_wood_tap(0.055, 420.0)
	_sfx_place_thump = _gen_wood_tap(0.11, 185.0)
	_sfx_brass_chime = _gen_brass_chime(0.24, 660.0)

	_start_ambience()
	_apply_volumes()
	play_next_track(false)


func _start_ambience() -> void:
	var path := "res://assets/sounds/ocean_ambience.ogg"
	if FileAccess.file_exists(path):
		var stream := AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(path))
		if stream != null:
			stream.loop = true
			ambience_player.stream = stream
			ambience_player.play()


func set_day_mood(day_key: int) -> void:
	var want_dusk := day_key == SimEngine.DayKey.DUSK or day_key == SimEngine.DayKey.NIGHT
	if want_dusk != _is_dusk_mood:
		_is_dusk_mood = want_dusk
		play_next_track(true)


func play_next_track(advance: bool = true) -> void:
	var pool := _dusk_tracks if _is_dusk_mood else _day_tracks
	if pool.is_empty():
		return
	if advance:
		_track_idx = (_track_idx + 1) % pool.size()
	else:
		_track_idx = _track_idx % pool.size()
	var path: String = pool[_track_idx]
	if FileAccess.file_exists(path):
		var stream := AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(path))
		if stream != null:
			stream.loop = false
			music_player.stream = stream
			music_player.play()
			_cur_track_name = path.get_file().get_basename().replace("music_", "").replace("_", " ").capitalize()


func _on_music_finished() -> void:
	play_next_track(true)


func get_track_label() -> String:
	return _cur_track_name


func set_volumes(music: float, ambience: float, sfx: float, is_muted: bool) -> void:
	music_volume = clampf(music, 0.0, 1.0)
	ambience_volume = clampf(ambience, 0.0, 1.0)
	sfx_volume = clampf(sfx, 0.0, 1.0)
	muted = is_muted
	_apply_volumes()


func _apply_volumes() -> void:
	var m_mul := 0.0 if muted else 1.0
	music_player.volume_db = linear_to_db(maxf(0.0001, music_volume * m_mul))
	ambience_player.volume_db = linear_to_db(maxf(0.0001, ambience_volume * m_mul))
	sfx_player.volume_db = linear_to_db(maxf(0.0001, sfx_volume * m_mul))


func play_click() -> void:
	if muted or sfx_volume <= 0.01:
		return
	sfx_player.stream = _sfx_wood_click
	sfx_player.play()


func play_place() -> void:
	if muted or sfx_volume <= 0.01:
		return
	sfx_player.stream = _sfx_place_thump
	sfx_player.play()


func play_chime() -> void:
	if muted or sfx_volume <= 0.01:
		return
	sfx_player.stream = _sfx_brass_chime
	sfx_player.play()


func _gen_wood_tap(dur: float, freq: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(dur * float(rate))
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq)
	for i in range(count):
		var t := float(i) / float(rate)
		var env := exp(-t * 48.0)
		var s := (sin(t * TAU * freq) * 0.55 + sin(t * TAU * freq * 1.48) * 0.25 + rng.randf_range(-0.2, 0.2)) * env * 0.45
		var v := clampi(int(s * 32767.0), -32768, 32767)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func _gen_brass_chime(dur: float, freq: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(dur * float(rate))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in range(count):
		var t := float(i) / float(rate)
		var env := exp(-t * 11.0)
		var s := (sin(t * TAU * freq) * 0.5 + sin(t * TAU * freq * 2.0) * 0.22 + sin(t * TAU * freq * 3.01) * 0.12) * env * 0.35
		var v := clampi(int(s * 32767.0), -32768, 32767)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav
