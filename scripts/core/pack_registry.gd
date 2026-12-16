class_name PackRegistry
extends RefCounted
## Loads layered TOML content packs from res://data/packs/* (same format as Archipelago Rust).

var packs: Array[Dictionary] = []
var resources: Dictionary = {}          # id -> Dictionary
var resource_order: Array[String] = []
var buildings: Dictionary = {}          # id -> Dictionary
var building_order: Array[String] = []
var professions: Dictionary = {}        # id -> Dictionary
var tiers: Dictionary = {}              # id -> Dictionary
var tier_order: Array[String] = []
var techs: Dictionary = {}              # id -> Dictionary


func load_all_packs(packs_root: String = "res://data/packs") -> void:
	packs.clear()
	resources.clear()
	resource_order.clear()
	buildings.clear()
	building_order.clear()
	professions.clear()
	tiers.clear()
	tier_order.clear()
	techs.clear()

	var pack_dirs := _list_pack_dirs(packs_root)
	pack_dirs.sort()

	for dir_name in pack_dirs:
		var base := packs_root.path_join(dir_name)
		var meta := TomlParser.parse_file(base.path_join("pack.toml"))
		meta["_dir"] = dir_name
		packs.append(meta)

		var res_doc := TomlParser.parse_file(base.path_join("resources.toml"))
		for r in res_doc.get("resources", []):
			var rid: String = str(r.get("id", ""))
			if rid.is_empty():
				continue
			if not resources.has(rid):
				resource_order.append(rid)
			resources[rid] = r

		var bld_doc := TomlParser.parse_file(base.path_join("buildings.toml"))
		for b in bld_doc.get("buildings", []):
			var bid: String = str(b.get("id", ""))
			if bid.is_empty():
				continue
			if not buildings.has(bid):
				building_order.append(bid)
			buildings[bid] = _normalize_building(b)

		var prof_doc := TomlParser.parse_file(base.path_join("professions.toml"))
		for p in prof_doc.get("professions", []):
			var pid: String = str(p.get("id", ""))
			if not pid.is_empty():
				professions[pid] = p

		var tier_doc := TomlParser.parse_file(base.path_join("tiers.toml"))
		for t in tier_doc.get("tiers", []):
			var tid: String = str(t.get("id", ""))
			if tid.is_empty():
				continue
			if not tiers.has(tid):
				tier_order.append(tid)
			tiers[tid] = t
		for patch in tier_doc.get("tier_patches", []):
			_apply_tier_patch(patch)

		var tech_doc := TomlParser.parse_file(base.path_join("techs.toml"))
		for tc in tech_doc.get("techs", []):
			var tcid: String = str(tc.get("id", ""))
			if not tcid.is_empty():
				techs[tcid] = tc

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
				dirs.append(entry)
			entry = da.get_next()
		da.list_dir_end()
	if dirs.is_empty():
		dirs = ["01_dawn", "02_forge_and_academy", "03_digital_age"]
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
