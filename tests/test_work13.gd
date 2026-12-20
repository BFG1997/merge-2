extends "res://tests/test_work12.gd"


func _run_work12() -> void:
        await super()
        await _run_work13()


func _run_work13() -> void:
        _header("Work 12.1: читаемость иконок и оптическое центрирование")
        await _test_work13_icons_and_chain()
        await _test_work13_close_buttons()
        await _test_work13_large_hud()


func _work13_used_rect(texture: Texture2D) -> Rect2:
        if texture == null:
                return Rect2()
        var image := texture.get_image()
        if image == null or image.is_empty():
                return Rect2()
        return Rect2(image.get_used_rect())


func _work13_clipped_rect(control: Control) -> Rect2:
        var result := control.get_global_rect()
        var ancestor := control.get_parent()
        while ancestor != null:
                if ancestor is Control and (ancestor as Control).clip_contents:
                        result = result.intersection((ancestor as Control).get_global_rect())
                ancestor = ancestor.get_parent()
        return result


func _work13_item_visible_rect(view: ItemView) -> Rect2:
        if view.texture == null:
                return Rect2()
        var display_texture := AppTheme.trimmed_texture(view.texture) if view.trim_transparent else view.texture
        var texture_size := display_texture.get_size()
        if texture_size.x <= 0.0 or texture_size.y <= 0.0:
                return Rect2()
        var box := Rect2(Vector2(2.0, 2.0), view.size - Vector2(4.0, 4.0))
        var factor := minf(box.size.x / texture_size.x, box.size.y / texture_size.y)
        var drawn_size := texture_size * factor
        var drawn := Rect2(box.get_center() - drawn_size * 0.5, drawn_size)
        var used := _work13_used_rect(display_texture)
        return Rect2(view.global_position + drawn.position + used.position * factor, used.size * factor)


func _work13_texture_visible_rect(view: TextureRect) -> Rect2:
        if view.texture == null:
                return Rect2()
        var texture_size := view.texture.get_size()
        if texture_size.x <= 0.0 or texture_size.y <= 0.0:
                return Rect2()
        var factor := minf(view.size.x / texture_size.x, view.size.y / texture_size.y)
        var drawn_size := texture_size * factor
        var drawn := Rect2(view.global_position + (view.size - drawn_size) * 0.5, drawn_size)
        var used := _work13_used_rect(view.texture)
        return Rect2(drawn.position + used.position * factor, used.size * factor)


func _work13_check_icon_visible(view: TextureRect, minimum: float, maximum: float, tag: String) -> void:
        check(view != null and view.is_visible_in_tree(), tag + ": TextureRect существует и видим")
        if view == null:
                return
        check(absf(view.size.x - view.size.y) <= 0.5, tag + ": квадратная область")
        check(view.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED,
                tag + ": KEEP_ASPECT_CENTERED")
        var visible := _work13_texture_visible_rect(view)
        var longest := maxf(visible.size.x, visible.size.y)
        check(longest >= minimum and longest <= maximum,
                "%s: фактический видимый размер %.1f в диапазоне %.0f–%.0f" % [tag, longest, minimum, maximum])
        check(_rect_inside(visible, view.get_global_rect()), tag + ": видимые пиксели не обрезаны")
        check(_rect_inside(visible, _work13_clipped_rect(view)), tag + ": clipping предков не скрывает иконку")
        check(visible.get_center().distance_to(view.get_global_rect().get_center()) <= 1.0,
                tag + ": видимое содержимое оптически центрировано")


func _work13_check_chain(ui: Control, tag: String) -> void:
        var chain := ui.get("item_info_chain") as HBoxContainer
        var panel := ui.get("item_info_panel") as Control
        var slots: Array = []
        var arrows: Array = []
        for child in chain.get_children():
                if child is VBoxContainer:
                        slots.append(child)
                elif child is Label:
                        arrows.append(child)
        check(slots.size() == 6 and arrows.size() == 5, tag + ": шесть равных шагов и пять стрелок")
        if slots.size() != 6 or arrows.size() != 5:
                return
        var widths: Array = []
        var views: Array = []
        for i in range(slots.size()):
                var slot := slots[i] as VBoxContainer
                var view: ItemView = null
                var level: Label = null
                for child in slot.get_children():
                        if child is ItemView:
                                view = child
                        elif child is Label and String((child as Label).text).begins_with("ур."):
                                level = child
                check(view != null and level != null, "%s: шаг %d содержит иконку и свою подпись" % [tag, i + 1])
                if view == null or level == null:
                        continue
                views.append(view)
                widths.append(slot.size.x)
                var visible := _work13_item_visible_rect(view)
                var longest := maxf(visible.size.x, visible.size.y)
                check(longest >= 50.0 and longest <= 54.5,
                        "%s: предмет %d имеет видимый размер %.1f (цель 50–54)" % [tag, i + 1, longest])
                check(_rect_inside(visible, slot.get_global_rect()),
                        "%s: видимые границы предмета %d внутри шага" % [tag, i + 1])
                check(_rect_inside(visible, _work13_clipped_rect(view)),
                        "%s: clipping предков не скрывает предмет %d" % [tag, i + 1])
                check(absf(visible.get_center().x - slot.get_global_rect().get_center().x) <= 1.0,
                        "%s: предмет %d центрирован в шаге" % [tag, i + 1])
                check(absf(level.get_global_rect().get_center().x - visible.get_center().x) <= 1.0,
                        "%s: подпись %d принадлежит своей иконке" % [tag, i + 1])
                check(level.text == "ур. %d" % (i + 1), "%s: корректный уровень %d" % [tag, i + 1])
        if views.size() == 6:
                for i in range(5):
                        var arrow := arrows[i] as Label
                        var left := (views[i] as ItemView).get_global_rect()
                        var right := (views[i + 1] as ItemView).get_global_rect()
                        var arrow_rect := arrow.get_global_rect()
                        check(arrow_rect.position.x >= left.end.x - 0.5 and arrow_rect.end.x <= right.position.x + 0.5,
                                "%s: стрелка %d находится между предметами" % [tag, i + 1])
                        check(absf(arrow_rect.get_center().y - left.get_center().y) <= 1.0,
                                "%s: стрелка %d выровнена по центру иконок" % [tag, i + 1])
        check(widths.all(func(width: float) -> bool: return absf(width - float(widths[0])) <= 0.5),
                tag + ": все шаги имеют одинаковую фактическую ширину")
        check(_rect_inside((slots[0] as Control).get_global_rect(), panel.get_global_rect()) \
                        and _rect_inside((slots[5] as Control).get_global_rect(), panel.get_global_rect()),
                tag + ": крайние шаги не прижаты и не обрезаны")


func _test_work13_icons_and_chain() -> void:
        _current = "work13_icons_chain"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        var initial := _snapshot(ui)
        for window_size in [Vector2i(720, 1280), Vector2i(540, 960)]:
                _tree.root.content_scale_size = Vector2i(720, 1280)
                _tree.root.size = window_size
                await _frames(8)
                var tag := "work13 %dx%d" % [window_size.x, window_size.y]
                for cycle in range(5):
                        ui.show_item_info("sewing_06")
                        await _frames(4)
                        _work13_check_chain(ui, "%s cycle %d" % [tag, cycle + 1])
                        _check_snapshot(initial, _snapshot(ui), "%s chain cycle %d" % [tag, cycle + 1])
                        ui.close_item_info()
                        await _frames(4)
                for card in ui.get("order_cards"):
                        for slot in card._req_slots:
                                var view := slot.view as ItemView
                                var longest := maxf(_work13_item_visible_rect(view).size.x,
                                        _work13_item_visible_rect(view).size.y)
                                check(longest >= 48.0 and longest <= 52.5,
                                        "%s: требуемый предмет имеет видимый размер %.1f" % [tag, longest])
                        for child in card.reward_row.get_children():
                                if child is TextureRect and child.visible:
                                        _work13_check_icon_visible(child, 23.5, 28.5, tag + ": награда")
                        var give_size := (card.give_button.icon as Texture2D).get_size()
                        var give_used := _work13_used_rect(card.give_button.icon)
                        check(maxf(give_used.size.x, give_used.size.y) >= 23.5 \
                                        and maxf(give_used.size.x, give_used.size.y) <= 28.5 \
                                        and give_size.x >= 23.5,
                                tag + ": иконка действия имеет видимый размер 24–28")
                var neutral: Dictionary = ui.get("neutral_generator_panels")
                for generator_id in neutral:
                        var panel := neutral[generator_id] as PanelContainer
                        var icon := panel.find_child("Icon", true, false) as TextureRect
                        check(icon != null, tag + ": генератор использует единый компонент иконки")
                        if icon != null:
                                _work13_check_icon_visible(icon, 40.0, 44.5, tag + ": генератор")
        _check_snapshot(initial, _snapshot(ui), "work13 icons final geometry")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _work13_check_close(button: Button, tag: String) -> void:
        check(button != null, tag + ": кнопка существует")
        if button == null:
                return
        check(button.size.x >= 52.0 and button.size.y >= 48.0, tag + ": hit area не уменьшена")
        check(absf(button.size.x - 64.0) <= 0.5 and absf(button.size.y - 56.0) <= 0.5,
                tag + ": единый размер 64×56")
        var icon := button.find_child("Icon", true, false) as TextureRect
        check(icon != null and button.icon == null,
                tag + ": общий компонент рисует крестик отдельно от фона")
        if icon == null:
                return
        _work13_check_icon_visible(icon, 39.5, 40.5, tag + ": крестик")
        var normal := _work13_texture_visible_rect(icon)
        button.button_pressed = true
        await _frames(2)
        var pressed := _work13_texture_visible_rect(icon)
        check(normal.get_center().distance_to(pressed.get_center()) <= 0.01,
                tag + ": pressed не сдвигает крестик")
        button.button_pressed = false


func _test_work13_close_buttons() -> void:
        _current = "work13_close_buttons"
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
                var tag := "work13 close %dx%d" % [window_size.x, window_size.y]
                ui.show_item_info("sewing_06")
                await _frames(4)
                await _work13_check_close(ui.find_child("CloseItemInfo", true, false) as Button, tag + ": InfoArea")
                ui.close_item_info()
                ui.toggle_inventory(true)
                await _frames(4)
                await _work13_check_close(ui.get("inventory_panel").close_button, tag + ": инвентарь")
                ui.toggle_inventory(false)
                ui.show_daily(true)
                await _frames(4)
                await _work13_check_close(ui.get("daily_screen").find_child("CloseButton", true, false) as Button,
                        tag + ": ежедневная награда")
                ui.show_daily(false)
                ui.call("_open_settings")
                await _frames(8)
                var dialog := _find_settings(ui)
                if dialog != null:
                        await _work13_check_close(dialog.find_child("SettingsCloseButton", true, false) as Button,
                                tag + ": меню")
                        dialog.close_requested.emit()
                        await _frames(3)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work13_large_hud() -> void:
        _current = "work13_large_hud"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        var hud = ui.get("hud")
        var initial := _snapshot(ui)
        var scenarios := [
                {"name": "ordinary", "level": 1, "xp": 1529, "coins": 6555, "stars": 6, "unit": ""},
                {"name": "large xp", "level": 1, "xp": 987654321, "coins": 100, "stars": 2, "unit": "млн"},
                {"name": "large coins", "level": 1, "xp": 10, "coins": 999999999, "stars": 2, "unit": "млрд"},
                {"name": "large stars", "level": 1, "xp": 10, "coins": 100, "stars": 999999, "unit": "млн"},
                {"name": "all maximum", "level": 1, "xp": 987654321, "coins": 999999999, "stars": 999999, "unit": "млрд"},
        ]
        for scenario in scenarios:
                gs.player.level = int(scenario.level)
                gs.player.xp = int(scenario.xp)
                gs.player.coins = int(scenario.coins)
                gs.player.stars = int(scenario.stars)
                gs.player.changed.emit()
                for window_size in [Vector2i(720, 1280), Vector2i(540, 960)]:
                        _tree.root.content_scale_size = Vector2i(720, 1280)
                        _tree.root.size = window_size
                        await _frames(8)
                        var tag := "work13 %s HUD %dx%d" % [scenario.name, window_size.x, window_size.y]
                        check(_rect_inside(hud.stats_row.get_global_rect(),
                                        (ui.get("safe_area") as Control).get_global_rect()),
                                tag + ": вся строка внутри safe area")
                        for icon in hud.stat_icons:
                                check((icon as TextureRect).is_visible_in_tree(), tag + ": иконка не скрыта")
                                _work13_check_icon_visible(icon, 35.5, 52.5, tag + ": HUD")
                        for label in [hud.level_label, hud.xp_label, hud.stars_label, hud.coins_label]:
                                check((label as Label).is_visible_in_tree(), tag + ": подпись не скрыта")
                                check(_rect_inside((label as Label).get_global_rect(), hud.stats_row.get_global_rect()),
                                        tag + ": подпись и значение полностью видимы")
                                check((label as Label).get_theme_font_size("font_size") == 26,
                                        tag + ": шрифт не уменьшен")
                        if String(scenario.unit) != "":
                                check(String(hud.xp_label.text).find("млн") != -1 \
                                                or String(hud.coins_label.text).find(String(scenario.unit)) != -1 \
                                                or String(hud.stars_label.text).find("млн") != -1,
                                        tag + ": большое значение компактно форматируется только в UI")
                        else:
                                check(hud.coins_label.text == "Монеты 6555" and hud.xp_label.text == "Опыт 1529",
                                        tag + ": обычные значения остаются полными")
                        _check_snapshot(initial, _snapshot(ui), tag + ": геометрия")
                check(gs.player.level == int(scenario.level) and gs.player.xp == int(scenario.xp) \
                                and gs.player.coins == int(scenario.coins) and gs.player.stars == int(scenario.stars),
                        String(scenario.name) + ": фактические значения модели не округлены")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
