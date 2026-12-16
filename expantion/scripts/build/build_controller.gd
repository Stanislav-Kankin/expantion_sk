class_name BuildController
extends Node
## Режим стройки игрока: выбранное здание, «призрак» на карте, подтверждение.
## ПК: призрак ходит за курсором, клик ставит. Тач: тап ставит призрак, кнопка «Подтвердить» строит.
## Сам мир не меняет — только через GameCommands.
## Линейные здания (заграждение): первое нажатие — начало линии, второе — конец.
## ПК: линия тянется за курсором, второй клик ставит. Тач: второе нажатие ставит конец, «Подтвердить» строит.

signal state_changed
signal ghost_changed

var active_def: BuildingDef = null
## Клетка под курсором/пальцем — центр здания (для 3×3 база ставится вокруг неё).
var ghost_cell: Vector2i = Vector2i.ZERO
## Повёрнуто ли здание на 90° (клавиша R / кнопка «Повернуть»).
var rotated: bool = false
var ghost_visible: bool = false
## "" — сюда строить можно, иначе причина.
var ghost_reason: String = ""
## Тач: призрак поставлен, ждём кнопку «Подтвердить».
var awaiting_confirm: bool = false
## Линия: начало уже выбрано, ждём конец.
var line_started: bool = false
var line_start: Vector2i = Vector2i.ZERO
## Для линии: можно ли строить на каждой клетке (по порядку get_ghost_cells()).
var ghost_cells_ok: Array[bool] = []

var _commands: GameCommands


func setup(commands: GameCommands, world: WorldState) -> void:
	_commands = commands
	# Ресурсы или территория изменились — цвет призрака мог поменяться.
	world.territory_changed.connect(_recheck)
	world.get_store(WorldState.PLAYER_ID).changed.connect(_recheck)


func is_active() -> bool:
	return active_def != null


func start(def_id: String) -> void:
	active_def = GameData.get_building(def_id)
	rotated = false
	ghost_visible = false
	awaiting_confirm = false
	line_started = false
	if is_line_mode():
		EventBus.message_shown.emit("Нажмите начало линии, потом её конец")
	state_changed.emit()
	ghost_changed.emit()


func is_line_mode() -> bool:
	return is_active() and active_def.line_build


## Клетки призрака линии: от начала до клетки под курсором (до выбора начала — одна клетка).
func get_ghost_cells() -> Array[Vector2i]:
	var from: Vector2i = line_start if line_started else ghost_cell
	return GameCommands.line_cells(from, ghost_cell, active_def.line_max_length)


func cancel() -> void:
	if not is_active():
		return
	active_def = null
	ghost_visible = false
	awaiting_confirm = false
	line_started = false
	state_changed.emit()
	ghost_changed.emit()


## Левая верхняя клетка здания так, чтобы ghost_cell была его центром.
func get_ghost_origin() -> Vector2i:
	var size: Vector2i = get_ghost_size()
	@warning_ignore("integer_division")
	return ghost_cell - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)


func get_ghost_size() -> Vector2i:
	return active_def.get_size(rotated) if active_def != null else Vector2i.ONE


func can_rotate() -> bool:
	return is_active() and not active_def.is_square()


func rotate() -> void:
	if not can_rotate():
		return
	rotated = not rotated
	state_changed.emit()
	_recheck()


## Курсор мыши над клеткой.
func hover(cell: Vector2i) -> void:
	if is_active() and not awaiting_confirm:
		_set_ghost(cell)


func tap(cell: Vector2i, is_touch: bool) -> void:
	if not is_active():
		return
	if is_line_mode():
		_tap_line(cell, is_touch)
		return
	_set_ghost(cell)
	if is_touch:
		awaiting_confirm = true
		state_changed.emit()
		if ghost_reason != "":
			EventBus.message_shown.emit(ghost_reason)
	else:
		_place()


func _tap_line(cell: Vector2i, is_touch: bool) -> void:
	if not line_started:
		line_start = cell
		line_started = true
		_set_ghost(cell)
		state_changed.emit()
		return
	_set_ghost(cell)
	if is_touch:
		awaiting_confirm = true  # следующие нажатия двигают конец линии
		state_changed.emit()
		if ghost_reason != "":
			EventBus.message_shown.emit(ghost_reason)
	else:
		_place()


func confirm() -> void:
	if is_active() and awaiting_confirm:
		_place()


func _place() -> void:
	if is_line_mode():
		var total: int = get_ghost_cells().size()
		var placed: int = _commands.place_line(WorldState.PLAYER_ID, active_def.id, line_start, ghost_cell)
		if placed == 0:
			EventBus.message_shown.emit(ghost_reason if ghost_reason != "" else "Здесь строить нельзя")
			return
		if placed < total:
			EventBus.message_shown.emit("Поставлено %d из %d, остальные клетки заняты" % [placed, total])
		cancel()
		return
	var reason: String = _commands.place_building(WorldState.PLAYER_ID, active_def.id, get_ghost_origin(), rotated)
	if reason == "":
		cancel()  # построили — выходим из режима стройки
	else:
		EventBus.message_shown.emit(reason)


func _set_ghost(cell: Vector2i) -> void:
	ghost_cell = cell
	ghost_visible = true
	_recheck()


func _recheck() -> void:
	if not is_active() or not ghost_visible:
		return
	if is_line_mode():
		_recheck_line()
		return
	ghost_reason = _commands.check_place_building(WorldState.PLAYER_ID, active_def.id, get_ghost_origin(), rotated)
	ghost_changed.emit()


## Линия: проверяем каждую клетку. Строить можно, если подходит хоть одна.
func _recheck_line() -> void:
	ghost_cells_ok.clear()
	var first_reason: String = ""
	var any_ok: bool = false
	for cell: Vector2i in get_ghost_cells():
		var reason: String = _commands.check_place_building(WorldState.PLAYER_ID, active_def.id, cell, false)
		ghost_cells_ok.append(reason == "")
		if reason == "":
			any_ok = true
		elif first_reason == "":
			first_reason = reason
	ghost_reason = "" if any_ok else first_reason
	ghost_changed.emit()
