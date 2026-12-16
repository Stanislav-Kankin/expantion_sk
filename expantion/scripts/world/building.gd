class_name Building
extends RefCounted
## Конкретное здание на карте. Только данные — рисует его BuildingsView.

var id: int = 0
var def: BuildingDef = null
## Фракция-владелец (0 — игрок). Меняется при захвате.
var owner_id: int = 0
## Левая верхняя клетка здания.
var cell: Vector2i = Vector2i.ZERO


## Все клетки, которые занимает здание.
func get_cells() -> Array[Vector2i]:
	return footprint_cells(def, cell)


## Центр здания в координатах клеток (для круга территории).
func get_center() -> Vector2:
	return footprint_center(def, cell)


static func footprint_cells(d: BuildingDef, origin: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y: int in d.size.y:
		for x: int in d.size.x:
			cells.append(origin + Vector2i(x, y))
	return cells


static func footprint_center(d: BuildingDef, origin: Vector2i) -> Vector2:
	return Vector2(origin) + Vector2(d.size - Vector2i.ONE) * 0.5
