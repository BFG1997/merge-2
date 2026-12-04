class_name InventoryService
extends RefCounted
## Инвентарь (этап 6): временное хранение предметов вне merge-поля.
##
## Отдельный сервис-модель: управляет ровно тремя слотами и не обращается
## к файлам сохранения и другим сервисам. GameState остаётся единственным
## владельцем состояния — UI не мутирует слоты напрямую, а вызывает
## высокоуровневые методы GameState (move_board_item_to_inventory /
## move_inventory_item_to_board).
##
## Правила:
##  - вместимость фиксирована (INVENTORY_CAPACITY = 3): без расширения,
##    покупки ячеек, рекламы и IAP на этом этапе;
##  - в одной ячейке — не более одного предмета;
##  - каждый предмет сохраняет свой item_id и уникальный instance_id;
##  - перемещение не создаёт копию и не меняет уровень предмета
##    (экземпляр переносится как есть, тот же объект ItemInstance);
##  - предметы в инвентаре НЕ сливаются (MergeService работает только
##    с BoardModel и не адресует инвентарь);
##  - генераторы не могут попасть в инвентарь (проверяется на уровне
##    GameState по типу клетки поля);
##  - все индексы проверяются: некорректный индекс не падает и не меняет
##    состояние;
##  - put_item выполняет все проверки ДО мутации: при ошибке состояние
##    не меняется.
##
## Сериализация (блок inventory схемы 5):
##   { "items": [null | {instance_id, item_id, created_at}, ...] }
## items всегда длиной ровно 3 (порядок слотов стабилен). Неизвестные
## дополнительные поля блока (будущие версии) переносятся в "legacy"
## без изменений. Некорректные записи при загрузке пропускаются без
## падения: не-словари, пустые item_id/instance_id, дубликаты
## instance_id внутри инвентаря.

signal state_changed

## Вместимость инвентаря на этом этапе (задание этапа 6).
const INVENTORY_CAPACITY := 3

## Слоты: ItemInstance или null. Порядок стабилен при save/load.
var items: Array = [null, null, null]
## Неизвестные поля старого блока inventory: переносятся в сохранения
## без изменений (аналогично legacy у room и decor_collection).
var legacy: Dictionary = {}


func _init() -> void:
        reset()


func reset() -> void:
        items = [null, null, null]
        legacy.clear()
        state_changed.emit()


# ---------------------------------------------------------------- состояние

func capacity() -> int:
        return INVENTORY_CAPACITY


func used_count() -> int:
        var n := 0
        for it in items:
                if it != null:
                        n += 1
        return n


func is_full() -> bool:
        return used_count() >= INVENTORY_CAPACITY


## Корректный индекс слота (для внешних проверок; -1 — служебное значение
## «первый свободный» и корректным индексом не является).
func is_valid_slot(slot_index: int) -> bool:
        return slot_index >= 0 and slot_index < INVENTORY_CAPACITY


func is_empty_slot(slot_index: int) -> bool:
        if not is_valid_slot(slot_index):
                return false
        return items[slot_index] == null


## Первый свободный слот или -1.
func first_free_slot() -> int:
        for i in range(INVENTORY_CAPACITY):
                if items[i] == null:
                        return i
        return -1


## Предмет в слоте или null. Некорректный индекс — null, без падения.
func get_item(slot_index: int) -> ItemInstance:
        if not is_valid_slot(slot_index):
                return null
        return items[slot_index]


## Есть ли в инвентаре предмет с этим instance_id (защита от дублей
## между полем и инвентарём — вызывается GameState до переноса).
func has_instance(instance_id: String) -> bool:
        if instance_id == "":
                return false
        for it in items:
                if it != null and it.instance_id == instance_id:
                        return true
        return false


# ---------------------------------------------------------------- помещение

## Поместить предмет в слот. Все проверки — до любой мутации; при ошибке
## состояние не меняется. Возвращает {ok, reason, slot_index}:
##  - invalid_item      — предмета нет или он не валиден (null, пустые
##                        item_id/instance_id);
##  - invalid_slot      — slot_index некорректен (кроме служебного -1);
##  - occupied          — указанный слот занят (перезапись запрещена);
##  - inventory_full    — slot_index = -1 и свободных слотов нет;
##  - duplicate_instance — предмет с этим instance_id уже в инвентаре.
func put_item(item: ItemInstance, slot_index: int = -1) -> Dictionary:
        var result := {"ok": false, "reason": "", "slot_index": slot_index}
        # 1. предмет существует и валиден
        if item == null or not (item is ItemInstance) \
                        or item.item_id == "" or item.instance_id == "":
                result.reason = "invalid_item"
                result.slot_index = -1
                return result
        # 2. слот: -1 — первый свободный, иначе явная проверка индекса
        var target := slot_index
        if target == -1:
                target = first_free_slot()
                if target == -1:
                        result.reason = "inventory_full"
                        result.slot_index = -1
                        return result
        else:
                if not is_valid_slot(target):
                        result.reason = "invalid_slot"
                        return result
                if items[target] != null:
                        result.reason = "occupied"
                        return result
        # 3. один instance_id не попадает в инвентарь дважды
        if has_instance(item.instance_id):
                result.reason = "duplicate_instance"
                return result
        # 4. мутация
        items[target] = item
        result.ok = true
        result.reason = "stored"
        result.slot_index = target
        state_changed.emit()
        return result


## Извлечь предмет из занятого слота (тот же экземпляр, без копии).
## Некорректный индекс или пустой слот — null, без падения и без
## изменений состояния.
func take_item(slot_index: int) -> ItemInstance:
        if not is_valid_slot(slot_index):
                return null
        var it: ItemInstance = items[slot_index]
        if it == null:
                return null
        items[slot_index] = null
        state_changed.emit()
        return it


## Удалить предмет с этим instance_id (служба восстановления после
## загрузки: instance_id не может одновременно быть на поле и в инвентаре).
## Возвращает true, если предмет был найден и удалён.
func remove_instance(instance_id: String) -> bool:
        if instance_id == "":
                return false
        for i in range(INVENTORY_CAPACITY):
                var it: ItemInstance = items[i]
                if it != null and it.instance_id == instance_id:
                        items[i] = null
                        state_changed.emit()
                        return true
        return false


# ---------------------------------------------------------------- сериализация

## Блок inventory: items ровно из трёх записей (null или сериализация
## ItemInstance), порядок слотов стабилен; legacy — только если не пуст.
func to_dict() -> Dictionary:
        var arr: Array = []
        for i in range(INVENTORY_CAPACITY):
                var it: ItemInstance = items[i]
                arr.append(it.to_dict() if it != null else null)
        var d := {"items": arr}
        if not legacy.is_empty():
                d["legacy"] = legacy.duplicate(true)
        return d


## Восстановление из блока inventory. Некорректные записи обрабатываются
## безопасно: не-словари, пустые item_id/instance_id и дубликаты
## instance_id пропускаются (с предупреждением), остальной инвентарь
## загружается. Массив короче трёх дополняется пустыми слотами, длиннее —
## обрезается до вместимости. Неизвестные поля блока уходят в legacy.
## Возвращает false, только если данные — не словарь (блок целиком
## игнорируется, инвентарь остаётся пустым).
func apply_dict(data: Variant) -> bool:
        items = [null, null, null]
        legacy.clear()
        var valid := data is Dictionary
        if data is Dictionary:
                var d: Dictionary = data
                # legacy старого блока + неизвестные поля — без изменений
                if d.get("legacy") is Dictionary:
                        var old_lg: Dictionary = d["legacy"]
                        for k in old_lg:
                                legacy[k] = old_lg[k]
                for k in d:
                        if String(k) != "items" and String(k) != "legacy":
                                legacy[k] = d[k]
                if d.get("items") is Array:
                        var arr: Array = d["items"]
                        var count := mini(arr.size(), INVENTORY_CAPACITY)
                        for i in range(count):
                                var e: Variant = arr[i]
                                if e == null:
                                        continue
                                if not (e is Dictionary):
                                        push_warning("InventoryService: некорректная запись слота %d пропущена" % i)
                                        continue
                                var it := ItemInstance.from_dict(e)
                                if it.item_id == "" or it.instance_id == "":
                                        push_warning("InventoryService: запись слота %d без item_id/instance_id пропущена" % i)
                                        continue
                                if has_instance(it.instance_id):
                                        push_warning("InventoryService: дубликат instance_id в слоте %d пропущен" % i)
                                        continue
                                items[i] = it
                        if arr.size() > INVENTORY_CAPACITY:
                                push_warning("InventoryService: записей больше вместимости, лишние пропущены (%d)" % (arr.size() - INVENTORY_CAPACITY))
                elif d.has("items"):
                        push_warning("InventoryService: items имеет неожиданный тип, инвентарь пуст")
        state_changed.emit()
        return valid
