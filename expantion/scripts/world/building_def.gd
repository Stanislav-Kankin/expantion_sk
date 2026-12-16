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
	var housing: Dictionary = d.get("housing", {})
	def.housing_start = int(housing.get("start", 0))
	def.housing_limit = int(housing.get("limit", 0))
	def.work_radius = float(d.get("work_radius", 0))
	def.work_time = float(d.get("work_time", 0))
	var req: Dictionary = d.get("requires_nearby", {})
	def.required_deposit = str(req.get("deposit", ""))
	def.required_radius = float(req.get("radius", 0))
	return def
