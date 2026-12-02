extends RefCounted
## The list of save slots, used by the main menu (load) and the pause menu
## (save and load).

const UI := preload("res://scripts/ui/ui_theme.gd")
const SaveStore := preload("res://scripts/core/save_store.gd")


## Adds the list and a Back button to `box`. `act` is called with the slot id
## when a slot is chosen; in save mode it may be a coroutine.
static func fill(box: VBoxContainer, mode: String, act: Callable, back: Callable) -> void:
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	box.add_child(list)
	var status := UI.label("", 15, Color(0.6, 0.85, 0.6))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(status)
	box.add_child(UI.button("Back", back))
	_rebuild(list, mode, act, status)


static func _rebuild(list: VBoxContainer, mode: String, act: Callable, status: Label) -> void:
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	var shown := 0
	for slot: String in (SaveStore.MANUAL if mode == "save" else SaveStore.ALL):
		var meta := SaveStore.meta(slot)
		if meta.is_empty() and mode == "load":
			continue
		shown += 1
		list.add_child(_row(list, mode, act, status, slot, meta))
	if shown == 0:
		list.add_child(UI.label("No saved games yet.", 17, Color(0.7, 0.72, 0.78)))


static func _row(list: VBoxContainer, mode: String, act: Callable, status: Label, slot: String, meta: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(128, 72)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb.texture = SaveStore.thumbnail(slot)
	row.add_child(thumb)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(text)
	text.add_child(UI.label(SaveStore.title(slot), 18, UI.GOLD))
	if meta.is_empty():
		text.add_child(UI.label("Empty", 15, Color(0.55, 0.57, 0.62)))
	else:
		text.add_child(UI.label("%s  ·  %s  ·  %s" % [meta.get("map", "?"), meta.get("difficulty", "?"), meta.get("hero", "?")], 15))
		var t := int(meta.get("time", 0.0))
		var saved := str(meta.get("saved", "")).replace("T", " ").left(16)
		text.add_child(UI.label("Game time %02d:%02d  ·  %s  ·  saved %s" % [t / 60, t % 60, meta.get("sky", ""), saved], 13, Color(0.65, 0.68, 0.75)))
	var buttons := VBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(buttons)
	var go := UI.button(("Overwrite" if not meta.is_empty() else "Save") if mode == "save" else "Load", func(): pass, Vector2(96, 32))
	buttons.add_child(go)
	go.pressed.connect(func():
		if mode == "save":
			if not meta.is_empty() and not go.get_meta("armed", false):
				go.set_meta("armed", true)
				go.text = "Sure?"
				return
			go.disabled = true
			var ok = await act.call(slot)
			_rebuild(list, mode, act, status)
			status.text = ("Saved to %s." % SaveStore.title(slot)) if ok else "Could not save the game."
		else:
			act.call(slot))
	if not meta.is_empty():
		var del := UI.button("Delete", func(): pass, Vector2(96, 28))
		buttons.add_child(del)
		del.pressed.connect(func():
			if not del.get_meta("armed", false):
				del.set_meta("armed", true)
				del.text = "Sure?"
				return
			SaveStore.delete(slot)
			_rebuild(list, mode, act, status)
			status.text = "Deleted %s." % SaveStore.title(slot))
	return panel
