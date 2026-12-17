class_name CombatSystem
extends Node
## Бой: юниты, маяки и башни стреляют по врагам в радиусе; разрушение зданий; захват баз.
##
## Цели ищутся не каждый кадр, а раз в tick игровых секунд (0,25 с). Чтобы не перебирать всех
## юнитов для каждого стрелка, юниты раскладываются по «корзинам» — квадратам 8×8 клеток,
## и ищутся только в соседних корзинах.
##
## Правила (GDD): базу можно сбить только до 1 HP; при 1 HP и нашем пехотинце рядом
## база и здания в её зоне переходят к нам. Мирных рабочих солдаты не трогают.

## Выстрел — для отрисовки (координаты в клетках, как Unit.pos).
signal shot_fired(from: Vector2, to: Vector2)
## Взрыв по области (подрывник, позже — ракеты и бомбы): центр в клетках и радиус.
signal exploded(at: Vector2, radius: float)

const BUCKET_SIZE: int = 8

var _world: WorldState
var _units: UnitSystem
## Нужна для гибели жителей от взрывов. Может не быть (старые тесты) — тогда жители не гибнут.
var _economy: EconomySystem
var _tick: float = 0.25
var _capture_radius: float = 2.0
var _elapsed: float = 0.0
## Корзина (клетка / 8) -> юниты в ней. Пересобирается каждый тик.
var _buckets: Dictionary[Vector2i, Array] = {}
## Готовые здания, которые стреляют.
var _shooters: Array[Building] = []
## Снаряды в полёте (ракеты). Двигаются каждый кадр — их мало, а полёт должен быть плавным.
var _projectiles: Array[Projectile] = []


func setup(world: WorldState, units: UnitSystem, economy: EconomySystem = null) -> void:
	_world = world
	_units = units
	_economy = economy
	_tick = Config.get_float("combat/tick", _tick)
	_capture_radius = Config.get_float("combat/capture_radius", _capture_radius)
	_world.building_completed.connect(func(b: Building) -> void:
		if b.def.attack_damage > 0:
			_shooters.append(b))
	_world.building_removed.connect(func(b: Building) -> void: _shooters.erase(b))


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0:
		return
	if not _projectiles.is_empty():
		_move_projectiles(dt)
	_elapsed += dt
	if _elapsed < _tick:
		return
	var elapsed: float = _elapsed
	_elapsed = 0.0
	_rebuild_buckets()
	for u: Unit in _units.get_units().duplicate():
		if not u.dead:
			_unit_act(u, elapsed)
	for b: Building in _shooters.duplicate():
		if _world.has_building(b):
			_building_act(b, elapsed)
	_check_captures()


func _rebuild_buckets() -> void:
	_buckets.clear()
	for u: Unit in _units.get_units():
		var key: Vector2i = Vector2i(floori(u.pos.x / BUCKET_SIZE), floori(u.pos.y / BUCKET_SIZE))
		if not _buckets.has(key):
			_buckets[key] = []
		_buckets[key].append(u)


## Ближайший вражеский для owner_id юнит в радиусе от точки (живой).
## hit_air / hit_ground — по каким целям стрелок вообще может стрелять (авиация — этап 8.4).
func _nearest_enemy_unit(owner_id: int, from: Vector2, radius: float, hit_air: bool = true,
		hit_ground: bool = true) -> Unit:
	if not hit_air and not hit_ground:
		return null
	var best: Unit = null
	var best_d: float = radius * radius
	var r: int = ceili(radius / BUCKET_SIZE)
	var center: Vector2i = Vector2i(floori(from.x / BUCKET_SIZE), floori(from.y / BUCKET_SIZE))
	for by: int in range(center.y - r, center.y + r + 1):
		for bx: int in range(center.x - r, center.x + r + 1):
			for u: Unit in _buckets.get(Vector2i(bx, by), []):
				if u.dead or not _world.is_enemy(owner_id, u.owner_id):
					continue
				if (u.def.air and not hit_air) or (not u.def.air and not hit_ground):
					continue
				var d: float = u.pos.distance_squared_to(from)
				if d <= best_d:
					best_d = d
					best = u
	return best


## Вражеское здание в радиусе (расстояние — до его ближайшей клетки).
## Сначала стреляющие (маяк, башня), потом остальные, база — последней; среди равных — ближайшее.
func _nearest_enemy_building(owner_id: int, from: Vector2, radius: float) -> Building:
	var best: Building = null
	var best_d: float = INF
	var best_rank: int = 3
	var r2: float = radius * radius
	var r: int = ceili(radius)
	var c: Vector2i = Vector2i(roundi(from.x), roundi(from.y))
	for y: int in range(c.y - r, c.y + r + 1):
		for x: int in range(c.x - r, c.x + r + 1):
			var b: Building = _world.get_building_at(Vector2i(x, y))
			if b == null or b == best or not _world.is_enemy(owner_id, b.owner_id):
				continue
			var d: float = from.distance_squared_to(Vector2(x, y))
			if d > r2:
				continue
			var rank: int = 0 if b.def.attack_damage > 0 else (2 if b.def.capturable else 1)
			if rank < best_rank or (rank == best_rank and d < best_d):
				best_rank = rank
				best_d = d
				best = b
	return best


## Расстояние от точки до здания (до ближайшей его клетки).
func _distance_to_building(from: Vector2, b: Building) -> float:
	return from.distance_to(Vector2(b.get_nearest_cell(Vector2i(roundi(from.x), roundi(from.y)))))


# --- Юниты ---

## Урон юнита за выстрел с учётом исследований фракции.
func get_unit_damage(u: Unit) -> int:
	if u.def.infantry:
		return roundi(u.def.damage * FactionMods.get_factor(u.owner_id, "infantry_damage_pct"))
	return u.def.damage


func _unit_act(u: Unit, elapsed: float) -> void:
	if u.def.damage <= 0:
		return  # не боевой юнит (мобильная база)
	if u.def.explodes:
		_demolisher_act(u)
		return
	var hit_air: bool = u.def.hits_air and u.def.targets_units
	var hit_ground: bool = u.def.hits_ground and u.def.targets_units
	# Приказ по цели, в которую стрелять нечем (танк по самолёту, ракетный танк по юниту), — снимается.
	if u.target_unit != null and ((u.target_unit.def.air and not hit_air) or (not u.target_unit.def.air and not hit_ground)):
		u.target_unit = null
	if not u.def.hits_ground:
		u.target_building = null
	u.cooldown_left = maxf(0.0, u.cooldown_left - elapsed)
	var reach: float = u.def.attack_range + FactionMods.get_value(u.owner_id, "unit_range_add:" + u.def.id)
	var damage: int = get_unit_damage(u)
	# Приказ «атаковать»: цель погибла, разрушена или перестала быть врагом — приказ снят.
	if u.target_unit != null and (u.target_unit.dead or not _world.is_enemy(u.owner_id, u.target_unit.owner_id)):
		u.target_unit = null
	if u.target_building != null and (not _world.has_building(u.target_building) \
			or not _world.is_enemy(u.owner_id, u.target_building.owner_id)):
		u.target_building = null

	if u.target_unit != null:
		if u.pos.distance_to(u.target_unit.pos) <= reach:
			_units.stop(u)
			_fire_at_unit(u.pos, u.owner_id, damage, u.target_unit, u)
		elif not u.moving or u.goal_cell.distance_to(u.target_unit.get_cell()) > 1.5:
			_units.chase(u, u.target_unit.get_cell(), false)  # цель ушла — догоняем
		return
	if u.target_building != null:
		var tb: Building = u.target_building
		var dist: float = _distance_to_building(u.pos, tb)
		# Вражеские солдаты рядом опаснее здания — сначала отвечаем им.
		var threat: Unit = _nearest_enemy_unit(u.owner_id, u.pos, reach, hit_air, hit_ground)
		if threat != null:
			_fire_at_unit(u.pos, u.owner_id, damage, threat, u)
			return
		# База уже на 1 HP — пехотинец подходит вплотную, чтобы захватить.
		if tb.def.capturable and tb.hp <= 1 and u.def.infantry:
			if dist > _capture_radius and not u.moving:
				_units.chase_building(u, tb)
			return
		if dist <= reach:
			_units.stop(u)
			_fire_at_building(u.pos, damage, tb, u)
		elif not u.moving:
			_units.chase_building(u, tb)
		return

	# Без приказа: стреляем по ближайшему врагу в радиусе — сначала по юнитам, потом по зданиям.
	# Идёт по приказу «идти» — не стреляет, пока не дошёл.
	if u.cooldown_left > 0.0 or (u.moving and u.marching):
		return
	var enemy: Unit = _nearest_enemy_unit(u.owner_id, u.pos, reach, hit_air, hit_ground)
	if enemy != null:
		_fire_at_unit(u.pos, u.owner_id, damage, enemy, u)
		return
	if not u.def.hits_ground:
		return
	var b: Building = _nearest_enemy_building(u.owner_id, u.pos, reach)
	if b != null:
		_fire_at_building(u.pos, damage, b, u)


## Подрывник не стреляет: идёт к вражескому зданию и подрывается рядом с ним.
## По юнитам не работает — приказ «атаковать юнита» снимается.
func _demolisher_act(u: Unit) -> void:
	u.target_unit = null
	var tb: Building = u.target_building
	if tb != null and (not _world.has_building(tb) or not _world.is_enemy(u.owner_id, tb.owner_id)):
		tb = null
		u.target_building = null
	if tb != null:
		if _distance_to_building(u.pos, tb) <= u.def.attack_range:
			_explode_unit(u)
		elif not u.moving:
			_units.chase_building(u, tb)
		return
	# Без приказа — подрывается у любого вражеского здания вплотную, если не идёт по приказу «идти».
	if u.moving and u.marching:
		return
	if _nearest_enemy_building(u.owner_id, u.pos, u.def.attack_range) != null:
		_explode_unit(u)


func _explode_unit(u: Unit) -> void:
	var at: Vector2 = u.pos
	_units.remove_unit(u)  # подрывник гибнет сам, в потери не считается
	explode(at, u.def.splash_radius, u.def.damage, u.owner_id)


## Взрыв: урон damage всем вражеским для attacker_id юнитам и зданиям в радиусе; рабочие гибнут.
## Своих и союзников не задевает. Здание задето, если в радиус попала хоть одна его клетка.
func explode(at: Vector2, radius: float, damage: int, attacker_id: int) -> void:
	exploded.emit(at, radius)
	_rebuild_buckets()  # подрывник уже удалён, в списке юнитов его нет
	var r2: float = radius * radius
	# Юниты — через корзины, как при поиске целей.
	var hit: Array[Unit] = []
	var rb: int = ceili(radius / BUCKET_SIZE)
	var key: Vector2i = Vector2i(floori(at.x / BUCKET_SIZE), floori(at.y / BUCKET_SIZE))
	for by: int in range(key.y - rb, key.y + rb + 1):
		for bx: int in range(key.x - rb, key.x + rb + 1):
			for v: Unit in _buckets.get(Vector2i(bx, by), []):
				# Взрыв на земле авиацию не задевает.
				if not v.dead and not v.def.air and _world.is_enemy(attacker_id, v.owner_id) \
						and v.pos.distance_squared_to(at) <= r2:
					hit.append(v)
	for v: Unit in hit:
		if not v.dead:
			_hit_unit(v, damage, attacker_id)
	# Здания — по клеткам круга, каждое один раз.
	var buildings: Array[Building] = []
	var r: int = ceili(radius)
	var c: Vector2i = Vector2i(roundi(at.x), roundi(at.y))
	for y: int in range(c.y - r, c.y + r + 1):
		for x: int in range(c.x - r, c.x + r + 1):
			if Vector2(x, y).distance_squared_to(at) > r2:
				continue
			var b: Building = _world.get_building_at(Vector2i(x, y))
			if b != null and not buildings.has(b) and _world.is_enemy(attacker_id, b.owner_id):
				buildings.append(b)
	# Жители (рабочие на улице) — до урона по зданиям: разрушенный дом и так уносит своих.
	if _economy != null:
		for w: Worker in _economy.get_workers().duplicate():
			if _world.is_enemy(attacker_id, w.owner_id) and w.pos.distance_squared_to(at) <= r2:
				_economy.kill_worker(w)
	for b: Building in buildings:
		_damage_building(b, damage, attacker_id)


# --- Маяки и башни ---

## Здание стреляет только по юнитам. Башне нужна энергия, маяку — нет (needs_power в данных).
func _building_act(b: Building, elapsed: float) -> void:
	b.cooldown_left = maxf(0.0, b.cooldown_left - elapsed)
	if b.cooldown_left > 0.0 or not b.constructed or (b.def.needs_power and not b.powered):
		return
	var from: Vector2 = b.get_center()
	var enemy: Unit = _nearest_enemy_unit(b.owner_id, from, b.def.attack_range, b.def.attack_air, b.def.attack_ground)
	if enemy == null:
		# ПВО без авиации в радиусе сбивает летящие ракеты: один выстрел — одна ракета.
		if b.def.attack_projectiles:
			var p: Projectile = _nearest_enemy_projectile(b.owner_id, from, b.def.attack_range)
			if p != null:
				b.cooldown_left = b.def.attack_cooldown
				shot_fired.emit(from, p.pos)
				p.done = true
		return
	b.cooldown_left = b.def.attack_cooldown
	shot_fired.emit(from, enemy.pos)
	_hit_unit(enemy, b.def.get_attack_damage(b.level), b.owner_id)


# --- Выстрелы ---

func _fire_at_unit(from: Vector2, _owner_id: int, damage: int, target: Unit, shooter: Unit) -> void:
	if shooter.cooldown_left > 0.0:
		return
	shooter.cooldown_left = shooter.def.cooldown
	_hold(shooter)
	if shooter.def.bombs > 0:
		_drop_bombs(shooter, target.pos, damage)
		return
	shot_fired.emit(from, target.pos)
	if target.def.vehicle:
		damage = roundi(damage * shooter.def.hard_target_mult)  # гранатомётчик сильнее против техники
	_hit_unit(target, damage, shooter.owner_id)


func _fire_at_building(from: Vector2, damage: int, target: Building, shooter: Unit) -> void:
	if shooter.cooldown_left > 0.0:
		return
	shooter.cooldown_left = shooter.def.cooldown
	_hold(shooter)
	var point: Vector2 = Vector2(target.get_nearest_cell(Vector2i(roundi(from.x), roundi(from.y))))
	if shooter.def.bombs > 0:
		_drop_bombs(shooter, point, damage)
		return
	# Ракета летит снарядом, урон — по прилёте и по области.
	if shooter.def.projectile_speed > 0.0:
		launch(shooter.owner_id, from, point, shooter.def.projectile_speed, damage, shooter.def.splash_radius)
		return
	shot_fired.emit(from, point)
	if shooter.def.splash_radius > 0.0:
		explode(point, shooter.def.splash_radius, damage, shooter.owner_id)
		return
	_damage_building(target, roundi(damage * shooter.def.hard_target_mult), shooter.owner_id)


# --- Снаряды ---

## Бомбы падают сразу под самолётом: первая — в цель, остальные (кассеты дирижабля) — вокруг неё.
func _drop_bombs(shooter: Unit, point: Vector2, damage: int) -> void:
	var radius: float = maxf(shooter.def.splash_radius, 0.5)
	for i: int in shooter.def.bombs:
		var offset: Vector2 = Vector2.ZERO
		if i > 0:
			offset = Vector2.RIGHT.rotated(TAU * float(i - 1) / float(shooter.def.bombs - 1)) * radius
		explode(point + offset, radius, damage, shooter.owner_id)


## Ближайшая вражеская летящая ракета в радиусе.
func _nearest_enemy_projectile(owner_id: int, from: Vector2, radius: float) -> Projectile:
	var best: Projectile = null
	var best_d: float = radius * radius
	for p: Projectile in _projectiles:
		if p.done or not _world.is_enemy(owner_id, p.owner_id):
			continue
		var d: float = p.pos.distance_squared_to(from)
		if d <= best_d:
			best_d = d
			best = p
	return best

func get_projectiles() -> Array[Projectile]:
	return _projectiles


## Выпустить снаряд из from в точку to.
func launch(owner_id: int, from: Vector2, to: Vector2, speed: float, damage: int, radius: float) -> Projectile:
	var p: Projectile = Projectile.new()
	p.owner_id = owner_id
	p.pos = from
	p.target = to
	p.speed = speed
	p.damage = damage
	p.radius = radius
	_projectiles.append(p)
	return p


## Снаряды летят по прямой; долетел — взрыв (или удар по точке, если области нет).
func _move_projectiles(dt: float) -> void:
	for p: Projectile in _projectiles.duplicate():
		if p.done:
			continue
		var step: float = p.speed * dt
		if p.pos.distance_to(p.target) > step:
			p.pos = p.pos.move_toward(p.target, step)
			continue
		p.pos = p.target
		p.done = true
		explode(p.target, maxf(p.radius, 0.5), p.damage, p.owner_id)
	_projectiles = _projectiles.filter(func(p: Projectile) -> bool: return not p.done)


## Урон зданию со счётчиками итогов и сообщением игроку о потере.
func _damage_building(target: Building, damage: int, attacker_id: int) -> void:
	var name_text: String = target.def.display_name
	var owner_id: int = target.owner_id
	if _world.damage_building(target, damage):
		_world.add_match_stat(owner_id, WorldState.STAT_BUILDINGS_LOST)
		_world.add_match_stat(attacker_id, WorldState.STAT_BUILDINGS_DESTROYED)
		if owner_id == WorldState.PLAYER_ID:
			EventBus.message_shown.emit("Разрушено: %s" % name_text)


## Выстрелил — стоит до следующего выстрела (перезарядка + тик поиска целей).
## Враг ушёл из радиуса — пауза кончается, и юнит идёт дальше по своему пути.
func _hold(shooter: Unit) -> void:
	shooter.hold_left = shooter.def.cooldown + _tick


## attacker_id — чей выстрел (для итогов партии).
func _hit_unit(target: Unit, damage: int, attacker_id: int) -> void:
	# У подрывника вместо HP — число попаданий: любое попадание снимает ровно 1.
	if target.def.hits_only:
		damage = 1
	# Броня пехоты из исследований снижает каждый выстрел, но не меньше чем до 1.
	elif target.def.infantry:
		damage = maxi(1, damage - roundi(FactionMods.get_value(target.owner_id, "infantry_armor")))
	target.hp -= damage
	if target.hp <= 0:
		_world.add_match_stat(target.owner_id, WorldState.STAT_UNITS_LOST)
		_world.add_match_stat(attacker_id, WorldState.STAT_UNITS_KILLED)
		_units.remove_unit(target)


# --- Захват баз ---

## База с 1 HP и вражеский пехотинец рядом — база и здания в её зоне переходят к нему.
## Пока рядом стоит пехотинец владельца, захват не идёт (иначе база переходила бы туда-сюда).
func _check_captures() -> void:
	for b: Building in _world.get_buildings():
		if not b.def.capturable or b.hp > 1 or not b.constructed:
			continue
		var capturer: int = WorldState.NO_OWNER
		var defended: bool = false
		for u: Unit in _units.get_units():
			if not u.def.infantry or _distance_to_building(u.pos, b) > _capture_radius:
				continue
			if u.owner_id == b.owner_id:
				defended = true
				break
			if capturer == WorldState.NO_OWNER and _world.is_enemy(b.owner_id, u.owner_id):
				capturer = u.owner_id
		if capturer != WorldState.NO_OWNER and not defended:
			_capture(b, capturer)
			return  # список зданий изменился — остальное проверим в следующий тик


func _capture(base: Building, new_owner: int) -> void:
	var old_owner: int = base.owner_id
	var center: Vector2 = base.get_center()
	var radius: float = base.def.territory_radius
	var taken: Array[Building] = [base]
	for b: Building in _world.get_buildings():
		if b != base and b.owner_id == old_owner and not b.def.capturable \
				and b.get_center().distance_to(center) <= radius:
			taken.append(b)
	_world.transfer_buildings(taken, new_owner)
	_world.add_match_stat(new_owner, WorldState.STAT_BASES_CAPTURED)
	_world.add_match_stat(old_owner, WorldState.STAT_BASES_LOST)
	# Здания при базе ушли вместе с ней — тоже потери.
	_world.add_match_stat(old_owner, WorldState.STAT_BUILDINGS_LOST, taken.size() - 1)
	if new_owner == WorldState.PLAYER_ID:
		EventBus.message_shown.emit("База захвачена! Зданий перешло: %d" % taken.size())
	elif old_owner == WorldState.PLAYER_ID:
		EventBus.message_shown.emit("Враг захватил нашу базу!")
