extends CanvasLayer
## Интерфейс поверх карты. CanvasLayer рисуется в координатах экрана и не двигается с камерой.
## Кнопки крупные — под палец. Кнопки скоростей строятся из GameTime.speeds (из данных).

const BUTTON_SIZE: Vector2 = Vector2(96, 64)
const FONT_SIZE: int = 24

var _speed_buttons: Array[Button] = []

## %Имя — доступ к узлу с флагом «уникальное имя в сцене», путь до него неважен.
@onready var _pause_button: Button = %PauseButton
@onready var _speed_box: HBoxContainer = %SpeedButtons
@onready var _cell_label: Label = %CellLabel


func _ready() -> void:
	var group: ButtonGroup = ButtonGroup.new()  # в группе нажата только одна кнопка
	for i: int in GameTime.speeds.size():
		var button: Button = Button.new()
		button.text = "×" + _format_speed(GameTime.speeds[i])
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE  # иначе Space «нажмёт» кнопку в фокусе
		button.custom_minimum_size = BUTTON_SIZE
		button.add_theme_font_size_override("font_size", FONT_SIZE)
		button.pressed.connect(GameTime.set_speed_index.bind(i))
		_speed_box.add_child(button)
		_speed_buttons.append(button)

	_pause_button.pressed.connect(GameTime.toggle_pause)
	GameTime.speed_changed.connect(_on_speed_changed)
	EventBus.cell_tapped.connect(_on_cell_tapped)
	_refresh()


func _on_speed_changed(_multiplier: float, _paused: bool) -> void:
	_refresh()


## Обновляем состояние кнопок без повторной отправки сигнала pressed.
func _refresh() -> void:
	_pause_button.set_pressed_no_signal(GameTime.paused)
	for i: int in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(i == GameTime.speed_index)


## 1.0 -> "1", 1.5 -> "1.5"
func _format_speed(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(value))
	return str(value)


func _on_cell_tapped(cell: Vector2i) -> void:
	_cell_label.text = "Клетка: %d, %d" % [cell.x, cell.y]
