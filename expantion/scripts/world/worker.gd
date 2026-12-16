class_name Worker
extends RefCounted
## Рабочий как данные: где он, куда идёт, что несёт. Решения за него принимает EconomySystem,
## рисует WorkersView. Отдельного узла на каждого рабочего нет — так дешевле, когда их сотни.

enum Kind { CARRIER, EXTRACTOR }
enum State { IDLE, WALKING, WORKING }
## Зачем он идёт — что делать по прибытии.
enum Step { NONE, TO_SITE, TO_DEPOSIT, TO_STORAGE, TO_HOME }

var id: int = 0
var owner_id: int = 0
var kind: Kind = Kind.CARRIER
## Здание, к которому привязан: база у носильщика, лесоруб у добытчика.
var home: Building = null

## Позиция в клетках (дробная: рабочий может быть между клетками). Целые = центр клетки.
var pos: Vector2 = Vector2.ZERO
## Оставшиеся клетки пути (без текущей).
var path: Array[Vector2i] = []
var state: State = State.IDLE
var step: Step = Step.NONE
## Таймер: для IDLE — когда снова искать работу, для WORKING — сколько ещё работать.
var timer: float = 0.0

## Цель текущего шага: клетка здания или залежи.
var goal_cell: Vector2i = Vector2i.ZERO
## Стройка, куда несёт груз.
var target_building: Building = null
var carry_res: String = ""
var carry_amount: int = 0


func get_cell() -> Vector2i:
	return Vector2i(roundi(pos.x), roundi(pos.y))


func is_carrying() -> bool:
	return carry_amount > 0
