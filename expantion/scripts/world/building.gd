class_name Building
extends RefCounted
## Конкретное здание на карте (или стройплощадка). Только данные — рисует его BuildingsView.
##
## Жизнь здания: стройплощадка (ждёт ресурсы) -> стройка идёт (таймер) -> готово (constructed).

var id: int = 0
var def: BuildingDef = null
## Фракция-владелец (0 — игрок). Меняется при захвате.
var owner_id: int = 0
## Левая верхняя клетка здания.
var cell: Vector2i = Vector2i.ZERO
## Повёрнуто на 90° (ширина и высота меняются местами).
var rotated: bool = false
var constructed: bool = false
## Стройка: сколько уже принесли и сколько несут прямо сейчас.
var delivered: Dictionary[String, int] = {}
var incoming: Dictionary[String, int] = {}
## Склад: что лежит, сколько уже несут сюда добытчики и какие ресурсы принимает.
## Эти ресурсы входят в общий счёт фракции (ResourceStore); на базе лежит остальное.
var stock: Dictionary[String, int] = {}
var stock_incoming: Dictionary[String, int] = {}
var accepts: Dictionary[String, bool] = {}
## Своё время стройки вместо def.build_time (> 0): распаковка мобильной базы.
var build_time_override: float = 0.0
## Это распаковка мобильной базы: по готовности рядом появятся стартовые здания колонии.
var unpacking: bool = false
## Срочная стройка (решение автора, этап 8): носильщики везут ресурсы сюда раньше остальных.
var urgent: bool = false
## Сколько секунд идёт стройка после доставки.
var build_elapsed: float = 0.0
## Жилой дом: сколько жителей и сколько секунд копится рост следующего.
var residents: int = 0
var growth_elapsed: float = 0.0
## Мусор в доме (копится от жителей, вывозят мусорщики).
var garbage: float = 0.0
## Есть ли питание от энергостанции. Считает PowerSystem; для зданий без needs_power не важно.
var powered: bool = false
## Сколько жителей назначено на рабочие места здания. Считает PopulationSystem.
var worker_count: int = 0
## Уровень (база: 1–5), HP и улучшение в процессе.
var level: int = 1
var hp: int = 0
var upgrading: bool = false
var upgrade_elapsed: float = 0.0
## Особая причина простоя от экономики («рядом нет: лес»). "" — нет.
var status: String = ""
## Оплаченный, но ещё не восстановленный ремонт (HP). > 0 — идёт ремонт.
var repair_hp_left: int = 0
## Дробная часть восстановленного HP (HP растёт плавно, а хранится целым).
var repair_fraction: float = 0.0
## Сколько ещё ждать до следующего выстрела (маяк, башня).
var cooldown_left: float = 0.0
## Очередь найма (казарма): id юнитов по порядку; цена уже списана.
var train_queue: Array[String] = []
## Сколько секунд уже идёт найм первого в очереди.
var train_elapsed: float = 0.0
## Исследование в работе (этап 8): id или "" и сколько секунд уже идёт.
var research_id: String = ""
var research_elapsed: float = 0.0
## Добывающее здание: сколько игровых секунд вокруг нет ресурсов (дойдёт до порога — снос).
var depleted_elapsed: float = 0.0
## Через сколько секунд снос без ресурсов (заполняет EconomySystem из конфига, для подсказки).
var depleted_limit: float = 0.0


## HP и рабочие места с учётом уровня здания.
## Стреляющие здания (маяк, башня) получают бонус HP от исследований.
func get_max_hp() -> int:
	var base: int = def.get_level_hp(level)
	if def.attack_damage > 0:
		return roundi(base * FactionMods.get_factor(owner_id, "defense_hp_pct"))
	return base


## Радиус питания энергостанции с бонусом исследований.
func get_power_radius() -> float:
	if def.power_radius <= 0.0:
		return 0.0
	return def.power_radius + FactionMods.get_value(owner_id, "power_radius_add")


func get_job_slots() -> int:
	return def.get_job_slots(level)


## Проблемы готового здания — для «!» на карте и сводки. Пусто — всё работает.
func get_problems() -> PackedStringArray:
	var problems: PackedStringArray = []
	if not constructed:
		return problems
	if get_job_slots() > 0 and worker_count == 0:
		problems.append("нет рабочих")
	elif worker_count < def.job_min:
		problems.append("мало рабочих %d/%d" % [worker_count, def.job_min])
	if def.needs_power and not powered:
		problems.append("нет энергии")
	if def.garbage_capacity > 0 and garbage >= def.garbage_capacity:
		problems.append("мусор переполнен")
	if depleted_elapsed > 0.0:
		problems.append("ресурсы кончились, снос через %d с" % ceili(maxf(0.0, depleted_limit - depleted_elapsed)))
	elif status != "":
		problems.append(status)
	return problems


## Все клетки, которые занимает здание.
func get_cells() -> Array[Vector2i]:
	return footprint_cells(get_size(), cell)


## Центр здания в координатах клеток (для круга территории).
func get_center() -> Vector2:
	return footprint_center(get_size(), cell)


func get_size() -> Vector2i:
	return def.get_size(rotated)


## Прямоугольник клеток здания.
func get_rect() -> Rect2i:
	return Rect2i(cell, get_size())


## Клетка здания, ближайшая к точке (рабочие подходят к ближайшему краю, а не к углу).
func get_nearest_cell(from: Vector2i) -> Vector2i:
	var r: Rect2i = get_rect()
	return Vector2i(clampi(from.x, r.position.x, r.end.x - 1), clampi(from.y, r.position.y, r.end.y - 1))


## Сколько ещё надо привезти этого ресурса (без учёта того, что уже в пути).
func get_remaining_need(res_id: String) -> int:
	return def.cost.get(res_id, 0) - delivered.get(res_id, 0) - incoming.get(res_id, 0)


func is_fully_delivered() -> bool:
	for res_id: String in def.cost:
		if delivered.get(res_id, 0) < def.cost[res_id]:
			return false
	return true


## 0..1 — доля доставленных ресурсов.
func get_delivery_progress() -> float:
	var total: int = 0
	var done: int = 0
	for res_id: String in def.cost:
		total += def.cost[res_id]
		done += delivered.get(res_id, 0)
	return 1.0 if total == 0 else float(done) / total


## 0..1 — доля таймера стройки.
func get_build_progress() -> float:
	var time: float = get_build_time()
	return 1.0 if time <= 0.0 else clampf(build_elapsed / time, 0.0, 1.0)


func get_build_time() -> float:
	return build_time_override if build_time_override > 0.0 else def.build_time


static func footprint_cells(size: Vector2i, origin: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y: int in size.y:
		for x: int in size.x:
			cells.append(origin + Vector2i(x, y))
	return cells


static func footprint_center(size: Vector2i, origin: Vector2i) -> Vector2:
	return Vector2(origin) + Vector2(size - Vector2i.ONE) * 0.5
