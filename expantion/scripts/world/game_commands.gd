class_name GameCommands
extends Node
## Единые команды изменения мира. Игрок (через интерфейс) и ИИ пользуются только ими.
## Каждая команда сама всё проверяет и возвращает "" при успехе или причину отказа текстом.

var _world: WorldState
var _units: UnitSystem


func setup(world: WorldState, units: UnitSystem) -> void:
	_world = world
	_units = units


## Проверка без выполнения — для призрака здания и подсказок.
## cell — левая верхняя клетка здания, rotated — повёрнуто на 90°.
func check_place_building(owner_id: int, def_id: String, cell: Vector2i, rotated: bool = false) -> String:
	var def: BuildingDef = GameData.get_building(def_id)
	if def == null or not def.buildable:
		return "Это здание нельзя построить"
	# Ресурсы не проверяем: здание ставится в план, а носильщики довезут, когда ресурсы появятся.
	return _world.check_position(owner_id, def, cell, rotated)


## Ставит стройплощадку. Ресурсы со склада заберут носильщики (EconomySystem).
func place_building(owner_id: int, def_id: String, cell: Vector2i, rotated: bool = false) -> String:
	var reason: String = check_place_building(owner_id, def_id, cell, rotated)
	if reason != "":
		return reason
	_world.add_building(owner_id, GameData.get_building(def_id), cell, false, rotated)
	return ""


## Клетки линии от a до b (алгоритм Брезенхема: лесенка под любым углом, соседние
## клетки касаются стороной или углом). Не длиннее max_length клеток, считая от a.
static func line_cells(a: Vector2i, b: Vector2i, max_length: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var dx: int = absi(b.x - a.x)
	var dy: int = -absi(b.y - a.y)
	var sx: int = 1 if a.x < b.x else -1
	var sy: int = 1 if a.y < b.y else -1
	var err: int = dx + dy
	var c: Vector2i = a
	while cells.size() < max_length:
		cells.append(c)
		if c == b:
			break
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			c.x += sx
		if e2 <= dx:
			err += dx
			c.y += sy
	return cells


## Поставить линию одноклеточных зданий (заграждение) от from до to.
## Клетки, где строить нельзя, пропускаются. Возвращает, сколько поставлено.
func place_line(owner_id: int, def_id: String, from: Vector2i, to: Vector2i) -> int:
	var def: BuildingDef = GameData.get_building(def_id)
	if def == null or not def.line_build:
		return 0
	var placed: int = 0
	for cell: Vector2i in line_cells(from, to, def.line_max_length):
		if place_building(owner_id, def_id, cell) == "":
			placed += 1
	return placed


## Склад: принимать ли ресурс (флажок в меню склада).
func set_warehouse_accepts(owner_id: int, b: Building, res_id: String, on: bool) -> String:
	if b == null or not _world.has_building(b) or b.owner_id != owner_id or b.def.warehouse_capacity <= 0:
		return "Это не ваш склад"
	if not GameData.resource_ids.has(res_id):
		return "Нет такого ресурса"
	_world.set_warehouse_accepts(b, res_id, on)
	return ""


## Новый порядок приоритетов работ: должен содержать все категории ровно по одному разу.
func set_job_priorities(owner_id: int, order: Array[String]) -> String:
	var expected: Array[String] = GameData.job_category_ids.duplicate()
	var given: Array[String] = order.duplicate()
	expected.sort()
	given.sort()
	if expected != given:
		return "Неверный список приоритетов"
	_world.set_job_priorities(owner_id, order)
	return ""


## Можно ли снести здание. "" — можно.
## Срочная стройка: носильщики обслуживают её раньше остальных. Только своя недостроенная.
func set_site_urgent(owner_id: int, b: Building, urgent: bool) -> String:
	if b == null or not _world.has_building(b) or b.owner_id != owner_id:
		return "Это не наша стройка"
	if b.constructed:
		return "Здание уже построено"
	b.urgent = urgent
	_world.notify_building_changed(b)
	return ""


func check_demolish(owner_id: int, b: Building) -> String:
	if b == null or not _world.has_building(b) or b.owner_id != owner_id:
		return "Это не ваше здание"
	if not b.def.demolishable:
		return "Это здание снести нельзя"
	return ""


## Что вернётся на склад при сносе: доля стоимости готового здания
## или доля уже привезённого на стройку (округление вниз).
func get_demolish_refund(b: Building) -> Dictionary[String, int]:
	var share: float = Config.get_float("buildings/demolish_refund", 0.25)
	var base: Dictionary[String, int] = b.def.cost if b.constructed else b.delivered
	var refund: Dictionary[String, int] = {}
	for res_id: String in base:
		var amount: int = floori(base[res_id] * share)
		if amount > 0:
			refund[res_id] = amount
	return refund


## Снести здание: часть ресурсов возвращается на склад, клетки освобождаются.
func demolish_building(owner_id: int, b: Building) -> String:
	var reason: String = check_demolish(owner_id, b)
	if reason != "":
		return reason
	var refund: Dictionary[String, int] = get_demolish_refund(b)
	var store: ResourceStore = _world.get_store(owner_id)
	for res_id: String in refund:
		store.add(res_id, refund[res_id])
	_world.remove_building(b)
	return ""


# --- Армия ---

## Проверка найма юнита в здании (казарме). "" — можно.
func check_train_unit(owner_id: int, b: Building, unit_id: String) -> String:
	var reason: String = _units.check_train(owner_id, b, unit_id)
	if reason != "":
		return reason
	var missing: Dictionary[String, int] = _world.get_store(owner_id).get_missing(GameData.get_unit(unit_id).cost)
	if not missing.is_empty():
		return "Не хватает: " + GameData.format_cost(missing)
	return ""


## Поставить юнита в очередь найма. Цена списывается сразу (ресурсы уже на складе).
func train_unit(owner_id: int, b: Building, unit_id: String) -> String:
	var reason: String = check_train_unit(owner_id, b, unit_id)
	if reason != "":
		return reason
	_world.get_store(owner_id).spend(GameData.get_unit(unit_id).cost)
	_units.enqueue(b, unit_id)
	return ""


## Убрать последнего из очереди найма — цена возвращается целиком.
func cancel_train_unit(owner_id: int, b: Building) -> String:
	if b == null or b.owner_id != owner_id or b.train_queue.is_empty():
		return "Очередь пуста"
	var unit_id: String = _units.dequeue_last(b)
	var cost: Dictionary[String, int] = GameData.get_unit(unit_id).cost
	for res_id: String in cost:
		_world.get_store(owner_id).add(res_id, cost[res_id])
	return ""


## Приказ отряду идти к клетке. Чужих юнитов команда не двигает.
func move_units(owner_id: int, units: Array[Unit], cell: Vector2i) -> String:
	if not _world.is_in_bounds(cell):
		return "За краем карты"
	var own: Array[Unit] = []
	for u: Unit in units:
		if u.owner_id == owner_id and _units.get_units().has(u):
			own.append(u)
	if own.is_empty():
		return "Нет юнитов"
	_units.move_units(own, cell)
	return ""


## Развернуть мобильную базу на месте машины.
func check_deploy(owner_id: int, u: Unit) -> String:
	return _units.check_deploy(owner_id, u)


func deploy_unit(owner_id: int, u: Unit) -> String:
	var reason: String = check_deploy(owner_id, u)
	if reason != "":
		return reason
	_units.deploy(u)
	return ""


## Приказ атаковать юнита или здание (одно из двух). Цель должна быть вражеской.
func attack(owner_id: int, units: Array[Unit], target_unit: Unit, target_building: Building) -> String:
	var target_owner: int = target_unit.owner_id if target_unit != null else \
		(target_building.owner_id if target_building != null else owner_id)
	if not _world.is_enemy(owner_id, target_owner):
		return "Это не враг"
	var own: Array[Unit] = []
	for u: Unit in units:
		if u.owner_id == owner_id and _units.get_units().has(u):
			own.append(u)
	if own.is_empty():
		return "Нет юнитов"
	_units.attack(own, target_unit, target_building)
	return ""


# --- Ремонт ---
# Ремонт идёт порциями по hp_per_step (100 HP), каждая стоит cost_per_step и занимает
# seconds_per_step (5 с). Цена списывается сразу за все заказанные порции, HP растёт плавно.

func get_repair_step_hp() -> int:
	return maxi(1, Config.get_int("repair/hp_per_step", 100))


func get_repair_step_cost() -> Dictionary[String, int]:
	var cost: Dictionary[String, int] = {}
	var raw: Dictionary = Config.get_value("repair/cost_per_step", {})
	for res_id: String in raw:
		cost[res_id] = int(raw[res_id])
	return cost


## Сколько порций нужно до полного HP (неполная сотня — целая порция).
func get_repair_steps_needed(b: Building) -> int:
	var missing: int = b.get_max_hp() - b.hp
	return maxi(0, ceili(missing / float(get_repair_step_hp())))


## Сколько порций по карману прямо сейчас (не больше нужного).
func get_repair_steps_affordable(owner_id: int, b: Building) -> int:
	var store: ResourceStore = _world.get_store(owner_id)
	var cost: Dictionary[String, int] = get_repair_step_cost()
	var steps: int = get_repair_steps_needed(b)
	for res_id: String in cost:
		if cost[res_id] > 0:
			steps = mini(steps, store.get_amount(res_id) / cost[res_id])
	return steps


func get_repair_cost(steps: int) -> Dictionary[String, int]:
	var cost: Dictionary[String, int] = {}
	var step_cost: Dictionary[String, int] = get_repair_step_cost()
	for res_id: String in step_cost:
		cost[res_id] = step_cost[res_id] * steps
	return cost


## Можно ли заказать ремонт на steps порций. "" — можно.
func check_repair(owner_id: int, b: Building, steps: int) -> String:
	if b == null or not _world.has_building(b) or b.owner_id != owner_id or not b.constructed:
		return "Нельзя починить"
	if b.repair_hp_left > 0:
		return "Уже ремонтируется"
	var needed: int = get_repair_steps_needed(b)
	if needed <= 0:
		return "Здание целое"
	if steps <= 0 or steps > needed:
		return "Неверный объём ремонта"
	var missing: Dictionary[String, int] = _world.get_store(owner_id).get_missing(get_repair_cost(steps))
	if not missing.is_empty():
		return "Не хватает: " + GameData.format_cost(missing)
	return ""


## Заказать ремонт на steps порций: цена списывается сразу, дальше HP растёт со временем.
func repair_building(owner_id: int, b: Building, steps: int) -> String:
	var reason: String = check_repair(owner_id, b, steps)
	if reason != "":
		return reason
	_world.get_store(owner_id).spend(get_repair_cost(steps))
	var max_hp: int = b.get_max_hp()
	_world.start_repair(b, mini(steps * get_repair_step_hp(), max_hp - b.hp))
	return ""


## Проверка улучшения здания (база: уровни 1–5). "" — можно.
func check_upgrade(owner_id: int, b: Building) -> String:
	if b == null or b.owner_id != owner_id or not b.constructed:
		return "Нельзя улучшить"
	if b.level >= b.def.get_max_level():
		return "Максимальный уровень"
	if b.upgrading:
		return "Уже улучшается"
	# Обычное здание не может быть выше уровня базы (решение автора).
	if not b.def.upgrade.is_empty():
		var base_level: int = _world.get_main_base_level(owner_id)
		if b.level >= base_level:
			return "Сначала улучшите базу до ур. %d" % (b.level + 1)
	var missing: Dictionary[String, int] = _world.get_store(owner_id).get_missing(b.def.get_level_cost(b.level + 1))
	if not missing.is_empty():
		return "Не хватает: " + GameData.format_cost(missing)
	return ""


## Улучшение: ресурсы списываются сразу (они уже лежат на складе в базе), дальше идёт таймер.
func upgrade_building(owner_id: int, b: Building) -> String:
	var reason: String = check_upgrade(owner_id, b)
	if reason != "":
		return reason
	_world.get_store(owner_id).spend(b.def.get_level_cost(b.level + 1))
	_world.start_upgrade(b)
	return ""


# --- Исследования (этап 8) ---

## Можно ли начать исследование в этом здании. Пустая строка — можно, иначе причина.
func check_research(owner_id: int, b: Building, research_id: String) -> String:
	var r: ResearchDef = GameData.get_research(research_id)
	if b == null or b.owner_id != owner_id:
		return "Это не наше здание"
	if r == null or r.building != b.def.id:
		return "Здесь это не изучают"
	if not b.constructed:
		return "Здание ещё строится"
	if _world.has_research(owner_id, research_id):
		return "Уже изучено"
	if b.research_id != "":
		return "Здание уже исследует"
	if _world.is_researching(owner_id, research_id):
		return "Уже изучается в другом здании"
	for req: String in r.requires:
		if not _world.has_research(owner_id, req):
			var req_def: ResearchDef = GameData.get_research(req)
			return "Сначала изучите «%s»" % (req_def.display_name if req_def != null else req)
	if r.requires_base_level > 0 and _world.get_main_base_level(owner_id) < r.requires_base_level:
		return "Нужна база ур. %d" % r.requires_base_level
	var missing: Dictionary[String, int] = _world.get_store(owner_id).get_missing(r.cost)
	if not missing.is_empty():
		return "Не хватает: " + GameData.format_cost(missing)
	return ""


## Начать исследование: цена списывается сразу, дальше идёт таймер (ResearchSystem).
func start_research(owner_id: int, b: Building, research_id: String) -> String:
	var reason: String = check_research(owner_id, b, research_id)
	if reason != "":
		return reason
	_world.get_store(owner_id).spend(GameData.get_research(research_id).cost)
	_world.start_research(b, research_id)
	return ""


## Отменить исследование: цена возвращается целиком.
func cancel_research(owner_id: int, b: Building) -> String:
	if b == null or b.owner_id != owner_id or b.research_id == "":
		return "Нечего отменять"
	var r: ResearchDef = GameData.get_research(b.research_id)
	if r != null:
		var store: ResourceStore = _world.get_store(owner_id)
		for res_id: String in r.cost:
			store.add(res_id, r.cost[res_id])
	_world.stop_research(b)
	return ""
