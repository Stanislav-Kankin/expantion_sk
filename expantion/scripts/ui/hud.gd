extends CanvasLayer
## Интерфейс поверх карты. CanvasLayer рисуется в координатах экрана и не двигается с камерой.
## Кнопки крупные — под палец. Списки кнопок строятся из данных (скорости, здания, ресурсы).

const BUTTON_SIZE: Vector2 = Vector2(96, 64)
const BUILD_BUTTON_SIZE: Vector2 = Vector2(330, 84)
## Картинка здания на кнопке меню «Строить» — не шире стольких точек.
const BUILD_ICON_SIZE: int = 64
## Колонок в меню «Строить» (с картинками кнопки шире — 3, а не 4).
const BUILD_COLUMNS: int = 3
## Значок ресурса в верхней строке, px.
const RESOURCE_ICON_SIZE: int = 36
const WARNING_COLOR: Color = Color(1.0, 0.35, 0.3)
const FONT_SIZE: int = 24
const SMALL_FONT_SIZE: int = 18
const TOAST_SECONDS: float = 1.8

## Нажата кнопка «Меню» — открывает main (меню в игре живёт отдельно от HUD).
signal menu_requested
## Игрок нажал на здание (любое, и чужое тоже) или снял выбор (null) — для кругов радиусов.
signal building_selected(b: Building)

var _world: WorldState
var _build: BuildController
var _commands: GameCommands
var _deploy_button: Button
var _economy: EconomySystem
var _population: PopulationSystem
var _speed_buttons: Array[Button] = []
var _resource_labels: Dictionary[String, Label] = {}
var _build_buttons: Dictionary[String, Button] = {}
var _build_tab_buttons: Dictionary[String, Button] = {}
## Открытая вкладка меню «Строить».
var _build_group: String = ""
var _build_empty_label: Label = Label.new()
var _toast_tween: Tween
## Клетка, о которой показываем сводку (последний тап вне режима стройки).
var _selected_cell: Vector2i = Vector2i.ZERO
var _has_selection: bool = false
var _missions: MissionSystem
## Меню своего здания над ним: снос, ремонт, улучшение, найм.
var _building_menu: BuildingMenu
var _units: UnitSystem
var _selection: SelectionController
var _input: InputRouter
var _box_mode_button: Button
var _clear_selection_button: Button
var _mission_label: Label
## Миникарта (публичная — для тестов).
var minimap: Minimap

## %Имя — доступ к узлу с флагом «уникальное имя в сцене», путь до него неважен.
@onready var _pause_button: Button = %PauseButton
@onready var _speed_box: HBoxContainer = %SpeedButtons
@onready var _cell_label: Label = %CellLabel
@onready var _resource_bar: HBoxContainer = %ResourceBar
@onready var _build_menu: GridContainer = %BuildMenu
## Вкладки меню «Строить» (группы зданий из данных).
@onready var _build_tabs: HBoxContainer = %BuildTabs
@onready var _build_button: Button = %BuildButton
@onready var _build_panel: PanelContainer = %BuildPanel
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
		var icon: Texture2D = SpriteCache.get_square_texture(GameData.resource_icon(res_id))
		if icon != null:
			# Значок и число рядом; название — подсказкой при наведении мыши на значок.
			var cell: HBoxContainer = HBoxContainer.new()
			cell.add_theme_constant_override("separation", 4)
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE  # нажатия мимо значка идут в игру
			var picture: TextureRect = TextureRect.new()
			picture.tooltip_text = GameData.resource_name(res_id)
			picture.mouse_filter = Control.MOUSE_FILTER_PASS
			picture.texture = icon
			picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			picture.custom_minimum_size = Vector2(RESOURCE_ICON_SIZE, RESOURCE_ICON_SIZE)
			picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			cell.add_child(picture)
			cell.add_child(label)
			_resource_bar.add_child(cell)
		else:
			_resource_bar.add_child(label)
		_resource_labels[res_id] = label

	for def: BuildingDef in GameData.get_buildable():
		var button: IconButton = IconButton.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = BUILD_BUTTON_SIZE
		button.add_theme_font_size_override("font_size", SMALL_FONT_SIZE)
		# Картинка здания слева (та же, что на карте); текст — справа от неё, длинная цена переносится.
		button.icon = SpriteCache.get_square_texture(def.sprite)
		button.expand_icon = false
		button.add_theme_constant_override("icon_max_width", BUILD_ICON_SIZE)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.wrap = true
		button.set_rich_text("%s\n%s" % [def.display_name, GameData.format_cost_rich(def.cost)])
		button.toggle_mode = true
		button.pressed.connect(_on_build_button.bind(def.id))
		_build_menu.add_child(button)
		_build_buttons[def.id] = button
	_build_menu.columns = BUILD_COLUMNS
	_build_empty_label.text = "Пока пусто"
	_build_empty_label.add_theme_font_size_override("font_size", SMALL_FONT_SIZE)
	_build_menu.add_child(_build_empty_label)
	# ButtonGroup — нажатой может быть только одна вкладка (как радиокнопки).
	var tab_group: ButtonGroup = ButtonGroup.new()
	for g: Variant in GameData.get_build_groups():
		var tab: Button = _make_button(str(g["name"]), Vector2(150, 52), SMALL_FONT_SIZE)
		tab.toggle_mode = true
		tab.button_group = tab_group
		# Выбранная вкладка — жёлтым текстом.
		for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
			tab.add_theme_color_override(state, Color(1.0, 0.85, 0.3))
		tab.pressed.connect(_show_build_group.bind(str(g["id"])))
		_build_tabs.add_child(tab)
		_build_tab_buttons[str(g["id"])] = tab
	if not _build_tab_buttons.is_empty():
		_show_build_group(_build_tab_buttons.keys()[0])

	_build_button.toggled.connect(func(on: bool) -> void: _build_panel.visible = on)
	_world.building_removed.connect(func(_b: Building) -> void:
		_refresh_info()
		_refresh_population())
	_world.hunger_changed.connect(func(_owner_id: int) -> void: _refresh_resources())
	_confirm_button.pressed.connect(_build.confirm)
	_rotate_button.pressed.connect(_build.rotate)
	_cancel_button.pressed.connect(_build.cancel)
	_world.get_store(WorldState.PLAYER_ID).changed.connect(func() -> void:
		_refresh_resources())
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


## Показать в меню «Строить» только здания одной вкладки.
func _show_build_group(group_id: String) -> void:
	_build_group = group_id
	var any: bool = false
	for def_id: String in _build_buttons:
		var shown: bool = GameData.get_building(def_id).group == group_id
		_build_buttons[def_id].visible = shown
		any = any or shown
	_build_empty_label.visible = not any
	if _build_tab_buttons.has(group_id):
		_build_tab_buttons[group_id].set_pressed_no_signal(true)
	# Панель снизу по центру — после смены содержимого пересчитываем её размер.
	_build_panel.reset_size()


## Армия: счётчик, выделение и найм. Вызывается из main после setup.
func set_army(units: UnitSystem, selection: SelectionController, input: InputRouter,
		camera: Camera2D, cell_size: int) -> void:
	_units = units
	_selection = selection
	_input = input
	_units.units_changed.connect(_refresh_population)

	# Снизу слева: «Выделение» (рамка пальцем) и «Снять выделение».
	# Колонка снизу слева: сверху «Развернуть базу», под ней строка выделения
	# (в одну строку кнопки наезжали на «Строить» по центру).
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = 16.0
	column.offset_bottom = -16.0
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_mode_button = _make_button("Выделение", Vector2(170, 64), SMALL_FONT_SIZE)
	_box_mode_button.toggle_mode = true
	_box_mode_button.toggled.connect(func(on: bool) -> void: _input.box_mode = on)
	bar.add_child(_box_mode_button)
	_clear_selection_button = _make_button("", Vector2(200, 64), SMALL_FONT_SIZE)
	_clear_selection_button.pressed.connect(_selection.clear)
	bar.add_child(_clear_selection_button)
	# Выделена мобильная база — её можно развернуть на месте.
	_deploy_button = _make_button("Развернуть базу", Vector2(200, 64), SMALL_FONT_SIZE)
	_deploy_button.pressed.connect(_on_deploy_pressed)
	_deploy_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(_deploy_button)
	column.add_child(bar)
	_selection.changed.connect(_refresh_selection)
	_refresh_selection()

	_add_minimap(camera as CameraController, cell_size)

	_building_menu = BuildingMenu.new()
	add_child(_building_menu)
	_building_menu.setup(_world, _commands, _units, camera, cell_size)
	_building_menu.message.connect(_show_toast)
	# В режиме стройки меню здания не нужно.
	_build.state_changed.connect(func() -> void:
		if _build.is_active():
			_building_menu.show_for(null)
			building_selected.emit(null))
	_refresh_population()


## Миникарта в правом нижнем углу, над ней — кнопка «Карта», чтобы свернуть (на телефоне тесно).
func _add_minimap(camera: CameraController, cell_size: int) -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_right = -16.0
	column.offset_bottom = -16.0
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	move_child(column, 0)  # первой — рисуется под меню «Строить» и другими панелями
	var toggle: Button = _make_button("Карта", Vector2(110, 44), SMALL_FONT_SIZE)
	toggle.toggle_mode = true
	toggle.button_pressed = true
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	column.add_child(toggle)
	minimap = Minimap.new()
	minimap.size_flags_horizontal = Control.SIZE_SHRINK_END
	column.add_child(minimap)
	minimap.setup(_world, _units, camera, cell_size)
	toggle.toggled.connect(func(on: bool) -> void: minimap.visible = on)


func set_box_mode(on: bool) -> void:
	if _box_mode_button != null:
		_box_mode_button.set_pressed_no_signal(on)
	if _input != null:
		_input.box_mode = on


func _refresh_selection() -> void:
	var n: int = _selection.get_selected().size()
	_clear_selection_button.visible = n > 0
	_clear_selection_button.text = "Снять выделение (%d)" % n
	_deploy_button.visible = not _selected_deployables().is_empty()


func _selected_deployables() -> Array[Unit]:
	var result: Array[Unit] = []
	for u: Unit in _selection.get_selected():
		if u.def.deploys:
			result.append(u)
	return result


## Разворачиваем все выделенные машины; если где-то нельзя — показываем причину.
func _on_deploy_pressed() -> void:
	for u: Unit in _selected_deployables():
		var reason: String = _commands.deploy_unit(WorldState.PLAYER_ID, u)
		if reason != "":
			_show_toast("Развернуть нельзя: " + reason)
	_refresh_selection()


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
		# Есть значок — только число, иначе «Название: число».
		var amount: int = store.get_amount(res_id)
		_resource_labels[res_id].text = str(amount) if GameData.resource_icon(res_id) != "" \
			else "%s: %d" % [GameData.resource_name(res_id), amount]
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
	_selected_cell = cell
	_has_selection = true
	_refresh_info()
	if _building_menu != null:
		_building_menu.show_for(_world.get_building_at(cell))
	building_selected.emit(_world.get_building_at(cell))


func _refresh_info() -> void:
	if _has_selection:
		_cell_label.text = _describe_cell(_selected_cell)


## Сводка по клетке: здание, стройка, залежь или просто клетка.
func _describe_cell(cell: Vector2i) -> String:
	var b: Building = _world.get_building_at(cell)
	if b != null:
		return _describe_building(b)
	var dep_id: String = _world.get_deposit_id(cell)
	if dep_id != "":
		var dep: DepositDef = GameData.get_deposit(dep_id)
		return "%s — осталось: %s %d" % [dep.display_name, GameData.resource_name(dep.resource), _world.get_deposit_amount(cell)]
	var obstacle_id: String = _world.get_obstacle_id(cell)
	if obstacle_id != "":
		return "%s — не пройти, строить нельзя" % GameData.obstacle_name(obstacle_id)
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
	if b.def.is_storage and _world.get_storage(b.owner_id) == b:
		name_text += " (главная)"
	var parts: PackedStringArray = b.get_problems()
	if b.repair_hp_left > 0:
		parts.append("ремонт: ещё +%d HP" % b.repair_hp_left)
	if b.upgrading:
		parts.append("улучшение: %d%%" % roundi(b.upgrade_elapsed / b.def.get_level_time(b.level + 1) * 100.0))
	if parts.is_empty():
		if b.def.is_storage:
			parts.append("склад")
		elif b.get_job_slots() > 0:
			parts.append("работает")
	if b.hp > 0:
		parts.append("HP %d/%d" % [b.hp, b.get_max_hp()])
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
	var research: ResearchDef = GameData.get_research(b.research_id)
	if research != null:
		parts.append("исследует «%s» %d%%" % [research.display_name,
			floori(100.0 * b.research_elapsed / maxf(research.time, 0.01))])
	if b.def.warehouse_capacity > 0:
		var stock_parts: PackedStringArray = []
		for res_id: String in GameData.resource_ids:
			if b.stock.get(res_id, 0) > 0:
				stock_parts.append("%s %d" % [GameData.resource_name(res_id), b.stock[res_id]])
		parts.append("лежит: " + (", ".join(stock_parts) if not stock_parts.is_empty() else "пусто"))
	if b.def.power_radius > 0.0:
		parts.append("питает радиус %s" % String.num(b.get_power_radius()).replace(".", ","))
	if b.get_job_slots() > 0:
		var slots: String = "%d" % b.get_job_slots()
		if b.def.job_min > 1 and b.def.job_min < b.get_job_slots():
			slots = "%d (мин. %d)" % [b.get_job_slots(), b.def.job_min]
		parts.append("%s: рабочих %d/%s" % [GameData.job_category_name(b.def.job_category),
			_economy.count_workers_at(b), slots])
	if parts.is_empty():
		return name_text
	return "%s — %s" % [name_text, ", ".join(parts)]


## Итоги партии: окно по центру. Игра на паузе; можно выйти в меню или смотреть дальше.
## rows — строки [название, значение] (их собирает main из счётчиков мира).
func show_results(victory: bool, rows: Array) -> void:
	var accent: Color = Color(0.45, 0.9, 0.45) if victory else Color(1.0, 0.4, 0.35)
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.26, 0.2, 0.97) if victory else Color(0.3, 0.22, 0.2, 0.97)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	style.set_border_width_all(2)
	style.border_color = accent
	_toast.visible = false
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title: Label = Label.new()
	title.text = "Победа" if victory else "Поражение"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", accent)
	box.add_child(title)
	var text: Label = Label.new()
	text.text = "Все враги разбиты" if victory else "Все базы потеряны"
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.add_theme_font_size_override("font_size", 22)
	box.add_child(text)
	# Таблица итогов: GridContainer раскладывает детей по столбцам слева направо.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)
	for row: Array in rows:
		var name_label: Label = Label.new()
		name_label.text = str(row[0])
		name_label.add_theme_font_size_override("font_size", SMALL_FONT_SIZE)
		grid.add_child(name_label)
		var value_label: Label = Label.new()
		value_label.text = str(row[1])
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.add_theme_font_size_override("font_size", SMALL_FONT_SIZE)
		value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(value_label)
	var to_menu: Button = _make_button("В главное меню", Vector2(280, 64), SMALL_FONT_SIZE)
	to_menu.pressed.connect(GameSession.go_to_main_menu)
	box.add_child(to_menu)
	var watch: Button = _make_button("Смотреть дальше", Vector2(280, 64), SMALL_FONT_SIZE)
	watch.pressed.connect(func() -> void:
		panel.queue_free()
		GameTime.set_paused(false))
	box.add_child(watch)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH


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
