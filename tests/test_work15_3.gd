extends "res://tests/test_work15_2.gd"


func _run_work15() -> void:
        await super()
        _current = "work15_3_navigation"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        gs.skip_tutorial()
        await _frames(6)
        var h = ui.hud
        var nav = ui.bottom_buttons
        var counter: Label = ui.inventory_count
        var initial: Rect2 = ui.board_view.get_global_rect()
        for button in [h.inventory_button, h.workshop_button]:
                check(not button.visible and button.disabled and button.focus_mode == Control.FOCUS_NONE,
                        "W153 hidden HUD action cannot take focus")
        check(counter.mouse_filter == Control.MOUSE_FILTER_IGNORE and counter.text == "0/3",
                "W153 initial passive counter")
        check(not counter.get_global_rect().intersects(counter.get_parent().get_global_rect())
                and _rect_inside(counter.get_global_rect(), nav[2].get_global_rect()), "W153 clear of icon")
        for i in [1, 2]:
                check(nav[i].is_visible_in_tree() and not nav[i].disabled and nav[i].focus_mode != Control.FOCUS_NONE,
                        "W153 available action %d" % i)
        h.set_tutorial_mark(true)
        check(nav[1].get_meta("theme_selected"), "W153 tutorial points to visible workshop")
        h.set_tutorial_mark(false)
        for large in [false, true]:
                if large:
                        gs.player.xp = 987654321
                        gs.player.coins = 999999999
                        gs.player.stars = 999999
                        gs.player.changed.emit()
                for inventory in [false, true]:
                        if inventory:
                                nav[2].pressed.emit()
                        await _frames(6)
                        check(ui.inventory_open == inventory and ui.bottom_nav.visible != inventory
                                and h.inventory_button.visible == inventory, "W153 inventory toggle once")
                        var values := [h.level_label, h.xp_label, h.stars_label, h.coins_label]
                        for i in range(4):
                                var rect: Rect2 = h.stat_boxes[i].get_global_rect()
                                check(_rect_inside(values[i].get_global_rect(), rect)
                                        and _rect_inside(h.stat_icons[i].get_global_rect(), rect)
                                        and _rect_inside(rect, h.get_global_rect()), "W153 stat inside %d" % i)
                                check(not rect.intersects(h.settings_button.get_global_rect()), "W153 clear of menu")
                                for j in range(i):
                                        check(not rect.intersects(h.stat_boxes[j].get_global_rect()), "W153 separate stats")
                h.inventory_button.pressed.emit()
                await _frames(6)
                check(not ui.inventory_open and initial == ui.board_view.get_global_rect(), "W153 return to field")
        for i in range(3):
                var pos: int = gs.board.first_empty_index()
                gs.board.place_item(ItemInstance.new("sewing_02"), pos)
                check(gs.move_board_item_to_inventory(pos).ok and counter.text == "%d/3" % (i + 1),
                        "W153 live count %d" % (i + 1))
        check(gs.move_inventory_item_to_board(0).ok and counter.text == "2/3", "W153 immediate return")
        nav[1].pressed.emit()
        await _frames(4)
        check(ui.in_room and ui.room_screen.visible and nav[1].get_meta("theme_selected"), "W153 workshop active")
        ui._handle_back_request()
        await _frames(6)
        check(not ui.in_room and nav[0].get_meta("theme_selected") and initial == ui.board_view.get_global_rect(),
                "W153 BACK to field")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
