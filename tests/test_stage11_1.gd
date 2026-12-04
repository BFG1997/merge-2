extends "res://tests/test_stage11.gd"
## Автотесты этапа 11.1: исправление двух независимо воспроизведённых
## дефектов Яндекс-интеграции. Наследует ВСЕ сценарии этапов 1–11
## (без ослабления; база 5717 проверок) и добавляет независимые группы:
##
## H. Идентичность рекламной сессии (дефект 1: старый SDK-callback
##    закрывал НОВУЮ сессию). YandexAdsProvider сам хранит
##    _active_request_id/_active_ad_kind и проверяет их ПЕРВЫМ
##    действием каждого обработчика:
##  H1 — rewarded: R1 награждён и закрыт; во время R2 доставлены старые
##       onOpen/onRewarded/onClose/onError(R1) — R2 остаётся активен
##       (AdsService-запрос, сессия провайдера, paused, mute, overlay,
##       без +50, без GameplayAPI.start, _reward_seen R2 не изменён);
##       только текущие callbacks R2 завершают показ; start/stop ровно
##       по одному за R2.
##  H2 — старый onRewarded(R1) во время R2: последующий текущий
##       onClose(R2) БЕЗ награды даёт результат cancelled, а не
##       completed (старая награда не «подменяет» новую сессию).
##  H3 — interstitial: I1 открыт (onOpen при управляемом времени) и
##       закрыт; во время I2 доставлены старые onOpen/onClose/onError
##       (I1) — I2 не задет, last_interstitial_unix и
##       interstitials_shown не растут от старого onOpen; только
##       callbacks I2 фиксируют показ и завершают сессию.
##  H4 — повторные ТЕКУЩИЕ callbacks: двойной onClose не завершает
##       сессию дважды (ровно один сигнал, без повторного
##       GameplayAPI.start); onError после onClose и onClose после
##       onError ничего не меняют; поздние callbacks после возврата в
##       игру не затрагивают следующий показ.
##
## I. Delete-callback контракт (дефект 2: delete_save() вешал
##    write-обработчики и отправлял cloud_write_completed, оставляя
##    CloudSaveService в busy_delete навсегда). Теперь Promise
##    player.setData удаления публикует cloud_delete_completed через
##    отдельные _on_delete_ok/_on_delete_fail:
##  I1 — успешное удаление (отложенный success Promise): busy_delete
##       во время Promise; ключ очищен в момент фактического успеха;
##       статус cloud_empty; is_busy()==false; decision cloud_empty;
##       сразу возможны новая проверка и upload в подтверждённо пустое
##       облако (synced); монеты/ревизия/last_write_id не изменены.
##  I2 — ошибка удаления (Promise отклонён): честный offline,
##       busy снят, копия НЕ удалена, нет cloud_empty/synced,
##       повторная попытка успешна.
##  I3 — асинхронные callbacks через мост с РУЧНОЙ доставкой Promise:
##       двойной success; success после отмены (смена провайдера);
##       поздний success старого delete во время нового cloud_check
##       (чтение не задето, завершается штатно); поздний success
##       старого delete во время нового upload (write-фаза не задета,
##       verify завершается synced); во всех случаях старый callback не
##       меняет статус и read info новой операции.
##  I4 — UI панели облака (реальная main.tscn + автозагрузка): во время
##       удаления кнопки заблокированы и виден busy-индикатор; после
##       успеха busy скрыт, кнопки доступны, delete скрыта (cloud_empty);
##       после ошибки busy скрыт, кнопки доступны по фактической
##       доступности, нет вечного «Удаляем…»; локальная игра
##       работоспособна.
##
## Тестовый мост (AsyncCloudBridge) расширяет FakeYandexJsBridge ТОЛЬКО
## ручной доставкой Promise-callbacks getData/setData (граница
## адаптера); production-провайдеры не подменяются — проверяется
## РЕАЛЬНАЯ логика YandexCloudSaveProvider и CloudSaveService. Эффект
## записи в «хранилище» применяется в момент фактического успеха
## Promise (как реальный сервер).

## Смещение каталогов сохранений этапа 11.1 (не пересекаются с 1–11).
const STAGE11_1_DIR_BASE := 750000


# ==================================================================
# Мост с ручной доставкой Promise-callbacks (только граница адаптера).
# ==================================================================

class AsyncCloudBridge extends FakeYandexJsBridge:
        ## Ручная доставка: операция ставится в очередь и завершается
        ## явным вызовом deliver_* (имитация реальной асинхронности SDK).
        var get_data_manual := false
        var set_data_manual := false

        ## Очередь Promise getData: {ok, fail, value}.
        var _pending_get: Array = []
        ## Очередь Promise setData: {ok, fail, key, value}.
        var _pending_set: Array = []

        func player_get_data(_player: Variant, key: String,
                        on_ok: Callable, on_fail: Callable) -> void:
                get_data_calls += 1
                if get_data_manual:
                        var value := ""
                        if get_data_override != "":
                                value = get_data_override
                        else:
                                value = String(storage.get(key, ""))
                        _pending_get.append({
                                        "ok": on_ok, "fail": on_fail,
                                        "value": value})
                        return
                super(_player, key, on_ok, on_fail)

        func deliver_get_ok() -> void:
                if _pending_get.is_empty():
                        return
                var item: Dictionary = _pending_get.pop_front()
                (item["ok"] as Callable).call(item["value"])

        func deliver_get_fail(reason := "network_error") -> void:
                if _pending_get.is_empty():
                        return
                var item: Dictionary = _pending_get.pop_front()
                (item["fail"] as Callable).call(reason)

        func player_set_data(_player: Variant, key: String, value: String,
                        on_ok: Callable, on_fail: Callable) -> void:
                set_data_calls += 1
                if set_data_manual:
                        _pending_set.append({
                                        "ok": on_ok, "fail": on_fail,
                                        "key": key, "value": value})
                        return
                super(_player, key, value, on_ok, on_fail)

        ## УСПЕХ Promise: эффект записи применяется В МОМЕНТ успеха
        ## (как реальный сервер), затем вызывается обработчик провайдера.
        func deliver_set_ok() -> void:
                if _pending_set.is_empty():
                        return
                var item: Dictionary = _pending_set.pop_front()
                var key := String(item["key"])
                var value := String(item["value"])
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
                (item["ok"] as Callable).call()

        ## ОТКАЗ Promise: облако НЕ изменилось (честная сетевая ошибка).
        func deliver_set_fail(reason := "network_error") -> void:
                if _pending_set.is_empty():
                        return
                var item: Dictionary = _pending_set.pop_front()
                (item["fail"] as Callable).call(reason)

        ## Убрать из очереди неотправленный Promise (сценарий завершён:
        ## следующий Promise должен доставляться первым).
        func discard_pending_set() -> void:
                if not _pending_set.is_empty():
                        _pending_set.pop_front()


# ==================================================================
# Запуск этапа 11.1
# ==================================================================

func _run_stage11() -> void:
        # сначала — все сценарии этапов 1–11 (база 5717), затем 11.1
        await super()
        await _run_stage11_1()


func _run_stage11_1() -> void:
        _header("этап 11.1: H. Идентичность рекламной сессии (дефект 1)")
        await _test_h1_rewarded_stale()
        await _test_h2_old_rewarded_not_completed()
        await _test_h3_interstitial_stale()
        await _test_h4_repeat_current_callbacks()
        _header("этап 11.1: I. Delete-callback контракт (дефект 2)")
        _test_i1_delete_success()
        _test_i2_delete_fail()
        _test_i3_delete_async_callbacks()
        await _test_i4_delete_ui()


# ---------------------------------------------------------------- утилиты

## Состояние с реальными Yandex-провайдерами и асинхронным мостом.
func _stage11_1_async_state(label: String) -> Array:
        var bridge := AsyncCloudBridge.new()
        var sdk := YandexSdk.new(bridge)
        sdk.initialize()
        var pair := _stage11_state(label)
        var gs: Node = pair[0]
        gs.set_ads_provider(YandexAdsProvider.new(sdk))
        gs.set_cloud_provider(YandexCloudSaveProvider.new(sdk))
        return [gs, sdk, bridge]


## Полная проверка «новый показ не задет» (после каждого старого callback).
func _check_show_untouched(gs: Node, provider: YandexAdsProvider,
                bridge: FakeYandexJsBridge, request_id: String,
                coins: int, start_calls: int, tag: String) -> void:
        check(gs.ads.is_request_active(request_id),
                tag + ": показ остаётся активен в AdsService")
        check(provider.is_session_active(),
                tag + ": сессия провайдера остаётся активной")
        check(_tree.paused, tag + ": paused остаётся true")
        check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                tag + ": звук остаётся заглушённым")
        check(provider._overlay != null and is_instance_valid(provider._overlay),
                tag + ": overlay остаётся")
        check(int(gs.player.coins) == coins,
                tag + ": без дополнительных 50 монет")
        check(String(gs.ads.active_request_id()) == request_id,
                tag + ": request_id активного показа не изменился")
        check(int(bridge.gameplay_start_calls) == start_calls,
                tag + ": GameplayAPI.start не вызван")


# ---------------------------------------------------------------- H1

## Rewarded: старые callbacks R1 (onOpen/onRewarded/onClose/onError),
## доставленные во время R2, не имеют НИКАКИХ побочных эффектов.
func _test_h1_rewarded_stale() -> void:
        _current = "stage11_1_h1_rewarded_stale"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("h1_rewarded_stale")
        var gs: Node = pair2[0]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        var provider := gs.ads.provider as YandexAdsProvider
        # --- R1: награждён и закрыт (успешный сценарий)
        var coins0: int = int(gs.player.coins)
        check(bool(gs.show_rewarded().get("ok", false)), "H(1): R1 начат")
        check(bridge.rewarded_queue.size() == 1, "H(1): callbacks R1 в очереди")
        var r1_cbs: Dictionary = bridge.rewarded_queue[0]
        bridge.rewarded_granted()
        check(int(gs.player.coins) == coins0 + 50,
                "H(1): R1 награждён ровно 50")
        bridge.rewarded_close(true)
        check(not provider.is_session_active() and not _tree.paused,
                "H(1): R1 завершён (сессия закрыта, ввод восстановлен)")
        check(bridge.rewarded_queue.is_empty(), "H(1): очередь R1 опустела")
        # --- R2: новая активная сессия
        check(bool(gs.show_rewarded().get("ok", false)), "H(1): R2 начат")
        check(provider.is_session_active() and _tree.paused,
                "H(1): R2 активна (сессия + paused)")
        check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "H(1): звук заглушён во время R2")
        check(provider._overlay != null and is_instance_valid(provider._overlay),
                "H(1): overlay R2 существует")
        var r2_id := String(gs.ads.active_request_id())
        check(r2_id != "", "H(1): у R2 свой request_id")
        var start_calls0: int = int(bridge.gameplay_start_calls)
        var stop_calls0: int = int(bridge.gameplay_stop_calls)
        var coins_r2 := coins0 + 50
        # --- старые callbacks R1, доставленные ВО ВРЕМЯ R2
        (r1_cbs["on_open"] as Callable).call()
        _check_show_untouched(gs, provider, bridge, r2_id, coins_r2,
                start_calls0, "H(1): старый onOpen(R1)")
        (r1_cbs["on_rewarded"] as Callable).call()
        _check_show_untouched(gs, provider, bridge, r2_id, coins_r2,
                start_calls0, "H(1): старый onRewarded(R1)")
        check(not provider._reward_seen,
                "H(1): старый onRewarded не изменил _reward_seen R2")
        (r1_cbs["on_close"] as Callable).call(true)
        _check_show_untouched(gs, provider, bridge, r2_id, coins_r2,
                start_calls0, "H(1): старый onClose(R1)")
        (r1_cbs["on_error"] as Callable).call("late_error")
        _check_show_untouched(gs, provider, bridge, r2_id, coins_r2,
                start_calls0, "H(1): старый onError(R1)")
        # --- только ТЕКУЩИЕ callbacks завершают R2
        bridge.rewarded_granted()
        check(int(gs.player.coins) == coins_r2 + 50,
                "H(1): текущий onRewarded(R2) — ровно +50")
        bridge.rewarded_close(true)
        check(not provider.is_session_active() and not _tree.paused,
                "H(1): текущий onClose(R2) закрыл сессию")
        check(not gs.ads.has_active_request(), "H(1): запрос R2 снят")
        check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "H(1): звук восстановлен")
        check(provider._overlay == null, "H(1): overlay R2 удалён")
        check(int(bridge.gameplay_start_calls) == start_calls0 + 1,
                "H(1): GameplayAPI.start ровно один за R2 (старые не звали)")
        check(int(bridge.gameplay_stop_calls) == stop_calls0,
                "H(1): GameplayAPI.stop не дублируется (старые callbacks не звали)")
        _drop_state(gs)
        _drop_sdk(sdk)
        await _tree.process_frame


# ---------------------------------------------------------------- H2

## Старый onRewarded(R1) во время R2: последующий текущий onClose(R2)
## БЕЗ награды обязан дать cancelled, а не completed.
func _test_h2_old_rewarded_not_completed() -> void:
        _current = "stage11_1_h2_old_rewarded"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("h2_old_rewarded")
        var gs: Node = pair2[0]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        var provider := gs.ads.provider as YandexAdsProvider
        # R1: успешный показ (granted + close)
        var coins0: int = int(gs.player.coins)
        check(bool(gs.show_rewarded().get("ok", false)), "H(2): R1 начат")
        var r1_cbs: Dictionary = bridge.rewarded_queue[0]
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(int(gs.player.coins) == coins0 + 50, "H(2): R1 награждён")
        # наблюдатель результатов закрытия
        var spy := {"n": 0, "last": ""}
        provider.ad_closed.connect(func(_id: String, res: String) -> void:
                spy["n"] = int(spy["n"]) + 1
                spy["last"] = res)
        # R2: показ начат, награда НЕ подтверждена
        check(bool(gs.show_rewarded().get("ok", false)), "H(2): R2 начат")
        check(provider.is_session_active(), "H(2): R2 активна")
        # старый onRewarded(R1) во время R2
        (r1_cbs["on_rewarded"] as Callable).call()
        check(int(gs.player.coins) == coins0 + 50,
                "H(2): старый onRewarded не начислил монеты")
        check(not provider._reward_seen,
                "H(2): _reward_seen R2 остался false")
        # текущий onClose(R2) без награды: cancelled, НЕ completed
        bridge.rewarded_close(true)
        check(int(spy["n"]) == 1 and String(spy["last"]) == AdsProvider.RESULT_CANCELLED,
                "H(2): onClose(R2) без награды — cancelled (не completed)")
        check(not provider.is_session_active() and not gs.ads.has_active_request(),
                "H(2): R2 корректно завершён")
        _drop_state(gs)
        _drop_sdk(sdk)
        await _tree.process_frame


# ---------------------------------------------------------------- H3

## Interstitial: старые callbacks I1 во время I2; счётчик показов и
## timestamp не растут от старого onOpen; только callbacks I2 завершают.
func _test_h3_interstitial_stale() -> void:
        _current = "stage11_1_h3_interstitial_stale"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("h3_interstitial_stale")
        var gs: Node = pair2[0]
        var plat: ControlledTimePlatform = pair2[1]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        var provider := gs.ads.provider as YandexAdsProvider
        var acc := {"earned": 0, "spent": 0}
        # заказы 1–4: без показа
        for n in range(1, 5):
                var oid := "story_%02d" % n
                _place_requirements(gs, gs.registry.get_order(oid))
                check(bool(gs.fulfill_order(oid).get("ok", false)),
                        "H(3): заказ %s выполнен" % oid)
        # --- I1: заказ 5, открытие при управляемом времени, закрытие
        plat.server_time = 1000.0
        _place_requirements(gs, gs.registry.get_order("story_05"))
        check(bool(gs.fulfill_order("story_05").get("ok", false)),
                "H(3): заказ 5 → I1 начат")
        check(bridge.interstitial_queue.size() == 1,
                "H(3): callbacks I1 в очереди")
        var i1_cbs: Dictionary = bridge.interstitial_queue[0]
        plat.server_time = 1100.0
        bridge.interstitial_open()
        check(int(gs.ads.interstitials_shown) == 1
                        and absf(gs.ads.last_interstitial_unix - 1100.0) < 0.001,
                "H(3): I1 показ зафиксирован в момент его onOpen (1100)")
        bridge.interstitial_close(true)
        check(not provider.is_session_active() and not _tree.paused,
                "H(3): I1 закрыт")
        # --- I2: заказ 10 (cooldown прошёл)
        plat.server_time = 2000.0
        for n in range(6, 10):
                var oid := "story_%02d" % n
                # открытия цепочек — штатно ремонтами (как в сюжетном пути)
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                _place_requirements(gs, gs.registry.get_order(oid))
                check(bool(gs.fulfill_order(oid).get("ok", false)),
                        "H(3): заказ %s выполнен" % oid)
        _place_requirements(gs, gs.registry.get_order("story_10"))
        check(bool(gs.fulfill_order("story_10").get("ok", false)),
                "H(3): заказ 10 → I2 начат")
        check(provider.is_session_active() and _tree.paused,
                "H(3): I2 активна")
        check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "H(3): звук заглушён во время I2")
        var coins_i2: int = int(gs.player.coins)
        var r2_id := String(gs.ads.active_request_id())
        var start_calls0: int = int(bridge.gameplay_start_calls)
        # --- старые callbacks I1 во время I2
        (i1_cbs["on_open"] as Callable).call()
        check(int(gs.ads.interstitials_shown) == 1,
                "H(3): старый onOpen(I1) НЕ увеличил interstitials_shown")
        check(absf(gs.ads.last_interstitial_unix - 1100.0) < 0.001,
                "H(3): старый onOpen(I1) НЕ изменил timestamp")
        _check_show_untouched(gs, provider, bridge, r2_id, coins_i2,
                start_calls0, "H(3): старый onOpen(I1)")
        (i1_cbs["on_close"] as Callable).call(true)
        _check_show_untouched(gs, provider, bridge, r2_id, coins_i2,
                start_calls0, "H(3): старый onClose(I1)")
        (i1_cbs["on_error"] as Callable).call("late_error")
        _check_show_untouched(gs, provider, bridge, r2_id, coins_i2,
                start_calls0, "H(3): старый onError(I1)")
        # --- только ТЕКУЩИЕ callbacks I2 фиксируют показ и завершают
        plat.server_time = 2100.0
        bridge.interstitial_open()
        check(int(gs.ads.interstitials_shown) == 2,
                "H(3): показ I2 зафиксирован ровно один раз")
        check(absf(gs.ads.last_interstitial_unix - 2100.0) < 0.001,
                "H(3): timestamp I2 = момент его собственного onOpen (2100)")
        bridge.interstitial_close(true)
        check(not provider.is_session_active() and not _tree.paused,
                "H(3): I2 закрыт, ввод восстановлен")
        check(not gs.ads.has_active_request(), "H(3): запрос I2 снят")
        check(int(bridge.gameplay_start_calls) == start_calls0 + 1,
                "H(3): GameplayAPI.start ровно один за I2")
        _drop_state(gs)
        _drop_sdk(sdk)
        await _tree.process_frame


# ---------------------------------------------------------------- H4

## Повторные ТЕКУЩИЕ callbacks: двойной onClose, onError после onClose,
## onClose после onError, поздние callbacks перед следующим показом.
func _test_h4_repeat_current_callbacks() -> void:
        _current = "stage11_1_h4_repeat"
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("h4_repeat")
        var gs: Node = pair2[0]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        var provider := gs.ads.provider as YandexAdsProvider
        var spy := {"n": 0, "last": ""}
        provider.ad_closed.connect(func(_id: String, res: String) -> void:
                spy["n"] = int(spy["n"]) + 1
                spy["last"] = res)
        # --- R1: granted + close (первое корректное завершение)
        check(bool(gs.show_rewarded().get("ok", false)), "H(4): R1 начат")
        var r1_cbs: Dictionary = bridge.rewarded_queue[0]
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(int(spy["n"]) == 1 and String(spy["last"]) == AdsProvider.RESULT_COMPLETED,
                "H(4): R1 завершён ровно одним сигналом (completed)")
        var start0: int = int(bridge.gameplay_start_calls)
        # --- двойной onClose текущего показа
        (r1_cbs["on_close"] as Callable).call(true)
        check(int(spy["n"]) == 1,
                "H(4): двойной onClose не завершает сессию дважды")
        check(int(bridge.gameplay_start_calls) == start0,
                "H(4): двойной onClose не дублирует GameplayAPI.start")
        # --- onError после текущего onClose
        (r1_cbs["on_error"] as Callable).call("late")
        check(int(spy["n"]) == 1 and not provider.is_session_active()
                        and not _tree.paused,
                "H(4): onError после onClose ничего не меняет")
        # --- onClose после текущего onError (R2 завершён ошибкой)
        check(bool(gs.show_rewarded().get("ok", false)), "H(4): R2 начат")
        var r2_cbs: Dictionary = bridge.rewarded_queue[0]
        bridge.rewarded_error()
        check(int(spy["n"]) == 2 and String(spy["last"]) == AdsProvider.RESULT_ERROR,
                "H(4): onError текущего показа завершает сессию (error)")
        var start1: int = int(bridge.gameplay_start_calls)
        (r2_cbs["on_close"] as Callable).call(true)
        check(int(spy["n"]) == 2 and int(bridge.gameplay_start_calls) == start1,
                "H(4): onClose после onError ничего не меняет")
        # --- поздние callbacks не затрагивают следующий показ
        check(bool(gs.show_rewarded().get("ok", false)), "H(4): R3 начат")
        var coins0: int = int(gs.player.coins)
        var r3_id := String(gs.ads.active_request_id())
        (r1_cbs["on_close"] as Callable).call(true)
        (r1_cbs["on_error"] as Callable).call("late")
        (r2_cbs["on_close"] as Callable).call(true)
        (r2_cbs["on_error"] as Callable).call("late")
        _check_show_untouched(gs, provider, bridge, r3_id, coins0, start1,
                "H(4): поздние callbacks (R1/R2)")
        check(int(spy["n"]) == 2, "H(4): лишних сигналов закрытия нет")
        # R3 завершается только СВОИМИ callbacks
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(int(spy["n"]) == 3 and not _tree.paused
                        and not provider.is_session_active(),
                "H(4): R3 закрыт штатно (completed)")
        check(int(gs.player.coins) == coins0 + 50,
                "H(4): награда R3 ровно 50")
        _drop_state(gs)
        _drop_sdk(sdk)
        await _tree.process_frame


# ---------------------------------------------------------------- I1

## Успешное удаление с отложенным success Promise: полный контракт
## (терминальный статус, busy, lifecycle, следующая операция, локаль).
func _test_i1_delete_success() -> void:
        _current = "stage11_1_i1_delete_ok"
        var triple := _stage11_1_async_state("i1_delete_ok")
        var gs: Node = triple[0]
        var bridge: AsyncCloudBridge = triple[2]
        bridge.set_data_manual = true
        gs.save_now()
        # --- подготовка: копия в облаке (write Promise отложен)
        check(bool(gs.cloud_check().get("ok", false)), "I(1): проверка пустого облака")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(1): облако пусто")
        check(bool(gs.cloud_upload(false).get("ok", false)), "I(1): upload начат")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE,
                "I(1): busy_write — Promise записи не завершён")
        check(int(bridge._pending_set.size()) == 1,
                "I(1): setData в очереди Promise (ручная доставка)")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(1): write + verify — synced")
        var coins0: int = int(gs.player.coins)
        var rev0: int = int(gs.revision)
        var wid0: String = String(gs.last_write_id)
        # --- удаление: Promise в полёте
        check(bool(gs.cloud_delete(true).get("ok", false)),
                "I(1): delete начат (confirmed=true)")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_DELETE,
                "I(1): busy_delete — Promise удаления в полёте")
        check(gs.cloud.is_busy(), "I(1): is_busy() == true во время удаления")
        check(String(bridge.storage.get(CLOUD_KEY, "")) != "",
                "I(1): ключ ещё не очищен (Promise не завершён)")
        # --- success Promise: контракт cloud_delete_completed
        bridge.deliver_set_ok()
        check(String(bridge.storage.get(CLOUD_KEY, "x")) == "",
                "I(1): ключ очищен в момент фактического успеха Promise")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(1): терминальный статус cloud_empty")
        check(not gs.cloud.is_busy(), "I(1): busy снят (не вечный busy_delete)")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "cloud_empty",
                "I(1): решение cloud_empty сохранено")
        # --- сразу возможна новая операция
        check(bool(gs.cloud_check().get("ok", false)),
                "I(1): новая cloud_check сразу после удаления")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(1): проверка подтверждает пустое облако")
        check(bool(gs.cloud_upload(false).get("ok", false)),
                "I(1): upload в подтверждённо пустое облако (без подтверждения)")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(1): повторный upload — synced (verify прошёл)")
        # --- локальный профиль не тронут удалением
        check(int(gs.player.coins) == coins0, "I(1): монеты не изменились")
        check(int(gs.revision) == rev0 and String(gs.last_write_id) == wid0,
                "I(1): ревизия и last_write_id не изменились")
        _drop_state(gs)
        await _tree.process_frame


# ---------------------------------------------------------------- I2

## Ошибка удаления (Promise отклонён): честный offline, busy снят,
## копия не удалена, повторная попытка возможна.
func _test_i2_delete_fail() -> void:
        _current = "stage11_1_i2_delete_fail"
        var triple := _stage11_1_async_state("i2_delete_fail")
        var gs: Node = triple[0]
        var bridge: AsyncCloudBridge = triple[2]
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "I(2): проверка облака")
        check(bool(gs.cloud_upload(false).get("ok", false)), "I(2): upload начат")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(2): копия в облаке (synced)")
        # --- удаление завершается ОШИБКОЙ Promise
        bridge.set_data_fail = true
        check(bool(gs.cloud_delete(true).get("ok", false)),
                "I(2): delete начат")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_OFFLINE,
                "I(2): отказ Promise -> честный offline (не успех)")
        check(not gs.cloud.is_busy(), "I(2): busy снят после ошибки")
        check(String(bridge.storage.get(CLOUD_KEY, "")) != "",
                "I(2): ключ НЕ считается удалённым")
        var dec := String(gs.cloud.last_read_info.get("decision", ""))
        check(dec != "cloud_empty" and String(gs.cloud.status) != CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(2): cloud_empty не показан")
        check(String(gs.cloud.status) != CloudSaveService.STATUS_SYNCED,
                "I(2): synced не показан")
        check(String(gs.cloud.last_error) == "network_error",
                "I(2): причина ошибки сохранена")
        # --- повторная попытка возможна
        bridge.set_data_fail = false
        check(bool(gs.cloud_delete(true).get("ok", false)),
                "I(2): повторная попытка начинается")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(2): повторное удаление успешно (cloud_empty)")
        check(not gs.cloud.is_busy(), "I(2): busy снят после повторной попытки")
        _drop_state(gs)
        await _tree.process_frame


# ---------------------------------------------------------------- I3

## Асинхронные callbacks: двойной success; success после отмены;
## late success старого delete во время нового cloud_check и нового
## upload. Старый callback не меняет статус и read info новой операции.
func _test_i3_delete_async_callbacks() -> void:
        _current = "stage11_1_i3_delete_async"
        var triple := _stage11_1_async_state("i3_delete_async")
        var gs: Node = triple[0]
        var bridge: AsyncCloudBridge = triple[2]
        var provider := gs.cloud.provider as YandexCloudSaveProvider
        bridge.set_data_manual = true
        gs.save_now()
        # --- подготовка: копия в облаке, synced
        check(bool(gs.cloud_check().get("ok", false)), "I(3): проверка облака")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(3): облако пусто")
        check(bool(gs.cloud_upload(false).get("ok", false)), "I(3): upload начат")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(3): подготовка — synced")
        var coins0: int = int(gs.player.coins)
        var rev0: int = int(gs.revision)
        # --- I3(1): двойной success — второй callback игнорируется
        check(bool(gs.cloud_delete(true).get("ok", false)), "I(3): delete начат (1)")
        check(int(bridge._pending_set.size()) == 1, "I(3): Promise удаления в очереди")
        var del_ok1: Callable = (bridge._pending_set[0] as Dictionary)["ok"]
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(3): первый success -> cloud_empty")
        del_ok1.call()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY
                        and not gs.cloud.is_busy(),
                "I(3): двойной success игнорируется (статус/busy не меняются)")
        # --- I3(2): success ПОСЛЕ отмены (смена провайдера до завершения)
        check(bool(gs.cloud_delete(true).get("ok", false)), "I(3): delete начат (2)")
        var del_ok2: Callable = (bridge._pending_set[0] as Dictionary)["ok"]
        gs.set_cloud_provider(provider)
        check(not gs.cloud.is_busy(),
                "I(3): смена провайдера отменила операцию (busy снят)")
        del_ok2.call()
        check(not gs.cloud.is_busy(),
                "I(3): поздний success отменённой операции игнорируется")
        check(not gs.cloud.has_fresh_read_info(),
                "I(3): отменённая операция не создала данных чтения")
        bridge.discard_pending_set()
        # --- I3(3): late success старого delete во время нового cloud_check
        bridge.get_data_manual = true
        check(bool(gs.cloud_delete(true).get("ok", false)), "I(3): delete начат (3)")
        gs.set_cloud_provider(provider)
        check(bool(gs.cloud_check().get("ok", false)), "I(3): новое чтение начато")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_READ,
                "I(3): busy_read новой операции")
        # очередь Promise: [старый delete] — доставлен ВО ВРЕМЯ чтения:
        # сервер реально очищает ключ, но сервис игнорирует чужой callback
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_READ
                        and gs.cloud.is_busy(),
                "I(3): late delete-ok не задел новую проверку (busy_read сохранён)")
        bridge.deliver_get_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(3): новое чтение завершилось честно (облако очищено сервером)")
        # --- I3(4): late success старого delete во время нового upload
        check(bool(gs.cloud_upload(false).get("ok", false)),
                "I(3): upload в подтверждённо пустое облако")
        bridge.deliver_set_ok()
        bridge.deliver_get_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(3): копия восстановлена (synced)")
        check(bool(gs.cloud_delete(true).get("ok", false)), "I(3): delete начат (4)")
        gs.set_cloud_provider(provider)
        check(bool(gs.cloud_check().get("ok", false)), "I(3): свежее чтение")
        bridge.deliver_get_ok()
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "I(3): решение same — upload разрешён")
        check(bool(gs.cloud_upload(false).get("ok", false)), "I(3): upload начат")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE,
                "I(3): busy_write новой операции")
        # очередь Promise: [старый delete, новый write] — старый доставлен первым
        check(int(bridge._pending_set.size()) == 2,
                "I(3): в очереди старый delete и новый write")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE
                        and gs.cloud.is_busy(),
                "I(3): late delete-ok во время upload не задел write-фазу")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "I(3): read info новой операции не изменён старым callback")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE,
                "I(3): write завершился — фаза verify (busy_write включает контрольное чтение)")
        bridge.deliver_get_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(3): verify прошёл — synced (операция не пострадала)")
        # --- локальный профиль не тронут ни одной операцией удаления
        check(int(gs.player.coins) == coins0, "I(3): монеты не изменились")
        check(int(gs.revision) == rev0, "I(3): ревизия не изменилась")
        _drop_state(gs)


# ---------------------------------------------------------------- I4

## UI панели облака (реальная сцена): busy-блокировка во время удаления,
## разблокировка после успеха/ошибки, нет вечного «Удаляем…», локальная
## игра работоспособна.
func _test_i4_delete_ui() -> void:
        _current = "stage11_1_i4_delete_ui"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "I(4): автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        # реальные Yandex-провайдеры с асинхронным мостом (Promise удаления
        # доставляется вручную — имитация реальной задержки SDK)
        var bridge := AsyncCloudBridge.new()
        bridge.set_data_manual = true
        var sdk := YandexSdk.new(bridge)
        sdk.initialize()
        gs.set_ads_provider(YandexAdsProvider.new(sdk))
        gs.set_cloud_provider(YandexCloudSaveProvider.new(sdk))
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var panel: Control = ui.get("cloud_panel")
        check(panel != null, "I(4): панель облака построена")
        if panel == null:
                return
        gs.save_now()
        # копия в облаке (write Promise отложен): проверка + upload
        check(bool(gs.cloud_check().get("ok", false)), "I(4): проверка пустого облака")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(4): облако пусто")
        check(bool(gs.cloud_upload(false).get("ok", false)), "I(4): upload начат")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(4): копия в облаке (synced)")
        ui.call("show_cloud", true)
        await _frames(3)
        check(panel.visible, "I(4): панель облака открыта")
        var del_btn: Button = panel.find_child("CloudDeleteButton", true, false)
        var check_btn: Button = panel.find_child("CloudCheckButton", true, false)
        var up_btn: Button = panel.find_child("CloudUploadButton", true, false)
        var dl_btn: Button = panel.find_child("CloudDownloadButton", true, false)
        var busy_label: Label = panel.find_child("CloudBusy", true, false)
        check(del_btn != null and del_btn.visible and not del_btn.disabled,
                "I(4): «Удалить облачную копию» видна и активна (decision same)")
        check(busy_label != null and not busy_label.visible,
                "I(4): busy-индикатор скрыт в простое")
        # --- удаление: подтверждение -> busy_delete
        if del_btn != null:
                del_btn.pressed.emit()
                await _frames(2)
                var conf: ConfirmationDialog = panel.find_child("CloudDeleteConfirm", true, false) as ConfirmationDialog
                check(conf != null and conf.visible,
                        "I(4): удаление требует подтверждения (диалог)")
                if conf != null:
                        conf.get_ok_button().pressed.emit()
                        await _frames(3)
                        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_DELETE,
                                "I(4): подтверждённое удаление — busy_delete")
                        check(gs.cloud.is_busy(), "I(4): is_busy() во время удаления")
                        check(busy_label != null and busy_label.visible,
                                "I(4): busy-индикатор виден («Удаляем…»)")
                        check(del_btn != null and del_btn.disabled
                                        and check_btn != null and check_btn.disabled
                                        and up_btn != null and up_btn.disabled
                                        and dl_btn != null and dl_btn.disabled,
                                "I(4): кнопки заблокированы во время удаления")
                        # успех Promise: контракта cloud_delete_completed
                        bridge.deliver_set_ok()
                        await _frames(3)
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "I(4): после успеха — cloud_empty")
        check(not gs.cloud.is_busy(), "I(4): busy снят после успеха")
        check(busy_label != null and not busy_label.visible,
                "I(4): busy-индикатор скрыт после успеха (нет вечного «Удаляем…»)")
        del_btn = panel.find_child("CloudDeleteButton", true, false) as Button
        check(del_btn != null and not del_btn.visible,
                "I(4): delete скрыта (decision cloud_empty)")
        check_btn = panel.find_child("CloudCheckButton", true, false) as Button
        up_btn = panel.find_child("CloudUploadButton", true, false) as Button
        check(check_btn != null and not check_btn.disabled
                        and up_btn != null and not up_btn.disabled,
                "I(4): кнопки снова доступны после успеха")
        # --- ошибка удаления: разблокировка по фактической доступности
        check(bool(gs.cloud_upload(false).get("ok", false)), "I(4): повторный upload")
        bridge.deliver_set_ok()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "I(4): копия восстановлена (synced)")
        await _frames(2)
        del_btn = panel.find_child("CloudDeleteButton", true, false) as Button
        check(del_btn != null and del_btn.visible and not del_btn.disabled,
                "I(4): delete снова видна и активна")
        if del_btn != null:
                del_btn.pressed.emit()
                await _frames(2)
                var conf2: ConfirmationDialog = panel.find_child("CloudDeleteConfirm", true, false) as ConfirmationDialog
                check(conf2 != null and conf2.visible,
                        "I(4): повторное удаление — диалог подтверждения")
                if conf2 != null:
                        conf2.get_ok_button().pressed.emit()
                        await _frames(3)
                        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_DELETE,
                                "I(4): busy_delete перед ошибкой")
                        # отказ Promise удаления
                        bridge.deliver_set_fail("network_error")
                        await _frames(3)
        check(String(gs.cloud.status) == CloudSaveService.STATUS_OFFLINE,
                "I(4): ошибка удаления — честный offline")
        check(not gs.cloud.is_busy(), "I(4): busy снят после ошибки")
        check(busy_label != null and not busy_label.visible,
                "I(4): busy-индикатор скрыт после ошибки (нет вечного «Удаляем…»)")
        check_btn = panel.find_child("CloudCheckButton", true, false) as Button
        check(check_btn != null and not check_btn.disabled,
                "I(4): кнопки снова доступны после ошибки (SDK доступен)")
        var status_label: Label = panel.find_child("CloudStatus", true, false)
        check(status_label != null and String(status_label.text) == Loc.t("cloud.status.offline"),
                "I(4): статус честно показывает offline (не успех)")
        # --- локальная игра остаётся работоспособной
        ui.call("show_cloud", false)
        await _frames(2)
        gs.skip_tutorial()
        _place_requirements(gs, gs.registry.get_order("story_01"))
        check(bool(gs.fulfill_order("story_01").get("ok", false)),
                "I(4): локальная игра работоспособна после операций удаления")
        # --- восстановить production-состояние автозагрузки
        ui.free()
        await _frames(2)
        gs.set_ads_provider(NullAdsProvider.new())
        gs.set_cloud_provider(NullCloudSaveProvider.new())
        _fresh_profile(gs)
        await _frames(2)
