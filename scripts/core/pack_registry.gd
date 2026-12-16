class_name PackRegistry
extends RefCounted
## Loads layered TOML content packs from res://data/packs/* (or ARCHIPELAGO_PACKS_DIR).
## Supports pack enable/disable toggles, tier patches, techs, behaviors, and market pricing.

var packs: Array[Dictionary] = []        # All discovered pack metadata (enabled or disabled)
var resources: Dictionary = {}           # id -> Dictionary
var resource_order: Array[String] = []
var buildings: Dictionary = {}           # id -> Dictionary
var building_order: Array[String] = []
var professions: Dictionary = {}         # id -> Dictionary
var tiers: Dictionary = {}               # id -> Dictionary
var tier_order: Array[String] = []
var techs: Dictionary = {}               # id -> Dictionary
var tech_order: Array[String] = []
var active_packs_root: String = "res://data/packs"


func load_all_packs(packs_root: String = "", disabled_pack_ids: Array[String] = []) -> void:
	if packs_root.is_empty():
		var env_dir := OS.get_environment("ARCHIPELAGO_PACKS_DIR").strip_edges()
		if not env_dir.is_empty() and DirAccess.dir_exists_absolute(env_dir):
			packs_root = env_dir
		else:
			packs_root = "res://data/packs"
	active_packs_root = packs_root

	packs.clear()
	resources.clear()
	resource_order.clear()
	buildings.clear()
	building_order.clear()
	professions.clear()
	tiers.clear()
	tier_order.clear()
	techs.clear()
	tech_order.clear()

	var pack_dirs := _list_pack_dirs(packs_root)
	var discovered: Array[Dictionary] = []
	for dir_name in pack_dirs:
		var base := packs_root.path_join(dir_name)
		var meta := TomlParser.parse_file(base.path_join("pack.toml"))
		if meta.is_empty():
			meta = { "id": dir_name, "name": dir_name, "version": "0.1.0", "load_order": 50 }
		meta["_dir"] = dir_name
		meta["_base"] = base
		meta["id"] = str(meta.get("id", dir_name))
		meta["load_order"] = int(meta.get("load_order", 50))
		# Base pack 01_dawn ("dawn") is always required
		var is_core := str(meta["id"]) == "dawn" or dir_name == "01_dawn"
		meta["is_core"] = is_core
		meta["enabled"] = true if is_core else (not disabled_pack_ids.has(str(meta["id"])))
		discovered.append(meta)

	discovered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la := int(a["load_order"])
		var lb := int(b["load_order"])
		if la != lb:
			return la < lb
		return str(a["_dir"]) < str(b["_dir"])
	)

	for meta in discovered:
		var base: String = str(meta["_base"])
		var enabled: bool = bool(meta["enabled"])
		var counts := { "resources": 0, "buildings": 0, "professions": 0, "tiers": 0, "techs": 0 }

		var res_doc := TomlParser.parse_file(base.path_join("resources.toml"))
		counts["resources"] = res_doc.get("resources", []).size()
		var bld_doc := TomlParser.parse_file(base.path_join("buildings.toml"))
		counts["buildings"] = bld_doc.get("buildings", []).size()
		var prof_doc := TomlParser.parse_file(base.path_join("professions.toml"))
		counts["professions"] = prof_doc.get("professions", []).size()
		var tier_doc := TomlParser.parse_file(base.path_join("tiers.toml"))
		counts["tiers"] = tier_doc.get("tiers", []).size()
		var tech_doc := TomlParser.parse_file(base.path_join("techs.toml"))
		counts["techs"] = tech_doc.get("techs", []).size()
		meta["counts"] = counts
		packs.append(meta)

		if not enabled:
			continue

		for r in res_doc.get("resources", []):
			var rid: String = str(r.get("id", ""))
			if rid.is_empty():
				continue
			if not resources.has(rid):
				resource_order.append(rid)
			resources[rid] = r

		for b in bld_doc.get("buildings", []):
			var bid: String = str(b.get("id", ""))
			if bid.is_empty():
				continue
			if not buildings.has(bid):
				building_order.append(bid)
			buildings[bid] = _normalize_building(b)

		for p in prof_doc.get("professions", []):
			var pid: String = str(p.get("id", ""))
			if not pid.is_empty():
				professions[pid] = _normalize_profession(p)

		for t in tier_doc.get("tiers", []):
			var tid: String = str(t.get("id", ""))
			if tid.is_empty():
				continue
			if not tiers.has(tid):
				tier_order.append(tid)
			tiers[tid] = t
		for patch in tier_doc.get("tier_patches", []):
			_apply_tier_patch(patch)

		for tc in tech_doc.get("techs", []):
			var tcid: String = str(tc.get("id", ""))
			if not tcid.is_empty():
				if not techs.has(tcid):
					tech_order.append(tcid)
				techs[tcid] = _normalize_tech(tc)

	tier_order.sort_custom(func(a: String, b: String) -> bool:
		return int(tiers[a].get("order", 0)) < int(tiers[b].get("order", 0))
	)


func _list_pack_dirs(packs_root: String) -> Array[String]:
	var dirs: Array[String] = []
	var da := DirAccess.open(packs_root)
	if da != null:
		da.list_dir_begin()
		var entry := da.get_next()
		while entry != "":
			if da.current_is_dir() and not entry.begins_with("."):
				if FileAccess.file_exists(packs_root.path_join(entry).path_join("pack.toml")):
					dirs.append(entry)
			entry = da.get_next()
		da.list_dir_end()
	# Fallback for exported .pck where directory listing can omit non-resource folders
	if dirs.is_empty():
		for builtin in ["01_dawn", "02_forge_and_academy", "03_digital_age"]:
			if FileAccess.file_exists(packs_root.path_join(builtin).path_join("pack.toml")):
				dirs.append(builtin)
	if dirs.is_empty():
		dirs = ["01_dawn", "02_forge_and_academy", "03_digital_age"]
	dirs.sort()
	return dirs


func _normalize_building(b: Dictionary) -> Dictionary:
	var out := b.duplicate(true)
	var fp = out.get("footprint", [2, 2])
	out["fp_w"] = int(fp[0]) if fp is Array and fp.size() >= 1 else 2
	out["fp_h"] = int(fp[1]) if fp is Array and fp.size() >= 2 else 2
	out["gold_cost"] = int(out.get("gold_cost", 0))
	out["upkeep_per_min"] = float(out.get("upkeep_per_min", 0.0))
	out["max_hp"] = int(out.get("max_hp", 500))
	out["placement"] = str(out.get("placement", "land"))
	out["category"] = str(out.get("category", "gathering"))
	out["archetype"] = str(out.get("archetype", "workshop"))
	out["behavior_id"] = str(out.get("behavior_id", ""))
	out["resource_cost"] = out.get("resource_cost", {})
	out["inputs"] = out.get("inputs", {})
	out["outputs"] = out.get("outputs", {})
	out["service_tags"] = out.get("service_tags", [])
	out["sells_resources"] = out.get("sells_resources", [])
	out["trainable_units"] = out.get("trainable_units", [])
	out["cycle_seconds"] = float(out.get("cycle_seconds", 6.0))
	out["influence_radius"] = float(out.get("influence_radius", 0.0))
	out["nearby_radius"] = float(out.get("nearby_radius", 5.0))
	out["required_nearby_terrain"] = str(out.get("required_nearby_terrain", ""))
	out["is_housing"] = bool(out.get("is_housing", false))
	out["paved"] = bool(out.get("paved", false))
	out["spawns_carriers"] = int(out.get("spawns_carriers", 0))
	out["profession"] = str(out.get("profession", ""))
	out["unlock_min_pop"] = int(out.get("unlock_min_pop", 0))
	out["unlock_tier"] = str(out.get("unlock_tier", ""))
	out["unlock_required_buildings"] = out.get("unlock_required_buildings", [])
	return out


func _normalize_profession(p: Dictionary) -> Dictionary:
	var out := p.duplicate(true)
	out["role"] = str(out.get("role", "stroller"))
	out["move_speed"] = float(out.get("move_speed", 2.0))
	out["carry_capacity"] = int(out.get("carry_capacity", 1))
	out["transport_capacity"] = int(out.get("transport_capacity", 0))
	out["work_duration"] = float(out.get("work_duration", 3.0))
	out["max_hp"] = int(out.get("max_hp", 60))
	out["attack_damage"] = int(out.get("attack_damage", 0))
	out["attack_range"] = float(out.get("attack_range", 1.2))
	out["attack_cooldown"] = float(out.get("attack_cooldown", 1.4))
	out["building_damage_mult"] = float(out.get("building_damage_mult", 1.0))
	out["train_time"] = float(out.get("train_time", 6.0))
	out["train_cost"] = out.get("train_cost", {})
	return out


func _normalize_tech(tc: Dictionary) -> Dictionary:
	var out := tc.duplicate(true)
	out["gold_cost"] = int(out.get("gold_cost", 100))
	out["resource_cost"] = out.get("resource_cost", {})
	out["research_seconds"] = float(out.get("research_seconds", 14.0))
	out["required_building"] = str(out.get("required_building", ""))
	out["effect"] = out.get("effect", {})
	return out


func _apply_tier_patch(patch: Dictionary) -> void:
	var tid := str(patch.get("target_tier_id", ""))
	if not tiers.has(tid):
		return
	var t: Dictionary = tiers[tid]
	if patch.has("set_next_tier_id"):
		t["next_tier_id"] = str(patch["set_next_tier_id"])
	if patch.has("add_needs"):
		var existing: Array = t.get("needs", [])
		for n in patch["add_needs"]:
			existing.append(n)
		t["needs"] = existing
	if patch.has("add_service_needs"):
		var existing_s: Array = t.get("service_needs", [])
		for s in patch["add_service_needs"]:
			existing_s.append(s)
		t["service_needs"] = existing_s
	if patch.has("add_required_buildings"):
		var existing_b: Array = t.get("required_buildings", [])
		for b in patch["add_required_buildings"]:
			existing_b.append(b)
		t["required_buildings"] = existing_b


func get_tier_order(tier_id: String) -> int:
	if tiers.has(tier_id):
		return int(tiers[tier_id].get("order", 1))
	return 1


func get_tier_display_name(tier_id: String) -> String:
	if tiers.has(tier_id):
		return str(tiers[tier_id].get("name", tier_id.capitalize()))
	return tier_id.capitalize()


func get_resource_name(res_id: String) -> String:
	if resources.has(res_id):
		return str(resources[res_id].get("name", res_id.capitalize()))
	return res_id.capitalize()


func resource_buy_price(res_id: String) -> int:
	if resources.has(res_id):
		return maxi(2, int(resources[res_id].get("market_price", 8)))
	return 8


func resource_sell_price(res_id: String) -> int:
	return maxi(1, int(round(float(resource_buy_price(res_id)) * 0.72)))


func get_resources_for_tag(tag: String) -> Array[String]:
	if resources.has(tag):
		return [tag]
	var out: Array[String] = []
	for rid in resource_order:
		if str(resources[rid].get("category", "")) == tag:
			out.append(rid)
	return out


func get_buildings_in_tab(tab_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for bid in building_order:
		var b: Dictionary = buildings[bid]
		var cat: String = str(b.get("category", ""))
		var matched := false
		match tab_id:
			"infra":
				matched = cat == "infrastructure"
			"houses":
				matched = cat == "housing"
			"gather":
				matched = cat == "gathering"
			"food":
				matched = cat == "food"
			"industry":
				matched = cat == "processing"
			"civic":
				matched = cat == "civic"
			"military":
				matched = cat == "military"
		if matched:
			out.append(b)
	return out
