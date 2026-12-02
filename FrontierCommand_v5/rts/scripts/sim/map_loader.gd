extends RefCounted
## Turns a map JSON file into grid terrain. Maps are mirrored (rotated 180
## degrees) so both sides get the same ground.

const Grid := preload("res://scripts/sim/grid.gd")


static func build(grid: Grid, data: Dictionary) -> Dictionary:
	var w := int(data["size"][0])
	var h := int(data["size"][1])
	grid.setup(w, h)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(data.get("seed", 1))

	for f in data.get("forests", []):
		_blob(grid, Vector2(f[0], f[1]), float(f[2]), Grid.TREE, rng)
	for r in data.get("rocks", []):
		_blob(grid, Vector2(r[0], r[1]), float(r[2]), Grid.ROCK, rng)
	# Rocky ridges: thick lines between two points.
	for ridge in data.get("ridges", []):
		var a := Vector2(ridge[0][0], ridge[0][1])
		var b := Vector2(ridge[1][0], ridge[1][1])
		var steps := int(a.distance_to(b)) + 1
		for i in steps + 1:
			_blob(grid, a.lerp(b, float(i) / steps), 1.6, Grid.ROCK, rng)
	for r in data.get("water", []):
		_rect(grid, r, Grid.WATER)
	for r in data.get("bridges", []):
		_rect(grid, r, Grid.BRIDGE)
		# Keep the bridge approaches open.
		_rect(grid, [r[0], r[1] - 3, r[2], 3], Grid.GRASS)
		_rect(grid, [r[0], r[1] + r[3], r[2], 3], Grid.GRASS)
	for p in data.get("paths", []):
		var a := Vector2(p[0][0], p[0][1])
		var b := Vector2(p[1][0], p[1][1])
		var steps := int(a.distance_to(b)) * 2 + 1
		for i in steps + 1:
			var c := a.lerp(b, float(i) / steps)
			_rect(grid, [int(c.x) - 1, int(c.y) - 1, 3, 3], Grid.GRASS)

	var starts: Array = []
	for s in data["starts"]:
		var t := Vector2i(s[0], s[1])
		starts.append(t)
		starts.append(Vector2i(w - t.x - 4, h - t.y - 4))
	var mines: Array = []
	for m in data["mines"]:
		var t := Vector2i(m[0], m[1])
		mines.append(t)
		mines.append(Vector2i(w - t.x - 3, h - t.y - 3))
	# Clear room around town halls and mines.
	for s in starts:
		_rect(grid, [s.x - 2, s.y - 2, 8, 8], Grid.GRASS)
	for m in mines:
		_rect(grid, [m.x - 2, m.y - 2, 7, 7], Grid.GRASS)
	for i in grid.terrain.size():
		grid.tree_wood[i] = Grid.TREE_WOOD if grid.terrain[i] == Grid.TREE else 0
	grid.build_paths()
	return {"starts": starts, "mines": mines}


static func _set_mirrored(grid: Grid, t: Vector2i, kind: int) -> void:
	if grid.inside(t):
		grid.terrain[grid.index(t)] = kind
	var m := Vector2i(grid.width - 1 - t.x, grid.height - 1 - t.y)
	if grid.inside(m):
		grid.terrain[grid.index(m)] = kind


static func _rect(grid: Grid, r: Array, kind: int) -> void:
	for y in range(int(r[1]), int(r[1] + r[3])):
		for x in range(int(r[0]), int(r[0] + r[2])):
			_set_mirrored(grid, Vector2i(x, y), kind)


static func _blob(grid: Grid, c: Vector2, radius: float, kind: int, rng: RandomNumberGenerator) -> void:
	var r := int(radius) + 1
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if Vector2(x, y).length() <= radius + rng.randf_range(-0.9, 0.5):
				_set_mirrored(grid, Vector2i(int(c.x) + x, int(c.y) + y), kind)
