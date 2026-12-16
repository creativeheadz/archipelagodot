class_name HudController
extends CanvasLayer
## Dark Oak, Parchment & Brass UI (Design Bible Section 15).
## Full feature parity: Top ledger bar, Minimap (with rival cultures & drag-pan),
## Build Palette with 3D thumbnails, Docked Inspector (houses, workshops, training/rally,
## Troop Transport embark, Trade Ship cargo/routes, multi-unit formations),
## Modals for Diplomacy, Tech Tree, Trade, Packs, Named+Autosave Saves, Old Forge Radio Audio,
## GitHub Updates/What's New, and Game Menu (Skirmish/Raiders, Graphics Low/Med/High, UI Scale, 5 Map Sizes).

signal build_selected(def_id: String)
signal demolish_toggled(active: bool)
signal speed_changed(speed: float, paused: bool)
signal day_key_selected(day_key: int, auto_cycle: bool)
signal minimap_clicked(world_xz: Vector2)
signal building_action(action: String, bid: int, extra: Variant)
signal formation_selected(formation_kind: int)
signal new_world_requested(seed_val: int, preset: int, living_demo: bool)
signal save_requested(slot_name: String)
signal load_requested(slot_name: String)
signal delete_save_requested(slot_name: String)
signal camera_option_changed(opt: String, val: Variant)
signal graphics_preset_changed(preset: String)
signal ui_scale_changed(scale_val: float)
signal packs_changed(disabled_ids: Array[String])
signal set_rally_mode_requested(bid: int)
signal focus_world_requested(world_xz: Vector2)

var _sim: SimEngine
var _icons: IconStudio
var _sound: SoundManager
var _settings: SettingsManager
var _updater: ReleaseUpdater
var _char_builder: CharacterBuilder

var _font_serif: FontFile
var _font_sans: FontFile
var _font_sans_bold: FontFile
var _theme: Theme

# Root UI nodes
var _root: Control
var _select_box_overlay: Control
var _select_box_rect: Rect2 = Rect2()
var _select_box_active: bool = false
var _float_layer: Control
var _floating_labels: Array[Dictionary] = [] # { node: Label, world_pos: Vector3, age: float }

var _top_bar: PanelContainer
var _gold_lbl: Label
var _pop_lbl: Label
var _wind_lbl: Label
var _res_labels: Dictionary = {}
var _speed_btns: Dictionary = {}
var _day_btns: Dictionary = {}
var _diplo_btn: Button
var _tech_btn: Button

var _palette_panel: PanelContainer
var _tab_btns: Dictionary = {}
var _cards_grid: GridContainer
var _card_icons: Dictionary = {}
var _card_btns: Dictionary = {}
var _demolish_btn: Button
var _hover_hint_lbl: Label
var _active_tab: String = "infra"
var _active_build_id: String = ""
var _demolish_mode: bool = false

var _formation_panel: PanelContainer
var _formation_btns: Dictionary = {}

var _inspector_panel: PanelContainer
var _inspector_vbox: VBoxContainer
var _inspected_building_id: int = -1
var _inspected_unit_ids: Array[int] = []

var _minimap_panel: PanelContainer
var _minimap_tex_rect: TextureRect
var _minimap_img: Image
var _minimap_tex: ImageTexture
var _minimap_dragging: bool = false

var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_timer: float = 0.0

var _modal_panel: PanelContainer
var _modal_title: Label
var _modal_body: VBoxContainer
var _active_modal: String = ""
var _audio_now_playing_lbl: Label = null
var _audio_status_lbl: Label = null

var _ui_refresh_accum: float = 0.0


func setup(
	sim: SimEngine,
	icons: IconStudio,
	sound: SoundManager,
	settings: SettingsManager,
	updater: ReleaseUpdater,
	char_builder: CharacterBuilder
) -> void:
	_sim = sim
	_icons = icons
	_sound = sound
	_settings = settings
	_updater = updater
	_char_builder = char_builder
	_icons.building_icon_ready.connect(_on_building_icon_ready)
	if _sound != null:
		_sound.status_changed.connect(_on_sound_status_changed)
	if _updater != null:
		_updater.check_finished.connect(_on_update_check_finished)

	_load_fonts_and_theme()

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme
	add_child(_root)

	# World-projected floating text & drag selection box behind panels
	_float_layer = Control.new()
	_float_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_float_layer)

	_select_box_overlay = Control.new()
	_select_box_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_select_box_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_box_overlay.draw.connect(_draw_select_box)
	_root.add_child(_select_box_overlay)

	_build_top_bar()
	_build_minimap()
	_build_palette()
	_build_formation_bar()
	_build_inspector()
	_build_toast()
	_build_modal()

	rebuild_palette_tab("infra")
	rebuild_minimap()
	refresh_top_bar()


func _load_fonts_and_theme() -> void:
	_font_serif = load("res://assets/fonts/LiberationSerif-Bold.ttf")
	_font_sans = load("res://assets/fonts/LiberationSans-Regular.ttf")
	_font_sans_bold = load("res://assets/fonts/LiberationSans-Bold.ttf")

	_theme = Theme.new()
	if _font_sans != null:
		_theme.default_font = _font_sans
	_theme.default_font_size = 13

	var panel_sb := _make_stylebox(Palette.UI_OAK_DARK, Palette.UI_BRASS, 1, 5, 8)
	_theme.set_stylebox("panel", "PanelContainer", panel_sb)

	var btn_norm := _make_stylebox(Palette.UI_OAK_CARD, Color("#6D5631"), 1, 4, 5)
	var btn_hov := _make_stylebox(Color("#453728"), Palette.UI_BRASS_BRIGHT, 1, 4, 5)
	var btn_press := _make_stylebox(Color("#544028"), Palette.UI_BRASS_BRIGHT, 2, 4, 5)
	var btn_dis := _make_stylebox(Color("#251F19"), Color("#3E3429"), 1, 4, 5)

	_theme.set_stylebox("normal", "Button", btn_norm)
	_theme.set_stylebox("hover", "Button", btn_hov)
	_theme.set_stylebox("pressed", "Button", btn_press)
	_theme.set_stylebox("disabled", "Button", btn_dis)
	_theme.set_color("font_color", "Button", Palette.UI_PARCHMENT)
	_theme.set_color("font_hover_color", "Button", Palette.UI_BRASS_BRIGHT)
	_theme.set_color("font_pressed_color", "Button", Palette.UI_BRASS_BRIGHT)
	_theme.set_color("font_disabled_color", "Button", Color("#6F6659"))
	_theme.set_color("font_color", "Label", Palette.UI_PARCHMENT)


func _make_stylebox(bg: Color, border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(bg.r, bg.g, bg.b, 0.94)
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	return sb


# ---------------------------------------------------------------------------
# DRAG SELECTION BOX & WORLD FLOATING TEXT
# ---------------------------------------------------------------------------

func set_selection_box(active: bool, rect: Rect2 = Rect2()) -> void:
	_select_box_active = active
	_select_box_rect = rect
	if _select_box_overlay != null:
		_select_box_overlay.queue_redraw()


func _draw_select_box() -> void:
	if not _select_box_active or _select_box_rect.size.length() < 4.0:
		return
	var fill := Color(Palette.UI_BRASS_BRIGHT.r, Palette.UI_BRASS_BRIGHT.g, Palette.UI_BRASS_BRIGHT.b, 0.16)
	_select_box_overlay.draw_rect(_select_box_rect, fill, true)
	_select_box_overlay.draw_rect(_select_box_rect, Palette.UI_BRASS_BRIGHT, false, 1.5)


func spawn_floating_text(world_pos: Vector3, text: String, col: Color) -> void:
	if _float_layer == null:
		return
	if _floating_labels.size() >= 10:
		var old: Dictionary = _floating_labels.pop_front()
		if is_instance_valid(old["node"]):
			(old["node"] as Label).queue_free()
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font_sans_bold != null:
		lbl.add_theme_font_override("font", _font_sans_bold)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_shadow_color", Color(0.08, 0.06, 0.04, 0.92))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	_float_layer.add_child(lbl)
	_floating_labels.append({ "node": lbl, "world_pos": world_pos, "age": 0.0 })


func update_floating_texts(dt: float, cam: Camera3D) -> void:
	if cam == null:
		return
	for i in range(_floating_labels.size() - 1, -1, -1):
		var item: Dictionary = _floating_labels[i]
		var lbl: Label = item["node"]
		var age: float = float(item["age"]) + dt
		item["age"] = age
		if age >= 2.2 or not is_instance_valid(lbl):
			if is_instance_valid(lbl):
				lbl.queue_free()
			_floating_labels.remove_at(i)
			continue
		var wp: Vector3 = item["world_pos"] + Vector3(0.0, age * 0.65, 0.0)
		if cam.is_position_behind(wp):
			lbl.visible = false
		else:
			lbl.visible = true
			var sp := cam.unproject_position(wp)
			lbl.position = sp - Vector2(lbl.size.x * 0.5, 10.0)
			lbl.modulate.a = clampf(1.0 - maxf(0.0, (age - 1.3) / 0.9), 0.0, 1.0)


# ---------------------------------------------------------------------------
# TOP LEDGER BAR
# ---------------------------------------------------------------------------

func _build_top_bar() -> void:
	_top_bar = PanelContainer.new()
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 8
	_top_bar.offset_right = -8
	_top_bar.offset_top = 6
	_top_bar.offset_bottom = 76
	_root.add_child(_top_bar)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_top_bar.add_child(vbox)

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 9)
	vbox.add_child(r1)

	var gold_ic := TextureRect.new()
	gold_ic.texture = _icons.get_good_icon("gold")
	gold_ic.custom_minimum_size = Vector2(20, 20)
	gold_ic.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	r1.add_child(gold_ic)

	_gold_lbl = Label.new()
	_gold_lbl.add_theme_font_override("font", _font_sans_bold)
	_gold_lbl.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	r1.add_child(_gold_lbl)

	r1.add_child(_vsep())

	_pop_lbl = Label.new()
	_pop_lbl.add_theme_font_override("font", _font_sans_bold)
	r1.add_child(_pop_lbl)

	_wind_lbl = Label.new()
	_wind_lbl.add_theme_color_override("font_color", Palette.UI_INFO)
	r1.add_child(_wind_lbl)

	r1.add_child(_vsep())

	var shown_goods := ["wood", "stone", "tools", "bricks", "fish", "cloth", "alcohol", "salt", "manuscripts"]
	for rid in shown_goods:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 3)
		hb.tooltip_text = _sim.registry.get_resource_name(rid)
		var tr := TextureRect.new()
		tr.texture = _icons.get_good_icon(rid)
		tr.custom_minimum_size = Vector2(18, 18)
		tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		hb.add_child(tr)
		var vl := Label.new()
		vl.text = "0"
		hb.add_child(vl)
		var tl := Label.new()
		tl.text = "•"
		tl.add_theme_font_size_override("font_size", 11)
		hb.add_child(tl)
		r1.add_child(hb)
		_res_labels[rid] = { "val": vl, "trend": tl }

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(spacer)

	for cfg in [["||", 0.0, true], ["1×", 1.0, false], ["2×", 2.0, false], ["4×", 4.0, false]]:
		var b := Button.new()
		b.text = cfg[0]
		b.custom_minimum_size = Vector2(32, 24)
		var spd: float = cfg[1]
		var is_p: bool = cfg[2]
		b.pressed.connect(func() -> void:
			_sound.play_click()
			speed_changed.emit(spd, is_p)
			_highlight_speed(cfg[0])
		)
		r1.add_child(b)
		_speed_btns[cfg[0]] = b
	_highlight_speed("1×")

	# Row 2: Archipelago Title + Diplomacy, Techs, Trade, Packs, Saves, Audio, Updates, Menu + Light Keys
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 5)
	vbox.add_child(r2)

	var title_lbl := Label.new()
	title_lbl.text = "ARCHIPELAGO"
	if _font_serif != null:
		title_lbl.add_theme_font_override("font", _font_serif)
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	r2.add_child(title_lbl)

	r2.add_child(_vsep())

	for m_cfg in [
		["Diplomacy", "diplomacy"], ["Techs", "techs"], ["Trade", "trade"],
		["Packs", "packs"], ["Saves", "saves"], ["Audio", "audio"],
		["Updates", "updates"], ["Menu (Esc)", "menu"],
	]:
		var mb := Button.new()
		mb.text = m_cfg[0]
		mb.custom_minimum_size = Vector2(0, 24)
		var mid: String = m_cfg[1]
		mb.pressed.connect(func() -> void:
			_sound.play_click()
			toggle_modal(mid)
		)
		r2.add_child(mb)
		if mid == "diplomacy":
			_diplo_btn = mb
		elif mid == "techs":
			_tech_btn = mb

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(sp2)

	var light_lbl := Label.new()
	light_lbl.text = "Light:"
	light_lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	r2.add_child(light_lbl)

	for d_cfg in [
		["Morning", SimEngine.DayKey.MORNING, false],
		["Afternoon", SimEngine.DayKey.AFTERNOON, false],
		["Dusk", SimEngine.DayKey.DUSK, false],
		["Night", SimEngine.DayKey.NIGHT, false],
		["Cycle", -1, true],
	]:
		var db := Button.new()
		db.text = d_cfg[0]
		db.custom_minimum_size = Vector2(0, 24)
		var dk: int = d_cfg[1]
		var ac: bool = d_cfg[2]
		db.pressed.connect(func() -> void:
			_sound.play_click()
			day_key_selected.emit(dk, ac)
			_highlight_day_btn(d_cfg[0])
		)
		r2.add_child(db)
		_day_btns[d_cfg[0]] = db
	_highlight_day_btn("Afternoon")


func _vsep() -> VSeparator:
	var s := VSeparator.new()
	s.modulate = Palette.UI_BRASS
	return s


func _highlight_speed(active_label: String) -> void:
	for k in _speed_btns.keys():
		var b: Button = _speed_btns[k]
		b.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT if k == active_label else Palette.UI_PARCHMENT)


func sync_speed(spd: float, is_paused: bool) -> void:
	if is_paused:
		_highlight_speed("||")
	elif spd >= 3.5:
		_highlight_speed("4×")
	elif spd >= 1.8:
		_highlight_speed("2×")
	else:
		_highlight_speed("1×")


func sync_day_key(dk: int) -> void:
	_highlight_day_btn(str(SimEngine.DAY_KEY_NAMES.get(dk, "Afternoon")))


func _highlight_day_btn(active_label: String) -> void:
	for k in _day_btns.keys():
		var b: Button = _day_btns[k]
		b.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT if k == active_label else Palette.UI_PARCHMENT)


# ---------------------------------------------------------------------------
# BOTTOM-LEFT MINIMAP (WITH RIVAL CULTURES & DRAG-PAN)
# ---------------------------------------------------------------------------

func _build_minimap() -> void:
	_minimap_panel = PanelContainer.new()
	_minimap_panel.anchor_left = 0.0
	_minimap_panel.anchor_right = 0.0
	_minimap_panel.anchor_top = 1.0
	_minimap_panel.anchor_bottom = 1.0
	_minimap_panel.offset_left = 10
	_minimap_panel.offset_right = 344
	_minimap_panel.offset_top = -152
	_minimap_panel.offset_bottom = -10
	_root.add_child(_minimap_panel)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	_minimap_panel.add_child(hb)

	_minimap_tex_rect = TextureRect.new()
	_minimap_tex_rect.custom_minimum_size = Vector2(148, 114)
	_minimap_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_minimap_tex_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_minimap_tex_rect.gui_input.connect(_on_minimap_input)
	hb.add_child(_minimap_tex_rect)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	hb.add_child(info)

	var h := Label.new()
	h.text = "Archipelago Chart"
	if _font_serif != null:
		h.add_theme_font_override("font", _font_serif)
	h.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	info.add_child(h)

	var hint := Label.new()
	hint.text = "WASD / Mid-Drag: Pan · Q/E: Turn\nDrag Box: Select Units · Dbl-Click: Type\nRight-Click: Move / Fish / Board / Siege\nCtrl +/-/0: UI Scale · V: 28°/45°"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(hint)


func _on_minimap_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_minimap_dragging = (event as InputEventMouseButton).pressed
		if _minimap_dragging:
			_emit_minimap_pos((event as InputEventMouseButton).position)
	elif event is InputEventMouseMotion and _minimap_dragging:
		_emit_minimap_pos((event as InputEventMouseMotion).position)


func _emit_minimap_pos(pos: Vector2) -> void:
	var sz := _minimap_tex_rect.size
	if sz.x > 0 and sz.y > 0:
		var wx := clampf(pos.x / sz.x, 0.0, 1.0) * float(_sim.map.width)
		var wz := clampf(pos.y / sz.y, 0.0, 1.0) * float(_sim.map.height)
		minimap_clicked.emit(Vector2(wx, wz))


func rebuild_minimap(cam_world: Vector2 = Vector2(-1, -1)) -> void:
	var w := _sim.map.width
	var h := _sim.map.height
	# Downsample Continental/Grand minimap image to keep refresh instantaneous!
	var step := 2 if w >= 192 else 1
	var mw := maxi(1, w / step)
	var mh := maxi(1, h / step)
	if _minimap_img == null or _minimap_img.get_width() != mw or _minimap_img.get_height() != mh:
		_minimap_img = Image.create(mw, mh, false, Image.FORMAT_RGB8)
		_minimap_tex = ImageTexture.create_from_image(_minimap_img)
		_minimap_tex_rect.texture = _minimap_tex

	for my in range(mh):
		var y := my * step
		for mx in range(mw):
			var x := mx * step
			var i := _sim.map.idx(x, y)
			var c: Color
			if _sim.map.explored[i] == 0:
				c = Color("#1B2834")
			elif _sim.map.building_id[i] >= 0:
				c = Palette.CLAY_TILE
			elif _sim.map.has_road[i] == 1:
				c = Palette.COBBLE if _sim.map.road_paved[i] == 1 else Palette.DRY_PATH
			else:
				match _sim.map.terrain[i]:
					WorldMap.Terrain.DEEP_WATER: c = Palette.DEEP
					WorldMap.Terrain.WATER: c = Palette.SHELF
					WorldMap.Terrain.SAND: c = Palette.SAND
					WorldMap.Terrain.GRASS: c = Palette.MEADOW
					WorldMap.Terrain.FOREST: c = Palette.FOREST_FLOOR
					WorldMap.Terrain.MOUNTAIN: c = Palette.CLIFF_SLATE
					_: c = Palette.FIELDSTONE
			_minimap_img.set_pixel(mx, my, c)

	# Paint rival AI settlements in faction colors when discovered
	for b in _sim.buildings:
		var cid := int(b.get("owner_culture_id", 0))
		if cid > 0:
			var cult := _sim.get_culture(cid)
			if bool(cult.get("discovered", false)):
				var bx := clampi(int(b["center"].x) / step, 0, mw - 1)
				var by := clampi(int(b["center"].y) / step, 0, mh - 1)
				_minimap_img.set_pixel(bx, by, cult["color"])

	# Ships, aircraft & raiders on chart
	for u in _sim.units:
		var sx := clampi(int(u["pos"].x) / step, 0, mw - 1)
		var sy := clampi(int(u["pos"].y) / step, 0, mh - 1)
		if str(u["faction"]) == "raider":
			_minimap_img.set_pixel(sx, sy, Palette.UI_BAD)
		elif bool(u["is_flying"]):
			_minimap_img.set_pixel(sx, sy, Palette.UI_INFO)
		elif bool(u["is_ship"]) and str(u["faction"]) == "player":
			_minimap_img.set_pixel(sx, sy, Palette.UI_BRASS_BRIGHT)

	# Camera marker
	if cam_world.x >= 0:
		var cx := clampi(int(cam_world.x) / step, 1, mw - 2)
		var cy := clampi(int(cam_world.y) / step, 1, mh - 2)
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			_minimap_img.set_pixel(cx + d.x, cy + d.y, Palette.UI_PARCHMENT)

	_minimap_tex.update(_minimap_img)


# ---------------------------------------------------------------------------
# FORMATION SELECTOR BAR (APPEARS WHEN UNITS ARE SELECTED)
# ---------------------------------------------------------------------------

func _build_formation_bar() -> void:
	_formation_panel = PanelContainer.new()
	_formation_panel.anchor_left = 0.5
	_formation_panel.anchor_right = 0.5
	_formation_panel.anchor_top = 1.0
	_formation_panel.anchor_bottom = 1.0
	_formation_panel.offset_left = -165
	_formation_panel.offset_right = 165
	_formation_panel.offset_top = -54
	_formation_panel.offset_bottom = -10
	_formation_panel.visible = false
	_root.add_child(_formation_panel)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	_formation_panel.add_child(hb)

	var lbl := Label.new()
	lbl.text = "Formation:"
	lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	hb.add_child(lbl)

	for kind in [Formations.Kind.BOX, Formations.Kind.LINE, Formations.Kind.WEDGE, Formations.Kind.LOOSE]:
		var btn := Button.new()
		btn.text = Formations.label(kind)
		btn.custom_minimum_size = Vector2(54, 24)
		var fk: int = kind
		btn.pressed.connect(func() -> void:
			_sound.play_click()
			formation_selected.emit(fk)
			_highlight_formation(fk)
		)
		hb.add_child(btn)
		_formation_btns[fk] = btn
	_highlight_formation(Formations.Kind.BOX)


func _highlight_formation(active_kind: int) -> void:
	for k in _formation_btns.keys():
		var b: Button = _formation_btns[k]
		b.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT if int(k) == active_kind else Palette.UI_PARCHMENT)


# ---------------------------------------------------------------------------
# BOTTOM-RIGHT BUILD PALETTE
# ---------------------------------------------------------------------------

func _build_palette() -> void:
	_palette_panel = PanelContainer.new()
	_palette_panel.anchor_left = 1.0
	_palette_panel.anchor_right = 1.0
	_palette_panel.anchor_top = 1.0
	_palette_panel.anchor_bottom = 1.0
	_palette_panel.offset_left = -568
	_palette_panel.offset_right = -10
	_palette_panel.offset_top = -226
	_palette_panel.offset_bottom = -10
	_root.add_child(_palette_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_palette_panel.add_child(vbox)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	vbox.add_child(tab_row)

	for t_cfg in [
		["infra", "Infra"], ["houses", "Houses"], ["gather", "Gather"],
		["food", "Food"], ["industry", "Industry"], ["civic", "Civic"], ["military", "Military"],
	]:
		var tb := Button.new()
		tb.text = t_cfg[1]
		tb.custom_minimum_size = Vector2(0, 24)
		var tid: String = t_cfg[0]
		tb.pressed.connect(func() -> void:
			_sound.play_click()
			rebuild_palette_tab(tid)
		)
		tab_row.add_child(tb)
		_tab_btns[tid] = tb

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_child(sp)

	_demolish_btn = Button.new()
	_demolish_btn.text = "Demolish (X)"
	_demolish_btn.custom_minimum_size = Vector2(0, 24)
	_demolish_btn.add_theme_color_override("font_color", Palette.UI_BAD)
	_demolish_btn.pressed.connect(func() -> void:
		_sound.play_click()
		set_demolish_mode(not _demolish_mode)
	)
	tab_row.add_child(_demolish_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_cards_grid = GridContainer.new()
	_cards_grid.columns = 3
	_cards_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_grid.add_theme_constant_override("h_separation", 6)
	_cards_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_cards_grid)

	_hover_hint_lbl = Label.new()
	_hover_hint_lbl.text = "Select a structure to build. Right-click or Esc cancels placement."
	_hover_hint_lbl.add_theme_font_size_override("font_size", 11)
	_hover_hint_lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_hover_hint_lbl.clip_text = true
	vbox.add_child(_hover_hint_lbl)


func rebuild_palette_tab(tab_id: String) -> void:
	_active_tab = tab_id
	for k in _tab_btns.keys():
		var tb: Button = _tab_btns[k]
		tb.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT if k == tab_id else Palette.UI_PARCHMENT)

	for c in _cards_grid.get_children():
		c.queue_free()
	_card_icons.clear()
	_card_btns.clear()

	for def in _sim.registry.get_buildings_in_tab(tab_id):
		var bid: String = str(def["id"])
		var card_btn := Button.new()
		card_btn.custom_minimum_size = Vector2(172, 60)
		card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var unlocked := _sim.is_building_unlocked(bid)
		card_btn.disabled = not unlocked

		var hb := HBoxContainer.new()
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 6; hb.offset_right = -6; hb.offset_top = 4; hb.offset_bottom = -4
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_theme_constant_override("separation", 6)
		card_btn.add_child(hb)

		var icon_tr := TextureRect.new()
		icon_tr.custom_minimum_size = Vector2(54, 44)
		icon_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cached := _icons.get_building_icon(bid)
		if cached != null:
			icon_tr.texture = cached
		hb.add_child(icon_tr)
		_card_icons[bid] = icon_tr

		var text_vb := VBoxContainer.new()
		text_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_vb.add_theme_constant_override("separation", 1)
		hb.add_child(text_vb)

		var nm := Label.new()
		nm.text = str(def.get("name", bid))
		nm.add_theme_font_override("font", _font_sans_bold)
		nm.add_theme_font_size_override("font_size", 12)
		nm.clip_text = true
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_vb.add_child(nm)

		var cost_lbl := Label.new()
		cost_lbl.text = _format_cost(def) if unlocked else _format_lock(def)
		cost_lbl.add_theme_font_size_override("font_size", 11)
		cost_lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM if unlocked else Palette.UI_WARN)
		cost_lbl.clip_text = true
		cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_vb.add_child(cost_lbl)

		card_btn.pressed.connect(func() -> void:
			_sound.play_click()
			set_active_build(bid)
		)
		card_btn.mouse_entered.connect(func() -> void:
			_hover_hint_lbl.text = "%s — %s" % [str(def.get("name", bid)), str(def.get("description", ""))]
		)
		_cards_grid.add_child(card_btn)
		_card_btns[bid] = card_btn


func _on_building_icon_ready(def_id: String, tex: ImageTexture) -> void:
	if _card_icons.has(def_id) and is_instance_valid(_card_icons[def_id]):
		(_card_icons[def_id] as TextureRect).texture = tex


func _format_cost(def: Dictionary) -> String:
	var parts: Array[String] = []
	var gc := int(def.get("gold_cost", 0))
	if gc > 0:
		parts.append("%dg" % gc)
	var rc: Dictionary = def.get("resource_cost", {})
	for rid in rc.keys():
		parts.append("%d %s" % [int(rc[rid]), _sim.registry.get_resource_name(rid)])
	return " · ".join(parts)


func _format_lock(def: Dictionary) -> String:
	var req_tier := str(def.get("unlock_tier", ""))
	if not req_tier.is_empty():
		return "Needs %s" % _sim.registry.get_tier_display_name(req_tier)
	var mp := int(def.get("unlock_min_pop", 0))
	if mp > 0:
		return "Needs Pop %d" % mp
	return "Locked"


func set_active_build(def_id: String) -> void:
	_active_build_id = def_id
	if not def_id.is_empty():
		_demolish_mode = false
		demolish_toggled.emit(false)
	build_selected.emit(def_id)


func set_demolish_mode(active: bool) -> void:
	_demolish_mode = active
	if active:
		_active_build_id = ""
		build_selected.emit("")
	demolish_toggled.emit(active)
	_demolish_btn.text = "Demolish [ON]" if active else "Demolish (X)"


# ---------------------------------------------------------------------------
# SINGLE DOCKED LEFT INSPECTOR
# ---------------------------------------------------------------------------

func _build_inspector() -> void:
	_inspector_panel = PanelContainer.new()
	_inspector_panel.anchor_left = 0.0
	_inspector_panel.anchor_right = 0.0
	_inspector_panel.anchor_top = 0.0
	_inspector_panel.anchor_bottom = 0.0
	_inspector_panel.offset_left = 10
	_inspector_panel.offset_right = 316
	_inspector_panel.offset_top = 84
	_inspector_panel.offset_bottom = 486
	_inspector_panel.visible = false
	_root.add_child(_inspector_panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inspector_panel.add_child(scroll)

	_inspector_vbox = VBoxContainer.new()
	_inspector_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_inspector_vbox)


func inspect_building(bid: int) -> void:
	_inspected_building_id = bid
	_inspected_unit_ids.clear()
	_formation_panel.visible = false
	_refresh_inspector()


func inspect_unit(uid: int) -> void:
	inspect_units([uid])


func inspect_units(uids: Array[int]) -> void:
	_inspected_unit_ids = uids.duplicate()
	_inspected_building_id = -1
	var any_directable := false
	for uid in uids:
		var u := _sim.get_unit(uid)
		if not u.is_empty() and bool(u["directable"]):
			any_directable = true
			break
	_formation_panel.visible = any_directable
	_highlight_formation(_sim.unit_formation)
	_refresh_inspector()


func clear_inspector() -> void:
	_inspected_building_id = -1
	_inspected_unit_ids.clear()
	_inspector_panel.visible = false
	_formation_panel.visible = false


func _refresh_inspector() -> void:
	for c in _inspector_vbox.get_children():
		c.queue_free()

	if _inspected_building_id >= 0:
		var b := _sim.get_building(_inspected_building_id)
		if b.is_empty():
			_inspector_panel.visible = false
			return
		_inspector_panel.visible = true
		_populate_building_inspector(b)
		return

	if _inspected_unit_ids.size() == 1:
		var u := _sim.get_unit(_inspected_unit_ids[0])
		if u.is_empty():
			_inspector_panel.visible = false
			return
		_inspector_panel.visible = true
		_populate_unit_inspector(u)
		return
	elif _inspected_unit_ids.size() > 1:
		var alive: Array[Dictionary] = []
		for uid in _inspected_unit_ids:
			var u := _sim.get_unit(uid)
			if not u.is_empty():
				alive.append(u)
		if alive.is_empty():
			_inspector_panel.visible = false
			return
		_inspector_panel.visible = true
		_populate_multi_unit_inspector(alive)
		return

	_inspector_panel.visible = false


func _populate_building_inspector(b: Dictionary) -> void:
	var def: Dictionary = _sim.registry.buildings.get(b["def_id"], {})
	var owner_cid := int(b.get("owner_culture_id", 0))
	var hdr := HBoxContainer.new()
	_inspector_vbox.add_child(hdr)
	var title := Label.new()
	title.text = str(b["name"])
	if _font_serif != null:
		title.add_theme_font_override("font", _font_serif)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var close_b := Button.new()
	close_b.text = "×"
	close_b.pressed.connect(clear_inspector)
	hdr.add_child(close_b)

	if owner_cid > 0:
		var cult := _sim.get_culture(owner_cid)
		var owner_l := Label.new()
		owner_l.text = "Owned by %s (%s)" % [str(cult.get("name", "Rival")), DiplomacyData.relation_label(int(cult.get("relation", 0)))]
		owner_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		owner_l.add_theme_color_override("font_color", Palette.UI_WARN)
		_inspector_vbox.add_child(owner_l)

	# Structural integrity HP bar when damaged or rival
	var hp := int(b.get("hp", 500))
	var mhp := maxi(1, int(b.get("max_hp", 500)))
	if hp < mhp or owner_cid > 0:
		var hp_l := Label.new()
		hp_l.text = "Integrity: %d / %d HP" % [hp, mhp]
		hp_l.add_theme_color_override("font_color", Palette.UI_GOOD if hp > mhp * 0.6 else Palette.UI_BAD)
		_inspector_vbox.add_child(hp_l)
		var hpb := ProgressBar.new()
		hpb.min_value = 0.0; hpb.max_value = float(mhp); hpb.value = float(hp)
		hpb.custom_minimum_size = Vector2(0, 14)
		_inspector_vbox.add_child(hpb)

	var desc := Label.new()
	desc.text = str(def.get("description", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_inspector_vbox.add_child(desc)

	if owner_cid > 0:
		var open_d := Button.new()
		open_d.text = "Open Diplomacy Ledger"
		open_d.pressed.connect(func() -> void: toggle_modal("diplomacy"))
		_inspector_vbox.add_child(open_d)
		return

	if bool(b["is_housing"]):
		var tid := str(b["tier_id"])
		var tdef: Dictionary = _sim.registry.tiers.get(tid, {})
		var tier_lbl := Label.new()
		tier_lbl.text = "%s Dwelling · %d / %d Residents" % [
			_sim.registry.get_tier_display_name(tid),
			int(b["residents"]),
			int(tdef.get("max_residents_per_house", 8))
		]
		tier_lbl.add_theme_font_override("font", _font_sans_bold)
		_inspector_vbox.add_child(tier_lbl)

		var pb := ProgressBar.new()
		pb.min_value = 0.0; pb.max_value = 100.0; pb.value = float(b.get("satisfaction", 0.0)) * 100.0
		pb.custom_minimum_size = Vector2(0, 16)
		_inspector_vbox.add_child(pb)

		var needs_met: Dictionary = b.get("needs_met", {})
		for k in needs_met.keys():
			var ok: bool = bool(needs_met[k])
			var nl := Label.new()
			nl.text = ("✓ " if ok else "○ ") + str(k).trim_prefix("srv_").capitalize()
			nl.add_theme_color_override("font_color", Palette.UI_GOOD if ok else Palette.UI_WARN)
			_inspector_vbox.add_child(nl)
	else:
		var outputs: Dictionary = def.get("outputs", {})
		if not outputs.is_empty():
			var rec := Label.new()
			var ins: Dictionary = def.get("inputs", {})
			var in_txt := ""
			if not ins.is_empty():
				var ip: Array[String] = []
				for k in ins.keys():
					ip.append("%d %s" % [int(ins[k]), _sim.registry.get_resource_name(k)])
				in_txt = " + ".join(ip) + " → "
			var op: Array[String] = []
			for k in outputs.keys():
				op.append("%d %s" % [int(outputs[k]), _sim.registry.get_resource_name(k)])
			rec.text = "Craft: %s%s (%.1fs)" % [in_txt, " + ".join(op), float(def.get("cycle_seconds", 6.0))]
			_inspector_vbox.add_child(rec)

		if str(def.get("behavior_id", "")) == "academy_research":
			var al := Label.new()
			al.text = "Royal Academy Bonus: +35% Research Speed"
			al.add_theme_color_override("font_color", Palette.UI_INFO)
			_inspector_vbox.add_child(al)
		elif str(def.get("behavior_id", "")) == "watchtower_defense":
			var wl := Label.new()
			wl.text = "Auto-fires bolts at raiders & foes (7.5 tiles)"
			wl.add_theme_color_override("font_color", Palette.UI_INFO)
			_inspector_vbox.add_child(wl)

		var road_lbl := Label.new()
		var connected := bool(b.get("road_connected", true))
		road_lbl.text = "Road linked" if connected else "Awaiting road connection"
		road_lbl.add_theme_color_override("font_color", Palette.UI_GOOD if connected else Palette.UI_WARN)
		_inspector_vbox.add_child(road_lbl)

	# Trainable units / ships / aircraft + Meeting Point controls
	var trainables: Array = def.get("trainable_units", [])
	var bid_val: int = int(b["id"])
	if trainables.size() > 0:
		var t_hdr := Label.new()
		t_hdr.text = "Commission Crew / Vessels (Shift = ×5)"
		t_hdr.add_theme_font_override("font", _font_sans_bold)
		t_hdr.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		_inspector_vbox.add_child(t_hdr)

		for pid in trainables:
			var pdef: Dictionary = _sim.registry.professions.get(str(pid), {})
			var tb := Button.new()
			var cost_parts: Array[String] = []
			var tc: Dictionary = pdef.get("train_cost", {})
			for ck in tc.keys():
				cost_parts.append("%d %s" % [int(tc[ck]), "Gold" if ck == "gold" else _sim.registry.get_resource_name(ck)])
			tb.text = "Train %s (%s)" % [str(pdef.get("name", pid)), ", ".join(cost_parts)]
			var u_pid: String = str(pid)
			tb.pressed.connect(func() -> void:
				_sound.play_click()
				var qty := 5 if Input.is_key_pressed(KEY_SHIFT) else 1
				building_action.emit("train", bid_val, [u_pid, qty])
				_refresh_inspector()
			)
			_inspector_vbox.add_child(tb)

		# Meeting Point (Rally Point) row
		var rally_row := HBoxContainer.new()
		_inspector_vbox.add_child(rally_row)
		var rbtn := Button.new()
		rbtn.text = "Set Meeting Point"
		rbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rbtn.pressed.connect(func() -> void:
			_sound.play_click()
			set_rally_mode_requested.emit(bid_val)
		)
		rally_row.add_child(rbtn)
		if bool(b.get("has_rally", false)):
			var cbtn := Button.new()
			cbtn.text = "Clear"
			cbtn.pressed.connect(func() -> void:
				_sound.play_click()
				_sim.clear_building_rally_point(bid_val)
				_refresh_inspector()
			)
			rally_row.add_child(cbtn)

		var q: Array = b.get("train_queue", [])
		if q.size() > 0:
			var ql := Label.new()
			ql.text = "Queue (%d/20) — click to refund:" % q.size()
			ql.add_theme_font_size_override("font_size", 11)
			_inspector_vbox.add_child(ql)
			var qflow := HFlowContainer.new()
			_inspector_vbox.add_child(qflow)
			for idx_q in range(mini(q.size(), 8)):
				var qb := Button.new()
				qb.text = "%d:%s ×" % [idx_q + 1, str(q[idx_q]).substr(0, 6)]
				var slot_i := idx_q
				qb.pressed.connect(func() -> void:
					_sound.play_click()
					building_action.emit("cancel_train", bid_val, slot_i)
					_refresh_inspector()
				)
				qflow.add_child(qb)

	var act_row := HBoxContainer.new()
	_inspector_vbox.add_child(act_row)
	var pause_b := Button.new()
	pause_b.text = "Resume" if bool(b["paused"]) else "Pause"
	pause_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pause_b.pressed.connect(func() -> void:
		_sound.play_click()
		building_action.emit("pause", bid_val, null)
		_refresh_inspector()
	)
	act_row.add_child(pause_b)

	var del_b := Button.new()
	del_b.text = "Demolish"
	del_b.add_theme_color_override("font_color", Palette.UI_BAD)
	del_b.pressed.connect(func() -> void:
		_sound.play_click()
		building_action.emit("demolish", bid_val, null)
		clear_inspector()
	)
	act_row.add_child(del_b)


func _populate_unit_inspector(u: Dictionary) -> void:
	var uid := int(u["id"])
	var prof := str(u["prof_id"])
	var hdr := HBoxContainer.new()
	_inspector_vbox.add_child(hdr)
	var title := Label.new()
	title.text = str(u["name"])
	if _font_serif != null:
		title.add_theme_font_override("font", _font_serif)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var close_b := Button.new()
	close_b.text = "×"
	close_b.pressed.connect(clear_inspector)
	hdr.add_child(close_b)

	var sub := Label.new()
	sub.text = "%s · HP %d / %d" % [str(u["title"]), int(u["hp"]), int(u["max_hp"])]
	sub.add_theme_font_override("font", _font_sans_bold)
	_inspector_vbox.add_child(sub)

	if int(u.get("attack_damage", 0)) > 0:
		var atk := Label.new()
		atk.text = "Attack %d · Range %.1f" % [int(u["attack_damage"]), float(u["attack_range"])]
		atk.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
		_inspector_vbox.add_child(atk)

	var trait_lbl := Label.new()
	trait_lbl.text = "Trait: %s" % str(u.get("trait", "Steadfast"))
	trait_lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_inspector_vbox.add_child(trait_lbl)

	var th_lbl := Label.new()
	th_lbl.text = "“%s”" % str(u.get("thought", ""))
	th_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	th_lbl.add_theme_color_override("font_color", Palette.UI_INFO)
	_inspector_vbox.add_child(th_lbl)

	# Troop Transport Embarked Passengers
	if int(u.get("transport_capacity", 0)) > 0 and bool(u["directable"]):
		var emb: Array = u.get("embarked_units", [])
		var el := Label.new()
		el.text = "Troops Aboard: %d / %d" % [emb.size(), int(u["transport_capacity"])]
		el.add_theme_font_override("font", _font_sans_bold)
		el.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		_inspector_vbox.add_child(el)
		for p in emb:
			var pl := Label.new()
			pl.text = "• %s (%s)" % [str(p["name"]), str(p["title"])]
			_inspector_vbox.add_child(pl)
		var hint := Label.new()
		hint.text = "Select land troops & right-click this ship to board; right-click any distant shore to disembark."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Palette.UI_GOOD)
		_inspector_vbox.add_child(hint)

	# Trade Ship Cargo Hold & Automated Trade Route
	if prof == "trade_ship" and bool(u["directable"]):
		var cargo: Dictionary = u.get("ship_cargo", {})
		var cl := Label.new()
		if cargo.is_empty():
			cl.text = "Cargo Hold: Empty (Cap %d)" % int(u.get("carry_capacity", 15))
		else:
			cl.text = "Cargo Hold: %d %s" % [int(cargo["amount"]), _sim.registry.get_resource_name(str(cargo["res"]))]
		cl.add_theme_font_override("font", _font_sans_bold)
		_inspector_vbox.add_child(cl)

		var lrow := HBoxContainer.new()
		_inspector_vbox.add_child(lrow)
		for rid in ["fish", "wood", "cloth", "salt"]:
			var lb := Button.new()
			lb.text = "+5 %s" % rid.substr(0, 4).capitalize()
			var r_id: String = rid
			lb.pressed.connect(func() -> void:
				var res := _sim.trade_ship_load_cargo(uid, r_id, 5)
				if res != "ok": show_toast(res, "warning")
				_refresh_inspector()
			)
			lrow.add_child(lb)
		if not cargo.is_empty():
			var ub := Button.new()
			ub.text = "Unload Hold to Storehouse"
			ub.pressed.connect(func() -> void:
				_sim.trade_ship_unload_cargo(uid)
				_refresh_inspector()
			)
			_inspector_vbox.add_child(ub)

		# Automated Trade Route selector
		var route: Dictionary = u.get("trade_route", {})
		var rlbl := Label.new()
		rlbl.text = "Automated Trade Route:"
		rlbl.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		_inspector_vbox.add_child(rlbl)
		var any_partner := false
		for c in _sim.cultures:
			if bool(c["discovered"]) and not bool(c["defeated"]) and DiplomacyData.can_trade(int(c["relation"])):
				any_partner = true
				var cid: int = int(c["id"])
				var active_here := int(route.get("culture_id", 0)) == cid
				var rb := Button.new()
				rb.text = ("■ Stop Route: " if active_here else "▶ Route: ") + str(c["name"]).substr(0, 22)
				rb.pressed.connect(func() -> void:
					var res := _sim.trade_ship_set_route(uid, 0 if active_here else cid)
					if res != "ok": show_toast(res, "warning")
					_refresh_inspector()
				)
				_inspector_vbox.add_child(rb)
		if not any_partner:
			var nl := Label.new()
			nl.text = "Sign a Trade Pact in Diplomacy to automate sea routes."
			nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			nl.add_theme_font_size_override("font_size", 11)
			nl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
			_inspector_vbox.add_child(nl)

	elif bool(u["directable"]):
		var cmd_hint := Label.new()
		if bool(u["is_flying"]):
			cmd_hint.text = "Right-click anywhere to fly over sea & mountains, or attack enemies."
		elif prof == "fishing_boat":
			cmd_hint.text = "Right-click sea or fish shoals to haul fresh Fish."
		elif prof == "villager":
			cmd_hint.text = "Right-click Forest/Stone/Iron/Salt/Coast to gather, or ground to march."
		else:
			cmd_hint.text = "Right-click ground to march, Troop Transport to board, or enemy to attack/besiege."
		cmd_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cmd_hint.add_theme_font_size_override("font_size", 11)
		cmd_hint.add_theme_color_override("font_color", Palette.UI_GOOD)
		_inspector_vbox.add_child(cmd_hint)


func _populate_multi_unit_inspector(selected: Array[Dictionary]) -> void:
	var hdr := HBoxContainer.new()
	_inspector_vbox.add_child(hdr)
	var title := Label.new()
	title.text = "Company (%d Selected)" % selected.size()
	if _font_serif != null:
		title.add_theme_font_override("font", _font_serif)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var close_b := Button.new()
	close_b.text = "×"
	close_b.pressed.connect(clear_inspector)
	hdr.add_child(close_b)

	var counts: Dictionary = {}
	for u in selected:
		var t := str(u["title"])
		counts[t] = int(counts.get(t, 0)) + 1
	for t in counts.keys():
		var l := Label.new()
		l.text = "• %d × %s" % [int(counts[t]), str(t)]
		_inspector_vbox.add_child(l)

	var hint := Label.new()
	hint.text = "Formation: %s\nRight-click to march, board transport, or besiege enemy buildings." % Formations.label(_sim.unit_formation)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Palette.UI_GOOD)
	_inspector_vbox.add_child(hint)


# ---------------------------------------------------------------------------
# TOAST & MODALS (Diplomacy, Techs, Trade, Packs, Saves, Audio, Updates, Menu)
# ---------------------------------------------------------------------------

func _build_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -280
	_toast_panel.offset_right = 280
	_toast_panel.offset_top = 84
	_toast_panel.offset_bottom = 118
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_panel)

	_toast_lbl = Label.new()
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(_toast_lbl)


func show_toast(text: String, tone: String = "info") -> void:
	_toast_lbl.text = text
	match tone:
		"good": _toast_lbl.add_theme_color_override("font_color", Palette.UI_GOOD)
		"warning": _toast_lbl.add_theme_color_override("font_color", Palette.UI_WARN)
		"bad": _toast_lbl.add_theme_color_override("font_color", Palette.UI_BAD)
		_: _toast_lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT)
	_toast_panel.visible = true
	_toast_timer = 4.6


func _build_modal() -> void:
	_modal_panel = PanelContainer.new()
	_modal_panel.anchor_left = 0.5
	_modal_panel.anchor_right = 0.5
	_modal_panel.anchor_top = 0.5
	_modal_panel.anchor_bottom = 0.5
	_modal_panel.offset_left = -270
	_modal_panel.offset_right = 270
	_modal_panel.offset_top = -245
	_modal_panel.offset_bottom = 245
	_modal_panel.visible = false
	_root.add_child(_modal_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_modal_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	vb.add_child(hdr)
	_modal_title = Label.new()
	if _font_serif != null:
		_modal_title.add_theme_font_override("font", _font_serif)
	_modal_title.add_theme_font_size_override("font_size", 18)
	_modal_title.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(_modal_title)
	var xbtn := Button.new()
	xbtn.text = "Close"
	xbtn.pressed.connect(close_modal)
	hdr.add_child(xbtn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)

	_modal_body = VBoxContainer.new()
	_modal_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_modal_body)


func close_modal() -> void:
	_active_modal = ""
	_modal_panel.visible = false
	var vp := _root.get_viewport()
	if vp != null:
		var f := vp.gui_get_focus_owner()
		if f != null:
			f.release_focus()


func toggle_modal(which: String) -> void:
	if _active_modal == which and _modal_panel.visible:
		close_modal()
		return
	open_modal(which)


func open_modal(which: String) -> void:
	_active_modal = which
	_modal_panel.visible = true
	for c in _modal_body.get_children():
		c.queue_free()

	match which:
		"diplomacy":
			_modal_title.text = "Archipelago Diplomacy"
			_populate_diplomacy_modal()
		"techs":
			_modal_title.text = "Royal Academy & Technologies"
			_populate_techs_modal()
		"trade":
			_modal_title.text = "Coastal Contor Trade Ledger"
			_populate_trade_modal()
		"packs":
			_modal_title.text = "Content Packs & Mixamo Rigs"
			_populate_packs_modal()
		"saves":
			_modal_title.text = "Archipelago Ledgers (Saves & Autosaves)"
			_populate_saves_modal()
		"audio":
			_modal_title.text = "Harbour Soundscape & Old Forge Radio"
			_populate_audio_modal()
		"updates":
			_modal_title.text = "Updates & What's New"
			_populate_updates_modal()
		"menu":
			_modal_title.text = "Archipelago — Charter & Display"
			_populate_menu_modal()


func _refresh_active_modal() -> void:
	if _modal_panel.visible and not _active_modal.is_empty():
		open_modal(_active_modal)


# --- DIPLOMACY MODAL ---

func _populate_diplomacy_modal() -> void:
	if _sim.cultures.is_empty():
		var l := Label.new()
		l.text = "No rival island cultures on this sea chart."
		_modal_body.add_child(l)
		return

	for c in _sim.cultures:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_stylebox(Palette.UI_OAK_PANEL, Palette.UI_BRASS, 1, 4, 8))
		_modal_body.add_child(card)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 5)
		card.add_child(vb)

		var cid: int = int(c["id"])
		if not bool(c["discovered"]):
			var ul := Label.new()
			ul.text = "Uncharted Island Culture — Sail a Ship or Aircraft to outer islands to establish contact."
			ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ul.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
			vb.add_child(ul)
			continue

		var top_r := HBoxContainer.new()
		vb.add_child(top_r)
		var swatch := ColorRect.new()
		swatch.color = c["color"]
		swatch.custom_minimum_size = Vector2(14, 14)
		top_r.add_child(swatch)
		var nm := Label.new()
		nm.text = "%s — %s" % [str(c["name"]), str(c["leader_name"])]
		nm.add_theme_font_override("font", _font_sans_bold)
		nm.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_r.add_child(nm)
		var jmp := Button.new()
		jmp.text = "Chart"
		var ht: Vector2i = c["hub_tile"]
		jmp.pressed.connect(func() -> void:
			focus_world_requested.emit(Vector2(float(ht.x), float(ht.y)))
			close_modal()
		)
		top_r.add_child(jmp)

		if bool(c["defeated"]):
			var df := Label.new()
			df.text = "Annexed into your Archipelago."
			df.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
			vb.add_child(df)
			continue

		var rel := int(c["relation"])
		var att := int(c["attitude"])
		var info := Label.new()
		info.text = "“%s” · Pop %d (%s) · Relation: %s · Attitude: %d/100 (%s)" % [
			str(c["motto"]), int(c["population"]), _sim.registry.get_tier_display_name(str(c["tier_id"])),
			DiplomacyData.relation_label(rel), att, DiplomacyData.attitude_label(att)
		]
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_theme_font_size_override("font_size", 12)
		vb.add_child(info)

		# Surrender Resolution!
		if bool(c["capitulated"]):
			var surr := Label.new()
			surr.text = "Their Coastal Contor has fallen! Choose your terms:"
			surr.add_theme_color_override("font_color", Palette.UI_GOOD)
			vb.add_child(surr)
			var srow := HBoxContainer.new()
			vb.add_child(srow)
			var vb_btn := Button.new()
			vb_btn.text = "Demand Tribute (Vassal)"
			vb_btn.pressed.connect(func() -> void:
				_sim.diplomacy_resolve_capitulation(cid, false)
				_refresh_active_modal()
			)
			srow.add_child(vb_btn)
			var ab_btn := Button.new()
			ab_btn.text = "Annex Island & Treasury"
			ab_btn.add_theme_color_override("font_color", Palette.UI_WARN)
			ab_btn.pressed.connect(func() -> void:
				_sim.diplomacy_resolve_capitulation(cid, true)
				_refresh_active_modal()
			)
			srow.add_child(ab_btn)
			continue

		var act := HFlowContainer.new()
		vb.add_child(act)

		var gift_b := Button.new()
		gift_b.text = "Gift 100g"
		gift_b.pressed.connect(func() -> void:
			var r := _sim.diplomacy_offer_gift(cid, 100)
			if r != "ok": show_toast(r, "warning")
			_refresh_active_modal()
		)
		act.add_child(gift_b)

		if rel == DiplomacyData.Relation.NEUTRAL:
			var tp := Button.new()
			tp.text = "Trade Pact (50+)"
			tp.pressed.connect(func() -> void:
				var r := _sim.diplomacy_set_relation(cid, DiplomacyData.Relation.TRADE_PACT)
				if r != "ok": show_toast(r, "warning")
				_refresh_active_modal()
			)
			act.add_child(tp)
		if rel == DiplomacyData.Relation.TRADE_PACT:
			var al := Button.new()
			al.text = "Alliance (75+)"
			al.pressed.connect(func() -> void:
				var r := _sim.diplomacy_set_relation(cid, DiplomacyData.Relation.ALLIANCE)
				if r != "ok": show_toast(r, "warning")
				_refresh_active_modal()
			)
			act.add_child(al)
		if rel == DiplomacyData.Relation.WAR:
			var rep := mini(3000, 120 + int(c["war_damage_taken"]) / 8)
			var pc := Button.new()
			pc.text = "Offer Peace (%dg)" % rep
			pc.pressed.connect(func() -> void:
				var r := _sim.diplomacy_set_relation(cid, DiplomacyData.Relation.NEUTRAL)
				if r != "ok": show_toast(r, "warning")
				_refresh_active_modal()
			)
			act.add_child(pc)
		else:
			var wb := Button.new()
			wb.text = "Declare War"
			wb.add_theme_color_override("font_color", Palette.UI_BAD)
			wb.pressed.connect(func() -> void:
				var r := _sim.diplomacy_set_relation(cid, DiplomacyData.Relation.WAR)
				if r != "ok": show_toast(r, "warning")
				_refresh_active_modal()
			)
			act.add_child(wb)

		if DiplomacyData.can_trade(rel):
			var exp_name := _sim.registry.get_resource_name(str(c["specialty_export"]))
			var imp_name := _sim.registry.get_resource_name(str(c["desired_import"]))
			var trow := HBoxContainer.new()
			vb.add_child(trow)
			var buy_b := Button.new()
			buy_b.text = "Import 5 %s" % exp_name
			buy_b.pressed.connect(func() -> void:
				var r := _sim.diplomacy_trade(cid, true, 5)
				if r != "ok": show_toast(r, "warning")
				_refresh_active_modal()
			)
			trow.add_child(buy_b)
			var sell_b := Button.new()
			sell_b.text = "Export 5 %s" % imp_name
			sell_b.pressed.connect(func() -> void:
				var r := _sim.diplomacy_trade(cid, false, 5)
				if r != "ok": show_toast(r, "warning")
				_refresh_active_modal()
			)
			trow.add_child(sell_b)


# --- TECHS MODAL ---

func _populate_techs_modal() -> void:
	var bonus := _sim.get_research_speed_bonus()
	var hdr := Label.new()
	hdr.text = "Research Speed: %d%% (Royal Academy bonus: +%d%%)" % [int(round((1.0 + bonus) * 100.0)), int(round(bonus * 100.0))]
	hdr.add_theme_color_override("font_color", Palette.UI_INFO)
	_modal_body.add_child(hdr)

	if not _sim.active_research.is_empty():
		var tid := str(_sim.active_research["tech_id"])
		var tname := str(_sim.registry.techs.get(tid, {}).get("name", tid))
		var al := Label.new()
		al.text = "Currently Researching: %s (%.0f%%)" % [tname, (float(_sim.active_research["progress"]) / maxf(0.1, float(_sim.active_research["total"]))) * 100.0]
		al.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		_modal_body.add_child(al)
		var pb := ProgressBar.new()
		pb.min_value = 0.0; pb.max_value = float(_sim.active_research["total"]); pb.value = float(_sim.active_research["progress"])
		_modal_body.add_child(pb)

	for tcid in _sim.registry.tech_order:
		var tc: Dictionary = _sim.registry.techs[tcid]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_stylebox(Palette.UI_OAK_PANEL, Color("#6D5631"), 1, 4, 8))
		_modal_body.add_child(card)
		var vb := VBoxContainer.new()
		card.add_child(vb)

		var done := _sim.researched_techs.has(tcid)
		var in_prog := str(_sim.active_research.get("tech_id", "")) == tcid
		var row := HBoxContainer.new()
		vb.add_child(row)
		var nm := Label.new()
		nm.text = str(tc.get("name", tcid)) + (" [Researched]" if done else "")
		nm.add_theme_font_override("font", _font_sans_bold)
		nm.add_theme_color_override("font_color", Palette.UI_GOOD if done else Palette.UI_BRASS_BRIGHT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)

		if not done and not in_prog:
			var rb := Button.new()
			rb.text = "Research"
			rb.disabled = not _sim.active_research.is_empty()
			var tech_key: String = tcid
			rb.pressed.connect(func() -> void:
				var res := _sim.start_research(tech_key)
				if res != "ok": show_toast(res, "warning")
				else: _sound.play_chime()
				_refresh_active_modal()
			)
			row.add_child(rb)

		var dl := Label.new()
		var req_b := str(tc.get("required_building", ""))
		var req_name := str(_sim.registry.buildings.get(req_b, {}).get("name", req_b))
		var cost_s := "%dg" % int(tc.get("gold_cost", 100))
		for rk in (tc.get("resource_cost", {}) as Dictionary).keys():
			cost_s += " · %d %s" % [int(tc["resource_cost"][rk]), _sim.registry.get_resource_name(rk)]
		dl.text = "%s\nRequires: %s · Cost: %s (%.0fs)" % [str(tc.get("description", "")), req_name, cost_s, float(tc.get("research_seconds", 14.0))]
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.add_theme_font_size_override("font_size", 11)
		dl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
		vb.add_child(dl)


# --- TRADE MODAL ---

func _populate_trade_modal() -> void:
	var note := Label.new()
	note.text = "Direct harbor exchange at your Coastal Contor (or assign Trade Cogs to rival routes in the unit inspector)."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_modal_body.add_child(note)

	for rid in _sim.registry.resource_order:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_modal_body.add_child(row)
		var ic := TextureRect.new()
		ic.texture = _icons.get_good_icon(rid)
		ic.custom_minimum_size = Vector2(20, 20)
		ic.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		row.add_child(ic)
		var nm := Label.new()
		nm.text = "%s (Have %d)" % [_sim.registry.get_resource_name(rid), int(_sim.stockpile.get(rid, 0))]
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)

		var bp := _sim.registry.resource_buy_price(rid) * 5
		var sp := _sim.registry.resource_sell_price(rid) * 5
		var r_key: String = rid
		var buy_b := Button.new()
		buy_b.text = "Buy 5 (-%dg)" % bp
		buy_b.pressed.connect(func() -> void:
			var r := _sim.trade_resource(r_key, 5)
			if r != "ok": show_toast(r, "warning")
			_refresh_active_modal()
		)
		row.add_child(buy_b)
		var sell_b := Button.new()
		sell_b.text = "Sell 5 (+%dg)" % sp
		sell_b.pressed.connect(func() -> void:
			var r := _sim.trade_resource(r_key, -5)
			if r != "ok": show_toast(r, "warning")
			_refresh_active_modal()
		)
		row.add_child(sell_b)


# --- PACKS MODAL ---

func _populate_packs_modal() -> void:
	var note := Label.new()
	note.text = "Packs Folder: %s\nToggle optional expansion packs below (applied on New Archipelago or reload)." % _sim.registry.active_packs_root
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_modal_body.add_child(note)

	for p in _sim.registry.packs:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_stylebox(Palette.UI_OAK_PANEL, Color("#6D5631"), 1, 4, 8))
		_modal_body.add_child(card)
		var vb := VBoxContainer.new()
		card.add_child(vb)

		var pid := str(p["id"])
		var is_core := bool(p.get("is_core", false))
		var enabled := bool(p.get("enabled", true))
		var cb := CheckButton.new()
		cb.text = "%s (v%s)%s" % [str(p.get("name", pid)), str(p.get("version", "0.1")), " — Core" if is_core else ""]
		cb.button_pressed = enabled
		cb.disabled = is_core
		cb.toggled.connect(func(on: bool) -> void:
			if on:
				_settings.disabled_packs.erase(pid)
			elif not _settings.disabled_packs.has(pid):
				_settings.disabled_packs.append(pid)
			_settings.save_settings()
			packs_changed.emit(_settings.disabled_packs.duplicate())
			show_toast("Pack settings saved — start a New Archipelago to apply.", "info")
		)
		vb.add_child(cb)

		var cts: Dictionary = p.get("counts", {})
		var cl := Label.new()
		cl.text = "%d buildings · %d resources · %d professions · %d tiers · %d techs" % [
			int(cts.get("buildings", 0)), int(cts.get("resources", 0)),
			int(cts.get("professions", 0)), int(cts.get("tiers", 0)), int(cts.get("techs", 0))
		]
		cl.add_theme_font_size_override("font_size", 11)
		cl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
		vb.add_child(cl)

	if _char_builder != null:
		var sep := HSeparator.new()
		_modal_body.add_child(sep)
		var mx := Label.new()
		mx.text = "Character Rigs: " + _char_builder.get_mixamo_override_summary()
		mx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mx.add_theme_font_size_override("font_size", 11)
		mx.add_theme_color_override("font_color", Palette.UI_INFO)
		_modal_body.add_child(mx)


# --- SAVES MODAL (WITH ROTATING AUTOSAVES & KEEP AS...) ---

func _populate_saves_modal() -> void:
	var row := HBoxContainer.new()
	_modal_body.add_child(row)
	var inp := LineEdit.new()
	inp.placeholder_text = "Alderhaven Harbor"
	inp.text = "Alderhaven_Harbor"
	inp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(inp)
	var sb := Button.new()
	sb.text = "Save"
	sb.pressed.connect(func() -> void:
		_sound.play_chime()
		save_requested.emit(inp.text)
		_refresh_active_modal()
	)
	row.add_child(sb)

	var saves := SaveManager.list_saves()
	if saves.is_empty():
		var empty_l := Label.new()
		empty_l.text = "No saved ledgers yet. Rotating autosaves run every 2 minutes."
		empty_l.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
		_modal_body.add_child(empty_l)
	for s in saves:
		var sr := HBoxContainer.new()
		_modal_body.add_child(sr)
		var is_auto := bool(s.get("is_autosave", false))
		var lbl := Label.new()
		lbl.text = "%s%s · Pop %d · %dg" % ["[Auto] " if is_auto else "", str(s["name"]), int(s["population"]), int(s["gold"])]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if is_auto:
			lbl.add_theme_color_override("font_color", Palette.UI_INFO)
		sr.add_child(lbl)
		var slot_f: String = str(s["file"])
		var lb := Button.new()
		lb.text = "Load"
		lb.pressed.connect(func() -> void:
			_sound.play_chime()
			load_requested.emit(slot_f)
			close_modal()
		)
		sr.add_child(lb)
		if is_auto:
			var kp := Button.new()
			kp.text = "Keep As..."
			kp.pressed.connect(func() -> void:
				var target_n := inp.text.strip_edges()
				if target_n.is_empty():
					target_n = "Kept_" + slot_f
				if SaveManager.promote_or_rename_save(slot_f, target_n, true):
					show_toast("Promoted autosave to '%s'." % target_n, "good")
					_refresh_active_modal()
			)
			sr.add_child(kp)
		var db := Button.new()
		db.text = "×"
		db.pressed.connect(func() -> void:
			delete_save_requested.emit(slot_f)
			_refresh_active_modal()
		)
		sr.add_child(db)


# --- AUDIO & OLD FORGE RADIO MODAL ---

func _on_sound_status_changed() -> void:
	if _active_modal != "audio" or not _modal_panel.visible:
		return
	if _audio_now_playing_lbl != null and is_instance_valid(_audio_now_playing_lbl):
		_audio_now_playing_lbl.text = "♪ Now Playing: %s" % _sound.get_track_label()
	if _audio_status_lbl != null and is_instance_valid(_audio_status_lbl):
		var st := _sound.get_radio_status()
		_audio_status_lbl.text = "Status: %s" % st
		if st.begins_with("Live"):
			_audio_status_lbl.add_theme_color_override("font_color", Palette.UI_GOOD)
		elif st.contains("451") or st.contains("failed") or st.contains("error") or st.contains("Invalid"):
			_audio_status_lbl.add_theme_color_override("font_color", Palette.UI_WARN)
		else:
			_audio_status_lbl.add_theme_color_override("font_color", Palette.UI_INFO)


func _populate_audio_modal() -> void:
	_audio_now_playing_lbl = null
	_audio_status_lbl = null

	# Live Now Playing readout
	var np_card := PanelContainer.new()
	np_card.add_theme_stylebox_override("panel", _make_stylebox(Palette.UI_OAK_CARD, Palette.UI_BRASS, 1, 4, 7))
	_modal_body.add_child(np_card)
	var trk := Label.new()
	trk.text = "♪ Now Playing: %s" % _sound.get_track_label()
	trk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	trk.add_theme_font_override("font", _font_sans_bold)
	trk.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	np_card.add_child(trk)
	_audio_now_playing_lbl = trk

	# Music & Radio Source Selector
	var src_hdr := Label.new()
	src_hdr.text = "Music & Radio Source"
	src_hdr.add_theme_font_override("font", _font_sans_bold)
	src_hdr.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_body.add_child(src_hdr)

	var cur_src := _sound.get_music_source()
	for src_id in [
		SoundManager.SRC_BUILTIN,
		SoundManager.SRC_OLD_FORGE_GLOBAL,
		SoundManager.SRC_OLD_FORGE_UK,
		SoundManager.SRC_CUSTOM_FOLDER,
		SoundManager.SRC_CUSTOM_URL,
	]:
		var sb := Button.new()
		var is_sel: bool = (cur_src == src_id)
		sb.text = ("● " if is_sel else "○ ") + _sound.get_source_label(src_id)
		sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if is_sel:
			sb.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		var sid: String = src_id
		sb.pressed.connect(func() -> void:
			_sound.play_click()
			_settings.music_source = sid
			_settings.music_enabled = true
			_sound.set_channel_toggles(true, _sound.ambience_enabled, _sound.sfx_enabled)
			_sound.set_music_source(sid)
			_settings.save_settings()
			_refresh_active_modal()
		)
		_modal_body.add_child(sb)

	# Source-specific controls
	match cur_src:
		SoundManager.SRC_OLD_FORGE_GLOBAL, SoundManager.SRC_OLD_FORGE_UK:
			var st_row := HBoxContainer.new()
			_modal_body.add_child(st_row)
			var st_lbl := Label.new()
			st_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			st_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			st_row.add_child(st_lbl)
			_audio_status_lbl = st_lbl

			var rec_b := Button.new()
			rec_b.text = "Reconnect"
			rec_b.pressed.connect(func() -> void:
				_sound.play_click()
				_sound.reconnect_radio()
				_on_sound_status_changed()
			)
			st_row.add_child(rec_b)

			var info_l := Label.new()
			info_l.text = "Streaming live from radio.oldforge.tech (public-domain classical, opera, 78s & UK classics)."
			info_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info_l.add_theme_font_size_override("font_size", 11)
			info_l.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
			_modal_body.add_child(info_l)

		SoundManager.SRC_CUSTOM_FOLDER:
			var fl_lbl := Label.new()
			fl_lbl.text = "Music Directory (.ogg, .mp3, .wav — supports ~):"
			fl_lbl.add_theme_font_size_override("font_size", 12)
			_modal_body.add_child(fl_lbl)

			var frow := HBoxContainer.new()
			_modal_body.add_child(frow)
			var finp := LineEdit.new()
			finp.placeholder_text = "~/Music/Medieval"
			finp.text = _settings.custom_music_dir
			finp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			frow.add_child(finp)
			var fload := Button.new()
			fload.text = "Load Folder"
			fload.pressed.connect(func() -> void:
				_sound.play_click()
				_settings.custom_music_dir = finp.text.strip_edges()
				_settings.save_settings()
				var res := _sound.reload_custom_folder(_settings.custom_music_dir)
				show_toast(str(res["message"]), "good" if bool(res["ok"]) else "warning")
				_refresh_active_modal()
			)
			frow.add_child(fload)

			var nav_row := HBoxContainer.new()
			_modal_body.add_child(nav_row)
			var prev_b := Button.new()
			prev_b.text = "◀ Prev Track"
			prev_b.pressed.connect(func() -> void:
				_sound.play_prev_track()
				_on_sound_status_changed()
			)
			nav_row.add_child(prev_b)
			var next_b := Button.new()
			next_b.text = "Next Track ▶"
			next_b.pressed.connect(func() -> void:
				_sound.play_next_track(true)
				_on_sound_status_changed()
			)
			nav_row.add_child(next_b)
			var cnt_l := Label.new()
			cnt_l.text = "%d track(s) loaded" % _sound.custom_track_count()
			cnt_l.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
			nav_row.add_child(cnt_l)

		SoundManager.SRC_CUSTOM_URL:
			var ul_lbl := Label.new()
			ul_lbl.text = "Direct HTTP/HTTPS MP3 Stream URL:"
			ul_lbl.add_theme_font_size_override("font_size", 12)
			_modal_body.add_child(ul_lbl)

			var urow := HBoxContainer.new()
			_modal_body.add_child(urow)
			var uinp := LineEdit.new()
			uinp.placeholder_text = SoundManager.OLD_FORGE_GLOBAL_STREAM
			uinp.text = _settings.custom_radio_url
			uinp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			urow.add_child(uinp)
			var uconn := Button.new()
			uconn.text = "Connect"
			uconn.pressed.connect(func() -> void:
				_sound.play_click()
				_settings.custom_radio_url = uinp.text.strip_edges()
				_settings.music_enabled = true
				_settings.save_settings()
				_sound.custom_radio_url = _settings.custom_radio_url
				_sound.set_channel_toggles(true, _sound.ambience_enabled, _sound.sfx_enabled)
				_sound.reconnect_radio()
				_on_sound_status_changed()
			)
			urow.add_child(uconn)

			var st_lbl := Label.new()
			st_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_modal_body.add_child(st_lbl)
			_audio_status_lbl = st_lbl

		_:
			var nav_row := HBoxContainer.new()
			_modal_body.add_child(nav_row)
			var prev_b := Button.new()
			prev_b.text = "◀ Prev Track"
			prev_b.pressed.connect(func() -> void:
				_sound.play_prev_track()
				_on_sound_status_changed()
			)
			nav_row.add_child(prev_b)
			var next_b := Button.new()
			next_b.text = "Next Track ▶"
			next_b.pressed.connect(func() -> void:
				_sound.play_next_track(true)
				_on_sound_status_changed()
			)
			nav_row.add_child(next_b)

			var rflow := HFlowContainer.new()
			_modal_body.add_child(rflow)
			var tracks := _sound.get_radio_track_names()
			for idx in range(tracks.size()):
				var tb := Button.new()
				tb.text = tracks[idx]
				var ti := idx
				tb.pressed.connect(func() -> void:
					_sound.play_radio_track(ti)
					_on_sound_status_changed()
				)
				rflow.add_child(tb)

	_modal_body.add_child(HSeparator.new())

	# Independent Soundscape Channels
	var ch_hdr := Label.new()
	ch_hdr.text = "Independent Soundscape Channels"
	ch_hdr.add_theme_font_override("font", _font_sans_bold)
	ch_hdr.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_body.add_child(ch_hdr)

	var mute_cb := CheckButton.new()
	mute_cb.text = "Mute All Audio"
	mute_cb.button_pressed = _sound.muted
	mute_cb.toggled.connect(func(on: bool) -> void:
		_sound.set_volumes(_sound.music_volume, _sound.ambience_volume, _sound.sfx_volume, on)
		_settings.muted = on
		_settings.save_settings()
		_on_sound_status_changed()
	)
	_modal_body.add_child(mute_cb)

	for s_cfg in [
		["Music & Radio", _sound.music_enabled, _sound.music_volume, "music"],
		["Coastal Ocean Waves", _sound.ambience_enabled, _sound.ambience_volume, "ambience"],
		["Timber & Brass SFX", _sound.sfx_enabled, _sound.sfx_volume, "sfx"],
	]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_modal_body.add_child(row)

		var cb := CheckBox.new()
		cb.text = str(s_cfg[0])
		cb.button_pressed = bool(s_cfg[1])
		cb.custom_minimum_size = Vector2(180, 0)
		row.add_child(cb)

		var sl := HSlider.new()
		sl.min_value = 0.0; sl.max_value = 1.0; sl.step = 0.02
		sl.value = float(s_cfg[2])
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.editable = bool(s_cfg[1])
		row.add_child(sl)

		var pct_l := Label.new()
		pct_l.text = "%d%%" % int(round(float(s_cfg[2]) * 100.0))
		pct_l.custom_minimum_size = Vector2(40, 0)
		pct_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct_l.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
		row.add_child(pct_l)

		var kind: String = str(s_cfg[3])
		cb.toggled.connect(func(on: bool) -> void:
			sl.editable = on
			if kind == "music":
				_settings.music_enabled = on
			elif kind == "ambience":
				_settings.ambience_enabled = on
			else:
				_settings.sfx_enabled = on
			_sound.set_channel_toggles(_settings.music_enabled, _settings.ambience_enabled, _settings.sfx_enabled)
			_settings.save_settings()
			_on_sound_status_changed()
		)
		sl.value_changed.connect(func(v: float) -> void:
			pct_l.text = "%d%%" % int(round(v * 100.0))
			if kind == "music":
				_sound.set_volumes(v, _sound.ambience_volume, _sound.sfx_volume, _sound.muted)
				_settings.music_volume = v
			elif kind == "ambience":
				_sound.set_volumes(_sound.music_volume, v, _sound.sfx_volume, _sound.muted)
				_settings.ambience_volume = v
			else:
				_sound.set_volumes(_sound.music_volume, _sound.ambience_volume, v, _sound.muted)
				_settings.sfx_volume = v
			_settings.save_settings()
		)

	_on_sound_status_changed()


# --- UPDATES & WHAT'S NEW MODAL ---

func _populate_updates_modal() -> void:
	var info := _updater.get_info() if _updater != null else {}
	var status := str(info.get("status", "idle"))
	var st_lbl := Label.new()
	match status:
		"checking":
			st_lbl.text = "Checking GitHub (%s)..." % SettingsManager.GITHUB_REPO
			st_lbl.add_theme_color_override("font_color", Palette.UI_INFO)
		"update_available":
			st_lbl.text = "Update Available: %s (Current: %s)" % [str(info["latest_version"]), str(info["current_version"])]
			st_lbl.add_theme_color_override("font_color", Palette.UI_GOOD)
		"up_to_date":
			st_lbl.text = "Up to date (%s)" % str(info["current_version"])
			st_lbl.add_theme_color_override("font_color", Palette.UI_GOOD)
		"error":
			st_lbl.text = "Current: %s · %s" % [SettingsManager.APP_VERSION, str(info.get("last_error", ""))]
			st_lbl.add_theme_color_override("font_color", Palette.UI_WARN)
		_:
			st_lbl.text = "Installed Version: %s" % SettingsManager.APP_VERSION
	_modal_body.add_child(st_lbl)

	var brow := HBoxContainer.new()
	_modal_body.add_child(brow)
	var chk := Button.new()
	chk.text = "Check GitHub Now"
	chk.pressed.connect(func() -> void:
		if _updater != null:
			_updater.check_for_updates()
			_refresh_active_modal()
	)
	brow.add_child(chk)
	var open_b := Button.new()
	open_b.text = "Open Releases Page"
	open_b.pressed.connect(func() -> void:
		OS.shell_open(str(info.get("release_url", ReleaseUpdater.RELEASES_PAGE)))
	)
	brow.add_child(open_b)

	var auto_cb := CheckButton.new()
	auto_cb.text = "Check GitHub for updates on startup"
	auto_cb.button_pressed = _settings.check_updates_on_startup
	auto_cb.toggled.connect(func(on: bool) -> void:
		_settings.check_updates_on_startup = on
		_settings.save_settings()
	)
	_modal_body.add_child(auto_cb)

	var sep := HSeparator.new()
	_modal_body.add_child(sep)
	var wn := Label.new()
	wn.text = "What's New"
	wn.add_theme_font_override("font", _font_sans_bold)
	wn.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_body.add_child(wn)

	var notes := Label.new()
	var remote_notes := str(info.get("release_notes", ""))
	notes.text = remote_notes if not remote_notes.is_empty() else (_updater.get_local_changelog() if _updater != null else "")
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes.add_theme_font_size_override("font_size", 12)
	notes.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_modal_body.add_child(notes)


func _on_update_check_finished(info: Dictionary) -> void:
	if str(info.get("status", "")) == "update_available":
		show_toast("New Archipelago release %s available! Open Updates." % str(info["latest_version"]), "good")
	if _active_modal == "updates" and _modal_panel.visible:
		_refresh_active_modal()


# --- GAME MENU MODAL (SKIRMISH, GRAPHICS, UI SCALE, 5 MAP SIZES) ---

func _populate_menu_modal() -> void:
	# 1. Mode: Peaceful vs Skirmish
	var mh := Label.new()
	mh.text = "Gameplay Mode"
	mh.add_theme_font_override("font", _font_sans_bold)
	mh.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_body.add_child(mh)

	var sk_row := HBoxContainer.new()
	_modal_body.add_child(sk_row)
	var p_cb := CheckButton.new()
	p_cb.text = "Peaceful Mode (Uncheck for Skirmish Raiders)"
	p_cb.button_pressed = _sim.peaceful_mode
	p_cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_cb.toggled.connect(func(on: bool) -> void:
		_sim.peaceful_mode = on
		show_toast("Peaceful Mode enabled." if on else "Skirmish Mode active — Corsair Raiders will probe your shores!", "warning" if not on else "info")
	)
	sk_row.add_child(p_cb)

	var raid_b := Button.new()
	raid_b.text = "Spawn Raider Wave"
	raid_b.pressed.connect(func() -> void:
		_sim.peaceful_mode = false
		_sim.spawn_raider_skirmish()
		close_modal()
	)
	_modal_body.add_child(raid_b)

	_modal_body.add_child(HSeparator.new())

	# 2. Graphics Quality & UI Scale
	var gh := Label.new()
	gh.text = "Display, Graphics & UI Scale (Ctrl +/-/0)"
	gh.add_theme_font_override("font", _font_sans_bold)
	gh.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_body.add_child(gh)

	var grow := HBoxContainer.new()
	_modal_body.add_child(grow)
	var glbl := Label.new()
	glbl.text = "Graphics:"
	grow.add_child(glbl)
	for gp in ["low", "medium", "high"]:
		var gb := Button.new()
		gb.text = gp.capitalize()
		if _settings.graphics_preset == gp:
			gb.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		var g_key: String = gp
		gb.pressed.connect(func() -> void:
			_sound.play_click()
			graphics_preset_changed.emit(g_key)
			_refresh_active_modal()
		)
		grow.add_child(gb)

	var urow := HBoxContainer.new()
	_modal_body.add_child(urow)
	var ulbl := Label.new()
	ulbl.text = "UI Scale:"
	urow.add_child(ulbl)
	for sc_cfg in [["Auto", 0.0], ["100%", 1.0], ["125%", 1.25], ["150%", 1.5], ["175%", 1.75], ["200%", 2.0]]:
		var ub := Button.new()
		ub.text = sc_cfg[0]
		var sv: float = sc_cfg[1]
		if absf(_settings.ui_scale - sv) < 0.02:
			ub.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		ub.pressed.connect(func() -> void:
			_sound.play_click()
			ui_scale_changed.emit(sv)
			_refresh_active_modal()
		)
		urow.add_child(ub)

	var fov_cb := CheckButton.new()
	fov_cb.text = "28° Model-Village Camera (Design Bible D3)"
	fov_cb.button_pressed = _settings.fov_model_village
	fov_cb.toggled.connect(func(on: bool) -> void: camera_option_changed.emit("fov", on))
	_modal_body.add_child(fov_cb)

	var dof_cb := CheckButton.new()
	dof_cb.text = "Close-Zoom Depth of Field"
	dof_cb.button_pressed = _settings.dof_enabled
	dof_cb.toggled.connect(func(on: bool) -> void: camera_option_changed.emit("dof", on))
	_modal_body.add_child(dof_cb)

	_modal_body.add_child(HSeparator.new())

	# 3. New Archipelago across all 5 map sizes
	var nh := Label.new()
	nh.text = "Start a New Archipelago"
	nh.add_theme_font_override("font", _font_sans_bold)
	nh.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	_modal_body.add_child(nh)

	var seed_inp := SpinBox.new()
	seed_inp.min_value = 1; seed_inp.max_value = 999999; seed_inp.value = _sim.map.map_seed + 1
	seed_inp.prefix = "Seed: "
	_modal_body.add_child(seed_inp)

	var preset_opt := OptionButton.new()
	for p in [
		WorldMap.MapPreset.STANDARD, WorldMap.MapPreset.LARGE, WorldMap.MapPreset.HUGE,
		WorldMap.MapPreset.GRAND, WorldMap.MapPreset.CONTINENTAL,
	]:
		preset_opt.add_item(WorldMap.PRESET_LABELS[p], p)
	preset_opt.select(preset_opt.get_item_index(_sim.map.preset))
	_modal_body.add_child(preset_opt)

	var demo_b := Button.new()
	demo_b.text = "Launch Living Harbor Town (Diorama)"
	demo_b.pressed.connect(func() -> void:
		_sound.play_chime()
		new_world_requested.emit(int(seed_inp.value), preset_opt.get_selected_id(), true)
		close_modal()
	)
	_modal_body.add_child(demo_b)

	var fresh_b := Button.new()
	fresh_b.text = "Launch Fresh Founding Expedition"
	fresh_b.pressed.connect(func() -> void:
		_sound.play_chime()
		new_world_requested.emit(int(seed_inp.value), preset_opt.get_selected_id(), false)
		close_modal()
	)
	_modal_body.add_child(fresh_b)


# ---------------------------------------------------------------------------
# LIVE REFRESH
# ---------------------------------------------------------------------------

func refresh_top_bar() -> void:
	var sign_s := "+" if _sim.net_gold_per_min >= 0.0 else ""
	_gold_lbl.text = "%d (%s%.0f/m)" % [int(_sim.gold), sign_s, _sim.net_gold_per_min]
	_pop_lbl.text = "Pop %d" % _sim.population
	_wind_lbl.text = "Wind %.0fkt" % _sim.wind_knots

	for rid in _res_labels.keys():
		var pair: Dictionary = _res_labels[rid]
		(pair["val"] as Label).text = str(int(_sim.stockpile.get(rid, 0)))
		var tr := _sim.get_trend(rid)
		var tl: Label = pair["trend"]
		if tr > 0:
			tl.text = "▲"
			tl.add_theme_color_override("font_color", Palette.UI_GOOD)
		elif tr < 0:
			tl.text = "▼"
			tl.add_theme_color_override("font_color", Palette.UI_BAD)
		else:
			tl.text = "•"
			tl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)

	if _diplo_btn != null:
		var disc := 0
		var surr := false
		for c in _sim.cultures:
			if bool(c["discovered"]) and not bool(c["defeated"]):
				disc += 1
			if bool(c["capitulated"]):
				surr = true
		if surr:
			_diplo_btn.text = "Diplomacy [!]"
			_diplo_btn.add_theme_color_override("font_color", Palette.UI_GOOD)
		elif disc > 0:
			_diplo_btn.text = "Diplomacy (%d)" % disc
			_diplo_btn.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
		else:
			_diplo_btn.text = "Diplomacy"
			_diplo_btn.add_theme_color_override("font_color", Palette.UI_PARCHMENT)

	if _tech_btn != null:
		if not _sim.active_research.is_empty():
			var pct := int((float(_sim.active_research["progress"]) / maxf(0.1, float(_sim.active_research["total"]))) * 100.0)
			_tech_btn.text = "Techs (%d%%)" % pct
			_tech_btn.add_theme_color_override("font_color", Palette.UI_INFO)
		else:
			_tech_btn.text = "Techs"
			_tech_btn.add_theme_color_override("font_color", Palette.UI_PARCHMENT)


func tick(dt: float, cam_world: Vector2) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= dt
		if _toast_timer <= 0.0:
			_toast_panel.visible = false

	_ui_refresh_accum += dt
	if _ui_refresh_accum >= 0.5:
		_ui_refresh_accum = 0.0
		refresh_top_bar()
		rebuild_minimap(cam_world)
		if _inspector_panel.visible:
			_refresh_inspector()


func is_pointer_over_ui(mouse_pos: Vector2) -> bool:
	for panel in [_top_bar, _minimap_panel, _palette_panel, _formation_panel, _inspector_panel, _modal_panel]:
		if panel != null and panel.visible and panel.get_global_rect().has_point(mouse_pos):
			return true
	return false


func has_text_focus() -> bool:
	var vp := _root.get_viewport()
	if vp == null:
		return false
	var f := vp.gui_get_focus_owner()
	return f != null and f.is_visible_in_tree() and (f is LineEdit or f is SpinBox)
