extends Node3D
## Angled strategy camera: arrows / screen edge / middle drag to pan, wheel to
## zoom toward the cursor, Q and E to rotate.

const PITCH := 54.0

var camera := Camera3D.new()
var map_size := Vector2(64, 64)
var focus := Vector2(10, 10)
var distance := 26.0
var target_distance := 26.0
var yaw := 0.0
var edge_scroll := true
var _dragging := false
## Ground height lookup, so clicks land correctly on hills.
var heights


func setup(size: Vector2, start: Vector2) -> void:
	map_size = size
	add_child(camera)
	camera.fov = 38.0
	camera.far = 200.0
	focus = start
	apply()
	camera.make_current()


func apply() -> void:
	focus = focus.clamp(Vector2.ZERO, map_size)
	var pitch := deg_to_rad(PITCH)
	var back := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var at := Vector3(focus.x, 0, focus.y)
	camera.position = at + back * distance
	camera.look_at_from_position(camera.position, at)


## Point on the ground (raised by `height`) under a screen position.
func ground_point(screen: Vector2, height: float = 0.0) -> Vector2:
	if heights == null:
		return plane_point(screen, height)
	return heights.raycast(camera.project_ray_origin(screen), camera.project_ray_normal(screen), height)


## Point on a level plane, used for smooth panning and zooming.
func plane_point(screen: Vector2, height: float = 0.5) -> Vector2:
	var from := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	if absf(dir.y) < 0.001:
		return focus
	var t := (height - from.y) / dir.y
	var p := from + dir * t
	return Vector2(p.x, p.z)


func zoom(steps: float, at_screen: Vector2) -> void:
	var before := target_distance
	target_distance = clampf(target_distance * pow(1.12, steps), 11.0, 60.0)
	if steps < 0 and before != target_distance:
		focus = focus.lerp(plane_point(at_screen), 0.12)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(-1.0, event.position)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1.0, event.position)
	elif event is InputEventMouseMotion and _dragging:
		if not (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE):
			_dragging = false
			return
		var a := plane_point(event.position - event.relative)
		var b := plane_point(event.position)
		focus += a - b
		apply()


func _process(delta: float) -> void:
	var move := Vector2(
		float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_UP)))
	if edge_scroll and not _dragging and DisplayServer.window_is_focused():
		var m := get_viewport().get_mouse_position()
		var size := get_viewport().get_visible_rect().size
		if Rect2(Vector2.ZERO, size).has_point(m):
			if m.x < 6:
				move.x -= 1
			elif m.x > size.x - 7:
				move.x += 1
			if m.y < 6:
				move.y -= 1
			elif m.y > size.y - 7:
				move.y += 1
	if Input.is_key_pressed(KEY_Q):
		yaw -= delta * 1.6
	if Input.is_key_pressed(KEY_E):
		yaw += delta * 1.6
	if move != Vector2.ZERO:
		focus += move.limit_length(1.0).rotated(-yaw) * delta * distance * 0.95
	distance = lerpf(distance, target_distance, minf(1.0, delta * 12.0))
	apply()
