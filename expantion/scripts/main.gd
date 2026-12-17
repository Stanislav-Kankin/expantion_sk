extends Node2D
## Корневая сцена: связывает ввод, камеру, карту, мир, стройку и интерфейс.
## Здесь только «проводка» сигналов и стартовая расстановка — логики нет.

@onready var _world: WorldState = $World
@onready var _commands: GameCommands = $Commands
@onready var _build: BuildController = $BuildController
@onready var _economy: EconomySystem = $Economy
@onready var _population: PopulationSystem = $Population
@onready var _power: PowerSystem = $Power
@onready var _power_view: PowerView = $Views/PowerZones
@onready var _map: GameMap = $Map
@onready var _territory_view: TerritoryView = $Views/Territory
@onready var _buildings_view: BuildingsView = $Views/Buildings
@onready var _ghost_view: GhostView = $Views/Ghost
@onready var _workers_view: WorkersView = $Views/Workers
@onready var _camera: CameraController = $Camera
@onready var _input: InputRouter = $InputRouter
@onready var _hud: CanvasLayer = $HUD

## ИИ-контроллеры — по одному на ИИ-фракцию партии.
var _ai: Array[AIController] = []
## Стартовые центры фракций (номер фракции -> клетка) — считаются до генерации карты.
var _start_centers: Dictionary[int, Vector2i] = {}
## Последняя позиция мыши на экране — чтобы призрак не отставал, когда камера едет с клавиатуры.
var _last_pointer_pos: Vector2 = Vector2.ZERO
var _pathfinder: Pathfinder = Pathfinder.new()
var _missions: MissionSystem = MissionSystem.new()
var _game_menu: GameMenu = GameMenu.new()
var _units: UnitSystem = UnitSystem.new()
var _selection: SelectionController = SelectionController.new()
var _units_view: UnitsView = UnitsView.new()
var _box_view: SelectionBoxView = SelectionBoxView.new()
var _combat: CombatSystem = CombatSystem.new()
var _research: ResearchSystem = ResearchSystem.new()
var _shots_view: ShotsView = ShotsView.new()
var _radius_view: RadiusView = RadiusView.new()
## Размер карты в сохранениях до этапа 6 (тогда он не записывался).
const OLD_MAP_SIZE: int = 128
## Зерно карты этой партии (для справки в сохранении; залежи сохраняются целиком).
var _seed: int = 0
var _autosave_interval: float = 300.0
var _autosave_elapsed: float = 0.0
## Партия кончилась (победа или поражение) — итоги уже показаны. Сохраняется.
var _match_over: bool = false
## Проверка конца партии уже запрошена на конец кадра.
var _end_check_queued: bool = false
## Настройки партии: режим, фракции, команды, цвета.
var _match: MatchSettings = null


func _ready() -> void:
	# GameSession — автозагрузка: меню положило туда, загружать ли сохранение или начать новую игру.
	var save: Dictionary = GameSession.pending_load
	GameSession.pending_load = {}
	if not save.is_empty():
		# Размер карты — из сохранения; в старых сохранениях его нет, тогда были 128×128.
		var map_size: Dictionary = save.get("map", {"width": OLD_MAP_SIZE, "height": OLD_MAP_SIZE})
		_map.set_size(int(map_size["width"]), int(map_size["height"]))
	# Настройки партии: из сохранения или из меню (null — песочница с одним игроком).
	FactionColors.setup(Config.get_value("factions/colors", []), null)
	var player_color: Color = FactionColors.palette_color(WorldState.PLAYER_ID)
	if not save.is_empty():
		_match = MatchSettings.from_dict(save.get("match", {}), player_color)
	elif GameSession.new_game_settings != null:
		_match = GameSession.new_game_settings
		if _match.map_size > 0:
			_map.set_size(_match.map_size, _match.map_size)
	else:
		_match = MatchSettings.sandbox(player_color)
	GameSession.new_game_settings = null
	_world.setup(_map.width, _map.height)
	_world.match_settings = _match
	FactionColors.set_match(_match)
	if save.is_empty():
		_seed = GameSession.new_game_seed if GameSession.new_game_seed != 0 else Config.get_int("map/seed", 0)
		_generate_map()
	else:
		_seed = int(save.get("seed", 0))
		_world.load_deposits(save.get("deposits", []))
		_world.load_obstacles(save.get("obstacles", []))  # в старых сохранениях препятствий нет
	_pathfinder.setup(_world)
	_map.bind_world(_world)
	_units.name = "Units"
	add_child(_units)
	_selection.name = "Selection"
	add_child(_selection)
	_commands.setup(_world, _units)
	_build.setup(_commands, _world)
	_economy.setup(_world, _pathfinder)
	_population.setup(_world, _economy)
	_power.setup(_world, _economy)
	_units.setup(_world, _pathfinder, _economy)
	_units.set_population(_population)
	_selection.setup(_units, _commands)
	_combat.name = "Combat"
	add_child(_combat)
	_combat.setup(_world, _units, _economy)
	_research.name = "Research"
	add_child(_research)
	_research.setup(_world, _economy)
	_missions.name = "Missions"
	add_child(_missions)
	_missions.setup(_world, _population)
	# Миссии — только в песочнице (GDD). В выживании узел выключен: _process не вызывается.
	if _match.mode != MatchSettings.MODE_SANDBOX:
		_missions.process_mode = Node.PROCESS_MODE_DISABLED
	_territory_view.setup(_world, _map.cell_size)
	_buildings_view.setup(_world, _map.cell_size)
	_ghost_view.setup(_build, _map.cell_size)
	_power_view.setup(_power, _build, _map.cell_size)
	_workers_view.setup(_economy, _map.cell_size)
	_units_view.name = "Units"
	$Views.add_child(_units_view)
	_units_view.setup(_units, _selection, _map.cell_size)
	_shots_view.name = "Shots"
	$Views.add_child(_shots_view)
	_shots_view.setup(_combat, _map.cell_size)
	_box_view.name = "SelectionBox"
	$Views.add_child(_box_view)
	_radius_view.name = "Radius"
	$Views.add_child(_radius_view)
	_radius_view.setup(_world, _map.cell_size)
	_camera.setup(_map.get_bounds())
	_hud.setup(_world, _build, _commands, _economy, _population)
	if _match.mode == MatchSettings.MODE_SANDBOX:
		_hud.set_missions(_missions)
	_hud.set_army(_units, _selection, _input, _camera, _map.cell_size)
	_hud.menu_requested.connect(_game_menu.open)
	_world.main_base_changed.connect(_on_main_base_changed)
	_units.unit_removed.connect(func(_u: Unit) -> void: _queue_end_check())
	_world.building_removed.connect(func(_b: Building) -> void: _queue_end_check())
	_world.building_owner_changed.connect(func(_b: Building, _old: int) -> void: _queue_end_check())
	_hud.building_selected.connect(_radius_view.show_for)
	add_child(_game_menu)
	_game_menu.save_requested.connect(_save_to)
	_game_menu.main_menu_requested.connect(_to_main_menu)

	# connect — подписка на сигнал, как callbacks.append(func) в Python.
	_input.pan_requested.connect(_on_pan)
	_input.zoom_requested.connect(_on_zoom)
	_input.tapped.connect(_on_tapped)
	_input.pointer_moved.connect(_on_pointer_moved)
	_input.secondary_clicked.connect(_on_secondary)
	_input.cancel_requested.connect(_on_cancel)
	_input.box_changed.connect(_on_box_changed)
	_input.box_finished.connect(_on_box_finished)
	_input.rotate_requested.connect(_build.rotate)
	_input.pause_toggle_requested.connect(GameTime.toggle_pause)
	_input.speed_requested.connect(GameTime.set_speed_index)

	if save.is_empty():
		_setup_start()
		GameTime.set_speed_index(0)
	else:
		_apply_save(save)
	_create_ai()
	_autosave_interval = Config.get_float("save/autosave_interval", 300.0)


## Где стартует каждая фракция партии: по кругу, союзники рядом (в песочнице — центр карты).
func _pick_start_centers() -> void:
	var teams: Array[int] = []
	for f: MatchSettings.Faction in _match.factions:
		teams.append(f.team)
	var centers: Array[Vector2i] = MapGenerator.pick_start_centers(_seed, teams, _map.width, _map.height,
		Config.get_float("survival/ring_factor", 0.35))
	_start_centers.clear()
	for i: int in _match.factions.size():
		_start_centers[_match.factions[i].id] = centers[i]


func _generate_map() -> void:
	_pick_start_centers()
	var clear: Array[Vector2i] = []
	clear.assign(_start_centers.values())  # вокруг каждого старта — свободная площадка
	var clear_radius: float = Config.get_float("map/start_clear_radius", 4.0)
	MapGenerator.generate_deposits(_world, _seed, clear, clear_radius)
	MapGenerator.generate_obstacles(_world, _seed, clear, clear_radius,
		Config.get_float("obstacles/per_1000_cells", 0.0), Config.get_int("obstacles/size_min", 1),
		Config.get_int("obstacles/size_max", 1))


## Стартовая расстановка: у каждой фракции партии одинаковый старт — база, дома, жители, ресурсы.
func _setup_start() -> void:
	for f: MatchSettings.Faction in _match.factions:
		_setup_faction_start(f.id, _start_centers[f.id])
	_camera.position = _map.cell_to_world(_start_centers.get(WorldState.PLAYER_ID, Vector2i.ZERO))


## Старт одной фракции: запас ресурсов, база в center и дома рядом.
func _setup_faction_start(owner_id: int, center: Vector2i) -> void:
	var store: ResourceStore = _world.get_store(owner_id)
	var start_resources: Dictionary = Config.get_value("start/resources", {})
	var factor: float = _start_resources_factor()
	for res_id: String in start_resources:
		store.add(res_id, ceili(int(start_resources[res_id]) * factor))
	var base_def: BuildingDef = GameData.get_building("base")
	@warning_ignore("integer_division")
	var base_origin: Vector2i = center - Vector2i((base_def.size.x - 1) / 2, (base_def.size.y - 1) / 2)
	_world.add_building(owner_id, base_def, base_origin, true)
	var houses: Array[Building] = []
	for offset: Array in Config.get_value("population/start_houses", []):
		var cell: Vector2i = center + Vector2i(int(offset[0]), int(offset[1]))
		houses.append(_world.add_building(owner_id, GameData.get_building("house"), cell, true))
	# Дополнительные стартовые жители — по одному в дома по кругу.
	for i: int in Config.get_int("population/start_extra_residents", 0):
		if houses.is_empty():
			break
		houses[i % houses.size()].residents += 1



## ИИ для каждой ИИ-фракции. Состояние ИИ не сохраняется: он всё решает заново по миру.
## Первые решения сдвинуты по времени, чтобы ИИ не думали в один кадр.
func _create_ai() -> void:
	var ai_factions: Array[MatchSettings.Faction] = []
	for f: MatchSettings.Faction in _match.factions:
		if f.ai:
			ai_factions.append(f)
	for i: int in ai_factions.size():
		var f: MatchSettings.Faction = ai_factions[i]
		var ai: AIController = AIController.new()
		ai.name = "AI_%d" % f.id
		add_child(ai)
		var interval: float = float(GameData.get_difficulty(f.difficulty).get("think_interval", 2.0))
		ai.setup(f.id, _world, _commands, _population, _units, _pathfinder, f.difficulty,
			interval * (i + 1) / (ai_factions.size() + 1))
		_ai.append(ai)


## Множитель стартовых ресурсов по выбранному варианту («мало», «обычно», «много»). В песочнице — 1.
func _start_resources_factor() -> float:
	for opt: Dictionary in Config.get_value("survival/start_resources", []):
		if str(opt["id"]) == _match.start_resources:
			return float(opt["factor"])
	return 1.0


# --- Главная база и поражение ---

## GDD: если главная база погибла, главной становится следующая по времени постройки.
func _on_main_base_changed(owner_id: int, _old_main: Building, new_main: Building) -> void:
	if owner_id != WorldState.PLAYER_ID:
		return
	if new_main != null:
		EventBus.message_shown.emit("Главная база потеряна. Главная теперь — база ур. %d" % new_main.level)
	_queue_end_check()


## Проверка — в конце кадра: машина при развёртывании сначала исчезает, а распаковка появляется
## следом; проверка посередине засчитала бы поражение.
func _queue_end_check() -> void:
	if _match_over or _end_check_queued:
		return
	_end_check_queued = true
	_check_match_end.call_deferred()


## Поражение: у игрока не осталось ни баз, ни распаковок, ни мобильных баз.
## Победа (только выживание): то же у всех врагов. Союзники для победы не нужны.
func _check_match_end() -> void:
	_end_check_queued = false
	if _match_over:
		return
	if not _is_faction_alive(WorldState.PLAYER_ID):
		_end_match(false)
		return
	if _match.mode != MatchSettings.MODE_SURVIVAL:
		return
	for f: MatchSettings.Faction in _match.factions:
		if _world.is_enemy(WorldState.PLAYER_ID, f.id) and _is_faction_alive(f.id):
			return
	_end_match(true)


func _is_faction_alive(owner_id: int) -> bool:
	if _world.get_storage(owner_id) != null:
		return true
	for b: Building in _world.get_sites():
		if b.owner_id == owner_id and b.unpacking:
			return true
	for u: Unit in _units.get_units():
		if u.owner_id == owner_id and u.def.deploys and not u.dead:
			return true
	return false


func _end_match(victory: bool) -> void:
	_match_over = true
	GameTime.set_paused(true)
	_hud.show_results(victory, get_results())


## Строки экрана итогов: [название, значение]. Данные — из счётчиков мира.
func get_results() -> Array:
	var p: int = WorldState.PLAYER_ID
	return [
		["Время партии", _format_time(_world.play_time)],
		["Захвачено баз", str(_world.get_match_stat(p, WorldState.STAT_BASES_CAPTURED))],
		["Потеряно баз", str(_world.get_match_stat(p, WorldState.STAT_BASES_LOST))],
		["Уничтожено вражеских солдат", str(_world.get_match_stat(p, WorldState.STAT_UNITS_KILLED))],
		["Потеряно солдат", str(_world.get_match_stat(p, WorldState.STAT_UNITS_LOST))],
		["Разрушено вражеских зданий", str(_world.get_match_stat(p, WorldState.STAT_BUILDINGS_DESTROYED))],
		["Потеряно зданий", str(_world.get_match_stat(p, WorldState.STAT_BUILDINGS_LOST))],
	]


func _format_time(seconds: float) -> String:
	var total: int = int(seconds)
	@warning_ignore("integer_division")
	var h: int = total / 3600
	@warning_ignore("integer_division")
	var m: int = (total % 3600) / 60
	var s: int = total % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, s]
	return "%d:%02d" % [m, s]


# --- Сохранение и загрузка ---

## Снимок всей игры в словарь (потом он пишется в JSON).
func capture_save() -> Dictionary:
	var world: Dictionary = _world.save_state()
	# Груз в руках рабочих при загрузке пропал бы — возвращаем его на склад в сохранении.
	var cargo: Dictionary = _economy.get_cargo_in_hands()
	for owner_id: int in cargo:
		var amounts: Dictionary = world["stores"].get(str(owner_id), {})
		for res_id: String in cargo[owner_id]:
			amounts[res_id] = int(amounts.get(res_id, 0)) + int(cargo[owner_id][res_id])
		world["stores"][str(owner_id)] = amounts
	var stats: Dictionary = _population.get_stats(WorldState.PLAYER_ID)
	return {
		"seed": _seed,
		"match": _match.to_dict(),
		"map": {"width": _map.width, "height": _map.height},
		"deposits": _world.save_deposits(),
		"obstacles": _world.save_obstacles(),
		"world": world,
		"economy": _economy.save_state(),
		"population": _population.save_state(),
		"missions": _missions.save_state(),
		"units": _units.save_state(),
		"camera": {"pos": [_camera.position.x, _camera.position.y], "zoom": _camera.zoom.x},
		"time": {"speed_index": GameTime.speed_index},
		"match_over": _match_over,
		"summary": {"population": stats["total"], "base_level": _world.get_main_base_level(WorldState.PLAYER_ID)},
	}


func _apply_save(save: Dictionary) -> void:
	var id_map: Dictionary = _world.load_state(save.get("world", {}))
	_economy.load_state(save.get("economy", {}), id_map)
	_population.load_state(save.get("population", {}))
	_missions.load_state(save.get("missions", {}))
	_units.load_state(save.get("units", {}))
	var cam: Dictionary = save.get("camera", {})
	if cam.has("pos"):
		_camera.position = Vector2(float(cam["pos"][0]), float(cam["pos"][1]))
		var z: float = float(cam.get("zoom", 1.0))
		_camera.zoom = Vector2(z, z)
	GameTime.set_speed_index(int(save.get("time", {}).get("speed_index", 0)))
	# Итоги уже показывали — после загрузки не показываем снова (игрок решил смотреть дальше).
	_match_over = bool(save.get("match_over", false))


func _save_to(slot: String) -> void:
	if SaveGame.write(slot, capture_save()):
		EventBus.message_shown.emit("Сохранено: %s" % MenuKit.slot_name(slot))


func _to_main_menu() -> void:
	SaveGame.write(SaveGame.AUTOSAVE, capture_save())
	GameSession.go_to_main_menu()


## Автосохранение по реальному времени (не по игровому: на паузе и ×3 — одинаково).
func _process(delta: float) -> void:
	_autosave_elapsed += delta
	if _autosave_elapsed >= _autosave_interval:
		_autosave_elapsed = 0.0
		SaveGame.write(SaveGame.AUTOSAVE, capture_save())


## Системные события: сворачивание на Android и закрытие окна на ПК — сохраняемся.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_node_ready():
			SaveGame.write(SaveGame.AUTOSAVE, capture_save())


func _screen_to_cell(screen_pos: Vector2) -> Vector2i:
	return _map.world_to_cell(_camera.screen_to_world(screen_pos))


func _on_pan(screen_delta: Vector2) -> void:
	_camera.pan_screen(screen_delta)
	_rehover()


func _on_zoom(factor: float, screen_pos: Vector2) -> void:
	_camera.zoom_at(factor, screen_pos)
	_rehover()


func _on_pointer_moved(screen_pos: Vector2) -> void:
	_last_pointer_pos = screen_pos
	_build.hover(_screen_to_cell(screen_pos))


func _rehover() -> void:
	if not _input.last_input_touch:
		_build.hover(_screen_to_cell(_last_pointer_pos))


## Тап/клик левой кнопкой:
## стройка -> поставить; по своему юниту -> выделить его;
## на телефоне при выделенном отряде -> приказ идти (на ПК приказ — правой кнопкой);
## иначе -> снять выделение (ПК) и показать сводку клетки.
func _on_tapped(screen_pos: Vector2) -> void:
	var cell: Vector2i = _screen_to_cell(screen_pos)
	if _build.is_active():
		_build.tap(cell, _input.last_input_touch)
		return
	var unit: Unit = _selection.pick(_screen_to_cell_pos(screen_pos))
	if unit != null:
		_selection.select_one(unit)
		return
	if _input.last_input_touch and _selection.has_selection():
		_order_at(screen_pos)
		return
	if not _input.last_input_touch:
		_selection.clear()
	if _map.is_in_bounds(cell):
		EventBus.cell_tapped.emit(cell)


## Правая кнопка: отмена стройки или приказ выделенному отряду.
func _on_secondary(screen_pos: Vector2) -> void:
	if _build.is_active():
		_build.cancel()
	elif _selection.has_selection():
		_order_at(screen_pos)


func _on_cancel() -> void:
	if _build.is_active():
		_build.cancel()
	else:
		_selection.clear()


## Приказ выделенным в точку экрана: враг под ней — атаковать, иначе — идти.
func _order_at(screen_pos: Vector2) -> void:
	var reason: String = _selection.order_at(_screen_to_cell_pos(screen_pos), _screen_to_cell(screen_pos), _world)
	if reason != "":
		EventBus.message_shown.emit(reason)


## Точка экрана -> дробные координаты клетки (как Unit.pos: целое = клетка).
func _screen_to_cell_pos(screen_pos: Vector2) -> Vector2:
	return _camera.screen_to_world(screen_pos) / float(_map.cell_size) - Vector2(0.5, 0.5)


func _on_box_changed(start: Vector2, current: Vector2) -> void:
	if _build.is_active():
		return
	var a: Vector2 = _camera.screen_to_world(start)
	_box_view.show_box(Rect2(a, _camera.screen_to_world(current) - a))


func _on_box_finished(start: Vector2, end: Vector2) -> void:
	_box_view.hide_box()
	if _build.is_active():
		return
	var a: Vector2 = _screen_to_cell_pos(start)
	_selection.select_rect(Rect2(a, _screen_to_cell_pos(end) - a).abs())
	_hud.set_box_mode(false)  # на телефоне режим рамки одноразовый — дальше палец снова двигает карту
