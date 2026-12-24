extends "res://tests/test_work13.gd"

const WORK14_MIN_GAP := 8.0


func _run_work13() -> void:
        await super()
        await _run_work14()


func _run_work14() -> void:
        _header("Work 13.1: раздельные области иконки и текста кнопок")
        await _test_work14_dynamic_text()
        await _test_work14_buttons()


func _work14_icon_rect(button: Button) -> Rect2:
        if button.icon == null:
                return Rect2()
        var texture := button.icon as Texture2D
        var texture_size := texture.get_size()
        var max_width := float(button.get_theme_constant("icon_max_width"))
        var factor := 1.0
        if max_width > 0.0 and texture_size.x > max_width:
                factor = max_width / texture_size.x
        var drawn_size := texture_size * factor
        var style := button.get_theme_stylebox("disabled" if button.disabled else "normal")
        var x := button.global_position.x + (button.size.x - drawn_size.x) * 0.5
        if button.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT:
                x = button.global_position.x + style.get_margin(SIDE_LEFT)
        elif button.icon_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
                x = button.global_position.x + button.size.x - style.get_margin(SIDE_RIGHT) - drawn_size.x
        var full := Rect2(Vector2(x, button.global_position.y + (button.size.y - drawn_size.y) * 0.5), drawn_size)
        var image := texture.get_image()
        if image == null or image.is_empty():
                return full
        var used := Rect2(image.get_used_rect())
        return Rect2(full.position + used.position * factor, used.size * factor)


func _work14_text_rect(button: Button) -> Rect2:
        var font := button.get_theme_font("font")
        var font_size := button.get_theme_font_size("font_size")
        var text_size := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
        var style := button.get_theme_stylebox("disabled" if button.disabled else "normal")
        var left := style.get_margin(SIDE_LEFT)
        var right := style.get_margin(SIDE_RIGHT)
        var available := button.size.x - left - right
        var x := button.global_position.x + left
        if button.icon != null and button.icon_alignment != HORIZONTAL_ALIGNMENT_CENTER:
                # Godot reserves the texture rectangle, including transparent side padding.
                # The visible edge is still measured from the non-transparent pixels.
                var icon_width := float(button.icon.get_width())
                var limit := button.get_theme_constant("icon_max_width")
                if limit > 0:
                        icon_width = minf(icon_width, limit)
                var reserved := icon_width + button.get_theme_constant("h_separation")
                if button.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT:
                        x += reserved
                available -= reserved
        match button.alignment:
                HORIZONTAL_ALIGNMENT_CENTER:
                        x += (available - text_size.x) * 0.5
                HORIZONTAL_ALIGNMENT_RIGHT:
                        x += available - text_size.x
        return Rect2(Vector2(x, button.global_position.y + (button.size.y - font.get_height(font_size)) * 0.5),
                Vector2(text_size.x, font.get_height(font_size)))


func _work14_check_state(button: Button, tag: String) -> void:
        check(button != null and button.is_visible_in_tree(), tag + ": кнопка видима")
        if button == null:
                return
        check(button.icon != null and not button.text.is_empty(), tag + ": есть иконка и текст")
        if button.icon == null or button.text.is_empty():
                return
        var button_rect := button.get_global_rect()
        var icon := _work14_icon_rect(button)
        var text := _work14_text_rect(button)
        var gap := text.position.x - icon.end.x
        check(button.icon_alignment != HORIZONTAL_ALIGNMENT_CENTER,
                tag + ": иконка не является центрированным слоем поверх текста")
        check(not icon.intersects(text) and gap + 0.01 >= WORK14_MIN_GAP,
                "%s: видимая иконка и глифы разделены (интервал %.2f px)" % [tag, gap])
        check(_rect_inside(icon, button_rect), tag + ": видимая иконка полностью внутри кнопки")
        check(_rect_inside(text, button_rect), tag + ": фактическая область текста полностью внутри кнопки")
        var font := button.get_theme_font("font")
        var font_size := button.get_theme_font_size("font_size")
        var required := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
        check(text.size.x + 0.01 >= required.x and text.size.y + 0.01 >= required.y,
                tag + ": текст измерен полностью и не обрезан")


func _work14_check_button(button: Button, tag: String) -> void:
        if button == null:
                check(false, tag + ": кнопка существует")
                return
        var initial_size := button.size
        var initial_global := button.get_global_rect()
        var initial_disabled := button.disabled
        var initial_pressed := button.button_pressed
        button.disabled = false
        button.button_pressed = false
        await _frames(2)
        await _work14_check_state(button, tag + " normal")
        button.button_pressed = true
        await _frames(2)
        await _work14_check_state(button, tag + " pressed")
        check(button.size.distance_to(initial_size) <= 0.01 \
                        and button.get_global_rect().position.distance_to(initial_global.position) <= 0.01,
                tag + ": pressed сохраняет размер и hit area")
        button.button_pressed = false
        button.disabled = true
        await _frames(2)
        await _work14_check_state(button, tag + " disabled")
        check(button.size.distance_to(initial_size) <= 0.01 \
                        and button.get_global_rect().position.distance_to(initial_global.position) <= 0.01,
                tag + ": disabled сохраняет размер и hit area")
        button.disabled = initial_disabled
        button.button_pressed = initial_pressed
        await _frames(2)


func _work14_check_nav(button: Button, tag: String) -> void:
        var icon := button.find_child("Icon", true, false) as TextureRect
        var label := button.find_child("Text", true, false) as Label
        check(icon != null and label != null, tag + ": нижняя навигация имеет отдельные Control")
        if icon == null or label == null:
                return
        var icon_rect := _work13_texture_visible_rect(icon)
        var font := label.get_theme_font("font")
        var font_size := label.get_theme_font_size("font_size")
        var text_size := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
        var text_rect := Rect2(label.global_position + Vector2((label.size.x - text_size.x) * 0.5,
                (label.size.y - font.get_height(font_size)) * 0.5), Vector2(text_size.x, font.get_height(font_size)))
        check(not icon_rect.intersects(text_rect), tag + ": иконка и фактические глифы не пересекаются")
        check(text_rect.position.y - icon_rect.end.y >= 1.0, tag + ": вертикальный визуальный интервал сохранён")
        check(_rect_inside(icon_rect, button.get_global_rect()) and _rect_inside(text_rect, button.get_global_rect()),
                tag + ": иконка и текст полностью внутри кнопки")


func _test_work14_dynamic_text() -> void:
        _current = "work14_dynamic_text"
        var button := Button.new()
        button.theme = AppTheme.make_default()
        AppTheme.configure_button(button, "icon_star", "", 32)
        button.text = Loc.t("room.repair_button") % 1
        button.custom_minimum_size = Vector2(660.0, 60.0)
        _tree.root.add_child(button)
        button.size = Vector2(660.0, 60.0)
        await _frames(3)
        await _work14_check_button(button, "work14 поздний текст")
        _tree.root.remove_child(button)
        button.free()


func _test_work14_buttons() -> void:
        _current = "work14_all_buttons"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        for window_size in [Vector2i(720, 1280), Vector2i(540, 960)]:
                _tree.root.content_scale_size = Vector2i(720, 1280)
                _tree.root.size = window_size
                await _frames(8)
                var tag := "work14 %dx%d" % [window_size.x, window_size.y]
                var hud = ui.get("hud")
                await _work14_check_button(hud.settings_button, tag + " field menu")
                ui.get("bottom_buttons")[2].pressed.emit()
                await _frames(5)
                for button in [hud.workshop_button, hud.inventory_button, hud.settings_button]:
                        await _work14_check_button(button, tag + " HUD " + String((button as Button).text))
                hud.inventory_button.pressed.emit()
                await _frames(5)
                for i in range(ui.get("bottom_buttons").size()):
                        var nav: Button = ui.get("bottom_buttons")[i]
                        await _work14_check_nav(nav, "%s nav %d normal" % [tag, i])
                        nav.button_pressed = true
                        await _frames(2)
                        await _work14_check_nav(nav, "%s nav %d pressed" % [tag, i])
                        nav.button_pressed = false
                for card in ui.get("order_cards"):
                        await _work14_check_button(card.give_button, tag + " заказ disabled")
                _work9_place(gs, "sewing_02")
                await _frames(4)
                await _work14_check_button(ui.get("order_cards")[0].give_button, tag + " заказ ready")

                ui.call("_open_settings")
                await _frames(8)
                var dialog := _find_settings(ui)
                if dialog != null:
                        for node_name in ["DailyMenuItem", "RewardedAdsMenuItem", "CloudMenuItem"]:
                                await _work14_check_button(dialog.find_child(node_name, true, false) as Button,
                                        tag + " меню " + node_name)
                        dialog.close_requested.emit()
                        await _frames(3)
                _stage9_mock(MockAdsProvider.SCENARIO_REWARDED_SUCCESS)
                ui.call("_open_settings")
                await _frames(8)
                dialog = _find_settings(ui)
                if dialog != null:
                        await _work14_check_button(dialog.find_child("RewardedAdsMenuItem", true, false) as Button,
                                tag + " меню реклама доступна")
                        dialog.close_requested.emit()
                        await _frames(3)

                ui.show_daily(true)
                await _frames(5)
                var daily = ui.get("daily_screen")
                await _work14_check_button(daily.claim_button, tag + " ежедневная награда доступна")
                await _work14_check_button(daily.find_child("BackButton", true, false) as Button,
                        tag + " ежедневная награда назад")
                gs.claim_daily_reward()
                await _frames(5)
                await _work14_check_button(daily.claim_button, tag + " ежедневная награда получена")
                ui.show_daily(false)

                ui._dev_complete_story_orders(3)
                ui.show_room(true)
                await _frames(6)
                var room = ui.get("room_screen")
                await _work14_check_button(room.back_button, tag + " комната назад")
                await _work14_check_button(room.repair_button, tag + " ремонт доступен")
                var repair_size: Vector2 = room.repair_button.size
                var repair_icon := _work14_icon_rect(room.repair_button)
                check(maxf(repair_icon.size.x, repair_icon.size.y) >= 28.0 \
                                and maxf(repair_icon.size.x, repair_icon.size.y) <= 32.5,
                        tag + ": звезда ремонта сохраняет обновлённый размер 28–32 px")
                gs.player.stars = 0
                gs.player.changed.emit()
                room.refresh()
                await _frames(4)
                await _work14_check_button(room.repair_button, tag + " ремонт недоступен")
                check(room.repair_button.size.distance_to(repair_size) <= 0.01,
                        tag + ": доступность не меняет геометрию ремонта")
                ui.show_room(false)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
