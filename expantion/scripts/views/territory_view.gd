class_name TerritoryView
extends Node2D
## Рисует территорию фракций: полупрозрачная заливка + граница.
## Перерисовка только при изменении территории — Godot кэширует результат _draw().

## Заливка слабая: с графикой земли сильная заливка перекрашивала траву (граница видна по линии).
const FILL_ALPHA: float = 0.08
const BORDER_WIDTH: float = 2.0
const NEIGHBORS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

var _world: WorldState
var _cell_size: float = 32.0


func setup(world: WorldState, cell_size: int) -> void:
	_world = world
	_cell_size = cell_size
	_world.territory_changed.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	if _world == null:
		return
	var territory: Dictionary[Vector2i, int] = _world.get_territory()
	for cell: Vector2i in territory:
		var owner_id: int = territory[cell]
		var color: Color = FactionColors.get_color(owner_id)
		var pos: Vector2 = Vector2(cell) * _cell_size
		draw_rect(Rect2(pos, Vector2.ONE * _cell_size), Color(color, FILL_ALPHA))
		# Граница — там, где сосед принадлежит не нам.
		for dir: Vector2i in NEIGHBORS:
			if _world.get_territory_owner(cell + dir) != owner_id:
				_draw_edge(pos, dir, color)


func _draw_edge(pos: Vector2, dir: Vector2i, color: Color) -> void:
	var s: float = _cell_size
	var a: Vector2
	var b: Vector2
	match dir:
		Vector2i.UP:
			a = pos; b = pos + Vector2(s, 0)
		Vector2i.DOWN:
			a = pos + Vector2(0, s); b = pos + Vector2(s, s)
		Vector2i.LEFT:
			a = pos; b = pos + Vector2(0, s)
		_:
			a = pos + Vector2(s, 0); b = pos + Vector2(s, s)
	draw_line(a, b, color, BORDER_WIDTH)
