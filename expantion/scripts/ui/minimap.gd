class_name Minimap
extends Control
## Миникарта (этап 8, визуал): вся карта в углу экрана.
## Земля и территория — две картинки, 1 точка = 1 клетка; перерисовываются только при изменениях
## (залежь кончилась, территория сдвинулась). Здания, юниты и рамка камеры рисуются поверх
## раз в refresh_interval секунд реального времени — не каждый кадр, юнитов могут быть сотни.
## Клик или тап — камера прыгает туда, протяжка — камера едет следом.
## Control съедает эти нажатия, поэтому в игру (InputRouter) они не попадают.

## Цвет пустой земли на миникарте, если у травы нет картинки.
const GROUND_COLOR: Color = Color(0.25, 0.55, 0.3)
const TERRITORY_ALPHA: float = 0.5
const CAMERA_FRAME_COLOR: Color = Color(1, 1, 1, 0.9)
const BORDER_COLOR: Color = Color(0, 0, 0, 0.8)
## Юнит на миникарте — квадратик в столько точек экрана (иначе на большой карте не видно).
const UNIT_DOT: float = 3.0

var _world: WorldState
var _units: UnitSystem
var _camera: CameraController
var _cell_size: int = 32
var _terrain_image: Image
var _terrain_texture: ImageTexture
var _territory_image: Image
var _territory_texture: ImageTexture
var _territory_dirty: bool = false
var _refresh_interval: float = 0.5
var _elapsed: float = 0.0
## Камера с прошлой перерисовки — рамку двигаем сразу, как камера сдвинулась.
var _last_camera: Vector3 = Vector3.ZERO
## Сколько точек экрана на одну клетку.
var _scale: float = 1.0
var _dragging: bool = false
## Цвет травы — средний цвет её картинки.
var _ground_color: Color = GROUND_COLOR
## Залежи и препятствия, нарисованные большой картинкой (лес), — тоже средний цвет картинки.
## Остальные (камень, жилы — серые валуны) берут цвет из данных, иначе на миникарте их не различить.
var _sheet_colors: Dictionary[String, Color] = {}


func setup(world: WorldState, units: UnitSystem, camera: CameraController, cell_size: int) -> void:
	_world = world
	_units = units
	_camera = camera
	_cell_size = cell_size
	_refresh_interval = Config.get_float("minimap/refresh_interval", 0.5)
	# Размер: длинная сторона карты — size точек, короткая — по пропорции.
	var side: float = Config.get_float("minimap/size", 220.0)
	_scale = side / float(maxi(_world.width, _world.height))
	custom_minimum_size = Vector2(_world.width, _world.height) * _scale
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_read_terrain_colors()
	_terrain_image = Image.create(_world.width, _world.height, false, Image.FORMAT_RGBA8)
	for y: int in _world.height:
		for x: int in _world.width:
			_terrain_image.set_pixel(x, y, _terrain_color(Vector2i(x, y)))
	_terrain_texture = ImageTexture.create_from_image(_terrain_image)
	_territory_image = Image.create(_world.width, _world.height, false, Image.FORMAT_RGBA8)
	_territory_texture = ImageTexture.create_from_image(_territory_image)
	_rebuild_territory()
	_world.deposit_changed.connect(_on_cell_changed)
	_world.passability_changed.connect(func(cell: Vector2i, _p: bool) -> void: _on_cell_changed(cell))
	_world.territory_changed.connect(func() -> void: _territory_dirty = true)
	queue_redraw()


## Цвета из картинок земли (data/terrain.json): трава и всё, что задано большой картинкой {sheet}.
func _read_terrain_colors() -> void:
	var data: Dictionary = GameData.terrain
	var ground: Variant = data.get("ground", [])
	if ground is Dictionary and (ground as Dictionary).has("sheet"):
		_ground_color = _average_color(str(ground["sheet"]), _ground_color)
	for group: String in ["deposits", "obstacles"]:
		var entries: Dictionary = data.get(group, {})
		for id: String in entries:
			var entry: Variant = entries[id]
			if entry is Dictionary and (entry as Dictionary).has("sheet"):
				_sheet_colors[id] = _average_color(str(entry["sheet"]), Color.MAGENTA)


## Средний цвет картинки (уменьшаем до 8×8 и усредняем). Нет картинки — fallback.
func _average_color(path: String, fallback: Color) -> Color:
	if not ResourceLoader.exists(path):
		return fallback
	var image: Image = (load(path) as Texture2D).get_image()
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	image.resize(8, 8, Image.INTERPOLATE_BILINEAR)
	var sum: Color = Color(0, 0, 0, 0)
	for y: int in 8:
		for x: int in 8:
			sum += image.get_pixel(x, y)
	return Color(sum.r / 64.0, sum.g / 64.0, sum.b / 64.0)


## Цвет клетки земли: препятствие, залежь или трава.
func _terrain_color(cell: Vector2i) -> Color:
	var obstacle_id: String = _world.get_obstacle_id(cell)
	if obstacle_id != "":
		return _sheet_colors.get(obstacle_id, GameData.obstacle_color(obstacle_id))
	var dep_id: String = _world.get_deposit_id(cell)
	if dep_id != "":
		if _sheet_colors.has(dep_id):
			return _sheet_colors[dep_id]
		var def: DepositDef = GameData.get_deposit(dep_id)
		if def != null:
			return def.color
	return _ground_color


func _on_cell_changed(cell: Vector2i) -> void:
	if not _world.is_in_bounds(cell):
		return
	_terrain_image.set_pixel(cell.x, cell.y, _terrain_color(cell))
	_terrain_texture.update(_terrain_image)
	queue_redraw()


func _rebuild_territory() -> void:
	_territory_dirty = false
	_territory_image.fill(Color(0, 0, 0, 0))
	var territory: Dictionary[Vector2i, int] = _world.get_territory()
	for cell: Vector2i in territory:
		_territory_image.set_pixelv(cell, Color(FactionColors.get_color(territory[cell]), TERRITORY_ALPHA))
	_territory_texture.update(_territory_image)


func _process(delta: float) -> void:
	if _world == null or not is_visible_in_tree():
		return
	# Реальное время, не GameTime: на паузе миникарта тоже должна отвечать камере.
	_elapsed += delta
	var cam: Vector3 = Vector3(_camera.position.x, _camera.position.y, _camera.zoom.x)
	if _elapsed >= _refresh_interval or cam != _last_camera:
		if _elapsed >= _refresh_interval:
			_elapsed = 0.0
			if _territory_dirty:
				_rebuild_territory()
		_last_camera = cam
		queue_redraw()


func _draw() -> void:
	if _world == null:
		return
	var area: Rect2 = Rect2(Vector2.ZERO, size)
	draw_texture_rect(_terrain_texture, area, false)
	draw_texture_rect(_territory_texture, area, false)
	for b: Building in _world.get_buildings():
		var r: Rect2i = b.get_rect()
		var color: Color = FactionColors.get_color(b.owner_id)
		if not b.constructed:
			color.a = 0.5
		var rect: Rect2 = Rect2(Vector2(r.position) * _scale, Vector2(r.size) * _scale)
		# Здание не меньше 2 точек — иначе дом на большой карте пропадает.
		rect = rect.grow(maxf(0.0, (2.0 - rect.size.x) * 0.5))
		draw_rect(rect, color)
		if b == _world.get_storage(b.owner_id):  # главная база — с тёмной обводкой
			draw_rect(rect.grow(1.0), BORDER_COLOR, false, 1.0)
	for u: Unit in _units.get_units():
		var p: Vector2 = (u.pos + Vector2(0.5, 0.5)) * _scale
		draw_rect(Rect2(p - Vector2(UNIT_DOT, UNIT_DOT) * 0.5, Vector2(UNIT_DOT, UNIT_DOT)),
			FactionColors.get_color(u.owner_id).lightened(0.3))
	# Рамка камеры: что сейчас видно на экране.
	var view: Vector2 = _camera.get_viewport_rect().size / _camera.zoom.x
	var top_left: Vector2 = (_camera.position - view * 0.5) / float(_cell_size) * _scale
	var frame: Rect2 = Rect2(top_left, view / float(_cell_size) * _scale).intersection(area)
	draw_rect(frame, CAMERA_FRAME_COLOR, false, 1.5)
	draw_rect(area, BORDER_COLOR, false, 2.0)


## Мышь; касание пальцем Godot тоже присылает как мышь (эмуляция мыши от тача включена по умолчанию).
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_move_camera(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_move_camera(event.position)
		accept_event()


func _move_camera(local_pos: Vector2) -> void:
	var cell_pos: Vector2 = local_pos / _scale
	_camera.center_on(cell_pos * float(_cell_size))
	queue_redraw()
