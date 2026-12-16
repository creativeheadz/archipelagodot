class_name SaveManager
extends RefCounted
## Named JSON savegames and rotating autosaves under user://saves/.

const SAVE_DIR := "user://saves"


static func ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))


static func sanitize_name(raw: String) -> String:
	var cleaned := raw.strip_edges()
	var out := ""
	for i in range(cleaned.length()):
		var ch := cleaned[i]
		if ch.is_valid_identifier() or ch == "-" or ch == " " or ch == "_":
			out += ch
	out = out.strip_edges().replace(" ", "_")
	if out.is_empty():
		out = "archipelago_save"
	return out.substr(0, 40)


static func save_game(slot_name: String, sim: SimEngine, cam_state: Dictionary = {}) -> bool:
	ensure_dir()
	var safe := sanitize_name(slot_name)
	var payload := sim.serialize_state()
	payload["save_name"] = slot_name.strip_edges()
	payload["saved_at"] = Time.get_datetime_string_from_system(false, true)
	payload["population"] = sim.population
	payload["camera"] = cam_state

	var path := SAVE_DIR.path_join(safe + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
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
					out.append({
						"file": fname.get_basename(),
						"name": str(parsed.get("save_name", fname.get_basename())),
						"saved_at": str(parsed.get("saved_at", "")),
						"population": int(parsed.get("population", 0)),
						"gold": int(float(parsed.get("gold", 0.0))),
					})
		fname = da.get_next()
	da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["saved_at"]) > str(b["saved_at"])
	)
	return out
