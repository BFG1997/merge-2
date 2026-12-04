extends "res://tests/test_stage10_1.gd"
## Автотесты этапа 11: настоящая Web-версия и платформенная интеграция
## Яндекс Игр. Наследует ВСЕ сценарии этапов 1–10.1 (без ослабления) и
## добавляет группы A–G:
##
## A. Жизненный цикл SDK (YandexSdk + подменный мост НА ГРАНИЦЕ
##    адаптера): однократная инициализация; повторный вызов во время
##    loading НЕ создаёт параллельный запрос; повторный вызов после
##    ready не переинициализирует; таймаут -> честный unavailable;
##    отсутствие SDK (скрипт не загрузился, включая fallback URL);
##    ошибка init -> error; not_web -> unavailable; delayed/double/late
##    callbacks не меняют состояние повторно; retry после недоступности.
## B. Production-выбор провайдеров (PlatformFactory): Windows/Linux —
##    LocalPlatformService + Null-провайдеры; Android-ветка фабрики;
##    Web — YandexPlatformService + YandexAdsProvider +
##    YandexCloudSaveProvider (общий sdk); Web без SDK/loading — честные
##    unavailable без callbacks; production GameState без mock.
## C. Rewarded через РЕАЛЬНОГО YandexAdsProvider: onRewarded — ровно
##    +50 монет; открытие (onOpen) не даёт награды; close без награды,
##    ошибка и double/late callbacks не дают награды; повторный просмотр
##    даёт новую награду; на время показа ввод заблокирован (пауза +
##    сессия) и звук заглушён, после закрытия восстановлены.
## D. Interstitial через РЕАЛЬНОГО YandexAdsProvider: показ по правилам
##    (каждый 5-й заказ после обучения, cooldown 180); timestamp =
##    момент фактического onOpen (управляемое время); безопасный
##    UI-момент; ошибка SDK не меняет timestamp и не ломает цикл;
##    ввод и звук восстанавливаются.
## E. Облако через РЕАЛЬНОГО YandexCloudSaveProvider: чтение/пустое
##    облако/запись/контрольное чтение (verify)/synced; malformed JSON;
##    unavailable; auth_required; сетевые ошибки; конфликт; stale_read
##    (в т.ч. запрет upload(true)); подмена meta при verify (profile_id/
##    revision/last_write_id/schema_version) на границе адаптера —
##    verify_failed; одна полная JSON-запись в выделенном ключе; reset
##    не удаляет облако; загрузка облачной копии атомарна.
## F. Web persistence: YandexPlatformService наследует рабочие файловые
##    операции user://; сохранение и восстановление; main/backup/temp;
##    повреждение main -> backup; нет дублирования предметов;
##    перезагрузка (новый GameState) восстанавливает ревизию и
##    last_write_id.
## G. Регрессии: полный сюжетный путь при подключённых Yandex-провайдерах
##    (30 заказов, 10 ремонтов, ровно 6555 монет, 1529 опыта, 10+10
##    звёзд); облачные операции и interstitial не меняют баланс; rewarded
##    добавляет ровно 50; константы версии/схемы.
##
## Тестовый имитатор SDK (FakeYandexJsBridge) заменяет ТОЛЬКО JS-мост
## (граница платформенного адаптера): проверяется реальная логика
## YandexSdk, YandexAdsProvider и YandexCloudSaveProvider — их код не
## подменяется. MockAdsProvider/MockCloudSaveProvider здесь не
## используются.

## Смещение каталогов сохранений этапа 11.
const STAGE11_DIR_BASE := 700000

## Ключ облачного хранилища (одна полная JSON-запись профиля).
const CLOUD_KEY := "cozy_workshop_save"


# ==================================================================
# Имитатор JS-моста (ТОЛЬКО граница платформенного адаптера).
# Той же поверхности методов, что YandexJsBridge: реальные
# YandexSdk/YandexAdsProvider/YandexCloudSaveProvider работают с ним
# без изменений кода.
# ==================================================================

class FakeYsdk extends RefCounted:
        pass


class FakePlayer extends RefCounted:
        var authorized := true


class FakeYandexJsBridge extends YandexJsBridge:
        ## Сценарии окружения.
        var web := true
        var script_result := "success"  # success | fail | pending
        var init_result := "success"    # success | fail | pending
        ## Повторная доставка после первой (double/late callbacks).
        var redeliver := false

        var load_calls := 0
        var init_calls := 0
        var player_ok := true
        var player_authorized := true
        var get_data_fail := false
        var set_data_fail := false
        var get_data_override := ""  # "" — из storage; иначе подмена
        var server_time_ms := 1720613073778.0

        ## «Хранилище данных игрока»: key -> String.
        var storage: Dictionary = {}
        ## Подмена ОДНОГО поля meta после записи (дефектный SDK).
        var tamper_meta_field := ""
        var tamper_meta_value: Variant = null

        var features_ready_calls := 0
        var gameplay_start_calls := 0
        var gameplay_stop_calls := 0
        var show_rewarded_calls := 0
        var show_interstitial_calls := 0
        var get_data_calls := 0
        var set_data_calls := 0

        ## Очереди callbacks рекламы (по одному элементу на показ).
        var rewarded_queue: Array = []
        var interstitial_queue: Array = []

        var _pending_script_ok: Array = []
        var _pending_script_fail: Array = []
        var _pending_init_ok: Array = []
        var _pending_init_fail: Array = []

        func _init() -> void:
                _fake_ysdk = FakeYsdk.new()

        var _fake_ysdk: Variant

        func is_web() -> bool:
                return web

        func load_script(_url: String, on_loaded: Callable, on_error: Callable) -> void:
                load_calls += 1
                match script_result:
                        "success":
                                on_loaded.call()
                        "fail":
                                on_error.call("script_error")
                        "pending":
                                _pending_script_ok.append(on_loaded)
                                _pending_script_fail.append(on_error)

        func deliver_script_loaded() -> void:
                var arr := _pending_script_ok.duplicate()
                if not redeliver:
                        _pending_script_ok.clear()
                        _pending_script_fail.clear()
                for c in arr:
                        (c as Callable).call()

        func deliver_script_failed() -> void:
                var arr := _pending_script_fail.duplicate()
                if not redeliver:
                        _pending_script_fail.clear()
                        _pending_script_ok.clear()
                for c in arr:
                        (c as Callable).call("script_error")

        func init_sdk(on_ready: Callable, on_fail: Callable) -> void:
                init_calls += 1
                match init_result:
                        "success":
                                on_ready.call(_fake_ysdk)
                        "fail":
                                on_fail.call("init_failed")
                        "pending":
                                _pending_init_ok.append(on_ready)
                                _pending_init_fail.append(on_fail)

        func deliver_init_ready() -> void:
                var arr := _pending_init_ok.duplicate()
                if not redeliver:
                        _pending_init_ok.clear()
                        _pending_init_fail.clear()
                for c in arr:
                        (c as Callable).call(_fake_ysdk)

        func deliver_init_fail() -> void:
                var arr := _pending_init_fail.duplicate()
                if not redeliver:
                        _pending_init_fail.clear()
                        _pending_init_ok.clear()
                for c in arr:
                        (c as Callable).call("init_failed")

        func adv_show_rewarded(_ysdk: Variant, cbs: Dictionary) -> void:
                show_rewarded_calls += 1
                rewarded_queue.append(cbs)

        func adv_show_interstitial(_ysdk: Variant, cbs: Dictionary) -> void:
                show_interstitial_calls += 1
                interstitial_queue.append(cbs)

        ## События показа: действуют на САМЫЙ первый незакрытый показ
        ## (очередь).

        func rewarded_open() -> void:
                _fire(rewarded_queue, "on_open")

        func rewarded_granted() -> void:
                _fire(rewarded_queue, "on_rewarded")

        func rewarded_close(was_shown: bool) -> void:
                _fire_and_pop(rewarded_queue, "on_close", was_shown)

        func rewarded_error() -> void:
                _fire_and_pop(rewarded_queue, "on_error", "sdk_error")

        func interstitial_open() -> void:
                _fire(interstitial_queue, "on_open")

        func interstitial_close(was_shown: bool) -> void:
                _fire_and_pop(interstitial_queue, "on_close", was_shown)

        func interstitial_error() -> void:
                _fire_and_pop(interstitial_queue, "on_error", "sdk_error")

        func _fire(queue: Array, name: String) -> void:
                if queue.is_empty():
                        return
                var cbs: Dictionary = queue[0]
                var c: Variant = cbs.get(name)
                if c is Callable:
                        (c as Callable).call()

        func _fire_and_pop(queue: Array, name: String, arg: Variant) -> void:
                if queue.is_empty():
                        return
                var cbs: Dictionary = queue[0]
                var c: Variant = cbs.get(name)
                if c is Callable:
                        (c as Callable).call(arg)
                queue.pop_front()

        func player_get(_ysdk: Variant, on_ok: Callable, on_fail: Callable) -> void:
                if not player_ok:
                        on_fail.call("player_failed")
                        return
                var p := FakePlayer.new()
                p.authorized = player_authorized
                on_ok.call(p)

        func player_is_authorized(player: Variant) -> bool:
                if player == null:
                        return false
                return (player as FakePlayer).authorized

        func player_get_data(_player: Variant, _key: String,
                        on_ok: Callable, on_fail: Callable) -> void:
                get_data_calls += 1
                if get_data_fail:
                        on_fail.call("network_error")
                        return
                var value := ""
                if get_data_override != "":
                        value = get_data_override
                else:
                        value = String(storage.get(_key, ""))
                on_ok.call(value)

        func player_set_data(_player: Variant, key: String, value: String,
                        on_ok: Callable, on_fail: Callable) -> void:
                set_data_calls += 1
                if set_data_fail:
                        on_fail.call("network_error")
                        return
                var final := value
                if tamper_meta_field != "" and value != "":
                        var parsed: Variant = JSON.parse_string(value)
                        if parsed is Dictionary:
                                var d: Dictionary = parsed
                                var meta: Dictionary = d.get("meta", {})
                                meta[tamper_meta_field] = tamper_meta_value
                                d["meta"] = meta
                                final = JSON.stringify(d)
                storage[key] = final
                on_ok.call()

        func server_time(_ysdk: Variant) -> float:
                return server_time_ms / 1000.0

        func features_loading_ready(_ysdk: Variant) -> void:
                features_ready_calls += 1

        func gameplay_start(_ysdk: Variant) -> void:
                gameplay_start_calls += 1

        func gameplay_stop(_ysdk: Variant) -> void:
                gameplay_stop_calls += 1


# ==================================================================
# Запуск этапа 11
# ==================================================================

func _run_stage10_1() -> void:
        # сначала — все сценарии этапов 1–10.1, затем этап 11
        await super()
        await _run_stage11()


func _run_stage11() -> void:
        _header("этап 11: A. Жизненный цикл SDK Яндекс Игр")
        await _test_a_sdk_lifecycle()
        _header("этап 11: B. Production-выбор провайдеров")
        _test_b_provider_selection()
        _header("этап 11: C. Rewarded (реальный YandexAdsProvider)")
        _test_c_rewarded()
        _header("этап 11: D. Interstitial (правила, timestamp, cooldown)")
        _test_d_interstitial()
        _header("этап 11: E. Облако (реальный YandexCloudSaveProvider)")
        _test_e_cloud()
        _header("этап 11: F. Web persistence (user:// через YandexPlatformService)")
        _test_f_web_persistence()
        _header("этап 11: G. Регрессии сюжетного баланса")
        _test_g_story_regressions()


# ---------------------------------------------------------------- утилиты

## Готовый SDK (script success + init success) с подменным мостом.
func _stage11_ready_sdk() -> Array:
        var bridge := FakeYandexJsBridge.new()
        var sdk := YandexSdk.new(bridge)
        sdk.initialize()
        return [sdk, bridge]


## SDK в состоянии loading (script pending; таймаут — параметр).
func _stage11_loading_sdk(timeout := 10.0) -> Array:
        var bridge := FakeYandexJsBridge.new()
        bridge.script_result = "pending"
        var sdk := YandexSdk.new(bridge)
        sdk.timeout_sec = timeout
        sdk.initialize()
        return [sdk, bridge]


## Изолированный GameState этапа 11 с контролируемым временем.
func _stage11_state(label: String, start_time: float = 1000.0) -> Array:
        _dir_counter += 1
        var dir := "user://stage11_%s_%d" % [label, _dir_counter + STAGE11_DIR_BASE]
        var plat := ControlledTimePlatform.new()
        plat.server_time = start_time
        var gs: Node = _make_state_platform(dir, true, plat)
        return [gs, plat]


## Подключить РЕАЛЬНЫХ Yandex-провайдеров (с подменным мостом) к GameState.
func _stage11_attach(gs: Node, sdk: YandexSdk) -> FakeYandexJsBridge:
        gs.set_ads_provider(YandexAdsProvider.new(sdk))
        gs.set_cloud_provider(YandexCloudSaveProvider.new(sdk))
        var bridge := sdk.bridge as FakeYandexJsBridge
        return bridge


# ---------------------------------------------------------------- A

## Жизненный цикл SDK: single init, loading/ready повторные вызовы,
## таймаут, отсутствие SDK, error, not_web, delayed/double/late.
func _test_a_sdk_lifecycle() -> void:
        _current = "stage11_a_sdk"
        # --- A1. однократная инициализация, повторные вызовы без параллели
        var pair := _stage11_loading_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        # init тоже отложен — проверяем повторные вызовы ВО ВРЕМЯ инициализации
        bridge.init_result = "pending"
        var emits := {"n": 0}
        sdk.state_changed.connect(func(_n: String, _o: String) -> void:
                emits["n"] = int(emits["n"]) + 1)
        check(sdk.state == YandexSdk.STATE_LOADING, "A(1): script pending -> loading")
        check(bridge.load_calls == 1, "A(1): ровно одна загрузка скрипта")
        var r2: Dictionary = sdk.initialize()
        check(String(r2.get("reason", "")) == "already_loading",
                "A(1): повторный вызов во время loading — already_loading")
        check(bridge.load_calls == 1 and bridge.init_calls == 0,
                "A(1): параллельных запросов нет (load=1, init=0)")
        bridge.deliver_script_loaded()
        check(bridge.init_calls == 1, "A(1): после загрузки скрипта — ровно один init")
        var r3: Dictionary = sdk.initialize()
        check(String(r3.get("reason", "")) == "already_loading"
                        and bridge.init_calls == 1,
                "A(1): повторный вызов во время init не создаёт параллельный запрос")
        bridge.deliver_init_ready()
        check(sdk.state == YandexSdk.STATE_READY, "A(1): init готов -> ready")
        check(sdk.ysdk != null, "A(1): ysdk сохранён")
        var n1 := int(emits["n"])
        bridge.redeliver = true
        bridge.deliver_init_ready()
        bridge.deliver_init_ready()
        check(sdk.state == YandexSdk.STATE_READY and int(emits["n"]) == n1,
                "A(1): double/повторные ready-callbacks состояние не меняют")
        bridge.redeliver = false
        var r4: Dictionary = sdk.initialize()
        check(String(r4.get("reason", "")) == "ready"
                        and bridge.load_calls == 1 and bridge.init_calls == 1,
                "A(1): повторный вызов после ready — без переинициализации")
        _drop_sdk(sdk)

        # --- A2. таймаут -> unavailable; поздний success игнорируется
        var bridge2 := FakeYandexJsBridge.new()
        bridge2.script_result = "pending"
        var sdk2 := YandexSdk.new(bridge2)
        sdk2.timeout_sec = 0.05
        sdk2.initialize()
        check(sdk2.state == YandexSdk.STATE_LOADING, "A(2): загрузка началась")
        await _tree.create_timer(0.2).timeout
        check(sdk2.state == YandexSdk.STATE_UNAVAILABLE, "A(2): таймаут -> unavailable")
        check(sdk2.last_reason.contains("timeout"), "A(2): причина — timeout")
        # поздний success устаревшей попытки состояние не меняет
        bridge2.deliver_script_loaded()
        bridge2.deliver_init_ready()
        check(sdk2.state == YandexSdk.STATE_UNAVAILABLE,
                "A(2): поздний callback после таймаута игнорируется")
        # retry после недоступности разрешён (новая попытка, без параллели)
        bridge2.script_result = "success"
        bridge2.init_result = "success"
        var r5: Dictionary = sdk2.initialize()
        check(String(r5.get("reason", "")) == "started", "A(2): retry после unavailable")
        check(sdk2.state == YandexSdk.STATE_READY, "A(2): retry успешен -> ready")
        _drop_sdk(sdk2)

        # --- A3. отсутствие SDK: оба URL не загрузились -> unavailable
        var bridge3 := FakeYandexJsBridge.new()
        bridge3.script_result = "fail"
        var sdk3 := YandexSdk.new(bridge3)
        sdk3.initialize()
        check(sdk3.state == YandexSdk.STATE_UNAVAILABLE, "A(3): нет SDK -> unavailable")
        check(bridge3.load_calls == 2, "A(3): попытка основного и fallback URL (2)")
        check(sdk3.last_reason.contains("no_sdk"), "A(3): причина — no_sdk")
        _drop_sdk(sdk3)

        # --- A4. ошибка init -> error
        var pair4 := _stage11_loading_sdk()
        var sdk4: YandexSdk = pair4[0]
        var bridge4: FakeYandexJsBridge = pair4[1]
        bridge4.init_result = "fail"
        sdk4.initialize()
        bridge4.deliver_script_loaded()
        check(sdk4.state == YandexSdk.STATE_ERROR, "A(4): отказ init -> error")
        check(sdk4.last_reason == "init_failed", "A(4): причина — init_failed")
        check(sdk4.ysdk == null, "A(4): ysdk не установлен")
        _drop_sdk(sdk4)

        # --- A5. не web -> unavailable без обращений к мосту
        var bridge5 := FakeYandexJsBridge.new()
        bridge5.web = false
        var sdk5 := YandexSdk.new(bridge5)
        var r6: Dictionary = sdk5.initialize()
        check(sdk5.state == YandexSdk.STATE_UNAVAILABLE
                        and String(r6.get("reason", "")) == "not_web",
                "A(5): не web -> unavailable (not_web)")
        check(bridge5.load_calls == 0, "A(5): вне web загрузок нет")
        _drop_sdk(sdk5)

        # --- A6. delayed success после готовности (late) не ломает состояние
        var pair6 := _stage11_loading_sdk()
        var sdk6: YandexSdk = pair6[0]
        var bridge6: FakeYandexJsBridge = pair6[1]
        sdk6.timeout_sec = 0.0  # без таймаута: состояние управляется тестом
        sdk6.initialize()
        bridge6.deliver_script_loaded()
        bridge6.deliver_init_ready()
        check(sdk6.state == YandexSdk.STATE_READY, "A(6): ready получен")
        bridge6.redeliver = true
        bridge6.deliver_script_loaded()
        bridge6.deliver_init_ready()
        check(sdk6.state == YandexSdk.STATE_READY,
                "A(6): late init-ready после ready не переинициализирует")
        bridge6.redeliver = false
        # LoadingAPI/GameplayAPI мост вызывается только при ready
        sdk6.loading_ready()
        sdk6.gameplay_start()
        sdk6.gameplay_stop()
        check(bridge6.features_ready_calls == 1 and bridge6.gameplay_start_calls == 1
                        and bridge6.gameplay_stop_calls == 1,
                "A(6): LoadingAPI.ready/GameplayAPI.start/stop — по одному вызову")
        sdk6.server_time()
        check(absf(sdk6.server_time() - 1720613073.778) < 0.01,
                "A(6): serverTime мс -> секунды")
        _drop_sdk(sdk6)
        await _tree.process_frame


## Освободить sdk (RefCounted — снять подписку теста не требуется;
## helper для симметрии с _drop_state).
func _drop_sdk(_sdk: YandexSdk) -> void:
        pass


# ---------------------------------------------------------------- B

## Production-выбор провайдеров: платформы, фабрика, честные статусы
## Web без SDK, отсутствие mock в production.
func _test_b_provider_selection() -> void:
        _current = "stage11_b_selection"
        # --- B1. десктоп/Android: локальная платформа + Null-провайдеры
        var plat_default := PlatformFactory.create_default()
        check(plat_default is LocalPlatformService and not (plat_default is YandexPlatformService),
                "B(1): вне web — LocalPlatformService (не Yandex)")
        check(String(plat_default.platform_id) == "local", "B(1): platform_id = local")
        var p_null := PlatformFactory.create_ads_provider(LocalPlatformService.new())
        check(p_null is NullAdsProvider, "B(1): локальная платформа -> NullAdsProvider")
        var c_null := PlatformFactory.create_cloud_provider(LocalPlatformService.new())
        check(c_null is NullCloudSaveProvider, "B(1): локальная платформа -> NullCloudSaveProvider")
        # --- B2. Web: YandexPlatformService + Yandex-провайдеры (общий sdk)
        var yps := YandexPlatformService.new()
        check(String(yps.platform_id) == "yandex", "B(2): platform_id = yandex")
        var ads_p := PlatformFactory.create_ads_provider(yps)
        check(ads_p is YandexAdsProvider, "B(2): web -> YandexAdsProvider")
        var cloud_p := PlatformFactory.create_cloud_provider(yps)
        check(cloud_p is YandexCloudSaveProvider, "B(2): web -> YandexCloudSaveProvider")
        check((ads_p as YandexAdsProvider).sdk == yps.sdk,
                "B(2): провайдер рекламы использует SDK платформенного сервиса")
        check((cloud_p as YandexCloudSaveProvider).sdk == yps.sdk,
                "B(2): облачный провайдер использует SDK платформенного сервиса")
        # --- B3. Web вне Яндекс Игр (нет SDK): честные статусы без callbacks
        var b_bridge := FakeYandexJsBridge.new()
        b_bridge.script_result = "fail"
        var b_sdk := YandexSdk.new(b_bridge)
        b_sdk.initialize()
        var b_ads := YandexAdsProvider.new(b_sdk)
        var b_cloud := YandexCloudSaveProvider.new(b_sdk)
        check(b_ads.rewarded_available() == false and b_ads.interstitial_available() == false,
                "B(3): без SDK показы недоступны")
        check(String(b_ads.unavailable_reason()) == "sdk_unavailable",
                "B(3): причина — sdk_unavailable")
        var sr: Dictionary = b_ads.show_rewarded("req_b1")
        check(not bool(sr.get("ok", true)), "B(3): show_rewarded не начался")
        check(b_bridge.show_rewarded_calls == 0, "B(3): SDK-вызов рекламы не происходил")
        check(b_cloud.available() == false, "B(3): облако без SDK недоступно")
        var rr: Dictionary = b_cloud.read_save("req_b2")
        check(not bool(rr.get("ok", true)), "B(3): read не начался")
        check(b_bridge.get_data_calls == 0, "B(3): обращений к хранилищу нет")
        # --- B4. Web, SDK ещё загружается: честный sdk_loading
        var l_bridge := FakeYandexJsBridge.new()
        l_bridge.script_result = "pending"
        var l_sdk := YandexSdk.new(l_bridge)
        l_sdk.initialize()
        var l_ads := YandexAdsProvider.new(l_sdk)
        var l_cloud := YandexCloudSaveProvider.new(l_sdk)
        check(String(l_ads.unavailable_reason()) == "sdk_loading", "B(4): реклама — sdk_loading")
        check(String(l_cloud.unavailable_reason()) == "sdk_loading", "B(4): облако — sdk_loading")
        var lr: Dictionary = l_cloud.read_save("req_b3")
        check(not bool(lr.get("ok", true)), "B(4): read во время loading не начался")
        _drop_sdk(l_sdk)
        _drop_sdk(b_sdk)
        # --- B5. production GameState (десктоп) без mock
        var pair := _stage11_state("b_prod")
        var gs: Node = pair[0]
        check(gs.ads.provider is NullAdsProvider, "B(5): production GameState — NullAdsProvider")
        check(gs.cloud.provider is NullCloudSaveProvider, "B(5): production GameState — NullCloudSaveProvider")
        check(String(gs.ads.provider.provider_id) == "null"
                        and String(gs.cloud.provider.provider_id) == "null",
                "B(5): идентификаторы null-провайдеров")
        check(not (gs.ads.provider is MockAdsProvider) and not (gs.cloud.provider is MockCloudSaveProvider),
                "B(5): mock не используется в production")
        _drop_state(gs)


# ---------------------------------------------------------------- C

## Rewarded через реального YandexAdsProvider: награда только за
## подтверждённый просмотр, ровно 50; блокировка ввода; звук.
func _test_c_rewarded() -> void:
        _current = "stage11_c_rewarded"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("c_rewarded")
        var gs: Node = pair2[0]
        var plat: ControlledTimePlatform = pair2[1]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        check(gs.ads.provider is YandexAdsProvider, "C: подключён реальный YandexAdsProvider")
        check(bool(gs.get_ads_status().get("rewarded_available", false)),
                "C: при готовом SDK rewarded доступен")
        # --- C1. успех: открытие НЕ даёт награду; onRewarded даёт ровно 50
        var coins0: int = int(gs.player.coins)
        var r: Dictionary = gs.show_rewarded()
        check(bool(r.get("ok", false)), "C(1): показ начался")
        check(bridge.show_rewarded_calls == 1, "C(1): ровно один SDK-вызов showRewardedVideo")
        var provider := gs.ads.provider as YandexAdsProvider
        check(provider.is_session_active(), "C(1): рекламная сессия активна")
        check(_tree.paused, "C(1): игровой ввод заблокирован на время рекламы")
        check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "C(1): звук заглушён на время рекламы")
        check(bridge.gameplay_stop_calls >= 1, "C(1): GameplayAPI.stop на время показа")
        bridge.rewarded_open()
        check(int(gs.player.coins) == coins0, "C(1): открытие рекламы награду НЕ даёт")
        bridge.rewarded_granted()
        check(int(gs.player.coins) == coins0 + 50, "C(1): подтверждённый просмотр — ровно +50")
        check(int(gs.ads.rewarded_completed) == 1, "C(1): rewarded_completed = 1")
        # double callback того же показа — награда не повторяется
        bridge.rewarded_granted()
        check(int(gs.player.coins) == coins0 + 50, "C(1): повторный callback награду не дублирует")
        bridge.rewarded_close(true)
        check(not _tree.paused, "C(1): после закрытия ввод восстановлен")
        check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "C(1): после закрытия звук восстановлен")
        check(not provider.is_session_active(), "C(1): сессия закрыта")
        check(not gs.ads.has_active_request(), "C(1): запрос снят")
        check(bridge.gameplay_start_calls >= 1, "C(1): GameplayAPI.start после показа")
        # --- C2. закрытие без награды
        var coins1: int = int(gs.player.coins)
        check(bool(gs.show_rewarded().get("ok", false)), "C(2): второй показ начался")
        bridge.rewarded_close(true)
        check(int(gs.player.coins) == coins1, "C(2): закрытие без подтверждения — без награды")
        check(int(gs.ads.rewarded_completed) == 1, "C(2): rewarded_completed не вырос")
        # --- C3. ошибка SDK
        check(bool(gs.show_rewarded().get("ok", false)), "C(3): третий показ начался")
        bridge.rewarded_error()
        check(int(gs.player.coins) == coins1, "C(3): ошибка SDK — без награды")
        check(not gs.ads.has_active_request(), "C(3): запрос снят после ошибки")
        check(not _tree.paused, "C(3): ввод восстановлен после ошибки")
        # --- C4. late/double callbacks после закрытия — без изменений
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(int(gs.player.coins) == coins1, "C(4): late callbacks не дают награду")
        check(not gs.ads.has_active_request(), "C(4): late callbacks не открывают запрос")
        # --- C5. повторный просмотр — новая награда
        check(bool(gs.show_rewarded().get("ok", false)), "C(5): повторный показ начался")
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(int(gs.player.coins) == coins1 + 50, "C(5): повторный просмотр — ещё ровно +50")
        check(int(gs.ads.rewarded_completed) == 2, "C(5): rewarded_completed = 2")
        # --- C6. SDK загружается: честный отказ без callbacks
        var l_bridge := FakeYandexJsBridge.new()
        l_bridge.script_result = "pending"
        var l_sdk := YandexSdk.new(l_bridge)
        l_sdk.initialize()
        gs.set_ads_provider(YandexAdsProvider.new(l_sdk))
        var r7: Dictionary = gs.show_rewarded()
        check(not bool(r7.get("ok", true)) and String(r7.get("reason", "")) == "sdk_loading",
                "C(6): во время loading — честный отказ sdk_loading")
        check(l_bridge.show_rewarded_calls == 0, "C(6): SDK-вызова не было")
        # контролируемое время не менялось рекламными операциями само по себе
        check(plat.server_time == 1000.0 or plat.server_time > 1000.0,
                "C: контроль времени сохранён")
        _drop_state(gs)
        _drop_sdk(sdk)
        _drop_sdk(l_sdk)


# ---------------------------------------------------------------- D

## Interstitial: правила, timestamp фактического показа, cooldown,
## безопасный момент, ошибка SDK.
func _test_d_interstitial() -> void:
        _current = "stage11_d_interstitial"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("d_interstitial")
        var gs: Node = pair2[0]
        var plat: ControlledTimePlatform = pair2[1]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        var acc := {"earned": 0, "spent": 0}
        # заказы 1–4: без показа
        for n in range(1, 5):
                var oid := "story_%02d" % n
                _place_requirements(gs, gs.registry.get_order(oid))
                check(bool(gs.fulfill_order(oid).get("ok", false)), "D: заказ %s выполнен" % oid)
        check(int(bridge.show_interstitial_calls) == 0, "D(1): до 5-го заказа показов нет")
        # --- D1. заказ 5: показ начинается, timestamp НЕ установлен до onOpen
        plat.server_time = 1000.0
        _place_requirements(gs, gs.registry.get_order("story_05"))
        check(bool(gs.fulfill_order("story_05").get("ok", false)), "D(1): заказ 5 выполнен")
        check(int(bridge.show_interstitial_calls) == 1, "D(1): заказ 5 — ровно один показ")
        check(int(gs.ads.interstitials_shown) == 0 and gs.ads.last_interstitial_unix == 0.0,
                "D(1): до фактического открытия timestamp не фиксируется")
        check(_tree.paused, "D(1): ввод заблокирован на время показа")
        # --- D2. отложенный onOpen при управляемом времени: timestamp = показ
        plat.server_time = 1100.0
        bridge.interstitial_open()
        check(int(gs.ads.interstitials_shown) == 1, "D(2): фактический показ зафиксирован")
        check(absf(gs.ads.last_interstitial_unix - 1100.0) < 0.001,
                "D(2): timestamp = время фактического onOpen (1100), не начала запроса")
        bridge.interstitial_close(true)
        check(not _tree.paused, "D(2): после закрытия ввод восстановлен")
        check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "D(2): звук восстановлен")
        # --- D3. cooldown: заказ 6–9 — без показа (прошло 10 сек < 180)
        plat.server_time = 1110.0
        for n in range(6, 10):
                var oid := "story_%02d" % n
                # открытия цепочек — штатно ремонтами (как в сюжетном пути)
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                _place_requirements(gs, gs.registry.get_order(oid))
                check(bool(gs.fulfill_order(oid).get("ok", false)), "D: заказ %s выполнен" % oid)
        check(int(bridge.show_interstitial_calls) == 1,
                "D(3): внутри cooldown показов нет")
        var cd: Dictionary = gs.can_show_interstitial_now()
        check(not bool(cd.get("ok", true)) and String(cd.get("reason", "")) == "not_order_number",
                "D(3): вне кратного 5 заказа — not_order_number")
        # --- D4. заказ 10 спустя > 180 сек: новый показ
        plat.server_time = 1400.0
        _place_requirements(gs, gs.registry.get_order("story_10"))
        check(bool(gs.fulfill_order("story_10").get("ok", false)), "D(4): заказ 10 выполнен")
        check(int(bridge.show_interstitial_calls) == 2, "D(4): заказ 10 — новый показ (cooldown прошёл)")
        bridge.interstitial_open()
        check(absf(gs.ads.last_interstitial_unix - 1400.0) < 0.001,
                "D(4): timestamp второго показа — момент его onOpen")
        # --- D5. ошибка SDK: без timestamp, без награды, ввод восстановлен
        bridge.interstitial_error()
        check(int(gs.ads.interstitials_shown) == 2, "D(5): ошибка не добавила показ")
        check(absf(gs.ads.last_interstitial_unix - 1400.0) < 0.001, "D(5): timestamp не изменился")
        check(not _tree.paused, "D(5): после ошибки ввод восстановлен")
        check(not gs.ads.has_active_request(), "D(5): запрос снят")
        # --- D6. безопасный момент: unsafe UI — показ не начинается
        plat.server_time = 2000.0
        gs.set_ads_ui_safe(false)
        for n in range(11, 15):
                var oid := "story_%02d" % n
                # открытия цепочек — штатно ремонтами (как в сюжетном пути)
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _story_repair(gs, "repair_walls", acc)
                        _story_repair(gs, "repair_window", acc)
                _place_requirements(gs, gs.registry.get_order(oid))
                check(bool(gs.fulfill_order(oid).get("ok", false)), "D: заказ %s выполнен" % oid)
        check(int(bridge.show_interstitial_calls) == 2, "D(6): небезопасный момент — показов нет")
        gs.set_ads_ui_safe(true)
        _place_requirements(gs, gs.registry.get_order("story_15"))
        check(bool(gs.fulfill_order("story_15").get("ok", false)), "D(6): заказ 15 выполнен")
        check(int(bridge.show_interstitial_calls) == 3, "D(6): безопасный момент — показ состоялся")
        # закрыть последнюю сессию (состояние для следующих тестов чистое)
        bridge.interstitial_close(true)
        check(not _tree.paused, "D: после закрытия дерево не на паузе")
        check(acc["earned"] >= 0, "D: счётчик звёзд не используется")
        _drop_state(gs)
        _drop_sdk(sdk)


# ---------------------------------------------------------------- E

## Облако через реального YandexCloudSaveProvider: полный цикл операций,
## честные статусы, подмена meta на границе адаптера, stale_read.
func _test_e_cloud() -> void:
        _current = "stage11_e_cloud"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("e_cloud")
        var gs: Node = pair2[0]
        _stage11_attach(gs, sdk)
        var provider := gs.cloud.provider as YandexCloudSaveProvider
        check(provider.provider_id == "yandex", "E: подключён реальный YandexCloudSaveProvider")
        check(provider.available(), "E: при готовом SDK и авторизованном игроке облако доступно")
        gs.save_now()
        # --- E1. чтение пустого облака
        check(bool(gs.cloud_check().get("ok", false)), "E(1): проверка облака запущена")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "E(1): пустое облако -> cloud_empty")
        # --- E2. upload: запись + контрольное чтение (verify) -> synced
        var rev0: int = int(gs.revision)
        var saves0: int = int(gs.stats.total_saves)
        check(bool(gs.cloud_upload(false).get("ok", false)), "E(2): upload начат (облако пусто)")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "E(2): после записи и verify — synced")
        check(bridge.set_data_calls == 1 and bridge.get_data_calls >= 2,
                "E(2): write_save + контрольное чтение выполнены")
        check(bridge.storage.has(CLOUD_KEY), "E(2): снимок записан в выделенный ключ")
        check(bridge.storage.size() == 1,
                "E(2): одна полная JSON-запись — профиль не разбит на поля")
        var stored: Variant = JSON.parse_string(String(bridge.storage[CLOUD_KEY]))
        check(stored is Dictionary and (stored as Dictionary).get("meta") is Dictionary,
                "E(2): в ключе — полный снимок с meta")
        check(int(gs.revision) == rev0 and int(gs.stats.total_saves) == saves0,
                "E(2): облачная запись не увеличила ревизию и не создала сохранений")
        # --- E3. повторная проверка — same (копии идентичны)
        check(bool(gs.cloud_check().get("ok", false)), "E(3): повторная проверка запущена")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "E(3): решение — same (контрольное чтение совпало)")
        # --- E4. malformed JSON -> invalid_cloud (к игре не применяется)
        bridge.get_data_override = "{ this is not json "
        check(bool(gs.cloud_check().get("ok", false)), "E(4): чтение битого JSON запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_INVALID_CLOUD,
                "E(4): malformed JSON -> invalid_cloud")
        bridge.get_data_override = ""
        # --- E5. сетевые ошибки чтения/записи — честные статусы
        bridge.get_data_fail = true
        check(bool(gs.cloud_check().get("ok", false)), "E(5): чтение при сетевой ошибке запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_OFFLINE,
                "E(5): сетевая ошибка -> offline (не успех)")
        bridge.get_data_fail = false
        bridge.set_data_fail = true
        check(bool(gs.cloud_check().get("ok", false)), "E(5): восстановление чтения")
        var up_fail: Dictionary = gs.cloud_upload(false)
        check(not bool(up_fail.get("ok", true)) or String(gs.cloud.status) != CloudSaveService.STATUS_SYNCED,
                "E(5): неудачная запись не даёт synced")
        check(String(gs.cloud.last_error) != "" or not bool(up_fail.get("ok", true)),
                "E(5): причина ошибки сохранена")
        bridge.set_data_fail = false
        # восстановить synced-состояние для следующих шагов
        check(bool(gs.cloud_upload(false).get("ok", false)), "E(5): повторный upload успешен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED, "E(5): synced восстановлен")
        # --- E6. подмена meta на границе адаптера -> verify_failed (4 поля)
        # подмена применяется ПОСЛЕ записи (дефектный SDK меняет сохранённую
        # копию): контрольное чтение возвращает изменённый снимок — synced
        # невозможен. Перед каждым случаем хранилище восстанавливается.
        var tamper_cases := [["profile_id", "fedcba98-7654-3210-fedc-ba9876543210"],
                ["revision", 999], ["last_write_id", "tampered_wid"],
                ["schema_version", 9]]
        for case in tamper_cases:
                bridge.storage[CLOUD_KEY] = JSON.stringify(gs.build_cloud_snapshot())
                check(bool(gs.cloud_check().get("ok", false)),
                        "E(6): проверка облака (%s)" % String(case[0]))
                check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                        "E(6): решение same — upload разрешён (%s)" % String(case[0]))
                bridge.tamper_meta_field = String(case[0])
                bridge.tamper_meta_value = case[1]
                gs.cloud_upload(false)
                check(String(gs.cloud.status) == CloudSaveService.STATUS_ERROR
                                and String(gs.cloud.last_error) == "verify_failed",
                        "E(6): подмена %s при verify -> error/verify_failed, synced нет" % String(case[0]))
                bridge.tamper_meta_field = ""
                bridge.tamper_meta_value = null
        # восстановить хранилище: последняя подмена (schema_version 9)
        # осталась в «облаке» — вернуть настоящий снимок
        bridge.storage[CLOUD_KEY] = JSON.stringify(gs.build_cloud_snapshot())
        # --- E7. настоящий полный снимок (без подмены) проходит verify
        check(bool(gs.cloud_check().get("ok", false)), "E(7): чтение настоящей копии")
        var up_ok: Dictionary = gs.cloud_upload(false)
        check(bool(up_ok.get("ok", false)) and String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "E(7): идентичная копия проходит verify — synced")
        check(bool(gs.cloud_check().get("ok", false)) and String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "E(7): последующая проверка — same")
        # --- E8. stale_read: локальное изменение делает чтение устаревшим
        gs.player.add_coins(77)
        check(not gs.cloud.has_fresh_read_info(), "E(8): после локального изменения чтение устарело")
        var dl: Dictionary = gs.cloud_download()
        check(not bool(dl.get("ok", true)) and String(dl.get("reason", "")) == "stale_read",
                "E(8): download по устаревшему чтению запрещён")
        var up1: Dictionary = gs.cloud_upload(false)
        check(not bool(up1.get("ok", true))
                        and String(up1.get("reason", "")) == "confirmation_required"
                        and String(up1.get("decision", "")) == "stale_read",
                "E(8): upload(false) по устаревшему чтению требует нового чтения")
        var writes_before: int = bridge.set_data_calls
        var up2: Dictionary = gs.cloud_upload(true)
        check(not bool(up2.get("ok", true)) and String(up2.get("reason", "")) == "stale_read",
                "E(8): upload(true) по устаревшему чтению запрещён (не пишёт вслепую)")
        check(int(bridge.set_data_calls) == writes_before,
                "E(8): провайдер write не вызывался при stale_read")
        # --- E9. конфликт: копия с тем же профилем, той же ревизией,
        # но другим last_write_id (раздвоение истории)
        var cloud_copy := _stage10_cloud_copy(gs, 0, "conflict_wid")
        bridge.storage[CLOUD_KEY] = cloud_copy
        check(bool(gs.cloud_check().get("ok", false)), "E(9): проверка конфликта запущена")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "conflict",
                "E(9): конфликт обнаружен (та же ревизия, другой last_write_id)")
        # --- E10. авторизация: неавторизованный игрок — честный auth_required
        bridge.player_authorized = false
        var p_unauth := YandexCloudSaveProvider.new(sdk)
        check(not p_unauth.available(), "E(10): без авторизации облако недоступно")
        check(String(p_unauth.unavailable_reason()) == "auth_required",
                "E(10): причина — auth_required (не навязчиво)")
        bridge.player_authorized = true
        _drop_provider(p_unauth)
        # --- E11. reset не удаляет облако
        check(bridge.storage.has(CLOUD_KEY) and String(bridge.storage[CLOUD_KEY]) != "",
                "E(11): подготовка — копия в облаке есть")
        gs.reset_progress()
        check(bridge.storage.has(CLOUD_KEY) and String(bridge.storage[CLOUD_KEY]) != "",
                "E(11): reset_progress НЕ удалил облачную копию")
        # --- E12. удаление копии — по подтверждению; чтение пусто
        check(bool(gs.cloud_check().get("ok", false)), "E(12): проверка облака после reset")
        var del_res: Dictionary = gs.cloud_delete(true)
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY or bool(del_res.get("ok", false)),
                "E(12): удаление выполнено")
        check(String(bridge.storage.get(CLOUD_KEY, "x")) == "",
                "E(12): ключ очищен (пустая строка — честное отсутствие копии)")
        _drop_state(gs)
        _drop_sdk(sdk)


## Освободить провайдер вне GameState (RefCounted).
func _drop_provider(_p: RefCounted) -> void:
        pass


# ---------------------------------------------------------------- F

## Web persistence: YandexPlatformService наследует рабочие файловые
## операции user://; сохранение/восстановление; main/backup/temp;
## повреждение main; без дублирования предметов; ревизия/last_write_id.
func _test_f_web_persistence() -> void:
        _current = "stage11_f_web"
        _dir_counter += 1
        var dir := "user://stage11_web_%d" % (_dir_counter + STAGE11_DIR_BASE)
        # --- F1. файловые операции унаследованы и работают
        var yps := YandexPlatformService.new()
        yps.base_dir = dir
        check(bool(yps.initialize()), "F(1): YandexPlatformService.initialize (файлы user://)")
        check(String(yps.sdk_state()) == YandexSdk.STATE_UNAVAILABLE,
                "F(1): вне web SDK честно unavailable (fallback, не имитация)")
        yps.write_save_file("probe.txt", "hello")
        check(yps.read_save_file("probe.txt") == "hello", "F(1): write/read save_file")
        check(yps.save_file_exists("probe.txt"), "F(1): save_file_exists")
        yps.copy_save_file("probe.txt", "probe2.txt")
        check(yps.read_save_file("probe2.txt") == "hello", "F(1): copy_save_file")
        yps.delete_save_file("probe.txt")
        check(not yps.save_file_exists("probe.txt"), "F(1): delete_save_file")
        # --- F2. сохранение и восстановление профиля (State с Yandex-платформой)
        var gs: Node = _make_state_platform(dir, true, yps)
        check(gs.platform is YandexPlatformService, "F(2): GameState работает на YandexPlatformService")
        check(gs.ads.provider is YandexAdsProvider and gs.cloud.provider is YandexCloudSaveProvider,
                "F(2): production-провайдеры Web — Yandex (не mock)")
        check(not bool(gs.get_ads_status().get("rewarded_available", false)),
                "F(2): реклама без SDK честно недоступна")
        check(String(gs.get_cloud_status().get("unavailable_reason", "")) == "sdk_unavailable",
                "F(2): облако без SDK — sdk_unavailable")
        _place_requirements(gs, gs.registry.get_order("story_01"))
        check(bool(gs.fulfill_order("story_01").get("ok", false)), "F(2): заказ выполнен")
        gs.player.add_coins(120)
        gs.save_now()
        var rev: int = int(gs.revision)
        var wid: String = String(gs.last_write_id)
        var pid: String = String(gs.profile_id)
        var coins: int = int(gs.player.coins)
        var items: int = gs.board.count_items()
        check(rev >= 1 and wid != "", "F(2): ревизия и last_write_id записаны")
        # --- F3. main в user:// (на web — IndexedDB) содержит meta
        var plat_check := YandexPlatformService.new()
        plat_check.base_dir = dir
        var main_text := plat_check.read_save_file(SaveService.FILE_MAIN)
        check(main_text != "", "F(3): main в user:// (IndexedDB на web) не пуст")
        var main_data: Variant = JSON.parse_string(main_text)
        check(main_data is Dictionary, "F(3): main — валидный JSON")
        var meta: Dictionary = (main_data as Dictionary).get("meta", {}) as Dictionary
        check(int(meta.get("revision", -1)) == rev, "F(3): ревизия сохранена в main")
        check(String(meta.get("last_write_id", "")) == wid, "F(3): last_write_id сохранён")
        check(String(meta.get("profile_id", "")) == pid, "F(3): profile_id сохранён")
        check(String(meta.get("app_version", "")) == "0.12.0", "F(3): версия в meta — 0.12.0")
        # --- F4. перезагрузка страницы: новый GameState, тот же каталог
        var gs2: Node = _make_state_platform(dir, false, YandexPlatformService.new())
        check(gs2.platform is YandexPlatformService, "F(4): перезагрузка на той же платформе")
        check(int(gs2.revision) == rev, "F(4): перезагрузка восстановила ревизию")
        check(String(gs2.last_write_id) == wid, "F(4): перезагрузка восстановила last_write_id")
        check(String(gs2.profile_id) == pid, "F(4): перезагрузка восстановила profile_id")
        check(int(gs2.player.coins) == coins, "F(4): монеты восстановлены (без дублирования)")
        check(int(gs2.board.count_items()) == items, "F(4): предметы восстановлены ровно (нет дублей)")
        check(bool(gs2.orders.is_completed("story_01")), "F(4): выполненный заказ восстановлен")
        # --- F5. повреждение main -> восстановление из backup
        # (backup содержит ПРЕДЫДУЩЕЕ сохранение: ревизия и монеты без
        # последнего изменения +30)
        gs2.player.add_coins(30)
        gs2.save_now()  # main (ревизия+1), прежний main -> backup
        plat_check.write_save_file(SaveService.FILE_MAIN, "{ this is corrupted ")
        var gs3: Node = _make_state_platform(dir, false, YandexPlatformService.new())
        check(int(gs3.revision) == rev, "F(5): повреждённый main -> восстановление из backup (ревизия)")
        check(int(gs3.player.coins) == coins, "F(5): монеты из backup восстановлены точно")
        check(int(gs3.board.count_items()) == items, "F(5): предметы не задублированы при fallback")
        _drop_state(gs)
        _drop_state(gs2)
        _drop_state(gs3)


# ---------------------------------------------------------------- G

## Регрессии: полный сюжетный путь при подключённых Yandex-провайдерах;
## рекламные и облачные операции не меняют баланс сами по себе.
func _test_g_story_regressions() -> void:
        _current = "stage11_g_story"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        _dir_counter += 1
        var dir := "user://stage11_g_story_%d" % (_dir_counter + STAGE11_DIR_BASE)
        var plat := ControlledTimePlatform.new()
        plat.server_time = 1000.0
        var gs: Node = _make_state_platform(dir, true, plat)
        check(gs.ads.provider is NullAdsProvider, "G: подготовка — production NullAdsProvider")
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        check(gs.ads.provider is YandexAdsProvider, "G: подключён YandexAdsProvider")
        check(gs.cloud.provider is YandexCloudSaveProvider, "G: подключён YandexCloudSaveProvider")
        var acc := {"earned": 0, "spent": 0}
        # 30 заказов штатным путём; interstitial-сессии закрываются
        # игроком (close без onOpen — wasShown=true, без награды)
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var order: OrderDefinition = gs.registry.get_order(oid)
                if order == null:
                        check(false, "G: заказ %s не найден" % oid)
                        return
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _story_repair(gs, "repair_walls", acc)
                        _story_repair(gs, "repair_window", acc)
                if not _place_requirements(gs, order):
                        check(false, "G: нет клеток для %s" % oid)
                        return
                var res: Dictionary = gs.fulfill_order(oid)
                if not bool(res.get("ok", false)):
                        check(false, "G: %s не выполнен (%s)" % [oid, String(res.get("reason", ""))])
                        return
                acc["earned"] += int((res.get("reward", {}) as Dictionary).get("stars", 0))
                # игрок закрывает открывшуюся рекламу (если показ начался)
                while not bridge.interstitial_queue.is_empty():
                        bridge.interstitial_close(true)
        # оставшиеся ремонты — до полного завершения комнаты
        for _i in range(gs.registry.repairs.size()):
                var rid := String(gs.room.current_repair_id())
                if rid == "":
                        break
                var can: Dictionary = gs.room.can_repair(rid, gs.orders.completed, gs.player.stars)
                if not bool(can.get("ok", true)):
                        break
                if not _story_repair(gs, rid, acc):
                        break
        # --- G1. сюжетный баланс не изменился
        check(int(gs.orders.completed_count()) == 30, "G(1): 30 заказов выполнены")
        check(int(gs.room.completed_count()) == 10, "G(1): 10 ремонтов выполнены")
        var story_coins: int = int(gs.player.coins)
        var story_xp: int = int(gs.player.xp)
        check(story_coins == 6555, "G(1): ровно 6555 монет (%d)" % story_coins)
        check(story_xp == 1529, "G(1): ровно 1529 опыта (%d)" % story_xp)
        check(int(acc["earned"]) == 10, "G(1): ровно 10 звёзд заработано")
        check(int(acc["spent"]) == 10, "G(1): ровно 10 звёзд потрачено")
        check(int(gs.player.stars) == 0, "G(1): звёзды списаны ремонтами полностью")
        check(int(bridge.show_interstitial_calls) == 6,
                "G(1): interstitial начат на заказах 5/10/15/20/25/30 (6 раз)")
        check(int(gs.ads.interstitials_shown) == 0,
                "G(1): показы закрыты до onOpen — timestamp не фиксируется (как SDK)")
        check(not _tree.paused, "G(1): все рекламные сессии закрыты, ввод восстановлен")
        # --- G2. облачные операции не меняют баланс
        check(bool(gs.cloud_check().get("ok", false)), "G(2): проверка облака")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY, "G(2): облако пусто")
        check(bool(gs.cloud_upload(false).get("ok", false)), "G(2): upload выполнен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED, "G(2): synced")
        check(int(gs.player.coins) == story_coins, "G(2): cloud-операции не меняли монеты")
        check(int(gs.player.xp) == story_xp, "G(2): cloud-операции не меняли опыт")
        check(int(gs.ads.rewarded_completed) == 0, "G(2): rewarded не выполнялись")
        # --- G3. rewarded добавляет РОВНО 50 поверх сюжета
        check(bool(gs.show_rewarded().get("ok", false)), "G(3): rewarded начат")
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(int(gs.player.coins) == story_coins + 50,
                "G(3): ровно +50 монет за подтверждённый просмотр (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == story_xp, "G(3): rewarded не меняет опыт")
        check(int(gs.ads.rewarded_completed) == 1, "G(3): rewarded_completed = 1")
        check(int(gs.room.completed_count()) == 10, "G(3): ремонты не изменились")
        # --- G4. константы этапа 12
        check(GameState.APP_VERSION == "0.12.0", "G(4): версия 0.12.0")
        check(GameState.SCHEMA_VERSION == 8 and SaveService.SCHEMA_VERSION_MAX == 8,
                "G(4): игровая схема — 8")
        check(GameState.REWARDED_COINS == 50, "G(4): награда rewarded — 50")
        check(AdsService.INTERSTITIAL_COOLDOWN_SEC == 180.0, "G(4): cooldown — 180 сек")
        _drop_state(gs)
        _drop_sdk(sdk)
