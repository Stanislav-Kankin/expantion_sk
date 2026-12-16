class_name BuildController
extends Node
## Режим стройки игрока: выбранное здание, «призрак» на карте, подтверждение.
## ПК: призрак ходит за курсором, клик ставит. Тач: тап ставит призрак, кнопка «Подтвердить» строит.
## Сам мир не меняет — только через GameCommands.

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
	state_changed.emit()
	ghost_changed.emit()


func cancel() -> void:
	if not is_active():
		return
	active_def = null
	ghost_visible = false
	awaiting_confirm = false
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
	_set_ghost(cell)
	if is_touch:
		awaiting_confirm = true
		state_changed.emit()
		if ghost_reason != "":
			EventBus.message_shown.emit(ghost_reason)
	else:
		_place()


func confirm() -> void:
	if is_active() and awaiting_confirm:
		_place()


func _place() -> void:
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
	ghost_reason = _commands.check_place_building(WorldState.PLAYER_ID, active_def.id, get_ghost_origin(), rotated)
	ghost_changed.emit()
