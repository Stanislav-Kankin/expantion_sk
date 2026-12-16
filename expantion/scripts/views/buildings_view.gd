class_name BuildingsView
extends Node2D
## Рисует здания плейсхолдерами: квадрат цвета здания, рамка цвета владельца, буква.

const INSET: float = 3.0

var _world: WorldState
var _cell_size: float = 32.0


func setup(world: WorldState, cell_size: int) -> void:
	_world = world
	_cell_size = cell_size
	_world.building_added.connect(func(_b: Building) -> void: queue_redraw())
	queue_redraw()


func _draw() -> void:
	if _world == null:
		return
	var font: Font = ThemeDB.fallback_font
	var font_size: int = int(_cell_size * 0.6)
	for b: Building in _world.get_buildings():
		var rect: Rect2 = Rect2(Vector2(b.cell) * _cell_size, Vector2(b.def.size) * _cell_size).grow(-INSET)
		draw_rect(rect, b.def.color)
		draw_rect(rect, FactionColors.get_color(b.owner_id), false, 2.0)
		var baseline: Vector2 = Vector2(rect.position.x, rect.get_center().y + font_size * 0.35)
		draw_string(font, baseline, b.def.letter, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, Color(0.1, 0.1, 0.1))
