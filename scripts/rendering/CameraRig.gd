class_name CameraRig
extends Node3D

var camera: Camera3D
var target: Vector3 = Vector3(float(GameConstants.QUEEN_POS.x) + 0.5, 6.2, float(GameConstants.QUEEN_POS.z) + 0.5)
var yaw: float = 0.58
var pitch: float = 0.72 # radians from horizontal
var distance: float = 24.0
var auto_orbit: bool = true
var title_orbit: bool = false
var follow_target: Node3D = null

var _is_orbiting: bool = false
var _last_mouse: Vector2 = Vector2.ZERO

func set_follow_target(node: Node3D) -> void:
	follow_target = node

func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.fov = 48.0
	camera.near = 0.2
	camera.far = 210.0
	add_child(camera)
	_apply_transform()

func focus_on(world_pos: Vector3, dist: float = 22.0) -> void:
	target = world_pos
	distance = clampf(dist, 9.0, 64.0)
	_apply_transform()

func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_orbiting = mb.pressed
			_last_mouse = mb.position
			return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = clampf(distance - 1.8, 9.0, 64.0)
			_apply_transform()
			return true
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = clampf(distance + 1.8, 9.0, 64.0)
			_apply_transform()
			return true
	elif event is InputEventMouseMotion and _is_orbiting:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var delta_m: Vector2 = mm.position - _last_mouse
		_last_mouse = mm.position
		yaw -= delta_m.x * 0.0065
		pitch = clampf(pitch + delta_m.y * 0.0055, 0.30, 1.38)
		_apply_transform()
		return true
	return false

func tick(delta: float) -> void:
	if title_orbit:
		yaw += delta * 0.14
		_apply_transform()
		return

	if auto_orbit and not _is_orbiting:
		yaw += delta * 0.12

	var move: Vector2 = Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0

	if Input.is_key_pressed(KEY_Q):
		yaw += delta * 1.35
	if Input.is_key_pressed(KEY_E):
		yaw -= delta * 1.35

	if move.length_squared() > 0.01:
		follow_target = null
		move = move.normalized()
		var forward: Vector3 = Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))
		var pan_speed: float = 11.5 + distance * 0.35
		target += (forward * move.y + right * move.x) * pan_speed * delta
		target.x = clampf(target.x, 3.0, float(GameConstants.WORLD_X - 3))
		target.z = clampf(target.z, 3.0, float(GameConstants.WORLD_Z - 3))
	elif follow_target != null and is_instance_valid(follow_target):
		target = target.lerp(follow_target.position + Vector3(0.0, 0.35, 0.0), clampf(delta * 5.0, 0.0, 1.0))

	_apply_transform()

func _apply_transform() -> void:
	if camera == null:
		return
	var horiz: float = cos(pitch) * distance
	var offset: Vector3 = Vector3(sin(yaw) * horiz, sin(pitch) * distance, cos(yaw) * horiz)
	camera.position = target + offset
	camera.look_at(target, Vector3.UP)

func get_mouse_ray(screen_pos: Vector2) -> Dictionary:
	if camera == null:
		return {"origin": Vector3.ZERO, "dir": Vector3.FORWARD}
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	return {"origin": origin, "dir": dir}
