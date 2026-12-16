class_name MapGenerator
## Генерация карты: залежи пятнами по шуму. Шум (FastNoiseLite) — плавная «случайная»
## функция от координат: соседние клетки получают близкие значения, поэтому выходят пятна, а не крошка.


static func generate_deposits(world: WorldState, seed_value: int, clear_center: Vector2i, clear_radius: float) -> void:
	var index: int = 0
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
				if Vector2(cell).distance_to(Vector2(clear_center)) <= clear_radius:
					continue
				if noise.get_noise_2d(x, y) > dep.threshold:
					world.set_deposit(cell, dep_id, dep.amount)
		index += 1
