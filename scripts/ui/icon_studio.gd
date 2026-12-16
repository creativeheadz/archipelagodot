class_name IconStudio
extends Node
## Design Bible Section 15 — Unified Icon Family:
## 1. Flat painted emblem icons on parchment roundels for every resource good.
## 2. Live 3D-rendered thumbnails of the REAL BuildingBuilder models via an offscreen SubViewport,
##    so UI build cards and 3D silhouettes can never drift!

var goods_icons: Dictionary = {}       # res_id -> ImageTexture
var building_icons: Dictionary = {}    # def_id -> ImageTexture

var _vp: SubViewport
var _cam: Camera3D
var _stage: Node3D
var _builder: BuildingBuilder
var _registry: PackRegistry
var _render_queue: Array[String] = []
var _wait_frames: int = 0
var _active_def_id: String = ""

signal building_icon_ready(def_id: String, tex: ImageTexture)


func setup(mat_lib: MaterialLibrary, registry: PackRegistry) -> void:
	_registry = registry
	_builder = BuildingBuilder.new()
	_builder.setup(mat_lib, null)
	_build_goods_icons()
	_setup_subviewport()


func queue_all_building_icons() -> void:
	_render_queue.clear()
	# Prioritize visible Infra & Housing cards first so they appear immediately!
	var priority := ["road", "paved_road", "warehouse", "marketplace", "solar_plant", "pioneer_house"]
	for bid in priority:
		if _registry.buildings.has(bid) and not building_icons.has(bid):
			_render_queue.append(bid)
	for bid in _registry.building_order:
		if not building_icons.has(bid) and not _render_queue.has(bid):
			_render_queue.append(bid)


func get_good_icon(res_id: String) -> ImageTexture:
	return goods_icons.get(res_id, goods_icons.get("gold"))


func get_building_icon(def_id: String) -> ImageTexture:
	return building_icons.get(def_id, null)


func _setup_subviewport() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(112, 84)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.msaa_3d = Viewport.MSAA_2X
	add_child(_vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.13, 0.09, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#B8CBE0")
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 42.0, 0.0)
	sun.light_color = Color("#FFE3B5")
	sun.light_energy = 1.9
	_vp.add_child(sun)

	_cam = Camera3D.new()
	_cam.fov = 26.0
	_vp.add_child(_cam)
	_cam.look_at_from_position(Vector3(3.6, 3.3, 4.2), Vector3(0.0, 0.85, 0.0), Vector3.UP)

	_stage = Node3D.new()
	_vp.add_child(_stage)


func _process(_delta: float) -> void:
	if _active_def_id.is_empty():
		if _render_queue.is_empty():
			return
		_active_def_id = _render_queue.pop_front()
		_prepare_stage_for(_active_def_id)
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_wait_frames = 2
		return

	_wait_frames -= 1
	if _wait_frames <= 0:
		var img := _vp.get_texture().get_image()
		if img != null and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			building_icons[_active_def_id] = tex
			building_icon_ready.emit(_active_def_id, tex)
		_active_def_id = ""
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _prepare_stage_for(def_id: String) -> void:
	for c in _stage.get_children():
		c.queue_free()

	var def: Dictionary = _registry.buildings.get(def_id, {})
	if str(def.get("archetype", "")) == "road":
		# Render a neat road swatch tile for Dirt Road / Cobbled Road
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.5, 0.14, 1.5)
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Palette.COBBLE if bool(def.get("paved", false)) else Palette.DRY_PATH
		mat.roughness = 0.9
		mi.material_override = mat
		_stage.add_child(mi)
		_cam.position = Vector3(2.4, 2.5, 2.8)
		_cam.look_at(Vector3(0.0, 0.1, 0.0), Vector3.UP)
		return

	var fake_b := { "id": 0, "def_id": def_id, "variant": 0, "tier_id": "settlers" }
	var node := _builder.build_building_node(fake_b, def, false)
	_stage.add_child(node)

	var span := maxf(float(def.get("fp_w", 2)), float(def.get("fp_h", 2)))
	var dist := 2.4 + span * 1.45
	var focus_y := 0.85
	if def_id == "chapel" or def_id == "watchtower" or def_id == "data_tower":
		dist += 1.4
		focus_y = 1.25
	_cam.position = Vector3(dist * 0.72, dist * 0.68, dist * 0.82)
	_cam.look_at(Vector3(0.0, focus_y, 0.0), Vector3.UP)


# ---------------------------------------------------------------------------
# Procedural 2D Parchment-Roundel Goods Emblems
# ---------------------------------------------------------------------------

func _build_goods_icons() -> void:
	goods_icons.clear()
	goods_icons["gold"] = _paint_roundel(Palette.UI_BRASS_BRIGHT, Palette.BRASS, "coin")
	for rid in _registry.resource_order:
		var rdef: Dictionary = _registry.resources[rid]
		var rc = rdef.get("color", [0.7, 0.6, 0.5])
		var col := Color(float(rc[0]), float(rc[1]), float(rc[2])) if (rc is Array and rc.size() >= 3) else Palette.BRASS
		# Gently mute saturation so emblems match the parchment-and-brass palette
		col = col.lerp(Palette.UI_PARCHMENT, 0.14)
		var shape := "crate"
		match rid:
			"wood": shape = "log"
			"stone", "bricks": shape = "block"
			"tools": shape = "hammer"
			"fish": shape = "fish"
			"meat": shape = "meat"
			"wool", "cloth": shape = "cloth"
			"hops", "alcohol": shape = "mug"
			"charcoal", "iron_ore", "iron", "steel": shape = "ingot"
			"brine", "salt": shape = "crystal"
			"manuscripts": shape = "scroll"
			_: shape = "gem"
		goods_icons[rid] = _paint_roundel(col, Palette.WEATHERED_OAK, shape)


func _paint_roundel(fg: Color, rim: Color, shape: String) -> ImageTexture:
	var sz := 36
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(sz * 0.5, sz * 0.5)
	var r := sz * 0.45

	for y in range(sz):
		for x in range(sz):
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(c)
			if d <= r:
				if d >= r - 2.2:
					img.set_pixel(x, y, rim)
				else:
					img.set_pixel(x, y, Color("#DED1B4"))

	# Draw clean centered silhouette emblem
	for y in range(sz):
		for x in range(sz):
			var u := (float(x) + 0.5 - c.x) / (r * 0.72)
			var v := (float(y) + 0.5 - c.y) / (r * 0.72)
			var hit := false
			match shape:
				"coin":
					hit = (u * u + v * v) < 0.68
				"log":
					hit = absf(v) < 0.34 and absf(u) < 0.78
				"block":
					hit = absf(u) < 0.68 and absf(v) < 0.50
				"hammer":
					hit = (absf(u) < 0.16 and v > -0.25 and v < 0.78) or (absf(u) < 0.62 and v > -0.65 and v < -0.18)
				"fish":
					hit = ((u * u) / 0.55 + (v * v) / 0.24 < 1.0) or (u > 0.45 and absf(v) < (u - 0.35) * 1.1 and u < 0.85)
				"meat":
					hit = (u * u * 1.1 + v * v * 1.4) < 0.58
				"cloth":
					hit = absf(u) < 0.58 and absf(v) < 0.62 and not (u > 0.2 and v < -0.25)
				"mug":
					hit = (absf(u + 0.08) < 0.44 and absf(v) < 0.62) or (u > 0.34 and u < 0.66 and absf(v) < 0.32)
				"ingot":
					hit = absf(v) < 0.44 and absf(u) < (0.76 - (v + 0.44) * 0.28)
				"crystal":
					hit = (absf(u) + absf(v)) < 0.76
				"scroll":
					hit = absf(u) < 0.50 and absf(v) < 0.68
				_:
					hit = (u * u + v * v) < 0.55
			if hit:
				var shade := 0.88 + clampf(-v * 0.22, -0.14, 0.18)
				img.set_pixel(x, y, Color(fg.r * shade, fg.g * shade, fg.b * shade, 1.0))

	return ImageTexture.create_from_image(img)
