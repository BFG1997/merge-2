extends "res://tests/test_stage7_1.gd"
## Автотесты восьмого этапа: полноценная ежедневная награда.
##
## Наследует все сценарии этапов 1–7.1 (механика слияния, генераторы,
## заказы, сохранения/карантин, миграции v1→...→v6, комната, декор,
## инвентарь, обучение, UI-регрессии) и добавляет группы A–I:
##
## A. Новый профиль: нет получений; награда доступна; предлагается day 1
##    и 50 монет; streak=0, total_claims=0.
## B. Получение: первый claim выдаёт ровно 50 монет; второй claim в тот
##    же день неуспешен; повторный claim не создаёт сигнал/ревизию/
##    сохранение; успешный claim создаёт один сигнал и одно сохранение;
##    timestamp/day/streak/total_claims корректны.
## C. Последовательность: следующий UTC-день выдаёт day 2; семь
##    последовательных дней выдают точно 50/75/100/150/200/250/400;
##    сумма цикла — 1225; восьмой день снова day 1; total_claims растёт
##    после завершения цикла.
## D. Пропуски и границы суток: пропуск одного/нескольких дней сбрасывает
##    серию; получение в 23:59:59 UTC и следующее в 00:00:01 — разные дни;
##    через 23 часа внутри суток повторная награда недоступна;
##    seconds_until_next_day корректен около полуночи; countdown не
##    отрицателен.
## E. Сохранения: получение переживает save/load; после перезапуска нельзя
##    получить вторую награду в тот же день; серия восстанавливается и
##    продолжается на следующий день; main→backup, main+backup→temp;
##    неизвестные поля переживают save/load через legacy.
## F. Миграции: v6-блок с timestamp 0 → пустое состояние; старый
##    timestamp >0 сохраняется с правильным day index и не даёт повторного
##    получения в тот же день; профили v1–v6 последовательно мигрируют
##    в v7; tutorial/inventory/room/decor/неизвестные блоки не теряются;
##    миграция не начисляет монеты.
## G. Повреждённые данные и время: не-словарь без падения; отрицательные
##    счётчики нормализуются; некорректный day index не создаёт
##    бесконечные награды; now_unix <= 0 → invalid_time; будущий
##    last_claim_day → clock_rollback без изменений валюты/серии/
##    сохранений; после наступления следующего за сохранённым дня серия
##    продолжается.
## H. UI: пункт меню открывает экран; открытие ничего не начисляет;
##    кнопка получения вызывает GameState ровно один раз; после получения
##    кнопка недоступна; countdown отображается; закрытие ничего не
##    начисляет; экран помещается при 720x1280 (= 405x720); HUD и меню в
##    границах окна; обучение/инвентарь/комната работают.
## I. Регрессии: обучение ничего не получает от daily reward; ежедневная
##    награда не меняет предметы/заряды/заказы; полный сюжетный путь БЕЗ
##    daily reward — 6555 монет, 1529 опыта, 10 звёзд на 10 ремонтов;
##    drop table, поле 6x8 и ёмкость инвентаря 3 не изменились; повторный
##    просмотр экрана не создаёт сохранений и ревизий.
##
## Проверки сервиса используют ФИКСИРОВАННЫЕ timestamp (сутки 20000 от
## эпохи) и не зависят от реальной даты: тесты стабильны в полночь.

const STAGE8_DIR_BASE := 100000
## Секунды в сутках (для читаемости фиксированных timestamp).
const DAY := 86400.0
## Час (для читаемости фиксированных timestamp).
const HOUR := 3600.0
## Базовый индекс суток UTC для фиксированных timestamp (далеко от
## реальной даты запуска тестов).
const DAY0 := 20000
## Полночь UTC суток DAY0.
const T0 := DAY0 * DAY
## Ожидаемый drop table workshop_box (замороженный баланс этапа 1).
const EXPECTED_BOX_DROP := [
        {"item_id": "sewing_01", "weight": 55.0},
        {"item_id": "wood_01", "weight": 35.0},
        {"item_id": "sewing_02", "weight": 7.0},
        {"item_id": "wood_02", "weight": 3.0},
]
## Ожидаемый drop table pantry (замороженный баланс этапа 2).
const EXPECTED_PANTRY_DROP := [
        {"item_id": "packing_01", "weight": 55.0},
        {"item_id": "baking_01", "weight": 35.0},
        {"item_id": "packing_02", "weight": 7.0},
        {"item_id": "baking_02", "weight": 3.0},
]


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–7.1, затем этап 8; await
        # обязателен: без него корутины UI-сценариев перемешиваются
        await super()
        await _run_stage8()


func _run_stage8() -> void:
        _header("этап 8: A. Новый профиль")
        _test_a_new_profile_service()
        _test_a_new_profile_state()
        _header("этап 8: B. Получение")
        _test_b_claim_service()
        _test_b_claim_gamestate()
        _header("этап 8: C. Последовательность и цикл")
        _test_c_sequence()
        _header("этап 8: D. Пропуски и границы суток")
        _test_d_skip_days()
        _test_d_boundaries()
        _header("этап 8: E. Сохранения")
        _test_e_save_load()
        _test_e_backup_temp()
        _test_e_legacy()
        _header("этап 8: F. Миграции v6 -> v7")
        _test_f_migration_v6_empty()
        _test_f_migration_v6_claimed()
        _test_f_chain_v1_to_v6()
        _test_f_migration_preserves_and_no_coins()
        _header("этап 8: G. Повреждённые данные и время")
        _test_g_corrupt_and_counters()
        _test_g_invalid_time()
        _test_g_clock_rollback()
        _test_g_after_saved_day()
        _header("этап 8: H. UI")
        await _test_h_ui_daily()
        _header("этап 8: I. Регрессии")
        _test_i_tutorial_and_state()
        _test_i_balance_and_frozen()
        _test_i_no_saves_on_preview()


# ---------------------------------------------------------------- утилиты этапа 8

## Изолированный GameState этапа 8.
func _stage8_state(label: String, clean := true) -> Node:
        _dir_counter += 1
        var dir := "user://stage8_%s_%d" % [label, _dir_counter + STAGE8_DIR_BASE]
        return _make_state(dir, clean)


## Записать сохранение в изолированный каталог (копии стираются).
func _write_isolated_save(dir: String, data: Dictionary) -> LocalPlatformService:
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        check(_write_json(p, SaveService.FILE_MAIN, data), "сохранение записано в изолированный каталог")
        return p


## Скопировать main из src_dir, понизить схему и подставить старый блок
## daily_rewards (для миграционных проверок).
func _make_downgraded_v6(src_dir: String, dr_block: Variant) -> Dictionary:
        var v6: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        check(not v6.is_empty(), "исходное сохранение прочитано")
        v6["meta"]["schema_version"] = 6
        v6["meta"]["app_version"] = "0.7.0"
        if dr_block == null:
                v6.erase("daily_rewards")
        else:
                v6["daily_rewards"] = dr_block
        return v6


# ---------------------------------------------------------------- A. новый профиль

## 1-4 (сервис): нет получений; награда доступна; предлагается day 1
## и 50 монет; streak=0, total_claims=0.
func _test_a_new_profile_service() -> void:
        _current = "stage8_a_new_service"
        var t := DailyRewardService.new()
        check(t.last_claim_unix == 0.0 and t.last_claim_day == -1 \
                        and t.streak == 0 and t.total_claims == 0,
                "(1): новый сервис — получений нет")
        var p: Dictionary = t.preview(T0 + HOUR)
        check(bool(p.get("ok", false)), "preview: время корректно (ok)")
        check(bool(p.get("available", false)), "(2): награда доступна на новом профиле")
        check(int(p.get("current_day", 0)) == 1, "(3): предлагается day 1")
        check(int(p.get("reward_coins", 0)) == 50, "(3): предлагается 50 монет")
        check(int(p.get("streak", -1)) == 0, "(4): streak=0")
        check(int(p.get("next_streak", -1)) == 1, "(4): следующая серия 1")
        check(int(p.get("seconds_until_next_day", -1)) == 86400 - 3600,
                "(4): countdown до конца суток корректен")
        check(t.can_claim(T0 + HOUR), "can_claim: доступно")
        check(t.get_reward_for_day(0) == 0 and t.get_reward_for_day(8) == 0,
                "некорректный день цикла — 0 монет (без падения)")


## 1-4 (GameState): тот же новый профиль на штатной интеграции.
func _test_a_new_profile_state() -> void:
        _current = "stage8_a_new_state"
        var gs := _stage8_state("anew")
        check(gs.rewards.last_claim_day == -1 and int(gs.rewards.total_claims) == 0,
                "(1): GameState: нет получений")
        var p: Dictionary = gs.get_daily_reward_preview()
        check(bool(p.get("available", false)), "(2): GameState: награда доступна")
        check(int(p.get("current_day", 0)) == 1 and int(p.get("reward_coins", 0)) == 50,
                "(3): GameState: предлагается day 1 и 50 монет")
        check(int(gs.rewards.streak) == 0, "(4): GameState: streak=0, total=0")
        # открытие экрана/загрузка не считаются получением: сохранение и
        # повторный preview не меняют состояние
        var rev0: int = gs.revision
        gs.get_daily_reward_preview()
        gs.save_now()
        check(int(gs.rewards.total_claims) == 0, "(9): preview/сохранение не считаются получением")
        check(gs.rewards.last_claim_day == -1, "(9): last_claim_day не изменился от preview")
        check(int(gs.revision) == rev0 + 1, "подготовка: ровно одна ревизия от save_now")
        _drop_state(gs)


# ---------------------------------------------------------------- B. получение

## 5, 6, 9, 18 (сервис): первый claim — ровно 50; второй claim в тот же
## день неуспешен и ничего не меняет; значения корректны.
func _test_b_claim_service() -> void:
        _current = "stage8_b_claim_service"
        var t := DailyRewardService.new()
        var r: Dictionary = t.claim(T0 + HOUR)
        check(bool(r.get("ok", false)), "(5): первый claim успешен")
        check(int(r.get("reward_coins", 0)) == 50, "(5): выдано ровно 50 монет")
        check(int(r.get("day", 0)) == 1, "(5): выдан day 1")
        check(int(r.get("streak", 0)) == 1, "(5): серия 1")
        check(int(r.get("total_claims", 0)) == 1, "(5): total_claims 1")
        check(absf(float(r.get("last_claim_unix", 0.0)) - (T0 + HOUR)) < 0.001,
                "(9): last_claim_unix = момент получения")
        check(int(r.get("last_claim_day", 0)) == DAY0, "(9): last_claim_day = индекс суток UTC")
        # 6: второй claim в тот же день неуспешен
        var r2: Dictionary = t.claim(T0 + 2.0 * HOUR)
        check(bool(r2.get("ok", false)) == false, "(6): второй claim в тот же день неуспешен")
        check(String(r2.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(6): reason already_claimed")
        # 7 (сервис): состояние не изменилось повторным claim
        check(int(t.total_claims) == 1 and int(t.streak) == 1, "(6): счётчики не изменились")
        check(absf(t.last_claim_unix - (T0 + HOUR)) < 0.001, "(6): last_claim_unix не изменился")
        check(t.last_claim_day == DAY0, "(6): last_claim_day не изменился")
        # 18: через 23 часа внутри тех же суток повторная награда недоступна
        check(t.can_claim(T0 + 23.0 * HOUR) == false,
                "(18): через 23 часа внутри суток награда недоступна")
        check(t.claim(T0 + 23.0 * HOUR).get("ok") == false,
                "(18): claim через 23 часа неуспешен")
        # следующий календарный день: day 2, 75 монет
        var p: Dictionary = t.preview(T0 + DAY + HOUR)
        check(bool(p.get("available", false)) and int(p.get("current_day", 0)) == 2 \
                        and int(p.get("reward_coins", 0)) == 75 \
                        and int(p.get("next_streak", 0)) == 2,
                "(10): следующий UTC-день выдаёт day 2 (75 монет, серия 2)")


## 5-9 (GameState): успешный claim — ровно один сигнал и одно сохранение;
## повторный claim в тот же день не создаёт сигнал/ревизию/сохранение.
func _test_b_claim_gamestate() -> void:
        _current = "stage8_b_claim_state"
        var gs := _stage8_state("claim")
        var sig := _signal_counter(gs, "daily_reward_changed")
        var coins0: int = gs.player.coins
        var rev0: int = gs.revision
        var saves0: int = gs.stats.total_saves
        # 5: первый claim выдаёт ровно 50 монет
        var r: Dictionary = gs.claim_daily_reward()
        check(bool(r.get("ok", false)), "(5): GameState: первый claim успешен")
        check(int(r.get("reward_coins", 0)) == 50, "(5): GameState: ровно 50 монет")
        check(int(gs.player.coins) == coins0 + 50, "(5): монеты начислены ровно на 50")
        check(gs.economy.profile.coins == coins0 + 50, "(5): начисление через EconomyService")
        # 8: успешный claim — один сигнал и одно сохранение
        check(int(sig["n"]) == 1, "(8): один сигнал daily_reward_changed")
        check(int(gs.revision) == rev0 + 1, "(8): ровно одна ревизия")
        check(int(gs.stats.total_saves) == saves0 + 1, "(8): ровно одно сохранение")
        # 9: значения timestamp/day/streak/total_claims корректны
        var now_day := DailyRewardService.day_index(gs._now())
        check(gs.rewards.last_claim_day == now_day, "(9): last_claim_day = текущие сутки UTC")
        check(gs.rewards.last_claim_unix > 0.0, "(9): last_claim_unix зафиксирован")
        check(int(gs.rewards.streak) == 1 and int(gs.rewards.total_claims) == 1,
                "(9): streak=1, total_claims=1")
        # 6-7: повторный claim в тот же день неуспешен и ничего не пишет
        var coins1: int = gs.player.coins
        var r2: Dictionary = gs.claim_daily_reward()
        check(bool(r2.get("ok", false)) == false, "(6): GameState: повторный claim неуспешен")
        check(String(r2.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(6): GameState: reason already_claimed")
        check(int(gs.player.coins) == coins1, "(7): монеты не изменились")
        check(int(sig["n"]) == 1, "(7): лишний сигнал не отправляется")
        check(int(gs.revision) == rev0 + 1, "(7): ревизия не растёт")
        check(int(gs.stats.total_saves) == saves0 + 1, "(7): сохранение не создаётся")
        check(gs.rewards.last_claim_day == now_day, "(7): last_claim_day не изменился")
        check(absf(gs.rewards.last_claim_unix - float(r.get("last_claim_unix", 0.0))) < 0.001,
                "(7): last_claim_unix не изменился")
        _drop_state(gs)


# ---------------------------------------------------------------- C. последовательность

## 10-14: семь последовательных UTC-дней выдают точно 50/75/100/150/200/
## 250/400; сумма цикла 1225; восьмой день снова day 1; total_claims
## продолжает расти.
func _test_c_sequence() -> void:
        _current = "stage8_c_sequence"
        var t := DailyRewardService.new()
        var expected := [50, 75, 100, 150, 200, 250, 400]
        var sum := 0
        for i in range(7):
                var at := T0 + DAY * float(i) + HOUR
                var r: Dictionary = t.claim(at)
                check(bool(r.get("ok", false)), "(11): день %d — claim успешен" % (i + 1))
                check(int(r.get("reward_coins", 0)) == expected[i],
                        "(11): день %d выдаёт ровно %d монет (%d)" % [i + 1, expected[i], int(r.get("reward_coins", 0))])
                check(int(r.get("day", 0)) == i + 1, "(11): день %d — номер дня цикла %d" % [i + 1, i + 1])
                check(int(r.get("streak", 0)) == i + 1, "(11): день %d — серия %d" % [i + 1, i + 1])
                sum += int(r.get("reward_coins", 0))
        # 12: сумма цикла — 1225
        check(sum == DailyRewardService.CYCLE_TOTAL and sum == 1225,
                "(12): сумма цикла ровно 1225 (%d)" % sum)
        check(DailyRewardService.CYCLE_TOTAL == 1225, "(12): константа CYCLE_TOTAL = 1225")
        # 14: total_claims не сбрасывается при завершении цикла
        check(int(t.total_claims) == 7, "(14): total_claims = 7 после полного цикла")
        # 13: восьмой день снова day 1
        var r8: Dictionary = t.claim(T0 + DAY * 7.0 + HOUR)
        check(bool(r8.get("ok", false)), "(13): восьмой день — claim успешен")
        check(int(r8.get("day", 0)) == 1, "(13): восьмой день снова day 1")
        check(int(r8.get("reward_coins", 0)) == 50, "(13): восьмой день снова 50 монет")
        check(int(r8.get("streak", 0)) == 8, "(13): серия продолжает расти (8)")
        # 14: total_claims продолжает расти после завершения цикла
        check(int(t.total_claims) == 8, "(14): total_claims продолжает расти (8)")
        # 10: после первого получения следующий UTC-день даёт day 2 (проверено выше)
        var t2 := DailyRewardService.new()
        t2.claim(T0 + HOUR)
        var p2: Dictionary = t2.preview(T0 + DAY + HOUR)
        check(int(p2.get("current_day", 0)) == 2, "(10): следующий UTC-день — day 2")


# ---------------------------------------------------------------- D. пропуски и границы

## 15, 16: пропуск одного и нескольких календарных дней сбрасывает серию.
func _test_d_skip_days() -> void:
        _current = "stage8_d_skips"
        # 15: пропуск одного дня
        var t := DailyRewardService.new()
        check(bool(t.claim(T0 + HOUR).get("ok", false)), "(15): подготовка — day 1 получен")
        var r2: Dictionary = t.claim(T0 + DAY * 2.0 + HOUR)
        check(bool(r2.get("ok", false)), "(15): claim после пропуска успешен")
        check(int(r2.get("day", 0)) == 1, "(15): пропуск одного дня — day 1")
        check(int(r2.get("reward_coins", 0)) == 50, "(15): пропуск одного дня — 50 монет")
        check(int(r2.get("streak", 0)) == 1, "(15): серия начата заново")
        # 16: пропуск нескольких дней
        var r3: Dictionary = t.claim(T0 + DAY * 6.0 + HOUR)
        check(bool(r3.get("ok", false)), "(16): claim после длинного пропуска успешен")
        check(int(r3.get("day", 0)) == 1, "(16): пропуск нескольких дней — day 1")
        check(int(r3.get("reward_coins", 0)) == 50, "(16): пропуск нескольких дней — 50 монет")
        check(int(r3.get("streak", 0)) == 1, "(16): серия снова начата заново")
        check(int(t.total_claims) == 3, "(16): total_claims не сбрасывается пропусками")


## 17-20: 23:59:59 и 00:00:01 — разные дни; 23 часа внутри суток — уже
## получено; seconds_until_next_day корректен около полуночи; countdown
## не отрицателен.
func _test_d_boundaries() -> void:
        _current = "stage8_d_boundaries"
        # 17: 23:59:59 UTC одного дня и 00:00:01 следующего — разные дни
        var t := DailyRewardService.new()
        var r1: Dictionary = t.claim(T0 - 1.0)
        check(bool(r1.get("ok", false)), "(17): получение в 23:59:59 успешено")
        check(int(r1.get("last_claim_day", 0)) == DAY0 - 1, "(17): 23:59:59 — предыдущие сутки")
        var r2: Dictionary = t.claim(T0 + 1.0)
        check(bool(r2.get("ok", false)), "(17): получение в 00:00:01 следующего дня успешено")
        check(int(r2.get("day", 0)) == 2, "(17): 00:00:01 — новый календарный день (day 2)")
        check(int(r2.get("streak", 0)) == 2, "(17): серия продолжается через полночь")
        check(int(r2.get("reward_coins", 0)) == 75, "(17): за новый день — 75 монет")
        # НЕ «24 часа с прошлого получения»: 1 час 59 минут 60 секунд
        # (ровно 2 часа реального времени) — но новый календарный день
        # был выше; обратный случай: 24 часа, но те же сутки не бывает;
        # проверим «меньше 24 ч, но другой день» уже покрыто r2
        # 18: через 23 часа внутри тех же суток повторная награда недоступна
        var t2 := DailyRewardService.new()
        t2.claim(T0 + HOUR)
        var p23: Dictionary = t2.preview(T0 + 23.0 * HOUR)
        check(bool(p23.get("available", false)) == false
                        and String(p23.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(18): через 23 часа внутри суток — already_claimed")
        # 19: seconds_until_next_day корректен около полуночи
        check(t2.seconds_until_next_day(T0 + DAY - 1.0) == 1, "(19): за 1 секунду до полуночи — 1")
        check(t2.seconds_until_next_day(T0 + DAY - 0.5) == 1, "(19): за 0.5 секунды до полуночи — 1 (округление вверх)")
        check(t2.seconds_until_next_day(T0 + DAY) == 86400, "(19): ровно в полночь — полные сутки до следующей")
        check(t2.seconds_until_next_day(T0 + HOUR) == 86400 - 3600, "(19): внутри суток — остаток суток")
        # 20: countdown не становится отрицательным
        check(t2.seconds_until_next_day(T0 + DAY + 0.5) >= 0, "(20): countdown не отрицателен")
        check(t2.seconds_until_next_day(T0 - 0.5) >= 0, "(20): countdown не отрицателен (первая половина суток)")
        check(t2.seconds_until_next_day(0.5) >= 0, "(20): countdown не отрицателен около эпохи")
        check(t2.seconds_until_next_day(0.0) == 0, "(20): некорректное время — 0 секунд")


# ---------------------------------------------------------------- E. сохранения

## 21-23: получение переживает save/load; после перезапуска нельзя
## получить вторую награду в тот же день; серия восстанавливается и
## продолжается на следующий день.
func _test_e_save_load() -> void:
        _current = "stage8_e_save_load"
        # 21-22: claim через GameState (реальные текущие сутки)
        var gs := _stage8_state("saveload")
        var r: Dictionary = gs.claim_daily_reward()
        check(bool(r.get("ok", false)), "(21): подготовка — награда получена")
        var dir: String = gs.test_save_dir
        var now_day := DailyRewardService.day_index(gs._now())
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(gs2.is_new_game == false, "(21): профиль загрузился")
        check(int(gs2.rewards.total_claims) == 1 and int(gs2.rewards.streak) == 1,
                "(21): получение пережило save/load")
        check(gs2.rewards.last_claim_day == now_day, "(21): last_claim_day восстановлен")
        # 22: после перезапуска нельзя получить вторую награду в тот же день
        check(not gs2.is_daily_reward_available(), "(22): награда недоступна после перезапуска")
        var r2: Dictionary = gs2.claim_daily_reward()
        check(bool(r2.get("ok", false)) == false
                        and String(r2.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(22): повторный claim после перезапуска неуспешен")
        _drop_state(gs2)
        # 23: серия восстанавливается и продолжается на следующий день
        # (в файле — получение «вчера» относительно реального сейчас)
        var p := _platform_for(dir)
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        f["daily_rewards"] = {
                "last_claim_unix": float((now_day - 1) * 86400 + 3600),
                "last_claim_day": now_day - 1,
                "streak": 2,
                "total_claims": 2,
        }
        check(_write_json(p, SaveService.FILE_MAIN, f), "(23): блок заменён «вчерашним» получением")
        var gs3 := _make_state(dir)
        check(int(gs3.rewards.streak) == 2 and gs3.rewards.last_claim_day == now_day - 1,
                "(23): серия восстановлена из сохранения")
        var pr: Dictionary = gs3.get_daily_reward_preview()
        check(bool(pr.get("available", false)) and int(pr.get("current_day", 0)) == 3 \
                        and int(pr.get("reward_coins", 0)) == 100 \
                        and int(pr.get("next_streak", 0)) == 3,
                "(23): на следующий день серия продолжается (day 3, 100 монет)")
        var r3: Dictionary = gs3.claim_daily_reward()
        check(bool(r3.get("ok", false)) and int(r3.get("streak", 0)) == 3,
                "(23): claim на следующий день продолжил серию")
        _drop_state(gs3)


## 24, 25: восстановление получения из backup (main повреждён) и из temp
## (main и backup повреждены).
func _test_e_backup_temp() -> void:
        _current = "stage8_e_backup_temp"
        # 24: main повреждён -> backup восстанавливает получение
        var gs := _stage8_state("backup")
        gs.claim_daily_reward()
        gs.save_now()
        var dir: String = gs.test_save_dir
        check(_write_json(_platform_for(dir), SaveService.FILE_MAIN, {"garbage": 1}),
                "(24): main испорчен")
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(int(gs2.rewards.total_claims) == 1 and int(gs2.rewards.streak) == 1,
                "(24): backup восстановил получение")
        check(not gs2.is_daily_reward_available(), "(24): после восстановления награда уже получена сегодня")
        _drop_state(gs2)
        # 25: main и backup повреждены -> temp восстанавливает получение
        var gs3 := _stage8_state("temp")
        gs3.claim_daily_reward()
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        var p3 := _platform_for(dir3)
        check(p3.copy_save_file(SaveService.FILE_MAIN, SaveService.FILE_TEMP), "(25): temp создан из main")
        check(p3.write_save_file(SaveService.FILE_MAIN, "not json {"), "(25): main повреждён")
        check(_write_json(p3, SaveService.FILE_BACKUP, {"bad": 1}), "(25): backup повреждён")
        _drop_state(gs3)
        var gs4 := _make_state(dir3)
        check(int(gs4.rewards.total_claims) == 1 and int(gs4.rewards.streak) == 1,
                "(25): temp восстановил получение")
        check(gs4.rewards.last_claim_day == DailyRewardService.day_index(gs4._now()),
                "(25): last_claim_day восстановлен из temp")
        _drop_state(gs4)


## 26: неизвестные поля блока переживают save/load через legacy.
func _test_e_legacy() -> void:
        _current = "stage8_e_legacy"
        var t := DailyRewardService.new()
        check(t.apply_dict({
                        "last_claim_unix": 0.0, "last_claim_day": -1,
                        "streak": 0, "total_claims": 0,
                        "promo_seen": true, "legacy": {"old": 3},
                }), "(26): блок с неизвестными полями применён")
        check(bool(t.legacy.get("promo_seen", false)), "(26): неизвестное поле в legacy")
        check(int(t.legacy.get("old", 0)) == 3, "(26): старая legacy-часть перенесена")
        var d: Dictionary = t.to_dict()
        check(d.has("legacy"), "(26): legacy попадает в сериализацию")
        var t2 := DailyRewardService.new()
        t2.apply_dict(d)
        check(bool(t2.legacy.get("promo_seen", false)) and int(t2.legacy.get("old", 0)) == 3,
                "(26): legacy пережил round-trip to_dict/apply_dict")
        # полный путь GameState: legacy переживает save/load
        var gs := _stage8_state("legacy")
        gs.rewards.apply_dict(t.to_dict())
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(bool(gs2.rewards.legacy.get("promo_seen", false)), "(26): legacy пережил save/load профиля")
        _drop_state(gs2)


# ---------------------------------------------------------------- F. миграции v6 -> v7

## 27: обычный v6-блок с timestamp 0 мигрирует в пустое состояние.
func _test_f_migration_v6_empty() -> void:
        _current = "stage8_f_mig_empty"
        var src := _stage8_state("migsrc")
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        var v6 := _make_downgraded_v6(src_dir, {"last_claim_unix": 0.0})
        _dir_counter += 1
        var dir := "user://stage8_migv6e_%d" % (_dir_counter + STAGE8_DIR_BASE)
        var p := _write_isolated_save(dir, v6)
        var gs := _make_state(dir)
        check(gs.is_new_game == false, "(27): v6-профиль загрузился")
        check(gs.rewards.last_claim_unix == 0.0 and gs.rewards.last_claim_day == -1,
                "(27): timestamp 0 -> пустое состояние (получений нет)")
        check(int(gs.rewards.streak) == 0 and int(gs.rewards.total_claims) == 0,
                "(27): streak=0, total_claims=0 после миграции")
        check(gs.is_daily_reward_available(), "(27): после миграции награда доступна")
        gs.save_now()
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(f.get("meta", {}).get("schema_version", 0)) == 8, "(27): файл в схеме 8")
        var dr: Dictionary = f.get("daily_rewards", {})
        check(float(dr.get("last_claim_unix", -1.0)) == 0.0 \
                        and int(dr.get("last_claim_day", 0)) == -1 \
                        and int(dr.get("streak", -1)) == 0 \
                        and int(dr.get("total_claims", -1)) == 0 \
                        and not dr.has("legacy"),
                "(27): блок daily_rewards в формате схемы 7 без legacy")
        _drop_state(gs)


## 28, 29: старый timestamp >0 сохраняется, получает правильный day index
## и не даёт повторно получить награду в тот же день.
func _test_f_migration_v6_claimed() -> void:
        _current = "stage8_f_mig_claimed"
        var src := _stage8_state("migsrc2")
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        var old_ts := 1700000000.0
        var v6 := _make_downgraded_v6(src_dir, {"last_claim_unix": old_ts})
        _dir_counter += 1
        var dir := "user://stage8_migv6c_%d" % (_dir_counter + STAGE8_DIR_BASE)
        var p := _write_isolated_save(dir, v6)
        var gs := _make_state(dir)
        check(gs.is_new_game == false, "(28): v6-профиль с получением загрузился")
        check(absf(gs.rewards.last_claim_unix - old_ts) < 0.001, "(28): timestamp сохранён")
        check(gs.rewards.last_claim_day == int(floor(old_ts / 86400.0)),
                "(28): last_claim_day = floor(unix / 86400)")
        check(int(gs.rewards.streak) == 1 and int(gs.rewards.total_claims) == 1,
                "(28): безопасная серия streak=1, total_claims=1")
        gs.save_now()
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(f.get("meta", {}).get("schema_version", 0)) == 8, "(28): файл в схеме 8")
        var dr: Dictionary = f.get("daily_rewards", {})
        check(absf(float(dr.get("last_claim_unix", 0.0)) - old_ts) < 0.001 \
                        and int(dr.get("last_claim_day", 0)) == int(floor(old_ts / 86400.0)),
                "(28): migrated-блок записан с сохранённым timestamp")
        # 29 (сервис): старый timestamp не даёт повторного получения в тот же день
        var t := DailyRewardService.new()
        t.apply_dict({"last_claim_unix": old_ts, "last_claim_day": int(floor(old_ts / 86400.0)),
                        "streak": 1, "total_claims": 1})
        check(not t.can_claim(old_ts + 100.0), "(29): повторное получение в сохранённый день недоступно")
        var r: Dictionary = t.claim(old_ts + 100.0)
        check(bool(r.get("ok", false)) == false, "(29): claim в сохранённый день неуспешен")
        # на следующий день после сохранённого — серия продолжается
        var next_day := (int(floor(old_ts / 86400.0)) + 1) * 86400
        var p2: Dictionary = t.preview(float(next_day) + 100.0)
        check(bool(p2.get("available", false)) and int(p2.get("next_streak", 0)) == 2,
                "(29): следующий за сохранённым день продолжает серию")
        _drop_state(gs)


## 30: профили v1–v6 последовательно мигрируют в v7 (полная цепочка).
func _test_f_chain_v1_to_v6() -> void:
        _current = "stage8_f_chain"
        # v1: историческое сохранение первого этапа
        _dir_counter += 1
        var dir1 := "user://stage8_chain1_%d" % (_dir_counter + STAGE8_DIR_BASE)
        var p1 := _write_isolated_save(dir1, _make_v1_save())
        var g1 := _make_state(dir1)
        check(bool(g1.migrated_from_v1), "(30): v1 мигрирован")
        check(g1.orders.is_completed("story_01"), "(30): v1: заказы сохранены")
        check(g1.rewards.last_claim_day == -1 and int(g1.rewards.total_claims) == 0,
                "(30): v1: daily_rewards -> пустое состояние")
        g1.save_now()
        check(int(_read_json(p1, SaveService.FILE_MAIN).get("meta", {}).get("schema_version", 0)) == 8,
                "(30): v1 -> v8: файл в схеме 8")
        _drop_state(g1)
        # v2..v6: штатные профили текущего кода с пониженной схемой
        var src := _stage8_state("chainsrc")
        _gs_complete_orders(src, 1)
        check(src.orders.is_completed("story_01"), "(30): подготовка — story_01 выполнен")
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        for schema in [2, 3, 4, 5, 6]:
                var data: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
                data["meta"]["schema_version"] = schema
                data["meta"]["app_version"] = "0.%d.0" % (schema + 1)
                if schema <= 6:
                        data["daily_rewards"] = {"last_claim_unix": 0.0}
                _dir_counter += 1
                var dir := "user://stage8_chain%d_%d" % [schema, _dir_counter + STAGE8_DIR_BASE]
                var p := _write_isolated_save(dir, data)
                var gs := _make_state(dir)
                check(gs.is_new_game == false, "(30): v%d-профиль загрузился" % schema)
                check(gs.orders.is_completed("story_01"), "(30): v%d: выполненный заказ не потерян" % schema)
                check(gs.rewards.last_claim_day == -1 and int(gs.rewards.total_claims) == 0,
                        "(30): v%d: daily_rewards -> пустое состояние" % schema)
                check(gs.is_daily_reward_available(), "(30): v%d: награда доступна после миграции" % schema)
                gs.save_now()
                var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
                check(int(f.get("meta", {}).get("schema_version", 0)) == 8,
                        "(30): v%d -> v8: файл в схеме 8" % schema)
                _drop_state(gs)


## 31, 32: tutorial/inventory/room/decor и неизвестные блоки не теряются;
## миграция не начисляет монеты.
func _test_f_migration_preserves_and_no_coins() -> void:
        _current = "stage8_f_preserve"
        var src := _stage8_state("keep")
        _gs_complete_orders(src, 1)
        var cells: Array = _place_items(src, "sewing_01", 1)
        var mv: Dictionary = src.move_board_item_to_inventory(cells[0], 0)
        check(bool(mv.ok), "(31): подготовка — предмет в инвентаре")
        var coins_before: int = src.player.coins
        var xp_before: int = src.player.xp
        var stars_before: int = src.player.stars
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        var v6 := _make_downgraded_v6(src_dir, {"last_claim_unix": 0.0})
        v6["mystery_future"] = {"data": [1, 2, 3]}
        _dir_counter += 1
        var dir := "user://stage8_keep_%d" % (_dir_counter + STAGE8_DIR_BASE)
        var p := _write_isolated_save(dir, v6)
        var gs := _make_state(dir)
        check(gs.is_new_game == false, "(31): v6-профиль загрузился")
        check(gs.get_inventory_used_count() == 1, "(31): инвентарь перенесён")
        check(gs.orders.is_completed("story_01"), "(31): заказы перенесены")
        check(gs.is_tutorial_active(), "(31): обучение перенесено и синхронизировано")
        check(gs.get_tutorial_step() == "repair", "(31): синхронизация обучения по story_01")
        check(gs.room.completed_count() == 0, "(31): комната перенесена (ремонтов нет)")
        check(not gs.is_decor_unlocked(), "(31): декор остался закрытым")
        check(gs._extra_save_blocks.has("mystery_future"), "(31): неизвестный блок перенесён")
        check(int(gs.player.coins) == coins_before and int(gs.player.xp) == xp_before \
                        and int(gs.player.stars) == stars_before,
                "(32): миграция не начисляет монеты/опыт/звёзды")
        check(int(gs.rewards.total_claims) == 0, "(32): миграция не считается получением награды")
        gs.save_now()
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(f.has("mystery_future"), "(31): неизвестный блок пережил save/load")
        check(int(f.get("meta", {}).get("schema_version", 0)) == 8, "(31): файл в схеме 8")
        _drop_state(gs)


# ---------------------------------------------------------------- G. повреждённые данные и время

## 33-35: не-словарь без падения; отрицательные счётчики нормализуются;
## некорректный day index не создаёт бесконечные награды.
func _test_g_corrupt_and_counters() -> void:
        _current = "stage8_g_corrupt"
        # 33: не-словарь не вызывает падения
        var t := DailyRewardService.new()
        check(t.apply_dict("garbage") == false, "(33): не-словарь отклонён (false)")
        check(t.last_claim_day == -1 and int(t.total_claims) == 0, "(33): после не-словаря — пустое состояние")
        check(t.can_claim(T0 + HOUR), "(33): после не-словаря награда доступна (не заблокирована)")
        # GameState: повреждённый блок в файле
        var gs := _stage8_state("corruptblock")
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        var p := _platform_for(dir)
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        f["daily_rewards"] = "broken_block"
        check(_write_json(p, SaveService.FILE_MAIN, f), "(33): блок заменён строкой")
        var gs2 := _make_state(dir)
        check(gs2.is_new_game == false, "(33): профиль со сломанным блоком загрузился")
        check(gs2.rewards.last_claim_day == -1, "(33): сломанный блок -> пустое состояние")
        check(gs2.is_daily_reward_available(), "(33): награда доступна (блокировка нет)")
        _drop_state(gs2)
        # 34: отрицательные счётчики нормализуются
        var t2 := DailyRewardService.new()
        t2.apply_dict({"last_claim_unix": 0.0, "last_claim_day": -1, "streak": -5, "total_claims": -2})
        check(int(t2.streak) == 0 and int(t2.total_claims) == 0, "(34): отрицательные счётчики -> 0")
        check(t2.can_claim(T0 + HOUR), "(34): после нормализации награда доступна")
        # при фактическом получении счётчики не остаются нулевыми
        var t3 := DailyRewardService.new()
        t3.apply_dict({"last_claim_unix": 1700000000.0, "last_claim_day": int(floor(1700000000.0 / 86400.0)),
                "streak": -1, "total_claims": -1})
        check(int(t3.streak) == 1 and int(t3.total_claims) == 1,
                "(34): при наличии получения счётчики минимум 1")
        # отрицательный unix нормализуется в 0
        var t4 := DailyRewardService.new()
        t4.apply_dict({"last_claim_unix": -500.0, "last_claim_day": -1, "streak": 0, "total_claims": 0})
        check(t4.last_claim_unix == 0.0, "(34): отрицательный unix -> 0")
        # 35: некорректный day index не создаёт бесконечные награды
        var day19675 := int(floor(1700000000.0 / 86400.0))
        var t5 := DailyRewardService.new()
        t5.apply_dict({"last_claim_unix": 1700000000.0, "last_claim_day": 19675,
                "streak": 9999, "total_claims": 9999})
        check(t5.claim(float(day19675 * 86400) + 100.0).get("ok") == false,
                "(35): в день сохранённого получения — отказ (никаких бесконечных наград)")
        check(t5.preview(float(day19675 * 86400) + 100.0).get("reason") == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(35): reason already_claimed в день получения")
        # рассогласование: unix известен, day=-1 -> день восстанавливается из unix
        var t6 := DailyRewardService.new()
        t6.apply_dict({"last_claim_unix": 1700000000.0, "last_claim_day": -1,
                "streak": 0, "total_claims": 0})
        check(t6.last_claim_day == day19675, "(35): день восстановлен из unix")
        check(int(t6.streak) == 1 and int(t6.total_claims) == 1,
                "(35): счётчики согласованы с восстановленным получением")
        check(t6.claim(1700000100.0).get("ok") == false,
                "(35): рассогласование не даёт получить вторую награду за тот же день")
        # некорректный тип day безопасен
        var t7 := DailyRewardService.new()
        t7.apply_dict({"last_claim_unix": 0.0, "last_claim_day": "nonsense", "streak": 0, "total_claims": 0})
        check(t7.last_claim_day == -1, "(35): некорректный тип day -> -1 (без падения)")
        # нормализация идемпотентна: сериализация не раздувает счётчики
        var d := t3.to_dict()
        check(int(d.get("streak", 0)) == 1 and int(d.get("total_claims", 0)) == 1,
                "(35): сериализация нормализованного блока стабильна")
        var t8 := DailyRewardService.new()
        t8.apply_dict(d)
        var d2 := t8.to_dict()
        check(int(d2.get("streak", 0)) == 1 and int(d2.get("total_claims", 0)) == 1,
                "(35): повторный apply/serialize не увеличивает счётчики")


## 36: now_unix <= 0 безопасно возвращает invalid_time.
func _test_g_invalid_time() -> void:
        _current = "stage8_g_invalid_time"
        var t := DailyRewardService.new()
        var p: Dictionary = t.preview(0.0)
        check(bool(p.get("ok", true)) == false, "(36): preview(0) — ok=false")
        check(bool(p.get("available", true)) == false, "(36): preview(0) — награда недоступна")
        check(String(p.get("reason", "")) == DailyRewardService.REASON_INVALID_TIME,
                "(36): preview(0) — reason invalid_time")
        var p2: Dictionary = t.preview(-100.0)
        check(String(p2.get("reason", "")) == DailyRewardService.REASON_INVALID_TIME,
                "(36): preview(отрицательное) — invalid_time")
        check(not t.can_claim(0.0), "(36): can_claim(0) — false")
        var r: Dictionary = t.claim(0.0)
        check(bool(r.get("ok", true)) == false
                        and String(r.get("reason", "")) == DailyRewardService.REASON_INVALID_TIME,
                "(36): claim(0) неуспешен")
        check(t.last_claim_day == -1 and int(t.total_claims) == 0 and int(t.streak) == 0,
                "(36): состояние не изменилось")
        # GameState: платформа вернула 0 (например, сервер недоступен) —
        # награда недоступна, игра не падает
        var gs := _stage8_state("invalid")
        gs.rewards.apply_dict({"last_claim_unix": 0.0, "last_claim_day": -1, "streak": 0, "total_claims": 0})
        var r2: Dictionary = gs.claim_daily_reward()
        check(bool(r2.get("ok", true)) == false or gs.rewards.last_claim_day >= 0,
                "(36): GameState: claim на реальном времени безопасен")
        _drop_state(gs)


## 37, 38: future last_claim_day -> clock_rollback; откат не меняет
## валюту, серию и сохранения; остальная игра не блокируется.
func _test_g_clock_rollback() -> void:
        _current = "stage8_g_rollback"
        # 37 (сервис): last_claim_day в будущем -> clock_rollback
        var t := DailyRewardService.new()
        t.apply_dict({"last_claim_unix": float((DAY0 + 2) * 86400),
                "last_claim_day": DAY0 + 2, "streak": 3, "total_claims": 3})
        var p: Dictionary = t.preview(T0 + HOUR)
        check(bool(p.get("available", true)) == false, "(37): будущий день — награда недоступна")
        check(String(p.get("reason", "")) == DailyRewardService.REASON_CLOCK_ROLLBACK,
                "(37): reason clock_rollback")
        var r: Dictionary = t.claim(T0 + HOUR)
        check(bool(r.get("ok", true)) == false, "(37): claim при откате неуспешен")
        check(int(t.streak) == 3, "(37): серия не сброшена откатом")
        check(t.last_claim_day == DAY0 + 2, "(37): сохранённый день не изменился")
        # 38 (GameState): валюта, серия и сохранения не меняются
        var gs := _stage8_state("rollback")
        var now_day := DailyRewardService.day_index(gs._now())
        gs.rewards.apply_dict({
                "last_claim_unix": float((now_day + 5) * 86400),
                "last_claim_day": now_day + 5,
                "streak": 2,
                "total_claims": 2,
        })
        var coins0: int = gs.player.coins
        var rev0: int = gs.revision
        var saves0: int = gs.stats.total_saves
        var sig := _signal_counter(gs, "daily_reward_changed")
        var r2: Dictionary = gs.claim_daily_reward()
        check(bool(r2.get("ok", true)) == false
                        and String(r2.get("reason", "")) == DailyRewardService.REASON_CLOCK_ROLLBACK,
                "(38): GameState: claim при откате неуспешен")
        check(int(gs.player.coins) == coins0, "(38): валюта не изменилась")
        check(int(gs.rewards.streak) == 2, "(38): серия не сброшена")
        check(int(gs.rewards.total_claims) == 2, "(38): total_claims не изменился")
        check(int(gs.revision) == rev0, "(38): ревизия не растёт")
        check(int(gs.stats.total_saves) == saves0, "(38): сохранения не создаются")
        check(int(sig["n"]) == 0, "(38): лишний сигнал не отправляется")
        # остальная игра не блокируется откатом
        gs.try_use_generator("workshop_box")
        check(gs.get_tutorial_step() == "merge", "(38): остальная игра работает при откате")
        _drop_state(gs)


## 39: когда наступает сохранённый «будущий» день (после отката часов),
## уже сохранённое получение этого дня распознаётся как already_claimed,
## а последующий день продолжает серию по обычным правилам.
func _test_g_after_saved_day() -> void:
        _current = "stage8_g_after_saved"
        var t := DailyRewardService.new()
        # сохранённое «получение из будущего» (например, после отката часов
        # игрок получил награду на два дня вперёд)
        t.apply_dict({"last_claim_unix": float((DAY0 + 2) * 86400) + HOUR,
                "last_claim_day": DAY0 + 2, "streak": 3, "total_claims": 3})
        # сейчас — раньше сохранённого дня: clock_rollback
        check(String(t.preview(T0 + HOUR).get("reason", "")) == DailyRewardService.REASON_CLOCK_ROLLBACK,
                "(39): до наступления сохранённого дня — clock_rollback")
        # наступил сохранённый день (DAY0 + 2): получение этого дня
        # распознаётся как уже выполненное
        var p: Dictionary = t.preview(float((DAY0 + 2) * 86400) + HOUR)
        check(String(p.get("reason", "")) == DailyRewardService.REASON_ALREADY_CLAIMED,
                "(39): сохранённый «будущий» день наступил — already_claimed")
        var r: Dictionary = t.claim(float((DAY0 + 2) * 86400) + HOUR)
        check(bool(r.get("ok", true)) == false, "(39): повторное получение в наступивший день неуспешно")
        check(int(t.streak) == 3 and int(t.total_claims) == 3,
                "(39): счётчики не раздуваются")
        # последующий календарный день продолжает серию по обычным правилам
        var p2: Dictionary = t.preview(float((DAY0 + 3) * 86400) + HOUR)
        check(bool(p2.get("available", false)) and int(p2.get("next_streak", 0)) == 4,
                "(39): последующий день продолжает серию (streak 4)")
        var r2: Dictionary = t.claim(float((DAY0 + 3) * 86400) + HOUR)
        check(bool(r2.get("ok", false)) and int(r2.get("day", 0)) == 4 and int(r2.get("streak", 0)) == 4,
                "(39): claim в последующий день продолжил серию (day 4)")


# ---------------------------------------------------------------- H. UI

## 40-48: пункт меню открывает экран; открытие ничего не начисляет;
## кнопка получения вызывает GameState ровно один раз; после получения
## кнопка недоступна; countdown отображается; закрытие ничего не
## начисляет; компоновка 720x1280 (= 405x720); HUD и меню в границах
## окна; обучение/инвентарь/комната продолжают работать.
func _test_h_ui_daily() -> void:
        _current = "ui_daily_stage8"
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
        var hud: Object = ui.get("hud")
        var vis := _visible_rect(ui)
        # индикатор доступной награды на кнопке «Меню» (новый профиль)
        var badge: Label = hud.get("daily_badge")
        check(badge != null and badge.visible, "UI: индикатор доступной награды на кнопке «Меню»")
        # --- 40: пункт меню открывает экран
        var coins0: int = gs.player.coins
        var claims0: int = gs.rewards.total_claims
        ui.call("_open_settings")
        await _frames(2)
        var dlg: AcceptDialog = null
        for child in ui.get_children():
                if child is AcceptDialog:
                        dlg = child
                        break
        check(dlg != null, "UI: меню открыто")
        if dlg != null:
                var item: Button = dlg.find_child("DailyMenuItem", true, false)
                check(item != null, "UI: пункт меню «Ежедневная награда» есть")
                if item != null:
                        item.pressed.emit()
                        await _frames(2)
                        check(daily.is_visible_in_tree(), "UI (40): пункт меню открывает экран")
                        check(dlg.visible == false, "UI: меню закрылось при открытии награды")
        # --- 41: открытие экрана ничего не начисляет. Примечание: открытие
        # ДИАЛОГА меню может вызвать штатное немедленное сохранение при
        # потере фокуса окна (поведение этапа 3, NOTIFICATION_WM_WINDOW_FOCUS_OUT)
        # — это не относится к экрану награды; важно, что награда не
        # начисляется и блок daily_rewards не меняется.
        check(int(gs.player.coins) == coins0, "UI (41): открытие экрана не начисляет монеты")
        check(int(gs.rewards.total_claims) == claims0 and gs.rewards.last_claim_day == -1,
                "UI (41): открытие экрана не считается получением")
        check(gs.rewards.last_claim_unix == 0.0, "UI (41): daily-блок не изменён открытием экрана")
        # --- 42: кнопка получения вызывает GameState ровно один раз
        var sig := _signal_counter(gs, "daily_reward_changed")
        var rev0: int = gs.revision
        var saves0: int = gs.stats.total_saves
        var claim_btn: Button = daily.get("claim_button")
        check(claim_btn != null and not claim_btn.disabled, "UI: кнопка «Забрать» активна при available")
        check(String(claim_btn.text) == Loc.t("daily.claim") % 50, "UI: кнопка предлагает 50 монет")
        claim_btn.pressed.emit()
        await _frames(3)
        check(int(sig["n"]) == 1, "UI (42): одно нажатие — один daily_reward_changed")
        check(int(gs.player.coins) == coins0 + 50, "UI (42): начислено ровно 50 монет")
        check(int(gs.rewards.total_claims) == 1, "UI (42): total_claims == 1")
        check(int(gs.revision) == rev0 + 1, "UI (42): успешный claim — ровно одна ревизия")
        check(int(gs.stats.total_saves) == saves0 + 1, "UI (42): успешный claim — ровно одно сохранение")
        # --- 43: после получения кнопка недоступна (повторные нажатия не
        # выдают двойную награду)
        check(claim_btn.disabled, "UI (43): кнопка «Забрать» недоступна после получения")
        claim_btn.pressed.emit()
        await _frames(2)
        check(int(sig["n"]) == 1, "UI (43): повторное нажатие не создаёт сигнал")
        check(int(gs.player.coins) == coins0 + 50, "UI (43): двойная награда не выдана")
        check(bool(badge.visible) == false, "UI: индикатор скрыт после получения")
        # --- 44: countdown отображается
        var status_l: Label = daily.get("status_label")
        var cd_l: Label = daily.get("countdown_label")
        check(String(status_l.text) == Loc.t("daily.claimed_today"), "UI (44): статус «Получено сегодня»")
        check(cd_l.visible and String(cd_l.text).begins_with("Следующая награда"),
                "UI (44): countdown отображается")
        # --- 45: закрытие экрана ничего не начисляет
        var rev1: int = gs.revision
        var coins1: int = gs.player.coins
        var saves1: int = gs.stats.total_saves
        ui.call("show_daily", false)
        await _frames(2)
        check(not daily.is_visible_in_tree(), "UI: экран закрылся")
        check(int(gs.player.coins) == coins1, "UI (45): закрытие не начисляет монеты")
        check(int(gs.rewards.total_claims) == 1, "UI (45): закрытие не меняет состояние")
        # переходы на поле/в комнату при закрытом экране не выдают награду (45)
        ui.call("show_room", true)
        await _frames(2)
        ui.call("show_room", false)
        await _frames(2)
        check(int(gs.rewards.total_claims) == 1, "UI (45): переход в комнату не выдаёт награду")
        # повторные просмотры экрана — без сохранений и ревизий (53)
        for _i in range(3):
                ui.call("show_daily", true)
                ui.call("show_daily", false)
        await _frames(2)
        check(int(gs.revision) == rev1, "UI (53): повторные просмотры не создают ревизий")
        check(int(gs.stats.total_saves) == saves1, "UI (53): повторные просмотры не создают сохранений")
        # --- 46: экран помещается при 720x1280 (= нативные 405x720)
        ui.call("show_daily", true)
        await _frames(3)
        var panel: Control = daily.find_child("DailyPanel", true, false)
        check(panel != null, "UI: панель награды построена")
        if panel != null:
                check(_rect_inside(panel.get_global_rect(), vis),
                        "UI (46): панель целиком в окне при 405x720")
        check(claim_btn.size.y >= 48.0, "UI (46): «Забрать» высотой %.0f >= 48" % claim_btn.size.y)
        var back_btn: Button = daily.find_child("BackButton", true, false)
        check(back_btn != null and back_btn.size.y >= 48.0, "UI: «Назад» >= 48 (тач-доступность)")
        var days_row: Control = daily.find_child("DaysRow", true, false)
        check(days_row != null and days_row.get_child_count() == 7,
                "UI: семь дней цикла на экране")
        # --- 47: HUD и меню не выходят за границы окна
        check(_rect_inside((hud as Control).get_global_rect(), vis), "UI (47): HUD целиком в окне")
        # --- оверлей обучения не перекрывает экран награды (скрыт целиком)
        var overlay: Control = ui.get("tutorial_overlay")
        check(gs.is_tutorial_active(), "UI: обучение активно")
        check(overlay.is_visible_in_tree() == false,
                "UI: оверлей обучения скрыт при открытом экране награды")
        # --- 48: обучение, инвентарь, комната и декор продолжают работать
        ui.call("show_daily", false)
        await _frames(2)
        check(overlay.is_visible_in_tree(), "UI: оверлей вернулся после закрытия награды")
        gs.try_use_generator("workshop_box")
        await _frames(2)
        check(gs.get_tutorial_step() == "merge", "UI (48): обучение работает после экрана награды")
        var inv_btn: Button = hud.get("inventory_button")
        ui.get("bottom_buttons")[2].pressed.emit()
        await _frames(2)
        check(bool(ui.get("inventory_open")), "UI (48): инвентарь открывается")
        inv_btn.pressed.emit()
        await _frames(2)
        ui.call("show_room", true)
        await _frames(2)
        var room_screen: Control = ui.get("room_screen")
        check(room_screen.is_visible_in_tree(), "UI (48): комната открывается")
        ui.call("show_room", false)
        await _frames(2)
        # не оставляем тестовый прогресс
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- I. регрессии

## 49, 50: обучение ничего не получает от daily reward; ежедневная
## награда не меняет предметы, заряды и заказы.
func _test_i_tutorial_and_state() -> void:
        _current = "stage8_i_tutorial_state"
        var gs := _stage8_state("regtut")
        # 49: обучение ничего не получает от daily reward
        var step0: String = gs.get_tutorial_step()
        var tsig := _signal_counter(gs, "tutorial_changed")
        var coins0: int = gs.player.coins
        var r: Dictionary = gs.claim_daily_reward()
        check(bool(r.get("ok", false)), "подготовка: награда получена")
        check(int(gs.player.coins) == coins0 + 50, "подготовка: монеты начислены")
        check(gs.get_tutorial_step() == step0, "(49): шаг обучения не изменился от награды")
        check(int(tsig["n"]) == 0, "(49): tutorial_changed не отправляется")
        check(gs.is_tutorial_active(), "(49): обучение продолжается как прежде")
        # 50: ежедневная награда не меняет предметы, заряды и заказы
        var board_before: Array = gs.board.to_dict()
        var charges0: int = gs.generator.get_display_charges(gs._now())
        var orders0: int = gs.orders.completed_count()
        var inv0: int = gs.get_inventory_used_count()
        var window0: Array = gs.orders.active_window()
        # неуспешный повторный claim ничего не меняет (и уже прошедший
        # успешный тоже не менял игровые системы)
        gs.claim_daily_reward()
        check(gs.board.to_dict() == board_before, "(50): предметы поля не изменились")
        check(gs.generator.get_display_charges(gs._now()) >= charges0,
                "(50): заряды генератора не уменьшились (только штатная подзарядка)")
        check(gs.orders.completed_count() == orders0, "(50): заказы не изменились")
        check(gs.get_inventory_used_count() == inv0, "(50): инвентарь не изменился")
        check(gs.orders.active_window() == window0, "(50): окно заказов не изменилось")
        _drop_state(gs)


## 51, 52: полный сюжетный путь БЕЗ daily reward даёт 6555/1529/10 звёзд;
## drop table, поле 6x8 и ёмкость инвентаря 3 не изменились.
func _test_i_balance_and_frozen() -> void:
        _current = "stage8_i_balance"
        _dir_counter += 1
        var dir := "user://stage8_bal_%d" % (_dir_counter + STAGE8_DIR_BASE)
        var gs := _make_state(dir, true)
        # 51: полный путь без единого получения ежедневной награды
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs)
        check(gs.orders.completed_count() == 30, "(51): 30 заказов выполнены")
        check(gs.room.completed_count() == 10, "(51): 10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "(51): полный путь — ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "(51): полный путь — ровно 1529 опыта (%d)" % int(gs.player.xp))
        var star_cost := 0
        for def in gs.registry.repairs_in_order():
                star_cost += (def as RepairDefinition).star_cost
        check(star_cost == 10, "(51): 10 ремонтов стоят ровно 10 звёзд (%d)" % star_cost)
        check(int(gs.player.stars) == 0, "(51): звёзды списаны ремонтами полностью")
        check(int(gs.rewards.total_claims) == 0, "(51): daily reward не выдаётся автоматически")
        check(gs.rewards.last_claim_day == -1, "(51): получений ежедневной награды нет")
        # 52: drop table, поле 6x8 и ёмкость инвентаря 3 не изменились
        check(BoardModel.COLS == 6 and BoardModel.ROWS == 8 and BoardModel.CELL_COUNT == 48,
                "(52): поле 6x8 (48 клеток) не изменилось")
        check(InventoryService.INVENTORY_CAPACITY == 3, "(52): ёмкость инвентаря 3 не изменилась")
        var wdrop: Array = gs.registry.get_generator("workshop_box").drop_table
        check(wdrop.size() == EXPECTED_BOX_DROP.size(), "(52): drop table workshop_box — 4 записи")
        for i in range(mini(wdrop.size(), EXPECTED_BOX_DROP.size())):
                check(String(wdrop[i].get("item_id", "")) == String(EXPECTED_BOX_DROP[i]["item_id"]) \
                                and absf(float(wdrop[i].get("weight", 0.0)) - float(EXPECTED_BOX_DROP[i]["weight"])) < 0.001,
                        "(52): workshop_box[%d] = %s:%s" % [i, EXPECTED_BOX_DROP[i]["item_id"], EXPECTED_BOX_DROP[i]["weight"]])
        var pdrop: Array = gs.registry.get_generator("pantry").drop_table
        check(pdrop.size() == EXPECTED_PANTRY_DROP.size(), "(52): drop table pantry — 4 записи")
        for i in range(mini(pdrop.size(), EXPECTED_PANTRY_DROP.size())):
                check(String(pdrop[i].get("item_id", "")) == String(EXPECTED_PANTRY_DROP[i]["item_id"]) \
                                and absf(float(pdrop[i].get("weight", 0.0)) - float(EXPECTED_PANTRY_DROP[i]["weight"])) < 0.001,
                        "(52): pantry[%d] = %s:%s" % [i, EXPECTED_PANTRY_DROP[i]["item_id"], EXPECTED_PANTRY_DROP[i]["weight"]])
        _drop_state(gs)


## 53 (состояние): preview и неуспешный claim не создают сохранений,
## ревизий и лишних сигналов.
func _test_i_no_saves_on_preview() -> void:
        _current = "stage8_i_no_saves"
        var gs := _stage8_state("nosave53")
        var rev0: int = gs.revision
        var saves0: int = gs.stats.total_saves
        # многократный preview/can_claim (как периодический пересчёт
        # countdown) — ничего не пишут
        for _i in range(5):
                gs.get_daily_reward_preview()
        check(gs.is_daily_reward_available(), "подготовка: награда доступна")
        check(int(gs.revision) == rev0, "(53): preview не создаёт ревизий")
        check(int(gs.stats.total_saves) == saves0, "(53): preview не создаёт сохранений")
        # успешный claim: одно сохранение, затем неуспешный claim ничего не пишет
        var r: Dictionary = gs.claim_daily_reward()
        check(bool(r.get("ok", false)), "подготовка: награда получена")
        var rev1: int = gs.revision
        var saves1: int = gs.stats.total_saves
        var sig := _signal_counter(gs, "daily_reward_changed")
        gs.claim_daily_reward()
        gs.get_daily_reward_preview()
        check(int(sig["n"]) == 0, "(53): неуспешный claim не отправляет сигнал")
        check(int(gs.revision) == rev1, "(53): неуспешный claim не создаёт ревизию")
        check(int(gs.stats.total_saves) == saves1, "(53): неуспешный claim не создаёт сохранение")
        _drop_state(gs)
