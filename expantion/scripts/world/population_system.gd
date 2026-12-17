class_name PopulationSystem
extends Node
## Жители: рост в домах, еда, мусор и распределение по рабочим местам с учётом приоритетов.
##
## Житель либо сидит дома (свободен), либо работает — тогда он Worker в EconomySystem.
## Раз в секунду игрового времени свободные жители занимают пустые места, начиная с самой
## важной категории. Если свободных нет, работника могут снять с менее важной категории.

signal changed

## Как часто пересматривать распределение (игровые секунды).
const ASSIGN_INTERVAL: float = 1.0

var _world: WorldState
var _economy: EconomySystem
var _growth_interval: float = 60.0
var _limit_per_base_level: int = 2
## Порог свободных рук, после которого дома не растут: max(ceil(доля × жители), минимум).
var _idle_growth_share: float = 0.1
var _idle_growth_min: int = 4
## Фракции, у которых сейчас хватает свободных рук (пересчёт перед ростом).
var _enough_idle: Dictionary[int, bool] = {}
var _eat_interval: float = 60.0
var _garbage_interval: float = 45.0
## Сколько пищи фракция «должна» съесть (копится дробно, списывается целыми).
var _food_debt: Dictionary[int, float] = {}
var _assign_timer: float = 0.0
var _houses: Array[Building] = []


func setup(world: WorldState, economy: EconomySystem) -> void:
	_world = world
	_economy = economy
	_growth_interval = Config.get_float("population/growth_interval", _growth_interval)
	_limit_per_base_level = Config.get_int("population/limit_per_base_level", _limit_per_base_level)
	_idle_growth_share = Config.get_float("population/idle_growth_share", _idle_growth_share)
	_idle_growth_min = Config.get_int("population/idle_growth_min", _idle_growth_min)
	_eat_interval = Config.get_float("food/eat_interval", _eat_interval)
	_garbage_interval = Config.get_float("garbage/per_resident_interval", _garbage_interval)
	_world.building_upgraded.connect(func(_b: Building) -> void:
		_assign_timer = 0.0  # с уровнем могли появиться новые рабочие места
		changed.emit())
	_world.building_completed.connect(_on_building_completed)
	_world.building_removed.connect(_on_building_removed)
	# Новая главная база — другой уровень, а значит другой лимит жителей.
	_world.main_base_changed.connect(func(_o: int, _a: Building, _b: Building) -> void: changed.emit())
	_world.building_owner_changed.connect(func(_b: Building, _old: int) -> void:
		_assign_timer = 0.0
		changed.emit())
	_world.priorities_changed.connect(func(_owner_id: int) -> void: _assign_timer = 0.0)


## Лимит жителей дома: базовый + 2 за каждый уровень главной базы выше первого (GDD).
func get_house_limit(house: Building) -> int:
	return house.def.housing_limit + (_world.get_main_base_level(house.owner_id) - 1) * _limit_per_base_level \
			+ roundi(FactionMods.get_value(house.owner_id, "house_limit_add"))


## Сводка по фракции: всего жителей, общий лимит, сколько без работы.
func get_stats(owner_id: int) -> Dictionary:
	var total: int = 0
	var limit: int = 0
	for h: Building in _houses:
		if h.owner_id == owner_id:
			total += h.residents
			limit += get_house_limit(h)
	var employed: int = 0
	for w: Worker in _economy.get_workers():
		if w.owner_id == owner_id:
			employed += 1
	return {"total": total, "limit": limit, "idle": total - employed}


## Сколько свободных жителей фракция держит, прежде чем дома перестают расти.
func get_idle_threshold(total: int) -> int:
	return maxi(ceili(total * _idle_growth_share), _idle_growth_min)


## Хватает ли у фракции свободных рук (тогда дома не растут).
func has_enough_idle(owner_id: int) -> bool:
	var stats: Dictionary = get_stats(owner_id)
	return int(stats["idle"]) >= get_idle_threshold(int(stats["total"]))


## Забрать свободного жителя (ушёл в армию): из дома, где больше всего свободных. false — свободных нет.
func take_idle_resident(owner_id: int) -> bool:
	var employed: Dictionary[int, int] = {}
	for w: Worker in _economy.get_workers():
		employed[w.house.id] = employed.get(w.house.id, 0) + 1
	var best: Building = null
	var best_idle: int = 0
	for h: Building in _houses:
		if h.owner_id != owner_id:
			continue
		var idle: int = h.residents - employed.get(h.id, 0)
		if idle > best_idle:
			best_idle = idle
			best = h
	if best == null:
		return false
	best.residents -= 1
	_world.notify_building_changed(best)
	changed.emit()
	return true


func _on_building_completed(b: Building) -> void:
	if b.def.housing_limit > 0:
		b.residents = b.def.housing_start  # GDD: в новом доме сразу 2 жителя
		_houses.append(b)
		_world.notify_building_changed(b)
		changed.emit()
	if b.def.job_slots > 0:
		_assign_timer = 0.0  # новые места — распределить сразу


## Дом снесён — его жители уходят вместе с ним (их рабочих убирает EconomySystem).
func _on_building_removed(b: Building) -> void:
	_houses.erase(b)
	_assign_timer = 0.0
	changed.emit()


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	_eat(dt)
	_make_garbage(dt)
	_grow(dt)
	_assign_timer -= dt
	if _assign_timer <= 0.0:
		_assign_timer = ASSIGN_INTERVAL
		_assign_jobs()


## Каждый житель съедает 1 пищу за eat_interval секунд со склада. Нет пищи — голод.
func _eat(dt: float) -> void:
	var residents: Dictionary[int, int] = {}
	for h: Building in _houses:
		residents[h.owner_id] = residents.get(h.owner_id, 0) + h.residents
	for owner_id: int in residents:
		var debt: float = _food_debt.get(owner_id, 0.0) + residents[owner_id] * dt / _eat_interval
		var store: ResourceStore = _world.get_store(owner_id)
		var whole: int = floori(debt)
		if whole > 0:
			var eaten: int = mini(whole, store.get_amount("food"))
			if eaten > 0:
				var cost: Dictionary[String, int] = {"food": eaten}
				store.spend(cost)
			debt -= whole  # недоеденное не копим: голод отражается флагом, а не долгом
			_world.set_hungry(owner_id, eaten < whole)
		_food_debt[owner_id] = debt


## Каждый житель даёт 1 мусор за per_resident_interval секунд, до вместимости дома.
func _make_garbage(dt: float) -> void:
	for h: Building in _houses:
		var cap: float = h.def.garbage_capacity
		if cap <= 0.0 or h.garbage >= cap:
			continue
		var before: int = floori(h.garbage)
		var less: float = clampf(1.0 - FactionMods.get_value(h.owner_id, "garbage_less_pct") / 100.0, 0.0, 1.0)
		h.garbage = minf(cap, h.garbage + h.residents * dt / _garbage_interval * less)
		if floori(h.garbage) != before:
			_world.notify_building_changed(h)


## Почему дом сейчас не растёт ("" — растёт).
func get_growth_block(h: Building) -> String:
	if h.residents >= get_house_limit(h):
		return "лимит"
	if h.def.needs_power and not h.powered:
		return "нет энергии"
	if _world.is_hungry(h.owner_id):
		return "голод"
	if h.def.garbage_capacity > 0 and h.garbage >= h.def.garbage_capacity:
		return "мусор переполнен"
	if _enough_idle.get(h.owner_id, false):
		return "хватает свободных рук"
	return ""


## +1 житель за growth_interval до лимита. Условия: энергия, еда, не полный мусор, нехватка свободных рук.
func _grow(dt: float) -> void:
	_update_enough_idle()
	for h: Building in _houses:
		if get_growth_block(h) != "":
			h.growth_elapsed = 0.0
			continue
		h.growth_elapsed += dt
		if h.growth_elapsed >= _growth_interval / FactionMods.get_factor(h.owner_id, "growth_speed_pct"):
			h.growth_elapsed = 0.0
			h.residents += 1
			_world.notify_building_changed(h)
			changed.emit()


## Пересчёт «хватает свободных рук» по всем фракциям за один проход.
func _update_enough_idle() -> void:
	var total: Dictionary[int, int] = {}
	for h: Building in _houses:
		total[h.owner_id] = total.get(h.owner_id, 0) + h.residents
	var employed: Dictionary[int, int] = {}
	for w: Worker in _economy.get_workers():
		employed[w.owner_id] = employed.get(w.owner_id, 0) + 1
	_enough_idle.clear()
	for owner_id: int in total:
		_enough_idle[owner_id] = total[owner_id] - employed.get(owner_id, 0) >= get_idle_threshold(total[owner_id])


func _assign_jobs() -> void:
	# Кто где работает сейчас.
	var employed_by_house: Dictionary[int, int] = {}
	var workers_at: Dictionary[int, Array] = {}
	for w: Worker in _economy.get_workers():
		employed_by_house[w.house.id] = employed_by_house.get(w.house.id, 0) + 1
		if not workers_at.has(w.home.id):
			workers_at[w.home.id] = []
		workers_at[w.home.id].append(w)

	# Пустые места: по одному элементу на каждое место.
	var open_slots: Array[Building] = []
	for b: Building in _world.get_buildings():
		if not b.constructed or b.get_job_slots() <= 0:
			continue
		var have: int = workers_at.get(b.id, []).size()
		for i: int in b.get_job_slots() - have:
			open_slots.append(b)
	if open_slots.is_empty():
		_update_worker_counts()
		return
	open_slots.sort_custom(func(a: Building, b: Building) -> bool:
		var pa: int = _priority_of(a)
		var pb: int = _priority_of(b)
		return pa < pb if pa != pb else a.id < b.id)

	var changed_any: bool = false
	for job: Building in open_slots:
		var house: Building = _find_house_with_idle(job, employed_by_house)
		if house != null:
			_economy.add_worker(house, job)
			employed_by_house[house.id] = employed_by_house.get(house.id, 0) + 1
			changed_any = true
			continue
		# Свободных нет — снимаем с менее важной работы.
		var victim: Worker = _find_victim(job, workers_at)
		if victim != null:
			workers_at[victim.home.id].erase(victim)
			_economy.reassign(victim, job)
			changed_any = true
	_update_worker_counts()
	if changed_any:
		changed.emit()


## Записать в здания, сколько у них рабочих (для «!» и сводки).
func _update_worker_counts() -> void:
	var counts: Dictionary[int, int] = {}
	for w: Worker in _economy.get_workers():
		counts[w.home.id] = counts.get(w.home.id, 0) + 1
	for b: Building in _world.get_buildings():
		var n: int = counts.get(b.id, 0)
		if b.worker_count != n:
			b.worker_count = n
			_world.notify_building_changed(b)


## Номер категории здания в списке приоритетов его владельца (меньше — важнее).
func _priority_of(b: Building) -> int:
	var idx: int = _world.get_job_priorities(b.owner_id).find(b.def.job_category)
	return idx if idx >= 0 else 999


## Ближайший к месту работы дом той же фракции, где есть свободный житель.
func _find_house_with_idle(job: Building, employed_by_house: Dictionary[int, int]) -> Building:
	var best: Building = null
	var best_dist: float = INF
	for h: Building in _houses:
		if h.owner_id != job.owner_id:
			continue
		if h.residents - employed_by_house.get(h.id, 0) <= 0:
			continue
		var d: float = Vector2(h.cell).distance_squared_to(Vector2(job.cell))
		if d < best_dist:
			best_dist = d
			best = h
	return best


## Рабочий самой неважной категории, которая менее важна, чем место job, и которого можно снять сейчас.
func _find_victim(job: Building, workers_at: Dictionary[int, Array]) -> Worker:
	var job_priority: int = _priority_of(job)
	var best: Worker = null
	var best_priority: int = job_priority
	for list: Array in workers_at.values():
		for w: Worker in list:
			if w.owner_id != job.owner_id or not _economy.can_reassign(w):
				continue
			var p: int = _priority_of(w.home)
			if p > best_priority:
				best_priority = p
				best = w
	return best


# --- Сохранение (жители и мусор домов сохраняются вместе со зданиями) ---

func save_state() -> Dictionary:
	var debt: Dictionary = {}
	for owner_id: int in _food_debt:
		debt[str(owner_id)] = _food_debt[owner_id]
	return {"food_debt": debt}


func load_state(data: Dictionary) -> void:
	var debt: Dictionary = data.get("food_debt", {})
	for key: String in debt:
		_food_debt[int(key)] = float(debt[key])
