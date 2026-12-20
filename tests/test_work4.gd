extends "res://tests/test_work3.gd"

const LAYOUT_EPS := 1.0


func _run_work3() -> void:
        await super()
        await _run_work4()


func _run_work4() -> void:
        _header("work4: стабильная геометрия UI")
        await _test_work4_portrait_and_interactions()
        await _test_work4_resize_and_reopen()


func _snapshot(ui: Control) -> Dictionary:
        var board: Control = ui.get("board_view")
        var buttons: Array = []
        for button in ui.get("bottom_buttons"):
                buttons.append((button as Control).get_global_rect())
        return {
                "board_position": board.global_position,
                "board_size": board.size,
                "board_scale": board.scale,
                "cell_first": (ui.get("board_view").cell_views[0] as Control).size,
                "cell_last": (ui.get("board_view").cell_views[47] as Control).size,
                "orders": (ui.get("orders_row") as Control).get_global_rect(),
                "hud": (ui.get("hud") as Control).get_global_rect(),
                "nav": (ui.get("bottom_nav") as Control).get_global_rect(),
                "buttons": buttons,
                "info_height": (ui.get("info_area") as Control).size.y,
        }


func _vector_same(a: Vector2, b: Vector2) -> bool:
        return absf(a.x - b.x) <= LAYOUT_EPS and absf(a.y - b.y) <= LAYOUT_EPS


func _rect_same(a: Rect2, b: Rect2) -> bool:
        return _vector_same(a.position, b.position) and _vector_same(a.size, b.size)


func _check_snapshot(before: Dictionary, after: Dictionary, tag: String) -> void:
        check(_vector_same(before.board_position, after.board_position), tag + ": позиция поля стабильна")
        check(_vector_same(before.board_size, after.board_size), tag + ": размер поля стабилен")
        check(_vector_same(before.board_scale, after.board_scale), tag + ": scale поля стабилен")
        check(_vector_same(before.cell_first, after.cell_first) and _vector_same(before.cell_last, after.cell_last),
                tag + ": первая и последняя клетки сохраняют размер")
        check(_rect_same(before.orders, after.orders), tag + ": заказы не прыгают")
        check(_rect_same(before.hud, after.hud), tag + ": HUD не двигается")
        check(_rect_same(before.nav, after.nav), tag + ": нижняя навигация стабильна")
        check(absf(float(before.info_height) - float(after.info_height)) <= LAYOUT_EPS,
                tag + ": область подсказки сохраняет высоту")
        for i in range(4):
                check(_rect_same(before.buttons[i], after.buttons[i]), tag + ": нижняя кнопка %d стабильна" % i)


func _check_visible_layout(ui: Control, tag: String) -> void:
        var visible := _visible_rect(ui)
        var safe: Rect2 = (ui.get("safe_area") as Control).get_global_rect()
        var board: Control = ui.get("board_view")
        var board_visual := Rect2(board.global_position, board.size * board.scale)
        check(_rect_inside(board_visual, visible), tag + ": поле внутри viewport")
        check(absf(board.scale.x - board.scale.y) <= 0.001, tag + ": клетки квадратные, scale пропорционален")
        check(_rect_inside((ui.get("hud") as Control).get_global_rect(), safe), tag + ": HUD в safe area")
        check(_rect_inside((ui.get("orders_row") as Control).get_global_rect(), safe), tag + ": заказы в safe area")
        check(_rect_inside((ui.get("bottom_nav") as Control).get_global_rect(), visible), tag + ": навигация видима полностью")
        check(_rect_inside((ui.get("info_area") as Control).get_global_rect(), safe), tag + ": область подсказки в safe area")
        var widths: Array[float] = []
        for button in ui.get("bottom_buttons"):
                widths.append((button as Control).size.x)
                check(_vector_same((button as Control).scale, Vector2.ONE), tag + ": кнопка без масштабирования")
                var label := (button as Button).find_child("Text", true, false) as Label
                var text_width := label.get_theme_default_font().get_string_size(label.text,
                                HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
                check(text_width <= (button as Control).size.x - 12.0,
                                tag + ": надпись «%s» помещается" % label.text)
        for i in range(1, 4):
                check(absf(widths[0] - widths[i]) <= LAYOUT_EPS, tag + ": нижние кнопки 0 и %d равны" % i)


func _test_work4_portrait_and_interactions() -> void:
        _current = "work4_portrait"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        _check_visible_layout(ui, "portrait")
        var initial := _snapshot(ui)
        for iteration in range(5):
                ui.call("show_item_info", "sewing_01")
                await _frames(3)
                _check_snapshot(initial, _snapshot(ui), "open %d" % iteration)
                var panel: Control = ui.get("item_info_panel")
                check(panel.is_visible_in_tree(), "open %d: подсказка видима" % iteration)
                check(_rect_inside(panel.get_global_rect(), (ui.get("safe_area") as Control).get_global_rect()) \
                                and not panel.get_global_rect().intersects((ui.get("bottom_nav") as Control).get_global_rect()),
                        "open %d: всплывающая панель выше навигации и не меняет поле" % iteration)
                ui.call("close_item_info")
                await _frames(3)
                _check_snapshot(initial, _snapshot(ui), "close %d" % iteration)

        ui.call("show_item_info", "sewing_06", "Очень длинное описание предмета с полным русским названием и пояснением пути создания")
        await _frames(3)
        _check_snapshot(initial, _snapshot(ui), "long description")
        var description: Label = ui.get("item_info_description")
        check(description.get_theme_font_size("font_size") >= 20, "длинное описание сохраняет читаемый шрифт")
        check(description.max_lines_visible == 2, "длинное описание ограничено двумя строками")
        var close_button := (ui.get("item_info_panel") as Control).find_child("CloseItemInfo", true, false) as Control
        check(_rect_inside(close_button.get_global_rect(), (ui.get("item_info_panel") as Control).get_global_rect()),
                "кнопка закрытия не перекрыта содержимым")
        check(close_button.size.x >= 48.0 and close_button.size.y >= 48.0, "кнопка закрытия имеет стабильную touch-область")

        var pair: Array = _place_items(gs, "sewing_01", 2)
        var before_merge := _snapshot(ui)
        var drag: Object = (ui.get("board_view") as Control).get("drag")
        check(bool(drag.call("begin", pair[0])), "drag начат при открытой подсказке")
        drag.call("update_hover", pair[1])
        drag.call("end")
        await _frames(3)
        check(gs.board.get_item(pair[1]) != null and gs.board.get_item(pair[1]).item_id == "sewing_02",
                "предмет объединён при открытой подсказке")
        _check_snapshot(before_merge, _snapshot(ui), "drag with info")
        ui.call("close_item_info")
        await _frames(2)

        var counter_before := _snapshot(ui)
        (ui.get("hud") as Control).call("set_inventory_count", 2, 3)
        gs.economy.grant(10, 5, 1)
        await _frames(3)
        _check_snapshot(counter_before, _snapshot(ui), "counters")

        gs.call("new_game")
        await _frames(4)
        _check_snapshot(initial, _snapshot(ui), "tutorial visible")
        check((ui.get("tutorial_overlay") as Control).is_visible_in_tree(), "обучение показано без изменения поля")
        gs.skip_tutorial()
        await _frames(3)
        _check_snapshot(initial, _snapshot(ui), "tutorial hidden")

        var window_size: Vector2i = _tree.root.size
        var mode_before := _snapshot(ui)
        ui.call("show_room", true)
        await _frames(3)
        check(_tree.root.size == window_size, "мастерская не меняет размер окна")
        ui.call("show_room", false)
        ui.call("toggle_inventory", true)
        await _frames(5)
        check(_tree.root.size == window_size, "инвентарь не меняет размер окна")
        var inventory_board: Control = ui.get("board_view")
        check(inventory_board.size.x * inventory_board.scale.x >= 400.0,
                "инвентарь: поле получило положительный полноразмерный layout")
        check(_rect_inside(Rect2(inventory_board.global_position, inventory_board.size * inventory_board.scale),
                        _visible_rect(ui)), "инвентарь: поле полностью видимо")
        ui.call("toggle_inventory", false)
        await _frames(5)
        _check_snapshot(mode_before, _snapshot(ui), "inventory return")
        ui.call("show_daily", true)
        await _frames(3)
        check(_tree.root.size == window_size, "ежедневная награда не меняет размер окна")
        ui.call("show_daily", false)
        ui.call("_open_settings")
        await _frames(3)
        check(_tree.root.size == window_size, "настройки не меняют размер окна")
        var dialog: Window = ui.call("_top_visible_window")
        if dialog != null:
                dialog.hide()
                dialog.queue_free()
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work4_resize_and_reopen() -> void:
        _current = "work4_resize"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        var original_size: Vector2i = _tree.root.size
        _tree.root.content_scale_size = Vector2i(720, 1280)
        for window_size in [Vector2i(1920, 1080), Vector2i(600, 1000), Vector2i(540, 960)]:
                _tree.root.size = window_size
                await _frames(8)
                _check_visible_layout(ui, str(window_size))
                var stable := _snapshot(ui)
                ui.call("show_item_info", "sewing_06", "Длинная подсказка при изменённом размере окна")
                await _frames(4)
                _check_snapshot(stable, _snapshot(ui), str(window_size) + " open")
                _check_visible_layout(ui, str(window_size) + " open")
                ui.call("close_item_info")
                await _frames(3)
                _check_snapshot(stable, _snapshot(ui), str(window_size) + " close")

        ui.call("show_item_info", "sewing_01")
        _tree.root.size = Vector2i(720, 1280)
        await _frames(8)
        var resized_open := _snapshot(ui)
        _check_visible_layout(ui, "resize while open")
        ui.call("close_item_info")
        await _frames(3)
        _check_snapshot(resized_open, _snapshot(ui), "resize then close")

        ui.get_parent().remove_child(ui)
        ui.free()
        await _frames(3)
        ui = await _build_main_ui()
        gs.skip_tutorial()
        await _frames(5)
        var reopened := _snapshot(ui)
        _check_snapshot(resized_open, reopened, "reopened project")
        _check_visible_layout(ui, "reopened project")
        ui.get_parent().remove_child(ui)
        ui.free()
        _tree.root.size = original_size
        _fresh_profile(gs)
        await _frames(4)
