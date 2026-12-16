extends SceneTree

const OUT := "res://graphics_verification/work7_screenshots"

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
                printerr("WORK7_QA_FAIL: " + label)
        else:
                print("WORK7_QA_OK: " + label)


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
        _check((before.position as Vector2).distance_to(board.position) <= 1.0 \
                        and (before.size as Vector2).distance_to(board.size) <= 1.0 \
                        and (before.scale as Vector2).distance_to(board.scale) <= 0.001, tag)


func _settings_dialog() -> AcceptDialog:
        for child in ui.get_children():
                if child is AcceptDialog and child.visible:
                        return child as AcceptDialog
        return null


func _dialog_control_rect(dlg: AcceptDialog, control: Control) -> Rect2:
        var rect := control.get_global_rect()
        rect.position += Vector2(dlg.position)
        return rect


func _check_settings(tag: String) -> void:
        await _frames(8)
        var dlg := _settings_dialog()
        _check(dlg != null, tag + ": dialog exists")
        if dlg == null:
                return
        var dialog_rect := Rect2(Vector2(dlg.position), Vector2(dlg.size))
        var title := dlg.find_child("SettingsTitle", true, false) as Control
        var close := dlg.find_child("SettingsCloseButton", true, false) as Control
        var ok := dlg.find_child("SettingsOkButton", true, false) as Control
        var title_rect := _dialog_control_rect(dlg, title)
        var close_rect := _dialog_control_rect(dlg, close)
        var ok_rect := _dialog_control_rect(dlg, ok)
        measurements[tag] = {"dialog": dialog_rect, "title": title_rect, "close": close_rect, "ok": ok_rect}
        _check(title_rect.position.x >= dialog_rect.position.x and title_rect.end.x <= dialog_rect.end.x \
                        and title_rect.position.y >= dialog_rect.position.y and title_rect.end.y <= dialog_rect.end.y,
                tag + ": title inside")
        _check(close_rect.position.x >= dialog_rect.position.x and close_rect.end.x <= dialog_rect.end.x \
                        and close_rect.position.y >= dialog_rect.position.y and close_rect.end.y <= dialog_rect.end.y \
                        and close_rect.size.x >= 48 and close_rect.size.y >= 48,
                tag + ": close inside and touch-sized")
        _check(not title_rect.intersects(close_rect), tag + ": title and close do not overlap")
        _check(ok_rect.end.y <= dialog_rect.end.y and ok_rect.size.y >= 48, tag + ": OK visible")
        var card := dlg.find_child("SettingsCard", true, false) as PanelContainer
        var backdrop := dlg.find_child("SettingsBackdrop", true, false) as PanelContainer
        measurements[tag]["card"] = _dialog_control_rect(dlg, card)
        measurements[tag]["backdrop"] = _dialog_control_rect(dlg, backdrop)
        var style := card.get_theme_stylebox("panel") as StyleBoxFlat
        _check(style.bg_color == AppTheme.COLOR_PANEL and style.border_color == AppTheme.COLOR_PANEL_BORDER \
                        and style.border_width_top == 2 and style.shadow_size <= 5,
                tag + ": light modal card with soft outline and shadow")


func _close_settings() -> void:
        var dlg := _settings_dialog()
        if dlg != null:
                dlg.close_requested.emit()
        await _frames(4)


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_work7_20261216")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        ui.call("_dev_fresh_profile")
        GameState.skip_tutorial()
        var generator: GeneratorService = GameState.get_generator_service("workshop_box")
        generator._rng.seed = 7072026
        for _i in range(6):
                GameState.try_use_generator("workshop_box")
        await _frames(8)
        var initial := _board_metrics()
        await _capture("01_main_no_hint")
        ui.call("show_item_info", "sewing_06")
        await _frames(6)
        _check_board_same(initial, "hint preserves board")
        var panel := (ui.get("item_info_panel") as Control).get_global_rect()
        var chain := (ui.get("item_info_chain") as Control).get_global_rect()
        var nav := (ui.get("bottom_nav") as Control).get_global_rect()
        _check(chain.position.y >= panel.position.y and chain.end.y <= panel.end.y and not chain.intersects(nav),
                "complete chain inside hint panel")
        await _capture("02_main_hint")
        ui.call("close_item_info")
        await _frames(4)
        _check_board_same(initial, "closing hint preserves board")

        ui.show_room(true)
        await _frames(6)
        var room: Control = ui.get("room_screen")
        var repair := room.get("repair_button") as Button
        _check((room.get("stars_label") as Label).text.find("★") == -1 and repair.text.find("★") == -1 \
                        and repair.icon != null and repair.icon.get_size() == Vector2(36, 36),
                "workshop uses resource star icons")
        await _capture("03_workshop")
        ui.show_room(false)
        await _frames(4)

        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved == 2:
                        break
                if GameState.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        GameState.move_board_item_to_inventory(i)
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(6)
        await _capture("04_inventory")
        ui.toggle_inventory(false)
        await _frames(4)
        _check_board_same(initial, "inventory preserves board")

        ui.call("_open_settings")
        await _check_settings("settings_portrait")
        _check_board_same(initial, "settings preserve board")
        await _capture("05_settings_720x1280")
        await _close_settings()
        ui.show_daily(true)
        await _frames(6)
        var daily := ui.get("daily_screen") as Control
        var daily_panel := daily.find_child("DailyPanel", true, false) as PanelContainer
        _check((daily_panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == AppTheme.COLOR_PANEL,
                "daily reward uses shared panel")
        await _capture("07_daily_reward")
        ui.show_daily(false)
        await _frames(4)

        root.size = Vector2i(1920, 1080)
        await _frames(10)
        ui.call("_open_settings")
        await _check_settings("settings_wide")
        await _capture("06_settings_wide_1920x1080", Vector2i(1920, 1080))
        var report := {"checks": checks, "failures": failures, "count": checks.size(), "measurements": measurements}
        var file := FileAccess.open("res://graphics_verification/work7_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK7_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
