class_name ResourceStore
extends RefCounted
## Склад ресурсов одной фракции.

signal changed

var _amounts: Dictionary[String, int] = {}


func get_amount(res_id: String) -> int:
	return _amounts.get(res_id, 0)


func add(res_id: String, amount: int) -> void:
	_amounts[res_id] = get_amount(res_id) + amount
	changed.emit()


## Чего не хватает для цены: {"stone": 2}. Пусто — хватает всего.
func get_missing(cost: Dictionary[String, int]) -> Dictionary[String, int]:
	var missing: Dictionary[String, int] = {}
	for res_id: String in cost:
		var lack: int = cost[res_id] - get_amount(res_id)
		if lack > 0:
			missing[res_id] = lack
	return missing


func can_afford(cost: Dictionary[String, int]) -> bool:
	return get_missing(cost).is_empty()


func spend(cost: Dictionary[String, int]) -> bool:
	if not can_afford(cost):
		return false
	for res_id: String in cost:
		_amounts[res_id] = get_amount(res_id) - cost[res_id]
	changed.emit()
	return true
