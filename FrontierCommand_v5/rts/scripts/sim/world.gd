extends RefCounted
## The whole game simulation. It knows nothing about graphics or input: the
## view listens to the signals and reads entity state; players and the AI give
## orders through the command functions.

signal entity_added(e)
signal entity_removed(e)
signal shot(from_entity, to_entity, duration: float, kind: String)
signal tree_removed(tile: Vector2i)
signal notice(team: int, text: String, pos: Vector2)
signal game_over(winner: int)
signal ability_used(unit, ability: Dictionary, pos: Vector2)

const Defs := preload("res://scripts/core/defs.gd")
const Grid := preload("res://scripts/sim/grid.gd")
const MapLoader := preload("res://scripts/sim/map_loader.gd")
const Unit := preload("res://scripts/sim/unit.gd")
const Building := preload("res://scripts/sim/building.gd")

const MAX_FOOD := 100
const MAX_QUEUE := 5
const CARRY := 10
const MINE_TIME := 1.6
const CHOP_TIME := 5.0

var grid := Grid.new()
var entities: Dictionary = {}
var players: Dictionary = {}
var starts: Array = []
var time := 0.0
var winner := 0
var fog_team := 1
var fog := PackedByteArray()  # 0 unseen, 1 explored, 2 visible
var _next_id := 1
var _shots: Array = []
var _blasts: Array = []
var _fog_timer := 0.0
var _alert_time: Dictionary = {}
var loaded_map := ""


## `heroes` maps team to hero id; missing teams get a default or random hero.
func setup(map_id: String, heroes: Dictionary = {}) -> void:
	Defs.load_all()
	loaded_map = map_id
	var info := MapLoader.build(grid, Defs.maps[map_id])
	starts = [info.starts[0], info.starts[1]]
	for team in [1, 2]:
		var ids := Defs.hero_ids()
		var hero: String = heroes.get(team, ids[0] if team == 1 else ids[randi() % ids.size()])
		players[team] = {"gold": 500, "wood": 300, "upgrades": {}, "hero_type": hero,
			"hero_id": 0, "respawn": 0.0}
	fog.resize(grid.width * grid.height)
	fog.fill(0)
	for m in info.mines:
		add_building("gold_mine", 0, m, true)
	for i in 2:
		var team := i + 1
		var hall := add_building("town_hall", team, starts[i], true)
		var mine := nearest_mine(hall.pos)
		var toward: Vector2 = mine.pos if mine else hall.pos + Vector2(4, 0)
		for n in 5:
			var t := grid.approach_tile(hall.tile, hall.size, toward + Vector2(n * 0.3, 0))
			var u := add_unit("worker", team, Vector2(t) + Vector2(0.5, 0.5) + Vector2(n - 2, 0) * 0.15)
			if mine:
				u.order = {"type": "gather_gold", "mine": mine.id}
		spawn_hero(team)
	update_fog()


# ---------------------------------------------------------------- saving

const UNIT_FIELDS := ["id", "type_id", "team", "pos", "prev_pos", "hp", "max_hp", "cooldown", "facing", "anim",
	"order", "queue", "target_id", "path", "path_i", "path_goal", "repath_timer", "stuck_timer", "best_dist",
	"scan_timer", "carry_kind", "carry", "work_timer", "ability_cd", "cast_time", "last_hit", "hidden"]
const BUILDING_FIELDS := ["id", "type_id", "team", "tile", "hp", "max_hp", "cooldown", "progress", "complete",
	"queue", "rally", "rally_target", "rally_tree", "gold"]


## Everything needed to carry on from this exact moment.
func snapshot() -> Dictionary:
	var units: Array = []
	var buildings: Array = []
	for e in entities.values():
		var rec := {}
		for f in (BUILDING_FIELDS if e.is_building else UNIT_FIELDS):
			rec[f] = e.get(f)
		(buildings if e.is_building else units).append(rec)
	return {"time": time, "winner": winner, "next_id": _next_id, "fog_timer": _fog_timer,
		"alert": _alert_time.duplicate(), "shots": _shots.duplicate(true), "blasts": _blasts.duplicate(true),
		"players": players.duplicate(true), "fog": fog, "terrain": grid.terrain, "tree_wood": grid.tree_wood,
		"units": units, "buildings": buildings}


## Checks a snapshot is complete before anything is changed.
static func validate(w: Dictionary) -> bool:
	for key in ["time", "next_id", "players", "fog", "terrain", "tree_wood", "units", "buildings"]:
		if not w.has(key):
			return false
	if not (w.fog is PackedByteArray and w.terrain is PackedByteArray and w.tree_wood is PackedInt32Array):
		return false
	if not (w.players is Dictionary and w.players.has(1) and w.players.has(2)):
		return false
	if not (w.units is Array and w.buildings is Array):
		return false
	for rec in w.units:
		if not (rec is Dictionary and Defs.units.has(rec.get("type_id", ""))):
			return false
		for f in UNIT_FIELDS:
			if not rec.has(f):
				return false
	for rec in w.buildings:
		if not (rec is Dictionary and Defs.buildings.has(rec.get("type_id", ""))):
			return false
		for f in BUILDING_FIELDS:
			if not rec.has(f):
				return false
	return true


## Replaces this world's contents with a snapshot. Call right after setup(),
## before any view exists. Returns false if the snapshot does not fit the map.
func restore(s: Dictionary) -> bool:
	if not validate(s) or s.terrain.size() != grid.terrain.size() or s.fog.size() != fog.size():
		return false
	time = float(s.time)
	winner = int(s.get("winner", 0))
	_next_id = int(s.next_id)
	_fog_timer = float(s.get("fog_timer", 0.0))
	_alert_time = s.get("alert", {}).duplicate()
	_shots = s.get("shots", []).duplicate(true)
	_blasts = s.get("blasts", []).duplicate(true)
	players = s.players.duplicate(true)
	fog = s.fog.duplicate()
	grid.terrain = s.terrain.duplicate()
	grid.tree_wood = s.tree_wood.duplicate()
	grid.occupant.fill(0)
	entities.clear()
	for rec in s.buildings:
		var b := Building.new()
		for f in BUILDING_FIELDS:
			b.set(f, rec[f])
		b.def = Defs.buildings[b.type_id]
		b.is_building = true
		b.size = int(b.def.size)
		b.pos = Vector2(b.tile) + Vector2.ONE * b.size * 0.5
		entities[b.id] = b
		grid.set_occupant(b.tile, b.size, b.id)
	for rec in s.units:
		var u := Unit.new()
		for f in UNIT_FIELDS:
			u.set(f, rec[f])
		u.def = Defs.units[u.type_id]
		entities[u.id] = u
	grid.build_paths()
	return true


# ---------------------------------------------------------------- heroes

func get_hero(team: int):
	return entities.get(players[team].hero_id)


## Places the team's hero beside a town hall (or any other building).
func spawn_hero(team: int) -> bool:
	var homes := buildings_of(team, "town_hall", true)
	if homes.is_empty():
		homes = buildings_of(team, "", true)
	if homes.is_empty():
		return false
	var home = homes[0]
	# In front of the building, where the camera can see them.
	var want: Vector2 = home.pos + Vector2(0.0, home.size * 0.5 + 1.2)
	var tile := grid.nearest_walkable(Vector2i(want.floor()))
	var u := add_unit(players[team].hero_type, team, Vector2(tile) + Vector2(0.5, 0.5))
	players[team].hero_id = u.id
	players[team].respawn = 0.0
	return true


func _update_respawns(dt: float) -> void:
	for team in [1, 2]:
		var p: Dictionary = players[team]
		if p.respawn <= 0.0:
			continue
		p.respawn = maxf(0.001, p.respawn - dt)
		if p.respawn <= 0.001 and spawn_hero(team):
			var hero = get_hero(team)
			notice.emit(team, "Your %s has returned!" % hero.def.name, hero.pos)


## Targeted abilities walk into range first; the others fire at once.
func command_ability(u: Unit, point: Vector2, queued: bool = false) -> bool:
	if not u.is_hero() or u.ability_cd > 0.0:
		return false
	var ab: Dictionary = u.def.ability
	if ab.type == "blast":
		give_order(u, {"type": "cast", "pos": point}, queued)
	else:
		_cast(u, u.pos)
	return true


func _cast(u: Unit, point: Vector2) -> void:
	var ab: Dictionary = u.def.ability
	u.ability_cd = float(ab.cooldown)
	u.cast_time = 0.8
	u.anim = "ability"
	if point.distance_to(u.pos) > 0.1:
		u.facing = (point - u.pos).normalized()
	match ab.type:
		"heal":
			for e in entities.values():
				if e.team == u.team and not e.is_building and e.pos.distance_to(u.pos) <= ab.radius:
					e.hp = minf(e.max_hp, e.hp + float(ab.amount))
		"nova":
			_blast(u.team, u.pos, ab, u.id)
		"blast":
			_blasts.append({"time": float(ab.delay), "team": u.team, "pos": point, "ab": ab, "src": u.id})
	ability_used.emit(u, ab, point)


## Area damage. Ignores armour; buildings take half.
func _blast(team: int, pos: Vector2, ab: Dictionary, src_id: int) -> void:
	for e in entities.values():
		if e.team == 0 or e.team == team or (not e.is_building and e.hidden):
			continue
		if e.edge_distance(pos) > ab.radius:
			continue
		var amount := float(ab.damage) * (0.5 if e.is_building else 1.0)
		_damage(e, amount + stat(e, "armor"), get_entity(src_id))


func _update_blasts(dt: float) -> void:
	var i := _blasts.size() - 1
	while i >= 0:
		var b: Dictionary = _blasts[i]
		b.time -= dt
		if b.time <= 0.0:
			_blasts.remove_at(i)
			_blast(b.team, b.pos, b.ab, b.src)
		i -= 1


# ---------------------------------------------------------------- creation

func add_unit(type_id: String, team: int, pos: Vector2) -> Unit:
	var u := Unit.new()
	u.id = _next_id
	_next_id += 1
	u.type_id = type_id
	u.def = Defs.units[type_id]
	u.team = team
	u.pos = pos
	u.prev_pos = pos
	u.max_hp = u.def.hp
	u.hp = u.max_hp
	u.scan_timer = randf() * 0.3
	entities[u.id] = u
	entity_added.emit(u)
	return u


func add_building(type_id: String, team: int, tile: Vector2i, complete: bool) -> Building:
	var b := Building.new()
	b.id = _next_id
	_next_id += 1
	b.type_id = type_id
	b.def = Defs.buildings[type_id]
	b.is_building = true
	b.team = team
	b.tile = tile
	b.size = int(b.def.size)
	b.pos = Vector2(tile) + Vector2.ONE * b.size * 0.5
	b.max_hp = b.def.hp
	b.complete = complete
	b.progress = 1.0 if complete else 0.0
	b.hp = b.max_hp if complete else b.max_hp * 0.1
	b.gold = int(b.def.get("gold", 0))
	entities[b.id] = b
	grid.set_occupant(tile, b.size, b.id)
	# Move anyone standing on the footprint out of the way.
	for e in entities.values():
		if not e.is_building and b.rect().has_point(e.pos):
			var t := grid.nearest_walkable(Vector2i(e.pos.floor()))
			e.pos = Vector2(t) + Vector2(0.5, 0.5)
			e.prev_pos = e.pos
			e.path = PackedVector2Array()
			e.path_goal = Vector2.INF
	entity_added.emit(b)
	return b


func remove_entity(e) -> void:
	if e.dead:
		return
	e.dead = true
	if e.is_building:
		for item in e.queue:
			if item.kind == "upgrade":
				refund(e.team, Defs.upgrades[item.id].cost)
		grid.set_occupant(e.tile, e.size, 0)
	entities.erase(e.id)
	if not e.is_building and e.is_hero() and players[e.team].hero_id == e.id:
		players[e.team].hero_id = 0
		players[e.team].respawn = float(e.def.respawn)
		notice.emit(e.team, "Your %s has fallen! Returns in %ds" % [e.def.name, e.def.respawn], e.pos)
		notice.emit(3 - e.team, "The enemy %s has been slain!" % e.def.name, e.pos)
	entity_removed.emit(e)


# ---------------------------------------------------------------- queries

func get_entity(id: int):
	return entities.get(id)


func units_of(team: int) -> Array:
	return entities.values().filter(func(e): return e.team == team and not e.is_building)


func buildings_of(team: int, type_id: String = "", only_complete: bool = false) -> Array:
	return entities.values().filter(func(e):
		return e.is_building and e.team == team and (type_id == "" or e.type_id == type_id) \
			and (e.complete or not only_complete))


func food_cap(team: int) -> int:
	var total := 0
	for b in buildings_of(team, "", true):
		total += int(b.def.get("food_provided", 0))
	return mini(total, MAX_FOOD)


func food_used(team: int) -> int:
	var total := 0
	for e in entities.values():
		if e.team != team:
			continue
		if not e.is_building:
			total += int(e.def.food)
		elif not e.queue.is_empty() and e.queue[0].kind == "unit" and e.queue[0].started:
			total += int(Defs.units[e.queue[0].id].food)
	return total


func can_afford(team: int, cost: Dictionary) -> bool:
	return players[team].gold >= cost.gold and players[team].wood >= cost.wood


func pay(team: int, cost: Dictionary) -> void:
	players[team].gold -= int(cost.gold)
	players[team].wood -= int(cost.wood)


func refund(team: int, cost: Dictionary, factor: float = 1.0) -> void:
	players[team].gold += int(cost.gold * factor)
	players[team].wood += int(cost.wood * factor)


## Names of required buildings the team does not yet have.
func missing_requirements(team: int, def: Dictionary) -> Array:
	var out: Array = []
	for r in def.get("requires", []):
		if buildings_of(team, r, true).is_empty():
			out.append(Defs.buildings[r].name)
	return out


func stat(e, key: String) -> float:
	var value := float(e.def.get(key, 0))
	if e.team == 0:
		return value
	for up_id in players[e.team].upgrades:
		var up: Dictionary = Defs.upgrades[up_id]
		if up.stat == key and e.type_id in up.applies:
			value += up.amount
	return value


func nearest_mine(from: Vector2, max_dist: float = INF) -> Building:
	var best: Building = null
	var best_d := max_dist
	for e in entities.values():
		if e.is_building and e.type_id == "gold_mine" and e.gold > 0:
			var d: float = e.pos.distance_to(from)
			if d < best_d:
				best_d = d
				best = e
	return best


func nearest_dropoff(u: Unit, kind: String) -> Building:
	var best: Building = null
	var best_d := INF
	for e in entities.values():
		if e.is_building and e.team == u.team and e.complete and kind in e.def.get("dropoff", []):
			var d: float = e.edge_distance(u.pos)
			if d < best_d:
				best_d = d
				best = e
	return best


## Closest tree to `near` that a unit standing at `from` can actually reach.
func find_tree(near: Vector2, from: Vector2, max_r: int = 14) -> Vector2i:
	var c := Vector2i(near.floor())
	var reg := grid.region(Vector2i(from.floor()))
	var best := Vector2i(-1, -1)
	var best_d := INF
	for r in max_r + 1:
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var t := c + Vector2i(x, y)
				if not grid.inside(t) or grid.get_terrain(t) != Grid.TREE:
					continue
				for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var n: Vector2i = t + d
					if grid.walkable(n) and (reg == 0 or grid.region(n) == reg):
						var score := near.distance_to(Vector2(t)) + from.distance_to(Vector2(n)) * 0.25
						if score < best_d:
							best_d = score
							best = t
						break
		if best.x >= 0 and r >= 2:
			break
	return best


func nearest_enemy(from_e, radius: float):
	var best = null
	var best_score := INF
	for e in entities.values():
		if e.team == 0 or e.team == from_e.team:
			continue
		if not e.is_building and e.hidden:
			continue
		var d: float = e.edge_distance(from_e.pos)
		if d > radius:
			continue
		# Prefer things that fight back over passive buildings.
		var score := d + (6.0 if e.is_building and not e.def.has("damage") else 0.0)
		if score < best_score:
			best_score = score
			best = e
	return best


func is_visible_to_viewer(e) -> bool:
	if e.team == fog_team:
		return true
	if e.is_building:
		# Buildings stay on the map once they have been seen. Mines only need
		# the ground to have been explored.
		if e.has_meta("seen"):
			return true
		var needed := 1 if e.team == 0 else 2
		for y in e.size:
			for x in e.size:
				if fog[grid.index(e.tile + Vector2i(x, y))] >= needed:
					e.set_meta("seen", true)
					return true
		return false
	return not e.hidden and fog[grid.index(Vector2i(e.pos.floor()))] == 2


# ---------------------------------------------------------------- commands

func give_order(u: Unit, order: Dictionary, queued: bool = false) -> void:
	# Orders that never finish by themselves are replaced, not queued behind.
	var endless: bool = u.queue.is_empty() and u.order_type() in ["gather_gold", "gather_wood", "patrol", "hold"]
	if queued and not u.order.is_empty() and not endless:
		if u.queue.size() < 12:
			u.queue.append(order)
		return
	u.queue.clear()
	_start_order(u, order)


func _start_order(u: Unit, order: Dictionary) -> void:
	u.order = order
	u.target_id = 0
	u.path = PackedVector2Array()
	u.path_goal = Vector2.INF
	u.repath_timer = 0.0
	u.work_timer = 0.0
	u.stuck_timer = 0.0
	u.best_dist = INF
	if u.hidden:
		u.hidden = false
	if order.get("type", "") == "patrol" and not order.has("from"):
		order["from"] = u.pos


func _next_order(u: Unit) -> void:
	if u.queue.is_empty():
		_start_order(u, {})
	else:
		_start_order(u, u.queue.pop_front())


## Spreads a group over free tiles around the destination.
func command_move(units: Array, dest: Vector2, queued: bool = false, attack: bool = false) -> void:
	if units.is_empty():
		return
	var center := Vector2i(dest.floor()).clamp(Vector2i.ZERO, Vector2i(grid.width - 1, grid.height - 1))
	if not grid.walkable(center):
		center = grid.nearest_walkable(center)
	var reg := grid.region(center)
	var slots: Array = []
	if units.size() == 1:
		slots.append(dest if grid.walkable(Vector2i(dest.floor())) else Vector2(center) + Vector2(0.5, 0.5))
	else:
		var r := 0
		while slots.size() < units.size() and r < 20:
			var ring: Array = []
			for y in range(-r, r + 1):
				for x in range(-r, r + 1):
					if maxi(absi(x), absi(y)) != r:
						continue
					var t := center + Vector2i(x, y)
					if grid.walkable(t) and grid.region(t) == reg:
						ring.append(Vector2(t) + Vector2(0.5, 0.5))
			ring.sort_custom(func(a, b): return a.distance_squared_to(dest) < b.distance_squared_to(dest))
			slots.append_array(ring)
			r += 1
	var group_center := Vector2.ZERO
	for u in units:
		group_center += u.pos
	group_center /= units.size()
	var offset := dest - group_center
	var sorted := units.duplicate()
	# Melee at the front, ranged behind.
	sorted.sort_custom(func(a, b): return float(a.def.range) < float(b.def.range))
	var free: Array = slots.slice(0, units.size())
	free.sort_custom(func(a, b): return a.dot(offset) > b.dot(offset))
	for i in sorted.size():
		var p: Vector2 = free[i] if i < free.size() else dest
		give_order(sorted[i], {"type": "amove" if attack else "move", "pos": p}, queued)


func command_attack(units: Array, target, queued: bool = false) -> void:
	for u in units:
		give_order(u, {"type": "attack", "target": target.id}, queued)


func command_simple(units: Array, type: String) -> void:
	for u in units:
		give_order(u, {} if type == "stop" else {"type": type})


func command_patrol(units: Array, dest: Vector2, queued: bool = false) -> void:
	for u in units:
		give_order(u, {"type": "patrol", "pos": dest}, queued)


func command_gather_gold(units: Array, mine: Building, queued: bool = false) -> void:
	for u in units:
		if u.is_worker():
			give_order(u, {"type": "gather_gold", "mine": mine.id}, queued)


func command_gather_wood(units: Array, tile: Vector2i, queued: bool = false) -> void:
	for u in units:
		if u.is_worker():
			var t := find_tree(Vector2(tile) + Vector2(0.5, 0.5), u.pos)
			if t.x >= 0:
				give_order(u, {"type": "gather_wood", "tile": t}, queued)


## Continue building, or repair, a friendly building.
func command_assist(units: Array, b: Building, queued: bool = false) -> void:
	for u in units:
		if u.is_worker():
			give_order(u, {"type": "construct", "target": b.id}, queued)


func command_return(units: Array) -> void:
	for u in units:
		if u.is_worker() and u.carry > 0:
			give_order(u, {"type": "return"})


func can_place(type_id: String, tile: Vector2i) -> bool:
	var size := int(Defs.buildings[type_id].size)
	if not grid.area_free(tile, size):
		return false
	if "gold" in Defs.buildings[type_id].get("dropoff", []):
		# Leave a gap between town halls and mines.
		var r := Rect2i(tile, Vector2i(size, size)).grow(2)
		for e in entities.values():
			if e.is_building and e.type_id == "gold_mine" and r.intersects(Rect2i(e.tile, Vector2i(e.size, e.size))):
				return false
	return true


func command_build(u: Unit, type_id: String, tile: Vector2i, queued: bool = false) -> bool:
	var def: Dictionary = Defs.buildings[type_id]
	if not can_place(type_id, tile):
		notice.emit(u.team, "Can't build there", Vector2(tile))
		return false
	if not missing_requirements(u.team, def).is_empty():
		return false
	if not can_afford(u.team, def.cost):
		notice.emit(u.team, "Not enough resources", Vector2(tile))
		return false
	give_order(u, {"type": "build", "id": type_id, "tile": tile}, queued)
	return true


func cancel_construction(b: Building) -> void:
	if b.complete:
		return
	refund(b.team, b.def.cost, 0.75)
	remove_entity(b)


func train(b: Building, unit_id: String) -> bool:
	var def: Dictionary = Defs.units[unit_id]
	if not b.complete or b.queue.size() >= MAX_QUEUE:
		return false
	if not missing_requirements(b.team, def).is_empty():
		return false
	if not can_afford(b.team, def.cost):
		notice.emit(b.team, "Not enough resources", b.pos)
		return false
	pay(b.team, def.cost)
	b.queue.append({"kind": "unit", "id": unit_id, "time": 0.0, "total": float(def.train_time), "started": false})
	return true


func is_researching(team: int, up_id: String) -> bool:
	for b in buildings_of(team):
		for item in b.queue:
			if item.kind == "upgrade" and item.id == up_id:
				return true
	return false


func research(b: Building, up_id: String) -> bool:
	var def: Dictionary = Defs.upgrades[up_id]
	if not b.complete or b.queue.size() >= MAX_QUEUE or players[b.team].upgrades.has(up_id) \
			or is_researching(b.team, up_id):
		return false
	if not can_afford(b.team, def.cost):
		notice.emit(b.team, "Not enough resources", b.pos)
		return false
	pay(b.team, def.cost)
	b.queue.append({"kind": "upgrade", "id": up_id, "time": 0.0, "total": float(def.time), "started": false})
	return true


func cancel_queue(b: Building, i: int) -> void:
	if i < 0 or i >= b.queue.size():
		return
	var item: Dictionary = b.queue[i]
	var def: Dictionary = Defs.units[item.id] if item.kind == "unit" else Defs.upgrades[item.id]
	refund(b.team, def.cost)
	b.queue.remove_at(i)


# ---------------------------------------------------------------- tick

func step(dt: float) -> void:
	if winner != 0:
		return
	time += dt
	for e in entities.values():
		if e.dead:
			continue
		e.cooldown = maxf(0.0, e.cooldown - dt)
		if e.is_building:
			_update_building(e, dt)
		else:
			_update_unit(e, dt)
	_separate(dt)
	_update_shots(dt)
	_update_blasts(dt)
	_update_respawns(dt)
	_fog_timer -= dt
	if _fog_timer <= 0.0:
		_fog_timer = 0.2
		update_fog()
	_check_victory()


func _update_building(b: Building, dt: float) -> void:
	if not b.complete:
		return
	if b.def.has("damage"):
		var target = get_entity(int(b.get_meta("target", 0)))
		if target == null or target.edge_distance(b.pos) > b.def.range or (not target.is_building and target.hidden):
			target = nearest_enemy(b, b.def.range)
			b.set_meta("target", target.id if target else 0)
		if target and b.cooldown <= 0.0:
			_attack(b, target)
	if b.queue.is_empty():
		return
	var item: Dictionary = b.queue[0]
	if not item.started:
		if item.kind == "unit" and food_used(b.team) + int(Defs.units[item.id].food) > food_cap(b.team):
			if time - float(_alert_time.get("food%d" % b.team, -99.0)) > 12.0:
				_alert_time["food%d" % b.team] = time
				notice.emit(b.team, "Not enough food - build more farms", b.pos)
			return
		item.started = true
	item.time += dt
	if item.time < item.total:
		return
	b.queue.pop_front()
	if item.kind == "upgrade":
		players[b.team].upgrades[item.id] = true
		notice.emit(b.team, "%s researched" % Defs.upgrades[item.id].name, b.pos)
	else:
		_spawn_from(b, item.id)


func _spawn_from(b: Building, unit_id: String) -> void:
	var toward := b.rally if b.rally != Vector2.INF else b.pos + Vector2(0, b.size)
	var t := grid.approach_tile(b.tile, b.size, Vector2(-100, -100))
	var best_d := INF
	for y in range(-1, b.size + 1):
		for x in range(-1, b.size + 1):
			var c := b.tile + Vector2i(x, y)
			if grid.walkable(c):
				var d := toward.distance_squared_to(Vector2(c) + Vector2(0.5, 0.5))
				if d < best_d:
					best_d = d
					t = c
	if t.x < 0:
		t = grid.nearest_walkable(b.tile)
	var u := add_unit(unit_id, b.team, Vector2(t) + Vector2(0.5, 0.5))
	var mine = get_entity(b.rally_target)
	if u.is_worker() and mine and mine.type_id == "gold_mine":
		command_gather_gold([u], mine)
	elif u.is_worker() and b.rally_tree.x >= 0:
		command_gather_wood([u], b.rally_tree)
	elif b.rally != Vector2.INF:
		command_move([u], b.rally, false, not u.is_worker())
	elif u.is_worker():
		var m := nearest_mine(b.pos, 14.0)
		if m:
			command_gather_gold([u], m)


func _update_unit(u: Unit, dt: float) -> void:
	u.prev_pos = u.pos
	u.anim = "idle"
	u.repath_timer -= dt
	u.scan_timer -= dt
	if u.is_hero():
		u.ability_cd = maxf(0.0, u.ability_cd - dt)
		if time - u.last_hit > 5.0:
			u.hp = minf(u.max_hp, u.hp + float(u.def.regen) * dt)
		if u.cast_time > 0.0:
			u.cast_time -= dt
			u.anim = "ability"
			return
	var o := u.order
	match u.order_type():
		"idle":
			_idle(u, dt)
		"move":
			if _travel(u, o.pos, dt):
				_next_order(u)
		"amove":
			if not _fight_nearby(u, dt) and _travel(u, o.pos, dt):
				_next_order(u)
		"patrol":
			if not _fight_nearby(u, dt) and _travel(u, o.pos, dt):
				var back: Vector2 = o.from
				o.from = o.pos
				o.pos = back
				u.best_dist = INF
		"attack":
			var target = get_entity(o.target)
			if target == null:
				_next_order(u)
			elif not _engage(u, target, dt, true):
				_next_order(u)
		"hold":
			var target = get_entity(u.target_id)
			if target == null or target.edge_distance(u.pos) > _reach(u):
				target = null
				if u.scan_timer <= 0.0:
					u.scan_timer = 0.25
					target = nearest_enemy(u, _reach(u))
					u.target_id = target.id if target else 0
			if target:
				_engage(u, target, dt, false)
		"cast":
			if u.ability_cd > 0.0:
				_next_order(u)
			elif u.pos.distance_to(o.pos) <= float(u.def.ability.range):
				var point: Vector2 = o.pos
				_next_order(u)
				_cast(u, point)
			elif _travel(u, o.pos, dt):
				_next_order(u)
		"gather_gold":
			_gather_gold(u, dt)
		"gather_wood":
			_gather_wood(u, dt)
		"return":
			if _deliver(u, dt):
				_next_order(u)
		"build":
			_start_building(u, dt)
		"construct":
			_construct(u, dt)


func _idle(u: Unit, dt: float) -> void:
	if not u.queue.is_empty():
		_next_order(u)
		return
	if not u.is_worker():
		_fight_nearby(u, dt)


func _reach(u: Unit) -> float:
	return float(u.def.range) + float(u.def.radius)


## Attack any enemy in sight. Returns true while busy fighting.
func _fight_nearby(u: Unit, dt: float) -> bool:
	var target = get_entity(u.target_id)
	if u.scan_timer <= 0.0:
		u.scan_timer = 0.3
		# Re-pick unless already trading blows with a unit.
		if target == null or target.edge_distance(u.pos) > _reach(u) or target.is_building:
			var found = nearest_enemy(u, float(u.def.sight) - 0.5)
			if found:
				target = found
				u.target_id = found.id
	if target == null:
		u.target_id = 0
		return false
	if target.edge_distance(u.pos) > float(u.def.sight) + 3.0 or not _engage(u, target, dt, true):
		u.target_id = 0
		u.path_goal = Vector2.INF
		return false
	u.best_dist = INF
	return true


## Move into range and attack. Returns false if the target can't be reached.
func _engage(u: Unit, target, dt: float, can_chase: bool) -> bool:
	if not target.is_building and target.hidden:
		return false
	if target.edge_distance(u.pos) <= _reach(u):
		u.path = PackedVector2Array()
		u.path_goal = Vector2.INF
		u.facing = (target.pos - u.pos).normalized()
		u.anim = "attack"
		if u.cooldown <= 0.0:
			_attack(u, target)
		return true
	if not can_chase:
		return true
	var goal: Vector2 = target.pos
	if target.is_building:
		var t := grid.approach_tile(target.tile, target.size, u.pos)
		if t.x < 0:
			return false
		var r: Rect2 = target.rect()
		var centre := Vector2(t) + Vector2(0.5, 0.5)
		goal = centre.move_toward(centre.clamp(r.position, r.end), 0.25)
	if u.path_goal == Vector2.INF or (u.repath_timer <= 0.0 and u.path_goal.distance_to(goal) > 0.7) \
			or u.path_i >= u.path.size():
		if u.repath_timer <= 0.0 or u.path_goal == Vector2.INF:
			_set_path(u, goal)
			u.repath_timer = 0.5
			if u.path.is_empty() or (u.path[u.path.size() - 1].distance_to(goal) > 1.5 and u.path.size() <= 1):
				return false
	_follow(u, dt)
	return true


func _attack(src, target) -> void:
	src.cooldown = float(src.def.cooldown)
	var damage := stat(src, "damage")
	if src.def.has("projectile"):
		var duration: float = src.pos.distance_to(target.pos) / 14.0
		_shots.append({"time": duration, "src": src.id, "dst": target.id, "damage": damage,
			"splash": src.def.get("splash", {})})
		shot.emit(src, target, duration, src.def.projectile)
	else:
		_damage(target, damage, src)


func _update_shots(dt: float) -> void:
	var i := _shots.size() - 1
	while i >= 0:
		var s: Dictionary = _shots[i]
		s.time -= dt
		if s.time <= 0.0:
			_shots.remove_at(i)
			var target = get_entity(s.dst)
			if target:
				var src = get_entity(s.src)
				var centre: Vector2 = target.pos
				var team: int = target.team
				_damage(target, s.damage, src)
				if not s.splash.is_empty():
					for e in entities.values():
						if e.team == team and e != target and not e.is_building and not e.hidden \
								and e.pos.distance_to(centre) <= s.splash.radius:
							_damage(e, s.damage * s.splash.factor, src)
		i -= 1


func _damage(target, amount: float, src) -> void:
	if target.team == 0:
		return
	if target.dead:
		return
	target.hp -= maxf(1.0, amount - stat(target, "armor"))
	if not target.is_building:
		target.last_hit = time
	var key := "hit%d" % target.team
	if time - float(_alert_time.get(key, -99.0)) > 15.0:
		_alert_time[key] = time
		notice.emit(target.team, "We are under attack!", target.pos)
	if target.hp <= 0.0:
		remove_entity(target)
		return
	if src == null or src.dead:
		return
	# Idle soldiers near the victim come to help.
	for e in entities.values():
		if e.team == target.team and not e.is_building and not e.is_worker() and e.order.is_empty() \
				and e.target_id == 0 and e.pos.distance_to(target.pos) < 6.0:
			e.target_id = src.id


# ---------------------------------------------------------------- economy

func _gather_gold(u: Unit, dt: float) -> void:
	if u.hidden:
		u.work_timer -= dt
		if u.work_timer <= 0.0:
			u.hidden = false
			var m = get_entity(u.order.mine)
			if m:
				var amount := mini(CARRY, m.gold)
				m.gold -= amount
				u.carry = amount
				u.carry_kind = "gold"
				if m.gold <= 0:
					notice.emit(u.team, "A gold mine has run out", m.pos)
					remove_entity(m)
		return
	if u.carry > 0 and (u.carry_kind == "gold" or u.carry >= CARRY):
		_deliver(u, dt)
		return
	var mine = get_entity(u.order.mine)
	if mine == null:
		var other := nearest_mine(u.pos, 20.0)
		if other:
			u.order.mine = other.id
		else:
			_next_order(u)
		return
	if _go_to_rect(u, mine.tile, mine.size, dt):
		u.hidden = true
		u.work_timer = MINE_TIME


func _gather_wood(u: Unit, dt: float) -> void:
	if u.carry >= CARRY and u.carry_kind == "wood" or (u.carry > 0 and u.carry_kind == "gold"):
		_deliver(u, dt)
		return
	var t: Vector2i = u.order.tile
	if grid.get_terrain(t) != Grid.TREE:
		var other := find_tree(Vector2(t) + Vector2(0.5, 0.5), u.pos)
		if other.x < 0:
			if u.carry > 0:
				_deliver(u, dt)
			else:
				_next_order(u)
		else:
			u.order.tile = other
		return
	var centre := Vector2(t) + Vector2(0.5, 0.5)
	if centre.distance_to(u.pos) > 1.6:
		if not _go_to_rect(u, t, 1, dt):
			# Surrounded by other trees: pick a different one.
			if u.path_goal == Vector2.INF:
				var other := find_tree(u.pos, u.pos)
				if other.x >= 0 and other != t:
					u.order.tile = other
				else:
					_next_order(u)
			return
	u.facing = (centre - u.pos).normalized()
	u.anim = "work"
	u.work_timer += dt
	if u.work_timer >= CHOP_TIME / CARRY:
		u.work_timer = 0.0
		if u.carry_kind != "wood":
			u.carry = 0
		u.carry_kind = "wood"
		var i := grid.index(t)
		var take := mini(1, grid.tree_wood[i])
		grid.tree_wood[i] -= take
		u.carry += take
		if grid.tree_wood[i] <= 0:
			grid.clear_tree(t)
			tree_removed.emit(t)


## Walk to the nearest drop-off and unload. True once empty or impossible.
func _deliver(u: Unit, dt: float) -> bool:
	if u.carry <= 0:
		return true
	var depot := nearest_dropoff(u, u.carry_kind)
	if depot == null:
		return true
	if _go_to_rect(u, depot.tile, depot.size, dt):
		players[u.team][u.carry_kind] += u.carry
		u.carry = 0
		u.path_goal = Vector2.INF
		return true
	return false


func _start_building(u: Unit, dt: float) -> void:
	var o := u.order
	var def: Dictionary = Defs.buildings[o.id]
	var size := int(def.size)
	var tile: Vector2i = o.tile
	var r := Rect2(Vector2(tile), Vector2(size, size))
	var near := u.pos.distance_to(u.pos.clamp(r.position, r.end)) < 1.2
	if not near:
		if grid.approach_tile(tile, size, u.pos).x < 0:
			notice.emit(u.team, "Can't reach the building site", u.pos)
			_next_order(u)
			return
		_go_to_rect(u, tile, size, dt)
		return
	if not can_place(o.id, tile):
		notice.emit(u.team, "Can't build there", u.pos)
		_next_order(u)
		return
	if not can_afford(u.team, def.cost):
		notice.emit(u.team, "Not enough resources", u.pos)
		_next_order(u)
		return
	pay(u.team, def.cost)
	var b := add_building(o.id, u.team, tile, false)
	u.order = {"type": "construct", "target": b.id}
	u.path_goal = Vector2.INF


func _construct(u: Unit, dt: float) -> void:
	var b = get_entity(u.order.target)
	if b == null or (b.complete and b.hp >= b.max_hp):
		_after_construct(u, b)
		return
	if not _go_to_rect(u, b.tile, b.size, dt):
		return
	u.facing = (b.pos - u.pos).normalized()
	u.anim = "work"
	var rate: float = dt / maxf(1.0, float(b.def.build_time))
	if not b.complete:
		b.progress = minf(1.0, b.progress + rate)
		b.hp = minf(b.max_hp, b.hp + b.max_hp * 0.9 * rate)
		if b.progress >= 1.0:
			b.complete = true
			notice.emit(b.team, "%s complete" % b.def.name, b.pos)
	else:
		# Repairs cost 1 wood per second.
		u.work_timer += dt
		if u.work_timer >= 1.0:
			if players[u.team].wood < 1:
				_next_order(u)
				return
			players[u.team].wood -= 1
			u.work_timer = 0.0
		b.hp = minf(b.max_hp, b.hp + b.max_hp * rate * 1.2)


func _after_construct(u: Unit, b) -> void:
	if not u.queue.is_empty():
		_next_order(u)
		return
	_start_order(u, {})
	if b == null:
		return
	# Idle builders put themselves back to work.
	if "gold" in b.def.get("dropoff", []):
		var m := nearest_mine(b.pos, 12.0)
		if m:
			command_gather_gold([u], m)
			return
	if "wood" in b.def.get("dropoff", []):
		command_gather_wood([u], Vector2i(b.pos))


# ---------------------------------------------------------------- movement

## Walk beside a rectangle. Returns true once adjacent.
func _go_to_rect(u: Unit, tile: Vector2i, size: int, dt: float) -> bool:
	var r := Rect2(Vector2(tile), Vector2(size, size))
	var nearest := u.pos.clamp(r.position, r.end)
	if u.pos.distance_to(nearest) <= float(u.def.radius) + 0.4:
		u.path = PackedVector2Array()
		u.path_goal = Vector2.INF
		return true
	if u.path_goal == Vector2.INF or u.path_i >= u.path.size():
		if u.repath_timer > 0.0:
			return false
		u.repath_timer = 0.5
		var t := grid.approach_tile(tile, size, u.pos)
		if t.x < 0:
			u.path_goal = Vector2.INF
			return false
		var centre := Vector2(t) + Vector2(0.5, 0.5)
		_set_path(u, centre.move_toward(centre.clamp(r.position, r.end), 0.3))
	_follow(u, dt)
	return false


func _set_path(u: Unit, goal: Vector2) -> void:
	u.path = grid.find_path(u.pos, goal, float(u.def.radius) * 0.8)
	u.path_i = 0
	u.path_goal = goal


## Walk to a point. Returns true on arrival (or when it can't get closer).
func _travel(u: Unit, goal: Vector2, dt: float) -> bool:
	if u.path_goal != goal:
		_set_path(u, goal)
		u.best_dist = INF
		u.stuck_timer = 0.0
	if u.path_i >= u.path.size():
		u.path_goal = Vector2.INF
		return true
	_follow(u, dt)
	var left := u.pos.distance_to(u.path[u.path.size() - 1]) + (u.path.size() - 1 - u.path_i) * 20.0
	if left < u.best_dist - 0.1:
		u.best_dist = left
		u.stuck_timer = 0.0
	else:
		u.stuck_timer += dt
		if u.stuck_timer > 0.6 and u.pos.distance_to(goal) < 1.6:
			u.path_goal = Vector2.INF
			return true
		if u.stuck_timer > 2.0:
			_set_path(u, goal)
			u.stuck_timer = 0.0
			u.best_dist = INF
	return false


func _follow(u: Unit, dt: float) -> void:
	var budget := float(u.def.speed) * dt
	while budget > 0.0001 and u.path_i < u.path.size():
		var p := u.path[u.path_i]
		var d := u.pos.distance_to(p)
		var step_len := minf(d, budget)
		if d > 0.001:
			var dir := (p - u.pos) / d
			var nxt := u.pos + dir * step_len
			if not grid.walkable(Vector2i(nxt.floor())):
				# The map changed (new building) or we were pushed off line.
				u.path_goal = Vector2.INF
				return
			u.pos = nxt
			u.facing = dir
			u.anim = "walk"
		budget -= step_len
		if u.pos.distance_to(p) < 0.05:
			u.path_i += 1


## Keeps units from stacking. Busy workers pass through each other.
func _separate(dt: float) -> void:
	var cells: Dictionary = {}
	var list: Array = []
	for e in entities.values():
		if e.is_building or e.hidden or e.order_type() in ["gather_gold", "gather_wood", "return"]:
			continue
		list.append(e)
		var c := Vector2i(e.pos.floor())
		if not cells.has(c):
			cells[c] = []
		cells[c].append(e)
	for u in list:
		var c := Vector2i(u.pos.floor())
		var push := Vector2.ZERO
		for y in range(-1, 2):
			for x in range(-1, 2):
				for other in cells.get(c + Vector2i(x, y), []):
					if other == u:
						continue
					var away: Vector2 = u.pos - other.pos
					var d := away.length()
					var want := float(u.def.radius) + float(other.def.radius)
					if d >= want:
						continue
					if d < 0.001:
						away = Vector2.from_angle(u.id * 2.4)
						d = 0.001
					# Units standing their ground are harder to shove.
					var weight := 0.25 if u.anim == "attack" or u.order_type() == "hold" else 1.0
					if other.team != u.team and u.order_type() == "hold":
						weight = 0.0
					push += away.normalized() * (want - d) * weight
		if push == Vector2.ZERO:
			continue
		push = push.limit_length(dt * 2.5)
		var target: Vector2 = u.pos + push
		if grid.walkable(Vector2i(target.floor())):
			u.pos = target


# ---------------------------------------------------------------- fog / end

func update_fog() -> void:
	for i in fog.size():
		if fog[i] == 2:
			fog[i] = 1
	for e in entities.values():
		if e.team != fog_team:
			continue
		var r: float = float(e.def.sight) + (e.size * 0.5 if e.is_building else 0.0)
		var ri := int(ceil(r))
		var c := Vector2i(e.pos.floor())
		for y in range(maxi(0, c.y - ri), mini(grid.height, c.y + ri + 1)):
			var dy: float = y + 0.5 - e.pos.y
			var span: float = r * r - dy * dy
			if span < 0.0:
				continue
			var half := sqrt(span)
			for x in range(maxi(0, int(e.pos.x - half)), mini(grid.width, int(e.pos.x + half) + 1)):
				fog[y * grid.width + x] = 2


func _check_victory() -> void:
	var alive := {1: false, 2: false}
	for e in entities.values():
		if e.is_building and e.team != 0:
			alive[e.team] = true
	for team in [1, 2]:
		if not alive[team]:
			winner = 3 - team
			game_over.emit(winner)
			return
