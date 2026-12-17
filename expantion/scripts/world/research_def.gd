class_name ResearchDef
extends RefCounted
## Исследование (этап 8) как данные: где изучается, цена, время, требования, бонусы.
## Бонусы — пары «показатель: прибавка» (см. FactionMods), складываются по всем изученным.

var id: String = ""
var display_name: String = ""
## Короткое описание бонуса для меню.
var description: String = ""
## Какое здание изучает (id здания).
var building: String = ""
var cost: Dictionary[String, int] = {}
## Секунды изучения.
var time: float = 60.0
## Что нужно изучить раньше.
var requires: Array[String] = []
## Наименьший уровень главной базы (0 — не нужно).
var requires_base_level: int = 0
## Бонусы: ключ показателя -> прибавка. Ключ может быть с целью: "unit_range_add:rifleman".
var effects: Dictionary[String, float] = {}


static func from_dict(research_id: String, d: Dictionary) -> ResearchDef:
	var r: ResearchDef = ResearchDef.new()
	r.id = research_id
	r.display_name = str(d.get("name", research_id))
	r.description = str(d.get("description", ""))
	r.building = str(d.get("building", ""))
	var raw_cost: Dictionary = d.get("cost", {})
	for res_id: String in raw_cost:
		r.cost[res_id] = int(raw_cost[res_id])
	r.time = float(d.get("time", 60.0))
	for req: Variant in d.get("requires", []):
		r.requires.append(str(req))
	r.requires_base_level = int(d.get("requires_base_level", 0))
	var raw_effects: Dictionary = d.get("effects", {})
	for key: String in raw_effects:
		r.effects[key] = float(raw_effects[key])
	return r
