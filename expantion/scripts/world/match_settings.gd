class_name MatchSettings
extends RefCounted
## Настройки партии: режим и фракции (команда, цвет, ИИ, сложность). Сохраняются вместе с игрой.
## Чистые данные: автозагрузку Config здесь не трогаем — цвета по умолчанию передаёт тот, кто создаёт.

const MODE_SANDBOX: String = "sandbox"
const MODE_SURVIVAL: String = "survival"
## Номер фракции игрока — то же, что WorldState.PLAYER_ID (сам WorldState здесь не трогаем).
const PLAYER_ID: int = 0

## Одна фракция партии. Вложенный класс — как dataclass внутри модуля в Python.
class Faction:
	var id: int = 0
	## Фракции с одинаковой командой — союзники: не стреляют друг в друга и не захватывают базы.
	var team: int = 0
	var color: Color = Color.WHITE
	var ai: bool = false
	## Сложность ИИ (id из data/ai.json, появится на шаге 7.3). У игрока пусто.
	var difficulty: String = ""

var mode: String = MODE_SANDBOX
var factions: Array[Faction] = []
## Размер карты новой партии (клеток по стороне); 0 — из конфига. Для справки хранится и в сохранении.
var map_size: int = 0
## Стартовые ресурсы: id варианта из game_config survival/start_resources («мало», «обычно», «много»).
var start_resources: String = ""


## Песочница: только игрок, врагов нет (GDD).
static func sandbox(player_color: Color) -> MatchSettings:
	var s: MatchSettings = MatchSettings.new()
	s.add_faction(PLAYER_ID, 0, player_color, false, "")
	return s


func add_faction(id: int, team: int, color: Color, ai: bool, difficulty: String) -> Faction:
	var f: Faction = Faction.new()
	f.id = id
	f.team = team
	f.color = color
	f.ai = ai
	f.difficulty = difficulty
	factions.append(f)
	return f


func get_faction(id: int) -> Faction:
	for f: Faction in factions:
		if f.id == id:
			return f
	return null


## Команда фракции. Фракция не из списка (например, враг из старого сохранения этапа 5)
## воюет сама за себя: у неё отдельная команда, которая не совпадёт ни с одной настоящей.
func team_of(id: int) -> int:
	var f: Faction = get_faction(id)
	return f.team if f != null else -1000 - id


func is_ai(id: int) -> bool:
	var f: Faction = get_faction(id)
	return f != null and f.ai


func to_dict() -> Dictionary:
	var list: Array = []
	for f: Faction in factions:
		list.append({"id": f.id, "team": f.team, "color": f.color.to_html(false), "ai": f.ai,
			"difficulty": f.difficulty})
	return {"mode": mode, "factions": list, "map_size": map_size, "start_resources": start_resources}


## Из сохранения. Пустой словарь (сохранение до этапа 7) — песочница с одним игроком;
## прежняя вражеская база в таком сохранении останется врагом через team_of.
static func from_dict(data: Dictionary, player_color: Color) -> MatchSettings:
	if data.is_empty():
		return sandbox(player_color)
	var s: MatchSettings = MatchSettings.new()
	s.mode = str(data.get("mode", MODE_SANDBOX))
	s.map_size = int(data.get("map_size", 0))
	s.start_resources = str(data.get("start_resources", ""))
	for fd: Dictionary in data.get("factions", []):
		s.add_faction(int(fd["id"]), int(fd.get("team", fd["id"])),
			Color.from_string(str(fd.get("color", "ffffff")), Color.WHITE),
			bool(fd.get("ai", false)), str(fd.get("difficulty", "")))
	return s
