class_name SettingsManager
extends RefCounted
## Persisted user settings for graphics presets, UI scale, camera, audio, packs, and update checks.
## Stored at user://settings.json.

const SETTINGS_PATH := "user://settings.json"
const APP_VERSION := "v0.2.0"
const GITHUB_REPO := "creativeheadz/archipelagodot"

var graphics_preset: String = "high"     # "low", "medium", "high"
var ui_scale: float = 0.0                # 0.0 = Auto, else 1.0..2.0
var fov_model_village: bool = true
var dof_enabled: bool = false
var music_volume: float = 0.55
var ambience_volume: float = 0.45
var sfx_volume: float = 0.65
var muted: bool = false
var check_updates_on_startup: bool = true
var disabled_packs: Array[String] = []   # pack IDs disabled by user


func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	graphics_preset = str(parsed.get("graphics_preset", "high"))
	if not (graphics_preset in ["low", "medium", "high"]):
		graphics_preset = "high"
	ui_scale = float(parsed.get("ui_scale", 0.0))
	if ui_scale > 0.0:
		ui_scale = clampf(ui_scale, 1.0, 2.0)
	fov_model_village = bool(parsed.get("fov_model_village", true))
	dof_enabled = bool(parsed.get("dof_enabled", false))
	music_volume = clampf(float(parsed.get("music_volume", 0.55)), 0.0, 1.0)
	ambience_volume = clampf(float(parsed.get("ambience_volume", 0.45)), 0.0, 1.0)
	sfx_volume = clampf(float(parsed.get("sfx_volume", 0.65)), 0.0, 1.0)
	muted = bool(parsed.get("muted", false))
	check_updates_on_startup = bool(parsed.get("check_updates_on_startup", true))
	disabled_packs.clear()
	for p in parsed.get("disabled_packs", []):
		disabled_packs.append(str(p))


func save_settings() -> void:
	var payload := {
		"graphics_preset": graphics_preset,
		"ui_scale": ui_scale,
		"fov_model_village": fov_model_village,
		"dof_enabled": dof_enabled,
		"music_volume": music_volume,
		"ambience_volume": ambience_volume,
		"sfx_volume": sfx_volume,
		"muted": muted,
		"check_updates_on_startup": check_updates_on_startup,
		"disabled_packs": disabled_packs,
	}
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(payload, "  "))
	f.close()


func compute_effective_ui_scale(window_size: Vector2i) -> float:
	if ui_scale > 0.01:
		return clampf(ui_scale, 1.0, 2.0)
	# Auto scale for 1440p & 4K displays
	var h := window_size.y
	if h >= 2000:
		return 1.65
	elif h >= 1380:
		return 1.25
	return 1.0
