class_name UnitDef
extends RefCounted
## Тип юнита из data/units.json.

var id: String = ""
var display_name: String = ""
var letter: String = "?"
var hp: int = 1
var damage: int = 0
## Дальность стрельбы в клетках.
var attack_range: float = 1.0
## Секунд между выстрелами.
var cooldown: float = 1.0
## Клеток в игровую секунду.
var speed: float = 2.0
var train_time: float = 10.0
var cost: Dictionary[String, int] = {}
## Пехота — может захватывать базы.
var infantry: bool = false
## Входит в армию (лимит казарм). Мобильная база — нет.
var army: bool = true
## Машина: рисуется квадратом.
var vehicle: bool = false
## Разворачивается в базу (мобильная база).
var deploys: bool = false


static func from_dict(def_id: String, d: Dictionary) -> UnitDef:
	var def: UnitDef = UnitDef.new()
	def.id = def_id
	def.display_name = str(d.get("name", def_id))
	def.letter = str(d.get("letter", "?"))
	def.hp = int(d.get("hp", 1))
	def.damage = int(d.get("damage", 0))
	def.attack_range = float(d.get("range", 1.0))
	def.cooldown = float(d.get("cooldown", 1.0))
	def.speed = float(d.get("speed", 2.0))
	def.train_time = float(d.get("train_time", 10.0))
	var raw_cost: Dictionary = d.get("cost", {})
	for res_id: String in raw_cost:
		def.cost[res_id] = int(raw_cost[res_id])
	def.infantry = bool(d.get("infantry", false))
	def.army = bool(d.get("army", true))
	def.vehicle = bool(d.get("vehicle", false))
	def.deploys = bool(d.get("deploys", false))
	return def
