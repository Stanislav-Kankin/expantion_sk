class_name WorkersView
extends Node2D
## Рисует всех рабочих: картинка человечка по роли (game_config worker_graphics), повёрнутая
## по ходу, на кружке цвета фракции; квадратик цвета груза. Нет картинки — кружок цвета роли.
## Рабочие двигаются, поэтому перерисовка каждый кадр.

## Цвет рабочего по роли (индекс = Worker.Kind).
const KIND_COLORS: Array[Color] = [
	Color(0.95, 0.9, 0.78),  # носильщик — светлый
	Color(0.45, 0.32, 0.2),  # добытчик — коричневый
	Color(0.55, 0.8, 0.35),  # производитель (ферма) — зелёный
	Color(1.0, 0.85, 0.2),   # оператор (станция) — жёлтый
	Color(0.35, 0.35, 0.35), # мусорщик — серый
]
const GARBAGE_COLOR: Color = Color(0.25, 0.2, 0.15)

var _economy: EconomySystem
var _cell_size: float = 32.0
## Картинка по роли (индекс = Worker.Kind); null — рисуем кружок.
var _sprites: Array[Texture2D] = []
var _sprite_size: float = 0.55
## Куда смотрит рабочий (радианы) и где был в прошлом кадре — только для отображения.
var _facing: Dictionary[Worker, float] = {}
var _last_pos: Dictionary[Worker, Vector2] = {}


func setup(economy: EconomySystem, cell_size: int) -> void:
	_economy = economy
	_cell_size = cell_size
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var paths: Dictionary = Config.get_value("worker_graphics/sprites", {})
	_sprite_size = Config.get_float("worker_graphics/size", _sprite_size)
	for kind_name: String in Worker.Kind.keys():
		_sprites.append(SpriteCache.get_texture(str(paths.get(kind_name.to_lower(), ""))))


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _economy == null:
		return
	var radius: float = _cell_size * 0.22
	var box: Vector2 = Vector2.ONE * _cell_size * 0.22
	var facing: Dictionary[Worker, float] = {}
	var last_pos: Dictionary[Worker, Vector2] = {}
	for w: Worker in _economy.get_workers():
		var center: Vector2 = (w.pos + Vector2(0.5, 0.5)) * _cell_size
		# Поворот по ходу; стоит — смотрит, куда смотрел.
		var angle: float = _facing.get(w, PI / 2.0)
		var step: Vector2 = w.pos - _last_pos.get(w, w.pos)
		if step.length_squared() > 0.000001:
			angle = step.angle()
		facing[w] = angle
		last_pos[w] = w.pos
		var texture: Texture2D = _sprites[w.kind] if w.kind < _sprites.size() else null
		if texture != null:
			draw_circle(center, radius, Color(FactionColors.get_color(w.owner_id), 0.6))
			var tex_size: Vector2 = texture.get_size()
			var draw_size: Vector2 = tex_size * (_sprite_size * _cell_size / maxf(tex_size.x, tex_size.y))
			draw_set_transform(center, angle)  # картинки смотрят вправо (угол 0)
			draw_texture_rect(texture, Rect2(-draw_size * 0.5, draw_size), false)
			draw_set_transform(Vector2.ZERO)
		else:
			draw_circle(center, radius, KIND_COLORS[w.kind])
			draw_circle(center, radius, FactionColors.get_color(w.owner_id), false, 2.0)
		if w.is_carrying():
			var box_pos: Vector2 = center + Vector2(radius * 0.3, -radius * 1.4)
			var cargo: Color = GARBAGE_COLOR if w.carry_res == "garbage" else GameData.resource_color(w.carry_res)
			draw_rect(Rect2(box_pos, box), cargo)
	# Словари собираются заново — ушедшие рабочие выпадают сами.
	_facing = facing
	_last_pos = last_pos
