class_name WorldMap
extends RefCounted
## Deterministic sculpted island archipelago generator.
## Supports all 5 Archipelago map sizes (Standard 72x56 up to Continental 320x240 · 30 Islands)
## with organic crescent bays, geological ridges, deposits, offshore fish shoals, secrets,
## and fast bounding-box heightfield synthesis.

enum Terrain {
	DEEP_WATER,
	WATER,
	SAND,
	GRASS,
	FOREST,
	STONE_DEPOSIT,
	IRON_DEPOSIT,
	SALT_DEPOSIT,
	MOUNTAIN,
}

enum MapPreset {
	STANDARD,     # 72x56 · 3 Islands
	LARGE,        # 128x96 · 8 Islands
	HUGE,         # 192x144 · 14 Islands
	GRAND,        # 256x192 · 22 Islands
	CONTINENTAL,  # 320x240 · 30 Islands
}

const PRESET_DIMS := {
	MapPreset.STANDARD: Vector2i(72, 56),
	MapPreset.LARGE: Vector2i(128, 96),
	MapPreset.HUGE: Vector2i(192, 144),
	MapPreset.GRAND: Vector2i(256, 192),
	MapPreset.CONTINENTAL: Vector2i(320, 240),
}

const PRESET_ISLAND_COUNTS := {
	MapPreset.STANDARD: 3,
	MapPreset.LARGE: 8,
	MapPreset.HUGE: 14,
	MapPreset.GRAND: 22,
	MapPreset.CONTINENTAL: 30,
}

const PRESET_LABELS := {
	MapPreset.STANDARD: "Standard (72×56 · 3 Islands)",
	MapPreset.LARGE: "Large (128×96 · 8 Islands)",
	MapPreset.HUGE: "Huge (192×144 · 14 Islands)",
	MapPreset.GRAND: "Grand (256×192 · 22 Islands)",
	MapPreset.CONTINENTAL: "Continental (320×240 · 30 Islands)",
}

const ISLAND_NAMES := [
	"Alderhaven", "Brineholm", "Galewatch", "Oakhaven", "Saltholm",
	"Cairnreach", "Larkspur Cay", "Windward Holm", "Kestrel Rock", "Amber Shoal",
	"Thornwick", "Stormhaven", "Bramble Reef", "Wren Island", "Ashen Point",
	"Mirehaven", "Harrow Cay", "Firthholm", "Tidebreak", "Mossfall",
	"Cormorant Isle", "Bellows Crag", "Driftwood Sound", "Cinder Bay", "Rye Holm",
	"Lantern Spit", "Gullreach", "Hawthorn Isle", "Duskwater", "Northspire",
]

var width: int = 72
var height: int = 56
var map_seed: int = 1503
var preset: int = MapPreset.STANDARD

# Per-tile flat arrays (size = width * height) for fast lookups
var terrain: PackedInt32Array
var elevation: PackedFloat32Array      # world Y height; sea level = 0.0
var island_id: PackedInt32Array        # 0 = sea, 1..N = island
var building_id: PackedInt32Array      # -1 = none
var has_road: PackedByteArray          # 0 or 1
var road_paved: PackedByteArray        # 0 = dirt, 1 = cobbled
var wear: PackedFloat32Array           # 0..1 ground wear / yard dirt
var explored: PackedByteArray          # 0 or 1
var has_fish_shoal: PackedByteArray    # 0 or 1
var tree_species: PackedByteArray      # 0 = oak/broadleaf, 1 = birch, 2 = pine
var tree_felled: PackedByteArray       # 0 = standing, 1 = stump
var tree_regrow_timers: Dictionary = {} # tile_idx -> seconds remaining

var starter_hub_tile: Vector2i = Vector2i(24, 28)
var starter_ship_tile: Vector2i = Vector2i(18, 28)
var islands: Array[Dictionary] = []    # { id, center, rx, ry, rot, name, ridge_center, ... }
var secrets: Array[Dictionary] = []    # { id, kind, tile, name, claimed, gold_reward }

var _rng := RandomNumberGenerator.new()


static func terrain_tag(t: int) -> String:
	match t:
		Terrain.DEEP_WATER: return "deep_water"
		Terrain.WATER: return "water"
		Terrain.SAND: return "sand"
		Terrain.GRASS: return "grass"
		Terrain.FOREST: return "forest"
		Terrain.STONE_DEPOSIT: return "stone_deposit"
		Terrain.IRON_DEPOSIT: return "iron_deposit"
		Terrain.SALT_DEPOSIT: return "salt_deposit"
		Terrain.MOUNTAIN: return "mountain"
	return "grass"


func is_water_terrain(t: int) -> bool:
	return t == Terrain.DEEP_WATER or t == Terrain.WATER


func is_buildable_land_terrain(t: int) -> bool:
	return t == Terrain.SAND or t == Terrain.GRASS or t == Terrain.FOREST


func is_walkable_land_terrain(t: int) -> bool:
	return not is_water_terrain(t) and t != Terrain.MOUNTAIN


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func idx(x: int, y: int) -> int:
	return y * width + x


func generate(new_seed: int = 1503, new_preset: int = MapPreset.STANDARD) -> void:
	map_seed = new_seed
	preset = new_preset
	var dims: Vector2i = PRESET_DIMS.get(preset, Vector2i(72, 56))
	width = dims.x
	height = dims.y
	var count := width * height

	terrain = PackedInt32Array()
	terrain.resize(count)
	elevation = PackedFloat32Array()
	elevation.resize(count)
	island_id = PackedInt32Array()
	island_id.resize(count)
	building_id = PackedInt32Array()
	building_id.resize(count)
	building_id.fill(-1)
	has_road = PackedByteArray()
	has_road.resize(count)
	road_paved = PackedByteArray()
	road_paved.resize(count)
	wear = PackedFloat32Array()
	wear.resize(count)
	explored = PackedByteArray()
	explored.resize(count)
	has_fish_shoal = PackedByteArray()
	has_fish_shoal.resize(count)
	tree_species = PackedByteArray()
	tree_species.resize(count)
	tree_felled = PackedByteArray()
	tree_felled.resize(count)
	tree_regrow_timers.clear()

	_rng.seed = map_seed
	islands.clear()
	secrets.clear()

	var noise_shape := FastNoiseLite.new()
	noise_shape.seed = map_seed * 17 + 3
	noise_shape.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_shape.frequency = 0.065
	noise_shape.fractal_octaves = 4

	var noise_ridge := FastNoiseLite.new()
	noise_ridge.seed = map_seed * 31 + 11
	noise_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_ridge.frequency = 0.095
	noise_ridge.fractal_octaves = 3

	var noise_forest := FastNoiseLite.new()
	noise_forest.seed = map_seed * 47 + 29
	noise_forest.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_forest.frequency = 0.14
	noise_forest.fractal_octaves = 2

	var island_specs := _create_island_specs()
	islands = island_specs

	# Precompute cos/sin and bounding boxes for ultra-fast Continental (320x240) synthesis
	var spec_data: Array[Dictionary] = []
	for spec in island_specs:
		var c: Vector2 = spec["center"]
		var rx: float = spec["rx"]
		var ry: float = spec["ry"]
		var rot: float = spec["rot"]
		var max_r: float = maxf(rx, ry) * 2.1 + 8.0
		spec_data.append({
			"id": int(spec["id"]),
			"cx": c.x, "cy": c.y,
			"inv_rx": 1.0 / rx, "inv_ry": 1.0 / ry,
			"rx": rx, "ry": ry,
			"cos_r": cos(rot), "sin_r": sin(rot),
			"min_x": c.x - max_r, "max_x": c.x + max_r,
			"min_y": c.y - max_r, "max_y": c.y + max_r,
			"ridge_c": spec["ridge_center"],
			"inv_rr": 1.0 / maxf(0.1, float(spec["ridge_radius"])),
			"ridge_h": float(spec["ridge_height"]),
		})

	for y in range(height):
		var fy := float(y)
		for x in range(width):
			var fx := float(x)
			var i := y * width + x
			var best_h := -2.5
			var best_id := 0

			for sd in spec_data:
				if fx < float(sd["min_x"]) or fx > float(sd["max_x"]) or fy < float(sd["min_y"]) or fy > float(sd["max_y"]):
					continue
				var dx := fx - float(sd["cx"])
				var dy := fy - float(sd["cy"])
				var cr: float = sd["cos_r"]
				var sr: float = sd["sin_r"]
				var lx := (dx * cr - dy * sr) * float(sd["inv_rx"])
				var ly := (dx * sr + dy * cr) * float(sd["inv_ry"])
				var dist := sqrt(lx * lx + ly * ly)
				if dist > 2.05:
					continue

				var n := noise_shape.get_noise_2d(fx, fy) * 0.28
				var bay_carve := 0.0
				if int(sd["id"]) == 1:
					var bay_x := float(sd["cx"]) - float(sd["rx"]) * 0.72
					var bay_y := float(sd["cy"]) + float(sd["ry"]) * 0.12
					var bdx := fx - bay_x
					var bdy := fy - bay_y
					var bd := sqrt(bdx * bdx + bdy * bdy) / (float(sd["rx"]) * 0.42)
					if bd < 1.0:
						bay_carve = (1.0 - bd * bd) * 0.48
				var eff := dist + n + bay_carve

				var h: float
				if eff < 1.0:
					var t := clampf(1.0 - eff, 0.0, 1.0)
					h = 0.08 + pow(t, 0.72) * 1.15
					var rc: Vector2 = sd["ridge_c"]
					var rd := Vector2(fx, fy).distance_to(rc) * float(sd["inv_rr"])
					if rd < 1.0:
						var rt := cos(rd * PI * 0.5)
						var rn := 0.78 + 0.22 * noise_ridge.get_noise_2d(fx * 1.4, fy * 1.4)
						h += pow(rt, 1.55) * float(sd["ridge_h"]) * rn
				else:
					h = -clampf((eff - 1.0) * 3.1, 0.02, 2.5)

				if h > best_h:
					best_h = h
					best_id = int(sd["id"]) if h > 0.0 else 0

			elevation[i] = best_h
			island_id[i] = best_id

			if best_h <= -0.82:
				terrain[i] = Terrain.DEEP_WATER
			elif best_h <= 0.0:
				terrain[i] = Terrain.WATER
			elif best_h < 0.24:
				terrain[i] = Terrain.SAND
			elif best_h > 2.35:
				terrain[i] = Terrain.MOUNTAIN
			else:
				var fval := noise_forest.get_noise_2d(fx, fy)
				if fval > 0.14 and best_h < 2.1:
					terrain[i] = Terrain.FOREST
					if best_h > 1.45:
						tree_species[i] = 2
					elif fval < 0.26:
						tree_species[i] = 1
					else:
						tree_species[i] = 0
				else:
					terrain[i] = Terrain.GRASS

	_find_starter_hub_and_carve_terrace()
	_place_geological_deposits()
	_place_fish_shoals()
	_place_secrets()
	reveal_radius(float(starter_hub_tile.x), float(starter_hub_tile.y), 26.0)


func _create_island_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	# Island 1: Starter Island (Alderhaven)
	var main_c := Vector2(width * 0.36, height * 0.52) if preset == MapPreset.STANDARD else Vector2(width * 0.24, height * 0.50)
	var main_rx := clampf(width * 0.24, 15.5, 22.0)
	var main_ry := clampf(height * 0.30, 14.0, 20.0)
	specs.append({
		"id": 1,
		"name": ISLAND_NAMES[0],
		"center": main_c,
		"rx": main_rx,
		"ry": main_ry,
		"rot": -0.18,
		"ridge_center": main_c + Vector2(main_rx * 0.42, -main_ry * 0.36),
		"ridge_radius": main_rx * 0.44,
		"ridge_height": 2.95,
	})

	var target_count: int = PRESET_ISLAND_COUNTS.get(preset, 3)

	# Guaranteed well-framed anchors for Standard/Large + stratified placement for Huge/Grand/Continental
	var fixed_anchors := [
		Vector2(0.77, 0.27),
		Vector2(0.77, 0.75),
		Vector2(0.50, 0.20),
		Vector2(0.52, 0.81),
		Vector2(0.18, 0.18),
		Vector2(0.20, 0.84),
		Vector2(0.88, 0.50),
	]
	var max_rx := 11.2 if preset == MapPreset.STANDARD else 14.2
	var max_ry := 9.8 if preset == MapPreset.STANDARD else 12.6
	for k in range(mini(fixed_anchors.size(), target_count - 1)):
		var anchor: Vector2 = fixed_anchors[k]
		var jitter := Vector2(_rng.randf_range(-0.02, 0.02), _rng.randf_range(-0.02, 0.02))
		var c := Vector2((anchor.x + jitter.x) * width, (anchor.y + jitter.y) * height)
		var rx := _rng.randf_range(8.4, max_rx)
		var ry := _rng.randf_range(7.4, max_ry)
		if _island_fits(specs, c, rx, ry):
			specs.append(_make_island_spec(specs.size() + 1, c, rx, ry))

	# Fill remaining islands up to target_count via spatial candidate search
	var attempts := 0
	while specs.size() < target_count and attempts < target_count * 80:
		attempts += 1
		var shrink := 1.0 if attempts < target_count * 35 else 0.78
		var rx := _rng.randf_range(8.2, max_rx) * shrink
		var ry := _rng.randf_range(7.2, max_ry) * shrink
		var mx := rx + 2.5
		var my := ry + 2.5
		if float(width) <= mx * 2.0 or float(height) <= my * 2.0:
			break
		var c := Vector2(
			_rng.randf_range(mx, float(width) - mx),
			_rng.randf_range(my, float(height) - my)
		)
		if _island_fits(specs, c, rx, ry):
			specs.append(_make_island_spec(specs.size() + 1, c, rx, ry))

	return specs


func _island_fits(specs: Array[Dictionary], c: Vector2, rx: float, ry: float) -> bool:
	if c.x - rx < 2.0 or c.x + rx > float(width) - 2.0 or c.y - ry < 2.0 or c.y + ry > float(height) - 2.0:
		return false
	var r_avg := (rx + ry) * 0.5
	for prev in specs:
		var pr_avg := (float(prev["rx"]) + float(prev["ry"])) * 0.5
		var min_dist: float = (pr_avg + r_avg) * 0.96 + 3.2
		if c.distance_to(prev["center"]) < min_dist:
			return false
	return true


func _make_island_spec(iid: int, c: Vector2, rx: float, ry: float) -> Dictionary:
	return {
		"id": iid,
		"name": ISLAND_NAMES[(iid - 1) % ISLAND_NAMES.size()],
		"center": c,
		"rx": rx,
		"ry": ry,
		"rot": _rng.randf_range(-0.85, 0.85),
		"ridge_center": c + Vector2(_rng.randf_range(-rx * 0.3, rx * 0.3), _rng.randf_range(-ry * 0.3, ry * 0.3)),
		"ridge_radius": rx * 0.52,
		"ridge_height": _rng.randf_range(1.6, 2.75),
	}


func _find_starter_hub_and_carve_terrace() -> void:
	var main_c: Vector2 = islands[0]["center"]
	var best_score := -9999.0
	var best_tile := Vector2i(int(main_c.x) - 8, int(main_c.y))

	var min_x := maxi(6, int(main_c.x - 28.0))
	var max_x := mini(width - 6, int(main_c.x + 28.0))
	var min_y := maxi(6, int(main_c.y - 26.0))
	var max_y := mini(height - 6, int(main_c.y + 26.0))

	for y in range(min_y, max_y):
		for x in range(min_x, max_x):
			var i := idx(x, y)
			if island_id[i] != 1 or not is_buildable_land_terrain(terrain[i]):
				continue
			var adj_water := false
			var west_water := false
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					if in_bounds(x + dx, y + dy) and is_water_terrain(terrain[idx(x + dx, y + dy)]):
						adj_water = true
						if dx < 0:
							west_water = true
			if not adj_water:
				continue
			var flat_land := 0
			for dy in range(-5, 6):
				for dx in range(0, 9):
					if in_bounds(x + dx, y + dy):
						var ti := idx(x + dx, y + dy)
						if island_id[ti] == 1 and is_buildable_land_terrain(terrain[ti]) and elevation[ti] < 1.55:
							flat_land += 1
			var score := float(flat_land) + (25.0 if west_water else 0.0) - absf(float(y) - main_c.y) * 1.4
			if score > best_score:
				best_score = score
				best_tile = Vector2i(x, y)

	starter_hub_tile = best_tile

	for dy in range(-4, 5):
		for dx in range(-2, 10):
			var tx := best_tile.x + dx
			var ty := best_tile.y + dy
			if not in_bounds(tx, ty):
				continue
			var ti := idx(tx, ty)
			if island_id[ti] == 1 and terrain[ti] == Terrain.FOREST and Vector2(dx - 3, dy).length() < 4.5:
				terrain[ti] = Terrain.GRASS
			if island_id[ti] == 1 and elevation[ti] > 0.24 and elevation[ti] < 1.45:
				var d := Vector2(dx - 3.0, dy).length()
				if d < 8.0:
					var blend := clampf(1.0 - d / 8.0, 0.0, 1.0) * 0.45
					elevation[ti] = lerpf(elevation[ti], 0.62, blend)

	var best_water := Vector2i(maxi(2, best_tile.x - 4), best_tile.y)
	var best_wdist := 999.0
	for dy in range(-7, 8):
		for dx in range(-8, 4):
			var tx := best_tile.x + dx
			var ty := best_tile.y + dy
			if not in_bounds(tx, ty):
				continue
			if is_water_terrain(terrain[idx(tx, ty)]):
				var d := Vector2(dx, dy).length()
				if d >= 3.0 and d < best_wdist:
					best_wdist = d
					best_water = Vector2i(tx, ty)
	starter_ship_tile = best_water


func _place_geological_deposits() -> void:
	for spec in islands:
		var iid: int = spec["id"]
		var c: Vector2 = spec["center"]
		var rad := int(ceil(maxf(float(spec["rx"]), float(spec["ry"])) * 1.4)) + 4
		var ridge_c: Vector2 = spec["ridge_center"]
		var stone_placed := 0
		var iron_placed := 0
		var salt_placed := 0

		var candidates: Array[Vector2i] = []
		var x0 := maxi(3, int(c.x) - rad)
		var x1 := mini(width - 3, int(c.x) + rad)
		var y0 := maxi(3, int(c.y) - rad)
		var y1 := mini(height - 3, int(c.y) + rad)
		for y in range(y0, y1):
			for x in range(x0, x1):
				var i := idx(x, y)
				if island_id[i] != iid:
					continue
				if terrain[i] != Terrain.GRASS and terrain[i] != Terrain.FOREST:
					continue
				if iid == 1 and Vector2i(x, y).distance_to(starter_hub_tile) < 7.0:
					continue
				candidates.append(Vector2i(x, y))

		candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return Vector2(a).distance_to(ridge_c) < Vector2(b).distance_to(ridge_c)
		)

		for pos in candidates:
			var i := idx(pos.x, pos.y)
			var h := elevation[i]
			if iron_placed < 2 and h > 1.35 and h < 2.3:
				terrain[i] = Terrain.IRON_DEPOSIT
				iron_placed += 1
			elif stone_placed < 3 and h > 0.95 and h < 1.95:
				var far_enough := true
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						if in_bounds(pos.x + dx, pos.y + dy) and terrain[idx(pos.x + dx, pos.y + dy)] == Terrain.STONE_DEPOSIT:
							far_enough = false
				if far_enough:
					terrain[i] = Terrain.STONE_DEPOSIT
					stone_placed += 1

		candidates.reverse()
		for pos in candidates:
			if salt_placed >= 2:
				break
			var i := idx(pos.x, pos.y)
			if elevation[i] > 0.26 and elevation[i] < 0.72:
				if iid == 1 and Vector2i(pos.x, pos.y).distance_to(starter_hub_tile) < 10.0:
					continue
				terrain[i] = Terrain.SALT_DEPOSIT
				salt_placed += 1


func _place_fish_shoals() -> void:
	for y in range(2, height - 2):
		for x in range(2, width - 2):
			var i := idx(x, y)
			if terrain[i] != Terrain.WATER:
				continue
			if elevation[i] < -0.18 and elevation[i] > -0.78:
				if _rng.randf() < 0.042:
					has_fish_shoal[i] = 1


func _place_secrets() -> void:
	var secret_kinds := [
		{ "kind": "shipwreck", "name": "Weathered Caravel Wreck", "water": true, "gold": 220 },
		{ "kind": "ancient_ruins", "name": "Sunken Watch-Chapel", "water": false, "gold": 260 },
		{ "kind": "smuggler_cove", "name": "Smuggler's Salt Cove", "water": false, "gold": 190 },
		{ "kind": "fertile_spring", "name": "Clear Mineral Spring", "water": false, "gold": 160 },
	]
	var sid := 1
	for k in range(1, islands.size()):
		var spec := islands[k]
		var sk: Dictionary = secret_kinds[(k - 1) % secret_kinds.size()]
		var c: Vector2 = spec["center"]
		var chosen := Vector2i(int(c.x), int(c.y))
		for _try in range(40):
			var tx := clampi(int(c.x + _rng.randf_range(-10.0, 10.0)), 3, width - 4)
			var ty := clampi(int(c.y + _rng.randf_range(-10.0, 10.0)), 3, height - 4)
			var t := terrain[idx(tx, ty)]
			if sk["water"] and t == Terrain.WATER:
				chosen = Vector2i(tx, ty)
				break
			elif not sk["water"] and is_buildable_land_terrain(t):
				chosen = Vector2i(tx, ty)
				break
		secrets.append({
			"id": sid,
			"kind": sk["kind"],
			"name": sk["name"],
			"tile": chosen,
			"claimed": false,
			"gold_reward": sk["gold"],
		})
		sid += 1


func find_coastal_site(target_island_id: int, cx: float, cy: float, fp_w: int = 2, fp_h: int = 2) -> Vector2i:
	var best := Vector2i(int(cx), int(cy))
	var best_score := -99999.0
	var x0 := maxi(3, int(cx) - 22)
	var x1 := mini(width - fp_w - 2, int(cx) + 22)
	var y0 := maxi(3, int(cy) - 22)
	var y1 := mini(height - fp_h - 2, int(cy) + 22)
	for y in range(y0, y1):
		for x in range(x0, x1):
			var ok := true
			for dy in range(fp_h):
				for dx in range(fp_w):
					var ti := idx(x + dx, y + dy)
					if island_id[ti] != target_island_id or not is_buildable_land_terrain(terrain[ti]) or building_id[ti] >= 0:
						ok = false
						break
				if not ok:
					break
			if not ok or not is_adjacent_to_water(x, y, fp_w, fp_h):
				continue
			# Prefer sites with open flat interior behind them
			var inland := 0
			for dy in range(-4, 5):
				for dx in range(-4, 5):
					if in_bounds(x + dx, y + dy):
						var ti := idx(x + dx, y + dy)
						if island_id[ti] == target_island_id and is_buildable_land_terrain(terrain[ti]):
							inland += 1
			var score := float(inland) - Vector2(x, y).distance_to(Vector2(cx, cy)) * 0.4
			if score > best_score:
				best_score = score
				best = Vector2i(x, y)
	return best


func find_nearest_walkable_land(sx: int, sy: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d2 := 999999
	for r in range(0, 12):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if abs(dx) != r and abs(dy) != r:
					continue
				var tx := sx + dx
				var ty := sy + dy
				if not in_bounds(tx, ty):
					continue
				var ti := idx(tx, ty)
				if is_walkable_land_terrain(terrain[ti]) and building_id[ti] < 0:
					var d2 := dx * dx + dy * dy
					if d2 < best_d2:
						best_d2 = d2
						best = Vector2i(tx, ty)
		if best.x >= 0:
			return best
	return best


func find_water_near(tx: int, ty: int, min_dist: float = 1.5) -> Vector2i:
	var best := Vector2i(clampi(tx, 1, width - 2), clampi(ty, 1, height - 2))
	var best_d := 9999.0
	for dy in range(-9, 10):
		for dx in range(-9, 10):
			var wx := tx + dx
			var wy := ty + dy
			if not in_bounds(wx, wy):
				continue
			if is_water_terrain(terrain[idx(wx, wy)]):
				var d := Vector2(dx, dy).length()
				if d >= min_dist and d < best_d:
					best_d = d
					best = Vector2i(wx, wy)
	return best


func is_coastal_land(tx: int, ty: int) -> bool:
	if not in_bounds(tx, ty) or is_water_terrain(terrain[idx(tx, ty)]):
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if in_bounds(tx + d.x, ty + d.y) and is_water_terrain(terrain[idx(tx + d.x, ty + d.y)]):
			return true
	return false


func reveal_radius(cx: float, cy: float, radius: float) -> void:
	var r2 := radius * radius
	var min_x := maxi(0, int(floor(cx - radius)))
	var max_x := mini(width - 1, int(ceil(cx + radius)))
	var min_y := maxi(0, int(floor(cy - radius)))
	var max_y := mini(height - 1, int(ceil(cy + radius)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var dx := float(x) - cx
			var dy := float(y) - cy
			if dx * dx + dy * dy <= r2:
				explored[idx(x, y)] = 1


func sample_height(wx: float, wz: float) -> float:
	var fx := clampf(wx - 0.5, 0.0, float(width - 1) - 0.001)
	var fz := clampf(wz - 0.5, 0.0, float(height - 1) - 0.001)
	var x0 := int(floor(fx))
	var z0 := int(floor(fz))
	var x1 := mini(x0 + 1, width - 1)
	var z1 := mini(z0 + 1, height - 1)
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	var h00 := elevation[idx(x0, z0)]
	var h10 := elevation[idx(x1, z0)]
	var h01 := elevation[idx(x0, z1)]
	var h11 := elevation[idx(x1, z1)]
	var h0 := lerpf(h00, h10, tx)
	var h1 := lerpf(h01, h11, tx)
	return lerpf(h0, h1, tz)


func sample_normal(wx: float, wz: float) -> Vector3:
	var e := 0.35
	var hl := sample_height(wx - e, wz)
	var hr := sample_height(wx + e, wz)
	var hd := sample_height(wx, wz - e)
	var hu := sample_height(wx, wz + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


func mark_yard_wear(tx: int, ty: int, fp_w: int, fp_h: int, amount: float = 0.85) -> void:
	for dy in range(-1, fp_h + 1):
		for dx in range(-1, fp_w + 1):
			var x := tx + dx
			var y := ty + dy
			if not in_bounds(x, y):
				continue
			var i := idx(x, y)
			if is_water_terrain(terrain[i]):
				continue
			var inside := dx >= 0 and dx < fp_w and dy >= 0 and dy < fp_h
			var w := amount if inside else amount * 0.42
			wear[i] = clampf(maxf(wear[i], w), 0.0, 1.0)


func is_adjacent_to_water(tx: int, ty: int, fp_w: int, fp_h: int) -> bool:
	for dy in range(-1, fp_h + 1):
		for dx in range(-1, fp_w + 1):
			if dx >= 0 and dx < fp_w and dy >= 0 and dy < fp_h:
				continue
			var x := tx + dx
			var y := ty + dy
			if in_bounds(x, y) and is_water_terrain(terrain[idx(x, y)]):
				return true
	return false


func find_nearby_terrain(cx: float, cy: float, tag: String, radius: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d2 := radius * radius
	var min_x := maxi(0, int(floor(cx - radius)))
	var max_x := mini(width - 1, int(ceil(cx + radius)))
	var min_y := maxi(0, int(floor(cy - radius)))
	var max_y := mini(height - 1, int(ceil(cy + radius)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var i := idx(x, y)
			if terrain_tag(terrain[i]) == tag:
				if tag == "forest" and tree_felled[i] == 1:
					continue
				var dx := float(x) + 0.5 - cx
				var dy := float(y) + 0.5 - cy
				var d2 := dx * dx + dy * dy
				if d2 <= best_d2:
					best_d2 = d2
					best = Vector2i(x, y)
	return best


func serialize_deltas() -> Dictionary:
	var roads: Array = []
	var felled: Array = []
	for i in range(width * height):
		if has_road[i] == 1:
			roads.append([i % width, i / width, road_paved[i]])
		if tree_felled[i] == 1:
			felled.append([i % width, i / width])
	var claimed_secrets: Array = []
	for s in secrets:
		if bool(s["claimed"]):
			claimed_secrets.append(int(s["id"]))
	return {
		"seed": map_seed,
		"preset": preset,
		"roads": roads,
		"felled": felled,
		"claimed_secrets": claimed_secrets,
	}
