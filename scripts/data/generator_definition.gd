class_name GeneratorDefinition
extends Resource
## Определение генератора. Все параметры вынесены в данные
## (res://data/generators/*.tres).
##
## ВАЖНО: drop_table НЕ имеет значений по умолчанию — таблица выпадения
## обязана быть явно задана в .tres каждого генератора. Пустая таблица —
## безопасное состояние: генератор возвращает no_item_definition и не
## тратит заряд.

@export var id: String = ""
@export var display_name: String = ""
@export var sprite_path: String = ""
@export var sprite_ready_path: String = ""
@export var sprite_empty_path: String = ""
@export var max_charges: int = 30
@export var initial_charges: int = 30
@export var recharge_seconds: float = 60.0
## Закреплённая клетка поля (index, zero-based). -1 — не закреплён.
@export var board_index: int = -1
## Таблица выпадения: [{"item_id": "sewing_01", "weight": 55.0}].
## Записи с предметами закрытых цепочек отфильтровываются в рантайме,
## веса оставшихся нормализуются автоматически — вручную менять веса
## после открытия цепочки не нужно.
@export var drop_table: Array[Dictionary] = []
## Цвет заглушки генератора (когда PNG отсутствует). Должен отличаться
## у разных генераторов.
@export var placeholder_color: Color = Color("#7B5E4B")
