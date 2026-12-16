class_name NatureRenderer
extends Node3D
## Own procedural multi-species trees, forest-edge bushes, shoreline reeds, boulders & grass tufts.
## Strictly follows Design Bible Section 4 & Section 11:
## - Broadleaf Oak (1.2-1.8 tall, multi-lobe organic canopy + warm top-light gradient)
## - Silver Birch (slender pale trunk + airy leafy crown)
## - Northern Pine (layered drooping bough tiers in #3D5A3C, never cartoon cones)
## - Swaying gently with simulated wind via foliage_sway.gdshader.

var _mm_oak_trunk: MultiMeshInstance3D
var _mm_oak_canopy: MultiMeshInstance3D
var _mm_birch_trunk: MultiMeshInstance3D
var _mm_birch_canopy: MultiMeshInstance3D
var _mm_pine_trunk: MultiMeshInstance3D
var _mm_pine_canopy: MultiMeshInstance3D
var _mm_bushes: MultiMeshInstance3D
var _mm_reeds: MultiMeshInstance3D
var _mm_grass_tufts: MultiMeshInstance3D
var _mm_boulders: MultiMeshInstance3D

var _sway_mats: Array[ShaderMaterial] = []
var _mat_lib: MaterialLibrary


func setup(map: WorldMap, mat_lib: MaterialLibrary) -> void:
	_mat_lib = mat_lib
	_create_layers()
	rebuild(map)


func _create_layers() -> void:
	var sway_shader: Shader = load("res://shaders/foliage_sway.gdshader")

	var oak_canopy_mat := ShaderMaterial.new()
	oak_canopy_mat.shader = sway_shader
	oak_canopy_mat.set_shader_parameter("base_color", Palette.LEAF)
	oak_canopy_mat.set_shader_parameter("top_color", Palette.LEAF_LIGHT)
	oak_canopy_mat.set_shader_parameter("sway_strength", 0.055)
	_sway_mats.append(oak_canopy_mat)

	var birch_canopy_mat := ShaderMaterial.new()
	birch_canopy_mat.shader = sway_shader
	birch_canopy_mat.set_shader_parameter("base_color", Color("#6A8A44"))
	birch_canopy_mat.set_shader_parameter("top_color", Palette.SUN_MEADOW)
	birch_canopy_mat.set_shader_parameter("sway_strength", 0.075)
	_sway_mats.append(birch_canopy_mat)

	var pine_canopy_mat := ShaderMaterial.new()
	pine_canopy_mat.shader = sway_shader
	pine_canopy_mat.set_shader_parameter("base_color", Color("#2F4830"))
	pine_canopy_mat.set_shader_parameter("top_color", Palette.PINE)
	pine_canopy_mat.set_shader_parameter("sway_strength", 0.042)
	_sway_mats.append(pine_canopy_mat)

	var reed_mat := ShaderMaterial.new()
	reed_mat.shader = sway_shader
	reed_mat.set_shader_parameter("base_color", Palette.PASTURE)
	reed_mat.set_shader_parameter("top_color", Palette.STRAW)
	reed_mat.set_shader_parameter("sway_strength", 0.09)
	reed_mat.set_shader_parameter("sway_speed", 2.2)
	_sway_mats.append(reed_mat)

	var bark_oak := StandardMaterial3D.new()
	bark_oak.albedo_color = Palette.WEATHERED_OAK
	bark_oak.roughness = 0.94

	var bark_birch := StandardMaterial3D.new()
	bark_birch.albedo_color = Color("#CEC6B4")
	bark_birch.roughness = 0.90

	var bark_pine := StandardMaterial3D.new()
	bark_pine.albedo_color = Color("#4F3B2B")
	bark_pine.roughness = 0.94

	_mm_oak_trunk = _make_mm(_build_trunk_mesh(0.085, 0.048, 0.88, 0.08), bark_oak)
	_mm_oak_canopy = _make_mm(_build_broadleaf_canopy(), oak_canopy_mat)

	_mm_birch_trunk = _make_mm(_build_trunk_mesh(0.052, 0.026, 1.05, 0.06), bark_birch)
	_mm_birch_canopy = _make_mm(_build_birch_canopy(), birch_canopy_mat)

	_mm_pine_trunk = _make_mm(_build_trunk_mesh(0.072, 0.028, 1.35, 0.02), bark_pine)
	_mm_pine_canopy = _make_mm(_build_pine_canopy(), pine_canopy_mat)

	_mm_bushes = _make_mm(_build_bush_mesh(), oak_canopy_mat)
	_mm_reeds = _make_mm(_build_reed_clump_mesh(), reed_mat)
	_mm_grass_tufts = _make_mm(_build_grass_tuft_mesh(), birch_canopy_mat)
	_mm_boulders = _make_mm(_build_boulder_mesh(), _mat_lib.get_mat("fieldstone"))


func _make_mm(mesh: Mesh, mat: Material) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)
	return mmi


func update_wind(wind_dir: Vector2, knots: float) -> void:
	for sm in _sway_mats:
		sm.set_shader_parameter("wind_dir", wind_dir)
		sm.set_shader_parameter("sway_speed", 1.2 + knots * 0.05)


func rebuild(map: WorldMap) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = map.map_seed * 23 + 19

	var oak_t: Array[Transform3D] = []
	var oak_c: Array[Color] = []
	var birch_t: Array[Transform3D] = []
	var birch_c: Array[Color] = []
	var pine_t: Array[Transform3D] = []
	var pine_c: Array[Color] = []
	var bush_t: Array[Transform3D] = []
	var bush_c: Array[Color] = []
	var reed_t: Array[Transform3D] = []
	var grass_t: Array[Transform3D] = []
	var boulder_t: Array[Transform3D] = []

	for y in range(1, map.height - 1):
		for x in range(1, map.width - 1):
			var i := map.idx(x, y)
			if map.building_id[i] >= 0 or map.has_road[i] == 1:
				continue
			var t := map.terrain[i]

			if t == WorldMap.Terrain.FOREST and map.tree_felled[i] == 0:
				var species := map.tree_species[i]
				# 2-3 organic clustered trees per forest tile for lush natural woods!
				var count := 2 if rng.randf() < 0.68 else 3
				for _k in range(count):
					var wx := float(x) + rng.randf_range(0.14, 0.86)
					var wz := float(y) + rng.randf_range(0.14, 0.86)
					var wy := map.sample_height(wx, wz)
					if wy < 0.16:
						continue
					var sc := rng.randf_range(0.76, 1.26)
					var yaw := rng.randf_range(0.0, TAU)
					var tilt_x := rng.randf_range(-0.06, 0.06)
					var tilt_z := rng.randf_range(-0.06, 0.06)
					var basis := Basis.from_euler(Vector3(tilt_x, yaw, tilt_z)).scaled(Vector3(sc, sc * rng.randf_range(0.92, 1.15), sc))
					var xf := Transform3D(basis, Vector3(wx, wy - 0.05, wz))
					var tone := rng.randf_range(0.86, 1.12)
					var col := Color(tone, tone * rng.randf_range(0.95, 1.05), tone * 0.96)
					if species == 2:
						pine_t.append(xf); pine_c.append(col)
					elif species == 1:
						birch_t.append(xf); birch_c.append(col)
					else:
						oak_t.append(xf); oak_c.append(col)
				# Forest-edge underbrush
				if rng.randf() < 0.55:
					var bx := float(x) + rng.randf_range(0.1, 0.9)
					var bz := float(y) + rng.randf_range(0.1, 0.9)
					var by := map.sample_height(bx, bz)
					var bsc := rng.randf_range(0.65, 1.2)
					bush_t.append(Transform3D(Basis.from_euler(Vector3(0, rng.randf_range(0, TAU), 0)).scaled(Vector3(bsc, bsc * 0.85, bsc)), Vector3(bx, by - 0.03, bz)))
					bush_c.append(Color(rng.randf_range(0.85, 1.08), rng.randf_range(0.9, 1.05), 0.9))

			elif t == WorldMap.Terrain.GRASS and map.wear[i] < 0.25:
				# Gentle meadow grass tufts & occasional lone hedgerow shrub / boulder
				if rng.randf() < 0.42:
					var gx := float(x) + rng.randf_range(0.15, 0.85)
					var gz := float(y) + rng.randf_range(0.15, 0.85)
					var gy := map.sample_height(gx, gz)
					var gsc := rng.randf_range(0.7, 1.25)
					grass_t.append(Transform3D(Basis.from_euler(Vector3(0, rng.randf_range(0, TAU), 0)).scaled(Vector3.ONE * gsc), Vector3(gx, gy - 0.02, gz)))
				if rng.randf() < 0.045:
					var bx := float(x) + rng.randf_range(0.2, 0.8)
					var bz := float(y) + rng.randf_range(0.2, 0.8)
					var by := map.sample_height(bx, bz)
					var bsc := rng.randf_range(0.55, 0.95)
					bush_t.append(Transform3D(Basis.from_euler(Vector3(0, rng.randf_range(0, TAU), 0)).scaled(Vector3.ONE * bsc), Vector3(bx, by - 0.03, bz)))
					bush_c.append(Color(0.95, 0.98, 0.9))
				elif rng.randf() < 0.025 and map.elevation[i] > 1.1:
					var rx := float(x) + rng.randf_range(0.2, 0.8)
					var rz := float(y) + rng.randf_range(0.2, 0.8)
					var ry := map.sample_height(rx, rz)
					var rsc := rng.randf_range(0.55, 1.15)
					boulder_t.append(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0, TAU), rng.randf_range(-0.3, 0.3))).scaled(Vector3(rsc, rsc * 0.65, rsc * 0.9)), Vector3(rx, ry - 0.06, rz)))

			elif t == WorldMap.Terrain.SAND:
				var elev := map.elevation[i]
				if elev > 0.03 and elev < 0.22 and rng.randf() < 0.22:
					var rx := float(x) + rng.randf_range(0.18, 0.82)
					var rz := float(y) + rng.randf_range(0.18, 0.82)
					var ry := map.sample_height(rx, rz)
					var rsc := rng.randf_range(0.75, 1.25)
					reed_t.append(Transform3D(Basis.from_euler(Vector3(0, rng.randf_range(0, TAU), 0)).scaled(Vector3.ONE * rsc), Vector3(rx, ry - 0.02, rz)))

	_fill_mm(_mm_oak_trunk, oak_t, [])
	_fill_mm(_mm_oak_canopy, oak_t, oak_c)
	_fill_mm(_mm_birch_trunk, birch_t, [])
	_fill_mm(_mm_birch_canopy, birch_t, birch_c)
	_fill_mm(_mm_pine_trunk, pine_t, [])
	_fill_mm(_mm_pine_canopy, pine_t, pine_c)
	_fill_mm(_mm_bushes, bush_t, bush_c)
	_fill_mm(_mm_reeds, reed_t, [])
	_fill_mm(_mm_grass_tufts, grass_t, [])
	_fill_mm(_mm_boulders, boulder_t, [])


func _fill_mm(mmi: MultiMeshInstance3D, xfs: Array[Transform3D], cols: Array[Color]) -> void:
	var mm := mmi.multimesh
	mm.instance_count = xfs.size()
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])
		if i < cols.size():
			mm.set_instance_color(i, cols[i])
		else:
			mm.set_instance_color(i, Color.WHITE)


func _build_trunk_mesh(r_bot: float, r_top: float, h: float, lean: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 6
	var rings := 4
	for r in range(rings):
		var t0 := float(r) / float(rings)
		var t1 := float(r + 1) / float(rings)
		var y0 := t0 * h
		var y1 := t1 * h
		var rad0 := lerpf(r_bot, r_top, t0) * (1.28 if r == 0 else 1.0)
		var rad1 := lerpf(r_bot, r_top, t1)
		var ox0 := sin(t0 * PI) * lean
		var ox1 := sin(t1 * PI) * lean
		for s in range(segs):
			var a0 := float(s) / float(segs) * TAU
			var a1 := float(s + 1) / float(segs) * TAU
			var p00 := Vector3(ox0 + cos(a0) * rad0, y0, sin(a0) * rad0)
			var p10 := Vector3(ox0 + cos(a1) * rad0, y0, sin(a1) * rad0)
			var p01 := Vector3(ox1 + cos(a0) * rad1, y1, sin(a0) * rad1)
			var p11 := Vector3(ox1 + cos(a1) * rad1, y1, sin(a1) * rad1)
			st.set_color(Color.WHITE)
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()


func _add_lobe(st: SurfaceTool, center: Vector3, radii: Vector3, shade: float, seed_off: float) -> void:
	## Organic bumpy rounded foliage clump (never a smooth plastic sphere!)
	var rings := 6
	var segs := 10
	for r in range(rings):
		var phi0 := float(r) / float(rings) * PI - PI * 0.5
		var phi1 := float(r + 1) / float(rings) * PI - PI * 0.5
		for s in range(segs):
			var th0 := float(s) / float(segs) * TAU
			var th1 := float(s + 1) / float(segs) * TAU
			var p00 := _lobe_pt(center, radii, phi0, th0, seed_off)
			var p10 := _lobe_pt(center, radii, phi0, th1, seed_off)
			var p01 := _lobe_pt(center, radii, phi1, th0, seed_off)
			var p11 := _lobe_pt(center, radii, phi1, th1, seed_off)
			var c_bot := Color(shade * 0.80, shade * 0.82, shade * 0.84)
			var c_top := Color(shade * 1.12, shade * 1.10, shade * 1.02)
			var c0 := c_bot.lerp(c_top, clampf((phi0 + PI * 0.5) / PI, 0.0, 1.0))
			var c1 := c_bot.lerp(c_top, clampf((phi1 + PI * 0.5) / PI, 0.0, 1.0))
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(c0); st.add_vertex(p10)
			st.set_color(c1); st.add_vertex(p11)
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(c1); st.add_vertex(p11)
			st.set_color(c1); st.add_vertex(p01)


func _lobe_pt(center: Vector3, radii: Vector3, phi: float, th: float, seed_off: float) -> Vector3:
	var bump := 1.0 + 0.14 * sin(th * 3.0 + seed_off) * cos(phi * 2.0) + 0.08 * cos(th * 5.0 - seed_off)
	var cp := cos(phi)
	return center + Vector3(cp * cos(th) * radii.x, sin(phi) * radii.y, cp * sin(th) * radii.z) * bump


func _build_broadleaf_canopy() -> ArrayMesh:
	# 1.2-1.7 tiles tall broadleaf oak with 5 overlapping lumpy crown clumps
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_lobe(st, Vector3(0.02, 1.15, 0.0), Vector3(0.46, 0.36, 0.44), 1.0, 0.2)
	_add_lobe(st, Vector3(0.28, 0.96, 0.18), Vector3(0.32, 0.26, 0.30), 0.92, 1.7)
	_add_lobe(st, Vector3(-0.26, 0.98, 0.14), Vector3(0.34, 0.27, 0.31), 0.94, 3.1)
	_add_lobe(st, Vector3(0.05, 0.94, -0.28), Vector3(0.33, 0.26, 0.32), 0.88, 4.6)
	_add_lobe(st, Vector3(-0.08, 1.38, 0.06), Vector3(0.30, 0.24, 0.28), 1.08, 5.9)
	st.generate_normals()
	return st.commit()


func _build_birch_canopy() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_lobe(st, Vector3(0.04, 1.28, 0.02), Vector3(0.30, 0.34, 0.28), 1.04, 1.1)
	_add_lobe(st, Vector3(-0.16, 1.02, 0.12), Vector3(0.24, 0.24, 0.24), 0.94, 2.7)
	_add_lobe(st, Vector3(0.18, 0.95, -0.10), Vector3(0.23, 0.22, 0.22), 0.92, 4.3)
	_add_lobe(st, Vector3(0.0, 1.56, -0.02), Vector3(0.20, 0.22, 0.19), 1.10, 5.4)
	st.generate_normals()
	return st.commit()


func _build_pine_canopy() -> ArrayMesh:
	# Multi-tiered irregular boughs — NOT a single cartoon cone!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := [
		[0.48, 0.44, 0.40, 0.86],
		[0.82, 0.38, 0.38, 0.94],
		[1.14, 0.31, 0.36, 1.00],
		[1.42, 0.22, 0.34, 1.08],
		[1.64, 0.12, 0.26, 1.14],
	]
	var segs := 8
	for ti in range(tiers.size()):
		var y_base: float = tiers[ti][0]
		var r_out: float = tiers[ti][1]
		var h_tier: float = tiers[ti][2]
		var shade: float = tiers[ti][3]
		var apex := Vector3(0.0, y_base + h_tier, 0.0)
		var c_top := Color(shade * 1.08, shade * 1.08, shade * 1.0)
		var c_bot := Color(shade * 0.72, shade * 0.78, shade * 0.76)
		for s in range(segs):
			var a0 := float(s) / float(segs) * TAU + float(ti) * 0.42
			var a1 := float(s + 1) / float(segs) * TAU + float(ti) * 0.42
			var r0 := r_out * (0.86 + 0.24 * sin(float(s) * 2.3 + float(ti)))
			var r1 := r_out * (0.86 + 0.24 * sin(float(s + 1) * 2.3 + float(ti)))
			var droop0 := -0.08 * (1.0 if s % 2 == 0 else 0.4)
			var droop1 := -0.08 * (1.0 if (s + 1) % 2 == 0 else 0.4)
			var p0 := Vector3(cos(a0) * r0, y_base + droop0, sin(a0) * r0)
			var p1 := Vector3(cos(a1) * r1, y_base + droop1, sin(a1) * r1)
			st.set_color(c_top); st.add_vertex(apex)
			st.set_color(c_bot); st.add_vertex(p1)
			st.set_color(c_bot); st.add_vertex(p0)
	st.generate_normals()
	return st.commit()


func _build_bush_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_lobe(st, Vector3(0.0, 0.16, 0.0), Vector3(0.24, 0.17, 0.22), 0.94, 0.5)
	_add_lobe(st, Vector3(0.14, 0.12, 0.10), Vector3(0.16, 0.13, 0.16), 1.02, 2.4)
	_add_lobe(st, Vector3(-0.13, 0.13, -0.08), Vector3(0.17, 0.14, 0.15), 0.88, 4.1)
	st.generate_normals()
	return st.commit()


func _build_reed_clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(6):
		var a := float(k) / 6.0 * TAU
		var ox := cos(a) * 0.09
		var oz := sin(a) * 0.09
		var lean_x := cos(a) * 0.11
		var lean_z := sin(a) * 0.11
		var h := 0.34 + float(k % 3) * 0.08
		var w := 0.025
		var p0 := Vector3(ox - sin(a) * w, 0.0, oz + cos(a) * w)
		var p1 := Vector3(ox + sin(a) * w, 0.0, oz - cos(a) * w)
		var tip := Vector3(ox + lean_x, h, oz + lean_z)
		st.set_color(Color(0.82, 0.85, 0.78)); st.add_vertex(p0)
		st.set_color(Color(0.82, 0.85, 0.78)); st.add_vertex(p1)
		st.set_color(Color(1.08, 1.05, 0.92)); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()


func _build_grass_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(5):
		var a := float(k) / 5.0 * TAU + 0.3
		var ox := cos(a) * 0.05
		var oz := sin(a) * 0.05
		var h := 0.16 + float(k % 2) * 0.05
		var p0 := Vector3(ox - sin(a) * 0.025, 0.0, oz + cos(a) * 0.025)
		var p1 := Vector3(ox + sin(a) * 0.025, 0.0, oz - cos(a) * 0.025)
		var tip := Vector3(ox + cos(a) * 0.08, h, oz + sin(a) * 0.08)
		st.set_color(Color(0.85, 0.88, 0.80)); st.add_vertex(p0)
		st.set_color(Color(0.85, 0.88, 0.80)); st.add_vertex(p1)
		st.set_color(Color(1.05, 1.04, 0.92)); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()


func _build_boulder_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_lobe(st, Vector3(0.0, 0.16, 0.0), Vector3(0.32, 0.22, 0.28), 0.95, 1.9)
	st.generate_normals()
	return st.commit()
