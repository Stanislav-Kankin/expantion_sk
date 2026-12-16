class_name DepositDef
extends RefCounted
## Тип залежи на карте (лес, камень) из data/deposits.json.

var id: String = ""
var display_name: String = ""
## Какой ресурс из неё добывают.
var resource: String = ""
## Запас в одной клетке.
var amount: int = 1
var color: Color = Color.WHITE
var noise_frequency: float = 0.05
var threshold: float = 0.3


static func from_dict(def_id: String, d: Dictionary) -> DepositDef:
	var def: DepositDef = DepositDef.new()
	def.id = def_id
	def.display_name = str(d.get("name", def_id))
	def.resource = str(d.get("resource", ""))
	def.amount = int(d.get("amount", 1))
	def.color = Color.from_string(str(d.get("color", "#ffffff")), Color.WHITE)
	def.noise_frequency = float(d.get("noise_frequency", 0.05))
	def.threshold = float(d.get("threshold", 0.3))
	return def
