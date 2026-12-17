extends Control
## Главное меню: Продолжить (автосохранение), Песочница, Выживание, Загрузить, Выход.
## Интерфейс собирается в коде — так проще, чем вручную раскладывать узлы в редакторе.

var _box: VBoxContainer


func _ready() -> void:
	# Пауза и скорость живут в автозагрузке и переживают смену сцен — сбрасываем.
	GameTime.set_speed_index(0)
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.1, 0.13, 0.1)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_box = MenuKit.make_center_column(self)
	_show_main()


func _show_main() -> void:
	MenuKit.clear(_box)
	_box.add_child(MenuKit.make_title(str(ProjectSettings.get_setting("application/config/name")), 56))
	var cont: Button = MenuKit.make_button("Продолжить", _load.bind(SaveGame.AUTOSAVE))
	cont.disabled = not SaveGame.exists(SaveGame.AUTOSAVE)
	_box.add_child(cont)
	_box.add_child(MenuKit.make_button("Песочница", GameSession.start_new_game))
	_box.add_child(MenuKit.make_button("Выживание", _show_survival))
	_box.add_child(MenuKit.make_button("Загрузить", _show_load))
	# На Android приложения обычно не закрывают сами — кнопка только для ПК.
	if OS.get_name() != "Android":
		_box.add_child(MenuKit.make_button("Выход", get_tree().quit))


## Экран настройки выживания — поверх меню; «Назад» убирает его.
func _show_survival() -> void:
	var setup: SurvivalSetup = SurvivalSetup.new()
	setup.name = "SurvivalSetup"
	add_child(setup)
	setup.back_requested.connect(setup.queue_free)


func _show_load() -> void:
	MenuKit.clear(_box)
	_box.add_child(MenuKit.make_title("Загрузить"))
	var slots: Array[String] = [SaveGame.AUTOSAVE]
	slots.append_array(SaveGame.MANUAL_SLOTS)
	MenuKit.add_slot_buttons(_box, slots, _load, true)
	_box.add_child(MenuKit.make_button("Назад", _show_main))


func _load(slot: String) -> void:
	if not GameSession.start_load(slot):
		_show_main()
