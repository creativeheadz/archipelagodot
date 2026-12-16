class_name SmokePlume
extends Node3D
## Soft camera-facing chimney & hearth smoke (Design Bible Section 14).
## Drifts gently downwind and thins softly as it rises — NEVER shaded bubble spheres!

static var _soft_puff_tex: ImageTexture = null

var _puffs: Array[Dictionary] = []
var _is_industrial: bool = false
var _wind: Vector2 = Vector2(0.76, 0.65)


static func _get_puff_texture() -> ImageTexture:
	if _soft_puff_tex != null:
		return _soft_puff_tex
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := Vector2(sz * 0.5, sz * 0.5)
	for y in range(sz):
		for x in range(sz):
			var d := Vector2(x, y).distance_to(c) / (sz * 0.46)
			var ang := atan2(float(y) - c.y, float(x) - c.x)
			var wisp := 1.0 + 0.14 * sin(ang * 3.0) + 0.08 * cos(ang * 5.0 + 1.2)
			var a := clampf(1.0 - (d / wisp), 0.0, 1.0)
			a = pow(a, 1.85) * 0.58
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_soft_puff_tex = ImageTexture.create_from_image(img)
	return _soft_puff_tex


func setup(industrial: bool = false) -> void:
	_is_industrial = industrial
	var puff_count := 6 if industrial else 5
	var tex := _get_puff_texture()
	for k in range(puff_count):
		var sp := Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.no_depth_test = false
		sp.transparent = true
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		sp.pixel_size = 0.0085 if industrial else 0.0068
		add_child(sp)
		_puffs.append({
			"node": sp,
			"age": float(k) / float(puff_count),
			"phase": float(k) * 1.73,
		})


func tick(dt: float, wind_dir: Vector2) -> void:
	_wind = wind_dir
	var base_col := Color(0.36, 0.34, 0.33) if _is_industrial else Color(0.84, 0.81, 0.76)
	var max_alpha := 0.52 if _is_industrial else 0.34
	var speed := 0.24 if _is_industrial else 0.20

	for p in _puffs:
		var age := fmod(float(p["age"]) + dt * speed, 1.0)
		p["age"] = age
		var sp: Sprite3D = p["node"]
		var rise := age * (2.35 if _is_industrial else 1.75)
		var drift := age * age * (1.25 if _is_industrial else 0.95)
		var sway := sin(age * 5.5 + float(p["phase"])) * 0.08 * age
		sp.position = Vector3(_wind.x * drift + sway, rise, _wind.y * drift - sway * 0.6)
		var sc := lerpf(0.42, 1.55 if _is_industrial else 1.18, age)
		sp.scale = Vector3.ONE * sc
		var fade := sin(age * PI) * (1.0 - age * 0.35)
		sp.modulate = Color(base_col.r, base_col.g, base_col.b, clampf(fade * max_alpha, 0.0, 0.7))
