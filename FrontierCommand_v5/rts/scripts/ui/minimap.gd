extends Control

const Grid := preload("res://scripts/sim/grid.gd")

var world
var controller
var rig
var _image: Image
var _texture: ImageTexture
var _timer := 0.0


func setup(w, c, r) -> void:
	world = w
	controller = c
	rig = r
	_image = Image.create(w.grid.width, w.grid.height, false, Image.FORMAT_RGB8)
	_redraw_image()
	_texture = ImageTexture.create_from_image(_image)


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.2
		_redraw_image()
		_texture.update(_image)
	queue_redraw()


func _redraw_image() -> void:
	var g: Grid = world.grid
	var colors := [Color(0.34, 0.52, 0.22), Color(0.15, 0.36, 0.56), Color(0.5, 0.48, 0.45),
		Color(0.11, 0.28, 0.13), Color(0.55, 0.38, 0.2)]
	var shade := [0.0, 0.45, 1.0]
	# Writing raw bytes is far quicker than set_pixel on large maps.
	var palette := PackedByteArray()
	for terrain in colors.size():
		for level in 3:
			var c: Color = colors[terrain]
			var k: float = shade[level]
			palette.append_array([int(c.r * k * 255), int(c.g * k * 255), int(c.b * k * 255)])
	var bytes := PackedByteArray()
	bytes.resize(g.width * g.height * 3)
	for i in g.width * g.height:
		var at: int = (g.terrain[i] * 3 + world.fog[i]) * 3
		bytes[i * 3] = palette[at]
		bytes[i * 3 + 1] = palette[at + 1]
		bytes[i * 3 + 2] = palette[at + 2]
	_image.set_data(g.width, g.height, false, Image.FORMAT_RGB8, bytes)
	for e in world.entities.values():
		if not world.is_visible_to_viewer(e):
			continue
		var color: Color = [Color(1.0, 0.82, 0.1), Color(0.25, 0.65, 1.0), Color(1.0, 0.2, 0.15)][e.team]
		if e.team == controller.team and e.id in controller.selection:
			color = Color.WHITE
		if e.is_building:
			_image.fill_rect(Rect2i(e.tile, Vector2i(e.size, e.size)), color)
		else:
			_image.fill_rect(Rect2i(Vector2i(e.pos.floor()), Vector2i(1, 1)).grow_individual(0, 0, 1, 1), color)


func _draw() -> void:
	if _texture == null:
		return
	draw_texture_rect(_texture, Rect2(Vector2.ZERO, size), false)
	var screen := get_viewport_rect().size
	var scale_v := size / Vector2(world.grid.width, world.grid.height)
	var pts := PackedVector2Array()
	for corner in [Vector2.ZERO, Vector2(screen.x, 0), screen, Vector2(0, screen.y)]:
		pts.append((rig.ground_point(corner) * scale_v).clamp(Vector2.ZERO, size))
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.85), 1.5)
	for team in [1, 2]:
		var hero = world.get_hero(team)
		if hero and world.is_visible_to_viewer(hero):
			var at: Vector2 = hero.pos * scale_v
			draw_circle(at, 4.5, Color(1.0, 0.85, 0.2))
			draw_circle(at, 2.5, Color(0.25, 0.65, 1.0) if team == 1 else Color(1.0, 0.2, 0.15))
	if controller.last_alert != Vector2.INF and Time.get_ticks_msec() % 600 < 300:
		draw_arc(controller.last_alert * scale_v, 7.0, 0, TAU, 16, Color(1, 0.3, 0.2), 2.0)


func _gui_input(event: InputEvent) -> void:
	var to_map := Vector2(world.grid.width, world.grid.height) / size
	if event is InputEventMouseButton and event.pressed:
		var p: Vector2 = event.position * to_map
		if event.button_index == MOUSE_BUTTON_LEFT:
			if controller.mode in ["attack", "move", "patrol", "ability"]:
				controller.map_command(p, event.shift_pressed)
			else:
				rig.focus = p
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			controller.map_command(p, event.shift_pressed)
		accept_event()
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT and controller.mode == "":
		rig.focus = (event.position * to_map).clamp(Vector2.ZERO, Vector2(world.grid.width, world.grid.height))
		accept_event()
