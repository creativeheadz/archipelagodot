class_name MaterialLibrary
extends RefCounted
## Deterministic procedural PBR surface material library (Design Bible Section 5 & Section 8).
## Painted warm tones (within ~15% internal tonal band, zero noisy speckle),
## world-scaled triplanar UVs so bricks/shingles/planks stay uniform size on every part!

var materials: Dictionary = {} # key -> StandardMaterial3D
var _accent_cache: Dictionary = {}
var _emissive_window_mat: StandardMaterial3D
var _lantern_glow_mat: StandardMaterial3D
var _metal_iron_mat: StandardMaterial3D
var _metal_brass_mat: StandardMaterial3D
var _metal_steel_mat: StandardMaterial3D
var _verdigris_mat: StandardMaterial3D
var _solar_slate_mat: StandardMaterial3D
var _canvas_sail_mat: StandardMaterial3D


func build_all() -> void:
	materials.clear()
	_accent_cache.clear()

	# Walls (painted plaster & brick, high roughness, world-triplanar!)
	materials["plaster_lime"] = _make_plaster(Palette.LIME_PLASTER, 11)
	materials["plaster_aged"] = _make_plaster(Palette.AGED_PLASTER, 23)
	materials["plaster_ochre"] = _make_plaster(Palette.OCHRE_WASH, 37)
	materials["plaster_rose"] = _make_plaster(Palette.ROSE_WASH, 41)
	materials["brick"] = _make_brick(Palette.BRICK, Palette.DARK_BRICK, 53)
	materials["brick_dark"] = _make_brick(Palette.DARK_BRICK, Color("#5A3025"), 67)
	materials["fieldstone"] = _make_stone(Palette.FIELDSTONE, 71, 0.16)
	materials["ashlar"] = _make_stone(Palette.ASHLAR, 83, 0.22)

	# Timber
	materials["timber_fresh"] = _make_planks(Palette.FRESH_OAK, 97)
	materials["timber_oak"] = _make_planks(Palette.WEATHERED_OAK, 103)
	materials["timber_tarred"] = _make_planks(Palette.TARRED, 109)
	materials["timber_silver"] = _make_planks(Palette.SILVERED_BOARDS, 113)
	materials["log_wall"] = _make_logs(Palette.WEATHERED_OAK, Palette.FRESH_OAK, 127)

	# Roofs
	materials["roof_thatch"] = _make_thatch(Palette.AGED_THATCH, Palette.THATCH, 131)
	materials["roof_thatch_new"] = _make_thatch(Palette.THATCH, Palette.AGED_THATCH, 139)
	materials["roof_clay"] = _make_tiles(Palette.CLAY_TILE, Palette.AGED_TILE, 149)
	materials["roof_clay_aged"] = _make_tiles(Palette.AGED_TILE, Palette.DARK_TILE, 157)
	materials["roof_slate"] = _make_tiles(Palette.SLATE, Color("#46505A"), 163)
	materials["roof_shingle"] = _make_tiles(Palette.WOOD_SHINGLE, Palette.WEATHERED_OAK, 173)

	# Special & Metals
	_verdigris_mat = _make_flat_pbr(Palette.VERDIGRIS, 0.62, 0.22)
	materials["verdigris"] = _verdigris_mat

	_metal_iron_mat = _make_flat_pbr(Palette.IRON, 0.56, 0.65)
	materials["iron"] = _metal_iron_mat

	_metal_brass_mat = _make_flat_pbr(Palette.BRASS, 0.34, 0.78)
	materials["brass"] = _metal_brass_mat

	_metal_steel_mat = _make_flat_pbr(Palette.STEEL, 0.38, 0.72)
	materials["steel"] = _metal_steel_mat

	_solar_slate_mat = _make_solar_slate()
	materials["solar_slate"] = _solar_slate_mat

	_canvas_sail_mat = _make_canvas(Color("#ECE3CE"))
	materials["canvas"] = _canvas_sail_mat

	# Emissive windows & brass lanterns (dynamically brightened at dusk & night!)
	_emissive_window_mat = StandardMaterial3D.new()
	_emissive_window_mat.albedo_color = Color("#46423D")
	_emissive_window_mat.roughness = 0.22
	_emissive_window_mat.metallic = 0.1
	_emissive_window_mat.emission_enabled = true
	_emissive_window_mat.emission = Palette.WINDOW_GLOW
	_emissive_window_mat.emission_energy_multiplier = 0.25
	materials["window"] = _emissive_window_mat

	_lantern_glow_mat = StandardMaterial3D.new()
	_lantern_glow_mat.albedo_color = Color("#E8C589")
	_lantern_glow_mat.roughness = 0.25
	_lantern_glow_mat.emission_enabled = true
	_lantern_glow_mat.emission = Palette.WINDOW_GLOW
	_lantern_glow_mat.emission_energy_multiplier = 0.6
	materials["lantern_glass"] = _lantern_glow_mat

	# Hay / crops / dirt yard / cloth
	materials["straw"] = _make_thatch(Palette.STRAW, Palette.THATCH, 181)
	materials["dirt"] = _make_plaster(Palette.LOAM, 191)
	materials["cobble"] = _make_stone(Palette.COBBLE, 197, 0.10)
	materials["soil"] = _make_plaster(Color("#6A5138"), 211)
	materials["crop_green"] = _make_flat_pbr(Palette.LEAF, 0.88, 0.0)
	materials["wool_white"] = _make_flat_pbr(Color("#E6DEC8"), 0.94, 0.0)
	materials["salt_pile"] = _make_flat_pbr(Color("#DFE5E3"), 0.72, 0.0)
	materials["coal_dark"] = _make_flat_pbr(Color("#2D2A29"), 0.94, 0.0)
	materials["ember_glow"] = _make_emissive(Color("#E8742C"), 2.4)


func get_mat(key: String) -> StandardMaterial3D:
	return materials.get(key, materials["plaster_lime"])


func get_accent_mat(col: Color) -> StandardMaterial3D:
	var k := col.to_html(false)
	if _accent_cache.has(k):
		return _accent_cache[k]
	var m := _make_canvas(col)
	_accent_cache[k] = m
	return m


func set_dusk_glow(window_energy: float, lantern_energy: float) -> void:
	if _emissive_window_mat != null:
		_emissive_window_mat.emission_energy_multiplier = window_energy
	if _lantern_glow_mat != null:
		_lantern_glow_mat.emission_energy_multiplier = lantern_energy


func _make_flat_pbr(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = true
	return m


func _make_emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func _wrap_triplanar(alb_img: Image, nrm_img: Image, rough: float, uv_scale: float = 0.55) -> StandardMaterial3D:
	alb_img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(alb_img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	if nrm_img != null:
		nrm_img.generate_mipmaps()
		m.normal_enabled = true
		m.normal_texture = ImageTexture.create_from_image(nrm_img)
		m.normal_scale = 0.65
	m.roughness = rough
	m.metallic = 0.0
	m.vertex_color_use_as_albedo = true
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _height_to_normal(heights: PackedFloat32Array, sz: int, strength: float = 2.0) -> Image:
	var nrm := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	for y in range(sz):
		var ym := (y - 1 + sz) % sz
		var yp := (y + 1) % sz
		for x in range(sz):
			var xm := (x - 1 + sz) % sz
			var xp := (x + 1) % sz
			var dx := (heights[y * sz + xp] - heights[y * sz + xm]) * strength
			var dy := (heights[yp * sz + x] - heights[ym * sz + x]) * strength
			var n := Vector3(-dx, -dy, 1.0).normalized()
			nrm.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	return nrm


func _hash2(x: int, y: int, s: int) -> float:
	var n := (x * 374761393 + y * 668265263 + s * 1442695041) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float((n ^ (n >> 16)) & 0xffff) / 65535.0


func _tile_noise(u: float, v: float, period: int, s: int) -> float:
	var x := u * float(period)
	var y := v * float(period)
	var x0 := int(floor(x)) % period
	var y0 := int(floor(y)) % period
	var x1 := (x0 + 1) % period
	var y1 := (y0 + 1) % period
	var fx: float = x - floor(x)
	var fy: float = y - floor(y)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := _hash2(x0, y0, s)
	var b := _hash2(x1, y0, s)
	var c := _hash2(x0, y1, s)
	var d := _hash2(x1, y1, s)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


func _make_plaster(base: Color, seed_val: int) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	for y in range(sz):
		for x in range(sz):
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var n := _tile_noise(u, v, 6, seed_val) * 0.65 + _tile_noise(u, v, 14, seed_val + 7) * 0.35
			var shade := 0.93 + n * 0.13 # <= 15% tonal variation, painted look!
			hmap[y * sz + x] = n
			img.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade))
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 0.9), 0.92, 0.65)


func _make_planks(base: Color, seed_val: int) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	var boards := 8
	for y in range(sz):
		var by := int(y * boards / sz)
		var local_y := fmod(float(y) * float(boards) / float(sz), 1.0)
		var seam := 1.0 if (local_y < 0.08 or local_y > 0.94) else 0.0
		var board_tone := 0.91 + _hash2(by, 3, seed_val) * 0.16
		for x in range(sz):
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var grain := _tile_noise(u * 0.5, v * 3.0, 12, seed_val + 5)
			var shade := board_tone * (0.94 + grain * 0.10) * (0.72 if seam > 0.5 else 1.0)
			hmap[y * sz + x] = 0.2 if seam > 0.5 else (0.75 + grain * 0.25)
			img.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade))
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 1.5), 0.88, 0.9)


func _make_logs(dark_col: Color, light_col: Color, seed_val: int) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	var logs := 6
	for y in range(sz):
		var ly := fmod(float(y) * float(logs) / float(sz), 1.0)
		var round_prof := sin(ly * PI)
		var log_id := int(y * logs / sz)
		var tone := 0.90 + _hash2(log_id, 9, seed_val) * 0.16
		for x in range(sz):
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var bark := _tile_noise(u, v * 2.0, 10, seed_val)
			var c := dark_col.lerp(light_col, clampf(round_prof * 0.65 + bark * 0.2, 0.0, 1.0)) * tone
			if round_prof < 0.18:
				c *= 0.62
			hmap[y * sz + x] = round_prof
			img.set_pixel(x, y, c)
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 2.2), 0.90, 0.85)


func _make_brick(brick_col: Color, dark_col: Color, seed_val: int) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	var rows := 12
	var cols := 6
	var mortar := Color("#ABA292")
	for y in range(sz):
		var row := int(y * rows / sz)
		var fy := fmod(float(y) * float(rows) / float(sz), 1.0)
		var offset := 0.5 if (row % 2 == 1) else 0.0
		for x in range(sz):
			var fx_raw := float(x) * float(cols) / float(sz) + offset
			var col_i := int(floor(fx_raw)) % cols
			var fx := fmod(fx_raw, 1.0)
			var is_mortar := fy < 0.12 or fx < 0.08
			if is_mortar:
				img.set_pixel(x, y, mortar)
				hmap[y * sz + x] = 0.25
			else:
				var h := _hash2(col_i, row, seed_val)
				var c := brick_col.lerp(dark_col, h * 0.45) * (0.94 + h * 0.12)
				img.set_pixel(x, y, c)
				hmap[y * sz + x] = 0.82 + h * 0.12
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 1.8), 0.90, 0.95)


func _make_stone(stone_col: Color, seed_val: int, block_scale: float) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	var rows := 8
	var cols := 5
	var mortar := stone_col * 0.72
	for y in range(sz):
		var row := int(y * rows / sz)
		var fy := fmod(float(y) * float(rows) / float(sz), 1.0)
		var off := 0.45 if (row % 2 == 1) else 0.0
		for x in range(sz):
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var n := _tile_noise(u, v, 8, seed_val + 11)
			var fx_r := float(x) * float(cols) / float(sz) + off + (n - 0.5) * 0.12
			var ci := int(floor(fx_r)) % cols
			var fx := fmod(fx_r + 10.0, 1.0)
			if fy < 0.10 or fx < 0.08:
				img.set_pixel(x, y, mortar)
				hmap[y * sz + x] = 0.22
			else:
				var h := _hash2(ci, row, seed_val)
				var shade := 0.88 + h * 0.20 + (n - 0.5) * 0.08
				img.set_pixel(x, y, Color(stone_col.r * shade, stone_col.g * shade, stone_col.b * shade))
				hmap[y * sz + x] = 0.78 + n * 0.2
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 1.9), 0.91, 0.85 + block_scale)


func _make_tiles(tile_a: Color, tile_b: Color, seed_val: int) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	var rows := 12
	var cols := 8
	for y in range(sz):
		var row := int(y * rows / sz)
		var fy := fmod(float(y) * float(rows) / float(sz), 1.0)
		var off := 0.5 if (row % 2 == 1) else 0.0
		for x in range(sz):
			var fx_r := float(x) * float(cols) / float(sz) + off
			var ci := int(floor(fx_r)) % cols
			var fx := fmod(fx_r, 1.0)
			var h := _hash2(ci, row, seed_val)
			var c := tile_a.lerp(tile_b, h * 0.65)
			# Soft overlap shadow at bottom of each course (painted clay tiles)
			var lip := smoothstep(0.0, 0.22, fy)
			var side := smoothstep(0.0, 0.12, fx) * smoothstep(0.0, 0.12, 1.0 - fx)
			var shade := (0.76 + 0.24 * lip) * (0.90 + 0.10 * side)
			img.set_pixel(x, y, Color(c.r * shade, c.g * shade, c.b * shade))
			hmap[y * sz + x] = 0.35 + fy * 0.65
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 2.0), 0.86, 1.05)


func _make_thatch(base: Color, light: Color, seed_val: int) -> StandardMaterial3D:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	for y in range(sz):
		var layer := fmod(float(y) * 5.0 / float(sz), 1.0)
		var ridge := 0.84 + 0.16 * smoothstep(0.0, 0.25, layer)
		for x in range(sz):
			var u := float(x) / float(sz)
			var v := float(y) / float(sz)
			var straw := _tile_noise(u * 4.0, v * 0.6, 12, seed_val)
			var c := base.lerp(light, straw * 0.55) * ridge
			img.set_pixel(x, y, c)
			hmap[y * sz + x] = straw * 0.6 + layer * 0.4
	return _wrap_triplanar(img, _height_to_normal(hmap, sz, 1.7), 0.95, 1.0)


func _make_solar_slate() -> StandardMaterial3D:
	# Design Bible Section 10: solar slates on the same steep roofs, NEVER bright cyan sci-fi boxes!
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var hmap := PackedFloat32Array()
	hmap.resize(sz * sz)
	var cell := Color("#334455")
	var frame := Palette.SLATE
	for y in range(sz):
		var fy := fmod(float(y) * 6.0 / float(sz), 1.0)
		for x in range(sz):
			var fx := fmod(float(x) * 6.0 / float(sz), 1.0)
			if fx < 0.08 or fy < 0.08:
				img.set_pixel(x, y, frame)
				hmap[y * sz + x] = 0.85
			else:
				var glint := 0.94 + 0.10 * sin(fx * PI) * sin(fy * PI)
				img.set_pixel(x, y, Color(cell.r * glint, cell.g * glint, cell.b * glint))
				hmap[y * sz + x] = 0.55
	var m := _wrap_triplanar(img, _height_to_normal(hmap, sz, 1.2), 0.34, 1.0)
	m.metallic = 0.25
	return m


func _make_canvas(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.88
	m.metallic = 0.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	return m
