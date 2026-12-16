extends Node
## Общее игровое время: пауза и ускорение.
## Вся игровая логика берёт delta через GameTime.scaled(delta), а не напрямую,
## чтобы пауза и ускорение действовали везде одинаково.
## Камера и интерфейс используют обычный delta — они работают и на паузе.

## Сигнал — это событие, на которое можно подписаться (как callback в Python).
signal speed_changed(multiplier: float, paused: bool)

var speeds: Array[float] = []
var speed_index: int = 0
var paused: bool = false


func _ready() -> void:
	for s: Variant in Config.get_value("time/speeds", [1.0]):
		speeds.append(float(s))


## Текущий множитель: 0 на паузе, иначе выбранная скорость.
var multiplier: float:
	get:
		return 0.0 if paused else speeds[speed_index]


func scaled(delta: float) -> float:
	return delta * multiplier


func set_paused(value: bool) -> void:
	paused = value
	_emit()


func toggle_pause() -> void:
	set_paused(not paused)


## Выбор скорости по номеру (0 = x1, 1 = x2, ...). Заодно снимает паузу.
func set_speed_index(index: int) -> void:
	speed_index = clampi(index, 0, speeds.size() - 1)
	paused = false
	_emit()


func _emit() -> void:
	speed_changed.emit(multiplier, paused)
