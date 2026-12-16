class_name CharacterBuilder
extends RefCounted
## Mixamo-Compatible Skinned Skeleton3D Character Loader & Animator (Design Bible Sections 4 & 13).
## - Automatically checks res://assets/characters/mixamo/ for drop-in Mixamo .glb rigs first!
## - Uses our in-repo sculpted 20-bone Mixamo-rigged .glb archetypes (humanoid_tunic, humanoid_gown,
##   humanoid_guard) with smooth 4-bone skinning and baked Idle / Walk / Carry / Work animations.
## - Attaches trade hats, helmets, axes, halberds, shields, baskets & packs via real BoneAttachment3D.

const RIG_SCALE := 0.275 # 1.72m glTF rig * 0.275 = 0.473 tiles tall (exact Design Bible 6-heads scale!)

var _mat_lib: MaterialLibrary
var _scene_cache: Dictionary = {} # key -> PackedScene
var _mixamo_override_info: Dictionary = {} # key -> String path if overridden
var _cloth_cache: Dictionary = {}
var _skin_mats: Array[StandardMaterial3D] = []
var _boot_mat: StandardMaterial3D
var _hair_mats: Array[StandardMaterial3D] = []


func setup(mat_lib: MaterialLibrary) -> void:
	_mat_lib = mat_lib
	_skin_mats = [
		_flat(Color("#DFB895"), 0.84),
		_flat(Color("#D4A682"), 0.84),
		_flat(Color("#E6C4A4"), 0.84),
		_flat(Color("#B88966"), 0.84),
	]
	_boot_mat = _flat(Color("#3C2E24"), 0.88)
	_hair_mats = [
		_flat(Color("#4A3525"), 0.90),
		_flat(Color("#7C5A38"), 0.90),
		_flat(Color("#2B231E"), 0.90),
		_flat(Color("#9A8464"), 0.90),
		_flat(Color("#6C4128"), 0.90),
	]
	_preload_rigs()


func _preload_rigs() -> void:
	_scene_cache.clear()
	_mixamo_override_info.clear()
	var builtin := {
		"tunic": "res://assets/characters/humanoid_tunic.glb",
		"gown": "res://assets/characters/humanoid_gown.glb",
		"guard": "res://assets/characters/humanoid_guard.glb",
	}
	var mixamo_names := {
		"tunic": ["worker.glb", "townsfolk.glb", "default.glb"],
		"gown": ["gown.glb", "townsfolk.glb", "default.glb"],
		"guard": ["guard.glb", "default.glb"],
	}
	var external_dirs: Array[String] = [
		ProjectSettings.globalize_path("res://assets/characters/mixamo"),
		ProjectSettings.globalize_path("user://mixamo"),
	]
	for k in builtin.keys():
		var chosen_ps: PackedScene = null
		# 1. Check imported res://assets/characters/mixamo/ overrides first
		for fname in mixamo_names[k]:
			var res_p: String = "res://assets/characters/mixamo/" + str(fname)
			if ResourceLoader.exists(res_p):
				chosen_ps = load(res_p)
				_mixamo_override_info[k] = res_p
				break
		# 2. Check raw external .glb drop-ins via GLTFDocument (works even in AppImage!)
		if chosen_ps == null:
			for ext_dir in external_dirs:
				if not DirAccess.dir_exists_absolute(ext_dir):
					continue
				for fname in mixamo_names[k]:
					var fp: String = ext_dir.path_join(str(fname))
					if FileAccess.file_exists(fp):
						chosen_ps = _load_external_glb(fp)
						if chosen_ps != null:
							_mixamo_override_info[k] = fp
							break
				if chosen_ps != null:
					break
		# 3. Built-in 20-bone Mixamo-compatible sculpted rig
		if chosen_ps == null and ResourceLoader.exists(builtin[k]):
			chosen_ps = load(builtin[k])
		if chosen_ps != null:
			_scene_cache[k] = chosen_ps


func _load_external_glb(abs_path: String) -> PackedScene:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(abs_path, state) != OK:
		return null
	var root_n := doc.generate_scene(state)
	if root_n == null:
		return null
	var ps := PackedScene.new()
	ps.pack(root_n)
	root_n.free()
	return ps


func get_mixamo_override_summary() -> String:
	if _mixamo_override_info.is_empty():
		return "Built-in 20-bone Mixamo rigs (drop .glb into assets/characters/mixamo/ or user://mixamo/ to override)"
	var parts: Array[String] = []
	for k in _mixamo_override_info.keys():
		parts.append("%s → %s" % [k, str(_mixamo_override_info[k]).get_file()])
	return "Mixamo overrides active: " + ", ".join(parts)


func _flat(col: Color, rough: float = 0.88) -> StandardMaterial3D:
	var k := col.to_html(false) + "_" + str(int(rough * 100))
	if _cloth_cache.has(k):
		return _cloth_cache[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = 0.0
	_cloth_cache[k] = m
	return m


func build_character_node(u: Dictionary) -> Node3D:
	var root := Node3D.new()
	var uid := int(u.get("id", 1))
	var prof := str(u.get("prof_id", "townsfolk"))
	root.name = "Char_%d_%s" % [uid, prof]

	var arch := "tunic"
	if prof == "militiaman" or prof == "crossbowman" or prof == "raider":
		arch = "guard"
	elif (prof == "townsfolk" or prof == "weaver" or prof == "villager") and (uid % 2 == 1):
		arch = "gown"

	var rig_holder := Node3D.new()
	rig_holder.name = "RigHolder"
	var h_var := 0.95 + float((uid * 17) % 11) * 0.01
	rig_holder.scale = Vector3.ONE * (RIG_SCALE * h_var)
	root.add_child(rig_holder)

	var fac := str(u.get("faction", "player"))
	var tunic_mat := _flat(_tunic_color_for(prof, uid), 0.90)
	var trouser_mat := _flat(Color("#4C443B") if (uid % 2 == 0) else Color("#5A5042"), 0.92)
	var accent_col := _accent_color_for(prof, uid)
	if fac != "player" and u.has("faction_color"):
		accent_col = u["faction_color"]
	var accent_mat := _flat(accent_col, 0.86)
	var skin_mat: StandardMaterial3D = _skin_mats[uid % _skin_mats.size()]
	var hair_mat: StandardMaterial3D = _hair_mats[(uid * 3) % _hair_mats.size()]

	var anim_player: AnimationPlayer = null
	var skeleton: Skeleton3D = null
	var clip_map: Dictionary = {}
	var carry_props: Dictionary = {}

	if _scene_cache.has(arch) and _scene_cache[arch] != null:
		var inst: Node3D = (_scene_cache[arch] as PackedScene).instantiate()
		rig_holder.add_child(inst)

		for child in inst.find_children("*", "", true, false):
			if child is MeshInstance3D:
				var mi := child as MeshInstance3D
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				_apply_palette_materials(mi, skin_mat, tunic_mat, trouser_mat, _boot_mat, accent_mat, hair_mat)
			elif child is Skeleton3D:
				skeleton = child as Skeleton3D
			elif child is AnimationPlayer:
				anim_player = child as AnimationPlayer

		if anim_player != null:
			clip_map = _configure_animations(anim_player)
			var idle_clip: String = str(clip_map.get("idle", ""))
			if not idle_clip.is_empty():
				anim_player.play(idle_clip)
				anim_player.seek(fmod(float(uid) * 0.43, maxf(0.1, anim_player.current_animation_length)), true)

		if skeleton != null:
			carry_props = _attach_bone_props(skeleton, prof, arch, accent_mat)

	var cart_wheels: Array[Node3D] = []
	if prof == "market_carrier":
		cart_wheels = _attach_market_handcart(root)

	# Subtle brass selection ring underfoot
	var ring := MeshInstance3D.new()
	ring.name = "SelectRing"
	var rm := TorusMesh.new()
	rm.inner_radius = 0.20; rm.outer_radius = 0.25; rm.rings = 16; rm.ring_segments = 6
	ring.mesh = rm
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Palette.UI_BRASS_BRIGHT
	ring_mat.emission_enabled = true
	ring_mat.emission = Palette.UI_BRASS_BRIGHT
	ring_mat.emission_energy_multiplier = 0.9
	ring.material_override = ring_mat
	ring.position = Vector3(0, 0.03, 0)
	ring.visible = false
	root.add_child(ring)

	# Sleek floating HP bar (shown only when damaged)
	var hp_root := Node3D.new()
	hp_root.position = Vector3(0, 0.62, 0)
	hp_root.visible = false
	var hp_bg := MeshInstance3D.new()
	var hbm := QuadMesh.new(); hbm.size = Vector2(0.42, 0.065)
	hp_bg.mesh = hbm
	var hbmat := StandardMaterial3D.new()
	hbmat.albedo_color = Palette.UI_OAK_DARK; hbmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hbmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; hbmat.no_depth_test = true
	hp_bg.material_override = hbmat
	hp_root.add_child(hp_bg)
	var hp_fill := MeshInstance3D.new()
	var hfm := QuadMesh.new(); hfm.size = Vector2(0.38, 0.042)
	hp_fill.mesh = hfm
	var hfmat := StandardMaterial3D.new()
	hfmat.albedo_color = Palette.UI_GOOD if fac == "player" else Palette.UI_BAD
	hfmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hfmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; hfmat.no_depth_test = true
	hp_fill.material_override = hfmat
	hp_fill.position = Vector3(0, 0, 0.005)
	hp_root.add_child(hp_fill)
	root.add_child(hp_root)

	root.set_meta("anim_player", anim_player)
	root.set_meta("clip_map", clip_map)
	root.set_meta("cur_clip", "")
	root.set_meta("cart_wheels", cart_wheels)
	root.set_meta("carry_props", carry_props)
	root.set_meta("is_cart", prof == "market_carrier")
	root.set_meta("hp_root", hp_root)
	root.set_meta("hp_fill", hp_fill)
	root.set_meta("uid", uid)
	return root


func _apply_palette_materials(
	mi: MeshInstance3D,
	skin_mat: Material,
	tunic_mat: Material,
	trouser_mat: Material,
	boot_mat: Material,
	accent_mat: Material,
	hair_mat: Material
) -> void:
	if mi.mesh == null:
		return
	for s in range(mi.mesh.get_surface_count()):
		var orig := mi.mesh.surface_get_material(s)
		if orig == null:
			continue
		var rname := orig.resource_name.to_lower()
		if rname == "skin":
			mi.set_surface_override_material(s, skin_mat)
		elif rname == "tunic":
			mi.set_surface_override_material(s, tunic_mat)
		elif rname == "trousers":
			mi.set_surface_override_material(s, trouser_mat)
		elif rname == "boots":
			mi.set_surface_override_material(s, boot_mat)
		elif rname == "accent":
			mi.set_surface_override_material(s, accent_mat)
		elif rname == "hair":
			mi.set_surface_override_material(s, hair_mat)


func _configure_animations(ap: AnimationPlayer) -> Dictionary:
	## Maps both our built-in (Idle/Walk/Carry/Work) AND any Mixamo clip names cleanly!
	var map := { "idle": "", "walk": "", "carry": "", "work": "" }
	var names := ap.get_animation_list()
	for raw_name in names:
		var anim := ap.get_animation(raw_name)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR
		var low := String(raw_name).to_lower()
		if low == "idle" or low.contains("idle") or low.contains("stand"):
			map["idle"] = String(raw_name)
		elif low == "walk" or low.contains("walk") or low.contains("run"):
			map["walk"] = String(raw_name)
		elif low == "carry" or low.contains("carry") or low.contains("push"):
			map["carry"] = String(raw_name)
		elif low == "work" or low.contains("work") or low.contains("chop") or low.contains("hammer"):
			map["work"] = String(raw_name)
	# Fallbacks for single-clip Mixamo downloads (often named "mixamo_com")
	if names.size() > 0:
		var first := String(names[0])
		if map["idle"].is_empty(): map["idle"] = first
		if map["walk"].is_empty(): map["walk"] = first
		if map["carry"].is_empty(): map["carry"] = map["walk"]
		if map["work"].is_empty(): map["work"] = map["idle"]
	return map


func _find_bone_name(skel: Skeleton3D, keywords: Array[String]) -> String:
	for i in range(skel.get_bone_count()):
		var bn := skel.get_bone_name(i)
		var low := bn.to_lower()
		var all_ok := true
		for kw in keywords:
			if not low.contains(kw):
				all_ok = false
				break
		if all_ok:
			return bn
	return ""


func _make_bone_socket(skel: Skeleton3D, keywords: Array[String]) -> BoneAttachment3D:
	var bname := _find_bone_name(skel, keywords)
	if bname.is_empty():
		return null
	var ba := BoneAttachment3D.new()
	ba.bone_name = bname
	skel.add_child(ba)
	return ba


func _attach_bone_props(skel: Skeleton3D, prof: String, arch: String, accent_mat: Material) -> Dictionary:
	## All prop sizes are in 1.72m glTF rig space (scaled cleanly by RIG_SCALE!).
	var carry_props: Dictionary = {}
	var head_sock := _make_bone_socket(skel, ["head"])
	var rhand_sock := _make_bone_socket(skel, ["right", "hand"])
	var lhand_sock := _make_bone_socket(skel, ["left", "hand"])
	var chest_sock := _make_bone_socket(skel, ["spine2"])

	# --- Headgear on mixamorig_Head ---
	if head_sock != null:
		match prof:
			"militiaman", "crossbowman":
				# Steel kettle-helm with wide sloped brim
				var brim := MeshInstance3D.new()
				var bm := CylinderMesh.new()
				bm.top_radius = 0.145; bm.bottom_radius = 0.21; bm.height = 0.055; bm.radial_segments = 14
				brim.mesh = bm; brim.material_override = _mat_lib.get_mat("iron")
				brim.position = Vector3(0, 0.155, 0.005)
				head_sock.add_child(brim)
				var dome := MeshInstance3D.new()
				var dm := SphereMesh.new()
				dm.radius = 0.125; dm.height = 0.18; dm.radial_segments = 14; dm.rings = 8
				dome.mesh = dm; dome.material_override = _mat_lib.get_mat("iron")
				dome.position = Vector3(0, 0.195, 0.005)
				head_sock.add_child(dome)
			"shepherd", "hop_farmer", "villager":
				# Broad woven straw sunhat
				var brim := MeshInstance3D.new()
				var bm := CylinderMesh.new()
				bm.top_radius = 0.22; bm.bottom_radius = 0.24; bm.height = 0.025; bm.radial_segments = 14
				brim.mesh = bm; brim.material_override = _mat_lib.get_mat("straw")
				brim.position = Vector3(0, 0.175, 0.0)
				head_sock.add_child(brim)
				var crown := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.095; cm.bottom_radius = 0.12; cm.height = 0.095; cm.radial_segments = 12
				crown.mesh = cm; crown.material_override = _mat_lib.get_mat("straw")
				crown.position = Vector3(0, 0.225, 0.0)
				head_sock.add_child(crown)
			"scout", "hunter", "woodcutter", "raider":
				# Draped medieval cloth hood
				var hood := MeshInstance3D.new()
				var hm := CylinderMesh.new()
				hm.top_radius = 0.035; hm.bottom_radius = 0.145; hm.height = 0.22; hm.radial_segments = 10
				hood.mesh = hm; hood.material_override = accent_mat
				hood.position = Vector3(0, 0.19, -0.055)
				hood.rotation.x = -0.45
				head_sock.add_child(hood)
			_:
				if arch == "gown":
					# Crisp white linen wimple / coif cap
					var coif := MeshInstance3D.new()
					var cm := SphereMesh.new()
					cm.radius = 0.118; cm.height = 0.15; cm.radial_segments = 12
					coif.mesh = cm; coif.material_override = _mat_lib.get_mat("canvas")
					coif.position = Vector3(0, 0.175, -0.02)
					head_sock.add_child(coif)
				else:
					# Soft wool merchant/artisan beret
					var cap := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 0.135; cm.bottom_radius = 0.112; cm.height = 0.075; cm.radial_segments = 12
					cap.mesh = cm; cap.material_override = accent_mat
					cap.position = Vector3(0, 0.185, -0.005)
					cap.rotation.z = 0.12
					head_sock.add_child(cap)

	# --- Right-Hand Trade Tools & Weapons on mixamorig_RightHand ---
	if rhand_sock != null:
		match prof:
			"woodcutter", "villager":
				var shaft := MeshInstance3D.new()
				var sm := CylinderMesh.new()
				sm.top_radius = 0.022; sm.bottom_radius = 0.025; sm.height = 0.86; sm.radial_segments = 8
				shaft.mesh = sm; shaft.material_override = _mat_lib.get_mat("timber_oak")
				shaft.position = Vector3(0, -0.04, 0.24)
				shaft.rotation.x = 1.25
				rhand_sock.add_child(shaft)
				var blade := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.032, 0.18, 0.14)
				blade.mesh = bm; blade.material_override = _mat_lib.get_mat("iron")
				blade.position = Vector3(0, 0.34, 0.06)
				shaft.add_child(blade)
			"stonecutter", "ore_miner", "toolsmith", "smelter":
				var shaft := MeshInstance3D.new()
				var sm := CylinderMesh.new()
				sm.top_radius = 0.020; sm.bottom_radius = 0.022; sm.height = 0.62; sm.radial_segments = 8
				shaft.mesh = sm; shaft.material_override = _mat_lib.get_mat("timber_oak")
				shaft.position = Vector3(0, -0.04, 0.18)
				shaft.rotation.x = 1.20
				rhand_sock.add_child(shaft)
				var head := MeshInstance3D.new()
				var hm := BoxMesh.new()
				hm.size = Vector3(0.09, 0.11, 0.18)
				head.mesh = hm; head.material_override = _mat_lib.get_mat("iron")
				head.position = Vector3(0, 0.28, 0.0)
				shaft.add_child(head)
			"militiaman":
				# Tall steel-tipped halberd/spear held upright in right hand
				var pole := MeshInstance3D.new()
				var pm := CylinderMesh.new()
				pm.top_radius = 0.022; pm.bottom_radius = 0.026; pm.height = 2.05; pm.radial_segments = 8
				pole.mesh = pm; pole.material_override = _mat_lib.get_mat("timber_oak")
				pole.position = Vector3(0, 0.32, 0.08)
				pole.rotation.x = 0.16
				rhand_sock.add_child(pole)
				var blade := MeshInstance3D.new()
				var bm := CylinderMesh.new()
				bm.top_radius = 0.004; bm.bottom_radius = 0.055; bm.height = 0.32; bm.radial_segments = 6
				blade.mesh = bm; blade.material_override = _mat_lib.get_mat("steel")
				blade.position = Vector3(0, 1.12, 0)
				pole.add_child(blade)
				var axe := MeshInstance3D.new()
				var am := BoxMesh.new()
				am.size = Vector3(0.025, 0.18, 0.14)
				axe.mesh = am; axe.material_override = _mat_lib.get_mat("steel")
				axe.position = Vector3(0, 0.92, 0.07)
				pole.add_child(axe)
			"crossbowman":
				# Timber stock & steel-prodded crossbow
				var stock := MeshInstance3D.new()
				var stm := BoxMesh.new(); stm.size = Vector3(0.06, 0.07, 0.68)
				stock.mesh = stm; stock.material_override = _mat_lib.get_mat("timber_oak")
				stock.position = Vector3(0.0, 0.02, 0.28)
				rhand_sock.add_child(stock)
				var prod := MeshInstance3D.new()
				var prm := BoxMesh.new(); prm.size = Vector3(0.58, 0.04, 0.05)
				prod.mesh = prm; prod.material_override = _mat_lib.get_mat("steel")
				prod.position = Vector3(0.0, 0.03, 0.24)
				stock.add_child(prod)
			"raider":
				# Curved iron cutlass
				var blade := MeshInstance3D.new()
				var bm := BoxMesh.new(); bm.size = Vector3(0.035, 0.68, 0.09)
				blade.mesh = bm; blade.material_override = _mat_lib.get_mat("iron")
				blade.position = Vector3(0.0, 0.24, 0.14)
				blade.rotation.x = 0.72
				rhand_sock.add_child(blade)
			"shepherd":
				var staff := MeshInstance3D.new()
				var sm := CylinderMesh.new()
				sm.top_radius = 0.020; sm.bottom_radius = 0.022; sm.height = 1.65; sm.radial_segments = 8
				staff.mesh = sm; staff.material_override = _mat_lib.get_mat("timber_oak")
				staff.position = Vector3(0, 0.18, 0.08)
				staff.rotation.x = 0.12
				rhand_sock.add_child(staff)

	# --- Left-Hand Shield / Basket on mixamorig_LeftHand ---
	if lhand_sock != null:
		if prof == "militiaman":
			var shield := MeshInstance3D.new()
			var shm := CylinderMesh.new()
			shm.top_radius = 0.26; shm.bottom_radius = 0.26; shm.height = 0.045; shm.radial_segments = 14
			shield.mesh = shm; shield.material_override = accent_mat
			shield.position = Vector3(0.06, 0.02, 0.08)
			shield.rotation = Vector3(0.15, 0.0, PI * 0.5)
			lhand_sock.add_child(shield)
			var boss := MeshInstance3D.new()
			var bsm := SphereMesh.new()
			bsm.radius = 0.075; bsm.height = 0.09; bsm.radial_segments = 10
			boss.mesh = bsm; boss.material_override = _mat_lib.get_mat("brass")
			boss.position = Vector3(0, 0.025, 0)
			shield.add_child(boss)
		elif prof == "fisher" or prof == "townsfolk":
			if prof == "fisher" or arch == "gown":
				var bsk := MeshInstance3D.new()
				var bm := CylinderMesh.new()
				bm.top_radius = 0.14; bm.bottom_radius = 0.10; bm.height = 0.22; bm.radial_segments = 10
				bsk.mesh = bm; bsk.material_override = _mat_lib.get_mat("straw")
				bsk.position = Vector3(0.04, -0.14, 0.05)
				lhand_sock.add_child(bsk)

	# --- Backpack on mixamorig_Spine2 ---
	if chest_sock != null and (prof == "scout" or prof == "hunter"):
		var pack := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.28, 0.34, 0.16)
		pack.mesh = pm; pack.material_override = _boot_mat
		pack.position = Vector3(0, -0.02, -0.19)
		chest_sock.add_child(pack)

	# --- Carried Resource Loads (toggled dynamically when carrying wood/stone/ore/fish/crate!) ---
	if chest_sock != null and prof != "market_carrier":
		# Logs bundle
		var logs := Node3D.new()
		logs.position = Vector3(0.0, 0.06, 0.26)
		for ly in [-0.07, 0.05]:
			var lg := MeshInstance3D.new()
			var lm := CylinderMesh.new(); lm.top_radius = 0.065; lm.bottom_radius = 0.07; lm.height = 0.68; lm.radial_segments = 7
			lg.mesh = lm; lg.material_override = _mat_lib.get_mat("log_wall")
			lg.rotation.z = PI * 0.5; lg.position = Vector3(0.0, ly, 0.0)
			logs.add_child(lg)
		logs.visible = false
		chest_sock.add_child(logs)
		carry_props["wood"] = logs

		# Stone ashlar block
		var stn := MeshInstance3D.new()
		var sm := BoxMesh.new(); sm.size = Vector3(0.32, 0.24, 0.24)
		stn.mesh = sm; stn.material_override = _mat_lib.get_mat("ashlar")
		stn.position = Vector3(0.0, 0.02, 0.26)
		stn.visible = false
		chest_sock.add_child(stn)
		carry_props["stone"] = stn

		# Wooden provisions crate (default load for cloth/food/iron/goods)
		var crt := MeshInstance3D.new()
		var cm := BoxMesh.new(); cm.size = Vector3(0.34, 0.28, 0.28)
		crt.mesh = cm; crt.material_override = _mat_lib.get_mat("timber_fresh")
		crt.position = Vector3(0.0, 0.02, 0.27)
		crt.visible = false
		chest_sock.add_child(crt)
		carry_props["crate"] = crt

	return carry_props


func _attach_market_handcart(root: Node3D) -> Array[Node3D]:
	## 0.6-tile wooden market handcart positioned right in front of the Carrier's Carry hands!
	var cart := Node3D.new()
	cart.position = Vector3(0.0, 0.0, 0.36)
	root.add_child(cart)

	var bed := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.32, 0.16, 0.42)
	bed.mesh = bm
	bed.material_override = _mat_lib.get_mat("timber_fresh")
	bed.position = Vector3(0, 0.20, 0)
	cart.add_child(bed)

	for sx in [-0.11, 0.11]:
		var hdl := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.024, 0.024, 0.32)
		hdl.mesh = hm
		hdl.material_override = _mat_lib.get_mat("timber_oak")
		hdl.position = Vector3(sx, 0.24, -0.26)
		hdl.rotation.x = -0.14
		cart.add_child(hdl)

	var crate := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.18, 0.14, 0.18)
	crate.mesh = cm
	crate.material_override = _mat_lib.get_mat("timber_oak")
	crate.position = Vector3(-0.05, 0.32, 0.05)
	crate.rotation.y = 0.22
	cart.add_child(crate)

	var sack := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.085; sm.height = 0.14; sm.radial_segments = 10
	sack.mesh = sm
	sack.material_override = _mat_lib.get_mat("canvas")
	sack.position = Vector3(0.07, 0.31, -0.06)
	cart.add_child(sack)

	var wheels: Array[Node3D] = []
	for sx in [-0.185, 0.185]:
		var wp := Node3D.new()
		wp.position = Vector3(sx, 0.125, 0.02)
		cart.add_child(wp)
		var rim := MeshInstance3D.new()
		var rm := TorusMesh.new()
		rm.inner_radius = 0.095; rm.outer_radius = 0.125; rm.rings = 14; rm.ring_segments = 6
		rim.mesh = rm
		rim.material_override = _mat_lib.get_mat("timber_tarred")
		rim.rotation.z = PI * 0.5
		wp.add_child(rim)
		var spm := BoxMesh.new()
		spm.size = Vector3(0.020, 0.22, 0.020)
		var sp1 := MeshInstance3D.new(); sp1.mesh = spm; sp1.material_override = _mat_lib.get_mat("timber_oak"); wp.add_child(sp1)
		var sp2 := MeshInstance3D.new(); sp2.mesh = spm; sp2.material_override = _mat_lib.get_mat("timber_oak"); sp2.rotation.x = PI * 0.5; wp.add_child(sp2)
		wheels.append(wp)
	return wheels


func animate_character(node: Node3D, walk_phase: float, speed_now: float, sim_time: float, state: String = "idle", carrying: String = "", hp_ratio: float = 1.0) -> void:
	var ap: AnimationPlayer = node.get_meta("anim_player", null)
	var clip_map: Dictionary = node.get_meta("clip_map", {})
	var is_cart: bool = bool(node.get_meta("is_cart", false))

	var desired_key := "idle"
	if speed_now > 0.15:
		desired_key = "carry" if (is_cart or not carrying.is_empty()) else "walk"
	elif state == "working":
		desired_key = "work"
	elif state == "conversing":
		desired_key = "idle"
	elif is_cart:
		desired_key = "carry"

	if ap != null and clip_map.has(desired_key):
		var clip_name: String = str(clip_map[desired_key])
		var cur_clip: String = str(node.get_meta("cur_clip", ""))
		if not clip_name.is_empty() and clip_name != cur_clip:
			ap.play(clip_name, 0.22)
			node.set_meta("cur_clip", clip_name)
		if desired_key == "walk" or desired_key == "carry":
			ap.speed_scale = clampf(speed_now / 1.45, 0.72, 1.85) if speed_now > 0.15 else 0.15
		elif state == "conversing":
			ap.speed_scale = 1.45
		else:
			ap.speed_scale = 1.0

	# Gentle nodding/swaying gesture while conversing in pairs (Design Bible Section 13)
	var rig_holder := node.get_node_or_null("RigHolder") as Node3D
	if rig_holder != null:
		if state == "conversing":
			var uid: int = int(node.get_meta("uid", 1))
			rig_holder.rotation.x = sin(sim_time * 3.2 + float(uid)) * 0.055
			rig_holder.rotation.z = cos(sim_time * 2.1 + float(uid)) * 0.035
		else:
			rig_holder.rotation.x = 0.0
			rig_holder.rotation.z = 0.0

	# Show visible carried log/stone/crate prop when hauling
	var carry_props: Dictionary = node.get_meta("carry_props", {})
	if not carry_props.is_empty():
		var show_key := ""
		if not carrying.is_empty():
			if carrying == "wood" or carrying == "woodcutter":
				show_key = "wood"
			elif carrying == "stone" or carrying == "stonecutter":
				show_key = "stone"
			else:
				show_key = "crate"
		for k in carry_props.keys():
			var cp: Node3D = carry_props[k]
			if is_instance_valid(cp):
				cp.visible = (str(k) == show_key)

	# Damage HP bar visibility
	var hp_root: Node3D = node.get_meta("hp_root", null)
	if hp_root != null:
		hp_root.visible = hp_ratio < 0.995
		if hp_root.visible:
			var hp_fill: MeshInstance3D = node.get_meta("hp_fill", null)
			if hp_fill != null:
				hp_fill.scale.x = maxf(0.05, hp_ratio)

	if is_cart and speed_now > 0.15:
		var wheels: Array = node.get_meta("cart_wheels", [])
		for w in wheels:
			w.rotation.x = walk_phase * 1.35


func _tunic_color_for(prof: String, uid: int) -> Color:
	match prof:
		"militiaman": return Color("#4A4745")
		"crossbowman": return Color("#435264")
		"raider": return Color("#312A2A")
		"scout", "hunter": return Color("#515F42")
		"woodcutter": return Color("#6B5946")
		"fisher": return Color("#53636D")
		"shepherd": return Color("#8C826D")
		"market_carrier": return Color("#8E7B5E")
		_:
			var linen_pool := [
				Color("#9C8E75"), Color("#7B6F5C"), Color("#6E7B64"),
				Color("#846858"), Color("#637282"), Color("#8F7C56"),
			]
			return linen_pool[uid % linen_pool.size()]


func _accent_color_for(prof: String, uid: int) -> Color:
	match prof:
		"militiaman": return Palette.ACCENT_MILITARY
		"crossbowman": return Palette.ACCENT_CRAFT
		"scout": return Palette.ACCENT_DRINK
		"fisher": return Palette.ACCENT_HARBOR
		"woodcutter", "hunter", "shepherd": return Palette.ACCENT_FARM
		"market_carrier": return Palette.ACCENT_HARBOR
		_:
			var acc := [Palette.ACCENT_FOOD, Palette.ACCENT_CRAFT, Palette.ACCENT_DRINK, Palette.ACCENT_HARBOR, Palette.ACCENT_FAITH]
			return acc[(uid * 3) % acc.size()]
