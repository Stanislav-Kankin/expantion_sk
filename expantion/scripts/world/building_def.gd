class_name BuildingDef
extends RefCounted
## Описание типа здания из data/buildings.json (не конкретное здание на карте).
## RefCounted — лёгкий объект без узла в дереве сцены, удаляется сам, когда ссылок нет.

var id: String = ""
var display_name: String = ""
var letter: String = ""
var size: Vector2i = Vector2i.ONE
var territory_radius: float = 0.0
var cost: Dictionary[String, int] = {}
var buildable: bool = false
var color: Color = Color.WHITE


static func from_dict(def_id: String, d: Dictionary) -> BuildingDef:
	var def: BuildingDef = BuildingDef.new()
	def.id = def_id
	def.display_name = str(d.get("name", def_id))
	def.letter = str(d.get("letter", "?"))
	var s: Array = d.get("size", [1, 1])
	def.size = Vector2i(int(s[0]), int(s[1]))
	def.territory_radius = float(d.get("territory_radius", 0))
	var raw_cost: Dictionary = d.get("cost", {})
	for res_id: String in raw_cost:
		def.cost[res_id] = int(raw_cost[res_id])
	def.buildable = bool(d.get("buildable", false))
	def.color = Color.from_string(str(d.get("color", "#ffffff")), Color.WHITE)
	return def
