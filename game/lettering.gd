@tool
extends Node2D

## The original layout is in design pixels, with one baseline position per glyph.
## Editing the text switches to ordinary multiline layout in the same typeface.
@export_multiline var text: String:
	set(value):
		text = value
		queue_redraw()
@export_multiline var design_text: String
@export var font: Font
@export var ink: Color = Color.WHITE
@export var line_width: float = 800.0
@export var type_size: float = 48.0
@export var glyph_layout: PackedFloat32Array

func _draw() -> void:
	if font == null:
		return
	if text != design_text or glyph_layout.is_empty():
		draw_multiline_string(font, Vector2(0, type_size * 0.8), text, HORIZONTAL_ALIGNMENT_LEFT, line_width, roundi(type_size), -1, ink)
		return
	for index in range(0, glyph_layout.size(), 4):
		var letter := String.chr(roundi(glyph_layout[index]))
		var baseline := Vector2(glyph_layout[index + 1], glyph_layout[index + 2])
		draw_char(font, baseline, letter, roundi(glyph_layout[index + 3]), ink)
