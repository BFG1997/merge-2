class_name RoomService
extends RefCounted
## Состояние комнаты мастерской: последовательный ремонт за звёзды.
## Сервис владеет только данными комнаты и не зависит от UI.
##
## Правила:
##  - ремонты выполняются строго последовательно (по order_number),
##    текущий ремонт нельзя пропустить;
##  - нужен выполненный заказ required_order_id и хотя бы одна звезда;
##  - повторный ремонт запрещён, звёзды не могут стать отрицательными;
##  - все проверки выполняются ДО списания звезды и изменения completed;
##  - повторный вызов не может повторно списать звезду;
##  - независимый current_stage НЕ хранится: текущий ремонт вычисляется
##    из completed — рассинхронизация невозможна;
##  - видимые слои НЕ сохраняются: детерминированно вычисляются из completed
##    (одинаковый результат после выполнения ремонта и после загрузки).
##
## Сериализация (блок room схемы 3):
##   { "completed_repairs": { "<repair_id>": { "completed_at": float,
##                                              "revision": int } },
##     "legacy": { ...неизвестные поля старого блока room... } }
## Звёзды и прогрессия цепочек внутри room не дублируются.

signal repair_completed(repair_id: String)
signal state_changed

var registry: DataRegistry
## repair_id -> {"completed_at": float, "revision": int}
var completed: Dictionary = {}
## Неизвестные поля старого блока room (миграция v2 -> v3): переносятся
## в сохранения без изменений, не смешиваясь с completed_repairs.
var legacy: Dictionary = {}


func _init(p_registry: DataRegistry = null) -> void:
        registry = p_registry


func reset() -> void:
        completed.clear()
        legacy.clear()
        state_changed.emit()


# ---------------------------------------------------------------- состояние

## Определения ремонтов в порядке выполнения.
func definitions() -> Array:
        if registry == null:
                return []
        return registry.repairs_in_order()


## Всего определено ремонтов (этап 3: 10).
func repair_count() -> int:
        return definitions().size()


func is_repair_completed(repair_id: String) -> bool:
        return completed.has(repair_id)


func completed_count() -> int:
        return completed.size()


## Первый невыполненный ремонт; "" — все выполнены. Вычисляется из completed.
func current_repair_id() -> String:
        for def in definitions():
                var rdef: RepairDefinition = def
                if not completed.has(rdef.id):
                        return rdef.id
        return ""


## Вся последовательность ремонтов завершена.
func is_finished() -> bool:
        return repair_count() > 0 and current_repair_id() == ""


# ---------------------------------------------------------------- выполнение

## Проверка возможности ремонта. Все проверки — до любых изменений.
## Возвращает {ok: bool, reason: String, repair_id: String}.
## Причины отказа различаются: unknown_repair, already_completed,
## wrong_order, required_order_incomplete, not_enough_stars,
## workshop_finished.
func can_repair(repair_id: String, completed_orders: Dictionary, stars: int) -> Dictionary:
        var result := {"ok": false, "reason": "", "repair_id": repair_id}
        var def: RepairDefinition = registry.get_repair(repair_id) if registry != null else null
        if def == null:
                result.reason = "unknown_repair"
                return result
        if is_finished():
                result.reason = "workshop_finished"
                return result
        if is_repair_completed(repair_id):
                result.reason = "already_completed"
                return result
        if repair_id != current_repair_id():
                result.reason = "wrong_order"
                return result
        if not completed_orders.has(def.required_order_id):
                result.reason = "required_order_incomplete"
                return result
        if stars < def.star_cost:
                result.reason = "not_enough_stars"
                return result
        result.ok = true
        result.reason = "ok"
        return result


## Выполнение ремонта: проверки -> списание звезды -> запись completed ->
## сигналы. Возвращает {ok, reason, repair_id, stars_spent}.
## Повторный вызов не списывает звезду повторно (already_completed).
## UI вызывает этот метод через GameState.try_repair() и никогда не меняет
## player.stars напрямую.
func perform_repair(repair_id: String, completed_orders: Dictionary, economy: EconomyService, revision: int) -> Dictionary:
        var result := {"ok": false, "reason": "", "repair_id": repair_id, "stars_spent": 0}
        if economy == null:
                result.reason = "no_economy"
                return result
        var can := can_repair(repair_id, completed_orders, economy.profile.stars)
        if not bool(can.ok):
                result.reason = String(can.reason)
                return result
        var def: RepairDefinition = registry.get_repair(repair_id)
        # списание ровно star_cost звёзд (внутри — повторная проверка)
        if not economy.try_spend_stars(def.star_cost):
                result.reason = "not_enough_stars"
                return result
        completed[repair_id] = {
                "completed_at": Time.get_unix_time_from_system(),
                "revision": revision,
        }
        result.ok = true
        result.reason = "ok"
        result.stars_spent = def.star_cost
        repair_completed.emit(repair_id)
        state_changed.emit()
        return result


# ---------------------------------------------------------------- слои

## Видимые слои комнаты: детерминированно вычисляются из completed.
## Повреждённый и отремонтированный вариант одного объекта не показываются
## одновременно, дубликатов нет, порядок отрисовки фиксированный.
func visible_layers() -> Array[String]:
        var shown := {}
        for layer in RoomLayers.INITIAL_VISIBLE:
                shown[layer] = true
        for def in definitions():
                var rdef: RepairDefinition = def
                if not completed.has(rdef.id):
                        continue
                for layer in rdef.hide_layers:
                        shown.erase(layer)
                for layer in rdef.show_layers:
                        shown[layer] = true
        var out: Array[String] = []
        for layer in RoomLayers.DRAW_ORDER:
                if shown.has(layer):
                        out.append(layer)
        return out


# ---------------------------------------------------------------- сериализация

func to_dict() -> Dictionary:
        var d := {"completed_repairs": completed.duplicate(true)}
        if not legacy.is_empty():
                d["legacy"] = legacy.duplicate(true)
        return d


## Восстановление из блока room. Записи о ремонтах с неизвестными id
## (повреждённые данные) игнорируются; неизвестные поля блока уходят
## в legacy и переносятся в следующие сохранения.
func apply_dict(data: Variant) -> void:
        completed.clear()
        legacy.clear()
        if data is Dictionary:
                var d: Dictionary = data
                if d.get("completed_repairs") is Dictionary:
                        var c: Dictionary = d["completed_repairs"]
                        for k in c:
                                if k is String and registry != null \
                                                and registry.get_repair(String(k)) != null \
                                                and c[k] is Dictionary:
                                        var e: Dictionary = c[k]
                                        completed[String(k)] = {
                                                "completed_at": float(e.get("completed_at", 0.0)),
                                                "revision": int(e.get("revision", 0)),
                                        }
                if d.get("legacy") is Dictionary:
                        var lg: Dictionary = d["legacy"]
                        for k in lg:
                                legacy[k] = lg[k]
                # прочие неизвестные ключи блока room (будущие версии) — в legacy
                for k in d:
                        if String(k) != "completed_repairs" and String(k) != "legacy":
                                legacy[k] = d[k]
        state_changed.emit()
