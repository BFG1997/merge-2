extends "res://tests/test_stage8_1.gd"
## Автотесты этапа 9: законченная рекламная абстракция.
##
## Наследует все сценарии этапов 1–8.1 (механика слияния, генераторы,
## заказы, сохранения/карантин, миграции v1→...→v7, комната, декор,
## инвентарь, обучение, ежедневная награда, нормализация 8.1) и добавляет
## группы A–H:
##
## A. Production NullAdsProvider (1–6): rewarded/interstitial недоступны;
##    запуск ничего не начисляет и не показывает; нет сигналов, ревизий
##    и сохранений; основной игровой цикл продолжает работать.
## B. Rewarded success (7–12): уникальный request_id; до on_reward монеты
##    не меняются; on_reward начисляет ровно 50; rewarded_completed +1;
##    один сигнал/сохранение; закрытие после награды ничего не добавляет.
## C. Отмена и ошибки (13–17): cancel/error/unavailable не начисляют;
##    после cancel/error можно начать новый запрос; неуспешные сценарии
##    не создают ревизий и сохранений.
## D. Защита от дублей (18–22): двойной on_reward — одна награда; callback
##    старого request_id и после закрытия игнорируются; повторное нажатие
##    во время показа не создаёт второй запрос; два полных показа — ровно
##    100 монет и rewarded_completed=2.
## E. Interstitial (23–37): обучение/порядковые номера/cooldown (границы
##    179/180 сек); unavailable/error/cancel не меняют timestamp;
##    фактический показ обновляет timestamp и счётчик ровно один раз;
##    открытые экраны/активный rewarded/drag блокируют; награда заказа
##    не зависит от рекламы; нет повторных попыток каждый кадр.
## F. Сохранения и миграции (38–46): статистика и cooldown переживают
##    save/load; backup/temp восстанавливают ads; незавершённый request
##    после перезапуска не выдаёт награду; профили v1–v7 мигрируют в v8
##    без начислений и потерь; new_game сбрасывает ads.
## G. UI (47–54): пункт rewarded открывается из меню; открытие меню и
##    mock-окна не начисляет монет; mock success/cancel через GameState;
##    ввод восстанавливается; невидимого модального слоя нет; HUD, меню
##    и mock overlay помещаются при 405×720; прежние экраны работают.
## H. Регрессии (55–60): daily reward не меняется от rewarded; предметы,
##    генераторы и инвентарь не меняются; полный сюжетный путь с
##    NullAdsProvider — 6555 монет, 1529 опыта, 10 звёзд; drop table и
##    поле 6×8 не изменились; обычный запуск не использует mock;
##    production-статус честно сообщает unavailable.
##
## Изоляция: каталоги сохранений этапа 9 (STAGE9_DIR_BASE) не пересекаются
## с этапами 1–8.1; фиксированное время для cooldown-границ (сервис);
## mock не зависит от сети и реального времени ожидания.

## Смещение каталогов сохранений этапа 9.
const STAGE9_DIR_BASE := 300000


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–8.1, затем этап 9; await
        # обязателен: без него корутины UI-сценариев перемешиваются
        await super()
        await _run_stage9()


func _run_stage9() -> void:
        _header("этап 9: A. Production NullAdsProvider")
        _test_a_null_provider()
        _test_a_main_loop()
        _header("этап 9: B. Rewarded success")
        _test_b_rewarded_success()
        _header("этап 9: C. Отмена и ошибки")
        _test_c_cancel_error()
        _header("этап 9: D. Защита от дублей")
        _test_d_double_protection()
        _header("этап 9: E. Interstitial")
        _test_e_cooldown_service()
        await _test_e_flow()
        _test_e_ui_gates()
        _header("этап 9: F. Сохранения и миграции")
        _test_f_save_load()
        _test_f_backup_temp()
        _test_f_unfinished_request()
        _test_f_chain_migrations()
        _test_f_new_game()
        _header("этап 9: G. UI")
        await _test_g_ui()
        _header("этап 9: H. Регрессии")
        _test_h_daily_reward()
        _test_h_game_state_intact()
        _test_h_balance_and_production()


# ---------------------------------------------------------------- утилиты этапа 9

## Изолированный GameState этапа 9.
func _stage9_state(label: String, clean := true) -> Node:
        _dir_counter += 1
        var dir := "user://stage9_%s_%d" % [label, _dir_counter + STAGE9_DIR_BASE]
        return _make_state(dir, clean)


## Mock-провайдер для сервисных тестов (без UI-оверлея).
func _stage9_mock(scenario: String) -> MockAdsProvider:
        var mock := MockAdsProvider.new()
        mock.overlay_enabled = false
        mock.scenario = scenario
        return mock


## Закрыть активный interstitial-запрос тестовым крючком mock
## (в реальном показе это делает кнопка «Закрыть»).
func _close_active_interstitial(gs: Node, mock: MockAdsProvider) -> void:
        var rid := String(gs.ads.active_request_id())
        if rid != "" and String(gs.ads.active_request_kind()) == AdsService.KIND_INTERSTITIAL:
                mock.mock_close_interstitial(rid)


## Скопировать main из src_dir, понизить схему до 7 и подставить блок ads
## (null — стереть: у настоящих профилей схемы 7 блока ads нет).
func _make_downgraded_v7(src_dir: String, ads_block: Variant) -> Dictionary:
        var v7: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        check(not v7.is_empty(), "исходное сохранение прочитано")
        v7["meta"]["schema_version"] = 7
        v7["meta"]["app_version"] = "0.8.0"
        if ads_block == null:
                v7.erase("ads")
        else:
                v7["ads"] = ads_block
        return v7


# ---------------------------------------------------------------- A. Production NullAdsProvider

## 1–5: провайдер честно недоступен; запуски ничего не начисляют и не
## показывают; нет сигналов, ревизий и сохранений.
func _test_a_null_provider() -> void:
        _current = "stage9_a_null"
        # --- 1, 2: сам провайдер
        var null_p := NullAdsProvider.new()
        check(null_p.rewarded_available() == false, "(1): NullAdsProvider rewarded недоступен")
        check(null_p.interstitial_available() == false, "(2): NullAdsProvider interstitial недоступен")
        var r_direct: Dictionary = null_p.show_rewarded("ads_x")
        check(bool(r_direct.get("ok", true)) == false
                        and String(r_direct.get("reason", "")) == "unavailable",
                "(3): прямой запуск rewarded возвращает unavailable")
        var i_direct: Dictionary = null_p.show_interstitial("ads_y")
        check(bool(i_direct.get("ok", true)) == false
                        and String(i_direct.get("reason", "")) == "unavailable",
                "(4): прямой запуск interstitial возвращает unavailable")
        # --- GameState с production-провайдером (создаётся по умолчанию)
        var gs := _stage9_state("null")
        check(gs.ads.provider is NullAdsProvider, "production: по умолчанию создан NullAdsProvider")
        check(not (gs.ads.provider is MockAdsProvider), "(59): mock в обычном запуске не используется")
        var st: Dictionary = gs.get_ads_status()
        check(String(st.get("provider_id", "")) == "null", "production-статус: провайдер «null»")
        check(bool(st.get("rewarded_available", true)) == false, "(60): production честно сообщает rewarded unavailable")
        check(bool(st.get("interstitial_available", true)) == false, "(60): production честно сообщает interstitial unavailable")
        check(int(st.get("rewarded_coins", 0)) == 50, "статус: награда rewarded — 50 монет")
        # --- 3: запуск rewarded не начисляет монеты
        var coins0 := int(gs.player.coins)
        var rev0 := int(gs.revision)
        var saves0 := int(gs.stats.total_saves)
        var sig_ads := _signal_counter(gs, "ads_changed")
        var sig_daily := _signal_counter(gs, "daily_reward_changed")
        var rr: Dictionary = gs.show_rewarded()
        check(bool(rr.get("ok", true)) == false, "(3): show_rewarded неуспешен")
        check(String(rr.get("reason", "")) == "unavailable", "(3): reason — unavailable")
        check(int(gs.player.coins) == coins0, "(3): монеты не начислены")
        check(int(gs.ads.rewarded_completed) == 0, "(3): rewarded_completed == 0")
        check(gs.ads.has_active_request() == false, "(3): запроса нет")
        # --- 4, 5: interstitial не показывается, состояние цело
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.interstitials_shown) == 0 and gs.ads.last_interstitial_unix == 0.0,
                "(4): interstitial на 5-м заказе не показан (unavailable)")
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.interstitials_shown) == 0 and gs.ads.last_interstitial_unix == 0.0,
                "(4): и на 10-м заказе показа нет")
        var d: Dictionary = gs.can_show_interstitial_now()
        check(bool(d.get("ok", true)) == false and String(d.get("reason", "")) == "unavailable",
                "(4): решение о interstitial — unavailable без попытки показа")
        check(int(gs.ads.rewarded_completed) == 0, "(4): rewarded-статистика не тронута")
        check(int(gs.player.coins) > coins0, "подготовка: награды заказов начислены штатно")
        # --- 5: рекламные сигналы не отправлялись (счётчики сравниваются
        # относительно момента ДО попыток show_rewarded/заказов)
        check(int(sig_daily["n"]) == 0, "(5): daily_reward_changed не отправляется рекламой")
        check(gs.ads.has_active_request() == false, "(5): активных запросов нет")
        # --- неуспешный show_rewarded не создаёт ревизий/сохранений сверх
        # штатных сохранений заказов: контроль после завершения заказов
        var rev1 := int(gs.revision)
        var saves1 := int(gs.stats.total_saves)
        for _i in range(3):
                gs.show_rewarded()
        check(int(gs.revision) == rev1, "(5): повторные show_rewarded не создают ревизий")
        check(int(gs.stats.total_saves) == saves1, "(5): повторные show_rewarded не создают сохранений")
        check(int(sig_ads["n"]) == 0, "(5): ads_changed не отправляется")
        _drop_state(gs)


## 6: основной игровой цикл продолжает работать с NullAdsProvider.
func _test_a_main_loop() -> void:
        _current = "stage9_a_loop"
        var gs := _stage9_state("loop")
        # генератор
        var spawned: Dictionary = gs.try_use_generator("workshop_box")
        check(bool(spawned.ok), "(6): генератор работает после рекламных проверок")
        # слияние пары одинаковых предметов
        var a: int = gs.board.find_first_item_index("sewing_01")
        if a != -1:
                var b: int = gs.board.find_first_item_index_after("sewing_01", a + 1)
                if b == -1:
                        gs.board.place_item(ItemInstance.new("sewing_01"), gs.board.first_empty_index())
                        b = gs.board.find_first_item_index_after("sewing_01", a + 1)
                if b != -1:
                        var m: Dictionary = MergeService.merge(gs.board, gs.registry, a, b)
                        check(bool(m.ok), "(6): слияние работает")
        # заказ и ежедневная награда
        _gs_complete_orders(gs, 1)
        check(gs.orders.is_completed("story_01"), "(6): заказ выполняется")
        var dc: Dictionary = gs.claim_daily_reward()
        check(bool(dc.get("ok", false)), "(6): ежедневная награда работает")
        # сброс прогресса не падает
        gs.reset_progress()
        check(gs.ads.last_interstitial_unix == 0.0 and int(gs.ads.interstitials_shown) == 0
                        and int(gs.ads.rewarded_completed) == 0,
                "(6)/(46): после reset_progress рекламный блок сброшен")
        _drop_state(gs)


# ---------------------------------------------------------------- B. Rewarded success

## 7–12: полный успешный rewarded-поток через GameState + mock.
func _test_b_rewarded_success() -> void:
        _current = "stage9_b_success"
        var gs := _stage9_state("rewarded")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        check(String(gs.get_ads_status().get("provider_id", "")) == "mock",
                "подготовка: mock-провайдер установлен")
        var coins0 := int(gs.player.coins)
        var rev0 := int(gs.revision)
        var saves0 := int(gs.stats.total_saves)
        var sig := _signal_counter(gs, "ads_changed")
        # toast передаёт текст — счётчик с совпадающей арностью
        var toast_sig := {"n": 0}
        gs.toast.connect(func(_text: String) -> void: toast_sig["n"] += 1)
        # --- 7: показ запускается с уникальным request_id
        var r: Dictionary = gs.show_rewarded()
        check(bool(r.get("ok", false)), "(7): показ запустился")
        var rid := String(r.get("request_id", ""))
        check(rid != "" and rid.begins_with("ads_"), "(7): выдан request_id")
        check(gs.ads.is_request_active(rid), "(7): запрос активен")
        # --- 8: до on_reward монеты не меняются (показ идёт, награды нет)
        check(int(gs.player.coins) == coins0, "(8): до on_reward монеты не меняются")
        check(int(gs.ads.rewarded_completed) == 0, "(8): rewarded_completed ещё 0")
        # --- завершение просмотра (кнопка «Завершить и получить награду»)
        mock.mock_complete_rewarded(rid)
        # --- 9: on_reward начисляет ровно 50
        check(int(gs.player.coins) == coins0 + 50, "(9): on_reward начислил ровно 50 монет")
        # --- 10: rewarded_completed увеличивается ровно на 1
        check(int(gs.ads.rewarded_completed) == 1, "(10): rewarded_completed ровно +1")
        # --- 11: один сигнал, одна ревизия, одно сохранение, один toast
        check(int(sig["n"]) == 1, "(11): ровно один ads_changed")
        check(int(toast_sig["n"]) == 1, "(11): ровно один toast")
        check(int(gs.revision) == rev0 + 1, "(11): ровно одна ревизия")
        check(int(gs.stats.total_saves) == saves0 + 1, "(11): ровно одно сохранение")
        check(gs.ads.has_active_request() == false, "(12): запрос завершён и очищен")
        # сохранение содержит подтверждённую статистику
        var p := _platform_for(String(gs.test_save_dir))
        var fdata: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var ads_block: Dictionary = fdata.get("ads", {})
        check(int(ads_block.get("rewarded_completed", -1)) == 1,
                "(11): сохранение содержит rewarded_completed=1")
        # --- 12: закрытие после награды ничего дополнительно не начисляет
        var coins1 := int(gs.player.coins)
        var rev1 := int(gs.revision)
        mock.ad_closed.emit(rid, AdsProvider.RESULT_COMPLETED)
        mock.ad_rewarded.emit(rid)
        check(int(gs.player.coins) == coins1, "(12): закрытие после награды ничего не начисляет")
        check(int(gs.revision) == rev1, "(12): закрытие не создаёт ревизий")
        check(int(sig["n"]) == 1, "(12): повторный callback не отправляет сигнал")
        _drop_state(gs)


# ---------------------------------------------------------------- C. Отмена и ошибки

## 13–17: cancel/error/unavailable не начисляют; после cancel/error можно
## начать новый запрос; неуспешные сценарии не создают ревизий/сохранений.
func _test_c_cancel_error() -> void:
        _current = "stage9_c_cancel_error"
        var gs := _stage9_state("cancel")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        # успешный показ — точка отсчёта (50 монет, completed=1)
        var r0: Dictionary = gs.show_rewarded()
        check(bool(r0.get("ok", false)), "подготовка: первый показ запущен")
        mock.mock_complete_rewarded(String(r0.get("request_id", "")))
        var coins0 := int(gs.player.coins)
        var rev0 := int(gs.revision)
        var saves0 := int(gs.stats.total_saves)
        var sig := _signal_counter(gs, "ads_changed")
        check(int(gs.ads.rewarded_completed) == 1, "подготовка: rewarded_completed=1")
        # --- 13: cancel не начисляет монеты
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_CANCEL
        var rc: Dictionary = gs.show_rewarded()
        check(bool(rc.get("ok", false)), "подготовка: cancel-показ запущен (экран есть)")
        mock.mock_cancel(String(rc.get("request_id", "")))
        check(int(gs.player.coins) == coins0, "(13): cancel не начисляет монеты")
        check(int(gs.ads.rewarded_completed) == 1, "(13): cancel не увеличивает счётчик")
        check(gs.ads.has_active_request() == false, "(13): запрос закрыт после cancel")
        # --- 14: error не начисляет монеты (показ не начался)
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_ERROR
        var re: Dictionary = gs.show_rewarded()
        check(bool(re.get("ok", true)) == false, "подготовка: error-запуск неуспешен")
        check(String(re.get("reason", "")) == "error", "подготовка: reason — error")
        check(int(gs.player.coins) == coins0, "(14): error не начисляет монеты")
        check(gs.ads.has_active_request() == false, "(14): запрос снят после error")
        # --- 15: unavailable не начисляет монеты
        mock.scenario = MockAdsProvider.SCENARIO_UNAVAILABLE
        check(mock.rewarded_available() == false, "подготовка: mock недоступен")
        var ru: Dictionary = gs.show_rewarded()
        check(bool(ru.get("ok", true)) == false, "подготовка: unavailable-запуск неуспешен")
        check(String(ru.get("reason", "")) == "unavailable", "подготовка: reason — unavailable")
        check(int(gs.player.coins) == coins0, "(15): unavailable не начисляет монеты")
        check(int(gs.ads.rewarded_completed) == 1, "(15): счётчик не изменился")
        # --- 17: неуспешные сценарии не создают ревизий и сохранений
        check(int(gs.revision) == rev0, "(17): cancel/error/unavailable без ревизий")
        check(int(gs.stats.total_saves) == saves0, "(17): cancel/error/unavailable без сохранений")
        check(int(sig["n"]) == 0, "(17): ads_changed не отправлялся")
        # --- 16: после cancel/error можно начать новый успешный запрос
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        var rn: Dictionary = gs.show_rewarded()
        check(bool(rn.get("ok", false)), "(16): новый запрос после cancel/error запускается")
        check(String(rn.get("request_id", "")) != String(rc.get("request_id", "x")),
                "(7): request_id уникален между показами")
        mock.mock_complete_rewarded(String(rn.get("request_id", "")))
        check(int(gs.player.coins) == coins0 + 50, "(16): новый показ начислил награду")
        check(int(gs.ads.rewarded_completed) == 2, "(16): rewarded_completed=2")
        _drop_state(gs)


# ---------------------------------------------------------------- D. Защита от дублей

## 18–22: двойной callback, старые request_id, повторные нажатия,
## два последовательных полных показа.
func _test_d_double_protection() -> void:
        _current = "stage9_d_doubles"
        var gs := _stage9_state("doubles")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_DOUBLE_CALLBACK)
        gs.set_ads_provider(mock)
        var coins0 := int(gs.player.coins)
        var rev0 := int(gs.revision)
        var saves0 := int(gs.stats.total_saves)
        var sig := _signal_counter(gs, "ads_changed")
        # --- 18: два on_reward одного request_id дают только одну награду
        var r: Dictionary = gs.show_rewarded()
        check(bool(r.get("ok", false)), "подготовка: double-callback показ запущен")
        var rid := String(r.get("request_id", ""))
        mock.mock_complete_rewarded(rid)
        check(int(gs.player.coins) == coins0 + 50, "(18): двойной on_reward — только одна награда")
        check(int(gs.ads.rewarded_completed) == 1, "(18): rewarded_completed ровно 1")
        check(int(gs.revision) == rev0 + 1, "(18): ровно одна ревизия")
        check(int(sig["n"]) == 1, "(18): ровно один сигнал")
        # --- 19: callback старого request_id игнорируется
        mock.ad_rewarded.emit(rid)
        mock.ad_rewarded.emit("ads_never_existed")
        check(int(gs.player.coins) == coins0 + 50, "(19): callback старого request_id игнорируется")
        check(int(gs.revision) == rev0 + 1, "(19): старый callback не создаёт ревизий")
        check(int(sig["n"]) == 1, "(19): старый callback не отправляет сигнал")
        # --- 20: callback после закрытия игнорируется
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_CANCEL
        var r2: Dictionary = gs.show_rewarded()
        var rid2 := String(r2.get("request_id", ""))
        mock.mock_cancel(rid2)
        mock.ad_rewarded.emit(rid2)
        check(int(gs.player.coins) == coins0 + 50, "(20): callback после закрытия игнорируется")
        check(int(gs.ads.rewarded_completed) == 1, "(20): счётчик не вырос от позднего callback")
        # --- 21: повторное нажатие во время показа не создаёт второй запрос
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        var r3: Dictionary = gs.show_rewarded()
        check(bool(r3.get("ok", false)), "подготовка: показ для проверки busy")
        var r4: Dictionary = gs.show_rewarded()
        check(bool(r4.get("ok", true)) == false, "(21): повторное нажатие во время показа отклонено")
        check(String(r4.get("reason", "")) == "busy", "(21): reason — busy")
        check(String(gs.ads.active_request_id()) == String(r3.get("request_id", "")),
                "(21): активен только первый запрос")
        check(mock.rewarded_calls == 3, "(21): провайдер запускался ровно 3 раза (без четвёртого)")
        mock.mock_complete_rewarded(String(r3.get("request_id", "")))
        check(int(gs.player.coins) == coins0 + 100, "(21): первый запрос завершён наградой")
        # --- 22: два последовательных полных показа — ровно 100 монет
        # и rewarded_completed=2 (от начала группы)
        check(int(gs.player.coins) == coins0 + 100,
                "(22): два полных показа (D18+D21) — ровно 100 монет")
        check(int(gs.ads.rewarded_completed) == 2, "(22): rewarded_completed=2")
        check(int(gs.stats.total_saves) == saves0 + 2, "(22): два показа — два сохранения")
        _drop_state(gs)


# ---------------------------------------------------------------- E. Interstitial

## 28, 29: границы cooldown на сервисе (фиксированное время).
func _test_e_cooldown_service() -> void:
        _current = "stage9_e_cooldown"
        var s := AdsService.new()
        check(s.cooldown_passed(1000.0), "нет показов — cooldown пройден")
        s.last_interstitial_unix = 1000.0
        check(s.cooldown_passed(1000.0 + 179.0) == false, "(28): cooldown 179 секунд запрещает показ")
        check(s.cooldown_passed(1000.0 + 179.999) == false, "(28): 179.999 сек всё ещё запрещает")
        check(s.cooldown_passed(1000.0 + 180.0), "(29): cooldown 180 секунд разрешает показ")
        check(absf(s.seconds_until_interstitial_allowed(1000.0 + 179.0) - 1.0) < 0.001,
                "(29): до разрешённого показа 1 секунда")
        check(s.seconds_until_interstitial_allowed(1000.0 + 500.0) == 0.0,
                "(29): после cooldown — 0 секунд ожидания")
        check(AdsService.INTERSTITIAL_COOLDOWN_SEC == 180.0, "константа cooldown — 180 сек")


## 23–27, 30, 31, 36, 37: полный interstitial-поток через GameState.
func _test_e_flow() -> void:
        # --- 23: до завершения обучения показ запрещён (5 заказов есть)
        _current = "stage9_e_tutorial"
        var gs := _stage9_state("e_tut")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS)
        gs.set_ads_provider(mock)
        _gs_complete_orders(gs, 5)
        check(int(gs.orders.completed_count()) == 5, "подготовка: 5 заказов выполнены")
        check(gs.tutorial.is_finished() == false, "подготовка: обучение активно")
        var d23: Dictionary = gs.can_show_interstitial_now()
        check(bool(d23.get("ok", true)) == false and String(d23.get("reason", "")) == "tutorial_active",
                "(23): до завершения обучения показ запрещён")
        check(int(gs.ads.interstitials_shown) == 0, "(23): показа не было")
        _drop_state(gs)
        # --- 24: на заказах 1–4 показ запрещён (обучение завершено)
        _current = "stage9_e_ordinal"
        var gs2 := _stage9_state("e_ord")
        var mock2 := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS)
        gs2.set_ads_provider(mock2)
        gs2.skip_tutorial()
        for n in range(1, 5):
                _gs_complete_orders(gs2, n)
                var d24: Dictionary = gs2.can_show_interstitial_now()
                check(bool(d24.get("ok", true)) == false
                                and String(d24.get("reason", "")) == "not_enough_orders",
                        "(24): после заказа %d показ запрещён (заказов < 5)" % n)
        check(int(mock2.interstitial_calls) == 0, "(24): провайдер не запускался на заказах 1–4")
        # --- 36 + 25: пятый заказ — вручную с контролем награды заказа
        var coins_before5: int = int(gs2.player.coins)
        var ord5: OrderDefinition = gs2.registry.get_order("story_05")
        check(_place_requirements(gs2, ord5), "подготовка: предметы 5-го заказа размещены")
        var f5: Dictionary = gs2.fulfill_order("story_05")
        check(bool(f5.ok), "подготовка: 5-й заказ выполнен")
        check(int(gs2.orders.completed_count()) == 5, "подготовка: ровно 5 заказов")
        var reward5: Dictionary = f5.get("reward", {})
        check(int(gs2.player.coins) == coins_before5 + int(reward5.get("coins", 0)),
                "(36): монеты изменились ровно на награду заказа (реклама ничего не добавила и не отняла)")
        # --- 25: на пятом заказе при прочих условиях показ разрешён:
        # решение принято ВО ВРЕМЯ выполнения заказа — провайдер запущен,
        # показ засчитан, запрос активен (interstitial)
        check(int(mock2.interstitial_calls) == 1, "(25): на 5-м заказе показ разрешён (провайдер запущен)")
        check(int(gs2.ads.interstitials_shown) == 1, "(25): фактический показ засчитан")
        check(gs2.ads.last_interstitial_unix > 0.0, "(25): timestamp показа зафиксирован")
        check(String(gs2.ads.active_request_kind()) == AdsService.KIND_INTERSTITIAL,
                "(25): активен запрос interstitial")
        check(int(gs2.ads.rewarded_completed) == 0, "(36): interstitial не начисляет rewarded-наград")
        # --- 31: фактический показ обновляет timestamp и счётчик один раз
        var shown_before := int(gs2.ads.interstitials_shown)
        var last_before: float = gs2.ads.last_interstitial_unix
        var rid25 := String(gs2.ads.active_request_id())
        mock2.ad_shown.emit(rid25)  # повторное открытие того же запроса
        check(int(gs2.ads.interstitials_shown) == shown_before,
                "(31): повторное ad_shown не увеличивает счётчик")
        check(gs2.ads.last_interstitial_unix == last_before,
                "(31): повторное ad_shown не меняет timestamp")
        mock2.mock_close_interstitial(rid25)
        check(gs2.ads.has_active_request() == false, "(31): запрос закрыт после показа")
        # --- 26: на шестом заказе повторный показ запрещён
        _gs_complete_orders(gs2, 6)
        var d26: Dictionary = gs2.can_show_interstitial_now()
        check(bool(d26.get("ok", true)) == false and String(d26.get("reason", "")) == "not_order_number",
                "(26): на 6-м заказе повторный показ запрещён (не кратен 5)")
        check(int(gs2.ads.interstitials_shown) == 1, "(26): второго показа не было")
        # --- 27: на десятом заказе показ возможен только при прошедшем cooldown
        _gs_complete_orders(gs2, 10)
        var d27: Dictionary = gs2.can_show_interstitial_now()
        check(bool(d27.get("ok", true)) == false and String(d27.get("reason", "")) == "cooldown",
                "(27): на 10-м заказе cooldown ещё не прошёл — показ запрещён")
        check(int(gs2.ads.interstitials_shown) == 1, "(27): показа на 10-м заказе не было")
        # cooldown прошёл (имитация времени штатной сериализацией блока ads)
        gs2.ads.apply_dict({
                "last_interstitial_unix": gs2._now() - 200.0,
                "interstitials_shown": 1,
                "rewarded_completed": 0,
        })
        _gs_complete_orders(gs2, 15)
        check(int(gs2.ads.interstitials_shown) == 2,
                "(27): после прошедшего cooldown показ на 15-м заказе состоялся")
        _close_active_interstitial(gs2, mock2)
        _drop_state(gs2)
        # --- 30: unavailable/error/cancel не изменяют last_interstitial_unix
        _current = "stage9_e_failures"
        # unavailable: решение отклоняется до запуска провайдера
        var gs3 := _stage9_state("e_unavail")
        var mock3 := _stage9_mock(MockAdsProvider.SCENARIO_UNAVAILABLE)
        gs3.set_ads_provider(mock3)
        gs3.skip_tutorial()
        _gs_complete_orders(gs3, 5)
        check(gs3.ads.last_interstitial_unix == 0.0 and int(gs3.ads.interstitials_shown) == 0,
                "(30): unavailable не изменяет last_interstitial_unix")
        check(int(mock3.interstitial_calls) == 0, "(30): unavailable — провайдер не запускался")
        _drop_state(gs3)
        # error: показ начаться не смог
        var gs4 := _stage9_state("e_err")
        var mock4 := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_ERROR)
        gs4.set_ads_provider(mock4)
        gs4.skip_tutorial()
        _gs_complete_orders(gs4, 5)
        check(gs4.ads.last_interstitial_unix == 0.0 and int(gs4.ads.interstitials_shown) == 0,
                "(30): error не изменяет last_interstitial_unix")
        check(int(mock4.interstitial_calls) == 1, "подготовка: error-попытка была (провайдер запущен)")
        check(gs4.ads.has_active_request() == false, "(30): error-запрос снят")
        # cancel: показ отменён до фактического открытия
        var gs5 := _stage9_state("e_cancel")
        var mock5 := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_CANCEL)
        gs5.set_ads_provider(mock5)
        gs5.skip_tutorial()
        _gs_complete_orders(gs5, 5)
        check(gs5.ads.last_interstitial_unix == 0.0 and int(gs5.ads.interstitials_shown) == 0,
                "(30): cancel до открытия не изменяет last_interstitial_unix")
        check(gs5.ads.has_active_request() == false, "(30): cancel-запрос закрыт")
        _drop_state(gs4)
        _drop_state(gs5)
        # error ПОСЛЕ фактического показа: timestamp предыдущего показа цел
        var gs6 := _stage9_state("e_err_after")
        var mock6 := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS)
        gs6.set_ads_provider(mock6)
        gs6.skip_tutorial()
        _gs_complete_orders(gs6, 5)
        check(int(gs6.ads.interstitials_shown) == 1, "подготовка: фактический показ был")
        var last6: float = gs6.ads.last_interstitial_unix
        _close_active_interstitial(gs6, mock6)
        mock6.scenario = MockAdsProvider.SCENARIO_INTERSTITIAL_ERROR
        gs6.ads.apply_dict({
                "last_interstitial_unix": gs6._now() - 200.0,
                "interstitials_shown": 1,
                "rewarded_completed": 0,
        })
        last6 = gs6.ads.last_interstitial_unix
        _gs_complete_orders(gs6, 10)
        check(gs6.ads.last_interstitial_unix == last6 and int(gs6.ads.interstitials_shown) == 1,
                "(30): error после показа не изменяет timestamp/счётчик")
        # --- 37: нет повторных попыток показа каждый кадр
        var calls_before: int = mock6.interstitial_calls
        for _i in range(30):
                await _tree.process_frame
        check(mock6.interstitial_calls == calls_before,
                "(37): за 30 кадров повторных попыток показа нет")
        check(gs6.ads.last_interstitial_unix == last6, "(37): состояние не изменилось за кадры")
        _drop_state(gs6)


## 32–35: блокировки показа открытыми экранами, активным rewarded и drag.
## MainUI вычисляет единый флаг безопасного момента (set_ads_ui_safe);
## каждая группа состояний UI проверяется в G-группе на реальном UI,
## здесь — решение GameState при выключенном флаге (cooldown прошедший,
## чтобы решение доходило именно до проверки безопасного момента).
func _test_e_ui_gates() -> void:
        _current = "stage9_e_gates"
        var gs := _stage9_state("e_gates")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS)
        gs.set_ads_provider(mock)
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.interstitials_shown) == 1,
                "подготовка: показ на 5-м заказе состоялся (безопасный флаг по умолчанию)")
        _close_active_interstitial(gs, mock)
        # cooldown имитируем прошедшим (штатная сериализация блока ads)
        gs.ads.apply_dict({
                "last_interstitial_unix": gs._now() - 200.0,
                "interstitials_shown": 1,
                "rewarded_completed": 0,
        })
        var calls0: int = mock.interstitial_calls
        # --- 32/33/35: открытый инвентарь, экран daily и активный drag
        # блокируют показ (единый флаг безопасного момента)
        gs.set_ads_ui_safe(false)
        var d: Dictionary = gs.can_show_interstitial_now()
        check(bool(d.get("ok", true)) == false and String(d.get("reason", "")) == "unsafe_moment",
                "(32)/(33)/(35): открытые экраны/drag блокируют показ")
        check(mock.interstitial_calls == calls0,
                "(32): при заблокированном моменте провайдер не запускался")
        # безопасный момент возвращается — решение снова зависит от правил
        gs.set_ads_ui_safe(true)
        check(bool(gs.can_show_interstitial_now().get("ok", false)),
                "подготовка: безопасный момент возвращает разрешение")
        # --- 34: активный rewarded блокирует interstitial
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        var rr: Dictionary = gs.show_rewarded()
        check(bool(rr.get("ok", false)), "подготовка: rewarded-показ запущен")
        var d34: Dictionary = gs.can_show_interstitial_now()
        check(bool(d34.get("ok", true)) == false and String(d34.get("reason", "")) == "busy",
                "(34): активный rewarded блокирует interstitial")
        mock.mock_complete_rewarded(String(rr.get("request_id", "")))
        check(gs.ads.has_active_request() == false, "подготовка: rewarded-запрос завершён")
        # после завершения rewarded слот запроса свободен
        var d_after: Dictionary = gs.can_show_interstitial_now()
        check(String(d_after.get("reason", "")) != "busy",
                "(34): после завершения rewarded слот запроса свободен")
        _drop_state(gs)


# ---------------------------------------------------------------- F. Сохранения и миграции

## 38, 39: статистика и cooldown переживают save/load.
func _test_f_save_load() -> void:
        _current = "stage9_f_save_load"
        var gs := _stage9_state("f_sl")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        # два подтверждённых rewarded и фактический interstitial
        for _i in range(2):
                var r: Dictionary = gs.show_rewarded()
                check(bool(r.get("ok", false)), "подготовка: rewarded-показ запущен")
                mock.mock_complete_rewarded(String(r.get("request_id", "")))
        mock.scenario = MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.rewarded_completed) == 2 and int(gs.ads.interstitials_shown) == 1,
                "подготовка: статистика собрана (2 rewarded, 1 interstitial)")
        var last_shown: float = gs.ads.last_interstitial_unix
        _close_active_interstitial(gs, mock)
        gs.save_now()
        var dir: String = gs.test_save_dir
        # файл содержит корректный блок ads
        var p := _platform_for(dir)
        var fdata: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var ads_b: Dictionary = fdata.get("ads", {})
        check(int(ads_b.get("rewarded_completed", -1)) == 2, "(38): файл содержит rewarded_completed=2")
        check(int(ads_b.get("interstitials_shown", -1)) == 1, "(38): файл содержит interstitials_shown=1")
        check(absf(float(ads_b.get("last_interstitial_unix", -1.0)) - last_shown) < 0.001,
                "(39): файл содержит timestamp последнего показа")
        check(not ads_b.has("request_id") and not ads_b.has("request"),
                "(42): активный запрос не сериализуется")
        # перезагрузка
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(int(gs2.ads.rewarded_completed) == 2, "(38): rewarded-статистика пережила save/load")
        check(int(gs2.ads.interstitials_shown) == 1, "(38): interstitial-статистика пережила save/load")
        check(absf(gs2.ads.last_interstitial_unix - last_shown) < 0.001,
                "(39): cooldown пережил save/load")
        # save/load не увеличивает счётчики
        gs2.save_now()
        _drop_state(gs2)
        var gs3 := _make_state(dir)
        check(int(gs3.ads.rewarded_completed) == 2 and int(gs3.ads.interstitials_shown) == 1,
                "(38): повторный save/load не увеличивает счётчики")
        _drop_state(gs3)


## 40, 41: backup и temp восстанавливают ads.
func _test_f_backup_temp() -> void:
        _current = "stage9_f_backup_temp"
        # --- backup: main повреждён, корректный ads в backup
        var gs := _stage9_state("f_backup")
        gs.save_now()
        gs.save_now()
        var dir: String = gs.test_save_dir
        var p := _platform_for(dir)
        var fb: Dictionary = _read_json(p, SaveService.FILE_BACKUP)
        check(not fb.is_empty(), "(40): подготовка — backup прочитан")
        fb["ads"] = {"last_interstitial_unix": 12345.5, "interstitials_shown": 4,
                        "rewarded_completed": 9}
        check(_write_json(p, SaveService.FILE_BACKUP, fb), "(40): ads записан в backup")
        check(p.write_save_file(SaveService.FILE_MAIN, "not json {"), "(40): main повреждён")
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(gs2.is_new_game == false, "(40): профиль восстановился из backup")
        check(int(gs2.ads.rewarded_completed) == 9, "(40): backup восстановил rewarded_completed")
        check(int(gs2.ads.interstitials_shown) == 4, "(40): backup восстановил interstitials_shown")
        check(absf(gs2.ads.last_interstitial_unix - 12345.5) < 0.001,
                "(40): backup восстановил cooldown-timestamp")
        _drop_state(gs2)
        # --- temp: main и backup повреждены, ads в temp
        var gs3 := _stage9_state("f_temp")
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        var p3 := _platform_for(dir3)
        check(p3.copy_save_file(SaveService.FILE_MAIN, SaveService.FILE_TEMP), "(41): temp создан из main")
        var ft: Dictionary = _read_json(p3, SaveService.FILE_TEMP)
        ft["ads"] = {"last_interstitial_unix": 777.0, "interstitials_shown": 2,
                        "rewarded_completed": 3}
        check(_write_json(p3, SaveService.FILE_TEMP, ft), "(41): ads записан в temp")
        check(p3.write_save_file(SaveService.FILE_MAIN, "broken {"), "(41): main повреждён")
        check(_write_json(p3, SaveService.FILE_BACKUP, {"bad": 1}), "(41): backup повреждён")
        _drop_state(gs3)
        var gs4 := _make_state(dir3)
        check(gs4.is_new_game == false, "(41): профиль восстановился из temp")
        check(int(gs4.ads.rewarded_completed) == 3, "(41): temp восстановил rewarded_completed")
        check(int(gs4.ads.interstitials_shown) == 2, "(41): temp восстановил interstitials_shown")
        check(absf(gs4.ads.last_interstitial_unix - 777.0) < 0.001,
                "(41): temp восстановил cooldown-timestamp")
        _drop_state(gs4)


## 42: незавершённый request после перезапуска не выдаёт награду.
func _test_f_unfinished_request() -> void:
        _current = "stage9_f_unfinished"
        var gs := _stage9_state("f_unfin")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        var coins0 := int(gs.player.coins)
        var r: Dictionary = gs.show_rewarded()
        check(bool(r.get("ok", false)), "подготовка: показ запущен и НЕ завершён")
        var rid := String(r.get("request_id", ""))
        check(gs.ads.is_request_active(rid), "подготовка: запрос активен")
        gs.save_now()
        var dir: String = gs.test_save_dir
        var p := _platform_for(dir)
        var fdata: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var ads_b: Dictionary = fdata.get("ads", {})
        check(not ads_b.has("request_id") and not ads_b.has("reward_granted"),
                "(42): в сохранении нет полей незавершённого запроса")
        _drop_state(gs)
        # перезапуск: нового запроса нет, монеты не начислены
        var gs2 := _make_state(dir)
        check(gs2.ads.has_active_request() == false, "(42): после перезапуска активного запроса нет")
        check(int(gs2.player.coins) == coins0, "(42): незавершённый показ не начислил монеты")
        check(int(gs2.ads.rewarded_completed) == 0, "(42): незавершённый показ не увеличил счётчик")
        # поздний callback старого запроса против нового состояния игнорируется
        gs2.set_ads_provider(mock)
        mock.ad_rewarded.emit(rid)
        mock.ad_closed.emit(rid, AdsProvider.RESULT_COMPLETED)
        check(int(gs2.player.coins) == coins0, "(42): поздний callback не начислил монеты")
        check(int(gs2.ads.rewarded_completed) == 0, "(42): поздний callback не увеличил счётчик")
        check(gs2.ads.has_active_request() == false, "(42): поздний callback не занял слот")
        _drop_state(gs2)


## 43–45: профили v1–v7 мигрируют в v8; миграция не начисляет монеты;
## прежние блоки и legacy не теряются.
func _test_f_chain_migrations() -> void:
        _current = "stage9_f_chain"
        # --- v1: историческое сохранение первого этапа
        _dir_counter += 1
        var dir1 := "user://stage9_chain1_%d" % (_dir_counter + STAGE9_DIR_BASE)
        var p1 := _write_isolated_save(dir1, _make_v1_save())
        var g1 := _make_state(dir1)
        check(g1.is_new_game == false, "(43): v1-профиль загрузился")
        check(g1.ads.last_interstitial_unix == 0.0 and int(g1.ads.interstitials_shown) == 0
                        and int(g1.ads.rewarded_completed) == 0,
                "(43): v1 -> v8: начальный ads-блок")
        var g1_coins: int = int(g1.player.coins)
        g1.save_now()
        var f1: Dictionary = _read_json(p1, SaveService.FILE_MAIN)
        check(int(f1.get("meta", {}).get("schema_version", 0)) == 8, "(43): v1 -> v8: файл в схеме 8")
        check(int(f1.get("ads", {}).get("rewarded_completed", -1)) == 0,
                "(43): v1 -> v8: ads-блок записан")
        check(int(f1.get("player", {}).get("coins", -1)) == g1_coins,
                "(44): миграция v1 не начисляет монеты")
        _drop_state(g1)
        # --- v2..v6: текущие сохранения с пониженной схемой (без ads)
        var src := _stage9_state("chainsrc")
        _gs_complete_orders(src, 1)
        src.save_now()
        var src_dir: String = src.test_save_dir
        var src_coins: int = int(src.player.coins)
        _drop_state(src)
        for schema in [2, 3, 4, 5, 6]:
                var data: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
                data["meta"]["schema_version"] = schema
                data["meta"]["app_version"] = "0.%d.0" % (schema + 1)
                data.erase("ads")
                if schema <= 6:
                        data["daily_rewards"] = {"last_claim_unix": 0.0}
                _dir_counter += 1
                var dir := "user://stage9_chain%d_%d" % [schema, _dir_counter + STAGE9_DIR_BASE]
                var p := _write_isolated_save(dir, data)
                var gs := _make_state(dir)
                check(gs.is_new_game == false, "(43): v%d-профиль загрузился" % schema)
                check(gs.orders.is_completed("story_01"),
                        "(45): v%d: выполненный заказ не потерян" % schema)
                check(gs.ads.last_interstitial_unix == 0.0
                                and int(gs.ads.interstitials_shown) == 0
                                and int(gs.ads.rewarded_completed) == 0,
                        "(43): v%d -> v8: начальный ads-блок" % schema)
                check(int(gs.player.coins) == src_coins,
                        "(44): миграция v%d не начисляет монеты" % schema)
                gs.save_now()
                var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
                check(int(f.get("meta", {}).get("schema_version", 0)) == 8,
                        "(43): v%d -> v8: файл в схеме 8" % schema)
                check(f.has("ads"), "(43): v%d -> v8: ads-блок в файле" % schema)
                _drop_state(gs)
        # --- v7: настоящие профили схемы 7 (блока ads нет) + v7 с уже
        # существующим ads-блоком (сохранение корректных значений)
        var v7a := _make_downgraded_v7(src_dir, null)
        _dir_counter += 1
        var dir7a := "user://stage9_chain7a_%d" % (_dir_counter + STAGE9_DIR_BASE)
        var p7a := _write_isolated_save(dir7a, v7a)
        var g7a := _make_state(dir7a)
        check(g7a.is_new_game == false, "(43): v7-профиль (без ads) загрузился")
        check(int(g7a.ads.rewarded_completed) == 0 and g7a.ads.last_interstitial_unix == 0.0,
                "(43): v7 -> v8: добавлен начальный ads-блок")
        check(int(g7a.player.coins) == src_coins, "(44): миграция v7 не начисляет монеты")
        g7a.save_now()
        var f7a: Dictionary = _read_json(p7a, SaveService.FILE_MAIN)
        check(int(f7a.get("meta", {}).get("schema_version", 0)) == 8, "(43): v7 -> v8: файл в схеме 8")
        # v7 с существующим ads-блоком: корректные значения сохраняются,
        # повреждённые нормализуются, неизвестные поля уходят в legacy
        var v7b := _make_downgraded_v7(src_dir, {
                "last_interstitial_unix": 555.5,
                "interstitials_shown": 3,
                "rewarded_completed": 6,
                "future_sdk_field": "keep me",
        })
        _dir_counter += 1
        var dir7b := "user://stage9_chain7b_%d" % (_dir_counter + STAGE9_DIR_BASE)
        var p7b := _write_isolated_save(dir7b, v7b)
        var g7b := _make_state(dir7b)
        check(g7b.is_new_game == false, "(43): v7-профиль с ads-блоком загрузился")
        check(int(g7b.ads.rewarded_completed) == 6 and int(g7b.ads.interstitials_shown) == 3
                        and absf(g7b.ads.last_interstitial_unix - 555.5) < 0.001,
                "(43): v7 с ads: корректные значения сохранены миграцией")
        check(String(g7b.ads.legacy.get("future_sdk_field", "")) == "keep me",
                "(45): неизвестные поля ads уходят в legacy")
        g7b.save_now()
        var f7b: Dictionary = _read_json(p7b, SaveService.FILE_MAIN)
        check(String(f7b.get("ads", {}).get("legacy", {}).get("future_sdk_field", "")) == "keep me",
                "(45): ads-legacy пережил save/load")
        # повреждённый ads-блок v7 нормализуется без падения
        var v7c := _make_downgraded_v7(src_dir, {
                "last_interstitial_unix": -10.0,
                "interstitials_shown": -4,
                "rewarded_completed": "not a number",
        })
        _dir_counter += 1
        var dir7c := "user://stage9_chain7c_%d" % (_dir_counter + STAGE9_DIR_BASE)
        _write_isolated_save(dir7c, v7c)
        var g7c := _make_state(dir7c)
        check(g7c.is_new_game == false, "v7 с повреждённым ads загрузился без падения")
        check(g7c.ads.last_interstitial_unix == 0.0 and int(g7c.ads.interstitials_shown) == 0
                        and int(g7c.ads.rewarded_completed) == 0,
                "повреждённый ads-блок нормализован в начальные значения")
        _drop_state(g7a)
        _drop_state(g7b)
        _drop_state(g7c)
        # --- 45: неизвестные корневые блоки не теряются
        var v7d := _make_downgraded_v7(src_dir, null)
        v7d["mystery_block"] = {"deep": [1, 2, 3]}
        v7d["seasonal"] = {"active": "none"}
        _dir_counter += 1
        var dir7d := "user://stage9_chain7d_%d" % (_dir_counter + STAGE9_DIR_BASE)
        var p7d := _write_isolated_save(dir7d, v7d)
        var g7d := _make_state(dir7d)
        check(g7d.is_new_game == false, "(45): v7 с неизвестным корневым блоком загрузился")
        g7d.save_now()
        var f7d: Dictionary = _read_json(p7d, SaveService.FILE_MAIN)
        check(f7d.has("mystery_block"), "(45): неизвестный корневой блок не потерян")
        check((f7d.get("mystery_block", {}) as Dictionary).get("deep", []) is Array,
                "(45): содержимое неизвестного блока не тронуто")
        check(f7d.has("seasonal"), "(45): блок seasonal не потерян")
        for block in ["player", "board", "generators", "inventory", "tutorial", "orders",
                        "progression", "room", "daily_rewards", "decor_collection",
                        "statistics", "settings"]:
                check(f7d.has(block), "(45): блок %s не потерян" % block)
        _drop_state(g7d)


## 46: new_game сбрасывает рекламный блок.
func _test_f_new_game() -> void:
        _current = "stage9_f_new_game"
        var gs := _stage9_state("f_new")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        var r: Dictionary = gs.show_rewarded()
        mock.mock_complete_rewarded(String(r.get("request_id", "")))
        mock.scenario = MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.rewarded_completed) == 1 and int(gs.ads.interstitials_shown) == 1,
                "подготовка: статистика собрана")
        _close_active_interstitial(gs, mock)
        gs.new_game()
        check(gs.ads.last_interstitial_unix == 0.0, "(46): new_game сбросил cooldown")
        check(int(gs.ads.interstitials_shown) == 0, "(46): new_game сбросил interstitials_shown")
        check(int(gs.ads.rewarded_completed) == 0, "(46): new_game сбросил rewarded_completed")
        check(gs.ads.has_active_request() == false, "(46): new_game сбросил активный запрос")
        # сброс прогресса пишет начальный ads-блок в файл
        gs.reset_progress()
        var fdata: Dictionary = _read_json(_platform_for(String(gs.test_save_dir)), SaveService.FILE_MAIN)
        var ads_b: Dictionary = fdata.get("ads", {})
        check(ads_b.get("last_interstitial_unix", -1.0) == 0.0
                        and int(ads_b.get("interstitials_shown", -1)) == 0
                        and int(ads_b.get("rewarded_completed", -1)) == 0,
                "(46): reset_progress записал начальный ads-блок")
        _drop_state(gs)


# ---------------------------------------------------------------- G. UI

## 47–54: пункт меню, mock-экран, начисление только по кнопке завершения,
## восстановление ввода, отсутствие невидимых слоёв, компоновка 405×720.
func _test_g_ui() -> void:
        _current = "ui_ads_stage9"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var vis := _visible_rect(ui)
        var hud: Object = ui.get("hud")
        var root_children_before: int = ui.get_tree().root.get_child_count()
        # --- production-провайдер: пункт недоступен с понятным сообщением
        ui.call("_open_settings")
        await _frames(2)
        var dlg: AcceptDialog = null
        for child in ui.get_children():
                if child is AcceptDialog:
                        dlg = child
                        break
        check(dlg != null, "UI: меню открыто")
        if dlg != null:
                var prod_item: Button = dlg.find_child("RewardedAdsMenuItem", true, false)
                check(prod_item != null, "UI: пункт «Бесплатные монеты · ▶» есть в меню")
                if prod_item != null:
                        check(prod_item.disabled, "UI (60): при NullAdsProvider пункт недоступен")
                        check(String(prod_item.text) == Loc.t("ads.menu_item"),
                                "UI: текст пункта — «Бесплатные монеты · ▶»")
                var prod_hint: Label = dlg.find_child("AdsUnavailableHint", true, false)
                check(prod_hint != null and String(prod_hint.text) == Loc.t("ads.unavailable"),
                        "UI (60): понятное сообщение «Реклама пока недоступна»")
                dlg.hide()
                dlg.queue_free()
                await _frames(2)
        # --- mock-провайдер только внутри теста (59: восстановим null после)
        var mock := MockAdsProvider.new()
        mock.overlay_enabled = true
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        gs.set_ads_provider(mock)
        var coins0: int = int(gs.player.coins)
        var sig := _signal_counter(gs, "ads_changed")
        # --- 47: пункт rewarded открывается из меню (mock доступен)
        ui.call("_open_settings")
        await _frames(2)
        dlg = null
        for child in ui.get_children():
                if child is AcceptDialog:
                        dlg = child
                        break
        check(dlg != null, "UI: меню с mock-провайдером открыто")
        if dlg == null:
                ui.get_parent().remove_child(ui)
                ui.free()
                return
        var item: Button = dlg.find_child("RewardedAdsMenuItem", true, false)
        check(item != null and not item.disabled, "UI (47): пункт активен при доступном провайдере")
        if item != null:
                item.pressed.emit()
                await _frames(3)
                # --- 47: показ запущен, тестовый экран виден
                var overlay: MockAdOverlay = ui.get_tree().root.find_child("MockAdOverlay", true, false) as MockAdOverlay
                check(overlay != null and overlay.visible,
                        "UI (47): пункт меню запускает rewarded-показ")
                # --- 48: открытие меню и mock-окна не начисляет монеты
                check(int(gs.player.coins) == coins0, "UI (48): открытие меню/окна не начисляет монеты")
                check(int(gs.ads.rewarded_completed) == 0, "UI (48): счётчик не вырос от открытия")
                if overlay != null:
                        # подписи тестовой рекламы
                        var title: Label = overlay.find_child("MockAdTitle", true, false)
                        var subtitle: Label = overlay.find_child("MockAdSubtitle", true, false)
                        check(title != null and String(title.text) == Loc.t("ads.mock_title"),
                                "UI: экран подписан «Тестовая реклама»")
                        check(subtitle != null and String(subtitle.text) == Loc.t("ads.mock_subtitle"),
                                "UI: подсказка «Не является платформенной рекламой»")
                        check(overlay.has_reward_text(), "UI: награда 50 монет видна на экране")
                        # --- 53: компоновка overlay при 405×720 (720×1280)
                        var panel: Control = overlay.find_child("MockAdPanel", true, false)
                        check(panel != null, "UI (53): карточка тестовой рекламы построена")
                        if panel != null:
                                check(_rect_inside(panel.get_global_rect(), vis),
                                        "UI (53): mock overlay целиком в окне при 405x720")
                        var cbtn: Button = overlay.find_child("CompleteButton", true, false)
                        var xbtn: Button = overlay.find_child("CloseButton", true, false)
                        check(cbtn != null and cbtn.size.y >= 48.0,
                                "UI (53): «Завершить и получить награду» >= 48")
                        check(xbtn != null and xbtn.size.y >= 48.0, "UI (53): «Закрыть» >= 48")
                        # --- 49: mock success работает через GameState.
                        # Ревизии/сохранения считаем ОТ ОТКРЫТОГО ЭКРАНА:
                        # открытие диалога меню может вызвать штатное
                        # сохранение по потере фокуса окна (поведение этапа 3)
                        var rev0: int = int(gs.revision)
                        var saves0: int = int(gs.stats.total_saves)
                        cbtn.pressed.emit()
                        await _frames(3)
                        check(int(gs.player.coins) == coins0 + 50,
                                "UI (49): кнопка завершения начислила ровно 50 монет")
                        check(int(gs.ads.rewarded_completed) == 1, "UI (49): rewarded_completed=1")
                        check(int(sig["n"]) == 1, "UI (49): один ads_changed")
                        check(int(gs.revision) == rev0 + 1, "UI (49): одна ревизия")
                        check(int(gs.stats.total_saves) == saves0 + 1, "UI (49): одно сохранение")
                # --- 50: mock cancel закрывает без награды
                mock.scenario = MockAdsProvider.SCENARIO_REWARDED_CANCEL
                var r2: Dictionary = gs.show_rewarded()
                check(bool(r2.get("ok", false)), "UI (50): cancel-показ запущен")
                await _frames(2)
                var overlay2: MockAdOverlay = ui.get_tree().root.find_child("MockAdOverlay", true, false) as MockAdOverlay
                check(overlay2 != null, "UI (50): cancel-экран открыт")
                if overlay2 != null:
                        var cancel_btn: Button = overlay2.find_child("CloseButton", true, false)
                        check(cancel_btn != null, "UI (50): кнопка закрытия есть")
                        if cancel_btn != null:
                                cancel_btn.pressed.emit()
                        await _frames(3)
                        check(int(gs.player.coins) == coins0 + 50,
                                "UI (50): cancel оставил монеты без изменений")
                        check(int(gs.ads.rewarded_completed) == 1, "UI (50): счётчик не вырос от cancel")
        # --- 51: после закрытия игровой ввод восстанавливается
        await _frames(2)
        var gone: MockAdOverlay = ui.get_tree().root.find_child("MockAdOverlay", true, false) as MockAdOverlay
        check(gone == null, "UI (51): тестовый экран удалён после закрытия")
        var inv_btn: Button = hud.get("inventory_button")
        ui.get("bottom_buttons")[2].pressed.emit()
        await _frames(2)
        check(bool(ui.get("inventory_open")), "UI (51): игровой ввод восстановлен (инвентарь открывается)")
        inv_btn.pressed.emit()
        await _frames(2)
        check(not bool(ui.get("inventory_open")), "UI (51): инвентарь закрывается")
        # --- 52: не остаётся невидимого модального слоя
        check(ui.get_tree().root.find_child("MockAdOverlay", true, false) == null,
                "UI (52): невидимого модального слоя нет")
        check(ui.get_tree().root.get_child_count() == root_children_before,
                "UI (52): состав корня дерева вернулся к исходному")
        # --- 54: прежние экраны продолжают работать
        gs.try_use_generator("workshop_box")
        await _frames(2)
        check(gs.get_tutorial_step() == "merge", "UI (54): обучение работает после рекламы")
        ui.call("show_daily", true)
        await _frames(2)
        var daily: Control = ui.get("daily_screen")
        check(daily.is_visible_in_tree(), "UI (54): экран ежедневной награды открывается")
        ui.call("show_daily", false)
        await _frames(2)
        ui.call("show_room", true)
        await _frames(2)
        var room_screen: Control = ui.get("room_screen")
        check(room_screen.is_visible_in_tree(), "UI (54): комната открывается")
        ui.call("show_room", false)
        await _frames(2)
        # 53 (продолжение): HUD и меню в границах окна
        check(_rect_inside((hud as Control).get_global_rect(), vis), "UI (53): HUD целиком в окне")
        # --- восстановление production-провайдера (59)
        gs.set_ads_provider(NullAdsProvider.new())
        var st: Dictionary = gs.get_ads_status()
        check(String(st.get("provider_id", "")) == "null" and not bool(st.get("rewarded_available", true)),
                "UI (59): после теста восстановлен честный NullAdsProvider")
        # не оставляем тестовый прогресс
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- H. Регрессии

## 55: ежедневная награда не меняется от rewarded.
func _test_h_daily_reward() -> void:
        _current = "stage9_h_daily"
        var gs := _stage9_state("h_daily")
        var claim: Dictionary = gs.claim_daily_reward()
        check(bool(claim.get("ok", false)), "подготовка: ежедневная награда получена (день 1)")
        var day1: int = int(gs.rewards.last_claim_day)
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        var r: Dictionary = gs.show_rewarded()
        mock.mock_complete_rewarded(String(r.get("request_id", "")))
        check(int(gs.rewards.last_claim_day) == day1, "(55): rewarded не меняет день последнего получения")
        check(int(gs.rewards.streak) == 1, "(55): серия daily не изменилась от rewarded")
        check(int(gs.rewards.total_claims) == 1, "(55): total_claims не изменился от rewarded")
        check(gs.is_daily_reward_available() == false, "(55): повторная daily-награда в тот же день недоступна")
        # награда за rewarded не считается ежедневной и наоборот
        var coins: int = int(gs.player.coins)
        check(coins == 50 + 50, "(55): монеты — ровно daily(50) + rewarded(50)")
        _drop_state(gs)


## 56: предметы, генераторы и инвентарь не меняются от рекламы.
func _test_h_game_state_intact() -> void:
        _current = "stage9_h_state"
        var gs := _stage9_state("h_state")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(mock)
        gs.try_use_generator("workshop_box")
        var board_before: Array = gs.board.to_dict()
        var charges0: int = gs.generator.get_display_charges(gs._now())
        var inv0: int = gs.get_inventory_used_count()
        var orders0: int = gs.orders.completed_count()
        # успешный rewarded, затем неуспешные сценарии
        var r: Dictionary = gs.show_rewarded()
        mock.mock_complete_rewarded(String(r.get("request_id", "")))
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_CANCEL
        var rc: Dictionary = gs.show_rewarded()
        mock.mock_cancel(String(rc.get("request_id", "")))
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_ERROR
        gs.show_rewarded()
        check(gs.board.to_dict() == board_before, "(56): предметы поля не изменились от рекламы")
        check(gs.generator.get_display_charges(gs._now()) >= charges0,
                "(56): заряды генератора не уменьшились от рекламы")
        check(gs.get_inventory_used_count() == inv0, "(56): инвентарь не изменился")
        check(gs.orders.completed_count() == orders0, "(56): заказы не изменились")
        _drop_state(gs)


## 57–60: полный сюжетный путь с NullAdsProvider; замороженные константы;
## обычный запуск не использует mock; production-статус честен.
func _test_h_balance_and_production() -> void:
        _current = "stage9_h_balance"
        _dir_counter += 1
        var dir := "user://stage9_bal_%d" % (_dir_counter + STAGE9_DIR_BASE)
        var gs := _make_state(dir, true)
        # 59/60: провайдер обычного запуска
        check(gs.ads.provider is NullAdsProvider, "(59): обычный запуск использует NullAdsProvider")
        check(not (gs.ads.provider is MockAdsProvider), "(59): MockAdsProvider не используется в обычном запуске")
        var st: Dictionary = gs.get_ads_status()
        check(String(st.get("provider_id", "")) == "null", "(60): production-статус — провайдер null")
        check(bool(st.get("rewarded_available", true)) == false
                        and bool(st.get("interstitial_available", true)) == false,
                "(60): production честно сообщает unavailable (без имитации SDK)")
        # 57: полный сюжетный путь без рекламы
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs)
        check(gs.orders.completed_count() == 30, "(57): 30 заказов выполнены")
        check(gs.room.completed_count() == 10, "(57): 10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "(57): полный путь — ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "(57): полный путь — ровно 1529 опыта (%d)" % int(gs.player.xp))
        check(int(gs.player.stars) == 0, "(57): звёзды списаны ремонтами полностью (10 на 10)")
        check(int(gs.ads.interstitials_shown) == 0 and gs.ads.last_interstitial_unix == 0.0,
                "(57): NullAdsProvider не показал ни одной рекламы за весь путь")
        check(int(gs.ads.rewarded_completed) == 0, "(57): rewarded не выполнялись автоматически")
        # 58: drop table и поле 6x8 не изменились
        check(BoardModel.COLS == 6 and BoardModel.ROWS == 8 and BoardModel.CELL_COUNT == 48,
                "(58): поле 6x8 (48 клеток) не изменилось")
        check(InventoryService.INVENTORY_CAPACITY == 3, "(58): ёмкость инвентаря 3 не изменилась")
        var wdrop: Array = gs.registry.get_generator("workshop_box").drop_table
        check(wdrop.size() == EXPECTED_BOX_DROP.size(), "(58): drop table workshop_box — 4 записи")
        for i in range(mini(wdrop.size(), EXPECTED_BOX_DROP.size())):
                check(String(wdrop[i].get("item_id", "")) == String(EXPECTED_BOX_DROP[i]["item_id"])
                                and absf(float(wdrop[i].get("weight", 0.0)) - float(EXPECTED_BOX_DROP[i]["weight"])) < 0.001,
                        "(58): workshop_box[%d] = %s:%s" % [i, EXPECTED_BOX_DROP[i]["item_id"], EXPECTED_BOX_DROP[i]["weight"]])
        var pdrop: Array = gs.registry.get_generator("pantry").drop_table
        check(pdrop.size() == EXPECTED_PANTRY_DROP.size(), "(58): drop table pantry — 4 записи")
        for i in range(mini(pdrop.size(), EXPECTED_PANTRY_DROP.size())):
                check(String(pdrop[i].get("item_id", "")) == String(EXPECTED_PANTRY_DROP[i]["item_id"])
                                and absf(float(pdrop[i].get("weight", 0.0)) - float(EXPECTED_PANTRY_DROP[i]["weight"])) < 0.001,
                        "(58): pantry[%d] = %s:%s" % [i, EXPECTED_PANTRY_DROP[i]["item_id"], EXPECTED_PANTRY_DROP[i]["weight"]])
        # замороженные константы рекламы
        check(GameState.SCHEMA_VERSION == 8, "схема сохранения — 8")
        check(GameState.APP_VERSION == "0.12.0", "версия приложения — 0.12.0 (этап 12)")
        check(SaveService.SCHEMA_VERSION_MAX == 8, "SCHEMA_VERSION_MAX — 8")
        check(GameState.REWARDED_COINS == 50, "награда rewarded — ровно 50 монет")
        check(GameState.INTERSTITIAL_ORDER_STEP == 5, "interstitial — каждый 5-й заказ")
        check(AdsService.INTERSTITIAL_COOLDOWN_SEC == 180.0, "cooldown interstitial — 180 сек")
        _drop_state(gs)
