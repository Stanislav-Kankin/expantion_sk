class_name MapGenerator
## Генерация карты: залежи пятнами по шуму. Шум (FastNoiseLite) — плавная «случайная»
## функция от координат: соседние клетки получают близкие значения, поэтому выходят пятна, а не крошка.


## Где стоит вражеская база: на расстоянии distance от старта, направление — случайное от зерна.
## Не ближе margin клеток к краю карты.
static func pick_enemy_center(seed_value: int, start: Vector2i, distance: float, width: int, height: int,
		margin: int = 8) -> Vector2i:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value + 777  # своё зерно, чтобы не зависеть от генерации залежей
	var angle: float = rng.randf_range(0.0, TAU)
	var c: Vector2 = Vector2(start) + Vector2.from_angle(angle) * distance
	return Vector2i(clampi(roundi(c.x), margin, width - 1 - margin), clampi(roundi(c.y), margin, height - 1 - margin))


## clear_centers — площадки без залежей (старт игрока, вражеская база).
static func generate_deposits(world: WorldState, seed_value: int, clear_centers: Array[Vector2i], clear_radius: float) -> void:
	var index: int = 0
	# Свой генератор случайных чисел с тем же зерном: одно зерно — одна и та же карта и запасы.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for dep_id: String in GameData.deposit_ids:
		var dep: DepositDef = GameData.get_deposit(dep_id)
		var noise: FastNoiseLite = FastNoiseLite.new()
		noise.seed = seed_value + index * 1000
		noise.frequency = dep.noise_frequency
		for y: int in world.height:
			for x: int in world.width:
				var cell: Vector2i = Vector2i(x, y)
				if world.get_deposit_id(cell) != "":
					continue  # клетку уже занял тип, который идёт раньше в списке
				if _is_clear(cell, clear_centers, clear_radius):
					continue
				if noise.get_noise_2d(x, y) > dep.threshold:
					world.set_deposit(cell, dep_id, rng.randi_range(dep.amount_min, dep.amount_max))
		index += 1


## Препятствия (овраги, завалы): прямоугольники случайного размера в случайных местах.
## Не заходят на свободные площадки у баз; залежи под ними убираются. Перекрываться
## друг с другом могут — так получаются фигуры сложнее прямоугольника.
static func generate_obstacles(world: WorldState, seed_value: int, clear_centers: Array[Vector2i],
		clear_radius: float, per_1000_cells: float, size_min: int, size_max: int) -> void:
	if GameData.obstacle_ids.is_empty():
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value + 555  # своё зерно, чтобы не зависеть от залежей
	var count: int = roundi(world.width * world.height / 1000.0 * per_1000_cells)
	for i: int in count:
		var size: Vector2i = Vector2i(rng.randi_range(size_min, size_max), rng.randi_range(size_min, size_max))
		var origin: Vector2i = Vector2i(rng.randi_range(0, world.width - size.x), rng.randi_range(0, world.height - size.y))
		var obstacle_id: String = GameData.obstacle_ids[rng.randi_range(0, GameData.obstacle_ids.size() - 1)]
		var cells: Array[Vector2i] = Building.footprint_cells(size, origin)
		# Края площадки у базы: препятствие не должно касаться её даже углом.
		var blocked: bool = false
		for cell: Vector2i in cells:
			if _is_clear(cell, clear_centers, clear_radius + 1.0):
				blocked = true
				break
		if blocked:
			continue
		for cell: Vector2i in cells:
			world.set_obstacle(cell, obstacle_id)


static func _is_clear(cell: Vector2i, centers: Array[Vector2i], radius: float) -> bool:
	for c: Vector2i in centers:
		if Vector2(cell).distance_to(Vector2(c)) <= radius:
			return true
	return false
