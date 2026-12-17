class_name FactionColors
## Цвета фракций. static — вызывается без создания объекта: FactionColors.get_color(0).
## Цвет берётся из настроек партии; фракции, которой там нет, — из палитры по номеру.
## Config здесь не читаем: класс может скомпилироваться раньше автозагрузок. Палитру передаёт main.

## static var — общая на весь класс переменная (как атрибут класса в Python).
static var _match: MatchSettings = null
static var _palette: Array[Color] = [Color.WHITE]


## palette — цвета из конфига (factions/colors), индекс = номер фракции.
static func setup(palette: Array, settings: MatchSettings) -> void:
	_palette.clear()
	for c: Variant in palette:
		_palette.append(Color.from_string(str(c), Color.WHITE))
	if _palette.is_empty():
		_palette.append(Color.WHITE)
	_match = settings


static func set_match(settings: MatchSettings) -> void:
	_match = settings


static func get_color(owner_id: int) -> Color:
	if _match != null:
		var f: MatchSettings.Faction = _match.get_faction(owner_id)
		if f != null:
			return f.color
	return palette_color(owner_id)


## Цвет из палитры по номеру — для фракций без настроек.
static func palette_color(index: int) -> Color:
	return _palette[absi(index) % _palette.size()]
