extends Node2D
## Корневая сцена: связывает ввод, камеру, карту и время.
## Здесь только «проводка» сигналов — логики нет.

@onready var _map: GameMap = $Map
@onready var _camera: CameraController = $Camera
@onready var _input: InputRouter = $InputRouter
@onready var _time_probe: Node2D = $TimeProbe


func _ready() -> void:
	_camera.setup(_map.get_bounds())
	_time_probe.position = _map.get_bounds().get_center()

	# connect — подписка на сигнал, как callbacks.append(func) в Python.
	_input.pan_requested.connect(_camera.pan_screen)
	_input.zoom_requested.connect(_camera.zoom_at)
	_input.tapped.connect(_on_tapped)
	_input.pause_toggle_requested.connect(GameTime.toggle_pause)
	_input.speed_requested.connect(GameTime.set_speed_index)


func _on_tapped(screen_pos: Vector2) -> void:
	var cell: Vector2i = _map.world_to_cell(_camera.screen_to_world(screen_pos))
	if _map.is_in_bounds(cell):
		EventBus.cell_tapped.emit(cell)
