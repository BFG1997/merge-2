extends "res://tests/test_stage9.gd"
## Автотесты этапа 9.1: timestamp фактического interstitial-показа.
##
## Дефект этапа 9: last_interstitial_unix фиксировался по времени
## СОЗДАНИЯ запроса (begin_interstitial), а не по времени фактического
## открытия показа — при отложенном платформенным SDK ad_shown cooldown
## сокращался на задержку открытия (begin при 1000, фактический показ
## при 1100 — сохранялось 1000, следующий показ разрешался при 1180).
##
## Исправление (9.1): AdsService получает время через строго
## контролируемый time provider (GameState передаёт свою функцию _now
## при создании сервиса) и фиксирует ТЕКУЩЕЕ время в момент обработки
## ПЕРВОГО валидного ad_shown активного interstitial-запроса.
##
## Наследует все сценарии этапов 1–9 (без ослабления) и добавляет
## группы A–F по обязательному регрессионному сценарию:
##
## A. Отложенный ad_shown, пункты 1–9 минимального сценария:
##    управляемое время 1000 -> запрос запущен, ad_shown ещё не было
##    (timestamp 0, счётчик 0, сохранений показа нет) -> время 1100 ->
##    ad_shown правильного request_id -> timestamp РОВНО 1100 (не 1000),
##    счётчик 1, ровно одно сохранение показа; повторный ad_shown и
##    чужой request_id ничего не меняют; save/load переживает timestamp;
##    границы cooldown 1279/1280 (прямая проверка и на подходящих
##    заказах 10/15); ad_shown со старым request_id после закрытия
##    игнорируется.
## B. Отказы до фактического открытия (пункт 11): cancel/error/
##    unavailable оставляют timestamp=0 и interstitials_shown=0; после
##    отказа следующий подходящий заказ штатно показывает рекламу.
## C. Немедленный ad_shown (пункт 12): синхронный MockAdsProvider —
##    timestamp равен текущему _now() в момент показа, без ожиданий.
## D. Rewarded без регрессий (пункт 10 и список rewarded): success —
##    ровно +50 монет и один rewarded_completed; ad_shown во время
##    rewarded-запроса не создаёт interstitial-статистику; cancel/
##    error/unavailable — 0; double/stale/late callbacks — без
##    повторной награды.
## E. Сохранения (пункты 13–14): повторный save/load не меняет
##    timestamp и счётчики; восстановление ads из main, backup и temp
##    продолжает работать с timestamp отложенного показа.
## F. Полный сюжетный путь с NullAdsProvider (30 заказов, 10 ремонтов,
##    6555 монет, 1529 опыта, 10 звёзд заработано и 10 потрачено,
##    ни одного рекламного показа) и замороженные константы.
##
## Изоляция: каталоги сохранений этапа 9.1 (STAGE91_DIR_BASE) не
## пересекаются с этапами 1–9; время полностью управляемое
## (ControlledTimePlatform -> GameState._now), никаких реальных
## ожиданий, сети и настоящих SDK.

## Смещение каталогов сохранений этапа 9.1.
const STAGE91_DIR_BASE := 400000


## Управляемое платформенное время: get_server_time возвращает заданное
## значение — это тот же источник, из которого GameState._now() берёт
## время (server time -> system fallback). Перевод времени мгновенный,
## без ожидания реальных секунд.
class ControlledTimePlatform extends LocalPlatformService:
        var server_time := 0.0

        func get_server_time() -> float:
                return server_time


## Провайдер с ОТЛОЖЕННЫМ ad_shown (имитация платформенного SDK):
## show_interstitial возвращает ok, но фактическое открытие приходит
## ОТДЕЛЬНЫМ callback ПОЗЖЕ — тестовым крючком delayed_shown в нужный
## момент управляемого времени. Синхронный MockAdsProvider так не умеет
## и дефект этапа 9 не воспроизводит. Режим mode:
##   ""            — норма: показ начался, ad_shown придёт позже;
##   "cancel"      — показ отменён до открытия (только ad_closed);
##   "error"       — запуск не удался (ok=false, callbacks нет);
##   "unavailable" — провайдер недоступен.
class DelayedAdsProvider extends AdsProvider:
        var mode := ""
        var interstitial_calls := 0
        var rewarded_calls := 0
        var shown_emitted := 0

        func _init() -> void:
                provider_id = "delayed"

        func rewarded_available() -> bool:
                return mode != "unavailable"

        func interstitial_available() -> bool:
                return mode != "unavailable"

        func show_rewarded(request_id: String) -> Dictionary:
                rewarded_calls += 1
                if mode == "unavailable" or mode == "error":
                        return {"ok": false, "reason": mode}
                # показ начался; подтверждение награды придёт позже
                return {"ok": true, "reason": "started", "request_id": request_id}

        func show_interstitial(request_id: String) -> Dictionary:
                interstitial_calls += 1
                if mode == "unavailable" or mode == "error":
                        return {"ok": false, "reason": mode}
                if mode == "cancel":
                        # показ отменён ДО фактического открытия: ad_shown не будет
                        ad_closed.emit(request_id, RESULT_CANCELLED)
                        return {"ok": true, "reason": "cancelled", "request_id": request_id}
                # показ начался; фактическое открытие (ad_shown) придёт позже —
                # как у настоящего платформенного SDK (delayed_shown)
                return {"ok": true, "reason": "started", "request_id": request_id}

        ## Тестовый крючок: платформа фактически открыла рекламу СЕЙЧАС.
        func delayed_shown(request_id: String) -> void:
                shown_emitted += 1
                ad_shown.emit(request_id)


func _run_stage9() -> void:
        # сначала — все сценарии этапов 1–9, затем этап 9.1; await обязателен
        await super()
        await _run_stage9_1()


func _run_stage9_1() -> void:
        _header("этап 9.1: A. Отложенный ad_shown (1000 -> 1100)")
        _test_a_delayed_shown()
        _header("этап 9.1: B. Отказы до фактического открытия")
        _test_b_failures_before_shown()
        _header("этап 9.1: C. Немедленный ad_shown (синхронный mock)")
        _test_c_immediate_shown()
        _header("этап 9.1: D. Rewarded без регрессий")
        _test_d_rewarded_regressions()
        _header("этап 9.1: E. Сохранения: повторный save/load, backup, temp")
        _test_e_save_restore()
        _header("этап 9.1: F. Сюжетный путь с NullAdsProvider")
        _test_f_story_path()


# ---------------------------------------------------------------- утилиты этапа 9.1

## GameState с полностью управляемым временем (возвращает [gs, платформа]).
func _stage9_1_state(label: String, start_time: float) -> Array:
        _dir_counter += 1
        var dir := "user://stage91_%s_%d" % [label, _dir_counter + STAGE91_DIR_BASE]
        var plat := ControlledTimePlatform.new()
        plat.server_time = start_time
        var gs: Node = _make_state_platform(dir, true, plat)
        return [gs, plat]


## Закрыть активный interstitial-запрос отложенного провайдера
## (в реальном показе это делает платформа по закрытию рекламы).
func _close_delayed_interstitial(gs: Node, prov: DelayedAdsProvider) -> void:
        var rid := String(gs.ads.active_request_id())
        if rid != "" and String(gs.ads.active_request_kind()) == AdsService.KIND_INTERSTITIAL:
                prov.ad_closed.emit(rid, AdsProvider.RESULT_COMPLETED)


# ---------------------------------------------------------------- A. Отложенный ad_shown

## Пункты 1–9 минимального сценария: begin/show при now=1000, ad_shown
## отдельным callback при now=1100 -> timestamp 1100; идемпотентность;
## save/load; границы cooldown 1279/1280; поздний ad_shown после закрытия.
func _test_a_delayed_shown() -> void:
        _current = "stage91_a_delayed"
        # --- (1), (2): начальное время 1000, interstitial-запрос создан
        var pair := _stage9_1_state("a_delay", 1000.0)
        var gs: Node = pair[0]
        var plat: ControlledTimePlatform = pair[1]
        var prov := DelayedAdsProvider.new()
        gs.set_ads_provider(prov)
        gs.skip_tutorial()
        check(int(prov.interstitial_calls) == 0, "подготовка: провайдер ещё не запускался")
        var sig := _signal_counter(gs, "ads_changed")
        _gs_complete_orders(gs, 5)
        check(int(gs.orders.completed_count()) == 5, "подготовка: 5 заказов выполнены")
        check(int(prov.interstitial_calls) == 1, "(2): interstitial-запрос создан и запущен")
        var rid := String(gs.ads.active_request_id())
        check(rid != "", "(2): request_id выдан")
        check(String(gs.ads.active_request_kind()) == AdsService.KIND_INTERSTITIAL,
                        "(2): активен запрос interstitial")
        check(int(prov.shown_emitted) == 0, "(2): ad_shown ещё НЕ приходил (отложенное открытие)")
        # --- (3): до ad_shown ничего не зафиксировано
        var rev0 := int(gs.revision)
        var saves0 := int(gs.stats.total_saves)
        check(gs.ads.last_interstitial_unix == 0.0, "(3): до ad_shown last_interstitial_unix == 0")
        check(int(gs.ads.interstitials_shown) == 0, "(3): до ad_shown interstitials_shown == 0")
        check(int(sig["n"]) == 0, "(3): ads_changed показа ещё нет")
        # --- (4): перевод управляемого времени на 1100 (без ожидания)
        plat.server_time = 1100.0
        check(gs._now() == 1100.0, "(4): управляемое время переведено на 1100")
        check(gs.ads.last_interstitial_unix == 0.0, "(4): перевод времени сам ничего не фиксирует")
        # --- (5): ad_shown с правильным request_id -> timestamp РОВНО 1100
        prov.delayed_shown(rid)
        check(gs.ads.last_interstitial_unix == 1100.0,
                        "(5): timestamp фактического показа — 1100 (не 1000 времени запроса)")
        check(int(gs.ads.interstitials_shown) == 1, "(5): interstitials_shown == 1")
        check(int(sig["n"]) == 1, "(5): ровно один ads_changed")
        check(int(gs.revision) == rev0 + 1, "(5): ровно одна ревизия (сохранение показа)")
        check(int(gs.stats.total_saves) == saves0 + 1, "(5): ровно одно сохранение показа")
        # сохранение содержит timestamp фактического показа
        var p := _platform_for(String(gs.test_save_dir))
        var fdata: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var ads_b: Dictionary = fdata.get("ads", {})
        check(absf(float(ads_b.get("last_interstitial_unix", -1.0)) - 1100.0) < 0.001,
                        "(5): файл содержит last_interstitial_unix == 1100")
        check(int(ads_b.get("interstitials_shown", -1)) == 1,
                        "(5): файл содержит interstitials_shown == 1")
        # --- (7): повторный ad_shown того же request_id ничего не меняет
        prov.delayed_shown(rid)
        check(gs.ads.last_interstitial_unix == 1100.0, "(7): повторный ad_shown не меняет timestamp")
        check(int(gs.ads.interstitials_shown) == 1, "(7): повторный ad_shown не увеличивает счётчик")
        check(int(gs.revision) == rev0 + 1, "(7): дополнительных сохранений нет")
        check(int(gs.stats.total_saves) == saves0 + 1, "(7): дополнительных ревизий нет")
        check(int(sig["n"]) == 1, "(7): дополнительных сигналов нет")
        # ad_shown с чужим request_id игнорируется
        prov.delayed_shown("ads_foreign_request")
        check(gs.ads.last_interstitial_unix == 1100.0, "(7): ad_shown с чужим request_id игнорируется")
        check(int(gs.ads.interstitials_shown) == 1, "(7): чужой request_id не увеличивает счётчик")
        check(int(gs.stats.total_saves) == saves0 + 1, "(7): чужой request_id без сохранений")
        # --- (9): закрытие запроса; ad_shown со старым request_id игнорируется
        _close_delayed_interstitial(gs, prov)
        check(gs.ads.has_active_request() == false, "(9): запрос закрыт после показа")
        var rev9 := int(gs.revision)
        var saves9 := int(gs.stats.total_saves)
        prov.delayed_shown(rid)
        check(gs.ads.last_interstitial_unix == 1100.0, "(9): ad_shown после закрытия не меняет timestamp")
        check(int(gs.ads.interstitials_shown) == 1, "(9): ad_shown после закрытия не меняет счётчик")
        check(int(gs.revision) == rev9 and int(gs.stats.total_saves) == saves9,
                        "(9): ad_shown после закрытия без сохранений")
        # --- (6): timestamp переживает save/load
        var dir := String(gs.test_save_dir)
        gs.save_now()
        _drop_state(gs)
        var pair2 := _stage9_1_reload(dir, 1100.0)
        var gs2: Node = pair2[0]
        var plat2: ControlledTimePlatform = pair2[1]
        check(gs2.is_new_game == false, "подготовка: профиль перезагружен")
        check(gs2.ads.last_interstitial_unix == 1100.0, "(6): timestamp пережил save/load")
        check(int(gs2.ads.interstitials_shown) == 1, "(6): счётчик пережил save/load")
        check(gs2.ads.has_active_request() == false, "(6): активный запрос не восстановлен")
        # --- (8): границы cooldown: 1279 запрещено, 1280 разрешено
        check(gs2.ads.cooldown_passed(1279.0) == false, "(8): now=1279 — cooldown ещё не прошёл (179 сек)")
        check(gs2.ads.cooldown_passed(1280.0) == true, "(8): now=1280 — cooldown прошёл (ровно 180 сек)")
        check(absf(gs2.ads.seconds_until_interstitial_allowed(1279.0) - 1.0) < 0.001,
                        "(8): до разрешённого показа при 1279 осталась 1 секунда")
        # через полное решение GameState (провайдер доступен, заказ №5 кратен 5)
        var prov2 := DelayedAdsProvider.new()
        gs2.set_ads_provider(prov2)
        var d1279: Dictionary = gs2.can_show_interstitial_now()
        check(bool(d1279.get("ok", true)) == false and String(d1279.get("reason", "")) == "cooldown",
                        "(8): now=1279 -> показ запрещён, reason=cooldown")
        plat2.server_time = 1280.0
        var d1280: Dictionary = gs2.can_show_interstitial_now()
        check(bool(d1280.get("ok", false)) == true and String(d1280.get("reason", "")) == "allowed",
                        "(8): now=1280 -> cooldown пройден, показ разрешён")
        # --- (8): на подходящих заказах: 10-й при 1279 — нет, 15-й при 1280 — да
        plat2.server_time = 1279.0
        var rev8 := int(gs2.revision)
        _gs_complete_orders(gs2, 10)
        check(int(gs2.orders.completed_count()) == 10, "подготовка: 10-й заказ выполнен при now=1279")
        check(int(prov2.interstitial_calls) == 0, "(8): на 10-м заказе при 1279 показ запрещён (cooldown)")
        check(gs2.ads.last_interstitial_unix == 1100.0, "(8): timestamp не изменился при 1279")
        check(int(gs2.ads.interstitials_shown) == 1, "(8): счётчик не изменился при 1279")
        # ревизии: 5 сохранений заказов 6–10 + 2 ремонта-открытия wood
        # (remove_boxes, clean_floor перед story_07); показ рекламы при
        # 1279 не добавил НИ ОДНОЙ ревизии
        check(int(gs2.revision) == rev8 + 7, "(8): при 1279 нет сохранений показа (только заказы и ремонты)")
        plat2.server_time = 1280.0
        _gs_complete_orders(gs2, 15)
        check(int(prov2.interstitial_calls) == 1, "(8): на 15-м заказе при 1280 показ начался")
        check(String(gs2.ads.active_request_kind()) == AdsService.KIND_INTERSTITIAL,
                        "(8): активен interstitial-запрос (ad_shown ещё не пришёл)")
        check(gs2.ads.last_interstitial_unix == 1100.0,
                        "(8): до фактического открытия timestamp прежнего показа цел")
        # второй отложенный показ: фактическое открытие при now=1400
        plat2.server_time = 1400.0
        prov2.delayed_shown(String(gs2.ads.active_request_id()))
        check(gs2.ads.last_interstitial_unix == 1400.0,
                        "(8): второй отложенный показ зафиксирован фактическим временем 1400")
        check(int(gs2.ads.interstitials_shown) == 2, "(8): второй показ засчитан (счётчик 2)")
        _close_delayed_interstitial(gs2, prov2)
        check(gs2.ads.has_active_request() == false, "подготовка: второй запрос закрыт")
        _drop_state(gs2)


## Перезагрузка профиля с управляемым временем (возвращает [gs, платформа]).
func _stage9_1_reload(dir: String, at_time: float) -> Array:
        var plat := ControlledTimePlatform.new()
        plat.server_time = at_time
        var gs: Node = _make_state_platform(dir, false, plat)
        return [gs, plat]


# ---------------------------------------------------------------- B. Отказы до открытия

## Пункт 11: cancel/error/unavailable до фактического открытия не меняют
## timestamp и счётчик; после отказа следующий подходящий заказ штатно
## показывает рекламу с отложенным открытием.
func _test_b_failures_before_shown() -> void:
        _current = "stage91_b_failures"
        # --- cancel: показ отменён до фактического открытия
        var pair := _stage9_1_state("b_cancel", 1000.0)
        var gs: Node = pair[0]
        var prov := DelayedAdsProvider.new()
        prov.mode = "cancel"
        gs.set_ads_provider(prov)
        gs.skip_tutorial()
        var sig := _signal_counter(gs, "ads_changed")
        _gs_complete_orders(gs, 5)
        check(int(prov.interstitial_calls) == 1, "подготовка (cancel): провайдер запускался один раз")
        check(gs.ads.has_active_request() == false, "(11): cancel-запрос закрыт до открытия")
        check(gs.ads.last_interstitial_unix == 0.0, "(11): cancel не меняет timestamp (0)")
        check(int(gs.ads.interstitials_shown) == 0, "(11): cancel не увеличивает счётчик (0)")
        check(int(sig["n"]) == 0, "(11): cancel без ads_changed")
        # --- error: показ не начался
        prov.mode = "error"
        _gs_complete_orders(gs, 10)
        check(int(prov.interstitial_calls) == 2, "подготовка (error): вторая попытка была")
        check(gs.ads.has_active_request() == false, "(11): error-запрос снят")
        check(gs.ads.last_interstitial_unix == 0.0 and int(gs.ads.interstitials_shown) == 0,
                        "(11): error не меняет timestamp и счётчик")
        check(int(sig["n"]) == 0, "(11): error без ads_changed")
        # --- unavailable: провайдер недоступен, запусков нет
        prov.mode = "unavailable"
        _gs_complete_orders(gs, 15)
        check(int(prov.interstitial_calls) == 2, "(11): unavailable — провайдер не запускался")
        check(gs.ads.last_interstitial_unix == 0.0 and int(gs.ads.interstitials_shown) == 0,
                        "(11): unavailable не меняет timestamp и счётчик")
        var d15: Dictionary = gs.can_show_interstitial_now()
        check(bool(d15.get("ok", true)) == false and String(d15.get("reason", "")) == "unavailable",
                        "(11): решение на 15-м заказе — unavailable")
        check(int(sig["n"]) == 0, "(11): unavailable без ads_changed")
        # --- после отказов игра продолжает показывать рекламу штатно
        prov.mode = ""
        (pair[1] as ControlledTimePlatform).server_time = 1200.0
        _gs_complete_orders(gs, 20)
        check(int(prov.interstitial_calls) == 3, "подготовка: 20-й заказ запустил показ после отказов")
        var rid_b := String(gs.ads.active_request_id())
        check(String(gs.ads.active_request_kind()) == AdsService.KIND_INTERSTITIAL,
                        "подготовка: активен interstitial-запрос")
        (pair[1] as ControlledTimePlatform).server_time = 1330.0
        prov.delayed_shown(rid_b)
        check(gs.ads.last_interstitial_unix == 1330.0,
                        "(11): после отказов показ зафиксирован фактическим временем 1330")
        check(int(gs.ads.interstitials_shown) == 1, "(11): после отказов счётчик ровно 1")
        _close_delayed_interstitial(gs, prov)
        _drop_state(gs)


# ---------------------------------------------------------------- C. Немедленный ad_shown

## Пункт 12: при немедленном (синхронном) ad_shown внутри
## show_interstitial поведение остаётся корректным: timestamp равен
## текущему _now() в этот момент.
func _test_c_immediate_shown() -> void:
        _current = "stage91_c_immediate"
        var pair := _stage9_1_state("c_immediate", 2000.0)
        var gs: Node = pair[0]
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS)
        gs.set_ads_provider(mock)
        gs.skip_tutorial()
        var sig := _signal_counter(gs, "ads_changed")
        var rev0 := int(gs.revision)
        _gs_complete_orders(gs, 5)
        check(int(mock.interstitial_calls) == 1, "подготовка: синхронный показ запущен на 5-м заказе")
        check(gs.ads.has_active_request() == true, "подготовка: запрос активен (экран показан)")
        # немедленный ad_shown: timestamp — текущее _now() (2000), не время заказа
        check(gs.ads.last_interstitial_unix == 2000.0,
                        "(12): немедленный ad_shown фиксирует текущее _now() == 2000")
        check(int(gs.ads.interstitials_shown) == 1, "(12): показ засчитан ровно один раз")
        check(int(sig["n"]) == 1, "(12): один ads_changed")
        # ревизии: 5 сохранений заказов 1–5 + ровно одно сохранение показа
        check(int(gs.revision) == rev0 + 6, "(12): 5 сохранений заказов + ровно одно сохранение показа")
        check(gs.ads.cooldown_passed(2179.0) == false, "(12): cooldown отсчитывается от 2000")
        check(gs.ads.cooldown_passed(2180.0) == true, "(12): 180 секунд от фактического показа")
        _close_active_interstitial(gs, mock)
        check(gs.ads.has_active_request() == false, "(12): запрос закрыт")
        check(gs.ads.last_interstitial_unix == 2000.0, "(12): закрытие не меняет timestamp")
        _drop_state(gs)


# ---------------------------------------------------------------- D. Rewarded без регрессий

## Пункт 10 и rewarded-регрессии: ad_shown во время rewarded-запроса не
## создаёт interstitial-статистику; success — ровно +50; double/stale/
## late — без повторной награды; cancel/error/unavailable — 0.
func _test_d_rewarded_regressions() -> void:
        _current = "stage91_d_rewarded"
        var pair := _stage9_1_state("d_rewarded", 3000.0)
        var gs: Node = pair[0]
        var prov := DelayedAdsProvider.new()
        gs.set_ads_provider(prov)
        var coins0 := int(gs.player.coins)
        var rev0 := int(gs.revision)
        var sig := _signal_counter(gs, "ads_changed")
        # --- success: ровно +50 монет, один счётчик, одно сохранение
        var r1: Dictionary = gs.show_rewarded()
        check(bool(r1.get("ok", false)), "подготовка: rewarded-показ запущен")
        var rid1 := String(r1.get("request_id", ""))
        prov.ad_rewarded.emit(rid1)
        prov.ad_closed.emit(rid1, AdsProvider.RESULT_COMPLETED)
        check(int(gs.player.coins) == coins0 + 50, "rewarded: success — ровно +50 монет")
        check(int(gs.ads.rewarded_completed) == 1, "rewarded: rewarded_completed == 1")
        check(int(gs.ads.interstitials_shown) == 0, "rewarded: interstitial-статистика не тронута")
        check(int(sig["n"]) == 1, "rewarded: один ads_changed")
        check(int(gs.revision) == rev0 + 1, "rewarded: ровно одно сохранение")
        # --- double callback: вторая награда не выдаётся
        var r2: Dictionary = gs.show_rewarded()
        var rid2 := String(r2.get("request_id", ""))
        prov.ad_rewarded.emit(rid2)
        prov.ad_rewarded.emit(rid2)  # дубль того же запроса
        prov.ad_closed.emit(rid2, AdsProvider.RESULT_COMPLETED)
        check(int(gs.player.coins) == coins0 + 100, "rewarded: double callback — одна награда (+100 за два показа)")
        check(int(gs.ads.rewarded_completed) == 2, "rewarded: rewarded_completed == 2 (не 3)")
        # --- (10): ad_shown во время rewarded-запроса не создаёт
        # interstitial-статистику (в т.ч. с request_id rewarded-запроса)
        var r3: Dictionary = gs.show_rewarded()
        var rid3 := String(r3.get("request_id", ""))
        check(String(gs.ads.active_request_kind()) == AdsService.KIND_REWARDED,
                        "(10): активен rewarded-запрос")
        var rev3 := int(gs.revision)
        prov.delayed_shown(rid3)
        prov.delayed_shown("ads_foreign_interstitial")
        check(gs.ads.last_interstitial_unix == 0.0,
                        "(10): ad_shown во время rewarded не создаёт timestamp (0)")
        check(int(gs.ads.interstitials_shown) == 0,
                        "(10): ad_shown во время rewarded не создаёт interstitial-статистику")
        check(int(gs.revision) == rev3, "(10): ad_shown rewarded-запроса без сохранений")
        prov.ad_rewarded.emit(rid3)
        prov.ad_closed.emit(rid3, AdsProvider.RESULT_COMPLETED)
        check(int(gs.player.coins) == coins0 + 150, "(10): rewarded завершён наградой (+150 всего)")
        check(int(gs.ads.rewarded_completed) == 3, "(10): rewarded_completed == 3")
        check(gs.ads.last_interstitial_unix == 0.0 and int(gs.ads.interstitials_shown) == 0,
                        "(10): interstitial-статистика по-прежнему пуста")
        # --- cancel: без награды
        var r4: Dictionary = gs.show_rewarded()
        prov.ad_closed.emit(String(r4.get("request_id", "")), AdsProvider.RESULT_CANCELLED)
        check(int(gs.player.coins) == coins0 + 150, "rewarded: cancel — 0 монет")
        check(int(gs.ads.rewarded_completed) == 3, "rewarded: cancel не увеличивает счётчик")
        # --- error: показ не начался
        prov.mode = "error"
        var r5: Dictionary = gs.show_rewarded()
        check(bool(r5.get("ok", true)) == false and String(r5.get("reason", "")) == "error",
                        "rewarded: error-запуск неуспешен")
        check(int(gs.player.coins) == coins0 + 150, "rewarded: error — 0 монет")
        # --- unavailable: провайдер недоступен
        prov.mode = "unavailable"
        var r6: Dictionary = gs.show_rewarded()
        check(bool(r6.get("ok", true)) == false and String(r6.get("reason", "")) == "unavailable",
                        "rewarded: unavailable-запуск неуспешен")
        check(int(gs.player.coins) == coins0 + 150, "rewarded: unavailable — 0 монет")
        # --- stale/late callbacks: без повторной награды
        prov.mode = ""
        prov.ad_rewarded.emit(rid1)
        prov.ad_rewarded.emit("ads_never_existed")
        prov.ad_closed.emit(rid1, AdsProvider.RESULT_COMPLETED)
        prov.ad_rewarded.emit(rid2)
        check(int(gs.player.coins) == coins0 + 150, "rewarded: stale/late callbacks — без повторной награды")
        check(int(gs.ads.rewarded_completed) == 3, "rewarded: счётчик не вырос от поздних callback'ов")
        check(gs.ads.has_active_request() == false, "rewarded: поздний callback не занял слот")
        check(gs.ads.last_interstitial_unix == 0.0 and int(gs.ads.interstitials_shown) == 0,
                        "rewarded: interstitial-статистика не изменилась за всю группу")
        _drop_state(gs)


# ---------------------------------------------------------------- E. Сохранения

## Пункты 13–14: повторный save/load не меняет timestamp и счётчики;
## восстановление ads из main, backup и temp с timestamp отложенного
## показа (1000 -> 1100) продолжает работать.
func _test_e_save_restore() -> void:
        _current = "stage91_e_saves"
        # подготовка: отложенный показ, зафиксированный временем 1100
        var pair := _stage9_1_state("e_saves", 1000.0)
        var gs: Node = pair[0]
        var prov := DelayedAdsProvider.new()
        gs.set_ads_provider(prov)
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        var rid := String(gs.ads.active_request_id())
        (pair[1] as ControlledTimePlatform).server_time = 1100.0
        prov.delayed_shown(rid)
        check(gs.ads.last_interstitial_unix == 1100.0, "подготовка: timestamp фактического показа 1100")
        _close_delayed_interstitial(gs, prov)
        var dir := String(gs.test_save_dir)
        var p := _platform_for(dir)
        gs.save_now()
        _drop_state(gs)
        # --- (13): повторный save/load не меняет timestamp и счётчики
        var pair2 := _stage9_1_reload(dir, 1100.0)
        var gs2: Node = pair2[0]
        check(gs2.ads.last_interstitial_unix == 1100.0, "(13): первый save/load — timestamp 1100")
        check(int(gs2.ads.interstitials_shown) == 1, "(13): первый save/load — счётчик 1")
        gs2.save_now()
        _drop_state(gs2)
        var pair3 := _stage9_1_reload(dir, 1100.0)
        var gs3: Node = pair3[0]
        check(gs3.ads.last_interstitial_unix == 1100.0, "(13): повторный save/load — timestamp не изменился")
        check(int(gs3.ads.interstitials_shown) == 1, "(13): повторный save/load — счётчик не изменился")
        check(int(gs3.ads.rewarded_completed) == 0, "(13): rewarded-статистика не изменилась")
        gs3.save_now()
        _drop_state(gs3)
        # --- (14): backup восстанавливает ads с timestamp отложенного показа
        check(p.save_file_exists(SaveService.FILE_BACKUP), "подготовка: backup существует")
        check(p.write_save_file(SaveService.FILE_MAIN, "not json {"), "(14): main повреждён")
        var pair4 := _stage9_1_reload(dir, 1100.0)
        var gs4: Node = pair4[0]
        check(gs4.is_new_game == false, "(14): профиль восстановился из backup")
        check(gs4.ads.last_interstitial_unix == 1100.0, "(14): backup восстановил timestamp 1100")
        check(int(gs4.ads.interstitials_shown) == 1, "(14): backup восстановил счётчик")
        _drop_state(gs4)
        # --- (14): temp восстанавливает ads (main и backup повреждены)
        check(p.copy_save_file(SaveService.FILE_MAIN, SaveService.FILE_TEMP),
                        "подготовка: temp создан из main")
        check(p.write_save_file(SaveService.FILE_MAIN, "broken {"), "(14): main повреждён")
        check(_write_json(p, SaveService.FILE_BACKUP, {"bad": 1}), "(14): backup повреждён")
        var pair5 := _stage9_1_reload(dir, 1100.0)
        var gs5: Node = pair5[0]
        check(gs5.is_new_game == false, "(14): профиль восстановился из temp")
        check(gs5.ads.last_interstitial_unix == 1100.0, "(14): temp восстановил timestamp 1100")
        check(int(gs5.ads.interstitials_shown) == 1, "(14): temp восстановил счётчик")
        _drop_state(gs5)


# ---------------------------------------------------------------- F. Сюжетный путь

## Полный сюжетный путь с NullAdsProvider: 30 заказов, 10 ремонтов,
## 6555 монет, 1529 опыта, 10 звёзд заработано и 10 потрачено, ни
## одного рекламного показа; замороженные константы этапа 9.
func _test_f_story_path() -> void:
        _current = "stage91_f_story"
        _dir_counter += 1
        var dir := "user://stage91_story_%d" % (_dir_counter + STAGE91_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        check(gs.ads.provider is NullAdsProvider, "подготовка: production-провайдер — NullAdsProvider")
        gs.skip_tutorial()
        var acc := {"earned": 0, "spent": 0}
        # 30 заказов штатным путём (ремонты-открытия цепочек — как в этапе 4)
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var order: OrderDefinition = gs.registry.get_order(oid)
                if order == null:
                        check(false, "сюжет: заказ %s не найден" % oid)
                        return
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _story_repair(gs, "repair_walls", acc)
                        _story_repair(gs, "repair_window", acc)
                if not _place_requirements(gs, order):
                        check(false, "сюжет: нет клеток для %s" % oid)
                        return
                var res: Dictionary = gs.fulfill_order(oid)
                if not bool(res.ok):
                        check(false, "сюжет: %s не выполнен (%s)" % [oid, String(res.get("reason", ""))])
                        return
                acc["earned"] += int((res.get("reward", {}) as Dictionary).get("stars", 0))
        # оставшиеся ремонты — до полного завершения комнаты
        for _i in range(gs.registry.repairs.size()):
                var rid := String(gs.room.current_repair_id())
                if rid == "":
                        break
                var can: Dictionary = gs.room.can_repair(rid, gs.orders.completed, gs.player.stars)
                if not bool(can.ok):
                        break
                if not _story_repair(gs, rid, acc):
                        break
        # итоги пути
        check(int(gs.orders.completed_count()) == 30, "сюжет: 30 заказов выполнены")
        check(int(gs.room.completed_count()) == 10, "сюжет: 10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "сюжет: ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "сюжет: ровно 1529 опыта (%d)" % int(gs.player.xp))
        check(int(acc["earned"]) == 10, "сюжет: ровно 10 звёзд заработано")
        check(int(acc["spent"]) == 10, "сюжет: ровно 10 звёзд потрачено на ремонты")
        check(int(gs.player.stars) == 0, "сюжет: звёзды списаны ремонтами полностью")
        check(int(gs.ads.interstitials_shown) == 0 and gs.ads.last_interstitial_unix == 0.0,
                        "сюжет: ни одного рекламного показа за весь путь")
        check(int(gs.ads.rewarded_completed) == 0, "сюжет: rewarded не выполнялись")
        # замороженные константы (этап 9.1 ничего не менял)
        check(GameState.REWARDED_COINS == 50, "константы: награда rewarded — 50")
        check(GameState.INTERSTITIAL_ORDER_STEP == 5, "константы: interstitial — каждый 5-й заказ")
        check(AdsService.INTERSTITIAL_COOLDOWN_SEC == 180.0, "константы: cooldown — 180 сек")
        check(GameState.SCHEMA_VERSION == 8 and SaveService.SCHEMA_VERSION_MAX == 8,
                        "константы: схема сохранения — 8")
        check(GameState.APP_VERSION == "0.12.0", "константы: версия приложения — 0.12.0 (этап 12)")
        _drop_state(gs)


## Штатный ремонт с учётом потраченных звёзд (для сюжетного пути).
## Возвращает успех ремонта.
func _story_repair(gs: Node, repair_id: String, acc: Dictionary) -> bool:
        if gs.room.is_repair_completed(repair_id):
                return true
        var rr: Dictionary = gs.try_repair(repair_id)
        var ok := bool(rr.ok)
        check(ok, "сюжет: ремонт %s %s" % [repair_id,
                        "выполнен штатно" if ok else "не выполнен (" + String(rr.get("reason", "")) + ")"])
        if ok:
                acc["spent"] += int(rr.get("stars_spent", 0))
        return ok
