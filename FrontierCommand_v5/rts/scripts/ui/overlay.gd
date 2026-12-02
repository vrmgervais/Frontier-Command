extends Control
## Screen-space drawing: health bars, selection box and planned building sites.

var world
var controller
var rig


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if world == null:
		return
	var cam: Camera3D = rig.camera
	var screen := get_viewport_rect()
	var show_all := Input.is_key_pressed(KEY_ALT)
	for r: Rect2i in controller.planned_sites():
		var pts := PackedVector2Array()
		for c in [r.position, Vector2i(r.end.x, r.position.y), r.end, Vector2i(r.position.x, r.end.y), r.position]:
			pts.append(cam.unproject_position(rig.heights.on_ground(Vector2(c), 0.05)))
		draw_polyline(pts, Color(0.5, 0.9, 1.0, 0.8), 2.0)
	for e in world.entities.values():
		if e.team == 0 or not world.is_visible_to_viewer(e) or (not e.is_building and e.hidden):
			continue
		var hero: bool = not e.is_building and e.is_hero()
		var wanted: bool = hero or show_all or e.hp < e.max_hp or e.id in controller.selection or e.id == controller.hover_id
		if not wanted:
			continue
		var height: float = float(e.def.height) + 0.4 if e.is_building else float(e.def.get("bar_height", 1.2))
		var sp := cam.unproject_position(rig.heights.on_ground(e.pos, height))
		if not screen.has_point(sp):
			continue
		var width: float = (e.size * 26.0 if e.is_building else 34.0) * clampf(26.0 / rig.distance, 0.65, 1.8)
		var frac: float = clampf(e.hp / e.max_hp, 0.0, 1.0)
		var r := Rect2(sp - Vector2(width * 0.5, 3), Vector2(width, 5))
		if hero:
			r = r.grow_individual(10, 2, 10, 2)
			width += 20
			draw_rect(r.grow(2), Color(1.0, 0.82, 0.25))
			var font := ThemeDB.fallback_font
			var at := Vector2(sp.x - 80, r.position.y - 6)
			draw_string_outline(font, at, e.def.name, HORIZONTAL_ALIGNMENT_CENTER, 160, 14, 5, Color.BLACK)
			draw_string(font, at, e.def.name, HORIZONTAL_ALIGNMENT_CENTER, 160, 14, Color(1.0, 0.88, 0.45))
		draw_rect(r.grow(1), Color(0, 0, 0, 0.75))
		var color := Color(0.3, 0.9, 0.3) if frac > 0.6 else (Color(0.95, 0.8, 0.2) if frac > 0.3 else Color(0.95, 0.25, 0.2))
		if e.team != controller.team:
			color = Color(0.9, 0.2, 0.2)
		draw_rect(Rect2(r.position, Vector2(width * frac, r.size.y)), color)
		if e.is_building and not e.complete:
			draw_rect(Rect2(r.position + Vector2(0, 7), Vector2(width * e.progress, 4)), Color(0.4, 0.75, 1.0))
	if controller.dragging:
		var r := Rect2(controller.drag_start, Vector2.ZERO).expand(controller.drag_end)
		draw_rect(r, Color(0.3, 1.0, 0.4, 0.12))
		draw_rect(r, Color(0.35, 1.0, 0.45, 0.9), false, 1.5)
