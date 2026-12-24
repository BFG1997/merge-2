extends "res://tests/test_stage6.gd"
## Автотесты седьмого этапа: ненавязчивое пошаговое обучение.
##
## Наследует все сценарии этапов 1–6 (механика слияния, генераторы,
## заказы, сохранения/карантин, миграции v1→...→v5, RoomService,
## DecorService, полная история story_01..story_30, инвентарь на три
## ячейки, UI-регрессии) и добавляет:
##  - TutorialService: стабильные шаги generator/merge/order/repair/finished,
##    идемпотентные переходы (повторные события не продвигают несколько
##    шагов, finished необратим), кнопка «Пропустить»;
##  - учёт действий, выполненных раньше подсказки: synchronize_with_progress
##    по выполненным заказам/ремонтам и статистикам GameStats — обучение
##    не застревает и никогда не откатывается назад;
##  - GameState: один переход — один tutorial_changed и одна ревизия;
##    повторные неактуальные события не создают ни сигналов, ни сохранений;
##    обучение само ничего не начисляет и не выполняет действий за игрока;
##  - save/load: текущий шаг и skipped; восстановление из backup и temp;
##  - миграции v1..v5 -> v6: старое {"finished": true} остаётся завершённым,
##    старое {"finished": false} синхронизируется с фактическим прогрессом,
##    неизвестные поля блока уходят в legacy, повреждённый step безопасен;
##  - UI: оверлей виден на новом профиле, не блокирует генератор/карточки/
##    слоты инвентаря (панель и подписки MOUSE_FILTER_IGNORE), кнопка
##    «Пропустить» >= 48, подсветка не меняет геометрию BoardView/RoomView,
##    панель не закрывает генератор и кнопку ремонта, после finished/skipped
##    оверлей полностью скрыт, drag-and-drop-слияние и инвентарь работают
##    при активной подсказке, всё помещается при 720x1280 (= 405x720);
##  - баланс: полный путь по-прежнему 6555 монет / 1529 опыта / 10 звёзд
##    на 10 ремонтов при активном обучении;
##  - demo --screenshot-tutorial начинается с чистого профиля и не
##    наследует finished/skipped от прошлого запуска.

const STAGE7_DIR_BASE := 90000


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–6, затем этап 7; await обязателен:
        # без него корутины UI-сценариев перемешиваются и портят состояние
        await super()
        await _run_stage7()


func _run_stage7() -> void:
        _header("этап 7: TutorialService (модель)")
        _test_service_new_profile_and_generator()
        _test_service_merge_step()
        _test_service_order_step()
        _test_service_repair_and_finish()
        _test_service_skip()
        _test_service_synchronize()
        _test_service_serialization()
        _header("этап 7: GameState: переходы, сигналы, ревизии")
        _test_state_transitions_and_signals()
        _test_state_irrelevant_events_no_save()
        _test_state_skip_preserves_progress()
        _header("этап 7: сохранение/загрузка")
        _test_save_load_step_and_skip()
        _test_backup_and_temp_restore_tutorial()
        _header("этап 7: миграции v1-v5 -> v6")
        _test_migrations_to_v6()
        _test_migration_tutorial_legacy_and_corrupt()
        _test_sync_on_load_progress()
        _header("этап 7: сброс и баланс")
        _test_new_game_resets_tutorial()
        _test_balance_with_tutorial()
        _header("этап 7: UI обучения (720x1280 = нативные 405x720)")
        await _test_ui_tutorial()
        _header("этап 7: demo-сценарий обучения")
        await _test_demo_tutorial()


# ---------------------------------------------------------------- утилиты этапа 7

## Изолированный GameState этапа 7.
func _stage7_state(label: String, clean := true) -> Node:
        _dir_counter += 1
        var dir := "user://stage7_%s_%d" % [label, _dir_counter + STAGE7_DIR_BASE]
        return _make_state(dir, clean)


## Переместить сервис обучения на шаг order (штатно: генератор + слияние).
func _advance_to_order(gs: Node) -> void:
        gs.try_use_generator("workshop_box")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        MergeService.merge(gs.board, gs.registry, cells[0], cells[1])


## Переместить сервис обучения на шаг repair (штатно: до заказа).
func _advance_to_repair(gs: Node) -> void:
        _advance_to_order(gs)
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.EMPTY:
                        gs.board.place_item(ItemInstance.new("sewing_02"), i)
                        break
        gs.fulfill_order("story_01")


# ---------------------------------------------------------------- модель (1-27)

## 1, 5, 6: новый профиль — шаг generator; pantry не завершает шаг;
## чужие события на шаге generator ничего не меняют; workshop_box завершает.
func _test_service_new_profile_and_generator() -> void:
        _current = "stage7_service_generator"
        var t := TutorialService.new()
        check(t.current_step() == TutorialService.STEP_GENERATOR, "новое обучение начинается с generator")
        check(t.is_active() and not t.is_finished(), "обучение активно на новом профиле")
        # pantry не завершает шаг generator (и не ломает его)
        check(t.notify_generator_used("pantry") == false, "pantry не завершает шаг generator")
        check(t.current_step() == TutorialService.STEP_GENERATOR, "после pantry шаг остался generator")
        # события чужих типов не пропускают шаг generator без зачёта:
        # не-сюжетный заказ и чужой ремонт шаг не завершают. Раннее слияние
        # ЗАСЧИТЫВАЕТСЯ (этап 7.1) — проверяется в _test_service_merge_step
        check(t.notify_order_completed("promo_bonus") == false, "не-сюжетный заказ не завершает шаг")
        check(t.notify_repair_completed("clean_floor") == false, "чужой ремонт не завершает шаг")
        check(t.current_step() == TutorialService.STEP_GENERATOR, "шаг generator не изменился чужими событиями")
        # workshop_box завершает шаг generator
        check(t.notify_generator_used("workshop_box"), "workshop_box завершает шаг generator")
        check(t.current_step() == TutorialService.STEP_MERGE, "после generator активен merge")
        check(t.is_active() and not t.is_finished(), "обучение продолжается (merge)")


## 7, 8, 18: слияние любой пары завершает merge; после merge активен order;
## повторное событие того же типа не продвигает несколько шагов.
func _test_service_merge_step() -> void:
        _current = "stage7_service_merge"
        var t := TutorialService.new()
        check(t.notify_generator_used("workshop_box"), "подготовка: шаг merge")
        check(t.notify_merge_completed(), "слияние любой пары завершает шаг merge")
        check(t.current_step() == TutorialService.STEP_ORDER, "после merge активен order")
        # повторное слияние не продвигает несколько шагов (order не завершится)
        check(t.notify_merge_completed() == false, "повторное слияние не завершает order")
        check(t.current_step() == TutorialService.STEP_ORDER, "шаг order остался после повторного слияния")
        # слияние не может завершить repair и раньше времени
        check(t.notify_merge_completed() == false, "повторные слияния не продвигают шаг")
        # порядок действий не важен (этап 7.1): слияние на шаге generator
        # засчитывается как раннее и переводит обучение сразу на order
        var t2 := TutorialService.new()
        check(t2.notify_merge_completed(), "слияние на шаге generator продвигает сразу на order (7.1)")
        check(t2.current_step() == TutorialService.STEP_ORDER, "после раннего слияния шаг order")
        check(t2.is_active() and not t2.is_finished(), "обучение продолжается после раннего слияния")
        # subsequent workshop_box после раннего слияния ничего не меняет
        check(t2.notify_generator_used("workshop_box") == false, "workshop_box после раннего слияния не меняет шаг")
        check(t2.current_step() == TutorialService.STEP_ORDER, "шаг order остался после workshop_box")
        # повторное слияние не продвигает order до repair
        check(t2.notify_merge_completed() == false, "повторное слияние не переводит order в repair (7.1)")
        check(t2.current_step() == TutorialService.STEP_ORDER, "шаг order остался после повторного слияния")


## 9, 10: выполнение любого сюжетного заказа завершает order;
## после order активен repair; не-сюжетные заказы шаг не завершают;
## заказ, выполненный раньше подсказки, засчитывается (без застревания).
func _test_service_order_step() -> void:
        _current = "stage7_service_order"
        var t := TutorialService.new()
        check(t.notify_generator_used("workshop_box"), "подготовка: merge")
        check(t.notify_merge_completed(), "подготовка: order")
        check(t.notify_order_completed("promo_bonus") == false, "не-сюжетный заказ не завершает шаг order")
        check(t.notify_order_completed("story_01"), "выполнение сюжетного заказа завершает order")
        check(t.current_step() == TutorialService.STEP_REPAIR, "после order активен repair")
        # повторное уведомление о другом заказе ничего не меняет
        check(t.notify_order_completed("story_02") == false, "повторный заказ не продвигает шаг")
        check(t.current_step() == TutorialService.STEP_REPAIR, "шаг repair остался")
        # заказ выполнен раньше подсказки (шаг generator): монотонный зачёт
        var t2 := TutorialService.new()
        check(t2.notify_order_completed("story_01"), "заказ на шаге generator засчитывается")
        check(t2.current_step() == TutorialService.STEP_REPAIR, "после заказа шаг repair (без застревания)")
        # заказ выполнен на шаге merge (без слияния в статистике): тоже зачёт
        var t3 := TutorialService.new()
        t3.notify_generator_used("workshop_box")
        check(t3.notify_order_completed("story_01"), "заказ на шаге merge засчитывается")
        check(t3.current_step() == TutorialService.STEP_REPAIR, "монотонный переход merge -> repair")


## 11, 13: remove_boxes завершает обучение; finished необратим обычными
## событиями; чужой ремонт шаг repair не завершает; ремонт, выполненный
## раньше подсказки (с любого активного шага), завершает обучение.
func _test_service_repair_and_finish() -> void:
        _current = "stage7_service_repair"
        var t := TutorialService.new()
        check(t.notify_generator_used("workshop_box"), "подготовка: merge")
        check(t.notify_merge_completed(), "подготовка: order")
        check(t.notify_order_completed("story_01"), "подготовка: repair")
        # чужой ремонт не завершает шаг repair
        check(t.notify_repair_completed("clean_floor") == false, "чужой ремонт не завершает шаг repair")
        check(t.current_step() == TutorialService.STEP_REPAIR, "шаг repair остался после clean_floor")
        check(t.notify_repair_completed("remove_boxes"), "remove_boxes завершает обучение")
        check(t.is_finished() and not t.is_active(), "после remove_boxes обучение завершено")
        check(t.current_step() == TutorialService.STEP_FINISHED, "шаг finished после remove_boxes")
        # повторные события не меняют finished (никакой возврат в активное)
        check(t.notify_generator_used("workshop_box") == false, "generator после finished ничего не меняет")
        check(t.notify_merge_completed() == false, "merge после finished ничего не меняет")
        check(t.notify_order_completed("story_05") == false, "заказ после finished ничего не меняет")
        check(t.notify_repair_completed("remove_boxes") == false, "повторный ремонт после finished ничего не меняет")
        check(t.is_finished() and t.current_step() == TutorialService.STEP_FINISHED,
                "finished нельзя вернуть в активное состояние")
        # remove_boxes выполнен раньше подсказки (с шага generator): зачёт
        var t2 := TutorialService.new()
        check(t2.notify_repair_completed("remove_boxes"), "remove_boxes с шага generator завершает обучение")
        check(t2.is_finished(), "обучение завершено без повторного ремонта (без застревания)")


## 14: пропуск сразу устанавливает finished/skipped; повторный пропуск и
## события ничего не меняют; finished (пройденный) пропуском не «пере-пропускается».
func _test_service_skip() -> void:
        _current = "stage7_service_skip"
        var t := TutorialService.new()
        check(t.skip(), "первый пропуск изменяет состояние")
        check(t.is_finished(), "после пропуска обучение завершено")
        check(t.skipped, "пропуск отмечен skipped=true")
        check(t.current_step() == TutorialService.STEP_FINISHED, "шаг finished после пропуска")
        check(t.skip() == false, "повторный пропуск ничего не меняет")
        check(t.notify_generator_used("workshop_box") == false, "события после пропуска ничего не меняют")
        # пропущенное обучение синхронизацией не «оживает»
        check(t.synchronize_with_progress(false, false, 0, 0) == false, "синхронизация не возвращает пропущенное")
        check(t.is_finished() and t.skipped, "skipped сохраняется")
        # уже пройденное (не пропущенное) обучение: skip ничего не меняет
        var t2 := TutorialService.new()
        t2.synchronize_with_progress(true, true, 5, 5)
        check(t2.is_finished() and t2.skipped == false, "пройденное обучение не помечено skipped")
        check(t2.skip() == false, "skip для пройденного обучения ничего не меняет")
        check(t2.skipped == false, "skipped не появился у пройденного обучения")


## Учёт действий, выполненных раньше подсказки: синхронизация монотонно
## продвигает шаг и не откатывает назад; remove_boxes завершает обучение.
func _test_service_synchronize() -> void:
        _current = "stage7_service_sync"
        # чистый прогресс: ничего не меняет
        var t := TutorialService.new()
        check(t.synchronize_with_progress(false, false, 0, 0) == false, "синхронизация чистого профиля не меняет шаг")
        check(t.current_step() == TutorialService.STEP_GENERATOR, "новый профиль остаётся на generator")
        # использовался другой генератор (pantry) — подсказка merge
        check(t.synchronize_with_progress(false, false, 0, 4), "spawns>0 продвигает на merge")
        check(t.current_step() == TutorialService.STEP_MERGE, "после spawns шаг merge")
        # слияния уже были — шаг order (даже без статистики spawns)
        var t2 := TutorialService.new()
        check(t2.synchronize_with_progress(false, false, 7, 0), "merges>0 продвигает на order")
        check(t2.current_step() == TutorialService.STEP_ORDER, "после merges шаг order")
        # выполнен сюжетный заказ — шаг repair (генератор и order освоены)
        var t3 := TutorialService.new()
        check(t3.synchronize_with_progress(false, true, 0, 0), "story-заказ продвигает на repair")
        check(t3.current_step() == TutorialService.STEP_REPAIR, "после story-заказа шаг repair")
        # синхронизация не откатывает назад при меньшем прогрессе
        check(t3.synchronize_with_progress(false, false, 0, 0) == false, "меньший прогресс не откатывает шаг")
        check(t3.current_step() == TutorialService.STEP_REPAIR, "шаг repair сохраняется")
        # remove_boxes выполнен — обучение завершено (даже из generator)
        var t4 := TutorialService.new()
        check(t4.synchronize_with_progress(true, true, 3, 9), "remove_boxes завершает обучение")
        check(t4.is_finished() and t4.current_step() == TutorialService.STEP_FINISHED,
                "после remove_boxes шаг finished")
        # finished не активируется меньшим прогрессом
        check(t4.synchronize_with_progress(false, false, 0, 0) == false, "finished не сбрасывается")
        check(t4.is_finished(), "обучение остаётся завершённым")


## Сериализация: новый блок, round-trip шага, старые форматы, повреждённые
## данные (26, 27 на уровне сервиса).
func _test_service_serialization() -> void:
        _current = "stage7_service_serialization"
        var t := TutorialService.new()
        var d := t.to_dict()
        check(String(d.get("step", "")) == "generator" and bool(d.get("finished")) == false \
                        and bool(d.get("skipped")) == false, "новый блок: generator/не завершено/не пропущено")
        check(not d.has("legacy"), "legacy отсутствует у нового блока")
        # round-trip текущего шага
        t.notify_generator_used("workshop_box")
        var d2 := t.to_dict()
        var t2 := TutorialService.new()
        check(t2.apply_dict(d2), "apply_dict валидного блока")
        check(t2.current_step() == TutorialService.STEP_MERGE and t2.is_active(),
                "round-trip: шаг merge восстановлен")
        # старый формат этапов 1–5: {"finished": true} — завершённое состояние
        var t3 := TutorialService.new()
        check(t3.apply_dict({"finished": true}), "старый блок finished=true применён")
        check(t3.is_finished() and t3.skipped == false \
                        and t3.current_step() == TutorialService.STEP_FINISHED,
                "старое finished=true: завершено, не пропущено, шаг finished")
        # старый формат: {"finished": false} — актуальный шаг после синхронизации
        var t4 := TutorialService.new()
        check(t4.apply_dict({"finished": false}), "старый блок finished=false применён")
        check(t4.is_active() and t4.current_step() == TutorialService.STEP_GENERATOR,
                "старое finished=false: активное обучение")
        t4.synchronize_with_progress(false, true, 0, 0)
        check(t4.current_step() == TutorialService.STEP_REPAIR, "старое finished=false синхронизируется с прогрессом")
        # skipped=true при finished=false — пропущенное считается завершённым
        var t5 := TutorialService.new()
        check(t5.apply_dict({"finished": false, "skipped": true}), "блок skipped=true применён")
        check(t5.is_finished() and t5.skipped, "skipped=true означает завершённое обучение")
        # повреждённый/неизвестный step не вызывает падение
        var t6 := TutorialService.new()
        check(t6.apply_dict({"finished": false, "step": "nonsense"}), "повреждённый step применён без падения")
        check(t6.current_step() == TutorialService.STEP_GENERATOR, "неизвестный step заменён безопасным")
        var t7 := TutorialService.new()
        t7.apply_dict({"finished": true, "step": "nonsense"})
        check(t7.is_finished() and t7.current_step() == TutorialService.STEP_FINISHED,
                "неизвестный step при finished=true -> finished")
        var t8 := TutorialService.new()
        t8.apply_dict({"finished": false, "step": 12345})
        check(t8.current_step() == TutorialService.STEP_GENERATOR, "step не-строка безопасно заменён")
        # блок целиком повреждён: обучение нового профиля, false
        var t9 := TutorialService.new()
        check(t9.apply_dict("garbage") == false, "не-словарь отклонён (false)")
        check(t9.is_active() and t9.current_step() == TutorialService.STEP_GENERATOR,
                "после повреждённого блока — обучение нового профиля")
        # неизвестные поля блока уходят в legacy
        var t10 := TutorialService.new()
        check(t10.apply_dict({"finished": false, "hint_seen": true, "legacy": {"a": 1}}),
                "блок с неизвестными полями применён")
        check(bool(t10.legacy.get("hint_seen", false)) == true,
                "неизвестное поле hint_seen в legacy")
        check(int(t10.legacy.get("a", 0)) == 1, "старая legacy-часть перенесена")
        var d10 := t10.to_dict()
        check(d10.has("legacy") and (d10["legacy"] as Dictionary).size() == 2,
                "legacy попадает в сериализацию только при наличии данных")


# ---------------------------------------------------------------- GameState (1-20, 37)

## 1, 4-5, 7-11, 13, 19: полный проход обучения на изолированном GameState:
## ровно один tutorial_changed на фактический переход, ревизия растёт
## только на переход, валюты не меняются, finished необратим.
func _test_state_transitions_and_signals() -> void:
        _current = "stage7_state_transitions"
        var gs := _stage7_state("trans")
        var sig := _signal_counter(gs, "tutorial_changed")
        # 1: новый профиль начинается с generator
        check(gs.get_tutorial_step() == "generator", "GameState: новый профиль на шаге generator")
        check(gs.is_tutorial_active(), "GameState: обучение активно")
        check(gs.tutorial.skipped == false, "новый профиль не пропущен")
        var rev0: int = gs.revision
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        # 4: workshop_box завершает generator: один сигнал, одна ревизия (19)
        gs.try_use_generator("workshop_box")
        check(int(sig["n"]) == 1, "переход generator->merge: ровно один tutorial_changed")
        check(gs.get_tutorial_step() == "merge", "GameState: после workshop_box шаг merge (5)")
        check(gs.revision == rev0 + 1, "переход сохранён ровно одной ревизией")
        # 37: переход обучения сам ничего не начисляет
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 and int(gs.player.stars) == stars0,
                "переход generator->merge не начисляет валюты (37)")
        # pantry: без перехода (6)
        gs.try_use_generator("pantry")
        check(int(sig["n"]) == 1, "pantry не создаёт перехода")
        check(gs.revision == rev0 + 1, "pantry не создаёт сохранения")
        check(gs.get_tutorial_step() == "merge", "pantry не ломает текущий шаг")
        check(int(gs.player.coins) == coins0 and int(gs.player.stars) == stars0,
                "pantry без перехода не начисляет валюты")
        # 7: слияние любой пары завершает merge
        var cells: Array = _place_items(gs, "sewing_01", 2)
        MergeService.merge(gs.board, gs.registry, cells[0], cells[1])
        check(int(sig["n"]) == 2, "переход merge->order: ровно один tutorial_changed")
        check(gs.get_tutorial_step() == "order", "GameState: после слияния шаг order (8)")
        check(gs.revision == rev0 + 2, "второй переход — вторая ревизия")
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 and int(gs.player.stars) == stars0,
                "переход merge->order не начисляет валюты (37)")
        # повторное слияние: без сигнала
        var cells2: Array = _place_items(gs, "packing_01", 2, cells[1] + 1)
        MergeService.merge(gs.board, gs.registry, cells2[0], cells2[1])
        check(int(sig["n"]) == 2, "повторное слияние не создаёт перехода (18)")
        check(gs.get_tutorial_step() == "order", "шаг order не продвинут повторным слиянием")
        # 9: выполнение сюжетного заказа завершает order (награда — от заказа,
        # не от обучения)
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.EMPTY:
                        gs.board.place_item(ItemInstance.new("sewing_02"), i)
                        break
        var fr: Dictionary = gs.fulfill_order("story_01")
        check(bool(fr.ok), "story_01 выполнен штатно")
        check(int(sig["n"]) == 3, "переход order->repair: ровно один tutorial_changed")
        check(gs.get_tutorial_step() == "repair", "GameState: после заказа шаг repair (10)")
        # 11: remove_boxes завершает обучение (story_03 даёт звезду)
        _gs_complete_orders(gs, 3)
        check(int(gs.player.stars) == 1, "story_03 начислил ровно одну звезду штатно")
        var stars1: int = gs.player.stars
        var coins2: int = gs.player.coins
        var xp2: int = gs.player.xp
        var rr: Dictionary = gs.try_repair("remove_boxes")
        check(bool(rr.ok), "remove_boxes выполнен штатно")
        check(int(sig["n"]) == 4, "переход repair->finished: ровно один tutorial_changed")
        check(gs.tutorial.is_finished() and not gs.tutorial.skipped, "после remove_boxes обучение завершено")
        check(gs.get_tutorial_step() == "finished", "GameState: шаг finished")
        # 37: ремонт-переход не начисляет валюты (звезда списана ремонтом)
        check(int(gs.player.coins) == coins2 and int(gs.player.xp) == xp2,
                "переход repair->finished не начисляет монеты и опыт (37)")
        check(int(gs.player.stars) == stars1 - 1, "звезда списана только самим ремонтом")
        # 13: повторные события не меняют finished (без сигналов и ревизий)
        var rev1: int = gs.revision
        gs.try_use_generator("workshop_box")
        gs.skip_tutorial()
        gs.try_repair("remove_boxes")
        check(int(sig["n"]) == 4, "после finished событий-переходов нет")
        check(gs.revision == rev1, "после finished ревизия от обучения не растёт")
        check(gs.tutorial.is_finished() and gs.tutorial.skipped == false,
                "finished сохраняется, skipped не появился")
        # валюты изменились только штатными наградами заказов (не обучением)
        check(int(gs.player.coins) > coins0, "монеты изменились только наградами заказов")
        _drop_state(gs)


## 20: повторные неактуальные события не создают ни сохранений, ни ревизий.
## Единственный переход — пропуск; слияние и генератор после завершения
## обучения ничего не пишут (слияние на активном generator засчитывается
## — это покрыто stage7.1-тестами GameState).
func _test_state_irrelevant_events_no_save() -> void:
        _current = "stage7_state_no_save"
        var gs := _stage7_state("nosave")
        var sig := _signal_counter(gs, "tutorial_changed")
        var rev0: int = gs.revision
        var saves0: int = gs.stats.total_saves
        # единственный переход: пропуск на шаге generator
        gs.skip_tutorial()
        var skipped_saves: int = gs.stats.total_saves
        check(gs.tutorial.is_finished(), "пропуск на шаге generator завершает обучение")
        # серия неактуальных событий после завершения: ничего не пишут
        gs.try_use_generator("pantry")
        gs.try_use_generator("pantry")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        MergeService.merge(gs.board, gs.registry, cells[0], cells[1])
        gs.skip_tutorial()
        gs.try_repair("remove_boxes")
        check(int(sig["n"]) == 1, "только переход от пропуска создал сигнал")
        check(gs.revision == rev0 + 1, "ровно одна ревизия за переход (пропуск)")
        check(gs.stats.total_saves == skipped_saves, "повторные события не создают сохранений")
        check(gs.stats.total_saves == saves0 + 1, "одно сохранение на один переход")
        _drop_state(gs)


## 14, 15: пропуск не меняет поле, заказы, комнату, инвентарь и валюты.
func _test_state_skip_preserves_progress() -> void:
        _current = "stage7_state_skip_progress"
        var gs := _stage7_state("skippreserve")
        # прогресс: генератор, слияние, инвентарь
        gs.try_use_generator("workshop_box")
        var cells: Array = _place_items(gs, "sewing_01", 3)
        var mv: Dictionary = gs.move_board_item_to_inventory(cells[2], 0)
        check(bool(mv.ok), "подготовка: предмет в инвентаре")
        var board_before: Array = gs.board.to_dict()
        var orders_before: int = gs.orders.completed_count()
        var room_before: int = gs.room.completed_count()
        var inv_before: int = gs.get_inventory_used_count()
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        var rev0: int = gs.revision
        gs.skip_tutorial()
        check(gs.tutorial.is_finished() and gs.tutorial.skipped, "пропуск завершает обучение (14)")
        check(gs.revision == rev0 + 1, "пропуск — ровно одна ревизия")
        check(gs.board.to_dict() == board_before, "пропуск не меняет поле (15)")
        check(gs.orders.completed_count() == orders_before, "пропуск не выполняет заказы (15)")
        check(gs.room.completed_count() == room_before, "пропуск не выполняет ремонты (15)")
        check(gs.get_inventory_used_count() == inv_before, "пропуск не трогает инвентарь (15)")
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 and int(gs.player.stars) == stars0,
                "пропуск не меняет валюты (15)")
        check(gs.get_tutorial_step() == "finished", "шаг finished после пропуска")
        _drop_state(gs)


# ---------------------------------------------------------------- сохранение (16, 17, 28)

## 16, 17: текущий шаг и пропуск сохраняются; перезапуск (загрузка) не
## возвращает обучение и не сбрасывает прогресс.
func _test_save_load_step_and_skip() -> void:
        _current = "stage7_save_load"
        # текущий шаг merge переживает save/load
        var gs := _stage7_state("saveload")
        gs.try_use_generator("workshop_box")
        check(gs.get_tutorial_step() == "merge", "подготовка: шаг merge")
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(gs2.is_new_game == false, "профиль загрузился (не новый)")
        check(gs2.get_tutorial_step() == "merge", "текущий шаг merge восстановлен после save/load (17)")
        check(gs2.is_tutorial_active(), "обучение активно после перезапуска")
        check(gs2.tutorial.skipped == false, "skipped не появился после перезапуска")
        _drop_state(gs2)

        # пропуск сохраняется после перезапуска
        var gs3 := _stage7_state("saveskip")
        gs3.try_use_generator("workshop_box")
        gs3.skip_tutorial()
        check(gs3.tutorial.is_finished() and gs3.tutorial.skipped, "пропуск выполнен")
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        _drop_state(gs3)
        var gs4 := _make_state(dir3)
        check(gs4.tutorial.is_finished() and gs4.tutorial.skipped,
                "пропуск сохраняется после перезапуска (16)")
        check(gs4.get_tutorial_step() == "finished", "шаг finished после перезапуска")
        check(gs4.is_tutorial_active() == false, "пропущенное обучение не активно")
        # повторные события после перезапуска ничего не меняют
        gs4.try_use_generator("workshop_box")
        check(gs4.tutorial.is_finished() and gs4.tutorial.skipped, "пропуск не сбрасывается событиями")
        var f: Dictionary = _read_json(_platform_for(dir3), SaveService.FILE_MAIN)
        var tb: Dictionary = f.get("tutorial", {})
        check(bool(tb.get("finished", false)) and bool(tb.get("skipped", false)) \
                        and str(tb.get("step", "")) == "finished",
                "файл хранит {finished:true, skipped:true, step:finished}")
        _drop_state(gs4)


## 28: восстановление из backup и temp сохраняет состояние обучения.
func _test_backup_and_temp_restore_tutorial() -> void:
        _current = "stage7_backup_temp"
        # backup: main повреждён — шаг восстанавливается из backup
        var gs := _stage7_state("backup")
        _advance_to_order(gs)
        check(gs.get_tutorial_step() == "order", "подготовка: шаг order")
        gs.save_now()
        var dir: String = gs.test_save_dir
        var p := _platform_for(dir)
        check(_write_json(p, SaveService.FILE_MAIN, {"garbage": "broken"}), "main испорчен")
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(gs2.get_tutorial_step() == "order", "backup восстановил шаг order (28)")
        check(gs2.is_tutorial_active(), "обучение активно после восстановления из backup")
        _drop_state(gs2)

        # temp: main и backup нечитаемы — шаг восстанавливается из temp
        var gs3 := _stage7_state("temp")
        _advance_to_repair(gs3)
        check(gs3.get_tutorial_step() == "repair", "подготовка: шаг repair")
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        var p3 := _platform_for(dir3)
        check(p3.copy_save_file(SaveService.FILE_MAIN, SaveService.FILE_TEMP), "temp создан из main")
        check(p3.write_save_file(SaveService.FILE_MAIN, "not json at all {"), "main повреждён (текст)")
        check(_write_json(p3, SaveService.FILE_BACKUP, {"bad": 1}), "backup повреждён (структура)")
        _drop_state(gs3)
        var gs4 := _make_state(dir3)
        check(gs4.get_tutorial_step() == "repair", "temp восстановил шаг repair (28)")
        check(gs4.is_tutorial_active(), "обучение активно после восстановления из temp")
        _drop_state(gs4)


# ---------------------------------------------------------------- миграции (21-27)

## 25: профили v1–v5 мигрируют в v6; 21: старое finished=true остаётся
## завершённым; 22-24: старое finished=false синхронизируется с прогрессом.
func _test_migrations_to_v6() -> void:
        _current = "stage7_migrations_v6"
        # --- v1 (профиль первого этапа)
        _dir_counter += 1
        var dir_v1 := "user://stage7_migv1_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var p1 := _platform_for(dir_v1)
        p1.delete_save_file(SaveService.FILE_MAIN)
        p1.delete_save_file(SaveService.FILE_BACKUP)
        p1.delete_save_file(SaveService.FILE_TEMP)
        check(_write_json(p1, SaveService.FILE_MAIN, _make_v1_save()), "v1-сохранение записано")
        var g1 := _make_state(dir_v1)
        check(bool(g1.migrated_from_v1), "v1: профиль мигрирован")
        check(g1.get_tutorial_step() == "finished", "v1: старое finished=true -> finished")
        check(g1.tutorial.is_finished() and g1.tutorial.skipped == false,
                "v1: завершённое обучение сохранено, skipped не появился")
        check(g1.orders.is_completed("story_01"), "v1: заказы перенесены без изменений")
        _drop_state(g1)
        var f1: Dictionary = _read_json(p1, SaveService.FILE_MAIN)
        check(int(f1.get("meta", {}).get("schema_version", 0)) == 8, "v1 -> v8: файл в схеме 8")
        var tb1: Dictionary = f1.get("tutorial", {})
        check(bool(tb1.get("finished", false)) and str(tb1.get("step", "")) == "finished" \
                        and bool(tb1.get("skipped", false)) == false,
                "v1: блок tutorial в формате схемы 6")

        # --- v5 с finished=true (штатный завершённый профиль схемы 5)
        var fin := _make_finished_state("migv5fin")
        fin.save_now()
        var src_fin: String = fin.test_save_dir
        _drop_state(fin)
        _dir_counter += 1
        var dir_v5f := "user://stage7_migv5fin_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var p5f := _platform_for(dir_v5f)
        p5f.delete_save_file(SaveService.FILE_MAIN)
        p5f.delete_save_file(SaveService.FILE_BACKUP)
        p5f.delete_save_file(SaveService.FILE_TEMP)
        var v5f: Dictionary = _read_json(_platform_for(src_fin), SaveService.FILE_MAIN)
        v5f["meta"]["schema_version"] = 5
        v5f["meta"]["app_version"] = "0.6.0"
        v5f["tutorial"] = {"finished": true}
        check(_write_json(p5f, SaveService.FILE_MAIN, v5f), "v5-сохранение (finished=true) записано")
        var g5f := _make_state(dir_v5f)
        check(g5f.get_tutorial_step() == "finished", "v5 finished=true: шаг finished (21)")
        check(g5f.tutorial.is_finished() and g5f.tutorial.skipped == false,
                "v5 finished=true: завершено, не пропущено")
        check(g5f.room.is_finished(), "v5 finished=true: остальной прогресс не тронут")
        check(g5f.get_inventory_capacity() == 3, "v5 finished=true: инвентарь не повреждён")
        _drop_state(g5f)
        check(int(_read_json(p5f, SaveService.FILE_MAIN).get("meta", {}).get("schema_version", 0)) == 8,
                "v5 -> v8: файл в схеме 8")

        # --- v5 с finished=false и выполненным story_01: шаг repair после
        # синхронизации (заказ не требуется выполнять повторно)
        var src := _stage7_state("migv5src")
        _gs_complete_orders(src, 1)
        check(src.orders.is_completed("story_01"), "подготовка: story_01 выполнен")
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        _dir_counter += 1
        var dir_v5o := "user://stage7_migv5ord_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var p5o := _platform_for(dir_v5o)
        p5o.delete_save_file(SaveService.FILE_MAIN)
        p5o.delete_save_file(SaveService.FILE_BACKUP)
        p5o.delete_save_file(SaveService.FILE_TEMP)
        var v5o: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        v5o["meta"]["schema_version"] = 5
        v5o["meta"]["app_version"] = "0.6.0"
        v5o["tutorial"] = {"finished": false}
        check(_write_json(p5o, SaveService.FILE_MAIN, v5o), "v5-сохранение (finished=false) записано")
        var g5o := _make_state(dir_v5o)
        check(g5o.get_tutorial_step() == "repair", "v5 finished=false + story_01: шаг repair (22, 24)")
        check(g5o.is_tutorial_active(), "v5 finished=false: обучение активно на актуальном шаге")
        check(g5o.orders.is_completed("story_01"), "v5: выполненный заказ не сброшен")
        _drop_state(g5o)

        # --- v5 с remove_boxes: автоматически finished=true
        var src2 := _stage7_state("migv5rep")
        _gs_complete_orders(src2, 3)
        var rr: Dictionary = src2.try_repair("remove_boxes")
        check(bool(rr.ok), "подготовка: remove_boxes выполнен")
        src2.save_now()
        var src2_dir: String = src2.test_save_dir
        _drop_state(src2)
        _dir_counter += 1
        var dir_v5r := "user://stage7_migv5rep_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var p5r := _platform_for(dir_v5r)
        p5r.delete_save_file(SaveService.FILE_MAIN)
        p5r.delete_save_file(SaveService.FILE_BACKUP)
        p5r.delete_save_file(SaveService.FILE_TEMP)
        var v5r: Dictionary = _read_json(_platform_for(src2_dir), SaveService.FILE_MAIN)
        v5r["meta"]["schema_version"] = 5
        v5r["meta"]["app_version"] = "0.6.0"
        v5r["tutorial"] = {"finished": false}
        check(_write_json(p5r, SaveService.FILE_MAIN, v5r), "v5-сохранение (remove_boxes) записано")
        var g5r := _make_state(dir_v5r)
        check(g5r.get_tutorial_step() == "finished", "v5 remove_boxes: автоматически finished (23)")
        check(g5r.tutorial.is_finished(), "v5 remove_boxes: обучение завершено без повторного ремонта")
        check(g5r.room.is_repair_completed("remove_boxes"), "remove_boxes не выполнялся повторно")
        _drop_state(g5r)

        # --- v6-профиль: миграция не требуется, шаг сохраняется
        var g6 := _stage7_state("migv6clean")
        g6.try_use_generator("workshop_box")
        g6.save_now()
        var dir6: String = g6.test_save_dir
        _drop_state(g6)
        var g6b := _make_state(dir6)
        check(g6b.get_tutorial_step() == "merge", "v6: шаг merge восстановлен без миграции")
        check(int(_read_json(_platform_for(dir6), SaveService.FILE_MAIN)
                        .get("meta", {}).get("schema_version", 0)) == 8, "v6: файл мигрирует в схему 7")
        _drop_state(g6b)


## 26, 27: неизвестные поля блока tutorial сохраняются в legacy;
## повреждённый блок и неизвестный step обрабатываются без падения.
func _test_migration_tutorial_legacy_and_corrupt() -> void:
        _current = "stage7_mig_legacy"
        var src := _stage7_state("legacysrc")
        src.save_now()
        var src_dir: String = src.test_save_dir
        _drop_state(src)
        _dir_counter += 1
        var dir := "user://stage7_miglegacy_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var v5: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        v5["meta"]["schema_version"] = 5
        v5["meta"]["app_version"] = "0.6.0"
        # старый блок с неизвестными полями и готовой legacy-частью
        v5["tutorial"] = {"finished": false, "hint_seen": true, "legacy": {"old": 7}}
        check(_write_json(p, SaveService.FILE_MAIN, v5), "v5-сохранение с неизвестными полями записано")
        var gs := _make_state(dir)
        check((gs.tutorial.legacy as Dictionary).has("hint_seen"), "неизвестное поле hint_seen в legacy (26)")
        check(int(gs.tutorial.legacy.get("old", 0)) == 7, "старая legacy-часть перенесена (26)")
        check(gs.is_tutorial_active(), "обучение активно (finished=false)")
        gs.save_now()
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var tb: Dictionary = saved.get("tutorial", {})
        check((tb.get("legacy", {}) as Dictionary).has("hint_seen"), "legacy пережил save/load (26)")
        check(int((tb.get("legacy", {}) as Dictionary).get("old", 0)) == 7, "вложенная legacy пережила save/load")
        _drop_state(gs)

        # повреждённый блок tutorial (строка вместо словаря)
        _dir_counter += 1
        var dir2 := "user://stage7_migcorrupt_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var p2 := _platform_for(dir2)
        p2.delete_save_file(SaveService.FILE_MAIN)
        p2.delete_save_file(SaveService.FILE_BACKUP)
        p2.delete_save_file(SaveService.FILE_TEMP)
        var v5c: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        v5c["meta"]["schema_version"] = 5
        v5c["meta"]["app_version"] = "0.6.0"
        v5c["tutorial"] = "corrupted_block"
        check(_write_json(p2, SaveService.FILE_MAIN, v5c), "v5-сохранение с повреждённым блоком записано")
        var gs2 := _make_state(dir2)
        check(gs2.get_tutorial_step() == "generator", "повреждённый блок: безопасный шаг generator (27)")
        check(gs2.is_tutorial_active(), "повреждённый блок: обучение нового профиля")
        check(gs2.orders.completed_count() == 0, "повреждённый блок: остальной профиль не тронут")
        _drop_state(gs2)


## Синхронизация при загрузке v6-профиля: шаг рассинхронизирован вручную —
## загрузка приводит его к фактическому прогрессу (порядок действий игрока
## не важен; застревание невозможно).
func _test_sync_on_load_progress() -> void:
        _current = "stage7_sync_on_load"
        # профиль с выполненным story_01, но обучением на generator
        var src := _stage7_state("syncsrc")
        _gs_complete_orders(src, 1)
        src.tutorial.apply_dict({"finished": false, "skipped": false, "step": "generator"})
        src.save_now()
        var dir: String = src.test_save_dir
        _drop_state(src)
        var gs := _make_state(dir)
        check(gs.get_tutorial_step() == "repair",
                "рассинхронизированный шаг исправлен при загрузке (story_01 -> repair)")
        check(gs.orders.is_completed("story_01"), "заказы не сброшены при синхронизации")
        _drop_state(gs)

        # профиль с слияниями (статистика), но обучением на generator
        var src2 := _stage7_state("syncmerge")
        _advance_to_order(src2)
        src2.tutorial.apply_dict({"finished": false, "skipped": false, "step": "generator"})
        src2.save_now()
        var dir2: String = src2.test_save_dir
        _drop_state(src2)
        var gs2 := _make_state(dir2)
        check(gs2.get_tutorial_step() == "order", "слияния засчитаны при загрузке (merges -> order)")
        check(int(gs2.stats.merges_done) > 0, "статистика слияний сохранена")
        _drop_state(gs2)


# ---------------------------------------------------------------- сброс и баланс (29, 35-37)

## 29: new_game сбрасывает обучение к начальному состоянию.
func _test_new_game_resets_tutorial() -> void:
        _current = "stage7_new_game_reset"
        var gs := _stage7_state("reset")
        _advance_to_order(gs)
        check(gs.get_tutorial_step() == "order", "подготовка: шаг order")
        gs.skip_tutorial()
        check(gs.tutorial.is_finished() and gs.tutorial.skipped, "подготовка: пропущено")
        gs.new_game()
        check(gs.get_tutorial_step() == "generator", "new_game: обучение с generator (29)")
        check(gs.tutorial.is_finished() == false and gs.tutorial.skipped == false,
                "new_game: finished/skipped сброшены (29)")
        check(gs.is_tutorial_active(), "new_game: обучение снова активно")
        # повторные переходы после сброса работают штатно
        gs.try_use_generator("workshop_box")
        check(gs.get_tutorial_step() == "merge", "после сброса переходы работают")
        _drop_state(gs)


## 35, 36: полный игровой путь при активном обучении по-прежнему даёт
## 6555 монет и 1529 опыта; 10 ремонтов стоят 10 звёзд.
func _test_balance_with_tutorial() -> void:
        _current = "stage7_balance"
        _dir_counter += 1
        var dir := "user://stage7_bal_%d" % (_dir_counter + STAGE7_DIR_BASE)
        var gs := _make_state(dir, true)
        check(gs.is_tutorial_active(), "обучение активно в начале полного пути")
        check(gs.get_tutorial_step() == "generator", "полный путь начинается с generator")
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs)
        check(gs.orders.completed_count() == 30, "30 заказов выполнены")
        check(gs.room.completed_count() == 10, "10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "полный путь: ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "полный путь: ровно 1529 опыта (%d)" % int(gs.player.xp))
        var star_cost := 0
        for def in gs.registry.repairs_in_order():
                star_cost += (def as RepairDefinition).star_cost
        check(star_cost == 10, "все 10 ремонтов стоят ровно 10 звёзд (%d)" % star_cost)
        check(int(gs.player.stars) == 0, "после пути звёзд осталось ровно 0")
        # обучение завершилось первым ремонтом и не было пропущено
        check(gs.tutorial.is_finished() and gs.tutorial.skipped == false,
                "обучение завершено первым ремонтом (не пропущено)")
        _drop_state(gs)


# ---------------------------------------------------------------- UI (2, 3, 12, 21, 30-34, 38)

## UI обучения: оверлей на новом профиле, ненавязчивость (без блокировки
## ввода), кнопка «Пропустить», подсветки без изменения геометрии,
## инвентарь и drag-and-drop при активной подсказке, скрытие после
## finished/skip. Логическая компоновка 720x1280 = нативные 405x720.
func _test_ui_tutorial() -> void:
        _current = "ui_tutorial_stage7"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var overlay: Control = ui.get("tutorial_overlay")
        check(overlay != null, "UI: оверлей обучения создан")
        if overlay == null:
                ui.get_parent().remove_child(ui)
                ui.free()
                return
        var overlay_ov: Control = overlay
        var hint_panel: Control = overlay.get("hint_panel")
        var hint_label: Label = overlay.get("hint_label")
        var skip_btn: Button = overlay.get("skip_button")
        var board: Control = ui.get("board_view")
        var hud: Object = ui.get("hud")
        var vis := _visible_rect(ui)

        # --- 2: оверлей виден на новом профиле, текст первого шага
        check(gs.get_tutorial_step() == "generator", "UI: новый профиль на шаге generator")
        check(overlay.is_visible_in_tree(), "UI: оверлей виден на новом профиле (2)")
        check(hint_panel.is_visible_in_tree(), "UI: панель подсказки видна")
        check(String(hint_label.text) == Loc.t("tutorial.generator.text"),
                "UI: текст шага generator")
        check(String((overlay.get("hint_title") as Label).text) == Loc.t("tutorial.generator.title"),
                "UI: заголовок «Создайте первый предмет»")
        # --- 33: панель и «Пропустить» целиком в окне; кнопка >= 48
        check(_rect_inside(hint_panel.get_global_rect(), vis), "UI: панель подсказки целиком в окне (33)")
        check(_rect_inside(skip_btn.get_global_rect(), vis), "UI: кнопка «Пропустить» целиком в окне (33)")
        check(skip_btn.size.y >= 48.0, "UI: «Пропустить» высотой %.0f >= 48 (33)" % skip_btn.size.y)
        check(String(skip_btn.text) == Loc.t("tutorial.skip"), "UI: кнопка подписана «Пропустить»")
        # панель не закрывает генератор (генератор в верхней части поля)
        var gen: int = gs.board.find_generator_index("workshop_box")
        var gen_rect := Rect2(
                (board as Control).get_global_rect().position + (board as Control).call("cell_position", gen),
                Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE))
        check(not hint_panel.get_global_rect().intersects(gen_rect),
                "UI: панель не закрывает клетку генератора")
        # --- 34: подсветка не меняет геометрию
        var board_rect0: Rect2 = (board as Control).get_global_rect()
        var orders_rect0: Rect2 = (ui.get("orders_row") as Control).get_global_rect()
        check(int(board.get("tutorial_cell")) == gen, "UI: клетка генератора подсвечена (tutorial-стиль)")
        check(int(board.get("selected_cell")) == -1, "UI: подсветка обучения не смешана с выбором инвентаря")
        overlay_ov.call("refresh", false, false, false)
        await _frames(2)
        check(_same_rect((board as Control).get_global_rect(), board_rect0),
                "UI: подсветка не меняет геометрию BoardView (34)")
        check(_same_rect((ui.get("orders_row") as Control).get_global_rect(), orders_rect0),
                "UI: подсветка не меняет геометрию карточек заказов (34)")

        # --- 3: подсказка не блокирует нажатие на генератор
        check(overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "UI: корень оверлея IGNORE")
        check(hint_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "UI: панель подсказки IGNORE")
        check((hint_label as Label).mouse_filter == Control.MOUSE_FILTER_IGNORE, "UI: текст подсказки IGNORE")
        var items_before: int = gs.board.count_items()
        board.call("_handle_press", gen)
        await _frames(2)
        check(gs.board.count_items() == items_before + 1,
                "UI: генератор сработал сквозь подсказку (3)")
        check(gs.get_tutorial_step() == "merge", "UI: использование генератора засчитано (merge)")
        check(String(hint_label.text) == Loc.t("tutorial.merge.text"), "UI: текст шага merge")

        # --- 31: drag-and-drop-слияние при активной подсказке
        var pair: Array = _place_items(gs, "packing_01", 2)
        var drag_obj: Object = board.get("drag")
        check(bool(drag_obj.call("begin", pair[0])), "drag: жест начат при активной подсказке")
        drag_obj.call("update_hover", pair[1])
        drag_obj.call("end")
        await _frames(2)
        check(gs.get_tutorial_step() == "order", "UI: drag-and-drop-слияние завершило merge (31)")
        check(int(board.get("selection_mode")) == 0, "UI: drag работает без режима выбора")

        # --- 30: инвентарь работает при активном обучении
        var inv_btn: Button = hud.get("inventory_button")
        ui.get("bottom_buttons")[2].pressed.emit()
        await _frames(2)
        check(bool(ui.get("inventory_open")), "UI: панель инвентаря открыта при активном обучении")
        check(hint_panel.is_visible_in_tree() == false,
                "UI: подсказка скрыта при открытом инвентаре — слоты не перекрыты (30)")
        var item_cell := -1
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        item_cell = i
                        break
        var mv: Dictionary = gs.move_board_item_to_inventory(item_cell, 0)
        check(bool(mv.ok), "UI: перенос в инвентарь работает при активном обучении (30)")
        check(gs.get_inventory_used_count() == 1, "UI: инвентарь 1/3")
        inv_btn.pressed.emit()
        await _frames(2)
        check(hint_panel.is_visible_in_tree(), "UI: подсказка вернулась после закрытия инвентаря")

        # --- 32, 34: комната сохраняет компоновку при подсказке repair
        _gs_complete_orders(gs, 3)
        gs.call("synchronize_tutorial")
        await _frames(2)
        check(gs.get_tutorial_step() == "repair", "UI: шаг repair после story_01..story_03")
        var star_ok: bool = int(gs.player.stars) >= 1
        ui.call("show_room", true)
        await _frames(3)
        var room_screen: Control = ui.get("room_screen")
        var card: Control = room_screen.get("card")
        var card_rect0: Rect2 = card.get_global_rect()
        check(room_screen.is_visible_in_tree(), "UI: экран комнаты открыт")
        overlay_ov.call("refresh", true, false, false)
        await _frames(2)
        check(bool(room_screen.get("tutorial_marked")), "UI: кнопка ремонта подсвечена в комнате")
        check(_same_rect(card.get_global_rect(), card_rect0),
                "UI: подсветка не меняет геометрию карточки ремонта (34)")
        check(_rect_inside(hint_panel.get_global_rect(), vis),
                "UI: панель в комнате целиком в окне (33)")
        check(not hint_panel.get_global_rect().intersects(card.get_global_rect()),
                "UI: панель не закрывает карточку ремонта")
        var repair_btn: Button = room_screen.get("repair_button")
        check(_rect_inside(repair_btn.get_global_rect(), vis), "UI: кнопка ремонта целиком в окне")
        # на поле подсказка ведёт в мастерскую (звезда уже есть)
        ui.call("show_room", false)
        await _frames(2)
        overlay_ov.call("refresh", false, false, false)
        if star_ok:
                check(String(hint_label.text) == Loc.t("tutorial.repair.go"),
                        "UI: подсказка ведёт в мастерскую (звезда есть)")
                check(bool(hud.get("tutorial_marked")), "UI: кнопка «Мастерская» подсвечена на поле")

        # --- 12, 11: remove_boxes завершает обучение — оверлей скрыт
        var rr: Dictionary = gs.try_repair("remove_boxes")
        check(bool(rr.ok), "UI: remove_boxes выполнен штатно (11)")
        await _frames(3)
        check(gs.tutorial.is_finished(), "UI: обучение завершено после ремонта")
        check(overlay.is_visible_in_tree() == false, "UI: оверлей полностью скрыт (12)")
        check(hint_panel.is_visible_in_tree() == false, "UI: панель подсказки скрыта (12)")
        check(int(board.get("tutorial_cell")) == -1, "UI: подсветка поля снята (12)")
        check(bool(room_screen.get("tutorial_marked")) == false, "UI: подсветка комнаты снята (12)")
        check(bool(hud.get("tutorial_marked")) == false, "UI: подсветка «Мастерская» снята (12)")

        # --- 21, 14, 15: старый профиль finished=true и пропуск через кнопку
        _fresh_profile(gs)
        await _frames(2)
        # штатный путь старого профиля: v5-сохранение с finished=true
        # загружается полный штатной загрузкой (миграция v5 -> v6 + game_reset)
        gs.save_now()
        var old_save: Dictionary = JSON.parse_string(
                gs.platform.read_save_file(SaveService.FILE_MAIN))
        old_save["meta"]["schema_version"] = 5
        old_save["meta"]["app_version"] = "0.6.0"
        old_save["tutorial"] = {"finished": true}
        check(gs.platform.write_save_file(SaveService.FILE_MAIN, JSON.stringify(old_save)),
                "UI: v5-сохранение (finished=true) записано")
        gs.load_game()
        await _frames(3)
        check(gs.tutorial.is_finished() and gs.tutorial.skipped == false,
                "UI: старый профиль finished=true не активирует обучение (21)")
        check(overlay.is_visible_in_tree() == false, "UI: оверлей скрыт для finished=true (21)")
        _fresh_profile(gs)
        await _frames(2)
        check(overlay.is_visible_in_tree(), "UI: свежий профиль снова показывает подсказку")
        var board_before: Array = gs.board.to_dict()
        var coins0: int = gs.player.coins
        var stars0: int = gs.player.stars
        skip_btn.pressed.emit()
        await _frames(2)
        check(gs.tutorial.is_finished() and gs.tutorial.skipped, "UI: «Пропустить» завершает обучение (14)")
        check(gs.board.to_dict() == board_before, "UI: «Пропустить» не меняет поле (15)")
        check(int(gs.player.coins) == coins0 and int(gs.player.stars) == stars0,
                "UI: «Пропустить» не меняет валюты (15)")
        check(overlay.is_visible_in_tree() == false, "UI: оверлей скрыт после пропуска")

        # --- 38: прежние demo-действия с чистого профиля работают с оверлеем
        _fresh_profile(gs)
        await _frames(2)
        check(gs.get_tutorial_step() == "generator", "UI: чистый профиль — шаг generator")
        for _i in range(5):
                gs.try_use_generator("workshop_box")
        for _i in range(3):
                gs.try_use_generator("pantry")
        await _frames(2)
        var moved := 0
        while moved < 2:
                var idx := _first_item_cell(gs)
                if idx == -1:
                        break
                var r: Dictionary = gs.move_board_item_to_inventory(idx)
                if not bool(r.ok):
                        break
                moved += 1
        check(moved == 2, "UI: demo-перенос двух предметов в инвентарь работает (38)")
        check(overlay != null, "UI: оверлей пережил demo-последовательность")

        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- demo (39, 40)

## 39, 40: demo-сценарий обучения начинается с чистого профиля и не
## наследует finished/skipped от прошлого запуска; штатная
## последовательность demo 'finished' достигает завершения обучения.
func _test_demo_tutorial() -> void:
        _current = "stage7_demo_tutorial"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        # «грязный» профиль: пропущенное обучение + посторонний прогресс
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        gs.economy.grant(777, 77, 3)
        gs.save_now()
        check(gs.tutorial.is_finished() and gs.tutorial.skipped, "грязный профиль: обучение пропущено")

        # demo-запуск: чистый профиль (как _dev_fresh_profile в demo)
        ui.call("_dev_fresh_profile")
        check(gs.get_tutorial_step() == "generator", "demo: чистый профиль начинается с generator (39)")
        check(gs.tutorial.is_finished() == false and gs.tutorial.skipped == false,
                "demo: finished/skipped не унаследованы (39)")
        check(gs.orders.completed_count() == 0 and gs.room.completed_count() == 0,
                "demo: прошлые заказы и ремонты не мешают")
        check(int(gs.player.coins) == 0 and int(gs.player.stars) == 0,
                "demo: валюты базовые (грязные 777 исчезли)")
        var overlay: Control = ui.get("tutorial_overlay")
        check(overlay != null and overlay.is_visible_in_tree(), "demo: оверлей виден после сброса")

        # повторный запуск: снова чистый (40)
        gs.try_use_generator("workshop_box")
        gs.skip_tutorial()
        gs.save_now()
        check(gs.tutorial.is_finished(), "перед повторным demo: обучение завершено")
        ui.call("_dev_fresh_profile")
        check(gs.get_tutorial_step() == "generator", "повторный demo: снова generator (40)")
        check(gs.tutorial.is_finished() == false and gs.tutorial.skipped == false,
                "повторный demo: finished/skipped не унаследованы (40)")

        # штатная последовательность demo 'finished': story_01..03 штатно +
        # синхронизация + remove_boxes через GameState.try_repair()
        _gs_complete_orders(gs, 3)
        gs.call("synchronize_tutorial")
        check(gs.get_tutorial_step() == "repair", "demo finished: шаг repair после story_01..03")
        var rr: Dictionary = gs.try_repair("remove_boxes")
        check(bool(rr.ok), "demo finished: remove_boxes выполнен через try_repair")
        check(gs.tutorial.is_finished() and gs.tutorial.skipped == false,
                "demo finished: обучение завершено штатно (не пропущено)")

        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()
