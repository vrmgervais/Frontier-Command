extends SceneTree
## Drives the real game with synthetic mouse and keyboard input and saves
## screenshots. Run: xvfb-run -a godot -s tests/ui_test.gd -- <out_dir>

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
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames(5)
	await frames(20)
	await shot("menu.png")
	main.start_game()
	await frames(10)
	var game = main.current
	game.rig.edge_scroll = false
	var w = game.world
	var c = game.controller
	var cam: Camera3D = game.rig.camera
	var screen := func(p: Vector2, h: float = 0.4) -> Vector2:
		return cam.unproject_position(game.view.heights.on_ground(p, h))
	await shot("start.png")

	c.run_command("stop")
	var hall = w.buildings_of(1, "town_hall")[0]
	await click(screen.call(hall.pos, 1.0))
	check(c.selection == [hall.id], "click selects town hall")
	await key(KEY_W)
	check(hall.queue.size() == 1, "W queues a worker")

	# Box select every worker.
	var a := Vector2(INF, INF)
	var b := -a
	for u in w.units_of(1):
		w.command_simple([u], "stop")
	await frames(3)
	for u in w.units_of(1):
		u.hidden = false
		var p: Vector2 = screen.call(u.pos, 0.5)
		a = a.min(p)
		b = b.max(p)
	move(a - Vector2(15, 15))
	mouse(a - Vector2(15, 15), MOUSE_BUTTON_LEFT, true)
	await frames(2)
	move(b + Vector2(15, 15))
	await frames(2)
	mouse(b + Vector2(15, 15), MOUSE_BUTTON_LEFT, false)
	await frames(2)
	check(c.selected_workers().size() == 5, "box selects 5 workers (got %d)" % c.selected_workers().size())
	await key(KEY_1, true)
	c.select([])
	await key(KEY_1)
	check(c.selected_workers().size() == 5, "control group recall")

	# Right click the mine to gather.
	var mine = w.nearest_mine(hall.pos)
	game.rig.focus = hall.pos.lerp(mine.pos, 0.5)
	await frames(4)
	await click(screen.call(mine.pos, 0.8), MOUSE_BUTTON_RIGHT)
	check(c.selected_workers().all(func(u): return u.order_type() == "gather_gold"), "right click mine = gather")

	# Build a farm through hotkeys.
	await key(KEY_B)
	await frames(15)
	await shot("build_menu.png")
	await key(KEY_F)
	check(c.mode == "place" and c.place_type == "farm", "B then F starts farm placement")
	var spot: Vector2i = game.ai._find_spot("farm", hall.pos, c.selected_units()[0].pos)
	game.rig.focus = Vector2(spot) + Vector2.ONE
	await frames(4)
	await click(screen.call(Vector2(spot) + Vector2.ONE, 0.0))
	check(w.units_of(1).any(func(u): return u.order_type() in ["build", "construct"]), "click places farm")
	Engine.time_scale = 8.0
	await create_timer(28.0).timeout
	Engine.time_scale = 1.0
	check(not w.buildings_of(1, "farm", true).is_empty(), "farm gets built")
	check(w.players[1].gold > 300, "gold is being gathered (%d)" % w.players[1].gold)

	# Chop wood by right clicking a tree.
	var u = w.units_of(1).filter(func(x): return x.is_worker() and not x.hidden)[0]
	var tree: Vector2i = w.find_tree(hall.pos, u.pos)
	c.select([u.id])
	game.rig.focus = Vector2(tree)
	await frames(4)
	await click(screen.call(Vector2(tree) + Vector2(0.5, 0.5), 0.7), MOUSE_BUTTON_RIGHT)
	check(u.order_type() == "gather_wood", "right click tree = chop (%s)" % u.order_type())

	# A showcase base with an army and a fight, for the screenshot.
	for id in ["barracks", "lumber_mill", "blacksmith", "tower", "farm"]:
		var t := Vector2i(-1, -1)
		game.ai.team = 1
		t = game.ai._find_spot(id, hall.pos + Vector2(2, 3), u.pos)
		game.ai.team = 2
		if t.x >= 0:
			w.add_building(id, 1, t, true)
	var army: Array = []
	for i in 12:
		var kind: String = ["footman", "archer", "knight"][i % 3]
		var p: Vector2i = w.grid.nearest_walkable(Vector2i(hall.pos) + Vector2i(7 + i % 4, 5 + i / 4), w.grid.region(Vector2i(u.pos)))
		army.append(w.add_unit(kind, 1, Vector2(p) + Vector2(0.5, 0.5)))
	await frames(10)
	var hero = w.get_hero(1)
	await key(KEY_F1)
	check(c.selection == [hero.id], "F1 selects hero")
	await shot("hero.png")
	await key(KEY_F)
	check(hero.ability_cd > 0.0, "F uses the ability")
	await key(KEY_F2)
	check(c.selection.size() == 13, "F2 selects army and hero")
	game.rig.focus = hall.pos + Vector2(5, 4)
	await frames(30)
	await shot("base.png")
	for i in 9:
		var p: Vector2i = w.grid.nearest_walkable(Vector2i(hall.pos) + Vector2i(16 + i % 3, 8 + i / 3), w.grid.region(Vector2i(u.pos)))
		w.add_unit(["footman", "archer", "footman"][i % 3], 2, Vector2(p) + Vector2(0.5, 0.5))
	await frames(5)
	await key(KEY_A)
	var goal: Vector2 = hall.pos + Vector2(16, 9)
	game.rig.focus = hall.pos + Vector2(11, 7)
	await frames(4)
	await click(screen.call(goal, 0.0))
	# A click that lands on a wandering enemy is rightly a direct attack.
	check(army[0].order_type() in ["amove", "attack"], "A + click attack-moves or attacks")
	game.rig.target_distance = 20.0
	await create_timer(3.0).timeout
	await shot("battle.png")

	await key(KEY_M)
	await key(KEY_ESCAPE)
	check(c.mode == "" and not paused, "Esc cancels a command first")
	await key(KEY_ESCAPE)
	check(paused, "Esc pauses")
	await shot("pause.png")
	await key(KEY_ESCAPE)
	check(not paused, "Esc resumes")
	main.map_id = "river_crossing"
	main.start_game()
	await frames(10)
	main.current.world.fog.fill(2)
	main.current.process_mode = Node.PROCESS_MODE_DISABLED
	main.current.rig.focus = Vector2(20, 24)
	main.current.rig.distance = 46.0
	main.current.rig.apply()
	for i in 30:
		main.current.view.update_view(0.1, [], 0)
		await process_frame
	await shot("river.png")
	print("FAILURES: %d" % fails)
	quit(fails)
