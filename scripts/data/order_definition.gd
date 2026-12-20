class_name OrderDefinition
extends Resource
## Определение заказа. Данные заказов живут в res://data/orders/.
##
## Универсальная модель требований: required_items — список
## [{"item_id": "sewing_02", "count": 1}, {"item_id": "wood_02", "count": 1}].
## Заказ готов, только когда выполнены ВСЕ требования.
##
## Совместимость: старые поля required_item_id/required_count (первый этап)
## читаются и складываются с required_items. Дубликаты item_id
## нормализуются (суммируются) в get_requirements().

@export var id: String = ""
## Идентификатор персонажа (для будущих портретов/реплик).
@export var character_id: String = ""
@export var character_name: String = ""
@export var quote: String = ""
## Список требований (универсальный формат этапа 2).
@export var required_items: Array[Dictionary] = []
## Устаревшие поля первого этапа — всё ещё читаются для совместимости.
@export var required_item_id: String = ""
@export var required_count: int = 1
## Награды.
@export var reward_coins: int = 0
@export var reward_xp: int = 0
@export var reward_stars: int = 0
## Сюжетный заказ (выполняется один раз, не повторяется).
@export var is_story: bool = false
## Порядковый номер и состояние динамического повторяющегося заказа.
@export var generation_number: int = 0
@export var status: String = "active"
## Путь к портрету персонажа (может отсутствовать — заглушка).
@export var character_avatar_path: String = ""

var _requirements: Array = []
var _requirements_ready := false


## Нормализованный список требований: дубликаты item_id объединены.
## Формат: [{"item_id": String, "count": int}].
func get_requirements() -> Array:
        if _requirements_ready:
                return _requirements
        var merged: Dictionary = {}
        for entry in required_items:
                if entry is Dictionary:
                        var iid := String((entry as Dictionary).get("item_id", ""))
                        var cnt := int((entry as Dictionary).get("count", 0))
                        if iid != "" and cnt > 0:
                                merged[iid] = int(merged.get(iid, 0)) + cnt
        if required_item_id != "" and required_count > 0:
                merged[required_item_id] = int(merged.get(required_item_id, 0)) + required_count
        _requirements = []
        for key in merged:
                _requirements.append({"item_id": String(key), "count": int(merged[key])})
        _requirements_ready = true
        return _requirements
