extends CanvasLayer
## In-game interface: resources, minimap, selection details, command card,
## messages, pause and result screens.

signal restart_requested
signal menu_requested

const Defs := preload("res://scripts/core/defs.gd")
const UI := preload("res://scripts/ui/ui_theme.gd")
const SaveList := preload("res://scripts/ui/save_list.gd")
const SaveStore := preload("res://scripts/core/save_store.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const Overlay := preload("res://scripts/ui/overlay.gd")
const BAR := 214.0

var world
var controller
var rig
var _root: Control
var _gold: Label
var _wood: Label
var _food: Label
var _clock: Label
var _sky: Label
var atmosphere
var _idle_button: Button
var _info: VBoxContainer
var _grid: GridContainer
var _messages: VBoxContainer
var _hint: Label
var _pause: Control
## Set by the game: save to a slot (may take a frame) and load from a slot.
var save_cb: Callable
var load_cb: Callable
var _pause_box: VBoxContainer
var _card_signature := ""
var _info_signature := ""
var _live: Array = []  # callables that refresh dynamic widgets
var _card_live := Callable()
var _over := false
var icons
var _hero_panel: PanelContainer
var _hero_bar: ProgressBar
var _hero_text: Label
var _hero_button: Button


func setup(w, c, r, i, atmo) -> void:
	icons = i
	atmosphere = atmo
	world = w
	controller = c
	rig = r
	layer = 1
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UI.make()
	add_child(_root)
	var overlay := Overlay.new()
	overlay.world = w
	overlay.controller = c
	overlay.rig = r
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(overlay)
	_build_top()
	_build_bottom()
	_build_hero_panel()
	_messages = VBoxContainer.new()
	_messages.position = Vector2(250, 62)
	_messages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_messages)
	_hint = UI.label("", 18, UI.GOLD)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -BAR - 34
	_hint.offset_bottom = -BAR - 6
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hint)
	w.notice.connect(_on_notice)
	w.game_over.connect(_on_game_over)


func _build_top() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_root.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	bar.add_child(row)
	_gold = UI.label("", 20, Color(1.0, 0.82, 0.25))
	_wood = UI.label("", 20, Color(0.82, 0.62, 0.38))
	_food = UI.label("", 20)
	_clock = UI.label("", 18, Color(0.65, 0.68, 0.75))
	_sky = UI.label("", 16, Color(0.65, 0.75, 0.9))
	for l in [_gold, _wood, _food, _clock, _sky]:
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_theme_constant_override("separation", 28)
	_idle_button = UI.button("", controller.select_idle_worker, Vector2(180, 32))
	row.add_child(_idle_button)
	row.add_child(UI.button("Army (F2)", controller.select_army, Vector2(110, 32)))
	row.add_child(UI.button("Menu (Esc)", toggle_pause, Vector2(120, 32)))


func _build_bottom() -> void:
	var bar := HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -BAR
	bar.add_theme_constant_override("separation", 0)
	_root.add_child(bar)
	var map_panel := PanelContainer.new()
	bar.add_child(map_panel)
	var minimap := Minimap.new()
	minimap.custom_minimum_size = Vector2(BAR - 18, BAR - 18)
	minimap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_panel.add_child(minimap)
	minimap.setup(world, controller, rig)
	var info_panel := PanelContainer.new()
	info_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_panel.clip_contents = true
	bar.add_child(info_panel)
	_info = VBoxContainer.new()
	info_panel.add_child(_info)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(5 * 80 + 4 * 6 + 20, 0)
	bar.add_child(card)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	card.add_child(_grid)


func _build_hero_panel() -> void:
	_hero_panel = PanelContainer.new()
	_hero_panel.position = Vector2(8, 62)
	_root.add_child(_hero_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_hero_panel.add_child(row)
	var type: String = world.players[controller.team].hero_type
	_hero_button = UI.icon_button(icons.get_icon(type), controller.select_hero,
		"Your hero. Click to select, click again to jump to them (F1).", Vector2(72, 72), "F1")
	row.add_child(_hero_button)
	var column := VBoxContainer.new()
	row.add_child(column)
	column.add_child(UI.label(Defs.units[type].name, 16, UI.GOLD))
	_hero_bar = ProgressBar.new()
	_hero_bar.custom_minimum_size = Vector2(128, 12)
	_hero_bar.show_percentage = false
	column.add_child(_hero_bar)
	_hero_text = UI.label("", 13)
	column.add_child(_hero_text)


func _update_hero_panel() -> void:
	var hero = world.get_hero(controller.team)
	var picture: Control = _hero_button.get_node("Picture")
	_hero_button.disabled = hero == null
	picture.modulate = Color.WHITE if hero else Color(0.3, 0.3, 0.34)
	if hero == null:
		_hero_bar.value = 0
		var wait: float = world.players[controller.team].respawn
		_hero_text.text = "Returns in %d s" % ceili(wait) if wait > 0.5 else "Needs a building"
		return
	_hero_bar.max_value = hero.max_hp
	_hero_bar.value = hero.hp
	var ability: String = hero.def.ability.name
	_hero_text.text = "%s ready (F)" % ability if hero.ability_cd <= 0.0 else "%s: %d s" % [ability, ceili(hero.ability_cd)]


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _process(_delta: float) -> void:
	if world == null:
		return
	var p: Dictionary = world.players[controller.team]
	var used: int = world.food_used(controller.team)
	var cap: int = world.food_cap(controller.team)
	_gold.text = "Gold  %d" % p.gold
	_wood.text = "Wood  %d" % p.wood
	_food.text = "Food  %d / %d" % [used, cap]
	_food.add_theme_color_override("font_color", Color(1, 0.4, 0.3) if used >= cap else Color(0.92, 0.92, 0.9))
	_clock.text = "%02d:%02d" % [int(world.time) / 60, int(world.time) % 60]
	_sky.text = "Day %d  %s  ·  %s" % [atmosphere.day, atmosphere.clock_text(), atmosphere.weather_name()]
	var idle: int = controller.idle_workers().size()
	_idle_button.text = "Idle workers: %d  ( . )" % idle
	_idle_button.disabled = idle == 0
	_update_hero_panel()
	_refresh_card()
	if _card_live.is_valid():
		_card_live.call()
	_refresh_info()
	for f in _live:
		f.call()
	var hints := {"attack": "Attack: click an enemy or a destination", "move": "Move: click a destination",
		"patrol": "Patrol: click a destination", "repair": "Repair: click your building",
		"ability": "Ability: click where it should land  -  Right click to cancel",
		"place": "Click to place  -  Shift+click to queue several  -  Right click to cancel"}
	_hint.text = hints.get(controller.mode, "")


func _refresh_card() -> void:
	var cmds: Array = controller.commands()
	var signature := str(cmds)
	if signature == _card_signature:
		return
	_card_signature = signature
	_clear(_grid)
	_card_live = Callable()
	for c in cmds:
		var key: String = "Esc" if c.key == "Escape" else c.key
		var b := UI.icon_button(icons.get_icon(c.icon),
			func(): controller.run_command(c.id, Input.is_key_pressed(KEY_SHIFT)), c.tip, Vector2(80, 90), key, c.cost)
		b.disabled = not c.enabled
		if not c.enabled:
			b.get_node("Picture").modulate = Color(0.45, 0.45, 0.5, 0.75)
		if c.id == "ability":
			var wait := UI.label("", 28, Color.WHITE)
			wait.add_theme_constant_override("outline_size", 8)
			wait.add_theme_color_override("font_outline_color", Color.BLACK)
			wait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			wait.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			wait.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(wait)
			_card_live = func():
				var hero = controller.selected_hero()
				wait.text = str(ceili(hero.ability_cd)) if hero and hero.ability_cd > 0.0 else ""
			_card_live.call()
		_grid.add_child(b)


func _refresh_info() -> void:
	var sel: Array = controller.selected()
	var signature := str(controller.selection)
	if sel.size() == 1:
		var e = sel[0]
		if e.is_building:
			signature += str(e.complete, e.queue.map(func(q): return q.id))
	if signature == _info_signature:
		return
	_info_signature = signature
	_live.clear()
	_clear(_info)
	if sel.is_empty():
		_info.add_child(UI.label("Nothing selected", 18, Color(0.6, 0.62, 0.68)))
		_info.add_child(UI.label("Drag a box around your units, or click a building.\nPress Esc for the menu and the full list of controls.", 15, Color(0.6, 0.62, 0.68)))
	elif sel.size() == 1:
		_single_info(sel[0])
	else:
		_group_info(sel)


func _health_bar(e, width: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(width, 14)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bar.show_percentage = false
	bar.max_value = e.max_hp
	_live.append(func(): bar.value = e.hp)
	return bar


## Portrait on the left, details on the right.
func _single_info(e) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_info.add_child(row)
	var portrait := TextureRect.new()
	portrait.texture = icons.get_icon(e.type_id)
	portrait.custom_minimum_size = Vector2(130, 130)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(portrait)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	_details(e, column)


func _details(e, column: VBoxContainer) -> void:
	var owner_name: String = ["Neutral", "Yours", "Enemy"][0 if e.team == 0 else (1 if e.team == controller.team else 2)]
	column.add_child(UI.label("%s  (%s)" % [e.def.name, owner_name], 22, UI.GOLD))
	if e.type_id != "gold_mine":
		column.add_child(_health_bar(e, 320))
	var stats := UI.label("", 15)
	column.add_child(stats)
	_live.append(func():
		var parts: Array = []
		if e.type_id == "gold_mine":
			parts.append("Gold remaining: %d" % e.gold)
		else:
			parts.append("HP %d / %d" % [ceili(e.hp), e.max_hp])
			if e.def.has("damage"):
				parts.append("Damage %d" % world.stat(e, "damage"))
				parts.append("Range %s" % (str(int(e.def.range)) if e.def.range >= 1 else "melee"))
			parts.append("Armour %d" % world.stat(e, "armor"))
		if not e.is_building:
			if e.carry > 0:
				parts.append("Carrying %d %s" % [e.carry, e.carry_kind])
			if e.team == controller.team:
				var names := {"idle": "Idle", "move": "Moving", "amove": "Attack-moving", "attack": "Attacking",
					"hold": "Holding", "patrol": "Patrolling", "gather_gold": "Mining gold",
					"gather_wood": "Chopping wood", "return": "Returning", "build": "Going to build",
					"construct": "Working", "cast": "Casting"}
				parts.append(names.get(e.order_type(), ""))
		stats.text = "    ".join(parts))
	if not e.is_building or e.team != controller.team:
		column.add_child(UI.label(e.def.description, 14, Color(0.65, 0.67, 0.72)))
		return
	if not e.complete:
		var l := UI.label("", 16, Color(0.5, 0.8, 1.0))
		column.add_child(l)
		_live.append(func(): l.text = "Under construction: %d%%  (workers must keep building)" % int(e.progress * 100))
		return
	if e.queue.is_empty():
		var text: String = e.def.description
		if e.def.has("trains"):
			text += "\nRight click the map to set a rally point."
		column.add_child(UI.label(text, 14, Color(0.65, 0.67, 0.72)))
		return
	var progress := ProgressBar.new()
	progress.custom_minimum_size = Vector2(320, 18)
	progress.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	progress.max_value = 1.0
	progress.step = 0.001
	column.add_child(progress)
	_live.append(func():
		if not e.queue.is_empty():
			progress.value = e.queue[0].time / e.queue[0].total)
	var row := HBoxContainer.new()
	column.add_child(row)
	for i in e.queue.size():
		var item: Dictionary = e.queue[i]
		var upgrade: bool = item.kind == "upgrade"
		var item_name: String = Defs.upgrades[item.id].name if upgrade else Defs.units[item.id].name
		row.add_child(UI.icon_button(icons.get_icon("upgrade:" + item.id if upgrade else item.id),
			func(): world.cancel_queue(e, i), "%s\nClick to cancel (full refund)" % item_name, Vector2(64, 64)))


func _group_info(sel: Array) -> void:
	_info.add_child(UI.label("%d selected" % sel.size(), 18, UI.GOLD))
	var flow := HFlowContainer.new()
	flow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info.add_child(flow)
	for i in mini(sel.size(), 30):
		var e = sel[i]
		var b := UI.icon_button(icons.get_icon(e.type_id), func():
			if Input.is_key_pressed(KEY_SHIFT):
				controller.selection.erase(e.id)
			else:
				controller.select([e.id]), "%s\nClick to select, Shift+click to remove" % e.def.name, Vector2(54, 60))
		var health := ColorRect.new()
		health.mouse_filter = Control.MOUSE_FILTER_IGNORE
		health.position = Vector2(5, 52)
		b.add_child(health)
		b.get_node("Picture").offset_bottom = -9
		flow.add_child(b)
		_live.append(func():
			var f: float = clampf(e.hp / e.max_hp, 0.0, 1.0)
			health.size = Vector2(44 * f, 4)
			health.color = Color(0.3, 0.9, 0.3) if f > 0.6 else (Color(0.95, 0.8, 0.2) if f > 0.3 else Color(0.95, 0.25, 0.2)))
	if sel.size() > 30:
		flow.add_child(UI.label("+%d more" % (sel.size() - 30)))


func _on_notice(team: int, text: String, pos: Vector2) -> void:
	if team != controller.team:
		return
	if text.begins_with("We are under"):
		controller.last_alert = pos
		text += "  (Space to look)"
	if _messages.get_child_count() > 0 and _messages.get_child(-1).text == text:
		return
	var l := UI.label(text, 17)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_messages.add_child(l)
	if _messages.get_child_count() > 5:
		var old := _messages.get_child(0)
		_messages.remove_child(old)
		old.queue_free()
	var tween := l.create_tween()
	tween.tween_interval(4.0)
	tween.tween_property(l, "modulate:a", 0.0, 1.0)
	tween.tween_callback(l.queue_free)


# ---------------------------------------------------------------- overlays

func _modal(title: String, width: float = 360.0) -> VBoxContainer:
	if _pause:
		_pause.queue_free()
	_pause = ColorRect.new()
	_pause.color = Color(0, 0, 0, 0.6)
	_pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_pause)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(centre)
	var panel := PanelContainer.new()
	centre.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(width, 0)
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var l := UI.label(title, 30, UI.GOLD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	return box


func toggle_pause() -> void:
	if _over:
		return
	if get_tree().paused:
		get_tree().paused = false
		_pause.queue_free()
		_pause = null
		return
	get_tree().paused = true
	_pause_menu()


func _pause_menu() -> void:
	var box := _modal("Paused")
	box.add_child(UI.button("Resume", toggle_pause))
	box.add_child(UI.button("Save game", func(): _slots_page("save")))
	box.add_child(UI.button("Load game", func(): _slots_page("load")))
	box.add_child(UI.button("Controls", _show_controls))
	var edge := UI.button("", func(): pass)
	edge.text = "Edge scrolling: %s" % ("On" if rig.edge_scroll else "Off")
	edge.pressed.connect(func():
		rig.edge_scroll = not rig.edge_scroll
		edge.text = "Edge scrolling: %s" % ("On" if rig.edge_scroll else "Off"))
	box.add_child(edge)
	var clouds := UI.button("", func(): pass)
	clouds.text = "Clouds overhead: %s" % ("On" if atmosphere.clouds_visible else "Off")
	clouds.pressed.connect(func():
		atmosphere.clouds_visible = not atmosphere.clouds_visible
		clouds.text = "Clouds overhead: %s" % ("On" if atmosphere.clouds_visible else "Off")
		atmosphere.advance(0.0))
	box.add_child(clouds)
	box.add_child(UI.button("Full screen (F11)", func(): get_tree().root.get_node("Main").toggle_fullscreen()))
	box.add_child(UI.button("Restart", func(): restart_requested.emit()))
	box.add_child(UI.button("Main menu", func(): menu_requested.emit()))
	box.add_child(UI.button("Quit game", func(): get_tree().quit()))


func _slots_page(mode: String) -> void:
	var box := _modal("Save game" if mode == "save" else "Load game", 620.0)
	SaveList.fill(box, mode, save_cb if mode == "save" else load_cb, _pause_menu)


func _show_controls() -> void:
	var box := _modal("Controls")
	box.add_child(UI.label(UI.HELP, 15))
	box.add_child(UI.button("Back", _pause_menu))


func _on_game_over(winner: int) -> void:
	_over = true
	get_tree().paused = true
	var box := _modal("Victory!" if winner == controller.team else "Defeat")
	var l := UI.label("Time: %02d:%02d" % [int(world.time) / 60, int(world.time) % 60])
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	box.add_child(UI.button("Play again", func(): restart_requested.emit()))
	box.add_child(UI.button("Main menu", func(): menu_requested.emit()))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and not _over:
		if event.keycode == KEY_F5 and not get_tree().paused:
			save_cb.call("quick", false)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_F9:
			if SaveStore.exists("quick"):
				load_cb.call("quick")
			else:
				_on_notice(controller.team, "There is no quick save yet (F5)", Vector2.ZERO)
			get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_F10]:
		# Esc first backs out of a command or the build menu.
		if event.keycode == KEY_ESCAPE and not get_tree().paused and controller.mode != "":
			controller.run_command("back")
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()
