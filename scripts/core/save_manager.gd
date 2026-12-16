class_name SaveManager
extends RefCounted
## Named JSON savegames, 3 rotating autosaves, rename & "Keep As..." promotion under user://saves/.

const SAVE_DIR := "user://saves"
const AUTOSAVE_SLOTS := 3

static var _next_autosave_idx: int = 1


static func ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))


static func sanitize_name(raw: String) -> String:
	var cleaned := raw.strip_edges()
	var out := ""
	for i in range(cleaned.length()):
		var ch := cleaned[i]
		if ch.is_valid_identifier() or ch.is_valid_int() or ch == "-" or ch == " " or ch == "_":
			out += ch
	out = out.strip_edges().replace(" ", "_")
	if out.is_empty():
		out = "archipelago_save"
	return out.substr(0, 44)


static func save_game(slot_name: String, sim: SimEngine, cam_state: Dictionary = {}, is_auto: bool = false) -> bool:
	ensure_dir()
	var safe := sanitize_name(slot_name)
	var payload := sim.serialize_state()
	payload["save_name"] = slot_name.strip_edges()
	payload["saved_at"] = Time.get_datetime_string_from_system(false, true)
	payload["population"] = sim.population
	payload["map_label"] = WorldMap.PRESET_LABELS.get(sim.map.preset, "Standard")
	payload["is_autosave"] = is_auto
	payload["camera"] = cam_state

	var path := SAVE_DIR.path_join(safe + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	return true


static func save_autosave(sim: SimEngine, cam_state: Dictionary = {}) -> String:
	var slot := "_autosave_%d" % _next_autosave_idx
	var label := "Autosave #%d" % _next_autosave_idx
	_next_autosave_idx = (_next_autosave_idx % AUTOSAVE_SLOTS) + 1
	ensure_dir()
	var payload := sim.serialize_state()
	payload["save_name"] = label
	payload["saved_at"] = Time.get_datetime_string_from_system(false, true)
	payload["population"] = sim.population
	payload["map_label"] = WorldMap.PRESET_LABELS.get(sim.map.preset, "Standard")
	payload["is_autosave"] = true
	payload["camera"] = cam_state
	var path := SAVE_DIR.path_join(slot + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "  "))
		f.close()
	return slot


static func promote_or_rename_save(old_file: String, new_display_name: String, keep_original: bool = false) -> bool:
	ensure_dir()
	var old_path := SAVE_DIR.path_join(sanitize_name(old_file) + ".json")
	if not FileAccess.file_exists(old_path):
		return false
	var f := FileAccess.open(old_path, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	var clean_name := new_display_name.strip_edges()
	if clean_name.is_empty():
		return false
	parsed["save_name"] = clean_name
	parsed["is_autosave"] = false
	var new_safe := sanitize_name(clean_name)
	var new_path := SAVE_DIR.path_join(new_safe + ".json")
	var wf := FileAccess.open(new_path, FileAccess.WRITE)
	if wf == null:
		return false
	wf.store_string(JSON.stringify(parsed, "  "))
	wf.close()
	if not keep_original and old_path != new_path:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(old_path))
	return true


static func load_game(slot_name: String, sim: SimEngine) -> Dictionary:
	var path := SAVE_DIR.path_join(sanitize_name(slot_name) + ".json")
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	if sim.load_state(parsed):
		return parsed
	return {}


static func delete_save(slot_name: String) -> bool:
	var path := SAVE_DIR.path_join(sanitize_name(slot_name) + ".json")
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK
	return false


static func list_saves() -> Array[Dictionary]:
	ensure_dir()
	var out: Array[Dictionary] = []
	var da := DirAccess.open(SAVE_DIR)
	if da == null:
		return out
	da.list_dir_begin()
	var fname := da.get_next()
	while fname != "":
		if not da.current_is_dir() and fname.ends_with(".json"):
			var full := SAVE_DIR.path_join(fname)
			var f := FileAccess.open(full, FileAccess.READ)
			if f != null:
				var parsed = JSON.parse_string(f.get_as_text())
				f.close()
				if parsed is Dictionary:
					var base := fname.get_basename()
					out.append({
						"file": base,
						"name": str(parsed.get("save_name", base)),
						"saved_at": str(parsed.get("saved_at", "")),
						"population": int(parsed.get("population", 0)),
						"gold": int(float(parsed.get("gold", 0.0))),
						"map_label": str(parsed.get("map_label", "")),
						"is_autosave": bool(parsed.get("is_autosave", base.begins_with("_autosave_"))),
					})
		fname = da.get_next()
	da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["saved_at"]) > str(b["saved_at"])
	)
	return out
