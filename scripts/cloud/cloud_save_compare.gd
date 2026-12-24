class_name CloudSaveCompare
extends RefCounted
## Единый безопасный классификатор локальной и облачной копий (этап 10).
##
## ЕДИНСТВЕННОЕ место с правилами сравнения: CloudSaveService вызывает
## classify(), GameState и UI только потребляют результат — правила не
## дублируются. Решение принимается прежде всего по profile_id, revision
## и last_write_id; updated_at — только вспомогательная информация для
## игрока (часы устройств могут расходиться и НЕ являются доказательством
## новизны).
##
## Результат (одна из констант):
##  - SAME          — одинаковые profile_id и last_write_id, одинаковое
##                    содержимое: копии совпадают (правило 1);
##  - CLOUD_EMPTY   — облачной копии нет (правило 1);
##  - LOCAL_EMPTY   — локального прогресса нет, в облаке есть копия:
##                    восстановление из облака безопасно (локально
##                    нечего терять);
##  - LOCAL_NEWER   — одинаковый profile_id, локальная ревизия больше:
##                    локальная копия новее (правило 2);
##  - CLOUD_NEWER   — одинаковый profile_id, облачная ревизия больше:
##                    облачная копия новее (правило 2);
##  - CONFLICT      — расхождение, которое нельзя однозначно разрешить:
##                    разные profile_id (правило 4), одинаковая ревизия
##                    с разными last_write_id (правило 3) или иное
##                    неоднозначное состояние (правило 5). Автоматический
##                    выбор ЗАПРЕЩЁН — только явный выбор игрока;
##  - INVALID_CLOUD — облачная копия не прошла валидацию (правило 7);
##                    к игре не применяется;
##  - INVALID_LOCAL — локальный снимок не прошёл валидацию (зеркально;
##                    в исправной игре не встречается, состояние здоровья
##                    локальных сохранений отдельно проверяет GameState).
##
## Никакая ветка не удаляет и не перезаписывает данные: классификатор
## только ВЫДАЁТ решение, действие выполняет вызывающая сторона после
## подтверждения игрока (см. CloudSaveService и GameState).

## Копии совпадают (правило 1).
const SAME := "same"
## Облачной копии нет.
const CLOUD_EMPTY := "cloud_empty"
## Локального прогресса нет; облако можно восстановить без потерь.
const LOCAL_EMPTY := "local_empty"
## Локальная копия новее (правило 2).
const LOCAL_NEWER := "local_newer"
## Облачная копия новее (правило 2).
const CLOUD_NEWER := "cloud_newer"
## Неоднозначное расхождение: только явный выбор игрока (правила 3–5).
const CONFLICT := "conflict"
## Облачная копия невалидна (правило 7).
const INVALID_CLOUD := "invalid_cloud"
## Локальный снимок невалиден (зеркально правилу 7).
const INVALID_LOCAL := "invalid_local"


## Классифицировать пару копий.
##
## local_info / cloud_info:
##   {
##     "present": bool,        # есть ли копия вообще (облако: читали ли);
##     "valid": bool,          # прошла ли валидацию;
##     "profile_id": String,
##     "revision": int,
##     "last_write_id": String,
##     "data": Dictionary,     # полное тело сохранения (для содержимого)
##   }
## Возвращает одну из констант выше.
static func classify(local_info: Dictionary, cloud_info: Dictionary) -> String:
        # облака нет — независимо от локального состояния
        if not bool(cloud_info.get("present", false)):
                return CLOUD_EMPTY
        # битая облачная копия не участвует в сравнении и не применяется
        if not bool(cloud_info.get("valid", false)):
                return INVALID_CLOUD
        # битый локальный снимок — отдельное состояние (зеркально)
        if not bool(local_info.get("valid", false)):
                return INVALID_LOCAL
        var local_pid := String(local_info.get("profile_id", ""))
        var cloud_pid := String(cloud_info.get("profile_id", ""))
        # правило 4: разные профили — конфликт ВСЕГДА, даже если ревизия
        # выше и даже если локальный прогресс пуст (чужую копию нельзя
        # ни молча применить, ни молча перезаписать)
        if local_pid == "" or cloud_pid == "" or local_pid != cloud_pid:
                return CONFLICT
        # локального прогресса нет, в облаке есть копия ТОГО ЖЕ профиля:
        # восстановление безопасно, конфликта нет
        if bool(local_info.get("is_empty", false)):
                return LOCAL_EMPTY
        var local_rev := int(local_info.get("revision", -1))
        var cloud_rev := int(cloud_info.get("revision", -1))
        # правило 2: большая ревизия того же профиля — новее
        if cloud_rev > local_rev:
                return CLOUD_NEWER
        if cloud_rev < local_rev:
                return LOCAL_NEWER
        # одинаковая ревизия:
        var local_wid := String(local_info.get("last_write_id", ""))
        var cloud_wid := String(cloud_info.get("last_write_id", ""))
        if local_wid != cloud_wid:
                # правило 3: одинаковый profile_id и revision, но разные
                # last_write_id — раздвоение истории, а не автоматический
                # выбор
                return CONFLICT
        # правило 1: одинаковые profile_id и last_write_id — совпадает ли
        # содержимое (meta — служебная информация, сравнивается выше)
        if _content_equal(local_info.get("data", {}), cloud_info.get("data", {})):
                return SAME
        # правило 5: то же событие записи, но содержимое разошлось —
        # однозначно классифицировать нельзя
        return CONFLICT


## Публичная проверка совпадения содержимого двух копий (все корневые
## блоки кроме meta; используется контрольным чтением после записи в
## облако — статус synced требует идентичности записанной копии).
static func content_equal(local_data: Dictionary, cloud_data: Dictionary) -> bool:
        return _content_equal(local_data, cloud_data)


## Полное глубокое сравнение снимков ВКЛЮЧАЯ meta (этап 10.1).
## Контрольное чтение после записи обязано подтвердить, что провайдер
## вернул отправленный снимок БЕЗ ИЗМЕНЕНИЙ: profile_id, revision,
## last_write_id, schema_version и остальные поля meta сравниваются
## наравне с игровыми блоками (подмена любого из них — verify_failed,
## статус synced невозможен). Форматирование JSON не влияет (сравниваются
## распарсенные структуры); int/float равные значения считаются равными
## (JSON round-trip читает числа как float) — см. _variant_equal.
static func snapshots_equal(sent_data: Dictionary, read_data: Dictionary) -> bool:
        return _variant_equal(sent_data, read_data)


## Сравнение содержимого копий: все корневые блоки, КРОМЕ meta (meta —
## идентификация и метаданные, уже учтённые правилами выше; app_version
## и updated_at не должны превращать идентичные копии в конфликт).
## Сравнение глубокое; int/float равные значения считаются равными
## (JSON читает числа как float).
##
## Поля, меняющиеся БЕЗ изменения состояния игрока (этап 10.1 — тот же
## принцип, что у meta.updated_at и int/float):
##  - statistics.playtime_seconds тикает каждый кадр (_process);
##  - statistics.total_saves растёт при каждом штатном сохранении —
##    в том числе ТЕХНИЧЕСКОМ (save_now при открытии диалога/потере
##    фокуса окна — поведение этапа 3), без каких-либо изменений
##    состояния игрока;
##  - charges/last_recharge_unix генератора растут при фоновой подзарядке.
## Действия игрока при этом остаются полностью различимыми: использование
## генератора порождает предмет в board (блок player/board меняется),
## монеты/опыт — player, заказы — orders и т.д.; остальные счётчики
## статистики (items_spawned/merges_done/moves_done/orders_done) меняются
## только вместе с реальными игровыми изменениями и продолжают сравниваться.
## Именно эти поля сравнивает и проверка свежести чтения (fingerprint).
const VOLATILE_STATISTICS_KEYS := ["playtime_seconds", "total_saves"]
const VOLATILE_GENERATOR_KEYS := ["charges", "last_recharge_unix"]
static func _content_equal(local_data: Dictionary, cloud_data: Dictionary) -> bool:
        var keys := {}
        for k in local_data:
                keys[k] = true
        for k in cloud_data:
                keys[k] = true
        for k in keys:
                if String(k) == "meta":
                        continue
                var lv: Variant = local_data.get(k, null)
                var cv: Variant = cloud_data.get(k, null)
                if not _block_equal(String(k), lv, cv):
                        return false
        return true


## Поблочное сравнение с пропуском полей, меняющихся без изменения
## состояния игрока (см. шапку).
static func _block_equal(block: String, a: Variant, b: Variant) -> bool:
        if block == "statistics" and a is Dictionary and b is Dictionary:
                return _dict_equal_without(a, b, VOLATILE_STATISTICS_KEYS)
        if block == "generators" and a is Dictionary and b is Dictionary:
                var ad: Dictionary = a
                var bd: Dictionary = b
                if ad.size() != bd.size():
                        return false
                for gid in ad:
                        if not bd.has(gid):
                                return false
                        if not _dict_equal_without(ad[gid], bd[gid],
                                        VOLATILE_GENERATOR_KEYS):
                                return false
                return true
        return _variant_equal(a, b)


## Сравнение словарей без перечисленных ключей (учётные/временные поля):
## сравниваются фильтрованные копии, вложенные значения — как в
## _variant_equal.
static func _dict_equal_without(a: Variant, b: Variant, exclude: Array) -> bool:
        if not (a is Dictionary) or not (b is Dictionary):
                return _variant_equal(a, b)
        var fa := {}
        for k in a as Dictionary:
                if not exclude.has(String(k)):
                        fa[k] = (a as Dictionary)[k]
        var fb := {}
        for k in b as Dictionary:
                if not exclude.has(String(k)):
                        fb[k] = (b as Dictionary)[k]
        return _variant_equal(fa, fb)


## Глубокое сравнение значений (Dictionary/Array рекурсивно, прочее — ==).
## Числа сравниваются числовым равенством с относительным допуском:
## JSON-конвейер облака превращает int в float и теряет последние биты
## double (значение таймстампа после round-trip не равно исходному) —
## содержимое при этом то же самое; допуск 1e-12 покрывает потерю
## точности и не скрывает реальные расхождения данных.
static func _variant_equal(a: Variant, b: Variant) -> bool:
        if a is Dictionary and b is Dictionary:
                var ad: Dictionary = a
                var bd: Dictionary = b
                if ad.size() != bd.size():
                        return false
                for k in ad:
                        if not bd.has(k):
                                return false
                        if not _variant_equal(ad[k], bd[k]):
                                return false
                return true
        if a is Array and b is Array:
                var aa: Array = a
                var ba: Array = b
                if aa.size() != ba.size():
                        return false
                for i in range(aa.size()):
                        if not _variant_equal(aa[i], ba[i]):
                                return false
                return true
        if a is Dictionary or b is Dictionary or a is Array or b is Array:
                # типы разошлись (словарь против массива и т.п.)
                return false
        if (a is float or a is int) and (b is float or b is int):
                var fa := float(a)
                var fb := float(b)
                if fa == fb:
                        return true
                var scale := maxf(absf(fa), absf(fb))
                return absf(fa - fb) <= scale * 1e-12
        # Incompatible scalars (e.g. decimal seed vs legacy number) cannot be compared by ==.
        return typeof(a) == typeof(b) and a == b
