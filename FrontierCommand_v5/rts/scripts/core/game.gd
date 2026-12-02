extends Node
## One match: owns the simulation and connects the AI, view, controls and HUD.

const World := preload("res://scripts/sim/world.gd")
const AI := preload("res://scripts/ai/ai_player.gd")
const GameView := preload("res://scripts/view/game_view.gd")
const CameraRig := preload("res://scripts/controls/camera_rig.gd")
const Controller := preload("res://scripts/controls/controller.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Defs := preload("res://scripts/core/defs.gd")
const SaveStore := preload("res://scripts/core/save_store.gd")

## Game seconds between automatic saves.
const AUTOSAVE_EVERY := 150.0

var world := World.new()
var ai := AI.new()
var view := GameView.new()
var rig := CameraRig.new()
var controller := Controller.new()
var hud := Hud.new()
var difficulty := "normal"
var options: Dictionary = {}
## False if a saved game could not be restored.
var loaded_ok := true
var _next_autosave := AUTOSAVE_EVERY


func setup(map_id: String, difficulty_id: String, hero: String, icons, scenery: Dictionary = {}, loaded: Dictionary = {}) -> void:
	difficulty = difficulty_id
	options = scenery
	world.setup(map_id, {1: hero} if hero != "" else {})
	if not loaded.is_empty() and not world.restore(loaded.world):
		loaded_ok = false
		set_physics_process(false)
		set_process(false)
		return
	ai.setup(world, 2, difficulty)
	if not loaded.is_empty():
		ai.restore(loaded.ai)
	add_child(view)
	view.setup(world, rig, options)
	add_child(rig)
	var start: Vector2 = Vector2(world.starts[0]) + Vector2(3, 4)
	rig.setup(Vector2(world.grid.width, world.grid.height), start)
	add_child(controller)
	controller.setup(world, view, rig)
	add_child(hud)
	# The HUD keeps working while the game is paused.
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	hud.setup(world, controller, rig, icons, view.atmosphere)
	hud.save_cb = save_to
	hud.load_cb = func(slot: String): get_tree().root.get_node("Main").load_game(slot)
	if not loaded.is_empty():
		view.atmosphere.restore(loaded.sky)
		var cam: Dictionary = loaded.camera
		rig.focus = cam.focus
		rig.distance = float(cam.distance)
		rig.target_distance = float(cam.distance)
		rig.yaw = float(cam.yaw)
		controller.groups = loaded.get("groups", {}).duplicate(true)
	_next_autosave = world.time + AUTOSAVE_EVERY


## Everything stored in a save file.
func capture() -> Dictionary:
	return {"map": world.loaded_map, "difficulty": difficulty, "options": options.duplicate(),
		"world": world.snapshot(), "ai": ai.snapshot(), "sky": view.atmosphere.snapshot(),
		"camera": {"focus": rig.focus, "distance": rig.target_distance, "yaw": rig.yaw},
		"groups": controller.groups.duplicate(true)}


func describe() -> Dictionary:
	var hero_id: String = world.players[1].hero_type
	return {"map": Defs.maps[world.loaded_map].name, "difficulty": difficulty.capitalize(),
		"hero": Defs.units[hero_id].name, "time": world.time,
		"sky": "Day %d  %s" % [view.atmosphere.day, view.atmosphere.clock_text()],
		"saved": Time.get_datetime_string_from_system(false, true)}


## Writes the current game to a slot. `clean_shot` hides the interface for the
## picture, which is wanted when a menu is open over the game.
func save_to(slot: String, clean_shot: bool = true, quiet: bool = false) -> bool:
	if world.winner != 0 or not loaded_ok:
		return false
	var thumb: Image = null
	if DisplayServer.get_name() != "headless":
		if clean_shot:
			hud.visible = false
			await RenderingServer.frame_post_draw
		thumb = get_viewport().get_texture().get_image()
		if clean_shot:
			hud.visible = true
		thumb.resize(256, 144, Image.INTERPOLATE_BILINEAR)
	var ok := SaveStore.write(slot, capture(), describe(), thumb)
	if not quiet:
		world.notice.emit(1, "Game saved  (%s)" % SaveStore.title(slot) if ok else "Could not save the game", Vector2.ZERO)
	return ok


func _physics_process(delta: float) -> void:
	ai.step(delta)
	world.step(delta)
	if world.time >= _next_autosave:
		_next_autosave = world.time + AUTOSAVE_EVERY
		save_to("auto", false, true)


func _process(delta: float) -> void:
	view.update_view(delta, controller.selection, controller.hover_id)
