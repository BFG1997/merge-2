extends "res://tests/test_stage9_1.gd"
## Автотесты этапа 10: безопасная абстракция облачных сохранений.
##
## Наследует все сценарии этапов 1–9.1 (4987 проверок, без ослабления)
## и добавляет группы A–H по обязательному списку этапа 10.
##
## A. NullCloudSaveProvider: провайдер честно недоступен; ни одной
##    фиктивной облачной копии; запуск и игровой цикл работают; попытка
##    облачной операции не создаёт локальных ревизий и сохранений.
## B. Read: empty/success/delayed success/malformed JSON/unsupported
##    future schema/error/timeout; double/stale/late callbacks.
## C. Сравнение: same/local_newer/cloud_newer; одинаковый revision с
##    разными write_id; разные profile_id; local_empty/cloud_empty;
##    ненадёжный updated_at не решает сам по себе.
## D. Upload: только валидный snapshot; success/error/timeout; повторное
##    нажатие в busy; поздний callback; нет дополнительных game revision;
##    запрет upload при небезопасном состоянии локальных сохранений.
## E. Download: cloud_newer требует подтверждения; conflict требует
##    выбора; атомарное применение; ошибка применения оставляет локальный
##    профиль; старая схема мигрирует; нет частичного применения;
##    неизвестные блоки и legacy не теряются.
## F. Reset/delete: reset не удаляет и не перезаписывает облако;
##    удаление только с подтверждением; удаление не трогает локальный
##    профиль; callback старого профиля игнорируется.
## G. UI: unavailable/cloud_newer/conflict/synced/busy; закрытие панели
##    до callback; восстановление ввода; отсутствие невидимого модального
##    слоя; блокировка interstitial; размеры при 405×720.
## H. Регрессии: поле/генераторы/заказы/инвентарь/обучение/daily/реклама
##    не изменились; rewarded ровно 50; interstitial timestamp — время
##    фактического ad_shown; полный сюжетный путь с NullCloudSaveProvider
##    (30 заказов, 10 ремонтов, 6555 монет, 1529 опыта, 10+10 звёзд);
##    production не использует MockCloudSaveProvider; настоящие SDK и
##    сеть не подключены.
##
## Изоляция: каталоги сохранений этапа 10 (STAGE10_DIR_BASE) не
## пересекаются с этапами 1–9.1; MockCloudSaveProvider держит «облако»
## в памяти; никаких реальных ожиданий, сети и SDK. Панель облака в UI-
## тестах доступается БЕЗ типизированной ссылки (как daily_screen в
## этапе 8): CloudSavePanel ссылается на автозагрузку GameState и не
## должна компилироваться в цепочке зависимостей тестового скрипта.

## Смещение каталогов сохранений этапа 10.
const STAGE10_DIR_BASE := 500000


func _run_stage9_1() -> void:
        # сначала — все сценарии этапов 1–9.1, затем этап 10; await обязателен
        await super()
        await _run_stage10()


func _run_stage10() -> void:
        _header("этап 10: A. NullCloudSaveProvider (production)")
        _test_a_cloud_null_provider()
        _test_a_game_cycle()
        _header("этап 10: B. Read")
        _test_b_read()
        _header("этап 10: C. Сравнение копий")
        _test_c_compare()
        _test_c_compare_updated_at()
        _header("этап 10: D. Upload")
        _test_d_upload()
        _header("этап 10: E. Download")
        _test_e_download()
        _header("этап 10: F. Reset/Delete")
        _test_f_reset_delete()
        _header("этап 10: G. UI")
        await _test_g_cloud_ui()
        _header("этап 10: H. Регрессии")
        _test_h_regressions()

# ---------------------------------------------------------------- утилиты этапа 10

## Изолированный GameState этапа 10 с контролируемым временем.
func _stage10_state(label: String, start_time: float = 1000.0) -> Array:
        _dir_counter += 1
        var dir := "user://stage10_%s_%d" % [label, _dir_counter + STAGE10_DIR_BASE]
        var plat := ControlledTimePlatform.new()
        plat.server_time = start_time
        var gs: Node = _make_state_platform(dir, true, plat)
        return [gs, plat]


## Mock-провайдер облака, подключённый к GameState.
func _stage10_mock(gs: Node) -> MockCloudSaveProvider:
        var mock := MockCloudSaveProvider.new()
        gs.set_cloud_provider(mock)
        return mock


## Тело облачного сохранения на основе снимка gs (тот же profile_id;
## rev_delta меняет ревизию; write_id — идентификатор записи облака;
## extra позволяет править блоки).
func _stage10_cloud_copy(gs: Node, rev_delta: int, write_id: String,
                extra := {}) -> String:
        var copy: Dictionary = gs.build_cloud_snapshot()
        var meta: Dictionary = copy["meta"]
        meta["revision"] = int(meta.get("revision", 0)) + rev_delta
        if write_id != "":
                meta["last_write_id"] = write_id
        copy["meta"] = meta
        for k in extra:
                copy[k] = extra[k]
        return JSON.stringify(copy)


# ---------------------------------------------------------------- A. NullCloudSaveProvider

## Провайдер честно недоступен: available=false, операции не начинаются,
## callbacks нет, фиктивных данных нет.
func _test_a_cloud_null_provider() -> void:
        _current = "stage10_a_null"
        var null_p := NullCloudSaveProvider.new()
        check(null_p.provider_id == "null", "A: идентификатор null-провайдера")
        check(null_p.available() == false, "A: available() == false")
        var read_signals := 0
        null_p.cloud_read_completed.connect(
                        func(_rid: String, _r: Dictionary) -> void: read_signals += 1)
        var write_signals := 0
        null_p.cloud_write_completed.connect(
                        func(_rid: String, _r: Dictionary) -> void: write_signals += 1)
        var delete_signals := 0
        null_p.cloud_delete_completed.connect(
                        func(_rid: String, _r: Dictionary) -> void: delete_signals += 1)
        var rr: Dictionary = null_p.read_save("cloud_x")
        check(bool(rr.get("ok", true)) == false
                        and String(rr.get("reason", "")) == "unavailable",
                "A: read_save возвращает unavailable")
        var wr: Dictionary = null_p.write_save("cloud_y", "{}")
        check(bool(wr.get("ok", true)) == false
                        and String(wr.get("reason", "")) == "unavailable",
                "A: write_save возвращает unavailable")
        var dr: Dictionary = null_p.delete_save("cloud_z")
        check(bool(dr.get("ok", true)) == false
                        and String(dr.get("reason", "")) == "unavailable",
                "A: delete_save возвращает unavailable")
        check(read_signals == 0 and write_signals == 0 and delete_signals == 0,
                "A: ни одного фиктивного callback об успехе")
        # production GameState создаёт именно NullCloudSaveProvider
        var pair := _stage10_state("a_prod")
        var gs: Node = pair[0]
        check(gs.cloud != null, "A: CloudSaveService создан в GameState")
        check(gs.cloud.provider is NullCloudSaveProvider,
                "A: production-провайдер облака — NullCloudSaveProvider")
        check(String(gs.get_cloud_status().get("status", "")) == CloudSaveService.STATUS_UNAVAILABLE,
                "A: статус облака — unavailable")
        check(gs.get_cloud_status().get("available", true) == false,
                "A: облако недоступно в статусе")
        # операции честно отказывают без изменений
        var rev0: int = int(gs.revision)
        var saves0: int = int(gs.stats.total_saves)
        var cr: Dictionary = gs.cloud_check()
        check(bool(cr.get("ok", true)) == false and String(cr.get("reason", "")) == "unavailable",
                "A: cloud_check отказывает честно")
        var cu: Dictionary = gs.cloud_upload(false)
        check(bool(cu.get("ok", true)) == false, "A: cloud_upload отказывает")
        var cd: Dictionary = gs.cloud_download()
        check(bool(cd.get("ok", true)) == false, "A: cloud_download отказывает")
        var cdel: Dictionary = gs.cloud_delete(true)
        check(bool(cdel.get("ok", true)) == false, "A: cloud_delete отказывает")
        check(int(gs.revision) == rev0 and int(gs.stats.total_saves) == saves0,
                "A: попытки облачных операций не создали ревизий и сохранений")
        _drop_state(gs)


## Игровой цикл с NullCloudSaveProvider продолжает работать: заказы,
## ремонты и сохранения не зависят от облака.
func _test_a_game_cycle() -> void:
        _current = "stage10_a_cycle"
        var pair := _stage10_state("a_cycle")
        var gs: Node = pair[0]
        gs.skip_tutorial()
        _gs_complete_orders(gs, 3)
        check(int(gs.orders.completed_count()) == 3,
                "A: заказы выполняются с недоступным облаком")
        var rr: Dictionary = gs.try_repair(TutorialService.TUTORIAL_REPAIR_ID)
        check(bool(rr.get("ok", false)), "A: ремонт работает с недоступным облаком")
        gs.save_now()
        var p := _platform_for(String(gs.test_save_dir))
        var fdata: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(not fdata.is_empty(), "A: локальное сохранение работает")
        check(not (fdata.get("cloud") is Dictionary),
                "A: блок cloud отсутствует в игровом сохранении")
        # cloud_sync.json — отдельно от сохранения и не увеличивает ревизию
        var rev_after_save: int = int(gs.revision)
        check(p.save_file_exists(GameState.CLOUD_SYNC_FILE),
                "A: cloud_sync.json создан (технические метаданные)")
        gs.save_now()
        check(int(gs.revision) == rev_after_save + 1,
                "A: ревизия растёт только от игровых сохранений")
        _drop_state(gs)


# ---------------------------------------------------------------- B. Read

## Чтение: empty, success, delayed success, malformed JSON, future schema,
## error, timeout; защита от double/stale/late callbacks.
func _test_b_read() -> void:
        _current = "stage10_b_read"
        # --- empty: решение cloud_empty запоминается, данных копии нет
        var pair := _stage10_state("b_empty")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        var r: Dictionary = gs.cloud_check()
        check(bool(r.get("ok", false)), "B: чтение пустого облака запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "B: пустое облако — статус cloud_empty")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "cloud_empty",
                "B: пустое облако — решение cloud_empty")
        check((gs.cloud.last_read_info.get("data", {}) as Dictionary).is_empty(),
                "B: пустое облако не создаёт данных копии")
        _drop_state(gs)
        # --- success + сравнение
        pair = _stage10_state("b_success")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        mock.cloud_data = _stage10_cloud_copy(gs, 5, "cloud_write_1")
        check(bool(gs.cloud_check().get("ok", false)), "B: чтение запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "B: большая облачная ревизия — cloud_newer")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "cloud_newer",
                "B: решение классификатора сохранено")
        check(int((gs.cloud.last_read_info.get("cloud", {}) as Dictionary).get("revision", -1))
                        == int(gs.revision) + 5,
                "B: облачная ревизия в данных чтения")
        check(not (gs.cloud.last_read_info.get("data", {}) as Dictionary).is_empty(),
                "B: валидированные данные копии сохранены")
        _drop_state(gs)
        # --- delayed success: callback приходит позже (имитация SDK);
        #     результат строится при ЗАПУСКЕ операции — данные облака
        #     задаются ДО cloud_check
        pair = _stage10_state("b_delayed")
        gs = pair[0]
        mock = _stage10_mock(gs)
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        gs.save_now()
        mock.cloud_data = _stage10_cloud_copy(gs, 0, "")
        check(bool(gs.cloud_check().get("ok", false)), "B: отложенное чтение запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_READ,
                "B: до callback — busy_read")
        mock.deliver_pending()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "B: отложенный callback завершил чтение (same)")
        check(mock.read_calls == 1, "B: ровно один вызов провайдера")
        _drop_state(gs)
        # --- malformed JSON
        pair = _stage10_state("b_malformed")
        gs = pair[0]
        mock = _stage10_mock(gs)
        mock.read_result = "malformed_json"
        check(bool(gs.cloud_check().get("ok", false)), "B: чтение malformed запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_INVALID_CLOUD,
                "B: битый JSON — invalid_cloud")
        check(String(gs.cloud.last_error) == "malformed_json",
                "B: причина invalid_cloud — malformed_json")
        check((gs.cloud.last_read_info.get("data", {}) as Dictionary).is_empty(),
                "B: битая копия не сохранена")
        _drop_state(gs)
        # --- invalid save (структура без meta)
        pair = _stage10_state("b_invalid")
        gs = pair[0]
        mock = _stage10_mock(gs)
        mock.read_result = "invalid_save"
        check(bool(gs.cloud_check().get("ok", false)), "B: чтение invalid запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_INVALID_CLOUD,
                "B: структура без meta — invalid_cloud")
        _drop_state(gs)
        # --- unsupported future schema
        pair = _stage10_state("b_future")
        gs = pair[0]
        mock = _stage10_mock(gs)
        var future: Dictionary = gs.build_cloud_snapshot()
        future["meta"]["schema_version"] = 9
        mock.cloud_data = JSON.stringify(future)
        check(bool(gs.cloud_check().get("ok", false)), "B: чтение future запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_UNSUPPORTED_FUTURE_SCHEMA,
                "B: схема 9 — unsupported_future_schema")
        check((gs.cloud.last_read_info.get("data", {}) as Dictionary).is_empty(),
                "B: будущая схема не участвует в сравнении")
        _drop_state(gs)
        # --- timeout и network_error
        for reason in ["timeout", "network_error"]:
                pair = _stage10_state("b_" + String(reason))
                gs = pair[0]
                mock = _stage10_mock(gs)
                mock.read_result = String(reason)
                check(bool(gs.cloud_check().get("ok", false)),
                                "B: чтение %s запущено" % String(reason))
                var want := CloudSaveService.STATUS_ERROR if String(reason) == "timeout" \
                                else CloudSaveService.STATUS_OFFLINE
                check(String(gs.cloud.status) == want,
                                "B: %s — статус %s" % [String(reason), want])
                check((gs.cloud.last_read_info.get("data", {}) as Dictionary).is_empty(),
                                "B: %s не создаёт данных" % String(reason))
                _drop_state(gs)
        # --- double/late callbacks завершённой операции
        pair = _stage10_state("b_double")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        mock.cloud_data = _stage10_cloud_copy(gs, 5, "w1")
        check(bool(gs.cloud_check().get("ok", false)), "B: чтение для дублей запущено")
        var status_count := 0
        gs.cloud.status_changed.connect(
                        func(_s: String, _i: Dictionary) -> void: status_count += 1)
        # дубль успешного чтения (request_id уже завершён — неизвестен сервису)
        mock.emit_read("cloud_old", {"ok": true, "reason": "success",
                        "data": _stage10_cloud_copy(gs, 99, "w99")})
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "B: повторный callback чтения игнорируется")
        # поздний callback после смены профиля
        gs.new_game()
        var baseline := status_count
        mock.emit_read("cloud_late", {"ok": true, "reason": "success",
                        "data": _stage10_cloud_copy(gs, 50, "w50")})
        check(gs.cloud.last_read_info.is_empty(),
                "B: поздний callback после смены профиля не применяет данные")
        check(status_count == baseline,
                "B: поздние callbacks не создают сигналов")
        _drop_state(gs)


# ---------------------------------------------------------------- C. Сравнение

## Классификатор: same/local_newer/cloud_newer/равные ревизии с разными
## write_id/разные profile_id/local_empty/cloud_empty.
func _test_c_compare() -> void:
        _current = "stage10_c_compare"
        var pair := _stage10_state("c_same")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        gs.save_now()
        # --- same: одинаковый profile_id + last_write_id + содержимое
        mock.cloud_data = JSON.stringify(gs.build_cloud_snapshot())
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение same запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "C: одинаковые копии — synced")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "C: решение — same")
        # --- local_newer: локальная ревизия больше
        gs.save_now()
        gs.save_now()
        mock.cloud_data = _stage10_cloud_copy(gs, -3, "older_write")
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение local_newer запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_LOCAL_NEWER,
                "C: локальная ревизия больше — local_newer")
        _drop_state(gs)
        # --- равные ревизии, разные write_id: конфликт, а не автоворыбор
        pair = _stage10_state("c_wid")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        var split: Dictionary = gs.build_cloud_snapshot()
        split["meta"]["last_write_id"] = "another_branch_write"
        mock.cloud_data = JSON.stringify(split)
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение split запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CONFLICT,
                "C: одинаковый revision + разные write_id — conflict")
        _drop_state(gs)
        # --- разные profile_id: конфликт даже при большей ревизии
        pair = _stage10_state("c_pid")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        var foreign: Dictionary = gs.build_cloud_snapshot()
        foreign["meta"]["profile_id"] = "11111111-2222-3333-4444-555555555555"
        foreign["meta"]["revision"] = int(gs.revision) + 100
        mock.cloud_data = JSON.stringify(foreign)
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение foreign запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CONFLICT,
                "C: другой profile_id — conflict (даже с большей ревизией)")
        _drop_state(gs)
        # --- local_empty: локального прогресса нет, облако можно загрузить
        pair = _stage10_state("c_lempty")
        gs = pair[0]
        mock = _stage10_mock(gs)
        var remote: Dictionary = gs.build_cloud_snapshot()
        remote["meta"]["revision"] = 4
        remote["player"] = {"coins": 777, "xp": 100, "stars": 0}
        mock.cloud_data = JSON.stringify(remote)
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение при пустом локальном запущено")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "local_empty",
                "C: пустой локальный профиль — local_empty")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "C: local_empty отображается как cloud_newer (загрузка безопасна)")
        _drop_state(gs)
        # --- cloud_empty: облака нет (решение без данных копии)
        pair = _stage10_state("c_cempty")
        gs = pair[0]
        mock = _stage10_mock(gs)
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение пустого облака (2) запущено")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "cloud_empty",
                "C: пустое облако — решение cloud_empty")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "C: пустое облако — cloud_empty (2)")
        _drop_state(gs)
        # --- прямая проверка классификатора (единые правила)
        var base := {"present": true, "valid": true, "is_empty": false,
                        "profile_id": "p1", "revision": 5,
                        "last_write_id": "w1", "data": {"a": 1}}
        check(CloudSaveCompare.classify(base,
                        {"present": true, "valid": true, "is_empty": false,
                        "profile_id": "p1", "revision": 5,
                        "last_write_id": "w1", "data": {"a": 1}})
                        == CloudSaveCompare.SAME,
                "C: классификатор same (прямая)")
        check(CloudSaveCompare.classify(base,
                        {"present": true, "valid": true, "is_empty": false,
                        "profile_id": "p1", "revision": 5,
                        "last_write_id": "w2", "data": {"a": 1}})
                        == CloudSaveCompare.CONFLICT,
                "C: классификатор conflict по write_id (прямая)")
        check(CloudSaveCompare.classify(
                        {"present": true, "valid": false},
                        {"present": true, "valid": true})
                        == CloudSaveCompare.INVALID_LOCAL,
                "C: классификатор invalid_local (прямая)")
        check(CloudSaveCompare.classify(base, {"present": false})
                        == CloudSaveCompare.CLOUD_EMPTY,
                "C: классификатор cloud_empty (прямая)")


## updated_at не является доказательством новизны: более «свежая» дата
## облачной копии не меняет решение, выведенное из revision/write_id.
func _test_c_compare_updated_at() -> void:
        _current = "stage10_c_updated"
        var pair := _stage10_state("c_time")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        gs.save_now()
        # облако «новее» по дате, но ревизия меньше: решение остаётся
        # local_newer, дата не переопределяет правила
        var newer_date: Dictionary = gs.build_cloud_snapshot()
        newer_date["meta"]["revision"] = int(gs.revision) - 1
        newer_date["meta"]["last_write_id"] = "stale_but_fresh_date"
        newer_date["meta"]["updated_at"] = "2099-01-01T00:00:00"
        mock.cloud_data = JSON.stringify(newer_date)
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение (дата) запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_LOCAL_NEWER,
                "C: обновлённый updated_at не делает облако новее")
        # равные ревизии + разные write_id + «свежая» дата — всё равно конфликт
        var split_date: Dictionary = gs.build_cloud_snapshot()
        split_date["meta"]["last_write_id"] = "another_write_2"
        split_date["meta"]["updated_at"] = "2099-01-01T00:00:00"
        mock.cloud_data = JSON.stringify(split_date)
        check(bool(gs.cloud_check().get("ok", false)), "C: чтение (дата-конфликт) запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CONFLICT,
                "C: обновлённый updated_at не разрешает конфликт")
        _drop_state(gs)


# ---------------------------------------------------------------- D. Upload

## Запись: только валидный снимок; success с контрольным чтением;
## error/timeout; повторное нажатие в busy; поздний callback; нет
## лишних ревизий; запрет при заблокированном сохранении.
func _test_d_upload() -> void:
        _current = "stage10_d_upload"
        # --- success: облако проверено и пусто — запись без подтверждения
        var pair := _stage10_state("d_ok")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        gs.save_now()
        var rev0: int = int(gs.revision)
        var saves0: int = int(gs.stats.total_saves)
        check(bool(gs.cloud_check().get("ok", false)),
                "D: подготовка — облако проверено (пусто)")
        var r: Dictionary = gs.cloud_upload(false)
        check(bool(r.get("ok", false)), "D: upload в пустое облако запущен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: успешная запись — synced (после контрольного чтения)")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "D: записанная копия совпадает со снимком (same)")
        check(mock.write_calls == 1 and mock.read_calls == 2,
                "D: одна запись и контрольное чтение (проверка + чтение)")
        # облачная операция не создаёт лишних ревизий и сохранений
        check(int(gs.revision) == rev0 and int(gs.stats.total_saves) == saves0,
                "D: upload не увеличивает ревизию и не сохраняет")
        # записана ПОЛНАЯ копия (все корневые блоки)
        var sent: Dictionary = JSON.parse_string(mock.cloud_data) if mock.cloud_data != "" else {}
        for block in ["meta", "player", "board", "generators", "inventory",
                        "tutorial", "orders", "progression", "room",
                        "daily_rewards", "ads", "decor_collection",
                        "statistics", "settings", "seasonal"]:
                check(sent.has(block), "D: блок %s в облачной копии" % block)
        check(String(sent.get("meta", {}).get("profile_id", "")) == String(gs.profile_id),
                "D: profile_id в облачной копии")
        _drop_state(gs)
        # --- повторная запись поверх ДРУГОЙ облачной копии: подтверждение
        pair = _stage10_state("d_confirm")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        mock.cloud_data = _stage10_cloud_copy(gs, 3, "other_branch")
        check(bool(gs.cloud_check().get("ok", false)), "D: чтение (подтверждение) запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "D: подготовка — cloud_newer")
        r = gs.cloud_upload(false)
        check(bool(r.get("ok", true)) == false
                        and String(r.get("reason", "")) == "confirmation_required",
                "D: перезапись неоднозначного облака требует подтверждения")
        check(mock.write_calls == 0, "D: без подтверждения запись не стартует")
        # подтверждение открывает запись
        r = gs.cloud_upload(true)
        check(bool(r.get("ok", false)), "D: с подтверждением запись запущена")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: подтверждённая запись завершена (synced)")
        _drop_state(gs)
        # --- ошибка записи: облако не изменилось, честный статус
        pair = _stage10_state("d_err")
        gs = pair[0]
        mock = _stage10_mock(gs)
        check(bool(gs.cloud_check().get("ok", false)), "D: подготовка — облако проверено (ошибки записи)")
        mock.write_result = "timeout"
        var wr: Dictionary = gs.cloud_upload(false)
        check(bool(wr.get("ok", false)), "D: upload timeout запущен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_ERROR,
                "D: timeout записи — error")
        check(mock.cloud_data == "", "D: при ошибке облако не изменилось")
        # network_error — offline
        mock.write_result = "network_error"
        check(bool(gs.cloud_upload(false).get("ok", false)), "D: upload network запущен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_OFFLINE,
                "D: network_error записи — offline")
        _drop_state(gs)
        # --- повторное нажатие в busy: второй запрос не создаётся
        pair = _stage10_state("d_busy")
        gs = pair[0]
        mock = _stage10_mock(gs)
        check(bool(gs.cloud_check().get("ok", false)), "D: подготовка — облако проверено (busy)")
        mock.write_mode = MockCloudSaveProvider.MODE_DELAYED
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_upload(false).get("ok", false)), "D: отложенный upload запущен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE,
                "D: до callback — busy_write")
        r = gs.cloud_upload(false)
        check(bool(r.get("ok", true)) == false and String(r.get("reason", "")) == "busy",
                "D: повторное нажатие в busy отказывает")
        r = gs.cloud_check()
        check(bool(r.get("ok", true)) == false and String(r.get("reason", "")) == "busy",
                "D: чтение в busy операции записи отказывает")
        check(mock.write_calls == 1, "D: ровно один вызов записи при повторных нажатиях")
        # доставка: запись -> контрольное чтение -> synced
        mock.deliver_pending()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE,
                "D: после записи идёт контрольное чтение (busy_write)")
        mock.deliver_pending()
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: контрольное чтение подтвердило запись (synced)")
        _drop_state(gs)
        # --- поздний callback после завершения
        pair = _stage10_state("d_late")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "D: подготовка — облако проверено (поздний)")
        check(bool(gs.cloud_upload(false).get("ok", false)), "D: upload (поздний) запущен")
        var sig_n := 0
        gs.cloud.status_changed.connect(
                        func(_s: String, _i: Dictionary) -> void: sig_n += 1)
        mock.emit_write("cloud_late_1", {"ok": false, "reason": "timeout"})
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: поздний write callback не портит статус")
        mock.emit_read("cloud_late_2", {"ok": true, "reason": "success", "data": "{}"})
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: поздний read callback не портит статус")
        check(sig_n == 0, "D: поздние callbacks не создают сигналов")
        _drop_state(gs)
        # --- смена провайдера во время операции: ожидание отменяется
        pair = _stage10_state("d_switch")
        gs = pair[0]
        mock = _stage10_mock(gs)
        check(bool(gs.cloud_check().get("ok", false)), "D: подготовка — облако проверено (смена)")
        mock.write_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_upload(false).get("ok", false)), "D: upload (смена) запущен")
        gs.set_cloud_provider(MockCloudSaveProvider.new())
        mock.deliver_pending()
        check(String(gs.cloud.status) != CloudSaveService.STATUS_BUSY_WRITE,
                "D: смена провайдера отменила ожидание")
        _drop_state(gs)
        # --- запрет upload при небезопасном состоянии локальных сохранений:
        #     GameState создаётся НА платформе с неработающим карантином
        #     (FailingQuarantinePlatform унаследован от тестов этапа 2),
        #     повреждённые копии не уходят в карантин -> сохранение
        #     заблокировано -> заведомо повреждённое состояние нельзя
        #     отправить в облако
        _dir_counter += 1
        var blocked_dir := "user://stage10_d_blocked_%d" % (_dir_counter + STAGE10_DIR_BASE)
        var fail_plat := FailingQuarantinePlatform.new()
        fail_plat.base_dir = blocked_dir
        fail_plat.initialize()
        check(fail_plat.write_save_file(SaveService.FILE_MAIN, "мусор_main"),
                "D: main повреждён (подготовка)")
        check(fail_plat.write_save_file(SaveService.FILE_BACKUP, "broken {"),
                "D: backup повреждён (подготовка)")
        gs = _make_state_platform(blocked_dir, false, fail_plat)
        check(bool(gs.get("_save_blocked")),
                "D: подготовка — сохранение заблокировано после неудачного карантина")
        mock = _stage10_mock(gs)
        r = gs.cloud_upload(false)
        check(bool(r.get("ok", true)) == false
                        and String(r.get("reason", "")) == "save_blocked",
                "D: upload запрещён при заблокированном сохранении")
        check(mock.write_calls == 0,
                "D: заведомо повреждённое состояние не отправляется в облако")
        _drop_state(gs)


# ---------------------------------------------------------------- E. Download

## Загрузка: подтверждение cloud_newer; выбор при конфликте; атомарное
## применение; ошибка применения оставляет локальный профиль; миграция
## старой схемы; нет частичного применения; legacy не теряется.
func _test_e_download() -> void:
        _current = "stage10_e_download"
        # --- cloud_newer: чтение не применяет данные автоматически;
        #     cloud_download применяет целиком, доклаудное — в backup
        var pair := _stage10_state("e_newer")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        var coins0: int = int(gs.player.coins)
        var cloud_copy: Dictionary = gs.build_cloud_snapshot()
        cloud_copy["meta"]["revision"] = int(gs.revision) + 9
        cloud_copy["meta"]["last_write_id"] = "newer_branch"
        cloud_copy["player"] = {"coins": coins0 + 400, "xp": 300, "stars": 2}
        mock.cloud_data = JSON.stringify(cloud_copy)
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение (cloud_newer) запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "E: облачная копия новее")
        # чтение НЕ применило данные автоматически
        check(int(gs.player.coins) == coins0,
                "E: cloud_newer не применяется автоматически")
        # подтверждённая игроком загрузка (UI-подтверждение — вне сервиса)
        var dl: Dictionary = gs.cloud_download()
        check(bool(dl.get("ok", false)), "E: подтверждённая загрузка выполнена")
        check(int(gs.player.coins) == coins0 + 400,
                "E: облачные монеты применены (целиком)")
        check(int(gs.player.xp) == 300, "E: облачный опыт применён (целиком)")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "E: после применения — synced")
        # доклаудное состояние осталось в backup
        var p := _platform_for(String(gs.test_save_dir))
        var backup: Dictionary = _read_json(p, SaveService.FILE_BACKUP)
        check(int(backup.get("player", {}).get("coins", -1)) == coins0,
                "E: доклаудное состояние сохранилось в backup")
        _drop_state(gs)
        # --- конфликт требует выбора: применяется только явным решением
        pair = _stage10_state("e_conflict")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        var foreign: Dictionary = gs.build_cloud_snapshot()
        foreign["meta"]["profile_id"] = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        foreign["meta"]["revision"] = int(gs.revision) + 5
        mock.cloud_data = JSON.stringify(foreign)
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение (конфликт) запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CONFLICT,
                "E: чужой профиль — конфликт")
        check(String(gs.profile_id) != "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
                "E: конфликт не применяется автоматически")
        # явный выбор игрока «Загрузить облачный прогресс»
        var dl2: Dictionary = gs.cloud_download()
        check(bool(dl2.get("ok", false)), "E: явный выбор «загрузить облачный» выполнен")
        check(String(gs.profile_id) == "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
                "E: применён облачный профиль (целиком, после выбора)")
        _drop_state(gs)
        # --- атомарность: копия применяется целиком, без смешивания блоков
        pair = _stage10_state("e_whole")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 5)
        gs.save_now()
        var whole: Dictionary = gs.build_cloud_snapshot()
        whole["meta"]["revision"] = int(gs.revision) + 2
        whole["meta"]["last_write_id"] = "whole_branch"
        whole["player"] = {"coins": 1234, "xp": 555, "stars": 1}
        whole["orders"] = {"completed": {}, "window": []}
        whole["room"] = {"completed_repairs": {}}
        mock.cloud_data = JSON.stringify(whole)
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение (целиком) запущено")
        check(bool(gs.cloud_download().get("ok", false)), "E: загрузка (целиком) выполнена")
        check(int(gs.player.coins) == 1234 and int(gs.player.xp) == 555,
                "E: валюты — из облачной копии")
        check(int(gs.orders.completed_count()) == 0,
                "E: заказы — тоже из облачной копии (новые монеты со старыми заказами невозможно)")
        check(int(gs.room.completed_count()) == 0,
                "E: комната — из облачной копии (атомарно)")
        _drop_state(gs)
        # --- старая схема v7 мигрирует до 8 и применяется
        pair = _stage10_state("e_migrate")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        var v7: Dictionary = _make_downgraded_v7(String(gs.test_save_dir), null)
        v7["meta"]["revision"] = int(gs.revision) + 4
        v7["meta"]["last_write_id"] = "v7_branch"
        mock.cloud_data = JSON.stringify(v7)
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение v7 запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "E: v7-копия мигрировала и сравнилась (cloud_newer)")
        check(int((gs.cloud.last_read_info.get("cloud", {}) as Dictionary)
                        .get("schema_version", 0)) == 8,
                "E: данные чтения — схема 8 после миграции")
        check(bool(gs.cloud_download().get("ok", false)), "E: v7-копия применена")
        check(int(gs.orders.completed_count()) == 3,
                "E: заказы v7-копии восстановлены после миграции")
        _drop_state(gs)
        # --- неизвестные блоки и legacy не теряются при применении
        pair = _stage10_state("e_legacy")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        var with_legacy: Dictionary = gs.build_cloud_snapshot()
        with_legacy["meta"]["revision"] = int(gs.revision) + 1
        with_legacy["meta"]["last_write_id"] = "legacy_branch"
        with_legacy["seasonal"] = {"active": "winter_festival", "future_field": 42}
        with_legacy["custom_future_block"] = {"payload": [1, 2, 3]}
        with_legacy["ads"]["some_future_stat"] = 7
        mock.cloud_data = JSON.stringify(with_legacy)
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение (legacy) запущено")
        check(bool(gs.cloud_download().get("ok", false)), "E: загрузка (legacy) выполнена")
        gs.save_now()
        var after: Dictionary = _read_json(_platform_for(String(gs.test_save_dir)),
                        SaveService.FILE_MAIN)
        check((after.get("seasonal", {}) as Dictionary).get("active", "") == "winter_festival",
                "E: passthrough-блок seasonal перенесён")
        check(after.has("custom_future_block"),
                "E: неизвестный корневой блок перенесён")
        check(((after.get("ads", {}) as Dictionary).get("legacy", {}) as Dictionary)
                        .get("some_future_stat", -1) == 7,
                "E: неизвестное поле блока ads ушло в legacy (не уничтожено)")
        _drop_state(gs)


# ---------------------------------------------------------------- F. Reset/Delete

## Сброс и удаление: reset не трогает облако; удаление только с
## подтверждением и не трогает локальный профиль; поздние callbacks
## старого профиля игнорируются.
func _test_f_reset_delete() -> void:
        _current = "stage10_f_reset"
        # --- reset не удаляет и не перезаписывает облако автоматически
        var pair := _stage10_state("f_reset")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "F: подготовка — облако проверено")
        check(bool(gs.cloud_upload(false).get("ok", false)), "F: подготовка — облако записано")
        var cloud_before := mock.cloud_data
        gs.reset_progress()
        check(mock.cloud_data == cloud_before,
                "F: reset не удалил и не перезаписал облачную копию")
        check(mock.write_calls == 1, "F: reset не запустил автоматический upload")
        # после reset облако содержит прежнюю копию: профиль_id в новой
        # игре сохраняется (существующее поведение new_game), ревизия
        # облака выше перезапущенной локальной — копия НИКОГДА не считается
        # совпадающей: ни скачать, ни перезаписать молча нельзя
        check(bool(gs.cloud_check().get("ok", false)), "F: чтение после reset запущено")
        var after_reset_decision := String(gs.cloud.last_read_info.get("decision", ""))
        check(after_reset_decision != "same" and after_reset_decision != "cloud_empty",
                "F: облако после reset не считается совпадающим/пустым (%s)" % after_reset_decision)
        var r: Dictionary = gs.cloud_upload(false)
        check(bool(r.get("ok", true)) == false
                        and String(r.get("reason", "")) == "confirmation_required",
                "F: upload поверх облачной копии после reset требует подтверждения")
        _drop_state(gs)
        # --- удаление: только с подтверждением
        pair = _stage10_state("f_delete")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "F: подготовка — облако проверено (2)")
        check(bool(gs.cloud_upload(false).get("ok", false)), "F: подготовка — облако записано (2)")
        r = gs.cloud_delete(false)
        check(bool(r.get("ok", true)) == false
                        and String(r.get("reason", "")) == "confirmation_required",
                "F: удаление без подтверждения отказывает")
        check(mock.delete_calls == 0, "F: без подтверждения удаление не стартует")
        # подтверждённое удаление не трогает локальный профиль
        var rev0: int = int(gs.revision)
        var coins0: int = int(gs.player.coins)
        r = gs.cloud_delete(true)
        check(bool(r.get("ok", false)), "F: подтверждённое удаление выполнено")
        check(mock.cloud_data == "", "F: облачная копия удалена")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "F: после удаления — cloud_empty")
        check(int(gs.revision) == rev0 and int(gs.player.coins) == coins0,
                "F: удаление не трогает локальный профиль")
        # локальные файлы не удалены
        var p := _platform_for(String(gs.test_save_dir))
        check(p.save_file_exists(SaveService.FILE_MAIN),
                "F: локальный main не удалён облачной операцией")
        # --- ошибка удаления не отображается как успех
        mock.delete_result = "network_error"
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "F: перепроверка облака для теста ошибки")
        check(bool(gs.cloud_upload(false).get("ok", false)), "F: облако перезаписано для теста ошибки")
        r = gs.cloud_delete(true)
        check(String(gs.cloud.status) == CloudSaveService.STATUS_OFFLINE,
                "F: ошибка удаления — честный статус offline (не успех)")
        check(mock.cloud_data != "", "F: облако не удалено при ошибке")
        check(String(gs.cloud.last_error) == "network_error",
                "F: причина ошибки удаления сохранена")
        _drop_state(gs)
        # --- callback старого профиля игнорируется
        pair = _stage10_state("f_oldcb")
        gs = pair[0]
        mock = _stage10_mock(gs)
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_check().get("ok", false)), "F: отложенное чтение запущено")
        # профиль сменился ДО доставки callback
        gs.new_game()
        var new_pid := String(gs.profile_id)
        mock.deliver_pending()
        check(gs.cloud.last_read_info.is_empty(),
                "F: callback чтения старого профиля не создал данных")
        check(String(gs.profile_id) == new_pid,
                "F: поздний callback не поменял текущий профиль")
        _drop_state(gs)


# ---------------------------------------------------------------- G. UI

## UI: unavailable/cloud_newer/conflict/synced/busy; закрытие панели до
## callback; восстановление ввода; отсутствие невидимого модального слоя;
## блокировка interstitial; размеры при 405×720.
func _test_g_cloud_ui() -> void:
        _current = "stage10_g_ui"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "UI: автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var vis := _visible_rect(ui)
        # панель облака — БЕЗ типизированной ссылки (см. шапку файла)
        var panel: Control = ui.get("cloud_panel")
        check(panel != null, "UI: панель облака построена")
        if panel == null:
                return
        # --- unavailable (production NullCloudSaveProvider)
        ui.call("show_cloud", true)
        await _frames(2)
        check(panel.visible, "UI: панель облака открывается")
        var st: Dictionary = gs.get_cloud_status()
        check(String(st.get("status", "")) == CloudSaveService.STATUS_UNAVAILABLE,
                "UI: статус — unavailable (production)")
        var status_label: Label = panel.find_child("CloudStatus", true, false)
        check(status_label != null and String(status_label.text) == Loc.t("cloud.status.unavailable"),
                "UI: честный текст «Облако недоступно»")
        var msg_label: Label = panel.find_child("CloudMessage", true, false)
        check(msg_label != null and String(msg_label.text) == Loc.t("cloud.unavailable"),
                "UI: сообщение «Облако недоступно на этой платформе»")
        var check_btn: Button = panel.find_child("CloudCheckButton", true, false)
        var up_btn: Button = panel.find_child("CloudUploadButton", true, false)
        var dl_btn: Button = panel.find_child("CloudDownloadButton", true, false)
        var del_btn: Control = panel.find_child("CloudDeleteButton", true, false)
        check(check_btn != null and check_btn.disabled, "UI: «Проверить облако» отключена")
        check(up_btn != null and up_btn.disabled, "UI: «Сохранить в облако» отключена")
        check(dl_btn != null and dl_btn.disabled, "UI: «Загрузить из облако» отключена")
        check(del_btn != null and not del_btn.visible,
                "UI: «Удалить облачную копию» скрыта без данных")
        # пункт меню открывает панель
        ui.call("show_cloud", false)
        await _frames(2)
        ui.call("_open_settings")
        await _frames(2)
        var dlg: AcceptDialog = null
        for child in ui.get_children():
                if child is AcceptDialog:
                        dlg = child
                        break
        check(dlg != null, "UI: меню открыто")
        if dlg != null:
                var cloud_item: Button = dlg.find_child("CloudMenuItem", true, false)
                check(cloud_item != null, "UI: пункт «Облачное сохранение» есть в меню")
                check(cloud_item != null and String(cloud_item.text) == Loc.t("cloud.menu_item"),
                                "UI: текст пункта — «Облачное сохранение»")
                if cloud_item != null:
                        cloud_item.pressed.emit()
                        await _frames(3)
                        check(panel.visible, "UI: пункт меню открывает панель облака")
                dlg.hide()
                dlg.queue_free()
                await _frames(2)
        # панель осталась открыта из пункта меню — закрываем, чтобы
        # следующий show_cloud(true) запустил проверку облака
        ui.call("show_cloud", false)
        await _frames(2)
        # --- cloud_newer через mock: предложение загрузить с подтверждением
        var mock := MockCloudSaveProvider.new()
        gs.set_cloud_provider(mock)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        var coins0: int = int(gs.player.coins)
        var cloud_copy: Dictionary = gs.build_cloud_snapshot()
        cloud_copy["meta"]["revision"] = int(gs.revision) + 5
        cloud_copy["meta"]["last_write_id"] = "ui_newer"
        cloud_copy["player"] = {"coins": coins0 + 400, "xp": 555, "stars": 0}
        mock.cloud_data = JSON.stringify(cloud_copy)
        ui.call("show_cloud", true)
        await _frames(4)
        check(String(gs.get_cloud_status().get("decision", "")) == "cloud_newer",
                "UI: панель запускает проверку облака (cloud_newer)")
        check(int(gs.player.coins) == coins0,
                "UI: cloud_newer не применяется автоматически")
        dl_btn = panel.find_child("CloudDownloadButton", true, false)
        check(dl_btn != null and not dl_btn.disabled,
                "UI: «Загрузить из облако» активна при cloud_newer")
        if dl_btn != null:
                dl_btn.pressed.emit()
                await _frames(3)
                var conf: ConfirmationDialog = panel.find_child("CloudDownloadConfirm", true, false) as ConfirmationDialog
                check(conf != null and conf.visible,
                                "UI: cloud_newer требует подтверждения (диалог)")
                if conf != null:
                        conf.get_ok_button().pressed.emit()
                        await _frames(4)
                        check(int(gs.player.coins) == coins0 + 400,
                                        "UI: подтверждённая загрузка применила облачную копию")
        await _frames(2)
        # --- conflict: отдельный экран выбора
        var foreign: Dictionary = gs.build_cloud_snapshot()
        foreign["meta"]["profile_id"] = "12345678-90ab-cdef-1234-567890abcdef"
        foreign["meta"]["revision"] = int(gs.revision) + 3
        mock.cloud_data = JSON.stringify(foreign)
        panel.find_child("CloudCheckButton", true, false).pressed.emit()
        await _frames(4)
        check(String(gs.get_cloud_status().get("decision", "")) == "conflict",
                "UI: конфликт обнаружен повторной проверкой")
        dl_btn = panel.find_child("CloudDownloadButton", true, false)
        check(dl_btn != null and not dl_btn.disabled,
                "UI: «Загрузить из облако» активна при конфликте (выбор)")
        if dl_btn != null:
                dl_btn.pressed.emit()
                await _frames(3)
                # этап 10.1: компактный Control-диалог внутри панели
                var cdlg: Control = panel.find_child("CloudConflictDialog", true, false) as Control
                check(cdlg != null and cdlg.visible,
                                "UI: конфликт открывает отдельный экран выбора")
                if cdlg != null:
                        var load_b: Button = cdlg.find_child("ConflictLoadCloudButton", true, false)
                        var keep_b: Button = cdlg.find_child("ConflictKeepLocalButton", true, false)
                        check(load_b != null and String(load_b.text) == Loc.t("cloud.conflict.load_cloud"),
                                        "UI: кнопка «Загрузить облачный прогресс»")
                        check(keep_b != null and String(keep_b.text) == Loc.t("cloud.conflict.keep_local"),
                                        "UI: кнопка «Оставить локальный прогресс»")
                        check(load_b == null or load_b.size.y >= 48.0,
                                        "UI: кнопки экрана конфликта >= 48 пикселей")
                        keep_b.pressed.emit()
                        await _frames(2)
        # --- synced: запись через панель (проверка -> пусто -> upload)
        mock.cloud_data = ""
        panel.find_child("CloudCheckButton", true, false).pressed.emit()
        await _frames(3)
        up_btn = panel.find_child("CloudUploadButton", true, false)
        check(up_btn != null and not up_btn.disabled,
                "UI: «Сохранить в облако» активна при пустом облаке")
        if up_btn != null:
                up_btn.pressed.emit()
                # панель сама проверяет облако и затем записывает
                await _frames(6)
                check(String(gs.get_cloud_status().get("status", "")) == CloudSaveService.STATUS_SYNCED,
                                "UI: запись через панель завершена (synced)")
                status_label = panel.find_child("CloudStatus", true, false)
                check(String(status_label.text) == Loc.t("cloud.status.synced"),
                                "UI: текст статуса — «Синхронизировано»")
        # --- удаление облачной копии: подтверждение
        del_btn = panel.find_child("CloudDeleteButton", true, false)
        check(del_btn != null and del_btn.visible and not del_btn.disabled,
                "UI: «Удалить облачную копию» видна после записи")
        if del_btn != null:
                del_btn.pressed.emit()
                await _frames(3)
                var dconf: ConfirmationDialog = panel.find_child("CloudDeleteConfirm", true, false) as ConfirmationDialog
                check(dconf != null and dconf.visible,
                                "UI: удаление требует ConfirmationDialog")
                if dconf != null:
                        check(String(dconf.dialog_text) == Loc.t("cloud.confirm.delete_text"),
                                        "UI: текст подтверждения удаления однозначен")
                        dconf.canceled.emit()
                        dconf.queue_free()
                        await _frames(2)
        # --- busy: повторное нажатие не создаёт вторую операцию
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_check().get("ok", false)), "UI: busy-чтение запущено")
        check(bool(panel.find_child("CloudCheckButton", true, false).disabled),
                "UI: в busy кнопки отключены")
        check(bool(panel.find_child("CloudBusy", true, false).visible),
                "UI: busy-индикатор виден")
        var calls0: int = mock.read_calls
        panel.find_child("CloudCheckButton", true, false).pressed.emit()
        check(mock.read_calls == calls0, "UI: повторное нажатие в busy не дублирует операцию")
        # --- закрытие панели до callback: ввод восстановлен, STOP-слоя нет
        ui.call("show_cloud", false)
        await _frames(2)
        check(not panel.visible, "UI: панель закрыта во время операции")
        check(bool(gs.get("ads_ui_safe")),
                        "UI: после закрытия панели ввод восстановлен (безопасный момент)")
        var stop_left := false
        for child in panel.get_children():
                if child is Control and (child as Control).mouse_filter == Control.MOUSE_FILTER_STOP \
                                and (child as Control).is_visible_in_tree():
                        stop_left = true
        check(not stop_left, "UI: невидимого STOP-слоя не осталось")
        # операция продолжается в сервисе; поздний callback не ломает UI
        mock.read_mode = MockCloudSaveProvider.MODE_IMMEDIATE
        mock.deliver_pending()
        await _frames(2)
        check(is_instance_valid(panel), "UI: панель жива после позднего callback")
        # --- interstitial не появляется поверх cloud-панели:
        #     заказы доводятся до 5-го при production-рекламе (показ
        #     невозможен), затем mock-реклама + открытая панель
        #     блокируют показ
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        gs.set_ads_provider(_stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS))
        check(int(gs.orders.completed_count()) >= 5,
                        "UI: подготовка — заказы выполнены")
        check(gs.ads.interstitials_shown == 0,
                        "UI: подготовка — показов ещё не было (cooldown чист)")
        ui.call("show_cloud", true)
        await _frames(2)
        check(panel.visible, "UI: панель облака открыта (interstitial-тест)")
        var allow: Dictionary = gs.can_show_interstitial_now()
        check(not bool(allow.get("ok", true))
                        and String(allow.get("reason", "")) == "unsafe_moment",
                "UI: открытая панель облака блокирует interstitial (unsafe_moment)")
        # попытка показа при открытой панели не открывает рекламу
        gs.call("_maybe_show_interstitial")
        await _frames(3)
        var overlay: MockAdOverlay = ui.get_tree().root.find_child("MockAdOverlay", true, false) as MockAdOverlay
        check(overlay == null, "UI: interstitial не показан поверх cloud-панели")
        check(gs.ads.interstitials_shown == 0, "UI: счётчик показов не вырос")
        ui.call("show_cloud", false)
        await _frames(2)
        allow = gs.can_show_interstitial_now()
        check(bool(allow.get("ok", false)),
                "UI: после закрытия панели interstitial снова разрешён")
        # показ теперь возможен — доводим до конца и закрываем (очистка)
        gs.call("_maybe_show_interstitial")
        await _frames(3)
        overlay = ui.get_tree().root.find_child("MockAdOverlay", true, false) as MockAdOverlay
        if overlay != null:
                var rid := String(gs.ads.active_request_id())
                if rid != "":
                        (gs.ads.provider as MockAdsProvider).mock_close_interstitial(rid)
        await _frames(2)
        # --- компоновка 405×720 (панель целиком в окне, кнопки >= 48)
        ui.call("show_cloud", true)
        await _frames(3)
        var card: Control = panel.find_child("CloudPanelCard", true, false)
        check(card != null, "UI: карточка панели построена")
        if card != null:
                check(_rect_inside(card.get_global_rect(), vis),
                        "UI: панель целиком в окне при 405x720")
        for node_name in ["CloudCheckButton", "CloudUploadButton",
                        "CloudDownloadButton", "CloudCloseButton"]:
                var b: Button = panel.find_child(node_name, true, false)
                check(b != null and b.size.y >= 48.0,
                                "UI: %s >= 48 пикселей" % node_name)
        # тексты не обрезаются: карточка внутри окна (autowrap включён)
        ui.call("show_cloud", false)
        await _frames(2)
        # --- возврат production-провайдеров и чистый профиль
        gs.set_ads_provider(NullAdsProvider.new())
        gs.set_cloud_provider(NullCloudSaveProvider.new())
        _fresh_profile(gs)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- H. Регрессии

## Регрессии: игровой баланс не изменился; rewarded ровно 50; interstitial
## timestamp — время фактического показа; сюжетный путь с локальным
## NullCloudSaveProvider; production без mock-облака; SDK и сеть не подключены.
func _test_h_regressions() -> void:
        _current = "stage10_h_regress"
        var pair := _stage10_state("h_story")
        var gs: Node = pair[0]
        check(gs.cloud.provider is NullCloudSaveProvider,
                "H: production-провайдер облака — NullCloudSaveProvider (по умолчанию)")
        check(gs.ads.provider is NullAdsProvider,
                "H: production-провайдер рекламы — NullAdsProvider (не изменился)")
        # полный сюжетный путь (30 заказов, 10 ремонтов, 6555/1529/10+10)
        gs.skip_tutorial()
        var acc := {"earned": 0, "spent": 0}
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var order: OrderDefinition = gs.registry.get_order(oid)
                if order == null:
                        check(false, "H: заказ %s не найден" % oid)
                        return
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _story_repair(gs, "repair_walls", acc)
                        _story_repair(gs, "repair_window", acc)
                if not _place_requirements(gs, order):
                        check(false, "H: нет клеток для %s" % oid)
                        return
                var res: Dictionary = gs.fulfill_order(oid)
                if not bool(res.ok):
                        check(false, "H: %s не выполнен (%s)" % [oid, String(res.get("reason", ""))])
                        return
                acc["earned"] += int((res.get("reward", {}) as Dictionary).get("stars", 0))
        for _i in range(gs.registry.repairs.size()):
                var rid := String(gs.room.current_repair_id())
                if rid == "":
                        break
                var can: Dictionary = gs.room.can_repair(rid, gs.orders.completed, gs.player.stars)
                if not bool(can.ok):
                        break
                if not _story_repair(gs, rid, acc):
                        break
        check(int(gs.orders.completed_count()) == 30, "H: 30 заказов выполнены")
        check(int(gs.room.completed_count()) == 10, "H: 10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "H: ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "H: ровно 1529 опыта (%d)" % int(gs.player.xp))
        check(int(acc["earned"]) == 10 and int(acc["spent"]) == 10,
                "H: 10 звёзд заработано и 10 потрачено")
        check(int(gs.ads.interstitials_shown) == 0 and int(gs.ads.rewarded_completed) == 0,
                "H: ни одного рекламного показа (NullAdsProvider)")
        _drop_state(gs)
        # --- rewarded ровно 50 и interstitial timestamp — время ad_shown
        pair = _stage10_state("h_ads")
        gs = pair[0]
        var plat: ControlledTimePlatform = pair[1]
        var ads_mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(ads_mock)
        var coins0: int = int(gs.player.coins)
        var rr: Dictionary = gs.show_rewarded()
        ads_mock.mock_complete_rewarded(String(rr.get("request_id", "")))
        check(int(gs.player.coins) == coins0 + 50,
                "H: rewarded — ровно 50 монет (без изменений)")
        ads_mock.scenario = MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.interstitials_shown) == 1,
                "H: interstitial показан (5-й заказ)")
        check(gs.ads.last_interstitial_unix == plat.server_time,
                "H: interstitial timestamp — время фактического ad_shown")
        _drop_state(gs)
        # --- производство не использует MockCloudSaveProvider
        var null_p: Object = NullCloudSaveProvider.new()
        check(not (null_p is MockCloudSaveProvider),
                "H: NullCloudSaveProvider — не наследник mock")
        var mock_p := MockCloudSaveProvider.new()
        check(mock_p is CloudSaveProvider and String(mock_p.provider_id) == "mock",
                "H: mock-провайдер — только тестовый идентификатор")
        # --- настоящие SDK и сеть не подключены
        var factory_result: Object = PlatformFactory.create_default()
        check(not (factory_result is MockCloudSaveProvider),
                "H: PlatformFactory не создаёт облачных провайдеров")
        check(factory_result is LocalPlatformService or factory_result is AndroidPlatformService,
                "H: PlatformFactory по-прежнему возвращает локальную платформу")
        check(GameState.SCHEMA_VERSION == 8 and SaveService.SCHEMA_VERSION_MAX == 8,
                "H: схема сохранения осталась 8 (без новой миграции)")
        check(GameState.APP_VERSION == "0.12.0", "H: версия приложения — 0.12.0 (этап 12)")
        check(GameState.REWARDED_COINS == 50
                        and GameState.INTERSTITIAL_ORDER_STEP == 5
                        and AdsService.INTERSTITIAL_COOLDOWN_SEC == 180.0,
                "H: замороженные константы рекламы не изменились")
        check(GameState.KNOWN_SAVE_BLOCKS.has("ads") and not GameState.KNOWN_SAVE_BLOCKS.has("cloud"),
                "H: блок cloud не входит в игровое сохранение")
        # исходники облака не содержат сетевых вызовов и JavaScriptBridge
        var forbidden := ["JavaScriptBridge", "HTTPRequest", "http://", "https://"]
        var checked_files := [
                "res://scripts/cloud/cloud_save_provider.gd",
                "res://scripts/cloud/null_cloud_save_provider.gd",
                "res://scripts/cloud/mock_cloud_save_provider.gd",
                "res://scripts/cloud/cloud_save_service.gd",
                "res://scripts/cloud/cloud_save_compare.gd",
        ]
        for file_path in checked_files:
                var txt := FileAccess.get_file_as_string(file_path)
                check(txt != "", "H: файл читается: %s" % file_path)
                if txt == "":
                        continue
                for token in forbidden:
                        check(not txt.contains(token),
                                        "H: %s без %s" % [file_path, token])
