extends "res://tests/test_work15_1.gd"


func _run_work15() -> void:
        await super()
        _current = "work15_2_cards"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        gs.skip_tutorial()
        _work9_place(gs, "sewing_03")
        await _frames(8)
        _check_152_cards(ui, [204, 205, 231])
        gs.fulfill_order("story_03")
        await _frames(8)
        _check_152_cards(ui, [325, 325])
        gs.orders.repeat_seed = 1030399739547531045
        ui._dev_complete_story_orders(30)
        await _frames(8)
        _check_152_cards(ui, [213, 214, 213])
        var first = ui.order_cards[0]
        var slot: Dictionary = first._req_slots[0]
        for have in range(3):
                if have > 0:
                        _work9_place(gs, "baking_04")
                await _frames(4)
                check(slot.count.text == "%d/1" % have and slot.tick.visible == (have > 0),
                        "W152 count and tick %d" % have)
                check(first.give_button.disabled and not first._req_slots[1].tick.visible,
                        "W152 incomplete %d" % have)
        var tick_bounds := Rect2(slot.tick.global_position - Vector2(8, 6), Vector2(16, 12))
        check(first.req_row.get_global_rect().encloses(tick_bounds)
                and not tick_bounds.intersects(slot.count.get_global_rect())
                and not tick_bounds.intersects(slot.view.get_global_rect()), "W152 tick clearance")
        _work9_place(gs, "wood_03")
        await _frames(4)
        check(first._req_slots[1].tick.visible and not first.give_button.disabled, "W152 complete")
        gs.fulfill_order(first.order_id)
        await _frames(5)
        check(first.order_id == "repeat_000002" and first.give_button.disabled
                and not first._req_slots[0].tick.visible, "W152 reuse")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _check_152_cards(ui: Control, widths: Array) -> void:
        for i in range(widths.size()):
                var card = ui.order_cards[i]
                var b: Button = card.give_button
                var tag := "W152 %s " % card.order_id
                var last: Label = card.reward_star_label if card.reward_star_label.visible else card.reward_xp_label
                var panel: Control = card.reward_row.get_parent()
                check(card.size == Vector2(widths[i], 200) and b.size == Vector2(widths[i], 48), tag + "bounds")
                check(card.get_global_rect().end.x - last.get_global_rect().end.x >= 4, tag + "padding")
                check(panel.global_position.x == card.name_label.global_position.x
                        and panel.size.x == panel.get_combined_minimum_size().x, tag + "compact")
                var icon := _work14_icon_rect(b)
                var label := _work14_text_rect(b)
                check(absf(icon.merge(label).get_center().x - b.get_global_rect().get_center().x) <= 1,
                        tag + "center")
                check(absf(label.position.x - icon.end.x - 8) < 0.1, tag + "gap")
