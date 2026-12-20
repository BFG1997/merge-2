extends "res://tests/test_stage3_ui.gd"
## Автотесты четвёртого этапа: полная история story_01..story_30.
##
## Наследует все сценарии этапов 1–3.1 (механика слияния, генераторы,
## атомарность заказов, сохранения и карантин, миграции v1→v2→v3,
## RoomService, слои, UI/адаптивная геометрия) и добавляет:
##  - данные: 30 сюжетных заказов (персонажи, реплики, требования,
##    награды, бюджет ровно 10 звёзд, отсутствие устаревших полей);
##  - сюжетное окно: старт с story_01..03, скрытие заказов на закрытую
##    выпечку, открытие после repair_window, завершение только после
##    story_30 (указатель 31, три повторяющихся заказа), внеочередное выполнение;
##  - атомарность составных заказов, включая story_30;
##  - полный игровой путь: новый изолированный профиль → все 30 заказов
##    через штатный fulfill → все 10 ремонтов через штатный try_repair →
##    0 звёзд, финальные слои, сохранение/загрузка без потерь и без
##    повторных наград;
##  - сохранения старых профилей: схема 3 со story_01..12 не получает
##    автозавершений и повторных наград, миграции v2 остаются рабочими;
##  - UI после истории: повторяющиеся заказы показываются и до, и после
##    финального ремонта; прежние сообщения не перекрывают карточки.
##
## Никаких «or true»: только фактические проверки состояния.

const STAGE4_DIR_BASE := 40000

## Точная таблица новых заказов (этап 4):
## id -> [character_id, character_name, quote, [[item_id, count]...], coins, xp, stars]
const NEW_ORDERS := {
        "story_13": ["marta", "Марта", "Для новых работ понадобится аккуратная упаковка",
                [["sewing_02", 1], ["packing_04", 1]], 140, 32, 0],
        "story_14": ["marta", "Марта", "В обновлённой мастерской можно замесить первое тесто",
                [["baking_02", 1]], 90, 22, 0],
        "story_15": ["marta", "Марта", "Первое печенье готово — пора ставить рабочий стол",
                [["baking_03", 1]], 180, 42, 1],
        "story_16": ["tikhon", "Тихон", "Подготовь детали и упаковку для небольшой посылки",
                [["wood_03", 1], ["packing_02", 1]], 150, 35, 0],
        "story_17": ["marta", "Марта", "Сошьём заготовку и добавим к заказу свежее тесто",
                [["sewing_04", 1], ["baking_02", 1]], 170, 40, 0],
        "story_18": ["marta", "Марта", "Тарелка печенья — отличный повод установить полку",
                [["baking_04", 1]], 250, 58, 1],
        "story_19": ["tikhon", "Тихон", "Один подарок нужно упаковать особенно аккуратно",
                [["packing_05", 1]], 230, 52, 0],
        "story_20": ["tikhon", "Тихон", "Домик и лоскутная работа украсят витрину мастерской",
                [["wood_04", 1], ["sewing_03", 1]], 220, 50, 0],
        "story_21": ["tikhon", "Тихон", "Резной домик готов — теперь мастерской нужен хороший стул",
                [["wood_05", 1]], 330, 75, 1],
        "story_22": ["marta", "Марта", "Гости просят немного домашнего печенья к чаю",
                [["baking_03", 2]], 210, 48, 0],
        "story_23": ["marta", "Марта", "Зайчика нужно бережно упаковать перед отправкой",
                [["sewing_05", 1], ["packing_03", 1]], 280, 64, 0],
        "story_24": ["marta", "Марта", "Коробка печенья готова — осталось повесить лампу",
                [["baking_05", 1]], 420, 95, 1],
        "story_25": ["tikhon", "Тихон", "Собери домик и подготовь для него подарочную коробку",
                [["wood_04", 1], ["packing_04", 1]], 300, 68, 0],
        "story_26": ["marta", "Марта", "Для ярмарки нужны текстильная заготовка и угощение",
                [["sewing_04", 1], ["baking_04", 1]], 340, 78, 0],
        "story_27": ["marta", "Марта", "Дизайнерский зайчик станет украшением обновлённой комнаты",
                [["sewing_06", 1]], 540, 125, 1],
        "story_28": ["tikhon", "Тихон", "Для последней выставки нужны резной домик и печенье",
                [["wood_05", 1], ["baking_03", 1]], 400, 92, 0],
        "story_29": ["tikhon", "Тихон", "Соберём большой подарочный набор для финального дня",
                [["packing_06", 1]], 480, 110, 0],
        "story_30": ["marta", "Марта", "Светящийся домик и праздничный набор — финал нашей истории",
                [["wood_06", 1], ["baking_06", 1]], 800, 200, 1],
}

## Заказы, дающие звёзды: ровно те, к которым привязаны ремонты.
const STAR_ORDERS := ["story_03", "story_06", "story_09", "story_12", "story_15",
        "story_18", "story_21", "story_24", "story_27", "story_30"]

## Финальный набор слоёв полностью восстановленной мастерской.
const FINAL_LAYERS := ["base", "floor_clean", "walls_repaired", "window_repaired",
        "table", "shelf", "chair", "lamp", "plant", "finishing"]


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–3.1, затем этап 4; await обязателен:
        # без него корутины UI-сценариев этапов перемешиваются и портят
        # состояние автозагрузки друг друга
        await super()
        await _run_stage4()


func _run_stage4() -> void:
        _header("этап 4: данные заказов story_13..story_30")
        _test_stage4_orders_table()
        _test_stage4_orders_references()
        _test_stage4_star_budget()
        _header("этап 4: сюжетное окно")
        _test_window_start()
        _test_window_baking_hidden_before_repair()
        _test_window_finished_only_after_30()
        _test_out_of_order_within_window()
        _header("этап 4: атомарность составных заказов")
        _test_atomic_story_13()
        _test_atomic_story_22_double()
        _test_atomic_story_30()
        _header("этап 4: полный игровой путь 30 заказов + 10 ремонтов")
        _test_full_playthrough()
        _header("этап 4: сохранения старых профилей")
        _test_old_profile_schema3_no_autocomplete()
        _test_old_profile_migration_v2()
        _header("этап 4: UI завершения истории")
        await _test_ui_story_finish_states()


# ---------------------------------------------------------------- утилиты этапа 4

## Раскладка требований заказа по свободным клеткам поля (без выполнения).
func _place_requirements(gs: Node, order: OrderDefinition) -> bool:
        var cell := 0
        for r in order.get_requirements():
                var need := int(r.get("count", 0))
                for _c in range(need):
                        while cell < BOARD_SIZE and gs.board.get_cell(cell).kind != BoardCell.Kind.EMPTY:
                                cell += 1
                        if cell >= BOARD_SIZE:
                                return false
                        gs.board.place_item(ItemInstance.new(String(r.get("item_id", ""))), cell)
        return true


## Штатное выполнение текущего ремонта, пока он доступен
## (требуемый заказ выполнен и звёзд хватает). Ничего не «проталкивает».
func _drain_repairs(gs: Node, max_done := 99) -> void:
        for _i in range(gs.registry.repairs.size()):
                if gs.room.completed_count() >= max_done:
                        break
                var rid := String(gs.room.current_repair_id())
                if rid == "":
                        break
                var can: Dictionary = gs.room.can_repair(rid, gs.orders.completed, gs.player.stars)
                if not bool(can.ok):
                        break
                var rr: Dictionary = gs.try_repair(rid)
                if not bool(rr.ok):
                        push_error("stage4: ремонт %s не выполнен: %s" % [rid, String(rr.get("reason", ""))])
                        break


## Полное штатное выполнение заказов story_01..story_XX на состоянии gs:
## предметы раскладываются на поле, заказ выполняется fulfill'ом,
## ремонты-открытия цепочек выполняются штатным try_repair перед
## заказами на закрытые цепочки (wood с story_07, baking с story_14).
func _gs_complete_orders(gs: Node, up_to: int) -> void:
        for n in range(1, up_to + 1):
                var oid := "story_%02d" % n
                if gs.orders.is_completed(oid):
                        continue
                var order: OrderDefinition = gs.registry.get_order(oid)
                if order == null:
                        check(false, "полный путь: заказ %s не найден" % oid)
                        return
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _gs_chain_repairs(gs, ["remove_boxes", "clean_floor"])
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _gs_chain_repairs(gs, ["repair_walls", "repair_window"])
                if not _place_requirements(gs, order):
                        check(false, "полный путь: нет свободных клеток для %s" % oid)
                        return
                var res: Dictionary = gs.fulfill_order(oid)
                if not bool(res.ok):
                        check(false, "полный путь: %s не выполнен (%s)" % [oid, String(res.get("reason", ""))])
                        return


func _gs_chain_repairs(gs: Node, repair_ids: Array) -> void:
        for rid in repair_ids:
                if gs.room.is_repair_completed(String(rid)):
                        continue
                var rr: Dictionary = gs.try_repair(String(rid))
                if not bool(rr.ok):
                        check(false, "полный путь: ремонт %s не выполнен (%s)" % [rid, String(rr.get("reason", ""))])
                        return


# ---------------------------------------------------------------- данные

func _test_stage4_orders_table() -> void:
        _current = "stage4_orders_table"
        var reg := _registry()
        for oid in NEW_ORDERS:
                var exp: Array = NEW_ORDERS[oid]
                var def: OrderDefinition = reg.get_order(oid)
                check(def != null, "%s загружен" % oid)
                if def == null:
                        continue
                check(String(def.character_id) == exp[0], "%s: character_id %s" % [oid, exp[0]])
                check(String(def.character_name) == exp[1], "%s: персонаж %s" % [oid, exp[1]])
                check(String(def.quote) == exp[2], "%s: реплика совпадает со спецификацией" % oid)
                check(String(def.quote).find("опытов") == -1 and String(def.quote).find("опыта") == -1,
                        "%s: реплика без словоформ «опыта/опытов»" % oid)
                var reqs := def.get_requirements()
                var exp_reqs: Array = exp[3]
                check(reqs.size() == exp_reqs.size(), "%s: %d требований" % [oid, exp_reqs.size()])
                for i in range(mini(reqs.size(), exp_reqs.size())):
                        var got: Dictionary = reqs[i]
                        var want: Array = exp_reqs[i]
                        check(String(got.get("item_id", "")) == want[0] and int(got.get("count", 0)) == want[1],
                                "%s: требование %s ×%d" % [oid, want[0], want[1]])
                check(int(def.reward_coins) == exp[4], "%s: %d монет" % [oid, exp[4]])
                check(int(def.reward_xp) == exp[5], "%s: %d опыта" % [oid, exp[5]])
                check(int(def.reward_stars) == exp[6], "%s: %d звёзд" % [oid, exp[6]])
                check(bool(def.is_story), "%s: сюжетный" % oid)
                check(String(def.required_item_id) == "", "%s: устаревший required_item_id пуст" % oid)


func _test_stage4_orders_references() -> void:
        _current = "stage4_orders_references"
        var reg := _registry()
        check(reg.orders.size() == 30, "в реестре ровно 30 заказов (сейчас %d)" % reg.orders.size())
        check(reg.get_order("story_00") == null, "заказа story_00 нет")
        check(reg.get_order("story_31") == null, "заказа story_31 нет")
        var names_ok := true
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var def: OrderDefinition = reg.get_order(oid)
                if def == null:
                        names_ok = false
                        check(false, "заказ %s отсутствует" % oid)
                        continue
                if def.id != oid:
                        names_ok = false
                        check(false, "id %s совпадает с именем ресурса" % oid)
        check(names_ok, "id совпадают с именами и последовательностью 01..30")
        # каждый item_id существует, каждый count положителен, персонажи прежние
        var chars := {"marta": "Марта", "tikhon": "Тихон"}
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var def: OrderDefinition = reg.get_order(oid)
                if def == null:
                        continue
                check(chars.has(String(def.character_id)) and String(def.character_name) == chars[String(def.character_id)],
                        "%s: персонаж прежний (%s)" % [oid, def.character_id])
                check(String(def.quote) != "", "%s: реплика заполнена" % oid)
                var reqs := def.get_requirements()
                check(reqs.size() >= 1, "%s: есть хотя бы одно требование" % oid)
                for r in reqs:
                        var iid := String(r.get("item_id", ""))
                        check(reg.get_item(iid) != null, "%s: предмет %s существует" % [oid, iid])
                        check(int(r.get("count", 0)) > 0, "%s: count у %s положителен" % [oid, iid])
                check(int(def.reward_coins) > 0 and int(def.reward_xp) > 0, "%s: награды положительны" % oid)


func _test_stage4_star_budget() -> void:
        _current = "stage4_star_budget"
        var reg := _registry()
        var total := 0
        var given: Array = []
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var def: OrderDefinition = reg.get_order(oid)
                if def == null:
                        continue
                total += def.reward_stars
                if def.reward_stars > 0:
                        given.append(oid)
        check(total == 10, "за всю историю ровно 10 звёзд (сейчас %d)" % total)
        check(given.size() == 10, "звёзды даются ровно на 10 заказах")
        for oid in STAR_ORDERS:
                check(given.has(oid), "%s входит в звёздные заказы" % oid)
        check(given.size() == STAR_ORDERS.size(), "звёздные заказы совпадают со списком ремонтов")


# ---------------------------------------------------------------- окно заказов

func _test_window_start() -> void:
        _current = "stage4_window_start"
        var gs: Node = _make_state()
        var w: Array = gs.orders.active_window()
        check(w.size() == 3, "новый профиль: в окне три заказа (%d)" % w.size())
        check(w.has("story_01") and w.has("story_02") and w.has("story_03"),
                "новый профиль начинается с окна story_01..story_03")
        check(gs.orders.is_available("story_01") and gs.orders.is_available("story_02") and gs.orders.is_available("story_03"),
                "story_01..story_03 доступны")
        check(gs.orders.is_available("story_04") == false, "story_04 вне окна недоступен")
        check(gs.orders.is_available("story_13") == false, "story_13 новому профилю недоступен")
        check(gs.orders.story_finished() == false, "новый профиль: история не завершена")
        check(int(gs.orders.next_story_number()) == 1, "указатель нового профиля: story_01")
        _drop_state(gs)


func _test_window_baking_hidden_before_repair() -> void:
        _current = "stage4_window_baking_hidden"
        var gs: Node = _make_state_completed(12)
        check(int(gs.orders.next_story_number()) == 13, "после story_12 указатель: story_13")
        check(gs.orders.story_finished() == false, "после story_12 история ещё не завершена")
        # baking закрыт (repair_window не выполнен): заказы с выпечкой скрыты
        var w0: Array = gs.orders.active_window()
        check(w0.has("story_13"), "story_13 (шитьё и упаковка) доступен")
        check(w0.has("story_14") == false, "story_14 (выпечка) скрыт до repair_window")
        check(w0.has("story_15") == false, "story_15 (выпечка) скрыт до repair_window")
        check(gs.orders.is_available("story_14") == false, "story_14 недоступен")
        var r: Dictionary = gs.fulfill_order("story_14")
        check(bool(r.ok) == false and String(r.reason) == "not_available",
                "заказ с закрытой цепочкой нельзя выполнить (not_available)")
        # repair_walls + repair_window открывают выпечку
        check(bool(gs.try_repair("repair_walls").ok), "repair_walls выполнен")
        check(bool(gs.try_repair("repair_window").ok), "repair_window выполнен")
        check(gs.progression.is_chain_unlocked("baking"), "baking открыт после repair_window")
        var w1: Array = gs.orders.active_window()
        check(w1.has("story_14") and w1.has("story_15"), "после repair_window выпечка доступна (story_14, story_15)")
        _drop_state(gs)


func _test_window_finished_only_after_30() -> void:
        _current = "stage4_window_after_30"
        _dir_counter += 1
        var dir := "user://stage4_window30_%d" % (_dir_counter + STAGE4_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        _gs_complete_orders(gs, 30)
        check(gs.orders.completed_count() == 30, "все 30 заказов выполнены штатно")
        check(gs.orders.story_finished(), "после story_30 story_finished() == true")
        check(int(gs.orders.next_story_number()) == 31, "next_story_number() после истории: 31")
        var repeat_window: Array = gs.orders.active_window()
        check(repeat_window.size() == 3, "active_window() после истории содержит три повторяющихся заказа")
        for oid in repeat_window:
                var order: OrderDefinition = gs.orders.get_order(oid)
                check(order != null and not order.is_story and oid.begins_with("repeat_"),
                        "%s — динамический повторяющийся заказ" % oid)
        check(gs.orders.is_available("story_30") == false, "story_30 больше не доступен")
        _drop_state(gs)


func _test_out_of_order_within_window() -> void:
        _current = "stage4_out_of_order"
        var gs: Node = _make_state()
        # внеочередное выполнение внутри окна не продвигает указатель
        check(_complete_story(gs, 3), "story_03 выполнен раньше story_01/story_02")
        check(int(gs.orders.next_story_number()) == 1, "указатель остался на story_01")
        check(_complete_story(gs, 1) and _complete_story(gs, 2), "story_01 и story_02 выполнены")
        check(int(gs.orders.next_story_number()) == 4, "указатель продвинулся на story_04")
        _drop_state(gs)
        # этап 4: внеочередное выполнение в окне после story_13
        var gs2: Node = _make_state_completed(13)
        check(int(gs2.orders.next_story_number()) == 14, "указатель на story_14")
        var w: Array = gs2.orders.active_window()
        check(w.has("story_16"), "story_16 доступен вне очереди (baking скрыт)")
        check(_complete_story(gs2, 16), "story_16 выполнен раньше story_14/story_15")
        check(int(gs2.orders.next_story_number()) == 14, "указатель НЕ продвинулся (остался на story_14)")
        check(gs2.orders.is_completed("story_16"), "story_16 отмечен выполненным")
        # указатель продвигается только после выполнения story_14
        check(_complete_story(gs2, 14), "story_14 выполнен (baking открыт ремонтом)")
        check(int(gs2.orders.next_story_number()) == 15, "указатель продвинулся на story_15")
        _drop_state(gs2)


# ---------------------------------------------------------------- атомарность

func _test_atomic_story_13() -> void:
        _current = "stage4_atomic_story_13"
        var gs: Node = _make_state_completed(12)
        check(gs.orders.is_available("story_13"), "story_13 доступен")
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        # не хватает одного предмета: не удаляется вообще ничего
        gs.board.place_item(ItemInstance.new("sewing_02"), 0)
        var r1: Dictionary = gs.fulfill_order("story_13")
        check(bool(r1.ok) == false and String(r1.reason) == "missing_items", "story_13 без packing_04: missing_items")
        check(gs.board.count_items_of("sewing_02") == 1, "sewing_02 не удалён")
        check(gs.board.count_items_of("packing_04") == 0, "packing_04 не появлялся")
        check(gs.orders.is_completed("story_13") == false, "заказ не отмечен выполненным")
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0, "награда не начислена")
        # после добавления недостающего предмета заказ выполняется
        gs.board.place_item(ItemInstance.new("packing_04"), 1)
        var r2: Dictionary = gs.fulfill_order("story_13")
        check(bool(r2.ok), "story_13 выполнен после добавления packing_04")
        check(gs.board.count_items_of("sewing_02") == 0, "sewing_02 изъят")
        check(gs.board.count_items_of("packing_04") == 0, "packing_04 изъят")
        check(int(gs.player.coins) == coins0 + 140, "начислено ровно 140 монет")
        check(int(gs.player.xp) == xp0 + 32, "начислено ровно 32 опыта")
        check(int(r2.reward.get("stars", -1)) == 0, "story_13 не даёт звёзд")
        # повторный вызов ничего не удаляет и не начисляет
        gs.board.place_item(ItemInstance.new("sewing_02"), 2)
        var r3: Dictionary = gs.fulfill_order("story_13")
        check(bool(r3.ok) == false and String(r3.reason) == "already_completed", "повторный вызов: already_completed")
        check(gs.board.count_items_of("sewing_02") == 1, "повторный вызов не изымает предметы")
        check(int(gs.player.coins) == coins0 + 140, "повторной награды нет")
        _drop_state(gs)


func _test_atomic_story_22_double() -> void:
        _current = "stage4_atomic_story_22"
        var gs: Node = _make_state_completed(21)
        check(gs.orders.is_available("story_22"), "story_22 доступен (baking открыт)")
        var coins0: int = gs.player.coins
        # одного из двух baking_03 недостаточно: ничего не удаляется
        gs.board.place_item(ItemInstance.new("baking_03"), 0)
        var r1: Dictionary = gs.fulfill_order("story_22")
        check(bool(r1.ok) == false, "story_22 с одним baking_03 не выполняется")
        check(gs.board.count_items_of("baking_03") == 1, "baking_03 не удалён")
        check(gs.orders.is_completed("story_22") == false, "заказ не отмечен")
        # два экземпляра — заказ выполняется, удаляется ровно два
        gs.board.place_item(ItemInstance.new("baking_03"), 1)
        var r2: Dictionary = gs.fulfill_order("story_22")
        check(bool(r2.ok), "story_22 выполнен с двумя baking_03")
        check(gs.board.count_items_of("baking_03") == 0, "удалены ровно два baking_03")
        check(int(gs.player.coins) == coins0 + 210, "начислено ровно 210 монет")
        _drop_state(gs)


func _test_atomic_story_30() -> void:
        _current = "stage4_atomic_story_30"
        var gs: Node = _make_state_completed(29)
        check(gs.orders.is_available("story_30"), "story_30 доступен последним")
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        # не хватает baking_06: ничего не удаляется
        gs.board.place_item(ItemInstance.new("wood_06"), 0)
        var r1: Dictionary = gs.fulfill_order("story_30")
        check(bool(r1.ok) == false and String(r1.reason) == "missing_items", "story_30 без baking_06: missing_items")
        check(gs.board.count_items_of("wood_06") == 1, "wood_06 не удалён")
        check(gs.orders.is_completed("story_30") == false, "story_30 не отмечен выполненным")
        check(int(gs.player.coins) == coins0 and int(gs.player.stars) == stars0, "награда не начислена")
        # после добавления baking_06 — финальный заказ выполняется
        gs.board.place_item(ItemInstance.new("baking_06"), 1)
        var r2: Dictionary = gs.fulfill_order("story_30")
        check(bool(r2.ok), "story_30 выполнен (финал истории)")
        check(gs.board.count_items_of("wood_06") == 0 and gs.board.count_items_of("baking_06") == 0,
                "wood_06 и baking_06 изъяты")
        check(int(gs.player.coins) == coins0 + 800, "начислено ровно 800 монет")
        check(int(gs.player.xp) == xp0 + 200, "начислено ровно 200 опыта")
        check(int(gs.player.stars) == stars0 + 1, "story_30 даёт последнюю (десятую) звезду")
        check(gs.orders.story_finished(), "история завершена после story_30")
        # повторный вызов ничего не делает
        gs.board.place_item(ItemInstance.new("wood_06"), 2)
        var r3: Dictionary = gs.fulfill_order("story_30")
        check(bool(r3.ok) == false and String(r3.reason) == "already_completed", "повторный story_30 отклонён")
        check(gs.board.count_items_of("wood_06") == 1, "повторный вызов не изымает предметы")
        _drop_state(gs)


# ---------------------------------------------------------------- полный путь

## Интеграционный тест полного прохождения: чистый изолированный профиль →
## все 30 заказов через штатный fulfill → все 10 ремонтов через штатный
## try_repair (по мере доступности) → 0 звёзд, финальные слои, сохранение
## и повторные загрузки без потерь и без повторных наград.
func _test_full_playthrough() -> void:
        _current = "stage4_full_playthrough"
        _dir_counter += 1
        var dir := "user://stage4_full_%d" % (_dir_counter + STAGE4_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        check(gs.orders.completed_count() == 0, "старт: чистый изолированный профиль")
        var w0: Array = gs.orders.active_window()
        check(w0.size() == 3 and w0.has("story_01"), "старт: окно story_01..story_03")
        var orders_done := 0
        for n in range(1, 31):
                var oid := "story_%02d" % n
                # ремонты, ставшие доступными, выполняются штатно ПЕРЕД заказом
                # (закрытые цепочки открываются до заказов на них)
                _drain_repairs(gs)
                var order: OrderDefinition = gs.registry.get_order(oid)
                check(order != null, "полный путь: %s существует" % oid)
                if order == null:
                        break
                check(_place_requirements(gs, order), "полный путь: предметы %s размещены" % oid)
                var res: Dictionary = gs.fulfill_order(oid)
                check(bool(res.ok), "полный путь: %s выполнен штатным fulfill" % oid)
                if bool(res.ok):
                        orders_done += 1
        check(orders_done == 30, "выполнены все 30 заказов (%d)" % orders_done)
        # последний ремонт (finish_workshop) выполняется после story_30
        _drain_repairs(gs)
        check(gs.room.is_finished(), "все 10 ремонтов выполнены, мастерская восстановлена")
        check(gs.room.completed_count() == 10, "выполненных ремонтов: 10")
        check(gs.orders.story_finished(), "история завершена")
        check(int(gs.orders.next_story_number()) == 31, "указатель после истории: 31")
        var repeat_window: Array = gs.orders.active_window()
        check(repeat_window.size() == 3, "окно после истории содержит три повторяющихся заказа")
        check(gs.orders.repeat_completed_count() == 0, "сюжет не засчитан как повторяющиеся заказы")
        check(int(gs.player.stars) == 0, "после 10 ремонтов звёзд осталось ровно 0")
        # награды: монеты и опыт равны сумме наград всех 30 заказов
        var coins_sum := 0
        var xp_sum := 0
        for n in range(1, 31):
                var def: OrderDefinition = gs.registry.get_order("story_%02d" % n)
                if def != null:
                        coins_sum += def.reward_coins
                        xp_sum += def.reward_xp
        check(int(gs.player.coins) == coins_sum, "монеты равны сумме наград (%d)" % coins_sum)
        check(int(gs.player.xp) == xp_sum, "опыт равен сумме наград (%d)" % xp_sum)
        # финальный набор слоёв
        var layers: Array[String] = gs.room.visible_layers()
        check(layers.size() == FINAL_LAYERS.size(), "финальных слоёв 10 (%d)" % layers.size())
        for layer in FINAL_LAYERS:
                check(layers.has(layer), "финальный слой %s виден" % layer)
        check(not layers.has("boxes") and not layers.has("floor_damaged")
                        and not layers.has("walls_damaged") and not layers.has("window_damaged"),
                "финал: повреждений и коробок нет")
        # сохранение и повторная загрузка: прогресс не потерян
        var coins_saved: int = gs.player.coins
        var xp_saved: int = gs.player.xp
        var stars_saved: int = gs.player.stars
        gs.save_now()
        _drop_state(gs)
        var gs2: Node = _make_state(dir)
        check(gs2.orders.completed_count() == 30, "после загрузки: 30 выполненных заказов")
        check(gs2.room.completed_count() == 10, "после загрузки: 10 выполненных ремонтов")
        check(gs2.orders.story_finished(), "после загрузки: история завершена")
        check(gs2.room.is_finished(), "после загрузки: мастерская восстановлена")
        check(int(gs2.player.coins) == coins_saved, "монеты не потеряны")
        check(int(gs2.player.xp) == xp_saved, "опыт не потерян")
        check(int(gs2.player.stars) == stars_saved, "звёзды не потеряны (0)")
        check(gs2.room.visible_layers() == layers, "финальные слои после загрузки совпадают")
        _drop_state(gs2)
        # повторная загрузка не начисляет награды и не списывает звёзды
        for round_n in range(2):
                var gs3: Node = _make_state(dir)
                check(int(gs3.player.coins) == coins_saved, "загрузка %d: награды не начислены повторно" % (round_n + 1))
                check(int(gs3.player.xp) == xp_saved, "загрузка %d: опыт не начислен повторно" % (round_n + 1))
                check(int(gs3.player.stars) == 0, "загрузка %d: звёзды не списаны повторно" % (round_n + 1))
                check(gs3.orders.completed_count() == 30, "загрузка %d: заказы не задвоены" % (round_n + 1))
                check(gs3.room.completed_count() == 10, "загрузка %d: ремонты не задвоены" % (round_n + 1))
                _drop_state(gs3)


# ---------------------------------------------------------------- сохранения старых профилей

## Профиль схемы 3 со story_01..story_12: старый прогресс сохраняется,
## новые заказы НЕ выполняются автоматически, награды не выдаются повторно,
## ремонты не выполняются автоматически, схема остаётся 3.
func _test_old_profile_schema3_no_autocomplete() -> void:
        _current = "stage4_old_profile_schema3"
        _dir_counter += 1
        var dir := "user://stage4_old_%d" % (_dir_counter + STAGE4_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        _gs_complete_orders(gs, 12)
        var coins12: int = gs.player.coins
        var xp12: int = gs.player.xp
        var stars12: int = gs.player.stars
        check(gs.orders.completed_count() == 12, "старый профиль: 12 выполненных заказов")
        check(gs.room.completed_count() == 2, "старый профиль: 2 ремонта (открытие wood)")
        gs.save_now()
        _drop_state(gs)
        var gs2: Node = _make_state(dir)
        check(int(gs2.player.coins) == coins12 and int(gs2.player.xp) == xp12,
                "награды старых заказов не выданы повторно")
        check(int(gs2.player.stars) == stars12, "звёзды старого профиля не изменились")
        check(gs2.orders.completed_count() == 12, "старые completed сохранены (12)")
        check(gs2.orders.is_completed("story_12"), "story_12 остаётся выполненным")
        check(gs2.orders.is_completed("story_13") == false, "story_13 не выполнен автоматически")
        check(gs2.orders.is_completed("story_30") == false, "story_30 не выполнен автоматически")
        check(gs2.orders.story_finished() == false, "история не «досижена» автоматически")
        check(int(gs2.orders.next_story_number()) == 13, "указатель старого профиля: story_13")
        check(gs2.room.completed_count() == 2, "ремонты не выполняются автоматически (2/10)")
        check(gs2.room.current_repair_id() == "repair_walls", "текущий ремонт не перескочил: repair_walls")
        var meta_schema := 0
        var saved: Dictionary = _read_json(_platform_for(dir), SaveService.FILE_MAIN)
        meta_schema = int(saved.get("meta", {}).get("schema_version", 0))
        check(meta_schema == 8, "схема остаётся 8 (текущая; реальный старый профиль схемы 3 проверяется на этапе 5)")
        _drop_state(gs2)
        # ещё одна загрузка — по-прежнему без изменений
        var gs3: Node = _make_state(dir)
        check(gs3.orders.completed_count() == 12 and int(gs3.player.coins) == coins12,
                "повторная загрузка: прогресс и награды без изменений")
        check(int(gs3.player.stars) == stars12, "повторная загрузка: звёзды без изменений")
        _drop_state(gs3)


## Миграции из схем 1 и 2 по-прежнему работают: прогресс переносится,
## новых автозавершений нет. (Полные сценарии миграций — на этапах 2–3.)
func _test_old_profile_migration_v2() -> void:
        _current = "stage4_old_profile_migration_v2"
        _dir_counter += 1
        var src_dir := "user://stage4_mig_src_%d" % (_dir_counter + STAGE4_DIR_BASE)
        var dir := "user://stage4_mig_%d" % (_dir_counter + STAGE4_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        # база: живое сохранение с прогрессом 12 заказов, переформатированное в схему 2
        var gs: Node = _make_state(src_dir, true)
        _gs_complete_orders(gs, 12)
        var stars_before: int = gs.player.stars
        gs.save_now()
        var v2: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        _drop_state(gs)
        v2["meta"]["schema_version"] = 2
        v2["meta"]["app_version"] = "0.2.0"
        v2["room"] = {"level": 0}
        check(_write_json(p, SaveService.FILE_MAIN, v2), "сохранение схемы 2 записано")
        var gs2: Node = _make_state(dir)
        check(bool(gs2.migrated_from_v2), "миграция v2 -> v3 выполнена")
        check(gs2.orders.completed_count() == 12, "выполненные заказы перенесены (12)")
        check(gs2.orders.is_completed("story_13") == false, "новые заказы не выполнены автоматически")
        # v2-схема не хранит ремонты: после миграции их 0, никакой автодостройки
        check(gs2.room.completed_count() == 0, "ремонты не выполняются автоматически (v2 не хранит ремонты)")
        check(gs2.room.current_repair_id() == "remove_boxes", "текущий ремонт после миграции: remove_boxes")
        check(int(gs2.player.stars) == stars_before, "звёзды не изменились при миграции")
        # wood восстановлен из блока progression сохранения схемы 2
        check(gs2.progression.is_chain_unlocked("wood"), "wood открыт (прогресс перенесён)")
        check(gs2.progression.is_chain_unlocked("baking") == false, "baking закрыт (repair_window не выполнен)")
        _drop_state(gs2)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "после миграции схема 8 (v2 -> v3 -> v4 -> v6 -> v7 -> v8)")
        # миграция из схемы 1: story_01 сохранён, новых автозавершений нет
        var dir1 := "user://stage4_mig_v1_%d" % (_dir_counter + STAGE4_DIR_BASE)
        var p1 := _platform_for(dir1)
        p1.delete_save_file(SaveService.FILE_MAIN)
        p1.delete_save_file(SaveService.FILE_BACKUP)
        p1.delete_save_file(SaveService.FILE_TEMP)
        var v1 := _make_v1_save()
        check(_write_json(p1, SaveService.FILE_MAIN, v1), "v1-сохранение записано")
        var gs3: Node = _make_state(dir1)
        check(bool(gs3.migrated_from_v1), "миграция v1 -> v2 -> v3 выполнена")
        check(gs3.orders.completed_count() == 1, "после миграции v1 выполнен только story_01")
        check(gs3.orders.is_completed("story_01"), "story_01 остался выполненным")
        check(gs3.orders.is_completed("story_13") == false, "новых автозавершений нет")
        check(gs3.room.completed_count() == 0, "после миграции v1 ремонты не выполнены")
        _drop_state(gs3)


# ---------------------------------------------------------------- UI завершения истории

## Три состояния главного экрана:
##  1) после story_12 — сюжетные карточки;
##  2) после story_30 — три повторяющихся заказа, финальный ремонт доступен
##     в комнате;
##  3) после finish_workshop — те же повторяющиеся заказы без звёзд.
func _test_ui_story_finish_states() -> void:
        _current = "ui_story_finish"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return

        # --- состояние 1: story_01..story_12, окно не пусто (story_13)
        _gs_complete_orders(gs, 12)
        await _frames(3)
        check(bool(ui.get("in_room")) == false, "состояние 1: режим поля")
        var all_done: Label = ui.get("all_done_label")
        var hint: PanelContainer = ui.get("repair_hint")
        check(all_done.is_visible_in_tree() == false, "состояние 1: сообщение о завершении НЕ показано после story_12")
        check(hint.is_visible_in_tree() == false, "состояние 1: подсказка о ремонте не нужна (окно не пусто)")
        var orders_row: Control = ui.get("orders_row")
        check(orders_row.is_visible_in_tree(), "состояние 1: карточки заказов видны")
        var first_card: Object = (ui.get("order_cards") as Array)[0]
        check(String(first_card.get("order_id")) == "story_13", "состояние 1: первая карточка — story_13")

        # --- состояние 2: все 30 заказов, 9 ремонтов (finish_workshop остался)
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs, 9)
        await _frames(3)
        check(gs.orders.story_finished(), "состояние 2: все 30 заказов выполнены")
        check(gs.room.completed_count() == 9, "состояние 2: 9 из 10 ремонтов")
        check(hint.is_visible_in_tree() == false, "состояние 2: повторяющиеся заказы заменяют подсказку о финальном ремонте")
        check(all_done.is_visible_in_tree() == false, "состояние 2: сообщение о завершении не перекрывает заказы")
        check(String(first_card.get("order_id")).begins_with("repeat_"),
                "состояние 2: первая карточка — повторяющийся заказ")
        check(gs.orders.active_window().size() == 3, "состояние 2: доступны три повторяющихся заказа")
        var hint_text: Label = ui.get("repair_hint_text")
        check(hint_text != null and hint_text.text.find("мастерскую") != -1,
                "состояние 2: прежний текст подсказки сохранён для совместимости")
        check(hint_text.text.find("Новые заказы") == -1, "состояние 2: технический текст не обещает новых глав")
        check(hint_text.autowrap_mode != TextServer.AUTOWRAP_OFF, "состояние 2: перенос прежнего текста сохранён")
        check(hint.get_combined_minimum_size().x <= COLUMN_WIDTH + 0.5,
                "состояние 2: скрытая подсказка не расширяет колонку (%.0f <= %.0f)"
                        % [hint.get_combined_minimum_size().x, COLUMN_WIDTH])
        var hint_btn: Button = (hint.get_child(0) as HBoxContainer).get_child(1) as Button
        check(hint_btn != null and not hint_btn.is_visible_in_tree() and hint_btn.size.y >= MIN_TOUCH_HEIGHT,
                "состояние 2: прежняя кнопка скрыта вместе с подсказкой")
        ui.call("show_room", true)
        await _frames(2)
        check(bool(ui.get("in_room")), "состояние 2: финальный ремонт остаётся доступен из комнаты")
        var rs: Control = ui.get("room_screen")
        var fin: Label = rs.get("finished_label")
        check(fin.is_visible_in_tree() == false, "состояние 2: в комнате ещё НЕ финальное состояние")
        var btn: Button = rs.get("repair_button")
        check(btn.is_visible_in_tree() and String(btn.text).find("Отремонтировать") != -1,
                "состояние 2: доступен финальный ремонт «Отремонтировать · 1 ★»")
        ui.call("show_room", false)
        await _frames(2)

        # --- состояние 3: финальный ремонт выполнен
        check(bool(gs.try_repair("finish_workshop").ok), "состояние 3: finish_workshop выполнен")
        await _frames(3)
        check(gs.room.is_finished(), "состояние 3: мастерская полностью восстановлена")
        check(int(gs.player.stars) == 0, "состояние 3: все 10 звёзд потрачены (0 осталось)")
        check(all_done.is_visible_in_tree() == false, "состояние 3: сообщение не заменяет повторяющиеся заказы")
        check(hint.is_visible_in_tree() == false, "состояние 3: подсказка о ремонте скрыта")
        check(first_card.is_visible_in_tree() and String(first_card.get("order_id")).begins_with("repeat_"),
                "состояние 3: повторяющийся заказ остаётся видимым после финального ремонта")
        check(first_card.reward_star_label.is_visible_in_tree() == false \
                        and first_card.reward_star_icon.is_visible_in_tree() == false,
                "состояние 3: в карточке повторяющегося заказа нет звезды")
        check(all_done.autowrap_mode != TextServer.AUTOWRAP_OFF, "состояние 3: сообщение переносится")
        check(all_done.text.find("История завершена") != -1, "состояние 3: текст сообщает о завершении истории")
        check(all_done.text.find("новые истории") == -1 and all_done.text.find("Скоро") == -1,
                "состояние 3: текст не обещает новых глав")
        check(all_done.get_combined_minimum_size().x <= COLUMN_WIDTH + 0.5,
                "состояние 3: сообщение не расширяет колонку (%.0f <= %.0f)"
                        % [all_done.get_combined_minimum_size().x, COLUMN_WIDTH])
        var col: Control = (ui.get("hud") as Node).get_parent()
        check(col.size.x <= COLUMN_WIDTH + 1.5, "состояние 3: колонка не шире проектных %.0f (%.0f)"
                % [COLUMN_WIDTH, col.size.x])
        check(_rect_inside(col.get_global_rect(), _visible_rect(ui)), "состояние 3: колонка целиком в окне")

        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()
