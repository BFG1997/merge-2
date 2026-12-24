extends "res://tests/test_work15_4.gd"


func _run_work15() -> void:
        await super()
        _current = "work15_5"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        gs.skip_tutorial()
        await _frames(6)
        var panel = ui.inventory_panel
        var hint: Label = panel.hint_label
        var action: Button = panel.to_field_button
        ui.toggle_inventory(true)
        await _frames(5)
        var initial: Rect2 = ui.board_view.get_global_rect()
        for used in range(4):
                if used > 0:
                        var pos: int = gs.board.first_empty_index()
                        gs.board.place_item(ItemInstance.new("wood_01"), pos)
                        gs.move_board_item_to_inventory(pos)
                if used in [1, 2]:
                        check("нет предметов" in hint.text, "W155 empty board %d/3" % used)
                for full in [false, true]:
                        if full:
                                _fill_board(gs, "wood_01")
                        else:
                                gs.board.place_item(ItemInstance.new("wood_01"), 0)
                        var tag := "W155 %d full=%s " % [used, full]
                        var idle := hint.text
                        check(action.disabled and ui.inventory_count.text == "%d/3" % used, tag + "idle")
                        if used == 3:
                                check("освободите" in idle.to_lower() if full else "инвентарь полон" in idle.to_lower(),
                                        tag + "full inventory guidance")
                        else:
                                check("слот" in idle, tag + "storage possible")
                        ui._on_board_cell_tapped(0)
                        check(ui.selected_board_cell == 0 and action.disabled, tag + "field selection")
                        check("свободный слот" in hint.text if used < 3 else "свободный слот" not in hint.text,
                                tag + "no impossible deposit")
                        ui._on_board_cell_tapped(0)
                        if used > 0:
                                panel.slot_buttons[0].pressed.emit()
                                check(panel.selected_slot == 0 and action.disabled == full, tag + "return availability")
                                check("поле заполнено" in hint.text.to_lower() if full else hint.text == Loc.t("inventory.hint_to_field"),
                                        tag + "return guidance")
                                if full:
                                        gs.board.remove_item(1)
                                        check(not action.disabled, tag + "immediate unlock")
                                        gs.board.place_item(ItemInstance.new("wood_01"), 1)
                                        check(action.disabled, tag + "immediate lock")
                                panel.slot_buttons[0].pressed.emit()
                        await _frames(4)
                        check(hint.text == idle and hint.get_line_count() == hint.get_visible_line_count()
                                and hint.get_line_count() <= 2 and initial == ui.board_view.get_global_rect(),
                                tag + "deselect and geometry")
                        for i in range(48):
                                if gs.board.get_item(i) != null:
                                        gs.board.remove_item(i)
        ui.toggle_inventory(false)
        ui._dev_fresh_profile()
        gs.skip_tutorial()
        ui._dev_complete_story_orders(30)
        gs.player.stars = 20
        while gs.room.completed_count() < 8:
                if not gs.try_repair(gs.room.current_repair_id()).ok:
                        break
        ui.show_room(true)
        await _frames(6)
        var r = ui.room_screen
        gs.player.stars = 0
        r.refresh()
        check(r.repair_button.disabled and r.reason_label.text != "", "W155 missing stars")
        gs.player.stars = 10
        r.refresh()
        r.repair_button.pressed.emit()
        await _frames(4)
        var toast: Label = ui.toast_label
        check(gs.room.completed_count() == 9 and toast.modulate.a > 0.0
                and not toast.get_global_rect().intersects(r.repair_button.get_global_rect()),
                "W155 intermediate notice clear of repair")
        var stars: int = gs.player.stars
        var cost: int = gs.registry.get_repair(gs.room.current_repair_id()).star_cost
        r.repair_button.pressed.emit()
        r.repair_button.pressed.emit()
        check(gs.room.is_finished() and gs.player.stars == stars - cost, "W155 charged exactly once")
        check(r.finished_label.visible and r.decor_button.visible and not r.decor_button.disabled
                and toast.modulate.a == 0.0, "W155 single confirmation")
        r.decor_button.pressed.emit()
        check(ui.decor_screen.visible and toast.modulate.a == 0.0, "W155 immediate decor")
        ui.show_room(false)
        check(not ui.decor_screen.visible and toast.modulate.a == 0.0, "W155 no stale notice")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
