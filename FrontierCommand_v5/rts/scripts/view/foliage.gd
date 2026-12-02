extends Node3D
## Grass, flowers, bushes, reeds, mushrooms and pebbles, scattered in irregular
## patches. Purely decorative: units walk straight through.

const Grid := preload("res://scripts/sim/grid.gd")
const MeshKit := preload("res://scripts/view/mesh_kit.gd")

const CHUNK := 24

var grid: Grid
var factory
var density := 1.0
## Tiles with flowers, used by butterflies.
var flower_spots: Array = []
var _kinds: Dictionary = {}
## Vector2i tile -> array of [MultiMesh, index], so building sites can be cleared.
var _by_tile: Dictionary = {}


func setup(g: Grid, f, settings: Dictionary) -> void:
	grid = g
	factory = f
	density = float(settings.get("density", 1.0))
	_make_meshes()
	_scatter()


func _make_meshes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for variant in 2:
		var k := MeshKit.new()
		var low := Color(0.25, 0.43, 0.14) if variant == 0 else Color(0.38, 0.45, 0.15)
		var high := Color(0.52, 0.72, 0.28) if variant == 0 else Color(0.74, 0.7, 0.34)
		for i in 9:
			var base := Vector3(rng.randf_range(-0.14, 0.14), 0, rng.randf_range(-0.14, 0.14))
			var tip := base + Vector3(rng.randf_range(-0.09, 0.09), rng.randf_range(0.12, 0.3), rng.randf_range(-0.09, 0.09))
			k.blade(base, tip, 0.05, low, high)
		_kinds["grass%d" % variant] = {"mesh": k.commit(), "sway": 0.9, "shadow": false}
	var petals := [Color(0.98, 0.88, 0.3), Color(0.95, 0.95, 0.98), Color(0.86, 0.4, 0.75), Color(0.4, 0.55, 0.95)]
	for variant in petals.size():
		var k := MeshKit.new()
		for i in 5:
			var base := Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
			var top := base + Vector3(0, rng.randf_range(0.1, 0.2), 0)
			k.blade(base, top, 0.025, Color(0.25, 0.45, 0.15), Color(0.4, 0.6, 0.22))
			k.ball(0.036, petals[variant], top, Vector3(1, 0.55, 1), 5)
		_kinds["flower%d" % variant] = {"mesh": k.commit(), "sway": 0.8, "shadow": false}
	for variant in 2:
		var k := MeshKit.new()
		var leaf := Color(0.17, 0.4, 0.18) if variant == 0 else Color(0.33, 0.48, 0.17)
		for i in 6:
			var p := Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.06, 0.2), rng.randf_range(-0.2, 0.2))
			k.ball(rng.randf_range(0.1, 0.19), leaf.lightened(rng.randf_range(0.0, 0.18)), p, Vector3(1, 0.85, 1), 5)
		if variant == 1:
			for i in 7:
				k.ball(0.03, Color(0.8, 0.15, 0.2), Vector3(rng.randf_range(-0.28, 0.28), rng.randf_range(0.15, 0.36), rng.randf_range(-0.28, 0.28)), Vector3.ONE, 4)
		_kinds["bush%d" % variant] = {"mesh": k.commit(), "sway": 0.18, "shadow": true}
	var reeds := MeshKit.new()
	for i in 11:
		var base := Vector3(rng.randf_range(-0.22, 0.22), 0, rng.randf_range(-0.22, 0.22))
		var tip := base + Vector3(rng.randf_range(-0.1, 0.1), rng.randf_range(0.35, 0.7), rng.randf_range(-0.1, 0.1))
		reeds.blade(base, tip, 0.045, Color(0.28, 0.38, 0.16), Color(0.66, 0.68, 0.34))
		if i % 3 == 0:
			reeds.cone(0.028, 0.028, 0.14, Color(0.4, 0.24, 0.12), tip)
	_kinds["reeds"] = {"mesh": reeds.commit(), "sway": 0.28, "shadow": false}
	var shrooms := MeshKit.new()
	for i in 4:
		var p := Vector3(rng.randf_range(-0.18, 0.18), 0, rng.randf_range(-0.18, 0.18))
		var h := rng.randf_range(0.06, 0.12)
		shrooms.cone(0.018, 0.024, h, Color(0.9, 0.86, 0.74), p + Vector3(0, h * 0.5, 0))
		shrooms.cone(0.0, 0.065, 0.06, Color(0.82, 0.2, 0.14) if i % 2 else Color(0.62, 0.42, 0.22), p + Vector3(0, h + 0.02, 0), Vector3.ZERO, 7)
	_kinds["mushrooms"] = {"mesh": shrooms.commit(), "sway": 0.0, "shadow": false}
	var stones := MeshKit.new()
	for i in 5:
		stones.ball(rng.randf_range(0.04, 0.09), Color(0.55, 0.54, 0.5).darkened(rng.randf_range(0.0, 0.2)),
			Vector3(rng.randf_range(-0.25, 0.25), 0.02, rng.randf_range(-0.25, 0.25)), Vector3(1, 0.6, 1.2), 5)
	_kinds["pebbles"] = {"mesh": stones.commit(), "sway": 0.0, "shadow": false}


func _scatter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var patch := FastNoiseLite.new()
	patch.seed = 12
	patch.frequency = 0.13
	var meadow := FastNoiseLite.new()
	meadow.seed = 40
	meadow.frequency = 0.075
	# "kind cx cy" -> array of [Transform3D, tile]
	var lists: Dictionary = {}
	var put := func(kind: String, t: Vector2i, low: float, high: float) -> void:
		var p := Vector2(t) + Vector2(rng.randf(), rng.randf())
		var s := rng.randf_range(low, high)
		var basis_s := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.25), s))
		var key := "%s %d %d" % [kind, t.x / CHUNK, t.y / CHUNK]
		if not lists.has(key):
			lists[key] = []
		lists[key].append([Transform3D(basis_s, factory.heights.on_ground(p, -0.01)), t])
	for y in grid.height:
		for x in grid.width:
			var t := Vector2i(x, y)
			var k := grid.get_terrain(t)
			var near_water := false
			var near_tree := false
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var n: Vector2i = t + d
				if grid.inside(n):
					near_water = near_water or grid.get_terrain(n) == Grid.WATER
					near_tree = near_tree or grid.get_terrain(n) == Grid.TREE
			if k == Grid.GRASS:
				var thick := patch.get_noise_2d(x, y)
				if near_water and rng.randf() < 0.45 * density:
					put.call("reeds", t, 0.7, 1.25)
				if rng.randf() < clampf(0.2 + thick * 1.3, 0.03, 0.85) * density:
					var dry := "grass1" if meadow.get_noise_2d(x + 90, y) > 0.2 else "grass0"
					put.call(dry, t, 0.65, 1.35)
					if thick > 0.25:
						put.call(dry, t, 0.7, 1.5)
				var bloom := meadow.get_noise_2d(x, y)
				if bloom > 0.3 and rng.randf() < (bloom - 0.22) * 1.6 * density:
					var colour := int(absf(patch.get_noise_2d(x * 0.35 + 50, y * 0.35)) * 19.0) % 4
					put.call("flower%d" % colour, t, 0.8, 1.3)
					flower_spots.append(t)
				if rng.randf() < (0.16 if near_tree else 0.012) * density:
					put.call("bush%d" % (1 if rng.randf() < 0.2 else 0), t, 0.55, 1.15)
				if near_tree and rng.randf() < 0.07 * density:
					put.call("mushrooms", t, 0.8, 1.3)
				if rng.randf() < 0.025 * density:
					put.call("pebbles", t, 0.7, 1.4)
			elif k == Grid.TREE:
				# Undergrowth beneath the canopy.
				if rng.randf() < 0.4 * density:
					put.call("bush0", t, 0.5, 0.95)
				if rng.randf() < 0.1 * density:
					put.call("mushrooms", t, 0.8, 1.4)
			elif k == Grid.ROCK and rng.randf() < 0.18 * density:
				put.call("bush0" if rng.randf() < 0.4 else "grass1", t, 0.6, 1.1)
	var materials: Dictionary = {}
	for key: String in lists:
		var kind := key.get_slice(" ", 0)
		var info: Dictionary = _kinds[kind]
		if not materials.has(kind):
			materials[kind] = factory.swaying(factory.material(Color.WHITE), info.sway)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = info.mesh
		mm.instance_count = lists[key].size()
		for i in lists[key].size():
			var entry: Array = lists[key][i]
			mm.set_instance_transform(i, entry[0])
			if not _by_tile.has(entry[1]):
				_by_tile[entry[1]] = []
			_by_tile[entry[1]].append([mm, i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = materials[kind]
		if not info.shadow:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


## Removes plants where a building now stands.
func clear_area(tile: Vector2i, size: int) -> void:
	var gone := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -5, 0))
	for y in range(-1, size + 1):
		for x in range(-1, size + 1):
			var t := tile + Vector2i(x, y)
			var ring := x < 0 or y < 0 or x >= size or y >= size
			for entry in _by_tile.get(t, []):
				var mm: MultiMesh = entry[0]
				if ring:
					# Keep the surrounding plants, settled onto the new ground.
					var xf := mm.get_instance_transform(entry[1])
					if xf.origin.y > -4.0:
						xf.origin.y = factory.heights.stand(Vector2(xf.origin.x, xf.origin.z)) - 0.01
						mm.set_instance_transform(entry[1], xf)
				else:
					mm.set_instance_transform(entry[1], gone)
