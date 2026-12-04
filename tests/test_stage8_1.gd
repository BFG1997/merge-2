extends "res://tests/test_stage8.gd"
## Автотесты этапа 8.1: нормализация противоречивых last_claim_unix и
## last_claim_day в DailyRewardService.apply_dict().
##
## Наследует все сценарии этапов 1–8: прежние проверки выполняются той же
## цепочкой наследования и должны проходить без правок (пункт 18).
##
## Дефект этапа 8: apply_dict() доверял корректному по типу last_claim_day
## даже при противоречии с last_claim_unix. «timestamp сегодня + день
## вчера» давал available и успешный claim — вторая награда в тот же
## календарный день UTC; «timestamp послезавтра + день вчера» позволял
## обойти clock_rollback через устаревший day index.
##
## Правило нормализации (в модели, не в UI): при last_claim_unix > 0 день
## пересчитывается из timestamp (derived_day = floor(unix / 86400)) и
## сверяется с сохранённым last_claim_day; при противоречии используется
## консервативный максимум max(saved_day, derived_day) — более раннее из
## двух свидетельств не отменяет более позднего свидетельства уже
## полученной награды. Нормализация ничего не начисляет, не меняет монеты
## и не увеличивает streak/total_claims; повторный apply_dict(to_dict())
## идемпотентен. Работает для preview(), claim(), save/load, backup/temp
## и всех путей загрузки GameState.
##
## Группы:
## N. Сервис: противоречивые комбинации (1–7); согласованное состояние не
##    меняется (8); нормализация переживает to_dict() -> apply_dict()
##    (9–10).
## G. GameState: загрузка противоречивого main не даёт вторую награду
##    (11); неуспешный claim ничего не меняет (12); штатное сохранение
##    записывает нормализованный день (13); backup и temp — аналогично
##    (14).
## U. UI: экран показывает already_claimed/clock_rollback, а не доступную
##    кнопку получения (15).
## M. Миграция v6 -> v7 работает как прежде (16); восьмидневный цикл
##    50/75/100/150/200/250/400/50 (17); замороженные константы цикла
##    (18) — полный прогон цепочки этапов 1–8 без ошибок.

## Смещение каталогов сохранений этапа 8.1 (не пересекается с этапом 8).
const STAGE81_DIR_BASE := 200000


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–8, затем этап 8.1; await
        # обязателен: без него корутины UI-сценариев перемешиваются
        await super()
        await _run_stage8_1()


func _run_stage8_1() -> void:
        _header("этап 8.1: N. Нормализация unix/day (сервис)")
        _test_n_contradictions()
        _header("этап 8.1: G. Загрузка противоречий через GameState")
        _test_g_main_load()
        _test_g_backup_temp()
        _header("этап 8.1: U. UI отражает нормализованное состояние")
        await _test_u_ui_states()
        _header("этап 8.1: M. Миграция и восьмидневный цикл")
        _test_m_migration()
        _test_m_cycle()


# ---------------------------------------------------------------- утилиты этапа 8.1

## Изолированный GameState этапа 8.1.
func _stage81_state(label: String, clean := true) -> Node:
        _dir_counter += 1
        var dir := "user://stage81_%s_%d" % [label, _dir_counter + STAGE81_DIR_BASE]
        return _make_state(dir, clean)


## Противоречивый блок «timestamp сегодняшнего дня + сохранённый день
## вчера» для суток day (счётчики согласованы с фактическим получением).
func _contra_block(day: int) -> Dictionary:
        return {
                "last_claim_unix": float(day * 86400) + 3600.0,
                "last_claim_day": day - 1,
                "streak": 1,
                "total_claims": 1,
        }


# ---------------------------------------------------------------- N. сервис

## 1–10: четыре противоречивые комбинации; согласованное состояние;
## идемпотентность. Фиксированные timestamp (сутки DAY0) — проверки
## стабильны в полночь.
func _test_n_contradictions() -> void:
        _current = "stage81_n_contradictions"
        var now: float = T0 + 12.0 * HOUR
        # --- 1: timestamp сегодня + saved_day вчера -> already_claimed
        var t := DailyRewardService.new()
        t.apply_dict(_contra_block(DAY0))
        check(t.last_claim_day == DAY0, "(1): день нормализован в сегодняшний (max)")
        var p: Dictionary = t.preview(now)
        check(String(p.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(1): preview — already_claimed")
        check(bool(p.get("available", true)) == false, "(1): награда недоступна")
        check(int(p.get("next_streak", -1)) == 1, "(1): серия не растёт от preview")
        # --- 2: claim в таком состоянии неуспешен
        var r: Dictionary = t.claim(now)
        check(bool(r.get("ok", true)) == false, "(2): claim неуспешен")
        check(String(r.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(2): reason already_claimed")
        # --- 3: награда не начисляется повторно (сервис: 0 монет)
        check(int(r.get("reward_coins", -1)) == 0, "(3): повторная награда не начисляется (0 монет)")
        # --- 4: total_claims и streak не растут
        check(int(t.total_claims) == 1 and int(t.streak) == 1,
                "(4): счётчики не выросли от claim/нормализации")
        check(t.last_claim_day == DAY0
                        and absf(t.last_claim_unix - float(DAY0 * 86400 + 3600)) < 0.001,
                "(4): состояние не изменилось неуспешным claim")
        # --- 5: timestamp послезавтра + saved_day вчера -> clock_rollback
        var t2 := DailyRewardService.new()
        t2.apply_dict({
                "last_claim_unix": float((DAY0 + 2) * 86400) + 100.0,
                "last_claim_day": DAY0 - 1,
                "streak": 1,
                "total_claims": 1,
        })
        check(t2.last_claim_day == DAY0 + 2, "(5): день нормализован в послезавтра (max)")
        var p2: Dictionary = t2.preview(now)
        check(String(p2.get("reason", "")) == DailyRewardService.REASON_CLOCK_ROLLBACK,
                "(5): preview — clock_rollback (обход отката закрыт)")
        check(bool(p2.get("available", true)) == false, "(5): награда недоступна")
        var r2: Dictionary = t2.claim(now)
        check(bool(r2.get("ok", true)) == false, "(5): claim неуспешен")
        check(int(r2.get("reward_coins", -1)) == 0, "(5): награда не начислена")
        check(int(t2.streak) == 1 and int(t2.total_claims) == 1, "(5): счётчики целы")
        # --- 6: timestamp вчера + saved_day завтра -> clock_rollback
        # (сохранён более поздний saved_day)
        var t3 := DailyRewardService.new()
        t3.apply_dict({
                "last_claim_unix": float((DAY0 - 1) * 86400) + 100.0,
                "last_claim_day": DAY0 + 1,
                "streak": 1,
                "total_claims": 1,
        })
        check(t3.last_claim_day == DAY0 + 1, "(6): сохранён более поздний saved_day (завтра)")
        check(String(t3.preview(now).get("reason", "")) == DailyRewardService.REASON_CLOCK_ROLLBACK,
                "(6): preview — clock_rollback")
        check(bool(t3.claim(now).get("ok", true)) == false, "(6): claim неуспешен")
        # --- 7: timestamp вчера + saved_day сегодня -> already_claimed
        var t4 := DailyRewardService.new()
        t4.apply_dict({
                "last_claim_unix": float((DAY0 - 1) * 86400) + 100.0,
                "last_claim_day": DAY0,
                "streak": 1,
                "total_claims": 1,
        })
        check(t4.last_claim_day == DAY0, "(7): сохранён более поздний saved_day (сегодня)")
        check(String(t4.preview(now).get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(7): preview — already_claimed")
        check(bool(t4.claim(now).get("ok", true)) == false, "(7): claim неуспешен")
        # --- 8: согласованное состояние не изменяется apply_dict()
        var good := {
                "last_claim_unix": float((DAY0 - 1) * 86400) + 3600.0,
                "last_claim_day": DAY0 - 1,
                "streak": 3,
                "total_claims": 7,
        }
        var t5 := DailyRewardService.new()
        t5.apply_dict(good)
        check(t5.last_claim_day == DAY0 - 1
                        and absf(t5.last_claim_unix - float((DAY0 - 1) * 86400 + 3600.0)) < 0.001,
                "(8): согласованный день/timestamp не изменены")
        check(int(t5.streak) == 3 and int(t5.total_claims) == 7,
                "(8): согласованные счётчики не изменены")
        check(t5.to_dict() == good, "(8): сериализация согласованного состояния не меняется")
        # timestamp == 0 + корректный day >= 0: прежнее безопасное поведение
        var t6 := DailyRewardService.new()
        t6.apply_dict({"last_claim_unix": 0.0, "last_claim_day": DAY0 - 1,
                "streak": 2, "total_claims": 2})
        check(t6.last_claim_day == DAY0 - 1 and t6.last_claim_unix == 0.0,
                "(8): unix=0 + day>=0 — прежнее поведение (день сохранён)")
        check(String(t6.preview(now).get("reason", "")) == DailyRewardService.REASON_AVAILABLE,
                "(8): unix=0 + вчерашний день — награда доступна (как прежде)")
        # --- 9: нормализация переживает to_dict() -> apply_dict()
        var t7 := DailyRewardService.new()
        t7.apply_dict(_contra_block(DAY0))
        var d: Dictionary = t7.to_dict()
        check(int(d.get("last_claim_day", -1)) == DAY0,
                "(9): сериализация содержит нормализованный день")
        check(int(d.get("streak", -1)) == 1 and int(d.get("total_claims", -1)) == 1,
                "(9): счётчики в сериализации не раздуты")
        var t8 := DailyRewardService.new()
        t8.apply_dict(d)
        check(t8.last_claim_day == DAY0, "(9): нормализация пережила to_dict -> apply_dict")
        check(String(t8.preview(now).get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(9): состояние после round-trip — already_claimed")
        check(t8.to_dict() == d, "(9): round-trip стабилен")
        # --- 10: повторная нормализация не добавляет лишних изменений
        var t9 := DailyRewardService.new()
        t9.apply_dict(d)
        check(t9.to_dict() == d, "(10): повторная нормализация идемпотентна")
        check(int(t9.streak) == 1 and int(t9.total_claims) == 1,
                "(10): повторная сверка не увеличивает счётчики")
        check(String(t9.claim(now).get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(10): повторная нормализация не открывает награду")


# ---------------------------------------------------------------- G. GameState

## 11–13: загрузка противоречивого main через GameState не даёт вторую
## награду; неуспешный claim ничего не меняет; штатное сохранение
## записывает нормализованный день.
func _test_g_main_load() -> void:
        _current = "stage81_g_main_load"
        var gs := _stage81_state("main")
        gs.save_now()
        var dir: String = gs.test_save_dir
        var p := _platform_for(dir)
        var day := DailyRewardService.day_index(gs._now())
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        f["daily_rewards"] = _contra_block(day)
        check(_write_json(p, SaveService.FILE_MAIN, f), "(11): противоречивый блок записан в main")
        var coins_in_file: int = int(f.get("player", {}).get("coins", -1))
        _drop_state(gs)
        var gs2 := _make_state(dir)
        # защита от полуночи UTC между записью и загрузкой: при смене суток
        # блок переписывается относительно новых суток и профиль
        # перезагружается (суть проверки не меняется)
        if DailyRewardService.day_index(gs2._now()) != day:
                day = DailyRewardService.day_index(gs2._now())
                var f2: Dictionary = _read_json(p, SaveService.FILE_MAIN)
                f2["daily_rewards"] = _contra_block(day)
                check(_write_json(p, SaveService.FILE_MAIN, f2), "(11): блок переписан после полуночи UTC")
                _drop_state(gs2)
                gs2 = _make_state(dir)
        check(gs2.is_new_game == false, "(11): профиль с противоречивым main загрузился")
        check(gs2.rewards.last_claim_day == day, "(11): день нормализован при загрузке main")
        check(int(gs2.rewards.total_claims) == 1 and int(gs2.rewards.streak) == 1,
                "(11): счётчики не раздуты нормализацией")
        # --- 11: вторая награда недоступна, claim неуспешен
        check(not gs2.is_daily_reward_available(), "(11): награда недоступна после загрузки")
        var coins0: int = gs2.player.coins
        var rev0: int = gs2.revision
        var saves0: int = gs2.stats.total_saves
        var sig := _signal_counter(gs2, "daily_reward_changed")
        var r: Dictionary = gs2.claim_daily_reward()
        check(bool(r.get("ok", true)) == false, "(11): claim после загрузки неуспешен")
        check(String(r.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(11): reason already_claimed")
        # --- 3 (GameState): награда не начисляется повторно — монеты целы
        check(int(gs2.player.coins) == coins0, "(3/12): монеты не начислены повторно")
        if coins_in_file >= 0:
                check(int(gs2.player.coins) == coins_in_file,
                        "(11): монеты в профиле равны сохранённым (нормализация ничего не начисляет)")
        # --- 12: ревизия/total_saves/сигнал не меняются
        check(int(gs2.revision) == rev0, "(12): ревизия не растёт")
        check(int(gs2.stats.total_saves) == saves0, "(12): total_saves не растёт")
        check(int(sig["n"]) == 0, "(12): daily_reward_changed не отправляется")
        check(int(gs2.rewards.total_claims) == 1 and int(gs2.rewards.streak) == 1,
                "(12): streak/total_claims не растут")
        # --- 13: последующее штатное сохранение записывает нормализованный день
        gs2.save_now()
        var f3: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var dr: Dictionary = f3.get("daily_rewards", {})
        check(int(dr.get("last_claim_day", -2)) == day,
                "(13): штатное сохранение записало нормализованный день")
        check(int(dr.get("last_claim_day", -2)) == DailyRewardService.day_index(gs2._now())
                        or day == DailyRewardService.day_index(gs2._now()) - 1,
                "(13): день согласован с текущими сутками (полночь не ломает запись)")
        check(int(f3.get("meta", {}).get("schema_version", 0)) == 8, "(13): файл в схеме 8")
        # перезагрузка после штатного сохранения: день по-прежнему нормализован
        _drop_state(gs2)
        var gs3 := _make_state(dir)
        check(gs3.rewards.last_claim_day >= day, "(13): нормализованный день пережил save/load")
        check(not gs3.is_daily_reward_available() or DailyRewardService.day_index(gs3._now()) != day,
                "(13): после save/load вторая награда по-прежнему недоступна в тот же день")
        _drop_state(gs3)


## 14: backup и temp с тем же противоречием обрабатываются аналогично.
func _test_g_backup_temp() -> void:
        _current = "stage81_g_backup_temp"
        # --- backup: main повреждён, противоречие в backup
        # (две записи: backup создаётся из main при повторном save_now)
        var gs := _stage81_state("backup")
        gs.save_now()
        gs.save_now()
        var dir: String = gs.test_save_dir
        var p := _platform_for(dir)
        var day := DailyRewardService.day_index(gs._now())
        var fb: Dictionary = _read_json(p, SaveService.FILE_BACKUP)
        check(not fb.is_empty(), "(14): подготовка — backup прочитан")
        fb["daily_rewards"] = _contra_block(day)
        check(_write_json(p, SaveService.FILE_BACKUP, fb), "(14): противоречие записано в backup")
        check(p.write_save_file(SaveService.FILE_MAIN, "not json {"), "(14): main повреждён")
        _drop_state(gs)
        var gs2 := _make_state(dir)
        if DailyRewardService.day_index(gs2._now()) != day:
                # полночь UTC: повторяем сценарий относительно новых суток
                day = DailyRewardService.day_index(gs2._now())
                fb["daily_rewards"] = _contra_block(day)
                _write_json(p, SaveService.FILE_BACKUP, fb)
                _drop_state(gs2)
                gs2 = _make_state(dir)
        check(gs2.is_new_game == false, "(14): профиль восстановился из backup")
        check(gs2.rewards.last_claim_day == day, "(14): backup — день нормализован")
        check(not gs2.is_daily_reward_available(), "(14): backup — вторая награда недоступна")
        check(bool(gs2.claim_daily_reward().get("ok", true)) == false,
                "(14): backup — claim неуспешен (already_claimed)")
        _drop_state(gs2)
        # --- temp: main и backup повреждены, противоречие в temp
        var gs3 := _stage81_state("temp")
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        var p3 := _platform_for(dir3)
        var day3 := DailyRewardService.day_index(gs3._now())
        check(p3.copy_save_file(SaveService.FILE_MAIN, SaveService.FILE_TEMP), "(14): temp создан из main")
        var ft: Dictionary = _read_json(p3, SaveService.FILE_TEMP)
        ft["daily_rewards"] = _contra_block(day3)
        check(_write_json(p3, SaveService.FILE_TEMP, ft), "(14): противоречие записано в temp")
        check(p3.write_save_file(SaveService.FILE_MAIN, "broken {"), "(14): main повреждён")
        check(_write_json(p3, SaveService.FILE_BACKUP, {"bad": 1}), "(14): backup повреждён")
        _drop_state(gs3)
        var gs4 := _make_state(dir3)
        if DailyRewardService.day_index(gs4._now()) != day3:
                day3 = DailyRewardService.day_index(gs4._now())
                ft["daily_rewards"] = _contra_block(day3)
                _write_json(p3, SaveService.FILE_TEMP, ft)
                _drop_state(gs4)
                gs4 = _make_state(dir3)
        check(gs4.is_new_game == false, "(14): профиль восстановился из temp")
        check(gs4.rewards.last_claim_day == day3, "(14): temp — день нормализован")
        check(not gs4.is_daily_reward_available(), "(14): temp — вторая награда недоступна")
        check(bool(gs4.claim_daily_reward().get("ok", true)) == false,
                "(14): temp — claim неуспешен (already_claimed)")
        _drop_state(gs4)


# ---------------------------------------------------------------- U. UI

## 15: при противоречивом состоянии UI показывает already_claimed или
## clock_rollback, а не доступную кнопку получения (нормализация — в
## модели, UI лишь отражает preview GameState).
func _test_u_ui_states() -> void:
        _current = "ui_daily_stage81"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var daily: Control = ui.get("daily_screen")
        check(daily != null, "UI: экран ежедневной награды создан")
        if daily == null:
                ui.get_parent().remove_child(ui)
                ui.free()
                return
        var claim_btn: Button = daily.get("claim_button")
        var status_l: Label = daily.get("status_label")
        var now: float = gs._now()
        var now_day := DailyRewardService.day_index(now)
        # --- противоречие «timestamp сегодня + день вчера» -> already_claimed
        gs.rewards.apply_dict(_contra_block(now_day))
        ui.call("show_daily", true)
        await _frames(3)
        check(claim_btn.disabled, "UI (15): кнопка «Забрать» неактивна (already_claimed)")
        check(String(status_l.text) == Loc.t("daily.claimed_today"),
                "UI (15): статус «Получено сегодня» (already_claimed)")
        var pr: Dictionary = gs.get_daily_reward_preview()
        check(String(pr.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "UI (15): preview GameState — already_claimed")
        check(bool(pr.get("available", true)) == false, "UI (15): награда недоступна")
        # --- противоречие «timestamp из будущего» -> clock_rollback
        gs.rewards.apply_dict({
                "last_claim_unix": float((now_day + 3) * 86400) + 100.0,
                "last_claim_day": now_day + 3,
                "streak": 1,
                "total_claims": 1,
        })
        ui.call("show_daily", false)
        await _frames(2)
        ui.call("show_daily", true)
        await _frames(3)
        check(claim_btn.disabled, "UI (15): кнопка «Забрать» неактивна (clock_rollback)")
        check(String(status_l.text) == Loc.t("daily.clock_rollback"),
                "UI (15): статус clock_rollback (обход отката закрыт)")
        check(String(gs.get_daily_reward_preview().get("reason", "")) == DailyRewardService.REASON_CLOCK_ROLLBACK,
                "UI (15): preview GameState — clock_rollback")
        # --- противоречие «stale день вчера + timestamp сегодня» и через меню
        gs.rewards.apply_dict(_contra_block(DailyRewardService.day_index(gs._now())))
        ui.call("show_daily", false)
        await _frames(2)
        ui.call("_open_settings")
        await _frames(2)
        var dlg: AcceptDialog = null
        for child in ui.get_children():
                if child is AcceptDialog:
                        dlg = child
                        break
        if dlg != null:
                var item: Button = dlg.find_child("DailyMenuItem", true, false)
                check(item != null, "UI: пункт меню «Ежедневная награда» есть")
                if item != null:
                        item.pressed.emit()
                        await _frames(3)
                        check(daily.is_visible_in_tree(), "UI: экран открыт из меню при противоречии")
                        check(claim_btn.disabled, "UI (15): из меню кнопка также неактивна")
        # не оставляем тестовый прогресс
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- M. миграция и цикл

## 16: миграция v6 -> v7 продолжает работать: обычный v6-блок с
## timestamp и v6-файл с v7-форматом блока, содержащим противоречие.
func _test_m_migration() -> void:
        _current = "stage81_m_migration"
        var src := _stage81_state("migsrc")
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        # --- обычный v6-блок {last_claim_unix} -> день из timestamp
        var old_ts := 1700000000.0
        var old_day := int(floor(old_ts / 86400.0))
        var v6 := _make_downgraded_v6(src_dir, {"last_claim_unix": old_ts})
        _dir_counter += 1
        var dir := "user://stage81_mig_%d" % (_dir_counter + STAGE81_DIR_BASE)
        var p := _write_isolated_save(dir, v6)
        var gs := _make_state(dir)
        check(gs.is_new_game == false, "(16): v6-профиль загрузился")
        check(gs.rewards.last_claim_day == old_day, "(16): миграция вычислила день из timestamp")
        check(int(gs.rewards.streak) == 1 and int(gs.rewards.total_claims) == 1,
                "(16): безопасные счётчики после миграции")
        gs.save_now()
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(f.get("meta", {}).get("schema_version", 0)) == 8, "(16): файл в схеме 8")
        var dr: Dictionary = f.get("daily_rewards", {})
        check(int(dr.get("last_claim_day", -2)) == old_day and int(dr.get("streak", -1)) == 1,
                "(16): мигрированный блок записан корректно")
        _drop_state(gs)
        # сервис: в сохранённый старый день повторное получение недоступно
        var t := DailyRewardService.new()
        t.apply_dict({"last_claim_unix": old_ts, "last_claim_day": old_day,
                "streak": 1, "total_claims": 1})
        check(bool(t.claim(old_ts + 100.0).get("ok", true)) == false,
                "(16): повторное получение в мигрированный день неуспешно")
        # --- v6-файл с уже-v7-блоком (повторная миграция), содержащим
        # противоречие: миграция сохраняет блок, нормализация модели
        # устраняет противоречие при загрузке
        var v6b := _make_downgraded_v6(src_dir, null)
        v6b["daily_rewards"] = {
                "last_claim_unix": old_ts,
                "last_claim_day": old_day - 1,
                "streak": 1,
                "total_claims": 1,
        }
        _dir_counter += 1
        var dir2 := "user://stage81_mig2_%d" % (_dir_counter + STAGE81_DIR_BASE)
        var p2 := _write_isolated_save(dir2, v6b)
        var gs2 := _make_state(dir2)
        check(gs2.is_new_game == false, "(16): v6-профиль с v7-блоком загрузился")
        check(gs2.rewards.last_claim_day == old_day,
                "(16): противоречие в v7-блоке нормализовано после миграции")
        check(gs2.rewards.last_claim_unix == old_ts, "(16): timestamp сохранён")
        var t2 := DailyRewardService.new()
        t2.apply_dict(gs2.rewards.to_dict())
        check(bool(t2.claim(old_ts + 100.0).get("ok", true)) == false,
                "(16): повторное получение в мигрированный противоречивый день неуспешно")
        _drop_state(gs2)


## 17–18: обычный восьмидневный цикл выдаёт 50, 75, 100, 150, 200, 250,
## 400, 50; замороженные константы не изменились (полный прогон цепочки
## этапов 1–8 выполняется наследованием и должен проходить без ошибок).
func _test_m_cycle() -> void:
        _current = "stage81_m_cycle"
        var t := DailyRewardService.new()
        var expected := [50, 75, 100, 150, 200, 250, 400, 50]
        var sum := 0
        for i in range(8):
                var at := T0 + DAY * float(i) + HOUR
                var r: Dictionary = t.claim(at)
                check(bool(r.get("ok", false)), "(17): день %d — claim успешен" % (i + 1))
                check(int(r.get("reward_coins", 0)) == expected[i],
                        "(17): день %d — ровно %d монет (получено %d)"
                                % [i + 1, expected[i], int(r.get("reward_coins", 0))])
                sum += int(r.get("reward_coins", 0))
        check(sum == 1225 + 50, "(17): сумма восьми дней 1275 (%d)" % sum)
        check(int(t.total_claims) == 8 and int(t.streak) == 8,
                "(17): total_claims и streak доросли до 8")
        # 18: замороженные константы цикла не изменились
        var rewards_ok := DailyRewardService.REWARDS.size() == 7
        for i in range(mini(DailyRewardService.REWARDS.size(), 7)):
                rewards_ok = rewards_ok and DailyRewardService.REWARDS[i] == expected[i]
        check(rewards_ok, "(18): суммы наград цикла не изменились (50..400)")
        check(DailyRewardService.CYCLE_DAYS == 7, "(18): длина цикла 7 не изменилась")
        check(DailyRewardService.CYCLE_TOTAL == 1225, "(18): сумма цикла 1225 не изменилась")
        check(DailyRewardService.SECONDS_PER_DAY == 86400, "(18): сутки 86400 секунд")
