extends RefCounted
## Saved games on disk. Each slot is three files in user://saves:
##   <slot>.sav   the game state (compressed)
##   <slot>.json  a short description for the list
##   <slot>.png   a small screenshot
## On Linux that folder is ~/.local/share/godot/app_userdata/<project name>/saves.

const World := preload("res://scripts/sim/world.gd")
const Defs := preload("res://scripts/core/defs.gd")

const DIR := "user://saves"
const MAGIC := "FCSAVE1\n"
const VERSION := 1
const MANUAL := ["1", "2", "3", "4", "5", "6"]
const ALL := ["auto", "quick", "1", "2", "3", "4", "5", "6"]


static func title(slot: String) -> String:
	match slot:
		"auto":
			return "Autosave"
		"quick":
			return "Quick save"
	return "Slot " + slot


static func _file(slot: String, ext: String) -> String:
	return "%s/%s.%s" % [DIR, slot, ext]


static func write(slot: String, state: Dictionary, meta: Dictionary, thumb: Image = null) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var raw := var_to_bytes({"version": VERSION, "state": state})
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var temp := _file(slot, "tmp")
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(MAGIC.to_utf8_buffer())
	f.store_32(raw.size())
	f.store_buffer(packed)
	var failed := f.get_error() != OK
	f.close()
	if failed:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
		return false
	# Replace the old save only once the new one is completely written.
	var real := ProjectSettings.globalize_path(_file(slot, "sav"))
	if FileAccess.file_exists(real):
		DirAccess.remove_absolute(real)
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), real) != OK:
		return false
	var m := FileAccess.open(_file(slot, "json"), FileAccess.WRITE)
	if m:
		m.store_string(JSON.stringify(meta))
		m.close()
	var png := ProjectSettings.globalize_path(_file(slot, "png"))
	if thumb:
		thumb.save_png(png)
	elif FileAccess.file_exists(png):
		DirAccess.remove_absolute(png)
	return true


## The saved state, or an empty dictionary if the slot is missing or damaged.
static func read(slot: String) -> Dictionary:
	Defs.load_all()
	var f := FileAccess.open(_file(slot, "sav"), FileAccess.READ)
	if f == null:
		return {}
	if f.get_buffer(MAGIC.length()).get_string_from_utf8() != MAGIC:
		return {}
	var size := f.get_32()
	if size <= 0 or size > 100 * 1024 * 1024:
		return {}
	var raw := f.get_buffer(f.get_length() - f.get_position()).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return {}
	# bytes_to_var never creates objects, so a save file cannot run code.
	var data = bytes_to_var(raw)
	if not data is Dictionary or data.get("version", 0) != VERSION or not data.get("state") is Dictionary:
		return {}
	return data.state if valid(data.state) else {}


static func valid(s: Dictionary) -> bool:
	for key in ["map", "difficulty", "options", "world", "ai", "sky", "camera"]:
		if not s.has(key):
			return false
	return Defs.maps.has(s.map) and s.world is Dictionary and World.validate(s.world)


static func meta(slot: String) -> Dictionary:
	var f := FileAccess.open(_file(slot, "json"), FileAccess.READ)
	if f == null or not FileAccess.file_exists(_file(slot, "sav")):
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


static func thumbnail(slot: String) -> Texture2D:
	var path := ProjectSettings.globalize_path(_file(slot, "png"))
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	return ImageTexture.create_from_image(img) if img else null


static func exists(slot: String) -> bool:
	return not meta(slot).is_empty()


static func delete(slot: String) -> void:
	for ext in ["sav", "json", "png", "tmp"]:
		var path := ProjectSettings.globalize_path(_file(slot, ext))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
