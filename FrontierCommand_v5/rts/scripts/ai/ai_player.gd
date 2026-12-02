extends RefCounted
## Computer opponent. It plays by the same rules as the human and only uses the
## world's public command functions.

const Defs := preload("res://scripts/core/defs.gd")
const World := preload("res://scripts/sim/world.gd")

const LEVELS := {
	"easy": {"workers": 9, "first_attack": 480.0, "wave": 4, "growth": 2, "barracks": 1, "think": 2.5, "cast_chance": 0.3},
	"normal": {"workers": 12, "first_attack": 330.0, "wave": 6, "growth": 3, "barracks": 2, "think": 1.2, "cast_chance": 0.6},
	"hard": {"workers": 16, "first_attack": 240.0, "wave": 8, "growth": 4, "barracks": 3, "think": 0.7, "cast_chance": 1.0},
}

var world: World
var team := 2
var cfg: Dictionary
var wave_size := 6
var attacking: Dictionary = {}
var _timer := 0.0


func setup(w: World, t: int, level: String) -> void:
	world = w
	team = t
	cfg = LEVELS[level]
	wave_size = cfg.wave


func snapshot() -> Dictionary:
	return {"wave_size": wave_size, "attacking": attacking.duplicate(), "timer": _timer}


func restore(s: Dictionary) -> void:
	wave_size = int(s.get("wave_size", wave_size))
	attacking = s.get("attacking", {}).duplicate()
	_timer = float(s.get("timer", 0.0))


func step(dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = cfg.think
	var halls := world.buildings_of(team, "town_hall")
	var units := world.units_of(team)
	var workers := units.filter(func(u): return u.is_worker())
	var army := units.filter(func(u): return not u.is_worker())
	_economy(halls, workers)
	_construction(halls, workers)
	_production(workers)
	_military(army)
	_hero()


func _count(type_id: String, workers: Array) -> int:
	var n := world.buildings_of(team, type_id).size()
	for w in workers:
		if w.order.get("type", "") == "build" and w.order.id == type_id:
			n += 1
	return n


func _economy(halls: Array, workers: Array) -> void:
	for h in halls:
		if h.complete and h.queue.is_empty() and workers.size() < cfg.workers:
			world.train(h, "worker")
	var on_gold := workers.filter(func(w): return w.order_type() == "gather_gold").size()
	var on_wood := workers.filter(func(w): return w.order_type() == "gather_wood").size()
	var anchor: Vector2 = halls[0].pos if not halls.is_empty() else Vector2(world.starts[team - 1])
	for w in workers:
		if not w.order.is_empty():
			continue
		var unfinished := world.buildings_of(team).filter(func(b): return not b.complete)
		if not unfinished.is_empty() and not _has_builder(unfinished[0], workers):
			world.command_assist([w], unfinished[0])
			continue
		var mine = _working_mine(halls, anchor)
		if mine and on_gold <= on_wood * 1.4:
			world.command_gather_gold([w], mine)
			on_gold += 1
		else:
			world.command_gather_wood([w], Vector2i(anchor))
			on_wood += 1
	# Rebalance if one resource piles up.
	var p: Dictionary = world.players[team]
	if p.wood > p.gold + 300 and on_wood > 2:
		_switch(workers, "gather_wood", anchor, true)
	elif p.gold > p.wood + 300 and on_gold > 3:
		_switch(workers, "gather_gold", anchor, false)


## Prefer a mine close to one of our town halls (including expansions).
func _working_mine(halls: Array, anchor: Vector2):
	var best = null
	var best_d := 16.0
	for h in halls:
		if not h.complete:
			continue
		var m = world.nearest_mine(h.pos, best_d)
		if m:
			best = m
			best_d = m.pos.distance_to(h.pos)
	return best if best else world.nearest_mine(anchor, 60.0)


## A fresh mine worth building a second town hall beside, or null.
func _expansion_site(halls: Array):
	var close_gold := 0
	for e in world.entities.values():
		if e.is_building and e.type_id == "gold_mine" \
				and halls.any(func(h): return h.pos.distance_to(e.pos) < 16.0):
			close_gold += e.gold
	if close_gold > 3000:
		return null
	var home := Vector2(world.starts[team - 1])
	var enemies := world.buildings_of(3 - team)
	var best = null
	var best_d := INF
	for e in world.entities.values():
		if not (e.is_building and e.type_id == "gold_mine") or e.gold < 2000:
			continue
		if halls.any(func(h): return h.pos.distance_to(e.pos) < 16.0):
			continue
		if enemies.any(func(b): return b.pos.distance_to(e.pos) < 18.0):
			continue
		var d: float = e.pos.distance_to(home)
		if d < best_d:
			best_d = d
			best = e
	return best


func _switch(workers: Array, from: String, anchor: Vector2, to_gold: bool) -> void:
	for w in workers:
		if w.order_type() == from and not w.hidden:
			if to_gold:
				var mine = _working_mine(world.buildings_of(team, "town_hall", true), anchor)
				if mine:
					world.command_gather_gold([w], mine)
			else:
				world.command_gather_wood([w], Vector2i(anchor))
			return


func _has_builder(b, workers: Array) -> bool:
	return workers.any(func(w): return w.order.get("type", "") == "construct" and w.order.target == b.id)


func _construction(halls: Array, workers: Array) -> void:
	if workers.is_empty() or workers.any(func(w): return w.order.get("type", "") == "build"):
		return
	for b in world.buildings_of(team):
		if not b.complete and not _has_builder(b, workers):
			var helper = _pick_builder(workers)
			if helper:
				world.command_assist([helper], b)
			return
	var cap := world.food_cap(team)
	var used := world.food_used(team)
	var farm_pending := world.buildings_of(team, "farm").any(func(b): return not b.complete)
	var want := ""
	var site = null
	if not halls.is_empty() and world.time > 240 and _count("town_hall", workers) <= halls.size() \
			and halls.all(func(h): return h.complete) and _count("barracks", workers) > 0:
		site = _expansion_site(halls)
	if halls.is_empty():
		want = "town_hall"
	elif site:
		want = "town_hall"
	elif cap < World.MAX_FOOD and cap - used <= 3 and not farm_pending:
		want = "farm"
	elif _count("barracks", workers) < 1:
		want = "barracks"
	elif _count("lumber_mill", workers) < 1:
		want = "lumber_mill"
	elif _count("barracks", workers) < mini(2, cfg.barracks) and world.time > 150:
		want = "barracks"
	elif _count("blacksmith", workers) < 1 and world.time > 220:
		want = "blacksmith"
	elif _count("tower", workers) < 2 and world.time > 280:
		want = "tower"
	elif _count("barracks", workers) < cfg.barracks and world.players[team].gold > 500:
		want = "barracks"
	if want == "":
		return
	var def: Dictionary = Defs.buildings[want]
	if not world.can_afford(team, def.cost) or not world.missing_requirements(team, def).is_empty():
		return
	var builder = _pick_builder(workers)
	if builder == null:
		return
	var anchor: Vector2 = halls[0].pos if not halls.is_empty() else builder.pos
	if want == "town_hall" and site:
		anchor = site.pos
	var spot := _find_spot(want, anchor, builder.pos)
	if spot.x >= 0:
		world.command_build(builder, want, spot)


func _pick_builder(workers: Array):
	for kind in ["idle", "gather_wood", "gather_gold"]:
		for w in workers:
			if w.order_type() == kind and not w.hidden:
				return w
	return null


## A free spot near the base with a one tile margin so units can pass.
func _find_spot(type_id: String, anchor: Vector2, from: Vector2) -> Vector2i:
	var size := int(Defs.buildings[type_id].size)
	var reg := world.grid.region(Vector2i(from.floor()))
	var toward_centre := (Vector2(world.grid.width, world.grid.height) * 0.5 - anchor).normalized()
	var best := Vector2i(-1, -1)
	var best_score := INF
	for y in range(-14, 15):
		for x in range(-14, 15):
			var t := Vector2i(anchor.floor()) + Vector2i(x, y)
			if not world.grid.area_free(t - Vector2i.ONE, size + 2) or not world.can_place(type_id, t):
				continue
			if reg != 0 and world.grid.region(t - Vector2i.ONE) != reg:
				continue
			var c := Vector2(t) + Vector2.ONE * size * 0.5
			var score := c.distance_to(anchor)
			if type_id == "tower":
				score = c.distance_to(anchor + toward_centre * 8.0)
			var mine = world.nearest_mine(c, 7.0)
			if mine and type_id != "town_hall":
				score += 8.0
			if score < best_score:
				best_score = score
				best = t
	return best


func _production(workers: Array) -> void:
	# Hold back so buildings can be afforded early on.
	if _count("barracks", workers) == 0:
		return
	var supply_blocked := world.food_cap(team) - world.food_used(team) <= 0
	for b in world.buildings_of(team, "", true):
		if not b.queue.is_empty():
			continue
		if b.type_id == "barracks" and not supply_blocked:
			var roll := randf()
			if roll < 0.25 and world.train(b, "knight"):
				continue
			if roll < 0.6 and world.train(b, "archer"):
				continue
			world.train(b, "footman")
		elif b.def.has("upgrades") and world.time > 300 and world.players[team].gold > 350:
			for up in b.def.upgrades:
				if world.research(b, up):
					break


func _military(army: Array) -> void:
	# Defend the base first.
	var intruder = null
	for b in world.buildings_of(team):
		var e = world.nearest_enemy(b, 9.0)
		if e and not e.is_building:
			intruder = e
			break
	if intruder:
		var defenders := army.filter(func(u): return u.order.is_empty() and u.target_id == 0)
		world.command_move(defenders, intruder.pos, false, true)
		return
	for id in attacking.keys():
		if world.get_entity(id) == null:
			attacking.erase(id)
	var enemy := world.buildings_of(3 - team)
	if enemy.is_empty():
		return
	var home := Vector2(world.starts[team - 1]) + Vector2(2, 2)
	enemy.sort_custom(func(a, b): return a.pos.distance_squared_to(home) < b.pos.distance_squared_to(home))
	var target: Vector2 = enemy[0].pos
	var idle := army.filter(func(u): return u.order.is_empty() and u.target_id == 0)
	# Keep pressing with units that finished their last order.
	var stragglers := idle.filter(func(u): return attacking.has(u.id))
	if not stragglers.is_empty():
		world.command_move(stragglers, target, false, true)
	var ready := idle.filter(func(u): return not attacking.has(u.id))
	var soldiers := ready.filter(func(u): return not u.is_hero()).size()
	if world.time >= cfg.first_attack and soldiers >= wave_size:
		world.command_move(ready, target, false, true)
		for u in ready:
			attacking[u.id] = true
		wave_size = mini(wave_size + cfg.growth, 24)


## Uses the hero's ability and pulls a badly hurt hero back home.
func _hero() -> void:
	var hero = world.get_hero(team)
	if hero == null:
		return
	var health: float = hero.hp / hero.max_hp
	var home := Vector2(world.starts[team - 1]) + Vector2(2, 6)
	if health < 0.3 and hero.pos.distance_to(home) > 14.0:
		attacking.erase(hero.id)
		if hero.order.get("type", "") != "move":
			world.command_move([hero], home)
	if hero.ability_cd > 0.0 or randf() > float(cfg.cast_chance):
		return
	var ab: Dictionary = hero.def.ability
	var reach: float = ab.get("range", ab.radius)
	var foes := world.entities.values().filter(func(e):
		return e.team == 3 - team and not e.is_building and not e.hidden \
			and e.pos.distance_to(hero.pos) <= reach + 1.0)
	match ab.type:
		"heal":
			var hurt := world.units_of(team).filter(func(u):
				return u.hp < u.max_hp * 0.6 and u.pos.distance_to(hero.pos) <= ab.radius)
			if health < 0.5 or hurt.size() >= 3:
				world.command_ability(hero, hero.pos)
		"nova":
			var close := foes.filter(func(e): return e.pos.distance_to(hero.pos) <= ab.radius)
			if close.size() >= 2 or close.any(func(e): return e.is_hero()):
				world.command_ability(hero, hero.pos)
		"blast":
			var best = null
			var best_n := 1
			for e in foes:
				var n := foes.filter(func(o): return o.pos.distance_to(e.pos) <= ab.radius).size()
				if e.is_hero():
					n += 2
				if n > best_n:
					best_n = n
					best = e
			if best:
				world.command_ability(hero, best.pos)
