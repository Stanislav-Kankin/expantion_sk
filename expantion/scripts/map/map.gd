class_name GameMap
extends Node2D
## Карта: размеры, перевод координат «пиксели <-> клетка», отрисовка сетки.
## TileMapLayer здесь только рисует. Состояние клеток (территория, залежи) живёт в WorldState.

const SOURCE_ID: int = 0
const TILE_LIGHT: Vector2i = Vector2i(0, 0)
const TILE_DARK: Vector2i = Vector2i(1, 0)
## Тайлы залежей идут в атласе после двух тайлов травы, в порядке GameData.deposit_ids.
const FIRST_DEPOSIT_TILE: int = 2
## Размер «шахматного» блока для фона — чтобы было видно движение камеры.
const CHECKER_BLOCK: int = 4

var width: int = 0
var height: int = 0
var cell_size: int = 0

var _highlighted_cell: Vector2i = Vector2i(-1, -1)
var _world: WorldState
## id залежи -> координаты её тайла в атласе.
var _deposit_tiles: Dictionary[String, Vector2i] = {}
## id препятствия -> координаты его тайла (после тайлов залежей).
var _obstacle_tiles: Dictionary[String, Vector2i] = {}

## Ground в сцене помечен show_behind_parent: иначе дочерний узел рисуется поверх родителя
## и закрывает подсветку клетки, которую Map рисует в _draw().
## @onready — значение присваивается, когда узел готов (дети уже созданы).
## $Ground — короткая запись get_node("Ground"), дочерний узел из map.tscn.
@onready var _ground: TileMapLayer = $Ground
@onready var _deposits: TileMapLayer = $Deposits


func _ready() -> void:
	width = Config.get_int("map/width", 64)
	height = Config.get_int("map/height", 64)
	cell_size = Config.get_int("map/cell_size", 32)
	var tile_set: TileSet = _make_placeholder_tileset()
	_ground.tile_set = tile_set
	_deposits.tile_set = tile_set
	_fill_ground()
	EventBus.cell_tapped.connect(_on_cell_tapped)


## Сменить размер карты (сохранение со своим размером). Землю перерисовываем заново.
func set_size(new_width: int, new_height: int) -> void:
	if new_width == width and new_height == height:
		return
	width = new_width
	height = new_height
	_ground.clear()
	_deposits.clear()
	_fill_ground()


## Показать залежи мира и следить за их выработкой.
func bind_world(world: WorldState) -> void:
	_world = world
	for y: int in height:
		for x: int in width:
			_update_deposit_cell(Vector2i(x, y))
	_world.deposit_changed.connect(_update_deposit_cell)


func _update_deposit_cell(cell: Vector2i) -> void:
	var obstacle_id: String = _world.get_obstacle_id(cell)
	if obstacle_id != "":
		_deposits.set_cell(cell, SOURCE_ID, _obstacle_tiles[obstacle_id])
		return
	var dep_id: String = _world.get_deposit_id(cell)
	if dep_id == "":
		_deposits.erase_cell(cell)
	else:
		_deposits.set_cell(cell, SOURCE_ID, _deposit_tiles[dep_id])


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


## Плейсхолдер: два оттенка травы с тонкой линией сетки и по тайлу на каждую залежь.
## Картинка рисуется в коде, файлов графики пока нет.
func _make_placeholder_tileset() -> TileSet:
	var tile_count: int = FIRST_DEPOSIT_TILE + GameData.deposit_ids.size() + GameData.obstacle_ids.size()
	var image: Image = Image.create_empty(cell_size * tile_count, cell_size, false, Image.FORMAT_RGBA8)
	_paint_tile(image, 0, Color(0.36, 0.55, 0.30))
	_paint_tile(image, 1, Color(0.32, 0.50, 0.27))
	for i: int in GameData.deposit_ids.size():
		var dep_id: String = GameData.deposit_ids[i]
		_paint_deposit_tile(image, FIRST_DEPOSIT_TILE + i, GameData.get_deposit(dep_id).color)
		_deposit_tiles[dep_id] = Vector2i(FIRST_DEPOSIT_TILE + i, 0)
	for i: int in GameData.obstacle_ids.size():
		var obstacle_id: String = GameData.obstacle_ids[i]
		var index: int = FIRST_DEPOSIT_TILE + GameData.deposit_ids.size() + i
		_paint_obstacle_tile(image, index, GameData.obstacle_color(obstacle_id))
		_obstacle_tiles[obstacle_id] = Vector2i(index, 0)

	var source: TileSetAtlasSource = TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = Vector2i(cell_size, cell_size)
	for i: int in tile_count:
		source.create_tile(Vector2i(i, 0))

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


## Залежь: заливка + квадрат поменьше другим оттенком, чтобы отличалась от травы.
func _paint_deposit_tile(image: Image, index: int, color: Color) -> void:
	var origin: Vector2i = Vector2i(index * cell_size, 0)
	@warning_ignore("integer_division")
	var inset: int = cell_size / 5
	image.fill_rect(Rect2i(origin, Vector2i(cell_size, cell_size)), color)
	image.fill_rect(Rect2i(origin + Vector2i(inset, inset), Vector2i(cell_size - inset * 2, cell_size - inset * 2)), color.lightened(0.15))


## Препятствие: сплошная клетка без зазора (соседние сливаются в одно пятно) с тёмной штриховкой.
func _paint_obstacle_tile(image: Image, index: int, color: Color) -> void:
	var origin: Vector2i = Vector2i(index * cell_size, 0)
	image.fill_rect(Rect2i(origin, Vector2i(cell_size, cell_size)), color)
	var dark: Color = color.darkened(0.35)
	@warning_ignore("integer_division")
	var step: int = cell_size / 4
	for k: int in range(0, cell_size * 2, step):
		for t: int in 2:  # диагональ толщиной 2 пикселя
			for d: int in cell_size:
				var x: int = k - d + t
				if x >= 0 and x < cell_size:
					image.set_pixel(origin.x + x, origin.y + d, dark)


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
