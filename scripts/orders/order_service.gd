class_name OrderService
extends RefCounted
## Заказы (этап 2). Универсальная модель: заказ требует НЕСКОЛЬКО разных
## предметов (required_items). Выполнение атомарно и одноразово:
## все проверки (включая доступность по сюжетному окну) выполняются ДО
## блокировки и удаления предметов; список изымаемых instance-клеток
## формируется заранее, частичной мутации поля не бывает.
##
## Окно активных заказов: непрерывный сюжетный указатель (первый НЕвыполненный
## заказ) + два следующих по порядку. Заказы внутри окна выполняются в любом
## порядке; выполненные и требующие закрытых цепочек из окна исключаются.
## Указатель не продвигается дальше первого невыполненного заказа.

signal order_completed(order_id: String, reward: Dictionary)
signal state_changed(order_id: String)

## Сюжетных заказов в этом этапе: 12 (story_01..story_12).
const STORY_MAX := 12
## Размер сюжетного окна (указатель + 2 следующих).
const WINDOW_SIZE := 3

var registry: DataRegistry
## Прогрессия открытий цепочек (для фильтрации окна).
var progression: ProgressionService
## order_id -> {"completed_at": float, "revision": int}
var completed: Dictionary = {}


func _init(p_registry: DataRegistry, p_progression: ProgressionService = null) -> void:
        registry = p_registry
        progression = p_progression


func reset() -> void:
        completed.clear()


func is_completed(order_id: String) -> bool:
        return completed.has(order_id)


func get_completed_at(order_id: String) -> float:
        var rec: Variant = completed.get(order_id)
        if rec is Dictionary:
                return float((rec as Dictionary).get("completed_at", 0.0))
        return 0.0


func completed_count() -> int:
        return completed.size()


# ---------------------------------------------------------------- сюжетное окно

func story_order_id(n: int) -> String:
        return "story_%02d" % n


## Непрерывный сюжетный указатель: номер первого НЕвыполненного заказа.
## STORY_MAX + 1 — все выполнены. Внеочерёдное выполнение заказов
## указатель не продвигает.
func next_story_number() -> int:
        for n in range(1, STORY_MAX + 1):
                if not completed.has(story_order_id(n)):
                        return n
        return STORY_MAX + 1


func story_finished() -> bool:
        return next_story_number() > STORY_MAX


## Все ли цепочки, требуемые заказом, открыты.
func order_chains_unlocked(order: OrderDefinition) -> bool:
        for r in order.get_requirements():
                var def := registry.get_item(String(r.get("item_id", "")))
                if def == null:
                        return false
                if progression != null and not progression.is_chain_unlocked(def.chain):
                        return false
        return true


## Окно активных заказов (до трёх): указатель + два следующих,
## без выполненных и без заказов с закрытыми цепочками.
func active_window() -> Array:
        var out: Array = []
        var pointer := next_story_number()
        var n := pointer
        while n <= mini(pointer + WINDOW_SIZE - 1, STORY_MAX):
                var oid := story_order_id(n)
                var def := registry.get_order(oid)
                if def == null:
                        break
                if not completed.has(oid) and order_chains_unlocked(def):
                        out.append(oid)
                n += 1
        return out


## Доступен ли заказ прямо сейчас (в окне и не выполнен).
func is_available(order_id: String) -> bool:
        return active_window().has(order_id)


# ---------------------------------------------------------------- требования

## Состояние каждого требования заказа: [{item_id, have, need, ready}].
## Общая готовность — все требования выполнены и заказ не завершён.
func requirement_status(order_id: String, board: BoardModel) -> Dictionary:
        var order := registry.get_order(order_id)
        if order == null:
                return {"exists": false, "items": [], "ready": false}
        var items: Array = []
        var all_ready := true
        for r in order.get_requirements():
                var iid := String(r.get("item_id", ""))
                var need := int(r.get("count", 0))
                var have := board.count_items_of(iid)
                var ready := have >= need
                all_ready = all_ready and ready
                items.append({"item_id": iid, "have": have, "need": need, "ready": ready})
        var ready_total := (not is_completed(order_id)) and all_ready
        return {"exists": true, "items": items, "ready": ready_total}


func can_fulfill(order_id: String, board: BoardModel) -> bool:
        if not is_available(order_id):
                return false
        return bool(requirement_status(order_id, board).get("ready", false))


# ---------------------------------------------------------------- выполнение

## Выполнение заказа. Порядок шагов:
## 1) заказ существует; 2) ещё не выполнен; 3) доступен по сюжетному окну;
## 4) все требования проверены ДО удаления предметов; 5) блокировка
## повторного выполнения; 6) удаление точного количества каждого предмета
## по заранее сформированному списку клеток; 7) однократное начисление
## награды; 8) обновление сюжетного прогресса и открытий цепочек.
## Возвращает {ok, reason, order_id, reward, removed}.
func fulfill(order_id: String, board: BoardModel, economy: EconomyService, revision: int) -> Dictionary:
        var result := {"ok": false, "reason": "", "order_id": order_id, "reward": {}, "removed": []}
        var order := registry.get_order(order_id)
        if order == null:
                result.reason = "unknown_order"
                return result
        if is_completed(order_id):
                result.reason = "already_completed"
                return result
        if not is_available(order_id):
                result.reason = "not_available"
                return result
        # 4. формируем план изъятия: ровно count клеток каждого предмета
        var plan: Array = []
        for r in order.get_requirements():
                var iid := String(r.get("item_id", ""))
                var need := int(r.get("count", 0))
                var found := 0
                var idx := board.find_first_item_index(iid)
                while idx != -1 and found < need:
                        plan.append(idx)
                        found += 1
                        idx = board.find_first_item_index_after(iid, idx + 1)
                if found < need:
                        # не хватает хотя бы одного предмета — НЕ удаляем ничего
                        result.reason = "missing_items"
                        return result
        # 5. блокируем повторное выполнение ДО мутаций
        completed[order_id] = {
                "completed_at": Time.get_unix_time_from_system(),
                "revision": revision,
        }
        # 6. удаление по плану (один индекс — один предмет, без пересчёта)
        var removed: Array = []
        for cell_index in plan:
                var it := board.remove_item(cell_index)
                if it == null:
                        # внутреннее расхождение (не должно случаться):
                        # возвращаем уже изъятые предметы на их места
                        for j in range(removed.size()):
                                board.place_item(removed[j], int(plan[j]))
                        completed.erase(order_id)
                        result.reason = "internal_count_mismatch"
                        return result
                removed.append(it)
        # 7. награда — ровно один раз
        var reward: Dictionary = economy.grant(order.reward_coins, order.reward_xp, order.reward_stars)
        result.ok = true
        result.reason = "fulfilled"
        result.reward = reward
        result.removed = removed
        # 8. сюжетный прогресс и открытия цепочек
        if progression != null:
                progression.on_orders_changed(completed)
        order_completed.emit(order_id, reward)
        state_changed.emit(order_id)
        return result


# ---------------------------------------------------------------- сериализация

func to_dict() -> Dictionary:
        return {
                "completed": completed.duplicate(true),
                "next_story_order": next_story_number(),
        }


## Указатель НЕ читается из файла — всегда выводится заново из completed
## (защита от рассинхронизации и повреждённых данных).
func apply_dict(d: Variant) -> void:
        completed.clear()
        if d is Dictionary and (d as Dictionary).get("completed") is Dictionary:
                var c: Dictionary = (d as Dictionary)["completed"]
                for k in c:
                        if k is String:
                                completed[k] = c[k]
        if progression != null:
                progression.on_orders_changed(completed)
