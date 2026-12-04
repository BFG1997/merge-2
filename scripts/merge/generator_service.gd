class_name GeneratorService
extends RefCounted
## Логика генератора (заряды, восстановление по времени, создание
## предметов в случайных свободных клетках). Каждый экземпляр сервиса
## обслуживает ОДИН генератор: заряды и таймеры независимы.
##
## Таблица выпадения фильтруется по открытым цепочкам (ProgressionService):
## закрытые предметы не выпадают, веса оставшихся записей нормализуются
## автоматически — после открытия цепочки исходные веса используются
## полностью, менять .tres вручную не нужно.

signal charges_changed(charges: int, max_charges: int)
signal item_spawned(index: int, item: ItemInstance)

var definition: GeneratorDefinition
var board: BoardModel
var registry: DataRegistry
## Прогрессия открытий цепочек; null — фильтрации нет (все записи допустимы).
var progression: ProgressionService
var charges: int = 0
var last_recharge_unix: float = 0.0
## Генератор отложен: его нужно разместить на поле, но свободных клеток
## нет (миграция полностью заполненного поля). Как только клетка
## освобождается, GameState размещает генератор автоматически.
var pending_placement := false

var _rng := RandomNumberGenerator.new()


func _init(p_definition: GeneratorDefinition, p_board: BoardModel, p_registry: DataRegistry, p_progression: ProgressionService = null) -> void:
        definition = p_definition
        board = p_board
        registry = p_registry
        progression = p_progression
        _rng.randomize()
        reset()


func reset() -> void:
        charges = definition.initial_charges
        last_recharge_unix = Time.get_unix_time_from_system()
        pending_placement = false
        charges_changed.emit(charges, definition.max_charges)


## Пересчёт зарядов по прошедшему времени. Инварианты:
##  - заряды не превышают max_charges;
##  - «часы назад» (отрицательная разница) не меняет заряды;
##  - при полном запасе таймер «пришпилен» к текущему моменту.
func recompute(now_unix: float) -> void:
        if now_unix < last_recharge_unix:
                return
        if charges >= definition.max_charges:
                charges = definition.max_charges
                last_recharge_unix = now_unix
                return
        var elapsed: float = now_unix - last_recharge_unix
        if elapsed < definition.recharge_seconds:
                return
        var gained := int(elapsed / definition.recharge_seconds)
        charges = mini(definition.max_charges, charges + gained)
        last_recharge_unix += float(gained) * definition.recharge_seconds
        if charges >= definition.max_charges:
                last_recharge_unix = now_unix
        charges_changed.emit(charges, definition.max_charges)


## Сколько зарядов «сейчас» — без изменения состояния.
func get_display_charges(now_unix: float) -> int:
        if now_unix < last_recharge_unix:
                return charges
        if charges >= definition.max_charges:
                return definition.max_charges
        var gained := int((now_unix - last_recharge_unix) / definition.recharge_seconds)
        return mini(definition.max_charges, charges + gained)


## Сколько секунд до следующего заряда (0 — если запас полон).
func seconds_to_next_charge(now_unix: float) -> float:
        if charges >= definition.max_charges:
                return 0.0
        var period: float = definition.recharge_seconds
        if period <= 0.0:
                return 0.0
        var elapsed: float = maxf(0.0, now_unix - last_recharge_unix)
        var rema: float = period - fmod(elapsed, period)
        return rema


## Допустимые записи таблицы выпадения: предмет существует в реестре
## и его цепочка открыта. Веса НЕ пересчитываются — нормализация
## происходит при выборе.
func available_drop_entries() -> Array:
        var out: Array = []
        for entry in definition.drop_table:
                if not (entry is Dictionary):
                        continue
                var iid := String((entry as Dictionary).get("item_id", ""))
                var def := registry.get_item(iid)
                if def == null:
                        continue
                if progression != null and not progression.is_chain_unlocked(def.chain):
                        continue
                out.append(entry)
        return out


## Взвешенный выбор item_id из ДОПУСТИМЫХ записей. Веса нормализуются
## по сумме оставшихся записей. "" — выбрать не удалось.
static func pick_item_id(entries: Array, rng: RandomNumberGenerator) -> String:
        if entries.is_empty():
                return ""
        var total := 0.0
        for e in entries:
                total += absf(float((e as Dictionary).get("weight", 1.0)))
        if total <= 0.0:
                return ""
        var roll := rng.randf() * total
        var acc := 0.0
        for e in entries:
                acc += absf(float((e as Dictionary).get("weight", 1.0)))
                if roll <= acc:
                        return String((e as Dictionary).get("item_id", ""))
        return String((entries[entries.size() - 1] as Dictionary).get("item_id", ""))


## Одно нажатие: списывает заряд и создаёт предмет в случайной свободной клетке.
## Правила:
##  - на заполненном поле заряд НЕ расходуется (field_full);
##  - при нулевых зарядах предмет не создаётся (recharging);
##  - пустая таблица выпадения — no_item_definition, заряд не тратится;
##  - все записи отфильтрованы (цепочки закрыты) — no_available_items,
##    заряд не тратится;
##  - заряды не становятся отрицательными.
## Возвращает {ok, reason, index, item}.
func try_spawn(now_unix: float) -> Dictionary:
        recompute(now_unix)
        var result := {"ok": false, "reason": "", "index": -1, "item": null}
        if charges <= 0:
                result.reason = "recharging"
                return result
        var idx := board.random_empty_index(_rng)
        if idx == -1:
                result.reason = "field_full"
                return result
        if definition.drop_table.is_empty():
                result.reason = "no_item_definition"
                return result
        var entries := available_drop_entries()
        if entries.is_empty():
                result.reason = "no_available_items"
                return result
        var iid := pick_item_id(entries, _rng)
        if iid == "":
                result.reason = "no_item_definition"
                return result
        var item := ItemInstance.new(iid)
        if not board.place_item(item, idx):
                # страховка: поле отказало — заряд не списываем
                result.reason = "place_failed"
                return result
        charges = maxi(charges - 1, 0)
        item_spawned.emit(idx, item)
        charges_changed.emit(charges, definition.max_charges)
        result.ok = true
        result.reason = "spawned"
        result.index = idx
        result.item = item
        return result


func to_dict() -> Dictionary:
        return {
                "id": definition.id,
                "charges": charges,
                "last_recharge_unix": last_recharge_unix,
                "pending_placement": pending_placement,
        }


func apply_dict(d: Dictionary) -> void:
        if d.is_empty():
                return
        charges = clampi(int(d.get("charges", definition.initial_charges)), 0, definition.max_charges)
        last_recharge_unix = float(d.get("last_recharge_unix", Time.get_unix_time_from_system()))
        pending_placement = bool(d.get("pending_placement", false))
        charges_changed.emit(charges, definition.max_charges)
