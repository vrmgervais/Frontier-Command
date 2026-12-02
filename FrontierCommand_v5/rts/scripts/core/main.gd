extends Node
## Switches between the main menu and a match.

const Game := preload("res://scripts/core/game.gd")
const Menu := preload("res://scripts/ui/menu.gd")
const Icons := preload("res://scripts/ui/icons.gd")
const SaveStore := preload("res://scripts/core/save_store.gd")

var map_id := "green_valley"
var difficulty := "normal"
var hero := "hero_knight"
var icons := Icons.new()
## Scenery choices from the menu.
var options := {"time": "cycle", "weather": "changing"}
var current: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(icons)
	show_menu()


func _swap(node: Node) -> void:
	get_tree().paused = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	if current:
		remove_child(current)
		current.queue_free()
	current = node
	add_child(node)


func show_menu() -> void:
	var menu := Menu.new()
	_swap(menu)
	menu.setup(map_id, difficulty, hero, icons, options)
	menu.start_requested.connect(func(m, d, h):
		map_id = m
		difficulty = d
		hero = h
		start_game.call_deferred())
	menu.load_requested.connect(load_game)


## Continues a saved game from the given slot.
func load_game(slot: String) -> void:
	var state := SaveStore.read(slot)
	if state.is_empty():
		return
	map_id = state.map
	difficulty = state.difficulty
	hero = state.world.players[1].hero_type
	options = state.options.duplicate()
	start_game.call_deferred(state)


func start_game(loaded: Dictionary = {}) -> void:
	var game := Game.new()
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	_swap(game)
	game.setup(map_id, difficulty, hero, icons, options, loaded)
	if not game.loaded_ok:
		push_warning("That saved game does not fit this version of the maps.")
		show_menu.call_deferred()
		return
	game.hud.restart_requested.connect(func(): start_game.call_deferred())
	game.hud.menu_requested.connect(func(): show_menu.call_deferred())


func toggle_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		toggle_fullscreen()
