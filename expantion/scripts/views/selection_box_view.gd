class_name SelectionBoxView
extends Node2D
## Рамка выделения, пока её тянут. Координаты — мировые (main переводит из экранных).

var _rect: Rect2 = Rect2()
var _visible_box: bool = false


func show_box(world_rect: Rect2) -> void:
	_rect = world_rect.abs()
	_visible_box = true
	queue_redraw()


func hide_box() -> void:
	_visible_box = false
	queue_redraw()


func _draw() -> void:
	if _visible_box:
		draw_rect(_rect, Color(1, 1, 1, 0.12))
		draw_rect(_rect, Color(1, 1, 1, 0.9), false, 2.0)
