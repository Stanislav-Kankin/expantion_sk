class_name GameCommands
extends Node
## Единые команды изменения мира. Игрок (через интерфейс) и ИИ пользуются только ими.
## Каждая команда сама всё проверяет и возвращает "" при успехе или причину отказа текстом.

var _world: WorldState


func setup(world: WorldState) -> void:
	_world = world


## Проверка без выполнения — для призрака здания и подсказок.
func check_place_building(owner_id: int, def_id: String, cell: Vector2i) -> String:
	var def: BuildingDef = GameData.get_building(def_id)
	if def == null or not def.buildable:
		return "Это здание нельзя построить"
	var reason: String = _world.check_position(owner_id, def, cell)
	if reason != "":
		return reason
	var missing: Dictionary[String, int] = _world.get_store(owner_id).get_missing(def.cost)
	if not missing.is_empty():
		return "Не хватает: " + GameData.format_cost(missing)
	return ""


## Этап 1: ресурсы списываются сразу, здание появляется сразу.
## На этапе 2 здесь появится «план стройки», куда рабочие носят ресурсы.
func place_building(owner_id: int, def_id: String, cell: Vector2i) -> String:
	var reason: String = check_place_building(owner_id, def_id, cell)
	if reason != "":
		return reason
	var def: BuildingDef = GameData.get_building(def_id)
	_world.get_store(owner_id).spend(def.cost)
	_world.add_building(owner_id, def, cell)
	return ""
