class_name RoomView
extends Control
## Слоистое отображение комнаты мастерской.
##
## Все слои имеют одну геометрию — холст RoomLayers.CANVAS_SIZE с едиными
## origin, масштабом и положением объектов, порядок отрисовки фиксирован
## (RoomLayers.compose_layers: базовые слои + декоративные вставлены на
## детерминированные позиции). Будущие PNG 1440x1440 кладутся в
## res://assets/room/<layer>.png, декоративные — в
## res://assets/room/decor/<decor_id>.png; base может быть непрозрачным,
## остальные PNG — с прозрачностью. Комната никогда не собирается из
## независимых изображений «всей комнаты» для разных стадий ремонта
## или сочетаний декора.
##
## Отсутствующий PNG — НЕ ошибка и не помеха игре: слой рисуется аккуратной
## заглушкой (мягкий прямоугольник с рамкой и подписью). Размер и положение
## комнаты не зависят от состояния ремонта и выбранного декора: смена слоёв
## только перерисовывает содержимое (геометрия — fitted_canvas_rect(),
## только размер элемента). Отсутствие всей графики не мешает кнопкам и логике.
##
## Подписи заглушек читаемы: у каждой свой якорь на холсте (подписи стен —
## у нижнего края стен, под окном; «Готово!» — баннером внизу), подпись не
## рисуется, если не помещается в свой прямоугольник, и не рисуется, если
## накладывается на уже нарисованную подпись другого слоя.

## Заглушки слоёв: цвет, рамка, прямоугольники на холсте 1440x1440 и ключ
## подписи. Геометрия заглушек соответствует будущим PNG (пол — нижняя часть
## холста, стены — верхняя, мебель — поверх пола). label_anchor — центр
## подписи в координатах холста (по умолчанию центр первого прямоугольника);
## якоря подобраны так, чтобы подписи разных слоёв не ложились друг на друга.
const PLACEHOLDERS := {
        "base": {
                "color": Color("#EFE0C3"), "border": Color("#CBB690"),
                "rects": [Rect2(96, 96, 1248, 1248)], "label": "",
        },
        "floor_damaged": {
                "color": Color("#9C8266"), "border": Color("#7A6450"),
                "rects": [Rect2(110, 780, 1220, 550)], "label": "room.layer.floor_damaged",
        },
        "floor_clean": {
                "color": Color("#E8CFA8"), "border": Color("#C9AC82"),
                "rects": [Rect2(110, 780, 1220, 550)], "label": "room.layer.floor_clean",
        },
        "walls_damaged": {
                "color": Color("#B4A898"), "border": Color("#8F8474"),
                "rects": [Rect2(96, 96, 1248, 684)], "label": "room.layer.walls_damaged",
                # ниже окна: центр стен перекрывался бы подписью окна
                "label_anchor": Vector2(720, 710),
        },
        "walls_repaired": {
                "color": Color("#EAD9BE"), "border": Color("#C8B294"),
                "rects": [Rect2(96, 96, 1248, 684)], "label": "room.layer.walls_repaired",
                "label_anchor": Vector2(720, 710),
        },
        "window_damaged": {
                "color": Color("#5E6B75"), "border": Color("#46525C"),
                "rects": [Rect2(420, 250, 300, 300)], "label": "room.layer.window_damaged",
        },
        "window_repaired": {
                "color": Color("#BFE0EE"), "border": Color("#8FB8CC"),
                "rects": [Rect2(420, 250, 300, 300)], "label": "room.layer.window_repaired",
        },
        "table": {
                "color": Color("#B98A5C"), "border": Color("#8F6840"),
                "rects": [Rect2(520, 900, 400, 190)], "label": "room.layer.table",
                # верхняя часть стола: центр стола соседствует с подписью пола
                "label_anchor": Vector2(720, 945),
        },
        "shelf": {
                "color": Color("#A9784E"), "border": Color("#7E5936"),
                "rects": [Rect2(1010, 300, 280, 44), Rect2(1010, 450, 280, 44)],
                "label": "room.layer.shelf",
        },
        "chair": {
                "color": Color("#C2986E"), "border": Color("#96703F"),
                "rects": [Rect2(990, 930, 210, 250)], "label": "room.layer.chair",
                "label_anchor": Vector2(1095, 965),
        },
        "boxes": {
                "color": Color("#C4A265"), "border": Color("#9C7E48"),
                "rects": [
                        Rect2(190, 950, 320, 260),
                        Rect2(540, 1030, 260, 180),
                        Rect2(1140, 990, 170, 220),
                ],
                "label": "room.layer.boxes",
        },
        "lamp": {
                "color": Color("#F2D489"), "border": Color("#C9A144"),
                # первый прямоугольник — абажур (на нём подпись), затем шнур
                "rects": [Rect2(628, 280, 180, 96), Rect2(690, 96, 56, 190)],
                "label": "room.layer.lamp",
        },
        "plant": {
                "color": Color("#8FBF6A"), "border": Color("#67954A"),
                "rects": [Rect2(230, 1080, 170, 230)], "label": "room.layer.plant",
        },
        "finishing": {
                "color": Color(1.0, 0.86, 0.45, 0.45), "border": Color("#D9A916"),
                "rects": [Rect2(96, 96, 1248, 1248)], "label": "room.layer.finishing",
                # баннер в нижней части холста: центр перекрывался бы мебелью
                "label_anchor": Vector2(720, 1290),
        },
}

## Заглушки декоративных слоёв (этап 5): геометрия по слоту (совместима
## с будущими PNG: шторы — по бокам окна, ковёр — на полу под столом,
## картина — на стене слева, декор стола — на столешнице, абажур — поверх
## базовой лампы), цвет — по варианту (craft/sage/terracotta).
## label_anchor — центр подписи в координатах холста; якоря разнесены так,
## чтобы подписи разных слоёв не ложились друг на друга (перекрытие
## блокирует и общий алгоритм _draw_label).
const DECOR_PLACEHOLDER_GEOMETRY := {
        "curtains": {
                "rects": [Rect2(355, 205, 85, 420), Rect2(700, 205, 85, 420)],
                "label_anchor": Vector2(720, 640),
        },
        "rug": {
                "rects": [Rect2(320, 1010, 800, 260)],
                "label_anchor": Vector2(720, 1230),
        },
        "wall_art": {
                "rects": [Rect2(150, 320, 180, 260)],
                "label_anchor": Vector2(240, 450),
        },
        "tabletop": {
                "rects": [Rect2(560, 920, 130, 90), Rect2(750, 925, 120, 80)],
                "label_anchor": Vector2(720, 1130),
        },
        "lamp": {
                "rects": [Rect2(615, 265, 206, 126)],
                "label_anchor": Vector2(718, 350),
        },
}
## Цвета заглушек по варианту оформления (отличимы друг от друга).
const DECOR_VARIANT_COLORS := {
        "craft": {"color": Color("#D2AF74"), "border": Color("#A8873F")},
        "sage": {"color": Color("#9CAF88"), "border": Color("#7A9169")},
        "terracotta": {"color": Color("#C97B5A"), "border": Color("#A05A3F")},
}

## Видимые базовые слои в порядке отрисовки.
var layers: Array[String] = []
## Видимые декоративные слои (decor_id выбранных вариантов, этап 5).
var decor_layers: Array[String] = []
## Слои, для которых PNG не найден (отладка и автотесты).
var missing_textures: Dictionary = {}
## Прямоугольники подписей последней отрисовки (экранные координаты) —
## автотесты проверяют, что подписи не накладываются друг на друга.
var last_label_rects: Array[Rect2] = []

var _box_cache: Dictionary = {}


## Установить видимые слои и перерисовать комнату. Размер и положение
## комнаты при этом не меняются. Второй аргумент — выбранные декоративные
## варианты (этап 5); прежние вызовы с одним аргументом работают как
## раньше (декоративных слоёв нет).
func setup(p_layers: Array[String], p_decor_layers: Array[String] = []) -> void:
        layers = p_layers.duplicate()
        decor_layers = p_decor_layers.duplicate()
        missing_textures.clear()
        queue_redraw()


static func layer_texture_path(layer: String) -> String:
        return RoomLayers.texture_path(layer)


## Квадрат холста комнаты (единый CANVAS_SIZE), вписанный в текущий размер
## элемента и центрированный. Единственный источник геометрии для отрисовки
## и автотестов: зависит ТОЛЬКО от размера элемента, но не от набора слоёв
## и не от количества ремонтов.
func fitted_canvas_rect() -> Rect2:
        var side := minf(size.x, size.y)
        var canvas := Vector2.ONE * side
        return Rect2((size - canvas) * 0.5, canvas)


func _draw() -> void:
        last_label_rects.clear()
        if size.x <= 1.0 or size.y <= 1.0:
                return
        var fit := fitted_canvas_rect()
        var scale := fit.size.x / RoomLayers.CANVAS_SIZE
        var labels: Array = []
        # единый детерминированный порядок: базовые слои + декор на
        # фиксированных позициях (RoomLayers.compose_layers). Содержимое
        # каждого слоя (PNG ИЛИ заглушка) рисуется СРАЗУ на своём месте:
        # заглушка позднего слоя больше не может закрыть PNG раннего
        # (например, пол-заглушка не закрывает ковёр, стол — декор стола).
        var composed: Array[String] = RoomLayers.compose_layers(layers, decor_layers)
        for layer in composed:
                var tex := SpriteLoader.load_sprite(RoomLayers.texture_path(layer))
                if tex != null:
                        # PNG слоя занимает весь холст (единая геометрия)
                        draw_texture_rect(tex, fit, false)
                        continue
                missing_textures[layer] = true
                var ph: Dictionary = _placeholder_for(layer)
                if ph.is_empty():
                        continue
                var rects: Array = ph["rects"]
                for r in rects:
                        (_style_box(ph["color"], ph["border"]) as StyleBoxFlat).draw(
                                        get_canvas_item(),
                                        Rect2(fit.position + r.position * scale, r.size * scale))
                var label_key := String(ph.get("label", ""))
                if label_key != "":
                        var primary: Rect2 = rects[0]
                        var anchor: Vector2 = ph.get("label_anchor", primary.get_center())
                        labels.append([
                                Loc.t(label_key),
                                Rect2(fit.position + primary.position * scale, primary.size * scale),
                                fit.position + anchor * scale,
                        ])
        # подписи — после всех слоёв (обводка читается поверх заливок),
        # с проверкой «влезает в свой прямоугольник» и «не накладывается»
        for li in labels:
                _draw_label(String(li[0]), li[1], li[2])


## Заглушка слоя: базовые слои — из PLACEHOLDERS, декоративные (этап 5) —
## геометрия по слоту + цвет по варианту + название варианта.
func _placeholder_for(layer: String) -> Dictionary:
        if not RoomLayers.is_decor_layer(layer):
                return PLACEHOLDERS.get(layer, {})
        var slot := DecorDefinition.slot_of(layer)
        var variant := DecorDefinition.variant_of(layer)
        var geo: Dictionary = DECOR_PLACEHOLDER_GEOMETRY.get(slot, {})
        var colors: Dictionary = DECOR_VARIANT_COLORS.get(variant, {})
        if geo.is_empty() or colors.is_empty():
                return {}
        return {
                "color": colors["color"],
                "border": colors["border"],
                "rects": geo["rects"],
                "label": "decor.variant." + variant,
                "label_anchor": geo.get("label_anchor", (geo["rects"][0] as Rect2).get_center()),
        }


## Подпись заглушки: светлый текст с тёмной обводкой — читаем и на светлых,
## и на тёмных заливках (окно). На маленьких прямоугольниках однострочная
## подпись выходит мелкой — тогда она разбивается на две строки покрупнее.
## Подпись не рисуется, если не помещается в свой прямоугольник (даже
## двумя строками) или перекрывает уже нарисованную подпись другого слоя.
func _draw_label(text: String, dst: Rect2, center: Vector2) -> void:
        var font := AppTheme.default_font()
        var layout := _label_layout(text, dst, font)
        if layout.is_empty():
                return
        var fs: int = layout[layout.size() - 1]
        var ascent: float = font.get_ascent(fs)
        var lh: float = ascent + font.get_descent(fs)
        var block_h: float = lh * float(layout.size() - 1)
        var block_w := 0.0
        for i in range(layout.size() - 1):
                block_w = maxf(block_w, font.get_string_size(String(layout[i]),
                                HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
        # учитываем обводку при проверке наложений
        var rect := Rect2(Vector2(center.x - block_w * 0.5 - 2.0, center.y - block_h * 0.5 - 2.0),
                        Vector2(block_w + 4.0, block_h + 4.0))
        for other in last_label_rects:
                if other.intersects(rect):
                        return
        var top: float = center.y - block_h * 0.5
        for i in range(layout.size() - 1):
                var line := String(layout[i])
                var lw: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
                var pos := Vector2(center.x - lw * 0.5, top + lh * float(i) + ascent)
                draw_string_outline(font, pos, line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
                                4, Color(0.16, 0.10, 0.07, 0.85))
                draw_string(font, pos, line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
                                Color(1.0, 0.97, 0.94, 0.97))
        last_label_rects.append(rect)


## Разметка подписи: [строка, размер] для одной строки, [строка1, строка2,
## размер] для двух строк (когда прямоугольник маленький и одну строку
## пришлось бы делать мелкой), [] — не помещается никак.
func _label_layout(text: String, dst: Rect2, font: Font) -> Array:
        var fs := maxi(int(64.0 * (dst.size.x / 1220.0)), 16)
        var max_w: float = dst.size.x * 0.96
        var max_h: float = dst.size.y * 1.2
        var ts: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
        var single_fits: bool = ts.x <= max_w and ts.y <= max_h
        # две строки имеют смысл только для маленьких прямоугольников
        # (мелкий шрифт) и многословных подписей
        if not (fs < 24 and text.find(" ") != -1):
                return [text, fs] if single_fits else []
        var words := text.split(" ")
        var best: Array = []
        # от крупного к мелкому: первая подходящая разбивка — самая читаемая
        for try_fs in range(24, fs, -1):
                var lh: float = font.get_ascent(try_fs) + font.get_descent(try_fs)
                if lh * 2.0 > max_h:
                        continue
                var split_at := 1
                var min_w := 1e9
                for k in range(1, words.size()):
                        var l1 := " ".join(words.slice(0, k))
                        var l2 := " ".join(words.slice(k))
                        var w := maxf(
                                font.get_string_size(l1, HORIZONTAL_ALIGNMENT_LEFT, -1, try_fs).x,
                                font.get_string_size(l2, HORIZONTAL_ALIGNMENT_LEFT, -1, try_fs).x)
                        if w < min_w:
                                min_w = w
                                split_at = k
                if min_w <= max_w:
                        best = [" ".join(words.slice(0, split_at)), " ".join(words.slice(split_at)), try_fs]
                        break
        if not best.is_empty():
                return best
        return [text, fs] if single_fits else []


func _style_box(fill: Color, border: Color) -> StyleBoxFlat:
        var key := "%s_%s" % [fill.to_html(false), border.to_html(false)]
        if _box_cache.has(key):
                return _box_cache[key]
        var sb := StyleBoxFlat.new()
        sb.bg_color = fill
        sb.border_color = border
        sb.border_width_left = 3
        sb.border_width_top = 3
        sb.border_width_right = 3
        sb.border_width_bottom = 3
        sb.corner_radius_top_left = 18
        sb.corner_radius_top_right = 18
        sb.corner_radius_bottom_left = 18
        sb.corner_radius_bottom_right = 18
        sb.set_content_margin_all(0)
        _box_cache[key] = sb
        return sb
