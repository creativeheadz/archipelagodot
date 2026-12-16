class_name WorldMap
extends RefCounted
## Deterministic sculpted island archipelago generator.
## Follows Design Bible Section 11 & 12:
## - Organic varied island shapes (crescent bay, ridge spine, gentle hills, wide sandy coves)
## - Mountains are smooth sculpted geological ridges, NEVER cone props
## - Continuous heightfield for smooth terrain mesh + sub-tile ground sampling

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
	STANDARD, # 72x56 · 3 Islands
	LARGE,    # 112x84 · 6 Islands
	HUGE,     # 144x108 · 10 Islands
}

const PRESET_DIMS := {
	MapPreset.STANDARD: Vector2i(72, 56),
	MapPreset.LARGE: Vector2i(112, 84),
	MapPreset.HUGE: Vector2i(144, 108),
}

const PRESET_LABELS := {
	MapPreset.STANDARD: "Standard (72×56 · 3 Islands)",
	MapPreset.LARGE: "Large (112×84 · 6 Islands)",
	MapPreset.HUGE: "Huge (144×108 · 10 Islands)",
}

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

var starter_hub_tile: Vector2i = Vector2i(24, 28)
var starter_ship_tile: Vector2i = Vector2i(18, 28)
var islands: Array[Dictionary] = []    # { id, center, radius, name }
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

	# Place island specs: Island 1 is always a rich crescent-bay main island on the west-center
	var island_specs := _create_island_specs()
	islands = island_specs

	# Compute smooth continuous heightfield
	for y in range(height):
		for x in range(width):
			var i := idx(x, y)
			var best_h := -2.6
			var best_id := 0
			var best_ridge := 0.0

			for spec in island_specs:
				var c: Vector2 = spec["center"]
				var rx: float = spec["rx"]
				var ry: float = spec["ry"]
				var rot: float = spec["rot"]
				var dx := float(x) - c.x
				var dy := float(y) - c.y
				var lx := dx * cos(rot) - dy * sin(rot)
				var ly := dx * sin(rot) + dy * cos(rot)
				var dist := sqrt((lx / rx) * (lx / rx) + (ly / ry) * (ly / ry))

				# Organic coastline deformation + gentle crescent bay carved on the western shore of island 1
				var n := noise_shape.get_noise_2d(float(x), float(y)) * 0.28
				var bay_carve := 0.0
				if spec["id"] == 1:
					var bay_pos := Vector2(c.x - rx * 0.72, c.y + ry * 0.12)
					var bd := Vector2(x, y).distance_to(bay_pos) / (rx * 0.42)
					if bd < 1.0:
						bay_carve = (1.0 - bd * bd) * 0.48
				var eff := dist + n + bay_carve

				# Height curve: seabed (-2.4) -> smooth shallow shelf -> beach -> rolling meadow -> ridge hill
				var h: float
				if eff < 1.0:
					var t := clampf(1.0 - eff, 0.0, 1.0)
					# Smooth meadow plateau around 0.55..1.15 so town streets feel naturally terraced,
					# with a distinct geological ridge shoulder on the far/north side of the island
					h = 0.08 + pow(t, 0.72) * 1.15
					var ridge_center: Vector2 = spec["ridge_center"]
					var ridge_r: float = spec["ridge_radius"]
					var rd := Vector2(x, y).distance_to(ridge_center) / ridge_r
					if rd < 1.0:
						var rt := cos(rd * PI * 0.5)
						var rn := 0.78 + 0.22 * noise_ridge.get_noise_2d(float(x) * 1.4, float(y) * 1.4)
						var r_boost := pow(rt, 1.55) * float(spec["ridge_height"]) * rn
						h += r_boost
						best_ridge = maxf(best_ridge, r_boost)
				else:
					var sea_d := eff - 1.0
					h = -clampf(sea_d * 3.1, 0.02, 2.5)

				if h > best_h:
					best_h = h
					best_id = spec["id"] if h > 0.0 else 0

			elevation[i] = best_h
			island_id[i] = best_id

			# Classify base terrain from sculpted elevation
			if best_h <= -0.82:
				terrain[i] = Terrain.DEEP_WATER
			elif best_h <= 0.0:
				terrain[i] = Terrain.WATER
			elif best_h < 0.24:
				terrain[i] = Terrain.SAND
			elif best_h > 2.35:
				terrain[i] = Terrain.MOUNTAIN
			else:
				var fval := noise_forest.get_noise_2d(float(x), float(y))
				if fval > 0.14 and best_h < 2.1:
					terrain[i] = Terrain.FOREST
					# Species distribution: pine higher up, birch at edges, broadleaf oak in sheltered woods
					if best_h > 1.45:
						tree_species[i] = 2
					elif fval < 0.26:
						tree_species[i] = 1
					else:
						tree_species[i] = 0
				else:
					terrain[i] = Terrain.GRASS

	# Flatten gentle town terrace on Island 1 near the western crescent bay so the harbor town sits naturally
	_find_starter_hub_and_carve_terrace()

	# Place geological deposits (stone outcrops, iron veins near ridges, salt flats near sheltered shores)
	_place_geological_deposits()

	# Place offshore fish shoals in coastal waters
	_place_fish_shoals()

	# Place discoverable archipelago secrets on outer islands & shoals
	_place_secrets()

	# Reveal starter island
	reveal_radius(float(starter_hub_tile.x), float(starter_hub_tile.y), 26.0)


func _create_island_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var names := [
		"Alderhaven", "Brineholm", "Galewatch", "Oakhaven",
		"Saltholm", "Cairnreach", "Larkspur Cay", "Windward Holm",
		"Kestrel Rock", "Amber Shoal",
	]
	# Island 1: Starter Island (generous, scenic harbor bay + northern limestone ridge)
	var main_c := Vector2(width * 0.36, height * 0.52)
	var main_rx := clampf(width * 0.24, 15.0, 22.0)
	var main_ry := clampf(height * 0.30, 14.0, 20.0)
	specs.append({
		"id": 1,
		"name": names[0],
		"center": main_c,
		"rx": main_rx,
		"ry": main_ry,
		"rot": -0.18,
		"ridge_center": main_c + Vector2(main_rx * 0.42, -main_ry * 0.36),
		"ridge_radius": main_rx * 0.44,
		"ridge_height": 2.95,
	})

	var target_count := 3
	if preset == MapPreset.LARGE:
		target_count = 6
	elif preset == MapPreset.HUGE:
		target_count = 10

	# Secondary islands arranged gracefully across the archipelago sea
	var fixed_anchors := [
		Vector2(0.76, 0.28),
		Vector2(0.78, 0.75),
		Vector2(0.20, 0.18),
		Vector2(0.52, 0.16),
		Vector2(0.22, 0.84),
		Vector2(0.55, 0.84),
		Vector2(0.88, 0.50),
		Vector2(0.12, 0.52),
		Vector2(0.45, 0.44),
	]
	for k in range(1, target_count):
		var anchor: Vector2 = fixed_anchors[(k - 1) % fixed_anchors.size()]
		var jitter := Vector2(_rng.randf_range(-0.04, 0.04), _rng.randf_range(-0.04, 0.04))
		var c := Vector2((anchor.x + jitter.x) * width, (anchor.y + jitter.y) * height)
		var rx := _rng.randf_range(8.5, 13.5)
		var ry := _rng.randf_range(7.5, 12.0)
		var ok := true
		for prev in specs:
			var min_dist: float = maxf(prev["rx"], prev["ry"]) + maxf(rx, ry) + 5.5
			if c.distance_to(prev["center"]) < min_dist:
				ok = false
				break
		if not ok:
			continue
		specs.append({
			"id": specs.size() + 1,
			"name": names[specs.size() % names.size()],
			"center": c,
			"rx": rx,
			"ry": ry,
			"rot": _rng.randf_range(-0.8, 0.8),
			"ridge_center": c + Vector2(_rng.randf_range(-rx * 0.3, rx * 0.3), _rng.randf_range(-ry * 0.3, ry * 0.3)),
			"ridge_radius": rx * 0.52,
			"ridge_height": _rng.randf_range(1.6, 2.8),
		})
	return specs


func _find_starter_hub_and_carve_terrace() -> void:
	var main_c: Vector2 = islands[0]["center"]
	var best_score := -9999.0
	var best_tile := Vector2i(int(main_c.x) - 8, int(main_c.y))

	for y in range(6, height - 6):
		for x in range(6, width - 6):
			var i := idx(x, y)
			if island_id[i] != 1:
				continue
			if not is_buildable_land_terrain(terrain[i]):
				continue
			# Must be coastal (water adjacent to west or south-west) with generous flat land to east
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

			# Score flat buildable land within 7 tiles inland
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

	# Clear trees right at the landing harbor & gently smooth the coastal building meadow
	for dy in range(-4, 5):
		for dx in range(-2, 10):
			var tx := best_tile.x + dx
			var ty := best_tile.y + dy
			if not in_bounds(tx, ty):
				continue
			var ti := idx(tx, ty)
			if island_id[ti] == 1 and terrain[ti] == Terrain.FOREST and Vector2(dx - 3, dy).length() < 4.5:
				terrain[ti] = Terrain.GRASS
			# Keep town build area gently sloped rather than choppy
			if island_id[ti] == 1 and elevation[ti] > 0.24 and elevation[ti] < 1.45:
				var d := Vector2(dx - 3.0, dy).length()
				if d < 8.0:
					var blend := clampf(1.0 - d / 8.0, 0.0, 1.0) * 0.45
					elevation[ti] = lerpf(elevation[ti], 0.62, blend)

	# Find clear coastal water tile near hub for starter Cog ship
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
		var ridge_c: Vector2 = spec["ridge_center"]
		var stone_placed := 0
		var iron_placed := 0
		var salt_placed := 0

		# Scan island tiles near ridge shoulders for Stone & Iron, and sheltered shores for Salt
		var candidates: Array[Vector2i] = []
		for y in range(3, height - 3):
			for x in range(3, width - 3):
				var i := idx(x, y)
				if island_id[i] != iid:
					continue
				if terrain[i] != Terrain.GRASS and terrain[i] != Terrain.FOREST:
					continue
				if iid == 1 and Vector2i(x, y).distance_to(starter_hub_tile) < 7.0:
					continue
				candidates.append(Vector2i(x, y))

		# Sort by distance to ridge for stone & iron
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

		# Salt flat near low elevation on opposite side of island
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
				if _rng.randf() < 0.045:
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
	## Smooth bilinear ground elevation sample at continuous world coordinates (wx, wz).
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
	return {
		"seed": map_seed,
		"preset": preset,
		"roads": roads,
		"felled": felled,
	}
