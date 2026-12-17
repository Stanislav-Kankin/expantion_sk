class_name SurvivalSetup
extends Control
## Экран настройки выживания: число ИИ, размер карты, стартовые ресурсы, зерно,
## а у каждой фракции — цвет, команда и сложность. Кнопка «Начать» запускает партию.
## Всё переключается нажатием (циклом) — удобно и мышью, и пальцем, без выпадающих списков.

signal back_requested

const ROW_HEIGHT: float = 60.0
const FONT_SIZE: int = 24
const LABEL_WIDTH: float = 260.0

## Строка фракции на экране (до запуска партии).
class Slot:
	var color_index: int = 0
	var team: int = 0
	var difficulty: String = ""

var _ai_count: int = 1
var _max_ai: int = 5
var _map_sizes: Array = []
var _map_size_index: int = 0
var _res_options: Array = []
var _res_index: int = 0
## Слоты: [0] — игрок, дальше ИИ. Хранятся и при уменьшении числа ИИ — чтобы настройки не терялись.
var _slots: Array[Slot] = []
var _palette_size: int = 1

var _box: VBoxContainer
var _scroll: ScrollContainer
var _seed_edit: LineEdit
var _error: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.1, 0.13, 0.1)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# ScrollContainer — прокрутка, если экран низкий (телефон в альбомной ориентации).
	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 10)
	_scroll.add_child(_box)

	_max_ai = Config.get_int("survival/max_ai", 5)
	_ai_count = clampi(Config.get_int("survival/default_ai", 1), 1, _max_ai)
	_map_sizes = Config.get_value("survival/map_sizes", [128])
	_map_size_index = maxi(0, _map_sizes.find(Config.get_value("survival/default_map_size", _map_sizes[0])))
	_res_options = Config.get_value("survival/start_resources", [])
	var default_res: String = str(Config.get_value("survival/default_start_resources", ""))
	for i: int in _res_options.size():
		if str(_res_options[i]["id"]) == default_res:
			_res_index = i
	var palette: Array = Config.get_value("factions/colors", [])
	FactionColors.setup(palette, null)
	_palette_size = maxi(1, palette.size())
	# Игрок и все возможные ИИ: каждый в своей команде, свой цвет из палитры.
	for i: int in _max_ai + 1:
		var slot: Slot = Slot.new()
		slot.color_index = i % _palette_size
		slot.team = i
		slot.difficulty = "" if i == 0 else GameData.default_difficulty
		_slots.append(slot)
	_build()


## Пересобрать экран целиком (после любого переключения — так проще, строк немного).
func _build() -> void:
	var seed_text: String = _seed_edit.text if _seed_edit != null else str(randi_range(1, 999_999))
	# Пересборка сбросила бы прокрутку наверх — запоминаем и возвращаем после раскладки (call_deferred).
	var scroll_pos: int = _scroll.scroll_vertical
	MenuKit.clear(_box)
	_restore_scroll.call_deferred(scroll_pos)
	var top: Control = Control.new()
	top.custom_minimum_size = Vector2(0, 12)
	_box.add_child(top)
	_box.add_child(MenuKit.make_title("Выживание"))

	var ai_row: HBoxContainer = _row("Противников ИИ")
	var minus: Button = _button("−", _change_ai.bind(-1), 64)
	minus.disabled = _ai_count <= 1
	ai_row.add_child(minus)
	var count: Label = _label(str(_ai_count), 60)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ai_row.add_child(count)
	var plus: Button = _button("+", _change_ai.bind(1), 64)
	plus.disabled = _ai_count >= _max_ai
	ai_row.add_child(plus)

	var side: int = int(_map_sizes[_map_size_index])
	_row("Карта").add_child(_button("%d × %d" % [side, side], _cycle_map_size, 220))
	var res_name: String = str(_res_options[_res_index]["name"]) if not _res_options.is_empty() else "—"
	_row("Ресурсы на старте").add_child(_button(res_name, _cycle_resources, 220))

	var seed_row: HBoxContainer = _row("Зерно карты")
	_seed_edit = LineEdit.new()
	_seed_edit.text = seed_text
	_seed_edit.custom_minimum_size = Vector2(160, ROW_HEIGHT)
	_seed_edit.add_theme_font_size_override("font_size", FONT_SIZE)
	_seed_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	seed_row.add_child(_seed_edit)
	seed_row.add_child(_button("Случайное", _random_seed, 170))

	_box.add_child(MenuKit.make_title("Фракции", 30))
	for i: int in _ai_count + 1:
		_add_faction_row(i)

	_error = _label("", 0)
	_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
	_box.add_child(_error)
	var buttons: HBoxContainer = _center_row()
	buttons.add_child(_button("Начать", _start, 260))
	buttons.add_child(_button("Назад", back_requested.emit, 200))
	var bottom: Control = Control.new()
	bottom.custom_minimum_size = Vector2(0, 12)
	_box.add_child(bottom)


## Строка фракции: [цвет] Ты / ИИ N · [Команда K] · [сложность].
func _add_faction_row(i: int) -> void:
	var slot: Slot = _slots[i]
	var row: HBoxContainer = _center_row()
	var swatch: Button = _button("", _cycle_color.bind(i), 64)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = FactionColors.palette_color(slot.color_index)
	style.set_corner_radius_all(6)
	for state: String in ["normal", "hover", "pressed"]:
		swatch.add_theme_stylebox_override(state, style)
	swatch.tooltip_text = "Сменить цвет"
	row.add_child(swatch)
	row.add_child(_label("Ты" if i == 0 else "ИИ %d" % i, 110))
	row.add_child(_button("Команда %d" % (slot.team + 1), _cycle_team.bind(i), 200))
	if i == 0:
		var spacer: Control = Control.new()
		spacer.custom_minimum_size = Vector2(200, ROW_HEIGHT)
		row.add_child(spacer)
	else:
		row.add_child(_button(GameData.difficulty_name(slot.difficulty), _cycle_difficulty.bind(i), 200))


func _restore_scroll(pos: int) -> void:
	_scroll.scroll_vertical = pos


func _change_ai(delta: int) -> void:
	_ai_count = clampi(_ai_count + delta, 1, _max_ai)
	_build()


func _cycle_map_size() -> void:
	_map_size_index = (_map_size_index + 1) % _map_sizes.size()
	_build()


func _cycle_resources() -> void:
	if not _res_options.is_empty():
		_res_index = (_res_index + 1) % _res_options.size()
	_build()


func _random_seed() -> void:
	_seed_edit.text = str(randi_range(1, 999_999))


## Команд столько же, сколько возможных фракций: любой может воевать в одиночку.
func _cycle_team(i: int) -> void:
	_slots[i].team = (_slots[i].team + 1) % (_max_ai + 1)
	_build()


func _cycle_difficulty(i: int) -> void:
	var ids: Array[String] = GameData.difficulty_ids
	if not ids.is_empty():
		_slots[i].difficulty = ids[(ids.find(_slots[i].difficulty) + 1) % ids.size()]
	_build()


## Следующий цвет палитры, которого нет у других участвующих фракций.
func _cycle_color(i: int) -> void:
	var used: Array[int] = []
	for j: int in _ai_count + 1:
		if j != i:
			used.append(_slots[j].color_index)
	var c: int = _slots[i].color_index
	for _step: int in _palette_size:
		c = (c + 1) % _palette_size
		if not used.has(c):
			break
	_slots[i].color_index = c
	_build()


## Почему нельзя начать ("" — можно).
func get_start_problem() -> String:
	var enemies: bool = false
	var colors: Array[int] = []
	for i: int in _ai_count + 1:
		if i > 0 and _slots[i].team != _slots[0].team:
			enemies = true
		if colors.has(_slots[i].color_index):
			return "У двух фракций одинаковый цвет — смените цвет"
		colors.append(_slots[i].color_index)
	if not enemies:
		return "Нужен хотя бы один противник в другой команде"
	return ""


## Собрать настройки партии из экрана.
func make_settings() -> MatchSettings:
	var s: MatchSettings = MatchSettings.new()
	s.mode = MatchSettings.MODE_SURVIVAL
	s.map_size = int(_map_sizes[_map_size_index])
	s.start_resources = str(_res_options[_res_index]["id"]) if not _res_options.is_empty() else ""
	for i: int in _ai_count + 1:
		var slot: Slot = _slots[i]
		s.add_faction(i, slot.team, FactionColors.palette_color(slot.color_index), i > 0, slot.difficulty)
	return s


## Зерно из поля; пустое или не число — случайное.
func get_seed() -> int:
	var text: String = _seed_edit.text.strip_edges()
	if text.is_valid_int() and int(text) > 0:
		return int(text)
	return randi_range(1, 999_999)


func _start() -> void:
	var problem: String = get_start_problem()
	if problem != "":
		_error.text = problem
		return
	GameSession.start_survival(make_settings(), get_seed())


# --- Мелкие помощники разметки ---

func _center_row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	_box.add_child(row)
	return row


## Строка «подпись: элементы».
func _row(caption: String) -> HBoxContainer:
	var row: HBoxContainer = _center_row()
	row.add_child(_label(caption, LABEL_WIDTH))
	return row


func _label(text: String, width: float) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(width, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	return label


func _button(text: String, on_pressed: Callable, width: float) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(width, ROW_HEIGHT)
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.pressed.connect(on_pressed)
	return button
