class_name AIController
extends Node
## ИИ одной фракции: экономика (этап 7.3). Думает раз в think_interval игровых секунд, а не каждый кадр.
## Мир только читает; меняет его, как игрок, через GameCommands.
##
## Решение за один «ход мысли»:
## 1) новым складам — что принимать;
## 2) если строек уже max_sites — ждём;
## 3) следующая цель: первый невыполненный шаг порядка застройки (data/ai.json),
##    после списка — ферма, когда ферм мало для числа жителей (или голод), и дом, когда дома полны, а рук не хватает;
## 4) ресурсов не хватает (с учётом заложенных строек) — ждём; иначе ищем место и ставим.
##    Места нет из-за энергии — ставим энергостанцию; нет залежи — дом в её сторону (расширение земли).

const STATION_ID: String = "power_station"
const HOUSE_ID: String = "house"
const FARM_ID: String = "farm"

var owner_id: int = 0
## Последнее решение — для отладки и тестов: «build farm», «wait», «expand power»...
var last_action: String = ""

var _world: WorldState
var _commands: GameCommands
var _population: PopulationSystem
var _think_interval: float = 2.0
var _max_sites: int = 1
var _timer: float = 0.0
## Клетки своей территории; пересобираются, когда территория изменилась.
var _cells: Array[Vector2i] = []
var _cells_dirty: bool = true
## Цели, для которых не нашлось ни места, ни способа расшириться. Сбрасываются при изменении территории.
var _blocked: Dictionary[String, bool] = {}
## Центр последнего подходящего места без энергии — туда ставим новую станцию.
var _unpowered_spot: Vector2 = Vector2.INF


## start_delay — сдвиг первого решения, чтобы ИИ разных фракций не думали в один кадр.
func setup(id: int, world: WorldState, commands: GameCommands, population: PopulationSystem,
		difficulty_id: String, start_delay: float) -> void:
	owner_id = id
	_world = world
	_commands = commands
	_population = population
	var diff: Dictionary = GameData.get_difficulty(difficulty_id)
	_think_interval = float(diff.get("think_interval", 2.0))
	_max_sites = int(diff.get("max_sites", 1))
	_timer = start_delay
	_world.territory_changed.connect(func() -> void:
		_cells_dirty = true
		_blocked.clear())


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = _think_interval
	think()


func think() -> void:
	if _world.get_storage(owner_id) == null:
		last_action = "no base"
		return
	_setup_warehouses()
	if _count_sites() >= _max_sites:
		last_action = "busy"
		return
	var goal: String = _next_goal()
	if goal == "":
		last_action = "idle"
		return
	_try_build(goal)


# --- Цель ---

func _next_goal() -> String:
	var counts: Dictionary[String, int] = _count_buildings()
	for step: Dictionary in GameData.ai_economy.get("build_order", []):
		var def_id: String = str(step["building"])
		if not _blocked.has(def_id) and counts.get(def_id, 0) < int(step["count"]):
			return def_id
	var stats: Dictionary = _population.get_stats(owner_id)
	var per_farm: int = maxi(1, int(GameData.ai_economy.get("residents_per_farm", 30)))
	var farms_needed: int = ceili(float(stats["total"]) / per_farm)
	if (counts.get(FARM_ID, 0) < farms_needed or _world.is_hungry(owner_id)) and _count_sites(FARM_ID) == 0 \
			and not _blocked.has(FARM_ID):
		return FARM_ID
	# Дом нужен, когда дома заполнены, а рук не хватает (иначе дома и так растут или люди лишние).
	var houses_full: bool = int(stats["total"]) >= int(stats["limit"])
	if houses_full and not _population.has_enough_idle(owner_id) and counts.get(HOUSE_ID, 0) < _max_houses() \
			and not _blocked.has(HOUSE_ID):
		return HOUSE_ID
	return ""


func _try_build(def_id: String) -> void:
	var def: BuildingDef = GameData.get_building(def_id)
	if def == null:
		_blocked[def_id] = true
		return
	if not _can_afford(def):
		last_action = "wait " + def_id
		return
	var target: Vector2 = _main_center()
	if def.required_deposit != "":
		var dep: Vector2i = _deposit_in_territory(def)
		if dep == Vector2i(-1, -1):
			_expand_to_deposit(def)
			return
		target = Vector2(dep)
	var spot: Dictionary = _find_spot(def, target)
	if not spot.is_empty():
		_place(def, spot)
	elif _unpowered_spot != Vector2.INF:
		_expand_power(_unpowered_spot)
	elif def.required_deposit != "":
		_expand_to_deposit(def)
	else:
		_blocked[def_id] = true
		last_action = "blocked " + def_id


func _place(def: BuildingDef, spot: Dictionary) -> void:
	var reason: String = _commands.place_building(owner_id, def.id, spot["cell"], spot["rotated"])
	last_action = ("build " + def.id) if reason == "" else ("fail %s: %s" % [def.id, reason])


## Новая энергостанция поближе к месту, которому не хватило энергии. Одна стройка станции за раз.
func _expand_power(near: Vector2) -> void:
	if _count_sites(STATION_ID) > 0:
		last_action = "wait power site"
		return
	var def: BuildingDef = GameData.get_building(STATION_ID)
	if not _can_afford(def):
		last_action = "wait " + STATION_ID
		return
	var spot: Dictionary = _find_spot(def, near)
	if spot.is_empty():
		_blocked[STATION_ID] = true
		last_action = "blocked " + STATION_ID
		return
	_place(def, spot)
	last_action = "expand power"


## Нужной залежи нет на своей земле: ставим дом как можно ближе к ближайшей ничьей залежи.
## Дом даёт территорию — земля «ползёт» к залежи.
func _expand_to_deposit(def: BuildingDef) -> void:
	var far: Vector2i = _deposit_outside(def.required_deposit)
	if far == Vector2i(-1, -1) or _count_buildings().get(HOUSE_ID, 0) >= _max_houses():
		_blocked[def.id] = true
		last_action = "blocked " + def.id
		return
	var house: BuildingDef = GameData.get_building(HOUSE_ID)
	if not _can_afford(house):
		last_action = "wait house (expand)"
		return
	var spot: Dictionary = _find_spot(house, Vector2(far))
	if not spot.is_empty():
		_place(house, spot)
		last_action = "expand to " + def.required_deposit
	elif _unpowered_spot != Vector2.INF:
		_expand_power(_unpowered_spot)
	else:
		_blocked[def.id] = true
		last_action = "blocked " + def.id


# --- Поиск места ---

## Лучшее место для здания: ближе всего к target, на своей земле, с проходом в клетку вокруг,
## с энергией (если нужна). {} — не нашлось; тогда _unpowered_spot — место, где не хватило только энергии.
func _find_spot(def: BuildingDef, target: Vector2) -> Dictionary:
	_unpowered_spot = Vector2.INF
	var cells: Array[Vector2i] = _territory_cells().duplicate()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a).distance_squared_to(target) < Vector2(b).distance_squared_to(target))
	var rotations: Array[bool] = [false]
	if def.size.x != def.size.y:
		rotations.append(true)
	var stations: Array[Building] = _stations()
	for cell: Vector2i in cells:
		for rotated: bool in rotations:
			if not _has_clearance(def, cell, rotated):
				continue
			if _commands.check_place_building(owner_id, def.id, cell, rotated) != "":
				continue
			var center: Vector2 = Building.footprint_center(def.get_size(rotated), cell)
			if def.needs_power and not _is_powered_at(center, stations):
				if _unpowered_spot == Vector2.INF:
					_unpowered_spot = center
				continue
			return {"cell": cell, "rotated": rotated}
	return {}


## Вокруг здания (на клетку во все стороны) нет других зданий — рабочие пройдут, ничего не замуруем.
func _has_clearance(def: BuildingDef, cell: Vector2i, rotated: bool) -> bool:
	var size: Vector2i = def.get_size(rotated)
	for y: int in range(cell.y - 1, cell.y + size.y + 1):
		for x: int in range(cell.x - 1, cell.x + size.x + 1):
			if _world.get_building_at(Vector2i(x, y)) != null:
				return false
	return true


## Станции фракции, в том числе строящиеся: место под их будущим радиусом уже можно занимать.
func _stations() -> Array[Building]:
	var result: Array[Building] = []
	for b: Building in _world.get_buildings():
		if b.owner_id == owner_id and b.def.power_radius > 0.0:
			result.append(b)
	return result


func _is_powered_at(center: Vector2, stations: Array[Building]) -> bool:
	for s: Building in stations:
		if center.distance_to(s.get_center()) <= s.def.power_radius:
			return true
	return false


func _territory_cells() -> Array[Vector2i]:
	if _cells_dirty:
		_cells.clear()
		var territory: Dictionary[Vector2i, int] = _world.get_territory()
		for cell: Vector2i in territory:
			if territory[cell] == owner_id:
				_cells.append(cell)
		_cells_dirty = false
	return _cells


## Клетка залежи для добытчика на своей земле: ближайшая к главной базе, которую ещё не обрабатывает
## такое же здание. Если все обрабатываются — просто ближайшая. (-1, -1) — нет совсем.
func _deposit_in_territory(def: BuildingDef) -> Vector2i:
	var reach: float = def.work_radius if def.work_radius > 0.0 else def.required_radius
	var existing: Array[Building] = []
	for b: Building in _world.get_buildings():
		if b.owner_id == owner_id and b.def.id == def.id:
			existing.append(b)
	var base: Vector2 = _main_center()
	var best_free: Vector2i = Vector2i(-1, -1)
	var best_any: Vector2i = Vector2i(-1, -1)
	for cell: Vector2i in _territory_cells():
		if _world.get_deposit_id(cell) != def.required_deposit:
			continue
		var d: float = Vector2(cell).distance_squared_to(base)
		if best_any.x < 0 or d < Vector2(best_any).distance_squared_to(base):
			best_any = cell
		var covered: bool = false
		for b: Building in existing:
			if Vector2(cell).distance_to(b.get_center()) <= reach:
				covered = true
				break
		if not covered and (best_free.x < 0 or d < Vector2(best_free).distance_squared_to(base)):
			best_free = cell
	return best_free if best_free.x >= 0 else best_any


## Ближайшая к главной базе ничья клетка залежи в радиусе поиска. (-1, -1) — нет.
func _deposit_outside(dep_id: String) -> Vector2i:
	var base: Vector2i = Vector2i(_main_center())
	var r: int = int(GameData.ai_economy.get("deposit_search_radius", 40))
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = 0
	for y: int in range(base.y - r, base.y + r + 1):
		for x: int in range(base.x - r, base.x + r + 1):
			var cell: Vector2i = Vector2i(x, y)
			if _world.get_deposit_id(cell) != dep_id or _world.get_territory_owner(cell) != WorldState.NO_OWNER:
				continue
			var d: int = (cell - base).length_squared()
			if best.x < 0 or d < best_d:
				best = cell
				best_d = d
	return best


# --- Подсчёты ---

func _main_center() -> Vector2:
	var main: Building = _world.get_storage(owner_id)
	return main.get_center() if main != null else Vector2.ZERO


func _max_houses() -> int:
	return int(GameData.ai_economy.get("max_houses", 20))


## Здания фракции по типам (стройки тоже).
func _count_buildings() -> Dictionary[String, int]:
	var counts: Dictionary[String, int] = {}
	for b: Building in _world.get_buildings():
		if b.owner_id == owner_id:
			counts[b.def.id] = counts.get(b.def.id, 0) + 1
	return counts


## Сколько строек ведёт фракция ("" — всех типов).
func _count_sites(def_id: String = "") -> int:
	var n: int = 0
	for b: Building in _world.get_sites():
		if b.owner_id == owner_id and (def_id == "" or b.def.id == def_id):
			n += 1
	return n


## Хватит ли ресурсов на здание после того, как довезут всё на уже заложенные стройки.
## Резерв — «цена минус доставлено»: груз в руках носильщиков уже списан, так что оценка осторожная.
func _can_afford(def: BuildingDef) -> bool:
	var reserved: Dictionary[String, int] = {}
	for b: Building in _world.get_sites():
		if b.owner_id != owner_id:
			continue
		for res_id: String in b.def.cost:
			reserved[res_id] = reserved.get(res_id, 0) + maxi(0, b.def.cost[res_id] - b.delivered.get(res_id, 0))
	var store: ResourceStore = _world.get_store(owner_id)
	for res_id: String in def.cost:
		if store.get_amount(res_id) - reserved.get(res_id, 0) < def.cost[res_id]:
			return false
	return true


## Новые склады принимают ресурсы из data/ai.json (у нового склада флажки пустые).
func _setup_warehouses() -> void:
	for wh: Building in _world.get_warehouses(owner_id):
		if wh.accepts.values().has(true):
			continue
		for res_id: Variant in GameData.ai_economy.get("warehouse_accepts", []):
			_commands.set_warehouse_accepts(owner_id, wh, str(res_id), true)
