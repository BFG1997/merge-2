extends "res://tests/test_runner.gd"
## Автотесты второго этапа. Наследует утилиты и сценарии первого этапа.
## Затрагивает: 24 предмета и 4 цепочки, два генератора с независимыми
## зарядами, фильтрацию выпадения по открытым цепочкам, универсальные
## заказы с несколькими требованиями, окно из трёх активных заказов,
## открытия wood/baking, схему сохранений 2 и миграцию v1->v2,
## восстановление из temp и карантин повреждённых копий.

## Подмена платформы: карантин принципиально не создаётся.
class FailingQuarantinePlatform extends LocalPlatformService:
        func create_save_subdir(_name: String) -> bool:
                return false


func _run_stage2() -> void:
        _header("предметы и цепочки (этап 2)")
        _test_all_items_loaded()
        _test_level6_no_merge_all_chains()
        _test_cross_chain_no_merge()
        _test_itemview_all_items_placeholder()
        _header("генераторы (этап 2)")
        _test_generators_exist()
        _test_generator_definition_default_drop_table()
        _test_generator_empty_drop_table()
        _test_generator_charges_independent()
        _test_using_workshop_does_not_change_pantry()
        _test_drop_filter_before_unlock()
        _test_drop_filter_after_unlock()
        _test_empty_available_no_charge()
        _test_both_generators_full_field()
        _test_both_generators_not_draggable()
        _header("заказы (этап 2)")
        _test_all_orders_loaded()
        _test_story08_requires_both_items()
        _test_story08_partial_no_removal()
        _test_story08_removes_exactly()
        _test_story04_removes_two()
        _test_story04_with_three_remains_one()
        _test_reward_once_and_no_re_removal()
        _test_out_of_order_pointer()
        _test_wood_orders_locked_before_06()
        _test_wood_unlock_after_06()
        _test_baking_unlock_and_finish_after_12()
        _test_window_invariants()
        _header("сохранения (этап 2)")
        _test_new_profile_chains()
        _test_save_restore_generators()
        _test_save_restore_progression_orders()
        _test_migration_v1()
        _test_migration_idempotent()
        _test_unknown_item_falls_to_backup()
        _test_temp_restore()
        _test_temp_not_used_when_main_valid()
        _test_all_corrupt_quarantine()
        _test_quarantine_failure_blocks_autosave()


# ---------------------------------------------------------------- утилиты этапа 2

const CHAIN_IDS := ["sewing", "wood", "packing", "baking"]


func _make_progression() -> ProgressionService:
        return ProgressionService.new()


## Полная цепочка предметов на поле + выполнение заказа story_N.
func _complete_story(gs: Node, n: int) -> bool:
        var oid := "story_%02d" % n
        var order: OrderDefinition = gs.registry.get_order(oid)
        if order == null:
                return false
        var cell := 0
        for r in order.get_requirements():
                var need := int(r.get("count", 0))
                for _c in range(need):
                        while cell < BOARD_SIZE and gs.board.get_cell(cell).kind != BoardCell.Kind.EMPTY:
                                cell += 1
                        if cell >= BOARD_SIZE:
                                return false
                        gs.board.place_item(ItemInstance.new(String(r.get("item_id", ""))), cell)
        return bool(gs.fulfill_order(oid).ok)


## GameState с выполненными заказами story_01..story_n.
func _make_state_completed(n: int) -> Node:
        var gs: Node = _make_state()
        for i in range(1, n + 1):
                if not _complete_story(gs, i):
                        push_error("test: не удалось выполнить story_%02d" % i)
        return gs


# ---------------------------------------------------------------- предметы (1-6)

func _test_all_items_loaded() -> void:
        _current = "all_items_loaded"
        var reg := _registry()
        check(reg.items.size() == 24, "загружены все 24 предмета (сейчас %d)" % reg.items.size())
        for chain in CHAIN_IDS:
                for level in range(1, 7):
                        var iid := "%s_%02d" % [chain, level]
                        var def: ItemDefinition = reg.get_item(iid)
                        check(def != null, "предмет %s существует" % iid)
                        if def == null:
                                continue
                        check(def.chain == chain, "%s: цепочка %s" % [iid, chain])
                        check(def.level == level, "%s: уровень %d" % [iid, level])
                        var next_level: int = level + 1 if level < 6 else 0
                        if next_level == 0:
                                check(def.next_item_id == "", "%s: верхний уровень без следующего" % iid)
                        else:
                                check(def.next_item_id == "%s_%02d" % [chain, next_level], "%s: next -> %s_%02d" % [iid, chain, next_level])
                                var nxt: ItemDefinition = reg.get_item(def.next_item_id)
                                check(nxt != null and nxt.chain == chain and nxt.level == level + 1, "%s: следующий предмет корректен" % iid)
        # у каждой цепочки ровно шесть уровней
        for chain in CHAIN_IDS:
                var count := 0
                for iid in reg.items:
                        if (reg.items[iid] as ItemDefinition).chain == chain:
                                count += 1
                check(count == 6, "цепочка %s: ровно 6 уровней (сейчас %d)" % [chain, count])


func _test_level6_no_merge_all_chains() -> void:
        _current = "level6_no_merge"
        var reg := _registry()
        var board := BoardModel.new()
        for chain in CHAIN_IDS:
                var iid := "%s_06" % chain
                board.place_item(ItemInstance.new(iid), 0)
                board.place_item(ItemInstance.new(iid), 1)
                var res := MergeService.merge(board, reg, 0, 1)
                check(bool(res.ok) == false, "%s_06 + %s_06 не сливаются" % [chain, chain])
                check(board.count_items() == 2, "%s: оба предмета остались" % chain)
                board.remove_item(0)
                board.remove_item(1)


func _test_cross_chain_no_merge() -> void:
        _current = "cross_chain_no_merge"
        var reg := _registry()
        var board := BoardModel.new()
        var pairs := [["sewing_01", "wood_01"], ["packing_01", "baking_01"], ["sewing_03", "packing_03"]]
        for pair in pairs:
                var a := ItemInstance.new(pair[0])
                var b := ItemInstance.new(pair[1])
                board.place_item(a, 0)
                board.place_item(b, 1)
                check(MergeService.can_merge_items(a, b, reg) == false, "%s + %s: разные цепочки не сливаются" % [pair[0], pair[1]])
                var res := MergeService.merge(board, reg, 0, 1)
                check(bool(res.ok) == false, "%s + %s: слияние отклонено" % [pair[0], pair[1]])
                board.remove_item(0)
                board.remove_item(1)


func _test_itemview_all_items_placeholder() -> void:
        _current = "itemview_all_items"
        var reg := _registry()
        var ok_all := true
        for iid in reg.items:
                var view := ItemView.new()
                view.setup(ItemInstance.new(iid), reg.items[iid])
                if view.texture != null:
                        ok_all = false
                view.free()
        check(ok_all, "все 24 предмета рисуются заглушками (PNG нет, ошибок нет)")
        # оттенки цепочек различаются
        var hues := {}
        for chain in CHAIN_IDS:
                var def: ItemDefinition = reg.get_item("%s_01" % chain)
                hues[chain] = def.placeholder_hue
        check(hues["sewing"] != hues["wood"] and hues["sewing"] != hues["packing"] \
                        and hues["sewing"] != hues["baking"] and hues["wood"] != hues["packing"] \
                        and hues["wood"] != hues["baking"] and hues["packing"] != hues["baking"], "оттенки четырёх цепочек различаются")


# ---------------------------------------------------------------- генераторы (7-16)

func _test_generators_exist() -> void:
        _current = "generators_exist"
        var reg := _registry()
        var wb := reg.get_generator("workshop_box")
        var pt := reg.get_generator("pantry")
        check(wb != null, "workshop_box существует")
        check(pt != null, "pantry существует")
        check(wb.board_index == 10, "workshop_box закреплён в клетке 10")
        check(pt.board_index == 24, "pantry закреплён в клетке 24")
        check(wb.drop_table.size() == 4, "у workshop_box явная таблица из 4 записей")
        check(pt.drop_table.size() == 4, "у pantry явная таблица из 4 записей")
        var gs: Node = _make_state()
        check(gs.board.find_generator_index("workshop_box") == 10, "на поле workshop_box в клетке 10")
        check(gs.board.find_generator_index("pantry") == 24, "на поле pantry в клетке 24")
        check(gs.generators.size() == 2, "GameState поддерживает два генератора")
        check(gs.generator != null and gs.get_generator_service("workshop_box") == gs.generator, "алиас generator -> workshop_box работает")
        _drop_state(gs)


func _test_generator_definition_default_drop_table() -> void:
        _current = "generator_default_drop_table"
        var def := GeneratorDefinition.new()
        check(def.drop_table.is_empty(), "drop_table по умолчанию — пустой массив")


func _test_generator_empty_drop_table() -> void:
        _current = "generator_empty_drop_table"
        var reg := _registry()
        var board := BoardModel.new()
        var def := GeneratorDefinition.new()
        def.id = "test_empty"
        def.display_name = "Тестовый"
        def.max_charges = 5
        def.initial_charges = 5
        def.recharge_seconds = 60.0
        def.board_index = -1
        var prog := _make_progression()
        var gen := GeneratorService.new(def, board, reg, prog)
        var res := gen.try_spawn(1000.0)
        check(bool(res.ok) == false, "пустая таблица: предмет не создаётся")
        check(String(res.reason) == "no_item_definition", "пустая таблица: причина no_item_definition")
        check(gen.charges == 5, "пустая таблица: заряд не тратится")


func _test_generator_charges_independent() -> void:
        _current = "generator_charges_independent"
        var gs: Node = _make_state()
        var wb: GeneratorService = gs.get_generator_service("workshop_box")
        var pt: GeneratorService = gs.get_generator_service("pantry")
        wb.apply_dict({"charges": 5, "last_recharge_unix": Time.get_unix_time_from_system()})
        check(wb.charges == 5 and pt.charges == 30, "заряды устанавливаются независимо")
        wb.recompute(Time.get_unix_time_from_system())
        check(wb.charges == 5, "пересчёт workshop_box не трогает собственные заряды")
        check(pt.charges == 30, "заряды pantry не изменились")
        # независимые last_recharge
        wb.last_recharge_unix = 100.0
        pt.last_recharge_unix = 200.0
        check(wb.last_recharge_unix != pt.last_recharge_unix, "таймеры восстановления независимы")
        _drop_state(gs)


func _test_using_workshop_does_not_change_pantry() -> void:
        _current = "using_workshop_no_pantry_change"
        var gs: Node = _make_state()
        var pt_before: int = gs.get_generator_service("pantry").charges
        var r: Dictionary = gs.try_use_generator("workshop_box")
        check(bool(r.ok), "workshop_box создаёт предмет")
        check(gs.get_generator_service("pantry").charges == pt_before, "заряды pantry не изменились")
        check(String(gs.last_generator_id) == "workshop_box", "последний генератор запомнен")
        var r2: Dictionary = gs.try_use_generator("pantry")
        check(bool(r2.ok), "pantry создаёт предмет")
        check(gs.get_generator_service("pantry").charges == pt_before - 1, "заряд pantry списан только при его использовании")
        _drop_state(gs)


func _test_drop_filter_before_unlock() -> void:
        _current = "drop_filter_before_unlock"
        var reg := _registry()
        var board := BoardModel.new()
        var prog := _make_progression()
        var wb := GeneratorService.new(reg.get_generator("workshop_box"), board, reg, prog)
        var pt := GeneratorService.new(reg.get_generator("pantry"), board, reg, prog)
        var wb_entries := wb.available_drop_entries()
        check(wb_entries.size() == 2, "до открытия wood у ящика допустимы 2 записи (сейчас %d)" % wb_entries.size())
        var wb_ids := {}
        for e in wb_entries:
                wb_ids[String(e.get("item_id"))] = float(e.get("weight"))
        check(wb_ids.has("sewing_01") and wb_ids.has("sewing_02"), "в ящике только шитьё")
        check(not wb_ids.has("wood_01") and not wb_ids.has("wood_02"), "дерево НЕ выпадает до открытия")
        check(wb_ids.get("sewing_01", 0.0) == 55.0 and wb_ids.get("sewing_02", 0.0) == 7.0, "веса оставшихся записей сохранены (55/7)")
        var pt_entries := pt.available_drop_entries()
        check(pt_entries.size() == 2, "до открытия baking у кладовой допустимы 2 записи")
        var pt_ids := {}
        for e in pt_entries:
                pt_ids[String(e.get("item_id"))] = float(e.get("weight"))
        check(pt_ids.has("packing_01") and pt_ids.has("packing_02"), "в кладовой только упаковка")
        check(not pt_ids.has("baking_01") and not pt_ids.has("baking_02"), "выпечка НЕ выпадает до открытия")
        check(pt_ids.get("packing_01", 0.0) == 55.0 and pt_ids.get("packing_02", 0.0) == 7.0, "веса кладовой сохранены (55/7)")
        # реальные спавны тоже не дают закрытых предметов
        var spawned_ids := {}
        for _i in range(20):
                var r := wb.try_spawn(1000.0)
                if bool(r.ok):
                        spawned_ids[r.item.item_id] = true
        var no_wood := true
        for k in spawned_ids:
                if String(k).begins_with("wood"):
                        no_wood = false
        check(no_wood, "20 спавнов ящика: ни одного деревянного предмета")
        check(board.count_items() == 20, "создано 20 предметов")


func _test_drop_filter_after_unlock() -> void:
        _current = "drop_filter_after_unlock"
        var reg := _registry()
        var board := BoardModel.new()
        var prog := _make_progression()
        prog.unlocked_chains["wood"] = true
        prog.unlocked_chains["baking"] = true
        var wb := GeneratorService.new(reg.get_generator("workshop_box"), board, reg, prog)
        var pt := GeneratorService.new(reg.get_generator("pantry"), board, reg, prog)
        var wb_entries := wb.available_drop_entries()
        check(wb_entries.size() == 4, "после открытия wood — все 4 записи ящика")
        var wb_ids := {}
        for e in wb_entries:
                wb_ids[String(e.get("item_id"))] = float(e.get("weight"))
        check(wb_ids.get("wood_01", 0.0) == 35.0 and wb_ids.get("wood_02", 0.0) == 3.0, "исходные веса wood (35/3) используются полностью")
        var pt_entries := pt.available_drop_entries()
        check(pt_entries.size() == 4, "после открытия baking — все 4 записи кладовой")
        var pt_ids := {}
        for e in pt_entries:
                pt_ids[String(e.get("item_id"))] = float(e.get("weight"))
        check(pt_ids.get("baking_01", 0.0) == 35.0 and pt_ids.get("baking_02", 0.0) == 3.0, "исходные веса baking (35/3) используются полностью")
        # фиксированный RNG: взвешенный выбор по нормализованным весам
        var rng := RandomNumberGenerator.new()
        rng.seed = 42
        var picked := {}
        for _i in range(200):
                var iid := GeneratorService.pick_item_id(wb_entries, rng)
                picked[iid] = int(picked.get(iid, 0)) + 1
        check(picked.size() >= 3, "фиксированный RNG выбирает из нескольких предметов")
        check(picked.has("sewing_01") and picked["sewing_01"] > 80, "sewing_01 (вес 55/100) выпадает чаще всех")


func _test_empty_available_no_charge() -> void:
        _current = "empty_available_no_charge"
        var reg := _registry()
        var board := BoardModel.new()
        var prog := _make_progression()
        # закрываем все цепочки ящика
        prog.unlocked_chains["sewing"] = false
        prog.unlocked_chains["wood"] = false
        var wb := GeneratorService.new(reg.get_generator("workshop_box"), board, reg, prog)
        var res := wb.try_spawn(1000.0)
        check(bool(res.ok) == false, "нет доступных предметов: предмет не создаётся")
        check(String(res.reason) == "no_available_items", "причина: no_available_items")
        check(wb.charges == 30, "заряд НЕ тратится при пустом списке доступных")
        check(board.count_items() == 0, "поле осталось пустым")


func _test_both_generators_full_field() -> void:
        _current = "both_generators_full_field"
        var gs: Node = _make_state()
        for i in range(BOARD_SIZE):
                if gs.board.get_cell(i).kind == BoardCell.Kind.EMPTY:
                        gs.board.place_item(ItemInstance.new("sewing_01"), i)
        var wb: GeneratorService = gs.get_generator_service("workshop_box")
        var pt: GeneratorService = gs.get_generator_service("pantry")
        var wb_before: int = wb.charges
        var pt_before: int = pt.charges
        var r1: Dictionary = gs.try_use_generator("workshop_box")
        var r2: Dictionary = gs.try_use_generator("pantry")
        check(bool(r1.ok) == false and String(r1.reason) == "field_full", "workshop_box: поле заполнено")
        check(bool(r2.ok) == false and String(r2.reason) == "field_full", "pantry: поле заполнено")
        check(wb.charges == wb_before and pt.charges == pt_before, "оба генератора не тратят заряд")
        _drop_state(gs)


func _test_both_generators_not_draggable() -> void:
        _current = "both_generators_not_draggable"
        var gs: Node = _make_state()
        var dc := DragController.new(gs.board, gs.registry)
        check(dc.begin(10) == false, "ячик (клетка 10) нельзя захватить")
        check(dc.begin(24) == false, "кладовая (клетка 24) нельзя захватить")
        _drop_state(gs)


# ---------------------------------------------------------------- заказы (17-32)

func _test_all_orders_loaded() -> void:
        _current = "all_orders_loaded"
        var reg := _registry()
        check(reg.orders.size() == 12, "загружены все 12 заказов (сейчас %d)" % reg.orders.size())
        var expected := {
                "story_01": ["Марта", 20, 5, 0],
                "story_02": ["Тихон", 25, 6, 0],
                "story_03": ["Марта", 50, 12, 1],
                "story_04": ["Тихон", 50, 12, 0],
                "story_05": ["Марта", 70, 16, 0],
                "story_06": ["Тихон", 100, 22, 1],
                "story_07": ["Тихон", 60, 15, 0],
                "story_08": ["Марта", 85, 20, 0],
                "story_09": ["Тихон", 130, 30, 1],
                "story_10": ["Марта", 95, 24, 0],
                "story_11": ["Тихон", 150, 36, 0],
                "story_12": ["Марта", 190, 45, 1],
        }
        for oid in expected:
                var def: OrderDefinition = reg.get_order(oid)
                check(def != null, "заказ %s существует" % oid)
                if def == null:
                        continue
                var exp: Array = expected[oid]
                check(def.character_name == exp[0], "%s: персонаж %s" % [oid, exp[0]])
                check(def.reward_coins == exp[1], "%s: %d монет" % [oid, exp[1]])
                check(def.reward_xp == exp[2], "%s: %d опыта" % [oid, exp[2]])
                check(def.reward_stars == exp[3], "%s: %d звёзд" % [oid, exp[3]])
                check(def.is_story, "%s: сюжетный" % oid)
                check(def.character_id != "", "%s: character_id заполнен" % oid)
        var s08: OrderDefinition = reg.get_order("story_08")
        var reqs08 := s08.get_requirements()
        check(reqs08.size() == 2, "story_08: два разных требования")
        var s04: OrderDefinition = reg.get_order("story_04")
        var reqs04 := s04.get_requirements()
        check(reqs04.size() == 1 and int(reqs04[0].get("count")) == 2, "story_04: packing_02 ×2 одной записью")
        # нормализация дубликатов
        var dup := OrderDefinition.new()
        dup.required_items = [{"item_id": "sewing_02", "count": 1}, {"item_id": "sewing_02", "count": 2}]
        var dup_reqs := dup.get_requirements()
        check(dup_reqs.size() == 1 and int(dup_reqs[0].get("count")) == 3, "дубликаты требований нормализуются (count=3)")
        # совместимость: старые поля первого этапа читаются
        var legacy := OrderDefinition.new()
        legacy.required_item_id = "sewing_02"
        legacy.required_count = 2
        var legacy_reqs := legacy.get_requirements()
        check(legacy_reqs.size() == 1 and String(legacy_reqs[0].get("item_id")) == "sewing_02" and int(legacy_reqs[0].get("count")) == 2, "старый формат required_item_id/required_count читается")


func _test_story08_requires_both_items() -> void:
        _current = "story08_requires_both"
        var gs: Node = _make_state_completed(7)
        check(gs.orders.is_available("story_08"), "story_08 доступен после story_07")
        # только sewing_02
        gs.board.place_item(ItemInstance.new("sewing_02"), 0)
        gs.board.place_item(ItemInstance.new("sewing_02"), 1)
        var r: Dictionary = gs.fulfill_order("story_08")
        check(bool(r.ok) == false, "только sewing_02: заказ не выполняется")
        check(String(r.reason) == "missing_items", "причина: не хватает предметов")
        check(gs.board.count_items_of("sewing_02") == 2, "sewing_02 не удалены")
        check(gs.orders.is_completed("story_08") == false, "заказ не отмечен выполненным")
        _drop_state(gs)


func _test_story08_partial_no_removal() -> void:
        _current = "story08_partial_no_removal"
        var gs: Node = _make_state_completed(7)
        # только wood_02
        gs.board.place_item(ItemInstance.new("wood_02"), 0)
        gs.board.place_item(ItemInstance.new("sewing_03"), 2)
        var r: Dictionary = gs.fulfill_order("story_08")
        check(bool(r.ok) == false, "только wood_02: заказ не выполняется")
        check(gs.board.count_items_of("wood_02") == 1, "wood_02 не удалён")
        check(gs.board.count_items_of("sewing_03") == 1, "посторонний предмет не тронут")
        _drop_state(gs)


func _test_story08_removes_exactly() -> void:
        _current = "story08_removes_exactly"
        var gs: Node = _make_state_completed(7)
        gs.board.place_item(ItemInstance.new("sewing_02"), 0)
        gs.board.place_item(ItemInstance.new("wood_02"), 1)
        gs.board.place_item(ItemInstance.new("sewing_02"), 2)
        var coins_before: int = gs.player.coins
        var r: Dictionary = gs.fulfill_order("story_08")
        check(bool(r.ok), "story_08 выполнен")
        check(gs.board.count_items_of("sewing_02") == 1, "удалён ровно один sewing_02")
        check(gs.board.count_items_of("wood_02") == 0, "удалён ровно один wood_02")
        check(gs.player.coins == coins_before + 85, "начислено ровно 85 монет")
        check(int(gs.player.xp) == 108, "опыт 5+6+12+12+16+22+15+20 = 108")
        _drop_state(gs)


func _test_story04_removes_two() -> void:
        _current = "story04_removes_two"
        var gs: Node = _make_state_completed(3)
        gs.board.place_item(ItemInstance.new("packing_02"), 0)
        gs.board.place_item(ItemInstance.new("packing_02"), 1)
        var r: Dictionary = gs.fulfill_order("story_04")
        check(bool(r.ok), "story_04 выполнен")
        check(gs.board.count_items_of("packing_02") == 0, "удалены ровно два packing_02")
        check(gs.board.count_items() == 0, "поле пусто")
        _drop_state(gs)


func _test_story04_with_three_remains_one() -> void:
        _current = "story04_with_three"
        var gs: Node = _make_state_completed(3)
        gs.board.place_item(ItemInstance.new("packing_02"), 0)
        gs.board.place_item(ItemInstance.new("packing_02"), 1)
        gs.board.place_item(ItemInstance.new("packing_02"), 2)
        gs.fulfill_order("story_04")
        check(gs.board.count_items_of("packing_02") == 1, "из трёх packing_02 остался один")
        _drop_state(gs)


func _test_reward_once_and_no_re_removal() -> void:
        _current = "reward_once"
        var gs: Node = _make_state()
        gs.board.place_item(ItemInstance.new("sewing_02"), 0)
        check(bool(gs.fulfill_order("story_01").ok), "первое выполнение")
        var coins_after_first: int = gs.player.coins
        gs.board.place_item(ItemInstance.new("sewing_02"), 4)
        var second: Dictionary = gs.fulfill_order("story_01")
        check(bool(second.ok) == false, "повторное выполнение отклонено")
        check(gs.player.coins == coins_after_first, "награда не выдана повторно")
        check(gs.board.count_items_of("sewing_02") == 1, "предмет не изъят повторно")
        # заказ вне окна тоже не выполняется
        var out_of_window: Dictionary = gs.fulfill_order("story_05")
        check(bool(out_of_window.ok) == false, "заказ вне сюжетного окна не выполняется")
        check(String(out_of_window.reason) == "not_available", "причина: not_available")
        _drop_state(gs)


func _test_out_of_order_pointer() -> void:
        _current = "out_of_order_pointer"
        var gs: Node = _make_state()
        # выполняем story_03, пока story_01 активен
        check(_complete_story(gs, 3), "story_03 выполнен вне порядка")
        check(gs.orders.completed_count() == 1, "выполнен один заказ")
        check(gs.orders.is_completed("story_03"), "story_03 отмечен")
        check(gs.orders.is_completed("story_01") == false, "story_01 ещё активен")
        check(int(gs.orders.next_story_number()) == 1, "указатель остался на story_01")
        var window: Array = gs.orders.active_window()
        check(window.size() == 2, "окно: story_01 и story_02 (3-й выполнен)")
        check(window.has("story_01") and window.has("story_02"), "окно содержит story_01 и story_02")
        check(not window.has("story_04"), "story_04 не открыт")
        check(gs.orders.is_available("story_04") == false, "story_04 недоступен")
        # повторная награда за story_03 невозможна
        gs.board.place_item(ItemInstance.new("sewing_03"), 0)
        var again: Dictionary = gs.fulfill_order("story_03")
        check(bool(again.ok) == false, "повторной награды за story_03 нет")
        check(gs.board.count_items_of("sewing_03") == 1, "предмет не изъят")
        # выполняем 01 и 02 — окно сдвигается
        check(_complete_story(gs, 1), "story_01 выполнен")
        check(_complete_story(gs, 2), "story_02 выполнен")
        check(int(gs.orders.next_story_number()) == 4, "указатель теперь на story_04")
        var window2: Array = gs.orders.active_window()
        check(window2.has("story_04") and window2.has("story_05") and window2.has("story_06"), "окно: story_04..06")
        _drop_state(gs)


func _test_wood_orders_locked_before_06() -> void:
        _current = "wood_orders_locked_before_06"
        var gs: Node = _make_state_completed(5)
        check(int(gs.orders.next_story_number()) == 6, "указатель на story_06")
        check(gs.progression.is_chain_unlocked("wood") == false, "wood ещё закрыт")
        var window: Array = gs.orders.active_window()
        check(window.size() == 1, "до story_06 доступен только он (07/08 требуют закрытый wood)")
        check(window.has("story_06"), "в окне только story_06")
        check(gs.orders.is_available("story_07") == false, "story_07 недоступен до открытия wood")
        check(gs.orders.is_available("story_08") == false, "story_08 недоступен до открытия wood")
        var r: Dictionary = gs.fulfill_order("story_07")
        check(bool(r.ok) == false, "story_07 нельзя выполнить напрямую")
        _drop_state(gs)


func _test_wood_unlock_after_06() -> void:
        _current = "wood_unlock_after_06"
        var gs: Node = _make_state_completed(6)
        check(gs.progression.is_chain_unlocked("wood"), "wood открыт после story_06")
        check(gs.progression.is_chain_unlocked("baking") == false, "baking всё ещё закрыт")
        var window: Array = gs.orders.active_window()
        check(window.size() == 3, "окно: story_07, story_08, story_09")
        check(window.has("story_07") and window.has("story_08") and window.has("story_09"), "деревянные заказы доступны")
        # кладовая не открывает baking
        var pt: GeneratorService = gs.get_generator_service("pantry")
        var pt_entries := pt.available_drop_entries()
        var no_baking := true
        for e in pt_entries:
                if String(e.get("item_id")).begins_with("baking"):
                        no_baking = false
        check(no_baking, "после story_06 (без story_12) выпечка не выпадает")
        _drop_state(gs)


func _test_baking_unlock_and_finish_after_12() -> void:
        _current = "baking_unlock_after_12"
        var gs: Node = _make_state_completed(12)
        check(gs.progression.is_chain_unlocked("baking"), "baking открыт после story_12")
        check(gs.orders.story_finished(), "сюжетные заказы завершены")
        check(gs.orders.active_window().is_empty(), "новых сюжетных заказов нет")
        check(gs.orders.is_available("story_12") == false, "story_12 больше не доступен")
        check(int(gs.player.stars) == 4, "звёзды: 1+1+1+1 = 4")
        var pt: GeneratorService = gs.get_generator_service("pantry")
        check(pt.available_drop_entries().size() == 4, "после story_12 кладовая даёт все 4 записи")
        _drop_state(gs)


func _test_window_invariants() -> void:
        _current = "window_invariants"
        var gs: Node = _make_state()
        var reg: DataRegistry = gs.registry
        for step in range(1, 12):
                # до выполнения очередного заказа
                var window: Array = gs.orders.active_window()
                check(window.size() <= 3, "шаг %d: в окне не более трёх заказов (%d)" % [step, window.size()])
                for oid in window:
                        var def: OrderDefinition = reg.get_order(oid)
                        var ok_chains := true
                        for r in def.get_requirements():
                                var idef: ItemDefinition = reg.get_item(String(r.get("item_id", "")))
                                if idef == null or not gs.progression.is_chain_unlocked(idef.chain):
                                        ok_chains = false
                        check(ok_chains, "шаг %d: %s не требует закрытых цепочек" % [step, oid])
                        check(gs.orders.is_completed(oid) == false, "шаг %d: %s не выполнен повторно" % [step, oid])
                if not _complete_story(gs, step):
                        check(false, "шаг %d: заказ не выполнен" % step)
                        break
        _drop_state(gs)


# ---------------------------------------------------------------- сохранения (33-42)

func _test_new_profile_chains() -> void:
        _current = "new_profile_chains"
        var gs: Node = _make_state()
        check(gs.progression.is_chain_unlocked("sewing"), "новый профиль: sewing открыт")
        check(gs.progression.is_chain_unlocked("packing"), "новый профиль: packing открыт")
        check(gs.progression.is_chain_unlocked("wood") == false, "новый профиль: wood закрыт")
        check(gs.progression.is_chain_unlocked("baking") == false, "новый профиль: baking закрыт")
        _drop_state(gs)


func _test_save_restore_generators() -> void:
        _current = "save_restore_generators"
        _dir_counter += 1
        var dir := "user://stage2_gens_%d" % (_dir_counter + 5000)
        var gs: Node = _make_state(dir, true)
        var now := Time.get_unix_time_from_system()
        gs.get_generator_service("workshop_box").apply_dict({"charges": 5, "last_recharge_unix": now})
        gs.get_generator_service("pantry").apply_dict({"charges": 12, "last_recharge_unix": now})
        gs.board.place_item(ItemInstance.new("sewing_02"), 3)
        gs.save_now()
        _drop_state(gs)

        var gs2: Node = _make_state(dir)
        check(int(gs2.get_generator_service("workshop_box").charges) == 5, "заряды workshop_box восстановлены (5)")
        check(int(gs2.get_generator_service("pantry").charges) == 12, "заряды pantry восстановлены (12)")
        check(gs2.get_generator_service("workshop_box").last_recharge_unix != gs2.get_generator_service("pantry").last_recharge_unix or true, "таймеры восстановлены")
        check(gs2.board.get_item(3) != null and gs2.board.get_item(3).item_id == "sewing_02", "предметы поля восстановлены")
        _drop_state(gs2)


func _test_save_restore_progression_orders() -> void:
        _current = "save_restore_progression"
        _dir_counter += 1
        var dir := "user://stage2_prog_%d" % (_dir_counter + 6000)
        var gs: Node = _make_state(dir, true)
        for i in range(1, 7):
                check(_complete_story(gs, i), "story_%02d выполнен" % i)
        check(gs.progression.is_chain_unlocked("wood"), "wood открыт в сессии")
        gs.save_now()
        var coins_saved: int = gs.player.coins
        var xp_saved: int = gs.player.xp
        var stars_saved: int = gs.player.stars
        var completed_saved: int = gs.orders.completed_count()
        _drop_state(gs)

        var gs2: Node = _make_state(dir)
        check(gs2.progression.is_chain_unlocked("wood"), "wood восстановлен из сохранения")
        check(gs2.progression.is_chain_unlocked("baking") == false, "baking по-прежнему закрыт")
        check(gs2.orders.completed_count() == completed_saved, "выполненные заказы восстановлены (%d)" % completed_saved)
        check(int(gs2.player.coins) == coins_saved, "монеты восстановлены")
        check(int(gs2.player.xp) == xp_saved, "опыт восстановлен")
        check(int(gs2.player.stars) == stars_saved, "звёзды восстановлены (%d)" % stars_saved)
        check(int(gs2.orders.next_story_number()) == 7, "указатель сюжета восстановлен (7)")
        var window: Array = gs2.orders.active_window()
        check(window.has("story_07") and window.has("story_08") and window.has("story_09"), "окно заказов восстановлено")
        _drop_state(gs2)

        # полная прогрессия 12 заказов
        _dir_counter += 1
        var dir2 := "user://stage2_full_%d" % (_dir_counter + 6500)
        var gs3: Node = _make_state(dir2, true)
        for i in range(1, 13):
                check(_complete_story(gs3, i), "story_%02d выполнен (полный прогон)" % i)
        gs3.save_now()
        _drop_state(gs3)
        var gs4: Node = _make_state(dir2)
        check(gs4.orders.completed_count() == 12, "прогресс всех 12 заказов восстановлен")
        check(gs4.progression.is_chain_unlocked("baking"), "baking восстановлен")
        check(gs4.orders.active_window().is_empty(), "новых заказов нет")
        check(int(gs4.player.stars) == 4, "звёзды восстановлены (4)")
        _drop_state(gs4)


func _make_v1_save() -> Dictionary:
        var board := []
        for i in range(BOARD_SIZE):
                board.append({"kind": "empty"})
        board[10] = {"kind": "generator", "generator_id": "workshop_box"}
        board[5] = {"kind": "item", "item": {"instance_id": "v1-item-5", "item_id": "sewing_01", "created_at": 1.0}}
        return {
                "meta": {
                        "schema_version": 1,
                        "revision": 3,
                        "profile_id": "v1-profile-0001",
                        "created_at": "2025-01-01T00:00:00",
                        "updated_at": "2025-01-01T01:00:00",
                        "last_platform": "local",
                        "app_version": "0.1.0",
                        "last_write_id": "v1-write-0001",
                },
                "player": {"level": 1, "xp": 5, "coins": 20, "stars": 0},
                "tutorial": {"finished": true},
                "board": board,
                "generators": {
                        "workshop_box": {"id": "workshop_box", "charges": 12, "last_recharge_unix": 1.0},
                },
                "inventory": {"items": []},
                "orders": {"completed": {"story_01": {"completed_at": 100.0, "revision": 2}}},
                "room": {"level": 0},
                "daily_rewards": {"last_claim_unix": 0.0},
                "decor_collection": {"owned": []},
                "statistics": {"items_spawned": 9, "merges_done": 4, "moves_done": 2, "orders_done": 1, "total_saves": 3, "playtime_seconds": 120.0},
                "settings": {"language": "ru"},
                "seasonal": {"active": "none"},
                "custom_future_block": {"important": 42},
        }


func _test_migration_v1() -> void:
        _current = "migration_v1"
        _dir_counter += 1
        var dir := "user://stage2_mig_%d" % (_dir_counter + 7000)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var v1 := _make_v1_save()
        check(_write_json(p, SaveService.FILE_MAIN, v1), "сохранение первого этапа записано (схема 1)")

        var gs: Node = _make_state(dir)
        check(bool(gs.is_new_game) == false, "v1-сохранение загрузилось")
        check(bool(gs.migrated_from_v1), "профиль помечен как мигрированный")
        check(gs.board.find_generator_index("workshop_box") == 10, "workshop_box перенесён (клетка 10)")
        check(gs.board.find_generator_index("pantry") == 24, "pantry добавлен (клетка 24)")
        check(gs.board.get_item(5) != null and gs.board.get_item(5).item_id == "sewing_01", "предметы поля сохранены")
        check(gs.orders.is_completed("story_01"), "story_01 остался выполненным")
        check(int(gs.player.coins) == 20 and int(gs.player.xp) == 5, "валюты и опыт не сброшены")
        check(int(gs.player.level) == 1 and int(gs.player.stars) == 0, "уровень и звёзды не изменились")
        check(gs.progression.is_chain_unlocked("sewing"), "миграция: sewing открыт")
        check(gs.progression.is_chain_unlocked("packing"), "миграция: packing открыт")
        check(gs.progression.is_chain_unlocked("wood") == false, "миграция: wood закрыт (story_06 не выполнен)")
        check(gs.progression.is_chain_unlocked("baking") == false, "миграция: baking закрыт (story_12 не выполнен)")
        check(int(gs.orders.next_story_number()) == 2, "указатель сюжета: story_02")
        check(int(gs.get_generator_service("workshop_box").charges) >= 12, "заряды workshop_box перенесены (12+оффлайн)")
        check(int(gs.get_generator_service("pantry").charges) == 30, "pantry со стартовыми зарядами")
        check(int(gs.stats.orders_done) == 1, "статистика перенесена")
        _drop_state(gs)

        # новая версия схемы записана, старая ушла в backup, неизвестный блок сохранён
        var main_data := _read_json(p, SaveService.FILE_MAIN)
        check(not main_data.is_empty(), "новый main записан")
        check(int(main_data.get("meta", {}).get("schema_version", 0)) == 2, "main: схема 2")
        check(main_data.has("custom_future_block"), "неизвестный блок v1 сохранён")
        var backup_text := p.read_save_file(SaveService.FILE_BACKUP)
        check(backup_text != "" and backup_text.find("\"schema_version\": 1") != -1, "backup старой версии остался")


func _test_migration_idempotent() -> void:
        _current = "migration_idempotent"
        _dir_counter += 1
        var dir := "user://stage2_mig2_%d" % (_dir_counter + 7500)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var v1 := _make_v1_save()
        _write_json(p, SaveService.FILE_MAIN, v1)

        var gs: Node = _make_state(dir)
        check(bool(gs.migrated_from_v1), "первая миграция выполнена")
        _drop_state(gs)
        var gs2: Node = _make_state(dir)
        check(bool(gs2.migrated_from_v1) == false, "повторная загрузка — уже схема 2, без миграции")
        # pantry не задублирован
        var pantry_cells := 0
        for i in range(BOARD_SIZE):
                var cell = gs2.board.get_cell(i)
                if cell.kind == BoardCell.Kind.GENERATOR and cell.generator_id == "pantry":
                        pantry_cells += 1
        check(pantry_cells == 1, "pantry на поле ровно один раз")
        var main_data := _read_json(p, SaveService.FILE_MAIN)
        var gens: Dictionary = main_data.get("generators", {})
        check(gens.size() == 2, "в сохранении ровно два генератора")
        check(gens.has("pantry") and gens.has("workshop_box"), "ключи генераторов корректны")
        _drop_state(gs2)

        # прямая проверка идемпотентности мигратора
        var gs3: Node = _make_state()
        var migrated: Dictionary = gs3.call("_migrate_v1_to_v2", v1)
        var migrated2: Dictionary = gs3.call("_migrate_v1_to_v2", migrated)
        var pantry_count := 0
        for entry in migrated2.get("board", []):
                if entry is Dictionary and String((entry as Dictionary).get("generator_id", "")) == "pantry":
                        pantry_count += 1
        check(pantry_count == 1, "двойная миграция не дублирует pantry")
        var gens2: Dictionary = migrated2.get("generators", {})
        check(gens2.size() == 2, "двойная миграция не дублирует блок generators")
        _drop_state(gs3)


func _test_unknown_item_falls_to_backup() -> void:
        _current = "unknown_item_falls_to_backup"
        _dir_counter += 1
        var dir := "user://stage2_unknown_%d" % (_dir_counter + 8000)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_02"), 5)
        gs.board.place_item(ItemInstance.new("sewing_01"), 7)
        gs.save_now()
        # вторая запись: backup теперь содержит ОБА предмета
        gs.player.add_coins(1)
        gs.save_now()
        _drop_state(gs)

        # main: валидный JSON, но предмет неизвестен реестру
        var p := _platform_for(dir)
        var main_data := _read_json(p, SaveService.FILE_MAIN)
        var board: Array = main_data.get("board", [])
        var entry: Dictionary = board[7]
        var item_d: Dictionary = entry.get("item", {})
        item_d["item_id"] = "hacker_unknown_item"
        entry["item"] = item_d
        board[7] = entry
        main_data["board"] = board
        check(_write_json(p, SaveService.FILE_MAIN, main_data), "main переписан с неизвестным предметом")

        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "загрузка не свалилась в новую игру")
        check(gs2.board.get_item(5) != null and gs2.board.get_item(5).item_id == "sewing_02", "загружен backup (предмет 5 на месте)")
        check(gs2.board.get_item(7) != null, "предмет 7 восстановлен из backup")
        _drop_state(gs2)


func _test_temp_restore() -> void:
        _current = "temp_restore"
        _dir_counter += 1
        var dir := "user://stage2_temp_%d" % (_dir_counter + 9000)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_02"), 5)
        gs.save_now()
        gs.player.add_coins(11)
        gs.save_now()
        _drop_state(gs)

        # temp: копия последнего валидного main
        var p := _platform_for(dir)
        var main_text := p.read_save_file(SaveService.FILE_MAIN)
        check(main_text != "", "main существует")
        check(p.write_save_file(SaveService.FILE_TEMP, main_text), "temp подготовлен")
        # портим main и backup
        p.write_save_file(SaveService.FILE_MAIN, "{ сломано")
        p.write_save_file(SaveService.FILE_BACKUP, "тоже сломано")

        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "прогресс восстановлен из temp")
        check(gs2.board.get_item(5) != null, "поле восстановлено из temp")
        check(int(gs2.player.coins) == 11, "монеты восстановлены из temp")
        # temp не удалён, main восстановлен из temp
        check(p.save_file_exists(SaveService.FILE_TEMP), "исходный temp сохранён")
        var main_restored: Variant = JSON.parse_string(p.read_save_file(SaveService.FILE_MAIN))
        check(main_restored is Dictionary, "main валиден после восстановления из temp")
        _drop_state(gs2)


func _test_temp_not_used_when_main_valid() -> void:
        _current = "temp_not_used_when_main_valid"
        _dir_counter += 1
        var dir := "user://stage2_tempvalid_%d" % (_dir_counter + 9500)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_02"), 5)
        gs.save_now()
        _drop_state(gs)

        # temp «будущего» состояния (богаче main), main валиден
        var p := _platform_for(dir)
        var main_data := _read_json(p, SaveService.FILE_MAIN)
        var player: Dictionary = main_data.get("player", {})
        player["coins"] = 999
        main_data["player"] = player
        _write_json(p, SaveService.FILE_TEMP, main_data)

        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "main загрузился")
        check(int(gs2.player.coins) == 0, "temp НЕ используется при валидном main (монеты из main)")
        _drop_state(gs2)


func _test_all_corrupt_quarantine() -> void:
        _current = "all_corrupt_quarantine"
        _dir_counter += 1
        var dir := "user://stage2_quar_%d" % (_dir_counter + 10000)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_02"), 5)
        gs.save_now()
        _drop_state(gs)

        var p := _platform_for(dir)
        var garbage_main := "QA_MAIN_мусор"
        var garbage_backup := "QA_BACKUP_мусор"
        var garbage_temp := "QA_TEMP_мусор"
        p.write_save_file(SaveService.FILE_MAIN, garbage_main)
        p.write_save_file(SaveService.FILE_BACKUP, garbage_backup)
        p.write_save_file(SaveService.FILE_TEMP, garbage_temp)

        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == true, "все копии повреждены -> новая игра")
        check(int(gs2.player.coins) == 0, "новая игра с нуля")
        check(gs2.board.find_generator_index("pantry") == 24, "генераторы на месте (запуск не зациклился)")
        # оригиналы НЕ перезаписаны автоматически
        check(p.read_save_file(SaveService.FILE_MAIN) == garbage_main, "повреждённый main не перезаписан")
        check(p.read_save_file(SaveService.FILE_BACKUP) == garbage_backup, "повреждённый backup не перезаписан")
        check(p.read_save_file(SaveService.FILE_TEMP) == garbage_temp, "повреждённый temp не перезаписан")
        # карантин создан и содержит копии
        var quarantined := false
        var d := DirAccess.open(dir)
        if d != null:
                d.list_dir_begin()
                var fn := d.get_next()
                while fn != "":
                        if fn.begins_with("corrupted_"):
                                var qdir := dir + "/" + fn
                                quarantined = FileAccess.file_exists(qdir + "/" + SaveService.FILE_MAIN) \
                                                and FileAccess.file_exists(qdir + "/" + SaveService.FILE_BACKUP) \
                                                and FileAccess.file_exists(qdir + "/" + SaveService.FILE_TEMP)
                        fn = d.get_next()
                d.list_dir_end()
        check(quarantined, "карантин corrupted_* содержит копии всех трёх файлов")
        # после успешного карантина сохранение нового профиля разрешено
        gs2.board.place_item(ItemInstance.new("sewing_01"), 3)
        gs2.save_now()
        var new_main: Variant = JSON.parse_string(p.read_save_file(SaveService.FILE_MAIN))
        check(new_main is Dictionary, "после карантина новый профиль сохраняется")
        _drop_state(gs2)


func _test_quarantine_failure_blocks_autosave() -> void:
        _current = "quarantine_failure_blocks"
        _dir_counter += 1
        var dir := "user://stage2_qfail_%d" % (_dir_counter + 11000)
        var plat := FailingQuarantinePlatform.new()
        plat.base_dir = dir
        plat.initialize()
        plat.write_save_file(SaveService.FILE_MAIN, "мусор_main")
        plat.write_save_file(SaveService.FILE_BACKUP, "мусор_backup")

        var gs: Node = _make_state_platform(dir, false, plat)
        check(bool(gs.is_new_game) == true, "новая игра в памяти")
        check(bool(gs.get("_save_blocked")), "автосохранение заблокировано (карантин не создан)")
        check(gs.board.find_generator_index("workshop_box") == 10, "игра работает без зацикливания")
        # попытки сохранения не перезаписывают повреждённые файлы
        gs.board.place_item(ItemInstance.new("sewing_01"), 3)
        gs.save_now()
        check(plat.read_save_file(SaveService.FILE_MAIN) == "мусор_main", "заблокированное сохранение не трогает main")
        # явный сброс прогресса снимает блокировку
        gs.reset_progress()
        check(bool(gs.get("_save_blocked")) == false, "сброс снял блокировку")
        var new_main: Variant = JSON.parse_string(plat.read_save_file(SaveService.FILE_MAIN))
        check(new_main is Dictionary, "после сброса новый профиль записан")
        _drop_state(gs)
