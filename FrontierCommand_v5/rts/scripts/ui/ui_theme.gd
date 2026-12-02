extends RefCounted
## Shared look for menus and HUD.

const GOLD := Color(0.96, 0.78, 0.32)


static func box(bg: Color, border: Color, width: int = 1, radius: int = 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(8)
	return s


static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	t.set_stylebox("panel", "PanelContainer", box(Color(0.08, 0.09, 0.12, 0.93), Color(0.5, 0.4, 0.2), 2))
	for kind in ["Button", "OptionButton"]:
		t.set_stylebox("normal", kind, box(Color(0.17, 0.19, 0.25), Color(0.42, 0.36, 0.22)))
		t.set_stylebox("hover", kind, box(Color(0.25, 0.28, 0.37), GOLD))
		t.set_stylebox("pressed", kind, box(Color(0.36, 0.3, 0.14), GOLD, 2))
		t.set_stylebox("disabled", kind, box(Color(0.11, 0.12, 0.15), Color(0.25, 0.25, 0.28)))
		t.set_stylebox("focus", kind, StyleBoxEmpty.new())
	t.set_stylebox("background", "ProgressBar", box(Color(0.04, 0.04, 0.05), Color(0.3, 0.3, 0.32), 1, 3))
	t.set_stylebox("fill", "ProgressBar", box(Color(0.32, 0.62, 0.3), Color(0.5, 0.8, 0.45), 1, 3))
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.05, 0.06, 0.08, 0.97), GOLD))
	return t


static func button(text: String, action: Callable, min_size: Vector2 = Vector2(0, 40)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	return b


## Square button showing a picture, with the hotkey in the corner and an
## optional gold / wood price underneath.
static func icon_button(texture: Texture2D, action: Callable, tip: String, size: Vector2,
		key: String = "", cost: Dictionary = {}) -> Button:
	var b := button("", action, size)
	b.tooltip_text = tip
	var picture := TextureRect.new()
	picture.name = "Picture"
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var priced: bool = not cost.is_empty()
	picture.offset_left = 4
	picture.offset_right = -4
	picture.offset_top = 3
	picture.offset_bottom = -18 if priced else -3
	b.add_child(picture)
	if key != "":
		var l := label(key, 13, GOLD)
		l.add_theme_constant_override("outline_size", 5)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.position = Vector2(5, 1)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
	if priced:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		row.offset_top = -20
		row.offset_bottom = -2
		for part in [["gold", Color(1.0, 0.82, 0.25)], ["wood", Color(0.86, 0.65, 0.4)]]:
			if cost[part[0]] > 0:
				var l := label(str(int(cost[part[0]])), 12, part[1])
				l.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row.add_child(l)
		b.add_child(row)
	return b


static func label(text: String, size: int = 16, color: Color = Color(0.92, 0.92, 0.9)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


const HELP := """SELECT
Left click / drag box ... select
Shift + click or drag ... add or remove
Double click or Ctrl + click ... all of that type on screen
Ctrl + 0-9 set group, Shift + 0-9 add, 0-9 recall (twice to jump)
F1 hero (twice to jump),  F2 whole army
. idle worker,  Backspace town hall

ORDERS
Right click ... move, attack, gather, repair, set rally point
Shift + order ... queue it
A attack-move,  M move,  S stop,  H hold,  P patrol
Hero: F special ability
Workers: B build menu,  R repair,  C return cargo
Shift + train ... train five

CAMERA
Arrows, screen edge or middle drag ... pan
Mouse wheel zoom,  Q / E rotate,  Home reset
Space jump to last alert,  minimap click to look or order

Esc cancel / pause menu,  F5 quick save,  F9 quick load,  F11 full screen"""
