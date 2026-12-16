extends Node
## Справочники игры из data/: типы зданий и ресурсов. Только чтение.

const BUILDINGS_PATH: String = "res://data/buildings.json"
const RESOURCES_PATH: String = "res://data/resources.json"

var _buildings: Dictionary[String, BuildingDef] = {}
## id ресурсов в порядке показа в интерфейсе.
var resource_ids: Array[String] = []
var _resource_names: Dictionary[String, String] = {}


func _init() -> void:
	var b: Dictionary = _load_json(BUILDINGS_PATH).get("buildings", {})
	for def_id: String in b:
		_buildings[def_id] = BuildingDef.from_dict(def_id, b[def_id])
	for r: Dictionary in _load_json(RESOURCES_PATH).get("resources", []):
		resource_ids.append(str(r["id"]))
		_resource_names[str(r["id"])] = str(r["name"])


func get_building(def_id: String) -> BuildingDef:
	if not _buildings.has(def_id):
		push_error("Нет здания в данных: %s" % def_id)
		return null
	return _buildings[def_id]


## Здания, которые можно выбрать в меню стройки (в порядке из файла).
func get_buildable() -> Array[BuildingDef]:
	var result: Array[BuildingDef] = []
	for def: BuildingDef in _buildings.values():
		if def.buildable:
			result.append(def)
	return result


func resource_name(res_id: String) -> String:
	return _resource_names.get(res_id, res_id)


## Текст цены: «Дерево 3, Камень 2».
func format_cost(cost: Dictionary[String, int]) -> String:
	var parts: PackedStringArray = []
	for res_id: String in resource_ids:
		if cost.has(res_id):
			parts.append("%s %d" % [resource_name(res_id), cost[res_id]])
	return ", ".join(parts) if not parts.is_empty() else "бесплатно"


func _load_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("Не удалось прочитать %s" % path)
	return {}
