extends Node3D
## Main Scene Controller for Archipelago (Godot 4.4 — Lantern Diorama Edition).
## Wires SimEngine, SettingsManager, ReleaseUpdater, MaterialLibrary, AtmosphereController,
## TerrainRenderer, NatureRenderer, BuildingBuilder, CharacterBuilder, ShipBuilder,
## WildlifeManager, CameraRig, SoundManager, IconStudio, HudController, 3D FX (rally flag,
## projectiles, siege rubble), drag box-selection, double-click unit selection, and Showcase Capture.

var settings: SettingsManager
var updater: ReleaseUpdater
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
var fx_root: Node3D

var _building_nodes: Dictionary = {} # bid -> Node3D
var _unit_nodes: Dictionary = {}     # uid -> Node3D
var _projectiles: Array[Dictionary] = [] # { node, from, to, t, dur }
var _rubbles: Array[Node3D] = []
var _rally_flag: Node3D = null
var _rally_pennant: Node3D = null

# Interaction state
var _active_build_id: String = ""
var _demolish_mode: bool = false
var _rally_pick_bid: int = -1
var _selected_building_id: int = -1
var _selected_unit_ids: Array[int] = []
var _road_drag_start: Vector2i = Vector2i(-1, -1)
var _road_drag_tiles: Array[Vector2i] = []
var _box_drag_start: Vector2 = Vector2(-1, -1)
var _box_dragging: bool = false
var _last_click_time_ms: int = 0
var _last_click_uid: int = -1

var _ghost_node: Node3D = null
var _ghost_def_id: String = ""
var _ghost_valid_mat: StandardMaterial3D
var _ghost_bad_mat: StandardMaterial3D
var _road_preview_nodes: Array[MeshInstance3D] = []
var _splat_dirty: bool = false
var _nature_dirty: bool = false
var _space_panned: bool = false
var _explored_accum: float = 0.0
var _autosave_accum: float = 0.0

# Showcase screenshot capture mode (--showcase-dir=...)
var _showcase_dir: String = ""
var _showcase_stage: int = 0
var _showcase_wait: int = 0


func _ready() -> void:
	_parse_cli_args()

	settings = SettingsManager.new()
	settings.load_settings()

	updater = ReleaseUpdater.new()
	updater.name = "ReleaseUpdater"
	add_child(updater)

	mat_lib = MaterialLibrary.new()
	mat_lib.build_all()

	atmosphere = AtmosphereController.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	atmosphere.setup(mat_lib)
	atmosphere.set_graphics_preset(settings.graphics_preset)

	sim = SimEngine.new()
	sim.initialize(1503, WorldMap.MapPreset.STANDARD, true, settings.disabled_packs)
	sim.building_placed.connect(_on_building_placed)
	sim.building_removed.connect(_on_building_removed)
	sim.building_upgraded.connect(_on_building_upgraded)
	sim.building_destroyed.connect(_on_building_destroyed)
	sim.road_changed.connect(_on_road_changed)
	sim.terrain_changed.connect(_on_terrain_changed)
	sim.unit_spawned.connect(_on_unit_spawned)
	sim.unit_removed.connect(_on_unit_removed)
	sim.projectile_fired.connect(_on_projectile_fired)
	sim.floating_text.connect(_on_floating_text)
	sim.war_outcome.connect(_on_war_outcome)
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

	fx_root = Node3D.new()
	fx_root.name = "CombatAndWorldFX"
	add_child(fx_root)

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
	cam_rig.set_model_village_fov(settings.fov_model_village)
	cam_rig.set_dof_enabled(settings.dof_enabled and settings.graphics_preset != "low")

	sound_mgr = SoundManager.new()
	sound_mgr.name = "SoundManager"
	add_child(sound_mgr)
	if _showcase_dir.is_empty():
		sound_mgr.setup()
		sound_mgr.apply_settings(settings)
	else:
		sound_mgr.offline_mode = true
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
	hud.setup(sim, icon_studio, sound_mgr, settings, updater, char_builder)
	hud.build_selected.connect(_on_hud_build_selected)
	hud.demolish_toggled.connect(_on_hud_demolish_toggled)
	hud.speed_changed.connect(_on_hud_speed_changed)
	hud.day_key_selected.connect(_on_hud_day_key_selected)
	hud.minimap_clicked.connect(func(wxz: Vector2) -> void:
		cam_rig.focus_on(wxz, cam_rig.target_dist, cam_rig.target_yaw, cam_rig.target_pitch, false)
	)
	hud.focus_world_requested.connect(func(wxz: Vector2) -> void:
		cam_rig.focus_on(wxz, 26.0, cam_rig.target_yaw, cam_rig.target_pitch, false)
	)
	hud.building_action.connect(_on_hud_building_action)
	hud.formation_selected.connect(_on_formation_selected)
	hud.new_world_requested.connect(_on_new_world_requested)
	hud.save_requested.connect(_on_save_requested)
	hud.load_requested.connect(_on_load_requested)
	hud.delete_save_requested.connect(func(slot: String) -> void: SaveManager.delete_save(slot))
	hud.camera_option_changed.connect(_on_camera_option_changed)
	hud.graphics_preset_changed.connect(_on_graphics_preset_changed)
	hud.ui_scale_changed.connect(_on_ui_scale_changed)
	hud.set_rally_mode_requested.connect(func(bid: int) -> void:
		_rally_pick_bid = bid
		hud.show_toast("Click or Right-Click destination to set Meeting Point.", "info")
	)

	_init_ghost_materials()
	_build_rally_flag()
	_rebuild_all_entities()
	_focus_on_town_hero()

	if _showcase_dir.is_empty():
		_apply_ui_scale()
		if settings.check_updates_on_startup:
			updater.check_for_updates()
	else:
		DirAccess.make_dir_recursive_absolute(_showcase_dir)
		_showcase_stage = 1
		_showcase_wait = 18


func _parse_cli_args() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--showcase-dir="):
			_showcase_dir = arg.substr("--showcase-dir=".length())


func _apply_ui_scale() -> void:
	var win := get_window()
	if win == null:
		return
	var eff := settings.compute_effective_ui_scale(win.size)
	win.content_scale_factor = eff


func _init_ghost_materials() -> void:
	_ghost_valid_mat = StandardMaterial3D.new()
	_ghost_valid_mat.albedo_color = Color(0.58, 0.78, 0.44, 0.55)
	_ghost_valid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_valid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ghost_bad_mat = StandardMaterial3D.new()
	_ghost_bad_mat.albedo_color = Color(0.84, 0.36, 0.28, 0.55)
	_ghost_bad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_bad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func _build_rally_flag() -> void:
	## Brass pole & warm crimson/gold Meeting Point pennant (visible when training building is selected!)
	_rally_flag = Node3D.new()
	_rally_flag.visible = false
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new(); pm.top_radius = 0.028; pm.bottom_radius = 0.036; pm.height = 1.65; pm.radial_segments = 8
	pole.mesh = pm; pole.material_override = mat_lib.get_mat("brass")
	pole.position = Vector3(0, 0.82, 0)
	_rally_flag.add_child(pole)

	var base_ring := MeshInstance3D.new()
	var brm := TorusMesh.new(); brm.inner_radius = 0.28; brm.outer_radius = 0.36; brm.rings = 16; brm.ring_segments = 6
	base_ring.mesh = brm; base_ring.material_override = mat_lib.get_accent_mat(Palette.UI_BRASS_BRIGHT)
	base_ring.position = Vector3(0, 0.04, 0)
	_rally_flag.add_child(base_ring)

	_rally_pennant = Node3D.new()
	_rally_pennant.position = Vector3(0, 1.48, 0)
	var flag := MeshInstance3D.new()
	var fm := BoxMesh.new(); fm.size = Vector3(0.58, 0.26, 0.03)
	flag.mesh = fm; flag.material_override = mat_lib.get_accent_mat(Palette.ACCENT_DRINK)
	flag.position = Vector3(0.29, 0, 0)
	_rally_pennant.add_child(flag)
	_rally_flag.add_child(_rally_pennant)
	preview_root.add_child(_rally_flag)


func _focus_on_town_hero() -> void:
	var hx := float(sim.map.starter_hub_tile.x) + 5.5
	var hy := float(sim.map.starter_hub_tile.y) + 0.5
	cam_rig.focus_on(Vector2(hx, hy), 26.5, -0.62, 0.64, true)


func _rebuild_all_entities() -> void:
	for c in buildings_root.get_children():
		c.queue_free()
	for c in units_root.get_children():
		c.queue_free()
	for c in fx_root.get_children():
		c.queue_free()
	_building_nodes.clear()
	_unit_nodes.clear()
	_projectiles.clear()
	_rubbles.clear()
	atmosphere.clear_lanterns()

	for b in sim.buildings:
		_spawn_building_visual(b)
	for u in sim.units:
		_spawn_unit_visual(u)
	wildlife.rebuild(sim)
	terrain_view.refresh_splat_texture()
	terrain_view.refresh_explored_texture()
	atmosphere.apply_day_key(sim.day_key)


func _spawn_building_visual(b: Dictionary, animate_pop: bool = false) -> void:
	var bid := int(b["id"])
	if _building_nodes.has(bid) and is_instance_valid(_building_nodes[bid]):
		_building_nodes[bid].queue_free()
	var def: Dictionary = sim.registry.buildings.get(b["def_id"], {})
	var node := building_builder.build_building_node(b, def, true)
	var c: Vector2 = b["center"]
	var wy := sim.map.sample_height(c.x, c.y)
	node.position = Vector3(c.x, maxf(0.14, wy) - 0.04, c.y)
	node.rotation.y = float(b["yaw"])
	node.set_meta("pop_t", 0.0 if animate_pop else 1.0)
	if animate_pop:
		node.scale = Vector3(1.04, 0.85, 1.04)
	buildings_root.add_child(node)
	_building_nodes[bid] = node


func _spawn_unit_visual(u: Dictionary) -> void:
	var uid := int(u["id"])
	if _unit_nodes.has(uid) and is_instance_valid(_unit_nodes[uid]):
		_unit_nodes[uid].queue_free()
	var node: Node3D
	var p: Vector2 = u["pos"]
	var wy := 0.02
	if bool(u.get("is_flying", false)):
		node = ship_builder.build_aircraft_node(u)
		wy = maxf(0.0, sim.map.sample_height(p.x, p.y)) + 3.45
	elif bool(u["is_ship"]):
		node = ship_builder.build_ship_node(u)
		wy = 0.02
	else:
		node = char_builder.build_character_node(u)
		wy = sim.map.sample_height(p.x, p.y)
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
	sound_mgr.update_combat_music(delta, sim.combat_heat)
	terrain_view.update_wind(sim.wind_dir, sim.wind_knots)
	nature_view.update_wind(sim.wind_dir, sim.wind_knots)
	wildlife.tick(delta, sim.sim_time, sim.map)
	hud.tick(delta, Vector2(cam_rig.current_pos.x, cam_rig.current_pos.z))
	hud.update_floating_texts(delta, cam_rig.camera)

	if _splat_dirty:
		_splat_dirty = false
		terrain_view.refresh_splat_texture()

	if _nature_dirty:
		_nature_dirty = false
		nature_view.rebuild(sim.map)

	_explored_accum += delta
	if _explored_accum >= 1.5:
		_explored_accum = 0.0
		terrain_view.refresh_explored_texture()

	# Rotating background autosave every 120s (outside showcase mode)
	if _showcase_dir.is_empty():
		_autosave_accum += delta
		if _autosave_accum >= 120.0:
			_autosave_accum = 0.0
			SaveManager.save_autosave(sim, cam_rig.serialize_pose())

	_animate_buildings(delta)
	_animate_units(delta)
	_animate_fx(delta)
	_update_rally_flag()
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
		var pop_t := float(node.get_meta("pop_t", 1.0))
		if pop_t < 1.0:
			pop_t = minf(1.0, pop_t + dt * 4.5)
			node.set_meta("pop_t", pop_t)
			var ease_p := 1.0 - pow(1.0 - pop_t, 3.0)
			node.scale = Vector3(lerpf(1.04, 1.0, ease_p), lerpf(0.85, 1.0, ease_p), lerpf(1.04, 1.0, ease_p))
		else:
			node.scale = Vector3.ONE
		var prog := float(b.get("build_progress", 1.0))

		building_builder.update_building_status_fx(node, b, dt, sim.wind_dir, sim.sim_time)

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
		var is_flying := bool(u.get("is_flying", false))
		var wy := 0.02
		if is_flying:
			wy = maxf(0.0, sim.map.sample_height(p.x, p.y)) + 3.45
		elif not is_ship:
			wy = sim.map.sample_height(p.x, p.y)
		node.position = Vector3(p.x, wy, p.y)
		node.rotation.y = float(u["yaw"])

		var ring := node.get_node_or_null("SelectRing")
		if ring != null:
			ring.visible = _selected_unit_ids.has(uid)

		var hp_ratio := clampf(float(u["hp"]) / float(maxi(1, int(u["max_hp"]))), 0.0, 1.0)
		if is_flying:
			ship_builder.animate_aircraft(node, float(u["speed_now"]), sim.sim_time, hp_ratio)
		elif is_ship:
			ship_builder.animate_ship(node, float(u["speed_now"]), sim.sim_time, hp_ratio)
		else:
			char_builder.animate_character(
				node,
				float(u["walk_phase"]),
				float(u["speed_now"]),
				sim.sim_time,
				str(u.get("state", "idle")),
				str(u.get("carrying", "")),
				hp_ratio
			)


func _animate_fx(dt: float) -> void:
	for i in range(_projectiles.size() - 1, -1, -1):
		var pr: Dictionary = _projectiles[i]
		pr["t"] = float(pr["t"]) + dt
		var ratio := float(pr["t"]) / float(pr["dur"])
		var n: Node3D = pr["node"]
		if ratio >= 1.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_projectiles.remove_at(i)
			continue
		var a: Vector3 = pr["from"]
		var b: Vector3 = pr["to"]
		var pos := a.lerp(b, ratio)
		pos.y += sin(ratio * PI) * 0.85
		n.position = pos

	for i in range(_rubbles.size() - 1, -1, -1):
		var r := _rubbles[i]
		if not is_instance_valid(r):
			_rubbles.remove_at(i)
			continue
		var age := float(r.get_meta("age", 0.0)) + dt
		r.set_meta("age", age)
		var sp: SmokePlume = r.get_meta("rubble_smoke", null)
		if sp != null and is_instance_valid(sp):
			sp.visible = age < 14.0
			if sp.visible:
				sp.tick(dt, sim.wind_dir)
		if age > 22.0:
			var sc := maxf(0.01, 1.0 - (age - 22.0) * 0.5)
			r.scale = Vector3.ONE * sc
		if age >= 24.0:
			r.queue_free()
			_rubbles.remove_at(i)


func _update_rally_flag() -> void:
	if _rally_flag == null:
		return
	var show := false
	if _selected_building_id >= 0:
		var sb := sim.get_building(_selected_building_id)
		if not sb.is_empty() and int(sb.get("owner_culture_id", 0)) == 0:
			var def: Dictionary = sim.registry.buildings.get(sb["def_id"], {})
			if (def.get("trainable_units", []) as Array).size() > 0:
				var rp: Vector2 = sb.get("rally_point", sb["center"])
				var wy := maxf(0.05, sim.map.sample_height(rp.x, rp.y))
				_rally_flag.position = Vector3(rp.x, wy, rp.y)
				if _rally_pennant != null:
					_rally_pennant.rotation.y = sin(sim.sim_time * 3.8) * 0.25
				show = true
	_rally_flag.visible = show


# ---------------------------------------------------------------------------
# INPUT & WORLD INTERACTION (Place, Drag Roads, Box Select, Double-Click, Context Orders)
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	# Track Space+Drag camera panning so releasing Space after panning does not accidentally pause!
	if event is InputEventMouseMotion:
		if Input.is_key_pressed(KEY_SPACE) and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_space_panned = true
	# Always finish an active road drag on LMB release even if cursor drifted onto HUD
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if _road_drag_start.x >= 0 and not _active_build_id.is_empty():
				_commit_road_drag()
				get_viewport().set_input_as_handled()
				return


func _commit_road_drag() -> void:
	var placed_any := false
	var last_err := ""
	for rt in _road_drag_tiles:
		var chk := sim.can_place_building(_active_build_id, rt.x, rt.y, false)
		if chk == "ok":
			var res := sim.place_building(_active_build_id, rt.x, rt.y)
			if not res.is_empty():
				placed_any = true
		elif chk != "Road already laid":
			last_err = chk
	if placed_any:
		sound_mgr.play_place()
	elif not last_err.is_empty():
		hud.show_toast(last_err, "warning")
	_road_drag_start = Vector2i(-1, -1)
	_road_drag_tiles.clear()
	_clear_road_preview()


func _unhandled_input(event: InputEvent) -> void:
	var mouse_pos := get_viewport().get_mouse_position()
	var over_ui := hud.is_pointer_over_ui(mouse_pos)
	cam_rig.handle_input(event, over_ui)

	if event is InputEventKey and not event.echo and not hud.has_text_focus():
		var ke := event as InputEventKey
		var k := ke.keycode
		if k == KEY_SPACE:
			if ke.pressed:
				_space_panned = false
			else:
				if not _space_panned:
					sim.paused = not sim.paused
					hud.sync_speed(sim.speed_mult, sim.paused)
				_space_panned = false
			return
		if ke.pressed:
			if ke.ctrl_pressed:
				if k == KEY_EQUAL or k == KEY_KP_ADD:
					var cur := settings.compute_effective_ui_scale(get_window().size)
					_on_ui_scale_changed(clampf(snappedf(cur + 0.125, 0.125), 1.0, 2.0))
					return
				elif k == KEY_MINUS or k == KEY_KP_SUBTRACT:
					var cur := settings.compute_effective_ui_scale(get_window().size)
					_on_ui_scale_changed(clampf(snappedf(cur - 0.125, 0.125), 1.0, 2.0))
					return
				elif k == KEY_0 or k == KEY_KP_0:
					_on_ui_scale_changed(0.0)
					return

			if k == KEY_ESCAPE:
				if _rally_pick_bid >= 0 or not _active_build_id.is_empty() or _demolish_mode:
					_rally_pick_bid = -1
					_road_drag_start = Vector2i(-1, -1)
					_road_drag_tiles.clear()
					_clear_road_preview()
					hud.set_active_build("")
					hud.set_demolish_mode(false)
				else:
					hud.toggle_modal("menu")
			elif k == KEY_X:
				hud.set_demolish_mode(not _demolish_mode)
			elif k == KEY_V:
				_on_camera_option_changed("fov", not cam_rig.model_village_fov)
				hud.show_toast("Camera FOV: %s" % ("28° Model-Village" if cam_rig.model_village_fov else "45° Classic"), "info")

	if over_ui and not _box_dragging and _road_drag_start.x < 0:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var hit := cam_rig.screen_to_ground(mouse_pos, sim.map)
		var tile := Vector2i(int(floor(hit.x)), int(floor(hit.z)))

		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and not Input.is_key_pressed(KEY_ALT):
			if _rally_pick_bid >= 0:
				var rres := sim.set_building_rally_point(_rally_pick_bid, Vector2(hit.x, hit.z))
				if rres != "ok": hud.show_toast(rres, "warning")
				_rally_pick_bid = -1
				sound_mgr.play_click()
				return
			if _road_drag_start.x >= 0:
				_road_drag_start = Vector2i(-1, -1)
				_road_drag_tiles.clear()
				_clear_road_preview()
				return
			if not _active_build_id.is_empty() or _demolish_mode:
				hud.set_active_build("")
				hud.set_demolish_mode(false)
				return
			if _selected_unit_ids.size() > 0:
				_issue_contextual_unit_order(Vector2(hit.x, hit.z), tile)
				sound_mgr.play_click()
				return
			if _selected_building_id >= 0:
				var rres := sim.set_building_rally_point(_selected_building_id, Vector2(hit.x, hit.z))
				if rres == "ok":
					sound_mgr.play_click()
				return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if Input.is_key_pressed(KEY_SPACE):
					_space_panned = true
					return
				if _rally_pick_bid >= 0:
					var rres := sim.set_building_rally_point(_rally_pick_bid, Vector2(hit.x, hit.z))
					if rres != "ok": hud.show_toast(rres, "warning")
					_rally_pick_bid = -1
					sound_mgr.play_click()
					return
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
				# Start potential drag-box select
				_box_drag_start = mouse_pos
				_box_dragging = true
				hud.set_selection_box(false)
			else:
				# Finish road drag run (fallback if not caught by _input)
				if _road_drag_start.x >= 0 and not _active_build_id.is_empty():
					_commit_road_drag()
					return

				# Finish box select or single/double click select
				if _box_dragging:
					_box_dragging = false
					hud.set_selection_box(false)
					var drag_dist := _box_drag_start.distance_to(mouse_pos)
					if drag_dist >= 10.0:
						var rect := Rect2(_box_drag_start, mouse_pos - _box_drag_start).abs()
						_select_units_in_screen_rect(rect)
					else:
						_try_select_at(Vector2(hit.x, hit.z))

	elif event is InputEventMouseMotion:
		if _road_drag_start.x >= 0:
			var hit := cam_rig.screen_to_ground(mouse_pos, sim.map)
			_update_road_drag_path(Vector2i(int(floor(hit.x)), int(floor(hit.z))))
		elif _box_dragging:
			var rect := Rect2(_box_drag_start, mouse_pos - _box_drag_start).abs()
			hud.set_selection_box(rect.size.length() >= 10.0, rect)


func _issue_contextual_unit_order(world_xz: Vector2, tile: Vector2i) -> void:
	var war := sim.hostile_culture_ids()

	# 1. Hostile unit under cursor -> Attack Unit
	for u in sim.units:
		if int(u["hp"]) <= 0:
			continue
		if sim.factions_hostile("player", str(u["faction"]), war):
			var r := 1.75 if bool(u["is_ship"]) else 0.95
			if Vector2(u["pos"]).distance_to(world_xz) <= r:
				sim.command_units_attack_unit(_selected_unit_ids, int(u["id"]))
				return

	# 2. Hostile building under cursor (at war) -> Besiege Building
	if sim.map.in_bounds(tile.x, tile.y):
		var bid := sim.map.building_id[sim.map.idx(tile.x, tile.y)]
		if bid >= 0:
			var tb := sim.get_building(bid)
			if not tb.is_empty() and sim.is_building_hostile_to_player(tb):
				var res := sim.command_units_attack_building(_selected_unit_ids, bid)
				if res != "ok": hud.show_toast(res, "warning")
				return

	# 3. Friendly Troop Transport under cursor (with land units selected) -> Board Ship
	for u in sim.units:
		if str(u["faction"]) == "player" and int(u.get("transport_capacity", 0)) > 0 and not _selected_unit_ids.has(int(u["id"])):
			if Vector2(u["pos"]).distance_to(world_xz) <= 2.0:
				var has_land := false
				for sid in _selected_unit_ids:
					var su := sim.get_unit(sid)
					if not su.is_empty() and not bool(su["is_ship"]) and not bool(su["is_flying"]):
						has_land = true
						break
				if has_land:
					var res := sim.command_units_board(_selected_unit_ids, int(u["id"]))
					if res != "ok": hud.show_toast(res, "warning")
					return

	# 4. Loaded Troop Transport right-clicking walkable land -> Disembark
	if _selected_unit_ids.size() == 1 and sim.map.in_bounds(tile.x, tile.y):
		var sel := sim.get_unit(_selected_unit_ids[0])
		if not sel.is_empty() and int(sel.get("transport_capacity", 0)) > 0 and not (sel.get("embarked_units", []) as Array).is_empty():
			if sim.map.is_walkable_land_terrain(sim.map.terrain[sim.map.idx(tile.x, tile.y)]):
				var res := sim.command_ship_disembark(int(sel["id"]), tile)
				if res != "ok": hud.show_toast(res, "warning")
				return

	# 5. Fishing Boat right-clicking water -> Fish Here
	if sim.map.in_bounds(tile.x, tile.y) and sim.map.is_water_terrain(sim.map.terrain[sim.map.idx(tile.x, tile.y)]):
		var all_fishers := true
		for sid in _selected_unit_ids:
			var su := sim.get_unit(sid)
			if su.is_empty() or str(su["prof_id"]) != "fishing_boat":
				all_fishers = false
				break
		if all_fishers:
			sim.command_ship_fish(_selected_unit_ids, world_xz)
			return

	# 6. Villager right-clicking Forest / Stone / Iron / Salt / Coast -> Gather
	if sim.map.in_bounds(tile.x, tile.y):
		var t := sim.map.terrain[sim.map.idx(tile.x, tile.y)]
		var gatherable := t == WorldMap.Terrain.FOREST or t == WorldMap.Terrain.STONE_DEPOSIT or t == WorldMap.Terrain.IRON_DEPOSIT or t == WorldMap.Terrain.SALT_DEPOSIT or sim.map.is_coastal_land(tile.x, tile.y)
		if gatherable:
			var has_v := false
			for sid in _selected_unit_ids:
				var su := sim.get_unit(sid)
				if not su.is_empty() and str(su["prof_id"]) == "villager":
					has_v = true
					break
			if has_v and sim.command_units_gather(_selected_unit_ids, tile.x, tile.y):
				return

	# 7. Default -> Move in Formation
	sim.command_units_move(_selected_unit_ids, world_xz)


func _select_units_in_screen_rect(rect: Rect2) -> void:
	if cam_rig.camera == null:
		return
	var picked: Array[int] = []
	for u in sim.units:
		if not bool(u["directable"]):
			continue
		var uid := int(u["id"])
		if not _unit_nodes.has(uid) or not is_instance_valid(_unit_nodes[uid]):
			continue
		var wp: Vector3 = (_unit_nodes[uid] as Node3D).position + Vector3(0, 0.35, 0)
		if cam_rig.camera.is_position_behind(wp):
			continue
		var sp := cam_rig.camera.unproject_position(wp)
		if rect.has_point(sp):
			picked.append(uid)
	if not picked.is_empty():
		_selected_unit_ids = picked
		_selected_building_id = -1
		hud.inspect_units(picked)
		sound_mgr.play_click()
	else:
		_selected_unit_ids.clear()
		_selected_building_id = -1
		hud.clear_inspector()


func _try_select_at(world_xz: Vector2) -> void:
	var best_uid := -1
	var best_ud := 1.65
	for u in sim.units:
		var r := 1.75 if (bool(u["is_ship"]) or bool(u.get("is_flying", false))) else 0.78
		var d := Vector2(u["pos"]).distance_to(world_xz)
		if d <= r and d < best_ud:
			best_ud = d
			best_uid = int(u["id"])

	if best_uid >= 0:
		var now_ms := Time.get_ticks_msec()
		var clicked_u := sim.get_unit(best_uid)
		# Double-click a player unit -> select EVERY unit of that type in view!
		if best_uid == _last_click_uid and (now_ms - _last_click_time_ms) < 420 and bool(clicked_u.get("directable", false)):
			var target_prof := str(clicked_u["prof_id"])
			var vp_rect := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
			var same_type: Array[int] = []
			for u in sim.units:
				if bool(u["directable"]) and str(u["prof_id"]) == target_prof:
					var uid := int(u["id"])
					if _unit_nodes.has(uid) and is_instance_valid(_unit_nodes[uid]):
						var wp: Vector3 = (_unit_nodes[uid] as Node3D).position
						if not cam_rig.camera.is_position_behind(wp) and vp_rect.has_point(cam_rig.camera.unproject_position(wp)):
							same_type.append(uid)
			if not same_type.is_empty():
				_selected_unit_ids = same_type
				_selected_building_id = -1
				hud.inspect_units(same_type)
				sound_mgr.play_click()
				_last_click_time_ms = 0
				return
		_last_click_uid = best_uid
		_last_click_time_ms = now_ms
		_selected_unit_ids = [best_uid]
		_selected_building_id = -1
		hud.inspect_unit(best_uid)
		sound_mgr.play_click()
		return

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

	var hit := cam_rig.screen_to_ground(mouse_pos, sim.map)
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
	_spawn_building_visual(b, true)
	_splat_dirty = true
	if b["def_id"] == "sheep_farm":
		wildlife.spawn_sheep_for_farm(b, sim.map)
	_nature_dirty = true


func _on_building_removed(bid: int) -> void:
	if _building_nodes.has(bid) and is_instance_valid(_building_nodes[bid]):
		_building_nodes[bid].queue_free()
	_building_nodes.erase(bid)
	if _selected_building_id == bid:
		_selected_building_id = -1
		hud.clear_inspector()
	_splat_dirty = true


func _on_building_upgraded(b: Dictionary) -> void:
	_spawn_building_visual(b, true)
	sound_mgr.play_chime()


func _on_building_destroyed(pos: Vector2, fp_w: int, fp_h: int, _def_id: String, _player_owned: bool) -> void:
	var rubble := building_builder.build_rubble_pile(fp_w, fp_h)
	var wy := maxf(0.14, sim.map.sample_height(pos.x, pos.y))
	rubble.position = Vector3(pos.x, wy, pos.y)
	fx_root.add_child(rubble)
	_rubbles.append(rubble)
	sound_mgr.play_place()


func _on_road_changed(_tile: Vector2i, _paved: bool) -> void:
	_splat_dirty = true
	_nature_dirty = true


func _on_terrain_changed() -> void:
	_splat_dirty = true


func _on_unit_spawned(u: Dictionary) -> void:
	_spawn_unit_visual(u)


func _on_unit_removed(uid: int) -> void:
	if _unit_nodes.has(uid) and is_instance_valid(_unit_nodes[uid]):
		_unit_nodes[uid].queue_free()
	_unit_nodes.erase(uid)
	_selected_unit_ids.erase(uid)


func _on_projectile_fired(from_p: Vector2, to_p: Vector2, col: Color) -> void:
	var bolt := MeshInstance3D.new()
	var bm := SphereMesh.new(); bm.radius = 0.08; bm.height = 0.16; bm.radial_segments = 6; bm.rings = 4
	bolt.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true; m.emission = col; m.emission_energy_multiplier = 2.2
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt.material_override = m
	var ay := maxf(0.2, sim.map.sample_height(from_p.x, from_p.y)) + 0.65
	var by := maxf(0.2, sim.map.sample_height(to_p.x, to_p.y)) + 0.55
	var a := Vector3(from_p.x, ay, from_p.y)
	var b := Vector3(to_p.x, by, to_p.y)
	bolt.position = a
	fx_root.add_child(bolt)
	_projectiles.append({ "node": bolt, "from": a, "to": b, "t": 0.0, "dur": clampf(a.distance_to(b) * 0.075, 0.16, 0.52) })
	sound_mgr.play_shot()


func _on_floating_text(pos: Vector2, text: String, col: Color) -> void:
	var wy := maxf(0.3, sim.map.sample_height(pos.x, pos.y)) + 1.2
	hud.spawn_floating_text(Vector3(pos.x, wy, pos.y), text, col)


func _on_war_outcome(_cid: int, victory: bool) -> void:
	sound_mgr.play_war_fanfare(victory)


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


func _on_formation_selected(kind: int) -> void:
	sim.arrange_units_formation(_selected_unit_ids, kind)


func _on_hud_building_action(action: String, bid: int, extra: Variant) -> void:
	match action:
		"pause": sim.toggle_building_pause(bid)
		"demolish": sim.demolish_building(bid)
		"train":
			if extra is Array and extra.size() >= 2:
				sim.queue_unit_training(bid, str(extra[0]), int(extra[1]))
		"cancel_train":
			sim.cancel_training_slot(bid, int(extra))


func _reset_interaction_state() -> void:
	_active_build_id = ""
	_demolish_mode = false
	_rally_pick_bid = -1
	_selected_building_id = -1
	_selected_unit_ids.clear()
	_road_drag_start = Vector2i(-1, -1)
	_road_drag_tiles.clear()
	_clear_road_preview()
	_box_dragging = false
	if hud != null:
		hud.set_selection_box(false)
		hud.set_active_build("")
		hud.set_demolish_mode(false)
		hud.clear_inspector()


func _on_new_world_requested(seed_val: int, preset: int, living_demo: bool) -> void:
	_reset_interaction_state()
	sim.registry.load_all_packs("", settings.disabled_packs)
	sim.new_world(seed_val, preset, living_demo)
	terrain_view.rebuild_all(sim.map)
	nature_view.rebuild(sim.map)
	_rebuild_all_entities()
	cam_rig.setup(sim.map.width, sim.map.height)
	cam_rig.set_model_village_fov(settings.fov_model_village)
	cam_rig.set_dof_enabled(settings.dof_enabled and settings.graphics_preset != "low")
	_focus_on_town_hero()
	hud.rebuild_palette_tab("infra")
	hud.rebuild_minimap()
	hud.refresh_top_bar()
	hud.sync_speed(sim.speed_mult, sim.paused)


func _on_save_requested(slot_name: String) -> void:
	if SaveManager.save_game(slot_name, sim, cam_rig.serialize_pose()):
		hud.show_toast("Saved ledger '%s'." % slot_name, "good")


func _on_load_requested(slot_name: String) -> void:
	var loaded := SaveManager.load_game(slot_name, sim)
	if not loaded.is_empty():
		_reset_interaction_state()
		terrain_view.rebuild_all(sim.map)
		nature_view.rebuild(sim.map)
		_rebuild_all_entities()
		cam_rig.setup(sim.map.width, sim.map.height)
		if loaded.has("camera"):
			cam_rig.load_pose(loaded["camera"])
		hud.rebuild_minimap()
		hud.refresh_top_bar()
		hud.sync_speed(sim.speed_mult, sim.paused)
		hud.show_toast("Loaded ledger '%s'." % str(loaded.get("save_name", slot_name)), "good")


func _on_camera_option_changed(opt: String, val: Variant) -> void:
	if opt == "fov":
		settings.fov_model_village = bool(val)
		cam_rig.set_model_village_fov(bool(val))
	elif opt == "dof":
		settings.dof_enabled = bool(val)
		cam_rig.set_dof_enabled(bool(val) and settings.graphics_preset != "low")
	settings.save_settings()


func _on_graphics_preset_changed(preset: String) -> void:
	settings.graphics_preset = preset
	settings.save_settings()
	atmosphere.set_graphics_preset(preset)
	cam_rig.set_dof_enabled(settings.dof_enabled and preset != "low")
	hud.show_toast("Graphics preset: %s" % preset.capitalize(), "info")


func _on_ui_scale_changed(scale_val: float) -> void:
	settings.ui_scale = scale_val
	settings.save_settings()
	_apply_ui_scale()
	var label := "Auto" if scale_val <= 0.01 else "%d%%" % int(round(scale_val * 100.0))
	hud.show_toast("UI Scale: %s" % label, "info")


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
			sim.day_key = SimEngine.DayKey.AFTERNOON
			atmosphere.apply_day_key(sim.day_key)
			cam_rig.focus_on(Vector2(hx + 5.8, hy + 0.4), 26.5, -0.62, 0.62, true)
			_showcase_stage = 2
			_showcase_wait = 4
		2:
			_save_shot("hero_afternoon.png")
			sim.day_key = SimEngine.DayKey.DUSK
			atmosphere.apply_day_key(sim.day_key)
			hud.sync_day_key(sim.day_key)
			cam_rig.focus_on(Vector2(hx + 6.5, hy + 0.6), 22.0, -0.52, 0.56, true)
			_showcase_stage = 3
			_showcase_wait = 4
		3:
			_save_shot("dusk_lanterns.png")
			sim.day_key = SimEngine.DayKey.AFTERNOON
			atmosphere.apply_day_key(sim.day_key)
			hud.visible = false
			cam_rig.focus_on(Vector2(hx + 6.4, hy + 1.0), 12.2, -0.42, 0.44, true)
			_showcase_stage = 4
			_showcase_wait = 4
		4:
			_save_shot("street_closeup.png")
			cam_rig.focus_on(Vector2(hx - 1.2, hy + 1.2), 18.5, -0.78, 0.52, true)
			_showcase_stage = 5
			_showcase_wait = 4
		5:
			_save_shot("harbor_and_ships.png")
			cam_rig.focus_on(Vector2(hx + 10.8, hy - 3.2), 25.0, 0.58, 0.56, true)
			_showcase_stage = 6
			_showcase_wait = 4
		6:
			_save_shot("industries_and_hills.png")
			_stage_character_closeup(hx + 4.4, hy + 1.1)
			cam_rig.focus_on(Vector2(hx + 4.4, hy + 1.1), 5.2, -0.58, 0.36, true)
			_showcase_stage = 7
			_showcase_wait = 6
		7:
			_save_shot("characters_closeup.png")
			# Shot 7: Rival AI Culture Town under Siege (HP bars, flames, rubble, soldiers + Digital Age Airship!)
			var siege_focus := _stage_siege_and_airships()
			cam_rig.focus_on(siege_focus, 21.5, -0.56, 0.56, true)
			_showcase_stage = 8
			_showcase_wait = 10
		8:
			_save_shot("siege_and_airships.png")
			get_tree().quit(0)


func _stage_character_closeup(cx: float, cz: float) -> void:
	var cast := [
		["militiaman", Vector2(-1.05, -0.15), 0.35, "idle", Vector2.ZERO, ""],
		["market_carrier", Vector2(-0.55, 0.32), 1.15, "fetching", Vector2(2.0, 0.5), "wood"],
		["townsfolk", Vector2(0.18, -0.28), -0.35, "conversing", Vector2.ZERO, ""],
		["townsfolk", Vector2(0.68, -0.16), -0.85, "conversing", Vector2.ZERO, ""],
		["woodcutter", Vector2(1.08, 0.25), -0.75, "returning", Vector2(-1.2, 0.4), "wood"],
		["crossbowman", Vector2(-0.12, -0.74), 0.15, "idle", Vector2.ZERO, ""],
		["scout", Vector2(0.50, 0.48), -0.30, "idle", Vector2.ZERO, ""],
	]
	for item in cast:
		var start_p := Vector2(cx, cz) + (item[1] as Vector2)
		var u := sim.spawn_unit(str(item[0]), start_p, false)
		u["yaw"] = float(item[2])
		u["state"] = str(item[3])
		u["carrying"] = str(item[5])
		u["state_timer"] = 99.0
		var walk_vec: Vector2 = item[4]
		if walk_vec.length() > 0.1:
			u["path"] = [start_p + walk_vec]
			u["speed_now"] = 1.5
		else:
			u["path"] = []
			u["speed_now"] = 0.0


func _stage_siege_and_airships() -> Vector2:
	var target_pos := Vector2(float(sim.map.starter_hub_tile.x) + 6.0, float(sim.map.starter_hub_tile.y))
	if sim.cultures.size() > 0:
		var c: Dictionary = sim.cultures[0]
		c["discovered"] = true
		c["relation"] = DiplomacyData.Relation.WAR
		var ht: Vector2i = c["hub_tile"]
		sim.map.reveal_radius(float(ht.x), float(ht.y), 20.0)
		terrain_view.refresh_explored_texture()
		target_pos = Vector2(float(ht.x) + 1.5, float(ht.y) + 0.5)

		# Damage two rival buildings so HP bars, flames & damage smoke shine clearly
		var cid := int(c["id"])
		var dmg_idx := 0
		for b in sim.buildings:
			if int(b.get("owner_culture_id", 0)) == cid:
				if dmg_idx == 0:
					b["hp"] = int(float(b["max_hp"]) * 0.42)
					b["last_damage_time"] = sim.sim_time
				elif dmg_idx == 1:
					b["hp"] = int(float(b["max_hp"]) * 0.65)
					b["last_damage_time"] = sim.sim_time
				dmg_idx += 1

		# Place rubble pile on dry inland ground + attacking player formation + rival defenders
		var rubble := building_builder.build_rubble_pile(2, 2)
		var r_tile := sim.map.find_nearest_walkable_land(int(target_pos.x - 2.0), int(target_pos.y + 3.0))
		var rp := Vector2(float(r_tile.x) + 0.5, float(r_tile.y) + 0.5) if r_tile.x >= 0 else target_pos
		rubble.position = Vector3(rp.x, maxf(0.2, sim.map.sample_height(rp.x, rp.y)), rp.y)
		fx_root.add_child(rubble)
		_rubbles.append(rubble)

		for off in [Vector2(-1.8, 2.2), Vector2(-1.0, 2.6), Vector2(-2.2, 1.4)]:
			var lp := sim.map.find_nearest_walkable_land(int(target_pos.x + off.x), int(target_pos.y + off.y))
			if lp.x >= 0:
				var m := sim.spawn_unit("militiaman", Vector2(lp.x + 0.5, lp.y + 0.5), true)
				m["yaw"] = 0.6
		for off in [Vector2(-2.8, 2.8), Vector2(-2.0, 3.2)]:
			var lp := sim.map.find_nearest_walkable_land(int(target_pos.x + off.x), int(target_pos.y + off.y))
			if lp.x >= 0:
				var cb := sim.spawn_unit("crossbowman", Vector2(lp.x + 0.5, lp.y + 0.5), true)
				cb["yaw"] = 0.6

		# Spawn Digital Age Sky-Courier Airship & Recon Gyrocopter overhead!
		if sim.registry.professions.has("cargo_airship"):
			var air := sim.spawn_unit("cargo_airship", target_pos + Vector2(-2.4, -1.6), true)
			air["yaw"] = 0.85
		if sim.registry.professions.has("scout_gyro"):
			var gyro := sim.spawn_unit("scout_gyro", target_pos + Vector2(2.4, -2.1), true)
			gyro["yaw"] = -0.65
	return target_pos


func _save_shot(filename: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		var out_path := _showcase_dir.path_join(filename)
		var err := img.save_png(out_path)
		print("SHOWCASE: saved %s (err=%d)" % [out_path, err])
