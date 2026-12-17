class_name BuildingsView
extends Node2D
## Рисует здания плейсхолдерами: квадрат цвета здания, рамка цвета владельца, буква.
## Стройплощадка — полупрозрачная, с полоской: жёлтая — доставка ресурсов, зелёная — таймер стройки.
## Красный «!» — у здания есть проблемы (нет рабочих, энергии, мусор...), причина видна по тапу.
## Уровень — точки внизу слева (со 2-го уровня). Стрелка вверх слева сверху — можно улучшить:
## зелёная — хватает ресурсов, бледная — уровень базы позволяет, но ресурсов пока нет.
## Склад — столбики по ресурсам цветом ресурса: высота = сколько лежит из вместимости,
## деления — «ящики» по 10 единиц. Бледный фон — ресурс склад не принимает.
## Есть картинка (sprite в данных) — рисуется она на светлой подложке цвета владельца, без буквы;
## нет — прежний цветной квадрат с буквой.

const INSET: float = 3.0
const SITE_ALPHA: float = 0.35
## Стройка с картинкой — картинка полупрозрачная (видно, что ещё не готово).
const SITE_SPRITE_ALPHA: float = 0.45
## Подложка цвета владельца под картинкой здания.
const PLATE_ALPHA: float = 0.3
const BAR_HEIGHT: float = 4.0
const DELIVERY_COLOR: Color = Color(1.0, 0.8, 0.2)
const BUILD_COLOR: Color = Color(0.3, 0.9, 0.3)
const WARNING_COLOR: Color = Color(1.0, 0.2, 0.2)
const LEVEL_COLOR: Color = Color(1.0, 0.85, 0.2)
const UPGRADE_READY_COLOR: Color = Color(0.3, 1.0, 0.35)
const UPGRADE_WAIT_COLOR: Color = Color(1.0, 1.0, 1.0, 0.55)
## Одно деление столбика склада — столько единиц ресурса.
const STOCK_CRATE: int = 10

var _world: WorldState
var _cell_size: float = 32.0


func setup(world: WorldState, cell_size: int) -> void:
	_world = world
	_cell_size = cell_size
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var redraw: Callable = func(_b: Building) -> void: queue_redraw()
	_world.building_added.connect(redraw)
	_world.building_changed.connect(redraw)
	_world.building_removed.connect(redraw)
	# Хватает ли ресурсов на улучшение — меняется вместе со складом.
	_world.get_store(WorldState.PLAYER_ID).changed.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	if _world == null:
		return
	var font: Font = ThemeDB.fallback_font
	var font_size: int = int(_cell_size * 0.6)
	for b: Building in _world.get_buildings():
		var rect: Rect2 = Rect2(Vector2(b.cell) * _cell_size, Vector2(b.get_size()) * _cell_size).grow(-INSET)
		var alpha: float = 1.0 if b.constructed else SITE_ALPHA
		var owner_color: Color = FactionColors.get_color(b.owner_id)
		var texture: Texture2D = SpriteCache.get_texture(b.def.sprite)
		var is_wh: bool = b.constructed and b.def.warehouse_capacity > 0
		if texture != null:
			# Подложка цвета владельца — чьё здание, видно и на картинке.
			draw_rect(rect, Color(owner_color, PLATE_ALPHA * alpha))
			SpriteCache.draw_fitted(self, texture, rect.grow(-1.0), Color(1, 1, 1, alpha if b.constructed else SITE_SPRITE_ALPHA))
			draw_rect(rect, owner_color, false, 2.0)
			if is_wh:
				_draw_stock(rect, b, font_size)
		else:
			draw_rect(rect, Color(b.def.color, alpha))
			draw_rect(rect, owner_color, false, 2.0)
			var baseline: Vector2 = Vector2(rect.position.x, rect.get_center().y + font_size * 0.35)
			if is_wh:
				baseline.y = rect.position.y + font_size * 0.95  # у склада буква сверху, ниже — столбики
				_draw_stock(rect, b, font_size)
			draw_string(font, baseline, b.def.letter, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, Color(0.1, 0.1, 0.1, alpha))
		if not b.constructed:
			_draw_progress(rect, b)
			if b.urgent and b.owner_id == WorldState.PLAYER_ID:
				# Срочная стройка: оранжевый кружок с «!» в левом верхнем углу.
				var p: Vector2 = rect.position + Vector2(8, 8)
				draw_circle(p, 7.0, Color(1.0, 0.6, 0.15))
				draw_string(font, p + Vector2(-3, 5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.1, 0.1, 0.1))
		elif b.upgrading:
			var bar: Rect2 = Rect2(rect.position.x, rect.end.y + 1.0, rect.size.x, BAR_HEIGHT)
			draw_rect(bar, Color(0, 0, 0, 0.6))
			var t: float = b.upgrade_elapsed / maxf(b.def.get_level_time(b.level + 1), 0.001)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * t, bar.size.y)), BUILD_COLOR)
		# Полоска HP сверху — только у повреждённых.
		var max_hp: int = b.get_max_hp()
		if b.constructed and b.hp < max_hp and max_hp > 0:
			var hp_bar: Rect2 = Rect2(rect.position.x, rect.position.y - BAR_HEIGHT - 1.0, rect.size.x, BAR_HEIGHT)
			draw_rect(hp_bar, Color(0.15, 0.05, 0.05, 0.85))
			draw_rect(Rect2(hp_bar.position, Vector2(hp_bar.size.x * b.hp / float(max_hp), hp_bar.size.y)), Color(0.3, 0.9, 0.3))
		if b.constructed and b.level > 1:
			_draw_level(rect, b.level)
		if b.def.is_storage and b.constructed and _world.get_storage(b.owner_id) == b:
			_draw_crown(rect)
		if b.constructed and b.owner_id == WorldState.PLAYER_ID:
			var state: int = _upgrade_state(b)
			if state > 0:
				_draw_up_arrow(rect, UPGRADE_READY_COLOR if state == 2 else UPGRADE_WAIT_COLOR)
		# «!» — проблемы только у своих зданий (у чужих их не видно).
		if b.constructed and b.owner_id == WorldState.PLAYER_ID and not b.get_problems().is_empty():
			draw_string(font, rect.position + Vector2(rect.size.x - 6, 12), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, WARNING_COLOR)


## Столбики запаса склада: по одному на ресурс, снизу вверх.
func _draw_stock(rect: Rect2, b: Building, font_size: int) -> void:
	var area: Rect2 = rect.grow(-4.0)
	var top_pad: float = font_size * 1.1
	area.position.y += top_pad
	area.size.y -= top_pad + 3.0
	var ids: Array[String] = GameData.resource_ids
	if area.size.y <= 4.0 or ids.is_empty():
		return
	var gap: float = 2.0
	var col_w: float = (area.size.x - gap * (ids.size() - 1)) / ids.size()
	var cap: float = maxf(float(b.def.warehouse_capacity), 1.0)
	for i: int in ids.size():
		var res_id: String = ids[i]
		var col: Rect2 = Rect2(area.position.x + i * (col_w + gap), area.position.y, col_w, area.size.y)
		var accepted: bool = b.accepts.get(res_id, false)
		draw_rect(col, Color(0, 0, 0, 0.45 if accepted else 0.15))
		var amount: int = b.stock.get(res_id, 0)
		if amount > 0:
			var h: float = col.size.y * minf(amount / cap, 1.0)
			draw_rect(Rect2(col.position.x, col.end.y - h, col.size.x, h), GameData.resource_color(res_id))
			# Деления-«ящики»: видно, сколько примерно лежит.
			var crate_h: float = col.size.y * STOCK_CRATE / cap
			var y: float = col.end.y - crate_h
			while y > col.end.y - h + 0.5:
				draw_line(Vector2(col.position.x, y), Vector2(col.end.x, y), Color(0, 0, 0, 0.5), 1.0)
				y -= crate_h
		if accepted:
			draw_rect(col, Color(1, 1, 1, 0.35), false, 1.0)


func _draw_progress(rect: Rect2, b: Building) -> void:
	var bar: Rect2 = Rect2(rect.position.x, rect.end.y + 1.0, rect.size.x, BAR_HEIGHT)
	draw_rect(bar, Color(0, 0, 0, 0.6))
	if b.is_fully_delivered():
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * b.get_build_progress(), bar.size.y)), BUILD_COLOR)
	else:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * b.get_delivery_progress(), bar.size.y)), DELIVERY_COLOR)


## Корона над главной базой (временный значок до графики этапа 8).
func _draw_crown(rect: Rect2) -> void:
	var c: Vector2 = Vector2(rect.get_center().x, rect.position.y + 4.0)
	var pts: PackedVector2Array = PackedVector2Array([
		c + Vector2(-9, 7), c + Vector2(-9, -1), c + Vector2(-4.5, 3), c + Vector2(0, -4),
		c + Vector2(4.5, 3), c + Vector2(9, -1), c + Vector2(9, 7)])
	draw_colored_polygon(pts, LEVEL_COLOR)
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.8), 1.5)


## Точки уровня внизу слева: по одной на уровень.
func _draw_level(rect: Rect2, level: int) -> void:
	var r: float = 2.5
	for i: int in level:
		var center: Vector2 = Vector2(rect.position.x + 4.0 + i * (r * 2.0 + 1.5), rect.end.y - 4.0)
		draw_circle(center, r + 1.0, Color(0, 0, 0, 0.7))
		draw_circle(center, r, LEVEL_COLOR)


## 0 — улучшить нельзя, 1 — уровень базы позволяет, но не хватает ресурсов, 2 — можно сейчас.
func _upgrade_state(b: Building) -> int:
	if b.upgrading or b.level >= b.def.get_max_level():
		return 0
	# Обычное здание не выше уровня базы; сама база ограничена только своим максимумом.
	if not b.def.upgrade.is_empty() and b.level >= _world.get_main_base_level(b.owner_id):
		return 0
	return 2 if _world.get_store(b.owner_id).can_afford(b.def.get_level_cost(b.level + 1)) else 1


## Стрелка вверх в левом верхнем углу здания.
func _draw_up_arrow(rect: Rect2, color: Color) -> void:
	var o: Vector2 = rect.position + Vector2(2.0, 2.0)
	var tri: PackedVector2Array = PackedVector2Array([o + Vector2(5, 0), o + Vector2(10, 6), o + Vector2(0, 6)])
	draw_colored_polygon(tri, color)
	draw_rect(Rect2(o + Vector2(3, 6), Vector2(4, 5)), color)
