class_name UnitsView
extends Node2D
## Рисует юнитов: круг цвета фракции с буквой, белое кольцо у выделенных,
## полоска HP у раненых. Юниты двигаются, поэтому перерисовка каждый кадр.

const SELECTED_COLOR: Color = Color(1, 1, 1)
const HP_BACK: Color = Color(0.15, 0.05, 0.05)
const HP_FRONT: Color = Color(0.3, 0.9, 0.3)
## Рамка будущей базы под выделенной мобильной базой: можно / нельзя развернуть.
const DEPLOY_OK: Color = Color(0.3, 1.0, 0.4, 0.9)
const DEPLOY_BAD: Color = Color(1.0, 0.3, 0.3, 0.9)

var _units: UnitSystem
var _selection: SelectionController
var _cell_size: float = 32.0
var _font: Font


func setup(units: UnitSystem, selection: SelectionController, cell_size: int) -> void:
	_units = units
	_selection = selection
	_cell_size = cell_size
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _units == null:
		return
	var radius: float = _cell_size * 0.32
	var selected: Array[Unit] = _selection.get_selected()
	for u: Unit in selected:
		if u.def.deploys and not u.moving:
			_draw_deploy_frame(u)
	for u: Unit in _units.get_units():
		var center: Vector2 = (u.pos + Vector2(0.5, 0.5)) * _cell_size
		if u.def.vehicle:
			# Машина — квадрат крупнее солдата.
			var half: float = _cell_size * 0.42
			var box: Rect2 = Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)
			draw_rect(box, FactionColors.get_color(u.owner_id))
			draw_rect(box, Color.BLACK, false, 1.5)
			if selected.has(u):
				draw_rect(box.grow(3.0), SELECTED_COLOR, false, 2.0)
		else:
			draw_circle(center, radius, FactionColors.get_color(u.owner_id))
			draw_circle(center, radius, Color.BLACK, false, 1.5)
			if selected.has(u):
				draw_circle(center, radius + 3.0, SELECTED_COLOR, false, 2.0)
		var size: int = 14
		var text_w: float = _font.get_string_size(u.def.letter, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string(_font, center + Vector2(-text_w / 2.0, size * 0.35), u.def.letter,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
		var max_hp: int = u.get_max_hp()
		if u.hp < max_hp:
			var bar: Rect2 = Rect2(center + Vector2(-radius, -radius - 6.0), Vector2(radius * 2.0, 3.0))
			draw_rect(bar, HP_BACK)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * u.hp / float(max_hp), bar.size.y)), HP_FRONT)


func _draw_deploy_frame(u: Unit) -> void:
	var size: Vector2i = GameData.get_building("base").size
	var rect: Rect2 = Rect2(Vector2(_units.get_deploy_origin(u)) * _cell_size, Vector2(size) * _cell_size)
	var ok: bool = _units.check_deploy(u.owner_id, u) == ""
	var color: Color = DEPLOY_OK if ok else DEPLOY_BAD
	draw_rect(rect, Color(color, 0.15))
	draw_rect(rect, color, false, 2.0)
