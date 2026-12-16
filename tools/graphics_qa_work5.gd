extends SceneTree

const OUT := "res://graphics_verification/work5_screenshots"

var GameState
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
                printerr("WORK5_QA_FAIL: " + label)
        else:
                print("WORK5_QA_OK: " + label)


func _capture(name: String, expected: Vector2i) -> void:
        await create_timer(0.4).timeout
        var toast := ui.get("toast_label") as Label
        if toast != null:
                toast.visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == expected, "screenshot " + name)


func _board_metrics() -> Dictionary:
        var board: Control = ui.get("board_view")
        return {"position": board.global_position, "size": board.size, "scale": board.scale}


func _check_board_same(before: Dictionary, tag: String) -> void:
        var now := _board_metrics()
        _check(board_equal(before, now), tag)


func board_equal(a: Dictionary, b: Dictionary) -> bool:
        return (a.position as Vector2).distance_to(b.position) <= 1.0 \
                        and (a.size as Vector2).distance_to(b.size) <= 1.0 \
                        and (a.scale as Vector2).distance_to(b.scale) <= 0.001


func _settings_dialog() -> AcceptDialog:
        for child in ui.get_children():
                if child is AcceptDialog and child.visible:
                        return child as AcceptDialog
        return null


func _settings_capture(name: String, expected: Vector2i) -> void:
        await _frames(8)
        var dlg := _settings_dialog()
        _check(dlg != null, name + ": dialog exists")
        if dlg != null:
                measurements[name] = {"size": [dlg.size.x, dlg.size.y], "position": [dlg.position.x, dlg.position.y]}
                _check(dlg.size.x >= 540 and dlg.size.x <= 600, name + ": compact width")
                _check(dlg.size.y >= 300 and dlg.size.y <= 700, name + ": content height")
                var ok := dlg.find_child("SettingsOkButton", true, false) as Button
                _check(ok.size.y >= 48.0, name + ": OK touch height")
                _check(ok.get_global_rect().end.y <= root.get_visible_rect().end.y, name + ": OK visible")
                var dialog_rect := Rect2(Vector2(dlg.position), Vector2(dlg.size))
                var ok_rect := ok.get_global_rect()
                ok_rect.position += Vector2(dlg.position)
                _check(ok_rect.position.y >= dialog_rect.position.y - 1.0 \
                                and ok_rect.end.y <= dialog_rect.end.y + 1.0,
                        "%s: OK inside dialog (ok=%s dialog=%s)" % [name, str(ok_rect), str(dialog_rect)])
        await _capture(name, expected)


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_work5_20261216")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        ui.call("_dev_fresh_profile")
        GameState.skip_tutorial()
        var generator: GeneratorService = GameState.get_generator_service("workshop_box")
        generator._rng.seed = 5052026
        for _i in range(6):
                GameState.try_use_generator("workshop_box")
        await _frames(8)
        var initial := _board_metrics()
        await _capture("01_main_before_hint", Vector2i(720, 1280))
        ui.call("show_item_info", "sewing_01")
        await _frames(6)
        _check_board_same(initial, "normal hint preserves board")
        await _capture("02_normal_item_hint", Vector2i(720, 1280))
        ui.call("close_item_info")
        await _frames(6)
        _check_board_same(initial, "close hint preserves board")
        await _capture("03_main_after_hint", Vector2i(720, 1280))

        ui.call("show_item_info", "sewing_06", "Дизайнерский зайчик станет украшением обновлённой комнаты")
        await _frames(6)
        _check_board_same(initial, "final hint preserves board")
        var level_hint: Label = ui.get("item_info_level_hint")
        _check(level_hint.is_visible_in_tree() and level_hint.text == "Максимальный уровень. Подходит для заказа.",
                "complete final-level line")
        await _capture("04_rabbit_hint_complete", Vector2i(720, 1280))
        ui.call("close_item_info")

        ui.show_room(true)
        await _frames(8)
        var requirement: String = (ui.get("room_screen").get("requirement_label") as Label).text
        var reason: String = (ui.get("room_screen").get("reason_label") as Label).text
        _check(requirement.find("story_") == -1 and reason.find("story_") == -1,
                "workshop has no technical order ids")
        _check(requirement.find("Марта") != -1 and requirement.find("Лоскутная заготовка") != -1,
                "workshop shows character and item")
        await _capture("05_workshop_readable_order", Vector2i(720, 1280))
        ui.show_room(false)

        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved == 2:
                        break
                if GameState.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        GameState.move_board_item_to_inventory(i)
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(8)
        await _capture("06_inventory", Vector2i(720, 1280))
        ui.toggle_inventory(false)
        await _frames(6)

        var before_settings := _board_metrics()
        ui.call("_open_settings")
        await _settings_capture("07_settings_720x1280", Vector2i(720, 1280))
        _check_board_same(before_settings, "settings preserve board")
        var dlg := _settings_dialog()
        if dlg != null:
                dlg.close_requested.emit()
        await _frames(5)

        root.size = Vector2i(1920, 1080)
        await _frames(10)
        ui.call("_open_settings")
        await _settings_capture("08_settings_wide_1920x1080", Vector2i(1920, 1080))
        var report := {"checks": checks, "failures": failures, "count": checks.size(), "measurements": measurements}
        var file := FileAccess.open("res://graphics_verification/work5_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK5_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
