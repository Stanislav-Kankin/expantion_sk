extends CanvasLayer
## Интерфейс поверх карты. CanvasLayer рисуется в координатах экрана и не двигается с камерой.
## Кнопки крупные — под палец. Списки кнопок строятся из данных (скорости, здания, ресурсы).

const BUTTON_SIZE: Vector2 = Vector2(96, 64)
const BUILD_BUTTON_SIZE: Vector2 = Vector2(250, 72)
const WARNING_COLOR: Color = Color(1.0, 0.35, 0.3)
const FONT_SIZE: int = 24
const SMALL_FONT_SIZE: int = 18
const TOAST_SECONDS: float = 1.8

## Нажата кнопка «Меню» — открывает main (меню в игре живёт отдельно от HUD).
signal menu_requested

var _world: WorldState
var _build: BuildController
var _commands: GameCommands
var _economy: EconomySystem
var _population: PopulationSystem
var _speed_buttons: Array[Button] = []
var _resource_labels: Dictionary[String, Label] = {}
var _build_buttons: Dictionary[String, Button] = {}
var _toast_tween: Tween
## Клетка, о которой показываем сводку (последний тап вне режима стройки).
var _selected_cell: Vector2i = Vector2i.ZERO
var _has_selection: bool = false
var _missions: MissionSystem
var _demolish_button: Button
## Панель ремонта: «Починить всё», «Сколько хватит», выбор объёма (−/+) и «Починить».
var _repair_panel: VBoxContainer
var _repair_all_button: Button
var _repair_afford_button: Button
var _repair_choice_label: Label
var _repair_choice_button: Button
## Выбранный объём ремонта в порциях по 100 HP (сбрасывается при выборе другого здания).
var _repair_choice_steps: int = 1
var _units: UnitSystem
var _selection: SelectionController
var _input: InputRouter
var _box_mode_button: Button
var _clear_selection_button: Button
## Кнопки найма в казарме: id юнита -> кнопка; и «Отменить найм».
var _train_buttons: Dictionary[String, Button] = {}
var _cancel_train_button: Button
## Первое нажатие «Снести» только просит подтвердить — второе сносит. Здесь id здания.
var _demolish_confirm_id: int = 0
var _mission_label: Label

## %Имя — доступ к узлу с флагом «уникальное имя в сцене», путь до него неважен.
@onready var _pause_button: Button = %PauseButton
@onready var _speed_box: HBoxContainer = %SpeedButtons
@onready var _cell_label: Label = %CellLabel
@onready var _resource_bar: HBoxContainer = %ResourceBar
@onready var _build_menu: GridContainer = %BuildMenu
@onready var _build_button: Button = %BuildButton
@onready var _build_panel: PanelContainer = %BuildPanel
@onready var _upgrade_button: Button = %UpgradeButton
@onready var _rotate_button: Button = %RotateButton
@onready var _confirm_button: Button = %ConfirmButton
@onready var _cancel_button: Button = %CancelButton
@onready var _toast: Label = %Toast
@onready var _priority_button: Button = %PriorityButton
@onready var _priority_panel: PanelContainer = %PriorityPanel
@onready var _priority_list: VBoxContainer = %PriorityList
@onready var _population_label: Label = %PopulationLabel


func _ready() -> void:
	var group: ButtonGroup = ButtonGroup.new()  # в группе нажата только одна кнопка
	for i: int in GameTime.speeds.size():
		var button: Button = _make_button("×" + _format_speed(GameTime.speeds[i]), BUTTON_SIZE, FONT_SIZE)
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(GameTime.set_speed_index.bind(i))
		_speed_box.add_child(button)
		_speed_buttons.append(button)

	_pause_button.pressed.connect(GameTime.toggle_pause)
	var menu_button: Button = _make_button("Меню", Vector2(120, 64), FONT_SIZE)
	menu_button.pressed.connect(menu_requested.emit)
	_pause_button.get_parent().add_child(menu_button)
	_pause_button.get_parent().move_child(menu_button, 0)

	# Строка текущей задачи — справа под ресурсами.
	_mission_label = _make_bar_label()
	_mission_label.add_theme_font_size_override("font_size", 20)
	_mission_label.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	_mission_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_mission_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_mission_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mission_label.offset_left = -16.0
	_mission_label.offset_right = -16.0
	_mission_label.offset_top = 58.0
	add_child(_mission_label)
	GameTime.speed_changed.connect(_on_speed_changed)
	EventBus.cell_tapped.connect(_on_cell_tapped)
	EventBus.message_shown.connect(_show_toast)
	_refresh_time()


## Вызывается из main после создания мира.
func setup(world: WorldState, build: BuildController, commands: GameCommands,
		economy: EconomySystem, population: PopulationSystem) -> void:
	_world = world
	_build = build
	_commands = commands
	_economy = economy
	_population = population

	_population.changed.connect(_refresh_population)
	_refresh_population()

	_priority_button.toggled.connect(func(on: bool) -> void: _priority_panel.visible = on)
	_world.priorities_changed.connect(func(_owner_id: int) -> void: _rebuild_priority_list())
	_rebuild_priority_list()

	for res_id: String in GameData.resource_ids:
		var label: Label = _make_bar_label()
		_resource_bar.add_child(label)
		_resource_labels[res_id] = label

	for def: BuildingDef in GameData.get_buildable():
		var text: String = "%s\n%s" % [def.display_name, GameData.format_cost(def.cost)]
		var button: Button = _make_button(text, BUILD_BUTTON_SIZE, SMALL_FONT_SIZE)
		button.toggle_mode = true
		button.pressed.connect(_on_build_button.bind(def.id))
		_build_menu.add_child(button)
		_build_buttons[def.id] = button

	_build_button.toggled.connect(func(on: bool) -> void: _build_panel.visible = on)
	_upgrade_button.pressed.connect(_on_upgrade_pressed)
	_demolish_button = _make_button("Снести", Vector2(220, 68), SMALL_FONT_SIZE)
	_demolish_button.position = Vector2(352, 168)
	_demolish_button.visible = false
	_demolish_button.pressed.connect(_on_demolish_pressed)
	add_child(_demolish_button)
	_build_repair_panel()
	_world.building_removed.connect(func(_b: Building) -> void:
		_refresh_info()
		_refresh_population())
	_world.hunger_changed.connect(func(_owner_id: int) -> void: _refresh_resources())
	_confirm_button.pressed.connect(_build.confirm)
	_rotate_button.pressed.connect(_build.rotate)
	_cancel_button.pressed.connect(_build.cancel)
	_world.get_store(WorldState.PLAYER_ID).changed.connect(func() -> void:
		_refresh_resources()
		_refresh_upgrade_button()
		_refresh_repair_button()
		_refresh_train_buttons())
	# Сводка обновляется, когда в мире что-то меняется (доставка, прогресс, выработка).
	var refresh_info: Callable = func(_arg: Variant) -> void:
		_refresh_info()
		_refresh_population()
	_world.building_added.connect(refresh_info)
	_world.building_changed.connect(refresh_info)
	_world.deposit_changed.connect(refresh_info)
	_build.state_changed.connect(_refresh_build)
	_build.ghost_changed.connect(_refresh_build)
	_refresh_resources()
	_refresh_build()


## Армия: счётчик, выделение и найм. Вызывается из main после setup.
func set_army(units: UnitSystem, selection: SelectionController, input: InputRouter) -> void:
	_units = units
	_selection = selection
	_input = input
	_units.units_changed.connect(func() -> void:
		_refresh_population()
		_refresh_train_buttons())

	# Снизу слева: «Выделение» (рамка пальцем) и «Снять выделение».
	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_left = 16.0
	bar.offset_bottom = -16.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	_box_mode_button = _make_button("Выделение", Vector2(170, 64), SMALL_FONT_SIZE)
	_box_mode_button.toggle_mode = true
	_box_mode_button.toggled.connect(func(on: bool) -> void: _input.box_mode = on)
	bar.add_child(_box_mode_button)
	_clear_selection_button = _make_button("", Vector2(200, 64), SMALL_FONT_SIZE)
	_clear_selection_button.pressed.connect(_selection.clear)
	bar.add_child(_clear_selection_button)
	_selection.changed.connect(_refresh_selection)
	_refresh_selection()

	# Найм в казарме — на месте кнопки «Улучшить» (у казармы уровней нет).
	var x: float = 16.0
	for unit_id: String in _all_trainable_units():
		var button: Button = _make_button("", Vector2(320, 68), SMALL_FONT_SIZE)
		button.position = Vector2(x, 244)
		button.visible = false
		button.pressed.connect(_on_train_pressed.bind(unit_id))
		add_child(button)
		_train_buttons[unit_id] = button
		x += 328.0
	_cancel_train_button = _make_button("Отменить найм", Vector2(220, 68), SMALL_FONT_SIZE)
	_cancel_train_button.position = Vector2(x, 244)
	_cancel_train_button.visible = false
	_cancel_train_button.pressed.connect(_on_cancel_train_pressed)
	add_child(_cancel_train_button)
	_refresh_population()


func set_box_mode(on: bool) -> void:
	if _box_mode_button != null:
		_box_mode_button.set_pressed_no_signal(on)
	if _input != null:
		_input.box_mode = on


func _refresh_selection() -> void:
	var n: int = _selection.get_selected().size()
	_clear_selection_button.visible = n > 0
	_clear_selection_button.text = "Снять выделение (%d)" % n


## Все юниты, которых где-либо нанимают (для кнопок найма).
func _all_trainable_units() -> Array[String]:
	var result: Array[String] = []
	for def: BuildingDef in GameData.get_buildable():
		for unit_id: String in def.trains:
			if not result.has(unit_id):
				result.append(unit_id)
	return result


func _selected_barracks() -> Building:
	var b: Building = _world.get_building_at(_selected_cell) if _has_selection else null
	if b == null or b.owner_id != WorldState.PLAYER_ID or not b.constructed or b.def.trains.is_empty():
		return null
	return b


func _refresh_train_buttons() -> void:
	if _units == null:
		return
	var b: Building = _selected_barracks()
	for unit_id: String in _train_buttons:
		var button: Button = _train_buttons[unit_id]
		button.visible = b != null and b.def.trains.has(unit_id)
		if button.visible:
			var def: UnitDef = GameData.get_unit(unit_id)
			button.text = "Нанять: %s\n%s" % [def.display_name, GameData.format_cost(def.cost)]
			button.disabled = _commands.check_train_unit(WorldState.PLAYER_ID, b, unit_id) != ""
	_cancel_train_button.visible = b != null and not b.train_queue.is_empty()


func _on_train_pressed(unit_id: String) -> void:
	var reason: String = _commands.train_unit(WorldState.PLAYER_ID, _selected_barracks(), unit_id)
	if reason != "":
		_show_toast(reason)


func _on_cancel_train_pressed() -> void:
	var reason: String = _commands.cancel_train_unit(WorldState.PLAYER_ID, _selected_barracks())
	if reason != "":
		_show_toast(reason)


func set_missions(missions: MissionSystem) -> void:
	_missions = missions
	_missions.changed.connect(_refresh_mission)
	_refresh_mission()


func _refresh_mission() -> void:
	_mission_label.text = _missions.get_text()


func _make_bar_label() -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	return label


func _make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE  # иначе Space «нажмёт» кнопку в фокусе
	button.custom_minimum_size = min_size
	button.add_theme_font_size_override("font_size", font_size)
	return button


# --- Время ---

func _on_speed_changed(_multiplier: float, _paused: bool) -> void:
	_refresh_time()


## Обновляем состояние кнопок без повторной отправки сигнала pressed.
func _refresh_time() -> void:
	_pause_button.set_pressed_no_signal(GameTime.paused)
	for i: int in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(i == GameTime.speed_index)


## 1.0 -> "1", 1.5 -> "1.5"
func _format_speed(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(value))
	return str(value)


# --- Ресурсы и стройка ---

func _refresh_resources() -> void:
	var store: ResourceStore = _world.get_store(WorldState.PLAYER_ID)
	for res_id: String in _resource_labels:
		_resource_labels[res_id].text = "%s: %d" % [GameData.resource_name(res_id), store.get_amount(res_id)]
	# Голод — пища красным с пометкой.
	var food: Label = _resource_labels.get("food")
	if food != null and _world.is_hungry(WorldState.PLAYER_ID):
		food.text += " (голод!)"
		food.add_theme_color_override("font_color", WARNING_COLOR)
	elif food != null:
		food.remove_theme_color_override("font_color")


func _refresh_population() -> void:
	var stats: Dictionary = _population.get_stats(WorldState.PLAYER_ID)
	_population_label.text = "Жители %d/%d · свободны %d" % [stats["total"], stats["limit"], stats["idle"]]
	if _units != null:
		_population_label.text += " · Армия %d/%d" % [_units.get_army_size(WorldState.PLAYER_ID),
			_units.get_army_limit(WorldState.PLAYER_ID)]


# --- Приоритеты работ ---

## Строки «1. Еда [↑] [↓]». Порядок меняется командой — как сделал бы и ИИ.
func _rebuild_priority_list() -> void:
	for child: Node in _priority_list.get_children():
		child.queue_free()
	var order: Array[String] = _world.get_job_priorities(WorldState.PLAYER_ID)
	for i: int in order.size():
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var label: Label = Label.new()
		label.text = "%d. %s" % [i + 1, GameData.job_category_name(order[i])]
		label.custom_minimum_size = Vector2(170, 0)
		label.add_theme_font_size_override("font_size", 22)
		row.add_child(label)
		var up: Button = _make_button("↑", Vector2(56, 48), 22)
		up.disabled = i == 0
		up.pressed.connect(_move_priority.bind(i, -1))
		row.add_child(up)
		var down: Button = _make_button("↓", Vector2(56, 48), 22)
		down.disabled = i == order.size() - 1
		down.pressed.connect(_move_priority.bind(i, 1))
		row.add_child(down)
		_priority_list.add_child(row)


func _move_priority(index: int, direction: int) -> void:
	var order: Array[String] = _world.get_job_priorities(WorldState.PLAYER_ID)
	var other: int = index + direction
	var tmp: String = order[index]
	order[index] = order[other]
	order[other] = tmp
	_commands.set_job_priorities(WorldState.PLAYER_ID, order)


func _on_build_button(def_id: String) -> void:
	# Повторное нажатие на выбранное здание — выйти из режима стройки.
	if _build.is_active() and _build.active_def.id == def_id:
		_build.cancel()
	else:
		_build.start(def_id)
		_build_button.button_pressed = false  # закрыть меню, чтобы не мешало ставить


func _refresh_build() -> void:
	var active_id: String = _build.active_def.id if _build.is_active() else ""
	for def_id: String in _build_buttons:
		_build_buttons[def_id].set_pressed_no_signal(def_id == active_id)
	_cancel_button.visible = _build.is_active()
	_rotate_button.visible = _build.can_rotate()
	_confirm_button.visible = _build.awaiting_confirm
	_confirm_button.disabled = _build.ghost_reason != ""


# --- Сообщения ---

func _on_cell_tapped(cell: Vector2i) -> void:
	_demolish_confirm_id = 0
	_repair_choice_steps = 1
	_selected_cell = cell
	_has_selection = true
	_refresh_info()


func _refresh_info() -> void:
	if _has_selection:
		_cell_label.text = _describe_cell(_selected_cell)
	_refresh_upgrade_button()
	_refresh_demolish_button()
	_refresh_repair_button()
	_refresh_train_buttons()


## Кнопка «Улучшить» видна, если выбрано своё здание с уровнями ниже максимума.
func _refresh_upgrade_button() -> void:
	var b: Building = _world.get_building_at(_selected_cell) if _has_selection else null
	if b == null or b.owner_id != WorldState.PLAYER_ID or not b.constructed \
			or b.def.get_max_level() <= 1 or b.level >= b.def.get_max_level():
		_upgrade_button.visible = false
		return
	_upgrade_button.visible = true
	var next: int = b.level + 1
	_upgrade_button.text = "Улучшить до ур. %d\n%s" % [next, GameData.format_cost(b.def.get_level_cost(next))]
	_upgrade_button.disabled = _commands.check_upgrade(WorldState.PLAYER_ID, b) != ""


func _on_upgrade_pressed() -> void:
	var b: Building = _world.get_building_at(_selected_cell)
	var reason: String = _commands.upgrade_building(WorldState.PLAYER_ID, b)
	if reason != "":
		_show_toast(reason)


## «Снести» — для своих зданий, которые можно сносить. Показывает, что вернётся.
func _refresh_demolish_button() -> void:
	var b: Building = _world.get_building_at(_selected_cell) if _has_selection else null
	if _commands.check_demolish(WorldState.PLAYER_ID, b) != "":
		_demolish_button.visible = false
		_demolish_confirm_id = 0
		return
	_demolish_button.visible = true
	var refund: Dictionary[String, int] = _commands.get_demolish_refund(b)
	var back: String = GameData.format_cost(refund) if not refund.is_empty() else "ничего"
	if _demolish_confirm_id == b.id:
		_demolish_button.text = "Точно снести?\nвернётся: %s" % back
	else:
		_demolish_button.text = "Снести\nвернётся: %s" % back


# --- Ремонт ---

func _build_repair_panel() -> void:
	_repair_panel = VBoxContainer.new()
	_repair_panel.position = Vector2(588, 168)
	_repair_panel.add_theme_constant_override("separation", 6)
	_repair_panel.visible = false
	add_child(_repair_panel)
	_repair_all_button = _make_button("", Vector2(380, 56), SMALL_FONT_SIZE)
	_repair_all_button.pressed.connect(func() -> void: _start_repair(_commands.get_repair_steps_needed(_repair_target())))
	_repair_panel.add_child(_repair_all_button)
	_repair_afford_button = _make_button("", Vector2(380, 56), SMALL_FONT_SIZE)
	_repair_afford_button.pressed.connect(func() -> void:
		_start_repair(_commands.get_repair_steps_affordable(WorldState.PLAYER_ID, _repair_target())))
	_repair_panel.add_child(_repair_afford_button)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_repair_panel.add_child(row)
	var minus: Button = _make_button("−", Vector2(56, 56), FONT_SIZE)
	minus.pressed.connect(func() -> void: _change_repair_choice(-1))
	row.add_child(minus)
	_repair_choice_label = _make_bar_label()
	_repair_choice_label.custom_minimum_size = Vector2(90, 56)
	_repair_choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_repair_choice_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_repair_choice_label)
	var plus: Button = _make_button("+", Vector2(56, 56), FONT_SIZE)
	plus.pressed.connect(func() -> void: _change_repair_choice(1))
	row.add_child(plus)
	_repair_choice_button = _make_button("", Vector2(160, 56), 16)
	_repair_choice_button.pressed.connect(func() -> void: _start_repair(_repair_choice_steps))
	row.add_child(_repair_choice_button)


## Своё готовое повреждённое здание, которое сейчас не ремонтируется, — или null.
func _repair_target() -> Building:
	var b: Building = _world.get_building_at(_selected_cell) if _has_selection else null
	if b == null or b.owner_id != WorldState.PLAYER_ID or not b.constructed or b.repair_hp_left > 0 \
			or b.hp >= b.def.get_level_hp(b.level):
		return null
	return b


func _refresh_repair_button() -> void:
	var b: Building = _repair_target()
	_repair_panel.visible = b != null
	if b == null:
		return
	var step_hp: int = _commands.get_repair_step_hp()
	var needed: int = _commands.get_repair_steps_needed(b)
	var affordable: int = _commands.get_repair_steps_affordable(WorldState.PLAYER_ID, b)
	_repair_choice_steps = clampi(_repair_choice_steps, 1, needed)
	_repair_all_button.text = "Починить всё: %s" % GameData.format_cost(_commands.get_repair_cost(needed))
	_repair_all_button.disabled = affordable < needed
	if affordable > 0:
		_repair_afford_button.text = "Сколько хватит: +%d HP (%s)" % [mini(affordable * step_hp, b.def.get_level_hp(b.level) - b.hp),
			GameData.format_cost(_commands.get_repair_cost(affordable))]
	else:
		_repair_afford_button.text = "Не хватает на ремонт: %s за %d HP" % [GameData.format_cost(_commands.get_repair_step_cost()), step_hp]
	_repair_afford_button.disabled = affordable <= 0
	_repair_choice_label.text = "+%d HP" % mini(_repair_choice_steps * step_hp, b.def.get_level_hp(b.level) - b.hp)
	_repair_choice_button.text = "Починить\n%s" % GameData.format_cost(_commands.get_repair_cost(_repair_choice_steps))
	_repair_choice_button.disabled = _repair_choice_steps > affordable


func _change_repair_choice(delta: int) -> void:
	_repair_choice_steps += delta
	_refresh_repair_button()


func _start_repair(steps: int) -> void:
	var reason: String = _commands.repair_building(WorldState.PLAYER_ID, _repair_target(), steps)
	if reason != "":
		_show_toast(reason)


func _on_demolish_pressed() -> void:
	var b: Building = _world.get_building_at(_selected_cell)
	if b == null:
		return
	if _demolish_confirm_id != b.id:
		_demolish_confirm_id = b.id
		_refresh_demolish_button()
		return
	_demolish_confirm_id = 0
	var reason: String = _commands.demolish_building(WorldState.PLAYER_ID, b)
	if reason != "":
		_show_toast(reason)


## Сводка по клетке: здание, стройка, залежь или просто клетка.
func _describe_cell(cell: Vector2i) -> String:
	var b: Building = _world.get_building_at(cell)
	if b != null:
		return _describe_building(b)
	var dep_id: String = _world.get_deposit_id(cell)
	if dep_id != "":
		var dep: DepositDef = GameData.get_deposit(dep_id)
		return "%s — осталось: %s %d" % [dep.display_name, GameData.resource_name(dep.resource), _world.get_deposit_amount(cell)]
	var text: String = "Клетка %d, %d" % [cell.x, cell.y]
	if _world.get_territory_owner(cell) == WorldState.PLAYER_ID:
		text += " · ваша территория"
	return text


func _describe_building(b: Building) -> String:
	var name_text: String = b.def.display_name
	if not b.constructed:
		if not b.is_fully_delivered():
			var parts: PackedStringArray = []
			for res_id: String in GameData.resource_ids:
				if b.def.cost.has(res_id):
					parts.append("%s %d/%d" % [GameData.resource_name(res_id), b.delivered.get(res_id, 0), b.def.cost[res_id]])
			return "%s — стройка, привезли: %s" % [name_text, ", ".join(parts)]
		return "%s — строится: %d%%" % [name_text, roundi(b.get_build_progress() * 100.0)]
	if b.def.get_max_level() > 1:
		name_text += " ур. %d" % b.level
	var parts: PackedStringArray = b.get_problems()
	if b.repair_hp_left > 0:
		parts.append("ремонт: ещё +%d HP" % b.repair_hp_left)
	if b.upgrading:
		parts.append("улучшение: %d%%" % roundi(b.upgrade_elapsed / b.def.get_level_time(b.level + 1) * 100.0))
	if parts.is_empty():
		if b.def.is_storage:
			parts.append("склад")
		elif b.def.job_slots > 0:
			parts.append("работает")
	if b.hp > 0:
		parts.append("HP %d/%d" % [b.hp, b.def.get_level_hp(b.level)])
	if b.def.housing_limit > 0:
		parts.append("жители %d/%d" % [b.residents, _population.get_house_limit(b)])
		var block: String = _population.get_growth_block(b)
		if block != "" and block != "лимит":
			parts.append("не растёт: " + block)
	if b.def.garbage_capacity > 0:
		parts.append("мусор %d/%d" % [floori(b.garbage), b.def.garbage_capacity])
	if not b.def.trains.is_empty() and _units != null:
		if b.train_queue.is_empty():
			parts.append("очередь найма пуста")
		else:
			parts.append("в очереди %d, найм %d%%" % [b.train_queue.size(), roundi(_units.get_train_progress(b) * 100.0)])
	if b.def.power_radius > 0.0:
		parts.append("питает радиус %s" % String.num(b.def.power_radius).replace(".", ","))
	if b.def.job_slots > 0:
		var slots: String = "%d" % b.def.job_slots
		if b.def.job_min > 1 and b.def.job_min < b.def.job_slots:
			slots = "%d (мин. %d)" % [b.def.job_slots, b.def.job_min]
		parts.append("%s: рабочих %d/%s" % [GameData.job_category_name(b.def.job_category),
			_economy.count_workers_at(b), slots])
	if parts.is_empty():
		return name_text
	return "%s — %s" % [name_text, ", ".join(parts)]


## Всплывающее сообщение: показать и плавно скрыть. Tween — анимация свойства во времени.
func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast.visible = true
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_SECONDS)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)
