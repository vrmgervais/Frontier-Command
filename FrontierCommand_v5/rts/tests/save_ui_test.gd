extends SceneTree
## Drives the real game with synthetic mouse and keyboard input and saves
## screenshots. Run: xvfb-run -a godot -s tests/ui_test.gd -- <out_dir>

const SaveStore := preload("res://scripts/core/save_store.gd")
var main: Node
var out := "user://"
var fails := 0


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, text: String) -> void:
	print(("ok   " if ok else "FAIL ") + text)
	if not ok:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func mouse(pos: Vector2, button: int, pressed: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.position = pos
	e.global_position = pos
	e.button_index = button
	e.pressed = pressed
	e.shift_pressed = shift
	root.push_input(e, true)


func move(pos: Vector2) -> void:
	root.warp_mouse(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	root.push_input(e, true)


func click(pos: Vector2, button: int = MOUSE_BUTTON_LEFT, shift := false) -> void:
	move(pos)
	await frames(2)
	mouse(pos, button, true, shift)
	await frames(1)
	mouse(pos, button, false, shift)
	await frames(2)


func key(code: int, ctrl := false) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		e.ctrl_pressed = ctrl
		root.push_input(e, true)
	await frames(2)


func shot(file: String) -> void:
	await frames(4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + "/" + file)


func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames(25)
	main.start_game()
	await frames(10)
	var game = main.current
	game.world.players[1].gold = 4321
	await frames(120)
	await key(KEY_F5)
	await frames(10)
	check(SaveStore.exists("quick"), "F5 writes a quick save")
	var t0: float = game.world.time
	var m := SaveStore.meta("quick")
	print(m)
	game.world.players[1].gold = 1
	await key(KEY_ESCAPE)
	await shot("pause.png")
	var ok = await game.save_to("3")
	check(ok and SaveStore.exists("3"), "save to slot 3 from the pause menu path")
	game.hud._slots_page("save")
	await shot("save_page.png")
	game.hud._slots_page("load")
	await shot("load_page.png")
	main.load_game("quick")
	await frames(30)
	game = main.current
	check(game.loaded_ok and game.world.players[1].gold >= 4321 and game.world.time >= t0, "quick load restores gold and time")
	await shot("loaded.png")
	main.show_menu()
	await frames(20)
	main.current._load_page("crossroads", "normal")
	await shot("menu_load.png")
	SaveStore.delete("quick"); SaveStore.delete("3"); SaveStore.delete("auto")
	print("SAVE UI FAILURES: ", fails)
	quit()
