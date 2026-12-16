extends Node2D
## ВРЕМЕННО, для проверки этапа 0: кружок, который ездит по кругу на игровом времени.
## На паузе стоит, на x2/x3 ускоряется. Удалим, когда появятся настоящие юниты.

const ORBIT_RADIUS: float = 160.0
const ANGULAR_SPEED: float = 1.0  # радиан в игровую секунду

var _angle: float = 0.0


func _process(delta: float) -> void:
	_angle += ANGULAR_SPEED * GameTime.scaled(delta)
	queue_redraw()


func _draw() -> void:
	var pos: Vector2 = Vector2.RIGHT.rotated(_angle) * ORBIT_RADIUS
	draw_arc(Vector2.ZERO, ORBIT_RADIUS, 0.0, TAU, 64, Color(1, 1, 1, 0.25), 2.0)
	draw_circle(pos, 12.0, Color(0.9, 0.3, 0.2))
