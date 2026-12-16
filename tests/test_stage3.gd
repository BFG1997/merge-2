extends "res://tests/test_stage2.gd"
## Автотесты третьего этапа. Наследует сценарии этапов 1–2 (адаптированные
## под комбинированные условия открытия цепочек) и добавляет проверки:
##  - данные ремонтов (10 определений, порядок, стоимость, слои);
##  - механика RoomService (последовательность, звёзды, причины отказа);
##  - слои комнаты (детерминированность, отсутствие конфликтов и дублей);
##  - прогрессия (заказ + ремонт, без повторных уведомлений);
##  - сохранения: схема 3, round-trip блока room, миграции v2 -> v3
##    и v1 -> v2 -> v3 (включая полное поле с отложенным pantry);
##  - интеграция UI (RoomView без PNG, переключение экранов не меняет поле).
##
## ВАЖНО: _complete_story этапа 2 автоматически выполняет remove_boxes и
## clean_floor перед заказами story_07+, а repair_walls + repair_window —
## перед story_14+. Тесты, которым нужен точный контроль ремонтов,
## выполняют заказы только до story_06, а недостающие (story_09, story_12
## и далее) добавляют напрямую в completed — это тестовый сценарий,
## а не игровой путь. Полный штатный проход 1–30 покрывается в
## tests/test_stage4.gd.

## Загрузка сцены для интеграционного теста — ТОЛЬКО в рантайме (load, не
## preload): на этапе компиляции теста автозагрузка GameState ещё не
## зарегистрирована как глобальный идентификатор.
const MAIN_SCENE_PATH := "res://scenes/main/main.tscn"

## Первые четыре ремонта в порядке выполнения.
const FIRST_FOUR := ["remove_boxes", "clean_floor", "repair_walls", "repair_window"]
## Поздние ремонты (требуют заказов story_15..story_30, этап 4).
const LATE_REPAIRS := ["install_table", "install_shelf", "install_chair", "install_lamp", "install_plant", "finish_workshop"]


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–2; await: сценарии этапа 3
        # могут ждать кадры, цепочка должна выполняться строго последовательно
        await super()
        await _run_stage3()


func _run_stage3() -> void:
        _header("ремонты: данные (этап 3)")
        _test_repairs_loaded()
        _test_late_repairs_orders_exist()
        _header("ремонты: механика (этап 3)")
        _test_room_new_profile()
        _test_repair_rejections()
        _test_repair_success_flow()
        _test_all_ten_repairs_sequential()
        _test_repair_after_finished()
        _header("слои комнаты (этап 3)")
        _test_layers_initial()
        _test_layers_evolution()
        _test_layers_after_load()
        _header("прогрессия: заказ + ремонт (этап 3)")
        _test_wood_rule_combined()
        _test_baking_rule_combined()
        _test_chain_unlock_notification_once()
        _test_drop_table_before_and_after_unlock()
        _header("сохранения: схема 3 (этап 3)")
        _test_room_roundtrip_first_four()
        _test_room_completed_at_revision()
        _test_room_repeated_load_no_star_spend()
        _test_room_block_not_passthrough_stub()
        _test_passthrough_blocks_schema3()
        _test_migration_v2_to_v3()
        _test_migration_v1_to_v3_full_field()
        _header("UI/интеграция (этап 3)")
        _test_room_view_missing_png()
        await _test_room_switch_preserves_state()


# ---------------------------------------------------------------- утилиты этапа 3

## Контролируемое «выполнение» заказов без игрового пути: записи
## добавляются напрямую в completed (награды и ремонты не запускаются).
func _inject_orders(gs: Node, ids: Array) -> void:
        for oid in ids:
                if not gs.orders.is_completed(oid):
                        gs.orders.completed[oid] = {"completed_at": 900.0, "revision": 0}


## Все id ремонтов в порядке выполнения.
func _repair_ids(reg: DataRegistry) -> Array:
        var out: Array = []
        for def in reg.repairs_in_order():
                out.append((def as RepairDefinition).id)
        return out


# ---------------------------------------------------------------- данные

func _test_repairs_loaded() -> void:
        _current = "repairs_loaded"
        var reg := _registry()
        check(reg.repairs.size() == 10, "загружены все 10 ремонтов (сейчас %d)" % reg.repairs.size())
        var expected := [
                ["remove_boxes", 1, "story_03"],
                ["clean_floor", 2, "story_06"],
                ["repair_walls", 3, "story_09"],
                ["repair_window", 4, "story_12"],
                ["install_table", 5, "story_15"],
                ["install_shelf", 6, "story_18"],
                ["install_chair", 7, "story_21"],
                ["install_lamp", 8, "story_24"],
                ["install_plant", 9, "story_27"],
                ["finish_workshop", 10, "story_30"],
        ]
        var ids := _repair_ids(reg)
        for i in range(expected.size()):
                var rid: String = expected[i][0]
                check(ids[i] == rid, "порядок %d: %s" % [i + 1, rid])
                var def: RepairDefinition = reg.get_repair(rid)
                if def == null:
                        continue
                check(def.order_number == expected[i][1], "%s: порядковый номер %d" % [rid, expected[i][1]])
                check(def.required_order_id == expected[i][2], "%s: требуется %s" % [rid, expected[i][2]])
                check(def.star_cost == 1, "%s: стоимость ровно 1 звезда" % rid)
                check(def.title != "" and def.description != "", "%s: название и описание заполнены" % rid)
        # слои изменений по спецификации
        var layers := {
                "remove_boxes": {"show": [], "hide": ["boxes"]},
                "clean_floor": {"show": ["floor_clean"], "hide": ["floor_damaged"]},
                "repair_walls": {"show": ["walls_repaired"], "hide": ["walls_damaged"]},
                "repair_window": {"show": ["window_repaired"], "hide": ["window_damaged"]},
                "install_table": {"show": ["table"], "hide": []},
                "install_shelf": {"show": ["shelf"], "hide": []},
                "install_chair": {"show": ["chair"], "hide": []},
                "install_lamp": {"show": ["lamp"], "hide": []},
                "install_plant": {"show": ["plant"], "hide": []},
                "finish_workshop": {"show": ["finishing"], "hide": []},
        }
        for rid in layers:
                var def: RepairDefinition = reg.get_repair(rid)
                check(def.show_layers == layers[rid]["show"], "%s: show_layers корректен" % rid)
                check(def.hide_layers == layers[rid]["hide"], "%s: hide_layers корректен" % rid)


func _test_late_repairs_orders_exist() -> void:
        _current = "late_repairs_orders_exist"
        var reg := _registry()
        # этап 4: все заказы story_15..story_30 существуют и являются сюжетными
        for n in range(15, 31):
                var def: OrderDefinition = reg.get_order("story_%02d" % n)
                check(def != null, "заказ story_%02d загружен (этап 4)" % n)
                if def == null:
                        continue
                check(def.is_story, "story_%02d: сюжетный" % n)
                check(def.get_requirements().size() >= 1, "story_%02d: требования заполнены" % n)
        # определения ремонтов 5–10 загружаются и ссылаются на существующие заказы
        for rid in LATE_REPAIRS:
                var rdef: RepairDefinition = reg.get_repair(rid)
                check(rdef != null, "%s загружается" % rid)
                if rdef == null:
                        continue
                check(reg.get_order(rdef.required_order_id) != null,
                                "%s: требуемый заказ %s существует" % [rid, rdef.required_order_id])
        # недоступность без выполненного заказа: первые 4 ремонта выполнены,
        # install_table — текущий, но story_15 ещё не выполнен игроком
        var room_svc := RoomService.new(reg)
        for rid in FIRST_FOUR:
                room_svc.completed[rid] = {"completed_at": 1.0, "revision": 0}
        var orders_done := {"story_03": {}, "story_06": {}, "story_09": {}, "story_12": {}}
        var can_next: Dictionary = room_svc.can_repair("install_table", orders_done, 99)
        check(bool(can_next.ok) == false and String(can_next.reason) == "required_order_incomplete",
                "install_table недоступен: story_15 не выполнен (required_order_incomplete)")
        # после выполнения story_15 установка стола доступна (звёзды есть)
        orders_done["story_15"] = {"completed_at": 2.0}
        var can_ok: Dictionary = room_svc.can_repair("install_table", orders_done, 99)
        check(bool(can_ok.ok), "install_table доступен после story_15")
        # остальные поздние ремонты недоступны (ещё не их очередь)
        for rid in LATE_REPAIRS.slice(1):
                var can: Dictionary = room_svc.can_repair(rid, orders_done, 99)
                check(bool(can.ok) == false and String(can.reason) == "wrong_order",
                        "%s недоступен: очередь не дошла (wrong_order)" % rid)


# ---------------------------------------------------------------- механика

func _test_room_new_profile() -> void:
        _current = "room_new_profile"
        var gs: Node = _make_state()
        check(gs.room != null, "RoomService создан")
        check(gs.room.completed_count() == 0, "новый профиль: 0 ремонтов")
        check(gs.room.current_repair_id() == "remove_boxes", "текущий ремонт: remove_boxes")
        check(gs.room.is_finished() == false, "мастерская не завершена")
        check(gs.room.repair_count() == 10, "определено 10 ремонтов")
        _drop_state(gs)


func _test_repair_rejections() -> void:
        _current = "repair_rejections"
        var gs: Node = _make_state()
        var room_svc: RoomService = gs.room
        # неизвестный id
        var r0: Dictionary = gs.try_repair("no_such_repair")
        check(bool(r0.ok) == false and String(r0.reason) == "unknown_repair", "неизвестный id: unknown_repair")
        check(int(r0.stars_spent) == 0, "звёзды не списаны")
        # без нужного заказа (story_03 не выполнен), звёзды есть
        gs.economy.grant(0, 0, 5)
        var r1: Dictionary = gs.try_repair("remove_boxes")
        check(bool(r1.ok) == false and String(r1.reason) == "required_order_incomplete", "без заказа: required_order_incomplete")
        check(int(gs.player.stars) == 5 and room_svc.completed_count() == 0, "состояние не изменилось")
        gs.player.add_stars(-5)
        # заказы story_01..06 выполнены (2 звезды от story_03 и story_06)
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        check(int(gs.player.stars) == 2, "заработано 2 звезды")
        # без звезды: временно забираем обе (тестовый контроль состояния)
        gs.player.add_stars(-2)
        var r2: Dictionary = gs.try_repair("remove_boxes")
        check(bool(r2.ok) == false and String(r2.reason) == "not_enough_stars", "без звезды: not_enough_stars")
        check(int(gs.player.stars) == 0, "звёзды не стали отрицательными")
        check(room_svc.completed_count() == 0, "ремонт не выполнился без звезды")
        gs.player.add_stars(2)
        # нельзя выполнить clean_floor до remove_boxes (story_06 выполнен —
        # препятствует именно порядок)
        var r3: Dictionary = gs.try_repair("clean_floor")
        check(bool(r3.ok) == false and String(r3.reason) == "wrong_order", "clean_floor до remove_boxes: wrong_order")
        # нельзя пропустить ремонт
        var r4: Dictionary = gs.try_repair("repair_walls")
        check(bool(r4.ok) == false and String(r4.reason) == "wrong_order", "пропуск ремонта: wrong_order")
        check(room_svc.completed_count() == 0 and int(gs.player.stars) == 2,
                "после всех отказов состояние не изменилось")
        _drop_state(gs)


func _test_repair_success_flow() -> void:
        _current = "repair_success_flow"
        _dir_counter += 1
        var dir := "user://stage3_repair_%d" % (_dir_counter + 20000)
        var gs: Node = _make_state(dir, true)
        check(_complete_story(gs, 3), "story_03 выполнен (1 звезда)")
        check(int(gs.player.stars) == 1, "звезда от story_03 получена")
        var r: Dictionary = gs.try_repair("remove_boxes")
        check(bool(r.ok), "remove_boxes выполнен")
        check(String(r.repair_id) == "remove_boxes", "результат содержит repair_id")
        check(int(r.stars_spent) == 1, "списана ровно 1 звезда")
        check(int(gs.player.stars) == 0, "звёзды: 1 - 1 = 0")
        check(gs.room.is_repair_completed("remove_boxes"), "ремонт в completed")
        check(gs.room.current_repair_id() == "clean_floor", "следующий ремонт: clean_floor")
        var entry: Dictionary = gs.room.completed["remove_boxes"]
        check(float(entry.get("completed_at", 0.0)) > 0.0, "completed_at записан")
        check(int(entry.get("revision", -1)) >= 1, "revision записан")
        # повторный ремонт не списывает звезду
        gs.economy.grant(0, 0, 3)
        var r2: Dictionary = gs.try_repair("remove_boxes")
        check(bool(r2.ok) == false and String(r2.reason) == "already_completed", "повторный ремонт: already_completed")
        check(int(r2.stars_spent) == 0, "звезда не списана повторно")
        check(int(gs.player.stars) == 3, "звёзды не изменились (3)")
        _drop_state(gs)


func _test_all_ten_repairs_sequential() -> void:
        _current = "all_ten_repairs_sequential"
        _dir_counter += 1
        var dir := "user://stage3_all10_%d" % (_dir_counter + 21000)
        var gs: Node = _make_state(dir, true)
        # заказы story_01..06 — штатно (2 звезды); story_09..story_30 —
        # контролируемая вставка (без игрового пути; полный штатный проход —
        # в tests/test_stage4.gd)
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        _inject_orders(gs, ["story_09", "story_12", "story_15", "story_18", "story_21", "story_24", "story_27", "story_30"])
        # контролируемая выдача звёзд: 2 заработано + 8 выдано = 10
        gs.economy.grant(0, 0, 8)
        var ids := _repair_ids(gs.registry)
        var stars_expected: int = gs.player.stars
        for i in range(ids.size()):
                var r: Dictionary = gs.try_repair(ids[i])
                check(bool(r.ok), "ремонт %d/10 (%s) выполнен" % [i + 1, ids[i]])
                stars_expected -= 1
                check(int(gs.player.stars) == stars_expected, "после %s звёзд ровно на 1 меньше" % ids[i])
                check(gs.room.completed_count() == i + 1, "выполнено ремонтов: %d" % (i + 1))
        check(gs.room.is_finished(), "мастерская завершена после 10 ремонтов")
        check(gs.room.current_repair_id() == "", "текущего ремонта нет")
        check(stars_expected == 0, "звёзды: 2 заработано + 8 выдано - 10 ремонтов = 0")
        # финальный набор слоёв
        var layers: Array[String] = gs.room.visible_layers()
        check(layers == ["base", "floor_clean", "walls_repaired", "window_repaired",
                        "table", "shelf", "chair", "lamp", "plant", "finishing"],
                "финальный набор слоёв корректен")
        _drop_state(gs)


func _test_repair_after_finished() -> void:
        _current = "repair_after_finished"
        var gs: Node = _make_state()
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        _inject_orders(gs, ["story_09", "story_12", "story_15", "story_18", "story_21", "story_24", "story_27", "story_30"])
        gs.economy.grant(0, 0, 8)
        for rid in _repair_ids(gs.registry):
                check(bool(gs.try_repair(rid).ok), "ремонт %s выполнен" % rid)
        # все дальнейшие попытки отклоняются, звёзды не списываются
        gs.economy.grant(0, 0, 5)
        var r1: Dictionary = gs.try_repair("finish_workshop")
        check(bool(r1.ok) == false and String(r1.reason) == "workshop_finished", "finish_workshop повторно: workshop_finished")
        var r2: Dictionary = gs.try_repair("install_table")
        check(bool(r2.ok) == false and String(r2.reason) == "workshop_finished", "любой ремонт после финала: workshop_finished")
        check(int(gs.player.stars) == 5, "звёзды не списаны после завершения")
        check(gs.room.completed_count() == 10, "выполненных ремонтов по-прежнему 10")
        _drop_state(gs)


# ---------------------------------------------------------------- слои

func _test_layers_initial() -> void:
        _current = "layers_initial"
        var gs: Node = _make_state()
        var layers: Array[String] = gs.room.visible_layers()
        check(layers == ["base", "floor_damaged", "walls_damaged", "window_damaged", "boxes"],
                "начальный набор слоёв (в порядке отрисовки)")
        _drop_state(gs)


func _test_layers_evolution() -> void:
        _current = "layers_evolution"
        var gs: Node = _make_state()
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        _inject_orders(gs, ["story_09", "story_12", "story_15", "story_18", "story_21", "story_24", "story_27", "story_30"])
        gs.economy.grant(0, 0, 8)
        var ids := _repair_ids(gs.registry)
        var furniture := ["table", "shelf", "chair", "lamp", "plant", "finishing"]
        for step in range(ids.size()):
                var rid: String = ids[step]
                check(bool(gs.try_repair(rid).ok), "ремонт %s выполнен" % rid)
                var layers: Array[String] = gs.room.visible_layers()
                # нет дубликатов
                var seen := {}
                var dup := false
                for l in layers:
                        if seen.has(l):
                                dup = true
                        seen[l] = true
                check(dup == false, "после %s: дубликатов слоёв нет" % rid)
                # повреждённый и отремонтированный вариант не показываются вместе
                check(not (layers.has("floor_damaged") and layers.has("floor_clean")), "после %s: пол без конфликта" % rid)
                check(not (layers.has("walls_damaged") and layers.has("walls_repaired")), "после %s: стены без конфликта" % rid)
                check(not (layers.has("window_damaged") and layers.has("window_repaired")), "после %s: окно без конфликта" % rid)
                # порядок отрисовки фиксированный (подмножество DRAW_ORDER)
                var pos_ok := true
                var last_pos := -1
                for l in RoomLayers.DRAW_ORDER:
                        if layers.has(l):
                                var pos: int = layers.find(l)
                                if pos <= last_pos:
                                        pos_ok = false
                                last_pos = pos
                check(pos_ok, "после %s: порядок отрисовки фиксированный" % rid)
                if rid == "remove_boxes":
                        check(layers.has("boxes") == false, "boxes исчез после remove_boxes")
                if rid == "clean_floor":
                        check(layers.has("floor_clean") and not layers.has("floor_damaged"), "пол заменён на чистый")
                if furniture.has(rid):
                        check(layers.has(rid), "мебель %s добавлена" % rid)
                        for f in furniture:
                                if ids.find(f) < step:
                                        check(layers.has(f), "мебель %s остаётся видимой" % f)
        # финал: коробок и повреждённых слоёв нет, вся мебель видима
        var final_layers: Array[String] = gs.room.visible_layers()
        check(not final_layers.has("boxes") and not final_layers.has("floor_damaged")
                        and not final_layers.has("walls_damaged") and not final_layers.has("window_damaged"),
                "финал: повреждений и коробок нет")
        for f in furniture:
                check(final_layers.has(f), "финал: %s виден" % f)
        _drop_state(gs)


func _test_layers_after_load() -> void:
        _current = "layers_after_load"
        _dir_counter += 1
        var dir := "user://stage3_layers_%d" % (_dir_counter + 22000)
        var gs: Node = _make_state(dir, true)
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        check(bool(gs.try_repair("remove_boxes").ok), "remove_boxes выполнен (звезда от story_03)")
        check(bool(gs.try_repair("clean_floor").ok), "clean_floor выполнен (звезда от story_06)")
        var before: Array[String] = gs.room.visible_layers()
        gs.save_now()
        _drop_state(gs)
        var gs2: Node = _make_state(dir)
        var after: Array[String] = gs2.room.visible_layers()
        check(after == before, "набор слоёв после загрузки совпадает с набором до сохранения")
        check(gs2.room.completed_count() == 2, "выполненные ремонты восстановлены (2)")
        check(gs2.room.current_repair_id() == "repair_walls", "текущий ремонт восстановлен: repair_walls")
        _drop_state(gs2)


# ---------------------------------------------------------------- прогрессия

func _test_wood_rule_combined() -> void:
        _current = "wood_rule_combined"
        var reg := _registry()
        var room_svc := RoomService.new(reg)
        var prog := ProgressionService.new()
        prog.room = room_svc
        # заказ есть, ремонтов нет
        var n1: Array = prog.on_orders_changed({"story_06": {"completed_at": 1.0}})
        check(n1.has("wood") == false, "story_06 без ремонта не открывает wood")
        # ремонты есть, заказа нет
        room_svc.completed["remove_boxes"] = {"completed_at": 1.0, "revision": 0}
        room_svc.completed["clean_floor"] = {"completed_at": 2.0, "revision": 0}
        var n2: Array = prog.on_orders_changed({})
        check(n2.has("wood") == false, "clean_floor без story_06 не открывает wood")
        # оба условия
        var n3: Array = prog.on_orders_changed({"story_06": {"completed_at": 1.0}})
        check(n3.has("wood"), "story_06 + remove_boxes + clean_floor открывают wood")
        # повторный пересчёт не дублирует
        var n4: Array = prog.on_orders_changed({"story_06": {"completed_at": 1.0}})
        check(n4.is_empty(), "повторный пересчёт: новых открытий нет")
        # без комнаты (room == null) условия с ремонтами не выполняются
        var prog2 := ProgressionService.new()
        var n5: Array = prog2.on_orders_changed({"story_06": {"completed_at": 1.0}})
        check(n5.has("wood") == false, "без RoomService wood не открывается")


func _test_baking_rule_combined() -> void:
        _current = "baking_rule_combined"
        var reg := _registry()
        var room_svc := RoomService.new(reg)
        var prog := ProgressionService.new()
        prog.room = room_svc
        for rid in FIRST_FOUR:
                room_svc.completed[rid] = {"completed_at": 1.0, "revision": 0}
        var n1: Array = prog.on_orders_changed({})
        check(n1.has("baking") == false, "ремонты без story_12 не открывают baking")
        var n2: Array = prog.on_orders_changed({"story_12": {"completed_at": 1.0}})
        check(n2.has("baking"), "story_12 + 4 ремонта открывают baking")
        # частичные ремонты не открывают (нет repair_window)
        var room2 := RoomService.new(reg)
        var prog3 := ProgressionService.new()
        prog3.room = room2
        for rid in ["remove_boxes", "clean_floor", "repair_walls"]:
                room2.completed[rid] = {"completed_at": 1.0, "revision": 0}
        var n3: Array = prog3.on_orders_changed({"story_12": {"completed_at": 1.0}})
        check(n3.has("baking") == false, "story_12 без repair_window не открывает baking")


func _test_chain_unlock_notification_once() -> void:
        _current = "chain_unlock_notification_once"
        var gs: Node = _make_state()
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        var unlocks := {"wood": 0}
        var handler := func(chain: String) -> void: unlocks[chain] = int(unlocks[chain]) + 1
        gs.progression.chain_unlocked.connect(handler)
        check(bool(gs.try_repair("remove_boxes").ok), "remove_boxes выполнен")
        check(int(unlocks["wood"]) == 0, "после первого ремонта wood ещё не открыт")
        check(bool(gs.try_repair("clean_floor").ok), "clean_floor выполнен")
        check(int(unlocks["wood"]) == 1, "wood открыт ровно один раз")
        # повторные пересчёты не дублируют уведомления
        gs.progression.on_orders_changed(gs.orders.completed)
        check(int(unlocks["wood"]) == 1, "повторный пересчёт не дублирует открытие")
        _drop_state(gs)


## Сравнение блоков room с допуском по completed_at: JSON округляет числа,
## поэтому точного равенства float после записи/чтения может не быть.
func _same_room_block(a: Dictionary, b: Dictionary) -> bool:
        var ca: Dictionary = a.get("completed_repairs", {})
        var cb: Dictionary = b.get("completed_repairs", {})
        if ca.size() != cb.size():
                return false
        for k in ca:
                if not cb.has(k):
                        return false
                var ea: Dictionary = ca[k]
                var eb: Dictionary = cb[k]
                if int(ea.get("revision", -1)) != int(eb.get("revision", -1)):
                        return false
                if absf(float(ea.get("completed_at", 0.0)) - float(eb.get("completed_at", 0.0))) > 0.001:
                        return false
        return true


func _test_drop_table_before_and_after_unlock() -> void:
        _current = "drop_table_before_and_after_unlock"
        _dir_counter += 1
        var dir := "user://stage3_drop_%d" % (_dir_counter + 22500)
        var gs: Node = _make_state(dir, true)
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        # wood ещё закрыт (ремонтов нет): ящик не даёт дерево
        var wb: GeneratorService = gs.get_generator_service("workshop_box")
        var wb_before := wb.available_drop_entries()
        var has_wood := false
        for e in wb_before:
                if String(e.get("item_id")).begins_with("wood"):
                        has_wood = true
        check(has_wood == false, "до ремонта wood не выпадает из ящика")
        check(wb_before.size() == 2, "до ремонта ящик даёт 2 записи (sewing)")
        # ремонты открывают wood — записи возвращаются, веса исходные
        check(bool(gs.try_repair("remove_boxes").ok), "remove_boxes выполнен")
        check(bool(gs.try_repair("clean_floor").ok), "clean_floor выполнен")
        var wb_after := wb.available_drop_entries()
        check(wb_after.size() == 4, "после открытия wood ящик даёт все 4 записи")
        var w_wood := {}
        for e in wb_after:
                w_wood[String(e.get("item_id"))] = float(e.get("weight"))
        check(w_wood.get("wood_01", 0.0) == 35.0 and w_wood.get("wood_02", 0.0) == 3.0, "веса wood нормализованы к исходным (35/3)")
        # после загрузки цепочка не закрывается
        gs.save_now()
        _drop_state(gs)
        var gs2: Node = _make_state(dir)
        var wb2: GeneratorService = gs2.get_generator_service("workshop_box")
        check(wb2.available_drop_entries().size() == 4, "после загрузки wood остаётся открытым")
        check(gs2.progression.is_chain_unlocked("wood"), "флаг wood восстановлен")
        _drop_state(gs2)


# ---------------------------------------------------------------- сохранения

func _test_room_roundtrip_first_four() -> void:
        _current = "room_roundtrip_first_four"
        _dir_counter += 1
        var dir := "user://stage3_roundtrip_%d" % (_dir_counter + 23000)
        var gs: Node = _make_state(dir, true)
        # story_03 — штатно (даёт звезду для первого ремонта); story_06/09/12 —
        # контролируемая вставка, чтобы ремонты выполнялись строго по одному
        check(_complete_story(gs, 3), "story_03 выполнен")
        gs.economy.grant(0, 0, 3)
        _inject_orders(gs, ["story_06", "story_09", "story_12"])
        var ids := _repair_ids(gs.registry)
        for i in range(4):
                var rid: String = ids[i]
                check(bool(gs.try_repair(rid).ok), "ремонт %s выполнен" % rid)
                gs.save_now()
                var snapshot: Dictionary = gs.room.to_dict()
                var layers_before: Array[String] = gs.room.visible_layers()
                var stars_before: int = gs.player.stars
                _drop_state(gs)
                gs = _make_state(dir)
                check(gs.room.completed_count() == i + 1, "round-trip %s: выполнено ремонтов %d" % [rid, i + 1])
                check(_same_room_block(gs.room.to_dict(), snapshot), "round-trip %s: блок room идентичен" % rid)
                check(gs.room.visible_layers() == layers_before, "round-trip %s: слои идентичны" % rid)
                check(int(gs.player.stars) == stars_before, "round-trip %s: звёзды не списаны повторно" % rid)
                check(gs.room.current_repair_id() == ids[i + 1], "round-trip %s: текущий ремонт — %s" % [rid, ids[i + 1]])
        _drop_state(gs)


func _test_room_completed_at_revision() -> void:
        _current = "room_completed_at_revision"
        _dir_counter += 1
        var dir := "user://stage3_car_%d" % (_dir_counter + 24000)
        var p := _platform_for(dir)
        var gs: Node = _make_state(dir, true)
        check(_complete_story(gs, 3), "story_03 выполнен")
        check(bool(gs.try_repair("remove_boxes").ok), "remove_boxes выполнен")
        var entry: Dictionary = gs.room.completed["remove_boxes"]
        var at_expected: float = float(entry.get("completed_at", 0.0))
        var rev_expected: int = int(entry.get("revision", -1))
        _drop_state(gs)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var room_block: Dictionary = saved.get("room", {})
        var repairs: Dictionary = room_block.get("completed_repairs", {})
        check(repairs.has("remove_boxes"), "в файле есть completed_repairs.remove_boxes")
        if repairs.has("remove_boxes"):
                var e: Dictionary = repairs["remove_boxes"]
                check(absf(float(e.get("completed_at", 0.0)) - at_expected) < 0.01, "completed_at сохранён в файле")
                check(int(e.get("revision", -2)) == rev_expected, "revision сохранён в файле")
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "схема сохранения 7 (текущая)")


func _test_room_repeated_load_no_star_spend() -> void:
        _current = "room_repeated_load_no_star_spend"
        _dir_counter += 1
        var dir := "user://stage3_reload_%d" % (_dir_counter + 25000)
        var gs: Node = _make_state(dir, true)
        check(_complete_story(gs, 3), "story_03 выполнен")
        gs.economy.grant(0, 0, 2)
        check(bool(gs.try_repair("remove_boxes").ok), "remove_boxes выполнен")
        var stars_after: int = gs.player.stars
        gs.save_now()
        _drop_state(gs)
        for round_n in range(3):
                var gs2: Node = _make_state(dir)
                check(int(gs2.player.stars) == stars_after, "загрузка %d: звёзды не списаны повторно (%d)" % [round_n + 1, stars_after])
                check(gs2.room.completed_count() == 1, "загрузка %d: ремонт не повторился" % (round_n + 1))
                _drop_state(gs2)


func _test_room_block_not_passthrough_stub() -> void:
        _current = "room_block_not_passthrough_stub"
        _dir_counter += 1
        var src_dir := "user://stage3_stub_src_%d" % (_dir_counter + 26000)
        var dir := "user://stage3_stub_%d" % (_dir_counter + 26100)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        # база: живое сохранение текущего профиля, переформатированное в схему 2
        var gs: Node = _make_state(src_dir, true)
        check(_complete_story(gs, 3), "story_03 выполнен")
        gs.save_now()
        var v2: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        _drop_state(gs)
        v2["meta"]["schema_version"] = 2
        v2["meta"]["app_version"] = "0.2.0"
        v2["room"] = {"level": 7, "style": "rustic"}
        check(_write_json(p, SaveService.FILE_MAIN, v2), "сохранение схемы 2 с room.level=7 записано")

        var gs2: Node = _make_state(dir)
        check(bool(gs2.migrated_from_v2), "миграция v2 -> v3 выполнена")
        check(bool(gs2.migrated_from_v1) == false, "это НЕ миграция из v1")
        check(gs2.room.completed_count() == 0, "room.level не превращён в ремонты")
        # реальный ремонт после миграции: блок room сериализует RoomService
        gs2.economy.grant(0, 0, 1)
        check(bool(gs2.try_repair("remove_boxes").ok), "remove_boxes выполнен после миграции")
        _drop_state(gs2)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var room_block: Dictionary = saved.get("room", {})
        var repairs: Dictionary = room_block.get("completed_repairs", {})
        check(repairs.has("remove_boxes"), "room больше не перезаписывается заглушкой: ремонт в файле")
        var legacy: Dictionary = room_block.get("legacy", {})
        check(int(legacy.get("level", -1)) == 7, "старый room.level сохранён в legacy (7)")
        check(String(legacy.get("style", "")) == "rustic", "старое поле style сохранено в legacy")
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "файл перезаписан в схеме 8 (v2 -> v3 -> v4 -> v6 -> v7 -> v8)")


func _test_passthrough_blocks_schema3() -> void:
        _current = "passthrough_blocks_schema3"
        _dir_counter += 1
        var src_dir := "user://stage3_pass_src_%d" % (_dir_counter + 26500)
        var dir := "user://stage3_pass_%d" % (_dir_counter + 27000)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        # база: валидное сохранение схемы 3 с заполненными блоками
        var gs: Node = _make_state(src_dir, true)
        check(_complete_story(gs, 3), "story_03 выполнен")
        gs.save_now()
        var data: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        _drop_state(gs)
        data["tutorial"] = {"finished": true, "step": 9}
        data["inventory"] = {"items": [{"instance_id": "inv-9", "item_id": "wood_02", "count": 3}]}
        data["daily_rewards"] = {"last_claim_unix": 1700000500.0, "streak": 7}
        data["decor_collection"] = {"owned": ["decor_chair_01"]}
        data["seasonal"] = {"active": "autumn", "ends_at": 1700000999.0}
        data["another_future_block"] = {"payload": [1, 2, 3]}
        check(_write_json(p, SaveService.FILE_MAIN, data), "сохранение текущей схемы с заполненными блоками записано")
        var gs2: Node = _make_state(dir)
        check(bool(gs2.migrated_from_v2) == false and bool(gs2.migrated_from_v1) == false, "сохранение текущей схемы (5) загружается напрямую, без миграции")
        # этап 6: inventory под управлением InventoryService — предмет из
        # блока текущей схемы загружается в свой слот, длина добирается
        # до трёх ячеек пустыми
        check(gs2.get_inventory_capacity() == 3, "inventory: вместимость 3")
        check(gs2.get_inventory_used_count() == 1, "inventory: один предмет загружен")
        check(gs2.get_inventory_item(0) != null and String(gs2.get_inventory_item(0).item_id) == "wood_02",
                "inventory: предмет в слоте 0 (wood_02)")
        check(String(gs2.get_inventory_item(0).instance_id) == "inv-9", "inventory: instance_id загружен")
        check(gs2.inventory.is_empty_slot(1) and gs2.inventory.is_empty_slot(2), "inventory: слоты 1 и 2 пустые")
        gs2.save_now()
        _drop_state(gs2)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(bool((saved.get("tutorial", {}) as Dictionary).get("finished", false)), "tutorial.finished=true пережил round-trip")
        check(int(((saved.get("tutorial", {}) as Dictionary).get("legacy", {}) as Dictionary).get("step", -1)) == 9, "tutorial.step сохранён в legacy")
        # перезапись: InventoryService сериализует ровно три ячейки, порядок и
        # instance_id сохранены (двойной сериализации через passthrough нет)
        var inv3: Dictionary = saved.get("inventory", {})
        var inv_items3: Array = inv3.get("items", [])
        check(inv_items3.size() == 3, "inventory: при перезаписи ровно три ячейки")
        check(inv_items3[0] != null and String((inv_items3[0] as Dictionary).get("instance_id", "")) == "inv-9",
                "inventory: instance_id пережил round-trip (слот 0)")
        check(inv_items3[1] == null and inv_items3[2] == null, "inventory: порядок слотов сохранён (1 и 2 пусты)")
        check(absf(float((saved.get("daily_rewards", {}) as Dictionary).get("last_claim_unix", 0.0)) - 1700000500.0) < 0.01, "daily_rewards сохранён")
        check((saved.get("decor_collection", {}) as Dictionary).get("owned", []).size() == 1, "decor_collection сохранён")
        check(String((saved.get("seasonal", {}) as Dictionary).get("active", "")) == "autumn", "seasonal сохранён")
        check(saved.has("another_future_block"), "неизвестный блок сохранён")


func _test_migration_v2_to_v3() -> void:
        _current = "migration_v2_to_v3"
        _dir_counter += 1
        var src_dir := "user://stage3_v2v3_src_%d" % (_dir_counter + 27500)
        var dir := "user://stage3_v2v3_%d" % (_dir_counter + 28000)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        # база: живое сохранение с прогрессом, переформатированное в схему 2
        var gs: Node = _make_state(src_dir, true)
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        gs.board.place_item(ItemInstance.new("sewing_04"), 7)
        var stars_before: int = gs.player.stars
        gs.save_now()
        var v2: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        _drop_state(gs)
        v2["meta"]["schema_version"] = 2
        v2["meta"]["app_version"] = "0.2.0"
        v2["room"] = {"level": 0}
        v2["tutorial"] = {"finished": true}
        v2["custom_future_block"] = {"important": 42}
        check(_write_json(p, SaveService.FILE_MAIN, v2), "сохранение схемы 2 записано")

        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "v2-сохранение загрузилось")
        check(bool(gs2.migrated_from_v2), "профиль помечен как мигрированный из v2")
        check(bool(gs2.migrated_from_v1) == false, "v1-флаг не установлен")
        check(gs2.room.completed_count() == 0, "completed_repairs пуст (ремонты не выполняются автоматически)")
        check(int(gs2.player.stars) == stars_before, "звёзды не изменились при миграции")
        check(gs2.orders.completed_count() == 6, "выполненные заказы перенесены")
        check(gs2.board.get_item(7) != null, "предметы поля перенесены")
        check(gs2.progression.is_chain_unlocked("sewing"), "прогрессия: sewing открыт")
        check(gs2.progression.is_chain_unlocked("wood") == false, "wood закрыт (ремонтов нет)")
        _drop_state(gs2)

        # миграционное сохранение записано в схеме 3; данные не потеряны
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "main перезаписан в схеме 8")
        check(bool((saved.get("tutorial", {}) as Dictionary).get("finished", false)), "tutorial сохранён")
        check(saved.has("custom_future_block"), "неизвестный блок сохранён")
        var room_block: Dictionary = saved.get("room", {})
        check((room_block.get("completed_repairs", {}) as Dictionary).is_empty(), "completed_repairs пуст")
        check(int((room_block.get("legacy", {}) as Dictionary).get("level", -1)) == 0, "room.level=0 в legacy")
        var backup_text := p.read_save_file(SaveService.FILE_BACKUP)
        check(backup_text != "" and backup_text.find("\"schema_version\": 2") != -1, "backup версии 2 остался")

        # повторная загрузка — уже схема 3, без миграции; звёзды не списываются
        var gs3: Node = _make_state(dir)
        check(bool(gs3.migrated_from_v2) == false, "повторная загрузка — без миграции")
        check(int(gs3.player.stars) == stars_before, "повторная загрузка: звёзды не изменились")
        _drop_state(gs3)

        # идемпотентность мигратора v2 -> v3
        var gs4: Node = _make_state()
        var migrated: Dictionary = gs4.call("_migrate_v2_to_v3", v2)
        var migrated2: Dictionary = gs4.call("_migrate_v2_to_v3", migrated)
        check(migrated2.hash() == migrated.hash(), "двойная миграция v2 -> v3 не меняет результат")
        _drop_state(gs4)


func _test_migration_v1_to_v3_full_field() -> void:
        _current = "migration_v1_to_v3_full_field"
        _dir_counter += 1
        var dir := "user://stage3_v1full_%d" % (_dir_counter + 29000)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var v1 := _make_v1_save_full()
        check(_write_json(p, SaveService.FILE_MAIN, v1), "v1 с полностью заполненным полем записан (47 предметов)")

        var gs: Node = _make_state(dir)
        check(bool(gs.migrated_from_v1), "миграция v1 -> v2 -> v3 выполнена")
        check(int(gs.player.stars) == 0, "звёзды не начислены и не списаны")
        check(gs.board.count_items() == 47, "все 47 предметов сохранены")
        check(gs.board.find_generator_index("pantry") == -1, "pantry отложен (свободных клеток нет)")
        check(bool(gs.get_generator_service("pantry").pending_placement), "признак отложенного размещения установлен")
        check(gs.room.completed_count() == 0, "ремонты не выполнены автоматически")
        var main1: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(main1.get("meta", {}).get("schema_version", 0)) == 8, "итоговая схема — 8 (v2 -> v3 -> v4 -> v5 -> v6 -> v7 -> v8)")
        var room1: Dictionary = main1.get("room", {})
        check((room1.get("completed_repairs", {}) as Dictionary).is_empty(), "completed_repairs пуст после миграции")
        # последующее размещение pantry работает: освобождаем клетку.
        # Клетка 24 занята предметом 6 уровня (миграция сохраняет его),
        # поэтому генератор закрепляется в первой освободившейся клетке.
        var removed = gs.board.remove_item(5)
        check(removed != null, "клетка освобождена")
        gs.call("_try_place_pending_generators")
        check(gs.board.find_generator_index("pantry") == 5, "pantry размещён в освободившейся клетке 5")
        check(gs.board.get_item(24) != null and gs.board.get_item(24).instance_id == "v1-full-24", "предмет 6 уровня в клетке 24 не тронут")
        var ids_seen := {}
        var dup := 0
        for i in range(BOARD_SIZE):
                var it = gs.board.get_item(i)
                if it != null:
                        if ids_seen.has(it.instance_id):
                                dup += 1
                        ids_seen[it.instance_id] = true
        check(dup == 0, "дубликатов instance_id нет")
        check(gs.board.count_items() == 46, "предметов осталось 46 (один удалён тестом)")
        _drop_state(gs)


# ---------------------------------------------------------------- UI/интеграция

func _test_room_view_missing_png() -> void:
        _current = "room_view_missing_png"
        # Все финальные слои существуют по фиксированным путям и загружаются.
        for layer in RoomLayers.DRAW_ORDER:
                var path: String = RoomView.layer_texture_path(layer)
                check(path == "res://assets/room/%s.png" % layer, "путь слоя %s зафиксирован" % layer)
                check(ResourceLoader.exists(path), "PNG %s существует по точному пути" % layer)
                var texture := SpriteLoader.load_sprite(path)
                var alpha_ok := texture != null and (layer == "base" or texture.get_image().detect_alpha())
                check(texture != null and texture.get_size() == Vector2(1440, 1440) and alpha_ok,
                        "PNG %s загружен: 1440×1440 и корректный alpha" % layer)
        # RoomLayers: известные и неизвестные слои
        check(RoomLayers.is_known_layer("base") and RoomLayers.is_known_layer("finishing"), "известные слои распознаются")
        check(RoomLayers.is_known_layer("boxes_2") == false, "неизвестный слой не распознаётся")
        check(RoomLayers.INITIAL_VISIBLE.size() == 5, "начальный набор из 5 слоёв")
        # у каждого известного слоя есть заглушка
        for layer in RoomLayers.DRAW_ORDER:
                check(RoomView.PLACEHOLDERS.has(layer), "у слоя %s есть placeholder-геометрия" % layer)
        # RoomView строится и настраивается без PNG и без ошибок
        var view := RoomView.new()
        view.custom_minimum_size = Vector2(400.0, 400.0)
        _tree.root.add_child(view)
        view.setup(RoomLayers.INITIAL_VISIBLE)
        check(view.layers == RoomLayers.INITIAL_VISIBLE, "RoomView принимает начальный набор слоёв")
        var all_layers: Array[String] = []
        for layer in RoomLayers.DRAW_ORDER:
                all_layers.append(layer)
        view.setup(all_layers)
        check(view.layers.size() == RoomLayers.DRAW_ORDER.size(), "RoomView принимает полный набор слоёв")
        view.get_parent().remove_child(view)
        view.free()


func _test_room_switch_preserves_state() -> void:
        _current = "room_switch_preserves_state"
        # MainUi строится поверх автозагрузки GameState (единственный autoload).
        # Автозагрузка доступна как узел корня — прямой идентификатор на этапе
        # компиляции теста ещё не существует.
        var gs: Node = _tree.root.get_node("GameState")
        if gs != null and gs.get("board") == null:
                # автозагрузка добавлена в дерево, но _ready ещё не вызывался
                # (синхронный прогон без кадров) — инициализируем вручную,
                # как это делает _make_state для изолированных состояний
                gs.call("initialize_game")
        check(gs != null and gs.get("board") != null, "автозагрузка GameState инициализирована")
        if gs == null or gs.get("board") == null:
                return
        var packed: PackedScene = load(MAIN_SCENE_PATH)
        check(packed != null, "сцена main.tscn загружена")
        if packed == null:
                return
        var ui: Control = packed.instantiate() as Control
        _tree.root.add_child(ui)
        # _ready узлов доставляется отложенно (через очередь сообщений):
        # даём дереву несколько кадров, чтобы интерфейс построился
        for _frame in range(3):
                await _tree.process_frame
        check(ui.get("room_screen") != null, "RoomScreen создан (после кадров)")
        var board_before: Array = gs.board.to_dict()
        var wb_before: Dictionary = gs.get_generator_service("workshop_box").to_dict()
        var pt_before: Dictionary = gs.get_generator_service("pantry").to_dict()
        var orders_before: Dictionary = gs.orders.to_dict()
        # несколько переходов туда-обратно
        for _i in range(3):
                ui.call("show_room", true)
                check(bool(ui.get("in_room")), "экран комнаты показан")
                ui.call("show_room", false)
                check(bool(ui.get("in_room")) == false, "возврат к полю")
        check(gs.board.to_dict() == board_before, "переходы не меняют поле")
        check(gs.get_generator_service("workshop_box").to_dict() == wb_before, "заряды и таймеры workshop_box не меняются")
        check(gs.get_generator_service("pantry").to_dict() == pt_before, "заряды и таймеры pantry не меняются")
        check(gs.orders.to_dict() == orders_before, "заказы не меняются")
        check(gs.board == gs.get("board"), "второго BoardModel нет (поле то же)")
        # экран комнаты обновляется без ошибок
        ui.call("show_room", true)
        var room_screen: Object = ui.get("room_screen")
        room_screen.call("refresh")
        ui.call("show_room", false)
        ui.get_parent().remove_child(ui)
        ui.free()
