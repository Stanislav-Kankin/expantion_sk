class_name EconomySystem
extends Node
## Экономика на игровом времени: таймеры строек и улучшений, поведение рабочих.
## Кто где работает, решает PopulationSystem; здесь — что рабочий делает на своём месте.
## Всё считается через GameTime.scaled(delta), поэтому пауза и ускорение действуют и здесь.
##
## Носильщик (склад): стоит у склада -> находит стройку, которой нужен ресурс -> несёт -> обратно.
## Добытчик (лесопилка): ищет ближайшую залежь в радиусе -> добывает -> несёт на склад -> домой.
## Производитель (ферма): работает в здании -> несёт продукт на склад -> обратно.
## Оператор (станция): просто дежурит в здании, пока он там — станция работает.
## Мусорщик (мусоросжигатель): идёт к дому, где больше всего мусора -> забирает -> несёт на сжигание.
##
## Без энергии добытчик, производитель и мусорщик ждут у своего здания.
## При голоде все рабочие фракции ходят и работают медленнее.

## Как часто свободный рабочий ищет работу (игровые секунды). Не каждый кадр — экономим.
const IDLE_CHECK_INTERVAL: float = 0.5
## Пауза перед новой попыткой, если до цели не дойти.
const RETRY_DELAY: float = 2.0
## Сколько ближайших целей пробовать, если до первой нет пути.
const MAX_PATH_TRIES: int = 5
## «Рядом со зданием» — на соседней клетке, включая диагональ.
const NEAR_DISTANCE: float = 1.5
## Соседние клетки, куда выходит житель из дома.
const SPAWN_OFFSETS: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]
const GARBAGE: String = "garbage"

var _world: WorldState
var _pathfinder: Pathfinder
var _workers: Array[Worker] = []
var _next_worker_id: int = 1
## Залежи, к которым уже идёт добытчик: клетка -> id рабочего. Чтобы двое не шли к одной.
var _reserved_deposits: Dictionary[Vector2i, int] = {}
## Дома, к которым уже идёт мусорщик: id дома -> id рабочего.
var _reserved_houses: Dictionary[int, int] = {}
var _walk_speed: float = 2.0
var _carry_amount: int = 1
## Сколько носильщик стройки берёт из хранилища за ходку (отдельно от добытчиков).
var _build_carry_amount: int = 1
var _garbage_carry: int = 5
var _hungry_factor: float = 0.5
var _depleted_destroy_time: float = 15.0
## Скорость ремонта: HP в игровую секунду (100 HP за 5 с).
var _repair_rate: float = 20.0
## Накопленное игровое время до следующей проверки выработанных добытчиков.
var _depletion_timer: float = 0.0
const DEPLETION_CHECK_INTERVAL: float = 1.0


func setup(world: WorldState, pathfinder: Pathfinder) -> void:
	_world = world
	_pathfinder = pathfinder
	_walk_speed = Config.get_float("workers/walk_speed", _walk_speed)
	_carry_amount = Config.get_int("workers/carry_amount", _carry_amount)
	_build_carry_amount = Config.get_int("workers/build_carry_amount", _carry_amount)
	_garbage_carry = Config.get_int("garbage/collector_carry", _garbage_carry)
	_hungry_factor = Config.get_float("food/hungry_work_factor", _hungry_factor)
	_depleted_destroy_time = Config.get_float("buildings/depleted_destroy_time", _depleted_destroy_time)
	_repair_rate = Config.get_float("repair/hp_per_step", 100.0) / maxf(0.1, Config.get_float("repair/seconds_per_step", 5.0))
	_world.building_removed.connect(_on_building_removed)
	# Захваченное здание: прежние рабочие и жители уходят, новые придут от нового владельца.
	_world.building_owner_changed.connect(func(b: Building, _old: int) -> void: _on_building_removed(b))


func get_workers() -> Array[Worker]:
	return _workers


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return  # пауза
	_update_sites(dt)
	_update_upgrades(dt)
	_update_repairs(dt)
	_depletion_timer += dt
	if _depletion_timer >= DEPLETION_CHECK_INTERVAL:
		_check_depleted(_depletion_timer)
		_depletion_timer = 0.0
	for w: Worker in _workers:
		var factor: float = _hungry_factor if _world.is_hungry(w.owner_id) else 1.0
		_update_worker(w, dt * factor)


# --- Стройки и улучшения ---

func _update_sites(dt: float) -> void:
	# Копия списка: complete_building удаляет стройку из него прямо во время обхода.
	for site: Building in _world.get_sites().duplicate():
		if not site.is_fully_delivered():
			continue
		site.build_elapsed += dt
		if site.build_elapsed >= site.get_build_time():
			_world.complete_building(site)
		else:
			_world.notify_building_changed(site)


## Ремонт: HP растёт плавно, пока не кончится оплаченный объём или не наберётся максимум.
func _update_repairs(dt: float) -> void:
	for b: Building in _world.get_repairing().duplicate():
		b.repair_fraction += _repair_rate * dt
		var add: int = mini(floori(b.repair_fraction), b.repair_hp_left)
		if add <= 0:
			continue
		b.repair_fraction -= add
		var max_hp: int = b.get_max_hp()
		b.hp = mini(max_hp, b.hp + add)
		b.repair_hp_left -= add
		if b.hp >= max_hp or b.repair_hp_left <= 0:
			_world.finish_repair(b)
		else:
			_world.notify_building_changed(b)


func _update_upgrades(dt: float) -> void:
	for b: Building in _world.get_upgrading().duplicate():
		b.upgrade_elapsed += dt
		if b.upgrade_elapsed >= b.def.get_level_time(b.level + 1):
			_world.finish_upgrade(b)
		else:
			_world.notify_building_changed(b)


## Добывающее здание без единой клетки своей залежи в рабочем радиусе сносится через
## depleted_destroy_time секунд (решение автора). Ресурсы появились снова — отсчёт сбрасывается.
func _check_depleted(elapsed: float) -> void:
	for b: Building in _world.get_buildings():
		if not b.constructed or b.def.extracts == "":
			continue
		if _world.has_deposit_near(b.get_center(), b.def.work_radius, b.def.extracts):
			if b.depleted_elapsed > 0.0:
				b.depleted_elapsed = 0.0
				_world.notify_building_changed(b)
			continue
		b.depleted_limit = _depleted_destroy_time
		b.depleted_elapsed += elapsed
		if b.depleted_elapsed >= _depleted_destroy_time:
			if b.owner_id == WorldState.PLAYER_ID:
				EventBus.message_shown.emit("%s снесён: ресурсы вокруг кончились" % b.def.display_name)
			_world.remove_building(b)
		else:
			_world.notify_building_changed(b)


## Здание исчезло: его рабочие и жители (если это дом) уходят, груз возвращается на склад.
func _on_building_removed(b: Building) -> void:
	for w: Worker in _workers.duplicate():
		if w.home == b or w.house == b:
			_remove_worker(w)
	_reserved_houses.erase(b.id)


func _remove_worker(w: Worker) -> void:
	_release_reservations(w)
	if w.is_carrying() and w.carry_res != GARBAGE:
		if (w.step == Worker.Step.TO_SITE or w.step == Worker.Step.TO_PICKUP) and w.target_building != null \
				and _world.has_building(w.target_building):
			var site: Building = w.target_building
			site.incoming[w.carry_res] = site.incoming.get(w.carry_res, 0) - w.carry_amount
		_world.get_store(w.owner_id).add(w.carry_res, w.carry_amount)
	_workers.erase(w)


## Рабочий погиб (взрыв, этап 8.2): пропадает вместе с жителем его дома.
func kill_worker(w: Worker) -> void:
	var house: Building = w.house
	_remove_worker(w)
	if house != null and _world.has_building(house):
		house.residents = maxi(0, house.residents - 1)
		_world.notify_building_changed(house)


# --- Назначение рабочих (вызывает PopulationSystem) ---

## Житель из дома house выходит на работу в здание job.
func add_worker(house: Building, job: Building) -> Worker:
	var w: Worker = Worker.new()
	w.id = _next_worker_id
	_next_worker_id += 1
	w.owner_id = job.owner_id
	w.house = house
	w.pos = Vector2(house.cell)
	for offset: Vector2i in SPAWN_OFFSETS:
		if _pathfinder.is_walkable(house.cell + offset):
			w.pos = Vector2(house.cell + offset)
			break
	_workers.append(w)
	_assign(w, job)
	return w


## Можно ли сейчас перевести рабочего на другую работу (без груза, не посреди дела).
func can_reassign(w: Worker) -> bool:
	if w.is_carrying() or w.state == Worker.State.WORKING:
		return false
	return w.state == Worker.State.IDLE \
		or w.step in [Worker.Step.TO_HOME, Worker.Step.TO_DEPOSIT, Worker.Step.TO_HOUSE]


func reassign(w: Worker, job: Building) -> void:
	_release_reservations(w)
	_assign(w, job)


func count_workers_at(b: Building) -> int:
	var n: int = 0
	for w: Worker in _workers:
		if w.home == b:
			n += 1
	return n


## Дежурят ли в здании операторы в нужном числе (станции нужно не меньше job_min).
func has_operator_on_duty(b: Building) -> bool:
	var on_duty: int = 0
	for w: Worker in _workers:
		if w.home == b and w.kind == Worker.Kind.OPERATOR and w.state == Worker.State.IDLE \
				and _is_near(w, b):
			on_duty += 1
	return on_duty > 0 and on_duty >= b.def.job_min


func _assign(w: Worker, job: Building) -> void:
	w.home = job
	w.kind = Worker.kind_for(job.def)
	_go_idle(w, 0.0)
	if not _is_near(w, job) and not _send_to_building(w, job, Worker.Step.TO_HOME):
		_go_idle(w, RETRY_DELAY)


# --- Поведение рабочих ---

func _update_worker(w: Worker, dt: float) -> void:
	match w.state:
		Worker.State.IDLE:
			w.timer -= dt
			if w.timer <= 0.0:
				w.timer = IDLE_CHECK_INTERVAL
				_find_job(w)
		Worker.State.WALKING:
			_move(w, dt)
		Worker.State.WORKING:
			w.timer -= dt
			if w.timer <= 0.0:
				_finish_work(w)


func _find_job(w: Worker) -> void:
	match w.kind:
		Worker.Kind.CARRIER:
			_find_carrier_job(w)
		Worker.Kind.EXTRACTOR:
			_find_extractor_job(w)
		Worker.Kind.PRODUCER:
			_find_producer_job(w)
		Worker.Kind.COLLECTOR:
			_find_collector_job(w)
		Worker.Kind.OPERATOR:
			_go_home_if_away(w)


## Носильщик ищет стройку (сначала срочные, внутри — в порядке постановки), которой нужен ресурс, и берёт его
## в ближайшем к стройке хранилище, где он есть: на базе или на складе.
## Ресурс снимается со счёта сразу (бронь), рабочий идёт за ним, потом на стройку.
func _find_carrier_job(w: Worker) -> void:
	var base: Building = w.home  # носильщик приписан к своей базе (их может быть несколько)
	if base == null or not _world.has_building(base):
		return
	var urgent_first: Array[Building] = []
	var normal: Array[Building] = []
	for site: Building in _world.get_sites():
		if site.owner_id == w.owner_id:
			(urgent_first if site.urgent else normal).append(site)
	urgent_first.append_array(normal)
	for site: Building in urgent_first:
		for res_id: String in site.def.cost:
			var need: int = site.get_remaining_need(res_id)
			if need <= 0:
				continue
			var source: Building = _nearest_source(w.owner_id, res_id, site)
			if source == null:
				continue
			var sent: bool
			if _is_near(w, source):
				sent = _send_to_building(w, site, Worker.Step.TO_SITE)
			else:
				sent = _send_to_building(w, source, Worker.Step.TO_PICKUP)
			if not sent:
				break  # не дойти — пробуем следующую стройку
			var amount: int = mini(_build_carry_amount, mini(need, _available_at(source, res_id)))
			_take_from_source(source, res_id, amount)
			site.incoming[res_id] = site.incoming.get(res_id, 0) + amount
			w.carry_res = res_id
			w.carry_amount = amount
			w.target_building = site
			return
	# Работы нет — ждать у базы.
	if not _is_near(w, base):
		_send_to_building(w, base, Worker.Step.TO_HOME)


## Ближайшее к стройке хранилище (база или склад), где есть ресурс.
func _nearest_source(owner_id: int, res_id: String, site: Building) -> Building:
	var best: Building = null
	var best_d: float = INF
	# Склад общий: ресурс «базы» можно взять в любой готовой базе фракции.
	var candidates: Array[Building] = _world.get_warehouses(owner_id)
	candidates.append_array(_world.get_storages(owner_id))
	for b: Building in candidates:
		if b == null or _available_at(b, res_id) <= 0:
			continue
		var d: float = b.get_center().distance_squared_to(site.get_center())
		if d < best_d:
			best_d = d
			best = b
	return best


func _available_at(source: Building, res_id: String) -> int:
	if source.def.warehouse_capacity > 0:
		return source.stock.get(res_id, 0)
	return _world.get_base_stock(source.owner_id, res_id)


func _take_from_source(source: Building, res_id: String, amount: int) -> void:
	if source.def.warehouse_capacity > 0:
		_world.take_from_warehouse(source, res_id, amount)
	else:
		var cost: Dictionary[String, int] = {res_id: amount}
		_world.get_store(source.owner_id).spend(cost)


## Ближайший к рабочему склад, который принимает ресурс и где хватит места, или null.
func _pick_warehouse(w: Worker) -> Building:
	var best: Building = null
	var best_d: float = INF
	for wh: Building in _world.get_warehouses(w.owner_id):
		if not wh.accepts.get(w.carry_res, false) or _world.get_warehouse_room(wh, w.carry_res) < w.carry_amount:
			continue
		var d: float = wh.get_center().distance_squared_to(w.pos)
		if d < best_d:
			best_d = d
			best = wh
	return best


## Добытчик ищет ближайшую свободную залежь своего типа в радиусе своего здания.
func _find_extractor_job(w: Worker) -> void:
	if w.is_carrying():
		_go_to_storage(w)
		return
	if not _can_operate(w.home):
		_go_home_if_away(w)
		return
	var def: BuildingDef = w.home.def
	var candidates: Array[Vector2i] = _find_deposits_near(w.home.get_center(), def.work_radius, def.extracts)
	var tries: int = 0
	for cell: Vector2i in candidates:
		if tries >= MAX_PATH_TRIES:
			break
		tries += 1
		if _send_to(w, cell, Worker.Step.TO_DEPOSIT):
			_reserved_deposits[cell] = w.id
			_set_status(w.home, "")
			return
	var dep_name: String = GameData.get_deposit(def.extracts).display_name.to_lower()
	_set_status(w.home, "рядом нет: %s" % dep_name if candidates.is_empty() else "не пройти к: %s" % dep_name)
	_go_home_if_away(w)


## Производитель работает прямо в своём здании.
func _find_producer_job(w: Worker) -> void:
	if w.is_carrying():
		_go_to_storage(w)
		return
	if _go_home_if_away(w) or not _can_operate(w.home):
		return
	w.state = Worker.State.WORKING
	w.timer = w.home.def.get_produce_time(w.home.level)


## Мусорщик ищет дом своей фракции, где больше всего мусора (не меньше 1).
func _find_collector_job(w: Worker) -> void:
	if w.is_carrying():
		if not _send_to_building(w, w.home, Worker.Step.TO_DUMP):
			_go_idle(w, RETRY_DELAY)
		return
	if not _can_operate(w.home):
		_go_home_if_away(w)
		return
	var houses: Array[Building] = []
	for b: Building in _world.get_buildings():
		if b.owner_id == w.owner_id and b.constructed and b.garbage >= 1.0 \
				and not _reserved_houses.has(b.id):
			houses.append(b)
	houses.sort_custom(func(a: Building, b: Building) -> bool: return a.garbage > b.garbage)
	var tries: int = 0
	for house: Building in houses:
		if tries >= MAX_PATH_TRIES:
			break
		tries += 1
		if _send_to_building(w, house, Worker.Step.TO_HOUSE):
			_reserved_houses[house.id] = w.id
			w.target_building = house
			return
	_go_home_if_away(w)


## Клетки нужной залежи в круге: сначала свободные (к ним никто не идёт), потом занятые;
## внутри — от ближней к дальней. В клетке 40–100 единиц, поэтому вдвоём на одной работать можно.
func _find_deposits_near(center: Vector2, radius: float, dep_id: String) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var r: int = ceili(radius)
	var r2: float = radius * radius
	for y: int in range(floori(center.y) - r, ceili(center.y) + r + 1):
		for x: int in range(floori(center.x) - r, ceili(center.x) + r + 1):
			var cell: Vector2i = Vector2i(x, y)
			if _world.get_deposit_id(cell) != dep_id:
				continue
			if Vector2(cell).distance_squared_to(center) <= r2:
				result.append(cell)
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var ra: bool = _reserved_deposits.has(a)
		var rb: bool = _reserved_deposits.has(b)
		if ra != rb:
			return rb  # свободная раньше занятой
		return Vector2(a).distance_squared_to(center) < Vector2(b).distance_squared_to(center))
	return result


func _finish_work(w: Worker) -> void:
	if w.kind == Worker.Kind.EXTRACTOR:
		_finish_extraction(w)
	elif w.kind == Worker.Kind.PRODUCER:
		w.carry_res = w.home.def.produces
		w.carry_amount = w.home.def.produce_amount
		_go_to_storage(w)
	else:
		_go_idle(w, 0.0)


func _finish_extraction(w: Worker) -> void:
	_reserved_deposits.erase(w.goal_cell)
	var dep_id: String = _world.get_deposit_id(w.goal_cell)
	var res_id: String = GameData.get_deposit(dep_id).resource if dep_id != "" else ""
	var carry: int = w.home.def.work_carry if w.home != null and w.home.def.work_carry > 0 else _carry_amount
	var taken: int = _world.take_from_deposit(w.goal_cell, carry)
	if taken > 0:
		w.carry_res = res_id
		w.carry_amount = taken
		_go_to_storage(w)
	else:
		_go_idle(w, 0.0)  # залежь кончилась раньше — ищем другую


## Добытое — на склад, который принимает этот ресурс и где есть место; иначе на базу.
func _go_to_storage(w: Worker) -> void:
	var wh: Building = _pick_warehouse(w)
	if wh != null and _send_to_building(w, wh, Worker.Step.TO_STORAGE):
		wh.stock_incoming[w.carry_res] = wh.stock_incoming.get(w.carry_res, 0) + w.carry_amount
		w.target_building = wh
		return
	w.target_building = null
	var storage: Building = _nearest_storage(w)
	if storage == null or not _send_to_building(w, storage, Worker.Step.TO_STORAGE):
		_go_idle(w, RETRY_DELAY)


## Ближайшая к рабочему готовая база фракции.
func _nearest_storage(w: Worker) -> Building:
	var best: Building = null
	var best_d: float = INF
	for b: Building in _world.get_storages(w.owner_id):
		var d: float = b.get_center().distance_squared_to(w.pos)
		if d < best_d:
			best_d = d
			best = b
	return best


## Если рабочий не у своего здания — отправить туда. true — отправили (он в пути).
func _go_home_if_away(w: Worker) -> bool:
	if _is_near(w, w.home):
		return false
	return _send_to_building(w, w.home, Worker.Step.TO_HOME)


## Готово, рабочих не меньше минимума и (если нужна) есть энергия.
func _can_operate(b: Building) -> bool:
	return b.constructed and b.worker_count >= b.def.job_min and (not b.def.needs_power or b.powered)


## Рабочий стоит рядом с любой клеткой здания.
func _is_near(w: Worker, b: Building) -> bool:
	var c: Vector2i = w.get_cell()
	return Vector2(c).distance_to(Vector2(b.get_nearest_cell(c))) <= NEAR_DISTANCE


## Отправить к зданию — к его ближайшей к рабочему клетке.
func _send_to_building(w: Worker, b: Building, step: Worker.Step) -> bool:
	for cell: Vector2i in _pathfinder.building_targets(b, w.get_cell()):
		if _send_to(w, cell, step):
			return true
	return false


## Построить путь и отправить рабочего. false — дойти нельзя.
func _send_to(w: Worker, goal: Vector2i, step: Worker.Step) -> bool:
	var full: Array[Vector2i] = _pathfinder.find_path_to_adjacent(w.get_cell(), goal)
	if full.is_empty():
		return false
	w.path.clear()
	for i: int in range(1, full.size()):
		w.path.append(full[i])
	w.goal_cell = goal
	w.step = step
	w.state = Worker.State.WALKING
	return true


func _move(w: Worker, dt: float) -> void:
	var budget: float = _walk_speed * dt
	while budget > 0.0 and not w.path.is_empty():
		var next: Vector2i = w.path[0]
		if not _pathfinder.is_walkable(next):
			# Путь перегородили (поставили здание) — строим заново один раз за кадр.
			if not _send_to(w, w.goal_cell, w.step):
				_abort(w)
			return
		var target: Vector2 = Vector2(next)
		var dist: float = w.pos.distance_to(target)
		if dist <= budget:
			w.pos = target
			w.path.remove_at(0)
			budget -= dist
		else:
			w.pos += (target - w.pos) / dist * budget
			budget = 0.0
	if w.path.is_empty():
		_arrive(w)


func _arrive(w: Worker) -> void:
	match w.step:
		Worker.Step.TO_SITE:
			var site: Building = w.target_building
			if _world.has_building(site) and not site.constructed:
				site.incoming[w.carry_res] = site.incoming.get(w.carry_res, 0) - w.carry_amount
				site.delivered[w.carry_res] = site.delivered.get(w.carry_res, 0) + w.carry_amount
				_world.notify_building_changed(site)
			else:
				_world.get_store(w.owner_id).add(w.carry_res, w.carry_amount)  # стройки уже нет — вернём на склад
			_drop_cargo(w)
			_go_idle(w, 0.0)  # сразу ищет следующую доставку; работы нет — вернётся к базе
		Worker.Step.TO_PICKUP:
			# Взял ресурс в хранилище — несёт на стройку.
			var target: Building = w.target_building
			if not _world.has_building(target) or target.constructed \
					or not _send_to_building(w, target, Worker.Step.TO_SITE):
				_abort(w)
		Worker.Step.TO_DEPOSIT:
			w.state = Worker.State.WORKING
			# Исследование «Добыча» ускоряет работу на залежи.
			w.timer = w.home.def.get_work_time(w.home.level) / FactionMods.get_factor(w.owner_id, "extraction_speed_pct")
		Worker.Step.TO_STORAGE:
			var wh: Building = w.target_building
			_world.get_store(w.owner_id).add(w.carry_res, w.carry_amount)
			if wh != null and _world.has_building(wh) and wh.owner_id == w.owner_id:
				wh.stock_incoming[w.carry_res] = maxi(0, wh.stock_incoming.get(w.carry_res, 0) - w.carry_amount)
				_world.add_to_warehouse(wh, w.carry_res, w.carry_amount)
			_drop_cargo(w)
			_return_home(w)
		Worker.Step.TO_HOUSE:
			var house: Building = w.target_building
			_reserved_houses.erase(house.id)
			var amount: int = mini(_garbage_carry, floori(house.garbage)) if _world.has_building(house) else 0
			_drop_cargo(w)
			if amount > 0:
				house.garbage -= amount
				_world.notify_building_changed(house)
				w.carry_res = GARBAGE
				w.carry_amount = amount
				if not _send_to_building(w, w.home, Worker.Step.TO_DUMP):
					_go_idle(w, RETRY_DELAY)
			else:
				_go_idle(w, 0.0)
		Worker.Step.TO_DUMP:
			_drop_cargo(w)  # мусоросжигатель сжигает мусор
			_go_idle(w, 0.0)
		_:
			_go_idle(w, 0.0)


## Носильщик возвращается к складу, остальные — к своему зданию.
func _return_home(w: Worker) -> void:
	var home: Building = w.home
	if w.kind == Worker.Kind.CARRIER and not w.home.def.is_storage:
		home = _world.get_storage(w.owner_id)
	if home == null or not _send_to_building(w, home, Worker.Step.TO_HOME):
		_go_idle(w, 0.0)


## Дойти не получилось: снимаем брони и возвращаем груз, ждём и пробуем снова.
func _abort(w: Worker) -> void:
	_release_reservations(w)
	if (w.step == Worker.Step.TO_SITE or w.step == Worker.Step.TO_PICKUP) and w.is_carrying():
		var site: Building = w.target_building
		if _world.has_building(site):
			site.incoming[w.carry_res] = site.incoming.get(w.carry_res, 0) - w.carry_amount
		_world.get_store(w.owner_id).add(w.carry_res, w.carry_amount)
		_drop_cargo(w)
	_go_idle(w, RETRY_DELAY)


func _release_reservations(w: Worker) -> void:
	if w.step == Worker.Step.TO_DEPOSIT:
		_reserved_deposits.erase(w.goal_cell)
	if w.step == Worker.Step.TO_HOUSE and w.target_building != null:
		_reserved_houses.erase(w.target_building.id)
		w.target_building = null
	# Добытчик шёл на склад — снимаем бронь места.
	if w.step == Worker.Step.TO_STORAGE and w.target_building != null:
		var wh: Building = w.target_building
		wh.stock_incoming[w.carry_res] = maxi(0, wh.stock_incoming.get(w.carry_res, 0) - w.carry_amount)
		w.target_building = null


func _drop_cargo(w: Worker) -> void:
	w.carry_res = ""
	w.carry_amount = 0
	w.target_building = null


func _go_idle(w: Worker, delay: float) -> void:
	w.state = Worker.State.IDLE
	w.step = Worker.Step.NONE
	w.path.clear()
	w.timer = delay


func _set_status(b: Building, text: String) -> void:
	if b.status != text:
		b.status = text
		_world.notify_building_changed(b)


# --- Сохранение ---

## Рабочие сохраняются без текущего дела: при загрузке встают на месте и ищут работу заново.
func save_state() -> Dictionary:
	var workers: Array = []
	for w: Worker in _workers:
		workers.append({"owner": w.owner_id, "home": w.home.id, "house": w.house.id,
			"pos": [w.pos.x, w.pos.y]})
	return {"workers": workers, "next_id": _next_worker_id}


## Груз в руках на момент сохранения: {owner_id: {res_id: amount}} — его вернём на склад.
## Мусор не возвращаем (считаем вынесенным), стройкам «в пути» ничего не числится.
func get_cargo_in_hands() -> Dictionary:
	var result: Dictionary = {}
	for w: Worker in _workers:
		if not w.is_carrying() or w.carry_res == GARBAGE:
			continue
		if not result.has(w.owner_id):
			result[w.owner_id] = {}
		result[w.owner_id][w.carry_res] = result[w.owner_id].get(w.carry_res, 0) + w.carry_amount
	return result


func load_state(data: Dictionary, id_map: Dictionary) -> void:
	for wd: Dictionary in data.get("workers", []):
		var home: Building = id_map.get(int(wd["home"]))
		var house: Building = id_map.get(int(wd["house"]))
		if home == null or house == null:
			continue
		var w: Worker = Worker.new()
		w.id = _next_worker_id
		_next_worker_id += 1
		w.owner_id = int(wd["owner"])
		w.house = house
		w.home = home
		w.kind = Worker.kind_for(home.def)
		var pos: Array = wd["pos"]
		w.pos = Vector2(float(pos[0]), float(pos[1]))
		_go_idle(w, 0.0)
		_workers.append(w)
