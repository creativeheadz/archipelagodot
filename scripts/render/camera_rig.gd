class_name CameraRig
extends Node3D
## Design Bible Section 7 — Narrow-FOV "Model-Village" Camera Rig.
## Default 28° FOV from elevated diorama distance showing 2-3 cozy streets,
## with instant 28° / 45° FOV toggle, optional close-zoom DoF, smooth damped pan/orbit/zoom,
## and ground-plane raycasting.

var camera: Camera3D
var cam_attrs: CameraAttributesPractical

var target_pos: Vector3 = Vector3(26.0, 0.6, 28.0)
var current_pos: Vector3 = Vector3(26.0, 0.6, 28.0)

var target_yaw: float = -0.58       # Gentle angled diorama 3/4 view
var current_yaw: float = -0.58

var target_pitch: float = 0.66      # ~38° down angle
var current_pitch: float = 0.66

var target_dist: float = 24.5       # Shows 2-3 bustling streets at 28° FOV
var current_dist: float = 24.5

var model_village_fov: bool = true  # 28° (Design Bible D3) vs 45° classic
var dof_enabled: bool = false

var _dragging_pan: bool = false
var _dragging_orbit: bool = false
var _map_bounds: Vector2 = Vector2(72.0, 56.0)


func setup(map_w: int, map_h: int) -> void:
	set_bounds(map_w, map_h)
	_dragging_pan = false
	_dragging_orbit = false
	if camera == null or not is_instance_valid(camera):
		camera = Camera3D.new()
		camera.fov = 28.0 if model_village_fov else 45.0
		camera.near = 0.5
		cam_attrs = CameraAttributesPractical.new()
		cam_attrs.dof_blur_far_enabled = dof_enabled
		cam_attrs.dof_blur_far_distance = 36.0
		cam_attrs.dof_blur_far_transition = 18.0
		cam_attrs.dof_blur_amount = 0.06
		camera.attributes = cam_attrs
		add_child(camera)
	camera.far = maxf(280.0, float(maxi(map_w, map_h)) * 1.45)
	if camera.is_inside_tree():
		camera.make_current()
	_apply_transform()


func set_bounds(map_w: int, map_h: int) -> void:
	_map_bounds = Vector2(float(map_w), float(map_h))
	if camera != null and is_instance_valid(camera):
		camera.far = maxf(280.0, float(maxi(map_w, map_h)) * 1.45)


func focus_on(world_xz: Vector2, dist: float = 24.5, yaw: float = -0.58, pitch: float = 0.66, instant: bool = true) -> void:
	target_pos = Vector3(world_xz.x, 0.78, world_xz.y)
	target_dist = clampf(dist, 4.2, 95.0)
	target_yaw = yaw
	target_pitch = clampf(pitch, 0.28, 1.28)
	if instant:
		current_pos = target_pos
		current_dist = target_dist
		current_yaw = target_yaw
		current_pitch = target_pitch
		_apply_transform()


func set_model_village_fov(enabled: bool) -> void:
	model_village_fov = enabled
	if camera != null:
		camera.fov = 28.0 if enabled else 45.0


func set_dof_enabled(enabled: bool) -> void:
	dof_enabled = enabled
	if cam_attrs != null:
		cam_attrs.dof_blur_far_enabled = enabled


func handle_input(event: InputEvent, pointer_over_ui: bool) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_pan = mb.pressed and not pointer_over_ui
		elif mb.button_index == MOUSE_BUTTON_RIGHT and Input.is_key_pressed(KEY_ALT):
			_dragging_orbit = mb.pressed and not pointer_over_ui
		elif not pointer_over_ui and mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				target_dist = clampf(target_dist * 0.88, 4.2, 95.0)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				target_dist = clampf(target_dist * 1.13, 4.2, 95.0)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var space_pan := Input.is_key_pressed(KEY_SPACE) and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not pointer_over_ui
		if _dragging_pan or space_pan:
			var pan_scale := current_dist * 0.00145
			var right := Vector3(cos(current_yaw), 0.0, -sin(current_yaw))
			var forward := Vector3(-sin(current_yaw), 0.0, -cos(current_yaw))
			target_pos -= right * mm.relative.x * pan_scale
			target_pos += forward * mm.relative.y * pan_scale
		elif _dragging_orbit:
			target_yaw -= mm.relative.x * 0.0055
			target_pitch = clampf(target_pitch + mm.relative.y * 0.0045, 0.28, 1.28)


func tick(dt: float, ui_has_text_focus: bool = false) -> void:
	if not ui_has_text_focus:
		var move := Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): move.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): move.y -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): move.x += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): move.x -= 1.0
		if move.length() > 0.01:
			move = move.normalized()
			var pan_speed := current_dist * 0.72 * dt
			var right := Vector3(cos(current_yaw), 0.0, -sin(current_yaw))
			var forward := Vector3(-sin(current_yaw), 0.0, -cos(current_yaw))
			target_pos += (right * move.x + forward * move.y) * pan_speed

		if Input.is_key_pressed(KEY_Q):
			target_yaw += 1.35 * dt
		if Input.is_key_pressed(KEY_E):
			target_yaw -= 1.35 * dt
		if Input.is_key_pressed(KEY_R):
			target_pitch = clampf(target_pitch + 0.95 * dt, 0.28, 1.28)
		if Input.is_key_pressed(KEY_F):
			target_pitch = clampf(target_pitch - 0.95 * dt, 0.28, 1.28)

	target_pos.x = clampf(target_pos.x, 2.0, _map_bounds.x - 2.0)
	target_pos.z = clampf(target_pos.z, 2.0, _map_bounds.y - 2.0)

	var k := clampf(dt * 11.0, 0.0, 1.0)
	current_pos = current_pos.lerp(target_pos, k)
	current_yaw = lerp_angle(current_yaw, target_yaw, k)
	current_pitch = lerpf(current_pitch, target_pitch, k)
	current_dist = lerpf(current_dist, target_dist, k)

	if dof_enabled and cam_attrs != null:
		cam_attrs.dof_blur_far_distance = current_dist * 1.38
		cam_attrs.dof_blur_far_transition = current_dist * 0.75

	_apply_transform()


func _apply_transform() -> void:
	if camera == null:
		return
	var h_dist := cos(current_pitch) * current_dist
	var v_dist := sin(current_pitch) * current_dist
	var offset := Vector3(sin(current_yaw) * h_dist, v_dist, cos(current_yaw) * h_dist)
	camera.look_at_from_position(current_pos + offset, current_pos, Vector3.UP)


func screen_to_ground(screen_pos: Vector2, map: WorldMap = null, ground_y: float = 0.55) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	var ray_o := camera.project_ray_origin(screen_pos)
	var ray_d := camera.project_ray_normal(screen_pos)
	if absf(ray_d.y) < 0.0001:
		return current_pos
	var t := (ground_y - ray_o.y) / ray_d.y
	if t < 0.0:
		return current_pos
	var hit := ray_o + ray_d * t
	# Refine against actual sculpted terrain heightfield so picking is accurate on beaches & hills!
	if map != null:
		for _iter in range(5):
			var h := maxf(0.0, map.sample_height(hit.x, hit.z))
			var nt := (h - ray_o.y) / ray_d.y
			if nt < 0.0:
				break
			hit = ray_o + ray_d * lerpf(t, nt, 0.72)
			t = lerpf(t, nt, 0.72)
	return hit


func serialize_pose() -> Dictionary:
	return {
		"x": target_pos.x, "z": target_pos.z,
		"yaw": target_yaw, "pitch": target_pitch, "dist": target_dist,
	}


func load_pose(d: Dictionary) -> void:
	if d.has("x") and d.has("z"):
		focus_on(
			Vector2(float(d["x"]), float(d["z"])),
			float(d.get("dist", 24.5)),
			float(d.get("yaw", -0.58)),
			float(d.get("pitch", 0.66)),
			true
		)
