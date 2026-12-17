class_name FactionMods
extends RefCounted
## Бонусы фракций от исследований (этап 8): owner_id -> {показатель: сумма прибавок}.
## Статический, как FactionColors: здания и юниты спрашивают бонус, не зная о мире.
## Заполняет WorldState (при изучении и загрузке), на новую партию — reset().
##
## Показатели (ключи effects в data/research.json):
##   infantry_damage_pct — урон пехоты, %;   infantry_armor — пехота гасит столько урона с попадания;
##   unit_range_add:<юнит> — дальность юнита, клеток;   extraction_speed_pct — скорость добычи, %;
##   defense_hp_pct — HP стреляющих зданий (маяки, башни), %;   power_radius_add — радиус энергии, клеток;
##   vehicle_hp_pct — HP техники, %;   growth_speed_pct — рост жителей, %;
##   house_limit_add — лимит жителей дома;   garbage_less_pct — мусора меньше, %.

static var _mods: Dictionary = {}


static func reset() -> void:
	_mods.clear()


static func set_mods(owner_id: int, mods: Dictionary) -> void:
	_mods[owner_id] = mods


static func get_value(owner_id: int, key: String) -> float:
	return float(_mods.get(owner_id, {}).get(key, 0.0))


## Множитель из процентов: 20 -> 1.2.
static func get_factor(owner_id: int, key: String) -> float:
	return 1.0 + get_value(owner_id, key) / 100.0
