class_name RoomLayers
extends RefCounted
## Слои комнаты мастерской: фиксированный набор имён, единая геометрия
## и фиксированный порядок отрисовки.
##
## Все слои рисуются на одном холсте CANVAS_SIZE x CANVAS_SIZE с одинаковыми
## origin, масштабом и положением объектов (будущие PNG — 1440x1440;
## base может быть непрозрачным, остальные — с прозрачностью).
## Комната не использует независимые изображения «всей комнаты» для
## разных стадий ремонта.
##
## Пути PNG зафиксированы: res://assets/room/<layer>.png. Отсутствие файла —
## не ошибка: RoomView рисует аккуратную заглушку.

## Единый холст всех слоёв (пиксели будущих PNG).
const CANVAS_SIZE := 1440.0
## Формат пути PNG слоя.
const TEXTURE_PATH_FORMAT := "res://assets/room/%s.png"
## Формат пути PNG декоративного слоя (этап 5).
const DECOR_TEXTURE_PATH_FORMAT := "res://assets/room/decor/%s.png"
## Начальные видимые слои (мастерская до ремонта).
const INITIAL_VISIBLE: Array[String] = [
        "base", "boxes", "floor_damaged", "walls_damaged", "window_damaged",
]
## Фиксированный порядок отрисовки: нижний слой первым. Порядок не зависит
## от состояния ремонта и от порядка выполнения (вычисляется из completed).
const DRAW_ORDER: Array[String] = [
        "base",
        "floor_damaged", "floor_clean",
        "walls_damaged", "walls_repaired",
        "window_damaged", "window_repaired",
        "table", "shelf", "chair",
        "boxes",
        "lamp", "plant", "finishing",
]
## Декоративные слоты (этап 5) и их положение в порядке отрисовки:
## декоративный слой слота встаёт в compose_layers() сразу ПОСЛЕ указанного
## базового слоя (сам якорный слой может быть даже скрыт — позиция
## остаётся детерминированной). Требуемый смысл порядка:
##   rug       — над полом (floor_clean), под мебелью;
##   wall_art  — поверх стен (walls_repaired);
##   curtains  — поверх окна (window_repaired);
##   tabletop  — поверх стола (table);
##   lamp      — поверх базового слоя лампы (lamp) — это разные слои:
##               слой ремонта «lamp» не переименовывается.
const DECOR_SLOT_ANCHOR := {
        "rug": "floor_clean",
        "wall_art": "walls_repaired",
        "curtains": "window_repaired",
        "tabletop": "table",
        "lamp": "lamp",
}


static func texture_path(layer: String) -> String:
        if is_decor_layer(layer):
                return DECOR_TEXTURE_PATH_FORMAT % layer
        return TEXTURE_PATH_FORMAT % layer


static func is_known_layer(layer: String) -> bool:
        return DRAW_ORDER.has(layer)


## Слой — декоративный вариант ("<slot>_<variant>", например "rug_sage")?
static func is_decor_layer(layer: String) -> bool:
        return DecorDefinition.slot_of(layer) != "" \
                        and DecorDefinition.SLOTS.has(DecorDefinition.slot_of(layer))


## Полный упорядоченный список слоёв для отрисовки: базовые слои комнаты
## + выбранные декоративные (по одному на слот). Декор вставляется на
## фиксированные позиции из DECOR_SLOT_ANCHOR (сразу после якоря),
## порядок полностью детерминирован и не зависит от порядка перечисления.
## Неизвестные и повторные decor-слои игнорируются; в каждом слоте — ровно
## один слой (первый корректный).
static func compose_layers(base_layers: Array[String], decor_layers: Array[String]) -> Array[String]:
        var out: Array[String] = []
        var base_set := {}
        for layer in base_layers:
                base_set[layer] = true
        var by_slot := {}
        for d in decor_layers:
                var slot := DecorDefinition.slot_of(String(d))
                if slot != "" and DecorDefinition.SLOTS.has(slot) and not by_slot.has(slot):
                        by_slot[slot] = String(d)
        for layer in DRAW_ORDER:
                if base_set.has(layer):
                        out.append(layer)
                for slot in DecorDefinition.SLOTS:
                        if DECOR_SLOT_ANCHOR.get(slot, "") == layer and by_slot.has(slot):
                                out.append(String(by_slot[slot]))
        return out
