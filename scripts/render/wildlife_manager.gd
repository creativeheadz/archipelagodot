class_name WildlifeManager
extends Node3D
## Living island wildlife (Design Bible Section 13):
## - Grazing articulated sheep inside Sheep Farm folds
## - Circling white coastal sea gulls with flapping wings
## - Offshore rippling fish shoal rings

var _mat_lib: MaterialLibrary
var _gulls: Array[Dictionary] = []
var _sheep: Array[Dictionary] = []
var _shoals: Array[Dictionary] = []


func setup(mat_lib: MaterialLibrary) -> void:
	_mat_lib = mat_lib


func rebuild(sim: SimEngine) -> void:
	for c in get_children():
		c.queue_free()
	_gulls.clear()
	_sheep.clear()
	_shoals.clear()

	var rng := RandomNumberGenerator.new()
	rng.seed = sim.map.map_seed * 37 + 5

	# 1. Circling harbor sea gulls
	var hub := Vector2(float(sim.map.starter_hub_tile.x), float(sim.map.starter_hub_tile.y))
	for k in range(7):
		var gull := _build_gull()
		add_child(gull)
		_gulls.append({
			"node": gull,
			"center": hub + Vector2(rng.randf_range(-10.0, 12.0), rng.randf_range(-10.0, 12.0)),
			"radius": rng.randf_range(4.5, 9.5),
			"alt": rng.randf_range(5.2, 8.6),
			"angle": rng.randf_range(0.0, TAU),
			"speed": rng.randf_range(0.26, 0.42),
			"phase": rng.randf_range(0.0, TAU),
		})

	# 2. Grazing sheep in every Sheep Farm fold
	for b in sim.buildings:
		if b["def_id"] == "sheep_farm":
			spawn_sheep_for_farm(b, sim.map)

	# 3. Offshore fish shoal ripple rings
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.32; ring_mesh.outer_radius = 0.37; ring_mesh.rings = 16; ring_mesh.ring_segments = 5
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(Palette.FOAM.r, Palette.FOAM.g, Palette.FOAM.b, 0.45)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var placed_shoals := 0
	for y in range(2, sim.map.height - 2):
		for x in range(2, sim.map.width - 2):
			if sim.map.has_fish_shoal[sim.map.idx(x, y)] == 1 and placed_shoals < 28:
				var mi := MeshInstance3D.new()
				mi.mesh = ring_mesh
				mi.material_override = ring_mat
				mi.position = Vector3(float(x) + 0.5, 0.03, float(y) + 0.5)
				add_child(mi)
				_shoals.append({ "node": mi, "phase": rng.randf_range(0.0, TAU) })
				placed_shoals += 1


func spawn_sheep_for_farm(b: Dictionary, map: WorldMap) -> void:
	var c: Vector2 = b["center"]
	var yaw: float = float(b.get("yaw", 0.0))
	var fold_offset := Vector2(0.55, 0.0).rotated(-yaw)
	var fold_center := c + fold_offset
	for s in range(4):
		var sh := _build_sheep()
		var off := Vector2(cos(float(s) * 1.6) * 0.42, sin(float(s) * 1.6) * 0.42)
		var pos := fold_center + off
		sh.position = Vector3(pos.x, map.sample_height(pos.x, pos.y), pos.y)
		sh.rotation.y = float(s) * 1.5
		add_child(sh)
		_sheep.append({
			"node": sh,
			"building_id": int(b["id"]),
			"center": fold_center,
			"pos": pos,
			"target": pos,
			"timer": float(s) * 0.9,
			"phase": float(s) * 1.4,
		})


func _build_gull() -> Node3D:
	var root := Node3D.new()
	var white := StandardMaterial3D.new()
	white.albedo_color = Color("#EDE9DF")
	white.roughness = 0.85
	var wing_tip := StandardMaterial3D.new()
	wing_tip.albedo_color = Color("#586168")
	wing_tip.roughness = 0.85

	var body := MeshInstance3D.new()
	var bm := CapsuleMesh.new()
	bm.radius = 0.045; bm.height = 0.24; bm.radial_segments = 6
	body.mesh = bm
	body.material_override = white
	body.rotation.x = PI * 0.5
	root.add_child(body)

	var wl := Node3D.new()
	var wr := Node3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(0.32, 0.015, 0.085)
	var ml := MeshInstance3D.new(); ml.mesh = wm; ml.material_override = white; ml.position = Vector3(-0.16, 0, 0); wl.add_child(ml)
	var mr := MeshInstance3D.new(); mr.mesh = wm; mr.material_override = white; mr.position = Vector3(0.16, 0, 0); wr.add_child(mr)
	root.add_child(wl)
	root.add_child(wr)
	root.set_meta("wl", wl)
	root.set_meta("wr", wr)
	return root


func _build_sheep() -> Node3D:
	var root := Node3D.new()
	var wool := _mat_lib.get_mat("wool_white")
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("#3D3631")
	dark.roughness = 0.92

	var body := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.11; bm.height = 0.20; bm.radial_segments = 8; bm.rings = 5
	body.mesh = bm
	body.material_override = wool
	body.scale = Vector3(0.88, 0.82, 1.25)
	body.position = Vector3(0, 0.14, 0)
	root.add_child(body)

	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.052; hm.height = 0.10; hm.radial_segments = 7
	head.mesh = hm
	head.material_override = dark
	head.position = Vector3(0, 0.16, 0.14)
	root.add_child(head)

	var leg_m := CylinderMesh.new()
	leg_m.top_radius = 0.014; leg_m.bottom_radius = 0.012; leg_m.height = 0.11; leg_m.radial_segments = 5
	for sx in [-0.045, 0.045]:
		for sz in [-0.065, 0.065]:
			var lg := MeshInstance3D.new()
			lg.mesh = leg_m
			lg.material_override = dark
			lg.position = Vector3(sx, 0.055, sz)
			root.add_child(lg)
	root.set_meta("head", head)
	return root


func tick(dt: float, sim_time: float, map: WorldMap) -> void:
	for g in _gulls:
		g["angle"] = float(g["angle"]) + dt * float(g["speed"])
		var ang: float = float(g["angle"])
		var c: Vector2 = g["center"]
		var r: float = float(g["radius"])
		var nx := c.x + cos(ang) * r
		var nz := c.y + sin(ang) * r
		var node: Node3D = g["node"]
		node.position = Vector3(nx, float(g["alt"]) + sin(ang * 2.0) * 0.35, nz)
		node.rotation.y = -ang
		var flap := sin(sim_time * 6.5 + float(g["phase"])) * 0.42
		node.get_meta("wl").rotation.z = flap
		node.get_meta("wr").rotation.z = -flap

	for sh in _sheep:
		sh["timer"] = float(sh["timer"]) - dt
		var pos: Vector2 = sh["pos"]
		var tgt: Vector2 = sh["target"]
		var node: Node3D = sh["node"]
		if pos.distance_to(tgt) > 0.05:
			var d := (tgt - pos).normalized()
			pos += d * dt * 0.35
			sh["pos"] = pos
			node.position = Vector3(pos.x, map.sample_height(pos.x, pos.y), pos.y)
			node.rotation.y = lerp_angle(node.rotation.y, atan2(d.x, d.y), clampf(dt * 4.0, 0.0, 1.0))
			node.get_meta("head").position.y = 0.16
		else:
			# Graze downward bob
			node.get_meta("head").position.y = 0.11 + sin(sim_time * 3.2 + float(sh["phase"])) * 0.02
			if float(sh["timer"]) <= 0.0:
				sh["timer"] = 3.0 + fmod(sim_time * 1.7 + float(sh["phase"]), 3.5)
				var fc: Vector2 = sh["center"]
				var a := fmod(sim_time * 2.3 + float(sh["phase"]) * 4.1, TAU)
				sh["target"] = fc + Vector2(cos(a) * 0.48, sin(a) * 0.48)

	for r in _shoals:
		var pulse := fmod(sim_time * 0.45 + float(r["phase"]), 1.0)
		var mi: MeshInstance3D = r["node"]
		mi.scale = Vector3.ONE * lerpf(0.45, 1.65, pulse)
