class_name ResearchSystem
extends Node
## Идут исследования в зданиях развития (этап 8): здание построено, есть рабочий на месте
## и энергия — время копится; дошло — исследование изучено для всей фракции.
## Начинают и отменяют исследования только через GameCommands.

var _world: WorldState
var _economy: EconomySystem


func setup(world: WorldState, economy: EconomySystem) -> void:
	_world = world
	_economy = economy


func _process(delta: float) -> void:
	var dt: float = GameTime.scaled(delta)
	if dt <= 0.0 or _world == null:
		return
	for b: Building in _world.get_researching().duplicate():
		if not can_research_now(b):
			continue
		var r: ResearchDef = GameData.get_research(b.research_id)
		if r == null:
			_world.stop_research(b)
			continue
		b.research_elapsed += dt
		if b.research_elapsed >= r.time:
			_world.stop_research(b)
			_world.add_research(b.owner_id, r.id)
			if b.owner_id == WorldState.PLAYER_ID:
				EventBus.message_shown.emit("Изучено: %s" % r.display_name)
		else:
			_world.notify_building_changed(b)


## Здание готово исследовать: построено, рабочий на месте, есть энергия (если нужна).
func can_research_now(b: Building) -> bool:
	var staffed: bool = Worker.kind_for(b.def) != Worker.Kind.OPERATOR or _economy.has_operator_on_duty(b)
	return b.constructed and staffed and (not b.def.needs_power or b.powered)


func get_progress(b: Building) -> float:
	var r: ResearchDef = GameData.get_research(b.research_id)
	if r == null or r.time <= 0.0:
		return 0.0
	return clampf(b.research_elapsed / r.time, 0.0, 1.0)
