class_name PowerSystem
extends Node
## Энергия: станция с дежурным рабочим питает здания в своём радиусе (GDD: 15 клеток).
## Зоны нескольких станций объединяются. Пересчёт раз в полсекунды игрового времени, не каждый кадр.

const UPDATE_INTERVAL: float = 0.5

var _world: WorldState
var _economy: EconomySystem
var _timer: float = 0.0
## Работающие станции — для отрисовки зон.
var _working_stations: Array[Building] = []


func setup(world: WorldState, economy: EconomySystem) -> void:
	_world = world
	_economy = economy


func get_working_stations() -> Array[Building]:
	return _working_stations


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = UPDATE_INTERVAL
	_recalculate()


func _recalculate() -> void:
	_working_stations.clear()
	var buildings: Array[Building] = _world.get_buildings()
	for b: Building in buildings:
		# GDD: станция без рабочих не даёт энергии.
		if b.constructed and b.def.power_radius > 0.0 and _economy.has_operator_on_duty(b):
			_working_stations.append(b)
	for b: Building in buildings:
		if not b.def.needs_power:
			continue
		var powered: bool = false
		for s: Building in _working_stations:
			if s.owner_id == b.owner_id \
					and b.get_center().distance_to(s.get_center()) <= s.get_power_radius():
				powered = true
				break
		if powered != b.powered:
			b.powered = powered
			_world.notify_building_changed(b)
