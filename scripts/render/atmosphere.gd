class_name AtmosphereController
extends Node3D
## Design Bible Section 6 — Four Light Keys: Morning, Golden Afternoon (hero default), Dusk, Night.
## Uses Godot 4 Forward+ WorldEnvironment (ProceduralSkyMaterial, ACES tonemap, SSAO, SSIL,
## aerial-perspective Fog, subtle Glow bloom ONLY on #FFC56B windows & brass lanterns).

var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun_light: DirectionalLight3D
var fill_light: DirectionalLight3D
var _lantern_lights: Array[OmniLight3D] = []
var _mat_lib: MaterialLibrary

var _cur_key: int = -1
var _lantern_strength: float = 0.0
var graphics_preset: String = "high"


func set_graphics_preset(preset: String) -> void:
	graphics_preset = preset.to_lower()
	if env == null or sun_light == null:
		return
	match graphics_preset:
		"low":
			env.ssao_enabled = false
			env.ssil_enabled = false
			env.glow_enabled = false
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun_light.directional_shadow_max_distance = 90.0
			sun_light.shadow_blur = 1.0
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
		"medium":
			env.ssao_enabled = true
			env.ssao_radius = 1.1
			env.ssao_detail = 0.25
			env.ssil_enabled = false
			env.glow_enabled = true
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun_light.directional_shadow_max_distance = 115.0
			sun_light.shadow_blur = 1.35
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
		_:
			graphics_preset = "high"
			env.ssao_enabled = true
			env.ssao_radius = 1.35
			env.ssao_detail = 0.45
			env.ssil_enabled = true
			env.glow_enabled = true
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun_light.directional_shadow_max_distance = 135.0
			sun_light.shadow_blur = 1.65
			RenderingServer.directional_shadow_atlas_set_size(4096, true)


func set_quality(high: bool) -> void:
	set_graphics_preset("high" if high else "low")


func setup(mat_lib: MaterialLibrary) -> void:
	_mat_lib = mat_lib

	world_env = WorldEnvironment.new()
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky

	# ACES Filmic tonemapping (warm highlights, rich shadow rolloff)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.04
	env.tonemap_white = 4.5

	# SSAO: glues buildings, yards, and trees softly to the ground (Section 6)
	env.ssao_enabled = true
	env.ssao_radius = 1.35
	env.ssao_intensity = 1.65
	env.ssao_power = 1.45
	env.ssao_detail = 0.45
	env.ssao_horizon = 0.08
	env.ssao_light_affect = 0.35

	# Subtle warm bounce light (SSIL)
	env.ssil_enabled = true
	env.ssil_radius = 3.5
	env.ssil_intensity = 0.45

	# Subtle bloom reserved for #FFC56B glowing windows & lanterns
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_strength = 0.85
	env.glow_bloom = 0.14
	env.glow_hdr_threshold = 1.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT

	# Aerial perspective horizon fog (distant islands fade softly into the sky)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_curve = 1.35
	env.fog_sky_affect = 0.42

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.72

	world_env.environment = env
	add_child(world_env)

	# Primary warm Key Sun with high-res soft PCF shadows
	sun_light = DirectionalLight3D.new()
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 130.0
	sun_light.directional_shadow_fade_start = 0.82
	sun_light.shadow_bias = 0.03
	sun_light.shadow_normal_bias = 1.15
	sun_light.shadow_blur = 1.65
	add_child(sun_light)

	# Cool opposite sky-fill bounce light (ensures no shadow ever drops to black!)
	fill_light = DirectionalLight3D.new()
	fill_light.shadow_enabled = false
	add_child(fill_light)

	apply_day_key(SimEngine.DayKey.AFTERNOON)


func register_lantern(light: OmniLight3D) -> void:
	_lantern_lights.append(light)
	light.light_energy = _lantern_strength
	light.visible = _lantern_strength > 0.05


func clear_lanterns() -> void:
	_lantern_lights.clear()


func apply_day_key(day_key: int) -> void:
	if day_key == _cur_key:
		return
	_cur_key = day_key

	match day_key:
		SimEngine.DayKey.MORNING:
			# Low east, #FFEFD6 sun, #B8CFE6 fill, pale near mist
			sun_light.rotation_degrees = Vector3(-22.0, -72.0, 0.0)
			sun_light.light_color = Color("#FFEFD6")
			sun_light.light_energy = 1.65
			fill_light.rotation_degrees = Vector3(-42.0, 110.0, 0.0)
			fill_light.light_color = Color("#B8CFE6")
			fill_light.light_energy = 0.42
			sky_mat.sky_top_color = Color("#7EA7CF")
			sky_mat.sky_horizon_color = Color("#DFDDD2")
			sky_mat.ground_horizon_color = Color("#BAC6C8")
			sky_mat.ground_bottom_color = Color("#65777D")
			env.ambient_light_color = Color("#B8CFE6")
			env.ambient_light_energy = 0.62
			env.fog_light_color = Color("#D6DFDF")
			env.fog_depth_begin = 34.0
			env.fog_depth_end = 135.0
			env.fog_density = 0.65
			_set_emissives(0.18, 0.45, 0.35)

		SimEngine.DayKey.AFTERNOON:
			# Hero Look: 38° south-west, #FFE3B5 warm sun, #A9C3E0 sky fill, far blue-grey aerial mist
			sun_light.rotation_degrees = Vector3(-38.0, 48.0, 0.0)
			sun_light.light_color = Color("#FFE3B5")
			sun_light.light_energy = 1.85
			fill_light.rotation_degrees = Vector3(-46.0, -135.0, 0.0)
			fill_light.light_color = Color("#A9C3E0")
			fill_light.light_energy = 0.46
			sky_mat.sky_top_color = Color("#5F8EC2")
			sky_mat.sky_horizon_color = Color("#D7CBB8")
			sky_mat.ground_horizon_color = Color("#AFC0CC")
			sky_mat.ground_bottom_color = Color("#546B7D")
			env.ambient_light_color = Color("#A9C3E0")
			env.ambient_light_energy = 0.60
			env.fog_light_color = Color("#B8C7D4")
			env.fog_depth_begin = 52.0
			env.fog_depth_end = 175.0
			env.fog_density = 0.55
			_set_emissives(0.28, 0.75, 0.65)

		SimEngine.DayKey.DUSK:
			# 12° warm peach dusk, #FFB877 sun, #8C93C4 fill — windows & brass lanterns come alive!
			sun_light.rotation_degrees = Vector3(-13.0, 74.0, 0.0)
			sun_light.light_color = Color("#FFB877")
			sun_light.light_energy = 1.38
			fill_light.rotation_degrees = Vector3(-45.0, -108.0, 0.0)
			fill_light.light_color = Color("#8C93C4")
			fill_light.light_energy = 0.44
			sky_mat.sky_top_color = Color("#465484")
			sky_mat.sky_horizon_color = Color("#E5A47A")
			sky_mat.ground_horizon_color = Color("#9B868C")
			sky_mat.ground_bottom_color = Color("#393B52")
			env.ambient_light_color = Color("#8C93C4")
			env.ambient_light_energy = 0.52
			env.fog_light_color = Color("#C99E89")
			env.fog_depth_begin = 32.0
			env.fog_depth_end = 135.0
			env.fog_density = 0.72
			_set_emissives(2.45, 3.6, 2.35)

		SimEngine.DayKey.NIGHT:
			# Moonlit readable blue night (#8FA6D6 moon, #2A3350 fill — never black!) + cozy warm lanterns
			sun_light.rotation_degrees = Vector3(-34.0, -40.0, 0.0)
			sun_light.light_color = Color("#8FA6D6")
			sun_light.light_energy = 0.68
			fill_light.rotation_degrees = Vector3(-55.0, 140.0, 0.0)
			fill_light.light_color = Color("#3D4D74")
			fill_light.light_energy = 0.36
			sky_mat.sky_top_color = Color("#1A233A")
			sky_mat.sky_horizon_color = Color("#364568")
			sky_mat.ground_horizon_color = Color("#28334E")
			sky_mat.ground_bottom_color = Color("#161D2E")
			env.ambient_light_color = Color("#3B4A6E")
			env.ambient_light_energy = 0.58
			env.fog_light_color = Color("#2A3654")
			env.fog_depth_begin = 28.0
			env.fog_depth_end = 120.0
			env.fog_density = 0.78
			_set_emissives(3.2, 4.4, 3.2)


func _set_emissives(win_e: float, glass_e: float, omni_e: float) -> void:
	_lantern_strength = omni_e
	if _mat_lib != null:
		_mat_lib.set_dusk_glow(win_e, glass_e)
	var alive: Array[OmniLight3D] = []
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.light_energy = omni_e
			l.visible = omni_e > 0.05
			alive.append(l)
	_lantern_lights = alive
