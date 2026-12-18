class_name IconButton
extends Button
## Кнопка, в тексте которой можно показывать значки (цены значками ресурсов).
## Обычная кнопка умеет только простой текст, поэтому текст рисует RichTextLabel внутри —
## надпись с разметкой BBCode: [img=24x24]путь[/img] вставляет картинку прямо в строку.
## Картинка слева (icon) у кнопки остаётся своя, надпись встаёт правее неё.

const PADDING: Vector2 = Vector2(12, 8)
const ICON_GAP: float = 8.0
## Неактивная кнопка — надпись бледнее (обычная кнопка красит свой текст сама, наш — нет).
const DISABLED_ALPHA: float = 0.45

## Переносить строки по ширине кнопки (true) или растягивать кнопку под текст (false).
var wrap: bool = false
var _label: RichTextLabel
## Размер, заданный при создании: меньше него кнопка не становится.
var _base_min_size: Vector2 = Vector2(-1, -1)
## Пересчёт уже запланирован на конец кадра.
var _relayout_queued: bool = false


func _init() -> void:
	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_label.add_theme_color_override("default_color", Color(0.9, 0.9, 0.88))
	add_child(_label)
	# Текст RichTextLabel раскладывает не сразу (вне дерева сцены его высота ещё 0),
	# поэтому пересчитываем размеры, когда кнопка или надпись сообщат об изменении.
	resized.connect(_queue_relayout)
	_label.minimum_size_changed.connect(_queue_relayout)


## Текст с разметкой. Обычное свойство text не используем — его рисовала бы сама кнопка.
func set_rich_text(bbcode: String) -> void:
	text = ""
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if alignment == HORIZONTAL_ALIGNMENT_LEFT \
		else HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("normal_font_size", get_theme_font_size("font_size"))
	if _base_min_size.x < 0.0:
		_base_min_size = custom_minimum_size
	if _label.text != bbcode:
		_label.text = bbcode
	_relayout()


## Пересчитать в конце кадра (один раз, сколько бы сигналов ни пришло).
func _queue_relayout() -> void:
	if not _relayout_queued:
		_relayout_queued = true
		_relayout.call_deferred()


func _relayout() -> void:
	_relayout_queued = false
	if _base_min_size.x < 0.0:
		return
	# Button считает свой минимальный размер сам (скриптовый _get_minimum_size не вызывает),
	# поэтому место под надпись задаём через custom_minimum_size.
	# Размер текста считаем при той ширине, в которой он будет стоять (с переносом — ширина кнопки).
	_label.size = Vector2(maxf(0.0, _base_min_size.x - _left_offset() - PADDING.x) if wrap else 4096.0, 0.0)
	var content: Vector2 = Vector2(_label.get_content_width(), _label.get_content_height())
	var need: Vector2 = Vector2(0.0 if wrap else content.x + _left_offset() + PADDING.x,
		content.y + PADDING.y * 2.0)
	custom_minimum_size = _base_min_size.max(need)
	_layout()


func get_rich_text() -> String:
	return _label.text


## Отступ слева: место под картинку кнопки, если она есть.
func _left_offset() -> float:
	if icon == null:
		return PADDING.x
	var icon_w: float = float(get_theme_constant("icon_max_width"))
	if icon_w <= 0.0:
		icon_w = icon.get_width()
	return PADDING.x + icon_w + ICON_GAP


func _layout() -> void:
	var left: float = _left_offset()
	var width: float = maxf(0.0, size.x - left - PADDING.x)
	# Сначала ширина, потом высота текста при этой ширине — и ставим по центру кнопки.
	_label.size = Vector2(width, 0.0)
	var height: float = _label.get_content_height()
	_label.size = Vector2(width, height)
	_label.position = Vector2(left, (size.y - height) / 2.0)


func _draw() -> void:
	# Кнопка перерисовывается и при смене disabled — тут же бледним надпись.
	_label.modulate.a = DISABLED_ALPHA if disabled else 1.0
