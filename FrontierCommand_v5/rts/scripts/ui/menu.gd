extends Control

signal start_requested(map_id: String, difficulty: String, hero: String)
signal load_requested(slot: String)

const Defs := preload("res://scripts/core/defs.gd")
const UI := preload("res://scripts/ui/ui_theme.gd")
const SaveList := preload("res://scripts/ui/save_list.gd")
const SaveStore := preload("res://scripts/core/save_store.gd")

const LEVELS := ["easy", "normal", "hard"]

var _map: OptionButton
var _level: OptionButton
var _description: Label
var _box: VBoxContainer
var _hero := "hero_knight"
var _icons
var _options: Dictionary = {}

const TIMES := [["cycle", "Day and night cycle"], ["day", "Always day"], ["dawn", "Always dawn"], ["dusk", "Always dusk"], ["night", "Always night"]]


func setup(map_id: String, difficulty: String, hero: String, icons, options: Dictionary) -> void:
	Defs.load_all()
	_options = options
	_hero = hero
	_icons = icons
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UI.make()
	var bg := TextureRect.new()
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(0.09, 0.13, 0.22), Color(0.07, 0.15, 0.09)])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill_to = Vector2(0, 1)
	bg.texture = tex
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var panel := PanelContainer.new()
	centre.add_child(panel)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(460, 0)
	_box.add_theme_constant_override("separation", 8)
	panel.add_child(_box)
	_main_page(map_id, difficulty)


func _title(text: String, size_px: int) -> void:
	var l := UI.label(text, size_px, UI.GOLD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(l)


func _main_page(map_id: String, difficulty: String) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_box.custom_minimum_size.x = 460
	_title("FRONTIER COMMAND", 38)
	_box.add_child(UI.label("Map"))
	_map = OptionButton.new()
	var ids := Defs.map_ids()
	for id in ids:
		_map.add_item(Defs.maps[id].name)
	_map.select(maxi(0, ids.find(map_id)))
	_box.add_child(_map)
	_description = UI.label(Defs.maps[ids[_map.selected]].description, 14, Color(0.65, 0.68, 0.75))
	_box.add_child(_description)
	_map.item_selected.connect(func(i): _description.text = Defs.maps[ids[i]].description)
	_box.add_child(UI.label("Opponent"))
	_level = OptionButton.new()
	for l in LEVELS:
		_level.add_item(l.capitalize())
	_level.select(LEVELS.find(difficulty))
	_box.add_child(_level)
	_hero_picker()
	_scenery_pickers()
	_box.add_child(UI.button("Start game", func():
		start_requested.emit(ids[_map.selected], LEVELS[_level.selected], _hero), Vector2(0, 52)))
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 8)
	_box.add_child(info)
	for entry in [["Load game", _load_page], ["How to play", _help_page], ["Credits", _credits_page]]:
		var page: Callable = entry[1]
		var b := UI.button(entry[0], func(): page.call(ids[_map.selected], LEVELS[_level.selected]))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(b)
	_box.add_child(UI.button("Full screen (F11)", func(): get_tree().root.get_node("Main").toggle_fullscreen()))
	_box.add_child(UI.button("Quit", func(): get_tree().quit()))


## Time of day and weather. The dictionary is shared with Main, so choices are
## remembered between matches.
func _scenery_pickers() -> void:
	var weathers: Array = [["changing", "Changing weather"]]
	for t in Defs.environment.weather.types:
		weathers.append([t.id, t.name])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_box.add_child(row)
	for entry in [["Time", "time", TIMES], ["Weather", "weather", weathers]]:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(column)
		column.add_child(UI.label(entry[0]))
		var picker := OptionButton.new()
		var key: String = entry[1]
		var choices: Array = entry[2]
		for i in choices.size():
			picker.add_item(choices[i][1])
			if choices[i][0] == _options.get(key, ""):
				picker.select(i)
		picker.item_selected.connect(func(i): _options[key] = choices[i][0])
		column.add_child(picker)


func _hero_picker() -> void:
	_box.add_child(UI.label("Your hero"))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	_box.add_child(row)
	var about := UI.label("", 14, Color(0.65, 0.68, 0.75))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(0, 62)
	var describe := func(id: String):
		var d: Dictionary = Defs.heroes[id]
		about.text = "%s  %s\n%s: %s" % [d.name.to_upper() + ".", d.description, d.ability.name, d.ability.description]
	var group := ButtonGroup.new()
	for id in Defs.hero_ids():
		var column := VBoxContainer.new()
		row.add_child(column)
		var b := UI.icon_button(_icons.get_icon(id), func():
			_hero = id
			describe.call(id), Defs.heroes[id].name, Vector2(104, 104))
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = id == _hero
		column.add_child(b)
		var l := UI.label(Defs.heroes[id].name, 14)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(l)
	_box.add_child(about)
	describe.call(_hero)


func _load_page(map_id: String, difficulty: String) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_box.custom_minimum_size.x = 620
	_title("Load game", 30)
	SaveList.fill(_box, "load", func(slot): load_requested.emit(slot), func(): _main_page(map_id, difficulty))


func _help_page(map_id: String, difficulty: String) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_title("How to play", 30)
	_box.add_child(UI.label("Destroy every enemy building. Workers gather gold and wood;\nfarms raise your food limit; barracks train your army.\nYour hero returns 60 seconds after falling.", 15, Color(0.75, 0.85, 0.75)))
	_box.add_child(UI.label(UI.HELP, 14))
	_box.add_child(UI.button("Back", func(): _main_page(map_id, difficulty)))


func _credits_page(map_id: String, difficulty: String) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_title("Credits", 30)
	_box.add_child(UI.label("Programming", 18, UI.GOLD))
	_box.add_child(UI.label("Claude, an AI assistant made by Anthropic", 15))
	_box.add_child(UI.label("3D models and animations", 18, UI.GOLD))
	_box.add_child(UI.label("Kay Lousberg  -  www.kaylousberg.com\nKayKit Medieval Hexagon and Adventurers packs (CC0)", 15))
	_box.add_child(UI.button("Visit Kay Lousberg's website", func(): OS.shell_open("https://www.kaylousberg.com")))
	_box.add_child(UI.label("Engine", 18, UI.GOLD))
	_box.add_child(UI.label("Made with Godot Engine  -  godotengine.org", 15))
	var licences := TextEdit.new()
	licences.editable = false
	licences.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	licences.custom_minimum_size = Vector2(0, 260)
	licences.add_theme_font_size_override("font_size", 11)
	licences.add_theme_color_override("font_readonly_color", Color(0.78, 0.8, 0.84))
	licences.text = _engine_licences()
	_box.add_child(licences)
	_box.add_child(UI.button("Back", func(): _main_page(map_id, difficulty)))


## The licence notices for Godot and the libraries built into it, as reported
## by the running engine so they always match its version.
func _engine_licences() -> String:
	var text := Engine.get_license_text() + "\n\nTHIRD-PARTY COMPONENTS\n"
	for component in Engine.get_copyright_info():
		text += "\n%s\n" % component.name
		for part in component.parts:
			for holder in part.copyright:
				text += "  (c) %s\n" % holder
			text += "  License: %s\n" % part.license
	var licenses := Engine.get_license_info()
	for id in licenses:
		text += "\n\n--- %s ---\n\n%s" % [id, licenses[id]]
	return text
