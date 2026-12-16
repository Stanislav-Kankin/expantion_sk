class_name RadiusView
extends Node2D
## Круги радиусов выбранного здания: территория, питание, работа, стрельба.
## Радиусы считаются от центра здания — так же, как в логике (Building.get_center()).

const TERRITORY_COLOR: Color = Color(1.0, 1.0, 1.0, 0.7)
const POWER_COLOR: Color = Color(0.4, 0.8, 1.0, 0.9)
const WORK_COLOR: Color = Color(1.0, 0.9, 0.3, 0.9)
const ATTACK_COLOR: Color = Color(1.0, 0.3, 0.25, 0.9)
const ATTACK_FILL: Color = Color(1.0, 0.3, 0.25, 0.08)

var _world: WorldState
var _cell_size: float = 32.0
var _building: Building = null


func setup(world: WorldState, cell_size: int) -> void:
	_world = world
	_cell_size = cell_size
	_world.building_removed.connect(func(b: Building) -> void:
		if b == _building:
			show_for(null))
	# Здание достроилось или улучшилось — радиусы могли появиться.
	_world.building_changed.connect(func(b: Building) -> void:
		if b == _building:
			queue_redraw())


## Показать радиусы здания (null — спрятать).
func show_for(b: Building) -> void:
	_building = b
	queue_redraw()


func _draw() -> void:
	if _building == null:
		return
	var def: BuildingDef = _building.def
	var center: Vector2 = (_building.get_center() + Vector2(0.5, 0.5)) * _cell_size
	if def.territory_radius > 0.0:
		draw_arc(center, def.territory_radius * _cell_size, 0.0, TAU, 96, TERRITORY_COLOR, 2.0)
	if def.power_radius > 0.0:
		draw_arc(center, def.power_radius * _cell_size, 0.0, TAU, 128, POWER_COLOR, 2.0)
	if def.work_radius > 0.0:
		draw_arc(center, def.work_radius * _cell_size, 0.0, TAU, 96, WORK_COLOR, 2.0)
	if def.attack_damage > 0 and def.attack_range > 0.0:
		draw_circle(center, def.attack_range * _cell_size, ATTACK_FILL)
		draw_arc(center, def.attack_range * _cell_size, 0.0, TAU, 96, ATTACK_COLOR, 2.0)
