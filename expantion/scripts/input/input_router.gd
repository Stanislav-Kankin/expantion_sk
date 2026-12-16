class_name InputRouter
extends Node
## Единый слой ввода: мышь, клавиатура и пальцы превращаются в одни и те же действия.
## Остальная игра слушает только сигналы ниже и не знает, откуда пришёл ввод.
##
## _unhandled_input получает только то, что не съел интерфейс (кнопки HUD),
## поэтому клик по кнопке не превращается в тап по карте.

## Сдвинуть мир на столько пикселей экрана (контент едет за пальцем).
signal pan_requested(screen_delta: Vector2)
## Зум: factor > 1 — приблизить, < 1 — отдалить; screen_pos — точка, к которой зумим.
signal zoom_requested(factor: float, screen_pos: Vector2)
## Короткое касание/клик без сдвига.
signal tapped(screen_pos: Vector2)
## Мышь сдвинулась (только настоящая мышь — для призрака здания под курсором).
signal pointer_moved(screen_pos: Vector2)
## Правый клик. Сейчас — отмена стройки, позже — приказ отряду.
signal secondary_clicked(screen_pos: Vector2)
## Esc — отменить текущее действие.
signal cancel_requested
## R — повернуть здание в режиме стройки.
signal rotate_requested
## Рамка выделения: ЛКМ с протяжкой на ПК, палец в режиме «Выделение» на телефоне.
signal box_changed(start_screen: Vector2, current_screen: Vector2)
signal box_finished(start_screen: Vector2, end_screen: Vector2)
signal pause_toggle_requested
signal speed_requested(index: int)

var _zoom_step: float = 1.1
var _keyboard_pan_speed: float = 900.0
var _tap_max_move: float = 12.0
var _tap_max_time_ms: int = 350
## Если в настройках включена эмуляция тача мышью — мышь приходит как касания,
## и обычные события мыши игнорируем, чтобы не обработать клик дважды.
var _mouse_enabled: bool = true
## Последний ввод был пальцем? Нужен, чтобы на телефоне просить подтверждение стройки.
var last_input_touch: bool = false
## Режим «Выделение» (кнопка в HUD): один палец рисует рамку вместо сдвига карты.
var box_mode: bool = false

## Активные пальцы: индекс касания -> позиция на экране.
var _touches: Dictionary[int, Vector2] = {}
var _pinch_prev_distance: float = 0.0
var _pinch_prev_center: Vector2 = Vector2.ZERO

var _middle_dragging: bool = false
## Кандидат в тап: палец/ЛКМ нажаты и почти не двигались.
var _tap_active: bool = false
var _tap_start_pos: Vector2 = Vector2.ZERO
var _tap_start_ms: int = 0
## Рамка: где начали и идёт ли она сейчас.
var _box_start: Vector2 = Vector2.ZERO
var _box_active: bool = false
var _left_down: bool = false


func _ready() -> void:
	_zoom_step = Config.get_float("camera/zoom_step", _zoom_step)
	_keyboard_pan_speed = Config.get_float("camera/keyboard_pan_speed", _keyboard_pan_speed)
	_tap_max_move = Config.get_float("input/tap_max_move_px", _tap_max_move)
	_tap_max_time_ms = Config.get_int("input/tap_max_time_ms", _tap_max_time_ms)
	_mouse_enabled = not ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse", false)


## Клавиатурный сдвиг камеры — непрерывный, поэтому в _process (реальный delta, не игровой).
func _process(delta: float) -> void:
	var dir: Vector2 = Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	if dir != Vector2.ZERO:
		# Камера едет вправо = мир едет влево, отсюда минус.
		pan_requested.emit(-dir * _keyboard_pan_speed * delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_on_drag(event)
	elif event is InputEventMouseButton:
		_on_mouse_button(event)
	elif event is InputEventMouseMotion:
		_on_mouse_motion(event)
	elif event is InputEventMagnifyGesture:
		zoom_requested.emit((event as InputEventMagnifyGesture).factor, (event as InputEventMagnifyGesture).position)
	elif event is InputEventPanGesture:
		pan_requested.emit(-(event as InputEventPanGesture).delta * 10.0)
	elif event is InputEventKey:
		_on_key(event)


# --- Тач ---

func _on_touch(event: InputEventScreenTouch) -> void:
	last_input_touch = true
	if event.pressed:
		_touches[event.index] = event.position
		if _touches.size() == 1:
			_start_tap(event.position)
			_box_start = event.position
		else:
			_box_active = false  # второй палец — щипок, рамку бросаем
			_tap_active = false  # второй палец — это уже щипок, не тап
		_reset_pinch()
	else:
		if _touches.size() == 1 and _is_tap(event.position):
			tapped.emit(event.position)
		elif _touches.size() == 1 and _box_active:
			box_finished.emit(_box_start, event.position)
		_box_active = false
		_touches.erase(event.index)
		_tap_active = false
		_reset_pinch()


func _on_drag(event: InputEventScreenDrag) -> void:
	_touches[event.index] = event.position
	if _touches.size() == 1:
		_update_tap(event.position)
		if box_mode:
			if not _tap_active:
				_box_active = true
				box_changed.emit(_box_start, event.position)
		else:
			pan_requested.emit(event.relative)
		return
	# Два пальца: зум по изменению расстояния, сдвиг по движению центра.
	var points: Array[Vector2] = _touches.values()
	var a: Vector2 = points[0]
	var b: Vector2 = points[1]
	var distance: float = a.distance_to(b)
	var center: Vector2 = (a + b) * 0.5
	if _pinch_prev_distance > 0.0:
		zoom_requested.emit(distance / _pinch_prev_distance, center)
		pan_requested.emit(center - _pinch_prev_center)
	_pinch_prev_distance = distance
	_pinch_prev_center = center


func _reset_pinch() -> void:
	_pinch_prev_distance = 0.0


# --- Мышь ---

func _on_mouse_button(event: InputEventMouseButton) -> void:
	# Касания пальцем Godot дублирует «эмулированной» мышью — их пропускаем, тач уже обработан.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if _mouse_enabled:
		last_input_touch = false
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				zoom_requested.emit(_zoom_step, event.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				zoom_requested.emit(1.0 / _zoom_step, event.position)
		MOUSE_BUTTON_MIDDLE:
			if _mouse_enabled:
				_middle_dragging = event.pressed
		MOUSE_BUTTON_RIGHT:
			if _mouse_enabled and event.pressed:
				secondary_clicked.emit(event.position)
		MOUSE_BUTTON_LEFT:
			if not _mouse_enabled:
				return
			_left_down = event.pressed
			if event.pressed:
				_start_tap(event.position)
				_box_start = event.position
			else:
				if _is_tap(event.position):
					tapped.emit(event.position)
				elif _box_active:
					box_finished.emit(_box_start, event.position)
				_tap_active = false
				_box_active = false


func _on_mouse_motion(event: InputEventMouseMotion) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or not _mouse_enabled:
		return
	last_input_touch = false
	pointer_moved.emit(event.position)
	if _middle_dragging:
		pan_requested.emit(event.relative)
	if _tap_active:
		_update_tap(event.position)
	# ЛКМ протянули дальше порога тапа — это рамка выделения.
	if _left_down and not _tap_active:
		_box_active = true
		box_changed.emit(_box_start, event.position)


# --- Клавиатура ---

func _on_key(event: InputEventKey) -> void:
	if event.is_action_pressed("ui_cancel"):
		cancel_requested.emit()
	elif event.is_action_pressed("build_rotate"):
		rotate_requested.emit()
	elif event.is_action_pressed("time_pause"):
		pause_toggle_requested.emit()
	elif event.is_action_pressed("time_speed_1"):
		speed_requested.emit(0)
	elif event.is_action_pressed("time_speed_2"):
		speed_requested.emit(1)
	elif event.is_action_pressed("time_speed_3"):
		speed_requested.emit(2)


# --- Распознавание тапа ---

func _start_tap(pos: Vector2) -> void:
	_tap_active = true
	_tap_start_pos = pos
	_tap_start_ms = Time.get_ticks_msec()


func _update_tap(pos: Vector2) -> void:
	if _tap_active and pos.distance_to(_tap_start_pos) > _tap_max_move:
		_tap_active = false


func _is_tap(pos: Vector2) -> bool:
	return _tap_active \
		and pos.distance_to(_tap_start_pos) <= _tap_max_move \
		and Time.get_ticks_msec() - _tap_start_ms <= _tap_max_time_ms
