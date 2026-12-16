extends SceneTree

const OUT := "res://graphics_verification/work5_1_screenshots"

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
                printerr("WORK5_1_QA_FAIL: " + label)
        else:
                print("WORK5_1_QA_OK: " + label)


func _inside(inner: Rect2, outer: Rect2, eps := 1.0) -> bool:
        return inner.position.x >= outer.position.x - eps and inner.position.y >= outer.position.y - eps \
                        and inner.end.x <= outer.end.x + eps and inner.end.y <= outer.end.y + eps


func _rect_data(rect: Rect2) -> Array:
        return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _capture(name: String, expected: Vector2i) -> void:
        await create_timer(0.25).timeout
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


func _board_equal(a: Dictionary, b: Dictionary) -> bool:
        return (a.position as Vector2).distance_to(b.position) <= 1.0 \
                        and (a.size as Vector2).distance_to(b.size) <= 1.0 \
                        and (a.scale as Vector2).distance_to(b.scale) <= 0.001


func _check_board_same(before: Dictionary, tag: String) -> void:
        _check(_board_equal(before, _board_metrics()), tag)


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
        var card := dlg.find_child("SettingsCard", true, false) as Control
        var title := dlg.find_child("SettingsTitle", true, false) as Label
        var close := dlg.find_child("SettingsCloseButton", true, false) as Button
        var header := dlg.find_child("SettingsHeader", true, false) as Control
        var ok := dlg.find_child("SettingsOkButton", true, false) as Button
        var card_rect := _dialog_control_rect(dlg, card)
        var title_rect := _dialog_control_rect(dlg, title)
        var close_rect := _dialog_control_rect(dlg, close)
        var header_rect := _dialog_control_rect(dlg, header)
        var ok_rect := _dialog_control_rect(dlg, ok)
        measurements[tag] = {
                "dialog": _rect_data(dialog_rect), "card": _rect_data(card_rect), "header": _rect_data(header_rect),
                "title": _rect_data(title_rect), "close": _rect_data(close_rect), "ok": _rect_data(ok_rect),
        }
        _check(_inside(card_rect, dialog_rect) and dialog_rect.end.y - card_rect.end.y <= 12.0,
                tag + ": card and compact border fill dialog")
        _check(dlg.size.x >= 540 and dlg.size.x <= 600 and dlg.size.y >= 300 and dlg.size.y <= 700,
                tag + ": compact dialog")
        _check(_inside(title_rect, dialog_rect) and _inside(title_rect, header_rect),
                tag + ": title inside dialog and header")
        _check(_inside(close_rect, dialog_rect) and _inside(close_rect, header_rect),
                tag + ": close inside dialog and header")
        _check(close_rect.size.x >= 48 and close_rect.size.y >= 48, tag + ": close touch area")
        _check(not title_rect.intersects(close_rect), tag + ": close does not overlap title")
        _check(absf(title_rect.get_center().y - header_rect.get_center().y) <= 1.0,
                tag + ": title vertically centered")
        _check(title.get_theme_color("font_color") == AppTheme.COLOR_TEXT_ON_ACCENT,
                tag + ": title contrast")
        _check(ok_rect.size.y >= 48 and _inside(ok_rect, dialog_rect), tag + ": OK fully inside")


func _settings_capture(name: String, expected: Vector2i) -> void:
        await _check_settings(name)
        await _capture(name, expected)


func _check_item_geometry(tag: String) -> void:
        var panel := ui.get("item_info_panel") as Control
        var chain := ui.get("item_info_chain") as Control
        var nav := ui.get("bottom_nav") as Control
        var panel_rect := panel.get_global_rect()
        var chain_rect := chain.get_global_rect()
        var nav_rect := nav.get_global_rect()
        var levels: Array = []
        var level_count := 0
        for slot in chain.get_children():
                if not slot is VBoxContainer:
                        continue
                for child in slot.get_children():
                        if child is Label and String((child as Label).text).begins_with("ур."):
                                level_count += 1
                                var rect := (child as Control).get_global_rect()
                                levels.append(_rect_data(rect))
                                _check(_inside(rect, chain_rect) and _inside(rect, panel_rect),
                                        "%s: level %d inside chain and panel" % [tag, level_count])
                                _check(not rect.intersects(nav_rect), "%s: level %d clear of navigation" % [tag, level_count])
        measurements[tag] = {
                "panel": _rect_data(panel_rect), "chain": _rect_data(chain_rect),
                "navigation": _rect_data(nav_rect), "levels": levels,
        }
        _check(_inside(chain_rect, panel_rect), tag + ": chain inside panel")
        _check(not chain_rect.intersects(nav_rect), tag + ": chain clear of navigation")
        _check(level_count == 6, tag + ": six visible level labels")
        _check(absf((ui.get("info_area") as Control).size.y - 224.0) <= 1.0,
                tag + ": InfoArea remains 224 px")
        for control in [ui.get("item_info_title"), ui.get("item_info_description"),
                        ui.get("item_info_source"), panel.find_child("CloseItemInfo", true, false)]:
                _check(_inside((control as Control).get_global_rect(), panel_rect),
                        tag + ": content inside panel: " + (control as Control).name)
        var hint := ui.get("item_info_level_hint") as Control
        if hint.is_visible_in_tree():
                _check(_inside(hint.get_global_rect(), panel_rect), tag + ": maximum-level line inside panel")


func _close_settings() -> void:
        var dlg := _settings_dialog()
        if dlg != null:
                dlg.close_requested.emit()
        await _frames(4)


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_work5_1_20261216")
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
        ui.call("show_item_info", "packing_01")
        await _frames(6)
        _check_board_same(initial, "normal hint preserves board")
        _check_item_geometry("normal_hint")
        await _capture("02_normal_item_hint", Vector2i(720, 1280))
        ui.call("close_item_info")
        await _frames(6)
        _check_board_same(initial, "close hint preserves board")
        await _capture("03_main_after_hint", Vector2i(720, 1280))

        for item_id in ["sewing_06", "packing_06", "wood_06", "baking_06"]:
                ui.call("show_item_info", item_id, "Длинная реплика не должна выталкивать цепочку за панель")
                await _frames(6)
                _check_board_same(initial, String(item_id) + " preserves board")
                _check_item_geometry(String(item_id))
                var description := ui.get("item_info_description") as Label
                _check(description.get_line_count() == 1, String(item_id) + ": one-line description")
                var screenshot: String = "04_rabbit_hint_complete" if item_id == "sewing_06" else {
                        "packing_06": "05_packing_final", "wood_06": "06_wood_final", "baking_06": "07_baking_final",
                }[item_id]
                await _capture(screenshot, Vector2i(720, 1280))
        var rabbit_chain: Rect2 = (ui.get("item_info_chain") as Control).get_global_rect()
        ui.call("show_item_info", "sewing_03", "Описание обычного предмета занимает две строки и оставляет цепочку видимой")
        await _frames(5)
        _check_item_geometry("two_line_hint")
        ui.call("show_item_info", "sewing_06")
        await _frames(5)
        _check_item_geometry("rabbit_reopened")
        _check(rabbit_chain == (ui.get("item_info_chain") as Control).get_global_rect(),
                "repeated hints do not accumulate offsets")
        ui.call("_open_settings")
        await _settings_capture("09_settings_720x1280", Vector2i(720, 1280))
        _check_board_same(initial, "settings preserve board")
        await _close_settings()
        ui.call("close_item_info")

        ui.toggle_inventory(true)
        await _frames(4)
        ui.toggle_inventory(false)
        await _frames(4)
        ui.call("_open_settings")
        await _check_settings("settings_after_inventory")
        await _close_settings()
        GameState.set_cloud_provider(MockCloudSaveProvider.new())
        var ads := MockAdsProvider.new()
        ads.overlay_enabled = false
        ads.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        GameState.set_ads_provider(ads)
        ui.call("_open_settings")
        await _check_settings("settings_available_services")
        await _close_settings()
        GameState.set_ads_provider(NullAdsProvider.new())
        GameState.set_cloud_provider(NullCloudSaveProvider.new())

        ui.show_room(true)
        await _frames(8)
        var room: Control = ui.get("room_screen")
        var requirement := room.get("requirement_label") as Label
        var reason := room.get("reason_label") as Label
        _check(requirement.text.count("Сначала выполните заказ:") == 1 and reason.text.is_empty(),
                "workshop has one blocking requirement")
        _check(requirement.text.find("story_") == -1 and requirement.text.find("Требуется заказ:") == -1,
                "workshop has no id or duplicate requirement")
        _check(_inside(requirement.get_global_rect(), (room.get("card") as Control).get_global_rect()) \
                        and not requirement.get_global_rect().intersects((room.get("repair_button") as Control).get_global_rect()),
                "workshop text does not overlap repair button")
        await _capture("08_workshop_single_requirement", Vector2i(720, 1280))
        ui.call("_open_settings")
        await _check_settings("settings_from_workshop")
        await _close_settings()
        ui.show_room(false)
        await _frames(5)

        root.size = Vector2i(1920, 1080)
        await _frames(10)
        ui.call("show_item_info", "sewing_06")
        await _frames(5)
        _check_item_geometry("wide_rabbit")
        ui.call("_open_settings")
        await _settings_capture("10_settings_wide_1920x1080", Vector2i(1920, 1080))
        var report := {"checks": checks, "failures": failures, "count": checks.size(), "measurements": measurements}
        var file := FileAccess.open("res://graphics_verification/work5_1_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK5_1_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
