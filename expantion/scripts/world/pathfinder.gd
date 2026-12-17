class_name Pathfinder
extends RefCounted
## Поиск пути по клеткам. AStarGrid2D — встроенный в Godot A* для сетки:
## помечаем непроходимые клетки (solid), он строит путь. Сетка обновляется точечно по сигналу мира.

var _astar: AStarGrid2D = AStarGrid2D.new()


func setup(world: WorldState) -> void:
	_astar.region = Rect2i(0, 0, world.width, world.height)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES  # по диагонали, но не срезая углы
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	for y: int in world.height:
		for x: int in world.width:
			var cell: Vector2i = Vector2i(x, y)
			if not world.is_passable(cell):
				_astar.set_point_solid(cell, true)
	world.passability_changed.connect(func(cell: Vector2i, passable: bool) -> void:
		_astar.set_point_solid(cell, not passable))


func is_walkable(cell: Vector2i) -> bool:
	return _astar.is_in_boundsv(cell) and not _astar.is_point_solid(cell)


## Путь точно до клетки goal (для юнитов). Первый элемент — старт. Пустой — дойти нельзя.
func find_path(from: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	if not _astar.is_in_boundsv(from) or not is_walkable(goal):
		return []
	var from_solid: bool = _astar.is_point_solid(from)
	_astar.set_point_solid(from, false)  # юнит мог оказаться в клетке, где потом поставили здание
	var path: Array[Vector2i] = _astar.get_id_path(from, goal)
	_astar.set_point_solid(from, from_solid)
	return path


## Клетки здания, к которым можно подойти (у клетки есть проходимая соседняя по стороне),
## от ближней к from к дальней, не больше max_count. Ближайшая клетка здания может быть
## зажата соседними зданиями — тогда идти надо к другой его стороне.
func building_targets(b: Building, from: Vector2i, max_count: int = 4) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in b.get_cells():
		for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if is_walkable(cell + offset):
				result.append(cell)
				break
	result.sort_custom(func(a: Vector2i, c: Vector2i) -> bool:
		return Vector2(a).distance_squared_to(Vector2(from)) < Vector2(c).distance_squared_to(Vector2(from)))
	if result.size() > max_count:
		result.resize(max_count)
	return result


## Путь до клетки рядом с целью (саму цель — здание или лес — не занимаем).
## Первый элемент — стартовая клетка. Пустой массив — дойти нельзя.
func find_path_to_adjacent(from: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	if not _astar.is_in_boundsv(from) or not _astar.is_in_boundsv(goal):
		return []
	# Старт и цель временно делаем проходимыми: рабочий может стоять в здании, а цель — само здание.
	var from_solid: bool = _astar.is_point_solid(from)
	var goal_solid: bool = _astar.is_point_solid(goal)
	_astar.set_point_solid(from, false)
	_astar.set_point_solid(goal, false)
	var path: Array[Vector2i] = _astar.get_id_path(from, goal)
	_astar.set_point_solid(from, from_solid)
	_astar.set_point_solid(goal, goal_solid)
	if path.is_empty():
		return []
	if path.size() > 1:
		path.remove_at(path.size() - 1)  # последний шаг — в саму цель, его не делаем
	return path


## Можно ли дойти от from до клетки рядом с goal, если клетки block заняты (для проверки места
## под будущее здание). Сетка временно меняется и сразу восстанавливается.
func can_reach_with_block(from: Vector2i, goal: Vector2i, block: Rect2i) -> bool:
	var changed: Array[Vector2i] = []
	for y: int in range(block.position.y, block.end.y):
		for x: int in range(block.position.x, block.end.x):
			var cell: Vector2i = Vector2i(x, y)
			if _astar.is_in_boundsv(cell) and not _astar.is_point_solid(cell):
				_astar.set_point_solid(cell, true)
				changed.append(cell)
	var ok: bool = not find_path_to_adjacent(from, goal).is_empty()
	for cell: Vector2i in changed:
		_astar.set_point_solid(cell, false)
	return ok
