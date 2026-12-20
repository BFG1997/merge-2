extends "res://tests/test_work6.gd"


func _run_work6() -> void:
        await super()
        await _run_work7()


func _run_work7() -> void:
        _header("UI Polish 1: единая тема и базовые компоненты")
        _test_work7_theme_contract()
        await _test_work7_ui_contract()


func _test_work7_theme_contract() -> void:
        _current = "work7_theme_contract"
        check(AppTheme.COLOR_BG.to_html(false) == "f4ebdd" and AppTheme.COLOR_PANEL.to_html(false) == "fff8eb",
                "кремовый фон и светлая панель соответствуют палитре")
        check(AppTheme.COLOR_TEXT.to_html(false) == "4a372c" and AppTheme.COLOR_TEXT_SOFT.to_html(false) == "70584a",
                "основной и вторичный текст тёмно-коричневые")
        check(AppTheme.COLOR_ACCENT.to_html(false) == "c87555" and AppTheme.COLOR_SAGE.to_html(false) == "829873",
                "терракотовый и шалфейный соответствуют палитре")
        for variant in ["primary", "secondary", "destructive"]:
                var button := Button.new()
                button.size = Vector2(180, 60)
                AppTheme.apply_button(button, variant)
                var normal := button.get_theme_stylebox("normal") as StyleBoxFlat
                var hover := button.get_theme_stylebox("hover") as StyleBoxFlat
                var pressed := button.get_theme_stylebox("pressed") as StyleBoxFlat
                var disabled := button.get_theme_stylebox("disabled") as StyleBoxFlat
                var focus := button.get_theme_stylebox("focus") as StyleBoxFlat
                check(normal.corner_radius_top_left == AppTheme.BUTTON_RADIUS \
                                and normal.border_width_top == AppTheme.BORDER_WIDTH,
                        variant + ": согласованные радиус и контур")
                check(normal.bg_color != pressed.bg_color and normal.bg_color != hover.bg_color,
                        variant + ": hover и pressed различимы")
                check(disabled.bg_color == AppTheme.COLOR_DISABLED \
                                and button.get_theme_color("font_disabled_color") == AppTheme.COLOR_TEXT_SOFT,
                        variant + ": disabled приглушён и читаем")
                check(focus.border_color == AppTheme.COLOR_SAGE and focus.bg_color.a == 0.0,
                        variant + ": focus использует шалфейный контур")
                check(button.size == Vector2(180, 60), variant + ": стили не меняют внешний размер")
                AppTheme.set_button_selected(button, true)
                var selected := button.get_theme_stylebox("normal") as StyleBoxFlat
                check(selected.bg_color == AppTheme.COLOR_SAGE_LIGHT and selected.border_color == AppTheme.COLOR_SAGE,
                        variant + ": selected имеет шалфейные фон и контур")
                check(button.size == Vector2(180, 60), variant + ": selected не меняет размер")
                button.free()
        var label := Label.new()
        AppTheme.apply_label(label, "numeric", 20)
        check(label.get_theme_font("font") == AppTheme.bold_font() and label.get_theme_font_size("font_size") == 20,
                "числовой стиль заметен и сохраняет исходный размер")
        AppTheme.apply_label(label, "secondary")
        check(label.get_theme_color("font_color") == AppTheme.COLOR_TEXT_SOFT \
                        and label.get_theme_font_size("font_size") == AppTheme.FONT_SECONDARY,
                "вторичная типографика централизована")
        label.free()
        for variant in ["light", "card", "modal"]:
                var style := AppTheme.panel_style(variant)
                check(style.bg_color == AppTheme.COLOR_PANEL and style.border_color == AppTheme.COLOR_PANEL_BORDER,
                        variant + ": светлая панель с мягким контуром")
                if variant != "light":
                        check(style.shadow_color.a > 0.0 and style.shadow_size <= 5 and style.shadow_offset.y <= 3.0,
                                variant + ": лёгкая короткая тень")
        for side in [24, 36, 40, 44, 52]:
                var texture := AppTheme.icon_with_size("icon_star", side)
                check(texture != null and texture.get_size() == Vector2(side, side),
                        "иконка звезды подготовлена в размере %d" % side)


func _test_work7_ui_contract() -> void:
        _current = "work7_ui_contract"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        var initial := _snapshot(ui)
        var first_nav: Button = ui.get("bottom_buttons")[0]
        var selected := first_nav.get_theme_stylebox("normal") as StyleBoxFlat
        check(selected.bg_color == AppTheme.COLOR_SAGE_LIGHT and selected.border_color == AppTheme.COLOR_SAGE,
                "нижняя навигация использует общий selected")
        ui.call("show_item_info", "sewing_06")
        await _frames(4)
        _check_snapshot(initial, _snapshot(ui), "UI Polish hint")
        check((ui.get("item_info_level_hint") as Label).get_theme_font_size("font_size") >= 20,
                "подсказка сохраняет читаемый текст")
        ui.call("close_item_info")
        ui.call("_open_settings")
        await _frames(7)
        var dlg := _find_settings(ui)
        _check_settings_dialog(dlg, ui, "UI Polish menu")
        _check_snapshot(initial, _snapshot(ui), "UI Polish settings")
        if dlg != null:
                var card := dlg.find_child("SettingsCard", true, false) as PanelContainer
                var panel_style := card.get_theme_stylebox("panel") as StyleBoxFlat
                check(panel_style.bg_color == AppTheme.COLOR_PANEL \
                                and panel_style.border_color == AppTheme.COLOR_PANEL_BORDER \
                                and panel_style.border_width_top == AppTheme.BORDER_WIDTH,
                        "меню использует светлую модальную панель без тёмной системной рамки")
                var backdrop := dlg.find_child("SettingsBackdrop", true, false) as PanelContainer
                check(dlg.transparent_bg and dlg.get_theme_stylebox("panel") is StyleBoxEmpty \
                                and dlg.get_theme_stylebox("embedded_border") is StyleBoxEmpty \
                                and dlg.get_theme_stylebox("embedded_unfocused_border") is StyleBoxEmpty \
                                and (backdrop.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == AppTheme.COLOR_PANEL,
                        "системная рамка заменена собственным светлым фоном")
                var reset := dlg.find_child("ResetMenuItem", true, false) as Button
                check((reset.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == AppTheme.COLOR_DANGER,
                        "сброс использует приглушённый destructive")
                dlg.close_requested.emit()
                await _frames(3)
        ui.show_room(true)
        await _frames(4)
        var room: Control = ui.get("room_screen")
        var stars_label := room.get("stars_label") as Label
        var repair := room.get("repair_button") as Button
        check(stars_label.text.find("★") == -1 and repair.text.find("★") == -1,
                "в мастерской нет текстовых символов звезды")
        var counter := room.find_child("StarsCounter", true, false)
        var star_icon := counter.find_children("*", "TextureRect", true, false)[0] as TextureRect
        check(star_icon.texture != null and star_icon.texture.get_size() == Vector2(36, 36),
                "счётчик мастерской использует игровую иконку звезды")
        check(repair.icon != null and repair.icon.get_size() == Vector2(32, 32),
                "кнопка ремонта использует игровую иконку звезды размером 32 px")
        ui.show_room(false)
        await _frames(3)
        ui.toggle_inventory(true)
        await _frames(4)
        var inventory: Control = ui.get("inventory_panel")
        inventory.call("set_selected", 0)
        var slot: Button = inventory.get("slot_buttons")[0]
        check((slot.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == AppTheme.COLOR_SAGE_LIGHT,
                "выбранный слот инвентаря использует шалфейный selected")
        ui.toggle_inventory(false)
        await _frames(3)
        _check_snapshot(initial, _snapshot(ui), "UI Polish inventory close")
        ui.show_daily(true)
        await _frames(4)
        var daily: Control = ui.get("daily_screen")
        var daily_panel := daily.find_child("DailyPanel", true, false) as PanelContainer
        check((daily_panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == AppTheme.COLOR_PANEL,
                "ежедневная награда использует общую светлую панель")
        var back := daily.find_child("BackButton", true, false) as Button
        check((back.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == AppTheme.COLOR_PANEL,
                "вторичная кнопка использует общий стиль")
        ui.show_daily(false)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
