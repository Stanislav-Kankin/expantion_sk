class_name Projectile
extends RefCounted
## Снаряд в полёте (этап 8.3): ракета ракетного танка, позже — бомбы.
## Летит по прямой в точку; урон — по прилёте, по области. ПВО (8.4) сможет его сбить.

var owner_id: int = 0
## Где сейчас и куда летит (клетки, как Unit.pos).
var pos: Vector2 = Vector2.ZERO
var target: Vector2 = Vector2.ZERO
## Клеток в игровую секунду.
var speed: float = 6.0
var damage: int = 0
var radius: float = 0.0
## Сбит или долетел — из списка убирается.
var done: bool = false
