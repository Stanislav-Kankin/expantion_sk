class_name ShotsView
extends Node2D
## Выстрелы — короткие жёлтые линии от стрелка к цели. Живут доли секунды реального времени.

const LIFETIME: float = 0.12
const COLOR: Color = Color(1.0, 0.9, 0.4)

var _cell_size: float = 32.0
## [откуда, куда, сколько осталось жить]
var _shots: Array[Array] = []


func setup(combat: CombatSystem, cell_size: int) -> void:
	_cell_size = cell_size
	combat.shot_fired.connect(func(from: Vector2, to: Vector2) -> void:
		_shots.append([(from + Vector2(0.5, 0.5)) * _cell_size, (to + Vector2(0.5, 0.5)) * _cell_size, LIFETIME]))


func _process(delta: float) -> void:
	if _shots.is_empty():
		return
	for shot: Array in _shots:
		shot[2] -= delta
	_shots = _shots.filter(func(shot: Array) -> bool: return shot[2] > 0.0)
	queue_redraw()


func _draw() -> void:
	for shot: Array in _shots:
		draw_line(shot[0], shot[1], COLOR, 2.0)
