extends RefCounted
## Merges simple shapes into one coloured mesh, so plants and animals are cheap
## to draw.

var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func add(mesh: Mesh, color: Color, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, scale_v: Vector3 = Vector3.ONE) -> void:
	var basis_r := Basis.from_euler(rot_deg * PI / 180.0)
	var xf := Transform3D(basis_r * Basis.from_scale(scale_v), pos)
	var normal_basis := xf.basis.inverse().transposed()
	var arrays: Array = mesh.surface_get_arrays(0) if mesh is ArrayMesh else (mesh as PrimitiveMesh).get_mesh_arrays()
	var start := _verts.size()
	var linear := color.srgb_to_linear()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in v.size():
		_verts.append(xf * v[i])
		_normals.append((normal_basis * n[i]).normalized())
		_colors.append(linear)
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		_indices.append(start + i)


func ball(radius: float, color: Color, pos: Vector3, scale_v: Vector3 = Vector3.ONE, segments: int = 6) -> void:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = maxi(2, segments / 2)
	add(m, color, pos, Vector3.ZERO, scale_v)


func box(size: Vector3, color: Color, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var m := BoxMesh.new()
	m.size = size
	add(m, color, pos, rot_deg)


func cone(top: float, bottom: float, h: float, color: Color, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, sides: int = 5) -> void:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = sides
	m.rings = 0
	add(m, color, pos, rot_deg)


## A single upward leaf blade, lit as if flat ground so it never looks black.
func blade(base: Vector3, tip: Vector3, width: float, low: Color, high: Color) -> void:
	var side := (tip - base).cross(Vector3.UP)
	side = Vector3.RIGHT if side.length() < 0.001 else side.normalized()
	var start := _verts.size()
	_verts.append_array([base - side * width * 0.5, base + side * width * 0.5, tip])
	_normals.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
	_colors.append_array([low.srgb_to_linear(), low.srgb_to_linear(), high.srgb_to_linear()])
	# Both faces.
	_indices.append_array([start, start + 1, start + 2, start, start + 2, start + 1])


func commit() -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out
