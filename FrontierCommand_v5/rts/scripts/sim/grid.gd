extends RefCounted
## Tile map: terrain, building occupancy, pathfinding and connectivity.

const GRASS := 0
const WATER := 1
const ROCK := 2
const TREE := 3
const BRIDGE := 4
const TREE_WOOD := 60

var width: int = 64
var height: int = 64
var terrain := PackedByteArray()
var tree_wood := PackedInt32Array()
var occupant := PackedInt32Array()
var astar := AStarGrid2D.new()
var _region := PackedInt32Array()
var _region_dirty := true


func setup(w: int, h: int) -> void:
	width = w
	height = h
	terrain.resize(w * h)
	terrain.fill(GRASS)
	tree_wood.resize(w * h)
	tree_wood.fill(0)
	occupant.resize(w * h)
	occupant.fill(0)


func build_paths() -> void:
	astar.region = Rect2i(0, 0, width, height)
	astar.cell_size = Vector2.ONE
	astar.offset = Vector2(0.5, 0.5)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in height:
		for x in width:
			refresh(Vector2i(x, y))


func inside(t: Vector2i) -> bool:
	return t.x >= 0 and t.y >= 0 and t.x < width and t.y < height


func index(t: Vector2i) -> int:
	return t.y * width + t.x


func get_terrain(t: Vector2i) -> int:
	return terrain[index(t)]


func walkable(t: Vector2i) -> bool:
	if not inside(t):
		return false
	var i := index(t)
	var k := terrain[i]
	return (k == GRASS or k == BRIDGE) and occupant[i] == 0


func refresh(t: Vector2i) -> void:
	astar.set_point_solid(t, not walkable(t))
	_region_dirty = true


## Turns a felled tree into open ground. Connectivity is patched in place when
## possible, because flood filling a large map for every tree is slow.
func clear_tree(t: Vector2i) -> void:
	var i := index(t)
	terrain[i] = GRASS
	astar.set_point_solid(t, false)
	if _region_dirty:
		return
	var found := 0
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var n: Vector2i = t + d
		if inside(n) and _region[index(n)] != 0:
			if found != 0 and _region[index(n)] != found:
				_region_dirty = true
				return
			found = _region[index(n)]
	if found == 0:
		_region_dirty = true
	else:
		_region[i] = found


func set_occupant(tile: Vector2i, size: int, id: int) -> void:
	for y in size:
		for x in size:
			var t := tile + Vector2i(x, y)
			occupant[index(t)] = id
			refresh(t)


func area_free(tile: Vector2i, size: int) -> bool:
	for y in size:
		for x in size:
			var t := tile + Vector2i(x, y)
			if not inside(t) or get_terrain(t) != GRASS or occupant[index(t)] != 0:
				return false
	return true


## Connected-area label of a tile (0 = blocked). Rebuilt only after changes.
func region(t: Vector2i) -> int:
	if _region_dirty:
		_rebuild_regions()
	if not inside(t):
		return 0
	return _region[index(t)]


func _rebuild_regions() -> void:
	_region_dirty = false
	_region.resize(width * height)
	_region.fill(0)
	var label := 0
	for start in width * height:
		var s := Vector2i(start % width, start / width)
		if _region[start] != 0 or not walkable(s):
			continue
		label += 1
		_region[start] = label
		var stack: Array[Vector2i] = [s]
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var n: Vector2i = c + d
				if walkable(n) and _region[index(n)] == 0:
					_region[index(n)] = label
					stack.push_back(n)


## Nearest walkable tile to `from`, optionally restricted to one region.
func nearest_walkable(from: Vector2i, in_region: int = 0, max_r: int = 64) -> Vector2i:
	from = from.clamp(Vector2i.ZERO, Vector2i(width - 1, height - 1))
	for r in max_r:
		var best := Vector2i(-1, -1)
		var best_d := INF
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var t := from + Vector2i(x, y)
				if walkable(t) and (in_region == 0 or region(t) == in_region):
					var d := float(x * x + y * y)
					if d < best_d:
						best_d = d
						best = t
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


## Walkable tile next to a rectangle, reachable from `from`. (-1,-1) if none.
func approach_tile(rect_pos: Vector2i, size: int, from: Vector2) -> Vector2i:
	var reg := region(Vector2i(from))
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in range(-1, size + 1):
		for x in range(-1, size + 1):
			if x >= 0 and x < size and y >= 0 and y < size:
				continue
			var t := rect_pos + Vector2i(x, y)
			if not walkable(t) or (reg != 0 and region(t) != reg):
				continue
			var d := from.distance_squared_to(Vector2(t) + Vector2(0.5, 0.5))
			if d < best_d:
				best_d = d
				best = t
	return best


func line_clear(a: Vector2, b: Vector2, radius: float) -> bool:
	var dist := a.distance_to(b)
	if dist < 0.01:
		return true
	var side := (b - a).orthogonal().normalized() * radius
	var steps := int(ceil(dist / 0.25))
	for i in steps + 1:
		var p := a.lerp(b, float(i) / steps)
		if not walkable(Vector2i((p + side).floor())) or not walkable(Vector2i((p - side).floor())):
			return false
	return true


## Smoothed list of waypoints from a position towards a goal.
func find_path(from: Vector2, goal: Vector2, radius: float) -> PackedVector2Array:
	var a := Vector2i(from.floor())
	if not walkable(a):
		a = nearest_walkable(a)
	var b := Vector2i(goal.floor())
	if not walkable(b) or region(b) != region(a):
		b = nearest_walkable(b, region(a))
		if b.x < 0:
			return PackedVector2Array()
		goal = Vector2(b) + Vector2(0.5, 0.5)
	var raw := astar.get_point_path(a, b, true)
	if raw.is_empty():
		return PackedVector2Array()
	raw[raw.size() - 1] = goal
	var out := PackedVector2Array()
	var anchor := from
	var i := 0
	while i < raw.size():
		var far := i
		var j := mini(raw.size() - 1, i + 12)
		while j > i:
			if line_clear(anchor, raw[j], radius):
				far = j
				break
			j -= 1
		out.append(raw[far])
		anchor = raw[far]
		i = far + 1
	return out
