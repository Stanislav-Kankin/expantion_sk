extends Node2D
## Корневая сцена: связывает ввод, камеру, карту, мир и отображение.
## Здесь только «проводка» сигналов и стартовая расстановка — логики нет.

@onready var _world: WorldState = $World
@onready var _map: GameMap = $Map
@onready var _territory_view: TerritoryView = $Views/Territory
@onready var _buildings_view: BuildingsView = $Views/Buildings
@onready var _camera: CameraController = $Camera
@onready var _input: InputRouter = $InputRouter
@onready var _time_probe: Node2D = $TimeProbe


func _ready() -> void:
	_world.setup(_map.width, _map.height)
	_territory_view.setup(_world, _map.cell_size)
	_buildings_view.setup(_world, _map.cell_size)
	_camera.setup(_map.get_bounds())
	_time_probe.position = _map.get_bounds().get_center()

	# connect — подписка на сигнал, как callbacks.append(func) в Python.
	_input.pan_requested.connect(_camera.pan_screen)
	_input.zoom_requested.connect(_camera.zoom_at)
	_input.tapped.connect(_on_tapped)
	_input.pause_toggle_requested.connect(GameTime.toggle_pause)
	_input.speed_requested.connect(GameTime.set_speed_index)

	_setup_start()


## Стартовая расстановка: запас ресурсов и база игрока в центре карты.
func _setup_start() -> void:
	var store: ResourceStore = _world.get_store(WorldState.PLAYER_ID)
	var start_resources: Dictionary = Config.get_value("start/resources", {})
	for res_id: String in start_resources:
		store.add(res_id, int(start_resources[res_id]))
	@warning_ignore("integer_division")
	var center: Vector2i = Vector2i(_map.width / 2, _map.height / 2)
	_world.add_building(WorldState.PLAYER_ID, GameData.get_building("base"), center)
	_camera.position = _map.cell_to_world(center)


func _on_tapped(screen_pos: Vector2) -> void:
	var cell: Vector2i = _map.world_to_cell(_camera.screen_to_world(screen_pos))
	if _map.is_in_bounds(cell):
		EventBus.cell_tapped.emit(cell)
