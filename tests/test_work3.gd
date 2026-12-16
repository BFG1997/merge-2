extends "res://tests/test_stage12.gd"


func _run_stage12() -> void:
        await super()
        await _run_work3()


func _run_work3() -> void:
        _header("work3: цепочка шитья и подсказки")
        _test_work3_chain_data()
        await _test_work3_item_info_ui()
        _test_work3_rabbit_full_path()
        _header("work3: восстановление генераторов")
        _test_work3_recharge()
        _test_work3_save_load_offline()


func _test_work3_chain_data() -> void:
        _current = "work3_chain_data"
        var reg := _registry()
        var chain := reg.chain_items("sewing")
        check(chain.size() == 6, "шитьё: ровно шесть предметов")
        for i in range(chain.size()):
                check(chain[i].id == "sewing_%02d" % (i + 1), "шитьё: порядок уровня %d" % (i + 1))
                check(chain[i].level == i + 1, "шитьё: фактический уровень %d" % (i + 1))
                if i < chain.size() - 1:
                        check(chain[i].next_item_id == chain[i + 1].id, "шитьё: связь %d -> %d" % [i + 1, i + 2])
        check(chain[-1].display_name == "Дизайнерский зайчик" and not chain[-1].has_next(),
                "финал цепочки — Дизайнерский зайчик")
        check(reg.source_generator_for_item("sewing_01") == reg.get_generator("workshop_box"),
                "источник Лоскута — Ящик мастерской")
        check(reg.source_generator_for_item("sewing_06") == reg.get_generator("workshop_box"),
                "источник материалов зайца — Ящик мастерской")
        var workshop: GeneratorDefinition = reg.get_generator("workshop_box")
        var has_base := false
        for entry in workshop.drop_table:
                has_base = has_base or String(entry.get("item_id", "")) == "sewing_01"
        check(has_base, "sewing_01 присутствует в реальной таблице выпадения")
        var order := reg.get_order("story_27")
        check(order != null and order.get_requirements() == [{"item_id": "sewing_06", "count": 1}],
                "story_27 требует ровно одного готового зайца")


func _test_work3_item_info_ui() -> void:
        _current = "work3_item_info_ui"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        ui.call("show_item_info", "sewing_01")
        await _frames(3)
        var panel: Control = ui.get("item_info_panel")
        var title: Label = ui.get("item_info_title")
        var description: Label = ui.get("item_info_description")
        var source: Label = ui.get("item_info_source")
        var chain: Control = ui.get("item_info_chain")
        check(panel.is_visible_in_tree(), "панель предмета открывается")
        check(title.text == "Лоскут · ур. 1", "название и уровень исходного предмета")
        check(description.text.find("Набор лоскутов") != -1 and description.text.find("2") != -1,
                "показан следующий результат объединения")
        check(source.text == "Источник: Ящик мастерской.", "отображается правильный источник материалов")
        check(chain.is_visible_in_tree() and chain.get_child_count() == 11,
                "показаны шесть иконок и пять переходов цепочки")
        check(title.get_theme_font_size("font_size") >= 22 \
                        and description.get_theme_font_size("font_size") >= 20 \
                        and source.get_theme_font_size("font_size") >= 20,
                "текст подсказки имеет читаемый размер")
        var all_text := title.text + description.text + source.text
        check(all_text.find("sewing_") == -1, "в пользовательской подсказке нет технических id")
        var board: Control = ui.get("board_view")
        var board_rect := Rect2(board.get_global_rect().position,
                        board.get_global_rect().size * board.get_global_transform().get_scale())
        check(_rect_inside(board_rect, _visible_rect(ui)), "поле полностью видимо при открытой подсказке")
        check(panel.get_global_rect().end.y <= (ui.get("bottom_nav") as Control).get_global_rect().position.y + 0.5,
                "подсказка не перекрывает нижнюю навигацию")

        _gs_complete_orders(gs, 26)
        await _frames(3)
        var card: Control = (ui.get("order_cards") as Array)[0]
        check(String(card.get("order_id")) == "story_27", "карточка story_27 доступна после предыдущих заказов")
        var click := InputEventMouseButton.new()
        click.button_index = MOUSE_BUTTON_LEFT
        click.pressed = true
        card.call("_gui_input", click)
        await _frames(3)
        check(title.text == "Дизайнерский зайчик · ур. 6", "нажатие на заказ показывает название и уровень зайца")
        var level_hint: Label = ui.get("item_info_level_hint")
        check(level_hint.is_visible_in_tree() and level_hint.text == "Максимальный уровень. Подходит для заказа.",
                "финальный предмет отмечен отдельной законченной строкой")
        check(source.text == "Источник: Ящик мастерской.", "заказ показывает источник исходных материалов")
        ui.call("close_item_info")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work3_rabbit_full_path() -> void:
        _current = "work3_rabbit_full_path"
        var gs: Node = _make_state()
        _gs_complete_orders(gs, 26)
        check(gs.orders.is_available("story_27"), "заказ на зайца доступен в сюжетном окне")
        var generator: GeneratorService = gs.get_generator_service("workshop_box")
        generator._rng.seed = 20261216
        var spawned := 0
        var merges := 0
        var merged_levels := {}
        var rabbit_from_merge := false
        var guard := 0
        while gs.board.count_items_of("sewing_06") == 0 and guard < 300:
                guard += 1
                if generator.get_display_charges(Time.get_unix_time_from_system()) <= 0:
                        generator.last_recharge_unix = Time.get_unix_time_from_system() - 10.0
                var spawn: Dictionary = gs.try_use_generator("workshop_box")
                if not bool(spawn.get("ok", false)):
                        check(false, "генератор продолжает выдавать материалы: %s" % String(spawn.get("reason", "")))
                        break
                spawned += 1
                var merged_any := true
                while merged_any:
                        merged_any = false
                        for chain_id in ["sewing", "wood"]:
                                for level in range(1, 6):
                                        var item_id := "%s_%02d" % [chain_id, level]
                                        var a: int = gs.board.find_first_item_index(item_id)
                                        var b: int = gs.board.find_first_item_index_after(item_id, a + 1) if a != -1 else -1
                                        if a == -1 or b == -1:
                                                continue
                                        var merged: Dictionary = MergeService.merge(gs.board, gs.registry, a, b)
                                        check(bool(merged.get("ok", false)), "штатное слияние %s" % item_id)
                                        if bool(merged.get("ok", false)):
                                                merges += 1
                                                if chain_id == "sewing":
                                                        merged_levels[level] = true
                                                rabbit_from_merge = rabbit_from_merge \
                                                                or (merged.get("new_item") as ItemInstance).item_id == "sewing_06"
                                                merged_any = true
        check(gs.board.count_items_of("sewing_06") == 1, "заяц создан через генератор и последовательные merge")
        check(rabbit_from_merge, "заяц получен именно результатом слияния, без прямого добавления")
        check(spawned > 0 and merges > 0, "полный путь использовал генератор и merge-действия (%d/%d)" % [spawned, merges])
        for level in range(1, 6):
                check(merged_levels.has(level), "в полном пути выполнено слияние уровня %d" % level)
        check(gs.orders.can_fulfill("story_27", gs.board), "заказ распознаёт созданного зайца")
        var coins_before: int = gs.player.coins
        var xp_before: int = gs.player.xp
        var stars_before: int = gs.player.stars
        var result: Dictionary = gs.fulfill_order("story_27")
        check(bool(result.get("ok", false)), "заказ на зайца выполнен")
        check((result.get("removed", []) as Array).size() == 1 \
                        and gs.board.count_items_of("sewing_06") == 0,
                "заяц списан ровно один раз")
        check(result.get("reward", {}) == {"coins": 540, "xp": 125, "stars": 1},
                "выдана точная награда story_27")
        check(gs.player.coins == coins_before + 540 and gs.player.xp == xp_before + 125 \
                        and gs.player.stars == stars_before + 1,
                "монеты, опыт и звезда начислены один раз")
        var second: Dictionary = gs.fulfill_order("story_27")
        check(not bool(second.get("ok", false)) and String(second.get("reason", "")) == "already_completed",
                "повторная выдача отклонена")
        check(gs.player.coins == coins_before + 540 and gs.board.count_items_of("sewing_06") == 0,
                "повторная выдача не меняет предметы и валюту")
        print("WORK3_RABBIT_PATH: spawns=%d merges=%d levels=%s" % [spawned, merges, str(merged_levels.keys())])
        _drop_state(gs)


func _test_work3_recharge() -> void:
        _current = "work3_recharge"
        var reg := _registry()
        var board := BoardModel.new()
        for generator_id in ["workshop_box", "pantry"]:
                var definition := reg.get_generator(generator_id)
                check(definition.recharge_seconds == 10.0 and definition.max_charges == 30,
                        "%s: +1 за 10 секунд, максимум 30" % generator_id)
                var gen := GeneratorService.new(definition, board, reg)
                gen.charges = 0
                gen.last_recharge_unix = 1000.0
                gen.recompute(1009.999)
                check(gen.charges == 0, "%s: до 10 секунд заряд не появляется" % generator_id)
                check(int(ceil(gen.seconds_to_next_charge(1003.0))) == 7,
                        "%s: остаток показывает 7 секунд" % generator_id)
                gen.recompute(1010.0)
                check(gen.charges == 1, "%s: один заряд через 10 секунд" % generator_id)
                gen.recompute(1020.0)
                check(gen.charges == 2, "%s: заряды восстанавливаются последовательно" % generator_id)
                for _i in range(20):
                        gen.recompute(1025.0)
                check(gen.charges == 2, "%s: повторные пересчёты не ускоряют восстановление" % generator_id)
                gen.recompute(2000.0)
                check(gen.charges == 30 and gen.get_display_charges(5000.0) == 30,
                        "%s: восстановление ограничено 30/30" % generator_id)
                gen.apply_dict({"charges": 99, "last_recharge_unix": 1000.0})
                check(gen.charges == 30, "%s: загрузка ограничивает максимум" % generator_id)
                gen.apply_dict({"charges": -5, "last_recharge_unix": 2000.0})
                gen.recompute(1000.0)
                check(gen.charges == 0, "%s: отрицательные заряды и откат часов безопасны" % generator_id)


func _test_work3_save_load_offline() -> void:
        _current = "work3_save_load_offline"
        var gs: Node = _make_state()
        var now := Time.get_unix_time_from_system()
        var workshop: GeneratorService = gs.get_generator_service("workshop_box")
        var pantry: GeneratorService = gs.get_generator_service("pantry")
        workshop.apply_dict({"charges": 24, "last_recharge_unix": now - 3.0})
        pantry.apply_dict({"charges": 0, "last_recharge_unix": now - 25.0})
        gs.save_now()
        var gs2: Node = _make_state(String(gs.test_save_dir))
        check(gs2.get_generator_service("workshop_box").charges == 24,
                "частичный заряд и незавершённые 7 секунд сохранены")
        check(gs2.get_generator_service("pantry").charges == 2,
                "offline: 25 секунд дают ровно два заряда")
        check(gs2.get_generator_service("workshop_box").last_recharge_unix == now - 3.0,
                "timestamp ящика сохраняется без сдвига")
        check(absf(gs2.get_generator_service("pantry").last_recharge_unix - (now - 5.0)) < 0.01,
                "offline: остаток пяти секунд сохраняется в timestamp")
        gs2.get_generator_service("workshop_box").apply_dict({"charges": 29, "last_recharge_unix": now - 10000.0})
        gs2.save_now()
        var gs3: Node = _make_state(String(gs.test_save_dir))
        check(gs3.get_generator_service("workshop_box").charges == 30,
                "долгое offline-восстановление ограничено максимумом")
        check(gs3.generator_status_text("workshop_box").find("30/30 · готов") != -1,
                "при полном заряде отображается «готов»")
        gs3.get_generator_service("workshop_box").apply_dict({"charges": 24, "last_recharge_unix": now - 3.0})
        var status: String = gs3.generator_status_text("workshop_box")
        check(status.find("24/30 · +1 через") != -1 and status.find(" с") != -1,
                "неполный генератор показывает заряды и секунды: " + status)
        check(gs3.SCHEMA_VERSION == 8, "схема сохранения остаётся 8")
        _drop_state(gs3)
        _drop_state(gs2)
        _drop_state(gs)
