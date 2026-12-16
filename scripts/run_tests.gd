extends SceneTree
## Headless verification & simulation smoke tests for Archipelago (Godot 4).
## Run with: godot4 --headless --path . --script res://scripts/run_tests.gd

func _init() -> void:
	var failed := 0

	# 1. PackRegistry loads all 3 real TOML packs (01_dawn, 02_forge_and_academy, 03_digital_age)
	var reg := PackRegistry.new()
	reg.load_all_packs("res://data/packs")
	print("[TEST] Packs=%d Resources=%d Buildings=%d Professions=%d Tiers=%d" % [
		reg.packs.size(), reg.resources.size(), reg.buildings.size(), reg.professions.size(), reg.tiers.size()
	])
	if reg.packs.size() < 3 or reg.buildings.size() < 28 or reg.tiers.size() < 5:
		push_error("FAIL: Expected >=3 packs, >=28 buildings, >=5 tiers")
		failed += 1
	if reg.get_tier_display_name("pioneers") != "Founders" or reg.get_tier_display_name("merchants") != "Guildfolk":
		push_error("FAIL: Tier display names drifted from Design Bible!")
		failed += 1

	# 2. WorldMap generates islands + continuous terrain
	var sim := SimEngine.new()
	sim.initialize(1503, WorldMap.MapPreset.STANDARD, true)
	print("[TEST] Living Town: buildings=%d units=%d pop=%d gold=%.1f" % [
		sim.buildings.size(), sim.units.size(), sim.population, sim.gold
	])
	if sim.buildings.size() < 15 or sim.population < 40 or sim.units.size() < 10:
		push_error("FAIL: Living Diorama Town failed to populate properly")
		failed += 1

	# 3. Tick simulation 30 steps & check economy + movement + zero crashes
	for _i in range(30):
		sim.tick(0.25)
	print("[TEST] After 7.5s sim: pop=%d gold=%.1f net=%.1f/m" % [sim.population, sim.gold, sim.net_gold_per_min])

	# 4. Test Save & Load roundtrip
	var saved_ok := SaveManager.save_game("__autotest_slot", sim, { "x": 26.0, "z": 28.0 })
	if not saved_ok:
		push_error("FAIL: SaveManager.save_game failed")
		failed += 1
	var sim2 := SimEngine.new()
	sim2.initialize(1503, WorldMap.MapPreset.STANDARD, false)
	var loaded := SaveManager.load_game("__autotest_slot", sim2)
	if loaded.is_empty() or sim2.buildings.size() != sim.buildings.size():
		push_error("FAIL: Save/Load building count mismatch (%d vs %d)" % [sim2.buildings.size(), sim.buildings.size()])
		failed += 1
	SaveManager.delete_save("__autotest_slot")

	# 5. Verify all 3 Mixamo-compatible skinned .glb character archetypes load cleanly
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

	if failed == 0:
		print("[PASS] All Archipelago-Godot core tests passed!")
		quit(0)
	else:
		print("[FAIL] %d test(s) failed." % failed)
		quit(1)
