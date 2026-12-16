class_name TerrainRenderer
extends Node3D
## Renders the smooth sculpted archipelago terrain (zero visible grid, zero mountain cones),
## dynamic organic road/yard splatmap, animated depth-ramped ocean, geological outcrops,
## and discoverable island secrets.

var terrain_mesh_inst: MeshInstance3D
var water_mesh_inst: MeshInstance3D
var props_root: Node3D

var terrain_mat: ShaderMaterial
var water_mat: ShaderMaterial

var _splat_img: Image
var _splat_base_img: Image
var _splat_tex: ImageTexture
var _deposit_img: Image
var _deposit_tex: ImageTexture
var _depth_img: Image
var _depth_tex: ImageTexture

var _splat_scale: int = 4 # Always 4x4 texels/tile (even 320x240 = 1280x960 = 4.9MB) so roads stay crisp!
var _map: WorldMap
var _mat_lib: MaterialLibrary


func setup(map: WorldMap, mat_lib: MaterialLibrary) -> void:
	_map = map
	_mat_lib = mat_lib
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = load("res://shaders/terrain.gdshader")
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://shaders/water.gdshader")

	terrain_mesh_inst = MeshInstance3D.new()
	terrain_mesh_inst.name = "TerrainMesh"
	terrain_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(terrain_mesh_inst)

	water_mesh_inst = MeshInstance3D.new()
	water_mesh_inst.name = "OceanMesh"
	water_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_mesh_inst)

	props_root = Node3D.new()
	props_root.name = "GeologyAndSecrets"
	add_child(props_root)

	rebuild_all(map)


func rebuild_all(map: WorldMap) -> void:
	_map = map
	_build_terrain_mesh()
	_build_ocean_mesh()
	_build_depth_texture()
	_build_deposit_texture()
	_rebuild_splat_forest_base()
	refresh_splat_texture()
	_rebuild_geology_and_secrets()


func update_wind(wind_dir: Vector2, knots: float) -> void:
	if water_mat != null:
		water_mat.set_shader_parameter("wind_dir", wind_dir)
		water_mat.set_shader_parameter("wind_strength", clampf(knots / 12.0, 0.5, 1.8))


func _build_terrain_mesh() -> void:
	# Adapt subdivision for large maps (Grand 256x192 & Continental 320x240) so mesh stays fast & sleek
	var sub := 2 if _map.width <= 144 else 1
	var vx_count := _map.width * sub + 1
	var vz_count := _map.height * sub + 1
	var step := 1.0 / float(sub)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(vx_count * vz_count)
	norms.resize(vx_count * vz_count)

	for iz in range(vz_count):
		var wz := float(iz) * step
		for ix in range(vx_count):
			var wx := float(ix) * step
			var wy := _map.sample_height(wx, wz)
			var vi := iz * vx_count + ix
			verts[vi] = Vector3(wx, wy, wz)
			norms[vi] = _map.sample_normal(wx, wz)

	for iz in range(vz_count - 1):
		for ix in range(vx_count - 1):
			var i00 := iz * vx_count + ix
			var i10 := i00 + 1
			var i01 := i00 + vx_count
			var i11 := i01 + 1

			st.set_normal(norms[i00]); st.add_vertex(verts[i00])
			st.set_normal(norms[i10]); st.add_vertex(verts[i10])
			st.set_normal(norms[i11]); st.add_vertex(verts[i11])

			st.set_normal(norms[i00]); st.add_vertex(verts[i00])
			st.set_normal(norms[i11]); st.add_vertex(verts[i11])
			st.set_normal(norms[i01]); st.add_vertex(verts[i01])

	var mesh := st.commit()
	terrain_mesh_inst.mesh = mesh
	terrain_mat.set_shader_parameter("map_size", Vector2(float(_map.width), float(_map.height)))
	terrain_mesh_inst.material_override = terrain_mat


func _build_ocean_mesh() -> void:
	# Large subdivided sea extending well beyond the islands into the aerial fog horizon
	var pad := 75.0
	var min_x := -pad
	var max_x := float(_map.width) + pad
	var min_z := -pad
	var max_z := float(_map.height) + pad
	var segs_x := 110
	var segs_z := 90

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(segs_z):
		var z0 := lerpf(min_z, max_z, float(iz) / float(segs_z))
		var z1 := lerpf(min_z, max_z, float(iz + 1) / float(segs_z))
		for ix in range(segs_x):
			var x0 := lerpf(min_x, max_x, float(ix) / float(segs_x))
			var x1 := lerpf(min_x, max_x, float(ix + 1) / float(segs_x))
			var v00 := Vector3(x0, 0.0, z0)
			var v10 := Vector3(x1, 0.0, z0)
			var v01 := Vector3(x0, 0.0, z1)
			var v11 := Vector3(x1, 0.0, z1)
			st.set_normal(Vector3.UP); st.add_vertex(v00)
			st.set_normal(Vector3.UP); st.add_vertex(v10)
			st.set_normal(Vector3.UP); st.add_vertex(v11)
			st.set_normal(Vector3.UP); st.add_vertex(v00)
			st.set_normal(Vector3.UP); st.add_vertex(v11)
			st.set_normal(Vector3.UP); st.add_vertex(v01)

	water_mesh_inst.mesh = st.commit()
	water_mat.set_shader_parameter("map_size", Vector2(float(_map.width), float(_map.height)))
	water_mesh_inst.material_override = water_mat


func _build_depth_texture() -> void:
	var scale := 2 if _map.width <= 144 else 1
	var inv_s := 1.0 / float(scale)
	var w := _map.width * scale
	var h := _map.height * scale
	_depth_img = Image.create(w, h, false, Image.FORMAT_RF)
	for py in range(h):
		var wz := (float(py) + 0.5) * inv_s
		for px in range(w):
			var wx := (float(px) + 0.5) * inv_s
			var elev := _map.sample_height(wx, wz)
			var enc := clampf((elev + 2.6) / 6.6, 0.0, 1.0)
			_depth_img.set_pixel(px, py, Color(enc, 0.0, 0.0, 1.0))
	_depth_tex = ImageTexture.create_from_image(_depth_img)
	water_mat.set_shader_parameter("depth_tex", _depth_tex)


func _build_deposit_texture() -> void:
	var w := _map.width
	var h := _map.height
	_deposit_img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var i := _map.idx(x, y)
			var t := _map.terrain[i]
			var r := 1.0 if t == WorldMap.Terrain.STONE_DEPOSIT else 0.0
			var g := 1.0 if t == WorldMap.Terrain.IRON_DEPOSIT else 0.0
			var b := 1.0 if t == WorldMap.Terrain.SALT_DEPOSIT else 0.0
			var a := 1.0 if _map.explored[i] == 1 else 0.0
			_deposit_img.set_pixel(x, y, Color(r, g, b, a))
	_deposit_tex = ImageTexture.create_from_image(_deposit_img)
	terrain_mat.set_shader_parameter("deposit_tex", _deposit_tex)


func refresh_explored_texture() -> void:
	if _deposit_img == null:
		return
	for y in range(_map.height):
		for x in range(_map.width):
			var i := _map.idx(x, y)
			var c := _deposit_img.get_pixel(x, y)
			var a := 1.0 if _map.explored[i] == 1 else 0.0
			if absf(c.a - a) > 0.05:
				_deposit_img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	_deposit_tex.update(_deposit_img)


func _rebuild_splat_forest_base() -> void:
	## Pre-bakes soft forest floor shading (alpha channel) once per world so road/building repaints take <3ms!
	_splat_scale = 4
	var sc := _splat_scale
	var w := _map.width * sc
	var h := _map.height * sc
	_splat_base_img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	_splat_base_img.fill(Color(0.0, 0.0, 0.0, 0.0))
	for ty in range(_map.height):
		for tx in range(_map.width):
			var i := _map.idx(tx, ty)
			if _map.terrain[i] == WorldMap.Terrain.FOREST:
				var cx := float(tx * sc) + float(sc - 1) * 0.5
				var cy := float(ty * sc) + float(sc - 1) * 0.5
				_paint_disc_into(_splat_base_img, cx, cy, 4.2, Color(0, 0, 0, 0.85))


func refresh_splat_texture() -> void:
	## Paints crisp, organic soft-edged dirt & cobbled roads, trodden building yards, and forest floor!
	_splat_scale = 4
	var sc := _splat_scale
	var w := _map.width * sc
	var h := _map.height * sc
	if _splat_base_img == null or _splat_base_img.get_width() != w or _splat_base_img.get_height() != h:
		_rebuild_splat_forest_base()
	var recreated := false
	if _splat_img == null or _splat_img.get_width() != w or _splat_img.get_height() != h:
		_splat_img = Image.create(w, h, false, Image.FORMAT_RGBA8)
		recreated = true

	_splat_img.copy_from(_splat_base_img)

	# Clear forest floor under roads & buildings + paint organic building yard wear
	for ty in range(_map.height):
		for tx in range(_map.width):
			var i := _map.idx(tx, ty)
			var t := _map.terrain[i]
			if t == WorldMap.Terrain.DEEP_WATER or t == WorldMap.Terrain.WATER:
				continue
			var wr := _map.wear[i]
			if wr > 0.05 and _map.has_road[i] == 0:
				var cx := float(tx * sc) + float(sc - 1) * 0.5
				var cy := float(ty * sc) + float(sc - 1) * 0.5
				_paint_disc_into(_splat_img, cx, cy, 3.8, Color(0, 0, wr * 0.82, 0))

	# Paint crisp, centered roads (connected tile-to-tile with smooth capsules!)
	for ty in range(_map.height):
		for tx in range(_map.width):
			var i := _map.idx(tx, ty)
			if _map.has_road[i] == 0:
				continue
			var paved := _map.road_paved[i] == 1
			var cx := float(tx * sc) + float(sc - 1) * 0.5
			var cy := float(ty * sc) + float(sc - 1) * 0.5
			var col := Color(0.0, 1.0, 0.25, 0.0) if paved else Color(1.0, 0.0, 0.25, 0.0)
			var rad := 2.55 if paved else 2.45
			_paint_disc_into(_splat_img, cx, cy, rad, col)
			for nb in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]:
				var nx: int = tx + nb.x
				var ny: int = ty + nb.y
				if _map.in_bounds(nx, ny) and _map.has_road[_map.idx(nx, ny)] == 1:
					# Only connect diagonals if neither orthogonal bridge is a building
					if nb.x != 0 and nb.y != 0:
						if _map.has_road[_map.idx(tx + nb.x, ty)] == 1 or _map.has_road[_map.idx(tx, ty + nb.y)] == 1:
							continue
					var ncx := float(nx * sc) + float(sc - 1) * 0.5
					var ncy := float(ny * sc) + float(sc - 1) * 0.5
					var nb_paved := _map.road_paved[_map.idx(nx, ny)] == 1
					var seg_col := Color(0.0, 1.0, 0.25, 0.0) if (paved and nb_paved) else Color(1.0, 0.0, 0.25, 0.0)
					_paint_capsule_into(_splat_img, Vector2(cx, cy), Vector2(ncx, ncy), rad * 0.94, seg_col)

	if recreated or _splat_tex == null:
		_splat_tex = ImageTexture.create_from_image(_splat_img)
		terrain_mat.set_shader_parameter("splat_tex", _splat_tex)
	else:
		_splat_tex.update(_splat_img)


func _paint_disc_into(img: Image, cx: float, cy: float, radius: float, add_col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var min_x := maxi(0, int(floor(cx - radius)))
	var max_x := mini(w - 1, int(ceil(cx + radius)))
	var min_y := maxi(0, int(floor(cy - radius)))
	var max_y := mini(h - 1, int(ceil(cy + radius)))
	var r2 := radius * radius
	for py in range(min_y, max_y + 1):
		var dy := float(py) - cy
		for px in range(min_x, max_x + 1):
			var dx := float(px) - cx
			var d2 := dx * dx + dy * dy
			if d2 > r2:
				continue
			var d := sqrt(d2)
			var k := smoothstep(radius, radius * 0.35, d)
			var cur := img.get_pixel(px, py)
			img.set_pixel(px, py, Color(
				maxf(cur.r, add_col.r * k),
				maxf(cur.g, add_col.g * k),
				maxf(cur.b, add_col.b * k),
				maxf(cur.a, add_col.a * k)
			))


func _paint_capsule_into(img: Image, a: Vector2, b: Vector2, radius: float, add_col: Color) -> void:
	var steps := maxi(3, int(ceil(a.distance_to(b) * 1.25)))
	for s in range(1, steps):
		var p := a.lerp(b, float(s) / float(steps))
		_paint_disc_into(img, p.x, p.y, radius, add_col)


func _rebuild_geology_and_secrets() -> void:
	for c in props_root.get_children():
		c.queue_free()

	var rng := RandomNumberGenerator.new()
	rng.seed = _map.map_seed * 13 + 7

	# Sculpted geological outcrops on deposits (Design Bible Section 11: reads as geology, not cartoon props)
	for y in range(_map.height):
		for x in range(_map.width):
			var i := _map.idx(x, y)
			var t := _map.terrain[i]
			if t == WorldMap.Terrain.STONE_DEPOSIT:
				_spawn_rock_cluster(Vector2(x + 0.5, y + 0.5), _mat_lib.get_mat("fieldstone"), rng, 1.0)
			elif t == WorldMap.Terrain.IRON_DEPOSIT:
				_spawn_rock_cluster(Vector2(x + 0.5, y + 0.5), _mat_lib.get_mat("brick_dark"), rng, 1.05)
			elif t == WorldMap.Terrain.SALT_DEPOSIT:
				_spawn_salt_crust(Vector2(x + 0.5, y + 0.5), rng)

	# Outer-island Secrets (weathered shipwreck ribs / ancient stone arch)
	for s in _map.secrets:
		var st_tile: Vector2i = s["tile"]
		var wp := Vector2(float(st_tile.x) + 0.5, float(st_tile.y) + 0.5)
		var wy := _map.sample_height(wp.x, wp.y)
		var marker := Node3D.new()
		marker.position = Vector3(wp.x, maxf(-0.08, wy), wp.y)
		if str(s["kind"]) == "shipwreck":
			# Tilted half-sunk weathered hull ribs
			var rib_mesh := BoxMesh.new()
			rib_mesh.size = Vector3(0.95, 0.35, 0.22)
			for k in range(3):
				var m := MeshInstance3D.new()
				m.mesh = rib_mesh
				m.material_override = _mat_lib.get_mat("timber_tarred")
				m.position = Vector3(float(k - 1) * 0.45, 0.12, 0.0)
				m.rotation = Vector3(0.28, 0.4, 0.35)
				marker.add_child(m)
		else:
			# Weathered stone arch ruin
			var col_m := BoxMesh.new()
			col_m.size = Vector3(0.26, 0.95, 0.26)
			for side in [-0.45, 0.45]:
				var p := MeshInstance3D.new()
				p.mesh = col_m
				p.material_override = _mat_lib.get_mat("ashlar")
				p.position = Vector3(side, 0.42, 0.0)
				marker.add_child(p)
			var lintel := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(1.22, 0.22, 0.30)
			lintel.mesh = lm
			lintel.material_override = _mat_lib.get_mat("ashlar")
			lintel.position = Vector3(0.0, 0.94, 0.0)
			marker.add_child(lintel)
		props_root.add_child(marker)


func _spawn_rock_cluster(pos: Vector2, mat: Material, rng: RandomNumberGenerator, scale_mult: float) -> void:
	var wy := _map.sample_height(pos.x, pos.y)
	var root := Node3D.new()
	root.position = Vector3(pos.x, wy - 0.08, pos.y)
	for k in range(4):
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radial_segments = 7
		sm.rings = 4
		sm.radius = rng.randf_range(0.24, 0.48) * scale_mult
		sm.height = sm.radius * rng.randf_range(1.1, 1.55)
		mi.mesh = sm
		mi.material_override = mat
		mi.position = Vector3(rng.randf_range(-0.38, 0.38), sm.height * 0.22, rng.randf_range(-0.38, 0.38))
		mi.scale = Vector3(rng.randf_range(0.85, 1.25), rng.randf_range(0.65, 1.15), rng.randf_range(0.85, 1.25))
		mi.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.0, TAU), rng.randf_range(-0.3, 0.3))
		root.add_child(mi)
	props_root.add_child(root)


func _spawn_salt_crust(pos: Vector2, rng: RandomNumberGenerator) -> void:
	var wy := _map.sample_height(pos.x, pos.y)
	var root := Node3D.new()
	root.position = Vector3(pos.x, wy - 0.04, pos.y)
	for k in range(3):
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = rng.randf_range(0.06, 0.14)
		cm.bottom_radius = rng.randf_range(0.28, 0.44)
		cm.height = rng.randf_range(0.18, 0.34)
		cm.radial_segments = 7
		mi.mesh = cm
		mi.material_override = _mat_lib.get_mat("salt_pile")
		mi.position = Vector3(rng.randf_range(-0.32, 0.32), cm.height * 0.45, rng.randf_range(-0.32, 0.32))
		root.add_child(mi)
	props_root.add_child(root)
