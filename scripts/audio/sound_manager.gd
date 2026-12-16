class_name SoundManager
extends Node
## Period acoustic music, live Old Forge Radio (AzuraCast HTTPS MP3 streaming + Now-Playing JSON),
## custom local music folder (.ogg/.mp3/.wav), custom MP3 radio URL, coastal surf & combat cues.
## Built purely on Godot 4.4 APIs (HTTPClient + TLSOptions + AudioStreamMP3/OggVorbis/WAV) so it
## works identically in the editor, exported Linux AppImages, tarballs, and Windows builds.

signal status_changed

const SRC_BUILTIN := "builtin"
const SRC_OLD_FORGE_GLOBAL := "old_forge_global"
const SRC_OLD_FORGE_UK := "old_forge_uk"
const SRC_CUSTOM_FOLDER := "custom_folder"
const SRC_CUSTOM_URL := "custom_url"

const OLD_FORGE_GLOBAL_STREAM := "https://radio.oldforge.tech/listen/global/radio.mp3"
const OLD_FORGE_UK_STREAM := "https://radio.oldforge.tech/listen/uk/radio.mp3"
const OLD_FORGE_GLOBAL_NOWPLAYING := "https://radio.oldforge.tech/api/nowplaying/global"
const OLD_FORGE_UK_NOWPLAYING := "https://radio.oldforge.tech/api/nowplaying/uk"

const SOURCE_LABELS := {
	SRC_BUILTIN: "Built-in Medieval Lute & Folk (10 tracks)",
	SRC_OLD_FORGE_GLOBAL: "Old Forge Radio — Global (Classical & 78s)",
	SRC_OLD_FORGE_UK: "Old Forge Radio — UK (Extended + Jazz/Blues)",
	SRC_CUSTOM_FOLDER: "Custom Music Folder (.ogg / .mp3 / .wav)",
	SRC_CUSTOM_URL: "Custom Radio Stream (MP3 URL)",
}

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

const NOWPLAYING_POLL_SEC := 25.0
const OVERLAP_FRAMES := 6
const CHUNK_SEC := 2.00
const MIN_PREBUFFER_CHUNKS := 2

# MPEG bitrate & sample-rate tables for exact frame-boundary slicing
const MPEG1_L1_BR: Array[int] = [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0]
const MPEG1_L2_BR: Array[int] = [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0]
const MPEG1_L3_BR: Array[int] = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0]
const MPEG2_L1_BR: Array[int] = [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, 0]
const MPEG2_L23_BR: Array[int] = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0]
const MPEG1_SR: Array[int] = [44100, 48000, 32000]
const MPEG2_SR: Array[int] = [22050, 24000, 16000]
const MPEG25_SR: Array[int] = [11025, 12000, 8000]

var music_player: AudioStreamPlayer
var ambience_player: AudioStreamPlayer
var sfx_player: AudioStreamPlayer
var _radio_players: Array[AudioStreamPlayer] = []
var _nowplaying_http: HTTPRequest

var music_volume: float = 0.55
var ambience_volume: float = 0.45
var sfx_volume: float = 0.65
var music_enabled: bool = true
var ambience_enabled: bool = true
var sfx_enabled: bool = true
var muted: bool = false
var offline_mode: bool = false

var music_source: String = SRC_BUILTIN
var custom_music_dir: String = ""
var custom_radio_url: String = OLD_FORGE_GLOBAL_STREAM

var _track_idx: int = 0
var _custom_tracks: Array[String] = []
var _custom_idx: int = 0
var _cur_track_name: String = "Market Day"
var _is_dusk_mood: bool = false
var _music_mode: String = "peace" # "peace", "battle", "fanfare"
var _fanfare_lock: float = 0.0
var _stream_cache: Dictionary = {}

# Live radio playback state
var _radio_worker: RadioStreamWorker = null
var _retired_workers: Array[RadioStreamWorker] = []
var _radio_active_idx: int = 0
var _radio_active_len: float = 0.0
var _radio_active_frame_dur: float = 0.026122
var _radio_active_frames: int = 0
var _radio_xfade_t: float = -1.0
var _radio_xfade_dur: float = 0.055
var _radio_xfade_from: int = 0
var _radio_xfade_to: int = 1
var _radio_fadein_t: float = -1.0
var _radio_buffering: bool = true
var _radio_stalls: int = 0
var _radio_now_playing: String = ""
var _radio_status_cache: String = "Idle"
var _nowplaying_timer: float = 0.0
var _nowplaying_inflight: bool = false
var _last_emitted_status: String = ""
var _last_emitted_track: String = ""

var _sfx_wood_click: AudioStreamWAV
var _sfx_place_thump: AudioStreamWAV
var _sfx_brass_chime: AudioStreamWAV
var _sfx_bow_twang: AudioStreamWAV


# ---------------------------------------------------------------------------
# BACKGROUND THREADED HTTPS/HTTP MP3 STREAM WORKER
# ---------------------------------------------------------------------------

class RadioStreamWorker extends RefCounted:
	var url: String = ""
	var station_label: String = ""
	var _mutex: Mutex = Mutex.new()
	var _thread: Thread = Thread.new()
	var _stop_requested: bool = false
	var _paused: bool = false
	var _status: String = "Connecting..."
	var _icy_name: String = ""
	var _chunks: Array[Dictionary] = []
	var _total_chunks_produced: int = 0

	func start(stream_url: String, label: String) -> void:
		url = stream_url.strip_edges()
		station_label = label
		_stop_requested = false
		_status = "Connecting to %s..." % label
		_thread.start(_run)

	func request_stop() -> void:
		_mutex.lock()
		_stop_requested = true
		_mutex.unlock()

	func set_paused(p: bool) -> void:
		_mutex.lock()
		_paused = p
		if p:
			_chunks.clear()
		_mutex.unlock()

	func is_alive() -> bool:
		return _thread.is_started() and _thread.is_alive()

	func join() -> void:
		request_stop()
		if _thread.is_started():
			_thread.wait_to_finish()

	func pop_chunk() -> Dictionary:
		_mutex.lock()
		var out: Dictionary = {}
		if not _chunks.is_empty():
			out = _chunks.pop_front()
		_mutex.unlock()
		return out

	func queued_count() -> int:
		_mutex.lock()
		var c := _chunks.size()
		_mutex.unlock()
		return c

	func total_chunks_produced() -> int:
		_mutex.lock()
		var c := _total_chunks_produced
		_mutex.unlock()
		return c

	func get_status() -> String:
		_mutex.lock()
		var s := _status
		_mutex.unlock()
		return s

	func get_icy_name() -> String:
		_mutex.lock()
		var s := _icy_name
		_mutex.unlock()
		return s

	func _set_status(s: String) -> void:
		_mutex.lock()
		_status = s
		_mutex.unlock()

	func _is_stopped() -> bool:
		_mutex.lock()
		var st := _stop_requested
		_mutex.unlock()
		return st

	func _is_paused() -> bool:
		_mutex.lock()
		var p := _paused
		_mutex.unlock()
		return p

	func _push_chunk(chunk: Dictionary) -> void:
		_mutex.lock()
		if not _paused and not _stop_requested:
			while _chunks.size() >= 6:
				_chunks.pop_front()
			_chunks.append(chunk)
			_total_chunks_produced += 1
		_mutex.unlock()

	func _delay_interruptible(total_ms: int) -> bool:
		var elapsed := 0
		while elapsed < total_ms:
			if _is_stopped():
				return false
			var step := mini(40, total_ms - elapsed)
			OS.delay_msec(step)
			elapsed += step
		return not _is_stopped()

	func _run() -> void:
		var backoff_ms := 2000
		while not _is_stopped():
			var outcome := _stream_once(url)
			if _is_stopped():
				break
			if outcome == "fatal":
				# e.g., HTTP 451 geo-block or invalid URL — don't hammer server
				break
			if outcome == "connected":
				backoff_ms = 2000
			if not _delay_interruptible(backoff_ms):
				break
			backoff_ms = mini(8000, backoff_ms * 2)

	func _stream_once(initial_url: String) -> String:
		var cur_url := initial_url
		var client := HTTPClient.new()
		var connected_once := false

		for _hop in range(6):
			if _is_stopped():
				client.close()
				return "stopped"
			var parsed := SoundManager.parse_http_url(cur_url)
			if not bool(parsed.get("ok", false)):
				_set_status("Invalid stream URL (must start with http:// or https://)")
				return "fatal"

			var use_tls: bool = bool(parsed["use_tls"])
			var host: String = str(parsed["host"])
			var port: int = int(parsed["port"])
			var path: String = str(parsed["path"])

			_set_status("Connecting to %s..." % host)
			client.close()
			var tls_opts: TLSOptions = TLSOptions.client() if use_tls else null
			var err := client.connect_to_host(host, port, tls_opts)
			if err != OK:
				_set_status("Could not connect to %s (err %d)" % [host, err])
				return "retry"

			var t0 := Time.get_ticks_msec()
			while not _is_stopped():
				client.poll()
				var st := client.get_status()
				if st == HTTPClient.STATUS_CONNECTED:
					break
				if st in [
					HTTPClient.STATUS_CANT_CONNECT,
					HTTPClient.STATUS_CANT_RESOLVE,
					HTTPClient.STATUS_CONNECTION_ERROR,
					HTTPClient.STATUS_TLS_HANDSHAKE_ERROR,
					HTTPClient.STATUS_DISCONNECTED,
				]:
					_set_status("Connection failed (%s)" % host)
					client.close()
					return "retry"
				if Time.get_ticks_msec() - t0 > 12000:
					_set_status("Connection timed out (%s)" % host)
					client.close()
					return "retry"
				OS.delay_msec(10)

			if _is_stopped():
				client.close()
				return "stopped"

			var req_headers := PackedStringArray([
				"User-Agent: Archipelago-Godot/0.2.2 (OldForgeRadio)",
				"Accept: audio/mpeg, audio/*, */*",
				"Icy-MetaData: 0",
				"Connection: keep-alive",
			])
			err = client.request(HTTPClient.METHOD_GET, path, req_headers)
			if err != OK:
				_set_status("HTTP request error (%d)" % err)
				client.close()
				return "retry"

			# Wait for response headers
			var t_hdr := Time.get_ticks_msec()
			while not _is_stopped():
				client.poll()
				var st := client.get_status()
				if client.has_response():
					break
				if st in [
					HTTPClient.STATUS_DISCONNECTED,
					HTTPClient.STATUS_CONNECTION_ERROR,
					HTTPClient.STATUS_CANT_CONNECT,
				]:
					_set_status("Stream disconnected before headers")
					client.close()
					return "retry"
				if Time.get_ticks_msec() - t_hdr > 12000:
					_set_status("Timed out waiting for stream headers")
					client.close()
					return "retry"
				OS.delay_msec(10)

			if _is_stopped():
				client.close()
				return "stopped"

			var code := client.get_response_code()
			var headers := client.get_response_headers_as_dictionary()

			# Redirect handling
			if code in [301, 302, 303, 307, 308]:
				var loc := ""
				for k in headers.keys():
					if str(k).to_lower() == "location":
						loc = str(headers[k]).strip_edges()
						break
				if loc.is_empty():
					_set_status("Redirect without Location header")
					client.close()
					return "retry"
				if loc.begins_with("/"):
					var scheme := "https" if use_tls else "http"
					loc = "%s://%s:%d%s" % [scheme, host, port, loc]
				cur_url = loc
				continue

			if code == 451:
				_set_status("UK stream unavailable outside UK (HTTP 451) — switch to Global")
				client.close()
				return "fatal"
			if code != 200:
				_set_status("Stream returned HTTP %d" % code)
				client.close()
				return "retry"

			# Extract icy-name if present
			for k in headers.keys():
				if str(k).to_lower() == "icy-name":
					var nm := str(headers[k]).strip_edges()
					if not nm.is_empty():
						_mutex.lock()
						_icy_name = nm
						_mutex.unlock()
					break

			connected_once = true
			_set_status("Buffering %s..." % station_label)

			# Read live MP3 bytes and slice cleanly on exact MPEG frame boundaries with 6-frame overlap
			var raw_buf := PackedByteArray()
			var frame_list: Array[PackedByteArray] = []
			var prev_tail: Array[PackedByteArray] = []
			var acc_dur: float = 0.0
			var last_frame_dur: float = 0.026122
			var first_chunk := true
			var last_data_ms := Time.get_ticks_msec()

			while not _is_stopped():
				client.poll()
				var st := client.get_status()
				if st == HTTPClient.STATUS_BODY:
					var chunk := client.read_response_body_chunk()
					if chunk.size() > 0:
						last_data_ms = Time.get_ticks_msec()
						if _is_paused():
							raw_buf.clear()
							frame_list.clear()
							prev_tail.clear()
							acc_dur = 0.0
							first_chunk = true
							continue
						raw_buf.append_array(chunk)
						# Extract complete MPEG audio frames from raw_buf
						var extracted := SoundManager.extract_mpeg_frames(raw_buf)
						var new_frames: Array = extracted["frames"]
						raw_buf = extracted["remainder"]
						if float(extracted["frame_dur"]) > 0.001:
							last_frame_dur = float(extracted["frame_dur"])
						for fr in new_frames:
							frame_list.append(fr)
							acc_dur += last_frame_dur
						# Cap runaway garbage if non-MP3 data was fed
						if raw_buf.size() > 131072:
							raw_buf = raw_buf.slice(raw_buf.size() - 8192)
						var target_sec := SoundManager.CHUNK_SEC
						if acc_dur >= target_sec and frame_list.size() >= 8:
							var out_bytes := PackedByteArray()
							var lead_count := 0
							if not first_chunk and not prev_tail.is_empty():
								for tf in prev_tail:
									out_bytes.append_array(tf)
								lead_count = prev_tail.size()
							for fr in frame_list:
								out_bytes.append_array(fr)
							var total_frames := lead_count + frame_list.size()
							# Save last OVERLAP_FRAMES frames for the next chunk's bit-reservoir & MDCT overlap
							prev_tail.clear()
							var keep_start := maxi(0, frame_list.size() - SoundManager.OVERLAP_FRAMES)
							for k_i in range(keep_start, frame_list.size()):
								prev_tail.append(frame_list[k_i])
							frame_list.clear()
							acc_dur = 0.0
							_push_chunk({
								"bytes": out_bytes,
								"frame_dur": last_frame_dur,
								"lead_frames": lead_count,
								"total_frames": total_frames,
								"is_first": first_chunk,
							})
							first_chunk = false
							_set_status("Live — %s" % station_label)
					else:
						if Time.get_ticks_msec() - last_data_ms > 15000:
							_set_status("Stream stalled — reconnecting...")
							break
						OS.delay_msec(8)
				elif st == HTTPClient.STATUS_CONNECTED or st == HTTPClient.STATUS_DISCONNECTED:
					_set_status("Stream ended — reconnecting...")
					break
				else:
					_set_status("Stream error — reconnecting...")
					break

			client.close()
			return "connected" if connected_once else "retry"

		client.close()
		_set_status("Too many redirects")
		return "retry"


# ---------------------------------------------------------------------------
# STATIC MPEG FRAME & URL HELPERS (ALSO UNIT-TESTED)
# ---------------------------------------------------------------------------

static func parse_http_url(raw_url: String) -> Dictionary:
	var u := raw_url.strip_edges()
	var use_tls := false
	var rest := ""
	if u.begins_with("https://"):
		use_tls = true
		rest = u.substr(8)
	elif u.begins_with("http://"):
		use_tls = false
		rest = u.substr(7)
	else:
		return {"ok": false}
	var slash := rest.find("/")
	var host_port := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	if host_port.is_empty():
		return {"ok": false}
	var host := host_port
	var port := 443 if use_tls else 80
	var colon := host_port.rfind(":")
	if colon > 0 and host_port.find("]") < colon:
		host = host_port.substr(0, colon)
		var port_s := host_port.substr(colon + 1)
		if port_s.is_valid_int():
			port = int(port_s)
	return {"ok": true, "use_tls": use_tls, "host": host, "port": port, "path": path}


static func parse_mpeg_header(buf: PackedByteArray, pos: int) -> Dictionary:
	if pos < 0 or pos + 4 > buf.size():
		return {"valid": false}
	var b0: int = buf[pos]
	var b1: int = buf[pos + 1]
	if b0 != 0xFF or (b1 & 0xE0) != 0xE0:
		return {"valid": false}
	var ver: int = (b1 >> 3) & 0x03
	var layer: int = (b1 >> 1) & 0x03
	if ver == 1 or layer == 0:
		return {"valid": false}
	var b2: int = buf[pos + 2]
	var br_idx: int = (b2 >> 4) & 0x0F
	var sr_idx: int = (b2 >> 2) & 0x03
	var pad: int = (b2 >> 1) & 0x01
	if br_idx == 0 or br_idx == 15 or sr_idx == 3:
		return {"valid": false}

	var br_kbps: int = 0
	if ver == 3:
		if layer == 3:
			br_kbps = MPEG1_L1_BR[br_idx]
		elif layer == 2:
			br_kbps = MPEG1_L2_BR[br_idx]
		else:
			br_kbps = MPEG1_L3_BR[br_idx]
	else:
		if layer == 3:
			br_kbps = MPEG2_L1_BR[br_idx]
		else:
			br_kbps = MPEG2_L23_BR[br_idx]
	if br_kbps <= 0:
		return {"valid": false}

	var sr: int = 0
	if ver == 3:
		sr = MPEG1_SR[sr_idx]
	elif ver == 2:
		sr = MPEG2_SR[sr_idx]
	else:
		sr = MPEG25_SR[sr_idx]

	var bitrate_bps: int = br_kbps * 1000
	var frame_len: int = 0
	var spf: int = 1152
	if layer == 3:
		spf = 384
		frame_len = int((12 * bitrate_bps) / sr + pad) * 4
	elif layer == 2 or (ver == 3 and layer == 1):
		spf = 1152
		frame_len = int((144 * bitrate_bps) / sr) + pad
	else:
		spf = 576
		frame_len = int((72 * bitrate_bps) / sr) + pad

	if frame_len < 16 or frame_len > 4096:
		return {"valid": false}

	return {
		"valid": true,
		"version": ver,
		"layer": layer,
		"sample_rate": sr,
		"bitrate_kbps": br_kbps,
		"frame_len": frame_len,
		"frame_dur": float(spf) / float(sr),
	}


static func extract_mpeg_frames(buf: PackedByteArray) -> Dictionary:
	var frames: Array[PackedByteArray] = []
	var frame_dur: float = 0.0
	var pos: int = 0
	var n: int = buf.size()

	while pos + 4 <= n:
		# Skip ID3v2 tag if present at start of stream/track
		if pos + 10 <= n and buf[pos] == 0x49 and buf[pos + 1] == 0x44 and buf[pos + 2] == 0x33:
			var tag_size := ((buf[pos + 6] & 0x7F) << 21) | ((buf[pos + 7] & 0x7F) << 14) | ((buf[pos + 8] & 0x7F) << 7) | (buf[pos + 9] & 0x7F)
			if pos + 10 + tag_size > n:
				break
			pos += 10 + tag_size
			continue

		if buf[pos] != 0xFF or (buf[pos + 1] & 0xE0) != 0xE0:
			pos += 1
			continue

		var hdr := parse_mpeg_header(buf, pos)
		if not bool(hdr["valid"]):
			pos += 1
			continue

		var flen: int = int(hdr["frame_len"])
		# Wait until we have this full frame plus 4 bytes of the next frame to confirm sync!
		if pos + flen + 4 > n:
			break

		var nxt := parse_mpeg_header(buf, pos + flen)
		if not bool(nxt["valid"]) or int(nxt["version"]) != int(hdr["version"]) or int(nxt["layer"]) != int(hdr["layer"]) or int(nxt["sample_rate"]) != int(hdr["sample_rate"]):
			pos += 1
			continue

		frames.append(buf.slice(pos, pos + flen))
		frame_dur = float(hdr["frame_dur"])
		pos += flen

	var remainder := buf.slice(pos) if pos < n else PackedByteArray()
	return {"frames": frames, "remainder": remainder, "frame_dur": frame_dur}


# ---------------------------------------------------------------------------
# LIFECYCLE & SETUP
# ---------------------------------------------------------------------------

func setup() -> void:
	music_player = AudioStreamPlayer.new()
	music_player.finished.connect(_on_music_finished)
	add_child(music_player)

	for i in range(2):
		var rp := AudioStreamPlayer.new()
		add_child(rp)
		_radio_players.append(rp)

	ambience_player = AudioStreamPlayer.new()
	add_child(ambience_player)

	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)

	_nowplaying_http = HTTPRequest.new()
	_nowplaying_http.timeout = 8.0
	_nowplaying_http.request_completed.connect(_on_nowplaying_completed)
	add_child(_nowplaying_http)

	_sfx_wood_click = _gen_wood_tap(0.055, 420.0)
	_sfx_place_thump = _gen_wood_tap(0.11, 185.0)
	_sfx_brass_chime = _gen_brass_chime(0.24, 660.0)
	_sfx_bow_twang = _gen_wood_tap(0.09, 290.0)

	_start_ambience()
	_apply_volumes()
	if music_source == SRC_BUILTIN:
		play_next_track(false)


func apply_settings(s: SettingsManager) -> void:
	music_volume = s.music_volume
	ambience_volume = s.ambience_volume
	sfx_volume = s.sfx_volume
	music_enabled = s.music_enabled
	ambience_enabled = s.ambience_enabled
	sfx_enabled = s.sfx_enabled
	muted = s.muted
	custom_music_dir = s.custom_music_dir
	custom_radio_url = s.custom_radio_url
	_apply_volumes()
	set_music_source(s.music_source)


func _exit_tree() -> void:
	_stop_radio_stream()
	for w in _retired_workers:
		w.join()
	_retired_workers.clear()
	for rp in _radio_players:
		if rp != null:
			rp.stop()
			rp.stream = null
	if music_player != null:
		music_player.stop()
		music_player.stream = null
	if ambience_player != null:
		ambience_player.stop()
		ambience_player.stream = null
	if sfx_player != null:
		sfx_player.stop()
		sfx_player.stream = null
	_stream_cache.clear()


func _process(delta: float) -> void:
	# Reap finished retired radio workers without blocking
	var i := _retired_workers.size() - 1
	while i >= 0:
		if not _retired_workers[i].is_alive():
			_retired_workers[i].join()
			_retired_workers.remove_at(i)
		i -= 1

	if _is_radio_source():
		_tick_radio_playback(delta)
		_tick_nowplaying(delta)
	_check_emit_status_changed()


func _check_emit_status_changed() -> void:
	var st := get_radio_status()
	var trk := get_track_label()
	if st != _last_emitted_status or trk != _last_emitted_track:
		_last_emitted_status = st
		_last_emitted_track = trk
		status_changed.emit()


# ---------------------------------------------------------------------------
# SOURCE SELECTION & LIVE RADIO PLAYBACK
# ---------------------------------------------------------------------------

func _is_radio_source() -> bool:
	return music_source in [SRC_OLD_FORGE_GLOBAL, SRC_OLD_FORGE_UK, SRC_CUSTOM_URL]


func get_music_source() -> String:
	return music_source


func get_source_label(src: String = "") -> String:
	var k := music_source if src.is_empty() else src
	return str(SOURCE_LABELS.get(k, k))


func set_music_source(src: String) -> void:
	if not (src in [SRC_BUILTIN, SRC_OLD_FORGE_GLOBAL, SRC_OLD_FORGE_UK, SRC_CUSTOM_FOLDER, SRC_CUSTOM_URL]):
		src = SRC_BUILTIN
	music_source = src
	_music_mode = "peace"
	_fanfare_lock = 0.0

	if _is_radio_source():
		if music_player != null:
			music_player.stop()
		_start_radio_stream()
	else:
		_stop_radio_stream()
		_radio_now_playing = ""
		if src == SRC_CUSTOM_FOLDER:
			if _custom_tracks.is_empty() and not custom_music_dir.strip_edges().is_empty():
				reload_custom_folder(custom_music_dir)
			if not _custom_tracks.is_empty():
				_play_custom_index(_custom_idx)
			else:
				if music_player != null:
					music_player.stop()
				_cur_track_name = "No custom folder loaded"
		else:
			play_next_track(false)
	_apply_volumes()
	_check_emit_status_changed()


func reconnect_radio() -> void:
	if _is_radio_source():
		_start_radio_stream()
		_check_emit_status_changed()


func _active_radio_url() -> String:
	match music_source:
		SRC_OLD_FORGE_GLOBAL:
			return OLD_FORGE_GLOBAL_STREAM
		SRC_OLD_FORGE_UK:
			return OLD_FORGE_UK_STREAM
		SRC_CUSTOM_URL:
			return custom_radio_url.strip_edges()
	return ""


func _active_radio_station_name() -> String:
	match music_source:
		SRC_OLD_FORGE_GLOBAL:
			return "Old Forge Radio (Global)"
		SRC_OLD_FORGE_UK:
			return "Old Forge Radio (UK)"
		SRC_CUSTOM_URL:
			if _radio_worker != null:
				var icy := _radio_worker.get_icy_name()
				if not icy.is_empty():
					return icy
			return "Custom Radio Stream"
	return "Radio"


func _active_nowplaying_url() -> String:
	match music_source:
		SRC_OLD_FORGE_GLOBAL:
			return OLD_FORGE_GLOBAL_NOWPLAYING
		SRC_OLD_FORGE_UK:
			return OLD_FORGE_UK_NOWPLAYING
	return ""


func _start_radio_stream() -> void:
	_stop_radio_stream()
	_radio_now_playing = ""
	_nowplaying_timer = 0.0
	if offline_mode:
		_radio_status_cache = "Offline (showcase mode)"
		return
	var target_url := _active_radio_url()
	if target_url.is_empty():
		_radio_status_cache = "Enter an http:// or https:// MP3 stream URL"
		return
	var worker := RadioStreamWorker.new()
	var paused_now := muted or not music_enabled or _music_mode != "peace"
	worker.set_paused(paused_now)
	worker.start(target_url, _active_radio_station_name())
	_radio_worker = worker
	_radio_status_cache = worker.get_status()
	_poll_nowplaying_now()


func _stop_radio_stream() -> void:
	if _radio_worker != null:
		_radio_worker.request_stop()
		_retired_workers.append(_radio_worker)
		_radio_worker = null
	for rp in _radio_players:
		if rp != null:
			rp.stop()
	_radio_xfade_t = -1.0
	_radio_fadein_t = -1.0
	_radio_buffering = true
	_radio_stalls = 0
	_radio_active_len = 0.0
	_radio_status_cache = "Idle"


func _tick_radio_playback(delta: float) -> void:
	if _radio_worker == null:
		return
	_radio_status_cache = _radio_worker.get_status()

	var should_pause := muted or not music_enabled or _music_mode != "peace"
	_radio_worker.set_paused(should_pause)
	if should_pause:
		for rp in _radio_players:
			if rp.playing:
				rp.stop()
		_radio_xfade_t = -1.0
		_radio_fadein_t = -1.0
		_radio_buffering = true
		return

	var base_gain := _effective_music_gain()

	# 1. Advance active crossfade between the two alternating radio players
	if _radio_xfade_t >= 0.0:
		_radio_xfade_t += delta / maxf(0.015, _radio_xfade_dur)
		var t := clampf(_radio_xfade_t, 0.0, 1.0)
		var g_out := cos(t * PI * 0.5)
		var g_in := sin(t * PI * 0.5)
		_radio_players[_radio_xfade_from].volume_db = linear_to_db(maxf(0.0001, base_gain * g_out))
		_radio_players[_radio_xfade_to].volume_db = linear_to_db(maxf(0.0001, base_gain * g_in))
		if t >= 1.0:
			_radio_players[_radio_xfade_from].stop()
			_radio_active_idx = _radio_xfade_to
			_radio_xfade_t = -1.0
		return

	# 2. Smooth fade-in on initial tune-in or stall recovery
	if _radio_fadein_t >= 0.0:
		_radio_fadein_t += delta / 0.045
		var t := clampf(_radio_fadein_t, 0.0, 1.0)
		_radio_players[_radio_active_idx].volume_db = linear_to_db(maxf(0.0001, base_gain * t))
		if t >= 1.0:
			_radio_fadein_t = -1.0

	var cur_p := _radio_players[_radio_active_idx]

	# 3. If nothing is playing yet (initial connect or after network hiccup), wait for 2-chunk cushion
	if not cur_p.playing:
		if not _radio_buffering:
			# We ran dry during playback -> record stall and rebuild 2-chunk cushion
			_radio_stalls += 1
			_radio_buffering = true
		if _radio_worker.queued_count() < MIN_PREBUFFER_CHUNKS:
			return
		var chunk := _radio_worker.pop_chunk()
		if chunk.is_empty():
			return
		var mp3 := _build_mp3_stream(chunk["bytes"])
		if mp3 == null:
			return
		var flen := mp3.get_length()
		if flen <= 0.05:
			return
		var fdur := float(chunk["frame_dur"])
		var lead_f := int(chunk["lead_frames"])
		var start_pos := 2.0 * fdur if (lead_f >= 4 and flen > 4.0 * fdur) else 0.0
		cur_p.stream = mp3
		cur_p.volume_db = linear_to_db(0.0001)
		cur_p.play(start_pos)
		_radio_active_len = flen
		_radio_active_frame_dur = fdur
		_radio_active_frames = int(chunk["total_frames"])
		_radio_buffering = false
		_radio_fadein_t = 0.0
		return

	# 4. Trigger phase-aligned crossfade into next chunk right inside the 6-frame overlap window
	var pos := cur_p.get_playback_position()
	var trigger_pos := _radio_active_len - 3.5 * _radio_active_frame_dur
	if _radio_active_frames > 10 and pos >= trigger_pos:
		var nxt_chunk := _radio_worker.pop_chunk()
		if nxt_chunk.is_empty():
			return
		var nxt_mp3 := _build_mp3_stream(nxt_chunk["bytes"])
		if nxt_mp3 == null:
			return
		var nxt_len := nxt_mp3.get_length()
		if nxt_len <= 0.05:
			return
		var nxt_fdur := float(nxt_chunk["frame_dur"])
		var lead_f := int(nxt_chunk["lead_frames"])
		var remaining := maxf(0.0, _radio_active_len - pos)
		var start_pos := 0.0
		if lead_f >= 4:
			var overlap_sec := float(lead_f) * nxt_fdur
			start_pos = clampf(overlap_sec - remaining, 1.8 * nxt_fdur, maxf(2.0 * nxt_fdur, overlap_sec - 0.5 * nxt_fdur))
		var nxt_idx := 1 - _radio_active_idx
		var nxt_p := _radio_players[nxt_idx]
		nxt_p.stream = nxt_mp3
		nxt_p.volume_db = linear_to_db(0.0001)
		nxt_p.play(start_pos)
		_radio_xfade_from = _radio_active_idx
		_radio_xfade_to = nxt_idx
		_radio_xfade_dur = clampf(remaining - 0.015, 0.025, 0.060)
		_radio_xfade_t = 0.0
		_radio_active_len = nxt_len
		_radio_active_frame_dur = nxt_fdur
		_radio_active_frames = int(nxt_chunk["total_frames"])


func _build_mp3_stream(bytes: PackedByteArray) -> AudioStreamMP3:
	if bytes.is_empty():
		return null
	var mp3 := AudioStreamMP3.new()
	mp3.data = bytes
	mp3.loop = false
	return mp3


# ---------------------------------------------------------------------------
# AZURACAST NOW-PLAYING JSON POLLER
# ---------------------------------------------------------------------------

func _tick_nowplaying(delta: float) -> void:
	if offline_mode or _active_nowplaying_url().is_empty():
		return
	_nowplaying_timer += delta
	if _nowplaying_timer >= NOWPLAYING_POLL_SEC:
		_nowplaying_timer = 0.0
		_poll_nowplaying_now()


func _poll_nowplaying_now() -> void:
	if offline_mode or _nowplaying_inflight or _nowplaying_http == null:
		return
	var np_url := _active_nowplaying_url()
	if np_url.is_empty():
		return
	if not _nowplaying_http.is_inside_tree():
		_nowplaying_timer = NOWPLAYING_POLL_SEC - 0.1
		return
	_nowplaying_inflight = true
	var err := _nowplaying_http.request(np_url, PackedStringArray(["User-Agent: Archipelago-Godot/0.2.2"]))
	if err != OK:
		_nowplaying_inflight = false
		_nowplaying_timer = NOWPLAYING_POLL_SEC - 2.0


func _on_nowplaying_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_nowplaying_inflight = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		return
	var np = parsed.get("now_playing", {})
	if not (np is Dictionary):
		return
	var song = np.get("song", {})
	if not (song is Dictionary):
		return
	var artist := str(song.get("artist", "")).strip_edges()
	var title := str(song.get("title", "")).strip_edges()
	var text := str(song.get("text", "")).strip_edges()
	if not artist.is_empty() and not title.is_empty():
		_radio_now_playing = "%s — %s" % [artist, title]
	elif not title.is_empty():
		_radio_now_playing = title
	elif not text.is_empty():
		_radio_now_playing = text
	_check_emit_status_changed()


func get_radio_status() -> String:
	if not _is_radio_source():
		return "Local playback"
	if _radio_worker != null:
		return _radio_worker.get_status()
	return _radio_status_cache


func get_radio_chunks_produced() -> int:
	if _radio_worker != null:
		return _radio_worker.total_chunks_produced()
	return 0


# ---------------------------------------------------------------------------
# CUSTOM MUSIC FOLDER SCANNING & PLAYBACK
# ---------------------------------------------------------------------------

func reload_custom_folder(dir_path: String) -> Dictionary:
	custom_music_dir = dir_path.strip_edges()
	var expanded := _expand_user_path(custom_music_dir)
	if expanded.is_empty() or not DirAccess.dir_exists_absolute(expanded):
		_custom_tracks.clear()
		return {"ok": false, "count": 0, "message": "Directory not found: %s" % custom_music_dir}
	var found: Array[String] = []
	_scan_audio_dir(expanded, 0, found)
	found.sort()
	_custom_tracks = found
	_custom_idx = 0
	if _custom_tracks.is_empty():
		return {"ok": false, "count": 0, "message": "No .ogg, .mp3, or .wav files found in %s" % custom_music_dir}
	if music_source == SRC_CUSTOM_FOLDER:
		_play_custom_index(0)
	return {"ok": true, "count": _custom_tracks.size(), "message": "Loaded %d track(s) from folder." % _custom_tracks.size()}


func custom_track_count() -> int:
	return _custom_tracks.size()


func _expand_user_path(raw: String) -> String:
	if raw == "~" or raw.begins_with("~/") or raw.begins_with("~\\"):
		var home := OS.get_environment("HOME")
		if home.is_empty():
			home = OS.get_environment("USERPROFILE")
		if not home.is_empty():
			return home + raw.substr(1)
	return raw


func _scan_audio_dir(path: String, depth: int, out: Array[String]) -> void:
	if depth > 2 or out.size() >= 500:
		return
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while not fname.is_empty():
		if not fname.begins_with("."):
			var full := path.path_join(fname)
			if d.current_is_dir():
				_scan_audio_dir(full, depth + 1, out)
			else:
				var ext := fname.get_extension().to_lower()
				if ext in ["ogg", "mp3", "wav"]:
					out.append(full)
					if out.size() >= 500:
						break
		fname = d.get_next()
	d.list_dir_end()


func _load_external_audio(abs_path: String) -> AudioStream:
	if not FileAccess.file_exists(abs_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(abs_path)
	if bytes.is_empty():
		return null
	var ext := abs_path.get_extension().to_lower()
	match ext:
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
		"mp3":
			var s := AudioStreamMP3.new()
			s.data = bytes
			return s
		"wav":
			return AudioStreamWAV.load_from_buffer(bytes)
	return null


func _play_custom_index(idx: int) -> void:
	if _custom_tracks.is_empty():
		return
	_custom_idx = posmod(idx, _custom_tracks.size())
	var p := _custom_tracks[_custom_idx]
	var stream := _load_external_audio(p)
	if stream != null:
		music_player.stream = stream
		music_player.play()
		_cur_track_name = p.get_file().get_basename()
		_check_emit_status_changed()


# ---------------------------------------------------------------------------
# BUILT-IN TRACKS, MOOD, COMBAT & AMBIENCE
# ---------------------------------------------------------------------------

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
		if _music_mode == "peace" and music_source == SRC_BUILTIN:
			play_next_track(true)


func update_combat_music(dt: float, combat_heat: float) -> void:
	if _fanfare_lock > 0.0:
		_fanfare_lock -= dt
		if _fanfare_lock <= 0.0:
			_music_mode = "peace"
			_resume_peace_music()
		return
	if combat_heat > 0.5 and _music_mode != "battle":
		_music_mode = "battle"
		_play_specific(TRACK_BATTLE, true, "Battle Stations")
	elif combat_heat <= 0.0 and _music_mode == "battle":
		_music_mode = "peace"
		_resume_peace_music()


func play_war_fanfare(victory: bool) -> void:
	_music_mode = "fanfare"
	_fanfare_lock = 14.0
	if victory:
		_play_specific(TRACK_VICTORY, false, "Victory Theme")
	else:
		_play_specific(TRACK_DEFEAT, false, "Defeat Theme")


func _resume_peace_music() -> void:
	if _is_radio_source():
		if music_player != null:
			music_player.stop()
		# Radio automatically unpauses in _tick_radio_playback
	elif music_source == SRC_CUSTOM_FOLDER and not _custom_tracks.is_empty():
		_play_custom_index(_custom_idx)
	else:
		play_next_track(true)


func play_radio_track(index: int) -> void:
	if index < 0 or index >= RADIO_TRACKS.size():
		return
	if music_source != SRC_BUILTIN:
		set_music_source(SRC_BUILTIN)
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
		_check_emit_status_changed()


func play_prev_track() -> void:
	if music_source == SRC_CUSTOM_FOLDER:
		_play_custom_index(_custom_idx - 1)
		return
	if music_source != SRC_BUILTIN:
		return
	var pool: Array[String] = DUSK_TRACKS if _is_dusk_mood else RADIO_TRACKS
	if pool.is_empty():
		return
	_track_idx = posmod(_track_idx - 1, pool.size())
	var path: String = pool[_track_idx]
	_play_specific(path, false, _label_for_path(path))


func play_next_track(advance: bool = true) -> void:
	if music_source == SRC_CUSTOM_FOLDER:
		_play_custom_index(_custom_idx + (1 if advance else 0))
		return
	if music_source != SRC_BUILTIN:
		return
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
		_resume_peace_music()
		return
	if _music_mode == "peace":
		play_next_track(true)


func get_track_label() -> String:
	if muted or not music_enabled:
		return "Music paused"
	if _music_mode != "peace":
		return _cur_track_name
	if _is_radio_source():
		var station := _active_radio_station_name()
		if not _radio_now_playing.is_empty():
			return "%s · %s" % [station, _radio_now_playing]
		return station
	return _cur_track_name


# ---------------------------------------------------------------------------
# VOLUMES & PROCEDURAL SFX
# ---------------------------------------------------------------------------

func _effective_music_gain() -> float:
	if muted or not music_enabled:
		return 0.0
	return music_volume


func set_volumes(music: float, ambience: float, sfx: float, is_muted: bool) -> void:
	music_volume = clampf(music, 0.0, 1.0)
	ambience_volume = clampf(ambience, 0.0, 1.0)
	sfx_volume = clampf(sfx, 0.0, 1.0)
	muted = is_muted
	_apply_volumes()


func set_channel_toggles(music_on: bool, ambience_on: bool, sfx_on: bool) -> void:
	music_enabled = music_on
	ambience_enabled = ambience_on
	sfx_enabled = sfx_on
	_apply_volumes()
	_check_emit_status_changed()


func _apply_volumes() -> void:
	var m_gain := _effective_music_gain()
	var a_gain := 0.0 if (muted or not ambience_enabled) else ambience_volume
	var s_gain := 0.0 if (muted or not sfx_enabled) else sfx_volume
	if music_player != null:
		music_player.volume_db = linear_to_db(maxf(0.0001, m_gain))
	if _radio_xfade_t < 0.0 and _radio_fadein_t < 0.0:
		for rp in _radio_players:
			if rp != null:
				rp.volume_db = linear_to_db(maxf(0.0001, m_gain))
	if ambience_player != null:
		ambience_player.volume_db = linear_to_db(maxf(0.0001, a_gain))
	if sfx_player != null:
		sfx_player.volume_db = linear_to_db(maxf(0.0001, s_gain))


func play_click() -> void:
	if muted or not sfx_enabled or sfx_volume <= 0.01: return
	sfx_player.stream = _sfx_wood_click
	sfx_player.play()


func play_place() -> void:
	if muted or not sfx_enabled or sfx_volume <= 0.01: return
	sfx_player.stream = _sfx_place_thump
	sfx_player.play()


func play_chime() -> void:
	if muted or not sfx_enabled or sfx_volume <= 0.01: return
	sfx_player.stream = _sfx_brass_chime
	sfx_player.play()


func play_shot() -> void:
	if muted or not sfx_enabled or sfx_volume <= 0.01 or sfx_player.playing: return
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
