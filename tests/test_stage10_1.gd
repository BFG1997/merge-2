extends "res://tests/test_stage10.gd"
## Автотесты этапа 10.1: исправления дефектов безопасности облачной
## синхронизации. Наследует ВСЕ сценарии этапов 1–10 (без ослабления)
## и добавляет независимые проверки двух дефектов:
##
## A. Stale read после локальных СОХРАНЕНИЙ: local revision=1 -> облако 6
##    (cloud_newer) -> локальные монеты и сохранения до revision=7 ->
##    has_fresh_read_info()==false -> request_download_info()==stale_read ->
##    cloud_download отклонён (без save_now, ревизий, backup, изменений
##    монет/поле/заказов) -> повторное чтение даёт local_newer.
## B. Stale read после НЕСОХРАНЁННОГО изменения: ревизия и last_write_id
##    прежние, содержимое изменилось — чтение устарело, download отклонён,
##    новые монеты и поле не затронуты, лишних сохранений нет.
## C. Upload по устаревшему чтению запрещён: и confirmed=false
##    (confirmation_required/stale_read), и confirmed=true (stale_read —
##    подтверждение не является разрешением писать вслепую); провайдер
##    write_save() не вызывается; только новое чтение (local_newer) и
##    новое подтверждение разрешают запись; после verify — synced.
## D. Verify после upload сравнивает ВЕСЬ отправленный снимок ВКЛЮЧАЯ
##    meta: подмена profile_id/revision/last_write_id/schema_version (и
##    остальных полей meta) — error/verify_failed, synced запрещён,
##    локальный профиль и ревизия не изменились; действительно идентичная
##    копия проходит verify (int/float и форматирование JSON не создают
##    ложных расхождений); после synced последующая проверка — same;
##    локальное изменение после synced снова делает чтение устаревшим.
## E. Регрессии: delayed/double/stale/late callbacks игнорируются; смена
##    профиля/провайдера отменяет операции; backup/temp не отправляются;
##    повреждённое облако не применяется; миграции v1–v7 работают; reset
##    не трогает облако; NullCloudSaveProvider — production по умолчанию;
##    rewarded ровно 50; interstitial timestamp — время ad_shown; полный
##    сюжетный путь (30 заказов, 10 ремонтов, 6555/1529/10+10) с
##    подключённым mock-облаком; UI stale-состояния и компактный экран
##    конфликта (карточка целиком в 405x720, без блокирующего слоя).
##
## Изоляция: каталоги сохранений этапа 10.1 (STAGE10_1_DIR_BASE) не
## пересекаются с этапами 1–10. Подмена meta — наследник
## MockCloudSaveProvider, правящий ОДНО поле meta после записи.

## Смещение каталогов сохранений этапа 10.1.
const STAGE10_1_DIR_BASE := 600000

## Чужой профиль для подмены meta.profile_id.
const FOREIGN_PROFILE_ID := "fedcba98-7654-3210-fedc-ba9876543210"


## Провайдер-подменщик (этап 10.1): после УСПЕШНОЙ записи меняет одно
## поле meta в «облаке» — имитация недобросовестного/сбойного облачного
## SDK, возвращающего изменённые метаданные. Игровые блоки не трогает.
class TamperMetaProvider extends MockCloudSaveProvider:
        ## Имя поля meta для подмены ("profile_id", "revision",
        ## "last_write_id", "schema_version", "updated_at").
        var tamper_field := ""
        ## Значение, которое записывается в это поле.
        var tamper_value: Variant = null

        func _build_write_result(payload_text: String) -> Dictionary:
                var r := super(payload_text)
                if bool(r.get("ok", false)) and tamper_field != "" \
                                and cloud_data != "":
                        var parsed: Variant = JSON.parse_string(cloud_data)
                        if parsed is Dictionary:
                                var d: Dictionary = parsed
                                var meta: Dictionary = d.get("meta", {})
                                meta[tamper_field] = tamper_value
                                d["meta"] = meta
                                cloud_data = JSON.stringify(d)
                return r


func _run_stage9_1() -> void:
        # сначала — все сценарии этапов 1–10, затем этап 10.1
        await super()
        await _run_stage10_1()


func _run_stage10_1() -> void:
        _header("этап 10.1: A. Stale read после локальных сохранений")
        _test_a_stale_after_saved_changes()
        _header("этап 10.1: B. Stale read после несохранённого изменения")
        _test_b_stale_after_unsaved_change()
        _header("этап 10.1: C. Upload по устаревшему чтению")
        _test_c_upload_stale()
        _header("этап 10.1: D. Verify подмены meta")
        _test_d_verify_meta_tampering()
        _header("этап 10.1: E. Регрессии (callbacks/файлы/миграции/сюжет/UI)")
        _test_e_regressions()
        await _test_e_cloud_ui_stale_conflict()


# ---------------------------------------------------------------- утилиты

## Изолированный GameState этапа 10.1 с контролируемым временем.
func _stage10_1_state(label: String, start_time: float = 1000.0) -> Array:
        _dir_counter += 1
        var dir := "user://stage10_1_%s_%d" % [label, _dir_counter + STAGE10_1_DIR_BASE]
        var plat := ControlledTimePlatform.new()
        plat.server_time = start_time
        var gs: Node = _make_state_platform(dir, true, plat)
        return [gs, plat]


# ---------------------------------------------------------------- A

## Локальные сохранения после чтения: local 1 -> cloud 6 -> local 7.
## Старое решение cloud_newer непригодно; новое чтение даёт local_newer.
func _test_a_stale_after_saved_changes() -> void:
        _current = "stage10_1_a_stale_saved"
        var pair := _stage10_1_state("a_saved")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        # 1. локальная ревизия 1
        gs.save_now()
        check(int(gs.revision) == 1, "A(1): локальная ревизия 1")
        # 2. облако — ревизия 6
        mock.cloud_data = _stage10_cloud_copy(gs, 5, "cloud_w6")
        # 3. cloud_check() -> cloud_newer
        check(bool(gs.cloud_check().get("ok", false)), "A(3): проверка облака запущена")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "cloud_newer",
                "A(3): решение cloud_newer (облако 6 > локально 1)")
        check(gs.cloud.has_fresh_read_info(), "A(3): сразу после чтения данные свежие")
        # 4. локально получены монеты, сохранения до ревизии 7
        var coins0: int = int(gs.player.coins)
        gs.player.add_coins(150)
        for _i in range(6):
                gs.save_now()
        check(int(gs.revision) == 7, "A(4): локальная ревизия 7")
        # 5. старое чтение устарело
        check(not gs.cloud.has_fresh_read_info(), "A(5): has_fresh_read_info() == false")
        check(gs.cloud.has_stale_read_info(), "A(5): has_stale_read_info() == true")
        # 6. request_download_info -> stale_read, данные не отдаются
        var req: Dictionary = gs.cloud.request_download_info()
        check(not bool(req.get("ok", true)) and String(req.get("reason", "")) == "stale_read",
                "A(6): request_download_info -> stale_read")
        check((req.get("info", {}) as Dictionary).is_empty(),
                "A(6): данные для применения не отдаются")
        # 7. cloud_download отклонён
        var rev0: int = int(gs.revision)
        var saves0: int = int(gs.stats.total_saves)
        var wid0: String = String(gs.last_write_id)
        var reads0: int = mock.read_calls
        var p := _platform_for(String(gs.test_save_dir))
        var backup_before := p.read_save_file(SaveService.FILE_BACKUP)
        var dl: Dictionary = gs.cloud_download()
        check(not bool(dl.get("ok", true)) and String(dl.get("reason", "")) == "stale_read",
                "A(7): cloud_download отклонён (stale_read)")
        # 8. монеты, ревизия, last_write_id не изменены попыткой download;
        #    никаких локальных сохранений, нового backup и новых чтений
        check(int(gs.revision) == rev0 and int(gs.stats.total_saves) == saves0,
                "A(8): download не увеличил ревизию и не создал сохранений")
        check(String(gs.last_write_id) == wid0, "A(8): last_write_id не изменился")
        check(int(gs.player.coins) == coins0 + 150, "A(8): монеты не изменены попыткой download")
        check(p.read_save_file(SaveService.FILE_BACKUP) == backup_before,
                "A(8): новый backup не создавался (содержимое backup прежнее)")
        check(mock.read_calls == reads0, "A(8): попытка download не создала чтений облака")
        # 9. повторное чтение пересчитывает решение
        check(bool(gs.cloud_check().get("ok", false)), "A(9): повторное чтение запущено")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "local_newer",
                "A(9): решение стало local_newer (локально 7 > облако 6), не cloud_newer")
        check(gs.cloud.has_fresh_read_info(), "A(9): новое чтение свежее")
        var dl2: Dictionary = gs.cloud_download()
        check(not bool(dl2.get("ok", true)) and String(dl2.get("reason", "")) == "not_allowed",
                "A(9): свежее решение local_newer запрещает загрузку старого облака")
        _drop_state(gs)


# ---------------------------------------------------------------- B

## Несохранённое локальное изменение: ревизия и last_write_id прежние,
## содержимое изменилось — чтение устарело, download отклонён.
func _test_b_stale_after_unsaved_change() -> void:
        _current = "stage10_1_b_stale_unsaved"
        var pair := _stage10_1_state("b_unsaved")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        gs.save_now()
        mock.cloud_data = _stage10_cloud_copy(gs, 5, "cloud_w6")
        check(bool(gs.cloud_check().get("ok", false)), "B(1): чтение cloud_newer запущено")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "cloud_newer",
                "B(1): решение cloud_newer")
        check(gs.cloud.has_fresh_read_info(), "B(1): после чтения данные свежие")
        # техническое сохранение БЕЗ изменения состояния (штатный save_now
        # при открытии диалога/потере фокуса окна — поведение этапа 3)
        # меняет только meta и НЕ делает решение непригодным: состояние
        # игрока то же самое, решение остаётся действительным
        var rev_tech: int = int(gs.revision)
        gs.save_now()
        check(int(gs.revision) == rev_tech + 1,
                "B: техническое сохранение штатно увеличило ревизию")
        check(gs.cloud.has_fresh_read_info(),
                "B: техническое сохранение без изменения содержимого сохраняет свежесть")
        # 2. изменение монет БЕЗ save_now()
        var coins0: int = int(gs.player.coins)
        var rev0: int = int(gs.revision)
        var saves0: int = int(gs.stats.total_saves)
        var wid0: String = String(gs.last_write_id)
        gs.player.add_coins(77)
        check(int(gs.revision) == rev0 and int(gs.stats.total_saves) == saves0,
                "B(2): несохранённое изменение не создало ревизий/сохранений")
        # 3. чтение устарело по содержимому (ревизия и write_id прежние)
        check(not gs.cloud.has_fresh_read_info(),
                "B(3): has_fresh_read_info() == false (содержимое изменилось без сохранения)")
        check(gs.cloud.has_stale_read_info(), "B(3): has_stale_read_info() == true")
        # 4. cloud_download отклонён
        var reads0: int = mock.read_calls
        var dl: Dictionary = gs.cloud_download()
        check(not bool(dl.get("ok", true)) and String(dl.get("reason", "")) == "stale_read",
                "B(4): cloud_download отклонён (stale_read)")
        # 5. новые монеты и состояние поля остались без изменений;
        #     попытка не создала дополнительных сохранений и чтений
        check(int(gs.player.coins) == coins0 + 77,
                "B(5): новые монеты не заменены облачными (потери нет)")
        check(int(gs.revision) == rev0 and int(gs.stats.total_saves) == saves0,
                "B(5): попытка download не создала дополнительных локальных сохранений")
        check(String(gs.last_write_id) == wid0, "B(5): last_write_id прежний")
        check(mock.read_calls == reads0, "B(5): попытка download не создала чтений облака")
        # 6. request_download_info тоже возвращает stale_read
        var req: Dictionary = gs.cloud.request_download_info()
        check(not bool(req.get("ok", true)) and String(req.get("reason", "")) == "stale_read",
                "B(6): request_download_info -> stale_read")
        # после сохранения изменение всё ещё фиксируется (ревизия растёт)
        gs.save_now()
        check(not gs.cloud.has_fresh_read_info(),
                "B: сохранение несохранённого изменения тоже делает чтение устаревшим")
        _drop_state(gs)


# ---------------------------------------------------------------- C

## Upload после локальных изменений: первый upload в пустое облако ->
## synced; изменение + сохранение; upload(false) и upload(true) по
## старому чтению не пишут; новое чтение -> local_newer; новое
## подтверждение разрешает; после verify — synced.
func _test_c_upload_stale() -> void:
        _current = "stage10_1_c_upload_stale"
        var pair := _stage10_1_state("c_upload")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        # 1. первый upload в пустое облако -> synced
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "C(1): проверка пустого облака запущена")
        var r: Dictionary = gs.cloud_upload(false)
        check(bool(r.get("ok", false)), "C(1): первый upload запущен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "C(1): первый upload — synced (verify совпал)")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same",
                "C(1): решение same после verify")
        check(gs.cloud.has_fresh_read_info(),
                "C(1): свежесть сохранена (якорь — снимок, отправленный на upload)")
        check(mock.write_calls == 1, "C(1): одна запись")
        var rev_after_first: int = int(gs.revision)
        var saves_after_first: int = int(gs.stats.total_saves)
        # 2. локальный профиль изменён и сохранён (ревизия выросла)
        gs.player.add_coins(40)
        gs.save_now()
        check(int(gs.revision) == rev_after_first + 1, "C(2): локальная ревизия выросла")
        # 3. upload(false) по устаревшему чтению не начинает запись
        r = gs.cloud_upload(false)
        check(not bool(r.get("ok", true))
                        and String(r.get("reason", "")) == "confirmation_required"
                        and String(r.get("decision", "")) == "stale_read",
                "C(3): upload(false) -> confirmation_required/stale_read")
        # 4. write_calls не увеличился
        check(mock.write_calls == 1, "C(4): write_calls не увеличился")
        # 5. upload(true) на основании старого чтения тоже не пишет вслепую
        r = gs.cloud_upload(true)
        check(not bool(r.get("ok", true)) and String(r.get("reason", "")) == "stale_read",
                "C(5): upload(true) -> stale_read (подтверждение не пишет вслепую)")
        check(mock.write_calls == 1, "C(5): provider.write_save() не вызывался")
        # 6. новое чтение пересчитывает решение
        check(bool(gs.cloud_check().get("ok", false)), "C(6): новое чтение запущено")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "local_newer",
                "C(6): решение local_newer (локально новее облака)")
        # 7. только новое подтверждение разрешает upload
        r = gs.cloud_upload(false)
        check(not bool(r.get("ok", true))
                        and String(r.get("reason", "")) == "confirmation_required"
                        and String(r.get("decision", "")) == "local_newer",
                "C(7): свежее local_newer требует подтверждения")
        var rev_before_upload: int = int(gs.revision)
        var saves_before_upload: int = int(gs.stats.total_saves)
        r = gs.cloud_upload(true)
        check(bool(r.get("ok", false)), "C(7): новое подтверждение разрешает запись")
        check(mock.write_calls == 2, "C(7): ровно две записи (по одной на подтверждение)")
        # 8. после успешного verify — synced; облачные операции не меняли
        #     локальную ревизию и не сохраняли
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "C(8): verify подтвердил копию — synced")
        check(String(gs.cloud.last_read_info.get("decision", "")) == "same", "C(8): решение same")
        check(gs.cloud.has_fresh_read_info(),
                "C(8): свежесть от отправленного снимка (до следующего изменения)")
        check(int(gs.revision) == rev_before_upload
                        and int(gs.stats.total_saves) == saves_before_upload,
                "C(8): облачные операции не увеличили ревизию и не сохраняли")
        # 9. новое локальное изменение сразу делает чтение устаревшим
        gs.player.add_coins(1)
        check(not gs.cloud.has_fresh_read_info(),
                "C(9): локальное изменение после synced снова делает чтение устаревшим")
        check(String(gs.cloud_upload(true).get("reason", "")) == "stale_read",
                "C(9): upload(true) по новому stale тоже отказывает")
        _drop_state(gs)


# ---------------------------------------------------------------- D

## Подмена метаданных при verify: провайдер возвращает игровое содержимое
## отправленного снимка, но меняет одно поле meta. synced запрещён.
func _test_d_verify_meta_tampering() -> void:
        _current = "stage10_1_d_verify_meta"
        var cases := [
                ["profile_id", FOREIGN_PROFILE_ID],
                ["revision", 9999],
                ["last_write_id", "tampered_write"],
                ["schema_version", 9],
                ["updated_at", "2099-12-31T23:59:59"],
        ]
        for case in cases:
                var field: String = case[0]
                var pair := _stage10_1_state("d_" + field)
                var gs: Node = pair[0]
                var prov := TamperMetaProvider.new()
                gs.set_cloud_provider(prov)
                prov.tamper_field = field
                prov.tamper_value = case[1]
                gs.save_now()
                check(bool(gs.cloud_check().get("ok", false)),
                        "D[%s]: подготовка — облако проверено (пусто)" % field)
                var pid0: String = String(gs.profile_id)
                var rev0: int = int(gs.revision)
                var saves0: int = int(gs.stats.total_saves)
                var r: Dictionary = gs.cloud_upload(false)
                check(String(gs.cloud.status) == CloudSaveService.STATUS_ERROR,
                        "D[%s]: подмена meta — статус error (не synced)" % field)
                check(String(gs.cloud.last_error) == "verify_failed",
                        "D[%s]: причина — verify_failed" % field)
                check(String(gs.cloud.last_read_info.get("decision", ""))
                                != CloudSaveCompare.SAME,
                        "D[%s]: decision не same" % field)
                check(gs.cloud.last_read_info.is_empty(),
                        "D[%s]: устаревшие данные чтения очищены (не выдаются)" % field)
                check(not gs.cloud.has_fresh_read_info(),
                        "D[%s]: данных для действий нет" % field)
                check(String(gs.profile_id) == pid0 and int(gs.revision) == rev0,
                        "D[%s]: локальный профиль и ревизия не изменились" % field)
                check(int(gs.stats.total_saves) == saves0,
                        "D[%s]: облачные операции не создали локальных сохранений" % field)
                check(prov.write_calls == 1 and prov.read_calls == 2,
                        "D[%s]: одна запись и контрольное чтение" % field)
                _drop_state(gs)
        # --- корректная копия проходит verify; round-trip не создаёт
        #     ложной ошибки; после synced проверка облака — same
        var pair_ok := _stage10_1_state("d_ok")
        var gs_ok: Node = pair_ok[0]
        var mock := _stage10_mock(gs_ok)
        gs_ok.save_now()
        check(bool(gs_ok.cloud_check().get("ok", false)),
                "D: подготовка — облако проверено (корректная копия)")
        check(bool(gs_ok.cloud_upload(false).get("ok", false)),
                "D: upload (корректная копия) запущен")
        check(String(gs_ok.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: действительно идентичная копия проходит verify (synced)")
        check(String(gs_ok.cloud.last_read_info.get("decision", "")) == "same",
                "D: решение same для идентичной копии")
        # int/float и форматирование JSON после round-trip: та же копия,
        # пере-сериализованная из распарсенного текста (все числа стали
        # float), не создаёт ложного расхождения ни в verify-пути (числовое
        # сравнение), ни в чтении
        var resent := JSON.stringify(JSON.parse_string(mock.cloud_data))
        mock.cloud_data = resent
        check(bool(gs_ok.cloud_check().get("ok", false)),
                "D: перечитывание round-trip копии запущено")
        check(String(gs_ok.cloud.last_read_info.get("decision", "")) == "same",
                "D: int/float round-trip не создаёт ложной ошибки (same)")
        check(String(gs_ok.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "D: последующая проверка облака показывает same")
        check(gs_ok.cloud.has_fresh_read_info(),
                "D: после synced чтение свежее (якорь — отправленный снимок)")
        # локальное изменение после synced снова делает read info устаревшим
        gs_ok.player.add_coins(3)
        check(not gs_ok.cloud.has_fresh_read_info(),
                "D: локальное изменение после synced делает чтение устаревшим")
        check(String(gs_ok.cloud.request_download_info().get("reason", "")) == "stale_read",
                "D: stale_read после локального изменения (даже при решении same)")
        _drop_state(gs_ok)


# ---------------------------------------------------------------- E

## Регрессии: защита callbacks и отмены сохранились; backup/temp не
## отправляются; повреждённое облако не применяется; миграции v1–v7;
## reset не трогает облако; production-провайдер; rewarded 50;
## interstitial timestamp; полный сюжетный путь с mock-облаком.
func _test_e_regressions() -> void:
        _current = "stage10_1_e_regress"
        # --- E1. delayed/double/stale/late callbacks игнорируются
        var pair := _stage10_1_state("e_cbs")
        var gs: Node = pair[0]
        var mock := _stage10_mock(gs)
        gs.save_now()
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_check().get("ok", false)), "E: отложенное чтение запущено")
        mock.deliver_pending()
        var decision0: String = String(gs.cloud.last_read_info.get("decision", ""))
        var sig_n := 0
        gs.cloud.status_changed.connect(
                        func(_s: String, _i: Dictionary) -> void: sig_n += 1)
        # stale/double callback с чужим request_id после завершения
        mock.emit_read("cloud_stale_cb", {"ok": true, "reason": "success",
                        "data": _stage10_cloud_copy(gs, 42, "stale_cb_w")})
        check(String(gs.cloud.last_read_info.get("decision", "")) == decision0,
                "E: stale callback чтения игнорируется")
        check(sig_n == 0, "E: stale callback не создаёт сигналов")
        # upload с отложенными фазами: чужой write callback в фазе verify
        mock.write_mode = MockCloudSaveProvider.MODE_DELAYED
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_upload(false).get("ok", false)), "E: отложенный upload запущен")
        mock.deliver_pending()  # write callback -> фаза verify
        mock.emit_write("cloud_double_cb", {"ok": true, "reason": "success"})
        check(String(gs.cloud.status) == CloudSaveService.STATUS_BUSY_WRITE,
                "E: двойной write callback игнорируется (остаётся verify)")
        mock.deliver_pending()  # verify-чтение
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "E: отложенный verify завершает upload (synced)")
        var sig_before := sig_n
        mock.emit_read("cloud_late_cb", {"ok": true, "reason": "success", "data": "{}"})
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED and sig_n == sig_before,
                "E: поздний callback завершённой операции игнорируется")
        _drop_state(gs)
        # --- E2. смена провайдера отменяет операцию
        pair = _stage10_1_state("e_switch")
        gs = pair[0]
        mock = _stage10_mock(gs)
        mock.write_mode = MockCloudSaveProvider.MODE_DELAYED
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "E: подготовка (смена провайдера)")
        check(bool(gs.cloud_upload(false).get("ok", false)), "E: upload (смена) запущен")
        gs.set_cloud_provider(MockCloudSaveProvider.new())
        mock.deliver_pending()
        check(String(gs.cloud.status) != CloudSaveService.STATUS_SYNCED,
                "E: смена провайдера отменила upload (поздний callback ничего не применяет)")
        check(not gs.cloud.has_fresh_read_info(),
                "E: данные чтения очищены при смене провайдера")
        _drop_state(gs)
        # --- E3. смена профиля отменяет операцию
        pair = _stage10_1_state("e_profile")
        gs = pair[0]
        mock = _stage10_mock(gs)
        mock.read_mode = MockCloudSaveProvider.MODE_DELAYED
        check(bool(gs.cloud_check().get("ok", false)), "E: отложенное чтение (профиль)")
        gs.new_game()
        mock.deliver_pending()
        check(gs.cloud.last_read_info.is_empty(),
                "E: callback чтения старого профиля не создал данных")
        _drop_state(gs)
        # --- E4. backup и temp не отправляются в облако
        pair = _stage10_1_state("e_files")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 2)
        gs.save_now()
        gs.save_now()
        var p := _platform_for(String(gs.test_save_dir))
        check(p.save_file_exists(SaveService.FILE_MAIN), "E: main существует (подготовка)")
        check(p.save_file_exists(SaveService.FILE_BACKUP), "E: backup существует (подготовка)")
        check(bool(gs.cloud_check().get("ok", false)), "E: проверка облака (файлы)")
        check(bool(gs.cloud_upload(false).get("ok", false)), "E: upload (файлы) запущен")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "E: upload с локальными backup/temp выполнен")
        var sent: Variant = JSON.parse_string(mock.cloud_data)
        check(sent is Dictionary and not (sent as Dictionary).has("backup")
                        and not (sent as Dictionary).has("temp"),
                "E: backup и temp не отправляются в облако")
        check(sent is Dictionary and (sent as Dictionary).has("meta")
                        and (sent as Dictionary).has("player"),
                "E: отправленный снимок — игровое сохранение")
        _drop_state(gs)
        # --- E5. повреждённое облако не применяется
        pair = _stage10_1_state("e_broken")
        gs = pair[0]
        mock = _stage10_mock(gs)
        gs.save_now()
        var coins0: int = int(gs.player.coins)
        mock.read_result = "malformed_json"
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение битого облака запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_INVALID_CLOUD,
                "E: битый JSON — invalid_cloud")
        var dl: Dictionary = gs.cloud_download()
        check(not bool(dl.get("ok", true)), "E: повреждённое облако не применяется")
        check(String(dl.get("reason", "")) == "no_cloud_data",
                "E: невалидное чтение не создаёт данных для загрузки")
        check(int(gs.player.coins) == coins0, "E: монеты не изменены битой копией")
        _drop_state(gs)
        # --- E6. миграции v1–v7 работают
        pair = _stage10_1_state("e_migrate")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 3)
        gs.save_now()
        var v7: Dictionary = _make_downgraded_v7(String(gs.test_save_dir), null)
        v7["meta"]["revision"] = int(gs.revision) + 4
        v7["meta"]["last_write_id"] = "v7_w"
        mock.cloud_data = JSON.stringify(v7)
        check(bool(gs.cloud_check().get("ok", false)), "E: чтение v7 запущено")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_CLOUD_NEWER,
                "E: v7-копия мигрировала и сравнилась (cloud_newer)")
        check(int((gs.cloud.last_read_info.get("cloud", {}) as Dictionary)
                        .get("schema_version", 0)) == 8,
                "E: после миграции — схема 8")
        check(gs.cloud.has_fresh_read_info(), "E: чтение мигрированной копии свежее")
        check(bool(gs.cloud_download().get("ok", false)), "E: v7-копия применена")
        check(int(gs.orders.completed_count()) == 3,
                "E: заказы v7-копии восстановлены после миграции")
        _drop_state(gs)
        # --- E7. reset не удаляет и не перезаписывает облако
        pair = _stage10_1_state("e_reset")
        gs = pair[0]
        mock = _stage10_mock(gs)
        _gs_complete_orders(gs, 2)
        gs.save_now()
        check(bool(gs.cloud_check().get("ok", false)), "E: проверка облака (reset)")
        check(bool(gs.cloud_upload(false).get("ok", false)), "E: облако записано (reset)")
        var cloud_before := mock.cloud_data
        gs.reset_progress()
        check(mock.cloud_data == cloud_before,
                "E: reset не удалил и не перезаписал облачную копию")
        check(mock.write_calls == 1 and mock.delete_calls == 0,
                "E: reset не запускал облачных операций")
        _drop_state(gs)
        # --- E8. NullCloudSaveProvider остаётся production по умолчанию
        pair = _stage10_1_state("e_prod")
        gs = pair[0]
        check(gs.cloud != null and gs.cloud.provider is NullCloudSaveProvider,
                "E: production по умолчанию — NullCloudSaveProvider")
        check(String(gs.get_cloud_status().get("status", ""))
                        == CloudSaveService.STATUS_UNAVAILABLE,
                "E: облако честно недоступно в production")
        _drop_state(gs)
        # --- E9. rewarded ровно 50; interstitial timestamp — время ad_shown
        pair = _stage10_1_state("e_ads")
        gs = pair[0]
        var plat: ControlledTimePlatform = pair[1]
        var ads_mock := _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
        gs.set_ads_provider(ads_mock)
        var coins_ads0: int = int(gs.player.coins)
        var rr: Dictionary = gs.show_rewarded()
        ads_mock.mock_complete_rewarded(String(rr.get("request_id", "")))
        check(int(gs.player.coins) == coins_ads0 + 50, "E: rewarded — ровно 50 монет")
        ads_mock.scenario = MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.interstitials_shown) == 1, "E: interstitial показан (5-й заказ)")
        check(gs.ads.last_interstitial_unix == plat.server_time,
                "E: interstitial timestamp — время фактического ad_shown")
        _drop_state(gs)
        # --- E10. полный сюжетный путь с подключённым mock-облаком
        #     (облачные операции в сюжете не участвуют, баланс не изменился)
        pair = _stage10_1_state("e_story")
        gs = pair[0]
        var mock_story := _stage10_mock(gs)
        check(gs.cloud.provider is MockCloudSaveProvider,
                "E: mock-облако подключено (подготовка сюжетного пути)")
        gs.skip_tutorial()
        var acc := {"earned": 0, "spent": 0}
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var order: OrderDefinition = gs.registry.get_order(oid)
                if order == null:
                        check(false, "E: заказ %s не найден" % oid)
                        return
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _story_repair(gs, "repair_walls", acc)
                        _story_repair(gs, "repair_window", acc)
                if not _place_requirements(gs, order):
                        check(false, "E: нет клеток для %s" % oid)
                        return
                var res: Dictionary = gs.fulfill_order(oid)
                if not bool(res.ok):
                        check(false, "E: %s не выполнен (%s)" % [oid, String(res.get("reason", ""))])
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
        check(int(gs.orders.completed_count()) == 30, "E: 30 заказов выполнены")
        check(int(gs.room.completed_count()) == 10, "E: 10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "E: ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "E: ровно 1529 опыта (%d)" % int(gs.player.xp))
        check(int(acc["earned"]) == 10 and int(acc["spent"]) == 10,
                "E: 10 звёзд заработано и 10 потрачено")
        check(mock_story.write_calls == 0 and mock_story.read_calls == 0,
                "E: сюжетный путь не выполнял облачных операций")
        _drop_state(gs)
        # --- E11. схема не изменилась; версия приложения — этап 12 (0.12.0)
        check(GameState.APP_VERSION == "0.12.0" and GameState.SCHEMA_VERSION == 8
                        and SaveService.SCHEMA_VERSION_MAX == 8,
                "E: версия 0.12.0 (этап 12), игровая схема — 8")


## UI этапа 10.1: stale-состояние в панели и компактный экран конфликта.
func _test_e_cloud_ui_stale_conflict() -> void:
        _current = "stage10_1_e_ui"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "UI 10.1: автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var vis := _visible_rect(ui)
        var panel: Control = ui.get("cloud_panel")
        check(panel != null, "UI 10.1: панель облака построена")
        if panel == null:
                ui.get_parent().remove_child(ui)
                ui.free()
                return
        var mock := MockCloudSaveProvider.new()
        gs.set_cloud_provider(mock)
        _gs_complete_orders(gs, 2)
        gs.save_now()
        # --- stale: cloud_newer прочитано, затем несохранённое изменение
        var cloud_copy: Dictionary = gs.build_cloud_snapshot()
        cloud_copy["meta"]["revision"] = int(gs.revision) + 5
        cloud_copy["meta"]["last_write_id"] = "ui10_1_newer"
        mock.cloud_data = JSON.stringify(cloud_copy)
        ui.call("show_cloud", true)
        await _frames(4)
        check(String(gs.get_cloud_status().get("decision", "")) == "cloud_newer",
                "UI 10.1: подготовка — cloud_newer")
        var dl_btn: Button = panel.find_child("CloudDownloadButton", true, false)
        check(dl_btn != null and not dl_btn.disabled,
                "UI 10.1: подготовка — «Загрузить из облака» активна")
        gs.player.add_coins(99)  # несохранённое изменение после чтения
        panel.call("refresh")
        await _frames(1)
        var st: Dictionary = gs.get_cloud_status()
        check(bool(st.get("read_info_stale", false)) and String(st.get("decision", "")) == "",
                "UI 10.1: старое решение скрыто (read_info_stale, decision пуст)")
        var msg: Label = panel.find_child("CloudMessage", true, false)
        check(msg != null and String(msg.text) == Loc.t("cloud.stale_hint"),
                "UI 10.1: сообщение «Состояние изменилось, проверьте облако ещё раз»")
        var cloud_lbl: Label = panel.find_child("CloudCloudInfo", true, false)
        check(cloud_lbl != null and String(cloud_lbl.text) == Loc.t("cloud.cloud_unknown"),
                "UI 10.1: облачная ревизия не показывается по устаревшим данным")
        dl_btn = panel.find_child("CloudDownloadButton", true, false)
        check(dl_btn != null and dl_btn.disabled,
                "UI 10.1: «Загрузить из облака» отключена до нового чтения")
        # upload сначала выполняет новое чтение
        var reads0: int = mock.read_calls
        panel.find_child("CloudUploadButton", true, false).pressed.emit()
        await _frames(4)
        check(mock.read_calls > reads0,
                "UI 10.1: «Сохранить в облако» сначала запустило новое чтение")
        # свежее чтение пересчитало решение (по-прежнему cloud_newer) —
        # панель открыла подтверждение перезаписи; закрываем без записи
        var uconf: ConfirmationDialog = panel.find_child("CloudUploadConfirm", true, false) as ConfirmationDialog
        check(uconf != null and uconf.visible,
                "UI 10.1: после нового чтения решение пересчитано (подтверждение cloud_newer)")
        if uconf != null:
                uconf.canceled.emit()
                uconf.queue_free()
                await _frames(2)
        # --- компактный экран конфликта
        var foreign: Dictionary = gs.build_cloud_snapshot()
        foreign["meta"]["profile_id"] = FOREIGN_PROFILE_ID
        foreign["meta"]["revision"] = int(gs.revision) + 3
        mock.cloud_data = JSON.stringify(foreign)
        panel.find_child("CloudCheckButton", true, false).pressed.emit()
        await _frames(4)
        check(String(gs.get_cloud_status().get("decision", "")) == "conflict",
                "UI 10.1: конфликт обнаружен повторной проверкой")
        dl_btn = panel.find_child("CloudDownloadButton", true, false)
        check(dl_btn != null and not dl_btn.disabled,
                "UI 10.1: конфликт — «Загрузить из облака» активна (выбор)")
        if dl_btn != null:
                dl_btn.pressed.emit()
                await _frames(3)
                var cdlg: Control = panel.find_child("CloudConflictDialog", true, false) as Control
                check(cdlg != null and cdlg.visible, "UI 10.1: экран конфликта открыт")
                if cdlg != null:
                        var card: Control = cdlg.find_child("ConflictCard", true, false)
                        check(card != null, "UI 10.1: карточка конфликта построена")
                        if card != null:
                                check(_rect_inside(card.get_global_rect(), vis),
                                        "UI 10.1: карточка конфликта целиком в окне при 405x720")
                                check(card.size.y < vis.size.y * 0.7,
                                        "UI 10.1: карточка компактна (без большого пустого пространства)")
                        var title_l: Label = cdlg.find_child("ConflictTitle", true, false)
                        check(title_l != null and String(title_l.text) == Loc.t("cloud.conflict.title"),
                                "UI 10.1: заголовок конфликта присутствует")
                        check(title_l == null or title_l.get_global_rect().position.y >= vis.position.y,
                                "UI 10.1: заголовок полностью виден (не уходит за верхнюю границу)")
                        var ctext: Label = cdlg.find_child("CloudConflictText", true, false)
                        check(ctext != null and String(ctext.text).contains(str(int(gs.revision))),
                                "UI 10.1: текст с локальной ревизией читается")
                        var load_b: Button = cdlg.find_child("ConflictLoadCloudButton", true, false)
                        var keep_b: Button = cdlg.find_child("ConflictKeepLocalButton", true, false)
                        check(load_b != null and load_b.size.y >= 48.0,
                                "UI 10.1: кнопка «Загрузить облачный» тач-доступна (>= 48)")
                        check(keep_b != null and keep_b.size.y >= 48.0,
                                "UI 10.1: кнопка «Оставить локальный» тач-доступна (>= 48)")
                        # выбор «Оставить локальный» закрывает диалог
                        keep_b.pressed.emit()
                        await _frames(2)
                        check(panel.find_child("CloudConflictDialog", true, false) == null,
                                "UI 10.1: после выбора диалог освобождён")
        # закрытие панели: ввод восстановлен, блокирующего слоя нет
        ui.call("show_cloud", false)
        await _frames(2)
        check(bool(gs.get("ads_ui_safe")),
                "UI 10.1: после закрытия панели ввод восстановлен")
        var stop_left := false
        for child in panel.get_children():
                if child is Control and (child as Control).mouse_filter == Control.MOUSE_FILTER_STOP \
                                and (child as Control).is_visible_in_tree():
                        stop_left = true
        check(not stop_left, "UI 10.1: невидимого STOP-слоя не осталось")
        # возврат production-провайдера и чистый профиль
        gs.set_cloud_provider(NullCloudSaveProvider.new())
        _fresh_profile(gs)
        ui.get_parent().remove_child(ui)
        ui.free()
