extends "res://tests/test_stage5.gd"
## Автотесты шестого этапа: инвентарь на три ячейки.
##
## Наследует все сценарии этапов 1–5 (механика слияния, генераторы,
## атомарность заказов, сохранения/карантин, миграции v1→...→v4, RoomService,
## DecorService, полная история story_01..story_30, UI-регрессии) и добавляет:
##  - InventoryService: три слота, проверки put/take, ошибки без мутаций;
##  - перенос поле <-> инвентарь: атомарность, item_id/instance_id, отсутствие
##    копий и дублей, заполнение 3/3, inventory_full/board_full, откат;
##  - генераторы не помещаются в инвентарь, пустые клетки не переносятся;
##  - слияние на поле продолжает работать, предметы инвентаря не сливаются;
##  - заказы используют только предметы поля (инвентарь не изымается);
##  - ровно один inventory_changed на успешный перенос, ни одного на неудачный,
##    ревизия растёт только на успех, валюты не меняются;
##  - save/load: слоты, порядок, instance_id (в том числе две повторные
##    загрузки), восстановление из backup и temp;
##  - некорректные записи обрабатываются безопасно, неизвестные item_id
##    не падают, неизвестные поля блока уходят в legacy;
##  - миграции v1/v2/v3/v4 -> v5: items = [null, null, null], блоки
##    tutorial/daily_rewards/seasonal/decor_collection и неизвестные
##    переживают миграцию, выбранный декор сохраняется;
##  - баланс: полный путь по-прежнему 6555 монет / 1529 опыта / 10 звёзд
##    на 10 ремонтов, инвентарь баланс и цепочки не меняет;
##  - UI: панель инвентаря помещается при 720x1280 (= нативные 405x720),
##    кнопка «Инвентарь · N/3», выбор предметов, рамки, toast-сообщения,
##    drag-and-drop-слияние продолжает работать при закрытой панели;
##  - demo --screenshot-inventory начинается с чистого профиля.

const STAGE6_DIR_BASE := 80000


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–5, затем этап 6; await обязателен:
        # без него корутины UI-сценариев перемешиваются и портят состояние
        await super()
        await _run_stage6()


func _run_stage6() -> void:
        _header("этап 6: InventoryService (модель)")
        _test_inventory_service_unit()
        _header("этап 6: перенос поле -> инвентарь")
        _test_move_board_to_inventory()
        _test_move_board_failures_no_mutation()
        _test_fill_all_slots_inventory_full()
        _header("этап 6: возврат инвентарь -> поле")
        _test_move_inventory_to_board()
        _test_return_failures_and_full_board()
        _test_duplicate_instance_protection()
        _header("этап 6: слияние и заказы")
        _test_board_merge_still_works()
        _test_orders_use_board_only()
        _header("этап 6: сигналы, ревизии, валюты")
        _test_signals_revision_currencies()
        _header("этап 6: сохранение и загрузка")
        _test_save_load_slots_and_instances()
        _test_backup_and_temp_restore_inventory()
        _test_inventory_corrupt_data_safe()
        _header("этап 6: миграции v1-v4 -> v5")
        _test_migration_all_versions_to_v5()
        _test_migration_preserves_blocks()
        _header("этап 6: баланс, декор и цепочки")
        _test_balance_with_inventory_moves()
        _test_inventory_does_not_affect_unlocks()
        _header("этап 6: UI инвентаря (720x1280 = нативные 405x720)")
        await _test_ui_inventory()
        await _test_return_lifetime()
        _header("этап 6: demo-сценарий инвентаря")
        await _test_demo_inventory_independence()


# ---------------------------------------------------------------- утилиты этапа 6

## Изолированный GameState этапа 6.
func _stage6_state(label: String, clean := true) -> Node:
        _dir_counter += 1
        var dir := "user://stage6_%s_%d" % [label, _dir_counter + STAGE6_DIR_BASE]
        return _make_state(dir, clean)


## Разложить count предметов item_id по свободным клеткам (генераторы
## остаются на своих местах). Возвращает индексы занятых клеток.
func _place_items(gs: Node, item_id: String, count: int, from_cell := 0) -> Array:
        var cells: Array = []
        var cell := from_cell
        while cells.size() < count and cell < BOARD_SIZE:
                if gs.board.get_cell(cell).kind == BoardCell.Kind.EMPTY:
                        gs.board.place_item(ItemInstance.new(item_id), cell)
                        cells.append(cell)
                cell += 1
        return cells


## Первая клетка с предметом (или -1).
func _first_item_cell(gs: Node) -> int:
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        return i
        return -1


## Заполнить всё поле предметами (кроме клеток генераторов).
func _fill_board(gs: Node, item_id: String) -> int:
        var placed := 0
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.EMPTY:
                        if gs.board.place_item(ItemInstance.new(item_id), i):
                                placed += 1
        return placed


## Счётчик сигналов (лямбды захватывают переменные по значению — словарь).
func _signal_counter(gs: Node, signal_name: String) -> Dictionary:
        var counter := {"n": 0}
        gs.connect(signal_name, func() -> void: counter["n"] += 1)
        return counter


# ---------------------------------------------------------------- модель (1-2)

## InventoryService в изоляции: вместимость, put/take, ошибки без мутаций,
## сериализация (включая некорректные записи и legacy).
func _test_inventory_service_unit() -> void:
        _current = "stage6_service_unit"
        var inv := InventoryService.new()
        # 1-2: новый инвентарь — три пустые ячейки, used_count 0
        check(inv.capacity() == 3, "вместимость ровно 3")
        check(inv.used_count() == 0, "used_count на старте 0")
        check(inv.is_full() == false, "инвентарь не заполнен")
        for i in range(3):
                check(inv.is_empty_slot(i), "слот %d пуст" % i)
        check(inv.first_free_slot() == 0, "первый свободный слот — 0")
        check(inv.get_item(0) == null and inv.get_item(2) == null, "get_item пустого слота — null")
        var empty_dict: Dictionary = inv.to_dict()
        check((empty_dict.get("items", []) as Array).size() == 3, "to_dict: ровно три записи")
        check((empty_dict["items"] as Array)[0] == null, "to_dict: пустой слот — null")

        # put: некорректный предмет
        var r1: Dictionary = inv.put_item(null)
        check(bool(r1.ok) == false and String(r1.reason) == "invalid_item", "put(null): invalid_item")
        var broken := ItemInstance.new("")
        var r1b: Dictionary = inv.put_item(broken)
        check(bool(r1b.ok) == false and String(r1b.reason) == "invalid_item", "put без item_id: invalid_item")

        # put: некорректные индексы (кроме служебного -1)
        var a := ItemInstance.new("sewing_01")
        for bad in [-2, 3, 99]:
                var rb: Dictionary = inv.put_item(a, int(bad))
                check(bool(rb.ok) == false and String(rb.reason) == "invalid_slot",
                        "put в слот %s: invalid_slot" % str(bad))
        check(inv.used_count() == 0, "неудачные put не меняют состояние")

        # put в конкретный слот
        var r2: Dictionary = inv.put_item(a, 1)
        check(bool(r2.ok) and int(r2.slot_index) == 1, "put в слот 1 успешен")
        check(inv.used_count() == 1 and inv.first_free_slot() == 0, "занят слот 1, свободен 0")
        check(inv.get_item(1) == a, "в слоте 1 тот же экземпляр (без копии)")

        # занятый слот не перезаписывается
        var b := ItemInstance.new("sewing_01")
        var r3: Dictionary = inv.put_item(b, 1)
        check(bool(r3.ok) == false and String(r3.reason) == "occupied", "перезапись занятого слота: occupied")
        check(inv.get_item(1) == a, "предмет в слоте 1 не заменён")

        # дубликат instance_id не принимается
        var r4: Dictionary = inv.put_item(a, 0)
        check(bool(r4.ok) == false and String(r4.reason) == "duplicate_instance",
                "тот же instance_id дважды: duplicate_instance")
        check(inv.used_count() == 1, "дубликат не добавлен")

        # put с -1 — первый свободный слот
        var r5: Dictionary = inv.put_item(b, -1)
        check(bool(r5.ok) and int(r5.slot_index) == 0, "put с -1 кладёт в первый свободный (0)")
        var c := ItemInstance.new("packing_01")
        var r5b: Dictionary = inv.put_item(c)
        check(bool(r5b.ok) and int(r5b.slot_index) == 2, "put без индекса — слот 2")
        check(inv.is_full(), "инвентарь заполнен (3/3)")

        # заполненный инвентарь: -1 и явный занятый слот
        var d := ItemInstance.new("wood_01")
        var r6: Dictionary = inv.put_item(d, -1)
        check(bool(r6.ok) == false and String(r6.reason) == "inventory_full", "put с -1 в полный: inventory_full")

        # take: некорректные индексы и пустые слоты — null без падения
        check(inv.take_item(-1) == null and inv.take_item(3) == null, "take с некорректным индексом — null")
        var taken: ItemInstance = inv.take_item(1)
        check(taken == a, "take возвращает тот же экземпляр (копии нет)")
        check(inv.is_empty_slot(1) and inv.used_count() == 2, "после take слот 1 пуст")
        check(inv.take_item(1) == null, "повторный take из пустого слота — null")

        # сериализация: round-trip слотов и instance_id
        var saved: Dictionary = inv.to_dict()
        var inv2 := InventoryService.new()
        check(inv2.apply_dict(saved), "apply_dict валидного блока — true")
        check(inv2.used_count() == 2, "после загрузки два предмета")
        check(inv2.get_item(0) == b or inv2.get_item(0).instance_id == b.instance_id, "слот 0 восстановлен")
        check(String(inv2.get_item(2).instance_id) == String(c.instance_id), "instance_id слота 2 восстановлен")
        check(inv2.is_empty_slot(1), "слот 1 остался пустым (порядок сохранён)")

        # apply_dict: некорректные записи обрабатываются безопасно
        var inv3 := InventoryService.new()
        check(inv3.apply_dict({"items": [
                "junk",
                {"item_id": "sewing_02", "instance_id": "x1"},
                null,
                {"item_id": "sewing_02", "instance_id": "x1"},
        ]}) == true, "apply_dict с мусором не падает")
        check(inv3.used_count() == 1, "валидная запись сохранена, мусор пропущен")
        check(inv3.get_item(1) != null and String(inv3.get_item(1).instance_id) == "x1", "предмет в своём слоте")
        check(inv3.is_empty_slot(0) and inv3.is_empty_slot(2), "слоты 0 и 2 пустые (четвёртая запись за пределами)")
        check(inv3.apply_dict([]) == false, "apply_dict не-словаря — false, без падения")
        check(inv3.used_count() == 0, "после невалидного блока инвентарь пуст")
        check(inv3.apply_dict({}) == true, "apply_dict пустого словаря — true (пустой инвентарь)")

        # неизвестные поля блока — в legacy, items добирается до трёх
        var inv4 := InventoryService.new()
        inv4.apply_dict({"items": [{"item_id": "sewing_01", "instance_id": "y1"}], "sort_mode": "date"})
        var saved4: Dictionary = inv4.to_dict()
        check((saved4["items"] as Array).size() == 3, "to_dict добирает items до трёх записей")
        check(String((saved4.get("legacy", {}) as Dictionary).get("sort_mode", "")) == "date",
                "неизвестное поле блока сохранено в legacy")


# ---------------------------------------------------------------- перенос поле -> инвентарь (3-7)

## Предмет с поля перемещается в инвентарь: клетка освобождается,
## item_id и instance_id сохраняются, копий нет, число экземпляров то же.
func _test_move_board_to_inventory() -> void:
        _current = "stage6_move_to_inventory"
        var gs: Node = _stage6_state("move")
        var cells: Array = _place_items(gs, "sewing_01", 3)
        check(cells.size() == 3, "три предмета разложены")
        var item: ItemInstance = gs.board.get_item(cells[0])
        var total_before: int = gs.board.count_items() + gs.get_inventory_used_count()
        var free_before: int = gs.board.free_cell_count()

        # 3: перемещение в конкретный слот 2
        var r: Dictionary = gs.move_board_item_to_inventory(cells[0], 2)
        check(bool(r.ok), "предмет перемещён в инвентарь")
        check(int(r.slot_index) == 2, "итоговый слот 2")
        # 4: клетка поля становится пустой
        check(gs.board.get_item(cells[0]) == null, "клетка поля освободилась")
        check(gs.board.get_cell(cells[0]).kind == BoardCell.Kind.EMPTY, "клетка поля EMPTY")
        # 5-6: item_id и instance_id сохранены
        var stored: ItemInstance = gs.get_inventory_item(2)
        check(stored != null and String(stored.item_id) == "sewing_01", "item_id сохранён")
        check(String(stored.instance_id) == String(item.instance_id), "instance_id сохранён")
        check(gs.get_inventory_item(2) == stored, "слот хранит исходный экземпляр (копии нет)")
        # 7: общее число экземпляров не изменилось
        var total_after: int = gs.board.count_items() + gs.get_inventory_used_count()
        check(total_before == total_after, "общее число экземпляров не изменилось (%d)" % total_after)
        # свободных клеток стало на одну больше
        check(gs.board.free_cell_count() == free_before + 1, "освободилась клетка поля")
        # уровень предмета не изменился (тот же item_id из реестра)
        check(gs.registry.get_item(String(stored.item_id)) != null, "item_id существует в реестре")

        # перемещение с slot_index = -1 — первый свободный слот
        var r2: Dictionary = gs.move_board_item_to_inventory(cells[1], -1)
        check(bool(r2.ok) and int(r2.slot_index) == 0, "slot_index=-1 кладёт в первый свободный (0)")
        _drop_state(gs)


# ---------------------------------------------------------------- ошибки без мутаций (12-14)

## Некорректные индексы, пустые клетки и генераторы: отказ без падения
## и без изменения состояния.
func _test_move_board_failures_no_mutation() -> void:
        _current = "stage6_move_failures"
        var gs: Node = _stage6_state("mfail")
        var cells: Array = _place_items(gs, "packing_01", 2)
        var occupied_slot := 0
        gs.move_board_item_to_inventory(cells[0], occupied_slot)
        var gen_cell: int = gs.board.find_generator_index("workshop_box")
        check(gen_cell != -1, "генератор на поле")
        var empty_cell := 5
        while empty_cell == gen_cell or gs.board.get_cell(empty_cell).kind != BoardCell.Kind.EMPTY:
                empty_cell += 1
        var items_before: int = gs.board.count_items()
        var used_before: int = gs.get_inventory_used_count()
        var rev_before: int = gs.revision

        # 12: некорректные индексы клетки
        for bad in [-1, 48, 999]:
                var r: Dictionary = gs.move_board_item_to_inventory(int(bad))
                check(bool(r.ok) == false and String(r.reason) == "invalid_cell",
                        "клетка %s: invalid_cell без падения" % str(bad))
        # 13: пустую клетку нельзя переместить
        var re: Dictionary = gs.move_board_item_to_inventory(empty_cell)
        check(bool(re.ok) == false and String(re.reason) == "empty_cell", "пустая клетка: empty_cell")
        # 14: генератор нельзя переместить
        var rg: Dictionary = gs.move_board_item_to_inventory(gen_cell)
        check(bool(rg.ok) == false and String(rg.reason) == "generator_not_allowed",
                "генератор: generator_not_allowed")
        # некорректные индексы слота (кроме служебного -1)
        for bad in [-2, 3, 99]:
                var rs: Dictionary = gs.move_board_item_to_inventory(cells[1], int(bad))
                check(bool(rs.ok) == false and String(rs.reason) == "invalid_slot",
                        "слот %s: invalid_slot без падения" % str(bad))
        # 11: занятый слот не перезаписывается
        var ro: Dictionary = gs.move_board_item_to_inventory(cells[1], occupied_slot)
        check(bool(ro.ok) == false and String(ro.reason) == "occupied", "занятый слот: occupied")
        check(gs.get_inventory_item(occupied_slot) != null, "слот не перезаписан")

        # состояние не изменилось
        check(gs.board.count_items() == items_before, "поле не изменилось (%d)" % gs.board.count_items())
        check(gs.get_inventory_used_count() == used_before, "инвентарь не изменился")
        check(gs.board.get_item(cells[1]) != null, "предмет остался на исходной клетке")
        check(gs.revision == rev_before, "ревизия не выросла (сохранений не было)")
        _drop_state(gs)


# ---------------------------------------------------------------- заполнение 3/3 (8-10)

## Все три слота заполняются; четвёртый предмет — inventory_full
## и остаётся на исходной клетке.
func _test_fill_all_slots_inventory_full() -> void:
        _current = "stage6_fill_full"
        var gs: Node = _stage6_state("fill")
        var cells: Array = _place_items(gs, "sewing_02", 4)
        check(cells.size() == 4, "четыре предмета разложены")
        # 8: заполнение всех трёх слотов
        var r1: Dictionary = gs.move_board_item_to_inventory(cells[0], 1)
        var r2: Dictionary = gs.move_board_item_to_inventory(cells[1], 2)
        var r3: Dictionary = gs.move_board_item_to_inventory(cells[2], 0)
        check(bool(r1.ok) and bool(r2.ok) and bool(r3.ok), "все три слота заполнены")
        check(gs.get_inventory_used_count() == 3, "used_count == 3")
        check(gs.get_inventory_capacity() == 3, "вместимость 3")
        check(gs.inventory.is_full(), "is_full()")
        check(gs.get_inventory_item(0) != null and gs.get_inventory_item(1) != null and gs.get_inventory_item(2) != null,
                "все слоты заполнены предметами")
        # порядок слотов соответствует явным индексам
        check(String(gs.get_inventory_item(0).instance_id) != String(gs.get_inventory_item(1).instance_id),
                "в слотах разные экземпляры")
        # 9-10: четвёртый предмет — inventory_full, остаётся на клетке
        var fourth: ItemInstance = gs.board.get_item(cells[3])
        var r4: Dictionary = gs.move_board_item_to_inventory(cells[3])
        check(bool(r4.ok) == false and String(r4.reason) == "inventory_full", "четвёртый предмет: inventory_full")
        check(gs.board.get_item(cells[3]) == fourth, "четвёртый предмет остался на исходной клетке")
        check(gs.get_inventory_used_count() == 3, "в инвентаре по-прежнему 3")
        # после извлечения одного предмета четвёртый помещается
        var back: ItemInstance = gs.inventory.take_item(1)
        check(back != null, "предмет извлечён из слота 1")
        var r5: Dictionary = gs.move_board_item_to_inventory(cells[3], 1)
        check(bool(r5.ok) and int(r5.slot_index) == 1, "после освобождения слота предмет помещается")
        _drop_state(gs)


# ---------------------------------------------------------------- возврат на поле (15-17)

## Возврат в указанную клетку и в первую свободную; отказы без потерь.
func _test_move_inventory_to_board() -> void:
        _current = "stage6_return_to_board"
        var gs: Node = _stage6_state("ret")
        var cells: Array = _place_items(gs, "sewing_03", 2)
        gs.move_board_item_to_inventory(cells[0], 0)
        gs.move_board_item_to_inventory(cells[1], 2)
        var item: ItemInstance = gs.get_inventory_item(0)

        # 15: возврат на указанную свободную клетку
        var target := 40
        while gs.board.get_cell(target).kind != BoardCell.Kind.EMPTY:
                target += 1
        var r: Dictionary = gs.move_inventory_item_to_board(0, target)
        check(bool(r.ok), "предмет возвращён на поле")
        check(int(r.cell_index) == target, "итоговая клетка %d" % target)
        check(gs.board.get_item(target) == item, "на поле исходный экземпляр")
        check(String(gs.board.get_item(target).instance_id) == String(item.instance_id), "instance_id сохранён")
        check(gs.inventory.is_empty_slot(0), "слот 0 освободился")
        check(gs.get_inventory_used_count() == 1, "в инвентаре остался один предмет")

        # возврат с cell_index = -1 — первая свободная клетка
        var first_free: int = gs.board.first_empty_index()
        var r2: Dictionary = gs.move_inventory_item_to_board(2, -1)
        check(bool(r2.ok) and int(r2.cell_index) == first_free, "cell_index=-1 — первая свободная клетка")
        check(gs.get_inventory_used_count() == 0, "инвентарь пуст")
        _drop_state(gs)


## 16-17: возврат на занятую клетку отклоняется без потерь; при полном
## поле предмет остаётся в инвентаре.
func _test_return_failures_and_full_board() -> void:
        _current = "stage6_return_failures"
        var gs: Node = _stage6_state("retfail")
        var cells: Array = _place_items(gs, "sewing_01", 3)
        gs.move_board_item_to_inventory(cells[0], 0)
        var item: ItemInstance = gs.get_inventory_item(0)
        var used_before: int = gs.get_inventory_used_count()
        var rev_before: int = gs.revision

        # некорректные индексы слота
        for bad in [-1, 3, 99]:
                var rb: Dictionary = gs.move_inventory_item_to_board(int(bad))
                check(bool(rb.ok) == false and String(rb.reason) == "invalid_slot",
                        "слот %s: invalid_slot без падения" % str(bad))
        # пустой слот
        var rs: Dictionary = gs.move_inventory_item_to_board(1)
        check(bool(rs.ok) == false and String(rs.reason) == "empty_slot", "пустой слот: empty_slot")
        # некорректные индексы клетки (-1 — служебное значение «первая
        # свободная клетка», НЕ ошибка; проверяется отдельным сценарием)
        for bad in [48, 999]:
                var rc: Dictionary = gs.move_inventory_item_to_board(0, int(bad))
                check(bool(rc.ok) == false and String(rc.reason) == "invalid_cell",
                        "клетка %s: invalid_cell без падения" % str(bad))
        # 16: возврат на занятую предметом клетку отклоняется
        var ro: Dictionary = gs.move_inventory_item_to_board(0, cells[1])
        check(bool(ro.ok) == false and String(ro.reason) == "occupied", "занятая предметом клетка: occupied")
        # возврат на клетку генератора отклоняется
        var gen_cell: int = gs.board.find_generator_index("pantry")
        var rg: Dictionary = gs.move_inventory_item_to_board(0, gen_cell)
        check(bool(rg.ok) == false and String(rg.reason) == "occupied", "клетка генератора: occupied")
        # без потерь
        check(gs.get_inventory_item(0) == item, "предмет остался в исходном слоте")
        check(gs.get_inventory_used_count() == used_before, "число предметов не изменилось")
        check(gs.board.get_item(cells[1]) != null, "клетка-цель не тронута")
        check(gs.revision == rev_before, "ревизия не изменилась")

        # 17: при полном поле предмет остаётся в инвентаре
        _fill_board(gs, "packing_01")
        check(gs.board.free_cell_count() == 0, "поле заполнено (генераторы на месте)")
        var rfull: Dictionary = gs.move_inventory_item_to_board(0, -1)
        check(bool(rfull.ok) == false and String(rfull.reason) == "board_full", "полное поле: board_full")
        var rfull2: Dictionary = gs.move_inventory_item_to_board(0, cells[0])
        check(bool(rfull2.ok) == false and String(rfull2.reason) == "occupied",
                "клетка cells[0] занята предметом-заполнителем: occupied")
        check(gs.get_inventory_item(0) == item, "предмет по-прежнему в инвентаре")
        check(gs.get_inventory_used_count() == used_before, "инвентарь не изменился")
        # после освобождения одной клетки возврат работает
        gs.board.remove_item(cells[0])
        var rok: Dictionary = gs.move_inventory_item_to_board(0, -1)
        check(bool(rok.ok), "после освобождения клетки предмет возвращается")
        check(gs.get_inventory_used_count() == 0, "инвентарь пуст")
        _drop_state(gs)


# ---------------------------------------------------------------- дубликаты instance_id (18)

## Один instance_id не живёт на поле и в инвентаре одновременно:
## защита переноса и обработка повреждённых данных при загрузке.
func _test_duplicate_instance_protection() -> void:
        _current = "stage6_duplicate_instance"
        var gs: Node = _stage6_state("dup")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        # штатный перенос: дубликат невозможен (предмет уходит с поля)
        var r: Dictionary = gs.move_board_item_to_inventory(cells[0])
        check(bool(r.ok), "штатный перенос успешен")
        check(gs.board.find_item_index_by_instance(String(gs.get_inventory_item(0).instance_id)) == -1,
                "instance_id не встречается на поле")

        # имитация рассинхронизации: тот же instance_id «уже» в инвентаре
        var ghost := ItemInstance.new("sewing_01")
        ghost.instance_id = String(gs.get_inventory_item(0).instance_id)
        var rdup: Dictionary = gs.move_board_item_to_inventory(cells[1], 1)
        check(bool(rdup.ok), "перенос второго предмета успешен (instance_id разные)")
        # прямой вызов put_item с дубликатом отклоняется сервисом
        var rput: Dictionary = gs.inventory.put_item(ghost, 2)
        check(bool(rput.ok) == false and String(rput.reason) == "duplicate_instance",
                "put_item с существующим instance_id: duplicate_instance")
        check(gs.get_inventory_used_count() == 2, "дубликат не попал в инвентарь")
        _drop_state(gs)

        # повреждённое сохранение: instance_id одновременно на поле и в слоте —
        # при загрузке копия из инвентаря отбрасывается (поле выигрывает)
        _dir_counter += 1
        var dir := "user://stage6_dupload_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var src: Node = _make_state("user://stage6_dupsrc_%d" % (_dir_counter + STAGE6_DIR_BASE + 1), true)
        src.board.place_item(ItemInstance.new("sewing_01"), 7)
        src.save_now()
        var data: Dictionary = _read_json(_platform_for(String(src.test_save_dir)), SaveService.FILE_MAIN)
        _drop_state(src)
        var board_arr: Array = data["board"]
        var entry7: Dictionary = board_arr[7]
        var iid := String((entry7["item"] as Dictionary).get("instance_id", ""))
        data["inventory"] = {"items": [
                {"item_id": "sewing_01", "instance_id": iid},
                {"item_id": "packing_01", "instance_id": "keep-me"},
                null,
        ]}
        check(_write_json(p, SaveService.FILE_MAIN, data), "сохранение с дублем instance_id записано")
        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "сохранение с дублем загрузилось")
        check(gs2.board.find_item_index_by_instance(iid) == 7, "экземпляр остался на поле")
        check(gs2.get_inventory_item(0) == null, "дубликат из инвентаря отброшен")
        check(gs2.get_inventory_item(1) != null and String(gs2.get_inventory_item(1).instance_id) == "keep-me",
                "корректный предмет инвентаря сохранён")
        check(gs2.get_inventory_used_count() == 1, "в инвентаре один предмет")
        _drop_state(gs2)


# ---------------------------------------------------------------- слияние (19-20)

## Слияние двух предметов на поле продолжает работать при непустом
## инвентаре; предметы в инвентаре не сливаются.
func _test_board_merge_still_works() -> void:
        _current = "stage6_merge_still_works"
        var gs: Node = _stage6_state("merge")
        # два предмета в инвентаре
        var cells: Array = _place_items(gs, "packing_01", 4)
        gs.move_board_item_to_inventory(cells[0], 0)
        gs.move_board_item_to_inventory(cells[1], 1)
        var inv0: ItemInstance = gs.get_inventory_item(0)
        var inv1: ItemInstance = gs.get_inventory_item(1)
        # 19: слияние двух предметов на поле
        var a: int = cells[2]
        var b: int = cells[3]
        var res: Dictionary = MergeService.merge(gs.board, gs.registry, a, b)
        check(bool(res.ok), "слияние двух предметов на поле успешно")
        check(gs.board.get_item(b) != null and String(gs.board.get_item(b).item_id) == "packing_02",
                "результат слияния на поле (packing_02)")
        check(gs.board.get_item(a) == null, "клетка источника пуста")
        # 20: предметы в инвентаре не слились и не изменились
        check(gs.get_inventory_used_count() == 2, "в инвентаре по-прежнему два предмета")
        check(gs.get_inventory_item(0) == inv0 and String(gs.get_inventory_item(0).item_id) == "packing_01",
                "первый предмет инвентаря не изменился")
        check(gs.get_inventory_item(1) == inv1, "второй предмет инвентаря не изменился")
        check(String(inv0.instance_id) != String(inv1.instance_id), "instance_id различаются")
        # MergeService адресует только клетки поля: предметы инвентаря
        # на поле не находятся и слиться не могут
        check(gs.board.find_item_index_by_instance(String(inv0.instance_id)) == -1
                        and gs.board.find_item_index_by_instance(String(inv1.instance_id)) == -1,
                "предметы инвентаря не находятся на поле (слиться не могут)")
        _drop_state(gs)


# ---------------------------------------------------------------- заказы (21-23)

## Заказы используют только предметы поля: предмет инвентаря не изымается;
## если требуемый предмет только в инвентаре — заказ не выполняется;
## после возврата на поле заказ выполняется штатно.
func _test_orders_use_board_only() -> void:
        _current = "stage6_orders_board_only"
        # 21: предмет в инвентаре не изымается при выполнении заказа
        var gs: Node = _stage6_state("ord1")
        gs.board.place_item(ItemInstance.new("sewing_02"), 0)
        gs.board.place_item(ItemInstance.new("sewing_02"), 1)
        var r_move: Dictionary = gs.move_board_item_to_inventory(0, 0)
        check(bool(r_move.ok), "один sewing_02 убран в инвентарь")
        var inv_item: ItemInstance = gs.get_inventory_item(0)
        var coins0: int = gs.player.coins
        var r_order: Dictionary = gs.fulfill_order("story_01")
        check(bool(r_order.ok), "заказ выполнен предметом с поля")
        check(gs.orders.is_completed("story_01"), "story_01 завершён")
        check(gs.get_inventory_item(0) == inv_item, "предмет инвентаря не изъят заказом")
        check(gs.get_inventory_used_count() == 1, "в инвентаре по-прежнему 1 предмет")
        check(int(gs.player.coins) == coins0 + 20, "награда начислена ровно один раз")
        _drop_state(gs)

        # 22-23: требуемый предмет только в инвентаре — заказ не выполняется;
        # после возврата на поле — выполняется штатно
        var gs2: Node = _stage6_state("ord2")
        gs2.board.place_item(ItemInstance.new("sewing_02"), 3)
        var r_move2: Dictionary = gs2.move_board_item_to_inventory(3)
        check(bool(r_move2.ok), "требуемый предмет убран в инвентарь")
        check(gs2.board.count_items_of("sewing_02") == 0, "на поле требуемого предмета нет")
        var r_fail: Dictionary = gs2.fulfill_order("story_01")
        check(bool(r_fail.ok) == false and String(r_fail.reason) == "missing_items",
                "предмет только в инвентаре: заказ не выполняется (missing_items)")
        check(gs2.orders.is_completed("story_01") == false, "story_01 не завершён")
        check(gs2.get_inventory_used_count() == 1, "предмет не изъят при неудаче")
        # 23: возврат на поле — заказ выполняется штатно
        var r_back: Dictionary = gs2.move_inventory_item_to_board(0, -1)
        check(bool(r_back.ok), "предмет возвращён на поле")
        var r_ok: Dictionary = gs2.fulfill_order("story_01")
        check(bool(r_ok.ok), "после возврата предмета заказ выполняется")
        check(gs2.get_inventory_used_count() == 0, "инвентарь пуст (предмет израсходован заказом с поля)")
        _drop_state(gs2)


# ---------------------------------------------------------------- сигналы и ревизии (24-27)

## Успешный перенос — ровно один inventory_changed; неудачный — ни одного
## и без ревизии; валюты не меняются.
func _test_signals_revision_currencies() -> void:
        _current = "stage6_signals_revision"
        var gs: Node = _stage6_state("sig")
        var sig := _signal_counter(gs, "inventory_changed")
        var cells: Array = _place_items(gs, "sewing_01", 3)
        var gen_cell: int = gs.board.find_generator_index("workshop_box")
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars

        # неудачные переносы: ни сигнала, ни ревизии
        var rev0: int = gs.revision
        gs.move_board_item_to_inventory(-1)
        gs.move_board_item_to_inventory(48)
        gs.move_board_item_to_inventory(5)
        gs.move_board_item_to_inventory(gen_cell)
        gs.move_board_item_to_inventory(cells[0], -2)
        gs.move_board_item_to_inventory(cells[0], 3)
        gs.move_inventory_item_to_board(-1)
        gs.move_inventory_item_to_board(3)
        gs.move_inventory_item_to_board(0)
        gs.move_inventory_item_to_board(0, -1)
        check(int(sig["n"]) == 0, "неудачные переносы: ни одного inventory_changed")
        check(gs.revision == rev0, "неудачные переносы: ревизия не изменилась")

        # 24: успешный перенос — ровно один сигнал
        var r: Dictionary = gs.move_board_item_to_inventory(cells[0], 2)
        check(bool(r.ok), "перенос в инвентарь успешен")
        check(int(sig["n"]) == 1, "ровно один inventory_changed на успешный перенос")
        check(gs.revision == rev0 + 1, "ревизия выросла ровно на 1 (одно сохранение)")
        # обратный перенос — тоже один сигнал и одна ревизия
        var r2: Dictionary = gs.move_inventory_item_to_board(2, -1)
        check(bool(r2.ok), "возврат на поле успешен")
        check(int(sig["n"]) == 2, "второй успешный перенос — второй сигнал")
        check(gs.revision == rev0 + 2, "вторая ревизия (+1)")

        # заполнение всех трёх слотов + inventory_full: неудача без сигнала
        gs.move_board_item_to_inventory(cells[1], 0)
        gs.move_board_item_to_inventory(cells[2], 1)
        # предмет из r2 вернулся на поле (в первую свободную клетку) —
        # заполняем им третий слот
        var back_cell: int = gs.board.find_item_index_by_instance(String(r2.get("item").instance_id))
        check(back_cell != -1, "возвращённый предмет снова на поле")
        gs.move_board_item_to_inventory(back_cell, 2)
        check(gs.get_inventory_used_count() == 3, "все три слота заняты (3/3)")
        check(int(sig["n"]) == 5, "три переноса — три сигнала (всего 5)")
        var extra := ItemInstance.new("packing_01")
        gs.board.place_item(extra, 45)
        var rfull: Dictionary = gs.move_board_item_to_inventory(45)
        check(bool(rfull.ok) == false and String(rfull.reason) == "inventory_full", "инвентарь полон")
        check(int(sig["n"]) == 5, "inventory_full: сигнал не отправлен")

        # 27: перемещения не меняют монеты, опыт и звёзды
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 and int(gs.player.stars) == stars0,
                "перемещения не изменили монеты, опыт и звёзды")
        # генераторы создают предметы только на поле (не в инвентаре)
        var used_before_spawn: int = gs.get_inventory_used_count()
        gs.board.remove_item(45)
        var rgen: Dictionary = gs.try_use_generator("workshop_box")
        check(bool(rgen.ok), "генератор создал предмет на поле")
        check(gs.get_inventory_used_count() == used_before_spawn, "генератор не кладёт предметы в инвентарь")
        check(gs.board.find_item_index_by_instance(String((rgen.item as ItemInstance).instance_id)) != -1,
                "новый предмет находится на поле")
        _drop_state(gs)


# ---------------------------------------------------------------- сохранение (28-29)

## save/load сохраняет предметы в конкретных слотах; повторные загрузки
## не меняют instance_id; длина items в файле ровно 3.
func _test_save_load_slots_and_instances() -> void:
        _current = "stage6_save_load"
        var gs: Node = _stage6_state("save")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        # предметы в слотах 0 и 2, слот 1 пуст
        var id_a: String = String(gs.board.get_item(cells[0]).instance_id)
        var id_b: String = String(gs.board.get_item(cells[1]).instance_id)
        check(bool(gs.move_board_item_to_inventory(cells[0], 0).ok), "первый предмет в слот 0")
        check(bool(gs.move_board_item_to_inventory(cells[1], 2).ok), "второй предмет в слот 2")
        var dir: String = gs.test_save_dir
        _drop_state(gs)

        # структура блока в файле: ровно три записи, слот 1 пуст
        var p := _platform_for(dir)
        var data: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var inv: Dictionary = data.get("inventory", {})
        var items_arr: Array = inv.get("items", [])
        check(items_arr.size() == 3, "в файле items длиной ровно 3 (%d)" % items_arr.size())
        check(items_arr[0] != null and items_arr[1] == null and items_arr[2] != null,
                "слоты в файле: [предмет, null, предмет] — порядок сохранён")
        check(String((items_arr[0] as Dictionary).get("item_id", "")) == "sewing_01", "item_id в файле")
        check(String((items_arr[0] as Dictionary).get("instance_id", "")) == id_a, "instance_id слота 0 в файле")
        check(String((items_arr[2] as Dictionary).get("instance_id", "")) == id_b, "instance_id слота 2 в файле")
        check(inv.has("legacy") == false, "лишнего legacy для чистого блока нет")
        # двойной сериализации нет: passthrough-копия блока inventory отсутствует
        check(int(data.get("meta", {}).get("schema_version", 0)) == 8, "файл в схеме 8")

        # 28: загрузка восстанавливает слоты и instance_id
        var gs2: Node = _make_state(dir)
        check(gs2.get_inventory_used_count() == 2, "после загрузки два предмета")
        check(String(gs2.get_inventory_item(0).instance_id) == id_a, "слот 0: тот же instance_id")
        check(gs2.get_inventory_item(1) == null, "слот 1 пуст")
        check(String(gs2.get_inventory_item(2).instance_id) == id_b, "слот 2: тот же instance_id")
        check(gs2.inventory.is_empty_slot(1), "is_empty_slot(1)")
        _drop_state(gs2)

        # 29: две повторные загрузки не меняют instance_id
        var gs3: Node = _make_state(dir)
        gs3.save_now()
        _drop_state(gs3)
        var gs4: Node = _make_state(dir)
        check(String(gs4.get_inventory_item(0).instance_id) == id_a, "повторная загрузка: instance_id слота 0 прежний")
        check(String(gs4.get_inventory_item(2).instance_id) == id_b, "повторная загрузка: instance_id слота 2 прежний")
        check(gs4.get_inventory_used_count() == 2, "повторная загрузка: два предмета")
        _drop_state(gs4)


# ---------------------------------------------------------------- backup и temp (30-31)

## Восстановление из backup и из temp сохраняет содержимое инвентаря.
func _test_backup_and_temp_restore_inventory() -> void:
        _current = "stage6_backup_temp"
        # 30: backup
        var gs: Node = _stage6_state("bak")
        var cells: Array = _place_items(gs, "packing_02", 2)
        gs.move_board_item_to_inventory(cells[0], 0)
        gs.move_board_item_to_inventory(cells[1], 2)
        gs.save_now()
        gs.player.add_coins(1)
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        var p := _platform_for(dir)
        check(p.save_file_exists(SaveService.FILE_BACKUP), "backup существует")
        check(_write_json(p, SaveService.FILE_MAIN, {"garbage": true}), "main испорчен")
        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "профиль восстановлен из backup")
        check(gs2.get_inventory_used_count() == 2, "backup: два предмета инвентаря")
        check(gs2.inventory.is_empty_slot(1), "backup: слот 1 пуст")
        check(String(gs2.get_inventory_item(0).item_id) == "packing_02", "backup: item_id восстановлен")
        _drop_state(gs2)

        # 31: temp (main и backup не применились)
        var gs3: Node = _stage6_state("tmp")
        var cells3: Array = _place_items(gs3, "sewing_04", 1)
        gs3.move_board_item_to_inventory(cells3[0], 1)
        gs3.save_now()
        var dir3: String = gs3.test_save_dir
        _drop_state(gs3)
        var p3 := _platform_for(dir3)
        var temp_data: Dictionary = _read_json(p3, SaveService.FILE_MAIN)
        check(_write_json(p3, SaveService.FILE_TEMP, temp_data), "temp-копия с инвентарём записана")
        check(p3.write_save_file(SaveService.FILE_MAIN, "not json"), "main испорчен")
        check(p3.write_save_file(SaveService.FILE_BACKUP, "not json"), "backup испорчен")
        var gs4: Node = _make_state(dir3)
        check(bool(gs4.is_new_game) == false, "профиль восстановлен из temp")
        check(gs4.get_inventory_used_count() == 1, "temp: предмет инвентаря восстановлен")
        check(gs4.get_inventory_item(1) != null and String(gs4.get_inventory_item(1).item_id) == "sewing_04",
                "temp: предмет в слоте 1 (sewing_04)")
        _drop_state(gs4)


# ---------------------------------------------------------------- некорректные данные

## Неизвестные item_id не вызывают падение; неизвестные поля блока —
## в legacy; не-словарь блока — безопасно.
func _test_inventory_corrupt_data_safe() -> void:
        _current = "stage6_corrupt_safe"
        _dir_counter += 1
        var dir := "user://stage6_junk_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var src: Node = _make_state("user://stage6_junksrc_%d" % (_dir_counter + STAGE6_DIR_BASE + 1), true)
        src.save_now()
        var data: Dictionary = _read_json(_platform_for(String(src.test_save_dir)), SaveService.FILE_MAIN)
        _drop_state(src)
        # неизвестный item_id + неизвестные поля блока
        data["inventory"] = {
                "items": [
                        {"item_id": "no_such_item", "instance_id": "u-1"},
                        null,
                        {"item_id": "sewing_01", "instance_id": "u-2"},
                ],
                "sort_mode": "date",
                "version": 7,
        }
        check(_write_json(p, SaveService.FILE_MAIN, data), "сохранение с неизвестным item_id записано")
        var gs: Node = _make_state(dir)
        check(bool(gs.is_new_game) == false, "профиль с неизвестным item_id загрузился")
        check(gs.get_inventory_used_count() == 2, "оба предмета в слотах (неизвестный не выброшен)")
        check(String(gs.get_inventory_item(0).item_id) == "no_such_item", "неизвестный item_id не вызывает падение")
        # возврат неизвестного предмета на поле отклоняется (поле валидируется
        # по реестру) — предмет остаётся в инвентаре
        var r: Dictionary = gs.move_inventory_item_to_board(0, -1)
        check(bool(r.ok) == false and String(r.reason) == "not_item", "неизвестный предмет: not_item")
        check(gs.get_inventory_item(0) != null, "неизвестный предмет остался в инвентаре")
        check(gs.get_inventory_used_count() == 2, "инвентарь не изменился")
        # корректный предмет возвращается
        var r2: Dictionary = gs.move_inventory_item_to_board(2, -1)
        check(bool(r2.ok), "известный предмет возвращается на поле")
        gs.save_now()
        _drop_state(gs)
        # round-trip: неизвестный предмет и legacy пережили перезапись
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var inv: Dictionary = saved.get("inventory", {})
        check(String(((inv.get("items", [{}])[0]) as Dictionary).get("item_id", "")) == "no_such_item",
                "неизвестный item_id пережил round-trip")
        check(String((inv.get("legacy", {}) as Dictionary).get("sort_mode", "")) == "date",
                "неизвестное поле sort_mode сохранено в legacy")
        check(int((inv.get("legacy", {}) as Dictionary).get("version", 0)) == 7,
                "неизвестное поле version сохранено в legacy")

        # блок inventory — не словарь: безопасно, инвентарь пуст, профиль жив
        _dir_counter += 1
        var dir2 := "user://stage6_junk2_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p2 := _platform_for(dir2)
        p2.delete_save_file(SaveService.FILE_MAIN)
        p2.delete_save_file(SaveService.FILE_BACKUP)
        p2.delete_save_file(SaveService.FILE_TEMP)
        var src2: Node = _make_state("user://stage6_junk2src_%d" % (_dir_counter + STAGE6_DIR_BASE + 1), true)
        src2.save_now()
        var data2: Dictionary = _read_json(_platform_for(String(src2.test_save_dir)), SaveService.FILE_MAIN)
        _drop_state(src2)
        data2["inventory"] = "не словарь"
        check(_write_json(p2, SaveService.FILE_MAIN, data2), "сохранение с битым блоком inventory записано")
        var gs2: Node = _make_state(dir2)
        check(bool(gs2.is_new_game) == false, "профиль с битым блоком inventory загрузился")
        check(gs2.get_inventory_used_count() == 0, "битый блок: инвентарь пуст")
        check(gs2.get_inventory_capacity() == 3, "вместимость по-прежнему 3")
        _drop_state(gs2)


# ---------------------------------------------------------------- миграции v1-v4 -> v5 (32-33)

## Профили v1, v2, v3 и v4 мигрируют в v5; старый профиль получает
## items = [null, null, null]; v4 с непустым старым items сохраняет его
## в legacy (идемпотентность повторной миграции).
func _test_migration_all_versions_to_v5() -> void:
        _current = "stage6_migration_v5"
        # --- v1
        _dir_counter += 1
        var dir_v1 := "user://stage6_migv1_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p1 := _platform_for(dir_v1)
        p1.delete_save_file(SaveService.FILE_MAIN)
        p1.delete_save_file(SaveService.FILE_BACKUP)
        p1.delete_save_file(SaveService.FILE_TEMP)
        check(_write_json(p1, SaveService.FILE_MAIN, _make_v1_save()), "v1-сохранение записано")
        var g1: Node = _make_state(dir_v1)
        check(bool(g1.migrated_from_v1), "v1: профиль мигрирован")
        check(g1.get_inventory_capacity() == 3 and g1.get_inventory_used_count() == 0,
                "v1: пустой инвентарь на три ячейки")
        check(g1.get_inventory_item(0) == null and g1.get_inventory_item(2) == null, "v1: слоты null")
        _drop_state(g1)
        var f1: Dictionary = _read_json(p1, SaveService.FILE_MAIN)
        check(int(f1.get("meta", {}).get("schema_version", 0)) == 8, "v1 -> v8: файл в схеме 8")
        var inv1: Array = (f1.get("inventory", {}) as Dictionary).get("items", [])
        check(inv1.size() == 3 and inv1[0] == null and inv1[1] == null and inv1[2] == null,
                "v1: items = [null, null, null] в файле")

        # --- v2
        _dir_counter += 1
        var src_v2 := "user://stage6_migv2src_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var dir_v2 := "user://stage6_migv2_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var g2src: Node = _make_state(src_v2, true)
        _gs_complete_orders(g2src, 12)
        g2src.save_now()
        _drop_state(g2src)
        var p2 := _platform_for(dir_v2)
        p2.delete_save_file(SaveService.FILE_MAIN)
        p2.delete_save_file(SaveService.FILE_BACKUP)
        p2.delete_save_file(SaveService.FILE_TEMP)
        var v2: Dictionary = _read_json(_platform_for(src_v2), SaveService.FILE_MAIN)
        v2["meta"]["schema_version"] = 2
        v2["meta"]["app_version"] = "0.2.0"
        v2["room"] = {"level": 0}
        check(_write_json(p2, SaveService.FILE_MAIN, v2), "v2-сохранение записано")
        var g2: Node = _make_state(dir_v2)
        check(bool(g2.migrated_from_v2), "v2: профиль мигрирован")
        check(g2.get_inventory_used_count() == 0, "v2: инвентарь пуст")
        check(g2.orders.completed_count() == 12, "v2: заказы перенесены")
        _drop_state(g2)
        check(int(_read_json(p2, SaveService.FILE_MAIN).get("meta", {}).get("schema_version", 0)) == 8,
                "v2 -> v8: файл в схеме 8")

        # --- v3 (штатный профиль схемы 3 с прогрессом)
        _dir_counter += 1
        var src_v3 := "user://stage6_migv3src_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var dir_v3 := "user://stage6_migv3_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var g3src: Node = _make_state(src_v3, true)
        _gs_complete_orders(g3src, 9)
        g3src.save_now()
        _drop_state(g3src)
        var p3 := _platform_for(dir_v3)
        p3.delete_save_file(SaveService.FILE_MAIN)
        p3.delete_save_file(SaveService.FILE_BACKUP)
        p3.delete_save_file(SaveService.FILE_TEMP)
        var v3: Dictionary = _read_json(_platform_for(src_v3), SaveService.FILE_MAIN)
        v3["meta"]["schema_version"] = 3
        v3["meta"]["app_version"] = "0.4.0"
        v3["decor_collection"] = {"owned": []}
        check(_write_json(p3, SaveService.FILE_MAIN, v3), "v3-сохранение записано")
        var g3: Node = _make_state(dir_v3)
        check(g3.orders.completed_count() == 9, "v3: заказы перенесены (9)")
        check(g3.get_inventory_used_count() == 0, "v3: инвентарь пуст")
        _drop_state(g3)
        check(int(_read_json(p3, SaveService.FILE_MAIN).get("meta", {}).get("schema_version", 0)) == 8,
                "v3 -> v8: файл в схеме 8")

        # --- v4 (живой завершённый профиль, переформатированный в схему 4)
        var finished: Node = _make_finished_state("migv4")
        finished.save_now()
        var src_v4: String = finished.test_save_dir
        _drop_state(finished)
        _dir_counter += 1
        var dir_v4 := "user://stage6_migv4_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p4 := _platform_for(dir_v4)
        p4.delete_save_file(SaveService.FILE_MAIN)
        p4.delete_save_file(SaveService.FILE_BACKUP)
        p4.delete_save_file(SaveService.FILE_TEMP)
        var v4: Dictionary = _read_json(_platform_for(src_v4), SaveService.FILE_MAIN)
        v4["meta"]["schema_version"] = 4
        v4["meta"]["app_version"] = "0.5.0"
        # непустой старый items + неизвестное поле блока — проверка legacy
        v4["inventory"] = {"items": [{"instance_id": "old-1", "item_id": "wood_03", "count": 2}], "sort": "date"}
        check(_write_json(p4, SaveService.FILE_MAIN, v4), "v4-сохранение записано")
        var g4: Node = _make_state(dir_v4)
        check(bool(g4.is_new_game) == false, "v4: профиль мигрировал в v5")
        check(g4.room.is_finished(), "v4: комната завершена")
        # 33: старый профиль получает items = [null, null, null]
        check(g4.get_inventory_used_count() == 0, "v4: пустой инвентарь на три ячейки")
        check(g4.get_inventory_capacity() == 3, "v4: вместимость 3")
        _drop_state(g4)
        var f4: Dictionary = _read_json(p4, SaveService.FILE_MAIN)
        check(int(f4.get("meta", {}).get("schema_version", 0)) == 8, "v4 -> v8: файл в схеме 8")
        var inv4: Dictionary = f4.get("inventory", {})
        var items4: Array = inv4.get("items", [])
        check(items4.size() == 3 and items4[0] == null and items4[1] == null and items4[2] == null,
                "v4: items = [null, null, null]")
        # старое содержимое и неизвестное поле — в legacy (данные не уничтожены)
        var legacy4: Dictionary = inv4.get("legacy", {})
        check((legacy4.get("items", []) as Array).size() == 1, "v4: старое содержимое items в legacy")
        check(String(legacy4.get("sort", "")) == "date", "v4: неизвестное поле блока в legacy")
        check(String(((legacy4.get("items", [{}])[0]) as Dictionary).get("item_id", "")) == "wood_03",
                "v4: legacy хранит item_id старой записи")

        # идемпотентность: повторная миграция уже-мигрированных данных
        # (items из трёх записей не преобразуется повторно)
        var v5_data: Dictionary = _read_json(p4, SaveService.FILE_MAIN).duplicate(true)
        var inv_before: Dictionary = (v5_data.get("inventory", {}) as Dictionary).duplicate(true)
        var gs_probe: Node = _stage6_state("idem")
        var re_migrated: Dictionary = gs_probe.call("_migrate_v4_to_v5", v5_data)
        _drop_state(gs_probe)
        check((re_migrated.get("inventory", {}) as Dictionary).get("items", []) == (inv_before.get("items", []) as Array),
                "повторная миграция не трогает items схемы 5")
        check((re_migrated.get("inventory", {}) as Dictionary).get("legacy", {}) == inv_before.get("legacy", {}),
                "повторная миграция не теряет legacy")


# ---------------------------------------------------------------- блоки переживают миграцию (34)

## tutorial, daily_rewards, seasonal, decor_collection и неизвестные блоки
## переживают миграцию v1 -> v5; основной прогресс не сбрасывается.
func _test_migration_preserves_blocks() -> void:
        _current = "stage6_migration_blocks"
        _dir_counter += 1
        var dir := "user://stage6_migblocks_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var v1: Dictionary = _make_v1_save()
        v1["tutorial"] = {"finished": true, "step": 7}
        v1["daily_rewards"] = {"last_claim_unix": 1700000000.0, "streak": 4}
        v1["seasonal"] = {"active": "winter", "ends_at": 1700000123.0}
        v1["decor_collection"] = {"owned": ["decor_lamp_01"]}
        v1["custom_future_block"] = {"important": 42}
        check(_write_json(p, SaveService.FILE_MAIN, v1), "v1 с заполненными блоками записан")
        var gs: Node = _make_state(dir)
        check(bool(gs.migrated_from_v1), "миграция v1 -> v5 выполнена")
        check(int(gs.player.coins) == 20 and int(gs.player.xp) == 5, "основной прогресс не сброшен")
        check(gs.orders.is_completed("story_01"), "выполненные заказы перенесены")
        check(gs.get_inventory_used_count() == 0, "миграция не переносит предметы в инвентарь")
        _drop_state(gs)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "файл перезаписан в схеме 8")
        # 34: блоки пережили миграцию
        check(bool((saved.get("tutorial", {}) as Dictionary).get("finished", false)), "tutorial пережил миграцию")
        check(absf(float((saved.get("daily_rewards", {}) as Dictionary).get("last_claim_unix", 0.0)) - 1700000000.0) < 0.01,
                "daily_rewards пережил миграцию")
        check(String((saved.get("seasonal", {}) as Dictionary).get("active", "")) == "winter",
                "seasonal пережил миграцию")
        check((saved.get("decor_collection", {}) as Dictionary).get("owned", []).size() == 1,
                "decor_collection пережил миграцию")
        check(saved.has("custom_future_block"), "неизвестный блок пережил миграцию")


# ---------------------------------------------------------------- баланс (35-37)

## Полный путь с перемещениями в инвентарь: по-прежнему 6555 монет,
## 1529 опыта, ровно 10 звёзд на 10 ремонтов; выбранный декор (37)
## переживает миграцию v4 -> v5 и сохранение.
func _test_balance_with_inventory_moves() -> void:
        _current = "stage6_balance"
        _dir_counter += 1
        var dir := "user://stage6_bal_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        # дополнительный предмет (не относится к заказам) — перемещается
        # в инвентарь посреди прохождения и возвращается в конце
        gs.board.place_item(ItemInstance.new("packing_01"), 47)
        _gs_complete_orders(gs, 15)
        var extra: ItemInstance = gs.board.get_item(47)
        var r_inv: Dictionary = gs.move_board_item_to_inventory(47, 1)
        check(bool(r_inv.ok), "дополнительный предмет в инвентаре посреди пути")
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs)
        var r_back: Dictionary = gs.move_inventory_item_to_board(1, 47)
        check(bool(r_back.ok), "дополнительный предмет возвращён на поле")
        check(String(gs.board.get_item(47).instance_id) == String(extra.instance_id),
                "возвращён тот же экземпляр (instance_id не изменился)")
        # 35: полный путь — прежние суммы
        check(gs.orders.completed_count() == 30, "30 заказов выполнены")
        check(gs.room.completed_count() == 10, "10 ремонтов выполнены")
        check(int(gs.player.coins) == TOTAL_COINS, "полный путь: ровно %d монет (%d)" % [TOTAL_COINS, gs.player.coins])
        check(int(gs.player.xp) == TOTAL_XP, "полный путь: ровно %d опыта (%d)" % [TOTAL_XP, gs.player.xp])
        # 36: 10 ремонтов по-прежнему стоят ровно 10 звёзд
        var star_cost := 0
        for def in gs.registry.repairs_in_order():
                star_cost += (def as RepairDefinition).star_cost
        check(star_cost == 10, "все 10 ремонтов стоят ровно 10 звёзд (%d)" % star_cost)
        check(int(gs.player.stars) == 0, "после пути звёзд осталось ровно 0")
        # инвентарные перемещения не влияли на валюты
        check(gs.get_inventory_used_count() == 0, "инвентарь пуст в конце пути")
        _drop_state(gs)

        # 37: выбранный декор переживает миграцию v4 -> v5 и сохранение
        var finished: Node = _make_finished_state("baldec")
        check(bool(finished.select_decor("rug_sage").ok), "выбран rug_sage")
        finished.save_now()
        var src_dir: String = finished.test_save_dir
        _drop_state(finished)
        _dir_counter += 1
        var dir2 := "user://stage6_baldec_%d" % (_dir_counter + STAGE6_DIR_BASE)
        var p2 := _platform_for(dir2)
        p2.delete_save_file(SaveService.FILE_MAIN)
        p2.delete_save_file(SaveService.FILE_BACKUP)
        p2.delete_save_file(SaveService.FILE_TEMP)
        var v4: Dictionary = _read_json(_platform_for(src_dir), SaveService.FILE_MAIN)
        v4["meta"]["schema_version"] = 4
        v4["meta"]["app_version"] = "0.5.0"
        check(_write_json(p2, SaveService.FILE_MAIN, v4), "v4 с выбранным декором записан")
        var gs2: Node = _make_state(dir2)
        check(gs2.is_decor_unlocked(), "декор открыт после миграции v4 -> v5")
        check(gs2.get_equipped_decor("rug") == "rug_sage", "выбранный декор пережил миграцию")
        check(gs2.get_decor_visible_layers().size() == 5, "пять видимых слоёв после миграции")
        gs2.select_decor("lamp_terracotta")
        gs2.save_now()
        _drop_state(gs2)
        var gs3: Node = _make_state(dir2)
        check(gs3.get_equipped_decor("rug") == "rug_sage" and gs3.get_equipped_decor("lamp") == "lamp_terracotta",
                "выбор декора пережил миграцию и повторное сохранение")
        check(gs3.get_inventory_used_count() == 0, "декор-профиль: инвентарь пуст")
        _drop_state(gs3)


# ---------------------------------------------------------------- цепочки (38)

## Инвентарь не открывает декор и не влияет на цепочки: wood/baking
## остаются закрытыми, select_decor до finish_workshop — locked.
func _test_inventory_does_not_affect_unlocks() -> void:
        _current = "stage6_unlocks"
        var gs: Node = _stage6_state("locks")
        var cells: Array = _place_items(gs, "sewing_01", 2)
        gs.move_board_item_to_inventory(cells[0], 0)
        gs.move_inventory_item_to_board(0, -1)
        gs.move_board_item_to_inventory(cells[1], 0)
        # цепочки не изменились
        check(gs.progression.is_chain_unlocked("sewing") and gs.progression.is_chain_unlocked("packing"),
                "стартовые цепочки открыты")
        check(gs.progression.is_chain_unlocked("wood") == false, "wood по-прежнему закрыт")
        check(gs.progression.is_chain_unlocked("baking") == false, "baking по-прежнему закрыт")
        # декор не открыт, выбор невозможен
        check(gs.is_decor_unlocked() == false, "декор не открыт перемещениями")
        check(gs.orders.completed_count() == 0, "заказы не выполнены «переносами»")
        var rd: Dictionary = gs.select_decor("rug_sage")
        check(bool(rd.ok) == false and String(rd.reason) == "locked", "select_decor до открытия: locked")
        check(gs.get_decor_visible_layers().is_empty(), "видимых декоративных слоёв нет")
        # окно заказов не сдвинулось
        check(int(gs.orders.next_story_number()) == 1, "указатель сюжета на story_01")
        _drop_state(gs)


# ---------------------------------------------------------------- UI (39)

## Общие проверки панели инвентаря в любом состоянии: панель, слоты,
## кнопки и поле целиком в окне; кнопки от 48; длинные тексты не
## расширяют колонку.
func _check_inventory_layout(ui: Control, tag: String) -> void:
        var panel: Control = ui.get("inventory_panel")
        check(panel != null and panel.is_visible_in_tree(), "%s: панель видна" % tag)
        if panel == null:
                return
        var vis := _visible_rect(ui)
        var panel_rect: Rect2 = panel.get_global_rect()
        check(_rect_inside(panel_rect, vis), "%s: панель целиком в окне (%s)" % [tag, panel_rect])
        check(panel.get_combined_minimum_size().x <= COLUMN_WIDTH + 0.5,
                        "%s: min width панели %.0f <= %.0f (длинные тексты не расширяют)"
                                                        % [tag, panel.get_combined_minimum_size().x, COLUMN_WIDTH])
        # кнопка закрытия всегда доступна
        var close: Control = panel.get("close_button")
        check(close != null and close.is_visible_in_tree(), "%s: кнопка закрытия видна" % tag)
        check(close.size.y >= MIN_TOUCH_HEIGHT, "%s: закрытие высотой %.0f >= 48" % [tag, close.size.y])
        check(_rect_inside(close.get_global_rect(), vis), "%s: закрытие целиком в окне" % tag)
        # три слота полностью видны и различимы
        var slots: Array = panel.get("slot_buttons")
        check(slots.size() == 3, "%s: три слота (%d)" % [tag, slots.size()])
        var panel_bottom := 0.0
        for i in range(slots.size()):
                var sb: Control = slots[i]
                check(sb.is_visible_in_tree(), "%s: слот %d виден" % [tag, i])
                check(sb.size.y >= MIN_TOUCH_HEIGHT, "%s: слот %d высотой %.0f >= 48" % [tag, i, sb.size.y])
                check(_rect_inside(sb.get_global_rect(), panel_rect), "%s: слот %d целиком внутри панели" % [tag, i])
                check(_rect_inside(sb.get_global_rect(), vis), "%s: слот %d целиком в окне" % [tag, i])
                panel_bottom = maxf(panel_bottom, sb.get_global_rect().end.y)
        check(panel_bottom <= vis.end.y - 10.0, "%s: панель не обрезана снизу (низ слотов %.0f, запас %.0f)"
                                        % [tag, panel_bottom, vis.end.y - panel_bottom])
        # подсказка и «На поле»
        var hint: Control = panel.get("hint_label")
        check(hint != null and hint.is_visible_in_tree() and String(hint.get("text")) != "",
                        "%s: подсказка не пустая" % tag)
        var to_field: Control = panel.get("to_field_button")
        check(to_field != null and to_field.is_visible_in_tree(), "%s: кнопка «На поле» видна" % tag)
        check(to_field.size.y >= MIN_TOUCH_HEIGHT, "%s: «На поле» высотой %.0f >= 48" % [tag, to_field.size.y])
        check(_rect_inside(to_field.get_global_rect(), panel_rect), "%s: «На поле» внутри панели" % tag)
        # merge-поле остаётся полностью видимым
        var board: Control = ui.get("board_view")
        check(_rect_inside(board.get_global_rect(), vis), "%s: merge-поле целиком в окне" % tag)
        # HUD: инвентарь не вытесняет «Мастерская» и «Меню»
        var hud: Object = ui.get("hud")
        var col: Control = (hud as Node).get_parent()
        check(col.size.x <= COLUMN_WIDTH + 1.5, "%s: колонка не шире %.0f (%.0f)" % [tag, COLUMN_WIDTH, col.size.x])
        check(_rect_inside(col.get_global_rect(), vis), "%s: колонка целиком в окне" % tag)


## Срок жизни копии и оригинала при прерывании возврата после drag.end().
func _test_return_lifetime(reset_count: int = 1) -> void:
        _current = "return_lifetime"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui := await _build_main_ui()
        if ui == null:
                return
        var board = ui.board_view
        var cases := ["ordinary", "blocked", "rapid", "inventory", "room", "refresh",
                        "free_origin", "transfer"]
        for i in range(reset_count):
                cases.append("reset_%d" % i)
        cases.append("free_scene")
        for tag in cases:
                _fresh_profile(gs)
                gs.skip_tutorial()
                var a := ItemInstance.new("sewing_02")
                var b := ItemInstance.new("wood_02")
                var i: int = gs.board.first_empty_index()
                gs.board.place_item(a, i)
                var j: int = gs.board.first_empty_index()
                gs.board.place_item(b, j)
                var drag: DragController = board.drag
                check(drag.begin(i), tag + ": захват доступен")
                drag.update_hover(j if tag == "blocked" else i)
                var result := drag.end()
                check(result.action == "returned" and not drag.is_active(), tag + ": жест завершён возвратом")
                var flight: Tween = board._return_tween
                var copy: WeakRef = weakref(board._returning_view)
                check(flight != null and flight.is_running() and not board.item_views[a.instance_id].visible,
                                tag + ": оригинал скрыт только на время полёта")
                if flight == null:
                        continue
                # Удерживаем именно этот Tween, чтобы гарантировать порядок удаления
                # оригинала и вызова callback независимо от скорости машины.
                if tag != "ordinary":
                        flight.pause()
                match tag:
                        "ordinary", "blocked":
                                pass
                        "rapid":
                                check(drag.begin(j) and board.item_views[a.instance_id].visible,
                                                tag + ": первый оригинал восстановлен при повторном захвате")
                                drag.cancel()
                        "inventory":
                                ui.toggle_inventory(true)
                                check(board.selection_mode, tag + ": включён выбор предметов")
                                ui.toggle_inventory(false)
                        "room":
                                ui.show_room(true)
                                check(ui.in_room, tag + ": мастерская открыта")
                                ui.show_room(false)
                        "refresh":
                                gs.board.board_reset.emit()
                        "free_origin":
                                board.item_views[a.instance_id].free()
                        "transfer":
                                check(gs.move_board_item_to_inventory(i).ok, tag + ": перенос в инвентарь")
                        "free_scene":
                                ui.free()
                                check(not is_instance_valid(board) and copy.get_ref() == null and not drag.is_active(),
                                                tag + ": сцена и копия освобождены")
                                check(gs.board.get_item(i) == a and gs.board.get_item(j) == b,
                                                tag + ": данные предметов сохранены")
                                break
                        _:
                                _fresh_profile(gs)
                # Пропускаем очередь queue_free, затем завершаем только живой Tween.
                await _tree.process_frame
                if tag != "ordinary" and flight.is_valid():
                        flight.custom_step(0.151)
                var deadline := Time.get_ticks_msec() + 2000
                while (board._returning_view != null or copy.get_ref() != null) and Time.get_ticks_msec() < deadline:
                        await _tree.process_frame
                check(copy.get_ref() == null and board._returning_view == null and board.floating == null,
                                tag + ": нет зависшей копии")
                check(not drag.is_active() and not board.selection_mode and board.is_visible_in_tree(),
                                tag + ": ввод разблокирован")
                if tag.begins_with("reset_"):
                        check(gs.board.count_items() == 0 and board.item_views.is_empty(),
                                        tag + ": сброшенное поле пусто")
                        gs.skip_tutorial()
                        gs.board.place_item(b, j)
                elif tag == "transfer":
                        check(gs.move_inventory_item_to_board(0, i).ok, tag + ": предмет возвращён на поле")
                check(gs.board.get_item(j) == b and (tag.begins_with("reset_") or gs.board.get_item(i) == a),
                                tag + ": экземпляры и клетки совпадают")
                var visible := 0
                for child in board.get_children():
                        if child is ItemView and child.is_visible_in_tree():
                                visible += 1
                check(visible == gs.board.count_items() and board.item_views.size() == visible,
                                tag + ": нет дубликатов представлений")
                for id in board.item_views:
                        var view = board.item_views[id]
                        check(is_instance_valid(view) and view.is_visible_in_tree() and view.item.instance_id == id
                                        and view.position == board.cell_position(gs.board.find_item_index_by_instance(id)),
                                        tag + ": предмет виден на своём месте")
                check(drag.begin(j), tag + ": следующий захват работает")
                drag.cancel()
        _fresh_profile(gs)


## UI инвентаря: закрытая/открытая панель, заполнение, выбор предметов
## поля и инвентаря, возвраты, toast-сообщения, комната/декор,
## drag-and-drop при закрытой панели. Логическая компоновка 720x1280 —
## та же, что рендерится в окне 405x720 (canvas_items + expand).
func _test_ui_inventory() -> void:
        _current = "ui_inventory_stage6"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(3)
        var hud: Object = ui.get("hud")
        var inv_btn: Button = ui.get("bottom_buttons")[2]
        var counter: Label = ui.get("inventory_count")
        var panel: Control = ui.get("inventory_panel")
        var board: Control = ui.get("board_view")

        # --- главный экран с закрытым инвентарём
        check(bool(ui.get("inventory_open")) == false, "панель закрыта после запуска")
        check(inv_btn != null and inv_btn.is_visible_in_tree(), "кнопка «Инвентарь» видна")
        check(inv_btn.find_child("Text", true, false).text == "Инвентарь" and counter.text == "0/3", "кнопка показывает «Инвентарь» и 0/3")
        check(inv_btn.size.y >= MIN_TOUCH_HEIGHT, "кнопка инвентаря высотой %.0f >= 48" % inv_btn.size.y)
        check(panel.is_visible_in_tree() == false, "панель скрыта")
        check(board.get("selection_mode") == false, "режим выбора выключен")
        _check_buttons_inside(ui, "закрытый-инвентарь")
        check(_rect_inside(inv_btn.get_global_rect(), _visible_rect(ui)), "кнопка инвентаря целиком в окне")
        var board_state_before: Array = gs.board.to_dict()
        var status: Control = ui.get("status_label")
        var neutral: Control = ui.get("neutral_info_panel")
        check(neutral.is_visible_in_tree() and not status.is_visible_in_tree(),
                "компактные генераторы видны без дублирующей строки при закрытой панели")

        # --- пустой открытый инвентарь
        inv_btn.pressed.emit()
        await _frames(3)
        check(bool(ui.get("inventory_open")), "панель открыта кнопкой HUD")
        check(panel.is_visible_in_tree(), "панель видна")
        check(board.get("selection_mode") == true, "режим выбора включён")
        check(status.is_visible_in_tree() == false, "строка состояния уступает место панели")
        _check_inventory_layout(ui, "пустой")
        check(gs.board.to_dict() == board_state_before, "открытие панели не меняет состояние поля")
        # пустые слоты визуально отличаются (подпись «Пусто», ItemView скрыт)
        var slots_empty: Array = panel.get("slot_buttons")
        var views_empty: Array = panel.get("item_views")
        for i in range(3):
                check(String((slots_empty[i] as Button).text) == "Пусто", "пустой слот %d подписан «Пусто»" % i)
                check((views_empty[i] as ItemView).is_visible_in_tree() == false, "пустой слот %d без предмета" % i)
        check(int(ui.get("selected_board_cell")) == -1 and int(ui.get("selected_inventory_slot")) == -1,
                        "при открытии выбора нет")
        var hint0: Label = panel.get("hint_label")
        check(String(hint0.text) == Loc.t("inventory.hint_select"), "подсказка выбора предмета поля")

        # --- предметы на поле (штатно генераторами) и перемещение 3 предметов
        for _i in range(4):
                gs.try_use_generator("workshop_box")
        await _frames(2)
        var item_cells: Array = []
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        item_cells.append(i)
        check(item_cells.size() >= 3, "на поле есть предметы (%d)" % item_cells.size())
        var board_rect_open: Rect2 = board.get_global_rect()
        var r1: Dictionary = gs.move_board_item_to_inventory(item_cells[0], 0)
        var r2: Dictionary = gs.move_board_item_to_inventory(item_cells[1], 1)
        var r3: Dictionary = gs.move_board_item_to_inventory(item_cells[2], 2)
        check(bool(r1.ok) and bool(r2.ok) and bool(r3.ok), "три предмета в инвентаре (3/3)")
        await _frames(2)
        check(counter.text == "3/3" and hud.get("inventory_button").text == "Инвентарь · 3/3", "кнопка показывает «Инвентарь · 3/3» (%s)" % counter.text)
        check(gs.get_inventory_used_count() == 3, "used_count 3")
        _check_inventory_layout(ui, "заполненный-3-3")
        # геометрия поля не изменилась от количества предметов в инвентаре
        check(_same_rect(board.get_global_rect(), board_rect_open),
                        "размер и геометрия BoardView не зависят от предметов в инвентаре")
        # занятые слоты: ItemView с определением предмета, без «Пусто»
        var slots_full: Array = panel.get("slot_buttons")
        var views_full: Array = panel.get("item_views")
        for i in range(3):
                check(String((slots_full[i] as Button).text) == "", "занятый слот %d без подписи «Пусто»" % i)
                var v: ItemView = views_full[i]
                check(v.is_visible_in_tree(), "слот %d показывает ItemView" % i)
                check(v.item != null and v.def != null, "слот %d: ItemView с предметом и определением" % i)

        # --- выбор предмета на поле: рамка, повторное нажатие, генератор
        gs.try_use_generator("workshop_box")
        await _frames(2)
        var live_cells: Array = []
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        live_cells.append(i)
        check(live_cells.size() >= 1, "на поле остался предмет для выбора")
        var pick: int = live_cells[0]
        board.call("_handle_press", pick)
        await _frames(2)
        check(int(ui.get("selected_board_cell")) == pick, "предмет поля выбран (%d)" % pick)
        check(board.get("selected_cell") == pick, "рамка выбора на клетке поля")
        check((board.get("cell_views") as Array)[pick].get("selected") == true, "клетка с рамкой выбора")
        check((board.get("drag") as DragController).is_active() == false, "перетаскивание не началось (выбор вместо жеста)")
        check(String(hint0.text) == Loc.t("inventory.hint_cancel_board"), "3/3: повторное нажатие снимает выбор")
        # повторное нажатие снимает выбор
        board.call("_handle_press", pick)
        await _frames(2)
        check(int(ui.get("selected_board_cell")) == -1, "повторное нажатие снимает выбор")
        check((board.get("cell_views") as Array)[pick].get("selected") == false, "рамка снята")
        # генератор не выбирается как предмет
        var gen_cell: int = gs.board.find_generator_index("workshop_box")
        var gen_cells_before: int = gs.board.count_items()
        board.call("_handle_press", gen_cell)
        await _frames(2)
        check(int(ui.get("selected_board_cell")) == -1, "генератор не выбран как предмет")
        check((board.get("cell_views") as Array)[gen_cell].get("selected") == false, "на генераторе нет рамки выбора")

        # --- заполненный инвентарь: понятный toast
        var pick2 := -1
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                                pick2 = i
                                break
        board.call("_handle_press", pick2)
        await _frames(2)
        check(int(ui.get("selected_board_cell")) == pick2, "предмет выбран для переноса в полный инвентарь")
        (slots_full[0] as Button).pressed.emit()
        await _frames(2)
        var toast: Label = ui.get("toast_label")
        check(String(toast.text) == Loc.t("toast.inventory.full"), "заполненный инвентарь: понятный toast (%s)" % String(toast.text))
        check(gs.get_inventory_used_count() == 3, "предмет не переместился в полный инвентарь")
        check(int(ui.get("selected_board_cell")) == pick2, "выбор сохранён после отказа")

        # --- возврат: выбор предмета инвентаря и свободная клетка поля
        # (сначала снимаем выбор предмета поля — повторное нажатие)
        board.call("_handle_press", pick2)
        await _frames(2)
        check(int(ui.get("selected_board_cell")) == -1, "выбор предмета поля снят повторным нажатием")
        (slots_full[1] as Button).pressed.emit()
        await _frames(2)
        check(int(ui.get("selected_inventory_slot")) == 1, "предмет инвентаря выбран (слот 1)")
        check(int(panel.get("selected_slot")) == 1, "панель: рамка выбора на слоте 1")
        check(String(hint0.text) == Loc.t("inventory.hint_to_field"), "подсказка возврата на поле")
        # свободные клетки поля подсвечены
        var cell_views_arr: Array = board.get("cell_views")
        var free_highlighted := 0
        for i in range(BOARD_SIZE):
                if gs.board.is_empty(i) and int(cell_views_arr[i].get("highlight")) == MergeCellView.Highlight.FREE_SOFT:
                                free_highlighted += 1
        check(free_highlighted == gs.board.free_cell_count(), "все свободные клетки подсвечены (%d)" % free_highlighted)
        check(int(ui.get("selected_board_cell")) == -1, "выбор поля снят при выборе слота")
        # повторное нажатие на выбранный слот снимает выбор
        (slots_full[1] as Button).pressed.emit()
        await _frames(2)
        check(int(ui.get("selected_inventory_slot")) == -1, "повторное нажатие на слот снимает выбор")
        # выбор снова и возврат на свободную клетку поля
        (slots_full[1] as Button).pressed.emit()
        await _frames(2)
        check(int(ui.get("selected_inventory_slot")) == 1, "слот 1 снова выбран")
        var free_cell := -1
        for i in range(BOARD_SIZE):
                if gs.board.is_empty(i):
                                free_cell = i
                                break
        var item_slot1: ItemInstance = gs.get_inventory_item(1)
        board.call("_handle_press", free_cell)
        await _frames(2)
        check(gs.board.get_item(free_cell) == item_slot1, "предмет возвращён на выбранную клетку")
        check(String(gs.board.get_item(free_cell).instance_id) == String(item_slot1.instance_id),
                        "возвращён тот же экземпляр")
        check(gs.get_inventory_used_count() == 2, "в инвентаре 2/3")
        check(int(ui.get("selected_inventory_slot")) == -1 and int(ui.get("selected_board_cell")) == -1,
                        "после перемещения выбор сброшен")
        check(counter.text == "2/3" and hud.get("inventory_button").text == "Инвентарь · 2/3", "кнопка показывает «Инвентарь · 2/3»")
        check((views_full[1] as ItemView).is_visible_in_tree() == false, "слот 1 освободился (ItemView скрыт)")

        board.call("_handle_press", free_cell)
        check(String(hint0.text) == Loc.t("inventory.hint_to_slot"), "подсказка «нажмите на свободный слот»")
        board.call("_handle_press", free_cell)

        # --- кнопка «На поле»: первая свободная клетка
        var to_field: Button = panel.get("to_field_button")
        check(to_field.disabled, "«На поле» неактивна без выбора")
        (slots_full[2] as Button).pressed.emit()
        await _frames(2)
        check(to_field.disabled == false, "«На поле» активна при выбранном предмете")
        var first_free: int = gs.board.first_empty_index()
        var item_slot2: ItemInstance = gs.get_inventory_item(2)
        to_field.pressed.emit()
        await _frames(2)
        check(gs.board.get_item(first_free) == item_slot2, "«На поле» вернула предмет в первую свободную клетку")
        check(gs.get_inventory_used_count() == 1, "в инвентаре 1/3")
        check(to_field.disabled, "«На поле» снова неактивна")
        check(_same_rect(board.get_global_rect(), board_rect_open), "геометрия поля стабильна")

        # --- полный инвентарь + полное поле: toast «На поле нет свободных клеток»
        gs.move_board_item_to_inventory(_first_item_cell(gs), 1)
        check(gs.get_inventory_used_count() == 2, "2/3 перед заполнением поля")
        _fill_board(gs, "sewing_01")
        check(gs.board.free_cell_count() == 0, "поле заполнено")
        (slots_full[0] as Button).pressed.emit()
        await _frames(2)
        to_field.pressed.emit()
        await _frames(2)
        check(String(toast.text) == Loc.t("toast.inventory.board_full"),
                        "полное поле: понятный toast (%s)" % String(toast.text))
        check(gs.get_inventory_used_count() == 2, "предмет остался в инвентаре при полном поле")
        # занятая клетка: понятный toast
        var any_item_cell := _first_item_cell(gs)
        board.call("_handle_press", any_item_cell)
        await _frames(2)
        check(String(toast.text) == Loc.t("toast.inventory.cell_occupied"),
                        "занятая клетка: понятный toast (%s)" % String(toast.text))
        check(int(ui.get("selected_inventory_slot")) == 0, "выбор слота сохранён после отказа")
        # очистка: снимаем выбор, освобождаем клетки
        (slots_full[0] as Button).pressed.emit()
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM and i != any_item_cell:
                                gs.board.remove_item(i)
        await _frames(2)

        # --- закрытие панели: выбор безопасно сбрасывается
        board.call("_handle_press", any_item_cell)
        await _frames(2)
        check(int(ui.get("selected_board_cell")) == any_item_cell, "предмет выбран перед закрытием")
        (panel.get("close_button") as Button).pressed.emit()
        await _frames(2)
        check(bool(ui.get("inventory_open")) == false, "панель закрыта кнопкой «×»")
        check(panel.is_visible_in_tree() == false, "панель скрыта после закрытия")
        check(int(ui.get("selected_board_cell")) == -1 and int(ui.get("selected_inventory_slot")) == -1,
                        "при закрытии выбор сброшен")
        check(board.get("selection_mode") == false, "режим выбора выключен")
        check(neutral.is_visible_in_tree() and not status.is_visible_in_tree(),
                "компактные генераторы вернулись без дублирующей строки")
        check(gs.board.to_dict().size() == BOARD_SIZE, "поле в порядке после закрытия панели")

        # --- drag-and-drop-слияние продолжает работать при закрытой панели
        var drag_cells: Array = []
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                                drag_cells.append(i)
        check(drag_cells.size() >= 1, "предмет для проверки перетаскивания")
        var drag: DragController = board.get("drag")
        var d_from: int = drag_cells[0]
        var item_d: ItemInstance = gs.board.get_item(d_from)
        check(bool(drag.begin(d_from)), "перетаскивание начинается при закрытой панели")
        drag.update_hover(d_from)
        var d_res: Dictionary = drag.end()
        check(String(d_res.get("action", "")) == "returned", "отпускание в своей клетке — возврат без изменений")
        check(gs.board.get_item(d_from) == item_d, "предмет на месте после возврата")

        # --- комната: инвентарь закрывается и не перекрывает управление
        inv_btn.pressed.emit()
        await _frames(2)
        check(bool(ui.get("inventory_open")), "панель открыта перед входом в комнату")
        ui.call("show_room", true)
        await _frames(3)
        check(bool(ui.get("inventory_open")) == false, "вход в комнату закрыл панель инвентаря")
        check(panel.is_visible_in_tree() == false, "панель не видна в комнате")
        check(not hud.get("inventory_button").is_visible_in_tree() and inv_btn.is_visible_in_tree(), "в комнате доступен только нижний инвентарь")
        check(hud.get("workshop_button").is_visible_in_tree() == false, "«Мастерская» скрыта в комнате (компоновка этапа 3)")
        var room_screen: Control = ui.get("room_screen")
        check(room_screen.is_visible_in_tree(), "экран комнаты виден")
        _check_buttons_inside(ui, "комната-инвентарь-закрыт")
        ui.call("show_room", false)
        await _frames(2)
        check(inv_btn.is_visible_in_tree(), "возврат на поле: кнопка инвентаря видна")
        check(bool(ui.get("inventory_open")) == false, "после комнаты панель по-прежнему закрыта")

        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- demo (40)

## Повторный запуск demo-последовательности --screenshot-inventory
## начинается с чистого профиля и не зависит от прошлого состояния.
func _test_demo_inventory_independence() -> void:
        _current = "stage6_demo_independence"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        # «грязный» профиль: посторонний прогресс, валюта и предмет в инвентаре
        _gs_complete_orders(gs, 5)
        gs.economy.grant(777, 77, 3)
        gs.board.place_item(ItemInstance.new("sewing_01"), 0)
        var dirty_move: Dictionary = gs.move_board_item_to_inventory(0)
        check(bool(dirty_move.ok), "грязный профиль: предмет в инвентаре")
        gs.save_now()
        check(gs.get_inventory_used_count() == 1, "грязный профиль: 1/3")
        check(int(gs.player.coins) > 700, "грязный профиль: монеты начислены")

        # demo-последовательность (как в --screenshot-inventory, состояние two)
        ui.call("_dev_fresh_profile")
        check(gs.get_inventory_used_count() == 0, "demo: инвентарь чист после сброса профиля")
        check(gs.orders.completed_count() == 0 and gs.room.completed_count() == 0,
                        "demo: заказы и ремонты не выполнялись")
        for _i in range(5):
                gs.try_use_generator("workshop_box")
        for _i in range(3):
                gs.try_use_generator("pantry")
        var moved := 0
        while moved < 2:
                var idx := _first_item_cell(gs)
                if idx == -1:
                        break
                var r: Dictionary = gs.move_board_item_to_inventory(idx)
                if not bool(r.ok):
                        break
                moved += 1
        check(moved == 2, "demo: два предмета перемещены штатно (%d)" % moved)
        check(gs.get_inventory_used_count() == 2, "demo: «Инвентарь · 2/3»")
        check(int(gs.player.coins) == 0 and int(gs.player.xp) == 0 and int(gs.player.stars) == 0,
                        "demo: валюты базовые (грязные 777 исчезли)")
        check(gs.orders.completed_count() == 0, "demo: прошлые заказы не мешают (0 выполнено)")
        check(gs.room.completed_count() == 0, "demo: ремонты не выполнялись")

        # повторный запуск: от прошлого запуска не зависит
        var extra: Dictionary = gs.move_board_item_to_inventory(_first_item_cell(gs))
        check(bool(extra.ok), "третий предмет убран (инвентарь 3/3)")
        gs.save_now()
        check(gs.get_inventory_used_count() == 3, "перед повторным demo: 3/3")
        ui.call("_dev_fresh_profile")
        for _i in range(5):
                gs.try_use_generator("workshop_box")
        for _i in range(3):
                gs.try_use_generator("pantry")
        var moved2 := 0
        while moved2 < 2:
                var idx := _first_item_cell(gs)
                if idx == -1:
                        break
                var r: Dictionary = gs.move_board_item_to_inventory(idx)
                if not bool(r.ok):
                        break
                moved2 += 1
        check(moved2 == 2 and gs.get_inventory_used_count() == 2,
                        "повторный demo: снова ровно 2/3 (прошлый инвентарь не унаследован)")
        check(int(gs.player.coins) == 0, "повторный demo: монеты снова базовые")

        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()
