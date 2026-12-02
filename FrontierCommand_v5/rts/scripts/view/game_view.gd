extends Node3D
## Draws the world: terrain, entity models, selection markers and effects.

const World := preload("res://scripts/sim/world.gd")
const ModelFactory := preload("res://scripts/view/model_factory.gd")
const TerrainView := preload("res://scripts/view/terrain_view.gd")
const EntityView := preload("res://scripts/view/entity_view.gd")
const HeightMap := preload("res://scripts/view/heightmap.gd")
const Foliage := preload("res://scripts/view/foliage.gd")
const Atmosphere := preload("res://scripts/view/atmosphere.gd")
const Wildlife := preload("res://scripts/view/wildlife.gd")
const Defs := preload("res://scripts/core/defs.gd")

var world: World
var factory := ModelFactory.new()
var terrain: TerrainView
var heights := HeightMap.new()
var foliage: Foliage
var atmosphere: Atmosphere
var wildlife: Wildlife
## Buildings whose ground has been levelled.
var _sited: Dictionary = {}
var views: Dictionary = {}
var fog_image: Image
var _fog_bytes := PackedByteArray()
var _fog_display := PackedFloat32Array()
var _rings: Array = []
var _ring_meshes: Dictionary = {}
var _rally: Node3D
var _ghost: Node3D
var _ghost_type := ""
var _ghost_pad: MeshInstance3D
var _fog_timer := 0.0
var _aim_area: MeshInstance3D
var _aim_range: MeshInstance3D


func setup(w: World, rig, options: Dictionary = {}) -> void:
	world = w
	var size := Vector2i(w.grid.width, w.grid.height)
	_fog_bytes.resize(size.x * size.y)
	_fog_display.resize(size.x * size.y)
	fog_image = Image.create(size.x, size.y, false, Image.FORMAT_L8)
	factory.fog_texture = ImageTexture.create_from_image(fog_image)
	factory.map_size = Vector2(size)
	_update_fog(1.0)
	var settings: Dictionary = Defs.environment
	# Level ground under the starting bases and every gold mine.
	var flats: Array = []
	for s in w.starts:
		flats.append([Vector2(s) + Vector2(2, 2), 6.0])
	for e in w.entities.values():
		if e.is_building and e.team == 0:
			flats.append([e.pos, e.size * 0.5 + 1.5])
	heights.build(w.grid, w.grid.width * 31 + w.grid.height, flats, settings.terrain)
	factory.heights = heights
	rig.heights = heights
	atmosphere = Atmosphere.new()
	add_child(atmosphere)
	atmosphere.setup(settings, factory, rig, options)
	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(w.grid, factory)
	foliage = Foliage.new()
	add_child(foliage)
	foliage.setup(w.grid, factory, settings.foliage)
	for e in w.entities.values():
		_on_added(e)
	wildlife = Wildlife.new()
	add_child(wildlife)
	wildlife.setup(w, factory, atmosphere, settings.wildlife, foliage.flower_spots)
	w.entity_added.connect(_on_added)
	w.entity_removed.connect(_on_removed)
	w.shot.connect(_on_shot)
	w.ability_used.connect(_on_ability)
	w.tree_removed.connect(terrain.remove_tree)
	_rally = Node3D.new()
	add_child(_rally)
	factory.flag(_rally, Color(0.3, 1.0, 0.4), Vector3.ZERO)
	_rally.visible = false


func _on_added(e) -> void:
	if e.is_building and world.is_visible_to_viewer(e):
		_site(e)
	var v := EntityView.new()
	add_child(v)
	v.setup(e, factory)
	views[e.id] = v
	v.visible = world.is_visible_to_viewer(e)


## Levels the ground and clears plants where a building stands. Done when the
## building is first seen, so hills never give away hidden construction.
func _site(e) -> void:
	if _sited.has(e.id):
		return
	_sited[e.id] = true
	terrain.flatten(e.tile, e.size)
	foliage.clear_area(e.tile, e.size)


func _on_removed(e) -> void:
	var v = views.get(e.id)
	if v == null:
		return
	views.erase(e.id)
	if not v.visible or (e.is_building and e.type_id == "gold_mine"):
		v.queue_free()
		return
	var tween: Tween = v.create_tween()
	if e.is_building:
		_puff(heights.on_ground(e.pos, 0.5), Color(0.6, 0.55, 0.45), e.size * 0.55)
		tween.tween_property(v, "scale", Vector3(1.05, 0.05, 1.05), 0.9)
		_rubble(e)
	elif v.play_death():
		tween.tween_interval(2.0)
		tween.tween_property(v, "position:y", v.position.y - 0.6, 0.8)
	else:
		tween.tween_property(v, "rotation:x", -PI / 2, 0.35)
		tween.tween_interval(0.8)
		tween.tween_property(v, "position:y", v.position.y - 0.6, 0.8)
	tween.tween_callback(v.queue_free)


## Leftover debris that fades into the ground.
func _rubble(e) -> void:
	var node := factory.load_part({"path": "res://assets/kaykit/buildings/building_destroyed.gltf",
		"scale": e.size * 0.55}, 0)
	if node == null:
		return
	add_child(node)
	node.position = heights.on_ground(e.pos)
	var tween := node.create_tween()
	tween.tween_interval(8.0)
	tween.tween_property(node, "position:y", node.position.y - 2.0, 3.0)
	tween.tween_callback(node.queue_free)


func _on_shot(src, dst, duration: float, kind: String) -> void:
	if not (world.is_visible_to_viewer(src) or world.is_visible_to_viewer(dst)):
		return
	var arrow := Node3D.new()
	add_child(arrow)
	if kind == "bolt":
		_glow_ball(arrow, 0.16, Color(0.55, 0.45, 1.0))
	else:
		factory.box(arrow, Vector3(0.035, 0.035, 0.5), Color(0.92, 0.85, 0.6), Vector3.ZERO)
		factory.box(arrow, Vector3(0.09, 0.02, 0.1), Color.WHITE, Vector3(0, 0, -0.22))
	var h: float = float(src.def.height) * 0.85 if src.is_building else 0.65
	var from := heights.on_ground(src.pos, h)
	var to := heights.on_ground(dst.pos, 0.9 if dst.is_building else 0.5)
	var fly := func(t: float) -> void:
		var p := from.lerp(to, t) + Vector3.UP * sin(t * PI) * from.distance_to(to) * 0.1
		var ahead := from.lerp(to, t + 0.05) + Vector3.UP * sin((t + 0.05) * PI) * from.distance_to(to) * 0.1
		arrow.position = p
		if p.distance_squared_to(ahead) > 0.0001:
			arrow.look_at(ahead, Vector3.UP, true)
	fly.call(0.0)
	var tween := arrow.create_tween()
	tween.tween_method(fly, 0.0, 1.0, maxf(0.05, duration))
	tween.tween_callback(arrow.queue_free)


func _puff(pos: Vector3, color: Color, size: float) -> void:
	for i in 7:
		var holder := Node3D.new()
		add_child(holder)
		holder.position = pos
		factory.ball(holder, 0.35, color, Vector3.ZERO, 1.0, 6)
		holder.scale = Vector3.ONE * size * 0.4
		var dir := Vector3(cos(i * 0.9), 0.5 + (i % 3) * 0.3, sin(i * 0.9)) * size
		var tween := holder.create_tween().set_parallel()
		tween.tween_property(holder, "position", pos + dir, 0.9)
		tween.tween_property(holder, "scale", Vector3.ONE * 0.05, 0.9).set_ease(Tween.EASE_IN)
		tween.chain().tween_callback(holder.queue_free)


func _unshaded(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _ring_mesh(radius: float, color: Color) -> Mesh:
	var key := "%.2f %s" % [radius, color.to_html()]
	if not _ring_meshes.has(key):
		var m := TorusMesh.new()
		m.inner_radius = radius - 0.05
		m.outer_radius = radius + 0.02
		m.rings = 32
		m.ring_segments = 4
		m.material = _unshaded(color)
		_ring_meshes[key] = m
	return _ring_meshes[key]


func _glow_ball(parent: Node3D, radius: float, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.material = _unshaded(color)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## A filled circle (inner 0) or band that follows the shape of the ground.
func _draped_mesh(mesh: ImmediateMesh, centre: Vector2, inner: float, outer: float, material: Material) -> void:
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, material)
	var segments := clampi(int(outer * 14.0), 24, 72)
	var bands := maxi(1, ceili((outer - inner) / 0.6))
	for b in bands:
		var r0 := lerpf(inner, outer, float(b) / bands)
		var r1 := lerpf(inner, outer, float(b + 1) / bands)
		for i in segments:
			var d0 := Vector2.from_angle(TAU * i / segments)
			var d1 := Vector2.from_angle(TAU * (i + 1) / segments)
			for p: Vector2 in [d0 * r0, d0 * r1, d1 * r1, d0 * r0, d1 * r1, d1 * r0]:
				mesh.surface_add_vertex(heights.on_ground(centre + p, 0.09))
	mesh.surface_end()


func _flat_node() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = ImmediateMesh.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Both sides are drawn so the triangle winding does not matter.
func _flat_material(color: Color) -> StandardMaterial3D:
	var m := _unshaded(color)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Filled circle on the ground.
func _disc(centre: Vector2, radius: float, color: Color) -> MeshInstance3D:
	var mi := _flat_node()
	_draped_mesh(mi.mesh, centre, 0.0, radius, _flat_material(color))
	return mi


## A ring that grows from the centre out to `radius`.
func _shockwave(pos: Vector2, radius: float, color: Color) -> void:
	var mi := _flat_node()
	var material := _flat_material(color)
	var grow := func(r: float) -> void:
		_draped_mesh(mi.mesh, pos, maxf(0.0, r - 0.14), r, material)
	grow.call(radius * 0.15)
	var tween := mi.create_tween()
	tween.tween_method(grow, radius * 0.15, radius, 0.45).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.15)
	tween.tween_callback(mi.queue_free)


func _on_ability(unit, ab: Dictionary, pos: Vector2) -> void:
	var tile := Vector2i(pos.floor()).clamp(Vector2i.ZERO, Vector2i(world.grid.width - 1, world.grid.height - 1))
	if unit.team != world.fog_team and world.fog[world.grid.index(tile)] != 2:
		return
	match ab.type:
		"heal":
			_shockwave(pos, ab.radius, Color(0.45, 1.0, 0.5))
			for u in world.units_of(unit.team):
				if u.pos.distance_to(pos) <= ab.radius:
					marker(u.pos, Color(1.0, 0.95, 0.5), 0.5)
		"nova":
			_shockwave(pos, ab.radius, Color(1.0, 0.6, 0.15))
			_puff(heights.on_ground(pos, 0.4), Color(1.0, 0.75, 0.35), 1.2)
		"blast":
			var fire: bool = ab.icon == "fireball"
			# The warning circle gives the other side a chance to move.
			var warning := _disc(pos, ab.radius, Color(1.0, 0.3, 0.1, 0.28))
			var fade := warning.create_tween()
			fade.tween_interval(float(ab.delay))
			fade.tween_callback(warning.queue_free)
			var count := 1 if fire else 28
			var rng := RandomNumberGenerator.new()
			for i in count:
				var spot := Vector2.ZERO if fire else Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(ab.radius)
				var end := heights.on_ground(pos + spot, 0.2)
				var thing := Node3D.new()
				add_child(thing)
				if fire:
					_glow_ball(thing, 0.55, Color(1.0, 0.45, 0.1))
				else:
					factory.box(thing, Vector3(0.05, 0.7, 0.05), Color(0.95, 0.9, 0.65), Vector3.ZERO)
				var wait := 0.0 if fire else rng.randf() * float(ab.delay) * 0.5
				thing.position = end + Vector3(-3.0 if fire else -1.0, 9.0, 0)
				thing.visible = fire
				var fall := thing.create_tween()
				fall.tween_interval(wait)
				fall.tween_callback(thing.show)
				fall.tween_property(thing, "position", end, float(ab.delay) - wait).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
				if fire:
					fall.tween_callback(func():
						_puff(end, Color(1.0, 0.5, 0.15), 2.2)
						_shockwave(pos, ab.radius, Color(1.0, 0.45, 0.1)))
				fall.tween_callback(thing.queue_free)


## Preview circles while aiming an ability. A zero radius hides them.
func set_aim(point: Vector2, radius: float, origin: Vector2 = Vector2.ZERO, reach: float = 0.0) -> void:
	if radius <= 0.0:
		if _aim_area:
			_aim_area.visible = false
			_aim_range.visible = false
		return
	if _aim_area == null:
		_aim_area = _flat_node()
		_aim_range = _flat_node()
	_aim_area.visible = true
	_aim_range.visible = true
	_draped_mesh(_aim_area.mesh, point, 0.0, radius, _flat_material(Color(1.0, 0.55, 0.15, 0.3)))
	_draped_mesh(_aim_range.mesh, origin, reach - 0.09, reach, _flat_material(Color(1.0, 0.85, 0.3)))


## Short-lived ring that confirms where an order went.
func marker(pos: Vector2, color: Color, radius: float = 0.5) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _ring_mesh(radius, color)
	mi.position = heights.on_ground(pos, 0.08)
	mi.basis = Basis(Quaternion(Vector3.UP, heights.normal(pos.x, pos.y)))
	mi.scale = Vector3.ONE * 1.5
	add_child(mi)
	var tween := mi.create_tween()
	tween.tween_property(mi, "scale", Vector3.ONE * 0.4, 0.45).from(Vector3.ONE * 1.5)
	tween.tween_callback(mi.queue_free)


func set_ghost(type_id: String, tile: Vector2i, ok: bool) -> void:
	if type_id != _ghost_type:
		if _ghost:
			_ghost.queue_free()
			_ghost = null
		_ghost_type = type_id
		if type_id != "":
			var def: Dictionary = world.Defs.buildings[type_id]
			_ghost = Node3D.new()
			add_child(_ghost)
			var model: Node3D = factory.create(def, world.fog_team)
			_ghost.add_child(model)
			for mi in model.find_children("*", "MeshInstance3D", true, false):
				mi.transparency = 0.45
			var pad := BoxMesh.new()
			pad.size = Vector3(int(def.size), 0.05, int(def.size))
			_ghost_pad = MeshInstance3D.new()
			_ghost_pad.mesh = pad
			_ghost_pad.position.y = 0.06
			_ghost.add_child(_ghost_pad)
	if _ghost:
		var size := int(world.Defs.buildings[type_id].size)
		_ghost.position = heights.on_ground(Vector2(tile) + Vector2.ONE * size * 0.5, 0.05)
		_ghost_pad.material_override = _unshaded(Color(0.2, 1.0, 0.3, 0.4) if ok else Color(1.0, 0.15, 0.1, 0.55))


func update_view(delta: float, selection: Array, hover_id: int) -> void:
	_fog_timer -= delta
	if _fog_timer <= 0.0:
		# Large maps have many tiles, so the fade runs a little slower.
		_fog_timer = 0.1
		_update_fog(0.5)
	var alpha := Engine.get_physics_interpolation_fraction()
	for id in views:
		var v = views[id]
		var e = v.entity
		v.visible = world.is_visible_to_viewer(e) and not (not e.is_building and e.hidden)
		if v.visible:
			if e.is_building:
				_site(e)
			v.refresh(delta, alpha)
			v.set_night(atmosphere.night)
	# Weather and animals hold still while the game is paused.
	if not get_tree().paused:
		atmosphere.advance(delta)
		wildlife.update(delta)
	# Selection rings.
	var wanted: Array = selection.duplicate()
	if hover_id != 0 and not hover_id in wanted:
		wanted.append(hover_id)
	while _rings.size() < wanted.size():
		var mi := MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_rings.append(mi)
	_rally.visible = false
	for i in _rings.size():
		var ring: MeshInstance3D = _rings[i]
		var v = views.get(wanted[i]) if i < wanted.size() else null
		ring.visible = v != null and v.visible
		if not ring.visible:
			continue
		var e = v.entity
		var color := Color(0.3, 1.0, 0.35)
		if e.team == 0:
			color = Color(1.0, 0.85, 0.2)
		elif e.team != world.fog_team:
			color = Color(1.0, 0.25, 0.2)
		if not wanted[i] in selection:
			color = color.lerp(Color.WHITE, 0.65)
		ring.mesh = _ring_mesh(e.size * 0.68 if e.is_building else float(e.def.radius) + 0.14, color)
		ring.position = v.position + Vector3(0, 0.08, 0)
		ring.basis = Basis(Quaternion(Vector3.UP, heights.normal(v.position.x, v.position.z)))
		if e.is_building and e.team == world.fog_team and e.rally != Vector2.INF and wanted[i] in selection:
			_rally.visible = true
			_rally.position = heights.on_ground(e.rally)


## Eases the displayed fog toward the simulation's visibility map.
func _update_fog(weight: float) -> void:
	var levels := [0.0, 0.38, 1.0]
	var changed := false
	for i in _fog_bytes.size():
		var target: float = levels[world.fog[i]]
		var v := _fog_display[i]
		if v != target:
			v = target if absf(target - v) < 0.02 else lerpf(v, target, weight)
			_fog_display[i] = v
			_fog_bytes[i] = int(v * 255.0)
			changed = true
	if changed:
		fog_image.set_data(fog_image.get_width(), fog_image.get_height(), false, Image.FORMAT_L8, _fog_bytes)
		(factory.fog_texture as ImageTexture).update(fog_image)
