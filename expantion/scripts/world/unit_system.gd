class_name UnitSystem
extends Node
## Боевые юниты: найм в казармах, лимит армии, движение по приказу.
## Юниты — данные (Unit), рисует их UnitsView. Менять снаружи — через GameCommands.
## Всё на игровом времени: GameTime.scaled(delta).

## Юнит появился или исчез (для счётчика армии и выделения).
signal units_changed
signal unit_removed(unit: Unit)

## Насколько далеко от казармы искать свободную клетку для нового солдата.
const SPAWN_SEARCH_RADIUS: int = 4
## Сколько клеток максимум перебрать, расставляя отряд вокруг точки приказа.
const FORMATION_SEARCH_LIMIT: int = 400

var _world: WorldState
var _pathfinder: Pathfinder
var _economy: EconomySystem
var _population: PopulationSystem = null
## Надпись у казармы, когда солдат готов, а свободного жителя нет.
const NO_RESIDENTS: String = "нет свободных жителей"
var _units: Array[Unit] = []
var _next_id: int = 1
## Готовые здания, где нанимают юнитов (казармы).
var _barracks: Array[Building] = []
## Мобильная база: время распаковки и стартовые здания колонии (game_config mcv).
var _unpack_time: float = 240.0
var _unpack_buildings: Array = []
## Насколько далеко от задуманного места искать клетку для здания колонии.
const UNPACK_SEARCH_RADIUS: int = 5


## Жители: солдат армии — это житель, он уходит из дома, когда готов.
func set_population(population: PopulationSystem) -> void:
	_population = population


func setup(world: WorldState, pathfinder: Pathfinder, economy: EconomySystem) -> void:
	_world = world
	_pathfinder = pathfinder
	_economy = economy
	_unpack_time = Config.get_float("mcv/unpack_time", _unpack_time)
	_unpack_buildings = Config.get_value("mcv/buildings", [])
	_world.building_completed.connect(_on_building_completed)
	_world.building_removed.connect(_on_building_removed)
	_world.building_owner_changed.connect(func(b: Building, old_owner: int) -> void:
		_refund_queue(b, old_owner))
	_world.research_added.connect(_on_research_added)


## Изучено исследование: техника фракции получает прибавку HP вместе с потолком.
## research_id нужен, чтобы узнать прибавку именно этого исследования.
func _on_research_added(owner_id: int, research_id: String) -> void:
	var r: ResearchDef = GameData.get_research(research_id)
	if r == null or not r.effects.has("vehicle_hp_pct"):
		return
	var add_share: float = r.effects["vehicle_hp_pct"] / 100.0
	for u: Unit in _units:
		if u.owner_id == owner_id and u.def.vehicle:
			u.hp = clampi(u.hp + roundi(u.def.hp * add_share), 1, u.get_max_hp())
	units_changed.emit()


func get_units() -> Array[Unit]:
	return _units


# --- Лимит армии ---

## Лимит: сумма вместимости готовых казарм фракции (казарма — 8, растёт с её уровнем и уровнем базы).
func get_army_limit(owner_id: int) -> int:
	var limit: int = 0
	var base_level: int = _world.get_main_base_level(owner_id)
	for b: Building in _barracks:
		if b.owner_id == owner_id:
			limit += b.def.get_army_capacity(b.level, base_level)
	return limit


## Сколько юнитов армии (без машин вроде мобильной базы).
func get_army_size(owner_id: int) -> int:
	var n: int = 0
	for u: Unit in _units:
		if u.owner_id == owner_id and u.def.army:
			n += 1
	return n


## Сколько солдат фракции стоит в очередях найма.
func get_queued(owner_id: int) -> int:
	var n: int = 0
	for b: Building in _barracks:
		if b.owner_id == owner_id:
			for unit_id: String in b.train_queue:
				if GameData.get_unit(unit_id).army:
					n += 1
	return n


## Можно ли поставить юнита в очередь (без проверки цены). "" — можно.
func check_train(owner_id: int, b: Building, unit_id: String) -> String:
	if b == null or not _world.has_building(b) or b.owner_id != owner_id or not b.constructed:
		return "Здесь нельзя нанимать"
	if not b.def.trains.has(unit_id):
		return "Здесь такого не нанимают"
	var need_level: int = GameData.get_unit(unit_id).requires_level
	if b.level < need_level:
		return "Нужна %s ур. %d" % [b.def.display_name.to_lower(), need_level]
	if GameData.get_unit(unit_id).army and get_army_size(owner_id) + get_queued(owner_id) >= get_army_limit(owner_id):
		return "Армия заполнена: нужны ещё казармы"
	return ""


## Только для GameCommands: цена уже списана.
func enqueue(b: Building, unit_id: String) -> void:
	b.train_queue.append(unit_id)
	_world.notify_building_changed(b)
	units_changed.emit()


## Только для GameCommands: убрать последнего из очереди. Возвращает его id или "".
func dequeue_last(b: Building) -> String:
	if b.train_queue.is_empty():
		return ""
	var unit_id: String = b.train_queue.pop_back()
	if b.train_queue.is_empty():
		b.train_elapsed = 0.0
		_set_train_status(b, "")
	_world.notify_building_changed(b)
	units_changed.emit()
	return unit_id


## Доля готовности первого в очереди (0..1).
func get_train_progress(b: Building) -> float:
	if b.train_queue.is_empty():
		return 0.0
	var def: UnitDef = GameData.get_unit(b.train_queue[0])
	return clampf(b.train_elapsed / def.train_time, 0.0, 1.0) if def.train_time > 0.0 else 1.0


## Нанимает, только пока на месте рабочие (казарма — ровно 2) и есть энергия.
## Если у здания рабочие — не операторы найма (у базы это носильщики), рабочие для найма не нужны.
func can_train_now(b: Building) -> bool:
	var staffed: bool = Worker.kind_for(b.def) != Worker.Kind.OPERATOR or _economy.has_operator_on_duty(b)
	return b.constructed and staffed and (not b.def.needs_power or b.powered)


# --- Приказы ---

## Отряд идёт к клетке: каждому — своя свободная клетка рядом с точкой приказа.
func move_units(units: Array[Unit], goal: Vector2i) -> void:
	for u: Unit in units:
		u.target_unit = null
		u.target_building = null
		u.hold_left = 0.0  # стоял и стрелял — сразу уходит
	var slots: Array[Vector2i] = _formation_cells(goal, units.size())
	for u: Unit in units:
		if slots.is_empty():
			break
		# Ближайшая к юниту свободная клетка из оставшихся.
		var best: int = 0
		for i: int in range(1, slots.size()):
			if u.pos.distance_squared_to(Vector2(slots[i])) < u.pos.distance_squared_to(Vector2(slots[best])):
				best = i
		var cell: Vector2i = slots[best]
		slots.remove_at(best)
		u.marching = _send(u, cell)


## Проходимые клетки вокруг goal (по расширяющейся волне), не больше count.
## Волна идёт только по проходимым клеткам — иначе отряд получил бы клетки в «карманах» за лесом.
func _formation_cells(goal: Vector2i, count: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var queue: Array[Vector2i] = [goal]
	var seen: Dictionary[Vector2i, bool] = {goal: true}
	var checked: int = 0
	while not queue.is_empty() and result.size() < count and checked < FORMATION_SEARCH_LIMIT:
		var cell: Vector2i = queue.pop_front()
		checked += 1
		if _pathfinder.is_walkable(cell):
			result.append(cell)
		var walkable: bool = _pathfinder.is_walkable(cell)
		if not walkable and cell != goal and not result.is_empty():
			continue  # сквозь препятствие не расширяемся (кроме самой цели: она может быть зданием)
		for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = cell + offset
			if not seen.has(next) and _world.is_in_bounds(next):
				seen[next] = true
				queue.append(next)
	return result


## Приказ атаковать: юниты сами подойдут на дальность выстрела (это делает CombatSystem).
func attack(units: Array[Unit], target_unit: Unit, target_building: Building) -> void:
	for u: Unit in units:
		u.target_unit = target_unit
		u.target_building = target_building


## Идти к цели: к клетке (юнит-цель) или к соседней с ней (здание). false — не дойти.
func chase(u: Unit, goal: Vector2i, to_adjacent: bool) -> bool:
	u.marching = false
	if not to_adjacent or u.def.air:
		return _send(u, goal)
	var full: Array[Vector2i] = _pathfinder.find_path_to_adjacent(u.get_cell(), goal)
	if full.is_empty():
		u.moving = false
		return false
	u.path.clear()
	for i: int in range(1, full.size()):
		u.path.append(full[i])
	u.goal_cell = full[full.size() - 1]
	u.moving = true
	return true


## Идти к зданию — к той его стороне, к которой есть путь.
func chase_building(u: Unit, b: Building) -> bool:
	if u.def.air:
		return _fly(u, b.get_nearest_cell(u.get_cell()))  # летит прямо над зданием
	for cell: Vector2i in _pathfinder.building_targets(b, u.get_cell()):
		if chase(u, cell, true):
			return true
	return false


# --- Мобильная база ---

## Где встанет база при распаковке: 3×3 с центром в клетке машины.
func get_deploy_origin(u: Unit) -> Vector2i:
	var size: Vector2i = GameData.get_building("base").size
	@warning_ignore("integer_division")
	return u.get_cell() - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)


## Можно ли развернуть машину здесь. "" — можно.
func check_deploy(owner_id: int, u: Unit) -> String:
	if u == null or u.dead or u.owner_id != owner_id or not _units.has(u):
		return "Нет машины"
	if not u.def.deploys:
		return "Этот юнит не разворачивается"
	return _world.check_position(owner_id, GameData.get_building("base"), get_deploy_origin(u), false, true)


## Только для GameCommands: машина исчезает, на её месте 4 минуты идёт распаковка базы.
func deploy(u: Unit) -> void:
	var origin: Vector2i = get_deploy_origin(u)
	var owner_id: int = u.owner_id
	remove_unit(u)
	var b: Building = _world.add_building(owner_id, GameData.get_building("base"), origin)
	b.build_time_override = _unpack_time
	b.unpacking = true
	_world.notify_building_changed(b)


## База распакована (её территория уже есть): рядом ставятся готовые стартовые здания колонии.
## Задуманное место занято — берём ближайшее свободное в своей территории.
func _finish_unpacking(base: Building) -> void:
	base.unpacking = false
	var center: Vector2i = Vector2i(base.get_center().round())
	for entry: Dictionary in _unpack_buildings:
		var def: BuildingDef = GameData.get_building(str(entry.get("id", "")))
		if def == null:
			continue
		var offset: Array = entry.get("offset", [0, 0])
		var spot: Vector2i = _find_colony_spot(base.owner_id, def, center + Vector2i(int(offset[0]), int(offset[1])))
		if spot != Vector2i(-1, -1):
			_world.add_building(base.owner_id, def, spot, true)


func _find_colony_spot(owner_id: int, def: BuildingDef, near: Vector2i) -> Vector2i:
	for r: int in UNPACK_SEARCH_RADIUS + 1:
		for y: int in range(near.y - r, near.y + r + 1):
			for x: int in range(near.x - r, near.x + r + 1):
				if maxi(absi(x - near.x), absi(y - near.y)) != r:
					continue  # только кольцо радиуса r: ближние клетки уже проверены
				if _world.check_position(owner_id, def, Vector2i(x, y)) == "":
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func stop(u: Unit) -> void:
	u.path.clear()
	u.moving = false
	u.marching = false


## Ближайший к точке (в клетках) юнит, для которого filter(u) == true, или null.
func unit_at(cell_pos: Vector2, radius: float, filter: Callable) -> Unit:
	var best: Unit = null
	var best_d: float = radius * radius
	for u: Unit in _units:
		var d: float = u.pos.distance_squared_to(cell_pos)
		if d <= best_d and filter.call(u):
			best_d = d
			best = u
	return best


func _send(u: Unit, goal: Vector2i) -> bool:
	if u.def.air:
		return _fly(u, goal)
	var full: Array[Vector2i] = _pathfinder.find_path(u.get_cell(), goal)
	if full.is_empty():
		u.moving = false
		return false
	u.path.clear()
	for i: int in range(1, full.size()):
		u.path.append(full[i])
	u.goal_cell = goal
	u.moving = true
	return true


## Авиация летит по прямой в клетку: поиск пути ей не нужен.
func _fly(u: Unit, goal: Vector2i) -> bool:
	if not _world.is_in_bounds(goal):
		u.moving = false
		return false
	u.path.clear()
	u.path.append(goal)
	u.goal_cell = goal
	u.moving = true
	return true


# --- Игровое время ---

func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	_update_training(dt)
	for u: Unit in _units:
		if u.hold_left > 0.0:
			u.hold_left = maxf(0.0, u.hold_left - dt)  # стреляет — стоит
		elif u.moving:
			_move(u, dt)


func _update_training(dt: float) -> void:
	for b: Building in _barracks:
		if b.train_queue.is_empty() or not can_train_now(b):
			continue
		var def: UnitDef = GameData.get_unit(b.train_queue[0])
		b.train_elapsed += dt
		if b.train_elapsed >= def.train_time:
			b.train_elapsed = def.train_time
			var cell: Vector2i = _find_spawn_cell(b)
			if cell == Vector2i(-1, -1):
				continue  # вокруг всё занято — подождём
			# Солдат армии — это свободный житель. Нет свободных — найм ждёт.
			if def.army and _population != null and not _population.take_idle_resident(b.owner_id):
				_set_train_status(b, NO_RESIDENTS)
				continue
			_set_train_status(b, "")
			b.train_queue.pop_front()
			b.train_elapsed = 0.0
			spawn(b.owner_id, def, cell)
		_world.notify_building_changed(b)


func _set_train_status(b: Building, text: String) -> void:
	if b.status != text:
		b.status = text
		_world.notify_building_changed(b)


func spawn(owner_id: int, def: UnitDef, cell: Vector2i) -> Unit:
	var u: Unit = Unit.new()
	u.id = _next_id
	_next_id += 1
	u.def = def
	u.owner_id = owner_id
	u.hp = u.get_max_hp()
	u.pos = Vector2(cell)
	_units.append(u)
	units_changed.emit()
	return u


func remove_unit(u: Unit) -> void:
	u.dead = true
	_units.erase(u)
	unit_removed.emit(u)
	units_changed.emit()


## Свободная клетка рядом с казармой: ближайшая проходимая в квадрате вокруг неё.
func _find_spawn_cell(b: Building) -> Vector2i:
	var rect: Rect2i = b.get_rect()
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = INF
	var center: Vector2 = b.get_center()
	for y: int in range(rect.position.y - SPAWN_SEARCH_RADIUS, rect.end.y + SPAWN_SEARCH_RADIUS):
		for x: int in range(rect.position.x - SPAWN_SEARCH_RADIUS, rect.end.x + SPAWN_SEARCH_RADIUS):
			var cell: Vector2i = Vector2i(x, y)
			if not _pathfinder.is_walkable(cell):
				continue
			var d: float = Vector2(cell).distance_squared_to(center)
			if d < best_d:
				best_d = d
				best = cell
	return best


func _move(u: Unit, dt: float) -> void:
	var budget: float = u.def.speed * dt
	while budget > 0.0 and not u.path.is_empty():
		var next: Vector2i = u.path[0]
		if not u.def.air and not _pathfinder.is_walkable(next):
			# Дорогу перегородили — строим путь заново (раз за кадр).
			_send(u, u.goal_cell)
			return
		var target: Vector2 = Vector2(next)
		var dist: float = u.pos.distance_to(target)
		if dist <= budget:
			u.pos = target
			u.path.remove_at(0)
			budget -= dist
		else:
			u.pos += (target - u.pos) / dist * budget
			budget = 0.0
	if u.path.is_empty():
		u.moving = false
		u.marching = false


# --- Казармы ---

func _on_building_completed(b: Building) -> void:
	if b.unpacking:
		_finish_unpacking(b)
	if not b.def.trains.is_empty():
		_barracks.append(b)
		units_changed.emit()


## Казарма исчезла: очередь пропадает, цена возвращается на склад целиком.
func _on_building_removed(b: Building) -> void:
	if not _barracks.has(b):
		return
	_barracks.erase(b)
	_refund_queue(b, b.owner_id)


## Очередь найма пропадает, цена возвращается фракции owner_id целиком.
func _refund_queue(b: Building, owner_id: int) -> void:
	if b.train_queue.is_empty():
		return
	var store: ResourceStore = _world.get_store(owner_id)
	for unit_id: String in b.train_queue:
		var def: UnitDef = GameData.get_unit(unit_id)
		for res_id: String in def.cost:
			store.add(res_id, def.cost[res_id])
	b.train_queue.clear()
	b.train_elapsed = 0.0
	units_changed.emit()


# --- Сохранение ---

func save_state() -> Dictionary:
	var units: Array = []
	for u: Unit in _units:
		units.append({"def": u.def.id, "owner": u.owner_id, "hp": u.hp, "pos": [u.pos.x, u.pos.y],
			"goal": SaveGame.v2i_to_arr(u.goal_cell), "moving": u.moving, "marching": u.marching})
	return {"units": units}


func load_state(data: Dictionary) -> void:
	for ud: Dictionary in data.get("units", []):
		var def: UnitDef = GameData.get_unit(str(ud["def"]))
		if def == null:
			continue
		var u: Unit = spawn(int(ud["owner"]), def, Vector2i.ZERO)
		u.hp = int(ud.get("hp", def.hp))
		var pos: Array = ud["pos"]
		u.pos = Vector2(float(pos[0]), float(pos[1]))
		if bool(ud.get("moving", false)):
			_send(u, SaveGame.arr_to_v2i(ud["goal"]))
			u.marching = u.moving and bool(ud.get("marching", false))
