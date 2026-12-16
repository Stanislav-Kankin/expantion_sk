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

## Последняя позиция мыши на экране — чтобы призрак не отставал, когда камера едет с клавиатуры.
var _last_pointer_pos: Vector2 = Vector2.ZERO
var _pathfinder: Pathfinder = Pathfinder.new()


func _ready() -> void:
	_world.setup(_map.width, _map.height)
	_generate_map()
	_pathfinder.setup(_world)
	_map.bind_world(_world)
	_commands.setup(_world)
	_build.setup(_commands, _world)
	_economy.setup(_world, _pathfinder)
	_population.setup(_world, _economy)
	_power.setup(_world, _economy)
	_territory_view.setup(_world, _map.cell_size)
	_buildings_view.setup(_world, _map.cell_size)
	_ghost_view.setup(_build, _map.cell_size)
	_power_view.setup(_power, _build, _map.cell_size)
	_workers_view.setup(_economy, _map.cell_size)
	_camera.setup(_map.get_bounds())
	_hud.setup(_world, _build, _commands, _economy, _population)

	# connect — подписка на сигнал, как callbacks.append(func) в Python.
	_input.pan_requested.connect(_on_pan)
	_input.zoom_requested.connect(_on_zoom)
	_input.tapped.connect(_on_tapped)
	_input.pointer_moved.connect(_on_pointer_moved)
	_input.secondary_clicked.connect(func(_pos: Vector2) -> void: _build.cancel())
	_input.cancel_requested.connect(_build.cancel)
	_input.rotate_requested.connect(_build.rotate)
	_input.pause_toggle_requested.connect(GameTime.toggle_pause)
	_input.speed_requested.connect(GameTime.set_speed_index)

	_setup_start()


func _start_cell() -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(_map.width / 2, _map.height / 2)


func _generate_map() -> void:
	MapGenerator.generate_deposits(_world, Config.get_int("map/seed", 0), _start_cell(),
		Config.get_float("map/start_clear_radius", 4.0))


## Стартовая расстановка: запас ресурсов, база игрока в центре карты и дома рядом.
func _setup_start() -> void:
	var store: ResourceStore = _world.get_store(WorldState.PLAYER_ID)
	var start_resources: Dictionary = Config.get_value("start/resources", {})
	for res_id: String in start_resources:
		store.add(res_id, int(start_resources[res_id]))
	var center: Vector2i = _start_cell()
	var base_def: BuildingDef = GameData.get_building("base")
	@warning_ignore("integer_division")
	var base_origin: Vector2i = center - Vector2i((base_def.size.x - 1) / 2, (base_def.size.y - 1) / 2)
	_world.add_building(WorldState.PLAYER_ID, base_def, base_origin, true)
	for offset: Array in Config.get_value("population/start_houses", []):
		var cell: Vector2i = center + Vector2i(int(offset[0]), int(offset[1]))
		_world.add_building(WorldState.PLAYER_ID, GameData.get_building("house"), cell, true)
	_camera.position = _map.cell_to_world(center)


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


func _on_tapped(screen_pos: Vector2) -> void:
	var cell: Vector2i = _screen_to_cell(screen_pos)
	if _build.is_active():
		_build.tap(cell, _input.last_input_touch)
	elif _map.is_in_bounds(cell):
		EventBus.cell_tapped.emit(cell)
