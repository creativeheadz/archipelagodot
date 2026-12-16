class_name SimEngine
extends RefCounted
## Core deterministic simulation for Archipelago (Godot Edition).
## Loads real data/packs/* TOML definitions via PackRegistry and simulates economy,
## market stalls, road-following carts, 5-tier houses, trainable units/ships, living NPCs,
## wind, day cycle, and named savegames.

signal building_placed(building: Dictionary)
signal building_removed(building_id: int)
signal building_upgraded(building: Dictionary)
signal road_changed(tile: Vector2i, paved: bool)
signal terrain_changed()
signal unit_spawned(unit: Dictionary)
signal unit_removed(unit_id: int)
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

var stockpile: Dictionary = {}        # res_id -> int
var _res_history: Dictionary = {}     # res_id -> Array[int] (sampled every 3s, max 10)
var _history_accum: float = 0.0

var buildings: Array[Dictionary] = []
var units: Array[Dictionary] = []
var next_building_id: int = 1
var next_unit_id: int = 1

var sim_time: float = 0.0
var speed_mult: float = 1.0
var paused: bool = false

# Wind & Time of Day
var wind_dir: Vector2 = Vector2(0.76, 0.65).normalized()
var wind_knots: float = 12.0
var day_key: int = DayKey.AFTERNOON
var auto_day_cycle: bool = false
var day_cycle_phase: float = 0.38     # 0=Morning, 0.35=Afternoon, 0.68=Dusk, 0.88=Night

var _rng := RandomNumberGenerator.new()
var _econ_accum: float = 0.0
var _npc_spawn_accum: float = 0.0
var _recent_notices: Array[Dictionary] = []


func initialize(new_seed: int = 1503, preset: int = WorldMap.MapPreset.STANDARD, living_demo: bool = true) -> void:
	registry.load_all_packs("res://data/packs")
	new_world(new_seed, preset, living_demo)


func new_world(new_seed: int = 1503, preset: int = WorldMap.MapPreset.STANDARD, living_demo: bool = true) -> void:
	_rng.seed = new_seed + 91
	buildings.clear()
	units.clear()
	stockpile.clear()
	_res_history.clear()
	_recent_notices.clear()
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

	for rid in registry.resource_order:
		var start_amt := int(registry.resources[rid].get("starting_amount", 0))
		stockpile[rid] = start_amt
		_res_history[rid] = [start_amt]

	map.generate(new_seed, preset)

	if living_demo:
		_setup_living_diorama_town()
	else:
		_setup_fresh_expedition()

	_recompute_economy_rates()
	terrain_changed.emit()


func _setup_fresh_expedition() -> void:
	# Place Coastal Contor at starter hub
	var hx := map.starter_hub_tile.x
	var hy := map.starter_hub_tile.y
	var hub := _force_place_near("warehouse", hx, hy, 4)
	if not hub.is_empty():
		var cx := int(hub["tile_x"]) + int(hub["fp_w"])
		var cy := int(hub["tile_y"])
		for step in range(4):
			_set_road_free(cx + step, cy, false)
	# Starter Trade Cog offshore
	spawn_unit("trade_ship", Vector2(float(map.starter_ship_tile.x) + 0.5, float(map.starter_ship_tile.y) + 0.5), true)
	# Starter Villager & Scout ashore
	spawn_unit("villager", Vector2(float(hx) + 2.5, float(hy) + 2.5), true)
	spawn_unit("scout", Vector2(float(hx) + 3.2, float(hy) + 1.8), true)
	post_notice("Coastal Contor founded on %s. Lay roads and raise your first houses." % map.islands[0]["name"], "info")


func _setup_living_diorama_town() -> void:
	## Builds an authentic, road-linked multi-tier coastal settlement right on Alderhaven
	## so players immediately experience the Lantern Diorama architecture, characters, and harbor.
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

	# 1. Coastal Contor & Harbor Quay
	var contor := _force_place_near("warehouse", hx, hy, 4)
	if contor.is_empty():
		return
	var cx: int = int(contor["tile_x"])
	var cy: int = int(contor["tile_y"])

	# Main cobbled Harbor Avenue heading inland (+X) and coastal lane (+/-Y)
	for dx in range(2, 16):
		_set_road_free(cx + dx, cy + 1, true)
	for dy in range(-7, 9):
		_set_road_free(cx + 6, cy + dy, true)
		_set_road_free(cx + 12, cy + dy, false)
	for dx in range(6, 15):
		_set_road_free(cx + dx, cy - 4, true)
		_set_road_free(cx + dx, cy + 5, false)

	# 2. Harbor Shipyard & Fisher's Hut along the coastline
	_force_place_near("harbor", cx, cy + 4, 5)
	_force_place_near("fisher", cx, cy - 4, 5)

	# 3. Marketplace at town center + Market Stalls
	_force_place_near("marketplace", cx + 7, cy - 2, 4)
	_force_place_near("food_stall", cx + 5, cy + 2, 3)
	_force_place_near("cloth_stall", cx + 5, cy - 1, 3)
	_force_place_near("salt_stall", cx + 10, cy + 2, 3)

	# 4. Civic landmarks: Chapel, Tavern, Royal Academy
	_force_place_near("chapel", cx + 8, cy - 7, 5)
	_force_place_near("tavern", cx + 7, cy + 2, 4)
	_force_place_near("academy", cx + 13, cy - 3, 6)

	# 5. Neighborhood of varied multi-tier Houses (Founders -> Guildfolk + 1 Digital Citizen retrofit)
	var house_spots := [
		Vector2i(cx + 4, cy + 2),
		Vector2i(cx + 4, cy - 3),
		Vector2i(cx + 4, cy - 6),
		Vector2i(cx + 7, cy + 6),
		Vector2i(cx + 9, cy + 6),
		Vector2i(cx + 10, cy - 3),
		Vector2i(cx + 10, cy - 6),
		Vector2i(cx + 13, cy + 2),
		Vector2i(cx + 13, cy + 6),
		Vector2i(cx + 3, cy + 5),
		Vector2i(cx + 11, cy + 6),
		Vector2i(cx + 7, cy - 10),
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
			b["tier_id"] = tid
			var tdef: Dictionary = registry.tiers.get(tid, {})
			b["residents"] = int(float(tdef.get("max_residents_per_house", 8)) * _rng.randf_range(0.75, 1.0))
			b["build_progress"] = 1.0
			_connect_building_to_nearest_road(b)
			h_idx += 1

	# 6. Rural industries & countryside workshops
	_force_place_near("woodcutter", cx + 14, cy + 8, 8)
	_force_place_near("sheep_farm", cx + 14, cy - 8, 7)
	_force_place_near("weaver", cx + 11, cy - 8, 6)
	_force_place_near("hop_farm", cx + 15, cy + 2, 7)
	_force_place_near("brewery", cx + 11, cy + 2, 5)
	_force_place_near("brickworks", cx + 14, cy - 5, 7)
	_force_place_near("toolmaker", cx + 9, cy + 2, 5)
	_force_place_near("watchtower", cx + 4, cy - 8, 5)

	# Place Stonemason & Ore Mine near actual geological deposits on Island 1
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

	# Finish all starting construction cleanly & ensure road connections
	for b in buildings:
		b["build_progress"] = 1.0
		_connect_building_to_nearest_road(b)

	# 7. Living harbor fleet & townsfolk — always spawn in guaranteed deep coastal water!
	var sw := _find_open_water_near(Vector2(float(cx) - 4.0, float(cy)), 3.0)
	var cog := spawn_unit("trade_ship", sw, true)
	cog["patrol_anchor"] = sw
	var fb_pos := _find_open_water_near(Vector2(float(cx) - 5.5, float(cy) + 4.5), 2.5)
	var fb := spawn_unit("fishing_boat", fb_pos, true)
	fb["auto_fish"] = true
	var tr_pos := _find_open_water_near(Vector2(float(cx) - 6.0, float(cy) - 4.0), 2.5)
	var tr := spawn_unit("troop_transport", tr_pos, true)
	tr["patrol_anchor"] = tr_pos

	# Directable starting troops & villagers
	spawn_unit("villager", Vector2(float(cx + 6) + 0.5, float(cy + 1) + 0.5), true)
	spawn_unit("scout", Vector2(float(cx + 8) + 0.5, float(cy + 1) + 0.5), true)
	spawn_unit("militiaman", Vector2(float(cx + 5) + 0.5, float(cy - 2) + 0.5), true)
	spawn_unit("militiaman", Vector2(float(cx + 5) + 0.5, float(cy - 1) + 0.5), true)

	# Strolling townsfolk across town roads
	var road_tiles := _collect_road_tiles()
	for k in range(mini(14, road_tiles.size())):
		var rt: Vector2i = road_tiles[_rng.randi() % road_tiles.size()]
		var st := spawn_unit("townsfolk", Vector2(float(rt.x) + 0.5, float(rt.y) + 0.5), false)
		st["role"] = "stroller"
		st["move_speed"] = _rng.randf_range(1.15, 1.55)

	# Refresh resource history baseline
	for rid in registry.resource_order:
		_res_history[rid] = [int(stockpile.get(rid, 0))]

	post_notice("Welcome to %s Harbor — Golden Afternoon in the Archipelago." % map.islands[0]["name"], "info")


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
	if not map.is_buildable_land_terrain(map.terrain[i]):
		return
	if map.building_id[i] >= 0:
		return
	if map.terrain[i] == WorldMap.Terrain.FOREST:
		map.terrain[i] = WorldMap.Terrain.GRASS
	map.has_road[i] = 1
	if paved:
		map.road_paved[i] = 1
	map.wear[i] = maxf(map.wear[i], 0.9)


func _connect_building_to_nearest_road(b: Dictionary) -> void:
	var bx: int = int(b["tile_x"])
	var by: int = int(b["tile_y"])
	var bw: int = int(b["fp_w"])
	var bh: int = int(b["fp_h"])
	# Already adjacent to road?
	for dy in range(-1, bh + 1):
		for dx in range(-1, bw + 1):
			if dx >= 0 and dx < bw and dy >= 0 and dy < bh:
				continue
			if map.in_bounds(bx + dx, by + dy) and map.has_road[map.idx(bx + dx, by + dy)] == 1:
				return
	# Find closest road tile within 5 tiles and draw short dirt lane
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
		if cur.x < best_r.x:
			cur.x += 1
		elif cur.x > best_r.x:
			cur.x -= 1
		elif cur.y < best_r.y:
			cur.y += 1
		elif cur.y > best_r.y:
			cur.y -= 1


func is_building_unlocked(def_id: String) -> bool:
	if not registry.buildings.has(def_id):
		return false
	var def: Dictionary = registry.buildings[def_id]
	var min_pop: int = int(def.get("unlock_min_pop", 0))
	if population < min_pop:
		return false
	var req_tier: String = str(def.get("unlock_tier", ""))
	if not req_tier.is_empty():
		var req_ord := registry.get_tier_order(req_tier)
		if highest_tier_order < req_ord:
			return false
	for req_b in def.get("unlock_required_buildings", []):
		var found := false
		for b in buildings:
			if b["def_id"] == str(req_b):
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

	# Check footprint tiles
	var placement: String = str(def.get("placement", "land"))
	for dy in range(fp_h):
		for dx in range(fp_w):
			var x := tx + dx
			var y := ty + dy
			var i := map.idx(x, y)
			if not map.is_buildable_land_terrain(map.terrain[i]):
				return "Requires buildable ground"
			if map.building_id[i] >= 0:
				return "Blocked by structure"
			if map.has_road[i] == 1:
				return "Blocked by road"
			if map.elevation[i] > 2.1:
				return "Slope too steep"

	if placement == "coast":
		if not map.is_adjacent_to_water(tx, ty, fp_w, fp_h):
			return "Must sit along the shoreline"

	var req_terrain: String = str(def.get("required_nearby_terrain", ""))
	if not req_terrain.is_empty():
		var cx := float(tx) + fp_w * 0.5
		var cy := float(ty) + fp_h * 0.5
		var rad := float(def.get("nearby_radius", 5.0))
		if map.find_nearby_terrain(cx, cy, req_terrain, rad).x < 0:
			return "Needs nearby %s" % req_terrain.replace("_", " ")

	# Check territory claim (except Coastal Contor which founds territory!)
	if def_id != "warehouse" and buildings.size() > 0:
		var cx := float(tx) + fp_w * 0.5
		var cy := float(ty) + fp_h * 0.5
		var claimed := false
		for b in buildings:
			var bdef: Dictionary = registry.buildings.get(b["def_id"], {})
			var inf := float(bdef.get("influence_radius", 0.0))
			if inf > 0.0 and (b["def_id"] == "warehouse" or b["def_id"] == "marketplace"):
				var bc: Vector2 = b["center"]
				if bc.distance_to(Vector2(cx, cy)) <= inf + 2.0:
					claimed = true
					break
		if not claimed and not ignore_cost:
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


func _place_building_internal(def_id: String, tx: int, ty: int, free: bool) -> Dictionary:
	var def: Dictionary = registry.buildings[def_id]
	var is_road := str(def.get("archetype", "")) == "road"
	if not free:
		_pay_cost(def)

	if is_road:
		var i := map.idx(tx, ty)
		if map.terrain[i] == WorldMap.Terrain.FOREST:
			map.terrain[i] = WorldMap.Terrain.GRASS
		map.has_road[i] = 1
		var paved := bool(def.get("paved", false))
		if paved:
			map.road_paved[i] = 1
		map.wear[i] = 1.0
		road_changed.emit(Vector2i(tx, ty), map.road_paved[i] == 1)
		return { "road": true, "tile": Vector2i(tx, ty), "paved": map.road_paved[i] == 1 }

	var fp_w: int = int(def["fp_w"])
	var fp_h: int = int(def["fp_h"])
	var bid := next_building_id
	next_building_id += 1

	var avg_h := 0.0
	for dy in range(fp_h):
		for dx in range(fp_w):
			var i := map.idx(tx + dx, ty + dy)
			if map.terrain[i] == WorldMap.Terrain.FOREST:
				map.terrain[i] = WorldMap.Terrain.GRASS
			map.building_id[i] = bid
			avg_h += map.elevation[i]
	avg_h /= float(fp_w * fp_h)
	map.mark_yard_wear(tx, ty, fp_w, fp_h, 0.88)

	var center := Vector2(float(tx) + fp_w * 0.5, float(ty) + fp_h * 0.5)
	var yaw := _compute_building_facing(def, tx, ty, fp_w, fp_h)

	var b: Dictionary = {
		"id": bid,
		"def_id": def_id,
		"name": str(def.get("name", def_id)),
		"tile_x": tx,
		"tile_y": ty,
		"fp_w": fp_w,
		"fp_h": fp_h,
		"center": center,
		"ground_y": maxf(0.18, avg_h),
		"yaw": yaw,
		"variant": (bid * 7 + tx * 3 + ty * 5) % 3,
		"hp": int(def.get("max_hp", 500)),
		"max_hp": int(def.get("max_hp", 500)),
		"paused": false,
		"build_progress": 1.0 if free else 0.0,
		"prod_timer": 0.0,
		"output_buffer": {},
		"road_connected": true,
		# Housing fields
		"is_housing": bool(def.get("is_housing", false)),
		"tier_id": str(def.get("starting_tier", "pioneers")),
		"residents": 3 if bool(def.get("is_housing", false)) else 0,
		"satisfaction": 0.85,
		"needs_met": {},
		"upgrade_timer": 0.0,
		# Training / Rally fields
		"train_queue": [],
		"train_timer": 0.0,
		"rally_point": center + Vector2(0.0, float(fp_h) * 0.5 + 1.5),
	}
	buildings.append(b)

	# Reveal around new building
	var inf := float(def.get("influence_radius", 6.0))
	map.reveal_radius(center.x, center.y, maxf(inf + 4.0, 10.0))

	# Spawn artisan worker or market carriers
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
	## Doors face the nearest road; coastal buildings face the water!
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
	# Look for adjacent road tile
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
		# Snap to cardinal 90-degree facing for crisp street alignment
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
			if b["def_id"] == "warehouse":
				var warehouses := 0
				for other in buildings:
					if other["def_id"] == "warehouse":
						warehouses += 1
				if warehouses <= 1:
					post_notice("Cannot raze your last Coastal Contor.", "warning")
					return false
			# Refund 50%
			var def: Dictionary = registry.buildings.get(b["def_id"], {})
			gold += float(def.get("gold_cost", 0)) * 0.5
			var rcost: Dictionary = def.get("resource_cost", {})
			for rid in rcost.keys():
				stockpile[rid] = int(stockpile.get(rid, 0)) + int(rcost[rid]) / 2

			for dy in range(int(b["fp_h"])):
				for dx in range(int(b["fp_w"])):
					var ti := map.idx(int(b["tile_x"]) + dx, int(b["tile_y"]) + dy)
					map.building_id[ti] = -1

			# Remove attached non-directable workers
			for u_idx in range(units.size() - 1, -1, -1):
				if int(units[u_idx].get("home_building_id", -1)) == bid:
					var uid := int(units[u_idx]["id"])
					units.remove_at(u_idx)
					unit_removed.emit(uid)

			buildings.remove_at(idx_b)
			building_removed.emit(bid)
			_recompute_economy_rates()
			terrain_changed.emit()
			return true
	return false


func toggle_building_pause(bid: int) -> bool:
	var b := get_building(bid)
	if b.is_empty():
		return false
	b["paused"] = not bool(b.get("paused", false))
	return true


func queue_unit_training(bid: int, unit_prof_id: String, count: int = 1) -> bool:
	var b := get_building(bid)
	if b.is_empty() or not registry.professions.has(unit_prof_id):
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
				if gold < float(cost[k]):
					ok = false
			else:
				if int(stockpile.get(k, 0)) < int(cost[k]):
					ok = false
		if not ok:
			if added == 0:
				post_notice("Insufficient gold or provisions to train %s." % str(pdef.get("name", unit_prof_id)), "warning")
			break
		for k in cost.keys():
			if k == "gold":
				gold -= float(cost[k])
			else:
				stockpile[k] = maxi(0, int(stockpile.get(k, 0)) - int(cost[k]))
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
	# 100% refund
	var pdef: Dictionary = registry.professions.get(pid, {})
	var cost: Dictionary = pdef.get("train_cost", {})
	for k in cost.keys():
		if k == "gold":
			gold += float(cost[k])
		else:
			stockpile[k] = int(stockpile.get(k, 0)) + int(cost[k])
	return true


func spawn_unit(prof_id: String, pos: Vector2, directable: bool) -> Dictionary:
	var pdef: Dictionary = registry.professions.get(prof_id, {
		"id": prof_id,
		"name": prof_id.capitalize(),
		"role": "stroller",
		"move_speed": 1.6,
		"max_hp": 50,
	})
	var uid := next_unit_id
	next_unit_id += 1
	var role := str(pdef.get("role", "stroller"))
	var is_ship := role == "ship"
	var u: Dictionary = {
		"id": uid,
		"prof_id": prof_id,
		"name": "%s %s" % [FIRST_NAMES[_rng.randi() % FIRST_NAMES.size()], SURNAMES[_rng.randi() % SURNAMES.size()]],
		"title": str(pdef.get("name", prof_id.capitalize())),
		"role": role,
		"is_ship": is_ship,
		"directable": directable,
		"pos": pos,
		"yaw": _rng.randf_range(0.0, TAU),
		"move_speed": float(pdef.get("move_speed", 2.2)),
		"hp": int(pdef.get("max_hp", 60)),
		"max_hp": int(pdef.get("max_hp", 60)),
		"home_building_id": -1,
		"target_pos": pos,
		"path": [],
		"state": "idle",
		"state_timer": _rng.randf_range(0.5, 2.5),
		"carrying": "",
		"carry_amount": 0,
		"auto_fish": prof_id == "fishing_boat",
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
	units.append(u)
	unit_spawned.emit(u)
	return u


func command_units_move(unit_ids: Array[int], target: Vector2) -> void:
	var selected: Array[Dictionary] = []
	for uid in unit_ids:
		var u := get_unit(uid)
		if not u.is_empty():
			selected.append(u)
	if selected.is_empty():
		return
	var cols := maxi(1, int(ceil(sqrt(float(selected.size())))))
	for idx_u in range(selected.size()):
		var u := selected[idx_u]
		var gx := idx_u % cols
		var gy := idx_u / cols
		var spacing := 2.4 if bool(u["is_ship"]) else 0.95
		var offset := Vector2((float(gx) - float(cols - 1) * 0.5) * spacing, float(gy) * spacing)
		var dest := Vector2(
			clampf(target.x + offset.x, 1.5, float(map.width) - 1.5),
			clampf(target.y + offset.y, 1.5, float(map.height) - 1.5)
		)
		var ti := map.idx(int(dest.x), int(dest.y))
		if bool(u["is_ship"]):
			if map.is_water_terrain(map.terrain[ti]):
				u["target_pos"] = dest
				u["path"] = [dest]
				u["state"] = "moving"
				u["thought"] = "Sailing to charted bearings."
		else:
			if map.is_walkable_land_terrain(map.terrain[ti]):
				u["target_pos"] = dest
				u["path"] = [dest]
				u["state"] = "moving"
				u["thought"] = "On the march."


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
	## Returns +1 rising, 0 steady, -1 falling (Design Bible Section 15).
	var hist: Array = _res_history.get(res_id, [])
	if hist.size() < 2:
		return 0
	var diff := int(hist[hist.size() - 1]) - int(hist[0])
	if diff > 0:
		return 1
	if diff < 0:
		return -1
	return 0


func tick(raw_dt: float) -> void:
	if paused:
		return
	var dt := minf(raw_dt, 0.1) * speed_mult
	sim_time += dt

	# Gentle wind drift
	var wind_angle := 0.65 + sin(sim_time * 0.03) * 0.45
	wind_dir = Vector2(cos(wind_angle), sin(wind_angle)).normalized()
	wind_knots = 11.0 + sin(sim_time * 0.05) * 4.0

	# Optional live day cycle
	if auto_day_cycle:
		day_cycle_phase = fmod(day_cycle_phase + dt * 0.008, 1.0)
		if day_cycle_phase < 0.22:
			day_key = DayKey.MORNING
		elif day_cycle_phase < 0.62:
			day_key = DayKey.AFTERNOON
		elif day_cycle_phase < 0.80:
			day_key = DayKey.DUSK
		else:
			day_key = DayKey.NIGHT

	# 1. Buildings: Construction rise, production cycles, training queues, house upgrades
	for b in buildings:
		if float(b["build_progress"]) < 1.0:
			b["build_progress"] = minf(1.0, float(b["build_progress"]) + dt * 0.85)
			continue
		_tick_training(b, dt)
		if not bool(b["paused"]):
			_tick_production(b, dt)

	# 2. Periodic economy + housing satisfaction + trends (1 Hz)
	_econ_accum += dt
	if _econ_accum >= 1.0:
		var step := _econ_accum
		_econ_accum = 0.0
		_tick_economy_and_housing(step)

	_history_accum += dt
	if _history_accum >= 3.0:
		_history_accum = 0.0
		for rid in registry.resource_order:
			var arr: Array = _res_history.get(rid, [])
			arr.append(int(stockpile.get(rid, 0)))
			if arr.size() > 10:
				arr.pop_front()
			_res_history[rid] = arr

	# 3. Units, carriers, harvesters, ships, strolling townsfolk
	for u in units:
		_tick_unit(u, dt)

	# 4. Keep town streets gently populated with strolling townsfolk proportional to population
	_npc_spawn_accum += dt
	if _npc_spawn_accum >= 4.0:
		_npc_spawn_accum = 0.0
		var strollers := 0
		for u in units:
			if u["role"] == "stroller":
				strollers += 1
		var desired := clampi(population / 14, 4, 22)
		if strollers < desired:
			var road_tiles := _collect_road_tiles()
			if road_tiles.size() > 0:
				var rt: Vector2i = road_tiles[_rng.randi() % road_tiles.size()]
				var st := spawn_unit("townsfolk", Vector2(float(rt.x) + 0.5, float(rt.y) + 0.5), false)
				st["role"] = "stroller"
				st["move_speed"] = _rng.randf_range(1.1, 1.5)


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
		var is_ship := str(pdef.get("role", "")) == "ship"
		var spawn_pos: Vector2 = b["center"]
		if is_ship:
			spawn_pos = _find_nearest_water_pos(spawn_pos)
		else:
			spawn_pos = spawn_pos + Vector2(0.0, float(b["fp_h"]) * 0.5 + 0.7)
		var u := spawn_unit(pid, spawn_pos, true)
		var rally: Vector2 = b.get("rally_point", spawn_pos)
		if rally.distance_to(spawn_pos) > 1.2:
			command_units_move([int(u["id"])], rally)
		post_notice("%s ready at %s." % [str(pdef.get("name", pid)), str(b["name"])], "good")


func _tick_production(b: Dictionary, dt: float) -> void:
	var def: Dictionary = registry.buildings.get(b["def_id"], {})
	var outputs: Dictionary = def.get("outputs", {})
	if outputs.is_empty():
		return
	var inputs: Dictionary = def.get("inputs", {})
	var cycle := maxf(2.0, float(def.get("cycle_seconds", 6.0)))
	# Forge Aura bonus (+20% near Metal Forge)
	var speed_bonus := 1.0
	if b["def_id"] == "toolmaker" or b["def_id"] == "ore_smelter":
		for other in buildings:
			if other["def_id"] == "metal_forge" and Vector2(other["center"]).distance_to(b["center"]) <= 8.5:
				speed_bonus = 1.2
				break

	b["prod_timer"] = float(b["prod_timer"]) + dt * speed_bonus
	if float(b["prod_timer"]) < cycle:
		return

	# Check inputs in stockpile
	for in_id in inputs.keys():
		if int(stockpile.get(in_id, 0)) < int(inputs[in_id]):
			return
	b["prod_timer"] = 0.0
	for in_id in inputs.keys():
		stockpile[in_id] = maxi(0, int(stockpile.get(in_id, 0)) - int(inputs[in_id]))

	var buf: Dictionary = b["output_buffer"]
	for out_id in outputs.keys():
		var amt := int(outputs[out_id])
		# Buffer up to 6 for Market Cart pickup, also trickle into stockpile if connected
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

	for b in buildings:
		if float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		if not bool(b["paused"]):
			upkeep_pm += float(def.get("upkeep_per_min", 0.0))

		# Check road connection
		b["road_connected"] = _is_adjacent_to_road(b)

		if not bool(b["is_housing"]):
			continue
		var tid: String = str(b["tier_id"])
		var tdef: Dictionary = registry.tiers.get(tid, {})
		var t_ord := int(tdef.get("order", 1))
		max_tier = maxi(max_tier, t_ord)

		var max_res := int(tdef.get("max_residents_per_house", 8))
		var h_center: Vector2 = b["center"]

		# Check service needs in influence radius
		var service_needs: Array = tdef.get("service_needs", [])
		var all_services := true
		var needs_met: Dictionary = {}
		for sn in service_needs:
			var stag := str(sn.get("service_tag", ""))
			var has_srv := _has_service_in_range(h_center, stag)
			needs_met["srv_" + stag] = has_srv
			if not has_srv and bool(sn.get("required_for_upgrade", true)):
				all_services = false

		# Check consumer good needs sold by stalls in range + available in stockpile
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
					# Probabilistic consumption proportional to population & dt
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

		# Residents move in / out smoothly
		if sat >= 0.45 and int(b["residents"]) < max_res and _rng.randf() < 0.25 * dt:
			b["residents"] = int(b["residents"]) + 1
		elif sat < 0.20 and int(b["residents"]) > 2 and _rng.randf() < 0.12 * dt:
			b["residents"] = int(b["residents"]) - 1

		var res_now := int(b["residents"])
		total_pop += res_now
		var base_tax := float(tdef.get("base_tax_per_pop_per_min", 2.0))
		tax_pm += float(res_now) * base_tax * (0.4 + 0.6 * sat)

		# Automatic house upgrade when all needs + island pop + upgrade materials are ready
		var next_tid := str(tdef.get("next_tier_id", ""))
		if not next_tid.is_empty() and registry.tiers.has(next_tid):
			var min_pop := int(tdef.get("min_island_pop_for_upgrade", 20))
			if all_services and all_goods and res_now >= max_res - 1 and population >= min_pop:
				b["upgrade_timer"] = float(b["upgrade_timer"]) + dt
				if float(b["upgrade_timer"]) >= 12.0 and _can_afford_dict(tdef.get("upgrade_cost", {})):
					_pay_dict(tdef.get("upgrade_cost", {}))
					b["tier_id"] = next_tid
					b["upgrade_timer"] = 0.0
					b["build_progress"] = 0.35 # Brief scaffolding upgrade rise!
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
		if bool(b["paused"]) or float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		var tags: Array = def.get("service_tags", [])
		if tags.has(service_tag):
			var r := float(def.get("influence_radius", 12.0))
			if Vector2(b["center"]).distance_to(pos) <= r:
				return true
	return false


func _has_stall_selling_in_range(pos: Vector2, res_id: String) -> bool:
	for b in buildings:
		if bool(b["paused"]) or float(b["build_progress"]) < 1.0:
			continue
		var def: Dictionary = registry.buildings.get(b["def_id"], {})
		var sells: Array = def.get("sells_resources", [])
		if sells.has(res_id):
			var r := float(def.get("influence_radius", 10.0))
			if Vector2(b["center"]).distance_to(pos) <= r:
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


func _tick_unit(u: Dictionary, dt: float) -> void:
	var pos: Vector2 = u["pos"]
	var path: Array = u["path"]
	var role: String = str(u["role"])

	if path.size() > 0:
		var next_pt: Vector2 = path[0]
		var to_pt := next_pt - pos
		var dist := to_pt.length()
		var speed := float(u["move_speed"])
		# Cobbled road speed bonus (+28%)
		if not bool(u["is_ship"]):
			var ti := map.idx(clampi(int(pos.x), 0, map.width - 1), clampi(int(pos.y), 0, map.height - 1))
			if map.has_road[ti] == 1:
				speed *= 1.28 if map.road_paved[ti] == 1 else 1.08
		if dist <= speed * dt + 0.08:
			pos = next_pt
			path.pop_front()
			u["pos"] = pos
			u["speed_now"] = speed
		else:
			var step_dir := to_pt / dist
			pos += step_dir * speed * dt
			u["pos"] = pos
			u["yaw"] = lerp_angle(float(u["yaw"]), atan2(step_dir.x, step_dir.y), clampf(dt * 8.0, 0.0, 1.0))
			u["walk_phase"] = float(u["walk_phase"]) + dt * speed * 4.6
			u["speed_now"] = speed
		# Reveal map around ships and scouts
		if bool(u["is_ship"]) or role == "scout":
			map.reveal_radius(pos.x, pos.y, 11.0)
			_check_secret_discovery(pos)
		return

	u["speed_now"] = 0.0
	u["state_timer"] = float(u["state_timer"]) - dt
	if float(u["state_timer"]) > 0.0:
		return

	# Autonomous role behaviors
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


func _ai_market_carrier(u: Dictionary) -> void:
	var home := get_building(int(u["home_building_id"]))
	if home.is_empty():
		u["state_timer"] = 3.0
		return
	if str(u["state"]) == "returning":
		# Deposit cargo into stockpile
		if not str(u["carrying"]).is_empty() and int(u["carry_amount"]) > 0:
			var rid: String = str(u["carrying"])
			stockpile[rid] = int(stockpile.get(rid, 0)) + int(u["carry_amount"])
			u["carrying"] = ""
			u["carry_amount"] = 0
		u["state"] = "idle"
		u["state_timer"] = 1.2
		u["thought"] = "Stocked the market hall."
		return

	# Look for a workshop with buffered output
	var best_b: Dictionary = {}
	var best_amt := 0
	for b in buildings:
		var buf: Dictionary = b.get("output_buffer", {})
		for rid in buf.keys():
			if int(buf[rid]) > best_amt:
				best_amt = int(buf[rid])
				best_b = b
	if not best_b.is_empty():
		if Vector2(u["pos"]).distance_to(best_b["center"]) < 2.2:
			# Pick up output & head back along road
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

	# Otherwise patrol along town roads so carts stay lively!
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
		u["carrying"] = str(u["prof_id"])
		u["path"] = [hc + Vector2(_rng.randf_range(-0.6, 0.6), 0.7)]
		u["thought"] = "Carrying yield back to the yard."
		return

	u["carrying"] = ""
	if not target_tag.is_empty():
		var spot := map.find_nearby_terrain(hc.x, hc.y, target_tag, 7.0)
		if spot.x >= 0:
			var dest := Vector2(float(spot.x) + 0.5, float(spot.y) + 0.5)
			if target_tag == "water":
				# Stand on shore edge next to water
				dest = hc.lerp(dest, 0.65)
			u["path"] = [dest]
			u["state"] = "going_to_work"
			u["thought"] = "Heading out to gather."
			return

	# Crafters move around their workshop yard & nearby road
	var wander := hc + Vector2(_rng.randf_range(-1.8, 1.8), _rng.randf_range(-1.8, 1.8))
	var wx := clampi(int(wander.x), 1, map.width - 2)
	var wy := clampi(int(wander.y), 1, map.height - 2)
	if map.is_walkable_land_terrain(map.terrain[map.idx(wx, wy)]):
		u["path"] = [wander]
		u["state"] = "working"
	u["state_timer"] = _rng.randf_range(2.0, 4.5)


func _ai_townsfolk_stroller(u: Dictionary) -> void:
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
	if bool(u.get("auto_fish", false)):
		var harbor := _find_nearest_harbor(u["pos"])
		if str(u["state"]) == "fishing":
			u["carrying"] = "fish"
			u["carry_amount"] = 3
			u["state"] = "returning"
			if not harbor.is_empty():
				u["path"] = [_find_nearest_water_pos(harbor["center"])]
			u["thought"] = "Hauling fresh catch back to harbor."
			return
		elif str(u["state"]) == "returning":
			if int(u["carry_amount"]) > 0:
				stockpile["fish"] = int(stockpile.get("fish", 0)) + int(u["carry_amount"])
				u["carry_amount"] = 0
				u["carrying"] = ""
			u["state"] = "idle"
			u["state_timer"] = 1.8
			return
		# Sail to an offshore fish shoal
		var shoal := _find_fish_shoal_near(u["pos"], 18.0)
		if shoal.x >= 0:
			u["path"] = [Vector2(float(shoal.x) + 0.5, float(shoal.y) + 0.5)]
			u["state"] = "fishing"
			u["state_timer"] = 3.5
			u["thought"] = "Casting nets over the shoals."
			return

	# Gentle harbor cruise for moored cogs if they have a patrol anchor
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
		if pos.distance_to(Vector2(st.x + 0.5, st.y + 0.5)) <= 4.0:
			s["claimed"] = true
			var reward := int(s["gold_reward"])
			gold += float(reward)
			post_notice("Charted %s! Recovered %d gold." % [str(s["name"]), reward], "good")


func find_road_path(from_pos: Vector2, to_pos: Vector2) -> Array:
	## Lightweight road-preferring A* between two world points (max 140 nodes expanded).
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

	while open.size() > 0 and steps < 180:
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


func _collect_road_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(map.height):
		for x in range(map.width):
			if map.has_road[map.idx(x, y)] == 1:
				out.append(Vector2i(x, y))
	return out


func _find_nearest_harbor(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 9999.0
	for b in buildings:
		if b["def_id"] == "warehouse" or b["def_id"] == "harbor":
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
			var ti := map.idx(tx, ty)
			if map.elevation[ti] > -0.35:
				continue
			# Require clear surrounding water so hulls never clip beaches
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
	var ox := int(origin.x)
	var oy := int(origin.y)
	var best := origin
	var best_d := 999.0
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var tx := ox + dx
			var ty := oy + dy
			if map.in_bounds(tx, ty) and map.is_water_terrain(map.terrain[map.idx(tx, ty)]):
				var d := Vector2(dx, dy).length()
				if d >= 1.8 and d < best_d:
					best_d = d
					best = Vector2(float(tx) + 0.5, float(ty) + 0.5)
	return best


func _find_fish_shoal_near(pos: Vector2, radius: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := radius
	for y in range(2, map.height - 2):
		for x in range(2, map.width - 2):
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


func serialize_state() -> Dictionary:
	var b_list: Array = []
	for b in buildings:
		b_list.append({
			"id": b["id"],
			"def_id": b["def_id"],
			"tile_x": b["tile_x"],
			"tile_y": b["tile_y"],
			"yaw": b["yaw"],
			"variant": b["variant"],
			"paused": b["paused"],
			"tier_id": b["tier_id"],
			"residents": b["residents"],
			"output_buffer": b["output_buffer"],
		})
	var u_list: Array = []
	for u in units:
		if bool(u["directable"]):
			u_list.append({
				"prof_id": u["prof_id"],
				"name": u["name"],
				"x": float(u["pos"].x),
				"y": float(u["pos"].y),
				"yaw": float(u["yaw"]),
			})
	return {
		"version": 1,
		"gold": gold,
		"sim_time": sim_time,
		"day_key": day_key,
		"auto_day_cycle": auto_day_cycle,
		"stockpile": stockpile.duplicate(),
		"map": map.serialize_deltas(),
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
	next_building_id = 1
	next_unit_id = 1
	map.generate(new_seed, new_preset)

	# Restore roads & felled trees
	for r in m.get("roads", []):
		if r is Array and r.size() >= 3:
			var rx := int(r[0])
			var ry := int(r[1])
			if map.in_bounds(rx, ry):
				var ti := map.idx(rx, ry)
				map.has_road[ti] = 1
				map.road_paved[ti] = int(r[2])
				map.wear[ti] = 1.0
	for f in m.get("felled", []):
		if f is Array and f.size() >= 2:
			var fx := int(f[0])
			var fy := int(f[1])
			if map.in_bounds(fx, fy):
				map.tree_felled[map.idx(fx, fy)] = 1

	gold = float(data.get("gold", 900.0))
	sim_time = float(data.get("sim_time", 0.0))
	day_key = int(data.get("day_key", DayKey.AFTERNOON))
	auto_day_cycle = bool(data.get("auto_day_cycle", false))
	stockpile = data.get("stockpile", {}).duplicate()

	for b_in in data.get("buildings", []):
		var def_id := str(b_in.get("def_id", ""))
		if not registry.buildings.has(def_id):
			continue
		var b := _place_building_internal(def_id, int(b_in["tile_x"]), int(b_in["tile_y"]), true)
		if not b.is_empty():
			b["yaw"] = float(b_in.get("yaw", b["yaw"]))
			b["variant"] = int(b_in.get("variant", b["variant"]))
			b["paused"] = bool(b_in.get("paused", false))
			b["tier_id"] = str(b_in.get("tier_id", b["tier_id"]))
			b["residents"] = int(b_in.get("residents", b["residents"]))
			b["output_buffer"] = b_in.get("output_buffer", {})
			b["build_progress"] = 1.0

	for u_in in data.get("units", []):
		var u := spawn_unit(str(u_in.get("prof_id", "villager")), Vector2(float(u_in.get("x", 24.0)), float(u_in.get("y", 24.0))), true)
		u["name"] = str(u_in.get("name", u["name"]))
		u["yaw"] = float(u_in.get("yaw", 0.0))

	_recompute_economy_rates()
	terrain_changed.emit()
	return true
