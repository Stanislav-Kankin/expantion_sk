class_name SaveGame
## Чтение и запись сохранений: JSON-файлы в user://saves/.
## user:// — папка данных приложения (на Windows в %APPDATA%\Godot\app_userdata\<проект>, на Android — внутри приложения).

const DIR: String = "user://saves"
const VERSION: int = 1
const AUTOSAVE: String = "autosave"
const MANUAL_SLOTS: Array[String] = ["slot1", "slot2", "slot3"]


static func path_for(slot: String) -> String:
	return "%s/%s.json" % [DIR, slot]


static func write(slot: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	data["version"] = VERSION
	data["saved_at"] = Time.get_datetime_string_from_system(false, true)
	var file: FileAccess = FileAccess.open(path_for(slot), FileAccess.WRITE)
	if file == null:
		push_error("Не удалось записать сохранение %s" % slot)
		return false
	file.store_string(JSON.stringify(data))
	return true


static func read(slot: String) -> Dictionary:
	if not FileAccess.file_exists(path_for(slot)):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path_for(slot)))
	if parsed is Dictionary and int((parsed as Dictionary).get("version", 0)) == VERSION:
		return parsed
	push_warning("Сохранение %s не прочитано (битое или старой версии)" % slot)
	return {}


static func exists(slot: String) -> bool:
	return FileAccess.file_exists(path_for(slot))


## Короткое описание слота для меню: «16.12 14:05 — жители 12, база ур. 2» или «пусто».
static func describe(slot: String) -> String:
	var data: Dictionary = read(slot)
	if data.is_empty():
		return "пусто"
	var summary: Dictionary = data.get("summary", {})
	return "%s — жители %d, база ур. %d" % [str(data.get("saved_at", "?")).replace("T", " ").left(16),
		int(summary.get("population", 0)), int(summary.get("base_level", 1))]


# --- Вспомогательное: Vector2i <-> JSON ---

static func v2i_to_arr(v: Vector2i) -> Array:
	return [v.x, v.y]


static func arr_to_v2i(a: Variant) -> Vector2i:
	var arr: Array = a
	return Vector2i(int(arr[0]), int(arr[1]))
