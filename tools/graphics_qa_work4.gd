extends SceneTree

const OUT := "res://graphics_verification/work4_screenshots"
const EPS := 1.0

var GameState
var ui: Control
var checks: Array = []
var failures := 0
var metrics: Dictionary = {}


func _initialize() -> void:
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK4_QA_FAIL: " + label)
        else:
                print("WORK4_QA_OK: " + label)


func _same_vector(a: Vector2, b: Vector2) -> bool:
        return absf(a.x - b.x) <= EPS and absf(a.y - b.y) <= EPS


func _metrics() -> Dictionary:
        var board: Control = ui.get("board_view")
        var buttons: Array = []
        for button in ui.get("bottom_buttons"):
                buttons.append((button as Control).size.x)
        return {
                "board_width": board.size.x * board.scale.x,
                "board_height": board.size.y * board.scale.y,
                "board_position": [board.global_position.x, board.global_position.y],
                "board_scale": [board.scale.x, board.scale.y],
                "cell_size": [BoardModel.CELL_SIZE * board.scale.x, BoardModel.CELL_SIZE * board.scale.y],
                "bottom_button_widths": buttons,
                "info_area_height": (ui.get("info_area") as Control).size.y,
                "viewport": [root.get_visible_rect().size.x, root.get_visible_rect().size.y],
        }


func _compare(before: Dictionary, after: Dictionary, tag: String) -> void:
        _check(absf(before.board_width - after.board_width) <= EPS, tag + ": board width stable")
        _check(absf(before.board_height - after.board_height) <= EPS, tag + ": board height stable")
        _check(_same_vector(Vector2(before.board_position[0], before.board_position[1]),
                        Vector2(after.board_position[0], after.board_position[1])), tag + ": board position stable")
        _check(_same_vector(Vector2(before.cell_size[0], before.cell_size[1]),
                        Vector2(after.cell_size[0], after.cell_size[1])), tag + ": cells stable")
        _check(before.bottom_button_widths == after.bottom_button_widths, tag + ": navigation widths stable")
        _check(absf(before.info_area_height - after.info_area_height) <= EPS, tag + ": reserved info height stable")


func _capture(name: String, expected: Vector2i) -> void:
        await create_timer(0.35).timeout
        var toast := ui.get("toast_label") as Label
        if toast != null:
                toast.visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == expected, "screenshot " + name)


func _setup_main() -> void:
        ui.call("_dev_fresh_profile")
        GameState.skip_tutorial()
        var generator: GeneratorService = GameState.get_generator_service("workshop_box")
        generator._rng.seed = 4042026
        for _i in range(6):
                GameState.try_use_generator("workshop_box")
        for _i in range(2):
                GameState.try_use_generator("pantry")
        await _frames(10)


func _pair_portrait() -> void:
        await _setup_main()
        metrics["portrait_before"] = _metrics()
        await _capture("01_main_without_hint", Vector2i(720, 1280))
        ui.call("show_item_info", "sewing_01")
        await _frames(6)
        metrics["portrait_open"] = _metrics()
        _compare(metrics.portrait_before, metrics.portrait_open, "portrait open")
        await _capture("02_main_item_hint", Vector2i(720, 1280))
        ui.call("close_item_info")
        await _frames(6)
        metrics["portrait_after"] = _metrics()
        _compare(metrics.portrait_before, metrics.portrait_after, "portrait close")
        await _capture("03_main_after_close", Vector2i(720, 1280))
        for i in range(5):
                ui.call("show_item_info", "sewing_01")
                await _frames(2)
                _compare(metrics.portrait_before, _metrics(), "repeat open %d" % i)
                ui.call("close_item_info")
                await _frames(2)
                _compare(metrics.portrait_before, _metrics(), "repeat close %d" % i)

        ui.call("show_item_info", "sewing_06", "Дизайнерский зайчик станет украшением обновлённой комнаты после завершения всех работ")
        await _frames(6)
        metrics["portrait_long"] = _metrics()
        _compare(metrics.portrait_before, metrics.portrait_long, "portrait long description")
        _check((ui.get("item_info_chain") as Control).get_child_count() == 11, "full six-item chain")
        var panel: Control = ui.get("item_info_panel")
        var close_button := panel.find_child("CloseItemInfo", true, false) as Control
        _check(close_button.get_global_rect().end.x <= panel.get_global_rect().end.x + EPS \
                        and close_button.get_global_rect().end.y <= panel.get_global_rect().end.y + EPS,
                "close button inside fixed panel")
        await _capture("04_long_description_chain", Vector2i(720, 1280))
        await _capture("06_base_hint_720x1280", Vector2i(720, 1280))


func _wide() -> void:
        root.size = Vector2i(1920, 1080)
        root.content_scale_size = Vector2i(720, 1280)
        await _frames(12)
        metrics["wide_open"] = _metrics()
        _check(absf(float(metrics.wide_open.board_scale[0]) - float(metrics.wide_open.board_scale[1])) < 0.001,
                "wide board keeps square cells")
        await _capture("05_wide_hint_1920x1080", Vector2i(1920, 1080))
        var before := _metrics()
        ui.call("close_item_info")
        await _frames(5)
        _compare(before, _metrics(), "wide close")
        ui.call("show_item_info", "sewing_01")
        await _frames(4)
        _compare(before, _metrics(), "wide reopen")
        root.size = Vector2i(720, 1280)
        await _frames(10)


func _other_screens() -> void:
        ui.call("close_item_info")
        GameState.economy.grant(0, 0, 1)
        ui.show_room(true)
        await _frames(10)
        await _capture("07_workshop", Vector2i(720, 1280))
        ui.show_room(false)
        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved == 2:
                        break
                if GameState.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        GameState.move_board_item_to_inventory(i)
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(10)
        var inventory_board: Control = ui.get("board_view")
        _check(inventory_board.size.x * inventory_board.scale.x >= 400.0,
                "inventory board has full layout")
        await _capture("08_inventory", Vector2i(720, 1280))
        ui.toggle_inventory(false)
        ui.call("_open_settings")
        await _frames(10)
        await _capture("09_settings", Vector2i(720, 1280))


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_work4_20261216")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        await _pair_portrait()
        await _wide()
        await _other_screens()
        var report := {"checks": checks, "failures": failures, "count": checks.size(), "metrics": metrics}
        var file := FileAccess.open("res://graphics_verification/work4_layout_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK4_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
