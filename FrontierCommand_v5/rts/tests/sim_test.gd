extends SceneTree
## Headless check: AI against AI on every map.
## Run: godot --headless -s tests/sim_test.gd

const Defs := preload("res://scripts/core/defs.gd")
const World := preload("res://scripts/sim/world.gd")
const AI := preload("res://scripts/ai/ai_player.gd")


func _init() -> void:
	Defs.load_all()
	var failed := false
	for map_id in Defs.map_ids():
		seed(5)
		var w := World.new()
		var heroes := Defs.hero_ids()
		var n: int = Defs.map_ids().find(map_id)
		w.setup(map_id, {1: heroes[n % 4], 2: heroes[(n + 1) % 4]})
		var g := w.grid
		var a: Vector2i = g.approach_tile(w.starts[0], 4, Vector2(-9, -9))
		var b: Vector2i = g.approach_tile(w.starts[1], 4, Vector2(-9, -9))
		var connected := g.region(a) == g.region(b)
		var p1 := AI.new()
		p1.setup(w, 1, "hard")
		var p2 := AI.new()
		p2.setup(w, 2, "normal")
		var made := {}
		w.entity_added.connect(func(e): made[e.type_id] = made.get(e.type_id, 0) + 1)
		var counts := {"deaths": 0, "casts": 0}
		w.ability_used.connect(func(_u, _a, _p): counts.casts += 1)
		w.entity_removed.connect(func(_e): counts.deaths += 1)
		var t0 := Time.get_ticks_msec()
		var ticks := 0
		var worst := 0
		while w.winner == 0 and w.time < 2400.0:
			var s := Time.get_ticks_usec()
			p1.step(1.0 / 30)
			p2.step(1.0 / 30)
			w.step(1.0 / 30)
			worst = maxi(worst, Time.get_ticks_usec() - s)
			ticks += 1
			if ticks % (30 * 600) == 0:
				for team in [1, 2]:
					var states := {}
					for u in w.units_of(team):
						states[u.order_type()] = states.get(u.order_type(), 0) + 1
					print("  t=%d team %d gold %d wood %d food %d/%d bld %d %s" % [w.time, team,
						w.players[team].gold, w.players[team].wood, w.food_used(team), w.food_cap(team),
						w.buildings_of(team).size(), states])
		var avg := float(Time.get_ticks_msec() - t0) / ticks
		print("%s: connected=%s winner=%d time=%.0fs removed=%d avg %.2fms worst %.1fms made=%s" % [
			map_id, connected, w.winner, w.time, counts.deaths, avg, worst / 1000.0, made])
		print("  hero casts %d, heroes %s vs %s" % [counts.casts, w.players[1].hero_type, w.players[2].hero_type])
		for m in w.entities.values():
			if m.is_building and m.type_id == "gold_mine" and g.region(g.approach_tile(m.tile, m.size, Vector2(a))) != g.region(a):
				print("  unreachable mine at ", m.tile)
				failed = true
		if not connected or counts.deaths == 0:
			failed = true
	print("FAILED" if failed else "PASSED")
	quit(1 if failed else 0)
