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
	var fac := str(u.get("faction", "player"))
	var fcol: Color = u.get("faction_color", Palette.ACCENT_HARBOR)
	var root := Node3D.new()
	root.name = "Ship_%d_%s" % [int(u.get("id", 0)), prof]

	var hull_pivot := Node3D.new()
	hull_pivot.name = "HullPivot"
	root.add_child(hull_pivot)

	match prof:
		"fishing_boat":
			_build_fishing_boat(hull_pivot, fcol)
		"troop_transport":
			_build_caravel(hull_pivot, Palette.ACCENT_MILITARY if fac == "player" else fcol)
		_:
			_build_trade_cog(hull_pivot, fcol)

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

	var ring := _make_select_ring(1.15, 1.28, 0.05)
	root.add_child(ring)
	_attach_hp_bar(root, 2.45, fac == "player")

	root.set_meta("hull", hull_pivot)
	root.set_meta("wake", wake)
	root.set_meta("uid", int(u.get("id", 1)))
	return root


func build_aircraft_node(u: Dictionary) -> Node3D:
	## Digital Age Flying Craft retrofitted in warm Lantern Diorama brass, timber, canvas & steel!
	var prof := str(u.get("prof_id", "scout_gyro"))
	var fcol: Color = u.get("faction_color", Palette.ACCENT_FAITH)
	var root := Node3D.new()
	root.name = "Air_%d_%s" % [int(u.get("id", 0)), prof]

	var body := Node3D.new()
	body.name = "AirPivot"
	root.add_child(body)
	var rotors: Array[Node3D] = []

	if prof == "cargo_airship":
		# Sky-Courier Airship: ribbed cream-canvas spindle envelope, brass bands, underslung timber gondola!
		var env_mi := MeshInstance3D.new()
		env_mi.mesh = _build_airship_envelope(3.15, 0.72, fcol)
		var env_mat := StandardMaterial3D.new()
		env_mat.albedo_color = Color.WHITE
		env_mat.vertex_color_use_as_albedo = true
		env_mat.roughness = 0.88
		env_mi.material_override = env_mat
		env_mi.position = Vector3(0.0, 0.78, 0.0)
		body.add_child(env_mi)

		# Brass stiffening hoops around the envelope
		for bz in [-0.72, 0.0, 0.72]:
			var hoop := MeshInstance3D.new()
			var hm := TorusMesh.new(); hm.inner_radius = 0.64 if bz == 0.0 else 0.56; hm.outer_radius = (0.68 if bz == 0.0 else 0.60); hm.rings = 18; hm.ring_segments = 6
			hoop.mesh = hm; hoop.material_override = _mat_lib.get_mat("brass")
			hoop.position = Vector3(0.0, 0.78, bz); hoop.rotation.x = PI * 0.5
			body.add_child(hoop)

		# Underslung timber & brass gondola with warm glowing portholes
		var gond := MeshInstance3D.new()
		var gm := BoxMesh.new(); gm.size = Vector3(0.56, 0.36, 1.38)
		gond.mesh = gm; gond.material_override = _mat_lib.get_mat("timber_oak")
		gond.position = Vector3(0.0, -0.06, 0.04)
		body.add_child(gond)
		var win := MeshInstance3D.new()
		var wm := BoxMesh.new(); wm.size = Vector3(0.59, 0.12, 0.86)
		win.mesh = wm; win.material_override = _mat_lib.get_mat("lantern_glass")
		win.position = Vector3(0.0, -0.02, 0.10)
		body.add_child(win)

		# Tail fins + stern pennant
		for ang in [0.0, PI * 0.5]:
			var fin := MeshInstance3D.new()
			var fm := BoxMesh.new(); fm.size = Vector3(0.05, 0.86, 0.62)
			fin.mesh = fm; fin.material_override = _mat_lib.get_accent_mat(fcol)
			fin.position = Vector3(0.0, 0.78, -1.25); fin.rotation.z = ang
			body.add_child(fin)

		# Twin outboard spinning brass propellers
		for sx in [-0.52, 0.52]:
			var strut := MeshInstance3D.new()
			var stm := BoxMesh.new(); stm.size = Vector3(0.46, 0.06, 0.08)
			strut.mesh = stm; strut.material_override = _mat_lib.get_mat("steel")
			strut.position = Vector3(sx * 0.62, 0.05, -0.18)
			body.add_child(strut)
			var prop := _make_rotor_hub(0.36, true)
			prop.position = Vector3(sx, 0.05, -0.26)
			body.add_child(prop)
			rotors.append(prop)
	else:
		# Recon Gyrocopter: riveted brass & tarred-timber fuselage, glazed canopy, twin tilt-rotors!
		var fuse := MeshInstance3D.new()
		var fm := BoxMesh.new(); fm.size = Vector3(0.46, 0.36, 1.18)
		fuse.mesh = fm; fuse.material_override = _mat_lib.get_mat("timber_tarred")
		fuse.position = Vector3(0.0, 0.14, 0.0)
		body.add_child(fuse)
		var nose := MeshInstance3D.new()
		var nm := SphereMesh.new(); nm.radius = 0.24; nm.height = 0.44; nm.radial_segments = 10
		nose.mesh = nm; nose.material_override = _mat_lib.get_mat("brass")
		nose.position = Vector3(0.0, 0.16, 0.52)
		body.add_child(nose)
		var canopy := MeshInstance3D.new()
		var cm := BoxMesh.new(); cm.size = Vector3(0.40, 0.20, 0.44)
		canopy.mesh = cm; canopy.material_override = _mat_lib.get_mat("lantern_glass")
		canopy.position = Vector3(0.0, 0.34, 0.24)
		body.add_child(canopy)
		var tail := MeshInstance3D.new()
		var tm := BoxMesh.new(); tm.size = Vector3(0.06, 0.36, 0.46)
		tail.mesh = tm; tail.material_override = _mat_lib.get_accent_mat(fcol)
		tail.position = Vector3(0.0, 0.32, -0.68)
		body.add_child(tail)
		# Outrigger wing + twin vertical lift rotors
		var boom := MeshInstance3D.new()
		var bm := BoxMesh.new(); bm.size = Vector3(1.52, 0.07, 0.18)
		boom.mesh = bm; boom.material_override = _mat_lib.get_mat("steel")
		boom.position = Vector3(0.0, 0.26, 0.05)
		body.add_child(boom)
		for sx in [-0.74, 0.74]:
			var r := _make_rotor_hub(0.56, false)
			r.position = Vector3(sx, 0.36, 0.05)
			body.add_child(r)
			rotors.append(r)

	var ring := _make_select_ring(0.88, 1.00, -0.15)
	root.add_child(ring)
	_attach_hp_bar(root, 1.75, true)

	root.set_meta("hull", body)
	root.set_meta("rotors", rotors)
	root.set_meta("is_airship", prof == "cargo_airship")
	root.set_meta("uid", int(u.get("id", 1)))
	return root


func _make_rotor_hub(radius: float, forward_facing: bool) -> Node3D:
	var hub := Node3D.new()
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new(); cm.top_radius = 0.06; cm.bottom_radius = 0.07; cm.height = 0.12; cm.radial_segments = 8
	cap.mesh = cm; cap.material_override = _mat_lib.get_mat("brass")
	if forward_facing: cap.rotation.x = PI * 0.5
	hub.add_child(cap)
	for b_ang in [0.0, PI * 0.5]:
		var bl := MeshInstance3D.new()
		var blm := BoxMesh.new()
		blm.size = Vector3(radius * 2.0, 0.025, 0.09) if not forward_facing else Vector3(radius * 2.0, 0.09, 0.025)
		bl.mesh = blm; bl.material_override = _mat_lib.get_mat("timber_fresh")
		if forward_facing: bl.rotation.z = b_ang
		else: bl.rotation.y = b_ang
		hub.add_child(bl)
	return hub


func _build_airship_envelope(length: float, radius: float, stripe_col: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 12
	var segs := 14
	for ir in range(rings):
		var v0 := float(ir) / float(rings)
		var v1 := float(ir + 1) / float(rings)
		var z0 := (v0 - 0.5) * length
		var z1 := (v1 - 0.5) * length
		var r0 := sin(v0 * PI) * radius
		var r1 := sin(v1 * PI) * radius
		var is_stripe := v0 > 0.36 and v0 < 0.62
		var col := stripe_col if is_stripe else Color("#DDD0B4")
		for iseg in range(segs):
			var a0 := float(iseg) / float(segs) * TAU
			var a1 := float(iseg + 1) / float(segs) * TAU
			var p00 := Vector3(cos(a0) * r0, sin(a0) * r0, z0)
			var p10 := Vector3(cos(a1) * r0, sin(a1) * r0, z0)
			var p01 := Vector3(cos(a0) * r1, sin(a0) * r1, z1)
			var p11 := Vector3(cos(a1) * r1, sin(a1) * r1, z1)
			st.set_color(col); st.add_vertex(p00); st.add_vertex(p01); st.add_vertex(p11)
			st.set_color(col); st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p10)
	st.generate_normals()
	return st.commit()


func _make_select_ring(ir: float, orad: float, ypos: float) -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	ring.name = "SelectRing"
	var rm := TorusMesh.new()
	rm.inner_radius = ir; rm.outer_radius = orad; rm.rings = 24; rm.ring_segments = 6
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Palette.UI_BRASS_BRIGHT
	rmat.emission_enabled = true
	rmat.emission = Palette.UI_BRASS_BRIGHT
	rmat.emission_energy_multiplier = 0.85
	ring.material_override = rmat
	ring.position = Vector3(0, ypos, 0)
	ring.visible = false
	return ring


func _attach_hp_bar(root: Node3D, ypos: float, is_player: bool) -> void:
	var hp_root := Node3D.new()
	hp_root.position = Vector3(0, ypos, 0)
	hp_root.visible = false
	var bg := MeshInstance3D.new()
	var bm := QuadMesh.new(); bm.size = Vector2(0.95, 0.11)
	bg.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Palette.UI_OAK_DARK; bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; bmat.no_depth_test = true
	bg.material_override = bmat
	hp_root.add_child(bg)
	var fill := MeshInstance3D.new()
	var fm := QuadMesh.new(); fm.size = Vector2(0.88, 0.07)
	fill.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Palette.UI_GOOD if is_player else Palette.UI_BAD
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; fmat.no_depth_test = true
	fill.material_override = fmat
	fill.position = Vector3(0, 0, 0.005)
	hp_root.add_child(fill)
	root.add_child(hp_root)
	root.set_meta("hp_root", hp_root)
	root.set_meta("hp_fill", fill)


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


func _build_fishing_boat(parent: Node3D, accent_col: Color) -> void:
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

	var sail := _build_billowing_sail(0.76, 0.72, 0.18, accent_col)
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


func _build_trade_cog(parent: Node3D, accent_col: Color) -> void:
	# 2.45-tile long Hanseatic Trade Cog with curved hull, raised stern castle, billowing sail & lantern!
	var hull := MeshInstance3D.new()
	hull.mesh = _build_curved_hull_mesh(2.45, 0.96, 0.54, 0.26)
	hull.material_override = _mat_lib.get_mat("timber_tarred")
	parent.add_child(hull)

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

	var sail := _build_billowing_sail(1.34, 1.08, 0.30, accent_col)
	sail.position = Vector3(0, 1.18, 0.16)
	parent.add_child(sail)

	var pen := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.02, 0.12, 0.42)
	pen.mesh = pm
	pen.material_override = _mat_lib.get_accent_mat(accent_col)
	pen.position = Vector3(0, 2.15, -0.18)
	parent.add_child(pen)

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


func _build_caravel(parent: Node3D, accent_col: Color) -> void:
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

	for cfg in [[0.42, 2.05, 1.24, 1.02], [-0.45, 1.72, 0.96, 0.82]]:
		var mz: float = cfg[0]; var mh: float = cfg[1]; var sw: float = cfg[2]; var sh: float = cfg[3]
		var mast := MeshInstance3D.new()
		var mm := CylinderMesh.new()
		mm.top_radius = 0.028; mm.bottom_radius = 0.048; mm.height = mh; mm.radial_segments = 8
		mast.mesh = mm
		mast.material_override = _mat_lib.get_mat("timber_oak")
		mast.position = Vector3(0, mh * 0.5 + 0.14, mz)
		parent.add_child(mast)
		var sail := _build_billowing_sail(sw, sh, 0.26, accent_col)
		sail.position = Vector3(0, mh * 0.58 + 0.14, mz + 0.10)
		parent.add_child(sail)

	for sz in [-0.28, 0.05, 0.38]:
		for sx in [-0.48, 0.48]:
			var sh := MeshInstance3D.new()
			var shm := CylinderMesh.new()
			shm.top_radius = 0.095; shm.bottom_radius = 0.095; shm.height = 0.03; shm.radial_segments = 8
			sh.mesh = shm
			sh.material_override = _mat_lib.get_accent_mat(accent_col)
			sh.position = Vector3(sx, 0.42, sz)
			sh.rotation.z = PI * 0.5
			parent.add_child(sh)


func animate_ship(node: Node3D, speed_now: float, sim_time: float, hp_ratio: float = 1.0) -> void:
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
	var hp_root: Node3D = node.get_meta("hp_root", null)
	if hp_root != null:
		hp_root.visible = hp_ratio < 0.995
		if hp_root.visible:
			var hp_fill: MeshInstance3D = node.get_meta("hp_fill", null)
			if hp_fill != null:
				hp_fill.scale.x = maxf(0.05, hp_ratio)


func animate_aircraft(node: Node3D, speed_now: float, sim_time: float, hp_ratio: float = 1.0) -> void:
	var body: Node3D = node.get_meta("hull")
	var uid: int = int(node.get_meta("uid", 1))
	var is_airship: bool = bool(node.get_meta("is_airship", false))
	var t := sim_time * 2.1 + float(uid) * 1.7
	body.position.y = sin(t) * (0.14 if is_airship else 0.09)
	body.rotation.x = (0.08 if speed_now > 0.5 else 0.0) + cos(t * 0.7) * 0.025
	body.rotation.z = sin(t * 0.9) * 0.04
	var rotors: Array = node.get_meta("rotors", [])
	for r in rotors:
		if is_instance_valid(r):
			if is_airship:
				(r as Node3D).rotation.z = fmod(sim_time * 18.0, TAU)
			else:
				(r as Node3D).rotation.y = fmod(sim_time * 26.0, TAU)
	var hp_root: Node3D = node.get_meta("hp_root", null)
	if hp_root != null:
		hp_root.visible = hp_ratio < 0.995
		if hp_root.visible:
			var hp_fill: MeshInstance3D = node.get_meta("hp_fill", null)
			if hp_fill != null:
				hp_fill.scale.x = maxf(0.05, hp_ratio)
