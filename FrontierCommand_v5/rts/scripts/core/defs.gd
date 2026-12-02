extends RefCounted
## Loads every content file in res://data. To add a unit, building, upgrade or
## map, drop a new JSON file in the matching folder - no code change needed.

static var units: Dictionary = {}
static var buildings: Dictionary = {}
static var upgrades: Dictionary = {}
static var maps: Dictionary = {}
static var heroes: Dictionary = {}
static var scenery: Dictionary = {}
static var environment: Dictionary = {}


static func load_all() -> void:
	if not units.is_empty():
		return
	units = _load_dir("res://data/units")
	buildings = _load_dir("res://data/buildings")
	upgrades = _load_dir("res://data/upgrades")
	maps = _load_dir("res://data/maps")
	heroes = _load_dir("res://data/heroes")
	# Heroes behave like units, so they are looked up the same way.
	units.merge(heroes)
	scenery = _load_dir("res://data/scenery").get("scenery", {})
	environment = _load_dir("res://data/environment").get("environment", {})


static func _load_dir(path: String) -> Dictionary:
	var out: Dictionary = {}
	var files: PackedStringArray = DirAccess.get_files_at(path)
	for f in files:
		if not f.ends_with(".json"):
			continue
		var text := FileAccess.get_file_as_string(path + "/" + f)
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			out[parsed["id"]] = parsed
		else:
			push_error("Bad JSON in %s/%s" % [path, f])
	return out


static func map_ids() -> Array:
	var ids: Array = maps.keys()
	ids.sort_custom(func(a, b): return maps[a].get("order", 99) < maps[b].get("order", 99))
	return ids


static func hero_ids() -> Array:
	var ids: Array = heroes.keys()
	ids.sort_custom(func(a, b): return heroes[a].get("order", 99) < heroes[b].get("order", 99))
	return ids


static func get_def(id: String) -> Dictionary:
	if units.has(id):
		return units[id]
	return buildings.get(id, {})
