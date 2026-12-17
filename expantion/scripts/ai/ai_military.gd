class_name AIMilitary
extends RefCounted
## Армия ИИ одной фракции (этап 7.4). Вызывается из AIController раз в его «ход мысли».
## Как и экономика, меняет мир только через GameCommands.
##
## Порядок решений:
## 1) найм стрелков, пока армия меньше лимита и хватает ресурсов (с запасом пищи);
## 2) враги на своей земле — все домашние стрелки бьют их;
## 3) враги на земле союзника, а дома тихо — домашние идут на помощь;
## 4) с first_attack_minute и при отряде attack_squad — атака ближайшей вражеской базы:
##    сначала стреляющие здания рядом с ней (маяки, башни), потом сама база, захват делает пехота;
## 5) остальные ждут у базы в сторону врага.

## Насколько далеко от базы-цели искать маяки и башни, которые надо снести первыми.
const DEFENSE_SEARCH_RADIUS: float = 12.0
## Дальше этого свободный стрелок идёт к точке сбора.
const RALLY_SLACK: float = 4.0

var owner_id: int = 0
var last_action: String = ""

var _world: WorldState
var _commands: GameCommands
## Нужен, чтобы не ждать ресурс, которого фракция вообще не добывает. Задаёт AIController.
var controller: AIController
var _units: UnitSystem
var _squad_size: int = 6
## Ресурсы, отложенные ростом (на мобильную базу), — на найм их не тратим. Задаёт AIController.
var savings: Dictionary[String, int] = {}
var _first_attack_time: float = 360.0
## Отряд в атаке и его цель (база врага). Не сохраняется: после загрузки ИИ соберёт отряд заново.
var _attackers: Array[Unit] = []
var _target_base: Building = null


func setup(id: int, world: WorldState, commands: GameCommands, units: UnitSystem, difficulty: Dictionary) -> void:
	owner_id = id
	_world = world
	_commands = commands
	_units = units
	_squad_size = int(difficulty.get("attack_squad", 6))
	_first_attack_time = float(difficulty.get("first_attack_minute", 6)) * 60.0


func think() -> void:
	last_action = ""
	_train()
	_attackers = _attackers.filter(func(u: Unit) -> bool: return not u.dead and u.owner_id == owner_id)
	var home: Array[Unit] = _home_units()
	var threats: Dictionary[int, Array] = _enemies_by_territory()
	var own_threats: Array = threats.get(owner_id, [])
	if not own_threats.is_empty():
		_engage(home, own_threats)
		last_action = "defend"
	else:
		var ally_threats: Array = _ally_threats(threats)
		if not ally_threats.is_empty() and not home.is_empty():
			_engage(home, ally_threats)
			last_action = "help ally"
		elif _attackers.is_empty() and _world.play_time >= _first_attack_time and home.size() >= _squad_size:
			_attackers = home
			_target_base = null
			last_action = "attack"
		else:
			_gather(home)
	if not _attackers.is_empty():
		_lead_attack()


# --- Найм ---

## Найм по составу армии (army_mix): в каждом здании найма — юнит, которого меньше всего
## относительно его веса. Не хватает ресурсов на него — здание ждёт (копим), а не нанимает дешёвых.
func _train() -> void:
	var mil: Dictionary = GameData.ai_military
	var mix: Dictionary = mil.get("army_mix", {})
	if mix.is_empty():
		mix = {str(mil.get("unit", "rifleman")): 1}
	var store: ResourceStore = _world.get_store(owner_id)
	var food_reserve: int = int(mil.get("food_reserve", 0))
	var counts: Dictionary[String, int] = _army_counts()
	for b: Building in _world.get_buildings():
		if b.owner_id != owner_id or not b.constructed or b.def.trains.is_empty() or b.train_queue.size() >= 1:
			continue
		var unit_id: String = _pick_unit(b, mix, counts)
		if unit_id == "":
			continue
		var reason: String = _units.check_train(owner_id, b, unit_id)
		if reason != "":
			return  # армия заполнена — в других зданиях тоже
		var def: UnitDef = GameData.get_unit(unit_id)
		if not _can_afford_saved(store, def.cost) or store.get_amount("food") - def.cost.get("food", 0) < food_reserve:
			continue
		if _commands.train_unit(owner_id, b, unit_id) == "":
			counts[unit_id] = counts.get(unit_id, 0) + 1


## Юнит для здания: доступный по уровню, с весом, с добываемыми ресурсами, самый «недобранный».
func _pick_unit(b: Building, mix: Dictionary, counts: Dictionary[String, int]) -> String:
	var best: String = ""
	var best_share: float = INF
	for unit_id: String in b.def.trains:
		var weight: float = float(mix.get(unit_id, 0))
		var def: UnitDef = GameData.get_unit(unit_id)
		if weight <= 0.0 or def == null or not def.army or b.level < def.requires_level:
			continue
		if controller != null and controller.lacks_income_for_cost(def.cost):
			continue
		var share: float = float(counts.get(unit_id, 0)) / weight
		if share < best_share:
			best_share = share
			best = unit_id
	return best


## Сколько юнитов каждого типа в армии, вместе с очередями найма.
func _army_counts() -> Dictionary[String, int]:
	var counts: Dictionary[String, int] = {}
	for u: Unit in _units.get_units():
		if u.owner_id == owner_id and not u.dead:
			counts[u.def.id] = counts.get(u.def.id, 0) + 1
	for b: Building in _world.get_buildings():
		if b.owner_id == owner_id:
			for unit_id: String in b.train_queue:
				counts[unit_id] = counts.get(unit_id, 0) + 1
	return counts


func _can_afford_saved(store: ResourceStore, cost: Dictionary[String, int]) -> bool:
	for res_id: String in cost:
		if store.get_amount(res_id) - savings.get(res_id, 0) < cost[res_id]:
			return false
	return true


# --- Кто где ---

## Армия дома: живые солдаты, не ушедшие в атаку.
func _home_units() -> Array[Unit]:
	var result: Array[Unit] = []
	for u: Unit in _units.get_units():
		if u.owner_id == owner_id and u.def.army and not u.dead and not _attackers.has(u):
			result.append(u)
	return result


## Вражеские (для нас) солдаты по владельцу земли, на которой стоят: фракция -> юниты.
## Нужны только наша земля и земля союзников.
func _enemies_by_territory() -> Dictionary[int, Array]:
	var result: Dictionary[int, Array] = {}
	for u: Unit in _units.get_units():
		if u.dead or not u.def.army or not _world.is_enemy(owner_id, u.owner_id):
			continue
		var land: int = _world.get_territory_owner(u.get_cell())
		if land == WorldState.NO_OWNER or (land != owner_id and _world.is_enemy(owner_id, land)):
			continue
		if not result.has(land):
			result[land] = []
		result[land].append(u)
	return result


func _ally_threats(threats: Dictionary[int, Array]) -> Array:
	for land: int in threats:
		if land != owner_id:
			return threats[land]
	return []


## Каждый свободный солдат атакует ближайшего из врагов.
func _engage(squad: Array[Unit], enemies: Array) -> void:
	for u: Unit in squad:
		if u.target_unit != null and not u.target_unit.dead:
			continue
		var best: Unit = null
		var best_d: float = INF
		for e: Unit in enemies:
			if not _can_hit(u, e):
				continue  # танк не бьёт самолёт, ракетный танк — юнитов, подрывник — никого
			var d: float = u.pos.distance_squared_to(e.pos)
			if d < best_d:
				best_d = d
				best = e
		if best != null:
			var one: Array[Unit] = [u]
			_commands.attack(owner_id, one, best, null)


## Свободные солдаты собираются у базы в сторону врага.
func _gather(home: Array[Unit]) -> void:
	var main: Building = _world.get_storage(owner_id)
	if main == null:
		return
	var rally: Vector2 = main.get_center() + get_enemy_direction() * float(GameData.ai_military.get("rally_distance", 6))
	var far: Array[Unit] = []
	for u: Unit in home:
		if not u.moving and u.target_unit == null and u.target_building == null \
				and u.pos.distance_to(rally) > RALLY_SLACK:
			far.append(u)
	if not far.is_empty():
		_commands.move_units(owner_id, far, Vector2i(rally.round()))


# --- Атака ---

func _lead_attack() -> void:
	if _target_base == null or not _world.has_building(_target_base) \
			or not _world.is_enemy(owner_id, _target_base.owner_id):
		_target_base = _nearest_enemy_base()  # база захвачена или пропала — следующая
	if _target_base == null:
		_attackers.clear()
		return
	var target: Building = _defense_near(_target_base)
	if target == null:
		target = _target_base
	var idle: Array[Unit] = []
	for u: Unit in _attackers:
		if u.target_building != target and u.target_unit == null:
			idle.append(u)
	if not idle.is_empty():
		_commands.attack(owner_id, idle, null, target)
	if last_action == "":
		last_action = "attacking " + target.def.id


## Ближайшая к нашей главной базе вражеская база.
func _nearest_enemy_base() -> Building:
	var from: Vector2 = _main_center()
	var best: Building = null
	var best_d: float = INF
	for b: Building in _world.get_buildings():
		if b.def.capturable and b.constructed and _world.is_enemy(owner_id, b.owner_id):
			var d: float = from.distance_squared_to(b.get_center())
			if d < best_d:
				best_d = d
				best = b
	return best


## Маяк или башня владельца базы рядом с ней — их сносим первыми.
func _defense_near(base: Building) -> Building:
	var best: Building = null
	var best_d: float = INF
	var center: Vector2 = base.get_center()
	for b: Building in _world.get_buildings():
		if b.owner_id != base.owner_id or b.def.attack_damage <= 0:
			continue
		var d: float = center.distance_to(b.get_center())
		if d <= DEFENSE_SEARCH_RADIUS and d < best_d:
			best_d = d
			best = b
	return best


func _can_hit(u: Unit, target: Unit) -> bool:
	if not u.def.targets_units or u.def.explodes:
		return false
	return u.def.hits_air if target.def.air else u.def.hits_ground


# --- Общее ---

func _main_center() -> Vector2:
	var main: Building = _world.get_storage(owner_id)
	return main.get_center() if main != null else Vector2.ZERO


## Единичный вектор от главной базы к ближайшей вражеской базе (нет врагов — вниз).
func get_enemy_direction() -> Vector2:
	var enemy: Building = _nearest_enemy_base()
	if enemy == null:
		return Vector2.DOWN
	var dir: Vector2 = enemy.get_center() - _main_center()
	return dir.normalized() if dir.length() > 0.01 else Vector2.DOWN
