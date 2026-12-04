class_name DecorService
extends RefCounted
## Декоративное оформление восстановленной мастерской (этап 5).
##
## Отдельный сервис: OrderService и EconomyService не участвуют, RoomService
## по-прежнему отвечает только за ремонты. GameState остаётся единственным
## владельцем состояния — UI не мутирует словари сервиса напрямую и не
## пишет файлы, а вызывает высокоуровневые методы GameState.
##
## Правила:
##  - декор открывается ТОЛЬКО после финального ремонта finish_workshop
##    (синхронизируется с RoomService при загрузке и при ремонте);
##  - после открытия все 15 вариантов (5 слотов × craft/sage/terracotta)
##    доступны одновременно и бесплатно: без монет, звёзд, опыта и рекламы;
##  - в каждом слоте выбран ровно один вариант; по умолчанию — craft;
##  - смена варианта меняет только свой слот и не трогает остальные;
##  - повторный выбор активного варианта не меняет состояние (changed=false
##    — GameState не увеличивает revision и не сохраняет лишний раз);
##  - unlock_all() идемпотентен и НЕ сбрасывает уже сделанный выбор:
##    повторная синхронизация при загрузке восполняет только недостающее;
##  - видимые слои НЕ хранятся как отдельное состояние: вычисляются из
##    equipped (одинаковый результат после смены и после загрузки).
##
## Сериализация (блок decor_collection схемы 4):
##   { "owned": [decor_id...], "equipped": { "<slot>": "<decor_id>" } }
## Открытие (unlocked) НЕ хранится: выводится из фактического состояния
## RoomService (finish_workshop выполнен или нет). Неизвестные decor_id
## в owned переносятся без изменений (не уничтожаются), в equipped —
## игнорируются без падения.

signal state_changed

var registry: DataRegistry
## Открытие декора. Устанавливается ТОЛЬКО через unlock_all()/
## sync_unlocked() из GameState (после finish_workshop или при загрузке).
var unlocked := false
## decor_id -> true. Содержит все 15 вариантов после открытия; неизвестные
## id из старых сохранений сохраняются как есть (данные не уничтожаются).
var owned: Dictionary = {}
## slot_id -> decor_id. Ровно один вариант на слот (после открытия).
var equipped: Dictionary = {}
## Неизвестные поля старого блока decor_collection: переносятся в
## сохранения без изменений.
var legacy: Dictionary = {}


func _init(p_registry: DataRegistry = null) -> void:
        registry = p_registry


func reset() -> void:
        unlocked = false
        owned.clear()
        equipped.clear()
        legacy.clear()
        state_changed.emit()


# ---------------------------------------------------------------- состояние

func is_unlocked() -> bool:
        return unlocked


func is_owned(decor_id: String) -> bool:
        return owned.has(decor_id)


## Выбранный вариант слота; "" — слот не выбран (декор не открыт).
func get_equipped(slot_id: String) -> String:
        return String(equipped.get(slot_id, ""))


## Варианты конкретного слота из каталога (канонический порядок
## craft, sage, terracotta). UI получает список вариантов только отсюда.
func get_slot_variants(slot_id: String) -> Array:
        if registry == null:
                return []
        return registry.decors_for_slot(slot_id)


## Все 15 декоративных id каталога в каноническом порядке.
func all_catalog_ids() -> Array:
        var out: Array = []
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        var id := DecorDefinition.make_id(slot, variant)
                        if registry == null or registry.get_decor(id) != null:
                                out.append(id)
        return out


# ---------------------------------------------------------------- открытие

## Открыть декор: все 15 вариантов, в каждом слоте — craft по умолчанию.
## Идемпотентен: повторный вызов не дублирует owned и НЕ сбрасывает
## уже сделанный игроком выбор (заполняются только пустые/невалидные слоты).
func unlock_all() -> void:
        unlocked = true
        for id in all_catalog_ids():
                owned[id] = true
        for slot in DecorDefinition.SLOTS:
                if not _is_valid_equipped(slot, String(equipped.get(slot, ""))):
                        equipped[slot] = DecorDefinition.make_id(slot, DecorDefinition.DEFAULT_VARIANT)
        state_changed.emit()


## Синхронизация открытия с фактическим состоянием комнаты (после загрузки
## профиля): finish_workshop выполнен — декор открыт (идемпотентно),
## не выполнен — декор закрыт. Выбор игрока при этом не сбрасывается.
func sync_unlocked(room_finished: bool) -> void:
        if room_finished:
                if not unlocked or owned.size() < all_catalog_ids().size() \
                                or equipped.size() < DecorDefinition.SLOTS.size():
                        unlock_all()
                else:
                        unlocked = true
        else:
                unlocked = false


# ---------------------------------------------------------------- выбор

## Выбор варианта. Все проверки — до любых изменений; при неуспехе
## состояние не меняется. Возвращает
## {ok, reason, decor_id, slot_id, changed}:
##  - locked          — декор ещё не открыт (finish_workshop не выполнен);
##  - unknown_decor   — decor_id отсутствует в каталоге;
##  - not_owned       — вариант не принадлежит игроку;
##  - already_equipped — вариант уже выбран (changed=false, без мутаций);
##  - equipped        — вариант выбран (changed=true, изменён один слот).
func equip(decor_id: String) -> Dictionary:
        var result := {"ok": false, "reason": "", "decor_id": decor_id,
                        "slot_id": "", "changed": false}
        # 1. декор уже открыт?
        if not unlocked:
                result.reason = "locked"
                return result
        # 2. decor_id существует?
        var def: DecorDefinition = registry.get_decor(decor_id) if registry != null else null
        if def == null:
                result.reason = "unknown_decor"
                return result
        # 3. вариант принадлежит игроку?
        if not owned.has(decor_id):
                result.reason = "not_owned"
                return result
        # 4. слот — из данных определения
        var slot := def.slot_id
        result.slot_id = slot
        # 5-6. уже активен — без мутаций и лишней ревизии
        if String(equipped.get(slot, "")) == decor_id:
                result.ok = true
                result.reason = "already_equipped"
                return result
        # 7. меняем ТОЛЬКО этот слот
        equipped[slot] = decor_id
        result.ok = true
        result.reason = "equipped"
        result.changed = true
        state_changed.emit()
        return result


# ---------------------------------------------------------------- слои

## Видимые декоративные слои: пусто до открытия; после — ровно по одному
## decor_id на каждый слот (только валидные выбранные варианты).
func visible_layers() -> Array[String]:
        var out: Array[String] = []
        if not unlocked:
                return out
        for slot in DecorDefinition.SLOTS:
                var id := String(equipped.get(slot, ""))
                if id != "" and owned.has(id) and registry != null \
                                and registry.get_decor(id) != null:
                        out.append(id)
        return out


# ---------------------------------------------------------------- сериализация

func to_dict() -> Dictionary:
        # канонические id — в стабильном порядке, неизвестные — после них
        var owned_arr: Array = []
        var catalog := {}
        for id in all_catalog_ids():
                catalog[id] = true
                if owned.has(id):
                        owned_arr.append(id)
        for id in owned:
                if not catalog.has(String(id)):
                        owned_arr.append(String(id))
        var eq := {}
        for slot in DecorDefinition.SLOTS:
                if equipped.has(slot):
                        eq[slot] = equipped[slot]
        var d := {"owned": owned_arr, "equipped": eq}
        if not legacy.is_empty():
                d["legacy"] = legacy.duplicate(true)
        return d


## Восстановление из блока decor_collection. Некорректные decor_id и
## несоответствие слота не приводят к падению: неизвестные owned
## переносятся как есть, неверные equipped — игнорируются. Открытие
## (unlocked) здесь НЕ устанавливается — только через sync_unlocked().
func apply_dict(data: Variant) -> void:
        owned.clear()
        equipped.clear()
        legacy.clear()
        unlocked = false
        if data is Dictionary:
                var d: Dictionary = data
                if d.get("owned") is Array:
                        for id in d["owned"]:
                                if id is String and String(id) != "" and not owned.has(String(id)):
                                        owned[String(id)] = true
                if d.get("equipped") is Dictionary:
                        var eq: Dictionary = d["equipped"]
                        for slot in eq:
                                if slot is String and DecorDefinition.SLOTS.has(String(slot)) \
                                                and eq[slot] is String \
                                                and _is_valid_equipped(String(slot), String(eq[slot])):
                                        equipped[String(slot)] = String(eq[slot])
                if d.get("legacy") is Dictionary:
                        var lg: Dictionary = d["legacy"]
                        for k in lg:
                                legacy[k] = lg[k]
                # прочие неизвестные ключи блока (будущие версии) — в legacy
                for k in d:
                        if String(k) != "owned" and String(k) != "equipped" and String(k) != "legacy":
                                legacy[k] = d[k]
        state_changed.emit()


## decor_id существует в каталоге и принадлежит именно этому слоту.
func _is_valid_equipped(slot_id: String, decor_id: String) -> bool:
        if registry == null or not DecorDefinition.SLOTS.has(slot_id):
                return false
        var def: DecorDefinition = registry.get_decor(decor_id)
        return def != null and def.slot_id == slot_id
