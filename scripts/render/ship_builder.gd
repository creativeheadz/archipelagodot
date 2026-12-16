class_name ShipBuilder
extends RefCounted
## Curved Planked Tarred-Timber Ships (Design Bible Sections 4 & 13).
## Built with parametric cross-section ribs via SurfaceTool — NEVER boxy blocks!
## Cream canvas sails that billow in the wind, faction pennant & sail stripe, brass stern lantern,
## and animated trailing water wakes.

var _mat_lib: MaterialLibrary
var _atmosphere: AtmosphereController
var _sail_shader: Shader


func setup(mat_lib: MaterialLibrary, atmosphere: AtmosphereController) -> void:
	_mat_lib = mat_lib
	_atmosphere = atmosphere
	_sail_shader = load("res://shaders/foliage_sway.gdshader")


func build_ship_node(u: Dictionary) -> Node3D:
	var prof := str(u.get("prof_id", "trade_ship"))
	var root := Node3D.new()
	root.name = "Ship_%d_%s" % [int(u.get("id", 0)), prof]

	var hull_pivot := Node3D.new()
	hull_pivot.name = "HullPivot"
	root.add_child(hull_pivot)

	match prof:
		"fishing_boat":
			_build_fishing_boat(hull_pivot)
		"troop_transport":
			_build_caravel(hull_pivot)
		_:
			_build_trade_cog(hull_pivot)

	# Trailing foam wake under stern (visible when moving)
	var wake := MeshInstance3D.new()
	wake.name = "Wake"
	var wm := PlaneMesh.new()
	wm.size = Vector2(0.75, 1.85)
	wake.mesh = wm
	var wake_mat := StandardMaterial3D.new()
	wake_mat.albedo_color = Color(Palette.FOAM.r, Palette.FOAM.g, Palette.FOAM.b, 0.42)
	wake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wake.material_override = wake_mat
	wake.position = Vector3(0, 0.04, -1.45)
	root.add_child(wake)

	# Brass selection ring on water
	var ring := MeshInstance3D.new()
	ring.name = "SelectRing"
	var rm := TorusMesh.new()
	rm.inner_radius = 1.15; rm.outer_radius = 1.28; rm.rings = 24; rm.ring_segments = 6
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Palette.UI_BRASS_BRIGHT
	rmat.emission_enabled = true
	rmat.emission = Palette.UI_BRASS_BRIGHT
	rmat.emission_energy_multiplier = 0.85
	ring.material_override = rmat
	ring.position = Vector3(0, 0.05, 0)
	ring.visible = false
	root.add_child(ring)

	root.set_meta("hull", hull_pivot)
	root.set_meta("wake", wake)
	root.set_meta("uid", int(u.get("id", 1)))
	return root


func _build_curved_hull_mesh(length: float, beam: float, depth: float, sheer: float) -> ArrayMesh:
	## Parametric lofted wooden hull with graceful pointed prow, curved belly & tucked stern!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var slices := 12
	var prof_pts := 7 # port gunwale -> bilge -> keel -> stbd bilge -> stbd gunwale

	var rings: Array = []
	for i in range(slices + 1):
		var t := float(i) / float(slices) # 0 = stern (-Z), 1 = prow (+Z)
		var z := (t - 0.5) * length
		# Beam profile: tapered gracefully to sharp prow and rounded stern
		var w_fac := pow(sin(t * PI), 0.62)
		if t < 0.25:
			w_fac = maxf(w_fac, lerpf(0.36, w_fac, t / 0.25))
		var half_w := beam * 0.5 * w_fac
		var sheer_y := (t - 0.45) * (t - 0.45) * sheer * 2.2
		var keel_y := -depth * 0.52 * sin(clampf(t, 0.04, 0.96) * PI)
		var gun_y := depth * 0.55 + sheer_y

		var ring: Array[Vector3] = []
		for j in range(prof_pts):
			var u := float(j) / float(prof_pts - 1) # 0..1 across cross-section
			var sx := (u - 0.5) * 2.0 # -1..+1
			var x := sx * half_w * (0.75 + 0.25 * (1.0 - absf(sx) * 0.25))
			var y := lerpf(keel_y, gun_y, pow(absf(sx), 1.45))
			ring.append(Vector3(x, y, z))
		rings.append(ring)

	# Loft outer hull planks
	for i in range(slices):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for j in range(prof_pts - 1):
			var p00: Vector3 = r0[j]
			var p10: Vector3 = r0[j + 1]
			var p01: Vector3 = r1[j]
			var p11: Vector3 = r1[j + 1]
			var c_bot := Color(0.68, 0.68, 0.70)
			var c_top := Color(1.0, 0.98, 0.95)
			var c0 := c_bot.lerp(c_top, clampf((p00.y + depth * 0.5) / depth, 0.0, 1.0))
			var c1 := c_bot.lerp(c_top, clampf((p10.y + depth * 0.5) / depth, 0.0, 1.0))
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(c0); st.add_vertex(p01)
			st.set_color(c1); st.add_vertex(p11)
			st.set_color(c0); st.add_vertex(p00)
			st.set_color(c1); st.add_vertex(p11)
			st.set_color(c1); st.add_vertex(p10)

	# Flat plank deck connecting gunwales
	for i in range(slices):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		var pl0: Vector3 = r0[0] + Vector3(0, -0.05, 0)
		var pr0: Vector3 = r0[prof_pts - 1] + Vector3(0, -0.05, 0)
		var pl1: Vector3 = r1[0] + Vector3(0, -0.05, 0)
		var pr1: Vector3 = r1[prof_pts - 1] + Vector3(0, -0.05, 0)
		st.set_color(Color(0.95, 0.90, 0.82))
		st.add_vertex(pl0); st.add_vertex(pr0); st.add_vertex(pr1)
		st.add_vertex(pl0); st.add_vertex(pr1); st.add_vertex(pl1)

	st.generate_normals()
	return st.commit()


func _build_billowing_sail(width: float, height: float, belly: float, stripe_col: Color) -> MeshInstance3D:
	## Curved wind-filled cream canvas sail with subtle faction stripe!
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg_x := 6
	var seg_y := 6
	for iy in range(seg_y):
		var v0 := float(iy) / float(seg_y)
		var v1 := float(iy + 1) / float(seg_y)
		for ix in range(seg_x):
			var u0 := float(ix) / float(seg_x)
			var u1 := float(ix + 1) / float(seg_x)
			var p00 := _sail_pt(u0, v0, width, height, belly)
			var p10 := _sail_pt(u1, v0, width, height, belly)
			var p01 := _sail_pt(u0, v1, width, height, belly)
			var p11 := _sail_pt(u1, v1, width, height, belly)
			var is_stripe := v0 > 0.32 and v0 < 0.56
			var c := stripe_col if is_stripe else Color("#EFE6D2")
			st.set_color(c); st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.set_color(c); st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()

	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var sm := ShaderMaterial.new()
	sm.shader = _sail_shader
	sm.set_shader_parameter("base_color", Color.WHITE)
	sm.set_shader_parameter("top_color", Color.WHITE)
	sm.set_shader_parameter("sway_strength", 0.045)
	sm.set_shader_parameter("sway_speed", 2.3)
	mi.material_override = sm
	return mi


func _sail_pt(u: float, v: float, w: float, h: float, belly: float) -> Vector3:
	var x := (u - 0.5) * w * (0.86 + 0.14 * sin(v * PI))
	var y := (v - 0.5) * h
	var z := sin(u * PI) * sin(v * PI) * belly
	return Vector3(x, y, z)


func _build_fishing_boat(parent: Node3D) -> void:
	# 1.45-tile long Nordic coastal fishing boat
	var hull := MeshInstance3D.new()
	hull.mesh = _build_curved_hull_mesh(1.45, 0.58, 0.34, 0.16)
	hull.material_override = _mat_lib.get_mat("timber_tarred")
	parent.add_child(hull)

	var mast := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.022; mm.bottom_radius = 0.032; mm.height = 1.22; mm.radial_segments = 7
	mast.mesh = mm
	mast.material_override = _mat_lib.get_mat("timber_oak")
	mast.position = Vector3(0, 0.68, 0.12)
	parent.add_child(mast)

	var yard := MeshInstance3D.new()
	var ym := CylinderMesh.new()
	ym.top_radius = 0.016; ym.bottom_radius = 0.018; ym.height = 0.82; ym.radial_segments = 6
	yard.mesh = ym
	yard.material_override = _mat_lib.get_mat("timber_oak")
	yard.position = Vector3(0, 1.12, 0.14)
	yard.rotation = Vector3(0.0, 0.15, PI * 0.5 - 0.18)
	parent.add_child(yard)

	var sail := _build_billowing_sail(0.76, 0.72, 0.18, Palette.ACCENT_HARBOR)
	sail.position = Vector3(0, 0.76, 0.18)
	parent.add_child(sail)

	# Fishing baskets on deck
	var basket := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.10; bm.bottom_radius = 0.08; bm.height = 0.14; bm.radial_segments = 8
	basket.mesh = bm
	basket.material_override = _mat_lib.get_mat("straw")
	basket.position = Vector3(0.08, 0.24, -0.22)
	parent.add_child(basket)


func _build_trade_cog(parent: Node3D) -> void:
	# 2.45-tile long Hanseatic Trade Cog with curved hull, raised stern castle, billowing sail & lantern!
	var hull := MeshInstance3D.new()
	hull.mesh = _build_curved_hull_mesh(2.45, 0.96, 0.54, 0.26)
	hull.material_override = _mat_lib.get_mat("timber_tarred")
	parent.add_child(hull)

	# Raised wooden stern castle & cargo crates amidships
	var stern := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.68, 0.36, 0.62)
	stern.mesh = sm
	stern.material_override = _mat_lib.get_mat("timber_oak")
	stern.position = Vector3(0, 0.44, -0.78)
	parent.add_child(stern)

	var cargo := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.42, 0.24, 0.42)
	cargo.mesh = cm
	cargo.material_override = _mat_lib.get_mat("timber_fresh")
	cargo.position = Vector3(0, 0.34, 0.32)
	parent.add_child(cargo)

	# Bowsprit & Main mast
	var mast := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.032; mm.bottom_radius = 0.052; mm.height = 2.05; mm.radial_segments = 8
	mast.mesh = mm
	mast.material_override = _mat_lib.get_mat("timber_oak")
	mast.position = Vector3(0, 1.15, 0.06)
	parent.add_child(mast)

	var bow := MeshInstance3D.new()
	var bwm := CylinderMesh.new()
	bwm.top_radius = 0.018; bwm.bottom_radius = 0.034; bwm.height = 0.95; bwm.radial_segments = 6
	bow.mesh = bwm
	bow.material_override = _mat_lib.get_mat("timber_oak")
	bow.position = Vector3(0, 0.48, 1.32)
	bow.rotation.x = 1.15
	parent.add_child(bow)

	var yard := MeshInstance3D.new()
	var ym := CylinderMesh.new()
	ym.top_radius = 0.022; ym.bottom_radius = 0.024; ym.height = 1.48; ym.radial_segments = 7
	yard.mesh = ym
	yard.material_override = _mat_lib.get_mat("timber_oak")
	yard.position = Vector3(0, 1.72, 0.12)
	yard.rotation.z = PI * 0.5
	parent.add_child(yard)

	var sail := _build_billowing_sail(1.34, 1.08, 0.30, Palette.ACCENT_HARBOR)
	sail.position = Vector3(0, 1.18, 0.16)
	parent.add_child(sail)

	# Masthead pennant
	var pen := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.02, 0.12, 0.42)
	pen.mesh = pm
	pen.material_override = _mat_lib.get_accent_mat(Palette.ACCENT_HARBOR)
	pen.position = Vector3(0, 2.15, -0.18)
	parent.add_child(pen)

	# Glowing brass stern lantern!
	var lant := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.11, 0.15, 0.11)
	lant.mesh = lm
	lant.material_override = _mat_lib.get_mat("lantern_glass")
	lant.position = Vector3(0, 0.72, -1.12)
	parent.add_child(lant)
	if _atmosphere != null:
		var omni := OmniLight3D.new()
		omni.position = Vector3(0, 0.74, -1.16)
		omni.light_color = Palette.WINDOW_GLOW
		omni.omni_range = 3.2
		omni.omni_attenuation = 1.8
		parent.add_child(omni)
		_atmosphere.register_lantern(omni)


func _build_caravel(parent: Node3D) -> void:
	# 2.85-tile long twin-masted Troop Transport Caravel
	var hull := MeshInstance3D.new()
	hull.mesh = _build_curved_hull_mesh(2.85, 1.04, 0.58, 0.30)
	hull.material_override = _mat_lib.get_mat("timber_tarred")
	parent.add_child(hull)

	var stern := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.76, 0.44, 0.76)
	stern.mesh = sm
	stern.material_override = _mat_lib.get_mat("timber_oak")
	stern.position = Vector3(0, 0.48, -0.96)
	parent.add_child(stern)

	# Two masts with billowing sails
	for cfg in [[0.42, 2.05, 1.24, 1.02], [-0.45, 1.72, 0.96, 0.82]]:
		var mz: float = cfg[0]; var mh: float = cfg[1]; var sw: float = cfg[2]; var sh: float = cfg[3]
		var mast := MeshInstance3D.new()
		var mm := CylinderMesh.new()
		mm.top_radius = 0.028; mm.bottom_radius = 0.048; mm.height = mh; mm.radial_segments = 8
		mast.mesh = mm
		mast.material_override = _mat_lib.get_mat("timber_oak")
		mast.position = Vector3(0, mh * 0.5 + 0.14, mz)
		parent.add_child(mast)
		var sail := _build_billowing_sail(sw, sh, 0.26, Palette.ACCENT_MILITARY)
		sail.position = Vector3(0, mh * 0.58 + 0.14, mz + 0.10)
		parent.add_child(sail)

	# Shields along gunwales
	for sz in [-0.28, 0.05, 0.38]:
		for sx in [-0.48, 0.48]:
			var sh := MeshInstance3D.new()
			var shm := CylinderMesh.new()
			shm.top_radius = 0.095; shm.bottom_radius = 0.095; shm.height = 0.03; shm.radial_segments = 8
			sh.mesh = shm
			sh.material_override = _mat_lib.get_accent_mat(Palette.ACCENT_MILITARY)
			sh.position = Vector3(sx, 0.42, sz)
			sh.rotation.z = PI * 0.5
			parent.add_child(sh)


func animate_ship(node: Node3D, speed_now: float, sim_time: float) -> void:
	var hull: Node3D = node.get_meta("hull")
	var wake: Node3D = node.get_meta("wake")
	var uid: int = int(node.get_meta("uid", 1))
	var t := sim_time * 1.65 + float(uid) * 1.3
	hull.position.y = sin(t) * 0.045
	hull.rotation.z = sin(t * 0.78) * 0.055
	hull.rotation.x = cos(t * 0.65) * 0.032
	wake.visible = speed_now > 0.2
	if wake.visible:
		wake.scale.z = 0.85 + 0.25 * sin(sim_time * 5.0 + float(uid))
