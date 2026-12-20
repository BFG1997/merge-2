extends SceneTree

const OUT := "res://graphics_verification/work9_screenshots"

var gs
var ui: Control
var checks: Array = []
var failures := 0
var measurements: Dictionary = {}


func _initialize() -> void:
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK9_QA_FAIL: " + label)
        else:
                print("WORK9_QA_OK: " + label)


func _capture(name: String, expected: Vector2i = Vector2i(720, 1280)) -> void:
        await create_timer(0.2).timeout
        (ui.get("toast_label") as Label).visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == expected, "screenshot " + name)


func _board_metrics() -> Dictionary:
        var board: Control = ui.get("board_view")
        return {"position": board.global_position, "size": board.size, "scale": board.scale}


func _check_board_same(before: Dictionary, tag: String) -> void:
        var board := _board_metrics()
        _check((before.position as Vector2).distance_to(board.position) <= 0.5 \
                        and (before.size as Vector2).distance_to(board.size) <= 0.5 \
                        and (before.scale as Vector2).distance_to(board.scale) <= 0.001, tag)


func _inside(inner: Rect2, outer: Rect2, eps := 1.0) -> bool:
        return inner.position.x >= outer.position.x - eps and inner.position.y >= outer.position.y - eps \
                        and inner.end.x <= outer.end.x + eps and inner.end.y <= outer.end.y + eps


func _record_layout(tag: String) -> void:
        var board = ui.get("board_view")
        var board_rect := Rect2(board.global_position, board.size * board.scale)
        var orders := (ui.get("orders_row") as Control).get_global_rect()
        var info := (ui.get("info_area") as Control).get_global_rect()
        var nav := (ui.get("bottom_nav") as Control).get_global_rect()
        var visible := root.get_visible_rect()
        var buttons: Array = []
        for button in ui.get("bottom_buttons"):
                buttons.append((button as Control).get_global_rect())
        measurements[tag] = {
                "board": board_rect,
                "cell": Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE) * board.scale,
                "orders": orders,
                "info": info,
                "navigation": nav,
                "buttons": buttons,
                "viewport": visible,
        }
        _check(_inside(board_rect, visible), tag + ": board inside viewport")
        _check(not board_rect.intersects(orders) and not board_rect.intersects(info) \
                        and not board_rect.intersects(nav), tag + ": board does not intersect other regions")
        _check(_inside(nav, visible), tag + ": navigation inside viewport")
        _check(board.cell_views.size() == 48, tag + ": 48 cells")
        for i in range(board.cell_views.size()):
                var cell := board.cell_views[i] as Control
                var rect := Rect2(cell.global_position, cell.size * board.scale)
                _check(_inside(rect, visible), tag + ": cell %02d visible" % i)


func _fresh() -> void:
        ui.call("_dev_fresh_profile")
        gs.skip_tutorial()
        ui.refresh_all()


func _place(item_id: String) -> void:
        for i in range(BoardModel.CELL_COUNT):
                if gs.board.is_empty(i):
                        gs.board.place_item(ItemInstance.new(item_id), i)
                        return


func _prepare_multi_order() -> void:
        _fresh()
        for n in range(1, 13):
                var oid := "story_%02d" % n
                gs.orders.completed[oid] = {"completed_at": 0.0, "revision": 0}
        gs.progression.on_orders_changed(gs.orders.completed)
        for repair_id in ["remove_boxes", "clean_floor", "repair_walls", "repair_window"]:
                var definition: RepairDefinition = gs.registry.get_repair(repair_id)
                gs.economy.grant(0, 0, definition.star_cost)
                var result: Dictionary = gs.try_repair(repair_id)
                _check(bool(result.ok), "multi-order setup repair " + repair_id)
        _place("sewing_02")
        _place("packing_04")
        ui.refresh_all()


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        gs = root.get_node("GameState")
        gs.use_isolated_demo_profile("graphics_qa_work9_20261216")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        _fresh()
        var generator: GeneratorService = gs.get_generator_service("workshop_box")
        generator._rng.seed = 7072026
        for _i in range(6):
                gs.try_use_generator("workshop_box")
        await _frames(8)
        var initial := _board_metrics()
        _record_layout("720x1280")
        var board_width := float(measurements["720x1280"].board.size.x)
        _check(board_width >= 530.0 and board_width <= 560.0, "720x1280 target board width")
        var neutral := ui.get("neutral_info_panel") as Control
        var info := ui.get("info_area") as Control
        _check(neutral.is_visible_in_tree() and _inside(neutral.get_global_rect(), info.get_global_rect()),
                "neutral status occupies reserved info area")
        await _capture("01_main_neutral_720x1280")

        ui.show_item_info("sewing_02")
        await _frames(5)
        _check_board_same(initial, "normal hint preserves board")
        _check(not neutral.is_visible_in_tree() and (ui.get("item_info_panel") as Control).is_visible_in_tree(),
                "item hint replaces neutral status")
        await _capture("02_main_normal_hint")
        ui.show_item_info("sewing_06")
        await _frames(5)
        _check_board_same(initial, "final hint preserves board")
        var chain := (ui.get("item_info_chain") as Control).get_global_rect()
        _check(_inside(chain, (ui.get("item_info_panel") as Control).get_global_rect()),
                "final chain inside fixed info area")
        await _capture("03_main_final_hint")
        ui.close_item_info()
        await _frames(4)
        _check_board_same(initial, "neutral status restores without board resize")
        _check(neutral.is_visible_in_tree(), "neutral status restored")

        _place("sewing_02")
        await _frames(4)
        var cards: Array = ui.get("order_cards")
        _check(cards.size() == 3 and not cards[0].give_button.disabled,
                "three orders include ready order")
        await _capture("04_three_orders_ready")

        _prepare_multi_order()
        await _frames(6)
        cards = ui.get("order_cards")
        _check(String(cards[0].order_id) == "story_13" and cards[0].req_row.get_child_count() == 2,
                "multi-requirement order has compact fixed group")
        await _capture("05_multi_requirement_order")

        _fresh()
        gs.new_game()
        ui.refresh_all()
        await _frames(6)
        _check((ui.get("tutorial_overlay") as Control).is_visible_in_tree(), "tutorial visible")
        _check(not neutral.is_visible_in_tree(), "tutorial replaces neutral status")
        _check_board_same(initial, "tutorial preserves board")
        await _capture("06_tutorial")
        gs.skip_tutorial()
        for _i in range(4):
                gs.try_use_generator("workshop_box")
        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved == 2:
                        break
                if gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        gs.move_board_item_to_inventory(i)
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(6)
        await _capture("07_inventory")
        ui.toggle_inventory(false)
        await _frames(5)

        for size in [Vector2i(720, 1280), Vector2i(600, 1000), Vector2i(540, 960), Vector2i(1920, 1080)]:
                root.size = size
                await _frames(10)
                var tag := "%dx%d" % [size.x, size.y]
                if not measurements.has(tag):
                        _record_layout(tag)
                await _capture("08_main_" + tag, size)

        root.size = Vector2i(720, 1280)
        await _frames(8)
        ui.show_item_info("sewing_06")
        root.size = Vector2i(600, 1000)
        await _frames(10)
        await _capture("09_hint_resized_600x1000", Vector2i(600, 1000))
        ui.close_item_info()

        var report := {"checks": checks, "failures": failures, "count": checks.size(), "measurements": measurements}
        var file := FileAccess.open("res://graphics_verification/work9_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK9_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
