extends Node3D
## Harmless animals that make the map feel lived in. They are scenery: they
## cannot be selected, block nothing, and run from anyone who comes close.

const Grid := preload("res://scripts/sim/grid.gd")
const MeshKit := preload("res://scripts/view/mesh_kit.gd")

var world
var factory
var atmosphere
var animals: Array = []
var flocks: Array = []
var butterflies: Array = []
var _flies: MultiMeshInstance3D
var _fly_homes: Array = []
var _meshes: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _threat_timer := 0.0
var _clock := 0.0


func setup(w, f, atmo, settings: Dictionary, flowers: Array) -> void:
	world = w
	factory = f
	atmosphere = atmo
	_rng.seed = 5 + w.grid.width
	var scale_n := clampf(float(w.grid.width * w.grid.height) / float(settings.get("per_tiles", 4096)), 1.0, 2.6)
	var grass: Array = []
	var water: Array = []
	var near_trees: Array = []
	for y in range(1, w.grid.height - 1):
		for x in range(1, w.grid.width - 1):
			var t := Vector2i(x, y)
			var k: int = w.grid.get_terrain(t)
			if k == Grid.WATER and _all_water(t):
				water.append(t)
			elif k == Grid.GRASS and w.grid.walkable(t):
				grass.append(t)
				if w.grid.get_terrain(t + Vector2i.LEFT) == Grid.TREE or w.grid.get_terrain(t + Vector2i.UP) == Grid.TREE:
					near_trees.append(t)
	_build_meshes()
	for kind in ["deer", "rabbit", "duck"]:
		var homes: Array = water if kind == "duck" else (near_trees if kind == "deer" and not near_trees.is_empty() else grass)
		if homes.is_empty():
			continue
		var total := int(float(settings.get(kind, 0)) * scale_n)
		var herd := 3 if kind != "rabbit" else 2
		var home := Vector2.ZERO
		for i in total:
			if i % herd == 0:
				home = Vector2(homes[_rng.randi() % homes.size()]) + Vector2(0.5, 0.5)
			var p := home + Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5))
			if not _open(kind, p):
				p = home
			_spawn(kind, p)
	for i in int(float(settings.get("bird_flocks", 0)) * scale_n):
		_spawn_flock()
	for i in mini(int(float(settings.get("butterflies", 0)) * scale_n), flowers.size()):
		_spawn_butterfly(Vector2(flowers[_rng.randi() % flowers.size()]) + Vector2(0.5, 0.5))
	_build_fireflies(int(float(settings.get("fireflies", 0)) * scale_n), near_trees + flowers)
	update(0.0)


func _all_water(t: Vector2i) -> bool:
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if world.grid.get_terrain(t + d) != Grid.WATER:
			return false
	return true


func _open(kind: String, p: Vector2) -> bool:
	var t := Vector2i(p.floor())
	if not world.grid.inside(t):
		return false
	if kind == "duck":
		return world.grid.get_terrain(t) == Grid.WATER
	return world.grid.walkable(t)


func _build_meshes() -> void:
	var fur := Color(0.62, 0.4, 0.2)
	var pale := Color(0.9, 0.82, 0.66)
	var dark := Color(0.22, 0.14, 0.09)
	var body := MeshKit.new()
	body.ball(0.17, fur, Vector3(0, 0.42, 0), Vector3(0.85, 0.85, 1.5), 8)
	body.ball(0.08, pale, Vector3(0, 0.44, -0.25), Vector3.ONE, 5)
	_meshes["deer"] = body.commit()
	var head := MeshKit.new()
	head.cone(0.045, 0.075, 0.26, fur, Vector3(0, 0.1, 0.05), Vector3(30, 0, 0))
	head.ball(0.085, fur, Vector3(0, 0.23, 0.14), Vector3(0.9, 0.9, 1.35), 6)
	head.ball(0.025, dark, Vector3(0, 0.22, 0.26), Vector3.ONE, 4)
	for side in [-1.0, 1.0]:
		head.cone(0.0, 0.025, 0.1, fur, Vector3(side * 0.07, 0.31, 0.1), Vector3(0, 0, -side * 40))
		head.cone(0.008, 0.016, 0.2, pale, Vector3(side * 0.05, 0.38, 0.09), Vector3(-10, 0, -side * 22))
		head.cone(0.006, 0.01, 0.1, pale, Vector3(side * 0.1, 0.42, 0.11), Vector3(35, 0, -side * 45))
	_meshes["deer_head"] = head.commit()
	var leg := MeshKit.new()
	leg.cone(0.028, 0.02, 0.32, dark.lightened(0.2), Vector3(0, -0.16, 0))
	_meshes["deer_leg"] = leg.commit()
	var coat := Color(0.66, 0.58, 0.48)
	var bunny := MeshKit.new()
	bunny.ball(0.1, coat, Vector3(0, 0.1, -0.02), Vector3(0.9, 0.9, 1.25), 7)
	bunny.ball(0.065, coat, Vector3(0, 0.17, 0.1), Vector3.ONE, 6)
	bunny.ball(0.04, Color(0.96, 0.96, 0.94), Vector3(0, 0.12, -0.15), Vector3.ONE, 5)
	for side in [-1.0, 1.0]:
		bunny.ball(0.025, coat, Vector3(side * 0.03, 0.27, 0.07), Vector3(0.7, 2.8, 0.5), 5)
	_meshes["rabbit"] = bunny.commit()
	var duck := MeshKit.new()
	duck.ball(0.11, Color(0.93, 0.9, 0.82), Vector3(0, 0.05, 0), Vector3(0.95, 0.75, 1.4), 7)
	duck.ball(0.065, Color(0.15, 0.45, 0.28), Vector3(0, 0.16, 0.12), Vector3.ONE, 6)
	duck.cone(0.0, 0.028, 0.08, Color(0.95, 0.62, 0.1), Vector3(0, 0.15, 0.2), Vector3(90, 0, 0))
	duck.cone(0.0, 0.05, 0.1, Color(0.7, 0.66, 0.6), Vector3(0, 0.1, -0.16), Vector3(-60, 0, 0))
	_meshes["duck"] = duck.commit()
	var bird := MeshKit.new()
	bird.ball(0.07, Color(0.2, 0.2, 0.24), Vector3.ZERO, Vector3(0.8, 0.7, 1.8), 6)
	bird.cone(0.0, 0.025, 0.07, Color(0.9, 0.65, 0.2), Vector3(0, 0, 0.15), Vector3(90, 0, 0))
	_meshes["bird"] = bird.commit()
	var wing := MeshKit.new()
	wing.blade(Vector3(0, 0, 0), Vector3(0.36, 0, -0.07), 0.17, Color(0.24, 0.24, 0.3), Color(0.55, 0.55, 0.6))
	_meshes["wing"] = wing.commit()
	for i in 3:
		var flap := MeshKit.new()
		var c: Color = [Color(1.0, 0.75, 0.15), Color(0.95, 0.95, 1.0), Color(0.35, 0.65, 1.0)][i]
		flap.blade(Vector3(0, 0, 0), Vector3(0.1, 0, 0.01), 0.11, c.darkened(0.25), c)
		_meshes["petal%d" % i] = flap.commit()


func _part(parent: Node3D, mesh: String, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[mesh]
	mi.material_override = factory.material(Color.WHITE)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _spawn(kind: String, p: Vector2) -> void:
	var node := Node3D.new()
	add_child(node)
	node.scale = Vector3.ONE * _rng.randf_range(0.85, 1.15)
	var a := {"kind": kind, "node": node, "pos": p, "home": p, "goal": p, "wait": _rng.randf() * 4.0,
		"fleeing": false, "yaw": _rng.randf() * TAU, "phase": _rng.randf() * TAU, "legs": [], "head": null}
	_part(node, kind)
	if kind == "deer":
		var head := Node3D.new()
		head.position = Vector3(0, 0.46, 0.2)
		node.add_child(head)
		_part(head, "deer_head")
		a.head = head
		for z in [0.16, -0.17]:
			for x in [-0.09, 0.09]:
				a.legs.append(_part(node, "deer_leg", Vector3(x, 0.33, z)))
	animals.append(a)


func _random_sky_point() -> Vector2:
	return Vector2(_rng.randf() * world.grid.width, _rng.randf() * world.grid.height)


func _spawn_flock() -> void:
	var flock := {"pos": _random_sky_point(), "goal": _random_sky_point(), "height": _rng.randf_range(6.0, 9.0), "birds": []}
	for i in _rng.randi_range(4, 7):
		var node := Node3D.new()
		node.scale = Vector3.ONE * 0.55
		add_child(node)
		_part(node, "bird")
		var wings: Array = []
		for side in [1.0, -1.0]:
			var w := Node3D.new()
			w.scale.x = side
			node.add_child(w)
			wings.append(_part(w, "wing"))
		# A loose V behind the leader.
		var rank := (i + 1) / 2
		var offset := Vector3((1 if i % 2 else -1) * rank * 0.6, _rng.randf_range(-0.25, 0.25), -rank * 0.55)
		flock.birds.append({"node": node, "wings": wings, "offset": offset, "phase": _rng.randf() * TAU})
	flocks.append(flock)


func _spawn_butterfly(p: Vector2) -> void:
	var node := Node3D.new()
	add_child(node)
	var colour := _rng.randi() % 3
	var wings: Array = []
	for side in [1.0, -1.0]:
		var w := Node3D.new()
		w.scale.x = side
		node.add_child(w)
		var mi := _part(w, "petal%d" % colour)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wings.append(mi)
	butterflies.append({"node": node, "home": p, "wings": wings, "phase": _rng.randf() * 100.0})


func _build_fireflies(count: int, spots: Array) -> void:
	if spots.is_empty() or count <= 0:
		return
	var dot := SphereMesh.new()
	dot.radius = 0.035
	dot.height = 0.07
	dot.radial_segments = 5
	dot.rings = 2
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(0.85, 1.0, 0.4)
	dot.material = glow
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = dot
	mm.instance_count = count
	for i in count:
		var t: Vector2i = spots[_rng.randi() % spots.size()]
		_fly_homes.append([Vector2(t) + Vector2(_rng.randf(), _rng.randf()), _rng.randf() * 100.0, t])
	_flies = MultiMeshInstance3D.new()
	_flies.multimesh = mm
	_flies.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flies)


## Only animals in currently visible tiles are drawn, so they never reveal
## anything through the fog of war.
func _seen(p: Vector2) -> bool:
	var t := Vector2i(p.floor())
	return world.grid.inside(t) and world.fog[world.grid.index(t)] == 2


func update(delta: float) -> void:
	_clock += delta
	_threat_timer -= delta
	if _threat_timer <= 0.0:
		_threat_timer = 0.35
		_check_threats()
	var heights = factory.heights
	var night: float = atmosphere.night
	var foul: bool = atmosphere.now.rain > 0.4 or atmosphere.now.snow > 0.4
	for a in animals:
		_step_animal(a, delta)
		var node: Node3D = a.node
		node.visible = _seen(a.pos)
		if not node.visible:
			continue
		var moving: bool = a.pos.distance_squared_to(a.goal) > 0.01
		var lift := 0.0
		var y: float = heights.stand(a.pos)
		if a.kind == "duck":
			y = heights.WATER_LEVEL + sin(_clock * 2.2 + a.phase) * 0.015
		elif a.kind == "rabbit" and moving:
			lift = absf(sin(_clock * 11.0 + a.phase)) * 0.14
		node.position = Vector3(a.pos.x, y + lift, a.pos.y)
		node.rotation.y = a.yaw
		if a.kind == "deer":
			var swing: float = sin(_clock * (13.0 if a.fleeing else 7.0) + a.phase) * 0.55 if moving else 0.0
			for i in 4:
				a.legs[i].rotation.x = swing if (i == 0 or i == 3) else -swing
			# Lower the head to graze now and then.
			var graze: bool = not moving and sin(_clock * 0.55 + a.phase) > 0.1
			a.head.rotation.x = lerpf(a.head.rotation.x, 1.9 if graze else 0.0, minf(1.0, delta * 3.0))
	for f in flocks:
		var to: Vector2 = f.goal - f.pos
		if to.length() < 3.0:
			f.goal = _random_sky_point()
		var dir := to.normalized()
		f.pos += dir * delta * 3.2
		var ahead: float = atan2(dir.x, dir.y)
		var turn := Basis(Vector3.UP, ahead)
		for b in f.birds:
			var node: Node3D = b.node
			# Birds roost at night and in bad weather.
			node.visible = night < 0.6 and not foul and _seen(f.pos)
			if not node.visible:
				continue
			var p: Vector3 = Vector3(f.pos.x, f.height + sin(_clock * 0.9 + b.phase) * 0.25, f.pos.y) + turn * b.offset
			node.position = p
			node.rotation.y = lerp_angle(node.rotation.y, ahead, minf(1.0, delta * 3.0))
			var flap := sin(_clock * 9.0 + b.phase) * 0.7
			b.wings[0].rotation.z = flap
			b.wings[1].rotation.z = flap
	for b in butterflies:
		var node: Node3D = b.node
		node.visible = night < 0.4 and not foul and atmosphere.snow_cover < 0.1 and _seen(b.home)
		if not node.visible:
			continue
		var t: float = _clock * 0.6 + b.phase
		var p: Vector2 = b.home + Vector2(sin(t) + sin(t * 2.3) * 0.4, cos(t * 0.8) + sin(t * 1.7) * 0.4)
		node.position = Vector3(p.x, heights.stand(p) + 0.45 + sin(t * 3.1) * 0.15, p.y)
		node.rotation.y = t * 1.3
		var flap := sin(_clock * 22.0 + b.phase) * 1.0
		b.wings[0].rotation.z = flap
		b.wings[1].rotation.z = flap
	if _flies:
		_flies.visible = night > 0.5 and not foul and atmosphere.snow_cover < 0.1
		if _flies.visible:
			for i in _fly_homes.size():
				var home: Array = _fly_homes[i]
				var t: float = _clock * 0.5 + home[1]
				var p: Vector2 = home[0] + Vector2(sin(t * 1.3), cos(t)) * 0.7
				var blink := clampf(sin(_clock * 2.4 + home[1] * 7.0) * 1.5, 0.0, 1.0) * float(_seen(home[0]))
				_flies.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * blink),
					Vector3(p.x, heights.stand(p) + 0.5 + sin(t * 2.0) * 0.25, p.y)))


func _step_animal(a: Dictionary, delta: float) -> void:
	var to: Vector2 = a.goal - a.pos
	if to.length() > 0.1:
		var speed: float = {"deer": 0.7, "rabbit": 0.9, "duck": 0.35}[a.kind]
		if a.fleeing:
			speed *= 4.5 if a.kind != "duck" else 3.0
		var next: Vector2 = a.pos + to.normalized() * minf(speed * delta, to.length())
		if _open(a.kind, next):
			a.pos = next
			a.yaw = lerp_angle(a.yaw, atan2(to.x, to.y), minf(1.0, delta * 8.0))
		else:
			a.goal = a.pos
	else:
		a.fleeing = false
		a.wait -= delta
		if a.wait <= 0.0:
			a.wait = _rng.randf_range(2.0, 8.0)
			var around: Vector2 = a.home if a.pos.distance_to(a.home) > 4.0 else a.pos
			var p: Vector2 = around + Vector2(_rng.randf_range(-2.5, 2.5), _rng.randf_range(-2.5, 2.5))
			if _open(a.kind, p):
				a.goal = p


## Animals near a unit or building move away from it.
func _check_threats() -> void:
	var threats: Array = world.entities.values().filter(func(e): return e.is_building or not e.hidden)
	for a in animals:
		# A building put on top of an animal sends it somewhere else.
		var stuck: bool = not _open(a.kind, a.pos)
		for e in threats:
			var reach: float = (e.size * 0.5 + 1.5) if e.is_building else 3.5
			var away: Vector2 = a.pos - e.pos
			if away.length_squared() > reach * reach and not (stuck and e.is_building):
				continue
			if a.fleeing and not stuck:
				break
			var base := away.angle()
			for turn in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4]:
				var p: Vector2 = a.pos + Vector2.from_angle(base + turn) * (4.0 if a.kind != "duck" else 2.0)
				if _open(a.kind, p):
					if stuck:
						a.pos = p
						a.home = p
					a.goal = p
					a.fleeing = true
					break
			break
		if stuck and not _open(a.kind, a.pos):
			var t: Vector2i = world.grid.nearest_walkable(Vector2i(a.pos.floor()))
			if t.x >= 0 and a.kind != "duck":
				a.pos = Vector2(t) + Vector2(0.5, 0.5)
				a.goal = a.pos
				a.home = a.pos
