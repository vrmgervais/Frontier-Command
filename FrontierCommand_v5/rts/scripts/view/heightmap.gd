extends RefCounted
## Visual ground height. The simulation is flat: hills change how the map looks,
## never where units can go or how far they shoot.

const Grid := preload("res://scripts/sim/grid.gd")

const WATER_LEVEL := -0.16

var width := 0
var height := 0
## One height per tile corner.
var corners := PackedFloat32Array()
var highest := 0.0


func build(grid: Grid, seed_value: int, flats: Array, settings: Dictionary) -> void:
	width = grid.width
	height = grid.height
	corners.resize((width + 1) * (height + 1))
	var hill := float(settings.get("hill_height", 1.5))
	var rise := float(settings.get("ridge_height", 2.0))
	var broad := FastNoiseLite.new()
	broad.seed = seed_value
	broad.frequency = float(settings.get("hill_frequency", 0.055))
	broad.fractal_octaves = 2
	var fine := FastNoiseLite.new()
	fine.seed = seed_value + 9
	fine.frequency = 0.21
	var rolling := FastNoiseLite.new()
	rolling.seed = seed_value + 21
	rolling.frequency = 0.095
	rolling.fractal_octaves = 2
	var water_dist := _distance(grid, func(k): return k == Grid.WATER or k == Grid.BRIDGE, 6)
	var open_dist := _distance(grid, func(k): return k != Grid.ROCK, 4)
	var w := width
	var h := height
	for y in h + 1:
		for x in w + 1:
			# Mirrored like the maps, so both sides get the same scenery.
			var mx := w - x
			var my := h - y
			var n := (broad.get_noise_2d(x, y) + broad.get_noise_2d(mx, my)) * 0.5
			var v := smoothstep(-0.22, 0.42, n) * hill
			v += (fine.get_noise_2d(x, y) + 0.2) * 0.12
			# Smaller mounds and hollows so the slopes read clearly from above.
			v += (rolling.get_noise_2d(x, y) + 0.45) * hill * 0.3
			var near_water := 99.0
			var inside_rock := 99.0
			var wet := 0
			for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
				var t: Vector2i = Vector2i(x, y) + d
				if not grid.inside(t):
					continue
				var i := grid.index(t)
				near_water = minf(near_water, water_dist[i])
				inside_rock = minf(inside_rock, open_dist[i])
				if grid.terrain[i] == Grid.WATER or grid.terrain[i] == Grid.BRIDGE:
					wet += 1
			# Land slopes gently down to the shore.
			v *= smoothstep(0.0, 5.0, near_water)
			if wet > 0:
				v = -0.12 * wet
			else:
				# Dry land never dips below the water surface.
				v = maxf(v, 0.05)
			# Rocky ground that nobody can walk on rises into real ridges.
			if inside_rock > 0.0:
				v += rise * minf(1.0, inside_rock / 1.5) * (0.75 + fine.get_noise_2d(x * 2.0, y * 2.0) * 0.6)
			corners[y * (w + 1) + x] = v
	# Level ground for bases and mines. Each entry is [centre, radius].
	for f in flats:
		_level(f[0], f[1])
	highest = 0.0
	for v in corners:
		highest = maxf(highest, v)


## Steps (in tiles) from each matching tile to the nearest tile that does not
## match, or the other way round for water. Capped at `limit`.
func _distance(grid: Grid, is_source: Callable, limit: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(width * height)
	out.fill(float(limit))
	var queue: Array[Vector2i] = []
	for y in height:
		for x in width:
			if is_source.call(grid.get_terrain(Vector2i(x, y))):
				out[y * width + x] = 0.0
				queue.append(Vector2i(x, y))
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		var next := out[c.y * width + c.x] + 1.0
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = c + d
			if grid.inside(n) and out[n.y * width + n.x] > next:
				out[n.y * width + n.x] = next
				queue.append(n)
	return out


func _level(centre: Vector2, radius: float) -> void:
	var target := at(centre.x, centre.y)
	var reach := radius + 4.0
	for y in range(maxi(0, int(centre.y - reach)), mini(height, int(centre.y + reach)) + 1):
		for x in range(maxi(0, int(centre.x - reach)), mini(width, int(centre.x + reach)) + 1):
			var i := y * (width + 1) + x
			if corners[i] < 0.0:
				continue
			var d := Vector2(x, y).distance_to(centre)
			corners[i] = lerpf(target, corners[i], smoothstep(radius, reach, d))


## Flattens the ground under a new building and returns the level chosen.
func flatten(tile: Vector2i, size: int) -> float:
	var total := 0.0
	for y in size + 1:
		for x in size + 1:
			total += corner(tile.x + x, tile.y + y)
	var level := maxf(0.0, total / ((size + 1) * (size + 1)))
	for y in range(-1, size + 2):
		for x in range(-1, size + 2):
			var c := tile + Vector2i(x, y)
			if c.x < 0 or c.y < 0 or c.x > width or c.y > height or corner(c.x, c.y) < 0.0:
				continue
			var ring := x < 0 or y < 0 or x > size or y > size
			var i := c.y * (width + 1) + c.x
			corners[i] = lerpf(corners[i], level, 0.45 if ring else 1.0)
	return level


func corner(x: int, y: int) -> float:
	return corners[clampi(y, 0, height) * (width + 1) + clampi(x, 0, width)]


## Height at any point, matching the two triangles drawn for each tile.
func at(x: float, y: float) -> float:
	var tx := clampi(int(floor(x)), 0, width - 1)
	var ty := clampi(int(floor(y)), 0, height - 1)
	var fx := clampf(x - tx, 0.0, 1.0)
	var fy := clampf(y - ty, 0.0, 1.0)
	var a := corner(tx, ty)
	var c := corner(tx + 1, ty + 1)
	if fx >= fy:
		var b := corner(tx + 1, ty)
		return a + (b - a) * fx + (c - b) * fy
	var d := corner(tx, ty + 1)
	return a + (c - d) * fx + (d - a) * fy


## Height for things that stand or float: never below the water surface.
func stand(p: Vector2) -> float:
	return maxf(0.0, at(p.x, p.y))


func on_ground(p: Vector2, lift: float = 0.0) -> Vector3:
	return Vector3(p.x, stand(p) + lift, p.y)


func normal(x: float, y: float) -> Vector3:
	var e := 0.5
	return Vector3(at(x - e, y) - at(x + e, y), 2.0 * e, at(x, y - e) - at(x, y + e)).normalized()


## First point where a ray meets the ground (raised by `lift`).
func raycast(from: Vector3, dir: Vector3, lift: float = 0.0) -> Vector2:
	if dir.y > -0.001:
		return Vector2(from.x, from.z)
	var top := highest + lift + 0.1
	var t := maxf(0.0, (top - from.y) / dir.y)
	var end := (lift - 0.2 - from.y) / dir.y
	var step := 0.2
	var last := t
	while t <= end:
		var p := from + dir * t
		if p.y <= stand(Vector2(p.x, p.z)) + lift:
			var lo := last
			var hi := t
			for i in 8:
				var mid := (lo + hi) * 0.5
				var q := from + dir * mid
				if q.y <= stand(Vector2(q.x, q.z)) + lift:
					hi = mid
				else:
					lo = mid
			var r := from + dir * hi
			return Vector2(r.x, r.z)
		last = t
		t += step
	var f := from + dir * ((lift - from.y) / dir.y)
	return Vector2(f.x, f.z)
