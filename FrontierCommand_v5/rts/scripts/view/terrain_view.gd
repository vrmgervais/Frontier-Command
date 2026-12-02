extends Node3D
## Ground, water, trees, rocks and ground detail.

const Grid := preload("res://scripts/sim/grid.gd")
const Defs := preload("res://scripts/core/defs.gd")
const WATER_SHADER := preload("res://shaders/water.gdshader")

var grid: Grid
var factory
var _tree_parts: Array = []
var _tree_index: Dictionary = {}
var _stumps: Node3D
var _scenery: Dictionary = {}
var _chunks: Dictionary = {}
var _ground_colors := PackedColorArray()
var _ground_material: ShaderMaterial

const CHUNK := 16


func setup(g: Grid, f) -> void:
	grid = g
	factory = f
	_scenery = Defs.scenery
	_build_ground()
	_build_water()
	_build_trees()
	_build_scatter()
	_stumps = Node3D.new()
	add_child(_stumps)


func _build_ground() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.09
	var color_at := func(x: int, y: int) -> Color:
		var wet := 0
		var trees := 0
		var rocks := 0
		for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
			var t: Vector2i = (Vector2i(x, y) + d).clamp(Vector2i.ZERO, Vector2i(grid.width - 1, grid.height - 1))
			var k := grid.get_terrain(t)
			if k == Grid.WATER or k == Grid.BRIDGE:
				wet += 1
			elif k == Grid.TREE:
				trees += 1
			elif k == Grid.ROCK:
				rocks += 1
		var n := noise.get_noise_2d(x, y)
		var c := Color(0.31, 0.5, 0.19).lerp(Color(0.47, 0.6, 0.23), clampf(n * 1.4 + 0.5, 0, 1))
		if noise.get_noise_2d(x + 300, y) > 0.28:
			c = c.lerp(Color(0.58, 0.5, 0.3), 0.55)
		# Higher ground is a little lighter and drier.
		var lift: float = factory.heights.corner(x, y)
		c = c.lerp(Color(0.62, 0.66, 0.33), clampf((lift - 0.5) * 0.28, 0.0, 0.3))
		# Fixed "hillshade": slopes facing the north-west are lighter. This keeps
		# the relief readable at any time of day and from straight above.
		var heights = factory.heights
		var slope := Vector2(heights.corner(x - 1, y) - heights.corner(x + 1, y), heights.corner(x, y - 1) - heights.corner(x, y + 1)) * 0.5
		var shade := clampf(slope.dot(Vector2(0.62, 0.78)) * 0.75, -0.42, 0.3)
		c = Color(c.r * (1.0 + shade), c.g * (1.0 + shade), c.b * (1.0 + shade))
		c = c.lerp(Color(0.19, 0.32, 0.13), trees * 0.2)
		c = c.lerp(Color(0.44, 0.41, 0.36), rocks * 0.22)
		if wet > 0:
			c = c.lerp(Color(0.72, 0.62, 0.42), 0.75) if wet < 4 else Color(0.24, 0.3, 0.26)
		return c.srgb_to_linear()
	_ground_colors.resize((grid.width + 1) * (grid.height + 1))
	for y in grid.height + 1:
		for x in grid.width + 1:
			_ground_colors[y * (grid.width + 1) + x] = color_at.call(x, y)
	_ground_material = factory.material(Color.WHITE, 0.0, 1.0)
	for cy in ceili(float(grid.height) / CHUNK):
		for cx in ceili(float(grid.width) / CHUNK):
			var mi := MeshInstance3D.new()
			mi.material_override = _ground_material
			add_child(mi)
			_chunks[Vector2i(cx, cy)] = mi
			_build_chunk(Vector2i(cx, cy))
	# Bridge decks.
	for y in grid.height:
		for x in grid.width:
			if grid.get_terrain(Vector2i(x, y)) == Grid.BRIDGE:
				for i in 3:
					factory.box(self, Vector3(1.0, 0.1, 0.3), factory.WOOD if (i + y) % 2 else factory.WOOD.darkened(0.15),
						Vector3(x + 0.5, -0.05, y + 0.17 + i * 0.333))
				for side in [-1, 1]:
					var n := Vector2i(x + side, y)
					if grid.inside(n) and grid.get_terrain(n) == Grid.WATER:
						factory.box(self, Vector3(0.12, 0.35, 1.0), factory.DARK_WOOD,
							Vector3(x + 0.5 + side * 0.5, 0.1, y + 0.5))


func _build_chunk(chunk: Vector2i) -> void:
	var heights = factory.heights
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in range(chunk.y * CHUNK, mini(grid.height, (chunk.y + 1) * CHUNK)):
		for x in range(chunk.x * CHUNK, mini(grid.width, (chunk.x + 1) * CHUNK)):
			var corners := [Vector2i(x, y), Vector2i(x + 1, y), Vector2i(x + 1, y + 1), Vector2i(x, y + 1)]
			for i in [0, 1, 2, 0, 2, 3]:
				var c: Vector2i = corners[i]
				st.set_color(_ground_colors[c.y * (grid.width + 1) + c.x])
				# Smooth shading from the neighbouring corners.
				st.set_normal(Vector3(heights.corner(c.x - 1, c.y) - heights.corner(c.x + 1, c.y), 2.0,
					heights.corner(c.x, c.y - 1) - heights.corner(c.x, c.y + 1)).normalized())
				st.add_vertex(Vector3(c.x, heights.corner(c.x, c.y), c.y))
	_chunks[chunk].mesh = st.commit()


## Levels the ground under a building and redraws the affected pieces.
func flatten(tile: Vector2i, size: int) -> void:
	factory.heights.flatten(tile, size)
	var done := {}
	for y in range(-2, size + 3):
		for x in range(-2, size + 3):
			var t := (tile + Vector2i(x, y)).clamp(Vector2i.ZERO, Vector2i(grid.width - 1, grid.height - 1))
			var chunk := t / CHUNK
			if not done.has(chunk):
				done[chunk] = true
				_build_chunk(chunk)
	# Trees and rocks right beside the site settle onto the new ground.
	for y in range(-2, size + 2):
		for x in range(-2, size + 2):
			var t := tile + Vector2i(x, y)
			if _tree_index.has(t):
				var entry: Array = _tree_index[t]
				for mm: MultiMesh in _tree_parts[entry[0]]:
					var xf := mm.get_instance_transform(entry[1])
					xf.origin.y = factory.heights.stand(Vector2(t) + Vector2(0.5, 0.5)) - 0.06
					mm.set_instance_transform(entry[1], xf)


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(grid.width, grid.height)
	var m := ShaderMaterial.new()
	m.shader = WATER_SHADER
	m.set_shader_parameter("fog_tex", factory.fog_texture)
	m.set_shader_parameter("map_size", factory.map_size)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = m
	mi.position = Vector3(grid.width * 0.5, factory.heights.WATER_LEVEL, grid.height * 0.5)
	add_child(mi)


func _multimesh(mesh: Mesh, color: Color, transforms: Array, shadows: bool = true) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = factory.material(color)
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return mm


func _xform(pos: Vector3, scale_v: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled(scale_v), pos)


## Mesh, material and base transform of a scenery model, for instancing.
func _source(part: Dictionary) -> Dictionary:
	var node: Node3D = factory.load_part(part, 0)
	if node == null:
		return {}
	var found := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		found.push_front(node)
	var out := {}
	if not found.is_empty():
		var mi: MeshInstance3D = found[0]
		var xf := mi.transform
		var parent := mi.get_parent()
		while mi != node and parent != null:
			xf = (parent as Node3D).transform * xf
			if parent == node:
				break
			parent = parent.get_parent()
		out = {"mesh": mi.mesh, "material": mi.get_active_material(0), "xform": xf}
	node.free()
	return out


## Places a list of models over the given transforms. False if unavailable.
func _scatter_models(parts: Array, lists: Array, index: Dictionary, sway: float = 0.0) -> bool:
	var sources: Array = parts.map(_source)
	if sources.is_empty() or sources.any(func(s): return s.is_empty()):
		return false
	for i in sources.size():
		var xforms: Array = lists[i].map(func(t): return t * sources[i].xform)
		var mm := _multimesh(sources[i].mesh, Color.WHITE, xforms)
		var node: MultiMeshInstance3D = get_child(get_child_count() - 1)
		var surface: Material = sources[i].material
		node.material_override = factory.swaying(surface, sway) if surface is ShaderMaterial else surface
		if not index.is_empty():
			_tree_parts.append([mm])
	return true


func _build_model_trees() -> bool:
	var parts: Array = _scenery.get("trees", [])
	if parts.is_empty():
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lists: Array = parts.map(func(_p): return [])
	var index := {}
	for y in grid.height:
		for x in grid.width:
			var t := Vector2i(x, y)
			if grid.get_terrain(t) != Grid.TREE:
				continue
			var g := rng.randi() % parts.size()
			var at := Vector2(x + 0.5 + rng.randf_range(-0.22, 0.22), y + 0.5 + rng.randf_range(-0.22, 0.22))
			var p: Vector3 = factory.heights.on_ground(at, -0.06)
			index[t] = [g, lists[g].size()]
			# Uneven heights, girths and a slight lean.
			var girth := rng.randf_range(0.75, 1.15)
			var lean := Basis.from_euler(Vector3(rng.randf_range(-0.07, 0.07), rng.randf() * TAU, rng.randf_range(-0.07, 0.07)))
			lists[g].append(Transform3D(lean.scaled(Vector3(girth, girth * rng.randf_range(0.8, 1.4), girth)), p))
	if not _scatter_models(parts, lists, index, 0.03):
		return false
	_tree_index = index
	return true


func _build_trees() -> void:
	if _build_model_trees():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# Two shades of pine for variety.
	var groups := [[[], [], []], [[], [], []]]
	for y in grid.height:
		for x in grid.width:
			var t := Vector2i(x, y)
			if grid.get_terrain(t) != Grid.TREE:
				continue
			var g := rng.randi() % 2
			var p: Vector3 = factory.heights.on_ground(Vector2(x + 0.5 + rng.randf_range(-0.18, 0.18), y + 0.5 + rng.randf_range(-0.18, 0.18)), -0.05)
			var s := rng.randf_range(0.8, 1.2)
			var yaw := rng.randf() * TAU
			_tree_index[t] = [g, groups[g][0].size()]
			groups[g][0].append(_xform(p + Vector3(0, 0.22 * s, 0), Vector3.ONE * s, yaw))
			groups[g][1].append(_xform(p + Vector3(0, 0.72 * s, 0), Vector3.ONE * s, yaw))
			groups[g][2].append(_xform(p + Vector3(0, 1.15 * s, 0), Vector3.ONE * s, yaw + 0.5))
	var shades := [Color(0.13, 0.36, 0.17), Color(0.22, 0.44, 0.15)]
	for g in 2:
		_tree_parts.append([
			_multimesh(factory.cylinder_mesh(0.08, 0.12, 0.45, 6), factory.DARK_WOOD, groups[g][0]),
			_multimesh(factory.cylinder_mesh(0.1, 0.55, 0.8, 7), shades[g], groups[g][1]),
			_multimesh(factory.cylinder_mesh(0.0, 0.4, 0.7, 7), shades[g].lightened(0.1), groups[g][2])])


func _build_scatter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var rocks: Array = []
	for y in grid.height:
		for x in grid.width:
			if grid.get_terrain(Vector2i(x, y)) != Grid.ROCK:
				continue
			for i in 2:
				var s := rng.randf_range(0.7, 1.35) * (1.0 if i == 0 else 0.55)
				var at := Vector2(x + rng.randf_range(0.25, 0.75), y + rng.randf_range(0.25, 0.75))
				rocks.append(_xform(factory.heights.on_ground(at, -0.05),
					Vector3(s, s * rng.randf_range(0.7, 1.4), s), rng.randf() * TAU))
	var parts: Array = _scenery.get("rocks", [])
	if not parts.is_empty():
		var lists: Array = parts.map(func(_p): return [])
		for i in rocks.size():
			lists[i % parts.size()].append(rocks[i])
		if _scatter_models(parts, lists, {}):
			return
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.5
	rock_mesh.height = 0.85
	rock_mesh.radial_segments = 6
	rock_mesh.rings = 3
	_multimesh(rock_mesh, Color(0.42, 0.41, 0.4), rocks)


func remove_tree(t: Vector2i) -> void:
	if not _tree_index.has(t):
		return
	var entry: Array = _tree_index[t]
	for mm: MultiMesh in _tree_parts[entry[0]]:
		mm.set_instance_transform(entry[1], Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	_tree_index.erase(t)
	var at: Vector3 = factory.heights.on_ground(Vector2(t) + Vector2(0.5, 0.5))
	if _scenery.has("stump"):
		var stump: Node3D = factory.load_part(_scenery.stump, 0)
		if stump:
			stump.position += at
			_stumps.add_child(stump)
			return
	factory.cyl(_stumps, 0.14, 0.17, 0.16, factory.WOOD, at + Vector3(0, 0.08, 0))
