class_name CameraController
extends Camera2D
## Камера: сдвиг и зум по командам из InputRouter. Сама ввод не читает.
## Работает в реальном времени — на паузе камерой двигать можно.

var zoom_min: float = 0.25
var zoom_max: float = 3.0
var bounds: Rect2 = Rect2()


func _ready() -> void:
	zoom_min = Config.get_float("camera/zoom_min", zoom_min)
	zoom_max = Config.get_float("camera/zoom_max", zoom_max)


func setup(map_bounds: Rect2) -> void:
	bounds = map_bounds
	position = bounds.get_center()


## Сдвинуть мир вслед за пальцем/мышью на screen_delta пикселей экрана.
func pan_screen(screen_delta: Vector2) -> void:
	position -= screen_delta / zoom.x
	_clamp_to_bounds()


## Зум к точке экрана: точка карты под курсором/центром щипка остаётся на месте.
func zoom_at(factor: float, screen_pos: Vector2) -> void:
	var before: Vector2 = screen_to_world(screen_pos)
	var z: float = clampf(zoom.x * factor, zoom_min, zoom_max)
	zoom = Vector2(z, z)
	position += before - screen_to_world(screen_pos)
	_clamp_to_bounds()


## Поставить центр камеры в точку мира (миникарта).
func center_on(world_pos: Vector2) -> void:
	position = world_pos
	_clamp_to_bounds()


## Перевод координат экрана в мировые (камера без поворота, якорь по центру).
func screen_to_world(screen_pos: Vector2) -> Vector2:
	var view_size: Vector2 = get_viewport_rect().size
	return position + (screen_pos - view_size * 0.5) / zoom.x


## Центр камеры не выходит за карту.
func _clamp_to_bounds() -> void:
	if bounds.has_area():
		position = position.clamp(bounds.position, bounds.end)
