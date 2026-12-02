extends Node
## Button icons. Units, buildings and upgrades are photographed from their own
## 3D models, so new models get new icons automatically. Command symbols are
## small vector drawings defined below.

const Defs := preload("res://scripts/core/defs.gd")
const ModelFactory := preload("res://scripts/view/model_factory.gd")
const SIZE := 160

var factory := ModelFactory.new()
var _cache: Dictionary = {}

const _STROKE := 'fill="none" stroke="#f2e8cf" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'
const GLYPHS := {
	"move": '<path d="M12 32h34M34 18l16 14-16 14" S/>',
	"attack": '<path d="M14 50L44 20M40 12h12v12M20 36l8 8M12 44l8 8" S/>',
	"stop": '<path d="M22 10h20l12 12v20L42 54H22L10 42V22z" fill="#c8453a" stroke="#f2e8cf" stroke-width="4"/>',
	"hold": '<path d="M32 8l20 8v14c0 13-9 22-20 26-11-4-20-13-20-26V16z" S/>',
	"patrol": '<path d="M14 26c4-16 30-18 38 0M52 14v13H39M50 38c-4 16-30 18-38 0M12 50V37h13" S/>',
	"build_menu": '<path d="M16 52l24-24" stroke="#b9834a" stroke-width="7" stroke-linecap="round"/><path d="M30 14l8-6 18 18-6 8-6-2-4 4-12-12 4-4z" fill="#c9ced8" stroke="#f2e8cf" stroke-width="2"/>',
	"repair": '<path d="M42 10a12 12 0 0 0-12 16L12 44a5 5 0 0 0 8 8l18-18a12 12 0 0 0 16-14l-8 8-8-2-2-8z" fill="#c9ced8" stroke="#f2e8cf" stroke-width="2"/>',
	"return": '<path d="M20 22h24l8 24a8 8 0 0 1-8 10H20a8 8 0 0 1-8-10z" fill="#d6a83c"/><path d="M32 4v18M24 14l8 9 8-9" S/>',
	"back": '<path d="M52 32H16M30 18L15 32l15 14" S/>',
	"cancel": '<path d="M18 18l28 28M46 18L18 46" fill="none" stroke="#ff6a55" stroke-width="8" stroke-linecap="round"/>',
	"heal": '<circle cx="32" cy="32" r="25" fill="#2f8f4e"/><path d="M32 18v28M18 32h28" fill="none" stroke="#fff6c8" stroke-width="9" stroke-linecap="round"/>',
	"fireball": '<path d="M8 8l22 14M8 24l14 8M24 8l10 12" fill="none" stroke="#ffb23e" stroke-width="5" stroke-linecap="round"/><circle cx="40" cy="40" r="17" fill="#e2481f"/><circle cx="43" cy="43" r="9" fill="#ffc43d"/>',
	"volley": '<path d="M14 10l10 34M32 6l6 38M52 10L50 44M18 36l6 10 6-8M32 36l6 10 6-9M44 36l6 10 6-10M8 56h48" S/>',
	"whirl": '<path d="M32 32c0-7 12-7 12 2s-12 18-24 10-10-30 8-34 34 10 30 28" fill="none" stroke="#ffb23e" stroke-width="6" stroke-linecap="round"/><path d="M48 40l10-4 1 12" S/>',
}


func _ready() -> void:
	Defs.load_all()
	var image := Image.create(1, 1, false, Image.FORMAT_L8)
	image.fill(Color.WHITE)
	factory.fog_texture = ImageTexture.create_from_image(image)
	factory.map_size = Vector2.ONE
	factory.unit_discs = false
	factory.outdoor = false


## id is a unit/building/hero id, "upgrade:<id>" or "cmd:<glyph>".
func get_icon(id: String) -> Texture2D:
	if not _cache.has(id):
		if id.begins_with("cmd:"):
			_cache[id] = _glyph(id.substr(4))
		else:
			_cache[id] = _photo(id)
	return _cache[id]


func _glyph(glyph: String) -> Texture2D:
	var body: String = GLYPHS.get(glyph, GLYPHS["cancel"]).replace(" S/>", " %s/>" % _STROKE)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">%s</svg>' % body
	var image := Image.new()
	image.load_svg_from_string(svg, 2.0)
	return ImageTexture.create_from_image(image)


func _photo(id: String) -> Texture2D:
	var view := SubViewport.new()
	view.size = Vector2i(SIZE, SIZE)
	view.transparent_bg = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	view.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.light_energy = 1.4
	view.add_child(sun)

	var model: Node3D
	var def: Dictionary = {}
	if id.begins_with("upgrade:"):
		model = factory.load_part(Defs.upgrades[id.substr(8)].icon_model, 1)
		if model == null:
			model = Node3D.new()
	else:
		def = Defs.get_def(id)
		model = factory.create(def, 0 if def.has("gold") else 1)
	view.add_child(model)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.add_child(camera)

	var centre: Vector3
	var span: float
	var from: Vector3
	if def.has("speed"):
		# Head and shoulders portrait.
		var players := model.find_children("*", "AnimationPlayer", true, false)
		if not players.is_empty():
			var player: AnimationPlayer = players[0]
			var clip: String = model.get_meta("animations", {}).get("idle", "Idle")
			if player.has_animation(clip):
				player.play(clip)
				player.advance(0.2)
				player.pause()
		var h: float = def.get("bar_height", 1.3)
		centre = Vector3(0, h * 0.53, 0)
		span = h * 0.72
		from = Vector3(0.45, 0.35, 1.0)
	else:
		var box := _bounds(model)
		centre = box.get_center()
		from = Vector3(0.5, 0.7, 1.0)
		var basis_c := Basis.looking_at(-from.normalized())
		var extent := 0.01
		for i in 8:
			var p := box.get_endpoint(i) - centre
			extent = maxf(extent, maxf(absf(p.dot(basis_c.x)), absf(p.dot(basis_c.y))))
		span = extent * 2.1
		if id.begins_with("upgrade:"):
			model.rotation_degrees.z = -35.0 if id.ends_with("weapons") else 0.0
			span *= 1.15
	camera.size = span
	camera.look_at_from_position(centre + from.normalized() * 20.0, centre)
	camera.make_current()
	_freeze(view)
	return view.get_texture()


## Stops rendering the little scene once it has been drawn.
func _freeze(view: SubViewport) -> void:
	for i in 6:
		await get_tree().process_frame
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _bounds(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree():
			continue
		var box := mi.global_transform * mi.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out if not first else AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
