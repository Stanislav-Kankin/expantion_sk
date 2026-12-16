class_name WorldState
extends Node
## Состояние мира: здания, занятые клетки, территория, склады фракций.
## Чистая логика — ничего не рисует. Менять мир снаружи нужно через GameCommands.

const PLAYER_ID: int = 0
const NO_OWNER: int = -1

## Поставлена стройплощадка или готовое здание.
signal building_added(building: Building)
## У здания что-то поменялось (доставка, прогресс стройки, статус) — для отрисовки.
signal building_changed(building: Building)
## Стройка закончена, здание работает.
signal building_completed(building: Building)
## Здание перешло к другой фракции (захват базы).
signal building_owner_changed(building: Building, old_owner: int)
## Здание убрано с карты (снесено или разрушено). Объект ещё жив — можно прочитать поля.
signal building_removed(building: Building)
signal territory_changed
## Фракция начала или перестала голодать.
signal hunger_changed(owner_id: int)
## Здание получило новый уровень.
signal building_upgraded(building: Building)
## Игрок (или ИИ) поменял порядок приоритетов работ.
signal priorities_changed(owner_id: int)
## Запас в клетке изменился (или клетка выработана — тогда deposit_id пустой).
signal deposit_changed(cell: Vector2i)
## Клетка стала проходимой или непроходимой — для поиска пути.
signal passability_changed(cell: Vector2i, passable: bool)

var width: int = 0
var height: int = 0

var _buildings: Dictionary[int, Building] = {}
var _next_building_id: int = 1
## Недостроенные здания в порядке постановки — носильщики обслуживают их по очереди.
var _sites: Array[Building] = []
## Готовые склады по фракциям.
var _storages: Dictionary[int, Array] = {}
## Клетка -> id здания на ней.
var _occupied: Dictionary[Vector2i, int] = {}
## Клетка -> владелец территории. Зоны одной фракции объединяются.
## TODO: спорные клетки двух фракций — открытый вопрос; пока клетка остаётся за тем, кто занял первым.
var _territory: Dictionary[Vector2i, int] = {}
var _stores: Dictionary[int, ResourceStore] = {}
## Голодает ли фракция (на складе нет пищи).
var _hungry: Dictionary[int, bool] = {}
## Здания, которые сейчас улучшаются.
var _upgrading: Array[Building] = []
## Здания, которые сейчас ремонтируются.
var _repairing: Array[Building] = []
## Порядок приоритетов работ по фракциям: список id категорий.
var _job_priorities: Dictionary[int, Array] = {}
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


func has_building(b: Building) -> bool:
	return _buildings.has(b.id) and _buildings[b.id] == b


func get_sites() -> Array[Building]:
	return _sites


## Склад фракции (пока один — главная база). null — склада нет.
func get_storage(owner_id: int) -> Building:
	var list: Array = _storages.get(owner_id, [])
	return list[0] if not list.is_empty() else null


## Порядок категорий работ фракции (копия — менять через GameCommands).
func get_job_priorities(owner_id: int) -> Array[String]:
	var result: Array[String] = []
	if _job_priorities.has(owner_id):
		result.assign(_job_priorities[owner_id])
	else:
		result.assign(GameData.job_category_ids)
	return result


func set_job_priorities(owner_id: int, order: Array[String]) -> void:
	_job_priorities[owner_id] = order.duplicate()
	priorities_changed.emit(owner_id)


func is_hungry(owner_id: int) -> bool:
	return _hungry.get(owner_id, false)


func set_hungry(owner_id: int, value: bool) -> void:
	if is_hungry(owner_id) != value:
		_hungry[owner_id] = value
		hunger_changed.emit(owner_id)


## Уровень главной базы фракции (1, если базы нет).
func get_main_base_level(owner_id: int) -> int:
	var base: Building = get_storage(owner_id)
	return base.level if base != null else 1


func get_upgrading() -> Array[Building]:
	return _upgrading


func get_repairing() -> Array[Building]:
	return _repairing


## Начать ремонт на hp единиц (ресурсы уже списаны командой).
func start_repair(b: Building, hp: int) -> void:
	b.repair_hp_left = hp
	b.repair_fraction = 0.0
	if not _repairing.has(b):
		_repairing.append(b)
	building_changed.emit(b)


func finish_repair(b: Building) -> void:
	b.repair_hp_left = 0
	b.repair_fraction = 0.0
	_repairing.erase(b)
	building_changed.emit(b)


## Начать улучшение (ресурсы уже списаны командой).
func start_upgrade(b: Building) -> void:
	b.upgrading = true
	b.upgrade_elapsed = 0.0
	_upgrading.append(b)
	building_changed.emit(b)


func finish_upgrade(b: Building) -> void:
	b.upgrading = false
	b.level += 1
	b.hp = b.def.get_level_hp(b.level)
	_upgrading.erase(b)
	building_upgraded.emit(b)
	building_changed.emit(b)


func notify_building_changed(b: Building) -> void:
	building_changed.emit(b)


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
func check_position(owner_id: int, def: BuildingDef, origin: Vector2i, rotated: bool = false) -> String:
	var size: Vector2i = def.get_size(rotated)
	for cell: Vector2i in Building.footprint_cells(size, origin):
		if not is_in_bounds(cell):
			return "За краем карты"
		if _occupied.has(cell):
			return "Клетка занята"
		if _deposit_ids.has(cell):
			return "Здесь %s" % GameData.get_deposit(_deposit_ids[cell]).display_name.to_lower()
		if get_territory_owner(cell) != owner_id:
			return "Не ваша территория"
	if def.required_deposit != "":
		var center: Vector2 = Building.footprint_center(size, origin)
		if not has_deposit_near(center, def.required_radius, def.required_deposit):
			return "Рядом нет: %s" % GameData.get_deposit(def.required_deposit).display_name.to_lower()
	return ""


## Есть ли в круге хотя бы одна клетка залежи этого типа.
func has_deposit_near(center: Vector2, radius: float, dep_id: String) -> bool:
	var r: int = ceili(radius)
	var r2: float = radius * radius
	for y: int in range(floori(center.y) - r, ceili(center.y) + r + 1):
		for x: int in range(floori(center.x) - r, ceili(center.x) + r + 1):
			var cell: Vector2i = Vector2i(x, y)
			if get_deposit_id(cell) == dep_id and Vector2(cell).distance_squared_to(center) <= r2:
				return true
	return false


## Ставит здание без проверок. Снаружи вызывать через GameCommands
## (исключение — стартовая расстановка карты, там constructed = true).
func add_building(owner_id: int, def: BuildingDef, origin: Vector2i, constructed: bool = false,
		rotated: bool = false) -> Building:
	var b: Building = Building.new()
	b.id = _next_building_id
	_next_building_id += 1
	b.def = def
	b.owner_id = owner_id
	b.cell = origin
	b.rotated = rotated
	b.hp = def.get_level_hp(1)
	_buildings[b.id] = b
	for cell: Vector2i in b.get_cells():
		_occupied[cell] = b.id
		passability_changed.emit(cell, false)
	_sites.append(b)
	building_added.emit(b)
	if constructed:
		complete_building(b)
	return b


## Стройка закончена: здание даёт территорию и начинает работать.
func complete_building(b: Building) -> void:
	if b.constructed:
		return
	b.constructed = true
	_sites.erase(b)
	if b.def.is_storage:
		if not _storages.has(b.owner_id):
			_storages[b.owner_id] = []
		_storages[b.owner_id].append(b)
	if _claim_territory(b.owner_id, b.get_center(), b.def.territory_radius):
		territory_changed.emit()
	building_completed.emit(b)
	building_changed.emit(b)


## Круг: клетка входит, если расстояние между центрами не больше радиуса.
## Перебираем только квадрат вокруг здания, не всю карту.
func _claim_territory(owner_id: int, center: Vector2, radius: float) -> bool:
	if radius <= 0.0:
		return false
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
	return changed


## Враги ли две фракции. Союзы — на этапе 7, пока все против всех.
func is_enemy(a: int, b: int) -> bool:
	return a != b and a != NO_OWNER and b != NO_OWNER


## Урон зданию. База (capturable) не опускается ниже 1 HP; остальные при 0 разрушаются.
## Возвращает true, если здание разрушено.
func damage_building(b: Building, amount: int) -> bool:
	if not has_building(b):
		return false
	# Заграждение с уровнем гасит часть каждого удара, но не меньше 1 урона.
	amount = maxi(1, amount - b.def.get_damage_block(b.level))
	if b.def.capturable:
		b.hp = maxi(1, b.hp - amount)
		building_changed.emit(b)
		return false
	b.hp -= amount
	if b.hp <= 0:
		remove_building(b)
		return true
	building_changed.emit(b)
	return false


## Передать здания другой фракции (захват). Территория пересчитывается один раз в конце.
func transfer_buildings(list: Array[Building], new_owner: int) -> void:
	for b: Building in list:
		var old_owner: int = b.owner_id
		if old_owner == new_owner:
			continue
		if _storages.has(old_owner):
			_storages[old_owner].erase(b)
		b.owner_id = new_owner
		if b.constructed and b.def.is_storage:
			if not _storages.has(new_owner):
				_storages[new_owner] = []
			_storages[new_owner].append(b)
		building_owner_changed.emit(b, old_owner)
		building_changed.emit(b)
	_rebuild_territory()


## Убрать здание: освободить клетки, снять со складов и строек, пересчитать территорию.
## Снаружи — через GameCommands (снос) или бой/экономику (разрушение).
func remove_building(b: Building) -> void:
	if not has_building(b):
		return
	_buildings.erase(b.id)
	_sites.erase(b)
	_upgrading.erase(b)
	_repairing.erase(b)
	if _storages.has(b.owner_id):
		_storages[b.owner_id].erase(b)
	for cell: Vector2i in b.get_cells():
		_occupied.erase(cell)
		passability_changed.emit(cell, is_passable(cell))
	if b.constructed and b.def.territory_radius > 0.0:
		_rebuild_territory()
	building_removed.emit(b)


## Территория заново из всех готовых зданий в порядке постройки (id) —
## так спорные клетки остаются за тем, кто занял первым.
func _rebuild_territory() -> void:
	_territory.clear()
	var ids: Array = _buildings.keys()
	ids.sort()
	for b_id: int in ids:
		var b: Building = _buildings[b_id]
		if b.constructed:
			_claim_territory(b.owner_id, b.get_center(), b.def.territory_radius)
	territory_changed.emit()


# --- Сохранение ---

func save_deposits() -> Array:
	var result: Array = []
	for cell: Vector2i in _deposit_ids:
		result.append([cell.x, cell.y, _deposit_ids[cell], _deposit_amounts[cell]])
	return result


## Только при загрузке, до настройки поиска пути и отрисовки (без сигналов).
func load_deposits(data: Array) -> void:
	_deposit_ids.clear()
	_deposit_amounts.clear()
	for item: Array in data:
		set_deposit(Vector2i(int(item[0]), int(item[1])), str(item[2]), int(item[3]))


## Здания, склады, голод, приоритеты. Территория не сохраняется — пересчитывается из зданий.
func save_state() -> Dictionary:
	var buildings: Array = []
	var ids: Array = _buildings.keys()
	ids.sort()
	for b_id: int in ids:
		var b: Building = _buildings[b_id]
		buildings.append({
			"id": b.id, "def": b.def.id, "owner": b.owner_id, "cell": SaveGame.v2i_to_arr(b.cell),
			"rotated": b.rotated, "constructed": b.constructed, "delivered": b.delivered,
			"build_elapsed": b.build_elapsed, "residents": b.residents, "growth_elapsed": b.growth_elapsed,
			"garbage": b.garbage, "level": b.level, "hp": b.hp, "upgrading": b.upgrading,
			"upgrade_elapsed": b.upgrade_elapsed, "powered": b.powered,
			"depleted_elapsed": b.depleted_elapsed,
			"train_queue": b.train_queue, "train_elapsed": b.train_elapsed,
			"repair_hp_left": b.repair_hp_left,
		})
	var stores: Dictionary = {}
	for owner_id: int in _stores:
		var amounts: Dictionary = {}
		for res_id: String in GameData.resource_ids:
			amounts[res_id] = _stores[owner_id].get_amount(res_id)
		stores[str(owner_id)] = amounts
	var priorities: Dictionary = {}
	for owner_id: int in _job_priorities:
		priorities[str(owner_id)] = _job_priorities[owner_id]
	var hungry: Dictionary = {}
	for owner_id: int in _hungry:
		hungry[str(owner_id)] = _hungry[owner_id]
	return {"buildings": buildings, "stores": stores, "priorities": priorities, "hungry": hungry}


## Восстановить мир. Здания ставятся обычным путём (с сигналами — системы сами их подхватят),
## потом поверх записываются сохранённые поля. Возвращает: старый id -> новое здание.
func load_state(data: Dictionary) -> Dictionary:
	var id_map: Dictionary = {}
	for bd: Dictionary in data.get("buildings", []):
		var def: BuildingDef = GameData.get_building(str(bd["def"]))
		if def == null:
			continue
		var b: Building = add_building(int(bd["owner"]), def, SaveGame.arr_to_v2i(bd["cell"]),
			bool(bd["constructed"]), bool(bd.get("rotated", false)))
		id_map[int(bd["id"])] = b
		var delivered: Dictionary = bd.get("delivered", {})
		for res_id: String in delivered:
			b.delivered[res_id] = int(delivered[res_id])
		b.build_elapsed = float(bd.get("build_elapsed", 0))
		b.residents = int(bd.get("residents", 0))
		b.growth_elapsed = float(bd.get("growth_elapsed", 0))
		b.garbage = float(bd.get("garbage", 0))
		b.level = int(bd.get("level", 1))
		if int(bd.get("hp", 0)) > 0:  # в старых сохранениях у зданий без уровней HP был 0
			b.hp = int(bd["hp"])
		b.train_queue.assign(bd.get("train_queue", []))
		b.train_elapsed = float(bd.get("train_elapsed", 0))
		if int(bd.get("repair_hp_left", 0)) > 0:
			start_repair(b, int(bd["repair_hp_left"]))
		# Питание пересчитается системой энергии, но до первого пересчёта дома не должны «обесточиться».
		b.powered = bool(bd.get("powered", false))
		b.depleted_elapsed = float(bd.get("depleted_elapsed", 0))
		if bool(bd.get("upgrading", false)):
			start_upgrade(b)
			b.upgrade_elapsed = float(bd.get("upgrade_elapsed", 0))
		building_changed.emit(b)
	var stores: Dictionary = data.get("stores", {})
	for key: String in stores:
		var store: ResourceStore = get_store(int(key))
		var amounts: Dictionary = stores[key]
		for res_id: String in amounts:
			store.add(res_id, int(amounts[res_id]) - store.get_amount(res_id))
	var priorities: Dictionary = data.get("priorities", {})
	for key: String in priorities:
		var order: Array[String] = []
		order.assign(priorities[key])
		for cat_id: String in GameData.job_category_ids:  # новые категории из обновлений игры — в конец
			if not order.has(cat_id):
				order.append(cat_id)
		set_job_priorities(int(key), order)
	var hungry: Dictionary = data.get("hungry", {})
	for key: String in hungry:
		set_hungry(int(key), bool(hungry[key]))
	return id_map
