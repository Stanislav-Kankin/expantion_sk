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
## Главная база фракции сменилась (прежняя потеряна). new_main == null — баз не осталось.
signal main_base_changed(owner_id: int, old_main: Building, new_main: Building)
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
## Фракция изучила исследование (этап 8).
signal research_added(owner_id: int, research_id: String)

var width: int = 0
var height: int = 0
## Настройки партии: фракции и команды (союзы). Задаёт main до расстановки.
var match_settings: MatchSettings = null
## Игровое время партии в секундах (идёт с учётом паузы и ускорения). Сохраняется.
var play_time: float = 0.0
## Итоги партии по фракциям: owner_id -> {ключ: число}. Ключи — STAT_*. Сохраняются.
var match_stats: Dictionary[int, Dictionary] = {}

const STAT_BASES_CAPTURED: String = "bases_captured"
const STAT_BASES_LOST: String = "bases_lost"
const STAT_UNITS_KILLED: String = "units_killed"
const STAT_UNITS_LOST: String = "units_lost"
const STAT_BUILDINGS_DESTROYED: String = "buildings_destroyed"
const STAT_BUILDINGS_LOST: String = "buildings_lost"

var _buildings: Dictionary[int, Building] = {}
var _next_building_id: int = 1
## Недостроенные здания в порядке постановки — носильщики обслуживают их по очереди.
var _sites: Array[Building] = []
## Готовые склады по фракциям.
var _storages: Dictionary[int, Array] = {}
## Готовые склады-хранилища (здание «Склад») по фракциям.
var _warehouses: Dictionary[int, Array] = {}
## Идёт загрузка: общий счёт восстанавливается по одному ресурсу, склады не подрезаем.
var _loading: bool = false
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
## Изученные исследования: owner_id -> [id]. Бонусы от них — в FactionMods.
var _research_done: Dictionary[int, Array] = {}
## Здания, где сейчас идёт исследование.
var _researching: Array[Building] = []
## Залежи: клетка -> тип (id из deposits.json) и сколько осталось.
var _deposit_ids: Dictionary[Vector2i, String] = {}
var _deposit_amounts: Dictionary[Vector2i, int] = {}
## Препятствия: клетка -> тип (id из game_config obstacles/types). Не исчезают.
var _obstacles: Dictionary[Vector2i, String] = {}


func setup(map_width: int, map_height: int) -> void:
	width = map_width
	height = map_height
	FactionMods.reset()  # бонусы прошлой партии не переносятся


func _process(delta: float) -> void:
	play_time += GameTime.scaled(delta)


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


# --- Исследования ---

func has_research(owner_id: int, research_id: String) -> bool:
	return _research_done.get(owner_id, []).has(research_id)


func get_researching() -> Array[Building]:
	return _researching


## Идёт ли это исследование у фракции в каком-нибудь здании.
func is_researching(owner_id: int, research_id: String) -> bool:
	for b: Building in _researching:
		if b.owner_id == owner_id and b.research_id == research_id:
			return true
	return false


## Только для GameCommands: здание начинает исследование.
func start_research(b: Building, research_id: String) -> void:
	b.research_id = research_id
	b.research_elapsed = 0.0
	if not _researching.has(b):
		_researching.append(b)
	building_changed.emit(b)


## Только для GameCommands и ResearchSystem: исследование в здании прекращено или закончено.
func stop_research(b: Building) -> void:
	b.research_id = ""
	b.research_elapsed = 0.0
	_researching.erase(b)
	building_changed.emit(b)


## Фракция изучила исследование: бонусы пересчитываются, HP стреляющих зданий растёт вместе с потолком.
func add_research(owner_id: int, research_id: String) -> void:
	if has_research(owner_id, research_id):
		return
	var old_max: Dictionary = {}
	for b: Building in _buildings.values():
		if b.owner_id == owner_id:
			old_max[b] = b.get_max_hp()
	if not _research_done.has(owner_id):
		_research_done[owner_id] = []
	_research_done[owner_id].append(research_id)
	_recompute_mods(owner_id)
	for b: Building in old_max:
		var grow: int = b.get_max_hp() - int(old_max[b])
		if grow != 0:
			b.hp = clampi(b.hp + grow, 1, b.get_max_hp())
			building_changed.emit(b)
	research_added.emit(owner_id, research_id)
	territory_changed.emit()  # радиусы энергии могли вырасти — пусть виды и энергия пересчитаются


func _recompute_mods(owner_id: int) -> void:
	var mods: Dictionary = {}
	for research_id: Variant in _research_done.get(owner_id, []):
		var r: ResearchDef = GameData.get_research(str(research_id))
		if r == null:
			continue
		for key: String in r.effects:
			mods[key] = float(mods.get(key, 0.0)) + r.effects[key]
	FactionMods.set_mods(owner_id, mods)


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
	b.hp = b.get_max_hp()
	_upgrading.erase(b)
	building_upgraded.emit(b)
	building_changed.emit(b)


func notify_building_changed(b: Building) -> void:
	building_changed.emit(b)


## Проходима ли клетка для рабочих: нет здания и нет залежи.
func is_passable(cell: Vector2i) -> bool:
	return is_in_bounds(cell) and not _occupied.has(cell) and not _deposit_ids.has(cell) \
		and not _obstacles.has(cell)


# --- Препятствия ---

func get_obstacle_id(cell: Vector2i) -> String:
	return _obstacles.get(cell, "")


## Только для генерации карты: без сигналов. Залежь под препятствием убирается.
func set_obstacle(cell: Vector2i, obstacle_id: String) -> void:
	_obstacles[cell] = obstacle_id
	_deposit_ids.erase(cell)
	_deposit_amounts.erase(cell)


func save_obstacles() -> Array:
	var result: Array = []
	for cell: Vector2i in _obstacles:
		result.append([cell.x, cell.y, _obstacles[cell]])
	return result


## Только при загрузке, до настройки поиска пути и отрисовки.
func load_obstacles(data: Array) -> void:
	_obstacles.clear()
	for item: Array in data:
		_obstacles[Vector2i(int(item[0]), int(item[1]))] = str(item[2])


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
		# Потратили сразу (улучшение, найм, ремонт) больше, чем лежит на базе, — добираем со складов.
		_stores[owner_id].changed.connect(_clamp_warehouses.bind(owner_id))
	return _stores[owner_id]


# --- Склады ---

## Все готовые базы фракции по времени постройки: первая — главная.
func get_storages(owner_id: int) -> Array[Building]:
	var result: Array[Building] = []
	result.assign(_storages.get(owner_id, []))
	return result


func get_warehouses(owner_id: int) -> Array[Building]:
	var result: Array[Building] = []
	result.assign(_warehouses.get(owner_id, []))
	return result


## Сколько ресурса лежит на базе: общий счёт минус то, что на складах.
func get_base_stock(owner_id: int, res_id: String) -> int:
	var amount: int = get_store(owner_id).get_amount(res_id)
	for wh: Building in _warehouses.get(owner_id, []):
		amount -= wh.stock.get(res_id, 0)
	return maxi(0, amount)


## Сколько ещё влезет на склад с учётом того, что уже несут.
func get_warehouse_room(wh: Building, res_id: String) -> int:
	return wh.def.warehouse_capacity - wh.stock.get(res_id, 0) - wh.stock_incoming.get(res_id, 0)


## Склад принимает ресурс (флажок в меню) — через GameCommands.
func set_warehouse_accepts(wh: Building, res_id: String, on: bool) -> void:
	wh.accepts[res_id] = on
	building_changed.emit(wh)


## Положить на склад (ресурс уже добавлен в общий счёт).
func add_to_warehouse(wh: Building, res_id: String, amount: int) -> void:
	wh.stock[res_id] = wh.stock.get(res_id, 0) + amount
	building_changed.emit(wh)


## Взять со склада и из общего счёта.
func take_from_warehouse(wh: Building, res_id: String, amount: int) -> void:
	wh.stock[res_id] = maxi(0, wh.stock.get(res_id, 0) - amount)
	var cost: Dictionary[String, int] = {res_id: amount}
	get_store(wh.owner_id).spend(cost)
	building_changed.emit(wh)


## На складах не может лежать больше общего счёта: лишнее снимаем со складов по порядку.
func _clamp_warehouses(owner_id: int) -> void:
	var list: Array = _warehouses.get(owner_id, [])
	if list.is_empty() or _loading:
		return
	var store: ResourceStore = get_store(owner_id)
	for res_id: String in GameData.resource_ids:
		var excess: int = -store.get_amount(res_id)
		for wh: Building in list:
			excess += wh.stock.get(res_id, 0)
		for wh: Building in list:
			if excess <= 0:
				break
			var take: int = mini(excess, wh.stock.get(res_id, 0))
			if take > 0:
				wh.stock[res_id] -= take
				excess -= take
				building_changed.emit(wh)


## Склад исчез — его запас пропадает из общего счёта.
func _lose_warehouse_stock(wh: Building) -> void:
	var lost: Dictionary[String, int] = {}
	for res_id: String in wh.stock:
		if wh.stock[res_id] > 0:
			lost[res_id] = wh.stock[res_id]
	wh.stock.clear()
	_warehouses.get(wh.owner_id, []).erase(wh)
	if not lost.is_empty():
		get_store(wh.owner_id).spend(lost)


## Можно ли поставить здание сюда по месту (без учёта ресурсов). "" — можно, иначе причина.
## allow_neutral — можно и на ничьей земле (распаковка мобильной базы), но не на чужой.
func check_position(owner_id: int, def: BuildingDef, origin: Vector2i, rotated: bool = false,
		allow_neutral: bool = false) -> String:
	var size: Vector2i = def.get_size(rotated)
	for cell: Vector2i in Building.footprint_cells(size, origin):
		if not is_in_bounds(cell):
			return "За краем карты"
		if _occupied.has(cell):
			return "Клетка занята"
		if _deposit_ids.has(cell):
			return "Здесь %s" % GameData.get_deposit(_deposit_ids[cell]).display_name.to_lower()
		if _obstacles.has(cell):
			return "Здесь %s" % GameData.obstacle_name(_obstacles[cell]).to_lower()
		var territory: int = get_territory_owner(cell)
		if territory != owner_id and not (allow_neutral and territory == NO_OWNER):
			return "Чужая территория" if allow_neutral else "Не ваша территория"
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
	b.hp = b.get_max_hp()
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
	if b.def.warehouse_capacity > 0:
		if not _warehouses.has(b.owner_id):
			_warehouses[b.owner_id] = []
		_warehouses[b.owner_id].append(b)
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


## Враги ли две фракции: разные команды из настроек партии. Без настроек (тесты) — все против всех.
func is_enemy(a: int, b: int) -> bool:
	if a == b or a == NO_OWNER or b == NO_OWNER:
		return false
	if match_settings == null:
		return true
	return match_settings.team_of(a) != match_settings.team_of(b)


## Урон зданию. База (capturable) не опускается ниже 1 HP; остальные при 0 разрушаются.
## Возвращает true, если здание разрушено.
func damage_building(b: Building, amount: int) -> bool:
	if not has_building(b):
		return false
	# Заграждение с уровнем гасит часть каждого удара, но не меньше 1 урона.
	amount = maxi(1, amount - b.def.get_damage_block(b.level))
	# Готовую базу только сбивают до 1 HP (её захватывают); стройку и распаковку можно разрушить.
	if b.def.capturable and b.constructed:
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
	var mains_before: Dictionary = _snapshot_mains()
	for b: Building in list:
		var old_owner: int = b.owner_id
		if old_owner == new_owner:
			continue
		if _storages.has(old_owner):
			_storages[old_owner].erase(b)
		# Захваченный склад переходит вместе с запасом.
		var moved: Dictionary[String, int] = {}
		if b.constructed and b.def.warehouse_capacity > 0:
			moved = b.stock.duplicate()
			_lose_warehouse_stock(b)
			b.stock_incoming.clear()
		b.owner_id = new_owner
		# Захваченное здание бросает исследование (его оплатил прежний владелец).
		if b.research_id != "":
			b.research_id = ""
			b.research_elapsed = 0.0
			_researching.erase(b)
		if b.constructed and b.def.warehouse_capacity > 0:
			if not _warehouses.has(new_owner):
				_warehouses[new_owner] = []
			_warehouses[new_owner].append(b)
			for res_id: String in moved:
				get_store(new_owner).add(res_id, moved[res_id])
				b.stock[res_id] = moved[res_id]
		if b.constructed and b.def.is_storage:
			if not _storages.has(new_owner):
				_storages[new_owner] = []
			_storages[new_owner].append(b)
		building_owner_changed.emit(b, old_owner)
		building_changed.emit(b)
	_rebuild_territory()
	_emit_main_changes(mains_before)


## Главные базы фракций сейчас: owner_id -> Building.
func _snapshot_mains() -> Dictionary:
	var result: Dictionary = {}
	for owner_id: int in _storages:
		result[owner_id] = get_storage(owner_id)
	return result


## Главная база сменилась, только если прежняя главная пропала (не когда появилась первая).
## Новая главная — следующая по времени постройки (порядок в _storages).
func _emit_main_changes(before: Dictionary) -> void:
	for owner_id: int in before:
		var old_main: Building = before[owner_id]
		var new_main: Building = get_storage(owner_id)
		if old_main != null and old_main != new_main:
			main_base_changed.emit(owner_id, old_main, new_main)


## Убрать здание: освободить клетки, снять со складов и строек, пересчитать территорию.
## Снаружи — через GameCommands (снос) или бой/экономику (разрушение).
func remove_building(b: Building) -> void:
	if not has_building(b):
		return
	var mains_before: Dictionary = _snapshot_mains()
	_buildings.erase(b.id)
	_sites.erase(b)
	_upgrading.erase(b)
	_repairing.erase(b)
	_researching.erase(b)
	if _storages.has(b.owner_id):
		_storages[b.owner_id].erase(b)
	if b.def.warehouse_capacity > 0:
		_lose_warehouse_stock(b)
	for cell: Vector2i in b.get_cells():
		_occupied.erase(cell)
		passability_changed.emit(cell, is_passable(cell))
	if b.constructed and b.def.territory_radius > 0.0:
		_rebuild_territory()
	building_removed.emit(b)
	_emit_main_changes(mains_before)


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


func add_match_stat(owner_id: int, key: String, amount: int = 1) -> void:
	if owner_id == NO_OWNER or amount == 0:
		return
	if not match_stats.has(owner_id):
		match_stats[owner_id] = {}
	match_stats[owner_id][key] = int(match_stats[owner_id].get(key, 0)) + amount


func get_match_stat(owner_id: int, key: String) -> int:
	return int(match_stats.get(owner_id, {}).get(key, 0))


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
			"stock": b.stock, "accepts": b.accepts,
			"build_time_override": b.build_time_override, "unpacking": b.unpacking,
			"urgent": b.urgent, "research_id": b.research_id, "research_elapsed": b.research_elapsed,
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
	# Порядок баз (по времени постройки или захвата): первая — главная. id не годится —
	# захваченная база старше по id, чем колония, построенная раньше захвата.
	var storage_order: Dictionary = {}
	for owner_id: int in _storages:
		var ids_order: Array = []
		for b: Building in _storages[owner_id]:
			ids_order.append(b.id)
		storage_order[str(owner_id)] = ids_order
	return {"buildings": buildings, "stores": stores, "priorities": priorities, "hungry": hungry,
		"storage_order": storage_order, "play_time": play_time, "match_stats": _stats_to_save(),
		"research": _research_to_save()}


func _research_to_save() -> Dictionary:
	var result: Dictionary = {}
	for owner_id: int in _research_done:
		result[str(owner_id)] = _research_done[owner_id].duplicate()
	return result


func _stats_to_save() -> Dictionary:
	var result: Dictionary = {}
	for owner_id: int in match_stats:
		result[str(owner_id)] = match_stats[owner_id].duplicate()
	return result


## Восстановить мир. Здания ставятся обычным путём (с сигналами — системы сами их подхватят),
## потом поверх записываются сохранённые поля. Возвращает: старый id -> новое здание.
func load_state(data: Dictionary) -> Dictionary:
	_loading = true
	play_time = float(data.get("play_time", 0.0))
	# Исследования — до зданий: от них зависит наибольшее HP.
	_research_done.clear()
	_researching.clear()
	FactionMods.reset()
	var saved_research: Dictionary = data.get("research", {})
	for key: String in saved_research:
		var ids: Array = []
		for research_id: Variant in saved_research[key]:
			ids.append(str(research_id))
		_research_done[int(key)] = ids
		_recompute_mods(int(key))
	match_stats.clear()
	var saved_stats: Dictionary = data.get("match_stats", {})
	for key: String in saved_stats:
		var counts: Dictionary = {}
		for stat: String in saved_stats[key]:
			counts[stat] = int(saved_stats[key][stat])
		match_stats[int(key)] = counts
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
		b.build_time_override = float(bd.get("build_time_override", 0))
		b.unpacking = bool(bd.get("unpacking", false))
		b.urgent = bool(bd.get("urgent", false))
		var stock: Dictionary = bd.get("stock", {})
		for res_id: String in stock:
			b.stock[res_id] = int(stock[res_id])
		var accepts: Dictionary = bd.get("accepts", {})
		for res_id: String in accepts:
			b.accepts[res_id] = bool(accepts[res_id])
		if bool(bd.get("upgrading", false)):
			start_upgrade(b)
			b.upgrade_elapsed = float(bd.get("upgrade_elapsed", 0))
		var research_id: String = str(bd.get("research_id", ""))
		if research_id != "" and GameData.get_research(research_id) != null:
			start_research(b, research_id)
			b.research_elapsed = float(bd.get("research_elapsed", 0))
		building_changed.emit(b)
	var stores: Dictionary = data.get("stores", {})
	for key: String in stores:
		var store: ResourceStore = get_store(int(key))
		var amounts: Dictionary = stores[key]
		for res_id: String in amounts:
			store.add(res_id, int(amounts[res_id]) - store.get_amount(res_id))
	_loading = false
	var storage_order: Dictionary = data.get("storage_order", {})
	for key: String in storage_order:
		var ordered: Array = []
		for old_id: Variant in storage_order[key]:
			var b: Building = id_map.get(int(old_id))
			if b != null and _storages.get(b.owner_id, []).has(b):
				ordered.append(b)
		for b: Building in _storages.get(int(key), []):
			if not ordered.has(b):
				ordered.append(b)  # на всякий случай: база, которой нет в списке, — в конец
		_storages[int(key)] = ordered
	for owner_id: int in _warehouses:
		_clamp_warehouses(owner_id)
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
