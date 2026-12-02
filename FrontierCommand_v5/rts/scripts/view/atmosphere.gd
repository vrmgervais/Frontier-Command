extends Node3D
## Day and night, weather, clouds and everything falling from the sky.
## Entirely visual: it never changes the simulation.

const CLOUD_SHADER := preload("res://shaders/clouds.gdshader")
const CLOUD_HEIGHT := 13.0

## Chosen on the menu. "cycle" / "changing" or a fixed value.
var time_setting := "cycle"
var weather_setting := "changing"
var clouds_visible := true

var hour := 8.0
var day := 1
## 0 in daylight, 1 at night.
var night := 0.0
var weather_id := "clear"
## Current blended weather values.
var now := {"cloud": 0.2, "shadow": 0.3, "light": 1.0, "wind": 0.3, "rain": 0.0, "snow": 0.0, "mist": 0.0, "lightning": 0.0}
var wetness := 0.0
var snow_cover := 0.0

var _data: Dictionary
var _types: Dictionary = {}
var _env := Environment.new()
var _sun := DirectionalLight3D.new()
var _cloud_layers: Array = []
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _drift := Vector2.ZERO
var _change_in := 80.0
var _flash := 0.0
var _flash_in := 6.0
var _rig
var _rng := RandomNumberGenerator.new()

const FIXED_HOURS := {"dawn": 6.7, "day": 12.0, "dusk": 18.9, "night": 23.0}


func setup(data: Dictionary, factory, rig, options: Dictionary) -> void:
	_data = data
	_rig = rig
	_rng.randomize()
	time_setting = options.get("time", "cycle")
	weather_setting = options.get("weather", "changing")
	for t in data.weather.types:
		_types[t.id] = t
	hour = FIXED_HOURS.get(time_setting, float(data.day.start_hour))
	weather_id = weather_setting if _types.has(weather_setting) else "clear"
	for key in now:
		now[key] = float(_types[weather_id].get(key, 0.0))
	wetness = minf(1.0, float(now.rain))
	snow_cover = 0.75 if now.snow > 0.0 else 0.0
	_change_in = _rng.randf_range(45.0, 90.0)

	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_white = 4.0
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 90.0
	add_child(_sun)

	var noise := FastNoiseLite.new()
	noise.seed = 3
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var image := noise.get_seamless_image(512, 512)
	image.generate_mipmaps()
	RenderingServer.global_shader_parameter_set("atmo_noise", ImageTexture.create_from_image(image))

	var size: Vector2 = factory.map_size
	for i in 2:
		var plane := PlaneMesh.new()
		plane.size = size + Vector2(30, 30)
		var m := ShaderMaterial.new()
		m.shader = CLOUD_SHADER
		m.set_shader_parameter("fog_tex", factory.fog_texture)
		m.set_shader_parameter("map_size", size)
		var mi := MeshInstance3D.new()
		mi.mesh = plane
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(size.x * 0.5, CLOUD_HEIGHT + i * 0.9, size.y * 0.5)
		add_child(mi)
		_cloud_layers.append(mi)

	var streak := QuadMesh.new()
	streak.size = Vector2(0.025, 0.55)
	_rain = _precipitation(streak, Color(0.72, 0.82, 1.0, 0.45), 2200, 18.0, 0.9, BaseMaterial3D.BILLBOARD_FIXED_Y)
	var flake := QuadMesh.new()
	flake.size = Vector2(0.09, 0.09)
	_snow = _precipitation(flake, Color(1.0, 1.0, 1.0, 0.85), 1600, 2.2, 6.0, BaseMaterial3D.BILLBOARD_ENABLED)
	_apply(0.0)


func _precipitation(mesh: QuadMesh, color: Color, amount: int, speed: float, life: float, billboard: int) -> GPUParticles3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.billboard_mode = billboard
	material.billboard_keep_scale = true
	if billboard == BaseMaterial3D.BILLBOARD_ENABLED:
		# Round, soft flakes.
		var dot := GradientTexture2D.new()
		dot.fill = GradientTexture2D.FILL_RADIAL
		dot.fill_from = Vector2(0.5, 0.5)
		dot.fill_to = Vector2(0.5, 0.0)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.4, 1.0])
		g.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
		dot.gradient = g
		material.albedo_texture = dot
	mesh.material = material
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(24, 0.5, 24)
	process.direction = Vector3(0.12, -1, 0.04)
	process.spread = 2.0 if speed > 5.0 else 22.0
	process.initial_velocity_min = speed * 0.85
	process.initial_velocity_max = speed * 1.1
	process.gravity = Vector3.ZERO
	if speed <= 5.0:
		process.turbulence_enabled = true
		process.turbulence_noise_strength = 0.6
		process.turbulence_influence_min = 0.03
		process.turbulence_influence_max = 0.08
	var p := GPUParticles3D.new()
	p.draw_pass_1 = mesh
	p.process_material = process
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-40, -25, -40), Vector3(80, 40, 80))
	add_child(p)
	return p


func snapshot() -> Dictionary:
	return {"hour": hour, "day": day, "weather": weather_id, "now": now.duplicate(), "wetness": wetness,
		"snow_cover": snow_cover, "drift": _drift, "change_in": _change_in, "clouds": clouds_visible}


func restore(s: Dictionary) -> void:
	hour = float(s.get("hour", hour))
	day = int(s.get("day", day))
	weather_id = s.get("weather", "clear") if _types.has(s.get("weather", "")) else "clear"
	for key in now:
		if s.get("now", {}).has(key):
			now[key] = float(s.now[key])
	wetness = float(s.get("wetness", 0.0))
	snow_cover = float(s.get("snow_cover", 0.0))
	_drift = s.get("drift", _drift)
	_change_in = float(s.get("change_in", _change_in))
	clouds_visible = bool(s.get("clouds", true))
	_apply(0.0)


func weather_name() -> String:
	return _types[weather_id].name


func clock_text() -> String:
	return "%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 6.0) * 10]


func set_weather(id: String) -> void:
	weather_id = id


func advance(delta: float) -> void:
	if time_setting == "cycle":
		hour += delta * 24.0 / float(_data.day.length_seconds)
		if hour >= 24.0:
			hour -= 24.0
			day += 1
	if weather_setting == "changing":
		_change_in -= delta
		if _change_in <= 0.0:
			var span: Array = _data.weather.change_every
			_change_in = _rng.randf_range(span[0], span[1])
			weather_id = _next_weather()
	var blend := 1.0 - exp(-delta * 3.0 / float(_data.weather.fade_seconds))
	var target: Dictionary = _types[weather_id]
	for key in now:
		now[key] = lerpf(now[key], float(target.get(key, 0.0)), blend)
	# The ground takes a while to get wet or snowy, and longer to recover.
	wetness = move_toward(wetness, minf(1.0, now.rain * 1.3), delta / (12.0 if now.rain > 0.2 else 40.0))
	var snowing: bool = now.snow > 0.3
	snow_cover = move_toward(snow_cover, 0.8 if snowing else 0.0, delta / (35.0 if snowing else 25.0))
	_drift += Vector2(1.0, 0.42) * delta * (0.35 + now.wind * 1.5)
	_flash = maxf(0.0, _flash - delta * 4.0)
	if now.lightning > 0.6:
		_flash_in -= delta
		if _flash_in <= 0.0:
			_flash_in = _rng.randf_range(5.0, 14.0)
			_flash = 1.0
	_apply(delta)


## Weighted random pick, favouring a gradual change from the current sky.
func _next_weather() -> String:
	var total := 0.0
	var options: Array = []
	for id in _types:
		var w := float(_types[id].weight)
		if id == weather_id:
			continue
		if id == "storm" and not weather_id in ["rain", "cloudy"]:
			continue
		if id == "snow" and weather_id in ["rain", "storm"]:
			continue
		total += w
		options.append([id, total])
	var roll := _rng.randf() * total
	for o in options:
		if roll <= o[1]:
			return o[0]
	return "clear"


## Colours and light levels for the current hour, blended between key times.
func _sample() -> Dictionary:
	var keys: Array = _data.day.keys
	var a: Dictionary = keys[keys.size() - 1]
	var b: Dictionary = keys[0]
	for i in keys.size():
		if float(keys[i].hour) <= hour:
			a = keys[i]
			b = keys[(i + 1) % keys.size()]
	var span := fposmod(float(b.hour) - float(a.hour), 24.0)
	var t := 0.0 if span == 0.0 else clampf(fposmod(hour - float(a.hour), 24.0) / span, 0.0, 1.0)
	var out := {}
	for key in a:
		if a[key] is String:
			out[key] = Color(a[key]).lerp(Color(b[key]), t)
		else:
			out[key] = lerpf(float(a[key]), float(b[key]), t)
	return out


func _apply(_delta: float) -> void:
	var s := _sample()
	night = s.night
	var light: float = now.light
	# The sun crosses the sky by day; the moon takes over at night.
	var daytime := hour >= 5.5 and hour < 19.75
	var across: float
	if daytime:
		across = clampf((hour - 5.5) / 14.25, 0.0, 1.0)
	else:
		across = clampf(fposmod(hour - 19.75, 24.0) / 9.75, 0.0, 1.0)
	var elevation := 24.0 + sin(across * PI) * 38.0
	var azimuth := lerpf(-100.0, 20.0, across)
	_sun.rotation_degrees = Vector3(-elevation, azimuth, 0)
	# Dim briefly while swapping between sun and moon so shadows do not jump.
	var swap := minf(absf(hour - 5.5), absf(hour - 19.75))
	_sun.shadow_opacity = clampf(swap / 0.6, 0.0, 1.0) * lerpf(0.45, 1.0, clampf((light - 0.5) * 2.0, 0.0, 1.0))
	var grey := Color(0.72, 0.76, 0.82)
	var dull := clampf((1.0 - light) * 1.6, 0.0, 0.75)
	_sun.light_color = (s.sun as Color).lerp(grey, dull * (1.0 - night))
	_sun.light_energy = float(s.sun_energy) * light + _flash * 1.6
	_env.ambient_light_color = (s.ambient as Color).lerp(Color(0.8, 0.85, 1.0), _flash * 0.6)
	_env.ambient_light_energy = float(s.ambient_energy) * lerpf(1.0, light, 0.4) + _flash * 0.5
	_env.background_color = s.sky

	var toward := -_sun.global_basis.z if is_inside_tree() else Vector3.DOWN
	var slant := Vector2(toward.x, toward.z) / maxf(0.25, -toward.y) * -CLOUD_HEIGHT
	# Shadows are weak when there is little direct light.
	var shadow: float = now.shadow * (1.0 - night * 0.65)
	RenderingServer.global_shader_parameter_set("atmo_cloud", Vector4(_drift.x, _drift.y, now.cloud, shadow))
	RenderingServer.global_shader_parameter_set("atmo_ground", Vector4(wetness, snow_cover, now.mist, now.wind))
	var mist_color := Color(0.5, 0.56, 0.62).lerp(Color(0.1, 0.13, 0.22), night)
	RenderingServer.global_shader_parameter_set("atmo_mist_color", mist_color)

	var cloud_color: Color = (s.cloud as Color).lerp(Color(0.42, 0.45, 0.52).lerp(Color(0.12, 0.14, 0.2), night), dull)
	cloud_color = cloud_color.lerp(Color.WHITE, _flash * 0.7)
	for i in _cloud_layers.size():
		var layer: MeshInstance3D = _cloud_layers[i]
		layer.visible = clouds_visible
		var m: ShaderMaterial = layer.material_override
		m.set_shader_parameter("color", cloud_color.darkened(0.12 * (1 - i)))
		m.set_shader_parameter("slant", slant + Vector2(0.7, 0.5) * i)
		m.set_shader_parameter("opacity", 0.26 if i == 0 else 0.18)

	if _rig:
		var centre := Vector3(_rig.focus.x, 13.0, _rig.focus.y)
		for entry in [[_rain, now.rain], [_snow, now.snow]]:
			var p: GPUParticles3D = entry[0]
			var amount: float = entry[1]
			p.position = centre if p == _rain else centre - Vector3(0, 4, 0)
			p.emitting = amount > 0.05
			p.amount_ratio = clampf(amount, 0.05, 1.0)


func _exit_tree() -> void:
	# The menu and icons must not inherit this match's weather.
	RenderingServer.global_shader_parameter_set("atmo_cloud", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("atmo_ground", Vector4(0, 0, 0, 0.3))
