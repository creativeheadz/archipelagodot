class_name SimEngine
extends RefCounted
## Core deterministic simulation for Archipelago (Godot 4.4 Edition).
## Full gameplay parity with Archipelago v0.2.11:
## - Layered TOML content packs (resources, buildings, professions, 5 tiers, techs)
## - Autonomous AI Rival Island Cultures & full Diplomacy (gifts, trade pacts, alliances, war,
##   reparations, vassal tribute, island annexation, specialty goods trade)
## - Land/naval/air combat, Skirmish mode & Corsair Raiders, Watchtower defense bolts,
##   siege building damage, passive repair, Contor surrender & war music heat
## - Formations (Box / Line / Wedge / Loose), land & water A* pathfinding, Troop Transport
##   embark/disembark, Trade Ship cargo & automated trade routes, flying craft, conversing townsfolk
## - Tech Tree research with Royal Academy bonuses & Save/Load v2.

signal building_placed(building: Dictionary)
signal building_removed(building_id: int)
signal building_upgraded(building: Dictionary)
signal building_destroyed(pos: Vector2, fp_w: int, fp_h: int, def_id: String, player_owned: bool)
signal road_changed(tile: Vector2i, paved: bool)
signal terrain_changed()
signal unit_spawned(unit: Dictionary)
signal unit_removed(unit_id: int)
signal projectile_fired(from_pos: Vector2, to_pos: Vector2, color: Color)
signal floating_text(pos: Vector2, text: String, color: Color)
signal war_outcome(culture_id: int, victory: bool)
signal culture_changed()
signal notice_posted(text: String, tone: String)

enum DayKey {
	MORNING,
	AFTERNOON, # Default hero look (Design Bible Section 6)
	DUSK,
	NIGHT,
}

const DAY_KEY_NAMES := {
	DayKey.MORNING: "Morning",
	DayKey.AFTERNOON: "Afternoon",
	DayKey.DUSK: "Dusk",
	DayKey.NIGHT: "Night",
}

const FIRST_NAMES := [
	"Bram", "Maren", "Henrik", "Tilda", "Soren", "Freya", "Willem", "Anke",
	"Kaspar", "Greta", "Joris", "Liesl", "Otto", "Hilda", "Niels", "Clara",
	"Bastian", "Inge", "Tomas", "Signe", "Dietrich", "Elsa", "Ewald", "Lotte",
]
const SURNAMES := [
	"Kuper", "Breder", "Voss", "Lindholm", "Tanner", "Bauer", "Hagen", "Smit",
	"Acker", "Brenner", "Holm", "Richter", "Kramer", "Wirth", "Seiler", "Falke",
]
const TRAITS := [
	"Early riser", "Hums sea shanties", "Proud of clean cobbles", "Fond of salt herring",
	"Keeps a tidy ledger", "Watches the weathervane", "Loves warm tavern ale",
	"Carves little wooden boats", "Never misses evensong", "Knows every tide",
]

var registry: PackRegistry = PackRegistry.new()
var map: WorldMap = WorldMap.new()

var gold: float = 900.0
var net_gold_per_min: float = 0.0
var last_tax_per_min: float = 0.0
var last_stall_per_min: float = 0.0
var last_upkeep_per_min: float = 0.0
var population: int = 0
var highest_tier_order: int = 1

var stockpile: Dictionary = {}          # res_id -> int
var _res_history: Dictionary = {}       # res_id -> Array[int] (sampled every 3s, max 10)
var _history_accum: float = 0.0

var buildings: Array[Dictionary] = []
var units: Array[Dictionary] = []
var cultures: Array[Dictionary] = []
var next_building_id: int = 1
var next_unit_id: int = 1

# Tech research state
var researched_techs: Array[String] = []
var active_research: Dictionary = {}    # {} or { tech_id, progress, total }

# Combat, Skirmish & Formations
var peaceful_mode: bool = true
var unit_formation: int = Formations.Kind.BOX
var combat_heat: float = 0.0            # >0 drives battle music cue
var _raider_wave_timer: float = 140.0
var _repair_accum: float = 0.0
var _defeat_notice_cooldown: float = 0.0

var sim_time: float = 0.0
var speed_mult: float = 1.0
var paused: bool = false

# Wind & Time of Day
var wind_dir: Vector2 = Vector2(0.76, 0.65).normalized()
var wind_angle_rad: float = 0.65
var wind_knots: float = 12.0
var day_key: int = DayKey.AFTERNOON
var auto_day_cycle: bool = false
var day_cycle_phase: float = 0.38

var _rng := RandomNumberGenerator.new()
var _econ_accum: float = 0.0
var _npc_spawn_accum: float = 0.0
var _recent_notices: Array[Dictionary] = []


static func culture_faction(cid: int) -> String:
	return "culture:%d" % cid


func initialize(
	new_seed: int = 1503,
	preset: int = WorldMap.MapPreset.STANDARD,
	living_demo: bool = true,
	disabled_packs: Array[String] = []
) -> void:
	registry.load_all_packs("", disabled_packs)
	new_world(new_seed, preset, living_demo)


func new_world(new_seed: int = 1503, preset: int = WorldMap.MapPreset.STANDARD, living_demo: bool = true) -> void:
	_rng.seed = new_seed + 91
	buildings.clear()
	units.clear()
	cultures.clear()
	stockpile.clear()
	_res_history.clear()
	_recent_notices.clear()
	researched_techs.clear()
	active_research.clear()
	next_building_id = 1
	next_unit_id = 1
	sim_time = 0.0
	speed_mult = 1.0
	paused = false
	gold = 1200.0
	day_key = DayKey.AFTERNOON
	day_cycle_phase = 0.38
	population = 0
	highest_tier_order = 1
	combat_heat = 0.0
	_raider_wave_timer = 140.0
	_repair_accum = 0.0
	_defeat_notice_cooldown = 0.0

	for rid in registry.resource_order:
		var start_amt := int(registry.resources[rid].get("starting_amount", 0))
		stockpile[rid] = start_amt
		_res_history[rid] = [start_amt]

	map.generate(new_seed, preset)

	if living_demo:
		_setup_living_diorama_town()
	else:
		_setup_fresh_expedition()

	_setup_ai_cultures()
	_recompute_economy_rates()
	terrain_changed.emit()
	culture_changed.emit()


func _setup_fresh_expedition() -> void:
	var hx := map.starter_hub_tile.x
	var hy := map.starter_hub_tile.y
	var hub := _force_place_near("warehouse", hx, hy, 4)
	if not hub.is_empty():
		var cx := int(hub["tile_x"]) + int(hub["fp_w"])
		var cy := int(hub["tile_y"])
		for step in range(4):
			_set_road_free(cx + step, cy, false)
	spawn_unit("trade_ship", Vector2(float(map.starter_ship_tile.x) + 0.5, float(map.starter_ship_tile.y) + 0.5), true)
	spawn_unit("villager", Vector2(float(hx) + 2.5, float(hy) + 2.5), true)
	spawn_unit("scout", Vector2(float(hx) + 3.2, float(hy) + 1.8), true)
	post_notice("Coastal Contor founded on %s. Lay roads and raise your first houses." % map.islands[0]["name"], "info")


func _setup_living_diorama_town() -> void:
	gold = 2850.0
	for rid in registry.resource_order:
		stockpile[rid] = maxi(int(stockpile.get(rid, 0)), 42)
	stockpile["wood"] = 95
	stockpile["stone"] = 64
	stockpile["tools"] = 48
	stockpile["bricks"] = 44
	stockpile["fish"] = 56
	stockpile["meat"] = 34
	stockpile["cloth"] = 38
	stockpile["alcohol"] = 32
	stockpile["salt"] = 28
	stockpile["manuscripts"] = 24
	stockpile["steel"] = 18

	var hx := map.starter_hub_tile.x
	var hy := map.starter_hub_tile.y

	var contor := _force_place_near("warehouse", hx, hy, 4)
	if contor.is_empty():
		return
	var cx: int = int(contor["tile_x"])
	var cy: int = int(contor["tile_y"])

	for dx in range(2, 16):
		_set_road_free(cx + dx, cy + 1, true)
	for dy in range(-7, 9):
		_set_road_free(cx + 6, cy + dy, true)
		_set_road_free(cx + 12, cy + dy, false)
	for dx in range(6, 15):
		_set_road_free(cx + dx, cy - 4, true)
		_set_road_free(cx + dx, cy + 5, false)

	_force_place_near("harbor", cx, cy + 4, 5)
	_force_place_near("fisher", cx, cy - 4, 5)
	_force_place_near("marketplace", cx + 7, cy - 2, 4)
	_force_place_near("food_stall", cx + 5, cy + 2, 3)
	_force_place_near("cloth_stall", cx + 5, cy - 1, 3)
	_force_place_near("salt_stall", cx + 10, cy + 2, 3)
	_force_place_near("chapel", cx + 8, cy - 7, 5)
	_force_place_near("tavern", cx + 7, cy + 2, 4)
	_force_place_near("academy", cx + 13, cy - 3, 6)

	var house_spots := [
		Vector2i(cx + 4, cy + 2), Vector2i(cx + 4, cy - 3), Vector2i(cx + 4, cy - 6),
		Vector2i(cx + 7, cy + 6), Vector2i(cx + 9, cy + 6), Vector2i(cx + 10, cy - 3),
		Vector2i(cx + 10, cy - 6), Vector2i(cx + 13, cy + 2), Vector2i(cx + 13, cy + 6),
		Vector2i(cx + 3, cy + 5), Vector2i(cx + 11, cy + 6), Vector2i(cx + 7, cy - 10),
	]
	var demo_tiers := [
		"merchants", "merchants", "citizens", "citizens",
		"citizens", "settlers", "settlers", "settlers",
		"pioneers", "pioneers", "pioneers", "innovators",
	]
	var h_idx := 0
	for spot in house_spots:
		var b := _force_place_near("pioneer_house", spot.x, spot.y, 4)
		if not b.is_empty():
			var tid: String = demo_tiers[h_idx % demo_tiers.size()]
			if not registry.tiers.has(tid):
				tid = "pioneers"
			b["tier_id"] = tid
			var tdef: Dictionary = registry.tiers.get(tid, {})
			b["residents"] = int(float(tdef.get("max_residents_per_house", 8)) * _rng.randf_range(0.75, 1.0))
			b["build_progress"] = 1.0
			_connect_building_to_nearest_road(b)
			h_idx += 1

	_force_place_near("woodcutter", cx + 14, cy + 8, 8)
	_force_place_near("sheep_farm", cx + 14, cy - 8, 7)
	_force_place_near("weaver", cx + 11, cy - 8, 6)
	_force_place_near("hop_farm", cx + 15, cy + 2, 7)
	_force_place_near("brewery", cx + 11, cy + 2, 5)
	_force_place_near("brickworks", cx + 14, cy - 5, 7)
	_force_place_near("toolmaker", cx + 9, cy + 2, 5)
	_force_place_near("watchtower", cx + 4, cy - 8, 5)
	_force_place_near("barracks", cx + 4, cy + 7, 6)

	var stone_pos := map.find_nearby_terrain(float(cx + 12), float(cy), "stone_deposit", 28.0)
	if stone_pos.x >= 0:
		var sm := _force_place_near("stonemason", stone_pos.x - 1, stone_pos.y + 1, 5)
		if not sm.is_empty():
			_connect_building_to_nearest_road(sm)
	var iron_pos := map.find_nearby_terrain(float(cx + 12), float(cy), "iron_deposit", 28.0)
	if iron_pos.x >= 0:
		var om := _force_place_near("ore_mine", iron_pos.x - 1, iron_pos.y + 1, 5)
		if not om.is_empty():
			_connect_building_to_nearest_road(om)

	for b in buildings:
		b["build_progress"] = 1.0
		_connect_building_to_nearest_road(b)

	var sw := _find_open_water_near(Vector2(float(cx) - 4.0, float(cy) + 0.5), 3.0)
	var cog := spawn_unit("trade_ship", sw, true)
	cog["patrol_anchor"] = sw
	var fb_pos := _find_open_water_near(Vector2(float(cx) - 5.5, float(cy) + 5.5), 2.5)
	var fb := spawn_unit("fishing_boat", fb_pos, true)
	fb["auto_fish"] = true
	var tr_pos := _find_open_water_near(Vector2(float(cx) - 6.8, float(cy) - 4.8), 2.5)
	if tr_pos.distance_to(sw) < 3.6:
		tr_pos = _find_open_water_near(Vector2(float(cx) - 8.2, float(cy) - 5.5), 2.5)
	var tr := spawn_unit("troop_transport", tr_pos, true)
	tr["patrol_anchor"] = tr_pos

	spawn_unit("villager", Vector2(float(cx + 6) + 0.5, float(cy + 1) + 0.5), true)
	spawn_unit("scout", Vector2(float(cx + 8) + 0.5, float(cy + 1) + 0.5), true)
	spawn_unit("militiaman", Vector2(float(cx + 5) + 0.5, float(cy - 2) + 0.5), true)
	spawn_unit("militiaman", Vector2(float(cx + 5) + 0.5, float(cy - 1) + 0.5), true)
	if registry.professions.has("crossbowman"):
		spawn_unit("crossbowman", Vector2(float(cx + 4) + 0.5, float(cy - 1) + 0.5), true)
		spawn_unit("crossbowman", Vector2(float(cx + 4) + 0.5, float(cy - 2) + 0.5), true)

	var road_tiles := _collect_road_tiles()
	for k in range(mini(14, road_tiles.size())):
		var rt: Vector2i = road_tiles[_rng.randi() % road_tiles.size()]
		var st := spawn_unit("townsfolk", Vector2(float(rt.x) + 0.5, float(rt.y) + 0.5), false)
		st["role"] = "stroller"
		st["move_speed"] = _rng.randf_range(1.15, 1.55)

	for rid in registry.resource_order:
		_res_history[rid] = [int(stockpile.get(rid, 0))]

	post_notice("Welcome to %s Harbor — Golden Afternoon in the Archipelago." % map.islands[0]["name"], "info")


# ---------------------------------------------------------------------------
# AUTONOMOUS AI RIVAL ISLAND CULTURES & DIPLOMACY
# ---------------------------------------------------------------------------

func _setup_ai_cultures() -> void:
	cultures.clear()
	var max_cultures := 1
	if map.width >= 280:
		max_cultures = 5
	elif map.width >= 220:
		max_cultures = 4
	elif map.width >= 150:
		max_cultures = 3
	elif map.width >= 100:
		max_cultures = 2

	# Candidate outer islands sorted by area descending
	var candidates: Array[Dictionary] = []
	for k in range(1, map.islands.size()):
		var spec: Dictionary = map.islands[k]
		var iid: int = int(spec["id"])
		var area: float = float(spec["rx"]) * float(spec["ry"])
		candidates.append({ "id": iid, "spec": spec, "area": area })
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["area"]) > float(b["area"]))

	var spawned := 0
	for cand in candidates:
		if spawned >= max_cultures:
			break
		var spec: Dictionary = cand["spec"]
		var iid: int = int(cand["id"])
		var cpos: Vector2 = spec["center"]
		var hub_tile := map.find_coastal_site(iid, cpos.x, cpos.y, 2, 2)
		var tpl: Dictionary = DiplomacyData.CULTURE_TEMPLATES[spawned % DiplomacyData.CULTURE_TEMPLATES.size()]
		var cid := spawned + 1
		var col: Color = tpl["color"]

		var cult := {
			"id": cid,
			"name": str(tpl["name"]),
			"leader_name": str(tpl["leader"]),
			"motto": str(tpl["motto"]),
			"island_id": iid,
			"island_name": str(spec["name"]),
			"hub_tile": hub_tile,
			"color": col,
			"relation": DiplomacyData.Relation.NEUTRAL,
			"attitude": 52,
			"discovered": false,
			"population": 28 + spawned * 8,
			"tier_id": "settlers",
			"treasury": 900.0,
			"specialty_export": str(tpl["export"]),
			"desired_import": str(tpl["import"]),
			"development_timer": 18.0 + float(spawned) * 5.0,
			"trade_income_timer": 14.0,
			"garrison_timer": 0.0,
			"capitulated": false,
			"defeated": false,
			"tribute_per_min": 0.0,
			"war_damage_taken": 0,
		}
		cultures.append(cult)

		var wh := _place_ai_building(cid, iid, "warehouse", hub_tile.x, hub_tile.y, col)
		if wh.is_empty():
			wh = _place_ai_building_near(cid, iid, "warehouse", hub_tile.x, hub_tile.y, col)
		if not wh.is_empty():
			cult["hub_tile"] = Vector2i(int(wh["tile_x"]), int(wh["tile_y"]))
		var htx: int = int(cult["hub_tile"].x)
		var hty: int = int(cult["hub_tile"].y)

		for cfg in [
			["marketplace", 3, -3],
			["pioneer_house", 2, 2],
			["pioneer_house", 5, -1],
			["pioneer_house", 4, 2],
			["watchtower", -2, -2],
		]:
			var ab := _place_ai_building_near(cid, iid, str(cfg[0]), htx + int(cfg[1]), hty + int(cfg[2]), col)
			if not ab.is_empty():
				_connect_building_to_nearest_road(ab)

		var water_tile := map.find_water_near(htx, hty, 2.2)
		var ship := spawn_unit("trade_ship", Vector2(float(water_tile.x) + 0.5, float(water_tile.y) + 0.5), false, culture_faction(cid), col)
		ship["name"] = "%s Vessel" % str(tpl["name"])
		ship["patrol_anchor"] = ship["pos"]
		spawned += 1


func _place_ai_building(cid: int, iid: int, def_id: String, tx: int, ty: int, fcol: Color) -> Dictionary:
	if not registry.buildings.has(def_id):
		return {}
	var def: Dictionary = registry.buildings[def_id]
	var fp_w: int = int(def["fp_w"])
	var fp_h: int = int(def["fp_h"])
	if not map.in_bounds(tx, ty) or not map.in_bounds(tx + fp_w - 1, ty + fp_h - 1):
		return {}
	for dy in range(fp_h):
		for dx in range(fp_w):
			var ti := map.idx(tx + dx, ty + dy)
			if map.island_id[ti] != iid or not map.is_buildable_land_terrain(map.terrain[ti]) or map.building_id[ti] >= 0 or map.has_road[ti] == 1:
				return {}
	var b := _place_building_internal(def_id, tx, ty, true, cid, fcol)
	if not b.is_empty() and bool(b["is_housing"]):
		b["tier_id"] = "settlers"
		b["residents"] = 10
	return b


func _place_ai_building_near(cid: int, iid: int, def_id: String, cx: int, cy: int, fcol: Color) -> Dictionary:
	var cands: Array = []
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var tx := clampi(cx + dx, 1, map.width - 4)
			var ty := clampi(cy + dy, 1, map.height - 4)
			cands.append([dx * dx + dy * dy, tx, ty])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for c in cands:
		var res := _place_ai_building(cid, iid, def_id, int(c[1]), int(c[2]), fcol)
		if not res.is_empty():
			return res
	return {}


func get_culture(cid: int) -> Dictionary:
	for c in cultures:
		if int(c["id"]) == cid:
			return c
	return {}


func hostile_culture_ids() -> Dictionary:
	var out: Dictionary = {}
	for c in cultures:
		if int(c["relation"]) == DiplomacyData.Relation.WAR and not bool(c["capitulated"]) and not bool(c["defeated"]):
			out[int(c["id"])] = true
	return out


func factions_hostile(fac_a: String, fac_b: String, war_ids: Dictionary) -> bool:
	if fac_a == fac_b:
		return false
	if (fac_a == "player" and fac_b == "raider") or (fac_a == "raider" and fac_b == "player"):
		return true
	if fac_a == "player" and fac_b.begins_with("culture:"):
		return war_ids.has(int(fac_b.substr(8)))
	if fac_b == "player" and fac_a.begins_with("culture:"):
		return war_ids.has(int(fac_a.substr(8)))
	return false


func building_faction(b: Dictionary) -> String:
	var cid := int(b.get("owner_culture_id", 0))
	return culture_faction(cid) if cid > 0 else "player"


func is_building_hostile_to_player(b: Dictionary) -> bool:
	var cid := int(b.get("owner_culture_id", 0))
	if cid <= 0:
		return false
	return hostile_culture_ids().has(cid)


func diplomacy_offer_gift(cid: int, amount: int) -> String:
	if amount <= 0:
		return "Gift must be positive."
	if gold < float(amount):
		return "Need %d Gold." % amount
	var c := get_culture(cid)
	if c.is_empty() or not bool(c["discovered"]) or bool(c["defeated"]):
		return "Culture not yet discovered."
	gold -= float(amount)
	c["treasury"] = float(c["treasury"]) + float(amount)
	var gain := clampi(amount / 10, 5, 25)
	c["attitude"] = mini(100, int(c["attitude"]) + gain)
	if int(c["relation"]) == DiplomacyData.Relation.WAR and int(c["attitude"]) >= 45 and not bool(c["capitulated"]):
		c["relation"] = DiplomacyData.Relation.NEUTRAL
	post_notice("%s received your %dg gift (Attitude %d/100)." % [str(c["name"]), amount, int(c["attitude"])], "good")
	culture_changed.emit()
	return "ok"


func diplomacy_set_relation(cid: int, target_rel: int) -> String:
	var c := get_culture(cid)
	if c.is_empty() or not bool(c["discovered"]) or bool(c["defeated"]):
		return "Culture not yet discovered."
	var cname := str(c["name"])
	var current := int(c["relation"])
	if bool(c["capitulated"]):
		return "%s has surrendered — demand tribute or annex the island first." % cname

	match target_rel:
		DiplomacyData.Relation.TRADE_PACT:
			if current == DiplomacyData.Relation.VASSAL:
				return "A vassal already trades with you and pays tribute."
			if int(c["attitude"]) < 50:
				return "Requires Attitude 50+ to sign a Trade Pact."
			c["relation"] = DiplomacyData.Relation.TRADE_PACT
			post_notice("Trade Pact signed with %s." % cname, "good")
		DiplomacyData.Relation.ALLIANCE:
			if current == DiplomacyData.Relation.VASSAL:
				return "A vassal already trades with you and pays tribute."
			if int(c["attitude"]) < 75:
				return "Requires Attitude 75+ to form an Alliance."
			c["relation"] = DiplomacyData.Relation.ALLIANCE
			var ht: Vector2i = c["hub_tile"]
			map.reveal_radius(float(ht.x), float(ht.y), 18.0)
			post_notice("Formal Alliance forged with %s! Charts shared." % cname, "good")
		DiplomacyData.Relation.WAR:
			if current == DiplomacyData.Relation.WAR:
				return "ok"
			var unprovoked := int(c["attitude"]) >= 30
			c["relation"] = DiplomacyData.Relation.WAR
			c["attitude"] = maxi(0, int(c["attitude"]) - 40)
			c["garrison_timer"] = 4.0
			c["war_damage_taken"] = 0
			c["tribute_per_min"] = 0.0
			if unprovoked:
				for other in cultures:
					if int(other["id"]) != cid and not bool(other["defeated"]):
						other["attitude"] = maxi(0, int(other["attitude"]) - 8)
			post_notice("War declared on %s. Take their Contor to force a surrender." % cname, "bad")
		DiplomacyData.Relation.NEUTRAL:
			if current == DiplomacyData.Relation.WAR:
				var rep := mini(3000, 120 + int(c["war_damage_taken"]) / 8)
				if gold < float(rep):
					return "Peace Treaty requires %dg reparations." % rep
				gold -= float(rep)
				c["treasury"] = float(c["treasury"]) + float(rep)
				c["attitude"] = 40
				c["war_damage_taken"] = 0
			c["tribute_per_min"] = 0.0
			c["relation"] = DiplomacyData.Relation.NEUTRAL
			post_notice("Peace concluded with %s." % cname, "info")
		_:
			return "A culture only becomes a vassal by surrendering."

	culture_changed.emit()
	return "ok"


func diplomacy_resolve_capitulation(cid: int, annex: bool) -> String:
	var c := get_culture(cid)
	if c.is_empty() or not bool(c["capitulated"]) or bool(c["defeated"]):
		return "That culture has not surrendered."
	var cname := str(c["name"])
	if annex:
		var spoils := maxf(0.0, float(c["treasury"]))
		c["capitulated"] = false
		c["defeated"] = true
		c["relation"] = DiplomacyData.Relation.NEUTRAL
		c["tribute_per_min"] = 0.0
		c["treasury"] = 0.0
		c["population"] = 0
		var taken := 0
		for b in buildings:
			if int(b.get("owner_culture_id", 0)) == cid:
				b["owner_culture_id"] = 0
				b["faction_color"] = Palette.ACCENT_HARBOR
				taken += 1
				building_upgraded.emit(b)
		for u_idx in range(units.size() - 1, -1, -1):
			if str(units[u_idx]["faction"]) == culture_faction(cid):
				var uid := int(units[u_idx]["id"])
				units.remove_at(u_idx)
				unit_removed.emit(uid)
		gold += spoils
		for other in cultures:
			if int(other["id"]) != cid and not bool(other["defeated"]):
				other["attitude"] = maxi(0, int(other["attitude"]) - 10)
		_recompute_economy_rates()
		post_notice("%s annexed: %d buildings and %dg claimed." % [cname, taken, int(spoils)], "good")
	else:
		var seat: Vector2i = c["hub_tile"]
		c["capitulated"] = false
		c["relation"] = DiplomacyData.Relation.VASSAL
		c["tribute_per_min"] = minf(200.0, 60.0 + float(c["population"]) * 0.2)
		c["attitude"] = 30
		c["war_damage_taken"] = 0
		c["trade_income_timer"] = 15.0
		for b in buildings:
			if int(b.get("owner_culture_id", 0)) == cid and b["def_id"] == "warehouse" and Vector2i(int(b["tile_x"]), int(b["tile_y"])) == seat:
				b["hp"] = maxi(int(b["hp"]), int(b["max_hp"]) / 2)
		post_notice("%s is now your vassal (%dg tribute/min)." % [cname, int(c["tribute_per_min"])], "good")
	culture_changed.emit()
	return "ok"


func diplomacy_trade(cid: int, buy_export: bool, amount: int) -> String:
	if amount <= 0:
		return "ok"
	var c := get_culture(cid)
	if c.is_empty() or not bool(c["discovered"]) or bool(c["defeated"]):
		return "Culture not discovered."
	if not DiplomacyData.can_trade(int(c["relation"])):
		return "Requires a Trade Pact, Alliance, or Vassal."
	if buy_export:
		var res_id := str(c["specialty_export"])
		var unit_p := maxi(2, int(round(float(registry.resource_buy_price(res_id)) * 0.78)))
		var total := unit_p * amount
		if gold < float(total):
			return "Need %d Gold." % total
		gold -= float(total)
		stockpile[res_id] = int(stockpile.get(res_id, 0)) + amount
		post_notice("Imported %d %s from %s (-%dg)." % [amount, registry.get_resource_name(res_id), str(c["name"]), total], "good")
	else:
		var res_id := str(c["desired_import"])
		if int(stockpile.get(res_id, 0)) < amount:
			return "Need %d %s in stockpile." % [amount, registry.get_resource_name(res_id)]
		var unit_p := maxi(3, int(round(float(registry.resource_sell_price(res_id)) * 1.30)))
		var total := unit_p * amount
		stockpile[res_id] = int(stockpile.get(res_id, 0)) - amount
		gold += float(total)
		post_notice("Exported %d %s to %s (+%dg)." % [amount, registry.get_resource_name(res_id), str(c["name"]), total], "good")
	return "ok"


func trade_resource(res_id: String, delta: int) -> String:
	## Local Coastal Contor spot trade (+delta = buy, -delta = sell).
	if delta == 0:
		return "ok"
	var contor: Dictionary = {}
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) == 0 and b["def_id"] == "warehouse":
			contor = b
			break
	if contor.is_empty():
		return "Requires a Coastal Contor to trade."
	if not registry.resources.has(res_id):
		return "Unknown resource."
	var rname := registry.get_resource_name(res_id)
	var cpos: Vector2 = contor["center"]
	if delta > 0:
		var total := registry.resource_buy_price(res_id) * delta
		if gold < float(total):
			return "Need %d Gold to buy %d %s." % [total, delta, rname]
		gold -= float(total)
		stockpile[res_id] = int(stockpile.get(res_id, 0)) + delta
		floating_text.emit(cpos, "+%d %s (-%dg)" % [delta, rname, total], Palette.UI_GOOD)
	else:
		var qty := -delta
		if int(stockpile.get(res_id, 0)) < qty:
			return "Need %d %s in stockpile." % [qty, rname]
		var rev := registry.resource_sell_price(res_id) * qty
		stockpile[res_id] = int(stockpile.get(res_id, 0)) - qty
		gold += float(rev)
		floating_text.emit(cpos, "+%dg (-%d %s)" % [rev, qty, rname], Palette.UI_BRASS_BRIGHT)
	return "ok"


func _step_ai_cultures(dt: float) -> void:
	var trade_gold := 0.0
	var changed := false
	for c in cultures:
		if bool(c["defeated"]):
			continue
		var cid: int = int(c["id"])
		var ht: Vector2i = c["hub_tile"]

		# Discovery when player explores within 7 tiles of rival Contor
		if not bool(c["discovered"]):
			var seen := false
			for dy in range(-7, 8):
				for dx in range(-7, 8):
					var tx := clampi(ht.x + dx, 0, map.width - 1)
					var ty := clampi(ht.y + dy, 0, map.height - 1)
					if map.explored[map.idx(tx, ty)] == 1:
						seen = true
						break
				if seen:
					break
			if seen:
				c["discovered"] = true
				changed = true
				post_notice("New Culture Encountered: %s (%s)! Open Diplomacy." % [str(c["name"]), str(c["leader_name"])], "good")

		# Wartime defender mustering at rival Contor
		if int(c["relation"]) == DiplomacyData.Relation.WAR and not bool(c["capitulated"]):
			c["garrison_timer"] = float(c["garrison_timer"]) - dt
			if float(c["garrison_timer"]) <= 0.0:
				c["garrison_timer"] = 12.0
				var cap := clampi(3 + int(c["population"]) / 60, 3, 10)
				var standing := 0
				var cfac := culture_faction(cid)
				for u in units:
					if str(u["faction"]) == cfac and not bool(u["is_ship"]) and not bool(u["is_flying"]) and int(u["hp"]) > 0:
						standing += 1
				if standing < cap and float(c["treasury"]) >= 45.0:
					c["treasury"] = float(c["treasury"]) - 45.0
					var spot := map.find_nearest_walkable_land(ht.x, ht.y)
					if spot.x >= 0:
						var prof := "crossbowman" if (standing % 3 == 2 and registry.professions.has("crossbowman")) else "militiaman"
						var jit := float(standing % 4) * 0.22 - 0.33
						spawn_unit(prof, Vector2(float(spot.x) + 0.5 + jit, float(spot.y) + 0.5 - jit), false, cfac, c["color"])

		# Autonomous settlement growth
		c["development_timer"] = float(c["development_timer"]) - dt
		if float(c["development_timer"]) <= 0.0:
			c["development_timer"] = 24.0
			c["population"] = int(c["population"]) + 6
			c["treasury"] = float(c["treasury"]) + float(c["population"]) * 0.6
			var pop_c := int(c["population"])
			var new_tier := "settlers"
			if pop_c >= 130 and registry.tiers.has("merchants"):
				new_tier = "merchants"
			elif pop_c >= 80:
				new_tier = "citizens"
			c["tier_id"] = new_tier
			if int(c["relation"]) != DiplomacyData.Relation.WAR:
				var house_count := 0
				for b in buildings:
					if int(b.get("owner_culture_id", 0)) == cid and bool(b["is_housing"]):
						house_count += 1
						if str(b["tier_id"]) != new_tier:
							b["tier_id"] = new_tier
							building_upgraded.emit(b)
				if house_count < 8:
					var ox := ((house_count * 3) % 9) - 3
					var oy := ((house_count * 2) % 7) - 3
					_place_ai_building_near(cid, int(c["island_id"]), "pioneer_house", ht.x + ox, ht.y + oy, c["color"])

		# Trade pact / alliance / vassal tribute income
		if DiplomacyData.can_trade(int(c["relation"])):
			c["trade_income_timer"] = float(c["trade_income_timer"]) - dt
			if float(c["trade_income_timer"]) <= 0.0:
				c["trade_income_timer"] = 15.0
				var rel := int(c["relation"])
				if rel == DiplomacyData.Relation.ALLIANCE:
					trade_gold += 22.0
				elif rel == DiplomacyData.Relation.VASSAL:
					trade_gold += float(c["tribute_per_min"]) * 0.25
				else:
					trade_gold += 12.0

	if trade_gold > 0.0:
		gold += trade_gold
		floating_text.emit(Vector2(float(map.starter_hub_tile.x) + 1.5, float(map.starter_hub_tile.y) + 1.5), "Trade & Tribute +%dg" % int(trade_gold), Palette.UI_GOOD)
	if changed:
		culture_changed.emit()


# ---------------------------------------------------------------------------
# TECH TREE & RESEARCH
# ---------------------------------------------------------------------------

func get_research_speed_bonus() -> float:
	var bonus := 0.0
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) != 0 or bool(b["paused"]) or float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		if str(def.get("behavior_id", "")) == "academy_research":
			bonus += 0.35
	return bonus


func start_research(tech_id: String) -> String:
	if not active_research.is_empty():
		return "Research already in progress."
	if researched_techs.has(tech_id):
		return "Already researched."
	if not registry.techs.has(tech_id):
		return "Unknown technology."
	var tc: Dictionary = registry.techs[tech_id]
	var req_b := str(tc.get("required_building", ""))
	if not req_b.is_empty():
		var found := false
		for b in buildings:
			if int(b.get("owner_culture_id", 0)) == 0 and str(b["def_id"]) == req_b and float(b["build_progress"]) >= 1.0:
				found = true
				break
		if not found:
			var bname := str(registry.buildings.get(req_b, {}).get("name", req_b))
			return "Requires %s built." % bname
	var gcost := int(tc.get("gold_cost", 100))
	if gold < float(gcost):
		return "Need %d Gold." % gcost
	var rcost: Dictionary = tc.get("resource_cost", {})
	for rid in rcost.keys():
		if int(stockpile.get(rid, 0)) < int(rcost[rid]):
			return "Need %d %s." % [int(rcost[rid]), registry.get_resource_name(rid)]
	gold -= float(gcost)
	for rid in rcost.keys():
		stockpile[rid] = maxi(0, int(stockpile.get(rid, 0)) - int(rcost[rid]))
	active_research = {
		"tech_id": tech_id,
		"progress": 0.0,
		"total": float(tc.get("research_seconds", 14.0)),
	}
	post_notice("Research begun: %s." % str(tc.get("name", tech_id)), "info")
	return "ok"


func _get_carrier_speed_mult() -> float:
	var m := 1.0
	for tid in researched_techs:
		var eff: Dictionary = registry.techs.get(tid, {}).get("effect", {})
		if str(eff.get("kind", "")) == "carrier_speed":
			m *= float(eff.get("multiplier", 1.0))
	return m


func _get_tax_bonus_mult() -> float:
	var m := 1.0
	for tid in researched_techs:
		var eff: Dictionary = registry.techs.get(tid, {}).get("effect", {})
		if str(eff.get("kind", "")) == "tax_bonus":
			m *= float(eff.get("multiplier", 1.0))
	return m


func _get_building_tech_speed_mult(def_id: String) -> float:
	var m := 1.0
	for tid in researched_techs:
		var eff: Dictionary = registry.techs.get(tid, {}).get("effect", {})
		if str(eff.get("kind", "")) == "production_speed" and str(eff.get("target_building", "")) == def_id:
			m *= float(eff.get("multiplier", 1.0))
	return m


# ---------------------------------------------------------------------------
# BUILDING PLACEMENT, ROADS & DEMOLITION
# ---------------------------------------------------------------------------

func _force_place_near(def_id: String, ox: int, oy: int, radius: int) -> Dictionary:
	if not registry.buildings.has(def_id):
		return {}
	var cands: Array = []
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			cands.append([dx * dx + dy * dy, ox + dx, oy + dy])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for c in cands:
		var tx: int = int(c[1])
		var ty: int = int(c[2])
		if can_place_building(def_id, tx, ty, true) == "ok":
			return _place_building_internal(def_id, tx, ty, true)
	return {}


func _set_road_free(tx: int, ty: int, paved: bool) -> void:
	if not map.in_bounds(tx, ty):
		return
	var i := map.idx(tx, ty)
	if not map.is_buildable_land_terrain(map.terrain[i]) or map.building_id[i] >= 0:
		return
	if map.terrain[i] == WorldMap.Terrain.FOREST:
		map.terrain[i] = WorldMap.Terrain.GRASS
	map.has_road[i] = 1
	if paved:
		map.road_paved[i] = 1
	map.wear[i] = maxf(map.wear[i], 0.25)


func _connect_building_to_nearest_road(b: Dictionary) -> void:
	var bx: int = int(b["tile_x"])
	var by: int = int(b["tile_y"])
	var bw: int = int(b["fp_w"])
	var bh: int = int(b["fp_h"])
	for dy in range(-1, bh + 1):
		for dx in range(-1, bw + 1):
			if dx >= 0 and dx < bw and dy >= 0 and dy < bh:
				continue
			if map.in_bounds(bx + dx, by + dy) and map.has_road[map.idx(bx + dx, by + dy)] == 1:
				return
	var best_r := Vector2i(-1, -1)
	var best_d := 999.0
	var center := Vector2(float(bx) + bw * 0.5, float(by) + bh * 0.5)
	for ry in range(maxi(0, by - 6), mini(map.height, by + bh + 6)):
		for rx in range(maxi(0, bx - 6), mini(map.width, bx + bw + 6)):
			if map.has_road[map.idx(rx, ry)] == 1:
				var d := Vector2(rx, ry).distance_to(center)
				if d < best_d:
					best_d = d
					best_r = Vector2i(rx, ry)
	if best_r.x < 0:
		return
	var cur := Vector2i(clampi(best_r.x, bx - 1, bx + bw), clampi(best_r.y, by - 1, by + bh))
	var guard := 0
	while cur != best_r and guard < 16:
		guard += 1
		_set_road_free(cur.x, cur.y, false)
		if cur.x < best_r.x: cur.x += 1
		elif cur.x > best_r.x: cur.x -= 1
		elif cur.y < best_r.y: cur.y += 1
		elif cur.y > best_r.y: cur.y -= 1


func is_building_unlocked(def_id: String) -> bool:
	if not registry.buildings.has(def_id):
		return false
	var def: Dictionary = registry.buildings[def_id]
	if population < int(def.get("unlock_min_pop", 0)):
		return false
	var req_tier: String = str(def.get("unlock_tier", ""))
	if not req_tier.is_empty() and highest_tier_order < registry.get_tier_order(req_tier):
		return false
	for req_b in def.get("unlock_required_buildings", []):
		var found := false
		for b in buildings:
			if int(b.get("owner_culture_id", 0)) == 0 and str(b["def_id"]) == str(req_b):
				found = true
				break
		if not found:
			return false
	return true


func can_place_building(def_id: String, tx: int, ty: int, ignore_cost: bool = false) -> String:
	if not registry.buildings.has(def_id):
		return "Unknown structure"
	var def: Dictionary = registry.buildings[def_id]
	var is_road := str(def.get("archetype", "")) == "road"
	var fp_w: int = int(def["fp_w"])
	var fp_h: int = int(def["fp_h"])

	if not map.in_bounds(tx, ty) or not map.in_bounds(tx + fp_w - 1, ty + fp_h - 1):
		return "Outside chart bounds"

	if is_road:
		var i := map.idx(tx, ty)
		if not map.is_buildable_land_terrain(map.terrain[i]):
			return "Must be on land"
		if map.building_id[i] >= 0:
			return "Tile occupied"
		var wants_paved := bool(def.get("paved", false))
		if map.has_road[i] == 1:
			if wants_paved and map.road_paved[i] == 0:
				return "ok" if (ignore_cost or can_afford(def)) else "Insufficient resources"
			return "Road already laid"
		if not ignore_cost and not can_afford(def):
			return "Insufficient resources"
		return "ok"

	var placement: String = str(def.get("placement", "land"))
	for dy in range(fp_h):
		for dx in range(fp_w):
			var i := map.idx(tx + dx, ty + dy)
			if not map.is_buildable_land_terrain(map.terrain[i]):
				return "Requires buildable ground"
			if map.building_id[i] >= 0:
				return "Blocked by structure"
			if map.has_road[i] == 1:
				return "Blocked by road"
			if map.elevation[i] > 2.1:
				return "Slope too steep"

	if placement == "coast" and not map.is_adjacent_to_water(tx, ty, fp_w, fp_h):
		return "Must sit along the shoreline"

	var req_terrain: String = str(def.get("required_nearby_terrain", ""))
	if not req_terrain.is_empty():
		var cx := float(tx) + fp_w * 0.5
		var cy := float(ty) + fp_h * 0.5
		var rad := float(def.get("nearby_radius", 5.0))
		if map.find_nearby_terrain(cx, cy, req_terrain, rad).x < 0:
			return "Needs nearby %s" % req_terrain.replace("_", " ")

	if def_id != "warehouse" and not ignore_cost:
		var has_player_b := false
		var cx := float(tx) + fp_w * 0.5
		var cy := float(ty) + fp_h * 0.5
		var claimed := false
		for b in buildings:
			if int(b.get("owner_culture_id", 0)) != 0:
				continue
			has_player_b = true
			var bdef: Dictionary = registry.buildings.get(b["def_id"], {})
			var inf := float(bdef.get("influence_radius", 0.0))
			if inf > 0.0 and (b["def_id"] == "warehouse" or b["def_id"] == "marketplace"):
				if Vector2(b["center"]).distance_to(Vector2(cx, cy)) <= inf + 2.0:
					claimed = true
					break
		if has_player_b and not claimed:
			return "Outside town influence"

	if not ignore_cost and not can_afford(def):
		return "Insufficient resources"
	return "ok"


func can_afford(def: Dictionary) -> bool:
	if gold < float(def.get("gold_cost", 0)):
		return false
	var rcost: Dictionary = def.get("resource_cost", {})
	for rid in rcost.keys():
		if int(stockpile.get(rid, 0)) < int(rcost[rid]):
			return false
	return true


func _pay_cost(def: Dictionary) -> void:
	gold -= float(def.get("gold_cost", 0))
	var rcost: Dictionary = def.get("resource_cost", {})
	for rid in rcost.keys():
		stockpile[rid] = maxi(0, int(stockpile.get(rid, 0)) - int(rcost[rid]))


func place_building(def_id: String, tx: int, ty: int) -> Dictionary:
	var check := can_place_building(def_id, tx, ty, false)
	if check != "ok":
		post_notice(check, "warning")
		return {}
	return _place_building_internal(def_id, tx, ty, false)


func _place_building_internal(
	def_id: String,
	tx: int,
	ty: int,
	free: bool,
	owner_cid: int = 0,
	fcol: Color = Palette.ACCENT_HARBOR
) -> Dictionary:
	var def: Dictionary = registry.buildings[def_id]
	var is_road := str(def.get("archetype", "")) == "road"
	if not free:
		_pay_cost(def)

	if is_road:
		var i := map.idx(tx, ty)
		if map.terrain[i] == WorldMap.Terrain.FOREST:
			map.terrain[i] = WorldMap.Terrain.GRASS
		map.has_road[i] = 1
		if bool(def.get("paved", false)):
			map.road_paved[i] = 1
		map.wear[i] = maxf(map.wear[i], 0.25)
		road_changed.emit(Vector2i(tx, ty), map.road_paved[i] == 1)
		return { "road": true, "tile": Vector2i(tx, ty), "paved": map.road_paved[i] == 1 }

	var fp_w: int = int(def["fp_w"])
	var fp_h: int = int(def["fp_h"])
	var bid := next_building_id
	next_building_id += 1

	var avg_h := 0.0
	var b_island := 0
	for dy in range(fp_h):
		for dx in range(fp_w):
			var i := map.idx(tx + dx, ty + dy)
			if map.terrain[i] == WorldMap.Terrain.FOREST:
				map.terrain[i] = WorldMap.Terrain.GRASS
			map.building_id[i] = bid
			avg_h += map.elevation[i]
			if b_island == 0:
				b_island = map.island_id[i]
	avg_h /= float(fp_w * fp_h)
	map.mark_yard_wear(tx, ty, fp_w, fp_h, 0.88)

	var center := Vector2(float(tx) + fp_w * 0.5, float(ty) + fp_h * 0.5)
	var yaw := _compute_building_facing(def, tx, ty, fp_w, fp_h)
	var max_hp := int(def.get("max_hp", 500))

	var b: Dictionary = {
		"id": bid,
		"def_id": def_id,
		"name": str(def.get("name", def_id)),
		"tile_x": tx,
		"tile_y": ty,
		"fp_w": fp_w,
		"fp_h": fp_h,
		"island_id": b_island,
		"center": center,
		"ground_y": maxf(0.18, avg_h),
		"yaw": yaw,
		"variant": (bid * 7 + tx * 3 + ty * 5) % 3,
		"hp": max_hp,
		"max_hp": max_hp,
		"last_damage_time": -999.0,
		"owner_culture_id": owner_cid,
		"faction_color": fcol,
		"paused": false,
		"build_progress": 1.0,
		"prod_timer": 0.0,
		"behavior_cooldown": 0.0,
		"output_buffer": {},
		"road_connected": true,
		"is_housing": bool(def.get("is_housing", false)),
		"tier_id": str(def.get("starting_tier", "pioneers")),
		"residents": 3 if bool(def.get("is_housing", false)) else 0,
		"satisfaction": 0.85,
		"needs_met": {},
		"upgrade_timer": 0.0,
		"train_queue": [],
		"train_timer": 0.0,
		"has_rally": false,
		"rally_point": center + Vector2(0.0, float(fp_h) * 0.5 + 1.5),
	}
	buildings.append(b)

	if owner_cid == 0:
		var inf := float(def.get("influence_radius", 6.0))
		map.reveal_radius(center.x, center.y, maxf(inf + 4.0, 10.0))
		var prof_id := str(def.get("profession", ""))
		if not prof_id.is_empty():
			var w := spawn_unit(prof_id, center + Vector2(0.0, 0.8), false)
			w["home_building_id"] = bid
		var carriers := int(def.get("spawns_carriers", 0))
		for _c in range(carriers):
			var cr := spawn_unit("market_carrier", center + Vector2(_rng.randf_range(-0.6, 0.6), 0.9), false)
			cr["home_building_id"] = bid

	building_placed.emit(b)
	_recompute_economy_rates()
	return b


func _compute_building_facing(def: Dictionary, tx: int, ty: int, fp_w: int, fp_h: int) -> float:
	var cx := float(tx) + fp_w * 0.5
	var cy := float(ty) + fp_h * 0.5
	if str(def.get("placement", "land")) == "coast":
		var water_vec := Vector2.ZERO
		for dy in range(-2, fp_h + 2):
			for dx in range(-2, fp_w + 2):
				if map.in_bounds(tx + dx, ty + dy) and map.is_water_terrain(map.terrain[map.idx(tx + dx, ty + dy)]):
					water_vec += Vector2(float(tx + dx) + 0.5 - cx, float(ty + dy) + 0.5 - cy)
		if water_vec.length() > 0.1:
			return atan2(water_vec.x, water_vec.y)
	var best_dir := Vector2.ZERO
	var best_d := 999.0
	for dy in range(-2, fp_h + 2):
		for dx in range(-2, fp_w + 2):
			if map.in_bounds(tx + dx, ty + dy) and map.has_road[map.idx(tx + dx, ty + dy)] == 1:
				var v := Vector2(float(tx + dx) + 0.5 - cx, float(ty + dy) + 0.5 - cy)
				if v.length() < best_d:
					best_d = v.length()
					best_dir = v
	if best_dir.length() > 0.1:
		if absf(best_dir.x) > absf(best_dir.y):
			return PI * 0.5 if best_dir.x > 0.0 else -PI * 0.5
		else:
			return 0.0 if best_dir.y > 0.0 else PI
	return 0.0


func demolish_at(tx: int, ty: int) -> bool:
	if not map.in_bounds(tx, ty):
		return false
	var i := map.idx(tx, ty)
	if map.has_road[i] == 1:
		map.has_road[i] = 0
		map.road_paved[i] = 0
		road_changed.emit(Vector2i(tx, ty), false)
		return true
	var bid := map.building_id[i]
	if bid < 0:
		return false
	return demolish_building(bid)


func demolish_building(bid: int) -> bool:
	for idx_b in range(buildings.size()):
		var b := buildings[idx_b]
		if int(b["id"]) == bid:
			if int(b.get("owner_culture_id", 0)) != 0:
				post_notice("You cannot demolish a rival culture's building.", "warning")
				return false
			if b["def_id"] == "warehouse":
				var warehouses := 0
				for other in buildings:
					if int(other.get("owner_culture_id", 0)) == 0 and other["def_id"] == "warehouse":
						warehouses += 1
				if warehouses <= 1:
					post_notice("Cannot raze your last Coastal Contor.", "warning")
					return false
			var def: Dictionary = registry.buildings.get(b["def_id"], {})
			gold += float(def.get("gold_cost", 0)) * 0.5
			var rcost: Dictionary = def.get("resource_cost", {})
			for rid in rcost.keys():
				stockpile[rid] = int(stockpile.get(rid, 0)) + int(rcost[rid]) / 2
			_remove_building_at_index(idx_b)
			_recompute_economy_rates()
			terrain_changed.emit()
			return true
	return false


func _remove_building_at_index(idx_b: int) -> Dictionary:
	var b := buildings[idx_b]
	var bid := int(b["id"])
	for dy in range(int(b["fp_h"])):
		for dx in range(int(b["fp_w"])):
			var ti := map.idx(int(b["tile_x"]) + dx, int(b["tile_y"]) + dy)
			map.building_id[ti] = -1
	for u_idx in range(units.size() - 1, -1, -1):
		if int(units[u_idx].get("home_building_id", -1)) == bid:
			var uid := int(units[u_idx]["id"])
			units.remove_at(u_idx)
			unit_removed.emit(uid)
	buildings.remove_at(idx_b)
	building_removed.emit(bid)
	return b


func toggle_building_pause(bid: int) -> bool:
	var b := get_building(bid)
	if b.is_empty() or int(b.get("owner_culture_id", 0)) != 0:
		return false
	b["paused"] = not bool(b.get("paused", false))
	return true


func set_building_rally_point(bid: int, pos: Vector2) -> String:
	var b := get_building(bid)
	if b.is_empty() or int(b.get("owner_culture_id", 0)) != 0:
		return "Building not found."
	var def: Dictionary = registry.buildings.get(b["def_id"], {})
	var trainables: Array = def.get("trainable_units", [])
	if trainables.is_empty():
		return "This structure does not train units."
	var rx := clampf(pos.x, 1.0, float(map.width) - 1.0)
	var ry := clampf(pos.y, 1.0, float(map.height) - 1.0)
	var ti := map.idx(int(rx), int(ry))

	var has_ship := false
	var has_land := false
	var has_air := false
	for pid in trainables:
		var role := str(registry.professions.get(str(pid), {}).get("role", ""))
		if role == "ship": has_ship = true
		elif role == "aircraft": has_air = true
		else: has_land = true

	if not has_air:
		if has_ship and not has_land and not map.is_water_terrain(map.terrain[ti]):
			return "Shipyard meeting point must be on open water."
		if has_land and not has_ship and (not map.is_walkable_land_terrain(map.terrain[ti]) or map.building_id[ti] >= 0):
			return "Meeting point must be on walkable land."

	b["rally_point"] = Vector2(rx, ry)
	b["has_rally"] = true
	floating_text.emit(Vector2(rx, ry), "Meeting point set!", Palette.UI_BRASS_BRIGHT)
	return "ok"


func clear_building_rally_point(bid: int) -> void:
	var b := get_building(bid)
	if not b.is_empty() and int(b.get("owner_culture_id", 0)) == 0:
		b["has_rally"] = false


func queue_unit_training(bid: int, unit_prof_id: String, count: int = 1) -> bool:
	var b := get_building(bid)
	if b.is_empty() or int(b.get("owner_culture_id", 0)) != 0 or not registry.professions.has(unit_prof_id):
		return false
	var pdef: Dictionary = registry.professions[unit_prof_id]
	var q: Array = b["train_queue"]
	var added := 0
	for _k in range(count):
		if q.size() >= 20:
			break
		var cost: Dictionary = pdef.get("train_cost", {})
		var ok := true
		for k in cost.keys():
			if k == "gold":
				if gold < float(cost[k]): ok = false
			else:
				if int(stockpile.get(k, 0)) < int(cost[k]): ok = false
		if not ok:
			if added == 0:
				post_notice("Insufficient gold or provisions to train %s." % str(pdef.get("name", unit_prof_id)), "warning")
			break
		for k in cost.keys():
			if k == "gold": gold -= float(cost[k])
			else: stockpile[k] = maxi(0, int(stockpile.get(k, 0)) - int(cost[k]))
		q.append(unit_prof_id)
		added += 1
	return added > 0


func cancel_training_slot(bid: int, slot_index: int) -> bool:
	var b := get_building(bid)
	if b.is_empty():
		return false
	var q: Array = b["train_queue"]
	if slot_index < 0 or slot_index >= q.size():
		return false
	var pid: String = str(q[slot_index])
	q.remove_at(slot_index)
	if slot_index == 0:
		b["train_timer"] = 0.0
	var pdef: Dictionary = registry.professions.get(pid, {})
	var cost: Dictionary = pdef.get("train_cost", {})
	for k in cost.keys():
		if k == "gold": gold += float(cost[k])
		else: stockpile[k] = int(stockpile.get(k, 0)) + int(cost[k])
	return true


# ---------------------------------------------------------------------------
# UNITS, FORMATIONS, ORDERS, TRANSPORT, TRADE ROUTES & COMBAT
# ---------------------------------------------------------------------------

func spawn_unit(
	prof_id: String,
	pos: Vector2,
	directable: bool,
	faction: String = "player",
	fcol: Color = Palette.ACCENT_HARBOR
) -> Dictionary:
	var pdef: Dictionary = registry.professions.get(prof_id, {
		"id": prof_id, "name": prof_id.capitalize(), "role": "stroller",
		"move_speed": 1.6, "max_hp": 50, "attack_damage": 0, "attack_range": 1.2,
		"attack_cooldown": 1.4, "building_damage_mult": 1.0, "transport_capacity": 0, "carry_capacity": 1,
	})
	var uid := next_unit_id
	next_unit_id += 1
	var role := str(pdef.get("role", "stroller"))
	var is_ship := role == "ship"
	var is_flying := role == "aircraft"
	var u_col := fcol
	if faction == "raider":
		u_col = Palette.ACCENT_MILITARY

	var u: Dictionary = {
		"id": uid,
		"prof_id": prof_id,
		"name": "%s %s" % [FIRST_NAMES[_rng.randi() % FIRST_NAMES.size()], SURNAMES[_rng.randi() % SURNAMES.size()]],
		"title": str(pdef.get("name", prof_id.capitalize())),
		"role": role,
		"faction": faction,
		"faction_color": u_col,
		"is_ship": is_ship,
		"is_flying": is_flying,
		"directable": directable and faction == "player",
		"pos": pos,
		"yaw": _rng.randf_range(0.0, TAU),
		"move_speed": float(pdef.get("move_speed", 2.2)),
		"hp": int(pdef.get("max_hp", 60)),
		"max_hp": int(pdef.get("max_hp", 60)),
		"attack_damage": int(pdef.get("attack_damage", 0)),
		"attack_range": float(pdef.get("attack_range", 1.2)),
		"attack_cooldown": float(pdef.get("attack_cooldown", 1.4)),
		"building_damage_mult": float(pdef.get("building_damage_mult", 1.0)),
		"cooldown_timer": 0.0,
		"transport_capacity": int(pdef.get("transport_capacity", 0)),
		"carry_capacity": int(pdef.get("carry_capacity", 1)),
		"embarked_units": [],
		"ship_cargo": {},          # {} or { "res": String, "amount": int }
		"trade_route": {},         # {} or { "culture_id": int, "export_res": String, "import_res": String, "leg": String }
		"home_building_id": -1,
		"target_pos": pos,
		"path": [],
		"order": { "kind": "idle" },
		"state": "idle",
		"state_timer": _rng.randf_range(0.5, 2.5),
		"carrying": "",
		"carry_amount": 0,
		"auto_fish": prof_id == "fishing_boat" and faction == "player",
		"talk_partner_id": -1,
		"trait": TRAITS[_rng.randi() % TRAITS.size()],
		"thought": "Watching the afternoon tide.",
		"mood": "Content",
		"walk_phase": _rng.randf_range(0.0, TAU),
		"speed_now": 0.0,
	}
	if is_ship:
		var ship_names := ["SS Alder", "Cog Vesper", "Sea Wren", "North Star", "Brine Rose", "Good Venture"]
		u["name"] = ship_names[(uid - 1) % ship_names.size()]
		u["thought"] = "Hull sound, canvas set for the wind."
	elif is_flying:
		var air_names := ["Zephyr I", "Brass Albatross", "Cloud Lark", "Gale Runner", "Sky Lantern"]
		u["name"] = air_names[(uid - 1) % air_names.size()]
		u["thought"] = "Rotors humming above the sea haze."
	elif faction == "raider":
		u["name"] = "Corsair Raider"
		u["thought"] = "Seeking undefended storehouses."
	units.append(u)
	unit_spawned.emit(u)
	return u


func command_units_move(unit_ids: Array[int], target: Vector2, formation_override: int = -1) -> void:
	var form := unit_formation if formation_override < 0 else formation_override
	var land_units: Array[Dictionary] = []
	var ship_units: Array[Dictionary] = []
	var air_units: Array[Dictionary] = []
	for uid in unit_ids:
		var u := get_unit(uid)
		if u.is_empty() or not bool(u["directable"]):
			continue
		if bool(u["is_flying"]):
			air_units.append(u)
		elif bool(u["is_ship"]):
			ship_units.append(u)
		else:
			land_units.append(u)

	_dispatch_formation_group(land_units, target, form, 0.85, false, false)
	_dispatch_formation_group(ship_units, target, form, 2.4, true, false)
	_dispatch_formation_group(air_units, target, form, 1.8, false, true)


func arrange_units_formation(unit_ids: Array[int], formation: int) -> void:
	unit_formation = formation
	var pts: Array[Vector2] = []
	for uid in unit_ids:
		var u := get_unit(uid)
		if not u.is_empty() and bool(u["directable"]):
			pts.append(u["pos"])
	if pts.is_empty():
		return
	var center := Vector2.ZERO
	for p in pts:
		center += p
	center /= float(pts.size())
	command_units_move(unit_ids, center, formation)


func _dispatch_formation_group(group: Array[Dictionary], target: Vector2, form: int, spacing: float, is_ship: bool, is_flying: bool) -> void:
	if group.is_empty():
		return
	var offsets := Formations.compute_offsets(form, group.size(), spacing)
	for i in range(group.size()):
		var u := group[i]
		var dest := Vector2(
			clampf(target.x + offsets[i].x, 1.5, float(map.width) - 1.5),
			clampf(target.y + offsets[i].y, 1.5, float(map.height) - 1.5)
		)
		if is_flying:
			u["path"] = [dest]
			u["order"] = { "kind": "move", "x": dest.x, "y": dest.y }
			u["state"] = "moving"
			u["thought"] = "Gliding across the archipelago."
		elif is_ship:
			var ti := map.idx(int(dest.x), int(dest.y))
			if not map.is_water_terrain(map.terrain[ti]):
				var wt := map.find_water_near(int(dest.x), int(dest.y), 1.0)
				dest = Vector2(float(wt.x) + 0.5, float(wt.y) + 0.5)
			var wpath := find_water_path(u["pos"], dest)
			if not wpath.is_empty():
				u["path"] = wpath
				u["order"] = { "kind": "move", "x": dest.x, "y": dest.y }
				u["state"] = "moving"
				u["auto_fish"] = false
				u["trade_route"] = {}
				u["thought"] = "Sailing to charted bearings."
		else:
			var ti := map.idx(int(dest.x), int(dest.y))
			if not map.is_walkable_land_terrain(map.terrain[ti]):
				var lt := map.find_nearest_walkable_land(int(dest.x), int(dest.y))
				if lt.x >= 0:
					dest = Vector2(float(lt.x) + 0.5, float(lt.y) + 0.5)
			var lpath := find_road_path(u["pos"], dest)
			if not lpath.is_empty():
				u["path"] = lpath
				u["order"] = { "kind": "move", "x": dest.x, "y": dest.y }
				u["state"] = "moving"
				u["thought"] = "Marching in %s formation." % Formations.label(form)


func command_units_gather(unit_ids: Array[int], tile_x: int, tile_y: int) -> bool:
	if not map.in_bounds(tile_x, tile_y):
		return false
	var any := false
	for uid in unit_ids:
		var u := get_unit(uid)
		if u.is_empty() or not bool(u["directable"]) or str(u["prof_id"]) != "villager":
			continue
		var dest := Vector2(float(tile_x) + 0.5, float(tile_y) + 0.5)
		u["path"] = find_road_path(u["pos"], dest)
		u["order"] = {
			"kind": "gather", "tile_x": tile_x, "tile_y": tile_y,
			"timer": 0.0, "returning": false, "res": "", "amount": 0,
		}
		u["state"] = "moving"
		u["thought"] = "Heading out to gather provisions."
		any = true
	return any


func command_ship_fish(unit_ids: Array[int], target: Vector2) -> bool:
	var tx := clampi(int(target.x), 0, map.width - 1)
	var ty := clampi(int(target.y), 0, map.height - 1)
	if not map.is_water_terrain(map.terrain[map.idx(tx, ty)]):
		return false
	var any := false
	for uid in unit_ids:
		var u := get_unit(uid)
		if u.is_empty() or not bool(u["directable"]) or str(u["prof_id"]) != "fishing_boat":
			continue
		var dest := Vector2(float(tx) + 0.5, float(ty) + 0.5)
		u["path"] = find_water_path(u["pos"], dest)
		u["order"] = { "kind": "fish", "x": dest.x, "y": dest.y, "timer": 0.0, "returning": false, "caught": 0 }
		u["auto_fish"] = false
		u["state"] = "moving"
		u["thought"] = "Sailing to cast nets."
		any = true
	return any


func command_units_board(unit_ids: Array[int], ship_id: int) -> String:
	var ship := get_unit(ship_id)
	if ship.is_empty() or str(ship["faction"]) != "player" or int(ship.get("transport_capacity", 0)) <= 0:
		return "Target vessel is not a friendly Troop Transport."
	var cap := int(ship["transport_capacity"])
	if (ship["embarked_units"] as Array).size() >= cap:
		return "Troop Transport is full (%d/%d)." % [cap, cap]
	var shore := map.find_nearest_walkable_land(int(ship["pos"].x), int(ship["pos"].y))
	if shore.x < 0:
		return "Bring the Troop Transport closer to shore."
	var any := false
	for uid in unit_ids:
		var u := get_unit(uid)
		if u.is_empty() or not bool(u["directable"]) or bool(u["is_ship"]) or bool(u["is_flying"]):
			continue
		u["path"] = find_road_path(u["pos"], Vector2(float(shore.x) + 0.5, float(shore.y) + 0.5))
		u["order"] = { "kind": "board", "ship_id": ship_id }
		u["state"] = "moving"
		u["thought"] = "Boarding %s." % str(ship["name"])
		any = true
	return "ok" if any else "Select land units to board."


func command_ship_disembark(ship_id: int, land_tile: Vector2i) -> String:
	var ship := get_unit(ship_id)
	if ship.is_empty() or str(ship["faction"]) != "player" or int(ship.get("transport_capacity", 0)) <= 0:
		return "Troop Transport not found."
	if (ship["embarked_units"] as Array).is_empty():
		return "No troops embarked on this vessel."
	if not map.in_bounds(land_tile.x, land_tile.y) or not map.is_walkable_land_terrain(map.terrain[map.idx(land_tile.x, land_tile.y)]):
		return "Select a walkable shoreline tile to disembark."
	var wt := map.find_water_near(land_tile.x, land_tile.y, 1.0)
	var beach := land_tile
	if Vector2(wt).distance_to(Vector2(land_tile)) > 2.2:
		var near_land := map.find_nearest_walkable_land(wt.x, wt.y)
		if near_land.x >= 0:
			beach = near_land
	var wpath := find_water_path(ship["pos"], Vector2(float(wt.x) + 0.5, float(wt.y) + 0.5))
	if wpath.is_empty():
		return "Troop Transport cannot reach that shoreline."
	ship["path"] = wpath
	ship["order"] = { "kind": "disembark", "land_x": beach.x, "land_y": beach.y }
	ship["state"] = "moving"
	ship["thought"] = "Making for landing beach."
	return "ok"


func command_units_attack_unit(unit_ids: Array[int], target_uid: int) -> bool:
	var target := get_unit(target_uid)
	if target.is_empty():
		return false
	var war := hostile_culture_ids()
	if not factions_hostile("player", str(target["faction"]), war):
		return false
	var any := false
	for uid in unit_ids:
		var u := get_unit(uid)
		if u.is_empty() or not bool(u["directable"]) or int(u.get("attack_damage", 0)) <= 0:
			continue
		u["order"] = { "kind": "attack_unit", "target_uid": target_uid }
		u["path"] = []
		u["thought"] = "Engaging enemy!"
		any = true
	return any


func command_units_attack_building(unit_ids: Array[int], target_bid: int) -> String:
	var target := get_building(target_bid)
	if target.is_empty():
		return "That building no longer stands."
	if not is_building_hostile_to_player(target):
		return "You are not at war with that culture."
	var any := false
	for uid in unit_ids:
		var u := get_unit(uid)
		if u.is_empty() or not bool(u["directable"]) or int(u.get("attack_damage", 0)) <= 0:
			continue
		u["order"] = { "kind": "attack_building", "building_id": target_bid }
		u["path"] = []
		u["thought"] = "Besieging %s!" % str(target["name"])
		any = true
	return "ok" if any else "Selected units cannot besiege buildings."


# --- Trade Ship Cargo & Automated Trade Routes ---

func trade_ship_load_cargo(ship_id: int, res_id: String, amount: int) -> String:
	var ship := get_unit(ship_id)
	if ship.is_empty() or str(ship["prof_id"]) != "trade_ship":
		return "Select a Trade Cog."
	var cap := int(ship.get("carry_capacity", 15))
	var take := mini(amount, mini(cap, int(stockpile.get(res_id, 0))))
	if take <= 0:
		return "No %s available to load." % registry.get_resource_name(res_id)
	# Unload existing different cargo first
	var cur: Dictionary = ship.get("ship_cargo", {})
	if not cur.is_empty() and str(cur.get("res", "")) != res_id:
		trade_ship_unload_cargo(ship_id)
		cur = {}
	var prev_amt := int(cur.get("amount", 0))
	take = mini(take, cap - prev_amt)
	if take <= 0:
		return "Hold is full (%d/%d)." % [prev_amt, cap]
	stockpile[res_id] = int(stockpile.get(res_id, 0)) - take
	ship["ship_cargo"] = { "res": res_id, "amount": prev_amt + take }
	ship["carrying"] = res_id
	ship["carry_amount"] = prev_amt + take
	floating_text.emit(ship["pos"], "Loaded %d %s" % [take, registry.get_resource_name(res_id)], Palette.UI_INFO)
	return "ok"


func trade_ship_unload_cargo(ship_id: int) -> String:
	var ship := get_unit(ship_id)
	if ship.is_empty():
		return "Ship not found."
	var cur: Dictionary = ship.get("ship_cargo", {})
	if cur.is_empty() or int(cur.get("amount", 0)) <= 0:
		return "Cargo hold is empty."
	var rid := str(cur["res"])
	var amt := int(cur["amount"])
	stockpile[rid] = int(stockpile.get(rid, 0)) + amt
	ship["ship_cargo"] = {}
	ship["carrying"] = ""
	ship["carry_amount"] = 0
	floating_text.emit(ship["pos"], "Unloaded %d %s" % [amt, registry.get_resource_name(rid)], Palette.UI_GOOD)
	return "ok"


func trade_ship_set_route(ship_id: int, cid: int) -> String:
	var ship := get_unit(ship_id)
	if ship.is_empty() or str(ship["prof_id"]) != "trade_ship":
		return "Select a Trade Cog."
	if cid <= 0:
		ship["trade_route"] = {}
		ship["order"] = { "kind": "idle" }
		ship["thought"] = "Trade route halted."
		return "ok"
	var c := get_culture(cid)
	if c.is_empty() or not bool(c["discovered"]) or bool(c["defeated"]):
		return "Culture not yet discovered."
	if not DiplomacyData.can_trade(int(c["relation"])):
		return "Sign a Trade Pact or Alliance with %s first." % str(c["name"])
	ship["trade_route"] = {
		"culture_id": cid,
		"export_res": str(c["desired_import"]),
		"import_res": str(c["specialty_export"]),
		"leg": "to_home",
	}
	ship["order"] = { "kind": "trade_route" }
	ship["thought"] = "Running automated trade route with %s." % str(c["name"])
	post_notice("%s assigned to trade route with %s." % [str(ship["name"]), str(c["name"])], "good")
	return "ok"


func spawn_raider_skirmish() -> void:
	var hx := map.starter_hub_tile.x
	var hy := map.starter_hub_tile.y
	var home_island := map.island_id[map.idx(hx, hy)]
	var best_pos := Vector2i(-1, -1)
	var best_d2 := 0.0
	for y in range(2, map.height - 2):
		for x in range(2, map.width - 2):
			var ti := map.idx(x, y)
			if map.island_id[ti] == home_island and map.terrain[ti] == WorldMap.Terrain.GRASS and map.building_id[ti] < 0:
				var d2 := float((x - hx) * (x - hx) + (y - hy) * (y - hy))
				if d2 > 144.0 and d2 > best_d2:
					best_d2 = d2
					best_pos = Vector2i(x, y)
	if best_pos.x < 0:
		return
	var goal := map.find_nearest_walkable_land(hx, maxi(2, hy - 2))
	if goal.x < 0:
		goal = Vector2i(hx, hy)
	for k in range(2):
		var start_p := Vector2(float(best_pos.x) + 0.3 + float(k) * 0.4, float(best_pos.y) + 0.5)
		var r := spawn_unit("raider", start_p, false, "raider", Palette.ACCENT_MILITARY)
		r["path"] = find_road_path(start_p, Vector2(float(goal.x) + 0.5, float(goal.y) + 0.5))
		r["order"] = { "kind": "move", "x": float(goal.x) + 0.5, "y": float(goal.y) + 0.5 }
	post_notice("Corsair Raiders sighted on %s shore!" % map.islands[0]["name"], "bad")


# ---------------------------------------------------------------------------
# LOOKUPS & TRENDS
# ---------------------------------------------------------------------------

func get_building(bid: int) -> Dictionary:
	for b in buildings:
		if int(b["id"]) == bid:
			return b
	return {}


func get_unit(uid: int) -> Dictionary:
	for u in units:
		if int(u["id"]) == uid:
			return u
	return {}


func get_trend(res_id: String) -> int:
	var hist: Array = _res_history.get(res_id, [])
	if hist.size() < 2:
		return 0
	var diff := int(hist[hist.size() - 1]) - int(hist[0])
	if diff > 0: return 1
	if diff < 0: return -1
	return 0


# ---------------------------------------------------------------------------
# MAIN SIMULATION TICK
# ---------------------------------------------------------------------------

func tick(raw_dt: float) -> void:
	if paused:
		return
	var dt := minf(raw_dt, 0.1) * speed_mult
	sim_time += dt

	combat_heat = maxf(0.0, combat_heat - dt)
	_defeat_notice_cooldown = maxf(0.0, _defeat_notice_cooldown - dt)

	# Gentle wind drift
	wind_angle_rad = 0.65 + sin(sim_time * 0.03) * 0.45
	wind_dir = Vector2(cos(wind_angle_rad), sin(wind_angle_rad)).normalized()
	wind_knots = 11.0 + sin(sim_time * 0.05) * 4.0

	if auto_day_cycle:
		day_cycle_phase = fmod(day_cycle_phase + dt * 0.008, 1.0)
		if day_cycle_phase < 0.22: day_key = DayKey.MORNING
		elif day_cycle_phase < 0.62: day_key = DayKey.AFTERNOON
		elif day_cycle_phase < 0.80: day_key = DayKey.DUSK
		else: day_key = DayKey.NIGHT

	# 1. Buildings: Construction rise, training queues, production, Watchtower defense
	var war_ids := hostile_culture_ids()
	for b in buildings:
		if float(b["build_progress"]) < 1.0:
			b["build_progress"] = minf(1.0, float(b["build_progress"]) + dt * 0.85)
			continue
		if int(b.get("owner_culture_id", 0)) == 0:
			_tick_training(b, dt)
			if not bool(b["paused"]):
				_tick_production(b, dt)
		_tick_watchtower(b, dt, war_ids)

	# 2. Research progress with Royal Academy bonus
	if not active_research.is_empty():
		var bonus := get_research_speed_bonus()
		active_research["progress"] = float(active_research["progress"]) + dt * (1.0 + bonus)
		if float(active_research["progress"]) >= float(active_research["total"]):
			var tid := str(active_research["tech_id"])
			active_research.clear()
			if not researched_techs.has(tid):
				researched_techs.append(tid)
			var tname := str(registry.techs.get(tid, {}).get("name", tid))
			post_notice("Research complete: %s!" % tname, "good")

	# 3. Passive building repair when undisturbed for 18s (Design Bible / Rust parity)
	_repair_accum += dt
	if _repair_accum >= 1.0:
		var rstep := _repair_accum
		_repair_accum = 0.0
		for b in buildings:
			var hp := int(b["hp"])
			var mhp := int(b["max_hp"])
			if hp < mhp and hp > 0 and (sim_time - float(b.get("last_damage_time", -999.0))) >= 18.0:
				var cid := int(b.get("owner_culture_id", 0))
				var skip := false
				if cid > 0:
					var cult := get_culture(cid)
					if bool(cult.get("capitulated", false)):
						skip = true
				if not skip:
					b["hp"] = mini(mhp, hp + int(ceil(6.0 * rstep)))

	# 4. Periodic economy + housing + trends (1 Hz)
	_econ_accum += dt
	if _econ_accum >= 1.0:
		var step := _econ_accum
		_econ_accum = 0.0
		_tick_economy_and_housing(step)
		_tick_tree_regrowth(step)

	_history_accum += dt
	if _history_accum >= 3.0:
		_history_accum = 0.0
		for rid in registry.resource_order:
			var arr: Array = _res_history.get(rid, [])
			arr.append(int(stockpile.get(rid, 0)))
			if arr.size() > 10:
				arr.pop_front()
			_res_history[rid] = arr

	# 5. Skirmish mode Corsair Raider waves
	if not peaceful_mode:
		_raider_wave_timer -= dt
		if _raider_wave_timer <= 0.0:
			_raider_wave_timer = 140.0
			spawn_raider_skirmish()

	# 6. Autonomous AI Cultures
	_step_ai_cultures(dt)

	# 7. Units, combat, transport, trade routes, carriers, conversing strollers
	_tick_all_units_and_combat(dt, war_ids)

	# 8. Keep town streets gently populated with strolling townsfolk
	_npc_spawn_accum += dt
	if _npc_spawn_accum >= 4.0:
		_npc_spawn_accum = 0.0
		var strollers := 0
		for u in units:
			if str(u["role"]) == "stroller":
				strollers += 1
		var desired := clampi(population / 14, 4, 22)
		if strollers < desired:
			var road_tiles := _collect_road_tiles()
			if road_tiles.size() > 0:
				var rt: Vector2i = road_tiles[_rng.randi() % road_tiles.size()]
				var st := spawn_unit("townsfolk", Vector2(float(rt.x) + 0.5, float(rt.y) + 0.5), false)
				st["role"] = "stroller"
				st["move_speed"] = _rng.randf_range(1.1, 1.5)


func _tick_tree_regrowth(dt: float) -> void:
	if map.tree_regrow_timers.is_empty():
		return
	var done: Array = []
	for ti in map.tree_regrow_timers.keys():
		map.tree_regrow_timers[ti] = float(map.tree_regrow_timers[ti]) - dt
		if float(map.tree_regrow_timers[ti]) <= 0.0:
			done.append(ti)
	for ti in done:
		map.tree_regrow_timers.erase(ti)
		if map.building_id[ti] < 0 and map.has_road[ti] == 0:
			map.terrain[ti] = WorldMap.Terrain.FOREST
			map.tree_felled[ti] = 0
			terrain_changed.emit()


func _tick_watchtower(b: Dictionary, dt: float, war_ids: Dictionary) -> void:
	if bool(b["paused"]):
		return
	var def: Dictionary = registry.buildings.get(b["def_id"], {})
	if str(def.get("behavior_id", "")) != "watchtower_defense":
		return
	b["behavior_cooldown"] = maxf(0.0, float(b.get("behavior_cooldown", 0.0)) - dt)
	if float(b["behavior_cooldown"]) > 0.0:
		return
	var my_fac := building_faction(b)
	var bc: Vector2 = b["center"]
	var best_u: Dictionary = {}
	var best_d2 := 7.5 * 7.5
	for u in units:
		if int(u["hp"]) <= 0:
			continue
		if not factions_hostile(my_fac, str(u["faction"]), war_ids):
			continue
		var d2 := Vector2(u["pos"]).distance_squared_to(bc)
		if d2 <= best_d2:
			best_d2 = d2
			best_u = u
	if not best_u.is_empty():
		b["behavior_cooldown"] = 1.4
		best_u["hp"] = int(best_u["hp"]) - 16
		projectile_fired.emit(bc, best_u["pos"], Palette.UI_BRASS_BRIGHT)
		combat_heat = 10.0
		if int(best_u["hp"]) <= 0:
			var t_fac := str(best_u["faction"])
			if t_fac == "raider":
				floating_text.emit(best_u["pos"], "Raider felled!", Palette.UI_WARN)
			elif t_fac.begins_with("culture:"):
				floating_text.emit(best_u["pos"], "Defender felled!", Palette.UI_WARN)
			else:
				floating_text.emit(best_u["pos"], "%s has fallen" % str(best_u["name"]), Palette.UI_BAD)


func _tick_training(b: Dictionary, dt: float) -> void:
	var q: Array = b["train_queue"]
	if q.is_empty():
		return
	var pid: String = str(q[0])
	var pdef: Dictionary = registry.professions.get(pid, {})
	var req_time := float(pdef.get("train_time", 6.0))
	b["train_timer"] = float(b["train_timer"]) + dt
	if float(b["train_timer"]) >= req_time:
		b["train_timer"] = 0.0
		q.pop_front()
		var role := str(pdef.get("role", ""))
		var spawn_pos: Vector2 = b["center"]
		if role == "ship":
			spawn_pos = _find_nearest_water_pos(spawn_pos)
		elif role != "aircraft":
			spawn_pos = spawn_pos + Vector2(0.0, float(b["fp_h"]) * 0.5 + 0.7)
		var u := spawn_unit(pid, spawn_pos, true)
		var rally: Vector2 = b.get("rally_point", spawn_pos)
		if bool(b.get("has_rally", false)) or rally.distance_to(spawn_pos) > 1.2:
			# Offset slightly by existing unit count near rally so trained units fan out neatly
			var near_cnt := 0
			for other in units:
				if int(other["id"]) != int(u["id"]) and Vector2(other["pos"]).distance_to(rally) < 2.5:
					near_cnt += 1
			var ring_a := float(near_cnt) * 1.15
			var ring_r := 0.0 if near_cnt == 0 else (0.75 + float(near_cnt / 6) * 0.65)
			var dest := rally + Vector2(cos(ring_a), sin(ring_a)) * ring_r
			command_units_move([int(u["id"])], dest)
		floating_text.emit(spawn_pos, "%s ready!" % str(pdef.get("name", pid)), Palette.UI_INFO)
		post_notice("%s ready at %s." % [str(pdef.get("name", pid)), str(b["name"])], "good")


func _tick_production(b: Dictionary, dt: float) -> void:
	var def: Dictionary = registry.buildings.get(b["def_id"], {})
	var outputs: Dictionary = def.get("outputs", {})
	if outputs.is_empty():
		return
	var inputs: Dictionary = def.get("inputs", {})
	var cycle := maxf(2.0, float(def.get("cycle_seconds", 6.0)))
	var speed_bonus := _get_building_tech_speed_mult(str(b["def_id"]))
	if b["def_id"] in ["toolmaker", "ore_smelter", "charcoal_burner", "brickworks"]:
		for other in buildings:
			if int(other.get("owner_culture_id", 0)) == 0 and other["def_id"] == "metal_forge" and Vector2(other["center"]).distance_to(b["center"]) <= 8.5:
				speed_bonus += 0.2
				break

	b["prod_timer"] = float(b["prod_timer"]) + dt * speed_bonus
	if float(b["prod_timer"]) < cycle:
		return

	for in_id in inputs.keys():
		if int(stockpile.get(in_id, 0)) < int(inputs[in_id]):
			return
	b["prod_timer"] = 0.0
	for in_id in inputs.keys():
		stockpile[in_id] = maxi(0, int(stockpile.get(in_id, 0)) - int(inputs[in_id]))

	var buf: Dictionary = b["output_buffer"]
	for out_id in outputs.keys():
		var amt := int(outputs[out_id])
		var cur_buf := int(buf.get(out_id, 0))
		if cur_buf < 6:
			buf[out_id] = cur_buf + amt
		else:
			stockpile[out_id] = int(stockpile.get(out_id, 0)) + amt


func _tick_economy_and_housing(dt: float) -> void:
	var total_pop := 0
	var max_tier := 1
	var upkeep_pm := 0.0
	var tax_pm := 0.0
	var stall_pm := 0.0
	var tax_mult := _get_tax_bonus_mult()

	for b in buildings:
		if int(b.get("owner_culture_id", 0)) != 0 or float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		if not bool(b["paused"]):
			upkeep_pm += float(def.get("upkeep_per_min", 0.0))

		b["road_connected"] = _is_adjacent_to_road(b)
		if not bool(b["is_housing"]):
			continue

		var tid: String = str(b["tier_id"])
		var tdef: Dictionary = registry.tiers.get(tid, {})
		max_tier = maxi(max_tier, int(tdef.get("order", 1)))
		var max_res := int(tdef.get("max_residents_per_house", 8))
		var h_center: Vector2 = b["center"]

		var service_needs: Array = tdef.get("service_needs", [])
		var all_services := true
		var needs_met: Dictionary = {}
		for sn in service_needs:
			var stag := str(sn.get("service_tag", ""))
			var has_srv := _has_service_in_range(h_center, stag)
			needs_met["srv_" + stag] = has_srv
			if not has_srv and bool(sn.get("required_for_upgrade", true)):
				all_services = false

		var res_needs: Array = tdef.get("needs", [])
		var met_count := 0
		var total_needs := res_needs.size() + service_needs.size()
		var all_goods := true
		for rn in res_needs:
			var tag := str(rn.get("resource_or_tag", ""))
			var rate_pm := float(rn.get("rate_per_10_pop_per_min", 1.5))
			var price := float(rn.get("stall_price_gold", 6))
			var candidates := registry.get_resources_for_tag(tag)
			var supplied := false
			for cand in candidates:
				if int(stockpile.get(cand, 0)) > 0 and _has_stall_selling_in_range(h_center, cand):
					supplied = true
					var consume_prob := (rate_pm / 60.0) * (float(b["residents"]) / 10.0) * dt
					if _rng.randf() < consume_prob:
						stockpile[cand] = maxi(0, int(stockpile.get(cand, 0)) - 1)
						gold += price * 0.25
					stall_pm += rate_pm * (float(b["residents"]) / 10.0) * price * 0.14
					break
			needs_met[tag] = supplied
			if supplied:
				met_count += 1
			elif bool(rn.get("required_for_upgrade", true)):
				all_goods = false

		for sn in service_needs:
			if needs_met.get("srv_" + str(sn.get("service_tag", "")), false):
				met_count += 1

		var sat := float(met_count) / float(maxi(1, total_needs))
		b["satisfaction"] = sat
		b["needs_met"] = needs_met

		if sat >= 0.45 and int(b["residents"]) < max_res and _rng.randf() < 0.25 * dt:
			b["residents"] = int(b["residents"]) + 1
		elif sat < 0.20 and int(b["residents"]) > 2 and _rng.randf() < 0.12 * dt:
			b["residents"] = int(b["residents"]) - 1

		var res_now := int(b["residents"])
		total_pop += res_now
		var base_tax := float(tdef.get("base_tax_per_pop_per_min", 2.0))
		tax_pm += float(res_now) * base_tax * (0.4 + 0.6 * sat) * tax_mult

		var next_tid := str(tdef.get("next_tier_id", ""))
		if not next_tid.is_empty() and registry.tiers.has(next_tid):
			var min_pop := int(tdef.get("min_island_pop_for_upgrade", 20))
			if all_services and all_goods and res_now >= max_res - 1 and population >= min_pop:
				b["upgrade_timer"] = float(b["upgrade_timer"]) + dt
				if float(b["upgrade_timer"]) >= 12.0 and _can_afford_dict(tdef.get("upgrade_cost", {})):
					_pay_dict(tdef.get("upgrade_cost", {}))
					b["tier_id"] = next_tid
					b["upgrade_timer"] = 0.0
					b["build_progress"] = 1.0
					building_upgraded.emit(b)
					post_notice("A house has risen to %s!" % registry.get_tier_display_name(next_tid), "good")
			else:
				b["upgrade_timer"] = maxf(0.0, float(b["upgrade_timer"]) - dt * 0.5)

	population = total_pop
	highest_tier_order = max_tier
	last_tax_per_min = tax_pm
	last_stall_per_min = stall_pm
	last_upkeep_per_min = upkeep_pm
	net_gold_per_min = tax_pm + stall_pm - upkeep_pm
	gold += (tax_pm - upkeep_pm) * (dt / 60.0)


func _recompute_economy_rates() -> void:
	var pop := 0
	var max_t := 1
	var upkeep := 0.0
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) != 0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		if not bool(b["paused"]):
			upkeep += float(def.get("upkeep_per_min", 0.0))
		if bool(b["is_housing"]):
			pop += int(b["residents"])
			max_t = maxi(max_t, registry.get_tier_order(str(b["tier_id"])))
	population = pop
	highest_tier_order = max_t
	last_upkeep_per_min = upkeep


func _can_afford_dict(d: Dictionary) -> bool:
	for k in d.keys():
		if int(stockpile.get(k, 0)) < int(d[k]):
			return false
	return true


func _pay_dict(d: Dictionary) -> void:
	for k in d.keys():
		stockpile[k] = maxi(0, int(stockpile.get(k, 0)) - int(d[k]))


func _has_service_in_range(pos: Vector2, service_tag: String) -> bool:
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) != 0 or bool(b["paused"]) or float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		if (def.get("service_tags", []) as Array).has(service_tag):
			if Vector2(b["center"]).distance_to(pos) <= float(def.get("influence_radius", 12.0)):
				return true
	return false


func _has_stall_selling_in_range(pos: Vector2, res_id: String) -> bool:
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) != 0 or bool(b["paused"]) or float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		if (def.get("sells_resources", []) as Array).has(res_id):
			if Vector2(b["center"]).distance_to(pos) <= float(def.get("influence_radius", 10.0)):
				return true
	return false


func _is_adjacent_to_road(b: Dictionary) -> bool:
	var bx: int = int(b["tile_x"])
	var by: int = int(b["tile_y"])
	var bw: int = int(b["fp_w"])
	var bh: int = int(b["fp_h"])
	for dy in range(-1, bh + 1):
		for dx in range(-1, bw + 1):
			if dx >= 0 and dx < bw and dy >= 0 and dy < bh:
				continue
			if map.in_bounds(bx + dx, by + dy) and map.has_road[map.idx(bx + dx, by + dy)] == 1:
				return true
	return false


# ---------------------------------------------------------------------------
# UNIT EXECUTION, COMBAT, SIEGES, TRANSPORT & CONVERSING TOWNSFOLK
# ---------------------------------------------------------------------------

func _tick_all_units_and_combat(dt: float, war_ids: Dictionary) -> void:
	var building_hits: Array[Dictionary] = [] # { bid, dmg, attacker }
	var newly_disembarked: Array[Dictionary] = []

	for u in units:
		if int(u["hp"]) <= 0:
			continue
		u["cooldown_timer"] = maxf(0.0, float(u.get("cooldown_timer", 0.0)) - dt)
		var fac := str(u["faction"])
		var pos: Vector2 = u["pos"]

		# Fog reveal for player ships, scouts & aircraft
		if fac == "player" and (bool(u["is_ship"]) or bool(u["is_flying"]) or str(u["role"]) == "scout"):
			var r := 13.0 if bool(u["is_flying"]) else 10.5
			map.reveal_radius(pos.x, pos.y, r)
			_check_secret_discovery(pos)

		var order: Dictionary = u.get("order", { "kind": "idle" })
		var okind := str(order.get("kind", "idle"))

		match okind:
			"move":
				var dest := Vector2(float(order.get("x", pos.x)), float(order.get("y", pos.y)))
				if _move_unit_along_path(u, dt, dest):
					u["order"] = { "kind": "idle" }
					u["state"] = "idle"
			"gather":
				_tick_order_gather(u, order, dt)
			"fish":
				_tick_order_fish(u, order, dt)
			"board":
				_tick_order_board(u, order, dt)
			"disembark":
				_tick_order_disembark(u, order, dt, newly_disembarked)
			"trade_route":
				_tick_order_trade_route(u, dt)
			"attack_unit":
				_tick_order_attack_unit(u, order, dt, war_ids)
			"attack_building":
				_tick_order_attack_building(u, order, dt, war_ids, building_hits)
			_:
				_tick_order_idle(u, dt, war_ids)

	# Apply siege hits to buildings
	_apply_building_hits(building_hits)

	# Spawn disembarked troops
	for p in newly_disembarked:
		units.append(p)
		unit_spawned.emit(p)

	# Remove dead or embarked units
	for i in range(units.size() - 1, -1, -1):
		if int(units[i]["hp"]) <= 0:
			var dead_id := int(units[i]["id"])
			units.remove_at(i)
			unit_removed.emit(dead_id)

	_separate_overlapping_idle_units(dt)


func _move_unit_along_path(u: Dictionary, dt: float, fallback: Vector2) -> bool:
	var pos: Vector2 = u["pos"]
	var path: Array = u["path"]
	var is_ship := bool(u["is_ship"])
	var is_flying := bool(u["is_flying"])
	var has_path := path.size() > 0
	var target: Vector2 = path[0] if has_path else fallback
	var to_pt := target - pos
	var dist := to_pt.length()

	var speed := float(u["move_speed"])
	if str(u["role"]) == "carrier":
		speed *= _get_carrier_speed_mult()

	if is_flying:
		pass
	elif is_ship:
		if dist > 0.01:
			var heading := atan2(to_pt.y, to_pt.x)
			var align := cos(heading - wind_angle_rad)
			speed *= clampf(1.0 + align * 0.36 * (wind_knots / 12.0), 0.62, 1.42)
	else:
		var ti := map.idx(clampi(int(pos.x), 0, map.width - 1), clampi(int(pos.y), 0, map.height - 1))
		if map.has_road[ti] == 1:
			speed *= 1.32 if map.road_paved[ti] == 1 else 1.12
		elif map.terrain[ti] == WorldMap.Terrain.FOREST:
			speed *= 0.72
		elif map.terrain[ti] == WorldMap.Terrain.SAND:
			speed *= 0.86

	var step_d := speed * dt
	if dist <= step_d + 0.08:
		if _spot_valid(target, is_ship, is_flying):
			u["pos"] = target
			u["speed_now"] = speed
		if has_path:
			path.pop_front()
			return path.is_empty() and target.distance_to(fallback) < 0.6
		return true

	var step_dir := to_pt / dist
	var next_p := pos + step_dir * step_d
	if _spot_valid(next_p, is_ship, is_flying):
		u["pos"] = next_p
		u["yaw"] = lerp_angle(float(u["yaw"]), atan2(step_dir.x, step_dir.y), clampf(dt * 8.0, 0.0, 1.0))
		u["walk_phase"] = float(u["walk_phase"]) + dt * speed * 4.6
		u["speed_now"] = speed
		return false
	else:
		path.clear()
		u["speed_now"] = 0.0
		return true


func _spot_valid(p: Vector2, is_ship: bool, is_flying: bool) -> bool:
	var tx := int(p.x)
	var ty := int(p.y)
	if not map.in_bounds(tx, ty):
		return false
	if is_flying:
		return true
	var t := map.terrain[map.idx(tx, ty)]
	return map.is_water_terrain(t) if is_ship else map.is_walkable_land_terrain(t)


func _tick_order_idle(u: Dictionary, dt: float, war_ids: Dictionary) -> void:
	var fac := str(u["faction"])
	var role := str(u["role"])
	var pos: Vector2 = u["pos"]
	var is_combat := int(u.get("attack_damage", 0)) >= 8 or fac == "raider"
	var on_foot := not bool(u["is_ship"]) and not bool(u["is_flying"])

	# Auto-acquire hostile units within aggro range
	if is_combat:
		var best_enemy: Dictionary = {}
		var best_d2 := 7.0 * 7.0
		for other in units:
			if int(other["hp"]) <= 0:
				continue
			if not factions_hostile(fac, str(other["faction"]), war_ids):
				continue
			var d2 := Vector2(other["pos"]).distance_squared_to(pos)
			if d2 <= best_d2:
				best_d2 = d2
				best_enemy = other
		if not best_enemy.is_empty():
			u["order"] = { "kind": "attack_unit", "target_uid": int(best_enemy["id"]) }
			return

	# Raiders & wartime garrisons seek hostile buildings; idle player soldiers answer enemy watchtowers
	if is_combat and on_foot:
		var seek_r := 0.0
		var towers_only := fac == "player"
		var restrict_island := -1
		if fac == "raider" and not peaceful_mode:
			seek_r = 14.0
		elif fac.begins_with("culture:"):
			var cid := int(fac.substr(8))
			if war_ids.has(cid):
				seek_r = 18.0
				restrict_island = int(get_culture(cid).get("island_id", -1))
		elif fac == "player" and not war_ids.is_empty():
			seek_r = 8.5
		if seek_r > 0.0:
			var best_bid := -1
			var best_bd := seek_r
			for b in buildings:
				if not factions_hostile(fac, building_faction(b), war_ids):
					continue
				if restrict_island >= 0 and int(b.get("island_id", -1)) != restrict_island:
					continue
				if towers_only and str(registry.buildings.get(b["def_id"], {}).get("behavior_id", "")) != "watchtower_defense":
					continue
				var d := _dist_to_building(pos, b)
				if d <= best_bd:
					best_bd = d
					best_bid = int(b["id"])
			if best_bid >= 0:
				u["order"] = { "kind": "attack_building", "building_id": best_bid }
				u["path"] = []
				return

	# Culture garrison troops return to their Contor if drifted far
	if on_foot and fac.begins_with("culture:"):
		var c := get_culture(int(fac.substr(8)))
		if not c.is_empty():
			var ht: Vector2i = c["hub_tile"]
			if pos.distance_to(Vector2(ht.x + 0.5, ht.y + 0.5)) > 7.5:
				var spot := map.find_nearest_walkable_land(ht.x, ht.y)
				if spot.x >= 0:
					u["path"] = find_road_path(pos, Vector2(spot.x + 0.5, spot.y + 0.5))
					u["order"] = { "kind": "move", "x": spot.x + 0.5, "y": spot.y + 0.5 }
					return

	# Autonomous civilian roles (carriers, workshop workers, conversing strollers, ships)
	if (u["path"] as Array).size() > 0:
		var last_p: Vector2 = u["path"][(u["path"] as Array).size() - 1]
		_move_unit_along_path(u, dt, last_p)
		return

	u["speed_now"] = 0.0
	u["state_timer"] = float(u["state_timer"]) - dt
	if float(u["state_timer"]) > 0.0:
		# If conversing, keep facing partner gently
		if str(u["state"]) == "conversing":
			var partner := get_unit(int(u.get("talk_partner_id", -1)))
			if not partner.is_empty():
				var dv: Vector2 = Vector2(partner["pos"]) - pos
				if dv.length() > 0.05:
					u["yaw"] = lerp_angle(float(u["yaw"]), atan2(dv.x, dv.y), clampf(dt * 6.0, 0.0, 1.0))
		return

	if role == "carrier":
		_ai_market_carrier(u)
	elif role == "harvester" or role == "crafter":
		_ai_workshop_worker(u)
	elif role == "stroller":
		_ai_townsfolk_stroller(u)
	elif role == "ship":
		_ai_ship(u)
	else:
		u["state"] = "idle"
		u["state_timer"] = 2.0


func _tick_order_gather(u: Dictionary, order: Dictionary, dt: float) -> void:
	var tx := int(order["tile_x"])
	var ty := int(order["tile_y"])
	var pos: Vector2 = u["pos"]
	if not bool(order["returning"]):
		var goal := Vector2(float(tx) + 0.5, float(ty) + 0.5)
		if pos.distance_to(goal) <= 0.85 or _move_unit_along_path(u, dt, goal):
			u["speed_now"] = 0.0
			u["state"] = "working"
			order["timer"] = float(order["timer"]) + dt
			if float(order["timer"]) >= 2.2:
				var ti := map.idx(tx, ty)
				var t := map.terrain[ti]
				var res := ""
				if t == WorldMap.Terrain.FOREST: res = "wood"
				elif t == WorldMap.Terrain.STONE_DEPOSIT: res = "stone"
				elif t == WorldMap.Terrain.IRON_DEPOSIT: res = "iron_ore"
				elif t == WorldMap.Terrain.SALT_DEPOSIT: res = "brine"
				elif map.is_coastal_land(tx, ty): res = "fish"
				if res.is_empty():
					u["order"] = { "kind": "idle" }
					u["state"] = "idle"
					return
				if t == WorldMap.Terrain.FOREST and map.tree_felled[ti] == 0:
					map.tree_felled[ti] = 1
					map.tree_regrow_timers[ti] = 45.0
					terrain_changed.emit()
				var hub := _find_nearest_player_hub(pos)
				if not hub.is_empty():
					u["path"] = find_road_path(pos, hub["center"])
				order["returning"] = true
				order["timer"] = 0.0
				order["res"] = res
				order["amount"] = 3
				u["carrying"] = res
				u["carry_amount"] = 3
				u["state"] = "returning"
				u["thought"] = "Hauling %s to storehouse." % registry.get_resource_name(res)
	else:
		var hub := _find_nearest_player_hub(pos)
		var dest: Vector2 = hub["center"] if not hub.is_empty() else pos
		if pos.distance_to(dest) <= 1.8 or _move_unit_along_path(u, dt, dest):
			var rid := str(order["res"])
			var amt := int(order["amount"])
			if not rid.is_empty() and amt > 0:
				stockpile[rid] = int(stockpile.get(rid, 0)) + amt
				floating_text.emit(pos, "+%d %s" % [amt, registry.get_resource_name(rid)], Palette.UI_GOOD)
			u["carrying"] = ""
			u["carry_amount"] = 0
			order["returning"] = false
			order["res"] = ""
			order["amount"] = 0
			u["path"] = find_road_path(pos, Vector2(float(tx) + 0.5, float(ty) + 0.5))
			u["state"] = "moving"


func _tick_order_fish(u: Dictionary, order: Dictionary, dt: float) -> void:
	var pos: Vector2 = u["pos"]
	var spot := Vector2(float(order["x"]), float(order["y"]))
	if not bool(order["returning"]):
		if pos.distance_to(spot) <= 1.1 or _move_unit_along_path(u, dt, spot):
			u["speed_now"] = 0.0
			u["state"] = "fishing"
			var ti := map.idx(clampi(int(spot.x), 0, map.width - 1), clampi(int(spot.y), 0, map.height - 1))
			var rate := 1.9 if map.has_fish_shoal[ti] == 1 else 1.0
			order["timer"] = float(order["timer"]) + dt * rate
			if float(order["timer"]) >= 3.2:
				var cap := maxi(3, int(u.get("carry_capacity", 6)))
				var harbor := _find_nearest_harbor(pos)
				if not harbor.is_empty():
					u["path"] = find_water_path(pos, _find_nearest_water_pos(harbor["center"]))
				order["returning"] = true
				order["timer"] = 0.0
				order["caught"] = cap
				u["ship_cargo"] = { "res": "fish", "amount": cap }
				u["carrying"] = "fish"
				u["carry_amount"] = cap
				u["state"] = "returning"
				u["thought"] = "Hauling fresh catch back to harbor."
	else:
		var harbor := _find_nearest_harbor(pos)
		var drop := _find_nearest_water_pos(harbor["center"]) if not harbor.is_empty() else pos
		if pos.distance_to(drop) <= 1.8 or _move_unit_along_path(u, dt, drop):
			var amt := int(order["caught"])
			if amt > 0:
				stockpile["fish"] = int(stockpile.get("fish", 0)) + amt
				floating_text.emit(pos, "+%d Fish" % amt, Palette.UI_INFO)
			u["ship_cargo"] = {}
			u["carrying"] = ""
			u["carry_amount"] = 0
			order["returning"] = false
			order["caught"] = 0
			u["path"] = find_water_path(pos, spot)
			u["state"] = "moving"


func _tick_order_board(u: Dictionary, order: Dictionary, dt: float) -> void:
	var ship := get_unit(int(order["ship_id"]))
	if ship.is_empty() or int(ship["hp"]) <= 0:
		u["order"] = { "kind": "idle" }
		return
	var spos: Vector2 = ship["pos"]
	if Vector2(u["pos"]).distance_to(spos) <= 3.0 or _move_unit_along_path(u, dt, spos):
		var emb: Array = ship["embarked_units"]
		if emb.size() < int(ship.get("transport_capacity", 4)):
			var passenger := u.duplicate(true)
			passenger["order"] = { "kind": "idle" }
			passenger["path"] = []
			passenger["state"] = "idle"
			emb.append(passenger)
			u["hp"] = 0 # Removed from map; lives inside transport!
			floating_text.emit(spos, "Embarked %s!" % str(u["title"]), Palette.UI_INFO)
		else:
			u["order"] = { "kind": "idle" }


func _tick_order_disembark(u: Dictionary, order: Dictionary, dt: float, newly_disembarked: Array[Dictionary]) -> void:
	var gx := float(int(order["land_x"])) + 0.5
	var gy := float(int(order["land_y"])) + 0.5
	var target := Vector2(gx, gy)
	if Vector2(u["pos"]).distance_to(target) <= 2.8 or _move_unit_along_path(u, dt, target):
		var emb: Array = u["embarked_units"]
		var cnt := emb.size()
		for idx_p in range(cnt):
			var p: Dictionary = emb[idx_p]
			p["pos"] = Vector2(gx + (float(idx_p % 2) - 0.5) * 0.45, gy + (float(idx_p / 2) - 0.5) * 0.45)
			p["order"] = { "kind": "idle" }
			p["path"] = []
			p["state"] = "idle"
			newly_disembarked.append(p)
		emb.clear()
		u["order"] = { "kind": "idle" }
		u["state"] = "idle"
		if cnt > 0:
			floating_text.emit(target, "Disembarked %d troops!" % cnt, Palette.UI_GOOD)


func _tick_order_trade_route(u: Dictionary, dt: float) -> void:
	var route: Dictionary = u.get("trade_route", {})
	if route.is_empty():
		u["order"] = { "kind": "idle" }
		return
	var cid := int(route.get("culture_id", 0))
	var c := get_culture(cid)
	if c.is_empty() or bool(c["defeated"]) or not DiplomacyData.can_trade(int(c["relation"])):
		u["trade_route"] = {}
		u["order"] = { "kind": "idle" }
		return
	var pos: Vector2 = u["pos"]
	var leg := str(route.get("leg", "to_home"))
	var exp_res := str(route.get("export_res", c["desired_import"]))
	var imp_res := str(route.get("import_res", c["specialty_export"]))

	if leg == "to_home":
		var harbor := _find_nearest_harbor(pos)
		if harbor.is_empty():
			return
		var drop := _find_nearest_water_pos(harbor["center"])
		if (u["path"] as Array).is_empty() and pos.distance_to(drop) > 2.2:
			u["path"] = find_water_path(pos, drop)
		if pos.distance_to(drop) <= 2.2 or _move_unit_along_path(u, dt, drop):
			# Deposit any imported cargo into stockpile
			var cargo: Dictionary = u.get("ship_cargo", {})
			if not cargo.is_empty() and int(cargo.get("amount", 0)) > 0:
				var cr := str(cargo["res"])
				var ca := int(cargo["amount"])
				stockpile[cr] = int(stockpile.get(cr, 0)) + ca
				floating_text.emit(pos, "Route +%d %s" % [ca, registry.get_resource_name(cr)], Palette.UI_GOOD)
				u["ship_cargo"] = {}
			# Load up to 8 export goods for the rival
			var load_amt := mini(8, int(stockpile.get(exp_res, 0)))
			if load_amt > 0:
				stockpile[exp_res] = int(stockpile.get(exp_res, 0)) - load_amt
				u["ship_cargo"] = { "res": exp_res, "amount": load_amt }
			var ht: Vector2i = c["hub_tile"]
			var dest_w := map.find_water_near(ht.x, ht.y, 1.8)
			u["path"] = find_water_path(pos, Vector2(float(dest_w.x) + 0.5, float(dest_w.y) + 0.5))
			route["leg"] = "to_partner"
	else:
		var ht: Vector2i = c["hub_tile"]
		var dest_w := map.find_water_near(ht.x, ht.y, 1.8)
		var dest_p := Vector2(float(dest_w.x) + 0.5, float(dest_w.y) + 0.5)
		if pos.distance_to(dest_p) <= 2.5 or _move_unit_along_path(u, dt, dest_p):
			# Sell carried export at 1.30x + buy up to 6 specialty import at 0.78x
			var cargo: Dictionary = u.get("ship_cargo", {})
			if not cargo.is_empty() and int(cargo.get("amount", 0)) > 0:
				var sell_p := maxi(3, int(round(float(registry.resource_sell_price(str(cargo["res"]))) * 1.30)))
				var rev := sell_p * int(cargo["amount"])
				gold += float(rev)
				floating_text.emit(pos, "Sold cargo +%dg" % rev, Palette.UI_BRASS_BRIGHT)
				u["ship_cargo"] = {}
			var buy_p := maxi(2, int(round(float(registry.resource_buy_price(imp_res)) * 0.78)))
			var buy_amt := mini(6, int(gold / float(buy_p)))
			if buy_amt > 0:
				gold -= float(buy_amt * buy_p)
				u["ship_cargo"] = { "res": imp_res, "amount": buy_amt }
			var harbor := _find_nearest_harbor(pos)
			if not harbor.is_empty():
				u["path"] = find_water_path(pos, _find_nearest_water_pos(harbor["center"]))
			route["leg"] = "to_home"


func _tick_order_attack_unit(u: Dictionary, order: Dictionary, dt: float, war_ids: Dictionary) -> void:
	var target := get_unit(int(order["target_uid"]))
	var my_fac := str(u["faction"])
	if target.is_empty() or int(target["hp"]) <= 0 or not factions_hostile(my_fac, str(target["faction"]), war_ids):
		u["order"] = { "kind": "idle" }
		u["state"] = "idle"
		return
	var pos: Vector2 = u["pos"]
	var tpos: Vector2 = target["pos"]
	var dist := pos.distance_to(tpos)
	if dist <= float(u.get("attack_range", 1.3)):
		u["speed_now"] = 0.0
		u["state"] = "working"
		var dv := tpos - pos
		if dv.length() > 0.05:
			u["yaw"] = lerp_angle(float(u["yaw"]), atan2(dv.x, dv.y), clampf(dt * 10.0, 0.0, 1.0))
		if float(u["cooldown_timer"]) <= 0.0:
			u["cooldown_timer"] = float(u.get("attack_cooldown", 1.4))
			var dmg := maxi(1, int(u.get("attack_damage", 8)))
			target["hp"] = int(target["hp"]) - dmg
			projectile_fired.emit(pos, tpos, Palette.UI_BAD if my_fac != "player" else Palette.UI_BRASS_BRIGHT)
			if my_fac == "player" or str(target["faction"]) == "player":
				combat_heat = 10.0
	else:
		var step_dir := (tpos - pos) / dist
		var next_p := pos + step_dir * float(u["move_speed"]) * dt
		if _spot_valid(next_p, bool(u["is_ship"]), bool(u["is_flying"])):
			u["pos"] = next_p
			u["yaw"] = lerp_angle(float(u["yaw"]), atan2(step_dir.x, step_dir.y), clampf(dt * 8.0, 0.0, 1.0))
			u["walk_phase"] = float(u["walk_phase"]) + dt * float(u["move_speed"]) * 4.6
			u["speed_now"] = float(u["move_speed"])
		else:
			u["order"] = { "kind": "idle" }


func _tick_order_attack_building(u: Dictionary, order: Dictionary, dt: float, war_ids: Dictionary, building_hits: Array[Dictionary]) -> void:
	var target := get_building(int(order["building_id"]))
	var my_fac := str(u["faction"])
	if target.is_empty() or not factions_hostile(my_fac, building_faction(target), war_ids):
		u["order"] = { "kind": "idle" }
		u["path"] = []
		return
	var pos: Vector2 = u["pos"]
	# Non-player units answer close enemy soldiers
	if my_fac != "player":
		for other in units:
			if int(other["hp"]) > 0 and factions_hostile(my_fac, str(other["faction"]), war_ids) and Vector2(other["pos"]).distance_to(pos) <= 4.5:
				u["order"] = { "kind": "attack_unit", "target_uid": int(other["id"]) }
				u["path"] = []
				return

	var dist := _dist_to_building(pos, target)
	var reach := maxf(1.1, float(u.get("attack_range", 1.3))) + 0.25
	if dist <= reach:
		u["path"] = []
		u["speed_now"] = 0.0
		u["state"] = "working"
		var bc: Vector2 = target["center"]
		var dv := bc - pos
		if dv.length() > 0.05:
			u["yaw"] = lerp_angle(float(u["yaw"]), atan2(dv.x, dv.y), clampf(dt * 10.0, 0.0, 1.0))
		if float(u["cooldown_timer"]) <= 0.0:
			u["cooldown_timer"] = float(u.get("attack_cooldown", 1.4))
			var dmg := maxi(1, int(round(float(u.get("attack_damage", 8)) * float(u.get("building_damage_mult", 1.0)))))
			building_hits.append({ "bid": int(target["id"]), "dmg": dmg, "attacker": my_fac })
			projectile_fired.emit(pos, bc, Color("#F28836"))
	else:
		var bc: Vector2 = target["center"]
		if not bool(u["is_flying"]) and (u["path"] as Array).is_empty():
			if bool(u["is_ship"]):
				var wt := map.find_water_near(int(bc.x), int(bc.y), 1.5)
				u["path"] = find_water_path(pos, Vector2(wt.x + 0.5, wt.y + 0.5))
			else:
				var adj := map.find_nearest_walkable_land(int(bc.x), int(bc.y))
				if adj.x >= 0:
					u["path"] = find_road_path(pos, Vector2(adj.x + 0.5, adj.y + 0.5))
			if (u["path"] as Array).is_empty():
				u["order"] = { "kind": "idle" }
				return
		_move_unit_along_path(u, dt, bc)


func _dist_to_building(pos: Vector2, b: Dictionary) -> float:
	var x0 := float(b["tile_x"])
	var y0 := float(b["tile_y"])
	var x1 := x0 + float(b["fp_w"])
	var y1 := y0 + float(b["fp_h"])
	var cx := clampf(pos.x, x0, x1)
	var cy := clampf(pos.y, y0, y1)
	return pos.distance_to(Vector2(cx, cy))


func _apply_building_hits(hits: Array[Dictionary]) -> void:
	for h in hits:
		var bid := int(h["bid"])
		var dmg := int(h["dmg"])
		var attacker := str(h["attacker"])
		var b_idx := -1
		for i in range(buildings.size()):
			if int(buildings[i]["id"]) == bid:
				b_idx = i
				break
		if b_idx < 0:
			continue
		var b := buildings[b_idx]
		var cid := int(b.get("owner_culture_id", 0))
		if cid > 0:
			var cult := get_culture(cid)
			if bool(cult.get("capitulated", false)) or bool(cult.get("defeated", false)):
				continue
		b["hp"] = int(b["hp"]) - dmg
		b["last_damage_time"] = sim_time
		if attacker == "player" or cid == 0:
			combat_heat = 10.0
		if cid > 0 and attacker == "player":
			var cult := get_culture(cid)
			if not cult.is_empty():
				cult["war_damage_taken"] = int(cult["war_damage_taken"]) + dmg
		if int(b["hp"]) <= 0:
			_on_building_destroyed(b_idx, attacker)


func _on_building_destroyed(b_idx: int, attacker: String) -> void:
	var b := buildings[b_idx]
	var cid := int(b.get("owner_culture_id", 0))
	var def_id := str(b["def_id"])
	var bname := str(b["name"])
	var bc: Vector2 = b["center"]

	# Rival Contor falls -> culture capitulates (leaves Contor standing in ruins at 1 HP)
	if cid > 0:
		var cult := get_culture(cid)
		if def_id == "warehouse" and not cult.is_empty() and Vector2i(int(b["tile_x"]), int(b["tile_y"])) == cult["hub_tile"]:
			b["hp"] = 1
			cult["capitulated"] = true
			cult["attitude"] = mini(15, int(cult["attitude"]))
			for u in units:
				if str(u["faction"]) == culture_faction(cid):
					u["order"] = { "kind": "idle" }
					u["path"] = []
			post_notice("%s has surrendered! Open Diplomacy to demand tribute or annex the island." % str(cult["name"]), "good")
			war_outcome.emit(cid, true)
			culture_changed.emit()
			return
	elif def_id == "warehouse":
		var player_wh := 0
		for other in buildings:
			if int(other.get("owner_culture_id", 0)) == 0 and other["def_id"] == "warehouse":
				player_wh += 1
		if player_wh <= 1:
			b["hp"] = 1
			if _defeat_notice_cooldown <= 0.0:
				_defeat_notice_cooldown = 90.0
				post_notice("Your last Contor lies in ruins! Drive off the attackers so it can be repaired.", "bad")
				war_outcome.emit(0, false)
			return

	var removed := _remove_building_at_index(b_idx)
	building_destroyed.emit(bc, int(removed["fp_w"]), int(removed["fp_h"]), def_id, cid == 0)

	if cid > 0:
		var cult := get_culture(cid)
		if not cult.is_empty():
			if bool(removed["is_housing"]):
				cult["population"] = maxi(8, int(cult["population"]) - int(cult["population"]) / 10)
			if attacker == "player":
				var loot := minf(40.0, maxf(0.0, float(cult["treasury"])))
				cult["treasury"] = float(cult["treasury"]) - loot
				gold += loot
				floating_text.emit(bc, "%s razed (+%dg)" % [bname, int(loot)], Palette.UI_BRASS_BRIGHT)
	else:
		post_notice("Your %s was destroyed by attackers!" % bname, "bad")
	_recompute_economy_rates()
	terrain_changed.emit()


func _separate_overlapping_idle_units(dt: float) -> void:
	var n := units.size()
	if n < 2:
		return
	for i in range(n):
		var ui := units[i]
		if str(ui.get("order", {}).get("kind", "idle")) != "idle" or float(ui["speed_now"]) > 0.1:
			continue
		for j in range(i + 1, n):
			var uj := units[j]
			if str(uj.get("order", {}).get("kind", "idle")) != "idle" or float(uj["speed_now"]) > 0.1:
				continue
			if ui["faction"] != uj["faction"] or ui["is_ship"] != uj["is_ship"] or ui["is_flying"] != uj["is_flying"]:
				continue
			var min_d := 0.90 if bool(ui["is_ship"]) else (0.85 if bool(ui["is_flying"]) else 0.44)
			var dv: Vector2 = Vector2(uj["pos"]) - Vector2(ui["pos"])
			var d2 := dv.length_squared()
			if d2 < min_d * min_d:
				var d := sqrt(d2)
				var nd := dv / d if d > 0.005 else Vector2(cos(float(i * 37 + j * 17)), sin(float(i * 37 + j * 17)))
				var push := (min_d - d) * 0.5 * minf(dt * 4.5, 0.4)
				var pi: Vector2 = Vector2(ui["pos"]) - nd * push
				var pj: Vector2 = Vector2(uj["pos"]) + nd * push
				if _spot_valid(pi, bool(ui["is_ship"]), bool(ui["is_flying"])):
					ui["pos"] = pi
				if _spot_valid(pj, bool(uj["is_ship"]), bool(uj["is_flying"])):
					uj["pos"] = pj


func _ai_market_carrier(u: Dictionary) -> void:
	var home := get_building(int(u["home_building_id"]))
	if home.is_empty():
		u["state_timer"] = 3.0
		return
	if str(u["state"]) == "returning":
		if not str(u["carrying"]).is_empty() and int(u["carry_amount"]) > 0:
			var rid: String = str(u["carrying"])
			stockpile[rid] = int(stockpile.get(rid, 0)) + int(u["carry_amount"])
			u["carrying"] = ""
			u["carry_amount"] = 0
		u["state"] = "idle"
		u["state_timer"] = 1.2
		u["thought"] = "Stocked the market hall."
		return

	var best_b: Dictionary = {}
	var best_amt := 0
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) != 0:
			continue
		var buf: Dictionary = b.get("output_buffer", {})
		for rid in buf.keys():
			if int(buf[rid]) > best_amt:
				best_amt = int(buf[rid])
				best_b = b
	if not best_b.is_empty():
		if Vector2(u["pos"]).distance_to(best_b["center"]) < 2.2:
			var buf: Dictionary = best_b["output_buffer"]
			for rid in buf.keys():
				if int(buf[rid]) > 0:
					u["carrying"] = rid
					u["carry_amount"] = int(buf[rid])
					buf[rid] = 0
					break
			u["path"] = find_road_path(u["pos"], home["center"])
			u["state"] = "returning"
			u["thought"] = "Hauling %s back to storehouse." % registry.get_resource_name(str(u["carrying"]))
			return
		else:
			u["path"] = find_road_path(u["pos"], best_b["center"])
			u["state"] = "fetching"
			u["thought"] = "Fetching goods from %s." % str(best_b["name"])
			return

	var roads := _collect_road_tiles()
	if roads.size() > 0:
		var rt: Vector2i = roads[_rng.randi() % roads.size()]
		u["path"] = find_road_path(u["pos"], Vector2(float(rt.x) + 0.5, float(rt.y) + 0.5))
		u["state"] = "patrol"
		u["thought"] = "Checking workshop lanes."
	u["state_timer"] = 2.0


func _ai_workshop_worker(u: Dictionary) -> void:
	var home := get_building(int(u["home_building_id"]))
	if home.is_empty():
		u["state_timer"] = 4.0
		return
	var hc: Vector2 = home["center"]
	var pdef: Dictionary = registry.professions.get(str(u["prof_id"]), {})
	var target_tag := str(pdef.get("target_terrain", ""))

	if str(u["state"]) == "going_to_work":
		u["state"] = "working"
		u["state_timer"] = _rng.randf_range(2.4, 4.2)
		u["thought"] = "Hard at work."
		return
	if str(u["state"]) == "working":
		u["state"] = "returning"
		# Map profession to concrete carried resource so visual log/stone/crate prop appears!
		var carry_res := "crate"
		match str(u["prof_id"]):
			"woodcutter": carry_res = "wood"
			"stonecutter": carry_res = "stone"
			"ore_miner", "charcoal_burner": carry_res = "iron_ore"
			"fisher": carry_res = "fish"
		u["carrying"] = carry_res
		u["path"] = [hc + Vector2(_rng.randf_range(-0.6, 0.6), 0.7)]
		u["thought"] = "Carrying yield back to the yard."
		return

	u["carrying"] = ""
	if not target_tag.is_empty():
		var spot := map.find_nearby_terrain(hc.x, hc.y, target_tag, 7.0)
		if spot.x >= 0:
			var dest := Vector2(float(spot.x) + 0.5, float(spot.y) + 0.5)
			if target_tag == "water":
				dest = hc.lerp(dest, 0.65)
			u["path"] = [dest]
			u["state"] = "going_to_work"
			u["thought"] = "Heading out to gather."
			return

	var wander := hc + Vector2(_rng.randf_range(-1.8, 1.8), _rng.randf_range(-1.8, 1.8))
	var wx := clampi(int(wander.x), 1, map.width - 2)
	var wy := clampi(int(wander.y), 1, map.height - 2)
	if map.is_walkable_land_terrain(map.terrain[map.idx(wx, wy)]):
		u["path"] = [wander]
		u["state"] = "working"
	u["state_timer"] = _rng.randf_range(2.0, 4.5)


func _ai_townsfolk_stroller(u: Dictionary) -> void:
	# Design Bible Section 13: Idle figures pause and talk in pairs!
	u["talk_partner_id"] = -1
	if _rng.randf() < 0.32:
		var pos: Vector2 = u["pos"]
		for other in units:
			if int(other["id"]) == int(u["id"]) or str(other["role"]) != "stroller":
				continue
			if float(other["speed_now"]) > 0.15 or str(other["state"]) == "conversing":
				continue
			var d := pos.distance_to(other["pos"])
			if d > 0.35 and d < 1.75:
				var dur := _rng.randf_range(4.0, 6.5)
				u["state"] = "conversing"
				u["state_timer"] = dur
				u["talk_partner_id"] = int(other["id"])
				u["thought"] = "Trading harbor gossip with %s." % str(other["name"]).split(" ")[0]
				other["state"] = "conversing"
				other["state_timer"] = dur
				other["talk_partner_id"] = int(u["id"])
				other["thought"] = "Chatting with %s." % str(u["name"]).split(" ")[0]
				return

	var roads := _collect_road_tiles()
	if roads.is_empty():
		u["state_timer"] = 3.0
		return
	var rt: Vector2i = roads[_rng.randi() % roads.size()]
	var dest := Vector2(float(rt.x) + _rng.randf_range(0.25, 0.75), float(rt.y) + _rng.randf_range(0.25, 0.75))
	u["path"] = find_road_path(u["pos"], dest)
	u["state"] = "strolling"
	u["state_timer"] = _rng.randf_range(1.5, 4.0)
	var thoughts := [
		"Heading to the marketplace.",
		"Admiring the fresh clay tiles.",
		"Stopping by the tavern porch.",
		"Listening for the chapel bell.",
		"Enjoying the warm sea breeze.",
	]
	u["thought"] = thoughts[_rng.randi() % thoughts.size()]


func _ai_ship(u: Dictionary) -> void:
	if bool(u.get("auto_fish", false)) and str(u["faction"]) == "player":
		var shoal := _find_fish_shoal_near(u["pos"], 22.0)
		if shoal.x >= 0:
			var spot := Vector2(float(shoal.x) + 0.5, float(shoal.y) + 0.5)
			u["path"] = find_water_path(u["pos"], spot)
			u["order"] = { "kind": "fish", "x": spot.x, "y": spot.y, "timer": 0.0, "returning": false, "caught": 0 }
			return

	if u.has("patrol_anchor"):
		var anchor: Vector2 = u["patrol_anchor"]
		var dest := anchor + Vector2(_rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0))
		var tx := clampi(int(dest.x), 2, map.width - 3)
		var ty := clampi(int(dest.y), 2, map.height - 3)
		if map.is_water_terrain(map.terrain[map.idx(tx, ty)]):
			u["path"] = [dest]
	u["state_timer"] = _rng.randf_range(4.0, 8.0)


func _check_secret_discovery(pos: Vector2) -> void:
	for s in map.secrets:
		if bool(s["claimed"]):
			continue
		var st: Vector2i = s["tile"]
		if pos.distance_to(Vector2(st.x + 0.5, st.y + 0.5)) <= 4.5:
			s["claimed"] = true
			var reward := int(s["gold_reward"])
			gold += float(reward)
			floating_text.emit(Vector2(st.x + 0.5, st.y + 0.5), "+%dg Secret!" % reward, Palette.UI_BRASS_BRIGHT)
			post_notice("Charted %s! Recovered %d gold." % [str(s["name"]), reward], "good")


# ---------------------------------------------------------------------------
# LAND & WATER A* PATHFINDING
# ---------------------------------------------------------------------------

func find_road_path(from_pos: Vector2, to_pos: Vector2) -> Array:
	var sx := clampi(int(from_pos.x), 0, map.width - 1)
	var sy := clampi(int(from_pos.y), 0, map.height - 1)
	var gx := clampi(int(to_pos.x), 0, map.width - 1)
	var gy := clampi(int(to_pos.y), 0, map.height - 1)
	if Vector2i(sx, sy) == Vector2i(gx, gy):
		return [to_pos]

	var start := Vector2i(sx, sy)
	var goal := Vector2i(gx, gy)
	var open: Array[Vector2i] = [start]
	var came_from: Dictionary = {}
	var g_score: Dictionary = { start: 0.0 }
	var f_score: Dictionary = { start: float(absi(gx - sx) + absi(gy - sy)) }
	var visited: Dictionary = {}
	var steps := 0
	var closest := start
	var closest_d := float(absi(gx - sx) + absi(gy - sy))

	while open.size() > 0 and steps < 240:
		steps += 1
		var best_i := 0
		var best_f := float(f_score.get(open[0], 99999.0))
		for k in range(1, open.size()):
			var fk := float(f_score.get(open[k], 99999.0))
			if fk < best_f:
				best_f = fk
				best_i = k
		var cur: Vector2i = open[best_i]
		open.remove_at(best_i)
		if cur == goal:
			closest = cur
			break
		visited[cur] = true
		var hd := float(absi(goal.x - cur.x) + absi(goal.y - cur.y))
		if hd < closest_d:
			closest_d = hd
			closest = cur

		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nb: Vector2i = cur + d
			if not map.in_bounds(nb.x, nb.y) or visited.has(nb):
				continue
			var ti := map.idx(nb.x, nb.y)
			if not map.is_walkable_land_terrain(map.terrain[ti]):
				continue
			var move_cost := 2.4
			if map.has_road[ti] == 1:
				move_cost = 0.72 if map.road_paved[ti] == 1 else 0.95
			elif map.building_id[ti] >= 0 and nb != goal:
				move_cost = 5.5
			var tent := float(g_score.get(cur, 99999.0)) + move_cost
			if tent < float(g_score.get(nb, 99999.0)):
				came_from[nb] = cur
				g_score[nb] = tent
				f_score[nb] = tent + float(absi(goal.x - nb.x) + absi(goal.y - nb.y)) * 0.9
				if not open.has(nb):
					open.append(nb)

	var out: Array = []
	var node := closest
	while came_from.has(node):
		out.append(Vector2(float(node.x) + 0.5, float(node.y) + 0.5))
		node = came_from[node]
	out.reverse()
	if out.is_empty():
		out.append(to_pos)
	return out


func find_water_path(from_pos: Vector2, to_pos: Vector2) -> Array:
	## Coarse-stride water A* so ships sail cleanly around islands even on 320x240 Continental maps!
	var step := 2 if map.width >= 160 else 1
	var sx := clampi(int(from_pos.x) / step * step, 0, map.width - 1)
	var sy := clampi(int(from_pos.y) / step * step, 0, map.height - 1)
	var gx := clampi(int(to_pos.x) / step * step, 0, map.width - 1)
	var gy := clampi(int(to_pos.y) / step * step, 0, map.height - 1)
	if Vector2i(sx, sy).distance_to(Vector2i(gx, gy)) <= float(step * 2):
		return [to_pos]

	var start := Vector2i(sx, sy)
	var goal := Vector2i(gx, gy)
	var open: Array[Vector2i] = [start]
	var came_from: Dictionary = {}
	var g_score: Dictionary = { start: 0.0 }
	var f_score: Dictionary = { start: Vector2(start).distance_to(Vector2(goal)) }
	var visited: Dictionary = {}
	var iters := 0
	var closest := start
	var closest_d := Vector2(start).distance_to(Vector2(goal))

	var dirs := [
		Vector2i(step, 0), Vector2i(-step, 0), Vector2i(0, step), Vector2i(0, -step),
		Vector2i(step, step), Vector2i(-step, step), Vector2i(step, -step), Vector2i(-step, -step),
	]
	while open.size() > 0 and iters < 420:
		iters += 1
		var best_i := 0
		var best_f := float(f_score.get(open[0], 99999.0))
		for k in range(1, open.size()):
			var fk := float(f_score.get(open[k], 99999.0))
			if fk < best_f:
				best_f = fk
				best_i = k
		var cur: Vector2i = open[best_i]
		open.remove_at(best_i)
		if cur.distance_to(goal) <= float(step * 2):
			closest = cur
			break
		visited[cur] = true
		var hd := Vector2(cur).distance_to(Vector2(goal))
		if hd < closest_d:
			closest_d = hd
			closest = cur

		for d in dirs:
			var nb: Vector2i = cur + d
			if not map.in_bounds(nb.x, nb.y) or visited.has(nb):
				continue
			if not map.is_water_terrain(map.terrain[map.idx(nb.x, nb.y)]):
				continue
			var mc := float(step) * (1.41 if (d.x != 0 and d.y != 0) else 1.0)
			var tent := float(g_score.get(cur, 99999.0)) + mc
			if tent < float(g_score.get(nb, 99999.0)):
				came_from[nb] = cur
				g_score[nb] = tent
				f_score[nb] = tent + Vector2(nb).distance_to(Vector2(goal))
				if not open.has(nb):
					open.append(nb)

	var out: Array = []
	var node := closest
	while came_from.has(node):
		out.append(Vector2(float(node.x) + 0.5, float(node.y) + 0.5))
		node = came_from[node]
	out.reverse()
	if map.is_water_terrain(map.terrain[map.idx(clampi(int(to_pos.x), 0, map.width - 1), clampi(int(to_pos.y), 0, map.height - 1))]):
		out.append(to_pos)
	return out


func _collect_road_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(map.height):
		for x in range(map.width):
			if map.has_road[map.idx(x, y)] == 1:
				out.append(Vector2i(x, y))
	return out


func _find_nearest_player_hub(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 9999.0
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) == 0 and (b["def_id"] == "warehouse" or b["def_id"] == "marketplace"):
			var d := Vector2(b["center"]).distance_to(pos)
			if d < best_d:
				best_d = d
				best = b
	return best


func _find_nearest_harbor(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 9999.0
	for b in buildings:
		if int(b.get("owner_culture_id", 0)) == 0 and (b["def_id"] == "warehouse" or b["def_id"] == "harbor"):
			var d := Vector2(b["center"]).distance_to(pos)
			if d < best_d:
				best_d = d
				best = b
	return best


func _find_open_water_near(origin: Vector2, min_clearance: float = 2.0) -> Vector2:
	var ox := int(origin.x)
	var oy := int(origin.y)
	var best := Vector2(float(map.starter_ship_tile.x) + 0.5, float(map.starter_ship_tile.y) + 0.5)
	var best_d := 9999.0
	for dy in range(-10, 11):
		for dx in range(-10, 11):
			var tx := ox + dx
			var ty := oy + dy
			if not map.in_bounds(tx, ty):
				continue
			if map.elevation[map.idx(tx, ty)] > -0.35:
				continue
			var clear := true
			var r := int(ceil(min_clearance * 0.5))
			for cy2 in range(-r, r + 1):
				for cx2 in range(-r, r + 1):
					if map.in_bounds(tx + cx2, ty + cy2) and map.elevation[map.idx(tx + cx2, ty + cy2)] > -0.10:
						clear = false
						break
				if not clear:
					break
			if clear:
				var d := Vector2(dx, dy).length()
				if d < best_d:
					best_d = d
					best = Vector2(float(tx) + 0.5, float(ty) + 0.5)
	return best


func _find_nearest_water_pos(origin: Vector2) -> Vector2:
	var wt := map.find_water_near(int(origin.x), int(origin.y), 1.8)
	return Vector2(float(wt.x) + 0.5, float(wt.y) + 0.5)


func _find_fish_shoal_near(pos: Vector2, radius: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := radius
	var x0 := maxi(2, int(pos.x - radius))
	var x1 := mini(map.width - 2, int(pos.x + radius))
	var y0 := maxi(2, int(pos.y - radius))
	var y1 := mini(map.height - 2, int(pos.y + radius))
	for y in range(y0, y1):
		for x in range(x0, x1):
			if map.has_fish_shoal[map.idx(x, y)] == 1:
				var d := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(pos)
				if d > 2.5 and d < best_d:
					best_d = d
					best = Vector2i(x, y)
	return best


func post_notice(text: String, tone: String = "info") -> void:
	_recent_notices.append({ "text": text, "tone": tone, "time": sim_time })
	if _recent_notices.size() > 16:
		_recent_notices.pop_front()
	notice_posted.emit(text, tone)


# ---------------------------------------------------------------------------
# SAVE / LOAD v2 (FULL STATE PARITY)
# ---------------------------------------------------------------------------

func serialize_state() -> Dictionary:
	var b_list: Array = []
	for b in buildings:
		var rp: Vector2 = b.get("rally_point", b["center"])
		b_list.append({
			"id": b["id"], "def_id": b["def_id"],
			"tile_x": b["tile_x"], "tile_y": b["tile_y"],
			"yaw": b["yaw"], "variant": b["variant"],
			"hp": b["hp"], "max_hp": b["max_hp"],
			"owner_culture_id": b.get("owner_culture_id", 0),
			"faction_color": (b.get("faction_color", Palette.ACCENT_HARBOR) as Color).to_html(false),
			"paused": b["paused"], "tier_id": b["tier_id"],
			"residents": b["residents"], "output_buffer": b["output_buffer"],
			"has_rally": b.get("has_rally", false), "rally_x": rp.x, "rally_y": rp.y,
		})
	var u_list: Array = []
	for u in units:
		if bool(u["directable"]) or str(u["faction"]) != "player":
			var emb_list: Array = []
			for p in u.get("embarked_units", []):
				emb_list.append({ "prof_id": p["prof_id"], "name": p["name"], "hp": p["hp"] })
			u_list.append({
				"prof_id": u["prof_id"], "name": u["name"],
				"faction": u["faction"],
				"faction_color": (u.get("faction_color", Palette.ACCENT_HARBOR) as Color).to_html(false),
				"x": float(u["pos"].x), "y": float(u["pos"].y), "yaw": float(u["yaw"]),
				"hp": int(u["hp"]),
				"ship_cargo": u.get("ship_cargo", {}),
				"trade_route": u.get("trade_route", {}),
				"embarked_units": emb_list,
			})
	var c_list: Array = []
	for c in cultures:
		var ht: Vector2i = c["hub_tile"]
		c_list.append({
			"id": c["id"], "name": c["name"], "leader_name": c["leader_name"], "motto": c["motto"],
			"island_id": c["island_id"], "island_name": c.get("island_name", ""),
			"hub_x": ht.x, "hub_y": ht.y,
			"color": (c["color"] as Color).to_html(false),
			"relation": c["relation"], "attitude": c["attitude"], "discovered": c["discovered"],
			"population": c["population"], "tier_id": c["tier_id"], "treasury": c["treasury"],
			"specialty_export": c["specialty_export"], "desired_import": c["desired_import"],
			"capitulated": c["capitulated"], "defeated": c["defeated"],
			"tribute_per_min": c["tribute_per_min"], "war_damage_taken": c["war_damage_taken"],
		})
	return {
		"version": 2,
		"gold": gold,
		"sim_time": sim_time,
		"day_key": day_key,
		"auto_day_cycle": auto_day_cycle,
		"peaceful_mode": peaceful_mode,
		"unit_formation": unit_formation,
		"researched_techs": researched_techs.duplicate(),
		"active_research": active_research.duplicate(),
		"stockpile": stockpile.duplicate(),
		"map": map.serialize_deltas(),
		"cultures": c_list,
		"buildings": b_list,
		"units": u_list,
	}


func load_state(data: Dictionary) -> bool:
	if not data.has("map") or not data.has("buildings"):
		return false
	var m: Dictionary = data["map"]
	var new_seed := int(m.get("seed", 1503))
	var new_preset := int(m.get("preset", WorldMap.MapPreset.STANDARD))

	buildings.clear()
	units.clear()
	cultures.clear()
	researched_techs.clear()
	active_research.clear()
	next_building_id = 1
	next_unit_id = 1
	map.generate(new_seed, new_preset)

	for r in m.get("roads", []):
		if r is Array and r.size() >= 3:
			var rx := int(r[0]); var ry := int(r[1])
			if map.in_bounds(rx, ry):
				var ti := map.idx(rx, ry)
				map.has_road[ti] = 1
				map.road_paved[ti] = int(r[2])
				map.wear[ti] = 1.0
	for f in m.get("felled", []):
		if f is Array and f.size() >= 2:
			var fx := int(f[0]); var fy := int(f[1])
			if map.in_bounds(fx, fy):
				map.tree_felled[map.idx(fx, fy)] = 1
	var claimed_ids: Array = m.get("claimed_secrets", [])
	for s in map.secrets:
		if claimed_ids.has(int(s["id"])):
			s["claimed"] = true

	gold = float(data.get("gold", 900.0))
	sim_time = float(data.get("sim_time", 0.0))
	day_key = int(data.get("day_key", DayKey.AFTERNOON))
	auto_day_cycle = bool(data.get("auto_day_cycle", false))
	peaceful_mode = bool(data.get("peaceful_mode", true))
	unit_formation = int(data.get("unit_formation", Formations.Kind.BOX))
	for rt in data.get("researched_techs", []):
		researched_techs.append(str(rt))
	active_research = data.get("active_research", {}).duplicate()
	stockpile = data.get("stockpile", {}).duplicate()

	for c_in in data.get("cultures", []):
		cultures.append({
			"id": int(c_in["id"]), "name": str(c_in["name"]),
			"leader_name": str(c_in["leader_name"]), "motto": str(c_in["motto"]),
			"island_id": int(c_in["island_id"]), "island_name": str(c_in.get("island_name", "")),
			"hub_tile": Vector2i(int(c_in["hub_x"]), int(c_in["hub_y"])),
			"color": Color(str(c_in.get("color", "387296"))),
			"relation": int(c_in.get("relation", 0)), "attitude": int(c_in.get("attitude", 50)),
			"discovered": bool(c_in.get("discovered", false)),
			"population": int(c_in.get("population", 28)), "tier_id": str(c_in.get("tier_id", "settlers")),
			"treasury": float(c_in.get("treasury", 900.0)),
			"specialty_export": str(c_in.get("specialty_export", "cloth")),
			"desired_import": str(c_in.get("desired_import", "fish")),
			"development_timer": 20.0, "trade_income_timer": 15.0, "garrison_timer": 6.0,
			"capitulated": bool(c_in.get("capitulated", false)),
			"defeated": bool(c_in.get("defeated", false)),
			"tribute_per_min": float(c_in.get("tribute_per_min", 0.0)),
			"war_damage_taken": int(c_in.get("war_damage_taken", 0)),
		})

	for b_in in data.get("buildings", []):
		var def_id := str(b_in.get("def_id", ""))
		if not registry.buildings.has(def_id):
			continue
		var cid := int(b_in.get("owner_culture_id", 0))
		var fcol := Color(str(b_in.get("faction_color", "2F7C7A")))
		var b := _place_building_internal(def_id, int(b_in["tile_x"]), int(b_in["tile_y"]), true, cid, fcol)
		if not b.is_empty():
			b["yaw"] = float(b_in.get("yaw", b["yaw"]))
			b["variant"] = int(b_in.get("variant", b["variant"]))
			b["hp"] = int(b_in.get("hp", b["max_hp"]))
			b["paused"] = bool(b_in.get("paused", false))
			b["tier_id"] = str(b_in.get("tier_id", b["tier_id"]))
			b["residents"] = int(b_in.get("residents", b["residents"]))
			b["output_buffer"] = b_in.get("output_buffer", {}).duplicate()
			b["has_rally"] = bool(b_in.get("has_rally", false))
			if b_in.has("rally_x"):
				b["rally_point"] = Vector2(float(b_in["rally_x"]), float(b_in["rally_y"]))

	for u_in in data.get("units", []):
		var pid := str(u_in.get("prof_id", "villager"))
		var fac := str(u_in.get("faction", "player"))
		var fcol := Color(str(u_in.get("faction_color", "2F7C7A")))
		var u := spawn_unit(pid, Vector2(float(u_in.get("x", 24.0)), float(u_in.get("y", 28.0))), fac == "player", fac, fcol)
		u["name"] = str(u_in.get("name", u["name"]))
		u["yaw"] = float(u_in.get("yaw", 0.0))
		u["hp"] = int(u_in.get("hp", u["max_hp"]))
		u["ship_cargo"] = u_in.get("ship_cargo", {}).duplicate()
		u["trade_route"] = u_in.get("trade_route", {}).duplicate()
		if not (u["trade_route"] as Dictionary).is_empty():
			u["order"] = { "kind": "trade_route" }
		for p_in in u_in.get("embarked_units", []):
			var dummy := {
				"id": next_unit_id, "prof_id": str(p_in["prof_id"]), "name": str(p_in["name"]),
				"title": str(registry.professions.get(str(p_in["prof_id"]), {}).get("name", "Soldier")),
				"role": str(registry.professions.get(str(p_in["prof_id"]), {}).get("role", "soldier")),
				"faction": "player", "faction_color": Palette.ACCENT_HARBOR,
				"is_ship": false, "is_flying": false, "directable": true,
				"pos": u["pos"], "yaw": 0.0,
				"move_speed": float(registry.professions.get(str(p_in["prof_id"]), {}).get("move_speed", 3.2)),
				"hp": int(p_in.get("hp", 80)),
				"max_hp": int(registry.professions.get(str(p_in["prof_id"]), {}).get("max_hp", 80)),
				"attack_damage": int(registry.professions.get(str(p_in["prof_id"]), {}).get("attack_damage", 10)),
				"attack_range": float(registry.professions.get(str(p_in["prof_id"]), {}).get("attack_range", 1.3)),
				"attack_cooldown": float(registry.professions.get(str(p_in["prof_id"]), {}).get("attack_cooldown", 1.2)),
				"building_damage_mult": float(registry.professions.get(str(p_in["prof_id"]), {}).get("building_damage_mult", 1.0)),
				"cooldown_timer": 0.0, "transport_capacity": 0, "carry_capacity": 1,
				"embarked_units": [], "ship_cargo": {}, "trade_route": {},
				"home_building_id": -1, "target_pos": u["pos"], "path": [],
				"order": { "kind": "idle" }, "state": "idle", "state_timer": 1.0,
				"carrying": "", "carry_amount": 0, "auto_fish": false, "talk_partner_id": -1,
				"trait": "Sea-hardened", "thought": "Ready to land.", "mood": "Ready",
				"walk_phase": 0.0, "speed_now": 0.0,
			}
			next_unit_id += 1
			(u["embarked_units"] as Array).append(dummy)

	_recompute_economy_rates()
	terrain_changed.emit()
	culture_changed.emit()
	return true
