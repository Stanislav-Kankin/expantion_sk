class_name AIController
extends Node
## ИИ одной фракции: экономика (этап 7.3), армия (7.4, AIMilitary), ремонт, улучшения и колонии (7.5, AIGrowth). Думает раз в think_interval игровых секунд, а не каждый кадр.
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
## Только для проверки «можно ли дойти» (как у рабочих); мир через него не меняется.
var _pathfinder: Pathfinder
var _military: AIMilitary = AIMilitary.new()
var _growth: AIGrowth = AIGrowth.new()
## Куда ставить текущую цель: "" — у базы (или у залежи), "front" — в сторону врага.
var _goal_place: String = ""
var _think_interval: float = 2.0
var _max_sites: int = 1
var _timer: float = 0.0
## Клетки своей территории; пересобираются, когда территория изменилась.
var _cells: Array[Vector2i] = []
var _cells_dirty: bool = true
## Цели, для которых не нашлось ни места, ни способа расшириться. Сбрасываются при изменении
## территории, но не чаще раза в blocked_retry секунд: территорию меняют все фракции, а поиск дорогой.
var _blocked: Dictionary[String, bool] = {}
var _territory_changed: bool = false
var _unblock_timer: float = 0.0
## Сколько поисков пути осталось в этом решении.
var _path_budget: int = 0
## Центр последнего подходящего места без энергии — туда ставим новую станцию.
var _unpowered_spot: Vector2 = Vector2.INF


## start_delay — сдвиг первого решения, чтобы ИИ разных фракций не думали в один кадр.
func setup(id: int, world: WorldState, commands: GameCommands, population: PopulationSystem,
		units: UnitSystem, pathfinder: Pathfinder, difficulty_id: String, start_delay: float) -> void:
	owner_id = id
	_world = world
	_commands = commands
	_population = population
	_pathfinder = pathfinder
	var diff: Dictionary = GameData.get_difficulty(difficulty_id)
	_think_interval = float(diff.get("think_interval", 2.0))
	_max_sites = int(diff.get("max_sites", 1))
	_military.setup(id, world, commands, units, diff)
	_growth.setup(self, world, commands, units, pathfinder)
	var order: Array[String] = []
	for cat: Variant in GameData.ai_military.get("job_priorities", []):
		order.append(str(cat))
	if not order.is_empty():
		_commands.set_job_priorities(owner_id, order)
	_timer = start_delay
	_world.territory_changed.connect(func() -> void:
		_cells_dirty = true
		_territory_changed = true)


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	_timer -= dt
	_unblock_timer -= dt
	if _territory_changed and _unblock_timer <= 0.0:
		_territory_changed = false
		_unblock_timer = float(GameData.ai_economy.get("blocked_retry", 10.0))
		_blocked.clear()
	if _timer > 0.0:
		return
	_timer = _think_interval
	think()


func think() -> void:
	if _world.get_storage(owner_id) == null:
		# Баз нет, но может остаться мобильная база — пусть развернётся, где стоит.
		last_action = "no base"
		_growth.drive_mcvs()
		return
	_think_economy()
	_growth.think(last_action == "idle")
	_military.savings = _growth.savings
	_military.think()


## Последнее решение роста (ремонт, улучшения, колонии) — для отладки и тестов.
func get_growth_action() -> String:
	return _growth.last_action


## Хватит ли ресурсов на цену после того, как довезут всё на заложенные стройки.
func can_afford_cost(cost: Dictionary[String, int]) -> bool:
	var reserved: Dictionary[String, int] = _reserved()
	var store: ResourceStore = _world.get_store(owner_id)
	for res_id: String in cost:
		if store.get_amount(res_id) - reserved.get(res_id, 0) < cost[res_id]:
			return false
	return true


## Последнее решение армии — для отладки и тестов.
func get_military_action() -> String:
	return _military.last_action


func _think_economy() -> void:
	_path_budget = PATH_CHECKS_PER_THINK
	_setup_warehouses()
	_demolish_stuck_extractors()
	if _count_sites() >= _max_sites:
		last_action = "busy"
		return
	var goal: String = _next_goal()
	if goal == "":
		last_action = "idle"
		return
	_try_build(goal)


# --- Цель ---

## Цель: сначала насущное (ферма, дом), потом порядок застройки.
## Шагу не хватает ресурса — ИИ ждёт его, но может строить следующие шаги, которым этот ресурс
## не нужен: дорогое здание не голодает, а остальная стройка не стоит.
func _next_goal() -> String:
	_goal_place = ""
	var counts: Dictionary[String, int] = _count_buildings()
	var stats: Dictionary = _population.get_stats(owner_id)
	var per_farm: int = maxi(1, int(GameData.ai_economy.get("residents_per_farm", 30)))
	var farms_needed: int = ceili(float(stats["total"]) / per_farm)
	if (counts.get(FARM_ID, 0) < farms_needed or _world.is_hungry(owner_id)) and _count_sites(FARM_ID) == 0 \
			and not _blocked.has(FARM_ID):
		return FARM_ID
	# Дом нужен, когда дома заполнены, а рук не хватает (иначе дома и так растут или люди лишние).
	var houses_full: bool = int(stats["total"]) >= int(stats["limit"])
	if houses_full and not _population.has_enough_idle(owner_id) and counts.get(HOUSE_ID, 0) < _max_houses() \
			and _count_sites(HOUSE_ID) == 0 and not _blocked.has(HOUSE_ID):
		return HOUSE_ID
	var waiting_for: Dictionary[String, bool] = {}
	var first_wait: String = ""
	var first_wait_place: String = ""
	for step: Dictionary in GameData.ai_economy.get("build_order", []):
		var def_id: String = str(step["building"])
		if _blocked.has(def_id) or counts.get(def_id, 0) >= int(step["count"]):
			continue
		var def: BuildingDef = GameData.get_building(def_id)
		if _lacks_income_for(def):
			continue  # нужного ресурса нет и взять негде — не ждём вечно
		var uses_awaited: bool = false
		for res_id: String in def.cost:
			if waiting_for.has(res_id):
				uses_awaited = true
		if uses_awaited:
			continue
		var missing: Array[String] = _missing_resources(def)
		if missing.is_empty():
			_goal_place = str(step.get("place", ""))
			return def_id
		if first_wait == "":
			first_wait = def_id
			first_wait_place = str(step.get("place", ""))
		for res_id: String in missing:
			waiting_for[res_id] = true
	_goal_place = first_wait_place
	return first_wait


func _try_build(def_id: String) -> void:
	var def: BuildingDef = GameData.get_building(def_id)
	if def == null:
		_blocked[def_id] = true
		return
	if not _can_afford(def):
		last_action = "wait " + def_id
		return
	var target: Vector2 = _main_center()
	if _goal_place == "front":
		target += _military.get_enemy_direction() * float(GameData.ai_military.get("front_distance", 8))
	if def.required_deposit != "":
		_try_build_extractor(def)
		return
	var spot: Dictionary = _find_spot(def, target)
	if not spot.is_empty():
		_place(def, spot)
	elif _unpowered_spot != Vector2.INF:
		_expand_power(_unpowered_spot)
	else:
		_blocked[def_id] = true
		last_action = "blocked " + def_id


## Добытчик: перебираем несколько ближайших залежей. Место нашлось — ставим; не хватило энергии —
## станция; иначе тянем землю домами к ближайшей залежи, до которой можно дотянуться.
func _try_build_extractor(def: BuildingDef) -> void:
	var targets: Array[Vector2i] = _deposit_targets(def)
	if targets.is_empty():
		_blocked[def.id] = true
		last_action = "blocked %s (нет залежи)" % def.id
		return
	var unpowered: Vector2 = Vector2.INF
	for dep: Vector2i in targets:
		# Добытчик должен стоять в required_radius от залежи — дальше искать незачем.
		var spot: Dictionary = _find_spot(def, Vector2(dep), 0.0, dep, def.required_radius + 2.0)
		if not spot.is_empty():
			_place(def, spot)
			return
		if unpowered == Vector2.INF:
			unpowered = _unpowered_spot
	if unpowered != Vector2.INF:
		_expand_power(unpowered)
		return
	for dep: Vector2i in targets:
		if _expand_to_deposit(def, Vector2(dep)):
			return
	_blocked[def.id] = true
	last_action = "blocked %s (не дотянуться)" % def.id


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


## Добытчика у залежи target не поставить: ставим дом как можно ближе к ней — дом даёт территорию,
## земля «ползёт» к залежи. Дом, который не приближает землю к залежи, не ставим.
## true — что-то сделано (дом, станция или ждём ресурсы на дом), false — к этой залежи не дотянуться.
func _expand_to_deposit(def: BuildingDef, target: Vector2) -> bool:
	if _count_buildings().get(HOUSE_ID, 0) >= _max_houses():
		return false
	var house: BuildingDef = GameData.get_building(HOUSE_ID)
	var spot: Dictionary = _find_spot(house, target, EXPAND_MIN_DISTANCE)
	if not spot.is_empty():
		var center: Vector2 = Building.footprint_center(house.get_size(spot["rotated"]), spot["cell"])
		var new_edge: float = center.distance_to(target) - house.territory_radius
		if new_edge >= _territory_distance(target) - 0.5:
			return false
		if not _can_afford(house):
			last_action = "wait house (expand)"
			return true
		_place(house, spot)
		last_action = "expand to " + def.required_deposit
		return true
	if _unpowered_spot != Vector2.INF:
		_expand_power(_unpowered_spot)
		return true
	return false


# --- Поиск места ---

## Лучшее место для здания: ближе всего к target, на своей земле, с проходом в клетку вокруг,
## с энергией (если нужна). {} — не нашлось; тогда _unpowered_spot — место, где не хватило только энергии.
## min_distance — не ближе этого к target (дом-расширение не занимает место будущего добытчика).
## keep_open — клетка (залежь), к которой после постройки должен остаться подход сбоку.
## max_distance — искать только так близко к target (0 — по всей своей земле).
func _find_spot(def: BuildingDef, target: Vector2, min_distance: float = 0.0,
		keep_open: Vector2i = Vector2i(-1, -1), max_distance: float = 0.0) -> Dictionary:
	_unpowered_spot = Vector2.INF
	var min_d2: float = min_distance * min_distance
	var max_d2: float = max_distance * max_distance
	var cells: Array[Vector2i] = []
	for cell: Vector2i in _territory_cells():
		if max_d2 <= 0.0 or Vector2(cell).distance_squared_to(target) <= max_d2:
			cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a).distance_squared_to(target) < Vector2(b).distance_squared_to(target))
	var rotations: Array[bool] = [false]
	if def.size.x != def.size.y:
		rotations.append(true)
	var stations: Array[Building] = _stations()
	for cell: Vector2i in cells:
		if min_d2 > 0.0 and Vector2(cell).distance_squared_to(target) < min_d2:
			continue
		for rotated: bool in rotations:
			if not _quick_fits(def.get_size(rotated), cell) or not _has_clearance(def, cell, rotated):
				continue
			if _commands.check_place_building(owner_id, def.id, cell, rotated) != "":
				continue
			if keep_open.x >= 0 and not _keeps_access(keep_open, def.get_size(rotated), cell):
				continue
			var center: Vector2 = Building.footprint_center(def.get_size(rotated), cell)
			if def.needs_power and not _is_powered_at(center, stations):
				if _unpowered_spot == Vector2.INF:
					_unpowered_spot = center
				continue
			return {"cell": cell, "rotated": rotated}
	return {}


## Быстрая отсечка до полной проверки места (та собирает текст причины — это дорого):
## все клетки свои, без зданий, залежей и препятствий.
func _quick_fits(size: Vector2i, origin: Vector2i) -> bool:
	for y: int in range(origin.y, origin.y + size.y):
		for x: int in range(origin.x, origin.x + size.x):
			var cell: Vector2i = Vector2i(x, y)
			if _world.get_territory_owner(cell) != owner_id or _world.get_building_at(cell) != null \
					or _world.get_deposit_id(cell) != "" or _world.get_obstacle_id(cell) != "":
				return false
	return true


## От главной базы можно дойти до клетки target и после постройки здания в origin.
func _keeps_access(target: Vector2i, size: Vector2i, origin: Vector2i) -> bool:
	var main: Building = _world.get_storage(owner_id)
	if main == null or _pathfinder == null:
		return true
	if _path_budget <= 0:
		return false  # лимит поисков пути исчерпан — попробуем в следующий раз
	_path_budget -= 1
	return _pathfinder.can_reach_with_block(main.cell, target, Rect2i(origin, size))


## Вокруг здания (на клетку во все стороны) нет других зданий — рабочие пройдут, ничего не замуруем.
## Исключение: рядом с домом 1×1 ставить можно (кроме другого дома). Дома сами стоят с проходами и
## не бывают вплотную друг к другу, поэтому стеной не встанут.
func _has_clearance(def: BuildingDef, cell: Vector2i, rotated: bool) -> bool:
	var size: Vector2i = def.get_size(rotated)
	for y: int in range(cell.y - 1, cell.y + size.y + 1):
		for x: int in range(cell.x - 1, cell.x + size.x + 1):
			var b: Building = _world.get_building_at(Vector2i(x, y))
			if b == null:
				continue
			if b.def.id == HOUSE_ID and def.id != HOUSE_ID and b.get_size() == Vector2i.ONE:
				continue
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


## Сколько поисков пути ИИ может сделать за одно решение. Неудачный поиск на большой карте обходит
## всю её достижимую часть — без лимита бывают рывки в десятки миллисекунд.
const PATH_CHECKS_PER_THINK: int = 6
## Дом-расширение не ближе стольких клеток к залежи: место рядом с ней — для добытчика.
const EXPAND_MIN_DISTANCE: float = 3.0
## Сколько залежей-кандидатов перебирать для добытчика за одно решение.
const DEPOSIT_CANDIDATES: int = 5

## Залежи для добытчика: клетки на своей или ничьей земле в радиусе поиска от главной базы,
## от ближних к дальним; сначала те, что ещё не обрабатывает такое же здание. Соседние клетки
## одного пятна не повторяются (между кандидатами не меньше 3 клеток). Добытчику залежь на своей
## земле не нужна — достаточно, чтобы она была в его радиусе.
func _deposit_targets(def: BuildingDef) -> Array[Vector2i]:
	var reach: float = def.work_radius if def.work_radius > 0.0 else def.required_radius
	var existing: Array[Building] = []
	for b: Building in _world.get_buildings():
		if b.owner_id == owner_id and b.def.id == def.id:
			existing.append(b)
	var base: Vector2i = Vector2i(_main_center())
	var r: int = int(GameData.ai_economy.get("deposit_search_radius", 40))
	var free: Array[Vector2i] = []
	var covered: Array[Vector2i] = []
	for y: int in range(base.y - r, base.y + r + 1):
		for x: int in range(base.x - r, base.x + r + 1):
			var cell: Vector2i = Vector2i(x, y)
			if _world.get_deposit_id(cell) != def.required_deposit:
				continue
			var land: int = _world.get_territory_owner(cell)
			if land != owner_id and land != WorldState.NO_OWNER:
				continue
			var is_covered: bool = false
			for b: Building in existing:
				if Vector2(cell).distance_to(b.get_center()) <= reach:
					is_covered = true
					break
			(covered if is_covered else free).append(cell)
	var by_distance: Callable = func(a: Vector2i, c: Vector2i) -> bool:
		return (a - base).length_squared() < (c - base).length_squared()
	free.sort_custom(by_distance)
	covered.sort_custom(by_distance)
	var result: Array[Vector2i] = []
	var main: Building = _world.get_storage(owner_id)
	var checked: int = 0
	for cell: Vector2i in free + covered:
		var near_other: bool = false
		for other: Vector2i in result:
			if (cell - other).length_squared() < 9:
				near_other = true
				break
		if near_other:
			continue
		# Рабочие должны дойти до залежи от базы (залежь может быть замурована камнем и зданиями).
		# Половина бюджета поисков пути — на залежи, остальное — на проверку мест.
		checked += 1
		if checked > PATH_CHECKS_PER_THINK / 2:
			break
		if main != null and _pathfinder != null:
			_path_budget -= 1
			if _pathfinder.find_path_to_adjacent(main.cell, cell).is_empty():
				continue
		result.append(cell)
		if result.size() >= DEPOSIT_CANDIDATES:
			break
	return result


## Расстояние от точки до ближайшей клетки своей земли.
func _territory_distance(target: Vector2) -> float:
	var best: float = INF
	for cell: Vector2i in _territory_cells():
		best = minf(best, Vector2(cell).distance_squared_to(target))
	return sqrt(best)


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


## Не хватает ресурса, у которого нет источника: нет ни своего добытчика, ни здания, которое его производит.
func _lacks_income_for(def: BuildingDef) -> bool:
	if def == null or _can_afford(def):
		return false
	return lacks_income_for_cost(def.cost)


## true — какого-то ресурса из цены не хватает и добыть его негде (нет добытчика или производства).
func lacks_income_for_cost(cost: Dictionary[String, int]) -> bool:
	var store: ResourceStore = _world.get_store(owner_id)
	for res_id: String in cost:
		if store.get_amount(res_id) >= cost[res_id]:
			continue
		var has_source: bool = false
		for b: Building in _world.get_buildings():
			if b.owner_id != owner_id:
				continue
			if b.def.produces == res_id or (b.def.extracts != "" \
					and GameData.get_deposit(b.def.extracts).resource == res_id):
				has_source = true
				break
		if not has_source:
			return true
	return false


## Хватит ли ресурсов на здание после того, как довезут всё на уже заложенные стройки.
## Резерв — «цена минус доставлено»: груз в руках носильщиков уже списан, так что оценка осторожная.
func _can_afford(def: BuildingDef) -> bool:
	return _missing_resources(def).is_empty()


## Каких ресурсов не хватит на здание с учётом заложенных строек.
func _missing_resources(def: BuildingDef) -> Array[String]:
	var reserved: Dictionary[String, int] = _reserved()
	var store: ResourceStore = _world.get_store(owner_id)
	var missing: Array[String] = []
	for res_id: String in def.cost:
		if store.get_amount(res_id) - reserved.get(res_id, 0) < def.cost[res_id]:
			missing.append(res_id)
	return missing


## Сколько ресурсов ещё уйдёт на заложенные стройки («цена минус доставлено»).
func _reserved() -> Dictionary[String, int]:
	var reserved: Dictionary[String, int] = {}
	for b: Building in _world.get_sites():
		if b.owner_id != owner_id:
			continue
		for res_id: String in b.def.cost:
			reserved[res_id] = reserved.get(res_id, 0) + maxi(0, b.def.cost[res_id] - b.delivered.get(res_id, 0))
	# Отложенное на мобильную базу — тоже не трогаем.
	for res_id: String in _growth.savings:
		reserved[res_id] = reserved.get(res_id, 0) + _growth.savings[res_id]
	return reserved


## Добытчик, рабочие которого не могут дойти до залежи, — сносим (как сделал бы игрок).
func _demolish_stuck_extractors() -> void:
	for b: Building in _world.get_buildings():
		if b.owner_id == owner_id and b.constructed and b.def.extracts != "" and b.status.begins_with("не пройти"):
			if _commands.demolish_building(owner_id, b) == "":
				last_action = "demolish stuck " + b.def.id
			return  # список зданий изменился


## Новые склады принимают ресурсы из data/ai.json (у нового склада флажки пустые).
func _setup_warehouses() -> void:
	for wh: Building in _world.get_warehouses(owner_id):
		if wh.accepts.values().has(true):
			continue
		for res_id: Variant in GameData.ai_economy.get("warehouse_accepts", []):
			_commands.set_warehouse_accepts(owner_id, wh, str(res_id), true)
