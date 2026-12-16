class_name MissionSystem
extends Node
## Миссии песочницы: цепочка задач из data/missions.json, по одной за раз.
## Проверка раз в секунду игрового времени; за выполнение — награда ресурсами на склад игрока.

signal changed

const MISSIONS_PATH: String = "res://data/missions.json"
const CHECK_INTERVAL: float = 1.0

var _world: WorldState
var _population: PopulationSystem
var _missions: Array[Dictionary] = []
var _index: int = 0
var _timer: float = 0.0
var _owner_id: int = WorldState.PLAYER_ID


func setup(world: WorldState, population: PopulationSystem) -> void:
	_world = world
	_population = population
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MISSIONS_PATH))
	if parsed is Dictionary:
		for m: Dictionary in (parsed as Dictionary).get("missions", []):
			_missions.append(m)


func is_finished() -> bool:
	return _index >= _missions.size()


## Текст для интерфейса: «Задача 3/12: Постройте лесопилку (0/1)».
func get_text() -> String:
	if is_finished():
		return "Все задачи выполнены!"
	var m: Dictionary = _missions[_index]
	return "Задача %d/%d: %s (%s)" % [_index + 1, _missions.size(), m["text"], _progress_text(m)]


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0 or is_finished():
		return
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = CHECK_INTERVAL
	var m: Dictionary = _missions[_index]
	var progress: Vector2i = _progress(m)
	if progress.x >= progress.y:
		_complete(m)
	changed.emit()


func _complete(m: Dictionary) -> void:
	var reward: Dictionary[String, int] = {}
	var raw: Dictionary = m.get("reward", {})
	var store: ResourceStore = _world.get_store(_owner_id)
	for res_id: String in raw:
		reward[res_id] = int(raw[res_id])
		store.add(res_id, reward[res_id])
	EventBus.message_shown.emit("Задача выполнена! Награда: %s" % GameData.format_cost(reward))
	_index += 1


## (сколько есть, сколько нужно)
func _progress(m: Dictionary) -> Vector2i:
	match str(m.get("type", "")):
		"build":
			var n: int = 0
			for b: Building in _world.get_buildings():
				if b.owner_id == _owner_id and b.constructed and b.def.id == str(m["building"]):
					n += 1
			return Vector2i(n, int(m["count"]))
		"resource":
			return Vector2i(_world.get_store(_owner_id).get_amount(str(m["resource"])), int(m["amount"]))
		"population":
			return Vector2i(int(_population.get_stats(_owner_id)["total"]), int(m["count"]))
		"base_level":
			return Vector2i(_world.get_main_base_level(_owner_id), int(m["level"]))
	push_warning("Неизвестный тип миссии: %s" % m.get("type"))
	return Vector2i(0, 1)


func _progress_text(m: Dictionary) -> String:
	var p: Vector2i = _progress(m)
	return "%d/%d" % [mini(p.x, p.y), p.y]


func save_state() -> Dictionary:
	return {"index": _index}


func load_state(data: Dictionary) -> void:
	_index = int(data.get("index", 0))
	changed.emit()
