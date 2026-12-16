class_name GameMap
extends Node2D
## Карта: размеры, перевод координат «пиксели <-> клетка», отрисовка сетки.
## TileMapLayer здесь только рисует. Состояние клеток (территория, ресурсы)
## появится позже в отдельных данных, а не в тайлах.

const SOURCE_ID: int = 0
const TILE_LIGHT: Vector2i = Vector2i(0, 0)
const TILE_DARK: Vector2i = Vector2i(1, 0)
## Размер «шахматного» блока для фона — чтобы было видно движение камеры.
const CHECKER_BLOCK: int = 4

var width: int = 0
var height: int = 0
var cell_size: int = 0

var _highlighted_cell: Vector2i = Vector2i(-1, -1)

## Ground в сцене помечен show_behind_parent: иначе дочерний узел рисуется поверх родителя
## и закрывает подсветку клетки, которую Map рисует в _draw().
## @onready — значение присваивается, когда узел готов (дети уже созданы).
## $Ground — короткая запись get_node("Ground"), дочерний узел из map.tscn.
@onready var _ground: TileMapLayer = $Ground


func _ready() -> void:
	width = Config.get_int("map/width", 64)
	height = Config.get_int("map/height", 64)
	cell_size = Config.get_int("map/cell_size", 32)
	_ground.tile_set = _make_placeholder_tileset()
	_fill_ground()
	EventBus.cell_tapped.connect(_on_cell_tapped)


## Границы карты в мировых координатах (пикселях).
func get_bounds() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(width, height) * cell_size)


func world_to_cell(world_pos: Vector2) -> Vector2i:
	return _ground.local_to_map(_ground.to_local(world_pos))


## Центр клетки в мировых координатах.
func cell_to_world(cell: Vector2i) -> Vector2:
	return _ground.to_global(_ground.map_to_local(cell))


func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


## Плейсхолдер: два оттенка травы с тонкой линией сетки, картинка рисуется в коде.
func _make_placeholder_tileset() -> TileSet:
	var image: Image = Image.create_empty(cell_size * 2, cell_size, false, Image.FORMAT_RGBA8)
	_paint_tile(image, 0, Color(0.36, 0.55, 0.30))
	_paint_tile(image, 1, Color(0.32, 0.50, 0.27))

	var source: TileSetAtlasSource = TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = Vector2i(cell_size, cell_size)
	source.create_tile(TILE_LIGHT)
	source.create_tile(TILE_DARK)

	var tile_set: TileSet = TileSet.new()
	tile_set.tile_size = Vector2i(cell_size, cell_size)
	tile_set.add_source(source, SOURCE_ID)
	return tile_set


func _paint_tile(image: Image, index: int, color: Color) -> void:
	var origin: Vector2i = Vector2i(index * cell_size, 0)
	image.fill_rect(Rect2i(origin, Vector2i(cell_size, cell_size)), color)
	var line: Color = color.darkened(0.25)
	image.fill_rect(Rect2i(origin, Vector2i(cell_size, 1)), line)
	image.fill_rect(Rect2i(origin, Vector2i(1, cell_size)), line)


func _fill_ground() -> void:
	for y: int in height:
		for x: int in width:
			@warning_ignore("integer_division")  # деление нацело здесь и нужно
			var dark: bool = ((x / CHECKER_BLOCK) + (y / CHECKER_BLOCK)) % 2 == 1
			_ground.set_cell(Vector2i(x, y), SOURCE_ID, TILE_DARK if dark else TILE_LIGHT)


func _on_cell_tapped(cell: Vector2i) -> void:
	_highlighted_cell = cell
	queue_redraw()  # попросить Godot вызвать _draw() в следующем кадре


## Подсветка выбранной клетки рамкой. _draw вызывается движком, не каждый кадр, а по queue_redraw.
func _draw() -> void:
	if not is_in_bounds(_highlighted_cell):
		return
	var rect: Rect2 = Rect2(Vector2(_highlighted_cell * cell_size), Vector2(cell_size, cell_size))
	draw_rect(rect, Color(1, 1, 0.3, 0.9), false, 2.0)
