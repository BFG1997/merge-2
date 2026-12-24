extends "res://tests/test_work15_3.gd"


func _run_work15() -> void:
        await super()
        _current = "work15_4_feedback"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        gs.skip_tutorial()
        await _frames(6)
        var b: Control = ui.board_view
        var model: BoardModel = gs.board
        var ids := ["sewing_03", "wood_05", "sewing_03", "sewing_06", "sewing_06", "wood_05"]
        for i in range(ids.size()):
                model.place_item(ItemInstance.new(ids[i]), i)
        b._sync_from_model()
        await _frames(3)
        var rect := b.get_global_rect()
        var nodes := b.get_child_count()
        const H = MergeCellView.Highlight
        check(b.drag.begin(3), "W154 maximum draggable")
        b.drag.update_hover(4)
        check(b.cell_views[4].highlight == H.BLOCK, "W154 maximum not mergeable")
        b.drag.cancel()
        check(b.drag.begin(2), "W154 immediate regrab")
        b.drag.update_hover(1)
        check(b.cell_views[0].highlight == H.MERGE_SOFT and b.cell_views[1].highlight == H.BLOCK,
                "W154 pair vs incompatible")
        check(b.cell_views[6].highlight == H.FREE_SOFT and b.cell_views[10].highlight == H.BLOCK,
                "W154 free and generator excluded")
        b._update_drag_position(Vector2(48, 48))
        check(b.cell_views[0].highlight == H.MERGE_STRONG and b.floating.position == Vector2.ZERO,
                "W154 corner hover keeps art inside")
        var result: Dictionary = b.drag.end()
        var item := model.get_item(0)
        check(result.action == "merged" and item.item_id == "sewing_04" and model.get_item(2) == null
                and model.count_items() == ids.size() - 1, "W154 exactly one next level")
        var v: ItemView = b.item_views[item.instance_id]
        var tw := v._appearance
        tw.pause()
        tw.custom_step(0.045)
        check(v.merge_factor > 1.0 and v.merge_factor < 1.06 and v.modulate.a == 1.0,
                "W154 visible soft growth")
        tw.custom_step(0.045)
        check(is_equal_approx(v.merge_factor, 1.06) and v.scale == Vector2.ONE and v.size == Vector2(96, 96),
                "W154 peak at 90 ms, unchanged Control")
        tw.custom_step(0.12)
        check(v.merge_factor > 1.0 and v.merge_factor < 1.01, "W154 smooth return")
        tw.custom_step(0.011)
        check(v.merge_factor == 1.0 and v.visible, "W154 settled by 221 ms")
        check(b.drag.begin(1), "W154 another gesture in same frame")
        b.drag.update_hover(6)
        check(b.drag.end().action == "moved" and b._merge_view == null, "W154 move has no pulse")
        b.drag.begin(3)
        b.drag.update_hover(4)
        b.drag.end()
        ui.toggle_inventory(true)
        check(b._returning_view == null and b.item_views[model.get_item(3).instance_id].visible,
                "W154 inventory restores original")
        ui.toggle_inventory(false)
        b.drag.begin(4)
        ui.show_daily(true)
        check(not b.drag.is_active() and b.floating == null and b._returning_view == null,
                "W154 modal cancels gesture")
        ui.show_daily(false)
        for c in b.cell_views:
                check(c.highlight == H.NONE, "W154 cleared cell %d" % c.cell_index)
        b._sync_from_model()
        await _frames(4)
        check(b.get_child_count() == nodes - 1 and rect == b.get_global_rect(), "W154 no duplicate after sync")
        for view in b.item_views.values():
                check(view.visible and view.merge_factor == 1.0 and view._appearance == null,
                        "W154 sync is quiet")
        b.drag.begin(3)
        b.drag.cancel()
        ui._dev_fresh_profile()
        await _frames(4)
        check(not b.drag.is_active() and b._returning_view == null and b.item_views.is_empty(),
                "W154 reset during return")
        for i in [7, 8]:
                model.place_item(ItemInstance.new("wood_01"), i)
        b.drag.begin(7)
        b.drag.update_hover(8)
        b.drag.end()
        var pulse: Tween = b._merge_view._appearance
        ui.get_parent().remove_child(ui)
        ui.free()
        await _frames(3)
        check(not pulse.is_valid(), "W154 scene exit stops pulse")
        _fresh_profile(gs)
