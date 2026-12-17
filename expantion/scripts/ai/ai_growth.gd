class_name AIGrowth
extends RefCounted
## Рост ИИ одной фракции (этап 7.5): ремонт, улучшения, колонии на мобильных базах.
## Вызывается из AIController; меняет мир только через GameCommands.
##
## - Ремонт: самое важное повреждённое здание (база, потом стреляющие, потом остальные) —
##   на сколько хватает ресурсов. По одному за решение.
## - Колония: когда база достаточного уровня и колоний меньше предела, цена мобильной базы
##   откладывается (savings) — стройки, найм и улучшения её не тратят, — затем база заказывается.
## - Улучшения — только когда по порядку застройки строить нечего (economy_idle) и колонию не копим,
##   с учётом ресурсов, отложенных на стройки.
## - Мобильная база едет на выбранное место и разворачивается там.

const BASE_ID: String = "base"
const MCV_ID: String = "mcv"
## Сколько направлений вокруг главной базы пробовать для колонии.
const COLONY_DIRECTIONS: int = 16
## Сколько лучших мест для колонии проверять поиском пути.
const COLONY_PATH_CHECKS: int = 3

var owner_id: int = 0
var last_action: String = ""

var _world: WorldState
var _commands: GameCommands
var _units: UnitSystem
var _pathfinder: Pathfinder
var _controller: AIController
## Куда едет мобильная база: id юнита -> клетка. Не сохраняется — после загрузки место выберется заново.
var _mcv_targets: Dictionary[int, Vector2i] = {}
## Ресурсы, отложенные на мобильную базу: стройки и найм их не тратят.
var savings: Dictionary[String, int] = {}


func setup(controller: AIController, world: WorldState, commands: GameCommands, units: UnitSystem,
		pathfinder: Pathfinder) -> void:
	_controller = controller
	owner_id = controller.owner_id
	_world = world
	_commands = commands
	_units = units
	_pathfinder = pathfinder


func think(economy_idle: bool) -> void:
	last_action = ""
	_repair()
	drive_mcvs()
	var saving: bool = _start_colony()
	if not saving:
		_research()
	if economy_idle and not saving:
		_upgrade()


# --- Ремонт ---

func _repair() -> void:
	var below: float = float(GameData.ai_growth.get("repair_below", 0.7))
	var best: Building = null
	var best_rank: int = 99
	for b: Building in _world.get_buildings():
		if b.owner_id != owner_id or not b.constructed or b.repair_hp_left > 0:
			continue
		var max_hp: int = b.get_max_hp()
		if max_hp <= 0 or b.hp >= max_hp * below:
			continue
		var rank: int = 0 if b.def.capturable else (1 if b.def.attack_damage > 0 else 2)
		if rank < best_rank:
			best_rank = rank
			best = b
	if best == null:
		return
	var steps: int = _commands.get_repair_steps_affordable(owner_id, best)
	if steps > 0 and _commands.repair_building(owner_id, best, steps) == "":
		last_action = "repair " + best.def.id


# --- Исследования (этап 8.5) ---

## Каждое свободное здание развития берёт первое доступное исследование из research_order.
func _research() -> void:
	var order: Array = GameData.ai_growth.get("research_order", [])
	if order.is_empty():
		return
	for b: Building in _world.get_buildings():
		if b.owner_id != owner_id or not b.constructed or b.research_id != "" \
				or GameData.get_research_for(b.def.id).is_empty():
			continue
		for research_id: Variant in order:
			var r: ResearchDef = GameData.get_research(str(research_id))
			if r == null or r.building != b.def.id:
				continue
			if _commands.check_research(owner_id, b, r.id) != "" or not _controller.can_afford_cost(r.cost):
				continue
			if _commands.start_research(owner_id, b, r.id) == "":
				last_action = "research " + r.id
			break


# --- Улучшения ---

## true — улучшение начато или уже идёт (колонию в этот раз не начинаем).
func _upgrade() -> bool:
	for b: Building in _world.get_upgrading():
		if b.owner_id == owner_id:
			return true  # по одному за раз
	var main: Building = _world.get_storage(owner_id)
	if main == null:
		return false
	if _try_upgrade(main):
		return true
	var base_level: int = main.level
	for def_id: Variant in GameData.ai_growth.get("upgrade_order", []):
		# Сначала самые низкие по уровню здания этого типа.
		var best: Building = null
		for b: Building in _world.get_buildings():
			if b.owner_id == owner_id and b.constructed and b.def.id == str(def_id) and b.level < base_level \
					and (best == null or b.level < best.level):
				best = b
		if best != null and _try_upgrade(best):
			return true
	return false


func _try_upgrade(b: Building) -> bool:
	if _commands.check_upgrade(owner_id, b) != "" or not _controller.can_afford_cost(b.def.get_level_cost(b.level + 1)):
		return false
	if _commands.upgrade_building(owner_id, b) != "":
		return false
	last_action = "upgrade %s -> %d" % [b.def.id, b.level + 1]
	return true


# --- Колонии ---

## true — колония сейчас нужна и ресурсы копятся на неё (улучшения ждут).
func _start_colony() -> bool:
	savings.clear()
	var main: Building = _world.get_storage(owner_id)
	if main == null or main.level < int(GameData.ai_growth.get("colony_min_base_level", 2)):
		return false
	if _colonies_planned() >= 1 + int(GameData.ai_growth.get("max_colonies", 0)):
		return false
	var mcv: UnitDef = GameData.get_unit(MCV_ID)
	if mcv == null or not main.def.trains.has(MCV_ID) or not main.train_queue.is_empty():
		return false
	if not _controller.can_afford_cost(mcv.cost):
		# Копим, только если все нужные ресурсы где-то добываются.
		if _controller.lacks_income_for_cost(mcv.cost):
			return false
		savings = mcv.cost.duplicate()
		return true
	if _commands.train_unit(owner_id, main, MCV_ID) == "":
		last_action = "train mcv"
	return true


## Базы, распаковки, мобильные базы в пути и в очереди — всё, что станет базой.
func _colonies_planned() -> int:
	var n: int = _world.get_storages(owner_id).size()
	for b: Building in _world.get_sites():
		if b.owner_id == owner_id and b.unpacking:
			n += 1
	for u: Unit in _units.get_units():
		if u.owner_id == owner_id and u.def.deploys and not u.dead:
			n += 1
	for b: Building in _world.get_storages(owner_id):
		for unit_id: String in b.train_queue:
			if unit_id == MCV_ID:
				n += 1
	return n


## Мобильные базы: выбрать место, доехать, развернуть.
## Есть главная база — место для колонии вокруг неё; нет — ближайшее место вокруг самой машины.
func drive_mcvs() -> void:
	for u: Unit in _units.get_units():
		if u.owner_id != owner_id or not u.def.deploys or u.dead or u.moving:
			continue
		var target: Vector2i = _mcv_targets.get(u.id, Vector2i(-1, -1))
		if target.x < 0:
			target = _pick_colony_spot(u)
			if target.x < 0:
				continue
			_mcv_targets[u.id] = target
			var one: Array[Unit] = [u]
			_commands.move_units(owner_id, one, target)
			last_action = "mcv go %s" % target
			continue
		if u.pos.distance_to(Vector2(target)) <= 1.5:
			var reason: String = _commands.deploy_unit(owner_id, u)
			_mcv_targets.erase(u.id)
			last_action = "deploy" if reason == "" else "deploy failed: " + reason
		else:
			_mcv_targets.erase(u.id)  # встала не там (дорогу перегородили) — выберем место заново


## Место для колонии: по кругу вокруг главной базы на расстоянии colony_distance.
## Вся земля в радиусе территории базы — ничья, база туда встаёт, до места есть путь.
## Лучше — больше залежей рядом и дальше от врагов. (-1, -1) — места нет.
## Баз нет — ищем вокруг самой машины, от её места и до дальней границы colony_distance.
func _pick_colony_spot(mcv: Unit) -> Vector2i:
	var main: Building = _world.get_storage(owner_id)
	var base_def: BuildingDef = GameData.get_building(BASE_ID)
	var dist_range: Array = GameData.ai_growth.get("colony_distance", [25, 35])
	var center: Vector2 = mcv.pos
	var from_cell: Vector2i = Vector2i(mcv.pos.round())
	var d_min: int = 0
	if main != null:
		center = main.get_center()
		from_cell = main.cell
		d_min = int(dist_range[0])
	var res_radius: int = int(GameData.ai_growth.get("colony_resource_radius", 10))
	var land_radius: int = ceili(base_def.territory_radius)
	var enemies: Array[Vector2] = []
	for b: Building in _world.get_buildings():
		if b.def.capturable and _world.is_enemy(owner_id, b.owner_id):
			enemies.append(b.get_center())
	var scored: Array = []  # [очки, клетка]
	for d: int in range(d_min, int(dist_range[1]) + 1, 5):
		for i: int in COLONY_DIRECTIONS:
			var c: Vector2i = Vector2i((center + Vector2.from_angle(TAU * i / COLONY_DIRECTIONS) * d).round())
			@warning_ignore("integer_division")
			var origin: Vector2i = c - Vector2i((base_def.size.x - 1) / 2, (base_def.size.y - 1) / 2)
			if _world.check_position(owner_id, base_def, origin, false, true) != "":
				continue
			if not _land_is_free(c, land_radius):
				continue
			var score: float = _count_deposits(c, res_radius)
			var nearest_enemy: float = 1000.0
			for e: Vector2 in enemies:
				nearest_enemy = minf(nearest_enemy, Vector2(c).distance_to(e))
			score += nearest_enemy * 0.5
			scored.append([score, c])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for k: int in mini(COLONY_PATH_CHECKS, scored.size()):
		var c: Vector2i = scored[k][1]
		if c == from_cell or _pathfinder == null or not _pathfinder.find_path_to_adjacent(from_cell, c).is_empty():
			return c
	return Vector2i(-1, -1)


func _land_is_free(c: Vector2i, r: int) -> bool:
	for y: int in range(c.y - r, c.y + r + 1):
		for x: int in range(c.x - r, c.x + r + 1):
			var cell: Vector2i = Vector2i(x, y)
			if (cell - c).length_squared() <= r * r and _world.get_territory_owner(cell) != WorldState.NO_OWNER:
				return false
	return true


func _count_deposits(c: Vector2i, r: int) -> int:
	var n: int = 0
	for y: int in range(c.y - r, c.y + r + 1):
		for x: int in range(c.x - r, c.x + r + 1):
			if _world.get_deposit_id(Vector2i(x, y)) != "":
				n += 1
	return n
