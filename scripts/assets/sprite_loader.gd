class_name SpriteLoader
extends RefCounted
## Загрузка PNG-спрайтов. Согласованные пути лежат в данных (.tres).
## Отсутствующий файл НЕ ошибка: возвращается null, и ItemView/клетка
## рисуют цветную заглушку. Игра никогда не падает из-за графики.

static var _cache: Dictionary = {}


static func load_sprite(path: String) -> Texture2D:
	if path == "":
		return null
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Texture2D:
			tex = res
	if tex != null:
		_cache[path] = tex
	return tex


static func clear_cache() -> void:
	_cache.clear()
