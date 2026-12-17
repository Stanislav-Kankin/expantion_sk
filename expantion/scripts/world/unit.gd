class_name Unit
extends RefCounted
## Боевой юнит как данные (как Worker): позиция, здоровье, приказ.
## Логика — в UnitSystem, отрисовка — в UnitsView. Отдельных узлов нет — их будут сотни.

var id: int = 0
var def: UnitDef = null
var owner_id: int = 0
var hp: int = 0
## Позиция в клетках (дробная). Целые = клетка, рисуется в её центре.
var pos: Vector2 = Vector2.ZERO
## Оставшиеся клетки пути (без текущей).
var path: Array[Vector2i] = []
## Куда приказано прийти (для перестройки пути, если дорогу перегородили).
var goal_cell: Vector2i = Vector2i.ZERO
var moving: bool = false
## Идёт по приказу «идти» (решение автора): по пути не стреляет и не встаёт, стреляет, когда дошёл.
## Приказ «атаковать» и погоня снимают флаг.
var marching: bool = false
## Приказ «атаковать»: цель — юнит или здание (одно из двух). Без приказа стреляет по ближайшему врагу в радиусе.
var target_unit: Unit = null
var target_building: Building = null
## Сколько ещё ждать до следующего выстрела.
var cooldown_left: float = 0.0
## Сколько ещё стоять после выстрела: стрелки стреляют только стоя (путь не сбрасывается).
var hold_left: float = 0.0
## Юнит погиб (ссылки на него могут ещё где-то лежать).
var dead: bool = false


## Наибольшее HP с учётом исследований: техника крепче после «Брони техники».
func get_max_hp() -> int:
	if def.vehicle:
		return roundi(def.hp * FactionMods.get_factor(owner_id, "vehicle_hp_pct"))
	return def.hp


func get_cell() -> Vector2i:
	return Vector2i(roundi(pos.x), roundi(pos.y))
