class_name OrderService
extends RefCounted
## Сюжетные и повторяющиеся заказы. Выполнение атомарно и одноразово:
## сначала проверяются доступность и все предметы, затем формируется план
## изъятия; при нехватке любого предмета поле и валюты не изменяются.
## Динамические заказы хранятся в этом сервисе и не добавляются в реестр
## из 30 сюжетных ресурсов.

signal order_completed(order_id: String, reward: Dictionary)
signal state_changed(order_id: String)

const STORY_MAX := 30
const WINDOW_SIZE := 3
const REPEAT_ID_PREFIX := "repeat_"
const REPEAT_CHAINS := ["sewing", "wood", "packing", "baking"]
const REPEAT_CUSTOMERS := [
        {
                "character_id": "marta",
                "character_name": "Марта",
                "quote": "Для мастерской снова понадобилась аккуратная работа",
        },
        {
                "character_id": "tikhon",
                "character_name": "Тихон",
                "quote": "Подготовь материалы для очередного заказа мастерской",
        },
]
const REPEAT_COINS_BY_LEVEL := [0, 10, 25, 70, 160, 300, 500]
const REPEAT_XP_BY_LEVEL := [0, 3, 6, 17, 38, 70, 125]

var registry: DataRegistry
var progression: ProgressionService
## Только сюжетные выполненные заказы: order_id -> запись завершения.
var completed: Dictionary = {}
## Активные повторяющиеся заказы — полные сериализуемые записи.
var repeat_orders: Array = []
## Защита от повторной выдачи: repeat_id -> запись завершения.
var repeat_completed: Dictionary = {}
var repeat_seed := 0
var repeat_next_number := 1
var repeat_last_signature := ""
var _repeat_completed_total := 0
var _repeat_pool: Array = []


func _init(p_registry: DataRegistry, p_progression: ProgressionService = null) -> void:
        registry = p_registry
        progression = p_progression


func reset(profile_key: String = "") -> void:
        completed.clear()
        _clear_repeat_state()
        if profile_key != "":
                repeat_seed = _seed_from_profile(profile_key)


func _clear_repeat_state() -> void:
        repeat_orders.clear()
        repeat_completed.clear()
        repeat_seed = 0
        repeat_next_number = 1
        repeat_last_signature = ""
        _repeat_completed_total = 0


func is_completed(order_id: String) -> bool:
        return completed.has(order_id) or repeat_completed.has(order_id)


func get_completed_at(order_id: String) -> float:
        var rec: Variant = completed.get(order_id, repeat_completed.get(order_id))
        if rec is Dictionary:
                return float((rec as Dictionary).get("completed_at", 0.0))
        return 0.0


## Сохраняю прежний контракт: это число сюжетных выполнений.
func completed_count() -> int:
        return completed.size()


func repeat_completed_count() -> int:
        return _repeat_completed_total


## Единая точка доступа для UI и выполнения: сюжетный ресурс либо
## сохранённый динамический заказ.
func get_order(order_id: String) -> OrderDefinition:
        var story := registry.get_order(order_id)
        if story != null:
                return story
        for value in repeat_orders:
                var record: Dictionary = value
                if String(record.get("id", "")) == order_id:
                        return _order_from_record(record)
        return null


func get_repeat_record(order_id: String) -> Dictionary:
        for value in repeat_orders:
                var record: Dictionary = value
                if String(record.get("id", "")) == order_id:
                        return record.duplicate(true)
        return {}


# ---------------------------------------------------------------- сюжетное окно

func story_order_id(n: int) -> String:
        return "story_%02d" % n


func next_story_number() -> int:
        for n in range(1, STORY_MAX + 1):
                if not completed.has(story_order_id(n)):
                        return n
        return STORY_MAX + 1


func story_finished() -> bool:
        return next_story_number() > STORY_MAX


func order_chains_unlocked(order: OrderDefinition) -> bool:
        for r in order.get_requirements():
                var def := registry.get_item(String(r.get("item_id", "")))
                if def == null:
                        return false
                if progression != null and not progression.is_chain_unlocked(def.chain):
                        return false
        return true


func active_window() -> Array:
        var out: Array = []
        if story_finished():
                ensure_repeat_window()
                for value in repeat_orders:
                        var record: Dictionary = value
                        var oid := String(record.get("id", ""))
                        if String(record.get("status", "")) == "active" \
                                        and not repeat_completed.has(oid):
                                out.append(oid)
                                if out.size() == WINDOW_SIZE:
                                        break
                return out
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


func is_available(order_id: String) -> bool:
        return active_window().has(order_id)


# ---------------------------------------------------------------- требования

func requirement_status(order_id: String, board: BoardModel) -> Dictionary:
        var order := get_order(order_id)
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

func fulfill(order_id: String, board: BoardModel, economy: EconomyService, revision: int) -> Dictionary:
        var result := {"ok": false, "reason": "", "order_id": order_id, "reward": {}, "removed": []}
        var order := get_order(order_id)
        if is_completed(order_id):
                result.reason = "already_completed"
                return result
        if order == null:
                result.reason = "unknown_order"
                return result
        if not is_available(order_id):
                result.reason = "not_available"
                return result
        var repeating := not order.is_story and order_id.begins_with(REPEAT_ID_PREFIX)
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
                        result.reason = "missing_items"
                        return result
        var completion := {
                "completed_at": Time.get_unix_time_from_system(),
                "revision": revision,
                "generation": order.generation_number,
        }
        if repeating:
                completion["status"] = "completed"
                repeat_completed[order_id] = completion
        else:
                completed[order_id] = completion
        var removed: Array = []
        for cell_index in plan:
                var it := board.remove_item(cell_index)
                if it == null:
                        for j in range(removed.size()):
                                board.place_item(removed[j], int(plan[j]))
                        if repeating:
                                repeat_completed.erase(order_id)
                        else:
                                completed.erase(order_id)
                        result.reason = "internal_count_mismatch"
                        return result
                removed.append(it)
        if repeating:
                _remove_repeat_record(order_id)
                _repeat_completed_total += 1
        var reward: Dictionary = economy.grant(order.reward_coins, order.reward_xp, order.reward_stars)
        result.ok = true
        result.reason = "fulfilled"
        result.reward = reward
        result.removed = removed
        if progression != null and not repeating:
                progression.on_orders_changed(completed)
        ensure_repeat_window()
        order_completed.emit(order_id, reward)
        state_changed.emit(order_id)
        return result


func _remove_repeat_record(order_id: String) -> void:
        for i in range(repeat_orders.size()):
                var record: Dictionary = repeat_orders[i]
                if String(record.get("id", "")) == order_id:
                        repeat_orders.remove_at(i)
                        return


# ---------------------------------------------------------------- генерация

func ensure_repeat_window() -> void:
        if not story_finished():
                return
        _build_repeat_pool()
        while repeat_orders.size() < WINDOW_SIZE and not _repeat_pool.is_empty():
                var record := _generate_repeat_order(repeat_next_number)
                repeat_next_number += 1
                repeat_orders.append(record)
                repeat_last_signature = String(record.get("signature", ""))


func _seed_from_profile(profile_key: String) -> int:
        var digest := profile_key.sha256_text().substr(0, 15)
        var value := digest.hex_to_int()
        return maxi(value, 1)


func _generate_repeat_order(number: int) -> Dictionary:
        var active_signatures := {}
        for value in repeat_orders:
                var active: Dictionary = value
                active_signatures[String(active.get("signature", ""))] = true
        var fallback: Dictionary = {}
        for attempt in range(24):
                var candidate := _make_repeat_candidate(number, attempt)
                if fallback.is_empty():
                        fallback = candidate
                var signature := String(candidate.get("signature", ""))
                if signature != repeat_last_signature and not active_signatures.has(signature):
                        return candidate
        # Детерминированный резервный проход гарантирует другое содержимое
        # даже при очень маленьком или повреждённом пуле.
        for value in _repeat_pool:
                var def: ItemDefinition = value
                var requirements: Array[Dictionary] = [{"item_id": def.id, "count": 1}]
                var signature := _requirements_signature(requirements)
                if signature != repeat_last_signature and not active_signatures.has(signature):
                        return _make_repeat_record(number, requirements, 0)
        return fallback


func _make_repeat_candidate(number: int, attempt: int) -> Dictionary:
        var rng := RandomNumberGenerator.new()
        rng.seed = (repeat_seed + number * 1000003 + attempt * 9176) & 0x7fffffffffffffff
        var chain_index := posmod(number + rng.randi_range(0, REPEAT_CHAINS.size() - 1), REPEAT_CHAINS.size())
        var chain := String(REPEAT_CHAINS[chain_index])
        var roll := rng.randi_range(0, 99)
        var requirements: Array[Dictionary] = []
        if roll < 45:
                var level := rng.randi_range(1, 3)
                var count := 1
                if level == 1:
                        count = rng.randi_range(1, 3)
                elif level == 2:
                        count = rng.randi_range(1, 2)
                elif rng.randi_range(0, 99) < 20:
                        count = 2
                requirements.append({"item_id": _pool_item_id(chain, level), "count": count})
        elif roll < 80:
                var level := rng.randi_range(3, 5)
                var count := 2 if level == 3 and rng.randi_range(0, 99) < 25 else 1
                requirements.append({"item_id": _pool_item_id(chain, level), "count": count})
        elif roll < 95:
                var second_chain := String(REPEAT_CHAINS[(chain_index + rng.randi_range(1, 3)) % REPEAT_CHAINS.size()])
                requirements.append({"item_id": _pool_item_id(chain, rng.randi_range(2, 4)), "count": 1})
                requirements.append({"item_id": _pool_item_id(second_chain, rng.randi_range(2, 4)), "count": 1})
        else:
                requirements.append({"item_id": _pool_item_id(chain, rng.randi_range(5, 6)), "count": 1})
        return _make_repeat_record(number, requirements, rng.randi_range(0, REPEAT_CUSTOMERS.size() - 1))


func _make_repeat_record(number: int, requirements: Array[Dictionary], customer_index: int) -> Dictionary:
        var customer: Dictionary = REPEAT_CUSTOMERS[customer_index]
        var reward := _reward_for_requirements(requirements)
        return {
                "id": "%s%06d" % [REPEAT_ID_PREFIX, number],
                "is_story": false,
                "character_id": String(customer.character_id),
                "character_name": String(customer.character_name),
                "character_avatar_path": "",
                "quote": String(customer.quote),
                "required_items": requirements.duplicate(true),
                "reward_coins": int(reward.coins),
                "reward_xp": int(reward.xp),
                "reward_stars": 0,
                "generation": number,
                "status": "active",
                "signature": _requirements_signature(requirements),
        }


func _reward_for_requirements(requirements: Array[Dictionary]) -> Dictionary:
        var coins := 0
        var xp := 0
        for requirement in requirements:
                var def := registry.get_item(String(requirement.get("item_id", "")))
                if def == null:
                        continue
                var count := int(requirement.get("count", 0))
                coins += int(REPEAT_COINS_BY_LEVEL[def.level]) * count
                xp += int(REPEAT_XP_BY_LEVEL[def.level]) * count
        if requirements.size() > 1:
                coins = maxi(5, int(round(float(coins) * 0.8 / 5.0)) * 5)
                xp = maxi(1, int(round(float(xp) * 0.8)))
        return {"coins": maxi(coins, 0), "xp": maxi(xp, 0)}


func _requirements_signature(requirements: Array[Dictionary]) -> String:
        var parts: Array[String] = []
        for requirement in requirements:
                parts.append("%s:%d" % [String(requirement.get("item_id", "")), int(requirement.get("count", 0))])
        parts.sort()
        return "|".join(parts)


func _pool_item_id(chain: String, level: int) -> String:
        var preferred := "%s_%02d" % [chain, level]
        for value in _repeat_pool:
                var def: ItemDefinition = value
                if def.id == preferred:
                        return preferred
        for value in _repeat_pool:
                var def: ItemDefinition = value
                if def.chain == chain and def.level == level:
                        return def.id
        # Пул строится из всех шести уровней каждой цепочки; безопасный
        # резерв нужен только для частично повреждённого набора ресурсов.
        for value in _repeat_pool:
                var def: ItemDefinition = value
                if def.chain == chain:
                        return def.id
        return ""


func _build_repeat_pool() -> void:
        if not _repeat_pool.is_empty():
                return
        var ids := registry.items.keys()
        ids.sort()
        for value in ids:
                var iid := String(value)
                if _repeat_item_reachable(iid):
                        _repeat_pool.append(registry.get_item(iid))


func _repeat_item_reachable(item_id: String) -> bool:
        var def := registry.get_item(item_id)
        if def == null or not REPEAT_CHAINS.has(def.chain) or def.level < 1 or def.level > 6:
                return false
        if not ResourceLoader.exists(def.sprite_path) or not load(def.sprite_path) is Texture2D:
                return false
        var base_id := "%s_01" % def.chain
        if registry.source_generator_for_item(base_id) == null:
                return false
        var current := registry.get_item(base_id)
        var visited := {}
        while current != null and not visited.has(current.id):
                if current.id == item_id:
                        return true
                visited[current.id] = true
                current = registry.get_item(current.next_item_id) if current.next_item_id != "" else null
        return false


func _order_from_record(record: Dictionary) -> OrderDefinition:
        var order := OrderDefinition.new()
        order.id = String(record.get("id", ""))
        order.is_story = false
        order.character_id = String(record.get("character_id", ""))
        order.character_name = String(record.get("character_name", ""))
        order.character_avatar_path = String(record.get("character_avatar_path", ""))
        order.quote = String(record.get("quote", ""))
        order.required_items.assign(record.get("required_items", []))
        order.reward_coins = maxi(int(record.get("reward_coins", 0)), 0)
        order.reward_xp = maxi(int(record.get("reward_xp", 0)), 0)
        order.reward_stars = 0
        order.generation_number = int(record.get("generation", 0))
        order.status = String(record.get("status", "active"))
        return order


# ---------------------------------------------------------------- сериализация

func to_dict() -> Dictionary:
        return {
                "completed": completed.duplicate(true),
                "next_story_order": next_story_number(),
                "repeat": {
                        "seed": str(repeat_seed),
                        "next_number": repeat_next_number,
                        "active": repeat_orders.duplicate(true),
                        "completed": repeat_completed.duplicate(true),
                        "completed_count": _repeat_completed_total,
                        "last_signature": repeat_last_signature,
                },
        }


func apply_dict(d: Variant) -> void:
        completed.clear()
        var derived_seed := repeat_seed
        _clear_repeat_state()
        repeat_seed = derived_seed
        if d is Dictionary and (d as Dictionary).get("completed") is Dictionary:
                var c: Dictionary = (d as Dictionary)["completed"]
                for k in c:
                        if k is String:
                                completed[k] = c[k]
        if d is Dictionary and (d as Dictionary).get("repeat") is Dictionary:
                _apply_repeat_dict((d as Dictionary)["repeat"])
        if progression != null:
                progression.on_orders_changed(completed)
        ensure_repeat_window()


func _read_repeat_seed(value: Variant) -> int:
        # JSON numbers are parsed as doubles. New profiles store positive int64 as decimal text.
        if value is String:
                var digits := String(value)
                if digits.length() > 19 or not digits.is_valid_int():
                        return 0
                if digits.length() == 19 and digits > "9223372036854775807":
                        return 0
                var parsed := digits.to_int()
                return parsed if parsed > 0 and str(parsed) == digits else 0
        # Schema 8 legacy numbers can only retain the bits still present on read.
        if value is int:
                return maxi(value, 0)
        if value is float and value > 0.0 and value < 9223372036854775808.0 and value == floorf(value):
                return int(value)
        return 0


func _apply_repeat_dict(data: Dictionary) -> void:
        var saved_seed := _read_repeat_seed(data.get("seed", 0))
        if saved_seed > 0:
                repeat_seed = saved_seed
        if repeat_seed <= 0:
                repeat_seed = 1
        repeat_next_number = maxi(_safe_int(data.get("next_number", 1), 1), 1)
        _repeat_completed_total = maxi(_safe_int(data.get("completed_count", 0), 0), 0)
        repeat_last_signature = String(data.get("last_signature", ""))
        if data.get("completed") is Dictionary:
                var saved_completed: Dictionary = data["completed"]
                for value in saved_completed:
                        if not value is String:
                                continue
                        var oid := String(value)
                        var generation := _generation_from_id(oid)
                        if generation <= 0:
                                continue
                        repeat_next_number = maxi(repeat_next_number, generation + 1)
                        var completion: Variant = saved_completed[value]
                        if completion is Dictionary:
                                repeat_completed[oid] = (completion as Dictionary).duplicate(true)
        _repeat_completed_total = maxi(_repeat_completed_total, repeat_completed.size())
        if data.get("active") is Array:
                var used_ids := {}
                for value in (data["active"] as Array):
                        if not value is Dictionary:
                                continue
                        var record: Dictionary = value
                        var generation := _generation_from_id(String(record.get("id", "")))
                        if generation > 0:
                                repeat_next_number = maxi(repeat_next_number, generation + 1)
                        if not _valid_repeat_record(record):
                                continue
                        var oid := String(record.id)
                        if used_ids.has(oid) or repeat_completed.has(oid) or repeat_orders.size() >= WINDOW_SIZE:
                                continue
                        used_ids[oid] = true
                        repeat_orders.append(record.duplicate(true))


func _valid_repeat_record(record: Dictionary) -> bool:
        var generation := int(record.get("generation", 0))
        var oid := String(record.get("id", ""))
        if generation <= 0 or oid != "%s%06d" % [REPEAT_ID_PREFIX, generation]:
                return false
        if record.get("is_story") != false or String(record.get("status", "")) != "active":
                return false
        var character_id := String(record.get("character_id", ""))
        var character_name := String(record.get("character_name", ""))
        var known_customer := false
        for customer in REPEAT_CUSTOMERS:
                if character_id == String(customer.character_id) and character_name == String(customer.character_name):
                        known_customer = true
                        break
        if not known_customer:
                return false
        var requirements: Variant = record.get("required_items")
        if not requirements is Array or (requirements as Array).is_empty() or (requirements as Array).size() > 2:
                return false
        _build_repeat_pool()
        var merged := {}
        var high_level_count := 0
        var expensive_count := 0
        for value in requirements as Array:
                if not value is Dictionary:
                        return false
                var requirement: Dictionary = value
                var iid := String(requirement.get("item_id", ""))
                var count := int(requirement.get("count", 0))
                if iid == "" or count < 1 or count > 3 or merged.has(iid):
                        return false
                var def := registry.get_item(iid)
                if def == null or not _repeat_pool.has(def):
                        return false
                if def.level == 6:
                        high_level_count += count
                if def.level >= 5:
                        expensive_count += count
                merged[iid] = count
        if high_level_count > 1 or expensive_count > 1:
                return false
        if int(record.get("reward_coins", 0)) <= 0 or int(record.get("reward_xp", 0)) <= 0:
                return false
        if int(record.get("reward_stars", -1)) != 0:
                return false
        return true


func _generation_from_id(order_id: String) -> int:
        if not order_id.begins_with(REPEAT_ID_PREFIX):
                return 0
        var suffix := order_id.trim_prefix(REPEAT_ID_PREFIX)
        if suffix.length() < 6 or not suffix.is_valid_int():
                return 0
        var generation := suffix.to_int()
        return generation if generation > 0 and order_id == "%s%06d" % [REPEAT_ID_PREFIX, generation] else 0


func _safe_int(value: Variant, fallback: int) -> int:
        if value is int or value is float:
                return int(value)
        return fallback
