extends Node
## Turns mouse and keyboard input into selections and unit orders. The HUD asks
## it which commands to show, so buttons and hotkeys always match.

const World := preload("res://scripts/sim/world.gd")
const Defs := preload("res://scripts/core/defs.gd")

const TARGET_MODES := ["attack", "move", "patrol", "repair", "ability"]

var world: World
var view
var rig
var team := 1

var selection: Array = []  # entity ids
var groups: Dictionary = {}
## "" normal, "build" build menu, one of TARGET_MODES waiting for a target
## click, "place" positioning a building.
var mode := ""
var place_type := ""
var hover_id := 0
var dragging := false
var drag_start := Vector2.ZERO
var drag_end := Vector2.ZERO
var last_alert := Vector2.INF
var _last_group_key := -1
var _last_group_time := 0
var _idle_cycle := 0
var _hall_cycle := 0


func setup(w: World, v, r) -> void:
	world = w
	view = v
	rig = r
	w.entity_removed.connect(func(e): selection.erase(e.id))


# ---------------------------------------------------------------- selection

func selected() -> Array:
	var out: Array = []
	for id in selection:
		var e = world.get_entity(id)
		if e:
			out.append(e)
	return out


func selected_units() -> Array:
	return selected().filter(func(e): return not e.is_building and e.team == team)


func selected_workers() -> Array:
	return selected_units().filter(func(u): return u.is_worker())


func selected_buildings() -> Array:
	return selected().filter(func(e): return e.is_building and e.team == team)


func select(ids: Array) -> void:
	selection = ids
	mode = ""


## Entity drawn under a screen position, or null.
func pick(screen: Vector2):
	var cam: Camera3D = rig.camera
	var best = null
	var best_d := INF
	for e in world.entities.values():
		if e.is_building or e.hidden or not world.is_visible_to_viewer(e):
			continue
		var centre: Vector3 = view.factory.heights.on_ground(e.pos, 0.5)
		var sp := cam.unproject_position(centre)
		var edge := cam.unproject_position(centre + cam.global_basis.x * (float(e.def.radius) + 0.2))
		var d := sp.distance_to(screen)
		if d <= maxf(12.0, sp.distance_to(edge)) and d < best_d:
			best_d = d
			best = e
	if best:
		return best
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	for e in world.entities.values():
		if not e.is_building or not world.is_visible_to_viewer(e):
			continue
		var box := AABB(Vector3(e.tile.x + 0.1, view.factory.heights.stand(e.pos), e.tile.y + 0.1),
			Vector3(e.size - 0.2, float(e.def.height) * 0.75, e.size - 0.2))
		var hit = box.intersects_ray(from, dir)
		if hit != null:
			var d: float = from.distance_to(hit)
			if d < best_d:
				best_d = d
				best = e
	return best


func _on_screen(e) -> bool:
	var rect: Rect2 = rig.camera.get_viewport().get_visible_rect()
	return rect.has_point(rig.camera.unproject_position(view.factory.heights.on_ground(e.pos, 0.4)))


func _click_select(screen: Vector2, add: bool, all_of_type: bool) -> void:
	var e = pick(screen)
	if e == null:
		if not add:
			select([])
		return
	if all_of_type and e.team == team:
		var ids: Array = [] if not add else selection.duplicate()
		for other in world.entities.values():
			if other.team == team and other.type_id == e.type_id and _on_screen(other) \
					and not (not other.is_building and other.hidden) and not other.id in ids:
				ids.append(other.id)
		select(ids)
		return
	if add and e.team == team and not selected().is_empty() and selected()[0].team == team:
		var ids := selection.duplicate()
		if e.id in ids:
			ids.erase(e.id)
		else:
			# Don't mix buildings and units.
			if selected()[0].is_building != e.is_building:
				return
			ids.append(e.id)
		select(ids)
	else:
		select([e.id])


func _box_select(rect: Rect2, add: bool) -> void:
	var units: Array = []
	var buildings: Array = []
	for e in world.entities.values():
		if e.team != team or (not e.is_building and e.hidden):
			continue
		var sp: Vector2 = rig.camera.unproject_position(view.factory.heights.on_ground(e.pos, 0.5))
		if rect.has_point(sp):
			(buildings if e.is_building else units).append(e.id)
	var found := units if not units.is_empty() else buildings
	if found.is_empty():
		if not add:
			select([])
		return
	if add:
		var ids := selection.filter(func(id):
			var e = world.get_entity(id)
			return e != null and e.team == team and e.is_building == units.is_empty())
		for id in found:
			if not id in ids:
				ids.append(id)
		select(ids)
	else:
		select(found)


# ---------------------------------------------------------------- orders

## Right click: pick the most sensible order for whatever is under the cursor.
func smart_command(target, ground: Vector2, tree: Vector2i, queued: bool) -> void:
	var units := selected_units()
	if units.is_empty():
		_set_rally(target, ground, tree)
		return
	var workers := selected_workers()
	var others := units.filter(func(u): return not u.is_worker())
	if target and target.team != 0 and target.team != team:
		world.command_attack(units, target, queued)
		view.marker(target.pos, Color(1, 0.2, 0.15), 0.9)
	elif target and target.team == 0 and not workers.is_empty():
		world.command_gather_gold(workers, target, queued)
		world.command_move(others, ground, queued)
		view.marker(target.pos, Color(1, 0.85, 0.2), 1.4)
	elif target and target.is_building and target.team == team and not workers.is_empty() \
			and (not target.complete or target.hp < target.max_hp):
		world.command_assist(workers, target, queued)
		world.command_move(others, ground, queued)
		view.marker(target.pos, Color(0.4, 0.8, 1), 1.3)
	elif target and target.is_building and target.team == team and workers.any(func(u):
			return u.carry > 0 and u.carry_kind in target.def.get("dropoff", [])):
		world.command_return(workers)
		view.marker(target.pos, Color(1, 0.85, 0.2), 1.3)
	elif target == null and tree.x >= 0 and not workers.is_empty():
		world.command_gather_wood(workers, tree, queued)
		world.command_move(others, ground, queued)
		view.marker(Vector2(tree) + Vector2(0.5, 0.5), Color(0.8, 0.55, 0.25), 0.7)
	else:
		world.command_move(units, ground, queued)
		view.marker(ground, Color(0.3, 1, 0.35))


func _set_rally(target, ground: Vector2, tree: Vector2i) -> void:
	for b in selected_buildings():
		if not b.def.has("trains"):
			continue
		b.rally = target.pos if target else ground
		b.rally_target = target.id if target else 0
		b.rally_tree = tree if target == null else Vector2i(-1, -1)
		view.marker(b.rally, Color(0.3, 1, 0.35))


## Explored tree under the cursor. Checks canopy height before ground level.
func tree_at(screen: Vector2) -> Vector2i:
	for h in [0.7, 0.2]:
		var t := Vector2i(rig.ground_point(screen, h).floor())
		if world.grid.inside(t) and world.grid.get_terrain(t) == world.Grid.TREE \
				and world.fog[world.grid.index(t)] > 0:
			return t
	return Vector2i(-1, -1)


func _target_click(target, ground: Vector2, tree: Vector2i, queued: bool) -> void:
	var units := selected_units()
	match mode:
		"ability":
			var hero = selected_hero()
			if hero:
				world.command_ability(hero, target.pos if target and target.team != team else ground, queued)
				view.marker(ground, Color(1.0, 0.55, 0.15), 1.2)
			mode = ""
		"attack":
			if target and target.team != 0 and target.id not in selection:
				world.command_attack(units, target, queued)
				view.marker(target.pos, Color(1, 0.2, 0.15), 0.9)
			else:
				world.command_move(units, ground, queued, true)
				view.marker(ground, Color(1, 0.45, 0.15))
		"move":
			world.command_move(units, ground, queued)
			view.marker(ground, Color(0.3, 1, 0.35))
		"patrol":
			world.command_patrol(units, ground, queued)
			view.marker(ground, Color(0.4, 0.8, 1))
		"repair":
			if target and target.is_building and target.team == team:
				world.command_assist(selected_workers(), target, queued)
				view.marker(target.pos, Color(0.4, 0.8, 1), 1.3)
	if not queued:
		mode = ""


## Order issued from the minimap.
func map_command(pos: Vector2, queued: bool) -> void:
	var target = null
	for e in world.entities.values():
		if e.is_building and world.is_visible_to_viewer(e) and e.rect().grow(0.5).has_point(pos):
			target = e
	var t := Vector2i(pos.floor())
	if mode in TARGET_MODES:
		_target_click(target, pos, Vector2i(-1, -1), queued)
	else:
		var is_tree: bool = world.grid.inside(t) and world.grid.get_terrain(t) == world.Grid.TREE \
			and world.fog[world.grid.index(t)] > 0
		smart_command(target, pos, t if is_tree else Vector2i(-1, -1), queued)


func ghost_tile() -> Vector2i:
	var size := int(Defs.buildings[place_type].size)
	var p: Vector2 = rig.ground_point(get_viewport().get_mouse_position())
	return Vector2i((p - Vector2.ONE * size * 0.5).round())


## Footprints that selected workers have already been told to build.
func planned_sites() -> Array:
	var out: Array = []
	for u in selected_workers():
		for o in [u.order] + u.queue:
			if o.get("type", "") == "build":
				var s := int(Defs.buildings[o.id].size)
				out.append(Rect2i(o.tile, Vector2i(s, s)))
	return out


func placement_ok(tile: Vector2i, queued: bool) -> bool:
	if not world.can_place(place_type, tile):
		return false
	var size := int(Defs.buildings[place_type].size)
	for y in size:
		for x in size:
			if world.fog[world.grid.index(tile + Vector2i(x, y))] == 0:
				return false
	if queued:
		for r: Rect2i in planned_sites():
			if r.intersects(Rect2i(tile, Vector2i(size, size))):
				return false
	return true


func _place(queued: bool) -> void:
	var workers := selected_workers()
	if workers.is_empty():
		mode = ""
		return
	var tile := ghost_tile()
	if not placement_ok(tile, queued):
		world.notice.emit(team, "Can't build there", Vector2(tile))
		return
	var centre := Vector2(tile) + Vector2.ONE
	# Send the least busy, then closest, worker.
	var cost := func(u) -> float:
		var busy: int = u.queue.size() + (1 if u.order_type() in ["build", "construct"] else 0)
		return busy * 1000.0 + u.pos.distance_to(centre)
	workers.sort_custom(func(a, b): return cost.call(a) < cost.call(b))
	if world.command_build(workers[0], place_type, tile, queued) and not queued:
		mode = ""


# ---------------------------------------------------------------- command card

func _cmd(id: String, label: String, key: String, tip: String, enabled: bool = true,
		icon: String = "", cost: Dictionary = {}) -> Dictionary:
	if icon == "":
		var glyphs := {"build_menu": "build_menu", "cancel_build": "cancel", "cancel_queue": "cancel"}
		icon = "cmd:" + glyphs.get(id, id)
	return {"id": id, "label": label, "key": key, "tip": tip, "enabled": enabled, "icon": icon, "cost": cost}


func selected_hero():
	for u in selected_units():
		if u.is_hero():
			return u
	return null


func _cost_text(cost: Dictionary) -> String:
	return "Gold %d   Wood %d" % [cost.gold, cost.wood]


func commands() -> Array:
	var out: Array = []
	if mode == "place" or mode in TARGET_MODES:
		return [_cmd("back", "Cancel", "Escape", "Cancel (Esc or right click)")]
	var units := selected_units()
	if mode == "build" and not selected_workers().is_empty():
		for id in selected_workers()[0].def.builds:
			var d: Dictionary = Defs.buildings[id]
			var missing := world.missing_requirements(team, d)
			var tip := "%s\n%s\n%s" % [d.name, d.description, _cost_text(d.cost)]
			if not missing.is_empty():
				tip += "\nRequires: " + ", ".join(missing)
			out.append(_cmd("build:" + id, d.name, d.hotkey, tip, missing.is_empty() and world.can_afford(team, d.cost),
				id, d.cost))
		out.append(_cmd("back", "Back", "Escape", "Back"))
		return out
	if not units.is_empty():
		var hero = selected_hero()
		if hero:
			var ab: Dictionary = hero.def.ability
			out.append(_cmd("ability", ab.name, "F", "%s\n%s\nCooldown %d s" % [ab.name, ab.description, ab.cooldown],
				hero.ability_cd <= 0.0, "cmd:" + ab.icon))
		out.append(_cmd("move", "Move", "M", "Move, ignoring enemies"))
		out.append(_cmd("attack", "Attack", "A", "Attack a target, or attack-move to a spot"))
		out.append(_cmd("stop", "Stop", "S", "Stop and clear orders"))
		out.append(_cmd("hold", "Hold", "H", "Hold position: fight without chasing"))
		out.append(_cmd("patrol", "Patrol", "P", "Patrol between here and a spot"))
		if not selected_workers().is_empty():
			out.append(_cmd("build_menu", "Build", "B", "Construct a building"))
			out.append(_cmd("repair", "Repair", "R", "Repair or finish a building"))
			if selected_workers().any(func(u): return u.carry > 0):
				out.append(_cmd("return", "Return", "C", "Return carried resources"))
		return out
	var blds := selected_buildings()
	if blds.is_empty():
		return out
	var b = blds[0]
	if not b.complete:
		return [_cmd("cancel_build", "Cancel", "X", "Cancel construction (75% refund)")]
	for id in b.def.get("trains", []):
		var d: Dictionary = Defs.units[id]
		var missing := world.missing_requirements(team, d)
		var tip := "Train %s\n%s\n%s   Food %d" % [d.name, d.description, _cost_text(d.cost), d.food]
		if not missing.is_empty():
			tip += "\nRequires: " + ", ".join(missing)
		out.append(_cmd("train:" + id, d.name, d.hotkey, tip, missing.is_empty() and world.can_afford(team, d.cost),
			id, d.cost))
	for id in b.def.get("upgrades", []):
		if world.players[team].upgrades.has(id) or world.is_researching(team, id):
			continue
		var d: Dictionary = Defs.upgrades[id]
		out.append(_cmd("research:" + id, d.name, d.hotkey, "%s\n%s\n%s" % [d.name, d.description, _cost_text(d.cost)],
			world.can_afford(team, d.cost), "upgrade:" + id, d.cost))
	if not b.queue.is_empty():
		out.append(_cmd("cancel_queue", "Cancel", "X", "Cancel the last item in the queue"))
	return out


func run_command(id: String, queued: bool = false) -> void:
	var parts := id.split(":")
	match parts[0]:
		"ability":
			var hero = selected_hero()
			if hero and hero.ability_cd <= 0.0:
				if hero.def.ability.type == "blast":
					mode = "ability"
				else:
					world.command_ability(hero, hero.pos)
					mode = ""
		"move", "attack", "patrol", "repair":
			mode = parts[0]
		"stop", "hold":
			world.command_simple(selected_units(), parts[0])
			mode = ""
		"return":
			world.command_return(selected_workers())
		"build_menu":
			mode = "build"
		"build":
			mode = "place"
			place_type = parts[1]
		"back":
			mode = "build" if mode == "place" else ""
		"train":
			var able := selected_buildings().filter(func(b): return b.complete and parts[1] in b.def.get("trains", []))
			able.sort_custom(func(a, b): return a.queue.size() < b.queue.size())
			if not able.is_empty():
				for i in (5 if queued else 1):
					able.sort_custom(func(a, b): return a.queue.size() < b.queue.size())
					if not world.train(able[0], parts[1]):
						break
		"research":
			var blds := selected_buildings()
			if not blds.is_empty():
				world.research(blds[0], parts[1])
		"cancel_build":
			for b in selected_buildings():
				world.cancel_construction(b)
		"cancel_queue":
			var blds := selected_buildings()
			if not blds.is_empty():
				world.cancel_queue(blds[0], blds[0].queue.size() - 1)


# ---------------------------------------------------------------- shortcuts

func idle_workers() -> Array:
	return world.units_of(team).filter(func(u): return u.is_worker() and u.order.is_empty())


func select_idle_worker() -> void:
	var idle := idle_workers()
	if idle.is_empty():
		return
	_idle_cycle = (_idle_cycle + 1) % idle.size()
	select([idle[_idle_cycle].id])
	rig.focus = idle[_idle_cycle].pos


## Select your hero; press again to jump the camera to them.
func select_hero() -> void:
	var hero = world.get_hero(team)
	if hero == null:
		return
	if selection == [hero.id]:
		rig.focus = hero.pos
	else:
		select([hero.id])


func select_army() -> void:
	select(world.units_of(team).filter(func(u): return not u.is_worker()).map(func(u): return u.id))


func select_hall() -> void:
	var halls := world.buildings_of(team, "town_hall")
	if halls.is_empty():
		return
	_hall_cycle = (_hall_cycle + 1) % halls.size()
	select([halls[_hall_cycle].id])
	rig.focus = halls[_hall_cycle].pos


func _group_key(n: int, assign: bool, add: bool) -> void:
	if assign:
		groups[n] = selection.duplicate()
		return
	if add:
		var g: Array = groups.get(n, [])
		for id in selection:
			if not id in g:
				g.append(id)
		groups[n] = g
		return
	var ids: Array = groups.get(n, []).filter(func(id): return world.get_entity(id) != null)
	if ids.is_empty():
		return
	var now := Time.get_ticks_msec()
	if _last_group_key == n and now - _last_group_time < 400:
		var centre := Vector2.ZERO
		for id in ids:
			centre += world.get_entity(id).pos
		rig.focus = centre / ids.size()
	_last_group_key = n
	_last_group_time = now
	select(ids)


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	# Finish a selection drag even if the button is released over the HUD.
	if dragging and event is InputEventMouseMotion:
		drag_end = event.position
	if dragging and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		dragging = false
		drag_end = event.position
		var rect := Rect2(drag_start, Vector2.ZERO).expand(drag_end)
		if rect.size.length() > 8.0:
			_box_select(rect, event.shift_pressed)
		else:
			_click_select(drag_end, event.shift_pressed, event.ctrl_pressed)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var screen: Vector2 = event.position
		if event.button_index == MOUSE_BUTTON_LEFT:
			if mode == "place":
				_place(event.shift_pressed)
			elif mode in TARGET_MODES:
				_target_click(pick(screen), rig.ground_point(screen), tree_at(screen), event.shift_pressed)
			elif event.double_click:
				_click_select(screen, event.shift_pressed, true)
			else:
				dragging = true
				drag_start = screen
				drag_end = screen
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if mode != "" and mode != "build":
				mode = ""
			else:
				mode = ""
				smart_command(pick(screen), rig.ground_point(screen), tree_at(screen), event.shift_pressed)
	elif event is InputEventKey and event.pressed and not event.echo:
		if _key(event):
			get_viewport().set_input_as_handled()


func _key(event: InputEventKey) -> bool:
	var code := event.keycode
	var digit := event.physical_keycode
	if digit >= KEY_0 and digit <= KEY_9:
		_group_key(digit - KEY_0, event.ctrl_pressed or event.meta_pressed, event.shift_pressed)
		return true
	match code:
		KEY_PERIOD:
			select_idle_worker()
			return true
		KEY_F1:
			select_hero()
			return true
		KEY_F2:
			select_army()
			return true
		KEY_BACKSPACE:
			select_hall()
			return true
		KEY_SPACE:
			if last_alert != Vector2.INF:
				rig.focus = last_alert
			elif not selected().is_empty():
				rig.focus = selected()[0].pos
			return true
		KEY_HOME:
			rig.yaw = 0.0
			rig.target_distance = 26.0
			return true
	var name := OS.get_keycode_string(code)
	for c in commands():
		if c.key == name and c.enabled:
			run_command(c.id, event.shift_pressed)
			return true
	return false


func _process(_delta: float) -> void:
	var mouse := get_viewport().get_mouse_position()
	var e = null
	if get_viewport().gui_get_hovered_control() == null and not dragging:
		e = pick(mouse)
	hover_id = e.id if e else 0
	if mode in ["build", "place", "repair"] and selected_workers().is_empty():
		mode = ""
	if mode != "" and selected_units().is_empty():
		mode = ""
	if mode == "place":
		var tile := ghost_tile()
		view.set_ghost(place_type, tile, placement_ok(tile, Input.is_key_pressed(KEY_SHIFT)))
	else:
		view.set_ghost("", Vector2i.ZERO, false)
	var caster = selected_hero()
	if mode == "ability" and (caster == null or caster.ability_cd > 0.0):
		mode = ""
	if mode == "ability":
		view.set_aim(rig.ground_point(mouse), caster.def.ability.radius, caster.pos, caster.def.ability.range)
	else:
		view.set_aim(Vector2.ZERO, 0.0)
	var shape := Input.CURSOR_ARROW
	if mode in TARGET_MODES:
		shape = Input.CURSOR_CROSS
	elif e:
		shape = Input.CURSOR_POINTING_HAND
	Input.set_default_cursor_shape(shape)
