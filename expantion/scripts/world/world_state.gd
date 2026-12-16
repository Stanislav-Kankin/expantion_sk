class_name WorldState
extends Node
## Состояние мира: здания, занятые клетки, территория, склады фракций.
## Чистая логика — ничего не рисует. Менять мир снаружи нужно через GameCommands.

const PLAYER_ID: int = 0
const NO_OWNER: int = -1

signal building_added(building: Building)
signal territory_changed
## Запас в клетке изменился (или клетка выработана — тогда deposit_id пустой).
signal deposit_changed(cell: Vector2i)
## Клетка стала проходимой или непроходимой — для поиска пути.
signal passability_changed(cell: Vector2i, passable: bool)

var width: int = 0
var height: int = 0

var _buildings: Dictionary[int, Building] = {}
var _next_building_id: int = 1
## Клетка -> id здания на ней.
var _occupied: Dictionary[Vector2i, int] = {}
## Клетка -> владелец территории. Зоны одной фракции объединяются.
## TODO: спорные клетки двух фракций — открытый вопрос; пока клетка остаётся за тем, кто занял первым.
var _territory: Dictionary[Vector2i, int] = {}
var _stores: Dictionary[int, ResourceStore] = {}
## Залежи: клетка -> тип (id из deposits.json) и сколько осталось.
var _deposit_ids: Dictionary[Vector2i, String] = {}
var _deposit_amounts: Dictionary[Vector2i, int] = {}


func setup(map_width: int, map_height: int) -> void:
	width = map_width
	height = map_height


func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func get_building_at(cell: Vector2i) -> Building:
	var b_id: int = _occupied.get(cell, 0)
	return _buildings.get(b_id, null)


func get_buildings() -> Array[Building]:
	return _buildings.values()


## Проходима ли клетка для рабочих: нет здания и нет залежи.
func is_passable(cell: Vector2i) -> bool:
	return is_in_bounds(cell) and not _occupied.has(cell) and not _deposit_ids.has(cell)


# --- Залежи ---

func get_deposit_id(cell: Vector2i) -> String:
	return _deposit_ids.get(cell, "")


func get_deposit_amount(cell: Vector2i) -> int:
	return _deposit_amounts.get(cell, 0)


## Только для генерации карты: без сигналов.
func set_deposit(cell: Vector2i, dep_id: String, amount: int) -> void:
	_deposit_ids[cell] = dep_id
	_deposit_amounts[cell] = amount


## Забрать из залежи до amount единиц. Возвращает, сколько реально взяли.
## Выработанная клетка становится травой и снова проходима.
func take_from_deposit(cell: Vector2i, amount: int) -> int:
	var left: int = get_deposit_amount(cell)
	var taken: int = mini(amount, left)
	if taken <= 0:
		return 0
	left -= taken
	if left > 0:
		_deposit_amounts[cell] = left
	else:
		_deposit_ids.erase(cell)
		_deposit_amounts.erase(cell)
		passability_changed.emit(cell, is_passable(cell))
	deposit_changed.emit(cell)
	return taken


func get_territory_owner(cell: Vector2i) -> int:
	return _territory.get(cell, NO_OWNER)


## Вся территория: клетка -> владелец. Только для чтения (отрисовка).
func get_territory() -> Dictionary[Vector2i, int]:
	return _territory


func get_store(owner_id: int) -> ResourceStore:
	if not _stores.has(owner_id):
		_stores[owner_id] = ResourceStore.new()
	return _stores[owner_id]


## Можно ли поставить здание сюда по месту (без учёта ресурсов). "" — можно, иначе причина.
func check_position(owner_id: int, def: BuildingDef, origin: Vector2i) -> String:
	for cell: Vector2i in Building.footprint_cells(def, origin):
		if not is_in_bounds(cell):
			return "За краем карты"
		if _occupied.has(cell):
			return "Клетка занята"
		if _deposit_ids.has(cell):
			return "Здесь %s" % GameData.get_deposit(_deposit_ids[cell]).display_name.to_lower()
		if get_territory_owner(cell) != owner_id:
			return "Не ваша территория"
	return ""


## Ставит здание без проверок. Снаружи вызывать через GameCommands
## (исключение — стартовая расстановка карты).
func add_building(owner_id: int, def: BuildingDef, origin: Vector2i) -> Building:
	var b: Building = Building.new()
	b.id = _next_building_id
	_next_building_id += 1
	b.def = def
	b.owner_id = owner_id
	b.cell = origin
	_buildings[b.id] = b
	for cell: Vector2i in b.get_cells():
		_occupied[cell] = b.id
		passability_changed.emit(cell, false)
	_claim_territory(owner_id, b.get_center(), def.territory_radius)
	building_added.emit(b)
	return b


## Круг: клетка входит, если расстояние между центрами не больше радиуса.
## Перебираем только квадрат вокруг здания, не всю карту.
func _claim_territory(owner_id: int, center: Vector2, radius: float) -> void:
	if radius <= 0.0:
		return
	var r2: float = radius * radius
	var r: int = ceili(radius)
	var changed: bool = false
	for y: int in range(floori(center.y) - r, ceili(center.y) + r + 1):
		for x: int in range(floori(center.x) - r, ceili(center.x) + r + 1):
			var cell: Vector2i = Vector2i(x, y)
			if not is_in_bounds(cell) or _territory.has(cell):
				continue
			if Vector2(cell).distance_squared_to(center) <= r2:
				_territory[cell] = owner_id
				changed = true
	if changed:
		territory_changed.emit()
