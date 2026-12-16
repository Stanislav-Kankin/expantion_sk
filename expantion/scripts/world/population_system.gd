class_name PopulationSystem
extends Node
## Жители: рост в домах и распределение по рабочим местам с учётом приоритетов.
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
var _assign_timer: float = 0.0
var _houses: Array[Building] = []


func setup(world: WorldState, economy: EconomySystem) -> void:
	_world = world
	_economy = economy
	_growth_interval = Config.get_float("population/growth_interval", _growth_interval)
	_world.building_completed.connect(_on_building_completed)
	_world.priorities_changed.connect(func(_owner_id: int) -> void: _assign_timer = 0.0)


## Лимит жителей дома. На шаге 3.5 сюда добавится бонус уровня базы.
func get_house_limit(house: Building) -> int:
	return house.def.housing_limit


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


func _on_building_completed(b: Building) -> void:
	if b.def.housing_limit > 0:
		b.residents = b.def.housing_start  # GDD: в новом доме сразу 2 жителя
		_houses.append(b)
		_world.notify_building_changed(b)
		changed.emit()
	if b.def.job_slots > 0:
		_assign_timer = 0.0  # новые места — распределить сразу


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	_grow(dt)
	_assign_timer -= dt
	if _assign_timer <= 0.0:
		_assign_timer = ASSIGN_INTERVAL
		_assign_jobs()


## GDD: +1 житель каждую минуту до лимита. Условия (еда, энергия, мусор) добавятся в 3.2–3.4.
func _grow(dt: float) -> void:
	for h: Building in _houses:
		if h.residents >= get_house_limit(h):
			h.growth_elapsed = 0.0
			continue
		h.growth_elapsed += dt
		if h.growth_elapsed >= _growth_interval:
			h.growth_elapsed = 0.0
			h.residents += 1
			_world.notify_building_changed(h)
			changed.emit()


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
		if not b.constructed or b.def.job_slots <= 0:
			continue
		var have: int = workers_at.get(b.id, []).size()
		_update_no_workers_status(b, have)
		for i: int in b.def.job_slots - have:
			open_slots.append(b)
	if open_slots.is_empty():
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
	if changed_any:
		changed.emit()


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


func _update_no_workers_status(b: Building, have: int) -> void:
	const NO_WORKERS: String = "нет рабочих"
	if have == 0 and b.status == "":
		b.status = NO_WORKERS
		_world.notify_building_changed(b)
	elif have > 0 and b.status == NO_WORKERS:
		b.status = ""
		_world.notify_building_changed(b)
