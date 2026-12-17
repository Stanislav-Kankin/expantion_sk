extends Node
## Параметры запуска игровой сцены. Меню кладёт сюда, что делать, игра читает в _ready.
## Живёт между сменой сцен (автозагрузка), поэтому через неё и передаём.

## Данные сохранения для загрузки ({} — новая игра).
var pending_load: Dictionary = {}
## Зерно карты для новой игры (0 — взять из конфига, удобно для отладки через F6).
var new_game_seed: int = 0
## Настройки новой партии (null — песочница с одним игроком, так же при запуске сцены через F6).
var new_game_settings: MatchSettings = null


## Новая песочница: только игрок, без врагов.
func start_new_game() -> void:
	pending_load = {}
	new_game_settings = null
	new_game_seed = randi_range(1, 2_000_000_000)
	get_tree().change_scene_to_file("res://scenes/main.tscn")


## Новая партия выживания с настройками с экрана «Выживание».
func start_survival(settings: MatchSettings, map_seed: int) -> void:
	pending_load = {}
	new_game_settings = settings
	new_game_seed = map_seed
	get_tree().change_scene_to_file("res://scenes/main.tscn")


## false — слот пуст или файл битый.
func start_load(slot: String) -> bool:
	var data: Dictionary = SaveGame.read(slot)
	if data.is_empty():
		return false
	pending_load = data
	get_tree().change_scene_to_file("res://scenes/main.tscn")
	return true


func go_to_main_menu() -> void:
	pending_load = {}
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
