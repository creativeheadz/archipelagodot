class_name BuildingBuilder
extends RefCounted
## Parametric Lantern Diorama Architectural Kit (Design Bible Sections 4, 5, 8, 9, 10).
## Builds every Archipelago building with real 3D timber framing, fieldstone base courses
## (no grey plinth slabs!), 45-52° overhanging roofs with bargeboards, jettied upper storeys,
## tall shuttered emissive windows, hanging function signs (<= 10% accent), yard clutter,
## warm brass door lanterns, and animated moving parts.

var _mat_lib: MaterialLibrary
var _atmosphere: AtmosphereController


class MeshBatch:
	var surfaces: Dictionary = {} # mat_key_or_color -> SurfaceTool

	func _st(key: String) -> SurfaceTool:
		if not surfaces.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			surfaces[key] = st
		return surfaces[key]

	func add_box(key: String, center: Vector3, size: Vector3, rot_y: float = 0.0, rot_x: float = 0.0, rot_z: float = 0.0, col_bot: Color = Color.WHITE, col_top: Color = Color.WHITE) -> void:
		var st := _st(key)
		var h := size * 0.5
		var basis := Basis.from_euler(Vector3(rot_x, rot_y, rot_z))
		var corners := [
			Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
			Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
			Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z),
			Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
		]
		var pts: Array[Vector3] = []
		var cols: Array[Color] = []
		for i in range(8):
			var corner: Vector3 = corners[i]
			var wp: Vector3 = center + basis * corner
			pts.append(wp)
			# Vertex-color ground-splash darkening near y=0 (Design Bible Section 8)
			var splash := lerpf(0.76, 1.0, clampf(wp.y / 0.36, 0.0, 1.0))
			var base_c := col_bot if i < 4 else col_top
			cols.append(Color(base_c.r * splash, base_c.g * splash, base_c.b * splash))

		var quads := [
			[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7], # sides
			[4, 5, 6, 7], [3, 2, 1, 0],                             # top, bottom
		]
		for q in quads:
			var a: int = q[0]; var b: int = q[1]; var c: int = q[2]; var d: int = q[3]
			st.set_color(cols[a]); st.add_vertex(pts[a])
			st.set_color(cols[b]); st.add_vertex(pts[b])
			st.set_color(cols[c]); st.add_vertex(pts[c])
			st.set_color(cols[a]); st.add_vertex(pts[a])
			st.set_color(cols[c]); st.add_vertex(pts[c])
			st.set_color(cols[d]); st.add_vertex(pts[d])

	func add_prism_roof(roof_key: String, gable_key: String, trim_key: String, center_base: Vector3, span_x: float, len_z: float, ridge_h: float, overhang: float = 0.11, sag: float = 0.025) -> void:
		## Steep 45-52° gable roof with real overhang, bargeboards, ridge beam & subtle handmade sag!
		var hw := span_x * 0.5 + overhang
		var hl := len_z * 0.5 + overhang
		var ghw := span_x * 0.5
		var ghl := len_z * 0.5
		var y0 := center_base.y
		var y_peak := y0 + ridge_h
		var y_mid_peak := y_peak - sag
		var y_eave := y0 - overhang * 0.72
		var st_r := _st(roof_key)
		var c_eave := Color(0.84, 0.86, 0.82) # faint moss/shadow near eaves
		var c_ridge := Color(1.03, 1.01, 0.98)

		# Two sloped roof planes split at mid-length for subtle handmade ridge sag
		# NOTE: Godot front faces use CLOCKWISE vertex winding when viewed from outside!
		var thick := Vector3(0.0, -0.055, 0.0)
		for side: float in [-1.0, 1.0]:
			var x_e: float = center_base.x + side * hw
			var x_r := center_base.x
			var z_f := center_base.z + hl
			var z_m := center_base.z
			var z_b := center_base.z - hl
			var e_f := Vector3(x_e, y_eave, z_f)
			var e_m := Vector3(x_e, y_eave - sag * 0.4, z_m)
			var e_b := Vector3(x_e, y_eave, z_b)
			var r_f := Vector3(x_r, y_peak, z_f)
			var r_m := Vector3(x_r, y_mid_peak, z_m)
			var r_b := Vector3(x_r, y_peak, z_b)

			var segs := [[e_f, e_m, r_m, r_f], [e_m, e_b, r_b, r_m]]
			for s in segs:
				var p0: Vector3 = s[0]; var p1: Vector3 = s[1]; var p2: Vector3 = s[2]; var p3: Vector3 = s[3]
				var b0 := p0 + thick; var b1 := p1 + thick; var b2 := p2 + thick; var b3 := p3 + thick
				if side > 0.0:
					# Outward-facing top slope (+X/+Y normal, CW viewed from +X)
					st_r.set_color(c_eave); st_r.add_vertex(p0)
					st_r.set_color(c_ridge); st_r.add_vertex(p3)
					st_r.set_color(c_ridge); st_r.add_vertex(p2)
					st_r.set_color(c_eave); st_r.add_vertex(p0)
					st_r.set_color(c_ridge); st_r.add_vertex(p2)
					st_r.set_color(c_eave); st_r.add_vertex(p1)
					# Downward-facing underside soffit
					st_r.set_color(c_eave * 0.62); st_r.add_vertex(b0)
					st_r.set_color(c_eave * 0.62); st_r.add_vertex(b1)
					st_r.set_color(c_ridge * 0.62); st_r.add_vertex(b2)
					st_r.set_color(c_eave * 0.62); st_r.add_vertex(b0)
					st_r.set_color(c_ridge * 0.62); st_r.add_vertex(b2)
					st_r.set_color(c_ridge * 0.62); st_r.add_vertex(b3)
					# Outer eaves fascia strip
					st_r.set_color(c_eave * 0.78); st_r.add_vertex(p0); st_r.add_vertex(p1); st_r.add_vertex(b1)
					st_r.set_color(c_eave * 0.78); st_r.add_vertex(p0); st_r.add_vertex(b1); st_r.add_vertex(b0)
				else:
					# Outward-facing top slope (-X/+Y normal, CW viewed from -X)
					st_r.set_color(c_eave); st_r.add_vertex(p1)
					st_r.set_color(c_ridge); st_r.add_vertex(p2)
					st_r.set_color(c_ridge); st_r.add_vertex(p3)
					st_r.set_color(c_eave); st_r.add_vertex(p1)
					st_r.set_color(c_ridge); st_r.add_vertex(p3)
					st_r.set_color(c_eave); st_r.add_vertex(p0)
					# Downward-facing underside soffit
					st_r.set_color(c_eave * 0.62); st_r.add_vertex(b1)
					st_r.set_color(c_eave * 0.62); st_r.add_vertex(b0)
					st_r.set_color(c_ridge * 0.62); st_r.add_vertex(b3)
					st_r.set_color(c_eave * 0.62); st_r.add_vertex(b1)
					st_r.set_color(c_ridge * 0.62); st_r.add_vertex(b3)
					st_r.set_color(c_ridge * 0.62); st_r.add_vertex(b2)
					# Outer eaves fascia strip
					st_r.set_color(c_eave * 0.78); st_r.add_vertex(p1); st_r.add_vertex(p0); st_r.add_vertex(b0)
					st_r.set_color(c_eave * 0.78); st_r.add_vertex(p1); st_r.add_vertex(b0); st_r.add_vertex(b1)

		# Triangular gable end walls (front +Z and back -Z, proper CW outward winding!)
		var st_g := _st(gable_key)
		var gc := Color(0.96, 0.95, 0.93)
		# Front gable (+Z normal: bottom-left -> top -> bottom-right)
		st_g.set_color(gc); st_g.add_vertex(Vector3(center_base.x - ghw, y0, center_base.z + ghl))
		st_g.set_color(gc); st_g.add_vertex(Vector3(center_base.x, y_peak - 0.02, center_base.z + ghl))
		st_g.set_color(gc); st_g.add_vertex(Vector3(center_base.x + ghw, y0, center_base.z + ghl))
		# Back gable (-Z normal: bottom-right -> top -> bottom-left)
		st_g.set_color(gc); st_g.add_vertex(Vector3(center_base.x + ghw, y0, center_base.z - ghl))
		st_g.set_color(gc); st_g.add_vertex(Vector3(center_base.x, y_peak - 0.02, center_base.z - ghl))
		st_g.set_color(gc); st_g.add_vertex(Vector3(center_base.x - ghw, y0, center_base.z - ghl))

		# Timber ridge beam & gable bargeboards
		add_box(trim_key, Vector3(center_base.x, y_peak - sag * 0.35 + 0.02, center_base.z), Vector3(0.08, 0.08, len_z + overhang * 2.0 + 0.06))
		var slope_len := sqrt(hw * hw + (ridge_h + overhang * 0.72) * (ridge_h + overhang * 0.72))
		var slope_ang := atan2(ridge_h + overhang * 0.72, hw)
		for z_sign: float in [-1.0, 1.0]:
			var z_barge: float = center_base.z + z_sign * (hl - 0.01)
			for side: float in [-1.0, 1.0]:
				var mid_x: float = center_base.x + side * hw * 0.5
				var mid_y := (y_eave + y_peak) * 0.5 + 0.015
				add_box(trim_key, Vector3(mid_x, mid_y, z_barge), Vector3(slope_len, 0.065, 0.055), 0.0, 0.0, -side * slope_ang)

	func add_cylinder(key: String, center: Vector3, r_bot: float, r_top: float, h: float, segs: int = 10, col: Color = Color.WHITE) -> void:
		var st := _st(key)
		var y0 := center.y - h * 0.5
		var y1 := center.y + h * 0.5
		var top_c := Vector3(center.x, y1, center.z)
		for s in range(segs):
			var a0 := float(s) / float(segs) * TAU
			var a1 := float(s + 1) / float(segs) * TAU
			var p00 := Vector3(center.x + cos(a0) * r_bot, y0, center.z + sin(a0) * r_bot)
			var p10 := Vector3(center.x + cos(a1) * r_bot, y0, center.z + sin(a1) * r_bot)
			var p01 := Vector3(center.x + cos(a0) * r_top, y1, center.z + sin(a0) * r_top)
			var p11 := Vector3(center.x + cos(a1) * r_top, y1, center.z + sin(a1) * r_top)
			var sp0 := lerpf(0.78, 1.0, clampf(y0 / 0.35, 0.0, 1.0))
			var c0 := Color(col.r * sp0, col.g * sp0, col.b * sp0)
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(c0); st.add_vertex(p10)
			st.set_color(col); st.add_vertex(p11)
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(col); st.add_vertex(p11)
			st.set_color(col); st.add_vertex(p01)
			if r_top > 0.005:
				st.set_color(col); st.add_vertex(top_c)
				st.set_color(col); st.add_vertex(p01)
				st.set_color(col); st.add_vertex(p11)

	func add_dome(key: String, center: Vector3, radius: float, height_scale: float = 0.85, rings: int = 6, segs: int = 12) -> void:
		var st := _st(key)
		for r in range(rings):
			var p0 := float(r) / float(rings) * PI * 0.5
			var p1 := float(r + 1) / float(rings) * PI * 0.5
			for s in range(segs):
				var t0 := float(s) / float(segs) * TAU
				var t1 := float(s + 1) / float(segs) * TAU
				var v00 := center + Vector3(cos(p0) * cos(t0) * radius, sin(p0) * radius * height_scale, cos(p0) * sin(t0) * radius)
				var v10 := center + Vector3(cos(p0) * cos(t1) * radius, sin(p0) * radius * height_scale, cos(p0) * sin(t1) * radius)
				var v01 := center + Vector3(cos(p1) * cos(t0) * radius, sin(p1) * radius * height_scale, cos(p1) * sin(t0) * radius)
				var v11 := center + Vector3(cos(p1) * cos(t1) * radius, sin(p1) * radius * height_scale, cos(p1) * sin(t1) * radius)
				st.set_color(Color.WHITE); st.add_vertex(v00); st.add_vertex(v10); st.add_vertex(v11)
				st.set_color(Color.WHITE); st.add_vertex(v00); st.add_vertex(v11); st.add_vertex(v01)

	func commit_to(parent: Node3D, mat_lib: MaterialLibrary, accent_col: Color) -> void:
		for key in surfaces.keys():
			var st: SurfaceTool = surfaces[key]
			st.generate_normals()
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if key == "accent":
				mi.material_override = mat_lib.get_accent_mat(accent_col)
			elif key.begins_with("col:"):
				mi.material_override = mat_lib.get_accent_mat(Color(key.substr(4)))
			else:
				mi.material_override = mat_lib.get_mat(key)
			parent.add_child(mi)


func setup(mat_lib: MaterialLibrary, atmosphere: AtmosphereController) -> void:
	_mat_lib = mat_lib
	_atmosphere = atmosphere


func build_building_node(b: Dictionary, def: Dictionary, register_lights: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "Building_%d_%s" % [int(b.get("id", 0)), str(b.get("def_id", "b"))]

	var def_id: String = str(b.get("def_id", "pioneer_house"))
	var variant: int = int(b.get("variant", 0))
	var accent: Color = Palette.function_accent_for(def_id, str(def.get("category", "")))

	var batch := MeshBatch.new()
	var smokes: Array[SmokePlume] = []
	var animators: Array[Dictionary] = []
	var lantern_points: Array[Vector3] = []

	if def_id == "pioneer_house":
		_build_house(batch, str(b.get("tier_id", "pioneers")), variant, smokes, lantern_points, root)
	else:
		match def_id:
			"warehouse":
				_build_contor(batch, smokes, animators, lantern_points, root)
			"marketplace":
				_build_marketplace(batch, animators, lantern_points, root)
			"harbor":
				_build_shipyard(batch, smokes, animators, lantern_points, root)
			"chapel":
				_build_chapel(batch, lantern_points, root)
			"tavern":
				_build_tavern(batch, smokes, lantern_points, root)
			"academy":
				_build_academy(batch, lantern_points, root)
			"woodcutter":
				_build_woodcutter(batch, smokes, root)
			"stonemason":
				_build_stonemason(batch, root)
			"fisher":
				_build_fisher(batch, lantern_points, root)
			"hunter":
				_build_hunter(batch, smokes, root)
			"sheep_farm":
				_build_sheep_farm(batch, root)
			"weaver":
				_build_weaver(batch, animators, root)
			"hop_farm":
				_build_hop_farm(batch, smokes, animators, root)
			"brewery":
				_build_brewery(batch, smokes, lantern_points, root)
			"charcoal_burner":
				_build_charcoal_burner(batch, smokes, root)
			"ore_mine":
				_build_ore_mine(batch, animators, root)
			"salt_mine":
				_build_salt_mine(batch, animators, root)
			"salt_works":
				_build_salt_works(batch, smokes, root)
			"ore_smelter", "metal_forge":
				_build_forge_or_smelter(batch, def_id == "metal_forge", smokes, root)
			"toolmaker":
				_build_toolmaker(batch, smokes, animators, root)
			"brickworks":
				_build_brickworks(batch, smokes, root)
			"food_stall", "cloth_stall", "salt_stall", "tech_stall":
				_build_market_stall(batch, def_id, lantern_points, root)
			"barracks", "archery_range":
				_build_military(batch, def_id == "archery_range", lantern_points, root)
			"watchtower":
				_build_watchtower(batch, smokes, lantern_points, root)
			"solar_plant", "silicon_foundry", "chip_fab", "electronics_works", "data_tower", "aerodrome":
				_build_retrofitted_modern(batch, def_id, smokes, lantern_points, root)
			_:
				_build_generic_workshop(batch, smokes, root)

	# Rival Culture Pennant (Design Bible Section 5.3: faction colour appears on flags only!)
	var owner_cid: int = int(b.get("owner_culture_id", 0))
	if owner_cid > 0:
		var fcol: Color = b.get("faction_color", Palette.ACCENT_HARBOR)
		var fhex := "col:" + fcol.to_html(false)
		var pole_x := float(def.get("fp_w", 2)) * 0.34
		var pole_z := float(def.get("fp_h", 2)) * 0.34
		batch.add_cylinder("timber_oak", Vector3(pole_x, 1.35, pole_z), 0.025, 0.020, 2.70, 6)
		batch.add_box("brass", Vector3(pole_x, 2.74, pole_z), Vector3(0.08, 0.08, 0.08))
		var flag_n := Node3D.new()
		flag_n.position = Vector3(pole_x, 2.52, pole_z)
		var fb := MeshBatch.new()
		fb.add_box(fhex, Vector3(0.28, 0.0, 0.0), Vector3(0.56, 0.28, 0.03))
		fb.commit_to(flag_n, _mat_lib, fcol)
		root.add_child(flag_n)
		animators.append({ "node": flag_n, "type": "sway_y", "speed": 3.4, "amp": 0.24 })

	# Subtle underground fieldstone footing under land structures so downhill corners never float on slopes
	if str(def.get("placement", "land")) != "coast" and str(def.get("archetype", "")) != "stall":
		var fw := float(def.get("fp_w", 2)) * 0.62
		var fh := float(def.get("fp_h", 2)) * 0.56
		batch.add_box("fieldstone", Vector3(0, -0.18, 0), Vector3(fw, 0.42, fh))

	batch.commit_to(root, _mat_lib, accent)

	# Attach warm glowing OmniLight3D pools for brass lanterns (subtle in afternoon, magical at dusk!)
	if register_lights and _atmosphere != null and lantern_points.size() > 0:
		var lp: Vector3 = lantern_points[0]
		var omni := OmniLight3D.new()
		omni.position = lp
		omni.light_color = Palette.WINDOW_GLOW
		omni.omni_range = 3.8
		omni.omni_attenuation = 1.65
		omni.shadow_enabled = false
		root.add_child(omni)
		_atmosphere.register_lantern(omni)

	# Attach live status overlays (HP bar, siege fire/smoke, pause badge) only on world buildings
	if register_lights:
		_attach_status_overlays(root, def)

	root.set_meta("smokes", smokes)
	root.set_meta("animators", animators)
	return root


func _attach_status_overlays(root: Node3D, def: Dictionary) -> void:
	var roof_y := 2.35
	if str(def.get("id", "")) == "chapel":
		roof_y = 3.35
	elif str(def.get("id", "")) == "watchtower" or str(def.get("id", "")) == "data_tower":
		roof_y = 2.95

	# 1. Floating 3D HP Bar (hidden while at full HP)
	var hp_root := Node3D.new()
	hp_root.name = "HpBar"
	hp_root.position = Vector3(0.0, roof_y, 0.0)
	hp_root.visible = false
	var bg := MeshInstance3D.new()
	var bgm := QuadMesh.new()
	bgm.size = Vector2(1.24, 0.16)
	bg.mesh = bgm
	var bg_mat := StandardMaterial3D.new()
	bg_mat.albedo_color = Palette.UI_OAK_DARK
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg_mat.no_depth_test = true
	bg.material_override = bg_mat
	hp_root.add_child(bg)

	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	var fm := QuadMesh.new()
	fm.size = Vector2(1.16, 0.10)
	fill.mesh = fm
	var f_mat := StandardMaterial3D.new()
	f_mat.albedo_color = Palette.UI_GOOD
	f_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	f_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	f_mat.no_depth_test = true
	fill.material_override = f_mat
	fill.position = Vector3(0.0, 0.0, 0.01)
	hp_root.add_child(fill)
	root.add_child(hp_root)

	# 2. Siege Fire Flames & Heavy Damage Smoke (Design Bible Section 14)
	var fire_root := Node3D.new()
	fire_root.name = "FireFX"
	fire_root.visible = false
	var flames: Array[MeshInstance3D] = []
	for k in range(3):
		var fl := MeshInstance3D.new()
		var flm := CylinderMesh.new()
		flm.top_radius = 0.02; flm.bottom_radius = 0.20; flm.height = 0.68; flm.radial_segments = 6
		fl.mesh = flm
		var fl_mat := StandardMaterial3D.new()
		fl_mat.albedo_color = Color("#E8742C") if k % 2 == 0 else Palette.WINDOW_GLOW
		fl_mat.emission_enabled = true
		fl_mat.emission = Color("#FF9838")
		fl_mat.emission_energy_multiplier = 2.8
		fl_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fl.material_override = fl_mat
		fl.position = Vector3((float(k) - 1.0) * 0.42, 1.38 + float(k % 2) * 0.28, 0.34 - float(k) * 0.20)
		fire_root.add_child(fl)
		flames.append(fl)
	var dmg_smoke := SmokePlume.new()
	dmg_smoke.setup(true)
	dmg_smoke.position = Vector3(0.0, 1.75, 0.0)
	fire_root.add_child(dmg_smoke)
	root.add_child(fire_root)

	# 3. Slate-Blue Pause Badge
	var pause_badge := MeshInstance3D.new()
	pause_badge.name = "PauseBadge"
	var pbm := QuadMesh.new()
	pbm.size = Vector2(0.42, 0.42)
	pause_badge.mesh = pbm
	var pb_mat := StandardMaterial3D.new()
	pb_mat.albedo_color = Color("#4E6F8E")
	pb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pb_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pb_mat.no_depth_test = true
	pause_badge.material_override = pb_mat
	pause_badge.position = Vector3(0.0, roof_y + 0.18, 0.0)
	pause_badge.visible = false
	root.add_child(pause_badge)

	root.set_meta("hp_root", hp_root)
	root.set_meta("hp_fill", fill)
	root.set_meta("hp_mat", f_mat)
	root.set_meta("fire_root", fire_root)
	root.set_meta("flames", flames)
	root.set_meta("dmg_smoke", dmg_smoke)
	root.set_meta("pause_badge", pause_badge)


func update_building_status_fx(node: Node3D, b: Dictionary, dt: float, wind_dir: Vector2, sim_time: float) -> void:
	var hp := int(b.get("hp", 500))
	var mhp := maxi(1, int(b.get("max_hp", 500)))
	var ratio := clampf(float(hp) / float(mhp), 0.0, 1.0)

	var hp_root: Node3D = node.get_meta("hp_root", null)
	if hp_root != null:
		hp_root.visible = ratio < 0.995
		if hp_root.visible:
			var fill: MeshInstance3D = node.get_meta("hp_fill", null)
			var fmat: StandardMaterial3D = node.get_meta("hp_mat", null)
			if fill != null:
				fill.scale.x = maxf(0.04, ratio)
			if fmat != null:
				fmat.albedo_color = Palette.UI_GOOD if ratio > 0.6 else (Palette.UI_WARN if ratio > 0.3 else Palette.UI_BAD)

	var fire_root: Node3D = node.get_meta("fire_root", null)
	if fire_root != null:
		fire_root.visible = ratio < 0.72
		if fire_root.visible:
			var flames: Array = node.get_meta("flames", [])
			for k in range(flames.size()):
				var fl: MeshInstance3D = flames[k]
				if is_instance_valid(fl):
					var flick := 0.75 + 0.45 * sin(sim_time * 11.0 + float(k) * 2.1 + float(b["id"]))
					fl.scale = Vector3(1.0, flick * (1.25 - ratio * 0.6), 1.0)
			var ds: SmokePlume = node.get_meta("dmg_smoke", null)
			if ds != null and is_instance_valid(ds):
				ds.tick(dt, wind_dir)

	var pause_badge: Node3D = node.get_meta("pause_badge", null)
	if pause_badge != null:
		pause_badge.visible = bool(b.get("paused", false)) and int(b.get("owner_culture_id", 0)) == 0


func build_rubble_pile(fp_w: int, fp_h: int) -> Node3D:
	## Scorched stone, brick & charred beam rubble left behind when a building collapses under siege.
	var root := Node3D.new()
	var batch := MeshBatch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = fp_w * 911 + fp_h * 317 + int(Time.get_ticks_msec() % 10000)
	var span_x := float(fp_w) * 0.42
	var span_z := float(fp_h) * 0.42
	var keys: Array[String] = ["fieldstone", "brick_dark", "timber_tarred"]
	for _k in range(10):
		var key: String = keys[rng.randi() % keys.size()]
		var sz := Vector3(rng.randf_range(0.22, 0.56), rng.randf_range(0.14, 0.34), rng.randf_range(0.20, 0.48))
		var p := Vector3(rng.randf_range(-span_x, span_x), sz.y * 0.42, rng.randf_range(-span_z, span_z))
		batch.add_box(key, p, sz, rng.randf_range(0.0, TAU), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3), Color(0.55, 0.52, 0.50), Color(0.72, 0.68, 0.65))
	batch.commit_to(root, _mat_lib, Palette.ACCENT_MILITARY)
	var sp := SmokePlume.new()
	sp.setup(true)
	sp.position = Vector3(0.0, 0.45, 0.0)
	root.add_child(sp)
	root.set_meta("rubble_smoke", sp)
	root.set_meta("age", 0.0)
	return root


# ---------------------------------------------------------------------------
# Architectural Primitive Helpers (Timber Frame, Windows, Doors, Chimneys, Signs)
# ---------------------------------------------------------------------------

func _add_framed_storey(batch: MeshBatch, wall_key: String, timber_key: String, center: Vector3, w: float, h: float, d: float, add_braces: bool = true) -> void:
	## Wall infill box surrounded by genuine protruding 3D timber posts, rails & diagonal braces!
	batch.add_box(wall_key, center, Vector3(w, h, d))
	var pt := 0.065
	var y_bot := center.y - h * 0.5
	var y_top := center.y + h * 0.5
	var hw := w * 0.5
	var hd := d * 0.5
	# Corner posts
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			batch.add_box(timber_key, Vector3(center.x + sx * (hw - 0.01), center.y, center.z + sz * (hd - 0.01)), Vector3(pt, h + 0.02, pt))
	# Horizontal sill & wall-plate rails
	for y_rail in [y_bot + 0.03, y_top - 0.03]:
		for sz in [-1.0, 1.0]:
			batch.add_box(timber_key, Vector3(center.x, y_rail, center.z + sz * (hd + 0.006)), Vector3(w + 0.03, pt * 0.85, pt * 0.72))
		for sx in [-1.0, 1.0]:
			batch.add_box(timber_key, Vector3(center.x + sx * (hw + 0.006), y_rail, center.z), Vector3(pt * 0.72, pt * 0.85, d + 0.03))
	# Mid-studs & diagonal braces on front & back
	if add_braces and w >= 1.0:
		for sz in [-1.0, 1.0]:
			batch.add_box(timber_key, Vector3(center.x, center.y, center.z + sz * (hd + 0.006)), Vector3(pt * 0.72, h, pt * 0.55))
			# Diagonal corner braces
			for sx in [-1.0, 1.0]:
				batch.add_box(timber_key, Vector3(center.x + sx * (hw - 0.20), center.y - 0.02, center.z + sz * (hd + 0.008)), Vector3(0.045, h * 0.62, 0.038), 0.0, 0.0, sx * 0.48)


func _add_door(batch: MeshBatch, pos: Vector3, facing_z: float, with_lantern: bool, lantern_pts: Array[Vector3]) -> void:
	## Human-scaled oak door (0.26 wide x 0.52 tall — a 0.44-tile figure visibly fits through it!)
	var dir := 1.0 if facing_z >= 0.0 else -1.0
	var z := pos.z + dir * 0.02
	batch.add_box("timber_oak", Vector3(pos.x, pos.y + 0.26, z), Vector3(0.28, 0.52, 0.045))
	batch.add_box("timber_tarred", Vector3(pos.x, pos.y + 0.26, z + dir * 0.015), Vector3(0.22, 0.47, 0.03))
	# Stone threshold step
	batch.add_box("fieldstone", Vector3(pos.x, pos.y + 0.03, z + dir * 0.09), Vector3(0.36, 0.06, 0.16))
	# Brass door lantern on wrought-iron bracket
	if with_lantern:
		var lx := pos.x + 0.22
		var ly := pos.y + 0.46
		var lz := z + dir * 0.09
		batch.add_box("iron", Vector3(lx, ly + 0.04, z + dir * 0.045), Vector3(0.025, 0.025, 0.10))
		batch.add_box("brass", Vector3(lx, ly + 0.02, lz), Vector3(0.065, 0.025, 0.065))
		batch.add_box("lantern_glass", Vector3(lx, ly - 0.025, lz), Vector3(0.052, 0.075, 0.052))
		batch.add_box("brass", Vector3(lx, ly - 0.07, lz), Vector3(0.055, 0.02, 0.055))
		lantern_pts.append(Vector3(lx, ly, lz + dir * 0.12))


func _add_window(batch: MeshBatch, pos: Vector3, normal_axis: String, shutter_key: String = "timber_oak", has_flowerbox: bool = false, tall: bool = false) -> void:
	## Small, tall shuttered casement window (0.17 x 0.25) with warm glowing glass at dusk!
	var ww := 0.17
	var wh := 0.30 if tall else 0.24
	if normal_axis == "+z" or normal_axis == "-z":
		var dir := 1.0 if normal_axis == "+z" else -1.0
		batch.add_box("timber_oak", pos + Vector3(0, 0, dir * 0.015), Vector3(ww + 0.05, wh + 0.05, 0.035))
		batch.add_box("window", pos + Vector3(0, 0, dir * 0.025), Vector3(ww, wh, 0.025))
		# Muntin cross
		batch.add_box("timber_oak", pos + Vector3(0, 0, dir * 0.036), Vector3(0.018, wh, 0.015))
		batch.add_box("timber_oak", pos + Vector3(0, 0, dir * 0.036), Vector3(ww, 0.018, 0.015))
		# Open wooden shutters flanking the frame
		for sx in [-1.0, 1.0]:
			batch.add_box(shutter_key, pos + Vector3(sx * (ww * 0.5 + 0.065), 0, dir * 0.024), Vector3(0.075, wh + 0.02, 0.022))
		# Window sill + optional flower box
		batch.add_box("timber_oak", pos + Vector3(0, -wh * 0.5 - 0.03, dir * 0.045), Vector3(ww + 0.09, 0.035, 0.08))
		if has_flowerbox:
			batch.add_box("crop_green", pos + Vector3(0, -wh * 0.5 + 0.01, dir * 0.06), Vector3(ww + 0.04, 0.055, 0.06))
			batch.add_box("col:#A8402F", pos + Vector3(-0.04, -wh * 0.5 + 0.04, dir * 0.07), Vector3(0.04, 0.035, 0.04))
			batch.add_box("col:#C9962E", pos + Vector3(0.04, -wh * 0.5 + 0.04, dir * 0.07), Vector3(0.04, 0.035, 0.04))
	else:
		var dir := 1.0 if normal_axis == "+x" else -1.0
		batch.add_box("timber_oak", pos + Vector3(dir * 0.015, 0, 0), Vector3(0.035, wh + 0.05, ww + 0.05))
		batch.add_box("window", pos + Vector3(dir * 0.025, 0, 0), Vector3(0.025, wh, ww))
		batch.add_box("timber_oak", pos + Vector3(dir * 0.036, 0, 0), Vector3(0.015, wh, 0.018))
		batch.add_box("timber_oak", pos + Vector3(dir * 0.036, 0, 0), Vector3(0.015, 0.018, ww))
		for sz in [-1.0, 1.0]:
			batch.add_box(shutter_key, pos + Vector3(dir * 0.024, 0, sz * (ww * 0.5 + 0.065)), Vector3(0.022, wh + 0.02, 0.075))


func _add_chimney(batch: MeshBatch, pos: Vector3, height: float, mat_key: String, smokes: Array[SmokePlume], root: Node3D, industrial: bool = false) -> void:
	batch.add_box(mat_key, Vector3(pos.x, pos.y + height * 0.5, pos.z), Vector3(0.24, height, 0.24))
	batch.add_box("brick_dark", Vector3(pos.x, pos.y + height + 0.04, pos.z), Vector3(0.30, 0.08, 0.30))
	var sp := SmokePlume.new()
	sp.setup(industrial)
	sp.position = Vector3(pos.x, pos.y + height + 0.10, pos.z)
	root.add_child(sp)
	smokes.append(sp)


func _add_hanging_sign(batch: MeshBatch, pos: Vector3, dir_z: float = 1.0) -> void:
	## Function-accent hanging sign on wrought-iron arm (<= 10% accent rule!)
	batch.add_box("iron", pos + Vector3(0, 0.08, dir_z * 0.14), Vector3(0.03, 0.03, 0.30))
	batch.add_box("brass", pos + Vector3(0, -0.02, dir_z * 0.22), Vector3(0.04, 0.19, 0.24))
	batch.add_box("accent", pos + Vector3(0, -0.02, dir_z * 0.22), Vector3(0.052, 0.14, 0.19))


func _add_barrel(batch: MeshBatch, pos: Vector3, r: float = 0.095, h: float = 0.24) -> void:
	batch.add_cylinder("timber_oak", pos + Vector3(0, h * 0.5, 0), r, r * 0.92, h, 8)
	batch.add_cylinder("iron", pos + Vector3(0, h * 0.28, 0), r + 0.008, r + 0.008, 0.022, 8)
	batch.add_cylinder("iron", pos + Vector3(0, h * 0.72, 0), r + 0.006, r + 0.006, 0.022, 8)


func _add_woodpile(batch: MeshBatch, pos: Vector3, rot_y: float = 0.0) -> void:
	batch.add_box("timber_fresh", pos + Vector3(0, 0.08, 0), Vector3(0.42, 0.14, 0.22), rot_y)
	batch.add_box("timber_oak", pos + Vector3(0, 0.18, 0), Vector3(0.36, 0.10, 0.18), rot_y)


func _add_wattle_fence(batch: MeshBatch, a: Vector3, b: Vector3) -> void:
	var mid := (a + b) * 0.5
	var v := b - a
	var length := v.length()
	var yaw := atan2(v.x, v.z)
	batch.add_box("timber_oak", mid + Vector3(0, 0.14, 0), Vector3(0.045, 0.22, length), yaw)
	var posts := maxi(2, int(ceil(length / 0.45)) + 1)
	for i in range(posts):
		var p := a.lerp(b, float(i) / float(posts - 1))
		batch.add_box("timber_tarred", p + Vector3(0, 0.17, 0), Vector3(0.055, 0.34, 0.055))


# ---------------------------------------------------------------------------
# 1. THE FIVE-TIER HOUSING LADDER (3 distinct architectural variants per tier!)
# ---------------------------------------------------------------------------

func _build_house(batch: MeshBatch, tier_id: String, variant: int, smokes: Array[SmokePlume], lantern_pts: Array[Vector3], root: Node3D) -> void:
	var mirror := -1.0 if (variant == 1) else 1.0

	match tier_id:
		"pioneers":
			# Founders: 1 storey log/board cabin, aged thatch steep roof, wattle fence, woodpile & veg patch
			var w := 1.18 if variant != 2 else 1.30
			var d := 1.06 if variant != 2 else 0.98
			var wall_m := "log_wall" if variant != 2 else "timber_silver"
			var roof_m := "roof_thatch" if variant != 1 else "roof_thatch_new"
			batch.add_box("fieldstone", Vector3(0, 0.08, 0), Vector3(w + 0.04, 0.18, d + 0.04))
			_add_framed_storey(batch, wall_m, "timber_oak", Vector3(0, 0.46, 0), w, 0.62, d, false)
			batch.add_prism_roof(roof_m, wall_m, "timber_oak", Vector3(0, 0.77, 0), w, d, 0.68, 0.12, 0.03)
			_add_door(batch, Vector3(0.18 * mirror, 0.04, d * 0.5), 1.0, false, lantern_pts)
			_add_window(batch, Vector3(-0.28 * mirror, 0.48, d * 0.5), "+z", "timber_oak", false)
			_add_window(batch, Vector3(w * 0.5 * mirror, 0.48, 0.0), "+x" if mirror > 0 else "-x", "timber_oak", false)
			_add_chimney(batch, Vector3(-0.34 * mirror, 0.78, -0.18), 0.72, "fieldstone", smokes, root)
			# Yard clutter: woodpile, vegetable patch, wattle fence
			_add_woodpile(batch, Vector3(-0.62 * mirror, 0.0, 0.36), 0.2)
			batch.add_box("soil", Vector3(0.55 * mirror, 0.03, -0.45), Vector3(0.54, 0.06, 0.46))
			for row in range(3):
				batch.add_box("crop_green", Vector3(0.55 * mirror, 0.09, -0.58 + float(row) * 0.13), Vector3(0.42, 0.08, 0.06))
			_add_wattle_fence(batch, Vector3(-0.86, 0, -0.78), Vector3(0.86, 0, -0.78))

		"settlers":
			# Homesteaders: 1.5 storeys, jettied timber frame over aged/lime plaster, thatch/shingle roof, brick chimney & bench
			var w := 1.28
			var d := 1.12
			var wall_m: String = ["plaster_aged", "plaster_lime", "plaster_ochre"][variant % 3]
			var roof_m := "roof_shingle" if variant == 0 else "roof_thatch"
			batch.add_box("fieldstone", Vector3(0, 0.11, 0), Vector3(w + 0.04, 0.22, d + 0.04))
			_add_framed_storey(batch, wall_m, "timber_oak", Vector3(0, 0.55, 0), w, 0.68, d, true)
			# Upper half-storey attic jetty (+0.05 overhang)
			_add_framed_storey(batch, wall_m, "timber_oak", Vector3(0, 1.03, 0), w + 0.10, 0.30, d + 0.10, false)
			batch.add_prism_roof(roof_m, wall_m, "timber_oak", Vector3(0, 1.18, 0), w + 0.10, d + 0.10, 0.76, 0.12, 0.025)
			# Small lean-to woodshed asymmetry
			batch.add_box("timber_fresh", Vector3(-0.76 * mirror, 0.28, -0.10), Vector3(0.32, 0.52, 0.56))
			batch.add_box("roof_shingle", Vector3(-0.78 * mirror, 0.58, -0.10), Vector3(0.42, 0.06, 0.66), 0.0, 0.0, 0.35 * mirror)
			_add_door(batch, Vector3(0.24 * mirror, 0.04, d * 0.5), 1.0, true, lantern_pts)
			_add_window(batch, Vector3(-0.26 * mirror, 0.56, d * 0.5), "+z", "timber_oak", true)
			_add_window(batch, Vector3(0.0, 1.38, (d + 0.10) * 0.5), "+z", "timber_oak", false)
			_add_window(batch, Vector3(w * 0.5, 0.56, 0.12), "+x", "timber_oak", false)
			_add_chimney(batch, Vector3(0.36 * mirror, 1.25, -0.22), 0.85, "brick", smokes, root)
			# Yard bench & barrel
			batch.add_box("timber_oak", Vector3(-0.28 * mirror, 0.14, d * 0.5 + 0.24), Vector3(0.38, 0.05, 0.14))
			_add_barrel(batch, Vector3(0.56 * mirror, 0.0, d * 0.5 + 0.14))

		"citizens":
			# Townsfolk: 2 full storeys, stone ground floor, jettied Fachwerk upper storey, clay tile roof + dormer + flower boxes!
			var w := 1.36
			var d := 1.18
			var wall_m: String = ["plaster_lime", "plaster_ochre", "plaster_rose"][variant % 3]
			var roof_m: String = "roof_clay" if variant != 2 else "roof_clay_aged"
			var shut_m: String = ["col:#5F7A3A", "col:#3F5F8C", "col:#A8402F"][variant % 3]
			# Stone ground floor (fieldstone / ashlar)
			batch.add_box("fieldstone", Vector3(0, 0.38, 0), Vector3(w, 0.76, d))
			batch.add_box("timber_oak", Vector3(0, 0.76, 0), Vector3(w + 0.12, 0.07, d + 0.12)) # jetty beam
			# Jettied timber-framed 2nd floor
			_add_framed_storey(batch, wall_m, "timber_oak", Vector3(0, 1.14, 0), w + 0.12, 0.72, d + 0.12, true)
			batch.add_prism_roof(roof_m, wall_m, "timber_oak", Vector3(0, 1.50, 0), w + 0.12, d + 0.12, 0.82, 0.12, 0.02)
			# Roof dormer asymmetry
			var dorm_x := -0.24 * mirror
			batch.add_box(wall_m, Vector3(dorm_x, 1.78, d * 0.38), Vector3(0.38, 0.34, 0.38))
			batch.add_prism_roof(roof_m, wall_m, "timber_oak", Vector3(dorm_x, 1.95, d * 0.38), 0.38, 0.42, 0.26, 0.05, 0.0)
			_add_window(batch, Vector3(dorm_x, 1.78, d * 0.38 + 0.19), "+z", shut_m, false)
			_add_door(batch, Vector3(0.28 * mirror, 0.04, d * 0.5), 1.0, true, lantern_pts)
			_add_window(batch, Vector3(-0.26 * mirror, 0.46, d * 0.5), "+z", shut_m, true)
			_add_window(batch, Vector3(-0.32 * mirror, 1.15, (d + 0.12) * 0.5), "+z", shut_m, true)
			_add_window(batch, Vector3(0.32 * mirror, 1.15, (d + 0.12) * 0.5), "+z", shut_m, true)
			_add_window(batch, Vector3((w + 0.12) * 0.5, 1.15, 0.0), "+x", shut_m, false)
			_add_chimney(batch, Vector3(0.42 * mirror, 1.62, -0.24), 0.88, "brick", smokes, root)
			_add_barrel(batch, Vector3(-0.66 * mirror, 0.0, 0.46))

		"merchants":
			# Guildfolk: Authentic 2.5-storey Hanseatic stepped-gable / Renaissance townhouse (NEVER a castle!)
			var w := 1.44
			var d := 1.24
			var wall_m: String = ["brick", "plaster_lime", "plaster_ochre"][variant % 3]
			var roof_m: String = "roof_slate" if variant == 1 else "roof_clay"
			var awning_m: String = ["col:#2F7C7A", "col:#6B3F5E", "col:#C9962E"][variant % 3]
			# Dressed ashlar ground floor + timber shopfront awning
			batch.add_box("ashlar", Vector3(0, 0.40, 0), Vector3(w, 0.80, d))
			batch.add_box(awning_m, Vector3(-0.22 * mirror, 0.66, d * 0.5 + 0.16), Vector3(0.76, 0.04, 0.30), 0.0, 0.34, 0.0)
			# 2nd storey
			_add_framed_storey(batch, wall_m, "timber_oak", Vector3(0, 1.18, 0), w + 0.10, 0.76, d + 0.10, variant != 0)
			# 3rd storey attic + Hanseatic stepped street gable!
			_add_framed_storey(batch, wall_m, "timber_oak", Vector3(0, 1.78, 0), w + 0.12, 0.46, d + 0.10, false)
			batch.add_prism_roof(roof_m, wall_m, "timber_oak", Vector3(0, 2.01, 0), w + 0.12, d + 0.10, 0.86, 0.11, 0.015)
			# Stepped Hanseatic brick/ashlar gable crow-steps on street facade (+Z)
			var step_mat := "brick" if variant == 0 else "ashlar"
			var gz := (d + 0.10) * 0.5 + 0.02
			batch.add_box(step_mat, Vector3(0, 2.18, gz), Vector3(w * 0.84, 0.24, 0.09))
			batch.add_box(step_mat, Vector3(0, 2.44, gz), Vector3(w * 0.58, 0.26, 0.09))
			batch.add_box(step_mat, Vector3(0, 2.68, gz), Vector3(w * 0.32, 0.24, 0.09))
			batch.add_box("brass", Vector3(0, 2.94, gz), Vector3(0.03, 0.26, 0.03)) # weathervane spire
			# Merchant hoist beam protruding from upper gable
			batch.add_box("timber_oak", Vector3(0, 2.48, gz + 0.20), Vector3(0.08, 0.08, 0.42))
			# Leaded bay window on 2nd floor
			batch.add_box("timber_oak", Vector3(-0.26 * mirror, 1.16, (d + 0.10) * 0.5 + 0.11), Vector3(0.46, 0.46, 0.20))
			batch.add_box("window", Vector3(-0.26 * mirror, 1.18, (d + 0.10) * 0.5 + 0.20), Vector3(0.36, 0.32, 0.03))
			_add_door(batch, Vector3(0.36 * mirror, 0.04, d * 0.5), 1.0, true, lantern_pts)
			_add_window(batch, Vector3(0.36 * mirror, 1.18, (d + 0.10) * 0.5), "+z", "col:#2F7C7A", true, true)
			_add_window(batch, Vector3(-0.28 * mirror, 1.78, (d + 0.10) * 0.5), "+z", "timber_oak", false)
			_add_window(batch, Vector3(0.28 * mirror, 1.78, (d + 0.10) * 0.5), "+z", "timber_oak", false)
			_add_chimney(batch, Vector3(-0.46 * mirror, 2.08, -0.32), 0.96, "brick", smokes, root)
			_add_barrel(batch, Vector3(0.66 * mirror, 0.0, d * 0.5 + 0.16))

		_:
			# Digital Citizens ("innovators"): Design Bible Section 10 — retrofitted steep half-timbered town
			# with dark solar slates on the SAME steep roof, warm glasshouse bay & roof greenery!
			var w := 1.46
			var d := 1.26
			batch.add_box("ashlar", Vector3(0, 0.40, 0), Vector3(w, 0.80, d))
			_add_framed_storey(batch, "plaster_lime", "timber_oak", Vector3(0, 1.20, 0), w + 0.10, 0.80, d + 0.10, true)
			_add_framed_storey(batch, "plaster_lime", "timber_oak", Vector3(0, 1.88, 0), w + 0.12, 0.58, d + 0.10, false)
			batch.add_prism_roof("solar_slate", "plaster_lime", "steel", Vector3(0, 2.17, 0), w + 0.12, d + 0.10, 0.88, 0.12, 0.0)
			# Warm sunlit conservatory glasshouse wing + timber pergola
			batch.add_box("steel", Vector3(-0.62 * mirror, 0.36, 0.22), Vector3(0.42, 0.64, 0.68))
			batch.add_box("window", Vector3(-0.64 * mirror, 0.38, 0.22), Vector3(0.40, 0.52, 0.58))
			batch.add_box("crop_green", Vector3(-0.62 * mirror, 0.72, 0.22), Vector3(0.36, 0.08, 0.60)) # roof garden
			_add_door(batch, Vector3(0.34 * mirror, 0.04, d * 0.5), 1.0, true, lantern_pts)
			_add_window(batch, Vector3(-0.28 * mirror, 1.22, (d + 0.10) * 0.5), "+z", "steel", true, true)
			_add_window(batch, Vector3(0.32 * mirror, 1.22, (d + 0.10) * 0.5), "+z", "steel", true, true)
			_add_window(batch, Vector3(0.0, 1.90, (d + 0.10) * 0.5), "+z", "steel", false, true)
			# Brass/steel wind-vane sensor mast
			batch.add_box("steel", Vector3(0.42 * mirror, 2.75, -0.20), Vector3(0.04, 0.72, 0.04))
			batch.add_box("brass", Vector3(0.42 * mirror, 3.10, -0.20), Vector3(0.24, 0.03, 0.03))


# ---------------------------------------------------------------------------
# 2. INFRASTRUCTURE & HARBOR LANDMARKS
# ---------------------------------------------------------------------------

func _build_contor(batch: MeshBatch, smokes: Array[SmokePlume], animators: Array[Dictionary], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Coastal Contor (3x2): Tarred timber quay on pilings, stepped store gable, pivoting timber crane arm!
	# Tarred timber jetty extending toward water (+Z)
	batch.add_box("timber_fresh", Vector3(0, 0.14, 0.35), Vector3(2.86, 0.14, 1.72))
	for px in [-1.25, -0.45, 0.45, 1.25]:
		for pz in [-0.35, 0.45, 1.10]:
			batch.add_cylinder("timber_tarred", Vector3(px, -0.15, pz), 0.07, 0.075, 0.72, 7)

	# Main stone & half-timbered storehouse on inland half (-Z)
	batch.add_box("ashlar", Vector3(-0.35, 0.52, -0.26), Vector3(1.88, 0.72, 1.18))
	_add_framed_storey(batch, "plaster_lime", "timber_oak", Vector3(-0.35, 1.22, -0.26), 1.94, 0.68, 1.22, true)
	batch.add_prism_roof("roof_clay", "plaster_lime", "timber_oak", Vector3(-0.35, 1.56, -0.26), 1.94, 1.22, 0.92, 0.14, 0.02)
	# Stepped storehouse gable + loading loft doors
	batch.add_box("brick", Vector3(-0.35, 1.84, 0.36), Vector3(1.32, 0.24, 0.09))
	batch.add_box("brick", Vector3(-0.35, 2.12, 0.36), Vector3(0.84, 0.26, 0.09))
	batch.add_box("timber_oak", Vector3(-0.35, 1.24, 0.36), Vector3(0.46, 0.48, 0.06)) # upper cargo doors
	_add_door(batch, Vector3(-0.35, 0.20, 0.34), 1.0, true, lantern_pts)
	_add_window(batch, Vector3(-0.98, 1.24, 0.35), "+z", "accent", false)
	_add_window(batch, Vector3(0.28, 1.24, 0.35), "+z", "accent", false)
	_add_chimney(batch, Vector3(-1.05, 1.62, -0.62), 0.85, "brick", smokes, root)
	_add_hanging_sign(batch, Vector3(0.55, 0.92, 0.34), 1.0)

	# Yard cargo: bales, crates, oak barrels
	_add_barrel(batch, Vector3(-1.08, 0.21, 0.68))
	_add_barrel(batch, Vector3(-0.88, 0.21, 0.82))
	batch.add_box("timber_fresh", Vector3(0.25, 0.36, 0.72), Vector3(0.36, 0.30, 0.34), 0.18)
	batch.add_box("canvas", Vector3(-0.62, 0.34, 0.88), Vector3(0.34, 0.26, 0.28), -0.12)

	# Animated pivoting harbor crane arm on east side of quay
	var crane_pivot := Node3D.new()
	crane_pivot.position = Vector3(0.96, 0.21, 0.58)
	var cb := MeshBatch.new()
	cb.add_cylinder("timber_oak", Vector3(0, 0.65, 0), 0.09, 0.075, 1.32, 8)
	cb.add_box("timber_oak", Vector3(0, 1.18, 0.48), Vector3(0.09, 0.09, 1.22), 0.0, -0.42, 0.0) # jib arm
	cb.add_box("timber_oak", Vector3(0, 0.88, 0.26), Vector3(0.06, 0.06, 0.62), 0.0, 0.65, 0.0)   # strut
	cb.add_cylinder("iron", Vector3(0, 1.02, 0.94), 0.014, 0.014, 0.68, 6)                        # hoist rope
	cb.add_box("timber_fresh", Vector3(0, 0.66, 0.94), Vector3(0.24, 0.22, 0.24))                 # hanging crate
	cb.commit_to(crane_pivot, _mat_lib, Palette.ACCENT_HARBOR)
	root.add_child(crane_pivot)
	animators.append({ "node": crane_pivot, "type": "sway_y", "amp": 0.42, "speed": 0.55 })

	# Harbor pennant flag on pole
	batch.add_cylinder("timber_oak", Vector3(1.24, 1.02, -0.45), 0.032, 0.025, 1.65, 6)
	batch.add_box("accent", Vector3(1.42, 1.68, -0.45), Vector3(0.36, 0.20, 0.025))


func _build_marketplace(batch: MeshBatch, animators: Array[Dictionary], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Marketplace (3x3): Open timber guild hall with verdigris bell turret, stone well & striped stalls!
	# Open central timber hall
	for sx in [-0.72, 0.0, 0.72]:
		for sz in [-0.55, 0.35]:
			batch.add_box("timber_oak", Vector3(sx, 0.46, sz), Vector3(0.11, 0.92, 0.11))
	batch.add_box("ashlar", Vector3(0, 0.46, -0.55), Vector3(1.52, 0.86, 0.14)) # back stone wall
	batch.add_prism_roof("roof_clay", "plaster_lime", "timber_oak", Vector3(0, 0.92, -0.10), 1.68, 1.18, 0.76, 0.14, 0.02)

	# Bell turret with copper verdigris cap (Design Bible Section 9.3 signature!)
	batch.add_box("timber_oak", Vector3(0, 1.82, -0.10), Vector3(0.46, 0.52, 0.46))
	batch.add_cylinder("brass", Vector3(0, 1.80, -0.10), 0.08, 0.04, 0.18, 8) # hanging brass bell
	batch.add_cylinder("verdigris", Vector3(0, 2.34, -0.10), 0.34, 0.02, 0.58, 8) # spire cap

	# Stone village well in foreground
	batch.add_cylinder("fieldstone", Vector3(-0.82, 0.20, 0.82), 0.28, 0.26, 0.40, 10)
	batch.add_box("timber_oak", Vector3(-1.04, 0.52, 0.82), Vector3(0.05, 0.55, 0.05))
	batch.add_box("timber_oak", Vector3(-0.60, 0.52, 0.82), Vector3(0.05, 0.55, 0.05))
	batch.add_prism_roof("roof_shingle", "timber_oak", "timber_oak", Vector3(-0.82, 0.76, 0.82), 0.48, 0.42, 0.24, 0.05, 0.0)

	# Two colorful muted market awning tables flanking the plaza
	var stall_cols := ["col:#A8402F", "col:#C9962E", "col:#3F5F8C"]
	var stall_pts := [Vector3(0.88, 0, 0.82), Vector3(0.04, 0, 0.96), Vector3(-0.98, 0, -0.35)]
	for k in range(3):
		var sp: Vector3 = stall_pts[k]
		batch.add_box("timber_fresh", sp + Vector3(0, 0.22, 0), Vector3(0.58, 0.34, 0.34))
		batch.add_box("timber_oak", sp + Vector3(-0.26, 0.44, -0.12), Vector3(0.045, 0.76, 0.045))
		batch.add_box("timber_oak", sp + Vector3(0.26, 0.44, -0.12), Vector3(0.045, 0.76, 0.045))
		batch.add_box(stall_cols[k], sp + Vector3(0, 0.78, 0.04), Vector3(0.66, 0.04, 0.50), 0.0, 0.26, 0.0)
	_add_barrel(batch, Vector3(0.65, 0.0, 0.25))
	_add_barrel(batch, Vector3(-0.48, 0.0, 0.25))

	# Central lantern post warming the whole square
	batch.add_cylinder("timber_tarred", Vector3(0.45, 0.58, 0.62), 0.04, 0.032, 1.15, 6)
	batch.add_box("lantern_glass", Vector3(0.45, 1.16, 0.62), Vector3(0.10, 0.14, 0.10))
	batch.add_box("brass", Vector3(0.45, 1.25, 0.62), Vector3(0.14, 0.04, 0.14))
	lantern_pts.append(Vector3(0.45, 1.22, 0.62))

	# Gentle fluttering plaza pennant
	var flag := Node3D.new()
	flag.position = Vector3(0, 2.66, -0.10)
	var fb := MeshBatch.new()
	fb.add_box("accent", Vector3(0.18, 0.0, 0.0), Vector3(0.36, 0.14, 0.02))
	fb.commit_to(flag, _mat_lib, Palette.ACCENT_HARBOR)
	root.add_child(flag)
	animators.append({ "node": flag, "type": "sway_y", "amp": 0.25, "speed": 2.4 })


func _build_shipyard(batch: MeshBatch, smokes: Array[SmokePlume], animators: Array[Dictionary], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Harbor Shipyard (3x2): Sloped timber slipway with curved ribbed ship hull + sheerlegs hoist!
	# Timber boatbuilder shed on west half
	batch.add_box("fieldstone", Vector3(-0.78, 0.10, -0.22), Vector3(1.18, 0.20, 1.12))
	_add_framed_storey(batch, "timber_fresh", "timber_oak", Vector3(-0.78, 0.56, -0.22), 1.16, 0.72, 1.10, true)
	batch.add_prism_roof("roof_shingle", "timber_fresh", "timber_oak", Vector3(-0.78, 0.92, -0.22), 1.16, 1.10, 0.62, 0.12, 0.02)
	_add_door(batch, Vector3(-0.78, 0.08, 0.34), 1.0, true, lantern_pts)
	_add_hanging_sign(batch, Vector3(-0.20, 0.72, 0.34), 1.0)

	# Sloped slipway rails descending toward water (+Z)
	for rx in [0.16, 0.74]:
		batch.add_box("timber_tarred", Vector3(rx, 0.06, 0.32), Vector3(0.12, 0.12, 1.85), 0.0, 0.16, 0.0)
	# Ribbed curved wooden ship hull under construction on slipway!
	batch.add_box("timber_oak", Vector3(0.45, 0.22, 0.32), Vector3(0.10, 0.12, 1.48), 0.0, 0.16, 0.0) # keel
	for r in range(6):
		var rz := -0.22 + float(r) * 0.22
		var belly := sin((float(r) + 0.5) / 6.0 * PI)
		var rib_w := 0.22 + belly * 0.42
		for side in [-1.0, 1.0]:
			batch.add_box("timber_fresh", Vector3(0.45 + side * rib_w * 0.52, 0.36 - rz * 0.14, rz), Vector3(0.055, 0.44, 0.06), 0.0, 0.0, -side * 0.35)
	# Tall A-frame sheerlegs hoist straddling the slipway
	batch.add_box("timber_oak", Vector3(0.02, 0.98, 0.52), Vector3(0.08, 1.95, 0.08), 0.0, 0.0, -0.22)
	batch.add_box("timber_oak", Vector3(0.88, 0.98, 0.52), Vector3(0.08, 1.95, 0.08), 0.0, 0.0, 0.22)
	batch.add_box("timber_oak", Vector3(0.45, 1.84, 0.52), Vector3(0.32, 0.09, 0.09))
	# Steaming tar pot
	batch.add_cylinder("iron", Vector3(-0.22, 0.18, 0.72), 0.16, 0.14, 0.28, 8)
	var sp := SmokePlume.new()
	sp.setup(true)
	sp.position = Vector3(-0.22, 0.34, 0.72)
	root.add_child(sp)
	smokes.append(sp)
	# Timber baulks stacked nearby
	_add_woodpile(batch, Vector3(-1.05, 0.0, 0.72), 0.08)
	var _unused := animators


# ---------------------------------------------------------------------------
# 3. CIVIC LANDMARKS (Chapel, Tavern, Royal Academy, Market Stalls)
# ---------------------------------------------------------------------------

func _build_chapel(batch: MeshBatch, lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Chapel (2x3): Ashlar stone nave with buttresses + 3.0-tile tall verdigris bell spire (tallest early landmark!)
	batch.add_box("ashlar", Vector3(0, 0.58, -0.15), Vector3(1.32, 1.16, 1.82))
	batch.add_prism_roof("roof_slate", "ashlar", "timber_oak", Vector3(0, 1.16, -0.15), 1.32, 1.82, 0.88, 0.10, 0.0)
	# Side stone buttresses
	for sz in [-0.72, -0.15, 0.42]:
		for sx in [-0.70, 0.70]:
			batch.add_box("fieldstone", Vector3(sx, 0.42, sz), Vector3(0.14, 0.84, 0.18))
	# Tall bell tower + 3.0-tile verdigris spire at front (+Z)
	batch.add_box("ashlar", Vector3(0, 1.08, 0.86), Vector3(0.76, 2.16, 0.76))
	batch.add_box("timber_oak", Vector3(0, 1.86, 0.86), Vector3(0.80, 0.08, 0.80))
	batch.add_cylinder("verdigris", Vector3(0, 2.74, 0.86), 0.48, 0.02, 1.24, 8) # reaches y=3.36!
	batch.add_box("brass", Vector3(0, 3.45, 0.86), Vector3(0.035, 0.24, 0.035))
	batch.add_box("brass", Vector3(0, 3.49, 0.86), Vector3(0.16, 0.035, 0.035))
	# Arched doorway + glowing tall lancet windows
	_add_door(batch, Vector3(0, 0.04, 1.24), 1.0, true, lantern_pts)
	for sz in [-0.52, 0.12]:
		_add_window(batch, Vector3(0.66, 0.66, sz), "+x", "ashlar", false, true)
		_add_window(batch, Vector3(-0.66, 0.66, sz), "-x", "ashlar", false, true)
	# Low churchyard wall & wine banner
	_add_wattle_fence(batch, Vector3(-0.92, 0, -1.28), Vector3(0.92, 0, -1.28))
	batch.add_box("accent", Vector3(0, 1.32, 1.26), Vector3(0.22, 0.44, 0.03))
	var _r := root


func _build_tavern(batch: MeshBatch, smokes: Array[SmokePlume], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Tavern (2x3): Warm half-timbered inn, big hearth chimney, porch, outdoor tables & glowing lantern string!
	var w := 1.46
	var d := 1.72
	batch.add_box("fieldstone", Vector3(0, 0.38, -0.18), Vector3(w, 0.76, d))
	_add_framed_storey(batch, "plaster_ochre", "timber_oak", Vector3(0, 1.14, -0.18), w + 0.12, 0.76, d + 0.12, true)
	batch.add_prism_roof("roof_clay", "plaster_ochre", "timber_oak", Vector3(0, 1.52, -0.18), w + 0.12, d + 0.12, 0.86, 0.14, 0.02)
	# Generous hearth chimney
	_add_chimney(batch, Vector3(0.54, 1.56, -0.64), 1.02, "brick", smokes, root)
	# Covered timber tavern porch (+Z)
	batch.add_box("timber_oak", Vector3(-0.56, 0.38, 1.06), Vector3(0.08, 0.76, 0.08))
	batch.add_box("timber_oak", Vector3(0.56, 0.38, 1.06), Vector3(0.08, 0.76, 0.08))
	batch.add_box("roof_clay_aged", Vector3(0, 0.80, 0.90), Vector3(1.36, 0.07, 0.54), 0.0, 0.25, 0.0)
	_add_door(batch, Vector3(0, 0.04, 0.68), 1.0, true, lantern_pts)
	_add_hanging_sign(batch, Vector3(0.68, 0.96, 0.72), 1.0)
	# Warm glowing windows all around
	_add_window(batch, Vector3(-0.44, 0.48, 0.68), "+z", "accent", true)
	_add_window(batch, Vector3(0.44, 0.48, 0.68), "+z", "accent", true)
	_add_window(batch, Vector3(-0.42, 1.16, 0.74), "+z", "accent", true)
	_add_window(batch, Vector3(0.42, 1.16, 0.74), "+z", "accent", true)
	_add_window(batch, Vector3(w * 0.5 + 0.06, 1.16, -0.18), "+x", "accent", false)
	# Outdoor beer tables, benches & glowing porch lantern string
	for tx in [-0.46, 0.46]:
		batch.add_box("timber_fresh", Vector3(tx, 0.20, 1.18), Vector3(0.44, 0.05, 0.24))
		batch.add_box("timber_oak", Vector3(tx, 0.11, 1.18), Vector3(0.36, 0.18, 0.14))
	for lx in [-0.45, -0.15, 0.15, 0.45]:
		batch.add_box("lantern_glass", Vector3(lx, 0.74, 1.12), Vector3(0.065, 0.09, 0.065))
	_add_barrel(batch, Vector3(-0.82, 0.0, 0.85))
	_add_barrel(batch, Vector3(-0.82, 0.0, 0.62))


func _build_academy(batch: MeshBatch, lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Royal Academy (3x3): Ashlar colonnade hall, verdigris observatory dome, courtyard sundial!
	batch.add_box("ashlar", Vector3(0, 0.68, -0.25), Vector3(2.34, 1.36, 1.48))
	batch.add_prism_roof("roof_slate", "ashlar", "timber_oak", Vector3(0, 1.36, -0.25), 2.34, 1.48, 0.74, 0.12, 0.0)
	# Front colonnade portico
	for px in [-0.95, -0.48, 0.48, 0.95]:
		batch.add_cylinder("ashlar", Vector3(px, 0.62, 0.68), 0.085, 0.075, 1.24, 10)
	batch.add_box("ashlar", Vector3(0, 1.28, 0.62), Vector3(2.14, 0.14, 0.34))
	# Verdigris copper Observatory Dome on drum
	batch.add_cylinder("ashlar", Vector3(0, 1.92, -0.25), 0.64, 0.62, 0.56, 14)
	batch.add_dome("verdigris", Vector3(0, 2.18, -0.25), 0.62, 0.92, 7, 14)
	batch.add_cylinder("brass", Vector3(0, 2.86, -0.25), 0.025, 0.015, 0.36, 6)
	# Courtyard brass sundial
	batch.add_cylinder("ashlar", Vector3(0, 0.22, 1.08), 0.16, 0.12, 0.44, 8)
	batch.add_cylinder("brass", Vector3(0, 0.46, 1.08), 0.18, 0.18, 0.04, 10)
	_add_door(batch, Vector3(0, 0.04, 0.49), 1.0, true, lantern_pts)
	for wx in [-0.74, 0.74]:
		_add_window(batch, Vector3(wx, 0.72, 0.49), "+z", "accent", false, true)
	batch.add_box("accent", Vector3(-0.95, 0.96, 0.76), Vector3(0.16, 0.42, 0.025))
	batch.add_box("accent", Vector3(0.95, 0.96, 0.76), Vector3(0.16, 0.42, 0.025))
	var _r := root


func _build_market_stall(batch: MeshBatch, def_id: String, lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Market Stall (1x1): Timber counter, striped function-accent awning, visible goods!
	batch.add_box("timber_fresh", Vector3(0, 0.22, 0.04), Vector3(0.74, 0.38, 0.44))
	for sx in [-0.34, 0.34]:
		batch.add_box("timber_oak", Vector3(sx, 0.46, -0.18), Vector3(0.055, 0.92, 0.055))
		batch.add_box("timber_oak", Vector3(sx, 0.38, 0.24), Vector3(0.055, 0.74, 0.055))
	# Striped accent + cream awning
	batch.add_box("accent", Vector3(-0.18, 0.84, 0.05), Vector3(0.42, 0.04, 0.64), 0.0, 0.24, 0.0)
	batch.add_box("canvas", Vector3(0.18, 0.84, 0.05), Vector3(0.42, 0.04, 0.64), 0.0, 0.24, 0.0)
	# Visible wares on counter
	var ware_key := "col:#4FA3A1" if def_id == "food_stall" else ("col:#3F5F8C" if def_id == "cloth_stall" else "salt_pile")
	for wx in [-0.20, 0.0, 0.20]:
		batch.add_box(ware_key, Vector3(wx, 0.46, 0.04), Vector3(0.16, 0.12, 0.22))
	batch.add_box("lantern_glass", Vector3(0.32, 0.68, 0.26), Vector3(0.06, 0.08, 0.06))
	lantern_pts.append(Vector3(0.32, 0.68, 0.28))
	var _r := root


# ---------------------------------------------------------------------------
# 4. GATHERING, FARMING & PRODUCTION WORKSHOPS (Each with unique silhouette!)
# ---------------------------------------------------------------------------

func _build_woodcutter(batch: MeshBatch, smokes: Array[SmokePlume], root: Node3D) -> void:
	## Woodcutter's Hut (2x2): Log cabin + sawhorse + tall log stack + stumps!
	batch.add_box("fieldstone", Vector3(-0.24, 0.08, -0.22), Vector3(1.12, 0.16, 1.04))
	_add_framed_storey(batch, "log_wall", "timber_oak", Vector3(-0.24, 0.46, -0.22), 1.08, 0.62, 1.00, false)
	batch.add_prism_roof("roof_shingle", "log_wall", "timber_oak", Vector3(-0.24, 0.77, -0.22), 1.08, 1.00, 0.62, 0.12, 0.02)
	_add_chimney(batch, Vector3(-0.56, 0.78, -0.45), 0.68, "fieldstone", smokes, root)
	_add_door(batch, Vector3(-0.24, 0.04, 0.28), 1.0, false, [])
	_add_hanging_sign(batch, Vector3(0.32, 0.62, 0.28), 1.0)
	# Tall log stack & chopping stump in yard
	for row in range(3):
		for k in range(3 - row):
			batch.add_cylinder("timber_fresh", Vector3(0.56 + float(k) * 0.14 + float(row) * 0.07, 0.08 + float(row) * 0.12, -0.18), 0.065, 0.065, 0.72, 7)
	batch.add_cylinder("timber_oak", Vector3(0.52, 0.14, 0.54), 0.14, 0.13, 0.28, 8)
	batch.add_box("iron", Vector3(0.55, 0.30, 0.54), Vector3(0.03, 0.14, 0.10), 0.4, 0.0, 0.25) # axe stuck in stump


func _build_stonemason(batch: MeshBatch, root: Node3D) -> void:
	## Stonemason (2x2): Open timber shed + A-frame block hoist + cut ashlar blocks!
	batch.add_box("fieldstone", Vector3(-0.36, 0.34, -0.34), Vector3(0.96, 0.68, 0.88))
	batch.add_prism_roof("roof_slate", "fieldstone", "timber_oak", Vector3(-0.36, 0.68, -0.34), 0.96, 0.88, 0.54, 0.11, 0.02)
	_add_hanging_sign(batch, Vector3(0.14, 0.56, 0.10), 1.0)
	# Signature tall wooden A-frame block hoist
	batch.add_box("timber_oak", Vector3(0.28, 0.68, 0.32), Vector3(0.08, 1.38, 0.08), 0.0, 0.0, -0.24)
	batch.add_box("timber_oak", Vector3(0.84, 0.68, 0.32), Vector3(0.08, 1.38, 0.08), 0.0, 0.0, 0.24)
	batch.add_box("timber_oak", Vector3(0.56, 1.30, 0.32), Vector3(0.26, 0.09, 0.09))
	batch.add_cylinder("iron", Vector3(0.56, 0.92, 0.32), 0.015, 0.015, 0.74, 6)
	batch.add_box("ashlar", Vector3(0.56, 0.52, 0.32), Vector3(0.32, 0.26, 0.26)) # suspended block!
	# Cut stone blocks stacked in yard
	batch.add_box("ashlar", Vector3(-0.42, 0.14, 0.54), Vector3(0.36, 0.28, 0.28), 0.12)
	batch.add_box("fieldstone", Vector3(-0.04, 0.12, 0.64), Vector3(0.28, 0.24, 0.26), -0.2)
	var _r := root


func _build_fisher(batch: MeshBatch, lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Fisher's Hut (2x2): Timber jetty on pilings, weathered plank hut, drying net racks, rowboat on slip!
	# Tarred pier pilings + plank deck
	batch.add_box("timber_silver", Vector3(0, 0.12, 0.28), Vector3(1.88, 0.10, 1.24))
	for px in [-0.78, 0.0, 0.78]:
		for pz in [-0.18, 0.78]:
			batch.add_cylinder("timber_tarred", Vector3(px, -0.18, pz), 0.055, 0.06, 0.66, 6)
	# Compact fisherman's timber hut (weathered boards + wood shingle roof, NEVER candy blue!)
	_add_framed_storey(batch, "timber_silver", "timber_oak", Vector3(-0.34, 0.52, -0.26), 1.04, 0.68, 0.96, false)
	batch.add_prism_roof("roof_shingle", "timber_silver", "timber_oak", Vector3(-0.34, 0.86, -0.26), 1.04, 0.96, 0.56, 0.11, 0.02)
	_add_door(batch, Vector3(-0.34, 0.16, 0.22), 1.0, true, lantern_pts)
	_add_hanging_sign(batch, Vector3(0.20, 0.64, 0.22), 1.0)
	# Drying fish net racks (signature!)
	batch.add_box("timber_oak", Vector3(0.56, 0.54, -0.35), Vector3(0.05, 0.86, 0.05))
	batch.add_box("timber_oak", Vector3(0.56, 0.54, 0.28), Vector3(0.05, 0.86, 0.05))
	batch.add_box("timber_oak", Vector3(0.56, 0.92, -0.04), Vector3(0.05, 0.05, 0.70))
	batch.add_box("canvas", Vector3(0.56, 0.60, -0.04), Vector3(0.03, 0.56, 0.58)) # drying net
	# Small upturned skiff on dock edge + barrels
	batch.add_box("timber_tarred", Vector3(0.46, 0.22, 0.64), Vector3(0.32, 0.14, 0.72), 0.22)
	_add_barrel(batch, Vector3(-0.68, 0.17, 0.62))
	var _r := root


func _build_hunter(batch: MeshBatch, smokes: Array[SmokePlume], root: Node3D) -> void:
	## Hunting Lodge (2x2): Forest timber cabin, hide-stretching frames, gable antlers!
	batch.add_box("fieldstone", Vector3(-0.22, 0.08, -0.20), Vector3(1.10, 0.16, 1.02))
	_add_framed_storey(batch, "log_wall", "timber_oak", Vector3(-0.22, 0.48, -0.20), 1.06, 0.64, 0.98, false)
	batch.add_prism_roof("roof_thatch", "log_wall", "timber_oak", Vector3(-0.22, 0.80, -0.20), 1.06, 0.98, 0.64, 0.12, 0.025)
	_add_chimney(batch, Vector3(-0.52, 0.82, -0.45), 0.72, "fieldstone", smokes, root)
	_add_door(batch, Vector3(-0.22, 0.04, 0.29), 1.0, false, [])
	# Antler crest above gable door
	batch.add_box("plaster_lime", Vector3(-0.34, 0.96, 0.34), Vector3(0.24, 0.04, 0.04), 0.0, 0.0, 0.55)
	batch.add_box("plaster_lime", Vector3(-0.10, 0.96, 0.34), Vector3(0.24, 0.04, 0.04), 0.0, 0.0, -0.55)
	# Hide-stretching wooden frame in yard
	batch.add_box("timber_oak", Vector3(0.56, 0.36, 0.22), Vector3(0.05, 0.68, 0.56), 0.25)
	batch.add_box("timber_fresh", Vector3(0.56, 0.38, 0.22), Vector3(0.03, 0.44, 0.38), 0.25)
	_add_hanging_sign(batch, Vector3(0.32, 0.62, 0.29), 1.0)


func _build_sheep_farm(batch: MeshBatch, root: Node3D) -> void:
	## Sheep Farm (3x2): Timber barn + wattle hurdle fold + golden hay rick!
	# Timber barn on west side
	batch.add_box("fieldstone", Vector3(-0.78, 0.10, -0.10), Vector3(1.18, 0.20, 1.38))
	_add_framed_storey(batch, "plaster_aged", "timber_oak", Vector3(-0.78, 0.54, -0.10), 1.14, 0.68, 1.34, true)
	batch.add_prism_roof("roof_thatch", "plaster_aged", "timber_oak", Vector3(-0.78, 0.88, -0.10), 1.14, 1.34, 0.68, 0.12, 0.025)
	_add_door(batch, Vector3(-0.78, 0.06, 0.58), 1.0, false, [])
	_add_hanging_sign(batch, Vector3(-0.20, 0.70, 0.58), 1.0)
	# Wattle sheep fold on east side
	_add_wattle_fence(batch, Vector3(-0.10, 0, -0.78), Vector3(1.32, 0, -0.78))
	_add_wattle_fence(batch, Vector3(1.32, 0, -0.78), Vector3(1.32, 0, 0.78))
	_add_wattle_fence(batch, Vector3(1.32, 0, 0.78), Vector3(-0.10, 0, 0.78))
	# Rounded golden hay rick
	batch.add_cylinder("straw", Vector3(0.95, 0.22, -0.35), 0.34, 0.26, 0.44, 10)
	batch.add_dome("straw", Vector3(0.95, 0.42, -0.35), 0.28, 0.95, 5, 10)
	var _r := root


func _build_weaver(batch: MeshBatch, animators: Array[Dictionary], root: Node3D) -> void:
	## Weaver's Hut (2x2): Half-timbered workshop, long north window, fluttering dyed cloth lines (woad blue)!
	batch.add_box("fieldstone", Vector3(-0.18, 0.10, -0.22), Vector3(1.24, 0.20, 1.04))
	_add_framed_storey(batch, "plaster_lime", "timber_oak", Vector3(-0.18, 0.56, -0.22), 1.22, 0.72, 1.02, true)
	batch.add_prism_roof("roof_clay_aged", "plaster_lime", "timber_oak", Vector3(-0.18, 0.92, -0.22), 1.22, 1.02, 0.68, 0.12, 0.02)
	# Wide north craft window
	batch.add_box("window", Vector3(-0.18, 0.58, 0.30), Vector3(0.62, 0.28, 0.03))
	_add_door(batch, Vector3(0.32, 0.06, 0.29), 1.0, false, [])
	_add_hanging_sign(batch, Vector3(-0.72, 0.74, 0.30), 1.0)
	# Dyed cloth drying lines in yard (swaying!)
	batch.add_box("timber_oak", Vector3(-0.72, 0.42, 0.68), Vector3(0.05, 0.84, 0.05))
	batch.add_box("timber_oak", Vector3(0.72, 0.42, 0.68), Vector3(0.05, 0.84, 0.05))
	var line_node := Node3D.new()
	line_node.position = Vector3(0, 0.78, 0.68)
	var lb := MeshBatch.new()
	lb.add_box("accent", Vector3(-0.36, -0.22, 0), Vector3(0.32, 0.42, 0.025))
	lb.add_box("canvas", Vector3(0.02, -0.20, 0), Vector3(0.30, 0.38, 0.025))
	lb.add_box("col:#A8402F", Vector3(0.38, -0.22, 0), Vector3(0.30, 0.42, 0.025))
	lb.commit_to(line_node, _mat_lib, Palette.ACCENT_CRAFT)
	root.add_child(line_node)
	animators.append({ "node": line_node, "type": "sway_x", "amp": 0.14, "speed": 2.1 })


func _build_hop_farm(batch: MeshBatch, smokes: Array[SmokePlume], animators: Array[Dictionary], root: Node3D) -> void:
	## Hop Plantation (3x2): Conical oast kiln with turning white cowl + rows of tall hop poles!
	# Brick/plaster oast kiln on west side
	batch.add_cylinder("brick", Vector3(-0.85, 0.52, -0.15), 0.46, 0.40, 1.04, 10)
	batch.add_cylinder("roof_clay", Vector3(-0.85, 1.38, -0.15), 0.46, 0.12, 0.72, 10)
	# Turning white wooden oast cowl
	var cowl := Node3D.new()
	cowl.position = Vector3(-0.85, 1.76, -0.15)
	var cb := MeshBatch.new()
	cb.add_box("plaster_lime", Vector3(0.08, 0.14, 0), Vector3(0.32, 0.28, 0.22))
	cb.add_box("timber_oak", Vector3(0.28, 0.18, 0), Vector3(0.24, 0.06, 0.03)) # wind vane tail
	cb.commit_to(cowl, _mat_lib, Palette.ACCENT_DRINK)
	root.add_child(cowl)
	animators.append({ "node": cowl, "type": "sway_y", "amp": 0.32, "speed": 0.8 })
	# Tall green hop pole trellises on east side
	for rx in [0.05, 0.55, 1.05]:
		for rz in [-0.52, 0.05, 0.58]:
			batch.add_cylinder("timber_oak", Vector3(rx, 0.58, rz), 0.032, 0.025, 1.18, 5)
			batch.add_cylinder("crop_green", Vector3(rx, 0.62, rz), 0.13, 0.08, 0.88, 6)
	var _s := smokes


func _build_brewery(batch: MeshBatch, smokes: Array[SmokePlume], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Brewery (2x2): Brick-and-timber brewhouse, gleaming copper steam vent, barrel pyramid!
	batch.add_box("brick", Vector3(-0.14, 0.44, -0.18), Vector3(1.36, 0.88, 1.18))
	_add_framed_storey(batch, "plaster_ochre", "timber_oak", Vector3(-0.14, 1.12, -0.18), 1.42, 0.48, 1.22, false)
	batch.add_prism_roof("roof_clay", "plaster_ochre", "timber_oak", Vector3(-0.14, 1.36, -0.18), 1.42, 1.22, 0.74, 0.12, 0.02)
	# Copper brew kettle vent dome
	batch.add_cylinder("brass", Vector3(0.22, 1.72, -0.15), 0.22, 0.16, 0.58, 10)
	batch.add_dome("brass", Vector3(0.22, 2.02, -0.15), 0.22, 0.85, 5, 10)
	_add_chimney(batch, Vector3(-0.56, 1.42, -0.45), 0.92, "brick", smokes, root)
	_add_door(batch, Vector3(-0.14, 0.04, 0.42), 1.0, true, lantern_pts)
	_add_hanging_sign(batch, Vector3(0.56, 0.76, 0.42), 1.0)
	# Pyramid of oak ale barrels
	_add_barrel(batch, Vector3(-0.54, 0.0, 0.68))
	_add_barrel(batch, Vector3(-0.32, 0.0, 0.68))
	_add_barrel(batch, Vector3(-0.43, 0.24, 0.68))


func _build_charcoal_burner(batch: MeshBatch, smokes: Array[SmokePlume], root: Node3D) -> void:
	## Charcoal Burner (2x2): Smoking earth clamp mound + timber ricks + dark charcoal sacks!
	batch.add_dome("coal_dark", Vector3(-0.15, 0.04, -0.10), 0.78, 0.92, 6, 12)
	batch.add_cylinder("dirt", Vector3(-0.15, 0.22, -0.10), 0.82, 0.56, 0.44, 12)
	var sp := SmokePlume.new()
	sp.setup(true)
	sp.position = Vector3(-0.15, 0.80, -0.10)
	root.add_child(sp)
	smokes.append(sp)
	_add_woodpile(batch, Vector3(0.58, 0.0, 0.42), 0.35)
	_add_woodpile(batch, Vector3(-0.68, 0.0, 0.58), -0.25)


func _build_ore_mine(batch: MeshBatch, animators: Array[Dictionary], root: Node3D) -> void:
	## Iron Ore Mine (2x2): Tall timber headframe + turning winding wheel + rails & ore cart!
	# Timber shaft house + tall A-frame headframe
	batch.add_box("fieldstone", Vector3(-0.28, 0.34, -0.28), Vector3(0.96, 0.68, 0.92))
	batch.add_prism_roof("roof_shingle", "timber_oak", "timber_oak", Vector3(-0.28, 0.68, -0.28), 0.96, 0.92, 0.48, 0.10, 0.0)
	# Signature headframe tower
	for sx in [0.16, 0.64]:
		batch.add_box("timber_oak", Vector3(sx, 0.92, -0.24), Vector3(0.09, 1.84, 0.09))
		batch.add_box("timber_oak", Vector3(sx, 0.86, 0.16), Vector3(0.08, 1.72, 0.08), 0.0, -0.26, 0.0)
	batch.add_box("timber_oak", Vector3(0.40, 1.78, -0.18), Vector3(0.64, 0.10, 0.22))
	# Spinning iron winding wheel
	var wheel := Node3D.new()
	wheel.position = Vector3(0.40, 1.56, -0.18)
	var wb := MeshBatch.new()
	wb.add_cylinder("iron", Vector3.ZERO, 0.32, 0.32, 0.06, 12)
	wb.add_box("timber_oak", Vector3.ZERO, Vector3(0.60, 0.05, 0.08))
	wb.add_box("timber_oak", Vector3.ZERO, Vector3(0.05, 0.60, 0.08))
	wb.commit_to(wheel, _mat_lib, Palette.ACCENT_MINING)
	wheel.rotation.x = PI * 0.5
	root.add_child(wheel)
	animators.append({ "node": wheel, "type": "spin_y", "speed": 1.6 })
	# Mine rails & iron-laden ore cart
	batch.add_box("iron", Vector3(-0.18, 0.03, 0.58), Vector3(1.25, 0.04, 0.04))
	batch.add_box("iron", Vector3(-0.18, 0.03, 0.78), Vector3(1.25, 0.04, 0.04))
	batch.add_box("timber_tarred", Vector3(0.18, 0.24, 0.68), Vector3(0.44, 0.28, 0.30))
	batch.add_box("brick_dark", Vector3(0.18, 0.39, 0.68), Vector3(0.34, 0.14, 0.22)) # ore mound


func _build_salt_mine(batch: MeshBatch, animators: Array[Dictionary], root: Node3D) -> void:
	## Salt Mine (2x2): Rocking timber brine pump beam + salt dome + brine troughs!
	batch.add_box("timber_oak", Vector3(-0.42, 0.44, -0.25), Vector3(0.88, 0.88, 0.88))
	batch.add_prism_roof("roof_shingle", "timber_oak", "timber_oak", Vector3(-0.42, 0.88, -0.25), 0.88, 0.88, 0.52, 0.10, 0.0)
	# Brine pump frame + animated rocker beam
	batch.add_box("timber_oak", Vector3(0.42, 0.62, -0.10), Vector3(0.12, 1.24, 0.12))
	var rocker := Node3D.new()
	rocker.position = Vector3(0.42, 1.20, -0.10)
	var rb := MeshBatch.new()
	rb.add_box("timber_fresh", Vector3(0, 0, 0), Vector3(0.10, 0.10, 1.22))
	rb.add_cylinder("iron", Vector3(0, -0.45, 0.52), 0.025, 0.025, 0.90, 6)
	rb.commit_to(rocker, _mat_lib, Palette.ACCENT_MINING)
	root.add_child(rocker)
	animators.append({ "node": rocker, "type": "sway_x", "amp": 0.26, "speed": 1.8 })
	# White salt cone & timber brine trough
	batch.add_cylinder("salt_pile", Vector3(-0.42, 0.24, 0.58), 0.34, 0.06, 0.48, 8)
	batch.add_box("timber_tarred", Vector3(0.42, 0.14, 0.46), Vector3(0.36, 0.22, 0.68))


func _build_salt_works(batch: MeshBatch, smokes: Array[SmokePlume], root: Node3D) -> void:
	## Salt Works (2x2): Boiling house + steaming evaporation pans + white salt pyramids!
	batch.add_box("fieldstone", Vector3(-0.24, 0.36, -0.32), Vector3(1.18, 0.72, 0.88))
	batch.add_prism_roof("roof_clay_aged", "fieldstone", "timber_oak", Vector3(-0.24, 0.72, -0.32), 1.18, 0.88, 0.56, 0.11, 0.0)
	_add_chimney(batch, Vector3(-0.56, 0.76, -0.52), 0.96, "brick", smokes, root)
	# Row of iron evaporation pans + white salt cones
	for px in [-0.45, 0.15]:
		batch.add_box("iron", Vector3(px, 0.12, 0.48), Vector3(0.48, 0.18, 0.52))
		batch.add_box("salt_pile", Vector3(px, 0.22, 0.48), Vector3(0.40, 0.06, 0.44))
	batch.add_cylinder("salt_pile", Vector3(0.66, 0.22, 0.46), 0.26, 0.04, 0.44, 8)


func _build_forge_or_smelter(batch: MeshBatch, is_metal_forge: bool, smokes: Array[SmokePlume], root: Node3D) -> void:
	## Ore Smelter (2x2) / Metal Forge (3x2): Squat stone stack(s), glowing furnace mouth, slag & coal!
	var w := 1.88 if is_metal_forge else 1.24
	batch.add_box("fieldstone", Vector3(-0.10, 0.46, -0.18), Vector3(w, 0.92, 1.16))
	batch.add_prism_roof("roof_slate", "fieldstone", "timber_oak", Vector3(-0.10, 0.92, -0.18), w, 1.16, 0.64, 0.12, 0.0)
	# Glowing open furnace mouth!
	batch.add_box("brick_dark", Vector3(-0.10, 0.30, 0.42), Vector3(0.56, 0.52, 0.14))
	batch.add_box("ember_glow", Vector3(-0.10, 0.24, 0.49), Vector3(0.36, 0.30, 0.05))
	# Tall brick smelter stack(s)
	_add_chimney(batch, Vector3(-0.48, 0.96, -0.35), 1.38, "brick_dark", smokes, root, true)
	if is_metal_forge:
		_add_chimney(batch, Vector3(0.38, 0.96, -0.35), 1.52, "brick_dark", smokes, root, true)
		batch.add_box("iron", Vector3(0.84, 0.16, 0.48), Vector3(0.42, 0.14, 0.26)) # steel bar stock
	batch.add_dome("coal_dark", Vector3(-0.62, 0.04, 0.62), 0.34, 0.72, 5, 8)
	_add_hanging_sign(batch, Vector3(w * 0.5 - 0.10, 0.76, 0.42), 1.0)


func _build_toolmaker(batch: MeshBatch, smokes: Array[SmokePlume], animators: Array[Dictionary], root: Node3D) -> void:
	## Toolmaker (2x2): Open smithy front, glowing anvil hearth, turning grindstone & tool rack!
	batch.add_box("fieldstone", Vector3(-0.22, 0.42, -0.22), Vector3(1.18, 0.84, 1.06))
	batch.add_prism_roof("roof_clay_aged", "plaster_aged", "timber_oak", Vector3(-0.22, 0.84, -0.22), 1.18, 1.06, 0.64, 0.12, 0.02)
	batch.add_box("ember_glow", Vector3(-0.22, 0.28, 0.32), Vector3(0.32, 0.24, 0.08))
	_add_chimney(batch, Vector3(-0.56, 0.90, -0.42), 1.08, "brick_dark", smokes, root, true)
	# Spinning stone grindstone in yard
	var gs := Node3D.new()
	gs.position = Vector3(0.54, 0.34, 0.36)
	var gb := MeshBatch.new()
	gb.add_cylinder("ashlar", Vector3.ZERO, 0.20, 0.20, 0.09, 10)
	gb.commit_to(gs, _mat_lib, Palette.ACCENT_MINING)
	gs.rotation.z = PI * 0.5
	root.add_child(gs)
	animators.append({ "node": gs, "type": "spin_x", "speed": 2.4 })
	batch.add_box("timber_oak", Vector3(0.54, 0.16, 0.36), Vector3(0.24, 0.32, 0.22))
	batch.add_box("iron", Vector3(-0.24, 0.22, 0.62), Vector3(0.26, 0.18, 0.14)) # anvil
	_add_hanging_sign(batch, Vector3(0.36, 0.72, 0.32), 1.0)


func _build_brickworks(batch: MeshBatch, smokes: Array[SmokePlume], root: Node3D) -> void:
	## Brickworks (2x2): Domed beehive brick kiln + neat stacked red brick pallets!
	batch.add_cylinder("brick", Vector3(-0.25, 0.44, -0.20), 0.62, 0.48, 0.88, 12)
	batch.add_dome("brick_dark", Vector3(-0.25, 0.86, -0.20), 0.49, 1.05, 6, 12)
	batch.add_box("ember_glow", Vector3(-0.25, 0.22, 0.38), Vector3(0.28, 0.32, 0.08))
	_add_chimney(batch, Vector3(-0.25, 1.16, -0.20), 0.72, "brick_dark", smokes, root, true)
	# Stacked freshly fired brick cubes
	batch.add_box("brick", Vector3(0.56, 0.18, 0.32), Vector3(0.46, 0.36, 0.36))
	batch.add_box("brick", Vector3(0.54, 0.14, -0.26), Vector3(0.42, 0.28, 0.34), 0.15)


func _build_military(batch: MeshBatch, is_archery: bool, lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Town Barracks (3x3) / Archery Range (3x2): Timber palisade, gate tower, drill yard / archery targets!
	var d := 1.42 if is_archery else 2.24
	batch.add_box("fieldstone", Vector3(-0.62, 0.56, -0.28), Vector3(1.28, 1.12, 1.18))
	batch.add_prism_roof("roof_slate", "fieldstone", "timber_oak", Vector3(-0.62, 1.12, -0.28), 1.28, 1.18, 0.68, 0.11, 0.0)
	# Gate watch turret
	batch.add_box("ashlar", Vector3(0.74, 0.88, -0.28), Vector3(0.76, 1.76, 0.76))
	batch.add_box("timber_oak", Vector3(0.74, 1.80, -0.28), Vector3(0.88, 0.24, 0.88)) # timber hoarding
	batch.add_cylinder("roof_clay_aged", Vector3(0.74, 2.22, -0.28), 0.62, 0.04, 0.64, 4)
	batch.add_box("accent", Vector3(0.74, 1.32, 0.14), Vector3(0.24, 0.48, 0.03)) # crimson banner
	_add_door(batch, Vector3(-0.62, 0.04, 0.31), 1.0, true, lantern_pts)
	if is_archery:
		# Archery butts with straw targets
		for tx in [-0.65, 0.05, 0.75]:
			batch.add_cylinder("straw", Vector3(tx, 0.36, 0.64), 0.22, 0.22, 0.12, 10)
			batch.add_box("timber_oak", Vector3(tx, 0.20, 0.72), Vector3(0.08, 0.42, 0.08))
	else:
		# Palisade yard + training pells
		_add_wattle_fence(batch, Vector3(-1.28, 0, d * 0.44), Vector3(1.28, 0, d * 0.44))
		batch.add_cylinder("timber_oak", Vector3(0.22, 0.34, 0.56), 0.08, 0.08, 0.68, 8)
		batch.add_cylinder("timber_oak", Vector3(0.68, 0.34, 0.56), 0.08, 0.08, 0.68, 8)
	var _r := root


func _build_watchtower(batch: MeshBatch, smokes: Array[SmokePlume], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Watchtower (1x1): Stone shaft + overhanging timber hoarding + glowing fire-beacon basket!
	batch.add_box("fieldstone", Vector3(0, 0.82, 0), Vector3(0.62, 1.64, 0.62))
	batch.add_box("timber_oak", Vector3(0, 1.76, 0), Vector3(0.84, 0.38, 0.84))
	batch.add_cylinder("roof_slate", Vector3(0, 2.26, 0), 0.60, 0.03, 0.64, 4)
	# Iron beacon brazier with glowing embers
	batch.add_cylinder("iron", Vector3(0.42, 1.92, 0.42), 0.10, 0.13, 0.22, 7)
	batch.add_box("ember_glow", Vector3(0.42, 2.04, 0.42), Vector3(0.14, 0.12, 0.14))
	lantern_pts.append(Vector3(0.42, 2.12, 0.42))
	batch.add_box("accent", Vector3(0, 1.22, 0.34), Vector3(0.18, 0.42, 0.03))
	var sp := SmokePlume.new()
	sp.setup(false)
	sp.position = Vector3(0.42, 2.12, 0.42)
	root.add_child(sp)
	smokes.append(sp)


func _build_retrofitted_modern(batch: MeshBatch, def_id: String, smokes: Array[SmokePlume], lantern_pts: Array[Vector3], root: Node3D) -> void:
	## Design Bible Section 10: Later eras RETROFIT the same brick/timber/ashlar town with
	## steel, glasshouses, brass cable masts & solar slates — NEVER white sci-fi boxes!
	if def_id == "data_tower":
		batch.add_box("brick", Vector3(0, 0.48, 0), Vector3(1.26, 0.96, 1.26))
		batch.add_box("steel", Vector3(0, 1.92, 0), Vector3(0.32, 1.92, 0.32))
		batch.add_cylinder("brass", Vector3(0, 3.10, 0), 0.04, 0.02, 0.72, 6)
		batch.add_box("lantern_glass", Vector3(0, 2.86, 0), Vector3(0.24, 0.14, 0.24))
		lantern_pts.append(Vector3(0, 2.90, 0))
		return
	if def_id == "aerodrome":
		# Skyport Aerodrome (3x3): Warm brick & steel-rafter airship hangar, timber apron & brass beacon tower!
		batch.add_box("brick", Vector3(-0.32, 0.56, -0.42), Vector3(1.86, 1.12, 1.48))
		batch.add_prism_roof("solar_slate", "brick", "steel", Vector3(-0.32, 1.12, -0.42), 1.86, 1.48, 0.74, 0.14, 0.0)
		batch.add_box("timber_tarred", Vector3(-0.32, 0.46, 0.34), Vector3(1.12, 0.88, 0.08))
		# Brass & timber control watch-tower with glowing harbor beacon
		batch.add_box("fieldstone", Vector3(0.92, 0.65, -0.42), Vector3(0.68, 1.30, 0.68))
		batch.add_box("window", Vector3(0.92, 1.48, -0.42), Vector3(0.58, 0.34, 0.58))
		batch.add_prism_roof("verdigris", "steel", "brass", Vector3(0.92, 1.66, -0.42), 0.74, 0.74, 0.38, 0.08, 0.0)
		batch.add_cylinder("brass", Vector3(0.92, 2.26, -0.42), 0.03, 0.02, 0.48, 6)
		batch.add_box("lantern_glass", Vector3(0.92, 2.48, -0.42), Vector3(0.16, 0.16, 0.16))
		lantern_pts.append(Vector3(0.92, 2.52, -0.42))
		# Timber & cobble landing deck apron with brass corner beacons
		batch.add_box("cobble", Vector3(0.12, 0.04, 0.84), Vector3(2.15, 0.08, 0.96))
		for lx in [-0.82, 1.06]:
			batch.add_cylinder("brass", Vector3(lx, 0.16, 1.18), 0.05, 0.04, 0.24, 6)
			batch.add_box("lantern_glass", Vector3(lx, 0.30, 1.18), Vector3(0.10, 0.10, 0.10))
		return
	var w := 1.72 if (def_id == "solar_plant" or def_id == "chip_fab") else 1.28
	batch.add_box("brick", Vector3(0, 0.44, -0.10), Vector3(w, 0.88, 1.22))
	_add_framed_storey(batch, "plaster_lime", "steel", Vector3(0, 1.16, -0.10), w + 0.06, 0.56, 1.24, false)
	batch.add_prism_roof("solar_slate", "brick", "steel", Vector3(0, 1.44, -0.10), w + 0.06, 1.24, 0.72, 0.12, 0.0)
	_add_door(batch, Vector3(0, 0.04, 0.52), 1.0, true, lantern_pts)
	_add_window(batch, Vector3(-0.42, 0.52, 0.52), "+z", "steel", false, true)
	_add_window(batch, Vector3(0.42, 0.52, 0.52), "+z", "steel", false, true)
	var _s := smokes
	var _r := root


func _build_generic_workshop(batch: MeshBatch, smokes: Array[SmokePlume], root: Node3D) -> void:
	batch.add_box("fieldstone", Vector3(0, 0.10, 0), Vector3(1.28, 0.20, 1.12))
	_add_framed_storey(batch, "plaster_aged", "timber_oak", Vector3(0, 0.56, 0), 1.24, 0.72, 1.08, true)
	batch.add_prism_roof("roof_clay", "plaster_aged", "timber_oak", Vector3(0, 0.92, 0), 1.24, 1.08, 0.68, 0.12, 0.02)
	_add_chimney(batch, Vector3(0.36, 0.96, -0.25), 0.78, "brick", smokes, root)
	_add_door(batch, Vector3(0, 0.04, 0.54), 1.0, false, [])
	_add_hanging_sign(batch, Vector3(0.56, 0.74, 0.54), 1.0)
