class_name HudController
extends CanvasLayer
## Dark Oak, Parchment & Brass UI (Design Bible Section 15).
## - Docked top ledger bar with goods emblems & rising/steady/falling trends
## - Docked bottom-left interactive Minimap
## - Docked bottom-right Build Palette with 3D-rendered model thumbnails
## - Single docked left Inspector (houses, workshops, ships, NPC profiles)
## - Clean popovers for Saves, Audio, and Settings/Menu.

signal build_selected(def_id: String)
signal demolish_toggled(active: bool)
signal speed_changed(speed: float, paused: bool)
signal day_key_selected(day_key: int, auto_cycle: bool)
signal minimap_clicked(world_xz: Vector2)
signal building_action(action: String, bid: int, extra: Variant)
signal new_world_requested(seed_val: int, preset: int, living_demo: bool)
signal save_requested(slot_name: String)
signal load_requested(slot_name: String)
signal delete_save_requested(slot_name: String)
signal camera_option_changed(opt: String, val: Variant)

var _sim: SimEngine
var _icons: IconStudio
var _sound: SoundManager

var _font_serif: FontFile
var _font_sans: FontFile
var _font_sans_bold: FontFile
var _theme: Theme

# Root UI nodes
var _root: Control
var _top_bar: PanelContainer
var _gold_lbl: Label
var _pop_lbl: Label
var _wind_lbl: Label
var _res_labels: Dictionary = {}       # res_id -> { val: Label, trend: Label }
var _speed_btns: Dictionary = {}
var _day_btns: Dictionary = {}

var _palette_panel: PanelContainer
var _tab_btns: Dictionary = {}
var _cards_grid: GridContainer
var _card_icons: Dictionary = {}       # def_id -> TextureRect
var _card_btns: Dictionary = {}        # def_id -> Button
var _demolish_btn: Button
var _hover_hint_lbl: Label
var _active_tab: String = "infra"
var _active_build_id: String = ""
var _demolish_mode: bool = false

var _inspector_panel: PanelContainer
var _inspector_vbox: VBoxContainer
var _inspected_building_id: int = -1
var _inspected_unit_id: int = -1

var _minimap_panel: PanelContainer
var _minimap_tex_rect: TextureRect
var _minimap_img: Image
var _minimap_tex: ImageTexture

var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_timer: float = 0.0

var _modal_panel: PanelContainer
var _modal_title: Label
var _modal_body: VBoxContainer
var _active_modal: String = ""

var _ui_refresh_accum: float = 0.0


func setup(sim: SimEngine, icons: IconStudio, sound: SoundManager) -> void:
	_sim = sim
	_icons = icons
	_sound = sound
	_icons.building_icon_ready.connect(_on_building_icon_ready)

	_load_fonts_and_theme()

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme
	add_child(_root)

	_build_top_bar()
	_build_minimap()
	_build_palette()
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

	# Panel Style: Dark Oak with crisp brass hairline border
	var panel_sb := _make_stylebox(Palette.UI_OAK_DARK, Palette.UI_BRASS, 1, 5, 8)
	_theme.set_stylebox("panel", "PanelContainer", panel_sb)

	# Button Styles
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
	_top_bar.offset_bottom = 74
	_root.add_child(_top_bar)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_top_bar.add_child(vbox)

	# Row 1: Gold, Pop, Wind, Key Stockpiles with trend arrows, Speed
	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 10)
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

	# Key goods strip (Wood, Stone, Tools, Bricks, Fish, Cloth, Ale, Salt, Manuscripts)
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

	# Speed buttons
	for cfg in [["||", 0.0, true], ["1×", 1.0, false], ["2×", 2.0, false], ["4×", 4.0, false]]:
		var b := Button.new()
		b.text = cfg[0]
		b.custom_minimum_size = Vector2(34, 24)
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

	# Row 2: Utility Panels + Time-of-Day Light Key Switcher!
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	vbox.add_child(r2)

	var title_lbl := Label.new()
	title_lbl.text = "ARCHIPELAGO"
	if _font_serif != null:
		title_lbl.add_theme_font_override("font", _font_serif)
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT)
	r2.add_child(title_lbl)

	r2.add_child(_vsep())

	for m_cfg in [["Saves", "saves"], ["Audio", "audio"], ["Menu (Esc)", "menu"]]:
		var mb := Button.new()
		mb.text = m_cfg[0]
		mb.custom_minimum_size = Vector2(0, 24)
		var mid: String = m_cfg[1]
		mb.pressed.connect(func() -> void:
			_sound.play_click()
			toggle_modal(mid)
		)
		r2.add_child(mb)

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


func sync_day_key(dk: int) -> void:
	var nm: String = str(SimEngine.DAY_KEY_NAMES.get(dk, "Afternoon"))
	_highlight_day_btn(nm)


func _highlight_day_btn(active_label: String) -> void:
	for k in _day_btns.keys():
		var b: Button = _day_btns[k]
		b.add_theme_color_override("font_color", Palette.UI_BRASS_BRIGHT if k == active_label else Palette.UI_PARCHMENT)


# ---------------------------------------------------------------------------
# BOTTOM-LEFT MINIMAP
# ---------------------------------------------------------------------------

func _build_minimap() -> void:
	_minimap_panel = PanelContainer.new()
	_minimap_panel.anchor_left = 0.0
	_minimap_panel.anchor_right = 0.0
	_minimap_panel.anchor_top = 1.0
	_minimap_panel.anchor_bottom = 1.0
	_minimap_panel.offset_left = 10
	_minimap_panel.offset_right = 340
	_minimap_panel.offset_top = -152
	_minimap_panel.offset_bottom = -10
	_root.add_child(_minimap_panel)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	_minimap_panel.add_child(hb)

	_minimap_tex_rect = TextureRect.new()
	_minimap_tex_rect.custom_minimum_size = Vector2(146, 114)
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
	hint.text = "WASD / Mid-Drag: Pan\nQ/E: Rotate · R/F: Pitch\nWheel: Zoom · V: 28°/45°\nDrag roads · Right-click moves units"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(hint)


func _on_minimap_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var pos := (event as InputEventMouseButton).position
		var sz := _minimap_tex_rect.size
		if sz.x > 0 and sz.y > 0:
			var wx := clampf(pos.x / sz.x, 0.0, 1.0) * float(_sim.map.width)
			var wz := clampf(pos.y / sz.y, 0.0, 1.0) * float(_sim.map.height)
			minimap_clicked.emit(Vector2(wx, wz))


func rebuild_minimap(cam_world: Vector2 = Vector2(-1, -1)) -> void:
	var w := _sim.map.width
	var h := _sim.map.height
	if _minimap_img == null or _minimap_img.get_width() != w or _minimap_img.get_height() != h:
		_minimap_img = Image.create(w, h, false, Image.FORMAT_RGB8)
		_minimap_tex = ImageTexture.create_from_image(_minimap_img)
		_minimap_tex_rect.texture = _minimap_tex

	for y in range(h):
		for x in range(w):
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
			_minimap_img.set_pixel(x, y, c)

	# Ships on chart
	for u in _sim.units:
		if bool(u["is_ship"]):
			var sx := clampi(int(u["pos"].x), 0, w - 1)
			var sy := clampi(int(u["pos"].y), 0, h - 1)
			_minimap_img.set_pixel(sx, sy, Palette.UI_BRASS_BRIGHT)

	# Camera marker
	if cam_world.x >= 0:
		var cx := clampi(int(cam_world.x), 1, w - 2)
		var cy := clampi(int(cam_world.y), 1, h - 2)
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			_minimap_img.set_pixel(cx + d.x, cy + d.y, Palette.UI_PARCHMENT)

	_minimap_tex.update(_minimap_img)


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

	# Category tabs + Demolish toggle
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

	# Scrollable Build Cards Grid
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
	_inspector_panel.offset_right = 296
	_inspector_panel.offset_top = 84
	_inspector_panel.offset_bottom = 440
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
	_inspected_unit_id = -1
	_refresh_inspector()


func inspect_unit(uid: int) -> void:
	_inspected_unit_id = uid
	_inspected_building_id = -1
	_refresh_inspector()


func clear_inspector() -> void:
	_inspected_building_id = -1
	_inspected_unit_id = -1
	_inspector_panel.visible = false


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

	if _inspected_unit_id >= 0:
		var u := _sim.get_unit(_inspected_unit_id)
		if u.is_empty():
			_inspector_panel.visible = false
			return
		_inspector_panel.visible = true
		_populate_unit_inspector(u)
		return

	_inspector_panel.visible = false


func _populate_building_inspector(b: Dictionary) -> void:
	var def: Dictionary = _sim.registry.buildings.get(b["def_id"], {})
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

	var desc := Label.new()
	desc.text = str(def.get("description", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_inspector_vbox.add_child(desc)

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

		var sat := float(b.get("satisfaction", 0.0))
		var pb := ProgressBar.new()
		pb.min_value = 0.0; pb.max_value = 100.0; pb.value = sat * 100.0
		pb.custom_minimum_size = Vector2(0, 16)
		_inspector_vbox.add_child(pb)

		var needs_met: Dictionary = b.get("needs_met", {})
		for k in needs_met.keys():
			var ok: bool = bool(needs_met[k])
			var nl := Label.new()
			var clean_k := str(k).trim_prefix("srv_").capitalize()
			nl.text = ("✓ " if ok else "○ ") + clean_k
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

		var road_lbl := Label.new()
		var connected := bool(b.get("road_connected", true))
		road_lbl.text = "Road linked" if connected else "Awaiting road connection"
		road_lbl.add_theme_color_override("font_color", Palette.UI_GOOD if connected else Palette.UI_WARN)
		_inspector_vbox.add_child(road_lbl)

	# Trainable units / ships queue
	var trainables: Array = def.get("trainable_units", [])
	if trainables.size() > 0:
		var t_hdr := Label.new()
		t_hdr.text = "Commission Crew / Vessels"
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
			var bid: int = int(b["id"])
			var u_pid: String = str(pid)
			tb.pressed.connect(func() -> void:
				_sound.play_click()
				var qty := 5 if Input.is_key_pressed(KEY_SHIFT) else 1
				building_action.emit("train", bid, [u_pid, qty])
				_refresh_inspector()
			)
			_inspector_vbox.add_child(tb)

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
				var bid: int = int(b["id"])
				var slot_i := idx_q
				qb.pressed.connect(func() -> void:
					_sound.play_click()
					building_action.emit("cancel_train", bid, slot_i)
					_refresh_inspector()
				)
				qflow.add_child(qb)

	# Pause & Demolish action row
	var act_row := HBoxContainer.new()
	_inspector_vbox.add_child(act_row)
	var bid_val: int = int(b["id"])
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

	var trait_lbl := Label.new()
	trait_lbl.text = "Trait: %s" % str(u.get("trait", "Steadfast"))
	trait_lbl.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
	_inspector_vbox.add_child(trait_lbl)

	var th_lbl := Label.new()
	th_lbl.text = "“%s”" % str(u.get("thought", ""))
	th_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	th_lbl.add_theme_color_override("font_color", Palette.UI_INFO)
	_inspector_vbox.add_child(th_lbl)

	if bool(u["directable"]):
		var cmd_hint := Label.new()
		cmd_hint.text = "Right-click sea to chart & sail." if bool(u["is_ship"]) else "Right-click ground to march."
		cmd_hint.add_theme_font_size_override("font_size", 11)
		cmd_hint.add_theme_color_override("font_color", Palette.UI_GOOD)
		_inspector_vbox.add_child(cmd_hint)


# ---------------------------------------------------------------------------
# TOAST & MODALS (Saves, Audio, Menu)
# ---------------------------------------------------------------------------

func _build_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -240
	_toast_panel.offset_right = 240
	_toast_panel.offset_top = 84
	_toast_panel.offset_bottom = 116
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
	_toast_timer = 4.2


func _build_modal() -> void:
	_modal_panel = PanelContainer.new()
	_modal_panel.anchor_left = 0.5
	_modal_panel.anchor_right = 0.5
	_modal_panel.anchor_top = 0.5
	_modal_panel.anchor_bottom = 0.5
	_modal_panel.offset_left = -210
	_modal_panel.offset_right = 210
	_modal_panel.offset_top = -195
	_modal_panel.offset_bottom = 195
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


func toggle_modal(which: String) -> void:
	if _active_modal == which and _modal_panel.visible:
		close_modal()
		return
	_active_modal = which
	_modal_panel.visible = true
	for c in _modal_body.get_children():
		c.queue_free()

	match which:
		"saves":
			_modal_title.text = "Archipelago Ledgers (Saves)"
			_populate_saves_modal()
		"audio":
			_modal_title.text = "Harbour Soundscape"
			_populate_audio_modal()
		"menu":
			_modal_title.text = "Archipelago — Charter & Display"
			_populate_menu_modal()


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
		toggle_modal("saves")
		toggle_modal("saves")
	)
	row.add_child(sb)

	var saves := SaveManager.list_saves()
	if saves.is_empty():
		var empty_l := Label.new()
		empty_l.text = "No saved ledgers yet."
		empty_l.add_theme_color_override("font_color", Palette.UI_PARCHMENT_DIM)
		_modal_body.add_child(empty_l)
	for s in saves:
		var sr := HBoxContainer.new()
		_modal_body.add_child(sr)
		var lbl := Label.new()
		lbl.text = "%s · Pop %d · %dg" % [str(s["name"]), int(s["population"]), int(s["gold"])]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
		var db := Button.new()
		db.text = "×"
		db.pressed.connect(func() -> void:
			delete_save_requested.emit(slot_f)
			toggle_modal("saves")
			toggle_modal("saves")
		)
		sr.add_child(db)


func _populate_audio_modal() -> void:
	var trk := Label.new()
	trk.text = "Now Playing: %s" % _sound.get_track_label()
	trk.add_theme_color_override("font_color", Palette.UI_INFO)
	_modal_body.add_child(trk)

	var nxt := Button.new()
	nxt.text = "Next Period Track"
	nxt.pressed.connect(func() -> void:
		_sound.play_next_track(true)
		trk.text = "Now Playing: %s" % _sound.get_track_label()
	)
	_modal_body.add_child(nxt)

	for s_cfg in [
		["Music Volume", _sound.music_volume, "music"],
		["Coastal Surf Ambience", _sound.ambience_volume, "ambience"],
		["Timber & Brass SFX", _sound.sfx_volume, "sfx"],
	]:
		var lbl := Label.new()
		lbl.text = s_cfg[0]
		_modal_body.add_child(lbl)
		var sl := HSlider.new()
		sl.min_value = 0.0; sl.max_value = 1.0; sl.step = 0.02
		sl.value = float(s_cfg[1])
		var kind: String = s_cfg[2]
		sl.value_changed.connect(func(v: float) -> void:
			if kind == "music": _sound.set_volumes(v, _sound.ambience_volume, _sound.sfx_volume, _sound.muted)
			elif kind == "ambience": _sound.set_volumes(_sound.music_volume, v, _sound.sfx_volume, _sound.muted)
			else: _sound.set_volumes(_sound.music_volume, _sound.ambience_volume, v, _sound.muted)
		)
		_modal_body.add_child(sl)

	var mute_cb := CheckButton.new()
	mute_cb.text = "Mute All Audio"
	mute_cb.button_pressed = _sound.muted
	mute_cb.toggled.connect(func(on: bool) -> void:
		_sound.set_volumes(_sound.music_volume, _sound.ambience_volume, _sound.sfx_volume, on)
	)
	_modal_body.add_child(mute_cb)


func _populate_menu_modal() -> void:
	var fov_cb := CheckButton.new()
	fov_cb.text = "28° Model-Village Camera (Design Bible D3)"
	fov_cb.button_pressed = true
	fov_cb.toggled.connect(func(on: bool) -> void: camera_option_changed.emit("fov", on))
	_modal_body.add_child(fov_cb)

	var dof_cb := CheckButton.new()
	dof_cb.text = "Close-Zoom Depth of Field"
	dof_cb.button_pressed = false
	dof_cb.toggled.connect(func(on: bool) -> void: camera_option_changed.emit("dof", on))
	_modal_body.add_child(dof_cb)

	var sep := HSeparator.new()
	_modal_body.add_child(sep)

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
	for p in [WorldMap.MapPreset.STANDARD, WorldMap.MapPreset.LARGE, WorldMap.MapPreset.HUGE]:
		preset_opt.add_item(WorldMap.PRESET_LABELS[p], p)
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
	for panel in [_top_bar, _minimap_panel, _palette_panel, _inspector_panel, _modal_panel]:
		if panel != null and panel.visible and panel.get_global_rect().has_point(mouse_pos):
			return true
	return false


func has_text_focus() -> bool:
	var f := _root.get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is SpinBox
