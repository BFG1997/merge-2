class_name DecorDefinition
extends Resource
## Определение декоративного варианта мастерской (этап 5). Данные, а не
## код: все описания живут в .tres-файлах каталога res://data/decor/.
##
## Идентификаторы стабильны: decor_id = "<slot_id>_<variant_id>"
## (например "curtains_sage"). Пять слотов × три варианта = 15 вариантов.
## Изображения — отдельные PNG-слои 1440x1440 с прозрачностью в
## res://assets/room/decor/<decor_id>.png; комната по-прежнему собирается
## из независимых слоёв, а не из картинок «всей комнаты».

## Пять слотов декора (порядок фиксирован: используется в UI и сериализации).
const SLOTS: Array[String] = ["curtains", "rug", "wall_art", "tabletop", "lamp"]
## Три варианта оформления каждого слота.
const VARIANTS: Array[String] = ["craft", "sage", "terracotta"]
## Вариант по умолчанию для каждого слота (после открытия декора).
const DEFAULT_VARIANT := "craft"

@export var decor_id: String = ""
@export var slot_id: String = ""
@export var variant_id: String = ""
## Русское название варианта («Крафт», «Шалфей», «Терракота»).
@export var display_name: String = ""
## Путь к PNG-слою (единый холст комнаты). Файл может отсутствовать —
## тогда RoomView рисует аккуратную заглушку.
@export var texture_path: String = ""


## Слот варианта по decor_id ("wall_art_terracotta" -> "wall_art").
## Пустая строка — id не соответствует схеме slot_variant.
static func slot_of(decor_id: String) -> String:
        for variant in VARIANTS:
                if decor_id.ends_with("_" + variant):
                        return decor_id.substr(0, decor_id.length() - variant.length() - 1)
        return ""


## Вариант по decor_id ("curtains_sage" -> "sage"); "" — неизвестная схема.
static func variant_of(decor_id: String) -> String:
        for variant in VARIANTS:
                if decor_id.ends_with("_" + variant):
                        return variant
        return ""


## Собрать decor_id из слота и варианта.
static func make_id(slot_id: String, variant_id: String) -> String:
        return "%s_%s" % [slot_id, variant_id]


## Идентификатор корректен: известный слот, известный вариант, decor_id
## согласован с парой slot/variant.
func is_valid() -> bool:
        return SLOTS.has(slot_id) and VARIANTS.has(variant_id) \
                        and decor_id == make_id(slot_id, variant_id)
