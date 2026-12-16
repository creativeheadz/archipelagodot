extends Node3D
## Main Scene Controller for Archipelago (Godot 4.4 — Lantern Diorama Edition).
## Wires SimEngine, PBR MaterialLibrary, AtmosphereController, TerrainRenderer,
## NatureRenderer, BuildingBuilder, CharacterBuilder, ShipBuilder, WildlifeManager,
## CameraRig, SoundManager, IconStudio, HudController, and automated Showcase Capture.

var sim: SimEngine
var mat_lib: MaterialLibrary
var atmosphere: AtmosphereController
var terrain_view: TerrainRenderer
var nature_view: NatureRenderer
var building_builder: BuildingBuilder
var char_builder: CharacterBuilder
var ship_builder: ShipBuilder
var wildlife: WildlifeManager
var cam_rig: CameraRig
var sound_mgr: SoundManager
var icon_studio: IconStudio
var hud: HudController

var buildings_root: Node3D
var units_root: Node3D
var preview_root: Node3D

var _building_nodes: Dictionary = {} # bid -> Node3D
var _unit_nodes: Dictionary = {}     # uid -> Node3D

# Interaction state
var _active_build_id: String = ""
var _demolish_mode: bool = false
var _selected_building_id: int = -1
var _selected_unit_ids: Array[int] = []
var _road_drag_start: Vector2i = Vector2i(-1, -1)
var _road_drag_tiles: Array[Vector2i] = []
var _ghost_node: Node3D = null
var _ghost_def_id: String = ""
var _ghost_valid_mat: StandardMaterial3D
var _ghost_bad_mat: StandardMaterial3D
var _road_preview_nodes: Array[MeshInstance3D] = []
var _splat_dirty: bool = false
var _explored_accum: float = 0.0

# Showcase screenshot capture mode (--showcase-dir=...)
var _showcase_dir: String = ""
var _showcase_stage: int = 0
var _showcase_wait: int = 0


func _ready() -> void:
	_parse_cli_args()

	mat_lib = MaterialLibrary.new()
	mat_lib.build_all()

	atmosphere = AtmosphereController.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	atmosphere.setup(mat_lib)

	sim = SimEngine.new()
	sim.initialize(1503, WorldMap.MapPreset.STANDARD, true)
	sim.building_placed.connect(_on_building_placed)
	sim.building_removed.connect(_on_building_removed)
	sim.building_upgraded.connect(_on_building_upgraded)
	sim.road_changed.connect(_on_road_changed)
	sim.terrain_changed.connect(_on_terrain_changed)
	sim.unit_spawned.connect(_on_unit_spawned)
	sim.unit_removed.connect(_on_unit_removed)
	sim.notice_posted.connect(_on_notice_posted)

	terrain_view = TerrainRenderer.new()
	terrain_view.name = "TerrainView"
	add_child(terrain_view)
	terrain_view.setup(sim.map, mat_lib)

	nature_view = NatureRenderer.new()
	nature_view.name = "NatureView"
	add_child(nature_view)
	nature_view.setup(sim.map, mat_lib)

	buildings_root = Node3D.new()
	buildings_root.name = "Buildings"
	add_child(buildings_root)

	units_root = Node3D.new()
	units_root.name = "Units"
	add_child(units_root)

	preview_root = Node3D.new()
	preview_root.name = "PlacementPreview"
	add_child(preview_root)

	building_builder = BuildingBuilder.new()
	building_builder.setup(mat_lib, atmosphere)

	char_builder = CharacterBuilder.new()
	char_builder.setup(mat_lib)

	ship_builder = ShipBuilder.new()
	ship_builder.setup(mat_lib, atmosphere)

	wildlife = WildlifeManager.new()
	wildlife.name = "Wildlife"
	add_child(wildlife)
	wildlife.setup(mat_lib)

	cam_rig = CameraRig.new()
	cam_rig.name = "CameraRig"
	add_child(cam_rig)
	cam_rig.setup(sim.map.width, sim.map.height)

	sound_mgr = SoundManager.new()
	sound_mgr.name = "SoundManager"
	add_child(sound_mgr)
	if _showcase_dir.is_empty():
		sound_mgr.setup()
	else:
		# Keep showcase captures completely silent & deterministic
		sound_mgr.muted = true
		sound_mgr.setup()

	icon_studio = IconStudio.new()
	icon_studio.name = "IconStudio"
	add_child(icon_studio)
	icon_studio.setup(mat_lib, sim.registry)
	icon_studio.queue_all_building_icons()

	hud = HudController.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(sim, icon_studio, sound_mgr)
	hud.build_selected.connect(_on_hud_build_selected)
	hud.demolish_toggled.connect(_on_hud_demolish_toggled)
	hud.speed_changed.connect(_on_hud_speed_changed)
	hud.day_key_selected.connect(_on_hud_day_key_selected)
	hud.minimap_clicked.connect(func(wxz: Vector2) -> void:
		cam_rig.focus_on(wxz, cam_rig.target_dist, cam_rig.target_yaw, cam_rig.target_pitch, false)
	)
	hud.building_action.connect(_on_hud_building_action)
	hud.new_world_requested.connect(_on_new_world_requested)
	hud.save_requested.connect(_on_save_requested)
	hud.load_requested.connect(_on_load_requested)
	hud.delete_save_requested.connect(func(slot: String) -> void: SaveManager.delete_save(slot))
	hud.camera_option_changed.connect(_on_camera_option_changed)

	_init_ghost_materials()
	_rebuild_all_entities()
	_focus_on_town_hero()

	if not _showcase_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(_showcase_dir)
		_showcase_stage = 1
		_showcase_wait = 18 # Give IconStudio & SSAO frames to warm up cleanly!


func _parse_cli_args() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--showcase-dir="):
			_showcase_dir = arg.substr("--showcase-dir=".length())


func _init_ghost_materials() -> void:
	_ghost_valid_mat = StandardMaterial3D.new()
	_ghost_valid_mat.albedo_color = Color(0.58, 0.78, 0.44, 0.55)
	_ghost_valid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_valid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ghost_bad_mat = StandardMaterial3D.new()
	_ghost_bad_mat.albedo_color = Color(0.84, 0.36, 0.28, 0.55)
	_ghost_bad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_bad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func _focus_on_town_hero() -> void:
	var hx := float(sim.map.starter_hub_tile.x) + 5.5
	var hy := float(sim.map.starter_hub_tile.y) + 0.5
	cam_rig.focus_on(Vector2(hx, hy), 26.5, -0.62, 0.64, true)


func _rebuild_all_entities() -> void:
	for c in buildings_root.get_children():
		c.queue_free()
	for c in units_root.get_children():
		c.queue_free()
	_building_nodes.clear()
	_unit_nodes.clear()
	atmosphere.clear_lanterns()

	for b in sim.buildings:
		_spawn_building_visual(b)
	for u in sim.units:
		_spawn_unit_visual(u)
	wildlife.rebuild(sim)
	terrain_view.refresh_splat_texture()
	terrain_view.refresh_explored_texture()
	atmosphere.apply_day_key(sim.day_key)


func _spawn_building_visual(b: Dictionary) -> void:
	var bid := int(b["id"])
	if _building_nodes.has(bid) and is_instance_valid(_building_nodes[bid]):
		_building_nodes[bid].queue_free()
	var def: Dictionary = sim.registry.buildings.get(b["def_id"], {})
	var node := building_builder.build_building_node(b, def, true)
	var c: Vector2 = b["center"]
	var wy := sim.map.sample_height(c.x, c.y)
	node.position = Vector3(c.x, maxf(0.14, wy) - 0.04, c.y)
	node.rotation.y = float(b["yaw"])
	buildings_root.add_child(node)
	_building_nodes[bid] = node


func _spawn_unit_visual(u: Dictionary) -> void:
	var uid := int(u["id"])
	if _unit_nodes.has(uid) and is_instance_valid(_unit_nodes[uid]):
		_unit_nodes[uid].queue_free()
	var node: Node3D
	if bool(u["is_ship"]):
		node = ship_builder.build_ship_node(u)
	else:
		node = char_builder.build_character_node(u)
	var p: Vector2 = u["pos"]
	var wy := 0.02 if bool(u["is_ship"]) else sim.map.sample_height(p.x, p.y)
	node.position = Vector3(p.x, wy, p.y)
	node.rotation.y = float(u["yaw"])
	units_root.add_child(node)
	_unit_nodes[uid] = node


# ---------------------------------------------------------------------------
# MAIN LOOP
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	sim.tick(delta)
	cam_rig.tick(delta, hud.has_text_focus())
	atmosphere.apply_day_key(sim.day_key)
	sound_mgr.set_day_mood(sim.day_key)
	terrain_view.update_wind(sim.wind_dir, sim.wind_knots)
	nature_view.update_wind(sim.wind_dir, sim.wind_knots)
	wildlife.tick(delta, sim.sim_time, sim.map)
	hud.tick(delta, Vector2(cam_rig.current_pos.x, cam_rig.current_pos.z))

	if _splat_dirty:
		_splat_dirty = false
		terrain_view.refresh_splat_texture()

	_explored_accum += delta
	if _explored_accum >= 1.5:
		_explored_accum = 0.0
		terrain_view.refresh_explored_texture()

	_animate_buildings(delta)
	_animate_units(delta)
	_update_placement_ghost()

	if _showcase_stage > 0:
		_tick_showcase()


func _animate_buildings(dt: float) -> void:
	for b in sim.buildings:
		var bid := int(b["id"])
		if not _building_nodes.has(bid):
			continue
		var node: Node3D = _building_nodes[bid]
		if not is_instance_valid(node):
			continue
		# Raised-not-spawned construction animation (Design Bible Section 14)
		var prog := float(b.get("build_progress", 1.0))
		if prog < 1.0:
			var ease_p := 1.0 - pow(1.0 - prog, 2.0)
			node.scale = Vector3(1.0, maxf(0.08, ease_p), 1.0)
		else:
			node.scale = Vector3.ONE

		# Smoke plumes & animated wheels/cranes/signs
		var smokes: Array = node.get_meta("smokes", [])
		for sp in smokes:
			if is_instance_valid(sp):
				sp.visible = not bool(b["paused"]) and prog >= 0.95
				if sp.visible:
					(sp as SmokePlume).tick(dt, sim.wind_dir)

		if not bool(b["paused"]) and prog >= 0.95:
			var anims: Array = node.get_meta("animators", [])
			for a in anims:
				var an: Node3D = a["node"]
				if not is_instance_valid(an):
					continue
				var t := sim.sim_time * float(a["speed"]) + float(bid)
				match str(a["type"]):
					"sway_y": an.rotation.y = sin(t) * float(a["amp"])
					"sway_x": an.rotation.x = sin(t) * float(a["amp"])
					"spin_y": an.rotation.y = fmod(t, TAU)
					"spin_x": an.rotation.x = fmod(t, TAU)


func _animate_units(_dt: float) -> void:
	for u in sim.units:
		var uid := int(u["id"])
		if not _unit_nodes.has(uid):
			continue
		var node: Node3D = _unit_nodes[uid]
		if not is_instance_valid(node):
			continue
		var p: Vector2 = u["pos"]
		var is_ship := bool(u["is_ship"])
		var wy := 0.02 if is_ship else sim.map.sample_height(p.x, p.y)
		node.position = Vector3(p.x, wy, p.y)
		node.rotation.y = float(u["yaw"])

		var ring := node.get_node_or_null("SelectRing")
		if ring != null:
			ring.visible = _selected_unit_ids.has(uid)

		if is_ship:
			ship_builder.animate_ship(node, float(u["speed_now"]), sim.sim_time)
		else:
			char_builder.animate_character(
				node,
				float(u["walk_phase"]),
				float(u["speed_now"]),
				sim.sim_time,
				str(u.get("state", "idle")),
				str(u.get("carrying", ""))
			)


# ---------------------------------------------------------------------------
# INPUT & WORLD INTERACTION (Place, Drag Roads, Select, Command, Demolish)
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var mouse_pos := get_viewport().get_mouse_position()
	var over_ui := hud.is_pointer_over_ui(mouse_pos)
	cam_rig.handle_input(event, over_ui)

	if event is InputEventKey and event.pressed and not event.echo and not hud.has_text_focus():
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			if not _active_build_id.is_empty() or _demolish_mode:
				hud.set_active_build("")
				hud.set_demolish_mode(false)
			else:
				hud.toggle_modal("menu")
		elif k == KEY_X:
			hud.set_demolish_mode(not _demolish_mode)
		elif k == KEY_V:
			cam_rig.set_model_village_fov(not cam_rig.model_village_fov)
			hud.show_toast("Camera FOV: %s" % ("28° Model-Village" if cam_rig.model_village_fov else "45° Classic"), "info")
		elif k == KEY_SPACE:
			if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				sim.paused = not sim.paused

	if over_ui:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var hit := cam_rig.screen_to_ground(mouse_pos)
		var tile := Vector2i(int(floor(hit.x)), int(floor(hit.z)))

		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and not Input.is_key_pressed(KEY_ALT):
			if not _active_build_id.is_empty() or _demolish_mode:
				hud.set_active_build("")
				hud.set_demolish_mode(false)
				return
			if _selected_unit_ids.size() > 0:
				sim.command_units_move(_selected_unit_ids, Vector2(hit.x, hit.z))
				sound_mgr.play_click()
				return
			if _selected_building_id >= 0:
				var sb := sim.get_building(_selected_building_id)
				if not sb.is_empty():
					sb["rally_point"] = Vector2(hit.x, hit.z)
					hud.show_toast("Rally point set for %s." % str(sb["name"]), "info")
					sound_mgr.play_click()
				return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _demolish_mode:
					if sim.demolish_at(tile.x, tile.y):
						sound_mgr.play_place()
					return
				if not _active_build_id.is_empty():
					var def: Dictionary = sim.registry.buildings.get(_active_build_id, {})
					if str(def.get("archetype", "")) == "road":
						_road_drag_start = tile
						_update_road_drag_path(tile)
					else:
						var placed := sim.place_building(_active_build_id, tile.x, tile.y)
						if not placed.is_empty():
							sound_mgr.play_place()
							if not Input.is_key_pressed(KEY_SHIFT):
								hud.set_active_build("")
					return
				# Select unit or building at click
				_try_select_at(Vector2(hit.x, hit.z))
			else:
				# Finish road drag run!
				if _road_drag_start.x >= 0 and not _active_build_id.is_empty():
					var placed_any := false
					for rt in _road_drag_tiles:
						var res := sim.place_building(_active_build_id, rt.x, rt.y)
						if not res.is_empty():
							placed_any = true
					if placed_any:
						sound_mgr.play_place()
					_road_drag_start = Vector2i(-1, -1)
					_road_drag_tiles.clear()
					_clear_road_preview()

	elif event is InputEventMouseMotion and _road_drag_start.x >= 0:
		var hit := cam_rig.screen_to_ground(mouse_pos)
		_update_road_drag_path(Vector2i(int(floor(hit.x)), int(floor(hit.z))))


func _try_select_at(world_xz: Vector2) -> void:
	# Check units/ships first
	var best_uid := -1
	var best_ud := 1.45
	for u in sim.units:
		var r := 1.65 if bool(u["is_ship"]) else 0.72
		var d := Vector2(u["pos"]).distance_to(world_xz)
		if d <= r and d < best_ud:
			best_ud = d
			best_uid = int(u["id"])
	if best_uid >= 0:
		_selected_unit_ids = [best_uid]
		_selected_building_id = -1
		hud.inspect_unit(best_uid)
		sound_mgr.play_click()
		return

	# Check building tile
	var tx := int(floor(world_xz.x))
	var ty := int(floor(world_xz.y))
	if sim.map.in_bounds(tx, ty):
		var bid := sim.map.building_id[sim.map.idx(tx, ty)]
		if bid >= 0:
			_selected_building_id = bid
			_selected_unit_ids.clear()
			hud.inspect_building(bid)
			sound_mgr.play_click()
			return

	_selected_building_id = -1
	_selected_unit_ids.clear()
	hud.clear_inspector()


func _update_road_drag_path(end_tile: Vector2i) -> void:
	# L-shape neat snapped road run (Design Bible & README parity)
	_road_drag_tiles.clear()
	var s := _road_drag_start
	var dx := end_tile.x - s.x
	var dy := end_tile.y - s.y
	if abs(dx) >= abs(dy):
		var step_x := 1 if dx >= 0 else -1
		for x in range(s.x, end_tile.x + step_x, step_x):
			_road_drag_tiles.append(Vector2i(x, s.y))
		var step_y := 1 if dy >= 0 else -1
		for y in range(s.y + step_y, end_tile.y + step_y, step_y):
			_road_drag_tiles.append(Vector2i(end_tile.x, y))
	else:
		var step_y := 1 if dy >= 0 else -1
		for y in range(s.y, end_tile.y + step_y, step_y):
			_road_drag_tiles.append(Vector2i(s.x, y))
		var step_x := 1 if dx >= 0 else -1
		for x in range(s.x + step_x, end_tile.x + step_x, step_x):
			_road_drag_tiles.append(Vector2i(x, end_tile.y))
	_rebuild_road_preview()


func _clear_road_preview() -> void:
	for n in _road_preview_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_road_preview_nodes.clear()


func _rebuild_road_preview() -> void:
	_clear_road_preview()
	var box := BoxMesh.new()
	box.size = Vector3(0.86, 0.08, 0.86)
	for t in _road_drag_tiles:
		var mi := MeshInstance3D.new()
		mi.mesh = box
		var ok := sim.can_place_building(_active_build_id, t.x, t.y) == "ok"
		mi.material_override = _ghost_valid_mat if ok else _ghost_bad_mat
		var wy := sim.map.sample_height(float(t.x) + 0.5, float(t.y) + 0.5)
		mi.position = Vector3(float(t.x) + 0.5, wy + 0.06, float(t.y) + 0.5)
		preview_root.add_child(mi)
		_road_preview_nodes.append(mi)


func _update_placement_ghost() -> void:
	var mouse_pos := get_viewport().get_mouse_position()
	if _active_build_id.is_empty() or hud.is_pointer_over_ui(mouse_pos):
		if _ghost_node != null:
			_ghost_node.visible = false
		return

	var def: Dictionary = sim.registry.buildings.get(_active_build_id, {})
	if str(def.get("archetype", "")) == "road" and _road_drag_start.x >= 0:
		if _ghost_node != null:
			_ghost_node.visible = false
		return

	if _ghost_def_id != _active_build_id or _ghost_node == null:
		if _ghost_node != null:
			_ghost_node.queue_free()
		_ghost_def_id = _active_build_id
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(float(def.get("fp_w", 2)) - 0.1, 0.24, float(def.get("fp_h", 2)) - 0.1)
		mi.mesh = bm
		_ghost_node = mi
		preview_root.add_child(_ghost_node)

	var hit := cam_rig.screen_to_ground(mouse_pos)
	var tx := int(floor(hit.x))
	var ty := int(floor(hit.z))
	var fp_w: int = int(def.get("fp_w", 2))
	var fp_h: int = int(def.get("fp_h", 2))
	var cx := float(tx) + fp_w * 0.5
	var cz := float(ty) + fp_h * 0.5
	var wy := sim.map.sample_height(cx, cz)
	_ghost_node.visible = true
	_ghost_node.position = Vector3(cx, maxf(0.12, wy) + 0.14, cz)
	var ok := sim.can_place_building(_active_build_id, tx, ty) == "ok"
	(_ghost_node as MeshInstance3D).material_override = _ghost_valid_mat if ok else _ghost_bad_mat


# ---------------------------------------------------------------------------
# SIGNALS
# ---------------------------------------------------------------------------

func _on_building_placed(b: Dictionary) -> void:
	_spawn_building_visual(b)
	_splat_dirty = true
	if b["def_id"] == "sheep_farm":
		wildlife.spawn_sheep_for_farm(b, sim.map)
	nature_view.rebuild(sim.map)


func _on_building_removed(bid: int) -> void:
	if _building_nodes.has(bid) and is_instance_valid(_building_nodes[bid]):
		_building_nodes[bid].queue_free()
	_building_nodes.erase(bid)
	_splat_dirty = true


func _on_building_upgraded(b: Dictionary) -> void:
	_spawn_building_visual(b)
	sound_mgr.play_chime()


func _on_road_changed(_tile: Vector2i, _paved: bool) -> void:
	_splat_dirty = true
	nature_view.rebuild(sim.map)


func _on_terrain_changed() -> void:
	_splat_dirty = true


func _on_unit_spawned(u: Dictionary) -> void:
	_spawn_unit_visual(u)


func _on_unit_removed(uid: int) -> void:
	if _unit_nodes.has(uid) and is_instance_valid(_unit_nodes[uid]):
		_unit_nodes[uid].queue_free()
	_unit_nodes.erase(uid)
	_selected_unit_ids.erase(uid)


func _on_notice_posted(text: String, tone: String) -> void:
	if hud != null:
		hud.show_toast(text, tone)


func _on_hud_build_selected(def_id: String) -> void:
	_active_build_id = def_id


func _on_hud_demolish_toggled(active: bool) -> void:
	_demolish_mode = active


func _on_hud_speed_changed(spd: float, is_paused: bool) -> void:
	sim.paused = is_paused
	if not is_paused:
		sim.speed_mult = spd


func _on_hud_day_key_selected(dk: int, auto_cycle: bool) -> void:
	sim.auto_day_cycle = auto_cycle
	if dk >= 0:
		sim.day_key = dk
		atmosphere.apply_day_key(dk)


func _on_hud_building_action(action: String, bid: int, extra: Variant) -> void:
	match action:
		"pause":
			sim.toggle_building_pause(bid)
		"demolish":
			sim.demolish_building(bid)
		"train":
			if extra is Array and extra.size() >= 2:
				sim.queue_unit_training(bid, str(extra[0]), int(extra[1]))
		"cancel_train":
			sim.cancel_training_slot(bid, int(extra))


func _on_new_world_requested(seed_val: int, preset: int, living_demo: bool) -> void:
	sim.new_world(seed_val, preset, living_demo)
	terrain_view.rebuild_all(sim.map)
	nature_view.rebuild(sim.map)
	_rebuild_all_entities()
	cam_rig.setup(sim.map.width, sim.map.height)
	_focus_on_town_hero()
	hud.clear_inspector()
	hud.rebuild_minimap()
	hud.refresh_top_bar()


func _on_save_requested(slot_name: String) -> void:
	if SaveManager.save_game(slot_name, sim, cam_rig.serialize_pose()):
		hud.show_toast("Saved ledger '%s'." % slot_name, "good")


func _on_load_requested(slot_name: String) -> void:
	var loaded := SaveManager.load_game(slot_name, sim)
	if not loaded.is_empty():
		terrain_view.rebuild_all(sim.map)
		nature_view.rebuild(sim.map)
		_rebuild_all_entities()
		if loaded.has("camera"):
			cam_rig.load_pose(loaded["camera"])
		hud.clear_inspector()
		hud.rebuild_minimap()
		hud.refresh_top_bar()
		hud.show_toast("Loaded ledger '%s'." % str(loaded.get("save_name", slot_name)), "good")


func _on_camera_option_changed(opt: String, val: Variant) -> void:
	if opt == "fov":
		cam_rig.set_model_village_fov(bool(val))
	elif opt == "dof":
		cam_rig.set_dof_enabled(bool(val))


# ---------------------------------------------------------------------------
# DESIGN BIBLE SECTION 18 — AUTOMATED SHOWCASE CONTACT SHEET CAPTURE
# ---------------------------------------------------------------------------

func _tick_showcase() -> void:
	_showcase_wait -= 1
	if _showcase_wait > 0:
		return

	var hx := float(sim.map.starter_hub_tile.x)
	var hy := float(sim.map.starter_hub_tile.y)

	match _showcase_stage:
		1:
			# Shot 1: Hero Golden Afternoon Coastal Town Overview (with full UI)
			sim.day_key = SimEngine.DayKey.AFTERNOON
			atmosphere.apply_day_key(sim.day_key)
			cam_rig.focus_on(Vector2(hx + 5.8, hy + 0.4), 26.5, -0.62, 0.62, true)
			_showcase_stage = 2
			_showcase_wait = 4
		2:
			_save_shot("hero_afternoon.png")
			# Shot 2: Warm Peach Dusk with lit windows & glowing brass street lanterns!
			sim.day_key = SimEngine.DayKey.DUSK
			atmosphere.apply_day_key(sim.day_key)
			hud.sync_day_key(sim.day_key)
			cam_rig.focus_on(Vector2(hx + 6.5, hy + 0.6), 22.0, -0.52, 0.56, true)
			_showcase_stage = 3
			_showcase_wait = 4
		3:
			_save_shot("dusk_lanterns.png")
			# Shot 3: Intimate Street Close-Up (Timber frames, doors, characters, market carts!)
			sim.day_key = SimEngine.DayKey.AFTERNOON
			atmosphere.apply_day_key(sim.day_key)
			hud.visible = false
			cam_rig.focus_on(Vector2(hx + 6.4, hy + 1.0), 12.2, -0.42, 0.44, true)
			_showcase_stage = 4
			_showcase_wait = 4
		4:
			_save_shot("street_closeup.png")
			# Shot 4: Harbor Quay, Shipyard Slipway, Curved Wooden Ships & Shoreline Foam!
			cam_rig.focus_on(Vector2(hx - 1.2, hy + 1.2), 18.5, -0.78, 0.52, true)
			_showcase_stage = 5
			_showcase_wait = 4
		5:
			_save_shot("harbor_and_ships.png")
			# Shot 5: Industries, Chapel Spire, Academy Dome, Sculpted Ridge & Multi-Species Woods!
			cam_rig.focus_on(Vector2(hx + 10.8, hy - 3.2), 25.0, 0.58, 0.56, true)
			_showcase_stage = 6
			_showcase_wait = 4
		6:
			_save_shot("industries_and_hills.png")
			# Shot 6: Dedicated unobstructed Character Close-Up on the open harbor plaza!
			_stage_character_closeup(hx + 4.4, hy + 1.1)
			cam_rig.focus_on(Vector2(hx + 4.4, hy + 1.1), 5.2, -0.58, 0.36, true)
			_showcase_stage = 7
			_showcase_wait = 6
		7:
			_save_shot("characters_closeup.png")
			get_tree().quit(0)


func _stage_character_closeup(cx: float, cz: float) -> void:
	## Positions a lively vignette of varied Mixamo-rigged characters (mid-stride, pushing handcart,
	## working, and idle) along the cobbled Harbor Avenue for close-up inspection.
	var cast := [
		["militiaman", Vector2(-1.05, -0.15), 0.35, "idle", Vector2.ZERO],
		["market_carrier", Vector2(-0.55, 0.32), 1.15, "fetching", Vector2(2.0, 0.5)],
		["townsfolk", Vector2(0.18, -0.28), -0.35, "strolling", Vector2(-1.2, 1.5)],
		["townsfolk", Vector2(0.68, -0.16), -0.85, "idle", Vector2.ZERO],
		["woodcutter", Vector2(1.08, 0.25), -0.75, "working", Vector2.ZERO],
		["shepherd", Vector2(-0.12, -0.74), 0.15, "strolling", Vector2(0.4, 2.0)],
		["scout", Vector2(0.50, 0.48), -0.30, "idle", Vector2.ZERO],
	]
	for item in cast:
		var start_p := Vector2(cx, cz) + (item[1] as Vector2)
		var u := sim.spawn_unit(str(item[0]), start_p, false)
		u["yaw"] = float(item[2])
		u["state"] = str(item[3])
		u["state_timer"] = 99.0
		var walk_vec: Vector2 = item[4]
		if walk_vec.length() > 0.1:
			u["path"] = [start_p + walk_vec]
			u["speed_now"] = 1.5
		else:
			u["path"] = []
			u["speed_now"] = 0.0


func _save_shot(filename: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		var out_path := _showcase_dir.path_join(filename)
		var err := img.save_png(out_path)
		print("SHOWCASE: saved %s (err=%d)" % [out_path, err])
