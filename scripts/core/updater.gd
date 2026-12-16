class_name ReleaseUpdater
extends Node
## Non-blocking GitHub Release & What's New checker for creativeheadz/archipelagodot.
## Checks releases/latest asynchronously without blocking startup or gameplay.

signal check_finished(info: Dictionary)

const API_URL := "https://api.github.com/repos/creativeheadz/archipelagodot/releases/latest"
const RELEASES_PAGE := "https://github.com/creativeheadz/archipelagodot/releases"

var status: String = "idle"     # "idle", "checking", "up_to_date", "update_available", "error"
var current_version: String = SettingsManager.APP_VERSION
var latest_version: String = SettingsManager.APP_VERSION
var release_title: String = ""
var release_notes: String = ""
var release_url: String = RELEASES_PAGE
var appimage_url: String = ""
var last_error: String = ""

var _http: HTTPRequest


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)


func check_for_updates() -> void:
	if status == "checking":
		return
	status = "checking"
	last_error = ""
	var headers := [
		"User-Agent: Archipelagodot/%s" % current_version,
		"Accept: application/vnd.github+json",
	]
	var err := _http.request(API_URL, headers)
	if err != OK:
		status = "error"
		last_error = "Could not start network request (code %d)." % err
		check_finished.emit(get_info())


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		status = "error"
		last_error = "GitHub check unavailable (HTTP %d)." % response_code
		check_finished.emit(get_info())
		return

	var text := body.get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		status = "error"
		last_error = "Unexpected response from GitHub."
		check_finished.emit(get_info())
		return

	latest_version = str(parsed.get("tag_name", current_version))
	release_title = str(parsed.get("name", latest_version))
	release_notes = str(parsed.get("body", "")).strip_edges()
	release_url = str(parsed.get("html_url", RELEASES_PAGE))
	appimage_url = ""
	for asset in parsed.get("assets", []):
		if asset is Dictionary:
			var aname := str(asset.get("name", ""))
			if aname.ends_with(".AppImage"):
				appimage_url = str(asset.get("browser_download_url", ""))
				break

	if _is_newer_version(latest_version, current_version):
		status = "update_available"
	else:
		status = "up_to_date"
	check_finished.emit(get_info())


static func _is_newer_version(candidate: String, current: String) -> bool:
	var a := _parse_semver(candidate)
	var b := _parse_semver(current)
	for i in range(3):
		if a[i] > b[i]:
			return true
		if a[i] < b[i]:
			return false
	return false


static func _parse_semver(tag: String) -> Array[int]:
	var clean := tag.strip_edges().trim_prefix("v")
	var parts := clean.split(".")
	var out: Array[int] = [0, 0, 0]
	for i in range(mini(3, parts.size())):
		out[i] = int(parts[i])
	return out


func get_info() -> Dictionary:
	return {
		"status": status,
		"current_version": current_version,
		"latest_version": latest_version,
		"release_title": release_title,
		"release_notes": release_notes,
		"release_url": release_url,
		"appimage_url": appimage_url,
		"last_error": last_error,
	}


func get_local_changelog() -> String:
	return """Archipelago %s (Godot 4.4 — Lantern Diorama)

• Live Old Forge Radio streaming (radio.oldforge.tech Global & UK MP3 streams + live AzuraCast Now-Playing metadata)
• Custom Music Folder (.ogg / .mp3 / .wav) & Custom MP3 Radio Stream URL support, plus independent channel toggles
• Crisp 4× Dirt & Cobbled Roads across all map sizes (readable on grass, yards & coastal sand), full-height building placement even while paused, accurate terrain picking & fixed Space-pan vs Pause
• Autonomous AI Rival Island Cultures & Full Diplomacy (gifts, trade pacts, alliances, specialty trade, war, peace reparations, vassalage & annexation)
• Combat, Skirmish Mode with Corsair Raiders, Watchtower defense bolts, building siege damage, fire/smoke/rubble & passive repair
• Drag box-selection, double-click select type in view, Box/Line/Wedge/Loose formations & 3D Meeting Point flags
• Troop Transport embark/disembark & Trade Ship cargo loading + automated trade routes
• Tech Tree research panel with Royal Academy +35% speed bonuses & Packs manager
• 5 Archipelago map sizes up to Continental (320×240 · 30 Islands)
• Digital Age flying craft (Recon Gyrocopter & Sky-Courier Airship), conversing townsfolk & carried logs/crates
• Low / Medium / High graphics presets, 100%–200% UI scale & AppImage release packaging""" % current_version
