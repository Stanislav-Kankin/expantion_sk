extends Node
## Глобальные настройки игры из data/game_config.json.
## Автозагрузка: Godot создаёт этот узел сам при запуске, доступен везде как `Config`.

const CONFIG_PATH: String = "res://data/game_config.json"

var data: Dictionary = {}


func _init() -> void:
	# Грузим в _init, а не в _ready, чтобы другие автозагрузки могли читать конфиг сразу.
	var text: String = FileAccess.get_file_as_string(CONFIG_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		data = parsed
	else:
		push_error("Не удалось прочитать %s" % CONFIG_PATH)


## Достаёт значение по пути вида "camera/zoom_min". Если ключа нет — возвращает default.
func get_value(path: String, default: Variant = null) -> Variant:
	var node: Variant = data
	for key: String in path.split("/"):
		if node is Dictionary and (node as Dictionary).has(key):
			node = (node as Dictionary)[key]
		else:
			push_warning("Нет ключа конфига: %s" % path)
			return default
	return node


func get_float(path: String, default: float = 0.0) -> float:
	return float(get_value(path, default))


## JSON в Godot отдаёт все числа как float, поэтому приводим к int явно.
func get_int(path: String, default: int = 0) -> int:
	return int(get_value(path, default))
