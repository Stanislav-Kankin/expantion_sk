class_name PowerView
extends Node2D
## Зоны питания работающих энергостанций: тонкие голубые круги.
## Видны в режиме стройки — чтобы ставить здания там, где есть энергия.

const COLOR: Color = Color(0.4, 0.8, 1.0, 0.55)

var _power: PowerSystem
var _build: BuildController
var _cell_size: float = 32.0


func setup(power: PowerSystem, build: BuildController, cell_size: int) -> void:
	_power = power
	_build = build
	_cell_size = cell_size


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _power == null or not _build.is_active():
		return
	for s: Building in _power.get_working_stations():
		var center: Vector2 = (s.get_center() + Vector2(0.5, 0.5)) * _cell_size
		draw_arc(center, s.get_power_radius() * _cell_size, 0.0, TAU, 128, COLOR, 2.0)
