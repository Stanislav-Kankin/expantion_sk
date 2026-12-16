class_name BuildingDef
extends RefCounted
## Описание типа здания из data/buildings.json (не конкретное здание на карте).
## RefCounted — лёгкий объект без узла в дереве сцены, удаляется сам, когда ссылок нет.

var id: String = ""
var display_name: String = ""
var letter: String = ""
var size: Vector2i = Vector2i.ONE
var territory_radius: float = 0.0
var cost: Dictionary[String, int] = {}
var buildable: bool = false
var color: Color = Color.WHITE
## Секунды стройки после доставки всех ресурсов.
var build_time: float = 0.0
## Склад: сюда носят добытое и отсюда берут на стройки.
var is_storage: bool = false
## Добыча: id залежи из deposits.json ("" — здание ничего не добывает).
var extracts: String = ""
## Рабочие места: категория (id из job_categories.json) и сколько мест. Занимают жители.
var job_category: String = ""
var job_slots: int = 0
## Минимум рабочих: ниже него здание стоит («мало рабочих»).
var job_min: int = 0
## Жильё: сколько жителей сразу и лимит (0 — не жилое здание).
var housing_start: int = 0
var housing_limit: int = 0
## Радиус, в котором добытчик ищет залежь.
var work_radius: float = 0.0
## Секунды добычи одной ходки.
var work_time: float = 0.0
## Условие места: в радиусе required_radius должна быть залежь required_deposit ("" — условия нет).
## Лесоруб — только у леса, каменоломня — у камня; позже рыбак — у воды.
var required_deposit: String = ""
var required_radius: float = 0.0
## Энергия: нужна ли зданию (по GDD-решению — всем, кроме базы и станции) и радиус питания станции.
var needs_power: bool = true
var power_radius: float = 0.0
## Производство без залежи (ферма): какой ресурс, сколько за цикл, секунд на цикл.
var produces: String = ""
var produce_amount: int = 0
var produce_time: float = 0.0
## Дом: сколько мусора вмещает. Полигон: здание-свалка, куда мусорщики несут мусор.
var garbage_capacity: int = 0
var is_landfill: bool = false
## HP здания без уровней (у базы HP берётся из levels).
var hp: int = 100
## Каких юнитов можно нанять в этом здании (id из units.json).
var trains: Array[String] = []
## Сколько солдат добавляет к лимиту армии (казарма — 8).
var army_capacity: int = 0
## Стрельба (маяк, башня): урон за выстрел, дальность в клетках от центра, секунд между выстрелами.
var attack_damage: int = 0
var attack_range: float = 0.0
var attack_cooldown: float = 1.0
## База: HP не падает ниже 1, вместо разрушения — захват пехотой.
var capturable: bool = false
## Можно ли снести командой игрока (база — нельзя).
var demolishable: bool = true
## Ставится линией: два нажатия — начало и конец (заграждение).
var line_build: bool = false
## Наибольшая длина линии в клетках.
var line_max_length: int = 1
## Уровни (база): по элементу на уровень, начиная с 1-го: {hp, cost, time}.
var levels: Array[Dictionary] = []


## Размер с учётом поворота на 90°.
func get_size(rotated: bool) -> Vector2i:
	return Vector2i(size.y, size.x) if rotated else size


func is_square() -> bool:
	return size.x == size.y


func get_max_level() -> int:
	return maxi(levels.size(), 1)


func get_level_hp(level: int) -> int:
	if levels.is_empty():
		return hp
	return int(levels[clampi(level, 1, levels.size()) - 1].get("hp", 0))


## Цена улучшения до уровня level ({} если такого уровня нет).
func get_level_cost(level: int) -> Dictionary[String, int]:
	var cost: Dictionary[String, int] = {}
	if level < 2 or level > levels.size():
		return cost
	var raw: Dictionary = levels[level - 1].get("cost", {})
	for res_id: String in raw:
		cost[res_id] = int(raw[res_id])
	return cost


func get_level_time(level: int) -> float:
	if level < 2 or level > levels.size():
		return 0.0
	return float(levels[level - 1].get("time", 0))


static func from_dict(def_id: String, d: Dictionary) -> BuildingDef:
	var def: BuildingDef = BuildingDef.new()
	def.id = def_id
	def.display_name = str(d.get("name", def_id))
	def.letter = str(d.get("letter", "?"))
	var s: Array = d.get("size", [1, 1])
	def.size = Vector2i(int(s[0]), int(s[1]))
	def.territory_radius = float(d.get("territory_radius", 0))
	var raw_cost: Dictionary = d.get("cost", {})
	for res_id: String in raw_cost:
		def.cost[res_id] = int(raw_cost[res_id])
	def.buildable = bool(d.get("buildable", false))
	def.color = Color.from_string(str(d.get("color", "#ffffff")), Color.WHITE)
	def.build_time = float(d.get("build_time", 0))
	def.is_storage = bool(d.get("is_storage", false))
	def.extracts = str(d.get("extracts", ""))
	var jobs: Dictionary = d.get("jobs", {})
	def.job_category = str(jobs.get("category", ""))
	def.job_slots = int(jobs.get("slots", 0))
	def.job_min = int(jobs.get("min", 1 if def.job_slots > 0 else 0))
	var housing: Dictionary = d.get("housing", {})
	def.housing_start = int(housing.get("start", 0))
	def.housing_limit = int(housing.get("limit", 0))
	def.work_radius = float(d.get("work_radius", 0))
	def.work_time = float(d.get("work_time", 0))
	def.needs_power = bool(d.get("needs_power", true))
	def.power_radius = float(d.get("power_radius", 0))
	var prod: Dictionary = d.get("produces", {})
	def.produces = str(prod.get("resource", ""))
	def.produce_amount = int(prod.get("amount", 0))
	def.produce_time = float(prod.get("time", 0))
	def.garbage_capacity = int(d.get("garbage_capacity", 0))
	def.is_landfill = bool(d.get("is_landfill", false))
	def.demolishable = bool(d.get("demolishable", true))
	def.hp = int(d.get("hp", def.hp))
	for unit_id: Variant in d.get("trains", []):
		def.trains.append(str(unit_id))
	def.army_capacity = int(d.get("army_capacity", 0))
	var attack: Dictionary = d.get("attack", {})
	def.attack_damage = int(attack.get("damage", 0))
	def.attack_range = float(attack.get("range", 0))
	def.attack_cooldown = float(attack.get("cooldown", 1.0))
	def.capturable = bool(d.get("capturable", false))
	def.line_build = bool(d.get("line_build", false))
	def.line_max_length = int(d.get("line_max_length", 1))
	for lvl: Dictionary in d.get("levels", []):
		def.levels.append(lvl)
	var req: Dictionary = d.get("requires_nearby", {})
	def.required_deposit = str(req.get("deposit", ""))
	def.required_radius = float(req.get("radius", 0))
	return def
