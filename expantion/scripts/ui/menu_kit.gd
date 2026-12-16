class_name MenuKit
## Общие кусочки для меню: крупные кнопки под палец, очистка списка, список слотов сохранения.

const BUTTON_SIZE: Vector2 = Vector2(460, 72)
const FONT_SIZE: int = 26


static func make_button(text: String, on_pressed: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = BUTTON_SIZE
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.pressed.connect(on_pressed)
	return button


static func make_title(text: String, font_size: int = 40) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	return label


static func clear(box: Container) -> void:
	for child: Node in box.get_children():
		box.remove_child(child)
		child.queue_free()


## Кнопки слотов: «Слот 1: 16.12 14:05 — жители 12, база ур. 2». on_slot(slot: String).
## only_filled — пустые слоты показываются, но недоступны (для загрузки).
static func add_slot_buttons(box: Container, slots: Array[String], on_slot: Callable, only_filled: bool) -> void:
	for slot: String in slots:
		var button: Button = make_button("%s: %s" % [slot_name(slot), SaveGame.describe(slot)], on_slot.bind(slot))
		button.disabled = only_filled and not SaveGame.exists(slot)
		box.add_child(button)


static func slot_name(slot: String) -> String:
	if slot == SaveGame.AUTOSAVE:
		return "Автосохранение"
	return "Слот %d" % (SaveGame.MANUAL_SLOTS.find(slot) + 1)


## Центрированная колонка кнопок поверх всего экрана.
static func make_center_column(parent: Control) -> VBoxContainer:
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	return box
