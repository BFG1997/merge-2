extends "res://tests/test_work14.gd"


func _run_work14() -> void:
        await super()
        await _run_work15()


func _run_work15() -> void:
        _header("Work 15: крупное поле, портреты и всплывающая цепочка")
        await _test_work15_board_and_items()
        await _test_work15_orders_and_portraits()
        await _test_work15_overlay_and_chains()


func _work15_item_rect(view: ItemView) -> Rect2:
        if view.texture == null:
                return Rect2()
        var texture := AppTheme.trimmed_texture(view.texture) if view.trim_transparent else view.texture
        var available := view.size - Vector2(4.0, 4.0)
        var content := available * view.fill_ratio
        var box := Rect2((view.size - content) * 0.5, content)
        var factor := minf(box.size.x / texture.get_size().x, box.size.y / texture.get_size().y)
        var drawn := Rect2(box.get_center() - texture.get_size() * factor * 0.5, texture.get_size() * factor)
        var used := Rect2(texture.get_image().get_used_rect())
        return Rect2(view.global_position + drawn.position + used.position * factor, used.size * factor)


func _test_work15_board_and_items() -> void:
        _current = "work15_board_items"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        for def in gs.registry.items.values():
                var index: int = gs.board.first_empty_index()
                if index >= 0:
                        gs.board.place_item(ItemInstance.new(def.id), index)
        for window_size in [Vector2i(720, 1280), Vector2i(540, 960)]:
                _tree.root.content_scale_size = Vector2i(720, 1280)
                _tree.root.size = window_size
                await _frames(8)
                var tag := "work15 board %dx%d" % [window_size.x, window_size.y]
                var board = ui.board_view
                var board_rect := Rect2(board.global_position, board.size * board.scale)
                check(gs.registry.items.size() == 24 and board.item_views.size() == 24,
                        tag + ": показаны все 24 существующих предмета")
                check(board.cell_views.size() == 48 and BoardModel.COLS == 6 and BoardModel.ROWS == 8,
                        tag + ": 6×8 и 48 клеток сохранены")
                check(board_rect.size.x >= 590.0 and board_rect.size.x <= 620.0,
                        tag + ": ширина поля %.1f px в целевом диапазоне" % board_rect.size.x)
                check(absf(board_rect.size.x / 720.0 - 596.0 / 720.0) <= 0.02,
                        tag + ": поле занимает около 83% базовой ширины")
                for i in range(48):
                        var cell = board.cell_views[i]
                        var center: Vector2 = board.cell_position(i) + Vector2.ONE * BoardModel.CELL_SIZE * 0.5
                        check(board.cell_index_at(center) == i, tag + ": hit area клетки %d совпадает с центром" % i)
                        check(absf(cell.size.x - cell.size.y) <= 0.01, tag + ": клетка %d квадратная" % i)
                for view in board.item_views.values():
                        var visible := _work15_item_rect(view)
                        var ratio: float = maxf(visible.size.x, visible.size.y) / (BoardModel.CELL_SIZE * board.scale.x)
                        check(ratio >= 0.72 and ratio <= 0.84,
                                "%s: %s занимает %.1f%% клетки" % [tag, view.def.id, ratio * 100.0])
                        check(_rect_inside(visible, Rect2(view.global_position, view.size * board.scale)),
                                tag + ": видимое содержимое " + view.def.id + " не обрезано")
                check(ui.info_area.size.y >= 64.0 and ui.info_area.size.y <= 72.0,
                        tag + ": компактная панель генераторов вместо 208 px")
                for panel in ui.neutral_generator_panels.values():
                        check(_rect_inside(panel.get_global_rect(), ui.info_area.get_global_rect()),
                                tag + ": генератор внутри компактной панели")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _work15_check_card(card, tag: String) -> void:
        check(card.avatar_image.texture != null and card.avatar_image.visible and not card.avatar_text.visible,
                tag + ": художественный портрет вместо инициала")
        check(_rect_inside(card.avatar.get_global_rect(), card.get_global_rect()) \
                        and _rect_inside(card.name_label.get_global_rect(), card.get_global_rect()) \
                        and _rect_inside(card.reward_row.get_global_rect(), card.get_global_rect()),
                tag + ": портрет, имя и награда внутри карточки")
        check(not card.avatar.get_global_rect().intersects(card.name_label.get_global_rect()) \
                        and not card.avatar.get_global_rect().intersects(card.reward_row.get_global_rect()),
                tag + ": лицо не пересекается с именем и наградой")
        check(card.give_button.size.y >= 48.0, tag + ": кнопка выдачи не уменьшена")
        for slot in card._req_slots:
                var visible := _work15_item_rect(slot.view)
                check(maxf(visible.size.x, visible.size.y) >= 48.0,
                        tag + ": крупное требование %.1f px" % maxf(visible.size.x, visible.size.y))
                check(_rect_inside(slot.view.get_global_rect(), card.req_row.get_global_rect()) \
                                and _rect_inside(slot.count.get_global_rect(), card.req_row.get_global_rect()) \
                                and not slot.view.get_global_rect().intersects(slot.count.get_global_rect()),
                        tag + ": иконка и количество полностью размещены без наложения")


func _test_work15_orders_and_portraits() -> void:
        _current = "work15_orders_portraits"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(6)
        for card in ui.order_cards:
                _work15_check_card(card, "work15 story " + card.order_id)
        _work9_place(gs, "sewing_02")
        await _frames(4)
        var ready = ui.order_cards[0]
        check(not ready.give_button.disabled \
                        and (ready.get_theme_stylebox("panel") as StyleBoxFlat).border_color == AppTheme.COLOR_SAGE,
                "work15: готовый заказ имеет мягкую шалфейную рамку")
        for n in range(1, 13):
                gs.orders.completed["story_%02d" % n] = {"completed_at": 0.0, "revision": 0}
        gs.progression.on_orders_changed(gs.orders.completed)
        ui.refresh_all()
        await _frames(5)
        var multi = ui.order_cards[0]
        check(multi._req_slots.size() == 2, "work15: сюжетный заказ с двумя требованиями открыт")
        _work15_check_card(multi, "work15 two requirements")
        _fresh_profile(gs)
        await _frames(4)
        gs.skip_tutorial()
        gs.orders.repeat_seed = REPEAT_UI_SEED
        ui._dev_complete_story_orders(30)
        await _frames(8)
        _check_repeat_ui_window(gs)
        for card in ui.order_cards:
                var order: OrderDefinition = gs.orders.get_order(card.order_id)
                check(order != null and not order.is_story and order.character_avatar_path == "",
                        "work15 repeat: пустой сохранённый путь портрета допустим")
                check(not card.reward_star_icon.visible and not card.reward_star_label.visible,
                        "work15 repeat: нулевые звёзды скрыты")
                _work15_check_card(card, "work15 repeat " + order.character_id)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work15_overlay_and_chains() -> void:
        _current = "work15_overlay_chains"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        ui.set("back_exit_enabled", false)
        var index: int = gs.board.first_empty_index()
        gs.board.place_item(ItemInstance.new("sewing_01"), index)
        for window_size in [Vector2i(720, 1280), Vector2i(540, 960)]:
                _tree.root.content_scale_size = Vector2i(720, 1280)
                _tree.root.size = window_size
                await _frames(8)
                var initial := _snapshot(ui)
                for chain_id in ["sewing", "wood", "packing", "baking"]:
                        for cycle in range(5):
                                ui.show_item_info(chain_id + "_06")
                                await _frames(3)
                                _check_snapshot(initial, _snapshot(ui),
                                        "work15 %s %dx%d cycle %d open" % [chain_id, window_size.x, window_size.y, cycle])
                                check(ui.item_info_panel.get_global_rect().end.y <= ui.bottom_nav.get_global_rect().position.y,
                                        "work15: панель не перекрывает нижнюю навигацию")
                                _work13_check_chain(ui, "work15 " + chain_id)
                                ui.close_item_info()
                                await _frames(3)
                                _check_snapshot(initial, _snapshot(ui),
                                        "work15 %s %dx%d cycle %d close" % [chain_id, window_size.x, window_size.y, cycle])
                ui._on_board_cell_tapped(index)
                await _frames(3)
                check(ui.item_info_panel.visible and String(ui._back_action()) == "item_info",
                        "work15: BACK сначала закрывает подсказку")
                ui._handle_back_request()
                await _frames(3)
                check(not ui.item_info_panel.visible and not ui.exit_requested,
                        "work15: закрытие подсказки не завершает игру")
                ui._on_board_cell_tapped(index)
                ui._on_board_cell_tapped(index)
                await _frames(3)
                check(not ui.item_info_panel.visible, "work15: повторное нажатие закрывает подсказку")
                ui.show_item_info("sewing_01")
                ui.board_view._handle_press(index)
                check(not ui.board_view.drag.is_active(),
                        "work15: нажатие сквозь открытую подсказку не начинает drag")
                ui.close_item_info()
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
