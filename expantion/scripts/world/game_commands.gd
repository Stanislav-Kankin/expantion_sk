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
	# Ресурсы не проверяем: здание ставится в план, а носильщики довезут, когда ресурсы появятся.
	return _world.check_position(owner_id, def, cell)


## Ставит стройплощадку. Ресурсы со склада заберут носильщики (EconomySystem).
func place_building(owner_id: int, def_id: String, cell: Vector2i) -> String:
	var reason: String = check_place_building(owner_id, def_id, cell)
	if reason != "":
		return reason
	_world.add_building(owner_id, GameData.get_building(def_id), cell)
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
