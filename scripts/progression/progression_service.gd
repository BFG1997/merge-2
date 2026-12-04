class_name ProgressionService
extends RefCounted
## Прогресс открытия цепочек предметов.
##
## Стартовое состояние: sewing и packing открыты (кладовая доступна сразу,
## чтобы окно заказов показывало несколько сюжетных линий), wood и baking
## закрыты.
##
## Правила открытия (этап 3, комбинированные условия «заказ + ремонт»):
##   wood    — выполнен story_06 И завершены ремонты remove_boxes + clean_floor;
##   baking  — выполнен story_12 И завершены remove_boxes + clean_floor +
##             repair_walls + repair_window.
## Поскольку ремонт последовательный, фактически достаточно последнего
## ремонта из списка, но проверяются все перечисленные.
##
## Пересчёт (on_orders_changed) идемпотентен: вызывается после заказа,
## после ремонта и после загрузки заказов и комнаты; открывает цепочки,
## но НИКОГДА не закрывает уже открытую, не выдаёт повторных наград и
## не дублирует уведомления (сигнал chain_unlocked — только при переходе
## закрыто -> открыто).

signal chain_unlocked(chain: String)

const DEFAULT_CHAINS := {
        "sewing": true,
        "packing": true,
        "wood": false,
        "baking": false,
}

## Цепочка -> комбинированное условие открытия: сюжетный заказ + ремонты.
const UNLOCK_RULES := {
        "wood": {
                "order": "story_06",
                "repairs": ["remove_boxes", "clean_floor"],
        },
        "baking": {
                "order": "story_12",
                "repairs": ["remove_boxes", "clean_floor", "repair_walls", "repair_window"],
        },
}

var unlocked_chains: Dictionary = DEFAULT_CHAINS.duplicate()

## Состояние комнаты для ремонтных условий. Устанавливается GameState
## (прогрессия и комната загружаются до финального пересчёта).
## null — комната недоступна: условия с ремонтами не выполнены.
var room: RoomService = null


func reset() -> void:
        unlocked_chains = DEFAULT_CHAINS.duplicate()


func is_chain_unlocked(chain: String) -> bool:
        return bool(unlocked_chains.get(chain, false))


## Пересчёт открытий: открывает цепочки, условия которых выполнены
## (заказ + ремонты). Возвращает массив НОВО открытых цепочек.
## Вызывается после выполнения заказа, после ремонта и при загрузке
## (повторное открытие защищает от частично повреждённых данных).
func on_orders_changed(completed_orders: Dictionary) -> Array:
        var newly_unlocked: Array = []
        for chain: String in UNLOCK_RULES:
                if is_chain_unlocked(chain):
                        continue
                if _unlock_condition_met(chain, completed_orders):
                        unlocked_chains[chain] = true
                        newly_unlocked.append(chain)
                        chain_unlocked.emit(chain)
        return newly_unlocked


## Восстановление из блока сохранения "progression" + повторная
## проверка по завершённым заказам и состоянию комнаты (earned progress
## не закрывается даже при повреждённом блоке).
func apply_dict(d: Variant, completed_orders: Dictionary) -> void:
        reset()
        if d is Dictionary and (d as Dictionary).get("unlocked_chains") is Dictionary:
                var saved: Dictionary = (d as Dictionary)["unlocked_chains"]
                for chain: String in unlocked_chains:
                        if saved.has(chain):
                                unlocked_chains[chain] = bool(saved[chain])
        on_orders_changed(completed_orders)


func to_dict() -> Dictionary:
        return {"unlocked_chains": unlocked_chains.duplicate()}


# ---------------------------------------------------------------- внутреннее

## Комбинированное условие открытия: завершённые заказы И состояние
## RoomService (выполненные ремонты).
func _unlock_condition_met(chain: String, completed_orders: Dictionary) -> bool:
        var rule: Dictionary = UNLOCK_RULES[chain]
        var order_ok: bool = completed_orders.has(String(rule.get("order", "")))
        var repairs: Array = rule.get("repairs", [])
        var repairs_ok := true
        for rid in repairs:
                if room == null or not room.is_repair_completed(String(rid)):
                        repairs_ok = false
                        break
        return order_ok and repairs_ok
