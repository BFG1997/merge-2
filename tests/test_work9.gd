extends "res://tests/test_work8.gd"

const WORK9_TARGET_BOARD_MIN := 590.0
const WORK9_TARGET_BOARD_MAX := 620.0
const WORK9_ORDER_HEIGHT := 200.0
const WORK9_INFO_HEIGHT := 68.0
const WORK9_NAV_HEIGHT := 84.0


func _run_work8() -> void:
        await super()
        await _run_work9()


func _run_work9() -> void:
        _header("UI Polish 2: цельный главный экран и адаптивное поле")
        await _test_work9_main_layout()
        await _test_work9_orders()
        await _test_work9_adaptive_layout()


func _work9_board_rect(ui: Control) -> Rect2:
        var board := ui.get("board_view") as Control
        return Rect2(board.global_position, board.size * board.scale)


func _work9_check_board(ui: Control, tag: String) -> void:
        var board = ui.get("board_view")
        var visual := _work9_board_rect(ui)
        var visible := _visible_rect(ui)
        check(board.cell_views.size() == 48 and BoardModel.CELL_COUNT == 48 \
                        and BoardModel.COLS == 6 and BoardModel.ROWS == 8,
                tag + ": модель и представление содержат 6×8 = 48 клеток")
        check(absf(board.scale.x - board.scale.y) <= 0.0001,
                tag + ": масштаб X/Y поля совпадает")
        check(_rect_inside(visual, visible), tag + ": всё поле внутри viewport")
        for i in range(board.cell_views.size()):
                var cell := board.cell_views[i] as Control
                var rect := Rect2(cell.global_position, cell.size * board.scale)
                check(_rect_inside(rect, visible), tag + ": клетка %02d внутри viewport" % i)
                check(absf(rect.size.x - rect.size.y) <= 0.01,
                        tag + ": клетка %02d квадратная" % i)
        var first := board.cell_views[0] as Control
        var last := board.cell_views[47] as Control
        check(_rect_inside(Rect2(first.global_position, first.size * board.scale), visual) \
                        and _rect_inside(Rect2(last.global_position, last.size * board.scale), visual),
                tag + ": первая и последняя строки полностью видимы")
        for region_name in ["orders_row", "info_area", "bottom_nav", "hud"]:
                var region := ui.get(region_name) as Control
                if not region.is_visible_in_tree():
                        continue
                check(not visual.intersects(region.get_global_rect()),
                        tag + ": поле не пересекается с " + region_name)
        for view in board.item_views.values():
                var item := view as Control
                check(item.size == Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE),
                        tag + ": предмет масштабируется вместе с клеткой")


func _work9_check_orders_geometry(ui: Control, tag: String, gs: Node) -> void:
        var row := ui.get("orders_row") as Control
        check(row.size.y >= 190.0 and row.size.y <= 220.0,
                tag + ": область заказов с портретами (190–220 px)")
        var expected_height := -1.0
        for card in ui.get("order_cards"):
                if not (card as Control).is_visible_in_tree():
                        continue
                var control = card
                var rect: Rect2 = control.get_global_rect()
                if expected_height < 0.0:
                        expected_height = rect.size.y
                check(absf(rect.size.y - expected_height) <= 0.5,
                        tag + ": карточки имеют одинаковую высоту")
                check(absf(rect.size.y - WORK9_ORDER_HEIGHT) <= 1.0,
                        tag + ": карточка заказа имеет высоту 200 px")
                check(_rect_inside(control.req_row.get_global_rect(), rect),
                        tag + ": фиксированная зона требований внутри карточки")
                check(_rect_inside(control.reward_row.get_global_rect(), rect),
                        tag + ": награды внутри карточки")
                check(_rect_inside(control.give_button.get_global_rect(), rect) \
                                and control.give_button.size.y >= 48.0,
                        tag + ": кнопка «Выдать» внутри карточки и touch-sized")
                check(_rect_inside(control.name_label.get_global_rect(), rect) \
                                and control.name_label.text == gs.orders.get_order(control.order_id).character_name,
                        tag + ": русское имя заказчика показано полностью")
                for child in control.reward_row.get_children():
                        if not (child as Control).visible:
                                continue
                        check(_rect_inside((child as Control).get_global_rect(), control.reward_row.get_global_rect()),
                                tag + ": видимый элемент награды выровнен в общей строке")
                for slot in control._req_slots:
                        check(_rect_inside((slot.box as Control).get_global_rect(), control.req_row.get_global_rect()),
                                tag + ": группа требования не выходит за фиксированную зону")
                        check(_rect_inside((slot.view as Control).get_global_rect(), rect) \
                                        and _rect_inside((slot.count as Control).get_global_rect(), rect),
                                tag + ": иконка и количество видимы")
                        check(String((slot.count as Label).text).find("/") != -1,
                                tag + ": количество have/need не скрыто")


func _work9_check_navigation(ui: Control, tag: String) -> void:
        var nav := ui.get("bottom_nav") as Control
        var safe := (ui.get("safe_area") as Control).get_global_rect()
        check(_rect_inside(nav.get_global_rect(), safe), tag + ": навигация полностью в safe area")
        var first_size := Vector2.ZERO
        for i in range(ui.get("bottom_buttons").size()):
                var button := ui.get("bottom_buttons")[i] as Button
                if i == 0:
                        first_size = button.size
                check(button.size.distance_to(first_size) <= 0.5,
                        tag + ": нижняя кнопка %d имеет равные ширину и высоту" % i)
                check(button.size.y >= WORK9_NAV_HEIGHT,
                        tag + ": нижняя кнопка %d не уменьшена" % i)
                var icon := button.find_child("Icon", true, false) as Control
                var label := button.find_child("Text", true, false) as Label
                var content := button.find_child("Content", true, false) as Control
                check(_rect_inside(icon.get_global_rect(), button.get_global_rect()) \
                                and _rect_inside(label.get_global_rect(), button.get_global_rect()),
                        tag + ": иконка и подпись кнопки %d полностью видимы" % i)
                check(button.get_global_rect().end.y - label.get_global_rect().end.y >= 4.0,
                        tag + ": подпись кнопки %d имеет нижний отступ" % i)
                check(absf(icon.get_global_rect().get_center().x - label.get_global_rect().get_center().x) <= 1.0 \
                                and absf(content.get_global_rect().get_center().x - button.get_global_rect().get_center().x) <= 1.0,
                        tag + ": содержимое кнопки %d оптически центрировано" % i)


func _work9_place(gs: Node, item_id: String) -> void:
        for i in range(BoardModel.CELL_COUNT):
                if gs.board.is_empty(i):
                        gs.board.place_item(ItemInstance.new(item_id), i)
                        return


func _test_work9_main_layout() -> void:
        _current = "work9_main_layout"
        var gs: Node = _tree.root.get_node("GameState")
        _tree.root.content_scale_size = Vector2i(720, 1280)
        _tree.root.size = Vector2i(720, 1280)
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(6)
        check(gs.SCHEMA_VERSION == 8, "SCHEMA_VERSION остаётся 8")
        check(BoardModel.CELL_SIZE == 96.0 and BoardModel.CELL_GAP == 4.0,
                "6×8 сохранены; клетки 96 px и шаг 4 px образуют поле 596×796")
        _work9_check_board(ui, "portrait")
        _work9_check_orders_geometry(ui, "portrait", gs)
        _work9_check_navigation(ui, "portrait")
        var board := ui.get("board_view") as Control
        var width := board.size.x * board.scale.x
        check(width >= WORK9_TARGET_BOARD_MIN and width <= WORK9_TARGET_BOARD_MAX,
                "720×1280: поле сохраняет читаемую ширину %.1f px после увеличения InfoArea" % width)
        var info := ui.get("info_area") as Control
        var neutral := ui.get("neutral_info_panel") as Control
        var item_panel := ui.get("item_info_panel") as Control
        check(absf(info.size.y - WORK9_INFO_HEIGHT) <= 1.0,
                "Обычная InfoArea имеет компактную высоту 68 px после work15")
        check(neutral.is_visible_in_tree() and not item_panel.is_visible_in_tree(),
                "без выбора показана нейтральная панель")
        check(_rect_same(neutral.get_global_rect(), info.get_global_rect()),
                "нейтральная панель занимает всю зарезервированную InfoArea")
        var labels: Dictionary = ui.get("neutral_generator_labels")
        check(labels.size() == 2, "нейтральная панель показывает оба генератора")
        for generator_id in labels:
                var svc: GeneratorService = gs.get_generator_service(generator_id)
                var text := String((labels[generator_id] as Label).text)
                check(text.find(svc.definition.display_name.split(" ", false)[0]) != -1 \
                                and text.find("%d/%d" % [gs.generator_display_charges(generator_id), svc.definition.max_charges]) != -1 \
                                and text.find(generator_id) == -1,
                        "статус генератора фактический и без технического id")
        var initial := _snapshot(ui)
        for item_id in ["sewing_02", "sewing_06", "packing_06"]:
                ui.show_item_info(item_id)
                await _frames(4)
                check(item_panel.is_visible_in_tree() and not neutral.is_visible_in_tree(),
                        item_id + ": подсказка заменяет нейтральную панель")
                check(_rect_inside(item_panel.get_global_rect(), (ui.get("safe_area") as Control).get_global_rect()) \
                                and not item_panel.get_global_rect().intersects((ui.get("bottom_nav") as Control).get_global_rect()),
                        item_id + ": подсказка — всплывающий слой выше навигации")
                _check_snapshot(initial, _snapshot(ui), "work9 " + item_id)
                check(_rect_inside((ui.get("item_info_chain") as Control).get_global_rect(), item_panel.get_global_rect()),
                        item_id + ": цепочка и подписи не обрезаются")
        ui.close_item_info()
        await _frames(4)
        check(neutral.is_visible_in_tree() and not item_panel.is_visible_in_tree(),
                "закрытие подсказки возвращает нейтральный статус")
        _check_snapshot(initial, _snapshot(ui), "work9 neutral return")

        var hud = ui.get("hud")
        var values := [hud.level_label, hud.xp_label, hud.stars_label, hud.coins_label]
        for i in range(4):
                var icon := hud.stat_icons[i] as Control
                var label := values[i] as Control
                check(absf(icon.get_global_rect().get_center().y - label.get_global_rect().get_center().y) <= 0.5,
                        "HUD: иконка и текст выровнены по вертикальному центру")
                check(_rect_inside(label.get_global_rect(), hud.stats_row.get_global_rect()),
                        "HUD: счётчик полностью видим")
        check(ui.inventory_count.is_visible_in_tree() and _rect_inside(ui.inventory_count.get_global_rect(), ui.bottom_buttons[2].get_global_rect()),
                "навигация: счётчик инвентаря полностью видим")

        var nav_before := _snapshot(ui)
        var nav_button := ui.get("bottom_buttons")[0] as Button
        AppTheme.set_button_selected(nav_button, false)
        nav_button.disabled = true
        await _frames(3)
        _check_snapshot(nav_before, _snapshot(ui), "work9 disabled nav")
        nav_button.disabled = false
        AppTheme.set_button_selected(nav_button, true)
        await _frames(3)
        _check_snapshot(nav_before, _snapshot(ui), "work9 selected nav")

        gs.new_game()
        await _frames(5)
        check(not neutral.is_visible_in_tree(), "обучение заменяет нейтральное содержимое без смены геометрии")
        _check_snapshot(initial, _snapshot(ui), "work9 tutorial")
        _work9_check_navigation(ui, "tutorial")
        var tutorial = ui.get("tutorial_overlay")
        check(not tutorial.hint_panel.get_global_rect().intersects((ui.get("bottom_nav") as Control).get_global_rect()),
                "обучение не перекрывает нижнюю навигацию")
        gs.skip_tutorial()
        check(neutral.is_visible_in_tree(), "после обучения нейтральный статус возвращается")
        ui.toggle_inventory(true)
        await _frames(5)
        _work9_check_board(ui, "inventory")
        ui.toggle_inventory(false)
        await _frames(5)
        _check_snapshot(initial, _snapshot(ui), "work9 inventory return")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work9_orders() -> void:
        _current = "work9_orders"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        var initial_row := (ui.get("orders_row") as Control).get_global_rect()
        var initial_card := (ui.get("order_cards")[0] as Control).get_global_rect()
        _work9_check_orders_geometry(ui, "three orders", gs)
        check(ui.get("order_cards")[0].give_button.disabled,
                "неготовый заказ имеет disabled-кнопку")
        var not_ready_snapshot := _snapshot(ui)
        _work9_place(gs, "sewing_02")
        await _frames(4)
        var ready_card = ui.get("order_cards")[0]
        check(not ready_card.give_button.disabled,
                "готовый заказ активирует кнопку")
        check((ready_card.give_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color \
                        != (ready_card.give_button.get_theme_stylebox("disabled") as StyleBoxFlat).bg_color,
                "активная и disabled-кнопки визуально различимы")
        _check_snapshot(not_ready_snapshot, _snapshot(ui), "work9 ready order geometry")
        _work9_check_orders_geometry(ui, "ready order", gs)

        gs.orders.completed["story_03"] = {"completed_at": 0.0, "revision": 0}
        ui.refresh_all()
        await _frames(4)
        var visible_count := 0
        for card in ui.get("order_cards"):
                if (card as Control).is_visible_in_tree():
                        visible_count += 1
        check(visible_count == 2, "два активных заказа отображаются на двух карточках")
        check(_same_rect((ui.get("orders_row") as Control).get_global_rect(), initial_row),
                "два заказа не меняют высоту области")
        gs.orders.completed["story_02"] = {"completed_at": 0.0, "revision": 0}
        ui.refresh_all()
        await _frames(4)
        visible_count = 0
        for card in ui.get("order_cards"):
                if (card as Control).is_visible_in_tree():
                        visible_count += 1
        check(visible_count == 1, "один активный заказ отображается на одной карточке")
        check(_same_rect((ui.get("orders_row") as Control).get_global_rect(), initial_row),
                "один заказ не меняет высоту области")

        _fresh_profile(gs)
        for n in range(1, 13):
                gs.orders.completed["story_%02d" % n] = {"completed_at": 0.0, "revision": 0}
        gs.progression.on_orders_changed(gs.orders.completed)
        ui.refresh_all()
        await _frames(5)
        var multi = ui.get("order_cards")[0]
        check(multi.is_visible_in_tree() and multi.order_id == "story_13" and multi._req_slots.size() == 2,
                "заказ с несколькими требованиями показан")
        check(absf(multi.get_global_rect().size.y - initial_card.size.y) <= 0.5,
                "несколько требований не увеличивают высоту карточки")
        check(_same_rect((ui.get("orders_row") as Control).get_global_rect(), initial_row),
                "несколько требований не увеличивают высоту строки заказов")
        _work9_check_orders_geometry(ui, "multi requirements", gs)
        _work9_place(gs, "sewing_02")
        _work9_place(gs, "packing_04")
        await _frames(4)
        check(not multi.give_button.disabled, "многопредметный заказ может быть готов к выдаче")
        _work9_check_orders_geometry(ui, "ready multi requirements", gs)
        ui.show_item_info("packing_06")
        await _frames(4)
        check((ui.get("item_info_title") as Label).text.find("packing_") == -1,
                "длинное название предмета показано без технического id")
        ui.close_item_info()
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work9_adaptive_layout() -> void:
        _current = "work9_adaptive_layout"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        _tree.root.content_scale_size = Vector2i(720, 1280)
        for window_size in [Vector2i(1920, 1080), Vector2i(600, 1000), Vector2i(540, 960)]:
                _tree.root.size = window_size
                await _frames(8)
                var tag := str(window_size)
                _work9_check_board(ui, tag)
                _work9_check_orders_geometry(ui, tag, gs)
                _work9_check_navigation(ui, tag)
                var column := (ui.get("hud") as Control).get_parent() as Control
                check(column.size.x <= 660.0 + 1.0,
                        tag + ": сохранена портретная игровая колонка")
                var stable := _snapshot(ui)
                ui.show_item_info("sewing_06")
                await _frames(4)
                _check_snapshot(stable, _snapshot(ui), "work9 " + tag + " hint")
                _work9_check_board(ui, tag + " hint")
                _work9_check_navigation(ui, tag + " hint")
                ui.close_item_info()
                await _frames(4)
                _check_snapshot(stable, _snapshot(ui), "work9 " + tag + " neutral")
        ui.show_item_info("sewing_06")
        _tree.root.size = Vector2i(720, 1280)
        await _frames(8)
        var resized := _snapshot(ui)
        ui.close_item_info()
        await _frames(4)
        _check_snapshot(resized, _snapshot(ui), "work9 resize while hint open")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
