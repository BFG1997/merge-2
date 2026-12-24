extends "res://tests/test_work11.gd"


func _run_work11() -> void:
        await super()
        await _run_work12()


func _run_work12() -> void:
        _header("Work 12: цвет, глубина и игровая выразительность")
        _test_work12_theme()
        await _test_work12_main_screen()
        await _test_work12_common_screens()


func _work12_luminance(color: Color) -> float:
        var channels := [color.r, color.g, color.b]
        for i in range(channels.size()):
                channels[i] = channels[i] / 12.92 if channels[i] <= 0.04045 \
                        else pow((channels[i] + 0.055) / 1.055, 2.4)
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]


func _work12_contrast(a: Color, b: Color) -> float:
        var la := _work12_luminance(a)
        var lb := _work12_luminance(b)
        return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _test_work12_theme() -> void:
        _current = "work12_theme"
        check(AppTheme.COLOR_BG.to_html(false) == "f4ebdd" \
                        and AppTheme.COLOR_PANEL.to_html(false) == "fff8eb" \
                        and AppTheme.COLOR_ACCENT.to_html(false) == "c87555" \
                        and AppTheme.COLOR_SAGE.to_html(false) == "829873",
                "исходные цветовые константы и прежние контракты сохранены")
        for variant in ["primary", "secondary", "success", "peach", "sky", "gold", "destructive"]:
                var button := Button.new()
                AppTheme.apply_button(button, variant)
                var normal := button.get_theme_stylebox("normal") as StyleBoxFlat
                var pressed := button.get_theme_stylebox("pressed") as StyleBoxFlat
                var disabled := button.get_theme_stylebox("disabled") as StyleBoxFlat
                check(normal.bg_color != pressed.bg_color, variant + ": normal и pressed различимы")
                check(normal.shadow_size == 2 and pressed.shadow_size == 0,
                        variant + ": pressed убирает тень без изменения внешнего прямоугольника")
                check(_work12_contrast(button.get_theme_color("font_color"), normal.bg_color) >= 4.5,
                        variant + ": основной текст имеет контраст не ниже 4.5:1")
                check(_work12_contrast(button.get_theme_color("font_disabled_color"), disabled.bg_color) >= 4.5,
                        variant + ": disabled-текст читаем")
                check(button.has_meta("theme_press_connected"), variant + ": подключён короткий pressed-отклик")
                AppTheme.set_button_selected(button, true)
                var selected := button.get_theme_stylebox("normal") as StyleBoxFlat
                check(selected.bg_color == AppTheme.COLOR_SAGE_LIGHT \
                                and selected.border_color == AppTheme.COLOR_SAGE,
                        variant + ": selected единый шалфейный")
                button.free()
        var order := AppTheme.panel_style("order")
        var info := AppTheme.panel_style("info")
        check(order.bg_color == AppTheme.COLOR_CARD and order.shadow_size == 5 \
                        and order.shadow_offset.y == 3.0, "карточка имеет светлую поверхность и мягкую глубину")
        check(info.bg_color == AppTheme.COLOR_CARD and info.border_color == AppTheme.COLOR_INFO_BORDER,
                "InfoArea использует централизованный info-стиль")
        check(AppTheme.panel_style("requirements").bg_color == AppTheme.COLOR_REQUIREMENT \
                        and AppTheme.panel_style("rewards").bg_color == AppTheme.COLOR_REWARD,
                "требования и награды визуально разделены")
        check(_work12_contrast(AppTheme.COLOR_SUCCESS_DARK, AppTheme.COLOR_REQUIREMENT) >= 4.5,
                "готовое количество требования контрастно")
        check(AppTheme.COLOR_CELL_A != AppTheme.COLOR_CELL_B \
                        and AppTheme.COLOR_BOARD != AppTheme.COLOR_CELL_A,
                "поле имеет подложку и лёгкое чередование клеток")


func _work12_check_selection(board, index: int) -> void:
        var cell = board.cell_views[index]
        var overlay: Panel = board.selection_overlay
        board.set_selected_cell(index)
        var start := Time.get_ticks_msec()
        var frames := 0
        # Таймаут страхует зависание. Длительность проверяется отдельно по времени Tween.
        while (cell._selection_tween.is_running() or board._selection_tween.is_running()) \
                        and Time.get_ticks_msec() - start < 2000:
                await _tree.process_frame
                frames += 1
        print("work12 selection frames=", frames, " elapsed=", cell._selection_tween.get_total_elapsed_time(),
                " strength=", cell._selection_strength, " alpha=", overlay.modulate.a)
        check(not cell._selection_tween.is_running() and not board._selection_tween.is_running(),
                "work12: оба Tween завершились до таймаута")
        check(cell.selected, "work12: клетка выбрана")
        check(cell._selection_strength >= 0.99, "work12: сила выделения достигла 0.99")
        check(overlay.is_visible_in_tree(), "work12: рамка поверх предмета видна")
        check(overlay.modulate.a >= 0.99, "work12: непрозрачность рамки достигла 0.99")
        check(overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "work12: рамка не перехватывает ввод")

        # Повторный выбор без пропуска промежуточных значений даже при длинном кадре.
        board.set_selected_cell(-1)
        board.set_selected_cell(index)
        var fill: Tween = cell._selection_tween
        var border: Tween = board._selection_tween
        check(is_zero_approx(cell._selection_strength) and is_zero_approx(overlay.modulate.a),
                "work12: плавное выделение начинается с нуля")
        var previous_ms := 0
        for ms in [45, 90, 135, 179, 181]:
                var step := float(ms - previous_ms) / 1000.0
                fill.custom_step(step)
                border.custom_step(step)
                var expected := minf(ms / 180.0, 1.0)
                check(fill.is_running() == (ms < 180) and absf(cell._selection_strength - expected) < 0.001,
                        "work12: плавное выделение клетки за 180 мс, точка %d мс" % ms)
                check(border.is_running() == (ms < 180) and absf(overlay.modulate.a - expected) < 0.001,
                        "work12: плавное появление рамки за 180 мс, точка %d мс" % ms)
                check(overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
                        "work12: ввод свободен на %d мс" % ms)
                previous_ms = ms


func _test_work12_main_screen() -> void:
        _current = "work12_main"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        _tree.root.content_scale_size = Vector2i(720, 1280)
        _tree.root.size = Vector2i(720, 1280)
        await _frames(8)
        var initial := _snapshot(ui)
        var background := ui.find_child("WarmBackground", true, false) as TextureRect
        check(background != null and background.texture is GradientTexture2D,
                "фон построен средствами Godot как мягкий вертикальный градиент")
        var hud = ui.get("hud")
        check(hud.workshop_button.get_meta("theme_variant") == "secondary" \
                        and hud.inventory_button.get_meta("theme_variant") == "peach" \
                        and hud.settings_button.get_meta("theme_variant") == "sky",
                "три верхних действия имеют связанные, но разные цветовые роли")
        var card = ui.get("order_cards")[0]
        check((card.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == AppTheme.COLOR_CARD,
                "карточка заказа использует почти белую поверхность")
        check(card.find_child("RequirementsPanel", true, false) != null \
                        and card.find_child("RewardsPanel", true, false) != null,
                "требования и награды имеют отдельные подложки")
        check(card.give_button.get_meta("theme_variant") == "success" \
                        and (card.give_button.get_theme_stylebox("disabled") as StyleBoxFlat).bg_color == AppTheme.COLOR_DISABLED_SAGE,
                "неготовый заказ читаем и визуально неактивен")
        check(card.avatar_image.texture != null and card.avatar_image.visible \
                        and not card.avatar_text.visible,
                "заказчик показан зарегистрированным художественным портретом, а не инициалом")
        _work9_check_orders_geometry(ui, "work12 cards", gs)
        _work9_check_board(ui, "work12 board")
        _work9_check_navigation(ui, "work12 navigation")
        var board = ui.get("board_view")
        check((board.cell_views[0]._cell_style() as StyleBoxFlat).bg_color \
                        != (board.cell_views[1]._cell_style() as StyleBoxFlat).bg_color,
                "соседние клетки имеют лёгкое чередование оттенков")
        var generator_index: int = gs.board.find_generator_index(gs.GENERATOR_ID)
        check((board.cell_views[generator_index]._generator_style() as StyleBoxFlat).border_color == AppTheme.COLOR_GOLD,
                "готовый генератор имеет спокойный золотой акцент")
        var item_index: int = gs.board.first_empty_index()
        gs.board.place_item(ItemInstance.new("sewing_02"), item_index)
        await _work12_check_selection(board, item_index)
        _check_snapshot(initial, _snapshot(ui), "work12 selected cell")
        board.set_selected_cell(-1)
        _work9_place(gs, "sewing_02")
        await _frames(4)
        check(not card.give_button.disabled \
                        and (card.give_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == AppTheme.COLOR_SUCCESS,
                "готовый заказ явно выделен тёмным шалфейным")
        _work9_check_orders_geometry(ui, "work12 ready", gs)

        for cycle in range(5):
                ui.show_item_info("sewing_06")
                await _frames(4)
                await _work10_check_hint(ui, "sewing_06", "", "work12 cycle %d" % (cycle + 1))
                _check_snapshot(initial, _snapshot(ui), "work12 hint cycle %d" % (cycle + 1))
                ui.close_item_info()
                await _frames(4)
                _check_snapshot(initial, _snapshot(ui), "work12 close cycle %d" % (cycle + 1))
        _tree.root.size = Vector2i(540, 960)
        await _frames(8)
        _work9_check_board(ui, "work12 compact")
        _work9_check_orders_geometry(ui, "work12 compact", gs)
        _work9_check_navigation(ui, "work12 compact")
        await _work10_check_hint(ui, "sewing_06", "", "work12 compact six items")
        ui.close_item_info()
        await _frames(4)

        gs.player.coins = 999999999
        gs.player.xp = 987654321
        gs.player.stars = 999999
        gs.player.changed.emit()
        await _frames(6)
        for window_size in [Vector2i(540, 960), Vector2i(720, 1280)]:
                _tree.root.size = window_size
                await _frames(8)
                var tag := "work12 large HUD %dx%d" % [window_size.x, window_size.y]
                check(_rect_inside(hud.stats_row.get_global_rect(), (ui.get("safe_area") as Control).get_global_rect()),
                        tag + ": строка счётчиков внутри safe area")
                for label in [hud.level_label, hud.xp_label, hud.stars_label, hud.coins_label]:
                        check(_rect_inside((label as Label).get_global_rect(), hud.stats_row.get_global_rect()),
                                tag + ": значение полностью видно")
                        check((label as Label).get_theme_font_size("font_size") >= 16,
                                tag + ": соблюдена существующая минимальная читаемая граница")
                _check_buttons_inside(ui, tag)
        _check_snapshot(initial, _snapshot(ui), "work12 large values")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work12_common_screens() -> void:
        _current = "work12_common_screens"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        ui.toggle_inventory(true)
        await _frames(4)
        var inventory = ui.get("inventory_panel")
        check((inventory.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == AppTheme.COLOR_CARD,
                "инвентарь использует общую светлую панель")
        check(inventory.slot_buttons.size() == 3 and inventory.to_field_button.disabled,
                "инвентарь 0/3 имеет три слота и понятную disabled-кнопку")
        ui.toggle_inventory(false)
        for item_id in ["sewing_01", "sewing_02", "packing_01"]:
                _work9_place(gs, item_id)
        for i in range(BoardModel.CELL_COUNT):
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        gs.move_board_item_to_inventory(i)
        ui.toggle_inventory(true)
        await _frames(5)
        check(gs.get_inventory_used_count() == 3 \
                        and ui.get("hud").inventory_button.text.find("3/3") != -1,
                "заполненный инвентарь и счётчик 3/3 обновлены")
        for slot in inventory.slot_buttons:
                check((slot as Button).get_theme_color("font_color") == AppTheme.COLOR_TEXT,
                        "занятый слот использует тёмный текст на светлой поверхности")
        ui.toggle_inventory(false)
        ui.call("_open_settings")
        await _frames(8)
        var dialog := _find_settings(ui)
        check(dialog != null, "меню настроек открывается")
        if dialog != null:
                check(dialog.find_child("DailyMenuItem", true, false).get_meta("theme_variant") == "gold" \
                                and dialog.find_child("CloudMenuItem", true, false).get_meta("theme_variant") == "sky",
                        "пункты меню используют золотую и голубую роли")
                dialog.close_requested.emit()
                await _frames(3)
        ui.show_daily(true)
        await _frames(5)
        var daily = ui.get("daily_screen")
        check(daily.claim_button.get_meta("theme_variant") == "success",
                "получение ежедневной награды использует успешное состояние")
        check(daily.day_cards.size() == 7, "все семь карточек награды сохранены")
        ui.show_daily(false)
        ui.show_room(true)
        await _frames(5)
        var room = ui.get("room_screen")
        check((room.card.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == AppTheme.COLOR_CARD \
                        and room.repair_button.get_meta("theme_variant") == "gold",
                "карточка ремонта и звёздное действие используют общую систему")
        check(room.room_view.layers == gs.room.visible_layers(),
                "художественные слои комнаты не изменены")
        ui.show_room(false)
        await _frames(3)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
