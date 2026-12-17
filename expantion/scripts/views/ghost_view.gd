class_name GhostView
extends Node2D
## «Призрак» здания в режиме стройки: зелёный — можно, красный — нельзя.
## Плюс круг будущей территории (цветом призрака) или рабочий радиус добытчика (жёлтым).

const OK_COLOR: Color = Color(0.3, 1.0, 0.4, 0.55)
const BAD_COLOR: Color = Color(1.0, 0.25, 0.25, 0.55)
const WORK_RADIUS_COLOR: Color = Color(1.0, 0.9, 0.3, 0.9)
const POWER_RADIUS_COLOR: Color = Color(0.4, 0.8, 1.0, 0.9)

var _build: BuildController
var _cell_size: float = 32.0


func setup(build: BuildController, cell_size: int) -> void:
	_build = build
	_cell_size = cell_size
	_build.ghost_changed.connect(queue_redraw)
	_build.state_changed.connect(queue_redraw)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _draw() -> void:
	if _build == null or not _build.is_active() or not _build.ghost_visible:
		return
	var def: BuildingDef = _build.active_def
	if _build.is_line_mode():
		_draw_line_ghost()
		return
	var color: Color = OK_COLOR if _build.ghost_reason == "" else BAD_COLOR
	var origin: Vector2i = _build.get_ghost_origin()
	var size: Vector2i = _build.get_ghost_size()
	var rect: Rect2 = Rect2(Vector2(origin) * _cell_size, Vector2(size) * _cell_size)
	draw_rect(rect, color)
	var texture: Texture2D = SpriteCache.get_texture(def.sprite)
	if texture != null:
		SpriteCache.draw_fitted(self, texture, rect.grow(-2.0), Color(1, 1, 1, 0.75))
	draw_rect(rect, Color(color, 1.0), false, 2.0)
	var center: Vector2 = (Building.footprint_center(size, origin) + Vector2(0.5, 0.5)) * _cell_size
	if def.territory_radius > 0.0:
		draw_arc(center, def.territory_radius * _cell_size, 0.0, TAU, 96, Color(color, 0.9), 2.0)
	if def.power_radius > 0.0:
		draw_arc(center, def.power_radius * _cell_size, 0.0, TAU, 128, POWER_RADIUS_COLOR, 2.0)
	if def.work_radius > 0.0:
		draw_arc(center, def.work_radius * _cell_size, 0.0, TAU, 96, WORK_RADIUS_COLOR, 2.0)


## Линия: каждая клетка своим цветом — зелёная встанет, красная будет пропущена.
func _draw_line_ghost() -> void:
	var cells: Array[Vector2i] = _build.get_ghost_cells()
	for i: int in cells.size():
		var ok: bool = i < _build.ghost_cells_ok.size() and _build.ghost_cells_ok[i]
		var color: Color = OK_COLOR if ok else BAD_COLOR
		var rect: Rect2 = Rect2(Vector2(cells[i]) * _cell_size, Vector2.ONE * _cell_size)
		draw_rect(rect, color)
		draw_rect(rect, Color(color, 1.0), false, 2.0)
	# Начало линии — белая рамка, чтобы было видно, откуда тянем.
	if _build.line_started:
		draw_rect(Rect2(Vector2(_build.line_start) * _cell_size, Vector2.ONE * _cell_size), Color.WHITE, false, 3.0)
