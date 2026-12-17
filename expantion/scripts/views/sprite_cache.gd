class_name SpriteCache
extends RefCounted
## Картинки зданий и юнитов (этап 8, графика). Загружаются один раз:
## прозрачные поля обрезаются (картинка точно ложится в клетки), строятся мипмапы
## (картинки крупнее клетки, при уменьшении без мипмапов рябят).
## Нет файла — null, и вид рисует прежний плейсхолдер.

static var _cache: Dictionary[String, Texture2D] = {}
## Квадратные версии для кнопок: картинка по центру прозрачного квадрата.
static var _square_cache: Dictionary[String, Texture2D] = {}


static func get_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _cache.has(path):
		return _cache[path]
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		var image: Image = (load(path) as Texture2D).get_image()
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		var used: Rect2i = image.get_used_rect()
		if used.size.x > 0 and used.size.y > 0:
			image = image.get_region(used)
		image.generate_mipmaps()
		texture = ImageTexture.create_from_image(image)
	_cache[path] = texture
	return texture


## Картинка, дополненная прозрачными полями до квадрата: на кнопках все значки
## одной ширины, и текст рядом с ними начинается ровно.
static func get_square_texture(path: String) -> Texture2D:
	if _square_cache.has(path):
		return _square_cache[path]
	var square: Texture2D = null
	var texture: Texture2D = get_texture(path)
	if texture != null:
		var image: Image = texture.get_image()
		image.clear_mipmaps()
		var side: int = maxi(image.get_width(), image.get_height())
		var padded: Image = Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
		padded.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()),
			Vector2i((side - image.get_width()) / 2, (side - image.get_height()) / 2))
		padded.generate_mipmaps()
		square = ImageTexture.create_from_image(padded)
	_square_cache[path] = square
	return square


## Нарисовать картинку в прямоугольник с сохранением пропорций, по центру.
## Если картинка «лежит», а место «стоит» (или наоборот) — поворачиваем на 90°:
## длинный склад 2×4 рисуется вдоль, а не сжатым в полоску.
static func draw_fitted(canvas: CanvasItem, texture: Texture2D, rect: Rect2, modulate: Color = Color.WHITE) -> void:
	var tex_size: Vector2 = texture.get_size()
	var rotate: bool = (tex_size.x > tex_size.y * 1.2 and rect.size.y > rect.size.x * 1.2) \
		or (tex_size.y > tex_size.x * 1.2 and rect.size.x > rect.size.y * 1.2)
	var box: Vector2 = Vector2(rect.size.y, rect.size.x) if rotate else rect.size
	var k: float = minf(box.x / tex_size.x, box.y / tex_size.y)
	var draw_size: Vector2 = tex_size * k
	canvas.draw_set_transform(rect.get_center(), PI / 2.0 if rotate else 0.0)
	canvas.draw_texture_rect(texture, Rect2(-draw_size / 2.0, draw_size), false, modulate)
	canvas.draw_set_transform(Vector2.ZERO)
