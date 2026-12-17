class_name ShotsView
extends Node2D
## Выстрелы — короткие жёлтые линии от стрелка к цели. Живут доли секунды реального времени.

const LIFETIME: float = 0.12
const COLOR: Color = Color(1.0, 0.9, 0.4)
const BLAST_LIFETIME: float = 0.5
const BLAST_COLOR: Color = Color(1.0, 0.5, 0.1, 0.55)

const ROCKET_COLOR: Color = Color(1.0, 0.35, 0.2)

var _combat: CombatSystem
var _cell_size: float = 32.0
## [откуда, куда, сколько осталось жить]
var _shots: Array[Array] = []
## Взрывы: [центр, радиус в пикселях, сколько осталось жить]
var _blasts: Array[Array] = []
## В прошлом кадре были ракеты — нужно ещё раз перерисовать, чтобы стереть их.
var _had_projectiles: bool = false


func setup(combat: CombatSystem, cell_size: int) -> void:
	_cell_size = cell_size
	_combat = combat
	combat.shot_fired.connect(func(from: Vector2, to: Vector2) -> void:
		_shots.append([(from + Vector2(0.5, 0.5)) * _cell_size, (to + Vector2(0.5, 0.5)) * _cell_size, LIFETIME]))
	combat.exploded.connect(func(at: Vector2, radius: float) -> void:
		_blasts.append([(at + Vector2(0.5, 0.5)) * _cell_size, radius * _cell_size, BLAST_LIFETIME]))


func _process(delta: float) -> void:
	if _shots.is_empty() and _blasts.is_empty():
		if not _combat.get_projectiles().is_empty() or _had_projectiles:
			_had_projectiles = not _combat.get_projectiles().is_empty()
			queue_redraw()  # ракеты летят — перерисовываем каждый кадр
		return
	_had_projectiles = not _combat.get_projectiles().is_empty()
	for shot: Array in _shots:
		shot[2] -= delta
	for blast: Array in _blasts:
		blast[2] -= delta
	_shots = _shots.filter(func(shot: Array) -> bool: return shot[2] > 0.0)
	_blasts = _blasts.filter(func(blast: Array) -> bool: return blast[2] > 0.0)
	queue_redraw()


func _draw() -> void:
	for shot: Array in _shots:
		draw_line(shot[0], shot[1], COLOR, 2.0)
	# Ракета — короткая красная черта носом к цели.
	for p: Projectile in _combat.get_projectiles():
		var head: Vector2 = (p.pos + Vector2(0.5, 0.5)) * _cell_size
		var dir: Vector2 = (p.target - p.pos).normalized()
		draw_line(head - dir * _cell_size * 0.5, head, ROCKET_COLOR, 4.0)
		draw_circle(head, 3.0, Color(1.0, 0.85, 0.3))
	# Взрыв — оранжевый круг, который растёт и бледнеет.
	for blast: Array in _blasts:
		var t: float = 1.0 - blast[2] / BLAST_LIFETIME
		var color: Color = BLAST_COLOR
		color.a *= 1.0 - t
		draw_circle(blast[0], blast[1] * (0.6 + 0.4 * t), color)
		draw_arc(blast[0], blast[1], 0.0, TAU, 48, Color(1.0, 0.7, 0.2, 1.0 - t), 2.0)
