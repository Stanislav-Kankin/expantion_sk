class_name GameMap
extends Node2D
## Карта: размеры, перевод координат «пиксели <-> клетка», отрисовка сетки.
## TileMapLayer здесь только рисует. Состояние клеток (территория, залежи) живёт в WorldState.

## Плитки земли: у каждой плитки свой источник (своя текстура) — так при уменьшении
## картинки (мипмапы) соседние плитки не «подтекают» друг в друга.
## Плейсхолдеры (цветные квадраты) — если картинки в data/terrain.json нет.
## Большая бесшовная картинка (трава, лес) задаётся как {"sheet": путь, "grid": N}: она режется
## на N×N плиток и ложится на квадрат N×N клеток, повторяясь по карте без швов.

var width: int = 0
var height: int = 0
var cell_size: int = 0

var _highlighted_cell: Vector2i = Vector2i(-1, -1)
var _world: WorldState
## Варианты плиток (id источников в TileSet): трава, залежи по id, препятствия по id.
var _ground_tiles: Array[int] = []
var _deposit_tiles: Dictionary[String, Array] = {}
var _obstacle_tiles: Dictionary[String, Array] = {}
## Сторона квадрата «большой картинки» для списка плиток (0 — варианты выбираются вразброс).
## Ключ — "ground", "deposit:<id>", "obstacle:<id>".
var _grids: Dictionary[String, int] = {}
## Размер исходной картинки плитки; слои масштабируются, чтобы клетка была cell_size на экране.
var _tile_px: int = 32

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
	var tile_set: TileSet = _make_tileset()
	_ground.tile_set = tile_set
	_deposits.tile_set = tile_set
	# Картинки крупнее клетки: слой уменьшаем, мипмапы сглаживают уменьшение.
	var layer_scale: Vector2 = Vector2.ONE * float(cell_size) / float(_tile_px)
	for layer: TileMapLayer in [_ground, _deposits]:
		layer.scale = layer_scale
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
		_deposits.set_cell(cell, _pick(_obstacle_tiles[obstacle_id], cell, _grids.get("obstacle:" + obstacle_id, 0)),
			Vector2i.ZERO)
		return
	var dep_id: String = _world.get_deposit_id(cell)
	if dep_id == "":
		_deposits.erase_cell(cell)
	else:
		_deposits.set_cell(cell, _pick(_deposit_tiles[dep_id], cell, _grids.get("deposit:" + dep_id, 0)), Vector2i.ZERO)


## Вариант плитки для клетки: зависит только от координат, поэтому одинаков при каждой загрузке.
## grid > 0 — плитки большой картинки: кусок по положению клетки в квадрате grid×grid.
func _pick(variants: Array, cell: Vector2i, grid: int = 0) -> int:
	if grid > 0:
		return int(variants[posmod(cell.y, grid) * grid + posmod(cell.x, grid)])
	var h: int = absi(cell.x * 73856093 ^ cell.y * 19349663)
	return int(variants[h % variants.size()])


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


## TileSet из data/terrain.json. Чего там нет — плейсхолдер-квадрат цвета из данных.
func _make_tileset() -> TileSet:
	var data: Dictionary = GameData.terrain
	_tile_px = int(data.get("tile_px", cell_size))
	var tile_set: TileSet = TileSet.new()
	tile_set.tile_size = Vector2i(_tile_px, _tile_px)
	_ground_tiles = _add_variants(tile_set, data.get("ground", []), Color(0.36, 0.55, 0.30), "ground")
	var deposits: Dictionary = data.get("deposits", {})
	for dep_id: String in GameData.deposit_ids:
		_deposit_tiles[dep_id] = _add_variants(tile_set, deposits.get(dep_id, []), GameData.get_deposit(dep_id).color,
			"deposit:" + dep_id)
	var obstacles: Dictionary = data.get("obstacles", {})
	for obstacle_id: String in GameData.obstacle_ids:
		_obstacle_tiles[obstacle_id] = _add_variants(tile_set, obstacles.get(obstacle_id, []),
			GameData.obstacle_color(obstacle_id), "obstacle:" + obstacle_id)
	return tile_set


## Список плиток из данных: массив вариантов или большая картинка {"sheet", "grid"}.
func _add_variants(tile_set: TileSet, variants: Variant, fallback: Color, key: String) -> Array[int]:
	var result: Array[int] = []
	if variants is Dictionary and (variants as Dictionary).has("sheet"):
		var spec: Dictionary = variants
		var grid: int = maxi(1, int(spec.get("grid", 1)))
		var sheet: Image = _load_image(str(spec["sheet"]), _tile_px * grid)
		if sheet != null and sheet.get_height() >= _tile_px * grid:
			_grids[key] = grid
			for y: int in grid:
				for x: int in grid:
					var piece: Image = sheet.get_region(Rect2i(x * _tile_px, y * _tile_px, _tile_px, _tile_px))
					result.append(_add_image_tile(tile_set, piece))
	elif variants is Array:
		for variant: Variant in variants:
			result.append(_add_tile(tile_set, variant, fallback))
	if result.is_empty():
		result.append(_add_tile(tile_set, null, fallback))
	return result


## Одна плитка — отдельный источник с одной текстурой. Возвращает id источника.
func _add_tile(tile_set: TileSet, variant: Variant, fallback: Color) -> int:
	return _add_image_tile(tile_set, _tile_image(variant, fallback))


func _add_image_tile(tile_set: TileSet, image: Image) -> int:
	image.generate_mipmaps()
	var source: TileSetAtlasSource = TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = Vector2i(_tile_px, _tile_px)
	source.create_tile(Vector2i.ZERO)
	return tile_set.add_source(source)


## Картинка плитки: строка — путь; словарь — base, overlay поверх по центру, tint.
## Нет картинки — заливка цветом (как раньше, до графики).
func _tile_image(variant: Variant, fallback: Color) -> Image:
	var image: Image = Image.create_empty(_tile_px, _tile_px, false, Image.FORMAT_RGBA8)
	var spec: Dictionary = {}
	if variant is String:
		spec = {"base": variant}
	elif variant is Dictionary:
		spec = variant
	# Только картинка поверх, без основы — фон прозрачный: под залежью видна трава слоя земли.
	if spec.has("base") or not spec.has("overlay"):
		image.fill(fallback)
	var base: Image = _load_image(str(spec.get("base", "")))
	if base != null:
		image.blit_rect(base, Rect2i(Vector2i.ZERO, base.get_size()), Vector2i.ZERO)
	var overlay: Image = _load_image(str(spec.get("overlay", "")))
	if overlay != null:
		var k: float = float(spec.get("overlay_scale", 1.0))
		if k != 1.0:
			# Сначала обрезаем прозрачные поля, иначе увеличивать нечего: картинка уже размером с клетку.
			var used: Rect2i = overlay.get_used_rect()
			if used.size.x > 0 and used.size.y > 0:
				overlay = overlay.get_region(used)
			var fit: float = minf(k, float(_tile_px) / maxf(overlay.get_width(), overlay.get_height()))
			overlay.resize(roundi(overlay.get_width() * fit), roundi(overlay.get_height() * fit), Image.INTERPOLATE_LANCZOS)
		if spec.get("flip", false):
			overlay.flip_x()
		if spec.has("overlay_tint"):
			_tint(overlay, Color.from_string(str(spec["overlay_tint"]), Color.WHITE))
		@warning_ignore("integer_division")
		var at: Vector2i = (Vector2i(_tile_px, _tile_px) - overlay.get_size()) / 2
		image.blend_rect(overlay, Rect2i(Vector2i.ZERO, overlay.get_size()), at)
	if spec.has("tint"):
		_tint(image, Color.from_string(str(spec["tint"]), Color.WHITE))
	return image


## Умножить цвета картинки на tint (прозрачность не трогаем).
func _tint(image: Image, tint: Color) -> void:
	for y: int in image.get_height():
		for x: int in image.get_width():
			var c: Color = image.get_pixel(x, y)
			image.set_pixel(x, y, Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a))


## Картинка, приведённая к ширине width (по умолчанию — размер плитки).
func _load_image(path: String, width: int = 0) -> Image:
	if path == "" or not ResourceLoader.exists(path):
		return null
	var texture: Texture2D = load(path)
	var image: Image = texture.get_image()
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	var w: int = width if width > 0 else _tile_px
	if image.get_width() != w:
		image.resize(w, roundi(image.get_height() * float(w) / image.get_width()), Image.INTERPOLATE_LANCZOS)
	return image


func _fill_ground() -> void:
	for y: int in height:
		for x: int in width:
			var cell: Vector2i = Vector2i(x, y)
			_ground.set_cell(cell, _pick(_ground_tiles, cell, _grids.get("ground", 0)), Vector2i.ZERO)


func _on_cell_tapped(cell: Vector2i) -> void:
	_highlighted_cell = cell
	queue_redraw()  # попросить Godot вызвать _draw() в следующем кадре


## Подсветка выбранной клетки рамкой. _draw вызывается движком, не каждый кадр, а по queue_redraw.
func _draw() -> void:
	if not is_in_bounds(_highlighted_cell):
		return
	var rect: Rect2 = Rect2(Vector2(_highlighted_cell * cell_size), Vector2(cell_size, cell_size))
	draw_rect(rect, Color(1, 1, 0.3, 0.9), false, 2.0)
