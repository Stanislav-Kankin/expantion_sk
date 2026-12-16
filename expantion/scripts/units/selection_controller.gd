class_name SelectionController
extends Node
## Выделение юнитов игрока и приказы выделенным. Это состояние интерфейса, не мира:
## мир меняется только через GameCommands.

signal changed

## Радиус «попадания» тапом по юниту, в клетках.
const PICK_RADIUS: float = 0.6

var _units: UnitSystem
var _commands: GameCommands
var _selected: Array[Unit] = []


func setup(units: UnitSystem, commands: GameCommands) -> void:
	_units = units
	_commands = commands
	_units.unit_removed.connect(func(u: Unit) -> void:
		if _selected.has(u):
			_selected.erase(u)
			changed.emit())


func get_selected() -> Array[Unit]:
	return _selected


func has_selection() -> bool:
	return not _selected.is_empty()


func clear() -> void:
	if _selected.is_empty():
		return
	_selected.clear()
	changed.emit()


## Выделить своих юнитов в прямоугольнике (координаты в клетках, дробные).
func select_rect(rect: Rect2) -> void:
	_selected.clear()
	for u: Unit in _units.get_units():
		if u.owner_id == WorldState.PLAYER_ID and rect.has_point(u.pos):
			_selected.append(u)
	changed.emit()


## Свой юнит под точкой (в клетках) или null.
func pick(cell_pos: Vector2) -> Unit:
	var best: Unit = null
	var best_d: float = PICK_RADIUS * PICK_RADIUS
	for u: Unit in _units.get_units():
		if u.owner_id != WorldState.PLAYER_ID:
			continue
		var d: float = u.pos.distance_squared_to(cell_pos)
		if d <= best_d:
			best_d = d
			best = u
	return best


func select_one(u: Unit) -> void:
	_selected.clear()
	_selected.append(u)
	changed.emit()


## Приказ выделенным: если под точкой враг (юнит или здание) — атаковать, иначе идти.
func order_at(cell_pos: Vector2, cell: Vector2i, world: WorldState) -> String:
	if _selected.is_empty():
		return ""
	var enemy: Unit = _units.unit_at(cell_pos, PICK_RADIUS, func(u: Unit) -> bool:
		return world.is_enemy(WorldState.PLAYER_ID, u.owner_id))
	if enemy != null:
		return _commands.attack(WorldState.PLAYER_ID, _selected, enemy, null)
	var b: Building = world.get_building_at(cell)
	if b != null and world.is_enemy(WorldState.PLAYER_ID, b.owner_id):
		return _commands.attack(WorldState.PLAYER_ID, _selected, null, b)
	return order_move(cell)


## Приказ выделенным идти к клетке.
func order_move(cell: Vector2i) -> String:
	if _selected.is_empty():
		return ""
	return _commands.move_units(WorldState.PLAYER_ID, _selected, cell)
