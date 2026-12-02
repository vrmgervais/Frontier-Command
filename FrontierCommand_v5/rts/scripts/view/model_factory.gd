extends RefCounted
## Builds the placeholder 3D models.
##
## The "model" entry in each unit/building JSON chooses the model files. The
## code-built shapes below are only used when that is empty or a file is
## missing. See assets/README.md.

const WORLD_SHADER := preload("res://shaders/world.gdshader")
const TEAM_COLORS := {0: Color(0.75, 0.7, 0.55), 1: Color(0.16, 0.42, 0.9), 2: Color(0.85, 0.17, 0.13)}

const TEAM_NAMES := {0: "yellow", 1: "blue", 2: "red"}

const STONE := Color(0.62, 0.62, 0.6)
const DARK_STONE := Color(0.4, 0.4, 0.42)
const WOOD := Color(0.48, 0.31, 0.17)
const DARK_WOOD := Color(0.3, 0.19, 0.1)
const PLASTER := Color(0.86, 0.8, 0.66)
const SKIN := Color(0.88, 0.66, 0.5)
const STEEL := Color(0.72, 0.75, 0.8)
const GOLD := Color(1.0, 0.78, 0.15)
const HAY := Color(0.85, 0.7, 0.28)

var fog_texture: Texture2D
var map_size := Vector2(64, 64)
## Ground height lookup, set by the game view.
var heights
## False switches off weather effects (for icon photographs).
var outdoor := true
## Off for icon photographs.
var unit_discs := true
var _materials: Dictionary = {}
var _meshes: Dictionary = {}


func material(color: Color, glow: float = 0.0, rough: float = 0.9) -> ShaderMaterial:
	var key := "%s %.2f %.2f" % [color.to_html(), glow, rough]
	if not _materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = WORLD_SHADER
		m.set_shader_parameter("tint", color)
		m.set_shader_parameter("fog_tex", fog_texture)
		m.set_shader_parameter("map_size", map_size)
		m.set_shader_parameter("glow", glow)
		m.set_shader_parameter("roughness_value", rough)
		m.set_shader_parameter("outdoor", 1.0 if outdoor else 0.0)
		_materials[key] = m
	return _materials[key]


# ---------------------------------------------------------------- primitives

func _add(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, rot: Vector3 = Vector3.ZERO, glow: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material(color, glow)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


func box(p: Node3D, size: Vector3, color: Color, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var key := "b%s" % size
	if not _meshes.has(key):
		var m := BoxMesh.new()
		m.size = size
		_meshes[key] = m
	return _add(p, _meshes[key], color, pos, rot)


func cyl(p: Node3D, top: float, bottom: float, height: float, color: Color, pos: Vector3, rot: Vector3 = Vector3.ZERO, sides: int = 10) -> MeshInstance3D:
	return _add(p, cylinder_mesh(top, bottom, height, sides), color, pos, rot)


func cylinder_mesh(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	var key := "c%f %f %f %d" % [top, bottom, height, sides]
	if not _meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = height
		m.radial_segments = sides
		m.rings = 1
		_meshes[key] = m
	return _meshes[key]


func ball(p: Node3D, radius: float, color: Color, pos: Vector3, squash: float = 1.0, segments: int = 10) -> MeshInstance3D:
	var key := "s%f %f %d" % [radius, squash, segments]
	if not _meshes.has(key):
		var m := SphereMesh.new()
		m.radius = radius
		m.height = radius * 2.0 * squash
		m.radial_segments = segments
		m.rings = maxi(3, segments / 2)
		_meshes[key] = m
	return _add(p, _meshes[key], color, pos)


## Gabled roof whose ridge runs along X.
func gable(p: Node3D, length: float, height: float, depth: float, color: Color, pos: Vector3) -> void:
	var m := PrismMesh.new()
	m.size = Vector3(depth, height, length)
	_add(p, m, color, pos, Vector3(0, 90, 0))


## Square pyramid roof.
func pyramid(p: Node3D, width: float, height: float, color: Color, pos: Vector3) -> void:
	cyl(p, 0.0, width * 0.707, height, color, pos, Vector3(0, 45, 0), 4)


func pivot(p: Node3D, node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	p.add_child(n)
	return n


func flag(p: Node3D, team: Color, pos: Vector3) -> void:
	cyl(p, 0.025, 0.025, 0.8, DARK_WOOD, pos + Vector3(0, 0.4, 0))
	box(p, Vector3(0.45, 0.26, 0.03), team, pos + Vector3(0.24, 0.65, 0))


# ---------------------------------------------------------------- models

func create(def: Dictionary, team: int) -> Node3D:
	var spec := model_spec(def)
	if not spec.is_empty():
		var root := _assemble(spec.parts, team)
		if root:
			_decorate(root, spec, def, team)
			return root
	var fallback := Node3D.new()
	var color: Color = TEAM_COLORS[team]
	call("_make_" + (def.id if has_method("_make_" + def.id) else "footman"), fallback, color)
	return fallback


## "model" may be empty, a single path, or {"parts": [...], ...}.
func model_spec(def: Dictionary) -> Dictionary:
	var value: Variant = def.get("model", "")
	if value is String:
		return {} if value == "" else {"parts": [{"path": value}]}
	return value


## Stage models shown while a building is under construction (may be empty).
func create_construction(def: Dictionary, team: int) -> Array:
	var out: Array = []
	for part in model_spec(def).get("construction", []):
		var node := _assemble([part], team)
		if node:
			out.append(node)
	return out


## Loads one model file. Returns null (with a warning) if it is missing.
func load_part(part: Dictionary, team: int) -> Node3D:
	var path: String = part.path.replace("{team}", TEAM_NAMES[team])
	if not ResourceLoader.exists(path):
		push_warning("Model not found, using placeholder: " + path)
		return null
	var node: Node3D = (load(path) as PackedScene).instantiate()
	node.scale = Vector3.ONE * float(part.get("scale", 1.0))
	node.rotation_degrees.y = float(part.get("rotate", 0.0))
	var o: Array = part.get("offset", [0, 0, 0])
	node.position = Vector3(o[0], o[1], o[2])
	for hidden in part.get("hide", []):
		var n := node.find_child(hidden, true, false)
		if n:
			n.visible = false
	_apply_fog(node)
	for team_part in part.get("team_parts", []):
		var n := node.find_child(team_part, true, false)
		if n is MeshInstance3D:
			n.material_override = material(TEAM_COLORS[team])
	_tint_team(node, TEAM_COLORS[team])
	return node


func _assemble(parts: Array, team: int) -> Node3D:
	var root := Node3D.new()
	for part in parts:
		var node := load_part(part, team)
		if node == null:
			root.free()
			return null
		root.add_child(node)
	return root


func _decorate(root: Node3D, spec: Dictionary, def: Dictionary, team: int) -> void:
	if spec.has("animations"):
		root.set_meta("animations", spec.animations)
	# A team coloured disc keeps units readable.
	if def.get("hero", false) and unit_discs:
		var ring := TorusMesh.new()
		ring.inner_radius = float(def.radius) + 0.1
		ring.outer_radius = float(def.radius) + 0.2
		ring.rings = 32
		ring.ring_segments = 4
		var gold := _add(root, ring, GOLD, Vector3(0, 0.04, 0), Vector3.ZERO, 0.8)
		gold.add_to_group("ground_mark")
		gold.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if def.has("speed") and unit_discs:
		var r := float(def.radius) + 0.04
		var disc := cyl(root, r, r, 0.02, TEAM_COLORS[team], Vector3(0, 0.015, 0), Vector3.ZERO, 20)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.add_to_group("ground_mark")
	# Gold around the entrance so mines are easy to spot.
	if def.has("gold"):
		_nuggets(root, [Vector3(-1.0, 0.12, 1.05), Vector3(-0.72, 0.12, 1.3), Vector3(-1.2, 0.1, 0.75),
			Vector3(1.0, 0.12, 1.1), Vector3(1.22, 0.1, 0.8), Vector3(-0.35, 1.45, 0.25), Vector3(0.55, 1.2, 0.4)])
	var carry: Dictionary = spec.get("carry", {})
	for kind in carry:
		var node := load_part(carry[kind], team)
		if node:
			var holder := pivot(root, "Carry" + String(kind).capitalize(), Vector3.ZERO)
			holder.add_child(node)
			holder.visible = false


## Re-materials imported meshes so fog of war darkens them too.
func _apply_fog(node: Node) -> void:
	if node is MeshInstance3D and node.mesh:
		for i in node.mesh.get_surface_count():
			var source: Material = node.get_active_material(i)
			if source is BaseMaterial3D:
				node.set_surface_override_material(i, textured(source))
	for c in node.get_children():
		_apply_fog(c)


func textured(source: BaseMaterial3D) -> ShaderMaterial:
	if not _materials.has(source):
		var m := ShaderMaterial.new()
		m.shader = WORLD_SHADER
		m.set_shader_parameter("tint", source.albedo_color)
		m.set_shader_parameter("albedo_tex", source.albedo_texture)
		m.set_shader_parameter("fog_tex", fog_texture)
		m.set_shader_parameter("map_size", map_size)
		m.set_shader_parameter("roughness_value", source.roughness)
		m.set_shader_parameter("outdoor", 1.0 if outdoor else 0.0)
		_materials[source] = m
	return _materials[source]


## A copy of a surface material that bends in the wind.
func swaying(source: ShaderMaterial, amount: float) -> ShaderMaterial:
	if amount <= 0.0:
		return source
	var m: ShaderMaterial = source.duplicate()
	m.set_shader_parameter("sway", amount)
	return m


## Imported models: any mesh whose node name contains "team" gets team colour.
func _tint_team(node: Node, color: Color) -> void:
	if node is MeshInstance3D and "team" in node.name.to_lower():
		node.material_override = material(color)
	for c in node.get_children():
		_tint_team(c, color)


func _humanoid(r: Node3D, body: Color, legs: Color) -> Node3D:
	for side in [-1.0, 1.0]:
		var leg := pivot(r, "LegL" if side < 0 else "LegR", Vector3(side * 0.09, 0.3, 0))
		box(leg, Vector3(0.12, 0.3, 0.14), legs, Vector3(0, -0.15, 0))
	box(r, Vector3(0.36, 0.34, 0.24), body, Vector3(0, 0.47, 0))
	ball(r, 0.14, SKIN, Vector3(0, 0.76, 0))
	box(r, Vector3(0.09, 0.28, 0.11), body.darkened(0.2), Vector3(-0.23, 0.46, 0))
	var arm := pivot(r, "Arm", Vector3(0.23, 0.6, 0))
	box(arm, Vector3(0.09, 0.28, 0.11), body.darkened(0.2), Vector3(0, -0.12, 0))
	return arm


func _make_worker(r: Node3D, team: Color) -> void:
	var arm := _humanoid(r, team.lerp(WOOD, 0.35), DARK_WOOD)
	cyl(r, 0.11, 0.2, 0.09, HAY, Vector3(0, 0.88, 0))
	box(arm, Vector3(0.05, 0.05, 0.45), WOOD, Vector3(0, -0.25, 0.2))
	box(arm, Vector3(0.3, 0.07, 0.07), STEEL, Vector3(0, -0.25, 0.4))
	var gold := pivot(r, "CarryGold", Vector3(0, 0.55, -0.22))
	ball(gold, 0.17, GOLD, Vector3.ZERO, 0.85, 6)
	var wood := pivot(r, "CarryWood", Vector3(0, 0.55, -0.22))
	for i in 3:
		cyl(wood, 0.065, 0.065, 0.55, WOOD, Vector3(0, i * 0.1 - 0.08, -0.02 * (i % 2)), Vector3(0, 0, 90), 6)


func _make_footman(r: Node3D, team: Color) -> void:
	var arm := _humanoid(r, STEEL, DARK_STONE)
	box(r, Vector3(0.24, 0.36, 0.27), team, Vector3(0, 0.46, 0))
	ball(r, 0.16, STEEL, Vector3(0, 0.82, 0), 0.75)
	box(r, Vector3(0.04, 0.12, 0.2), team, Vector3(0, 0.96, 0))
	box(r, Vector3(0.07, 0.38, 0.32), team, Vector3(-0.32, 0.46, 0.06))
	ball(r, 0.06, GOLD, Vector3(-0.37, 0.46, 0.06))
	box(arm, Vector3(0.05, 0.05, 0.55), STEEL, Vector3(0, -0.24, 0.32))
	box(arm, Vector3(0.18, 0.05, 0.05), GOLD, Vector3(0, -0.24, 0.1))


func _make_archer(r: Node3D, team: Color) -> void:
	var arm := _humanoid(r, Color(0.24, 0.4, 0.22), DARK_WOOD)
	box(r, Vector3(0.38, 0.1, 0.26), team, Vector3(0, 0.52, 0))
	cyl(r, 0.0, 0.18, 0.26, team, Vector3(0, 0.92, -0.02), Vector3.ZERO, 8)
	box(r, Vector3(0.12, 0.36, 0.1), DARK_WOOD, Vector3(0.08, 0.55, -0.17), Vector3(0, 0, -25))
	box(arm, Vector3(0.04, 0.3, 0.04), WOOD, Vector3(0, -0.22, 0.24))
	box(arm, Vector3(0.04, 0.24, 0.04), WOOD, Vector3(0, 0.0, 0.17), Vector3(35, 0, 0))
	box(arm, Vector3(0.04, 0.24, 0.04), WOOD, Vector3(0, -0.44, 0.17), Vector3(-35, 0, 0))


func _make_knight(r: Node3D, team: Color) -> void:
	var horse := Color(0.36, 0.24, 0.16)
	box(r, Vector3(0.36, 0.34, 0.82), horse, Vector3(0, 0.52, 0))
	box(r, Vector3(0.4, 0.28, 0.5), team, Vector3(0, 0.5, -0.06))
	box(r, Vector3(0.2, 0.46, 0.22), horse, Vector3(0, 0.78, 0.42), Vector3(30, 0, 0))
	box(r, Vector3(0.18, 0.18, 0.36), horse, Vector3(0, 0.98, 0.62))
	box(r, Vector3(0.08, 0.3, 0.12), DARK_WOOD, Vector3(0, 0.55, -0.46), Vector3(30, 0, 0))
	var i := 0
	for z in [-0.3, 0.3]:
		for x in [-0.13, 0.13]:
			var leg := pivot(r, "LegL" if (i == 0 or i == 3) else "LegR", Vector3(x, 0.4, z))
			leg.add_to_group("leg")
			box(leg, Vector3(0.11, 0.4, 0.11), horse.darkened(0.25), Vector3(0, -0.2, 0))
			i += 1
	box(r, Vector3(0.3, 0.36, 0.24), STEEL, Vector3(0, 0.88, -0.08))
	ball(r, 0.14, STEEL, Vector3(0, 1.2, -0.08))
	box(r, Vector3(0.04, 0.2, 0.18), team, Vector3(0, 1.38, -0.12))
	var arm := pivot(r, "Arm", Vector3(0.24, 1.0, -0.05))
	box(arm, Vector3(0.05, 0.05, 1.1), WOOD, Vector3(0, -0.15, 0.4))
	cyl(arm, 0.0, 0.06, 0.18, STEEL, Vector3(0, -0.15, 1.03), Vector3(90, 0, 0), 6)


func _make_town_hall(r: Node3D, team: Color) -> void:
	box(r, Vector3(3.7, 0.25, 3.7), DARK_STONE, Vector3(0, 0.12, 0))
	box(r, Vector3(2.5, 1.3, 2.2), PLASTER, Vector3(0, 0.9, -0.2))
	pyramid(r, 2.9, 1.2, team, Vector3(0, 2.15, -0.2))
	for x in [-1.45, 1.45]:
		cyl(r, 0.42, 0.48, 1.8, STONE, Vector3(x, 1.1, 1.0))
		cyl(r, 0.0, 0.58, 0.75, team, Vector3(x, 2.35, 1.0))
	box(r, Vector3(1.8, 1.0, 0.35), STONE, Vector3(0, 0.75, 1.0))
	box(r, Vector3(0.6, 0.75, 0.1), DARK_WOOD, Vector3(0, 0.62, 1.19))
	for x in [-0.8, 0.8]:
		box(r, Vector3(0.3, 0.36, 0.06), DARK_WOOD, Vector3(x, 1.15, 0.92))
	flag(r, team, Vector3(0, 2.6, -0.2))


func _make_farm(r: Node3D, team: Color) -> void:
	box(r, Vector3(1.85, 0.08, 1.85), Color(0.42, 0.3, 0.17), Vector3(0, 0.04, 0))
	for i in 4:
		box(r, Vector3(0.7, 0.14, 0.16), HAY, Vector3(0.48, 0.12, -0.62 + i * 0.4))
	box(r, Vector3(0.9, 0.6, 1.1), PLASTER, Vector3(-0.4, 0.38, -0.2))
	var roof := pivot(r, "Roof", Vector3(-0.4, 0.92, -0.2))
	roof.rotation_degrees.y = 90
	gable(roof, 1.3, 0.55, 1.15, team, Vector3.ZERO)
	box(r, Vector3(0.28, 0.4, 0.06), DARK_WOOD, Vector3(-0.4, 0.28, 0.37))
	ball(r, 0.26, HAY, Vector3(-0.4, 0.2, 0.68), 0.8, 8)


func _make_barracks(r: Node3D, team: Color) -> void:
	box(r, Vector3(2.8, 0.18, 2.8), DARK_STONE, Vector3(0, 0.09, 0))
	box(r, Vector3(2.5, 1.0, 1.7), STONE, Vector3(0, 0.65, -0.4))
	gable(r, 2.75, 0.8, 2.0, team.darkened(0.15), Vector3(0, 1.55, -0.4))
	box(r, Vector3(0.6, 0.7, 0.08), DARK_WOOD, Vector3(0, 0.5, 0.47))
	for x in [-0.85, 0.85]:
		box(r, Vector3(0.34, 0.7, 0.05), team, Vector3(x, 0.72, 0.48))
		cyl(r, 0.05, 0.05, 0.6, WOOD, Vector3(x, 0.45, 1.05))
		box(r, Vector3(0.45, 0.07, 0.07), WOOD, Vector3(x, 0.62, 1.05))
		ball(r, 0.12, HAY, Vector3(x, 0.84, 1.05))
	flag(r, team, Vector3(1.15, 1.2, -1.2))


func _make_lumber_mill(r: Node3D, team: Color) -> void:
	box(r, Vector3(2.8, 0.12, 2.8), Color(0.45, 0.34, 0.2), Vector3(0, 0.06, 0))
	box(r, Vector3(1.6, 0.9, 1.6), WOOD, Vector3(-0.5, 0.55, -0.45))
	gable(r, 1.85, 0.7, 1.9, team.darkened(0.25), Vector3(-0.5, 1.35, -0.45))
	box(r, Vector3(0.4, 0.6, 0.08), DARK_WOOD, Vector3(-0.5, 0.42, 0.37))
	for i in 6:
		var row := 0 if i < 3 else 1
		var col := i % 3
		if row == 1 and col == 2:
			continue
		cyl(r, 0.16, 0.16, 1.3, DARK_WOOD.lightened(0.15), Vector3(0.45 + col * 0.34 + row * 0.17, 0.26 + row * 0.28, -0.5), Vector3(90, 0, 0), 8)
	box(r, Vector3(1.2, 0.3, 0.5), DARK_WOOD, Vector3(0.45, 0.27, 0.85))
	cyl(r, 0.35, 0.35, 0.05, STEEL, Vector3(0.45, 0.55, 0.85), Vector3(90, 0, 0), 16)
	flag(r, team, Vector3(-1.2, 1.1, -1.1))


func _make_blacksmith(r: Node3D, team: Color) -> void:
	box(r, Vector3(2.8, 0.15, 2.8), DARK_STONE, Vector3(0, 0.07, 0))
	box(r, Vector3(1.8, 1.0, 1.5), DARK_STONE.lightened(0.15), Vector3(-0.35, 0.62, -0.5))
	pyramid(r, 2.15, 0.75, team.darkened(0.2), Vector3(-0.35, 1.5, -0.5))
	box(r, Vector3(0.5, 2.1, 0.5), STONE, Vector3(0.95, 1.1, -0.85))
	box(r, Vector3(0.6, 0.15, 0.6), DARK_STONE, Vector3(0.95, 2.2, -0.85))
	_add(r, cylinder_mesh(0.18, 0.22, 0.15, 8), Color(1.0, 0.42, 0.08), Vector3(-0.35, 0.4, 0.55), Vector3.ZERO, 1.6)
	box(r, Vector3(0.65, 0.35, 0.5), STONE, Vector3(-0.35, 0.28, 0.55))
	box(r, Vector3(0.22, 0.3, 0.22), DARK_WOOD, Vector3(0.65, 0.3, 0.75))
	box(r, Vector3(0.6, 0.18, 0.26), Color(0.22, 0.22, 0.25), Vector3(0.65, 0.54, 0.75))


func _make_tower(r: Node3D, team: Color) -> void:
	box(r, Vector3(1.8, 0.2, 1.8), DARK_STONE, Vector3(0, 0.1, 0))
	cyl(r, 0.55, 0.75, 2.0, STONE, Vector3(0, 1.15, 0))
	cyl(r, 0.8, 0.65, 0.3, DARK_STONE, Vector3(0, 2.28, 0))
	for i in 4:
		var a := PI / 4 + i * PI / 2
		box(r, Vector3(0.08, 0.5, 0.08), DARK_WOOD, Vector3(cos(a) * 0.6, 2.65, sin(a) * 0.6))
	cyl(r, 0.0, 0.9, 0.75, team, Vector3(0, 3.25, 0), Vector3.ZERO, 8)
	box(r, Vector3(0.36, 0.55, 0.1), DARK_WOOD, Vector3(0, 0.46, 0.72))
	box(r, Vector3(0.3, 0.55, 0.05), team, Vector3(0, 1.55, 0.67))


func _make_gold_mine(r: Node3D, _team: Color) -> void:
	var rock := Color(0.45, 0.4, 0.34)
	ball(r, 1.35, rock, Vector3(0, 0.15, -0.15), 0.95, 7)
	ball(r, 0.75, rock.darkened(0.12), Vector3(-0.85, 0.2, 0.45), 1.0, 6)
	ball(r, 0.7, rock.lightened(0.08), Vector3(0.9, 0.15, 0.35), 1.0, 6)
	box(r, Vector3(0.75, 0.8, 0.3), Color(0.05, 0.04, 0.03), Vector3(0, 0.42, 1.12))
	for x in [-0.45, 0.45]:
		box(r, Vector3(0.14, 0.95, 0.16), WOOD, Vector3(x, 0.48, 1.28))
	box(r, Vector3(1.15, 0.16, 0.2), WOOD, Vector3(0, 0.98, 1.28))
	_nuggets(r, [Vector3(-0.8, 0.85, 0.65), Vector3(0.75, 0.75, 0.75), Vector3(0.2, 1.4, 0.15),
		Vector3(-0.4, 1.35, -0.2), Vector3(0.9, 0.12, 1.15), Vector3(-1.05, 0.12, 1.15)])


func _nuggets(r: Node3D, spots: Array) -> void:
	for i in spots.size():
		_add(r, cylinder_mesh(0.0, 0.17, 0.34, 5), GOLD, spots[i], Vector3(i * 17 - 30, i * 50, i * 11 - 20), 0.5)
