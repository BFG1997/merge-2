extends SceneTree

const OUT := "res://graphics_verification/work10_screenshots"

var gs
var ui: Control
var checks: Array = []
var failures := 0
var measurements: Dictionary = {}
var text_metrics: Dictionary = {}


func _initialize() -> void:
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK10_QA_FAIL: " + label)
        else:
                print("WORK10_QA_OK: " + label)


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


func _clipped_rect(control: Control) -> Rect2:
        var visible := control.get_global_rect()
        var ancestor := control.get_parent()
        while ancestor != null:
                if ancestor is Control and (ancestor as Control).clip_contents:
                        visible = visible.intersection((ancestor as Control).get_global_rect())
                ancestor = ancestor.get_parent()
        return visible


func _check_container(control: Control, tag: String) -> void:
        var minimum := control.get_combined_minimum_size()
        _check(control.size.x + 0.5 >= minimum.x and control.size.y + 0.5 >= minimum.y,
                tag + ": combined minimum fits control")
        var visible := _clipped_rect(control)
        _check(visible.size.x + 0.5 >= minimum.x and visible.size.y + 0.5 >= minimum.y,
                tag + ": ancestor clipping preserves content minimum")


func _check_text(label: Label, tag: String, scenario: String) -> void:
        var minimum := label.get_combined_minimum_size()
        var font := label.get_theme_font("font")
        var font_size := label.get_theme_font_size("font_size")
        var lines := maxi(label.get_line_count(), 1)
        var line_height := font.get_height(font_size)
        var required_height := line_height * lines + label.get_theme_constant("line_spacing") * (lines - 1)
        var visible := _clipped_rect(label)
        if not text_metrics.has(scenario):
                text_metrics[scenario] = []
        text_metrics[scenario].append({
                "text": label.text,
                "font_size": font_size,
                "lines": label.get_line_count(),
                "visible_lines": label.get_visible_line_count(),
                "font_line_height": line_height,
                "required_height": required_height,
                "minimum": minimum,
                "size": label.size,
                "rect": label.get_global_rect(),
                "clipped_rect": visible,
        })
        _check(label.is_visible_in_tree(), tag + ": visible")
        _check(label.size.x + 0.5 >= minimum.x and label.size.y + 0.5 >= minimum.y,
                tag + ": combined minimum fits Label")
        _check(label.size.y + 0.5 >= required_height, tag + ": font and all lines fit height")
        _check(label.get_visible_line_count() == label.get_line_count(), tag + ": no hidden lines")
        _check(label.max_lines_visible < 0 or label.max_lines_visible >= label.get_line_count(),
                tag + ": max_lines_visible does not truncate")
        _check(visible.size.x + 0.5 >= minimum.x \
                        and visible.size.y + 0.5 >= maxf(minimum.y, required_height),
                tag + ": no clipping by ancestors")


func _check_hint(tag: String) -> void:
        var info := ui.get("info_area") as Control
        var panel := ui.get("item_info_panel") as Control
        var chain := ui.get("item_info_chain") as Control
        var nav := ui.get("bottom_nav") as Control
        _check(info.size.y >= 204.0 and info.size.y <= 216.0, tag + ": InfoArea constant 204–216 px")
        _check(_inside(panel.get_global_rect(), info.get_global_rect()), tag + ": panel inside InfoArea")
        _check_container(panel, tag + ": panel")
        _check_container(chain, tag + ": chain")
        for key in ["item_info_title", "item_info_description", "item_info_source"]:
                _check_text(ui.get(key) as Label, tag + ": " + key, tag)
        var maximum := ui.get("item_info_level_hint") as Label
        if maximum.is_visible_in_tree():
                _check_text(maximum, tag + ": maximum level", tag)
        var level_count := 0
        for slot in chain.get_children():
                if not slot is VBoxContainer:
                        continue
                _check_container(slot as Control, tag + ": level slot %d" % (level_count + 1))
                for child in slot.get_children():
                        var control := child as Control
                        var visible := _clipped_rect(control)
                        _check(_inside(visible, control.get_global_rect()) \
                                        and _inside(control.get_global_rect(), panel.get_global_rect()),
                                tag + ": level content unclipped")
                        if child is ItemView:
                                _check_container(control, tag + ": level icon")
                        elif child is Label and String((child as Label).text).begins_with("ур."):
                                level_count += 1
                                var label := child as Label
                                _check_text(label, tag + ": level %d label" % level_count, tag)
                                _check(label.get_theme_font_size("font_size") >= AppTheme.FONT_LEVEL,
                                        tag + ": level %d font not reduced" % level_count)
                                _check(nav.get_global_rect().position.y - label.get_global_rect().end.y >= 4.0,
                                        tag + ": level %d label above navigation with margin" % level_count)
        _check(level_count == 6, tag + ": all six level labels checked")
        _check(_inside(chain.get_global_rect(), panel.get_global_rect()) \
                        and not chain.get_global_rect().intersects(nav.get_global_rect()),
                tag + ": chain does not intersect navigation")


func _check_neutral(tag: String) -> void:
        var neutral := ui.get("neutral_info_panel") as Control
        _check(neutral.is_visible_in_tree(), tag + ": neutral panel visible")
        _check_container(neutral, tag + ": neutral panel")
        var hint := neutral.find_child("NeutralHint", true, false) as Label
        _check_text(hint, tag + ": neutral hint", tag)
        for generator_id in ui.get("neutral_generator_labels"):
                _check_text(ui.get("neutral_generator_labels")[generator_id] as Label,
                        tag + ": neutral generator " + generator_id, tag)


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
        _check(absf(board.scale.x - board.scale.y) <= 0.0001, tag + ": square board scale")
        for i in range(board.cell_views.size()):
                var cell := board.cell_views[i] as Control
                var rect := Rect2(cell.global_position, cell.size * board.scale)
                _check(_inside(rect, visible), tag + ": cell %02d visible" % i)
                _check(absf(rect.size.x - rect.size.y) <= 0.01, tag + ": cell %02d square" % i)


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
        gs.use_isolated_demo_profile("graphics_qa_work10_20261216")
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
        _check(board_width >= 500.0 and board_width <= 530.0, "720x1280 readable board width after InfoArea fix")
        var neutral := ui.get("neutral_info_panel") as Control
        var info := ui.get("info_area") as Control
        _check(neutral.is_visible_in_tree() and _inside(neutral.get_global_rect(), info.get_global_rect()),
                "neutral status occupies reserved info area")
        _check_neutral("neutral 720x1280")
        await _capture("01_main_neutral_720x1280")

        ui.show_item_info("sewing_02")
        await _frames(5)
        _check_board_same(initial, "normal hint preserves board")
        _check(not neutral.is_visible_in_tree() and (ui.get("item_info_panel") as Control).is_visible_in_tree(),
                "item hint replaces neutral status")
        _check_hint("normal 720x1280")
        await _capture("02_main_normal_hint")
        ui.show_item_info("sewing_06")
        await _frames(5)
        _check_board_same(initial, "final hint preserves board")
        _check_hint("bunny 720x1280")
        await _capture("03_main_final_hint")
        ui.call("show_item_info", "wood_01", "Художественное описание обычного предмета специально занимает две строки панели")
        await _frames(5)
        _check_board_same(initial, "long two-line hint preserves board")
        _check((ui.get("item_info_description") as Label).get_line_count() >= 2, "long quote occupies two lines")
        _check_hint("long name and two lines 720x1280")
        await _capture("10_long_name_two_lines")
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
                _check_neutral("neutral " + tag)
                await _capture("08_main_" + tag, size)

        root.size = Vector2i(720, 1280)
        await _frames(8)
        ui.show_item_info("sewing_06")
        await _frames(5)
        root.size = Vector2i(600, 1000)
        await _frames(10)
        _check_hint("resized bunny 600x1000")
        await _capture("09_hint_resized_600x1000", Vector2i(600, 1000))
        root.size = Vector2i(540, 960)
        await _frames(10)
        _check_hint("resized bunny 540x960")
        await _capture("11_hint_540x960", Vector2i(540, 960))
        root.size = Vector2i(720, 1280)
        await _frames(10)
        _check_hint("restored bunny 720x1280")
        ui.close_item_info()

        var report := {"checks": checks, "failures": failures, "count": checks.size(),
                "measurements": measurements, "text_metrics": text_metrics}
        var file := FileAccess.open("res://graphics_verification/work10_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK10_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
