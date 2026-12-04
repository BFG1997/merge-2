extends "res://tests/test_stage7.gd"
## Автотесты корректировки 7.1: два дефекта обучения.
##
## Дефект 1 — слияние раньше подсказки:
##  - успешное слияние на шаге generator переводит обучение сразу на
##    order (ранее игнорировалось — закреплённый дефект); на шаге merge —
##    штатный переход на order; на order/repair/finished слияния ничего
##    не меняют; повторные слияния не продвигают order до repair;
##  - реальное слияние (BoardModel.place_item + MergeService.merge)
##    на шаге generator засчитывается штатной интеграцией GameState:
##    ровно один tutorial_changed и одна ревизия; последующий
##    workshop_box не требует повторного слияния;
##  - переход сохраняется и восстанавливается после save/load;
##  - прежние монотонные переходы сохранены: сюжетный заказ на
##    generator/merge/order -> repair, remove_boxes с любого активного
##    шага -> finished, повторные события не откатывают и не продвигают
##    обучение дальше.
##
## Дефект 2 — противоречивое сохранённое состояние:
##  - finished=false + step=finished — повреждённая комбинация
##    (обучение «активно», оверлей скрыт, обычные события не продвигают):
##    нормализуется в безопасный активный шаг generator, затем
##    выполняется уже существующая синхронизация с фактическим
##    прогрессом; состояние НЕ считается автоматически завершённым;
##  - без прогресса -> generator; генератор использован (spawns>0) ->
##    merge; слияния были (merges>0) -> order; выполнен сюжетный заказ
##    -> repair; выполнен remove_boxes -> finished=true, step=finished;
##  - валидные состояния схемы 6 не меняются: finished=true всегда
##    step=finished; skipped=true завершает обучение; неизвестный step
##    безопасен; оригинал повреждённого шага сохраняется в legacy.
##
## Повторные события не создают лишних ревизий и сохранений; обучение
## само ничего не начисляет и не выполняет действий за игрока.

const STAGE71_DIR_BASE := 95000


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–7, затем 7.1; await обязателен:
        # без него корутины UI-сценариев перемешиваются и портят состояние
        await super()
        await _run_stage7_1()


func _run_stage7_1() -> void:
        _header("этап 7.1: раннее слияние (модель TutorialService)")
        _test_71_service_merge_on_generator()
        _test_71_service_merge_other_steps()
        _header("этап 7.1: раннее слияние (GameState)")
        _test_71_state_early_merge_integration()
        _test_71_state_early_merge_save_load()
        _header("этап 7.1: противоречивое состояние (сервис)")
        _test_71_service_contradictory_normalize()
        _header("этап 7.1: противоречивое состояние (загрузка и синхронизация)")
        _test_71_load_contradictory_progress()
        _header("этап 7.1: противоречивое состояние (UI оверлей)")
        await _test_71_ui_contradictory_overlay()
        _header("этап 7.1: прежние правила и ревизии")
        _test_71_finished_true_and_valid_unchanged()
        _test_71_skip_and_monotonic()
        _test_71_no_extra_revisions()


## Изолированный GameState этапа 7.1.
func _stage71_state(label: String, clean := true) -> Node:
        _dir_counter += 1
        var dir := "user://stage71_%s_%d" % [label, _dir_counter + STAGE71_DIR_BASE]
        return _make_state(dir, clean)


## Записать противоречивый блок tutorial в сохранение профиля (после
## save_now): {"finished": false, "skipped": false, "step": "finished"}.
func _patch_contradictory(dir: String) -> bool:
        var p := _platform_for(dir)
        var f: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        if f.is_empty():
                return false
        f["tutorial"] = {"finished": false, "skipped": false, "step": "finished"}
        return _write_json(p, SaveService.FILE_MAIN, f)


# ---------------------------------------------------------------- дефект 1: модель

## 1: merge на шаге generator -> order; 2: merge на merge -> order;
## 4: повторный merge не переводит order в repair.
func _test_71_service_merge_on_generator() -> void:
        _current = "stage71_service_early_merge"
        # 1: слияние на шаге generator (раньше подсказки) засчитывается
        var t := TutorialService.new()
        check(t.current_step() == TutorialService.STEP_GENERATOR, "7.1: подготовка — шаг generator")
        check(t.notify_merge_completed(), "7.1 (1): слияние на шаге generator -> order")
        check(t.current_step() == TutorialService.STEP_ORDER, "7.1 (1): после раннего слияния шаг order")
        check(t.is_active() and not t.is_finished(), "7.1 (1): обучение продолжается (order)")
        # 2: штатное слияние на шаге merge -> order
        var t2 := TutorialService.new()
        check(t2.notify_generator_used("workshop_box"), "7.1: подготовка — шаг merge")
        check(t2.notify_merge_completed(), "7.1 (2): слияние на шаге merge -> order")
        check(t2.current_step() == TutorialService.STEP_ORDER, "7.1 (2): после слияния шаг order")
        # 4: повторное слияние не продвигает order до repair
        check(t2.notify_merge_completed() == false, "7.1 (4): повторное слияние не переводит order в repair")
        check(t2.current_step() == TutorialService.STEP_ORDER, "7.1 (4): шаг order сохраняется")
        check(t2.notify_merge_completed() == false, "7.1 (4): третье слияние тоже ничего не меняет")
        # workshop_box после раннего слияния ничего не меняет (шаг уже order)
        check(t.notify_generator_used("workshop_box") == false,
                "7.1: workshop_box после раннего слияния не меняет шаг")
        check(t.current_step() == TutorialService.STEP_ORDER,
                "7.1: шаг order остался после workshop_box")


## 3: merge на order/repair/finished (и после пропуска) не меняет состояние.
func _test_71_service_merge_other_steps() -> void:
        _current = "stage71_service_merge_other"
        # merge на шаге order (шаг достигнут сюжетным заказом)
        var t := TutorialService.new()
        check(t.notify_order_completed("story_01"), "7.1: подготовка — заказ с generator -> repair")
        check(t.current_step() == TutorialService.STEP_REPAIR, "7.1: монотонный переход generator -> repair сохранён")
        check(t.notify_merge_completed() == false, "7.1 (3): merge на шаге order не меняет состояние")
        check(t.current_step() == TutorialService.STEP_REPAIR, "7.1 (3): шаг repair остался")
        # merge на шаге repair
        check(t.notify_repair_completed("clean_floor") == false, "7.1: чужой ремонт по-прежнему игнорируется")
        check(t.notify_merge_completed() == false, "7.1 (3): merge на шаге repair не меняет состояние")
        check(t.current_step() == TutorialService.STEP_REPAIR, "7.1 (3): шаг repair сохраняется")
        # merge после finished
        var t2 := TutorialService.new()
        check(t2.notify_repair_completed("remove_boxes"), "7.1: подготовка — remove_boxes с generator -> finished")
        check(t2.is_finished(), "7.1: remove_boxes с любого активного шага завершает обучение")
        check(t2.notify_merge_completed() == false, "7.1 (3): merge после finished ничего не меняет")
        check(t2.is_finished() and t2.current_step() == TutorialService.STEP_FINISHED,
                "7.1 (3): finished необратим")
        # merge после пропуска
        var t3 := TutorialService.new()
        check(t3.skip(), "7.1: подготовка — пропуск")
        check(t3.notify_merge_completed() == false, "7.1 (3): merge после пропуска ничего не меняет")
        check(t3.skipped and t3.is_finished(), "7.1 (3): skipped сохраняется")


# ---------------------------------------------------------------- дефект 1: GameState

## Регрессионный сценарий задания 7.1 на штатной интеграции GameState:
## 5: реальное слияние (BoardModel + MergeService) на шаге generator
## засчитывается; 6: последующий workshop_box не требует повторного
## слияния; 7: один ранний merge — не более одного tutorial_changed.
func _test_71_state_early_merge_integration() -> void:
        _current = "stage71_state_early_merge"
        var gs := _stage71_state("earlymerge")
        var sig := _signal_counter(gs, "tutorial_changed")
        # 1-2: новый профиль, шаг generator; два sewing_01 через BoardModel
        check(gs.get_tutorial_step() == "generator", "7.1: новый профиль на шаге generator")
        var rev0: int = gs.revision
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        var cells: Array = _place_items(gs, "sewing_01", 2)
        check(cells.size() == 2, "7.1: пара sewing_01 размещена через BoardModel")
        # 3: слияние через MergeService
        var mr: Dictionary = MergeService.merge(gs.board, gs.registry, cells[0], cells[1])
        check(bool(mr.ok), "7.1: слияние выполнено через MergeService")
        # 4: ожидается шаг order
        check(gs.get_tutorial_step() == "order", "7.1 (5): реальное слияние на generator засчитано -> order")
        check(gs.is_tutorial_active(), "7.1: обучение активно на шаге order")
        # 7: ровно один tutorial_changed и одна ревизия на ранний merge
        check(int(sig["n"]) == 1, "7.1 (7): один ранний merge — ровно один tutorial_changed")
        check(gs.revision == rev0 + 1, "7.1 (7): одна ревизия на ранний merge")
        # обучение ничего не начисляет (37)
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 \
                        and int(gs.player.stars) == stars0,
                "7.1: ранний merge не начисляет валюты")
        # повторное слияние: без перехода
        var cells2: Array = _place_items(gs, "sewing_01", 2, cells[1] + 1)
        MergeService.merge(gs.board, gs.registry, cells2[0], cells2[1])
        check(int(sig["n"]) == 1, "7.1 (7): повторное слияние не создаёт tutorial_changed")
        check(gs.revision == rev0 + 1, "7.1 (7): повторное слияние не создаёт ревизию")
        check(gs.get_tutorial_step() == "order", "7.1: повторное слияние не продвигает шаг")
        # 5-6: workshop_box после раннего слияния — по-прежнему order
        gs.try_use_generator("workshop_box")
        check(gs.get_tutorial_step() == "order", "7.1 (6): workshop_box после раннего слияния — по-прежнему order")
        check(int(sig["n"]) == 1, "7.1 (6): workshop_box не создаёт перехода")
        # второе слияние для завершения merge не требуется: заказ завершает
        # шаг order монотонно (порядок действий игрока не важен)
        _gs_complete_orders(gs, 1)
        check(gs.get_tutorial_step() == "repair", "7.1: сюжетный заказ после раннего слияния -> repair")
        _drop_state(gs)


## 8: переход от раннего слияния сохраняется и восстанавливается
## после save/load.
func _test_71_state_early_merge_save_load() -> void:
        _current = "stage71_state_early_save"
        var gs := _stage71_state("earlysave")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        MergeService.merge(gs.board, gs.registry, cells[0], cells[1])
        check(gs.get_tutorial_step() == "order", "7.1: подготовка — ранний merge, шаг order")
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        var gs2 := _make_state(dir)
        check(gs2.is_new_game == false, "7.1: профиль загрузился (не новый)")
        check(gs2.get_tutorial_step() == "order", "7.1 (8): шаг order восстановлен после save/load")
        check(gs2.is_tutorial_active(), "7.1 (8): обучение активно после перезапуска")
        # после загрузки повторные слияния по-прежнему не продвигают дальше
        var sig := _signal_counter(gs2, "tutorial_changed")
        var cells2: Array = _place_items(gs2, "packing_01", 2)
        MergeService.merge(gs2.board, gs2.registry, cells2[0], cells2[1])
        check(int(sig["n"]) == 0, "7.1 (8): слияние после загрузки не создаёт перехода")
        check(gs2.get_tutorial_step() == "order", "7.1 (8): шаг order остался после перезапуска")
        _drop_state(gs2)


# ---------------------------------------------------------------- дефект 2: сервис

## 9-13 (уровень сервиса): противоречивая комбинация finished=false +
## step=finished нормализуется в generator и затем синхронизируется
## с фактическим прогрессом; состояние не считается завершённым.
func _test_71_service_contradictory_normalize() -> void:
        _current = "stage71_service_contradictory"
        # без прогресса: generator, обучение активно
        var t := TutorialService.new()
        check(t.apply_dict({"finished": false, "skipped": false, "step": "finished"}),
                "7.1: противоречивый блок применён без падения")
        check(t.is_active() and not t.is_finished(), "7.1 (9): повреждённая комбинация НЕ завершена")
        check(t.skipped == false, "7.1 (9): skipped не появился")
        check(t.current_step() == TutorialService.STEP_GENERATOR,
                "7.1 (9): нормализована в безопасный шаг generator")
        check(t.legacy.get("step", "") == "finished", "7.1: оригинал шага сохранён в legacy")
        check(t.synchronize_with_progress(false, false, 0, 0) == false,
                "7.1 (9): без прогресса шаг остаётся generator")
        check(t.current_step() == TutorialService.STEP_GENERATOR, "7.1 (9): шаг generator после синхронизации")
        # нормализация идемпотентна: повторное применение не дублирует legacy
        var d_norm := t.to_dict()
        check(bool(d_norm.get("finished")) == false \
                        and str(d_norm.get("step", "")) == "generator",
                "7.1: сериализация нормализованного блока корректна")
        check(t.apply_dict(d_norm), "7.1: нормализованный блок применяется повторно")
        check(t.current_step() == TutorialService.STEP_GENERATOR, "7.1: повторная нормализация идемпотентна")
        check((t.legacy as Dictionary).size() == 1, "7.1: legacy не дублируется при повторном применении")
        # 10: было использование генератора (spawns>0), нет слияний и заказов -> merge
        var t2 := TutorialService.new()
        t2.apply_dict({"finished": false, "skipped": false, "step": "finished"})
        check(t2.synchronize_with_progress(false, false, 0, 4), "7.1 (10): spawns>0 продвигает к merge")
        check(t2.current_step() == TutorialService.STEP_MERGE, "7.1 (10): повреждённая комбинация -> merge")
        # 11: были слияния (merges>0), нет сюжетных заказов -> order
        var t3 := TutorialService.new()
        t3.apply_dict({"finished": false, "skipped": false, "step": "finished"})
        check(t3.synchronize_with_progress(false, false, 7, 0), "7.1 (11): merges>0 продвигает к order")
        check(t3.current_step() == TutorialService.STEP_ORDER, "7.1 (11): повреждённая комбинация -> order")
        # 12: выполнен хотя бы один сюжетный заказ -> repair
        var t4 := TutorialService.new()
        t4.apply_dict({"finished": false, "skipped": false, "step": "finished"})
        check(t4.synchronize_with_progress(false, true, 0, 0), "7.1 (12): сюжетный заказ продвигает к repair")
        check(t4.current_step() == TutorialService.STEP_REPAIR, "7.1 (12): повреждённая комбинация -> repair")
        # 13: выполнен remove_boxes -> finished=true, step=finished
        var t5 := TutorialService.new()
        t5.apply_dict({"finished": false, "skipped": false, "step": "finished"})
        check(t5.synchronize_with_progress(true, true, 3, 9), "7.1 (13): remove_boxes завершает обучение")
        check(t5.is_finished() and t5.current_step() == TutorialService.STEP_FINISHED,
                "7.1 (13): после remove_boxes finished=true, step=finished")
        check(t5.skipped == false, "7.1 (13): завершение ремонтом не помечается skipped")
        # противоречивая комбинация при skipped=true остаётся завершённой
        # (skipped=true нельзя «оживить»): завершённое, шаг finished
        var t6 := TutorialService.new()
        check(t6.apply_dict({"finished": false, "skipped": true, "step": "finished"}),
                "7.1: skipped=true при step=finished применён")
        check(t6.is_finished() and t6.skipped, "7.1: пропущенное обучение остаётся завершённым")


# ---------------------------------------------------------------- дефект 2: загрузка

## 9-13 (полный путь загрузки): противоречивый блок в файле сохранения
## нормализуется при загрузке и синхронизируется с фактическим
## прогрессом профиля (без падений, без лишних ревизий).
func _test_71_load_contradictory_progress() -> void:
        _current = "stage71_load_contradictory"
        # 9: нет прогресса -> generator
        var gs0 := _stage71_state("contr")
        gs0.save_now()
        var dir0: String = gs0.test_save_dir
        var rev0: int = gs0.revision
        _drop_state(gs0)
        check(_patch_contradictory(dir0), "7.1: блок заменён противоречивой комбинацией")
        var g0 := _make_state(dir0)
        check(g0.is_new_game == false, "7.1: профиль с противоречивым блоком загрузился")
        check(g0.tutorial.is_active() and not g0.tutorial.is_finished(),
                "7.1 (9): состояние не считается автоматически завершённым")
        check(g0.get_tutorial_step() == "generator", "7.1 (9): нет прогресса -> generator")
        check(int(g0.revision) == rev0, "7.1 (9): загрузка не создаёт лишних ревизий")
        g0.save_now()
        var saved0: Dictionary = _read_json(_platform_for(dir0), SaveService.FILE_MAIN)
        var tb0: Dictionary = saved0.get("tutorial", {})
        check(bool(tb0.get("finished", true)) == false \
                        and str(tb0.get("step", "")) == "generator",
                "7.1 (9): нормализованный блок записан в файл")
        _drop_state(g0)
        # 10: генератор использован (pantry), нет слияний и заказов -> merge
        var gs1 := _stage71_state("contrspawn")
        gs1.try_use_generator("pantry")
        check(int(gs1.stats.items_spawned) > 0, "7.1: подготовка — генератор использован")
        gs1.save_now()
        var dir1: String = gs1.test_save_dir
        _drop_state(gs1)
        check(_patch_contradictory(dir1), "7.1: блок заменён (вариант spawns)")
        var g1 := _make_state(dir1)
        check(g1.get_tutorial_step() == "merge", "7.1 (10): spawns>0 -> merge при загрузке")
        check(g1.is_tutorial_active(), "7.1 (10): обучение активно на merge")
        _drop_state(g1)
        # 11: слияния были, сюжетных заказов нет -> order
        var gs2 := _stage71_state("contrmerge")
        var cells: Array = _place_items(gs2, "sewing_01", 2)
        MergeService.merge(gs2.board, gs2.registry, cells[0], cells[1])
        check(int(gs2.stats.merges_done) > 0, "7.1: подготовка — слияния были")
        gs2.save_now()
        var dir2: String = gs2.test_save_dir
        _drop_state(gs2)
        check(_patch_contradictory(dir2), "7.1: блок заменён (вариант merges)")
        var g2 := _make_state(dir2)
        check(g2.get_tutorial_step() == "order", "7.1 (11): merges>0 -> order при загрузке")
        check(g2.is_tutorial_active(), "7.1 (11): обучение активно на order")
        _drop_state(g2)
        # 12: выполнен сюжетный заказ -> repair
        var gs3 := _stage71_state("contrstory")
        _gs_complete_orders(gs3, 1)
        check(gs3.orders.is_completed("story_01"), "7.1: подготовка — story_01 выполнен")
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        _drop_state(gs3)
        check(_patch_contradictory(dir3), "7.1: блок заменён (вариант story)")
        var g3 := _make_state(dir3)
        check(g3.get_tutorial_step() == "repair", "7.1 (12): сюжетный заказ -> repair при загрузке")
        check(g3.orders.is_completed("story_01"), "7.1 (12): выполненный заказ не сброшен")
        _drop_state(g3)
        # 13: выполнен remove_boxes -> finished=true, step=finished
        var gs4 := _stage71_state("contrrepair")
        _gs_complete_orders(gs4, 3)
        var rr: Dictionary = gs4.try_repair("remove_boxes")
        check(bool(rr.ok), "7.1: подготовка — remove_boxes выполнен")
        gs4.save_now()
        var dir4: String = gs4.test_save_dir
        _drop_state(gs4)
        check(_patch_contradictory(dir4), "7.1: блок заменён (вариант remove_boxes)")
        var g4 := _make_state(dir4)
        check(g4.tutorial.is_finished() and g4.tutorial.skipped == false,
                "7.1 (13): remove_boxes -> finished=true при загрузке")
        check(g4.get_tutorial_step() == "finished", "7.1 (13): шаг finished")
        check(g4.room.is_repair_completed("remove_boxes"), "7.1 (13): ремонт не выполнялся повторно")
        _drop_state(g4)


# ---------------------------------------------------------------- дефект 2: UI

## 9 (UI): противоречивое состояние без прогресса — оверлей активен и
## видим, подсказка первого шага не пустая (никакого невидимого
## активного оверлея).
func _test_71_ui_contradictory_overlay() -> void:
        _current = "ui_tutorial_stage71"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "7.1: автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        # штатное сохранение чистого профиля, затем противоречивый блок
        gs.save_now()
        var raw: Dictionary = JSON.parse_string(
                gs.platform.read_save_file(SaveService.FILE_MAIN))
        check(not raw.is_empty(), "7.1: сохранение прочитано")
        raw["tutorial"] = {"finished": false, "skipped": false, "step": "finished"}
        check(gs.platform.write_save_file(SaveService.FILE_MAIN, JSON.stringify(raw)),
                "7.1: противоречивый блок записан в main")
        gs.load_game()
        await _frames(3)
        check(gs.tutorial.is_active() and not gs.tutorial.is_finished(),
                "7.1 (9): после загрузки обучение активно (не завершено)")
        check(gs.get_tutorial_step() == "generator", "7.1 (9): без прогресса — шаг generator")
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var overlay: Control = ui.get("tutorial_overlay")
        check(overlay != null, "7.1: оверлей обучения создан")
        if overlay == null:
                ui.get_parent().remove_child(ui)
                ui.free()
                return
        check(overlay.is_visible_in_tree(), "7.1 (9): оверлей активен и видим")
        var hint_panel: Control = overlay.get("hint_panel")
        check(hint_panel.is_visible_in_tree(), "7.1 (9): панель подсказки видна (не пустая)")
        var hint_label: Label = overlay.get("hint_label")
        check(String(hint_label.text) == Loc.t("tutorial.generator.text"),
                "7.1 (9): показан текст первого шага (без невидимой подсказки)")
        # оверлей по-прежнему ненавязчив: панель IGNORE
        check(hint_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE,
                "7.1: панель подсказки не перехватывает ввод")
        # переход штатным событием работает из нормализованного состояния
        gs.try_use_generator("workshop_box")
        await _frames(2)
        check(gs.get_tutorial_step() == "merge", "7.1: нормализованное обучение продвигается штатно")
        check(String(hint_label.text) == Loc.t("tutorial.merge.text"), "7.1: текст шага merge обновился")
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- прежние правила

## 14: валидный step=finished при finished=true не меняется; валидные
## состояния схемы 6 проходят без изменений (legacy не появляется).
func _test_71_finished_true_and_valid_unchanged() -> void:
        _current = "stage71_finished_unchanged"
        # 14: валидное завершённое состояние
        var t := TutorialService.new()
        check(t.apply_dict({"finished": true, "skipped": false, "step": "finished"}),
                "7.1 (14): валидный блок finished=true применён")
        check(t.is_finished() and t.skipped == false \
                        and t.current_step() == TutorialService.STEP_FINISHED,
                "7.1 (14): finished=true: шаг finished не изменён")
        check(t.synchronize_with_progress(false, false, 0, 0) == false,
                "7.1 (14): синхронизация не трогает валидное finished")
        check(t.synchronize_with_progress(true, true, 5, 5) == false,
                "7.1 (14): синхронизация finished=true идемпотентна")
        var d := t.to_dict()
        check(bool(d.get("finished")) == true and str(d.get("step", "")) == "finished" \
                        and not d.has("legacy"),
                "7.1 (14): сериализация валидного блока без legacy")
        # валидные активные состояния схемы 6: шаг сохраняется как есть
        for step_id in [TutorialService.STEP_GENERATOR, TutorialService.STEP_MERGE,
                        TutorialService.STEP_ORDER, TutorialService.STEP_REPAIR]:
                var tv := TutorialService.new()
                check(tv.apply_dict({"finished": false, "skipped": false, "step": step_id}),
                        "7.1: валидный шаг '%s' применён" % step_id)
                check(tv.current_step() == String(step_id) and tv.is_active(),
                        "7.1: валидный шаг '%s' не изменён" % step_id)
                check((tv.legacy as Dictionary).is_empty(),
                        "7.1: валидное состояние без legacy")
        # skipped=true завершает обучение (прежнее правило)
        var t2 := TutorialService.new()
        check(t2.apply_dict({"finished": false, "skipped": true, "step": "merge"}),
                "7.1: блок skipped=true применён")
        check(t2.is_finished() and t2.skipped \
                        and t2.current_step() == TutorialService.STEP_FINISHED,
                "7.1: skipped=true завершает обучение")
        # неизвестный step не вызывает падения (прежнее правило)
        var t3 := TutorialService.new()
        check(t3.apply_dict({"finished": false, "skipped": false, "step": "nonsense"}),
                "7.1: неизвестный step применён без падения")
        check(t3.current_step() == TutorialService.STEP_GENERATOR,
                "7.1: неизвестный step заменён безопасным")
        check(t3.legacy.get("step", "") == "nonsense", "7.1: неизвестный step в legacy")


## 15: пропуск и прежние монотонные переходы продолжают работать;
## 7: ровно один state_changed на одно слияние (один переход).
func _test_71_skip_and_monotonic() -> void:
        _current = "stage71_skip_monotonic"
        # 15: пропуск из generator
        var t := TutorialService.new()
        check(t.skip(), "7.1 (15): пропуск работает")
        check(t.is_finished() and t.skipped, "7.1 (15): finished/skipped установлены")
        check(t.current_step() == TutorialService.STEP_FINISHED, "7.1 (15): шаг finished после пропуска")
        check(t.skip() == false, "7.1 (15): повторный пропуск ничего не меняет")
        check(t.synchronize_with_progress(false, false, 9, 9) == false,
                "7.1 (15): синхронизация не возвращает пропущенное")
        # прежние монотонные переходы: заказ с generator/merge/order -> repair
        var t2 := TutorialService.new()
        check(t2.notify_order_completed("story_02"), "7.1 (15): заказ на generator -> repair")
        check(t2.current_step() == TutorialService.STEP_REPAIR, "7.1 (15): переход монотонный")
        var t3 := TutorialService.new()
        t3.notify_generator_used("workshop_box")
        check(t3.notify_order_completed("story_02"), "7.1 (15): заказ на merge -> repair")
        check(t3.current_step() == TutorialService.STEP_REPAIR, "7.1 (15): переход монотонный (merge)")
        # remove_boxes с любого активного шага -> finished
        var t4 := TutorialService.new()
        t4.notify_generator_used("workshop_box")
        check(t4.notify_repair_completed("remove_boxes"), "7.1 (15): remove_boxes с merge -> finished")
        check(t4.is_finished(), "7.1 (15): обучение завершено")
        # 7 (сервис): одно слияние — ровно один state_changed
        var t5 := TutorialService.new()
        var sig := {"n": 0}
        t5.state_changed.connect(func() -> void: sig["n"] += 1)
        check(t5.notify_merge_completed(), "7.1: подготовка — раннее слияние")
        check(int(sig["n"]) == 1, "7.1 (7): одно слияние — ровно один state_changed")
        check(t5.notify_merge_completed() == false, "7.1: повторное слияние не меняет состояние")
        check(int(sig["n"]) == 1, "7.1 (7): повторное слияние не создаёт state_changed")


## 16: повторные события после раннего слияния не создают лишних
## ревизий и сохранений.
func _test_71_no_extra_revisions() -> void:
        _current = "stage71_no_extra_revisions"
        var gs := _stage71_state("norev")
        var sig := _signal_counter(gs, "tutorial_changed")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        MergeService.merge(gs.board, gs.registry, cells[0], cells[1])
        check(gs.get_tutorial_step() == "order", "7.1: подготовка — ранний merge -> order")
        var rev1: int = gs.revision
        var saves1: int = gs.stats.total_saves
        check(int(sig["n"]) == 1, "7.1: подготовка — один переход")
        # серия повторных/неактуальных событий на шаге order
        var cells2: Array = _place_items(gs, "sewing_01", 2, cells[1] + 1)
        MergeService.merge(gs.board, gs.registry, cells2[0], cells2[1])
        gs.try_use_generator("pantry")
        gs.try_use_generator("workshop_box")
        gs.try_repair("remove_boxes")
        check(int(sig["n"]) == 1, "7.1 (16): повторные события не создают tutorial_changed")
        check(gs.revision == rev1, "7.1 (16): ревизия не растёт")
        check(gs.stats.total_saves == saves1, "7.1 (16): сохранения не создаются")
        check(gs.get_tutorial_step() == "order", "7.1 (16): шаг order не продвинут повторами")
        _drop_state(gs)
