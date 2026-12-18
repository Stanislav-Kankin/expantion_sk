extends Node
## Справочники игры из data/: типы зданий, ресурсов и залежей. Только чтение.

const BUILDINGS_PATH: String = "res://data/buildings.json"
const RESOURCES_PATH: String = "res://data/resources.json"
const DEPOSITS_PATH: String = "res://data/deposits.json"
const JOBS_PATH: String = "res://data/job_categories.json"
const UNITS_PATH: String = "res://data/units.json"
const RESEARCH_PATH: String = "res://data/research.json"
const AI_PATH: String = "res://data/ai.json"
const TERRAIN_PATH: String = "res://data/terrain.json"

var _buildings: Dictionary[String, BuildingDef] = {}
## id ресурсов в порядке показа в интерфейсе.
var resource_ids: Array[String] = []
var _resource_names: Dictionary[String, String] = {}
var _resource_colors: Dictionary[String, Color] = {}
var _resource_icons: Dictionary[String, String] = {}
## id залежей в порядке из файла (порядок важен для генерации карты).
var deposit_ids: Array[String] = []
var _deposits: Dictionary[String, DepositDef] = {}
## Категории работ в порядке по умолчанию.
var job_category_ids: Array[String] = []
var _job_category_names: Dictionary[String, String] = {}
var _units: Dictionary[String, UnitDef] = {}
## Исследования (этап 8): id -> ResearchDef, в порядке из файла.
var _research: Dictionary[String, ResearchDef] = {}
## Уровни сложности ИИ в порядке показа.
var difficulty_ids: Array[String] = []
var _difficulty_names: Dictionary[String, String] = {}
var default_difficulty: String = ""
## Параметры сложностей ИИ: id -> словарь из data/ai.json (think_interval, max_sites...).
var _difficulties: Dictionary[String, Dictionary] = {}
## Блок economy из data/ai.json: порядок застройки и правила.
var ai_economy: Dictionary = {}
## Блок military из data/ai.json: найм и расстояния.
var ai_military: Dictionary = {}
## Блок growth из data/ai.json: ремонт, улучшения, колонии.
var ai_growth: Dictionary = {}
## Графика земли, залежей и препятствий (data/terrain.json). Только для отображения.
var terrain: Dictionary = {}


func _init() -> void:
	var b: Dictionary = _load_json(BUILDINGS_PATH).get("buildings", {})
	for def_id: String in b:
		var def: BuildingDef = BuildingDef.from_dict(def_id, b[def_id])
		def.upgrade_max_level = Config.get_int("upgrades/max_level", 1)
		def.upgrade_cost_share = Config.get_float("upgrades/cost_share", 0.5)
		def.upgrade_cost_share_per_level = Config.get_float("upgrades/cost_share_per_level", 0.05)
		_buildings[def_id] = def
	for r: Dictionary in _load_json(RESOURCES_PATH).get("resources", []):
		var res_id: String = str(r["id"])
		resource_ids.append(res_id)
		_resource_names[res_id] = str(r["name"])
		_resource_colors[res_id] = Color.from_string(str(r.get("color", "#ffffff")), Color.WHITE)
		_resource_icons[res_id] = str(r.get("icon", ""))
	var deps: Dictionary = _load_json(DEPOSITS_PATH).get("deposits", {})
	for dep_id: String in deps:
		deposit_ids.append(dep_id)
		_deposits[dep_id] = DepositDef.from_dict(dep_id, deps[dep_id])
	for c: Dictionary in _load_json(JOBS_PATH).get("categories", []):
		job_category_ids.append(str(c["id"]))
		_job_category_names[str(c["id"])] = str(c["name"])
	var units: Dictionary = _load_json(UNITS_PATH).get("units", {})
	for unit_id: String in units:
		_units[unit_id] = UnitDef.from_dict(unit_id, units[unit_id])
	var research: Dictionary = _load_json(RESEARCH_PATH).get("research", {})
	for research_id: String in research:
		_research[research_id] = ResearchDef.from_dict(research_id, research[research_id])
	_load_obstacles()
	terrain = _load_json(TERRAIN_PATH)
	var ai: Dictionary = _load_json(AI_PATH)
	for d: Dictionary in ai.get("difficulties", []):
		difficulty_ids.append(str(d["id"]))
		_difficulty_names[str(d["id"])] = str(d["name"])
		_difficulties[str(d["id"])] = d
	ai_economy = ai.get("economy", {})
	ai_military = ai.get("military", {})
	ai_growth = ai.get("growth", {})
	default_difficulty = str(ai.get("default_difficulty", difficulty_ids[0] if not difficulty_ids.is_empty() else ""))


func get_building(def_id: String) -> BuildingDef:
	if not _buildings.has(def_id):
		push_error("Нет здания в данных: %s" % def_id)
		return null
	return _buildings[def_id]


## Здания, которые можно выбрать в меню стройки (в порядке из файла).
## Вкладки меню «Строить»: [{id, name}] в порядке показа.
func get_build_groups() -> Array:
	return Config.get_value("build_groups/list", [])


func get_buildable() -> Array[BuildingDef]:
	var result: Array[BuildingDef] = []
	for def: BuildingDef in _buildings.values():
		if def.buildable:
			result.append(def)
	return result


## Препятствия (game_config obstacles/types): id в порядке из файла, названия, цвета.
var obstacle_ids: Array[String] = []
var _obstacle_names: Dictionary[String, String] = {}
var _obstacle_colors: Dictionary[String, Color] = {}


func _load_obstacles() -> void:
	var types: Dictionary = Config.get_value("obstacles/types", {})
	for obstacle_id: String in types:
		obstacle_ids.append(obstacle_id)
		_obstacle_names[obstacle_id] = str(types[obstacle_id].get("name", obstacle_id))
		_obstacle_colors[obstacle_id] = Color.from_string(str(types[obstacle_id].get("color", "#555555")), Color.GRAY)


func obstacle_name(obstacle_id: String) -> String:
	return _obstacle_names.get(obstacle_id, obstacle_id)


func obstacle_color(obstacle_id: String) -> Color:
	return _obstacle_colors.get(obstacle_id, Color.GRAY)


## Все здания (в порядке из файла), включая те, что нельзя строить (база).
func get_all_buildings() -> Array[BuildingDef]:
	var result: Array[BuildingDef] = []
	result.assign(_buildings.values())
	return result


func get_research(research_id: String) -> ResearchDef:
	return _research.get(research_id, null)


## Исследования, которые изучает это здание, в порядке из файла.
func get_research_for(building_id: String) -> Array[ResearchDef]:
	var result: Array[ResearchDef] = []
	for r: ResearchDef in _research.values():
		if r.building == building_id:
			result.append(r)
	return result


func get_unit(unit_id: String) -> UnitDef:
	if not _units.has(unit_id):
		push_error("Нет юнита в данных: %s" % unit_id)
		return null
	return _units[unit_id]


func get_deposit(dep_id: String) -> DepositDef:
	return _deposits.get(dep_id, null)


func job_category_name(cat_id: String) -> String:
	return _job_category_names.get(cat_id, cat_id)


## Параметры сложности (неизвестная — по умолчанию).
func get_difficulty(diff_id: String) -> Dictionary:
	return _difficulties.get(diff_id, _difficulties.get(default_difficulty, {}))


func difficulty_name(diff_id: String) -> String:
	return _difficulty_names.get(diff_id, diff_id)


func resource_name(res_id: String) -> String:
	return _resource_names.get(res_id, res_id)


## Путь к значку ресурса ("" — значка нет).
func resource_icon(res_id: String) -> String:
	return _resource_icons.get(res_id, "")


func resource_color(res_id: String) -> Color:
	return _resource_colors.get(res_id, Color.WHITE)


## Текст цены: «Дерево 3, Камень 2».
func format_cost(cost: Dictionary[String, int]) -> String:
	var parts: PackedStringArray = []
	for res_id: String in resource_ids:
		if cost.has(res_id):
			parts.append("%s %d" % [resource_name(res_id), cost[res_id]])
	return ", ".join(parts) if not parts.is_empty() else "бесплатно"


## Цена значками для IconButton (разметка BBCode): «[значок] 3  [значок] 2».
## Ресурс без значка — словом, как в format_cost.
func format_cost_rich(cost: Dictionary[String, int], icon_px: int = 24) -> String:
	var parts: PackedStringArray = []
	for res_id: String in resource_ids:
		if not cost.has(res_id):
			continue
		var icon: String = resource_icon(res_id)
		if icon != "" and ResourceLoader.exists(icon):
			parts.append("[img=%dx%d]%s[/img] %d" % [icon_px, icon_px, icon, cost[res_id]])
		else:
			parts.append("%s %d" % [resource_name(res_id), cost[res_id]])
	return "   ".join(parts) if not parts.is_empty() else "бесплатно"


func _load_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("Не удалось прочитать %s" % path)
	return {}
