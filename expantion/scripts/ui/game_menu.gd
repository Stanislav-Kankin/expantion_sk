class_name GameMenu
extends CanvasLayer
## Меню в игре: Продолжить, Сохранить, Загрузить, В главное меню.
## Пока открыто — игра на паузе; при закрытии пауза возвращается как была.

signal save_requested(slot: String)
signal main_menu_requested

var _root: Control
var _box: VBoxContainer
var _was_paused: bool = false


func _ready() -> void:
	layer = 10  # поверх HUD
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0, 0, 0, 0.8)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP  # клики не проходят на карту
	_root.add_child(shade)
	_box = MenuKit.make_center_column(_root)
	_root.visible = false


func is_open() -> bool:
	return _root.visible


func open() -> void:
	if is_open():
		return
	_was_paused = GameTime.paused
	GameTime.set_paused(true)
	_root.visible = true
	_show_main()


func close() -> void:
	if not is_open():
		return
	_root.visible = false
	GameTime.set_paused(_was_paused)


func _show_main() -> void:
	MenuKit.clear(_box)
	_box.add_child(MenuKit.make_title("Меню"))
	_box.add_child(MenuKit.make_button("Продолжить", close))
	_box.add_child(MenuKit.make_button("Сохранить", _show_save))
	_box.add_child(MenuKit.make_button("Загрузить", _show_load))
	_box.add_child(MenuKit.make_button("В главное меню", main_menu_requested.emit))


func _show_save() -> void:
	MenuKit.clear(_box)
	_box.add_child(MenuKit.make_title("Сохранить"))
	MenuKit.add_slot_buttons(_box, SaveGame.MANUAL_SLOTS, _save, false)
	_box.add_child(MenuKit.make_button("Назад", _show_main))


func _save(slot: String) -> void:
	save_requested.emit(slot)
	_show_save()  # обновить описания слотов


func _show_load() -> void:
	MenuKit.clear(_box)
	_box.add_child(MenuKit.make_title("Загрузить"))
	var slots: Array[String] = [SaveGame.AUTOSAVE]
	slots.append_array(SaveGame.MANUAL_SLOTS)
	MenuKit.add_slot_buttons(_box, slots, _load, true)
	_box.add_child(MenuKit.make_button("Назад", _show_main))


func _load(slot: String) -> void:
	if not GameSession.start_load(slot):
		EventBus.message_shown.emit("Не удалось загрузить")
