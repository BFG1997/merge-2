class_name ProgressionService
extends RefCounted
## Прогресс открытия цепочек предметов.
##
## Стартовое состояние: sewing и packing открыты (кладовая доступна сразу,
## чтобы окно заказов показывало несколько сюжетных линий), wood и baking
## закрыты.
##
## Правила открытия:
##   wood    — после выполнения story_06;
##   baking  — после выполнения story_12.
##
## FUTURE(комната/ремонт, следующий этап): условие открытия станет
## комбинированным «заказ + ремонт». Точка расширения — метод
## _unlock_condition_met(): добавить в правило ключ "repair" и проверять
## оба условия; остальной код менять не придётся.

signal chain_unlocked(chain: String)

const DEFAULT_CHAINS := {
        "sewing": true,
        "packing": true,
        "wood": false,
        "baking": false,
}

## Цепочка -> условие открытия. Сейчас только заказы.
const UNLOCK_RULES := {
        "wood": {"order": "story_06"},
        "baking": {"order": "story_12"},
}

var unlocked_chains: Dictionary = DEFAULT_CHAINS.duplicate()


func reset() -> void:
        unlocked_chains = DEFAULT_CHAINS.duplicate()


func is_chain_unlocked(chain: String) -> bool:
        return bool(unlocked_chains.get(chain, false))


## Учесть изменения в завершённых заказах: открывает цепочки,
## условия которых выполнены. Возвращает массив НОВО открытых цепочек.
## Вызывается после выполнения заказа и при загрузке (повторное открытие
## защищает от частично повреждённых данных сохранения).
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
## проверка по завершённым заказам (earned progress не закрывается
## даже при повреждённом блоке).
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

func _unlock_condition_met(chain: String, completed_orders: Dictionary) -> bool:
        var rule: Dictionary = UNLOCK_RULES[chain]
        var order_ok: bool = completed_orders.has(String(rule.get("order", "")))
        # FUTURE(ремонт): var repair_ok: bool = room.is_repair_done(rule.get("repair", 0))
        # return order_ok and repair_ok
        return order_ok
