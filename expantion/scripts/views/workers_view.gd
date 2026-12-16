class_name WorkersView
extends Node2D
## Рисует всех рабочих: кружок цвета роли, обводка цвета фракции,
## квадратик цвета груза. Рабочие двигаются, поэтому перерисовка каждый кадр.

## Цвет рабочего по роли (индекс = Worker.Kind).
const KIND_COLORS: Array[Color] = [
	Color(0.95, 0.9, 0.78),  # носильщик — светлый
	Color(0.45, 0.32, 0.2),  # добытчик — коричневый
	Color(0.55, 0.8, 0.35),  # производитель (ферма) — зелёный
	Color(1.0, 0.85, 0.2),   # оператор (станция) — жёлтый
	Color(0.35, 0.35, 0.35), # мусорщик — серый
]
const GARBAGE_COLOR: Color = Color(0.25, 0.2, 0.15)

var _economy: EconomySystem
var _cell_size: float = 32.0


func setup(economy: EconomySystem, cell_size: int) -> void:
	_economy = economy
	_cell_size = cell_size


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _economy == null:
		return
	var radius: float = _cell_size * 0.22
	var box: Vector2 = Vector2.ONE * _cell_size * 0.22
	for w: Worker in _economy.get_workers():
		var center: Vector2 = (w.pos + Vector2(0.5, 0.5)) * _cell_size
		var color: Color = KIND_COLORS[w.kind]
		draw_circle(center, radius, color)
		draw_circle(center, radius, FactionColors.get_color(w.owner_id), false, 2.0)
		if w.is_carrying():
			var box_pos: Vector2 = center + Vector2(radius * 0.3, -radius * 1.4)
			var cargo: Color = GARBAGE_COLOR if w.carry_res == "garbage" else GameData.resource_color(w.carry_res)
			draw_rect(Rect2(box_pos, box), cargo)
