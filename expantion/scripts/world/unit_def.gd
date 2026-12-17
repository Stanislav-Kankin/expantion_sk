class_name UnitDef
extends RefCounted
## Тип юнита из data/units.json.

var id: String = ""
var display_name: String = ""
var letter: String = "?"
## Графика (этап 8): картинка, куда смотрит её нос (градусы: 0 — вправо, 90 — вниз),
## размер на карте в клетках, поворачивать ли по ходу. Пустой sprite — прежний значок с буквой.
var sprite: String = ""
var sprite_angle: float = 0.0
var sprite_size: float = 1.0
var sprite_rotates: bool = true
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
## Наименьший уровень здания, где нанимают (казарма ур. 2 — гранатомётчик и т. п.).
var requires_level: int = 1
## Множитель урона по зданиям и технике (гранатомётчик ×2).
var hard_target_mult: float = 1.0
## Любое попадание снимает ровно 1 HP: hp — число попаданий (подрывник).
var hits_only: bool = false
## Не стреляет, а подрывается у вражеского здания (подрывник).
var explodes: bool = false
## Радиус взрыва в клетках (0 — урон только по цели).
var splash_radius: float = 0.0
## Стреляет ли по юнитам (ракетный танк — только по зданиям).
var targets_units: bool = true
## Летает: движется напрямую, над зданиями и лесом; по нему стреляют только те, у кого hits_air.
var air: bool = false
## Может стрелять по авиации (стрелок, истребитель).
var hits_air: bool = false
## Может стрелять по наземным целям.
var hits_ground: bool = true
## Сколько бомб за раз (дирижабль — 3 кассеты вокруг цели). 0 — не бомбит.
var bombs: int = 0
## Выстрел летит снарядом с этой скоростью, клеток в секунду (0 — попадание сразу).
var projectile_speed: float = 0.0


static func from_dict(def_id: String, d: Dictionary) -> UnitDef:
	var def: UnitDef = UnitDef.new()
	def.id = def_id
	def.display_name = str(d.get("name", def_id))
	def.letter = str(d.get("letter", "?"))
	def.sprite = str(d.get("sprite", ""))
	def.sprite_angle = float(d.get("sprite_angle", 0.0))
	def.sprite_size = float(d.get("sprite_size", 1.0))
	def.sprite_rotates = bool(d.get("sprite_rotates", true))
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
	def.requires_level = int(d.get("requires_level", 1))
	def.hard_target_mult = float(d.get("hard_target_mult", 1.0))
	def.hits_only = bool(d.get("hits_only", false))
	def.explodes = bool(d.get("explodes", false))
	def.splash_radius = float(d.get("splash_radius", 0.0))
	def.targets_units = bool(d.get("targets_units", true))
	def.projectile_speed = float(d.get("projectile_speed", 0.0))
	def.air = bool(d.get("air", false))
	def.hits_air = bool(d.get("hits_air", false))
	def.hits_ground = bool(d.get("hits_ground", true))
	def.bombs = int(d.get("bombs", 0))
	return def
