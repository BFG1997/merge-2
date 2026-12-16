extends "res://tests/test_work4.gd"


func _run_work4() -> void:
        await super()
        await _run_work5()


func _run_work5() -> void:
        _header("work5: финальные ресурсные контракты")
        _test_work5_visual_resources()
        _header("work5: меню, тексты и подсказки")
        await _test_work5_settings_and_texts()


func _test_work5_visual_resources() -> void:
        _current = "work5_visual_resources"
        for name in ["board", "workshop", "inventory", "orders", "daily", "settings", "coin", "star", "experience", "repair", "decor", "rewarded", "cloud_save", "back", "close", "confirmed"]:
                var texture := AppTheme.icon("icon_" + name)
                check(texture != null and texture.get_size() == Vector2(256, 256) \
                                and texture.get_image().detect_alpha(),
                        "UI icon %s: 256×256 PNG с alpha" % name)
        for generator_id in ["workshop_box", "pantry"]:
                var def: GeneratorDefinition = _registry().get_generator(generator_id)
                for path in [def.sprite_path, def.sprite_ready_path, def.sprite_empty_path]:
                        var texture := SpriteLoader.load_sprite(path)
                        check(texture != null and texture.get_size() == Vector2(1024, 1024) \
                                        and texture.get_image().detect_alpha(),
                                "генератор %s: %s загружен с alpha" % [generator_id, path])
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        var decor_id := DecorDefinition.make_id(slot, variant)
                        var texture := SpriteLoader.load_sprite(RoomLayers.texture_path(decor_id))
                        check(texture != null and texture.get_size() == Vector2(1440, 1440) \
                                        and texture.get_image().detect_alpha(),
                                "декор %s: 1440×1440 PNG с alpha" % decor_id)


func _find_settings(ui: Control) -> AcceptDialog:
        for child in ui.get_children():
                if child is AcceptDialog and (child as AcceptDialog).visible:
                        return child as AcceptDialog
        return null


func _settings_control_rect(dlg: AcceptDialog, control: Control) -> Rect2:
        var rect := control.get_global_rect()
        rect.position += Vector2(dlg.position)
        return rect


func _check_settings_dialog(dlg: AcceptDialog, ui: Control, tag: String) -> void:
        check(dlg != null, tag + ": меню открыто")
        if dlg == null:
                return
        check(dlg.title == Loc.t("settings.title"), tag + ": видимый заголовок задан")
        check(dlg.size.x >= 540 and dlg.size.x <= 600, tag + ": ширина меню %d" % dlg.size.x)
        check(dlg.size.y >= 300 and dlg.size.y <= 700, tag + ": компактная высота меню %d" % dlg.size.y)
        check(dlg.get_theme_icon("close") == AppTheme.icon_with_size("icon_close", 40),
                tag + ": используется игровая иконка закрытия 40×40")
        check(dlg.get_theme_constant("title_height") >= 48, tag + ": область заголовка и закрытия >= 48")
        var ok := dlg.find_child("SettingsOkButton", true, false) as Button
        check(ok.size.y >= 48.0, tag + ": OK имеет нормальную высоту")
        check(_rect_inside(ok.get_global_rect(), _visible_rect(ui)), tag + ": OK полностью видима")
        var dialog_rect := Rect2(Vector2(dlg.position), Vector2(dlg.size))
        var ok_rect := _settings_control_rect(dlg, ok)
        check(_rect_inside(ok_rect, dialog_rect, 1.0), tag + ": OK не выходит за рамку диалога")
        var card := dlg.find_child("SettingsCard", true, false) as Control
        var title := dlg.find_child("SettingsTitle", true, false) as Label
        var close := dlg.find_child("SettingsCloseButton", true, false) as Button
        var header := dlg.find_child("SettingsHeader", true, false) as Control
        check(card != null and _rect_inside(_settings_control_rect(dlg, card), dialog_rect, 1.0) \
                        and dialog_rect.end.y - _settings_control_rect(dlg, card).end.y <= 12.0,
                tag + ": карточка и компактная рамка занимают весь диалог")
        check(title != null and close != null and header != null, tag + ": собственная верхняя панель существует")
        if title != null and close != null and header != null:
                var title_rect := _settings_control_rect(dlg, title)
                var close_rect := _settings_control_rect(dlg, close)
                var header_rect := _settings_control_rect(dlg, header)
                check(_rect_inside(title_rect, dialog_rect, 1.0), tag + ": заголовок полностью внутри диалога")
                check(_rect_inside(close_rect, dialog_rect, 1.0), tag + ": крестик полностью внутри диалога")
                check(_rect_inside(title_rect, header_rect, 1.0) and _rect_inside(close_rect, header_rect, 1.0),
                        tag + ": заголовок и крестик внутри верхней панели")
                check(close_rect.size.x >= 48.0 and close_rect.size.y >= 48.0,
                        tag + ": область закрытия не меньше 48×48")
                check(not title_rect.intersects(close_rect), tag + ": крестик не перекрывает заголовок")
                check(absf(title_rect.get_center().y - header_rect.get_center().y) <= 1.0,
                        tag + ": заголовок оптически центрирован по высоте")
                check(title.get_theme_color("font_color") == AppTheme.COLOR_TEXT_ON_ACCENT,
                        tag + ": контрастный цвет заголовка")
        var buttons: Array[Button] = []
        for name in ["DailyMenuItem", "RewardedAdsMenuItem", "CloudMenuItem"]:
                var button := dlg.find_child(name, true, false) as Button
                check(button != null, tag + ": кнопка " + name + " существует")
                if button != null:
                        buttons.append(button)
        var reset := dlg.find_child("ResetMenuItem", true, false) as Button
        if reset == null:
                var vb := dlg.get_child(0)
                reset = _find_button_by_text(vb, Loc.t("settings.reset"))
        if reset != null:
                buttons.append(reset)
        for button in buttons:
                check(absf(button.size.y - 56.0) <= 1.0, tag + ": стабильная высота кнопки " + button.name)
                check(_rect_inside(button.get_global_rect(), _visible_rect(ui)), tag + ": кнопка видима полностью")
        for i in range(1, buttons.size()):
                check(absf(buttons[0].size.x - buttons[i].size.x) <= 1.0, tag + ": равная ширина кнопок %d" % i)
        check(bool(dlg.get("exclusive")), tag + ": модальное меню блокирует поле")


func _find_button_by_text(node: Node, text: String) -> Button:
        if node is Button and (node as Button).text == text:
                return node as Button
        for child in node.get_children():
                var found := _find_button_by_text(child, text)
                if found != null:
                        return found
        return null


func _test_work5_settings_and_texts() -> void:
        _current = "work5_settings_and_texts"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        var initial := _snapshot(ui)
        ui.call("_open_settings")
        await _frames(6)
        var dlg := _find_settings(ui)
        _check_settings_dialog(dlg, ui, "portrait settings")
        _check_snapshot(initial, _snapshot(ui), "settings open")
        if dlg != null:
                (dlg.find_child("SettingsOkButton", true, false) as Button).pressed.emit()
                await _frames(4)
                check(_find_settings(ui) == null, "меню закрывается кнопкой OK")
        _check_snapshot(initial, _snapshot(ui), "settings OK close")

        ui.call("_open_settings")
        await _frames(4)
        dlg = _find_settings(ui)
        if dlg != null:
                dlg.close_requested.emit()
                await _frames(3)
                check(_find_settings(ui) == null, "меню закрывается игровым крестиком")
        ui.call("_open_settings")
        await _frames(4)
        dlg = _find_settings(ui)
        ui.call("_handle_back_request")
        await _frames(4)
        check(_find_settings(ui) == null and String(ui.get("last_back_action")) == "dialog",
                "меню закрывается системной кнопкой BACK")
        _check_snapshot(initial, _snapshot(ui), "settings repeated close")

        _tree.root.content_scale_size = Vector2i(720, 1280)
        _tree.root.size = Vector2i(1920, 1080)
        await _frames(8)
        var wide_before := _snapshot(ui)
        ui.call("_open_settings")
        await _frames(6)
        dlg = _find_settings(ui)
        _check_settings_dialog(dlg, ui, "wide settings")
        _check_snapshot(wide_before, _snapshot(ui), "wide settings open")
        if dlg != null:
                dlg.close_requested.emit()
        await _frames(4)
        _tree.root.size = Vector2i(720, 1280)
        await _frames(8)
        var portrait_restored := _snapshot(ui)

        ui.call("show_item_info", "sewing_06", "Дизайнерский зайчик станет украшением обновлённой комнаты")
        await _frames(4)
        var level_hint: Label = ui.get("item_info_level_hint")
        check(level_hint.is_visible_in_tree(), "финальная служебная строка видима")
        check(level_hint.text == "Максимальный уровень. Подходит для заказа.",
                "финальная строка закончена и полезна")
        check(level_hint.text.find("…") == -1 and level_hint.text.find("...") == -1,
                "нет обрывания «Максимальный...»")
        check((ui.get("item_info_source") as Label).text == "Источник: Ящик мастерской.",
                "источник финального предмета не обрезан")
        _check_snapshot(portrait_restored, _snapshot(ui), "final hint fixed geometry")
        ui.call("close_item_info")
        ui.call("show_item_info", "sewing_01")
        await _frames(3)
        check(not level_hint.is_visible_in_tree(), "обычный предмет не показывает строку максимума")
        _check_snapshot(portrait_restored, _snapshot(ui), "normal hint fixed geometry")
        ui.call("close_item_info")

        var room: Control = ui.get("room_screen")
        for repair in gs.registry.repairs_in_order():
                var order: OrderDefinition = gs.registry.get_order(repair.required_order_id)
                var requirement: String = room.call("_requirement_text", repair)
                var reason: String = room.call("_reason_text", "required_order_incomplete", repair)
                check(requirement.find("story_") == -1 and reason.find("story_") == -1,
                        "%s: требование и блокировка без технического id" % repair.id)
                check(requirement.find(order.character_name) != -1,
                        "%s: показано имя заказчика" % repair.id)
                for req in order.get_requirements():
                        var item: ItemDefinition = gs.registry.get_item(String(req.get("item_id", "")))
                        check(requirement.find(item.display_name) != -1,
                                "%s: показан предмет %s" % [repair.id, item.display_name])
        var unknown := RepairDefinition.new()
        unknown.required_order_id = "story_999"
        check(String(room.call("_requirement_text", unknown)).find("story_999") == -1 \
                        and String(room.call("_reason_text", "required_order_incomplete", unknown)).find("story_999") == -1,
                "неизвестный заказ также не выводит сырой id")
        check(Loc.t("tutorial.repair.need_orders").find("story_") == -1,
                "обучение не содержит технический id")

        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
