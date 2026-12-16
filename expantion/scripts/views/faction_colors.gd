class_name FactionColors
## Цвета фракций из конфига. static — вызывается без создания объекта: FactionColors.get_color(0).

static func get_color(owner_id: int) -> Color:
	var colors: Array = Config.get_value("factions/colors", ["#ffffff"])
	return Color.from_string(str(colors[owner_id % colors.size()]), Color.WHITE)
