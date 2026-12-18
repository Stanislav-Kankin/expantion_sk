class_name BuildingMenu
extends VBoxContainer
## Меню своего здания на карте: ряд иконок над зданием ($ снести, молот и ключ — ремонт,
## стрелки — улучшение, у казармы ещё «солдат» — найм). Нажатая иконка открывает свою панель
## над рядом иконок. Неактивные иконки серые. Всё меняется только через GameCommands.

signal message(text: String)

const SMALL_FONT: int = 18
## Сверху экрана — панель HUD (кнопки, ресурсы, сводка). Меню туда не залезает: открывается под зданием.
const TOP_RESERVED: float = 170.0
## Размер картинки юнита на кнопке найма, px.
const TRAIN_ICON_SIZE: int = 56

var _world: WorldState
var _commands: GameCommands
var _units: UnitSystem
var _camera: Camera2D
var _cell_size: float = 32.0
var _building: Building = null
## Открытая панель: "" — никакой.
var _section: String = ""

var _icons: Dictionary[String, ActionIcon] = {}
var _detail: VBoxContainer
## Непрозрачная подложка под панелью действия (чтобы карта не просвечивала).
var _detail_panel: PanelContainer
var _icon_row: HBoxContainer
## Меню сейчас под зданием (иконки сверху, панель снизу).
var _below: bool = false
# Снос
var _demolish_button: Button
var _demolish_confirm: bool = false
# Ремонт
var _repair_box: VBoxContainer
var _repair_all_button: Button
var _repair_afford_button: Button
var _repair_choice_label: Label
var _repair_choice_button: Button
var _repair_choice_steps: int = 1
# Улучшение
var _upgrade_button: Button
var _upgrade_box: VBoxContainer
## Что даст следующий уровень и почему улучшить пока нельзя.
var _upgrade_info: Label
# Склад: флажки «принимать» по ресурсам и сколько лежит
var _storage_box: VBoxContainer
var _storage_checks: Dictionary[String, CheckButton] = {}
# Найм
var _train_box: VBoxContainer
var _train_buttons: Dictionary[String, Button] = {}
var _cancel_train_button: Button

var _research_box: VBoxContainer
var _research_buttons: Dictionary[String, Button] = {}
var _research_progress: Label
var _cancel_research_button: Button


func setup(world: WorldState, commands: GameCommands, units: UnitSystem, camera: Camera2D, cell_size: int) -> void:
	_world = world
	_commands = commands
	_units = units
	_camera = camera
	_cell_size = cell_size
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	_detail_panel = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.12, 0.1, 0.95)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(8)
	_detail_panel.add_theme_stylebox_override("panel", style)
	_detail_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(_detail_panel)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 6)
	_detail_panel.add_child(_detail)
	_build_demolish()
	_build_repair()
	_build_upgrade()
	_build_train()
	_build_storage()
	_build_research()

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	_icon_row = row
	for entry: Array in [["demolish", ActionIcon.Kind.DEMOLISH], ["repair", ActionIcon.Kind.REPAIR],
			["upgrade", ActionIcon.Kind.UPGRADE], ["train", ActionIcon.Kind.TRAIN],
			["storage", ActionIcon.Kind.STORAGE], ["research", ActionIcon.Kind.RESEARCH],
			["urgent", ActionIcon.Kind.URGENT]]:
		var icon: ActionIcon = ActionIcon.new(entry[1])
		# У найма картинка своя — юнит здания (ставится в refresh).
		if entry[0] != "train":
			icon.picture = SpriteCache.get_texture(str(Config.get_value("action_icons/" + str(entry[0]), "")))
		icon.pressed.connect(_on_icon.bind(str(entry[0])))
		row.add_child(icon)
		_icons[str(entry[0])] = icon

	_world.building_changed.connect(func(b: Building) -> void:
		if b == _building:
			refresh())
	_world.building_removed.connect(func(b: Building) -> void:
		if b == _building:
			show_for(null))
	_world.building_owner_changed.connect(func(b: Building, _old: int) -> void:
		if b == _building:
			show_for(_building))
	_world.get_store(WorldState.PLAYER_ID).changed.connect(refresh)
	_units.units_changed.connect(refresh)
	_world.research_added.connect(func(_owner_id: int, _research_id: String) -> void: refresh())


## Показать меню для здания (своего) или спрятать (null или чужое).
func show_for(b: Building) -> void:
	if b != _building:
		_section = ""
		_demolish_confirm = false
		_repair_choice_steps = 1
	_building = b if b != null and b.owner_id == WorldState.PLAYER_ID else null
	visible = _building != null
	refresh()


func _process(_delta: float) -> void:
	if visible and _building != null:
		_place_over_building()


## Меню стоит над зданием по центру и не вылезает за экран. Экранная точка здания —
## мировая точка через преобразование камеры (canvas transform).
func _place_over_building() -> void:
	var size_cells: Vector2 = Vector2(_building.get_size())
	var to_screen: Transform2D = _camera.get_viewport().get_canvas_transform()
	var top: Vector2 = to_screen * ((Vector2(_building.cell) + Vector2(size_cells.x / 2.0, 0.0)) * _cell_size)
	var bottom: Vector2 = to_screen * ((Vector2(_building.cell) + Vector2(size_cells.x / 2.0, size_cells.y)) * _cell_size)
	var menu_size: Vector2 = get_combined_minimum_size()
	var pos: Vector2 = top - Vector2(menu_size.x / 2.0, menu_size.y + 6.0)
	# Сверху не помещается — под зданием, иконки ближе к нему.
	var below: bool = pos.y < TOP_RESERVED
	if below != _below:
		_below = below
		move_child(_icon_row, 0 if below else 1)
	if below:
		pos = bottom + Vector2(-menu_size.x / 2.0, 6.0)
	var view: Vector2 = get_viewport_rect().size
	pos.x = clampf(pos.x, 8.0, view.x - menu_size.x - 8.0)
	pos.y = clampf(pos.y, TOP_RESERVED if below else 8.0, maxf(TOP_RESERVED, view.y - menu_size.y - 8.0))
	position = pos
	size = menu_size


func _on_icon(section: String) -> void:
	# «Срочно» — переключатель без панели.
	if section == "urgent":
		_report(_commands.set_site_urgent(WorldState.PLAYER_ID, _building, not _building.urgent))
		refresh()
		return
	_section = "" if _section == section else section
	_demolish_confirm = false
	refresh()


# --- Обновление ---

func refresh() -> void:
	if _building == null or not _world.has_building(_building):
		visible = false
		return
	var b: Building = _building
	var can_upgrade: bool = b.constructed and b.def.get_max_level() > 1 and b.level < b.def.get_max_level() and not b.upgrading
	var can_repair: bool = b.constructed and b.repair_hp_left <= 0 and b.hp < b.get_max_hp()
	var can_demolish: bool = _commands.check_demolish(WorldState.PLAYER_ID, b) == ""
	var can_train: bool = b.constructed and not b.def.trains.is_empty()
	var has_research: bool = not GameData.get_research_for(b.def.id).is_empty()
	var available: Dictionary[String, bool] = {"demolish": can_demolish, "repair": can_repair,
		"upgrade": can_upgrade, "train": can_train,
		"storage": b.constructed and b.def.warehouse_capacity > 0, "urgent": not b.constructed,
		"research": b.constructed and has_research}
	for key: String in _icons:
		var icon: ActionIcon = _icons[key]
		icon.visible = (key != "train" or not b.def.trains.is_empty()) \
			and (key != "storage" or b.def.warehouse_capacity > 0) \
			and (key != "research" or has_research) \
			and (key != "urgent" or not b.constructed)  # «солдат» — у казармы, «ящик» — у склада, «!» — у стройки
		icon.disabled = not available[key]
		if not available[key] and _section == key:
			_section = ""
		icon.set_pressed_no_signal(b.urgent if key == "urgent" else _section == key)
		icon.queue_redraw()
	# Иконка найма — картинка первого юнита, которого делает здание (казарма — стрелок, завод — танк).
	var train_icon: ActionIcon = _icons["train"]
	if not b.def.trains.is_empty():
		train_icon.picture = SpriteCache.get_texture(GameData.get_unit(b.def.trains[0]).sprite)
	_detail_panel.visible = _section != ""
	_demolish_button.visible = _section == "demolish"
	_repair_box.visible = _section == "repair"
	_upgrade_box.visible = _section == "upgrade"
	_train_box.visible = _section == "train"
	_storage_box.visible = _section == "storage"
	_research_box.visible = _section == "research"
	match _section:
		"demolish":
			_refresh_demolish()
		"repair":
			_refresh_repair()
		"upgrade":
			_refresh_upgrade()
		"train":
			_refresh_train()
		"storage":
			_refresh_storage()
		"research":
			_refresh_research()


# --- Снос ---

func _build_demolish() -> void:
	_demolish_button = _make_button(Vector2(300, 64), "", SMALL_FONT, true)
	_demolish_button.pressed.connect(func() -> void:
		if not _demolish_confirm:
			_demolish_confirm = true
			refresh()
			return
		_report(_commands.demolish_building(WorldState.PLAYER_ID, _building)))
	_detail.add_child(_demolish_button)


func _refresh_demolish() -> void:
	var refund: Dictionary[String, int] = _commands.get_demolish_refund(_building)
	var back: String = GameData.format_cost_rich(refund) if not refund.is_empty() else "ничего"
	_set_text(_demolish_button, ("Точно снести?\nвернётся: %s" if _demolish_confirm else "Снести\nвернётся: %s") % back)


# --- Ремонт ---

func _build_repair() -> void:
	_repair_box = VBoxContainer.new()
	_repair_box.add_theme_constant_override("separation", 6)
	_detail.add_child(_repair_box)
	_repair_all_button = _make_button(Vector2(380, 56), "", SMALL_FONT, true)
	_repair_all_button.pressed.connect(func() -> void:
		_start_repair(_commands.get_repair_steps_needed(_building)))
	_repair_box.add_child(_repair_all_button)
	_repair_afford_button = _make_button(Vector2(380, 56), "", SMALL_FONT, true)
	_repair_afford_button.pressed.connect(func() -> void:
		_start_repair(_commands.get_repair_steps_affordable(WorldState.PLAYER_ID, _building)))
	_repair_box.add_child(_repair_afford_button)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_repair_box.add_child(row)
	var minus: Button = _make_button(Vector2(56, 56), "−", 24)
	minus.pressed.connect(func() -> void:
		_repair_choice_steps -= 1
		refresh())
	row.add_child(minus)
	_repair_choice_label = Label.new()
	_repair_choice_label.custom_minimum_size = Vector2(90, 56)
	_repair_choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_repair_choice_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_repair_choice_label.add_theme_font_size_override("font_size", 20)
	_repair_choice_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_repair_choice_label.add_theme_constant_override("outline_size", 6)
	row.add_child(_repair_choice_label)
	var plus: Button = _make_button(Vector2(56, 56), "+", 24)
	plus.pressed.connect(func() -> void:
		_repair_choice_steps += 1
		refresh())
	row.add_child(plus)
	_repair_choice_button = _make_button(Vector2(160, 56), "", 16, true)
	_repair_choice_button.pressed.connect(func() -> void: _start_repair(_repair_choice_steps))
	row.add_child(_repair_choice_button)


func _refresh_repair() -> void:
	var b: Building = _building
	var step_hp: int = _commands.get_repair_step_hp()
	var needed: int = _commands.get_repair_steps_needed(b)
	var affordable: int = _commands.get_repair_steps_affordable(WorldState.PLAYER_ID, b)
	var missing_hp: int = b.get_max_hp() - b.hp
	_repair_choice_steps = clampi(_repair_choice_steps, 1, maxi(1, needed))
	_set_text(_repair_all_button, "Починить всё: %s" % GameData.format_cost_rich(_commands.get_repair_cost(needed)))
	_repair_all_button.disabled = affordable < needed
	if affordable > 0:
		_set_text(_repair_afford_button, "Сколько хватит: +%d HP (%s)" % [mini(affordable * step_hp, missing_hp),
			GameData.format_cost_rich(_commands.get_repair_cost(affordable))])
	else:
		_set_text(_repair_afford_button, "Не хватает: %s за %d HP" % [
			GameData.format_cost_rich(_commands.get_repair_step_cost()), step_hp])
	_repair_afford_button.disabled = affordable <= 0
	_repair_choice_label.text = "+%d HP" % mini(_repair_choice_steps * step_hp, missing_hp)
	_set_text(_repair_choice_button, "Починить\n%s" % GameData.format_cost_rich(_commands.get_repair_cost(_repair_choice_steps)))
	_repair_choice_button.disabled = _repair_choice_steps > affordable


func _start_repair(steps: int) -> void:
	_report(_commands.repair_building(WorldState.PLAYER_ID, _building, steps))


# --- Улучшение ---

func _build_upgrade() -> void:
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 6)
	_detail.add_child(_upgrade_box)
	_upgrade_info = Label.new()
	_upgrade_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_upgrade_info.add_theme_font_size_override("font_size", 18)
	_upgrade_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_upgrade_info.add_theme_constant_override("outline_size", 6)
	_upgrade_box.add_child(_upgrade_info)
	_upgrade_button = _make_button(Vector2(320, 64), "", SMALL_FONT, true)
	_upgrade_button.pressed.connect(func() -> void:
		_report(_commands.upgrade_building(WorldState.PLAYER_ID, _building)))
	_upgrade_box.add_child(_upgrade_button)


func _refresh_upgrade() -> void:
	var b: Building = _building
	var next: int = b.level + 1
	var time: float = b.def.get_level_time(next)
	var time_text: String = str(roundi(time)) if is_equal_approx(time, roundf(time)) else String.num(time, 1).replace(".", ",")
	_set_text(_upgrade_button, "Улучшить до ур. %d (%s с)\n%s" % [next, time_text,
		GameData.format_cost_rich(b.def.get_level_cost(next))])
	var reason: String = _commands.check_upgrade(WorldState.PLAYER_ID, b)
	_upgrade_button.disabled = reason != ""
	var info: String = _upgrade_effects(b.def, b.level, next)
	# Нехватку ресурсов и так видно по цене — пишем только «нужна база».
	if reason.begins_with("Сначала"):
		info += "\n" + reason
	_upgrade_info.text = info


## Что изменится при переходе с уровня from на to — по формулам из данных.
func _upgrade_effects(def: BuildingDef, from: int, to: int) -> String:
	var parts: PackedStringArray = []
	var hp_add: int = def.get_level_hp(to) - def.get_level_hp(from)
	if hp_add != 0:
		parts.append("+%d HP" % hp_add)
	var slots_add: int = def.get_job_slots(to) - def.get_job_slots(from)
	if slots_add > 0:
		parts.append("+%d рабочий" % slots_add)
	if def.work_time > 0.0 and def.get_work_time(to) < def.get_work_time(from):
		parts.append("добыча %s с" % String.num(def.get_work_time(to)).replace(".", ","))
	if def.produce_time > 0.0 and def.get_produce_time(to) < def.get_produce_time(from):
		parts.append("производство %s с" % String.num(def.get_produce_time(to)).replace(".", ","))
	var dmg_add: int = def.get_attack_damage(to) - def.get_attack_damage(from)
	if dmg_add > 0:
		parts.append("+%d урона" % dmg_add)
	if def.get_damage_block(to) > def.get_damage_block(from):
		parts.append("гасит %d урона с удара" % def.get_damage_block(to))
	var base_level: int = _world.get_main_base_level(WorldState.PLAYER_ID)
	var army_add: int = def.get_army_capacity(to, base_level) - def.get_army_capacity(from, base_level)
	if army_add > 0:
		parts.append("+%d мест армии" % army_add)
	return ", ".join(parts)


# --- Найм ---

func _build_train() -> void:
	_train_box = VBoxContainer.new()
	_train_box.add_theme_constant_override("separation", 6)
	_detail.add_child(_train_box)
	var unit_ids: Array[String] = []
	for def: BuildingDef in GameData.get_all_buildings():
		for unit_id: String in def.trains:
			if not unit_ids.has(unit_id):
				unit_ids.append(unit_id)
	for unit_id: String in unit_ids:
		var button: Button = _make_button(Vector2(380, 72), "", SMALL_FONT, true)
		# Картинка юнита слева от названия и цены.
		button.icon = SpriteCache.get_square_texture(GameData.get_unit(unit_id).sprite)
		button.expand_icon = false
		button.add_theme_constant_override("icon_max_width", TRAIN_ICON_SIZE)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		button.pressed.connect(func() -> void:
			_report(_commands.train_unit(WorldState.PLAYER_ID, _building, unit_id)))
		_train_box.add_child(button)
		_train_buttons[unit_id] = button
	_cancel_train_button = _make_button(Vector2(320, 56), "Отменить найм")
	_cancel_train_button.pressed.connect(func() -> void:
		_report(_commands.cancel_train_unit(WorldState.PLAYER_ID, _building)))
	_train_box.add_child(_cancel_train_button)


func _refresh_train() -> void:
	for unit_id: String in _train_buttons:
		var button: Button = _train_buttons[unit_id]
		button.visible = _building.def.trains.has(unit_id)
		var def: UnitDef = GameData.get_unit(unit_id)
		var reason: String = _commands.check_train_unit(WorldState.PLAYER_ID, _building, unit_id)
		# Юнит ещё закрыт уровнем здания — пишем это вместо цены.
		var line2: String = reason if _building.level < def.requires_level else GameData.format_cost_rich(def.cost)
		_set_text(button, "%s: %s (в очереди %d)\n%s" % ["Нанять" if def.army else "Изготовить", def.display_name,
			_building.train_queue.size(), line2])
		button.disabled = reason != ""
	_cancel_train_button.visible = not _building.train_queue.is_empty()


# --- Общее ---

# --- Склад ---

func _build_storage() -> void:
	_storage_box = VBoxContainer.new()
	_storage_box.add_theme_constant_override("separation", 4)
	_detail.add_child(_storage_box)
	var title: Label = Label.new()
	title.text = "Принимать ресурсы:"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	_storage_box.add_child(title)
	for res_id: String in GameData.resource_ids:
		var check: CheckButton = CheckButton.new()
		check.focus_mode = Control.FOCUS_NONE
		check.custom_minimum_size = Vector2(320, 48)
		check.add_theme_font_size_override("font_size", 20)
		check.toggled.connect(func(on: bool) -> void:
			_report(_commands.set_warehouse_accepts(WorldState.PLAYER_ID, _building, res_id, on)))
		_storage_box.add_child(check)
		_storage_checks[res_id] = check


func _refresh_storage() -> void:
	var b: Building = _building
	for res_id: String in _storage_checks:
		var check: CheckButton = _storage_checks[res_id]
		check.text = "%s  %d/%d" % [GameData.resource_name(res_id), b.stock.get(res_id, 0), b.def.warehouse_capacity]
		check.set_pressed_no_signal(b.accepts.get(res_id, false))


# --- Исследования ---

func _build_research() -> void:
	_research_box = VBoxContainer.new()
	_research_box.add_theme_constant_override("separation", 6)
	_detail.add_child(_research_box)
	_research_progress = Label.new()
	_research_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_research_progress.add_theme_font_size_override("font_size", 20)
	_research_box.add_child(_research_progress)
	_cancel_research_button = _make_button(Vector2(360, 48), "Отменить исследование")
	_cancel_research_button.pressed.connect(func() -> void:
		_report(_commands.cancel_research(WorldState.PLAYER_ID, _building)))
	_research_box.add_child(_cancel_research_button)
	# Кнопки всех исследований создаются один раз, у здания видны только его.
	for def: BuildingDef in GameData.get_all_buildings():
		for r: ResearchDef in GameData.get_research_for(def.id):
			var research_id: String = r.id
			var button: Button = _make_button(Vector2(360, 72), "", SMALL_FONT, true)
			button.pressed.connect(func() -> void:
				_report(_commands.start_research(WorldState.PLAYER_ID, _building, research_id)))
			_research_box.add_child(button)
			_research_buttons[research_id] = button


func _refresh_research() -> void:
	var b: Building = _building
	var current: ResearchDef = GameData.get_research(b.research_id)
	_research_progress.visible = current != null
	_cancel_research_button.visible = current != null
	if current != null:
		var pct: int = floori(100.0 * b.research_elapsed / maxf(current.time, 0.01))
		_research_progress.text = "Изучается: %s — %d%%" % [current.display_name, pct]
	for research_id: String in _research_buttons:
		var button: Button = _research_buttons[research_id]
		var r: ResearchDef = GameData.get_research(research_id)
		button.visible = r.building == b.def.id
		if not button.visible:
			continue
		var title: String = "%s — %s" % [r.display_name, r.description]
		if _world.has_research(WorldState.PLAYER_ID, research_id):
			_set_text(button, "✓ " + title)
			button.disabled = true
			continue
		var reason: String = _commands.check_research(WorldState.PLAYER_ID, b, research_id)
		var line2: String = "%s   %d с" % [GameData.format_cost_rich(r.cost), roundi(r.time)]
		# Нехватку ресурсов видно по цене; прочие причины пишем вместо неё.
		if b.research_id == research_id:
			line2 = "изучается…"
		elif reason != "" and not reason.begins_with("Не хватает"):
			line2 = reason
		_set_text(button, title + "\n" + line2)
		button.disabled = reason != ""


## rich — кнопка с ценой значками (IconButton, текст ставится через _set_text).
func _make_button(min_size: Vector2, text: String = "", font_size: int = SMALL_FONT, rich: bool = false) -> Button:
	var button: Button = IconButton.new() if rich else Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = min_size
	button.add_theme_font_size_override("font_size", font_size)
	return button


## Текст кнопки: у IconButton — разметкой (цены значками), у обычной — как есть.
func _set_text(button: Button, bbcode: String) -> void:
	if button is IconButton:
		(button as IconButton).set_rich_text(bbcode)
	else:
		button.text = bbcode


func _report(reason: String) -> void:
	if reason != "":
		message.emit(reason)
