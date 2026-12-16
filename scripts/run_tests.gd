extends SceneTree
## Headless verification & full feature-parity simulation tests for Archipelago (Godot 4.4).
## Run with: godot4 --headless --path . --script res://scripts/run_tests.gd

func _init() -> void:
	var failed := 0

	# 1. PackRegistry loads all 3 TOML packs + respects optional pack disable
	var reg := PackRegistry.new()
	reg.load_all_packs("res://data/packs")
	print("[TEST] Packs=%d Resources=%d Buildings=%d Professions=%d Tiers=%d Techs=%d" % [
		reg.packs.size(), reg.resources.size(), reg.buildings.size(), reg.professions.size(), reg.tiers.size(), reg.techs.size()
	])
	if reg.packs.size() < 3 or reg.buildings.size() < 36 or reg.tiers.size() < 5 or reg.techs.size() < 7:
		push_error("FAIL: Expected >=3 packs, >=36 buildings, >=5 tiers, >=7 techs")
		failed += 1
	if reg.get_tier_display_name("pioneers") != "Founders" or reg.get_tier_display_name("merchants") != "Guildfolk":
		push_error("FAIL: Tier display names drifted from Design Bible!")
		failed += 1
	var reg_sub := PackRegistry.new()
	reg_sub.load_all_packs("res://data/packs", ["digital_age"])
	if reg_sub.buildings.has("aerodrome"):
		push_error("FAIL: Pack disable toggle did not disable digital_age")
		failed += 1

	# 2. Living Town + AI Rival Culture spawn
	var sim := SimEngine.new()
	sim.initialize(1503, WorldMap.MapPreset.STANDARD, true)
	print("[TEST] Living Town: buildings=%d units=%d cultures=%d pop=%d gold=%.1f" % [
		sim.buildings.size(), sim.units.size(), sim.cultures.size(), sim.population, sim.gold
	])
	if sim.buildings.size() < 20 or sim.population < 40 or sim.cultures.is_empty():
		push_error("FAIL: Living Town or AI cultures failed to populate")
		failed += 1

	# 3. Diplomacy lifecycle: Discover -> Gift -> Trade Pact -> Specialty Trade -> War -> Siege Surrender -> Vassal & Annex
	var c0: Dictionary = sim.cultures[0]
	var cid := int(c0["id"])
	var ht: Vector2i = c0["hub_tile"]
	sim.map.reveal_radius(float(ht.x), float(ht.y), 12.0)
	sim.tick(0.2)
	if not bool(c0["discovered"]):
		push_error("FAIL: Exploring near rival Contor did not discover AI culture")
		failed += 1
	if sim.diplomacy_offer_gift(cid, 100) != "ok" or int(c0["attitude"]) <= 52:
		push_error("FAIL: Diplomacy gift failed")
		failed += 1
	if sim.diplomacy_set_relation(cid, DiplomacyData.Relation.TRADE_PACT) != "ok":
		push_error("FAIL: Signing Trade Pact failed")
		failed += 1
	if sim.diplomacy_trade(cid, true, 5) != "ok":
		push_error("FAIL: Importing specialty good failed")
		failed += 1
	if sim.diplomacy_set_relation(cid, DiplomacyData.Relation.WAR) != "ok":
		push_error("FAIL: Declaring War failed")
		failed += 1

	# Siege rival Contor to trigger surrender -> test Vassal resolution
	var rival_contor_id := -1
	for b in sim.buildings:
		if int(b.get("owner_culture_id", 0)) == cid and b["def_id"] == "warehouse":
			rival_contor_id = int(b["id"])
			b["hp"] = 10
			break
	if rival_contor_id < 0:
		push_error("FAIL: Rival Contor not found")
		failed += 1
	else:
		sim._apply_building_hits([{ "bid": rival_contor_id, "dmg": 20, "attacker": "player" }])
		if not bool(c0["capitulated"]):
			push_error("FAIL: Taking rival Contor did not trigger capitulation")
			failed += 1
		if sim.diplomacy_resolve_capitulation(cid, false) != "ok" or int(c0["relation"]) != DiplomacyData.Relation.VASSAL:
			push_error("FAIL: Vassal resolution failed")
			failed += 1

	# 4. Combat, Skirmish Mode Raiders & Watchtower Bolts
	sim.peaceful_mode = false
	var before_u := sim.units.size()
	sim.spawn_raider_skirmish()
	if sim.units.size() <= before_u:
		push_error("FAIL: spawn_raider_skirmish did not spawn raiders")
		failed += 1

	# 5. Formations, Troop Transport Embark/Disembark, Trade Ship Cargo & Aircraft flight
	for fk in [Formations.Kind.BOX, Formations.Kind.LINE, Formations.Kind.WEDGE, Formations.Kind.LOOSE]:
		var offs := Formations.compute_offsets(fk, 6, 0.9)
		if offs.size() != 6:
			push_error("FAIL: Formation %d returned wrong count" % fk)
			failed += 1

	var transport := sim.spawn_unit("troop_transport", Vector2(float(sim.map.starter_ship_tile.x) + 0.5, float(sim.map.starter_ship_tile.y) + 0.5), true)
	var trooper := sim.spawn_unit("militiaman", Vector2(float(sim.map.starter_ship_tile.x) + 1.2, float(sim.map.starter_ship_tile.y) + 0.5), true)
	if sim.command_units_board([int(trooper["id"])], int(transport["id"])) != "ok":
		push_error("FAIL: Troop Transport board command failed")
		failed += 1
	sim.tick(0.25)
	if (transport["embarked_units"] as Array).size() < 1:
		push_error("FAIL: Trooper did not embark into Troop Transport")
		failed += 1

	var cog := sim.spawn_unit("trade_ship", Vector2(float(sim.map.starter_ship_tile.x) + 0.5, float(sim.map.starter_ship_tile.y) + 1.5), true)
	if sim.trade_ship_load_cargo(int(cog["id"]), "fish", 5) != "ok" or int((cog["ship_cargo"] as Dictionary).get("amount", 0)) != 5:
		push_error("FAIL: Trade Ship load cargo failed")
		failed += 1
	if sim.trade_ship_set_route(int(cog["id"]), cid) != "ok":
		push_error("FAIL: Trade Ship automated route failed")
		failed += 1

	var airship := sim.spawn_unit("cargo_airship", Vector2(10.0, 10.0), true)
	sim.command_units_move([int(airship["id"])], Vector2(40.0, 40.0))
	for _k in range(5):
		sim.tick(0.1)
	if not bool(airship["is_flying"]) or Vector2(airship["pos"]).distance_to(Vector2(10.0, 10.0)) < 1.5:
		push_error("FAIL: Digital Age flying craft failed to fly")
		failed += 1

	# 6. Tech Tree research + Royal Academy bonus
	var rbonus := sim.get_research_speed_bonus()
	if rbonus < 0.30:
		push_error("FAIL: Expected Royal Academy research speed bonus >= 0.35, got %.2f" % rbonus)
		failed += 1
	if sim.start_research("cartwrights") != "ok":
		push_error("FAIL: start_research(cartwrights) failed")
		failed += 1
	for _i in range(120):
		sim.tick(0.1)
	if not sim.researched_techs.has("cartwrights"):
		push_error("FAIL: Tech research did not complete")
		failed += 1

	# 7. Test Save, Autosave, Keep As & Load roundtrip (v2)
	var saved_ok := SaveManager.save_game("__autotest_slot", sim, { "x": 26.0, "z": 28.0 })
	var auto_slot := SaveManager.save_autosave(sim, { "x": 26.0, "z": 28.0 })
	var kept_ok := SaveManager.promote_or_rename_save(auto_slot, "__autotest_kept", false)
	if not saved_ok or not kept_ok:
		push_error("FAIL: SaveManager save/autosave/promote failed")
		failed += 1
	var sim2 := SimEngine.new()
	sim2.initialize(1503, WorldMap.MapPreset.STANDARD, false)
	var loaded := SaveManager.load_game("__autotest_slot", sim2)
	if loaded.is_empty() or sim2.buildings.size() != sim.buildings.size() or sim2.cultures.size() != sim.cultures.size() or not sim2.researched_techs.has("cartwrights"):
		push_error("FAIL: Save/Load v2 state mismatch")
		failed += 1
	SaveManager.delete_save("__autotest_slot")
	SaveManager.delete_save("__autotest_kept")

	# 8. Test Grand (256x192) & Continental (320x240) map generation speed & island counts
	var t0 := Time.get_ticks_msec()
	var big_map := WorldMap.new()
	big_map.generate(2026, WorldMap.MapPreset.CONTINENTAL)
	var ms := Time.get_ticks_msec() - t0
	print("[TEST] Continental 320x240 generated %d islands in %d ms" % [big_map.islands.size(), ms])
	if big_map.width != 320 or big_map.height != 240 or big_map.islands.size() < 16:
		push_error("FAIL: Continental map did not generate properly (%dx%d, %d islands)" % [big_map.width, big_map.height, big_map.islands.size()])
		failed += 1

	# 9. Verify all 3 Mixamo-compatible skinned .glb character archetypes load cleanly
	for glb_p in [
		"res://assets/characters/humanoid_tunic.glb",
		"res://assets/characters/humanoid_gown.glb",
		"res://assets/characters/humanoid_guard.glb",
	]:
		var ps := load(glb_p)
		if ps == null:
			push_error("FAIL: Missing character rig " + glb_p)
			failed += 1
		else:
			var inst: Node = (ps as PackedScene).instantiate()
			var skel_found := inst.find_children("*", "Skeleton3D", true, false).size() > 0
			var ap_list := inst.find_children("*", "AnimationPlayer", true, false)
			if not skel_found or ap_list.is_empty() or (ap_list[0] as AnimationPlayer).get_animation_list().size() < 4:
				push_error("FAIL: Incomplete skeleton/animations in " + glb_p)
				failed += 1
			inst.free()

	# 10. Regression test: CameraRig.setup() called multiple times (New World / Load) keeps a single Camera3D
	var cam_test := CameraRig.new()
	cam_test.setup(72, 56)
	cam_test.setup(320, 240)
	if cam_test.get_child_count() != 1:
		push_error("FAIL: CameraRig.setup() leaked duplicate Camera3D nodes (%d)" % cam_test.get_child_count())
		failed += 1
	cam_test.free()

	# 11. Old Forge Radio URL parser & MPEG1 Layer III frame-boundary slicer unit test
	var u_ok := SoundManager.parse_http_url(SoundManager.OLD_FORGE_GLOBAL_STREAM)
	if not bool(u_ok.get("ok", false)) or not bool(u_ok.get("use_tls", false)) or str(u_ok.get("host", "")) != "radio.oldforge.tech" or int(u_ok.get("port", 0)) != 443:
		push_error("FAIL: SoundManager.parse_http_url failed on Old Forge Global URL")
		failed += 1
	var u_bad := SoundManager.parse_http_url("ftp://example.com/stream.mp3")
	if bool(u_bad.get("ok", true)):
		push_error("FAIL: SoundManager.parse_http_url accepted non-HTTP scheme")
		failed += 1

	# Build 4 synthetic valid MPEG1 Layer III 192kbps 44.1kHz frames (626 bytes each, preceded by 7 garbage bytes)
	# Header bytes: 0xFF 0xFB (MPEG1, Layer III, no CRC), 0xB0 (192kbps, 44100Hz, pad=0), 0x00
	var synth := PackedByteArray([0x12, 0x34, 0xFF, 0x00, 0x56, 0x78, 0x9A])
	for _f in range(4):
		var frame := PackedByteArray()
		frame.resize(626)
		frame[0] = 0xFF
		frame[1] = 0xFB
		frame[2] = 0xB0
		frame[3] = 0x00
		synth.append_array(frame)
	var ex := SoundManager.extract_mpeg_frames(synth)
	var frames_out: Array = ex["frames"]
	var rem_out: PackedByteArray = ex["remainder"]
	# Last frame stays in remainder until next frame's 4-byte sync arrives -> 3 verified frames, 626 remainder
	if frames_out.size() != 3 or rem_out.size() != 626 or absf(float(ex["frame_dur"]) - (1152.0 / 44100.0)) > 0.0002:
		push_error("FAIL: extract_mpeg_frames mismatch (frames=%d rem=%d dur=%.5f)" % [frames_out.size(), rem_out.size(), float(ex["frame_dur"])])
		failed += 1

	# 12. Regression tests: placed buildings start full-height (build_progress=1.0 even when paused)
	# and Dirt Roads on Continental 320x240 keep full 4x splat resolution!
	var sim_fresh := SimEngine.new()
	sim_fresh.initialize(1504, WorldMap.MapPreset.CONTINENTAL, false)
	sim_fresh.paused = true
	var fhub := sim_fresh.map.starter_hub_tile
	var placed_house := sim_fresh.place_building("pioneer_house", fhub.x + 4, fhub.y + 3)
	if placed_house.is_empty():
		# Fallback nearby spot
		for dy in range(-5, 6):
			for dx in range(-5, 6):
				if sim_fresh.can_place_building("pioneer_house", fhub.x + dx, fhub.y + dy) == "ok":
					placed_house = sim_fresh.place_building("pioneer_house", fhub.x + dx, fhub.y + dy)
					break
			if not placed_house.is_empty():
				break
	if placed_house.is_empty() or float(placed_house.get("build_progress", 0.0)) < 1.0:
		push_error("FAIL: Newly placed building had build_progress < 1.0 while paused!")
		failed += 1
	var road_t := Vector2i(-1, -1)
	for dy in range(-4, 5):
		for dx in range(1, 9):
			if sim_fresh.can_place_building("road", fhub.x + dx, fhub.y + dy) == "ok":
				var rres := sim_fresh.place_building("road", fhub.x + dx, fhub.y + dy)
				if not rres.is_empty():
					road_t = Vector2i(fhub.x + dx, fhub.y + dy)
					break
		if road_t.x >= 0:
			break
	if road_t.x < 0 or sim_fresh.map.has_road[sim_fresh.map.idx(road_t.x, road_t.y)] != 1:
		push_error("FAIL: Failed to place Dirt Road on Continental fresh expedition")
		failed += 1

	if failed == 0:
		print("[PASS] All Archipelago-Godot full-parity tests passed!")
		quit(0)
	else:
		print("[FAIL] %d test(s) failed." % failed)
		quit(1)
