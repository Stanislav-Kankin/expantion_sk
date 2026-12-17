class_name UnitsView
extends Node2D
## Рисует юнитов. С картинкой (sprite в данных): пятно цвета фракции под юнитом и картинка,
## повёрнутая по ходу движения (стоит и атакует по приказу — к цели).
## Без картинки — прежний значок: круг (пехота), квадрат (техника), ромб (авиация) с буквой.
## Белое кольцо у выделенных, полоска HP у раненых. Юниты двигаются — перерисовка каждый кадр.

const SELECTED_COLOR: Color = Color(1, 1, 1)
const HP_BACK: Color = Color(0.15, 0.05, 0.05)
const HP_FRONT: Color = Color(0.3, 0.9, 0.3)
## Рамка будущей базы под выделенной мобильной базой: можно / нельзя развернуть.
const DEPLOY_OK: Color = Color(0.3, 1.0, 0.4, 0.9)
const DEPLOY_BAD: Color = Color(1.0, 0.3, 0.3, 0.9)
## Пятно цвета фракции под картинкой юнита — чей он, видно издалека.
const PLATE_ALPHA: float = 0.55
## Тень авиации: насколько ниже юнита (в клетках) и прозрачность.
const AIR_SHADOW_OFFSET: float = 0.45
const AIR_SHADOW_ALPHA: float = 0.3

var _units: UnitSystem
var _selection: SelectionController
var _cell_size: float = 32.0
var _font: Font
## Куда смотрит юнит (радианы) и где он был в прошлом кадре — чисто для отображения.
var _facing: Dictionary[Unit, float] = {}
var _last_pos: Dictionary[Unit, Vector2] = {}


func setup(units: UnitSystem, selection: SelectionController, cell_size: int) -> void:
	_units = units
	_selection = selection
	_cell_size = cell_size
	_font = ThemeDB.fallback_font
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _units == null:
		return
	var selected: Array[Unit] = _selection.get_selected()
	for u: Unit in selected:
		if u.def.deploys and not u.moving:
			_draw_deploy_frame(u)
	# Сначала наземные, потом авиация — самолёты рисуются поверх.
	var ordered: Array[Unit] = []
	var flying: Array[Unit] = []
	var facing: Dictionary[Unit, float] = {}
	var last_pos: Dictionary[Unit, Vector2] = {}
	for u: Unit in _units.get_units():
		facing[u] = _update_facing(u)
		last_pos[u] = u.pos
		if u.def.air:
			flying.append(u)
		else:
			ordered.append(u)
	# Словари собираются заново — погибшие юниты из них выпадают сами.
	_facing = facing
	_last_pos = last_pos
	ordered.append_array(flying)
	for u: Unit in ordered:
		var center: Vector2 = (u.pos + Vector2(0.5, 0.5)) * _cell_size
		var texture: Texture2D = SpriteCache.get_texture(u.def.sprite)
		var half: float
		if texture != null:
			half = _draw_sprite_unit(u, texture, center, selected.has(u))
		else:
			half = _draw_placeholder(u, center, selected.has(u))
		var max_hp: int = u.get_max_hp()
		if u.hp < max_hp:
			var bar: Rect2 = Rect2(center + Vector2(-half, -half - 6.0), Vector2(half * 2.0, 3.0))
			draw_rect(bar, HP_BACK)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * u.hp / float(max_hp), bar.size.y)), HP_FRONT)


## Куда смотрит юнит: по ходу движения; стоит с целью приказа — на цель; иначе как раньше.
func _update_facing(u: Unit) -> float:
	var angle: float = _facing.get(u, PI / 2.0)  # новый юнит смотрит вниз, «на игрока»
	var step: Vector2 = u.pos - _last_pos.get(u, u.pos)
	if step.length_squared() > 0.000001:
		return step.angle()
	if u.target_unit != null:
		var to_unit: Vector2 = u.target_unit.pos - u.pos
		if to_unit.length_squared() > 0.01:
			return to_unit.angle()
	elif u.target_building != null:
		var r: Rect2i = u.target_building.get_rect()
		var to_building: Vector2 = (Vector2(r.position) + Vector2(r.size) * 0.5 - Vector2(0.5, 0.5)) - u.pos
		if to_building.length_squared() > 0.01:
			return to_building.angle()
	return angle


## Юнит картинкой. Возвращает половину размера — для полоски HP.
func _draw_sprite_unit(u: Unit, texture: Texture2D, center: Vector2, is_selected: bool) -> float:
	var tex_size: Vector2 = texture.get_size()
	var draw_size: Vector2 = tex_size * (u.def.sprite_size * _cell_size / maxf(tex_size.x, tex_size.y))
	var half: float = u.def.sprite_size * _cell_size * 0.5
	var color: Color = FactionColors.get_color(u.owner_id)
	var plate_r: float = half * 0.8
	if u.def.air:
		# Авиация: тень на земле ниже, пятно фракции — кольцом вокруг (самолёт его не закрывает).
		draw_circle(center + Vector2(0, AIR_SHADOW_OFFSET * _cell_size), plate_r * 0.6, Color(0, 0, 0, AIR_SHADOW_ALPHA))
		draw_arc(center, plate_r, 0.0, TAU, 24, Color(color, 0.9), 2.5)
	else:
		draw_circle(center, plate_r, Color(color, PLATE_ALPHA))
		draw_arc(center, plate_r, 0.0, TAU, 24, color, 2.0)
	var rotation_angle: float = 0.0
	if u.def.sprite_rotates:
		rotation_angle = _facing.get(u, PI / 2.0) - deg_to_rad(u.def.sprite_angle)
	draw_set_transform(center, rotation_angle)
	draw_texture_rect(texture, Rect2(-draw_size * 0.5, draw_size), false)
	draw_set_transform(Vector2.ZERO)
	if is_selected:
		draw_arc(center, half + 3.0, 0.0, TAU, 32, SELECTED_COLOR, 2.0)
	return half


## Прежний значок (если у юнита нет картинки). Возвращает половину размера.
func _draw_placeholder(u: Unit, center: Vector2, is_selected: bool) -> float:
	var radius: float = _cell_size * 0.32
	if u.def.air:
		# Авиация — ромб с тенью снизу.
		var r: float = _cell_size * 0.48
		draw_circle(center + Vector2(0, _cell_size * 0.35), r * 0.45, Color(0, 0, 0, 0.3))
		var diamond: PackedVector2Array = PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0),
			center + Vector2(0, r), center + Vector2(-r, 0)])
		draw_colored_polygon(diamond, FactionColors.get_color(u.owner_id))
		diamond.append(diamond[0])
		draw_polyline(diamond, Color.BLACK, 1.5)
		if is_selected:
			draw_arc(center, r + 3.0, 0.0, TAU, 24, SELECTED_COLOR, 2.0)
	elif u.def.vehicle:
		# Машина — квадрат крупнее солдата.
		var half: float = _cell_size * 0.42
		var box: Rect2 = Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)
		draw_rect(box, FactionColors.get_color(u.owner_id))
		draw_rect(box, Color.BLACK, false, 1.5)
		if is_selected:
			draw_rect(box.grow(3.0), SELECTED_COLOR, false, 2.0)
	else:
		draw_circle(center, radius, FactionColors.get_color(u.owner_id))
		draw_circle(center, radius, Color.BLACK, false, 1.5)
		if is_selected:
			draw_circle(center, radius + 3.0, SELECTED_COLOR, false, 2.0)
	var size: int = 14
	var text_w: float = _font.get_string_size(u.def.letter, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(_font, center + Vector2(-text_w / 2.0, size * 0.35), u.def.letter,
		HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
	return radius


func _draw_deploy_frame(u: Unit) -> void:
	var size: Vector2i = GameData.get_building("base").size
	var rect: Rect2 = Rect2(Vector2(_units.get_deploy_origin(u)) * _cell_size, Vector2(size) * _cell_size)
	var ok: bool = _units.check_deploy(u.owner_id, u) == ""
	var color: Color = DEPLOY_OK if ok else DEPLOY_BAD
	draw_rect(rect, Color(color, 0.15))
	draw_rect(rect, color, false, 2.0)
