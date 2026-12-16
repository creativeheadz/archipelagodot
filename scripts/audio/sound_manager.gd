class_name SoundManager
extends Node
## Period acoustic music, Old Forge Radio mixer, coastal surf & combat/victory/defeat cues.
## Loads .ogg streams via ResourceLoader / FileAccess bytes so audio works identically in
## both the Godot editor AND exported .pck / Linux AppImage builds.

var music_player: AudioStreamPlayer
var ambience_player: AudioStreamPlayer
var sfx_player: AudioStreamPlayer

var music_volume: float = 0.55
var ambience_volume: float = 0.45
var sfx_volume: float = 0.65
var muted: bool = false

const RADIO_TRACKS: Array[String] = [
	"res://assets/sounds/music_market_day.ogg",
	"res://assets/sounds/music_harvest_season.ogg",
	"res://assets/sounds/music_old_tower_inn.ogg",
	"res://assets/sounds/music_bards_tale.ogg",
	"res://assets/sounds/music_exploration.ogg",
	"res://assets/sounds/music_kings_feast.ogg",
	"res://assets/sounds/music_minstrel_dance.ogg",
	"res://assets/sounds/music_rejoicing.ogg",
	"res://assets/sounds/music_rising_moon.ogg",
	"res://assets/sounds/music_lament.ogg",
]
const DUSK_TRACKS: Array[String] = [
	"res://assets/sounds/music_rising_moon.ogg",
	"res://assets/sounds/music_old_tower_inn.ogg",
	"res://assets/sounds/music_lament.ogg",
]
const TRACK_BATTLE := "res://assets/sounds/music_battle.ogg"
const TRACK_VICTORY := "res://assets/sounds/music_victory_theme.ogg"
const TRACK_DEFEAT := "res://assets/sounds/music_defeat_theme.ogg"

var _track_idx: int = 0
var _cur_track_name: String = "Market Day"
var _is_dusk_mood: bool = false
var _music_mode: String = "peace" # "peace", "battle", "fanfare"
var _fanfare_lock: float = 0.0
var _stream_cache: Dictionary = {}

var _sfx_wood_click: AudioStreamWAV
var _sfx_place_thump: AudioStreamWAV
var _sfx_brass_chime: AudioStreamWAV
var _sfx_bow_twang: AudioStreamWAV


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
	_sfx_bow_twang = _gen_wood_tap(0.09, 290.0)

	_start_ambience()
	_apply_volumes()
	play_next_track(false)


func _load_ogg(path: String) -> AudioStream:
	if _stream_cache.has(path):
		return _stream_cache[path]
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is AudioStream:
			stream = loaded
	if stream == null and FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() > 0:
			stream = AudioStreamOggVorbis.load_from_buffer(bytes)
	if stream != null:
		_stream_cache[path] = stream
	return stream


func _start_ambience() -> void:
	var stream := _load_ogg("res://assets/sounds/ocean_ambience.ogg")
	if stream != null:
		if stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = true
		ambience_player.stream = stream
		ambience_player.play()


func set_day_mood(day_key: int) -> void:
	var want_dusk := day_key == SimEngine.DayKey.DUSK or day_key == SimEngine.DayKey.NIGHT
	if want_dusk != _is_dusk_mood:
		_is_dusk_mood = want_dusk
		if _music_mode == "peace":
			play_next_track(true)


func update_combat_music(dt: float, combat_heat: float) -> void:
	if _fanfare_lock > 0.0:
		_fanfare_lock -= dt
		if _fanfare_lock <= 0.0:
			_music_mode = "peace"
			play_next_track(true)
		return
	if combat_heat > 0.5 and _music_mode != "battle":
		_music_mode = "battle"
		_play_specific(TRACK_BATTLE, true, "Battle Stations")
	elif combat_heat <= 0.0 and _music_mode == "battle":
		_music_mode = "peace"
		play_next_track(true)


func play_war_fanfare(victory: bool) -> void:
	_music_mode = "fanfare"
	_fanfare_lock = 14.0
	if victory:
		_play_specific(TRACK_VICTORY, false, "Victory Theme")
	else:
		_play_specific(TRACK_DEFEAT, false, "Defeat Theme")


func play_radio_track(index: int) -> void:
	if index < 0 or index >= RADIO_TRACKS.size():
		return
	_music_mode = "peace"
	_fanfare_lock = 0.0
	_track_idx = index
	var path: String = RADIO_TRACKS[index]
	_play_specific(path, false, _label_for_path(path))


func get_radio_track_names() -> Array[String]:
	var out: Array[String] = []
	for p in RADIO_TRACKS:
		out.append(_label_for_path(p))
	return out


func _label_for_path(path: String) -> String:
	return path.get_file().get_basename().replace("music_", "").replace("_", " ").capitalize()


func _play_specific(path: String, loop_flag: bool, label: String) -> void:
	var stream := _load_ogg(path)
	if stream != null:
		if stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = loop_flag
		music_player.stream = stream
		music_player.play()
		_cur_track_name = label


func play_next_track(advance: bool = true) -> void:
	var pool: Array[String] = DUSK_TRACKS if _is_dusk_mood else RADIO_TRACKS
	if pool.is_empty():
		return
	if advance:
		_track_idx = (_track_idx + 1) % pool.size()
	else:
		_track_idx = _track_idx % pool.size()
	var path: String = pool[_track_idx]
	_play_specific(path, false, _label_for_path(path))


func _on_music_finished() -> void:
	if _music_mode == "fanfare":
		_music_mode = "peace"
		_fanfare_lock = 0.0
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
	if muted or sfx_volume <= 0.01: return
	sfx_player.stream = _sfx_wood_click
	sfx_player.play()


func play_place() -> void:
	if muted or sfx_volume <= 0.01: return
	sfx_player.stream = _sfx_place_thump
	sfx_player.play()


func play_chime() -> void:
	if muted or sfx_volume <= 0.01: return
	sfx_player.stream = _sfx_brass_chime
	sfx_player.play()


func play_shot() -> void:
	if muted or sfx_volume <= 0.01 or sfx_player.playing: return
	sfx_player.stream = _sfx_bow_twang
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
