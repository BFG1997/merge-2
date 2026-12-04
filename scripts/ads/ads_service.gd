class_name AdsService
extends RefCounted
## Игровая оркестрация рекламы (этап 9).
##
## Отдельный сервис-модель (аналогично DailyRewardService и
## TutorialService): владеет рекламной статистикой, interstitial-
## cooldown и жизненным циклом рекламного запроса. Не обращается к UI,
## файлам сохранений и EconomicsService (начисление награды выполняет
## GameState по сигналу reward_confirmed), не знает платформ.
##
## Жизненный цикл запроса (единственный активный запрос за раз):
##  1. begin_rewarded() / begin_interstitial() создают уникальный
##     request_id и занимают слот (параллельный запрос невозможен);
##     время старта запроса НЕ фиксируется и НЕ используется для
##     timestamp показа (этап 9.1);
##  2. провайдер запускается GameState'ом от имени этого request_id;
##  3. обратные вызовы провайдера валидируются по request_id:
##     чужой, уже закрытый или неизвестный запрос игнорируется;
##  4. rewarded: ПЕРВЫЙ валидный ad_rewarded помечается выданным и
##     отправляется сигналом reward_confirmed; повторные ad_rewarded
##     того же запроса игнорируются (защита от дублей — монеты,
##     сигналы и сохранения создаёт только GameState по одному
##     подтверждению);
##  5. interstitial: ПЕРВЫЙ валидный ad_shown фиксирует фактический
##     показ — last_interstitial_unix (ТЕКУЩЕЕ время в момент callback,
##     полученное через time provider от GameState._now(); НЕ время
##     начала запроса, НЕ время show_interstitial и НЕ время ad_closed)
##     и interstitials_shown += 1 — ровно один раз; сигнал
##     interstitial_shown сообщает GameState'у о необходимости
##     сохранения; отложенный платформенным SDK ad_shown фиксирует
##     момент фактического открытия, а не запуска запроса;
##  6. ad_closed завершает и очищает запрос (idempotent: повторные
##     закрытия ничего не делают).
##
## Cooldown: следующий interstitial разрешён не раньше чем через
## INTERSTITIAL_COOLDOWN_SEC секунд после ФАКТИЧЕСКОГО показа
## (unavailable/error/cancel до показа timestamp не меняют).
##
## Время (этап 9.1): единственный источник времени для timestamp
## показа — строго контролируемый time provider (Callable), который
## GameState передаёт при создании сервиса (своя функция _now: те же
## правила server time -> system fallback, тестируемость). AdsService
## НЕ обращается к глобальному GameState, UI, SDK и системным часам
## в обход этого источника и не принимает время от провайдера.
##
## Сериализация (блок ads схемы 8):
##   { "last_interstitial_unix": float, "interstitials_shown": int,
##     "rewarded_completed": int }
## Активный запрос НЕ сериализуется: после перезапуска незавершённый
## показ не может начислить награду. Неизвестные поля старого блока
## переносятся в legacy (не уничтожаются); некорректные значения
## нормализуются безопасно без падений; save/load не увеличивает
## счётчики.

signal reward_confirmed(request_id: String)
signal interstitial_shown(request_id: String)

## Тип запроса: rewarded.
const KIND_REWARDED := "rewarded"
## Тип запроса: interstitial.
const KIND_INTERSTITIAL := "interstitial"
## Cooldown между фактическими interstitial-показами (сек).
const INTERSTITIAL_COOLDOWN_SEC := 180.0

## Текущий провайдер (production: NullAdsProvider; тесты/demo:
## MockAdsProvider). Устанавливается через set_provider.
var provider: AdsProvider = null
## Строго контролируемый источник игрового времени для timestamp
## фактического показа (этап 9.1): GameState передаёт сюда свою
## функцию _now. Хранится как Callable, вызывается ТОЛЬКО в момент
## первого валидного ad_shown активного interstitial-запроса.
## Провайдер времени НЕ сбрасывается reset()'ом (владелец — GameState,
## аналогично самому провайдеру рекламы).
var _time_provider: Callable
## Время последнего ФАКТИЧЕСКОГО interstitial-показа (unix; 0 — не было).
## Записывается при первом валидном ad_shown из time provider.
var last_interstitial_unix := 0.0
## Количество фактических interstitial-показов за всё время.
var interstitials_shown := 0
## Количество полностью подтверждённых rewarded-показов за всё время.
var rewarded_completed := 0
## Неизвестные поля старого блока ads: переносятся в сохранения
## без изменений (аналогично legacy других сервисов).
var legacy: Dictionary = {}

## Активный запрос ("" — нет).
var _request_id := ""
## Тип активного запроса (KIND_*).
var _request_kind := ""
## Награда активного rewarded-запроса уже подтверждена.
var _reward_granted := false
## Фактическое открытие активного interstitial-запроса уже зафиксировано.
var _interstitial_opened := false


## now_provider: источник игрового времени (GameState передаёт свою
## функцию _now; в тестах — управляемое время). Необязателен только
## для прямой сборки сервиса без GameState (сервисные тесты cooldown);
## при первом валидном ad_shown без источника времени timestamp
## остаётся 0.0 и пишется предупреждение (в игре недостижимо).
func _init(now_provider: Callable = Callable()) -> void:
        _time_provider = now_provider
        reset()


## Новый профиль / сброс прогресса: начальная статистика, нет запроса.
## Провайдер НЕ сбрасывается (владелец — GameState).
func reset() -> void:
        last_interstitial_unix = 0.0
        interstitials_shown = 0
        rewarded_completed = 0
        legacy.clear()
        _clear_request()


# ---------------------------------------------------------------- провайдер

## Установка/замена провайдера: подписки старого снимаются, нового
## устанавливаются. Активный запрос не переносится (смена провайдера
## посреди показа — только тесты/demo).
func set_provider(p: AdsProvider) -> void:
        if provider != null:
                if provider.ad_rewarded.is_connected(_on_provider_rewarded):
                        provider.ad_rewarded.disconnect(_on_provider_rewarded)
                if provider.ad_shown.is_connected(_on_provider_shown):
                        provider.ad_shown.disconnect(_on_provider_shown)
                if provider.ad_closed.is_connected(_on_provider_closed):
                        provider.ad_closed.disconnect(_on_provider_closed)
        provider = p
        _clear_request()
        if provider != null:
                provider.ad_rewarded.connect(_on_provider_rewarded)
                provider.ad_shown.connect(_on_provider_shown)
                provider.ad_closed.connect(_on_provider_closed)


# ---------------------------------------------------------------- запросы

## Есть ли активный рекламный запрос.
func has_active_request() -> bool:
        return _request_id != ""


## request_id активного запроса ("" — нет).
func active_request_id() -> String:
        return _request_id


## Тип активного запроса ("" — нет).
func active_request_kind() -> String:
        return _request_kind


## Активен ли запрос с этим request_id.
func is_request_active(request_id: String) -> bool:
        return _request_id != "" and request_id == _request_id


## Создать rewarded-запрос (только при отсутствии активного).
## Возвращает уникальный request_id или "". Время старта НЕ
## фиксируется: timestamp показа берётся из time provider в момент
## фактического открытия (этап 9.1).
func begin_rewarded() -> String:
        return _begin_request(KIND_REWARDED)


## Создать interstitial-запрос (только при отсутствии активного).
## Возвращает уникальный request_id или "". Время старта НЕ
## фиксируется: timestamp показа берётся из time provider в момент
## фактического открытия (этап 9.1) — при отложенном платформенным
## SDK ad_shown cooldown отсчитывается от фактического показа.
func begin_interstitial() -> String:
        return _begin_request(KIND_INTERSTITIAL)


## Завершить и очистить запрос, если id совпадает с активным.
## Возвращает true, если запрос был активен и очищен.
func end_request(request_id: String) -> bool:
        if _request_id == "" or request_id != _request_id:
                return false
        _clear_request()
        return true


func _begin_request(kind: String) -> String:
        if _request_id != "":
                # защита от параллельных запросов
                return ""
        _request_id = "ads_" + UuidUtil.generate()
        _request_kind = kind
        _reward_granted = false
        _interstitial_opened = false
        return _request_id


func _clear_request() -> void:
        _request_id = ""
        _request_kind = ""
        _reward_granted = false
        _interstitial_opened = false


# ---------------------------------------------------------------- cooldown

## Прошёл ли cooldown с предыдущего ФАКТИЧЕСКОГО interstitial-показа
## (показов ещё не было — разрешено).
func cooldown_passed(now_unix: float) -> bool:
        if last_interstitial_unix <= 0.0:
                return true
        return now_unix - last_interstitial_unix >= INTERSTITIAL_COOLDOWN_SEC


## Секунды до разрешённого показа (0 — можно прямо сейчас; для UI).
func seconds_until_interstitial_allowed(now_unix: float) -> float:
        if cooldown_passed(now_unix):
                return 0.0
        return maxf(INTERSTITIAL_COOLDOWN_SEC - (now_unix - last_interstitial_unix), 0.0)


# ---------------------------------------------------------------- статистика

## Зафиксировать полностью подтверждённый rewarded-показ (вызывает
## GameState при начислении награды; ровно +1).
func register_rewarded_completed() -> void:
        rewarded_completed += 1


# ---------------------------------------------------------------- callbacks провайдера

## Rewarded-награда подтверждена. Валиден только ПЕРВЫЙ callback
## активного rewarded-запроса: повторные callback того же запроса,
## чужие и неизвестные request_id игнорируются без побочных эффектов.
func _on_provider_rewarded(request_id: String) -> void:
        if _request_id == "" or request_id != _request_id \
                        or _request_kind != KIND_REWARDED:
                return
        if _reward_granted:
                # повторный callback того же запроса — награда уже выдана
                return
        _reward_granted = true
        reward_confirmed.emit(request_id)


## Interstitial фактически открыт. Валиден только ПЕРВЫЙ callback
## активного interstitial-запроса: timestamp и счётчик обновляются
## ровно один раз; повторные открытия и чужие запросы игнорируются.
## Timestamp — ТЕКУЩЕЕ время из time provider (GameState._now()) в
## момент обработки callback (этап 9.1): при отложенном ad_shown
## фиксируется фактическое время открытия, а не время создания
## запроса — cooldown не сокращается на задержку открытия SDK.
func _on_provider_shown(request_id: String) -> void:
        if _request_id == "" or request_id != _request_id \
                        or _request_kind != KIND_INTERSTITIAL:
                return
        if _interstitial_opened:
                # повторное открытие того же запроса не считается
                return
        _interstitial_opened = true
        # фактический показ: текущее время и счётчик — ровно один раз
        var shown_at := _time_now()
        if shown_at <= 0.0:
                push_warning("AdsService: источник времени не задан — timestamp показа неизвестен (сервис собран без GameState._now)")
        last_interstitial_unix = shown_at
        interstitials_shown += 1
        interstitial_shown.emit(request_id)


## Текущее игровое время через строго контролируемый источник
## (GameState._now: server time -> system fallback). Время начала
## запроса, времени show_interstitial/ad_closed и значения от
## провайдера НЕ используются. 0.0 — источник не задан или вернул
## некорректное значение (прямая сборка без GameState; в игре
## источник есть всегда, GameState._now не возвращает <= 0).
func _time_now() -> float:
        if not _time_provider.is_valid():
                return 0.0
        var value: Variant = _time_provider.call()
        if value is float or value is int:
                return maxf(float(value), 0.0)
        return 0.0


## Показ завершён: запрос очищается (если id совпадает). Повторные
## закрытия и закрытия неизвестных запросов ничего не делают.
func _on_provider_closed(request_id: String, _result: String) -> void:
        end_request(request_id)


# ---------------------------------------------------------------- сериализация

## Блок ads схемы 8; legacy — только если не пуст.
func to_dict() -> Dictionary:
        var d := {
                "last_interstitial_unix": last_interstitial_unix,
                "interstitials_shown": interstitials_shown,
                "rewarded_completed": rewarded_completed,
        }
        if not legacy.is_empty():
                d["legacy"] = legacy.duplicate(true)
        return d


## Восстановление из блока ads. Некорректные данные обрабатываются
## безопасно, без падений:
##  - не-словарь — блок игнорируется (начальная статистика), false;
##  - отсутствующий блок (null) — начальное состояние, true;
##  - отрицательные значения нормализуются в 0;
##  - некорректные типы полей — безопасное начальное значение;
##  - неизвестные поля блока уходят в legacy (не уничтожаются);
##  - сериализация после apply_dict не увеличивает счётчики;
##  - активный запрос из файла не восстанавливается (его там нет).
func apply_dict(data: Variant) -> bool:
        reset()
        var valid: bool = data is Dictionary
        if data is Dictionary:
                var d: Dictionary = data
                if d.get("legacy") is Dictionary:
                        var old_lg: Dictionary = d["legacy"]
                        for k in old_lg:
                                legacy[k] = old_lg[k]
                for k in d:
                        if String(k) != "last_interstitial_unix" \
                                        and String(k) != "interstitials_shown" \
                                        and String(k) != "rewarded_completed" \
                                        and String(k) != "legacy":
                                legacy[k] = d[k]
                var lu: Variant = d.get("last_interstitial_unix", 0.0)
                if lu is float or lu is int:
                        last_interstitial_unix = maxf(float(lu), 0.0)
                else:
                        last_interstitial_unix = 0.0
                var iv: Variant = d.get("interstitials_shown", 0)
                if iv is float or iv is int:
                        interstitials_shown = maxi(int(iv), 0)
                else:
                        interstitials_shown = 0
                var rv: Variant = d.get("rewarded_completed", 0)
                if rv is float or rv is int:
                        rewarded_completed = maxi(int(rv), 0)
                else:
                        rewarded_completed = 0
        elif data != null:
                push_warning("AdsService: блок ads имеет неожиданный тип — начальная статистика рекламы")
        return valid
