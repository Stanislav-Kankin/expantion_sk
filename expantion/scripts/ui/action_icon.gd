class_name ActionIcon
extends Button
## Квадратная кнопка с иконкой, нарисованной кодом, или с картинкой (picture).
## Неактивная — серая.

enum Kind { DEMOLISH, REPAIR, UPGRADE, TRAIN, STORAGE, URGENT, RESEARCH }

const SIZE: Vector2 = Vector2(64, 64)
const ACTIVE: Color = Color(0.95, 0.95, 0.9)
const INACTIVE: Color = Color(0.45, 0.45, 0.45)
const DOLLAR: Color = Color(0.45, 0.9, 0.4)
const URGENT_ON: Color = Color(1.0, 0.6, 0.15)

var kind: Kind = Kind.DEMOLISH
## Картинка вместо нарисованного значка (например, юнит у иконки найма). null — рисуем кодом.
var picture: Texture2D = null


func _init(icon_kind: Kind = Kind.DEMOLISH) -> void:
	kind = icon_kind
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	custom_minimum_size = SIZE
	focus_mode = Control.FOCUS_NONE
	toggle_mode = true


func _draw() -> void:
	var c: Color = INACTIVE if disabled else ACTIVE
	var s: float = size.x
	var mid: Vector2 = size / 2.0
	if picture != null:
		# «Срочно» включено — оранжевая подложка (значок и так оранжевый, нужна заметная разница).
		if kind == Kind.URGENT and button_pressed and not disabled:
			draw_rect(Rect2(Vector2(3, 3), size - Vector2(6, 6)), URGENT_ON)
		# Серая картинка у неактивной кнопки — через modulate.
		var tint: Color = Color(0.4, 0.4, 0.4, 0.8) if disabled else Color.WHITE
		SpriteCache.draw_fitted(self, picture, Rect2(Vector2(s, s) * 0.1, Vector2(s, s) * 0.8), tint)
		return
	match kind:
		Kind.DEMOLISH:
			# Знак доллара.
			var font: Font = ThemeDB.fallback_font
			var fs: int = int(s * 0.7)
			var w: float = font.get_string_size("$", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, Vector2(mid.x - w / 2.0, mid.y + fs * 0.35), "$", HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				INACTIVE if disabled else DOLLAR)
		Kind.REPAIR:
			# Молоток (наклон вправо) и гаечный ключ (наклон влево) крест-накрест.
			draw_set_transform(mid, deg_to_rad(45.0))
			draw_rect(Rect2(-3, -s * 0.05, 6, s * 0.38), c)           # рукоять молотка
			draw_rect(Rect2(-s * 0.16, -s * 0.2, s * 0.32, s * 0.14), c)  # боёк
			draw_set_transform(mid, deg_to_rad(-45.0))
			draw_rect(Rect2(-2.5, -s * 0.2, 5, s * 0.46), c)            # ручка ключа
			draw_arc(Vector2(0, -s * 0.24), s * 0.1, deg_to_rad(-60), deg_to_rad(240), 12, c, 4.0)  # зев ключа
			draw_set_transform(Vector2.ZERO)
		Kind.UPGRADE:
			# Две стрелки-«галочки» вверх.
			for dy: float in [-s * 0.12, s * 0.1]:
				var y: float = mid.y + dy
				draw_polyline(PackedVector2Array([Vector2(mid.x - s * 0.22, y + s * 0.12), Vector2(mid.x, y - s * 0.08),
					Vector2(mid.x + s * 0.22, y + s * 0.12)]), c, 5.0)
		Kind.TRAIN:
			# Солдат: голова, тело, ружьё за плечом.
			draw_circle(mid + Vector2(0, -s * 0.2), s * 0.1, c)
			draw_rect(Rect2(mid.x - s * 0.11, mid.y - s * 0.08, s * 0.22, s * 0.32), c)
			draw_line(mid + Vector2(s * 0.08, s * 0.2), mid + Vector2(s * 0.26, -s * 0.3), c, 3.0)
		Kind.URGENT:
			# «Срочно»: восклицательный знак в круге; включено — оранжевый круг.
			if button_pressed and not disabled:
				draw_circle(mid, s * 0.34, URGENT_ON)
			else:
				draw_arc(mid, s * 0.34, 0.0, TAU, 32, c, 3.0)
			var ink: Color = Color(0.1, 0.1, 0.1) if button_pressed and not disabled else c
			draw_rect(Rect2(mid.x - 3, mid.y - s * 0.22, 6, s * 0.28), ink)
			draw_circle(mid + Vector2(0, s * 0.17), 3.5, ink)
		Kind.RESEARCH:
			# Колба: горлышко и треугольная колба с жидкостью.
			draw_rect(Rect2(mid.x - s * 0.07, mid.y - s * 0.32, s * 0.14, s * 0.2), c, false, 3.0)
			var flask: PackedVector2Array = PackedVector2Array([mid + Vector2(-s * 0.07, -s * 0.12),
				mid + Vector2(-s * 0.28, s * 0.28), mid + Vector2(s * 0.28, s * 0.28), mid + Vector2(s * 0.07, -s * 0.12)])
			draw_polyline(flask, c, 3.0)
			draw_line(flask[1], flask[2], c, 3.0)
			draw_colored_polygon(PackedVector2Array([mid + Vector2(-s * 0.18, s * 0.08),
				mid + Vector2(-s * 0.26, s * 0.26), mid + Vector2(s * 0.26, s * 0.26), mid + Vector2(s * 0.18, s * 0.08)]),
				INACTIVE if disabled else DOLLAR)
		Kind.STORAGE:
			# Ящик с крышкой и стрелкой внутрь — «принимать ресурсы».
			draw_rect(Rect2(mid.x - s * 0.26, mid.y - s * 0.05, s * 0.52, s * 0.3), c, false, 3.0)
			draw_line(mid + Vector2(-s * 0.3, -s * 0.05), mid + Vector2(s * 0.3, -s * 0.05), c, 4.0)
			draw_line(mid + Vector2(0, -s * 0.34), mid + Vector2(0, s * 0.1), c, 4.0)
			draw_polyline(PackedVector2Array([mid + Vector2(-s * 0.1, 0), mid + Vector2(0, s * 0.1),
				mid + Vector2(s * 0.1, 0)]), c, 4.0)
