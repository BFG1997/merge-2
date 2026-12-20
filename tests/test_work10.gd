extends "res://tests/test_work9.gd"

const WORK10_INFO_MIN := 64.0
const WORK10_INFO_MAX := 72.0
const WORK10_NAV_GAP := 4.0


func _run_work9() -> void:
        await super()
        await _run_work10()


func _run_work10() -> void:
        _header("UI Polish 2.1: полные строки и clipping подсказки")
        await _test_work10_text_layout()
        await _test_work10_resize_while_open()


func _work10_clipped_rect(control: Control) -> Rect2:
        var visible := control.get_global_rect()
        var ancestor := control.get_parent()
        while ancestor != null:
                if ancestor is Control and (ancestor as Control).clip_contents:
                        visible = visible.intersection((ancestor as Control).get_global_rect())
                ancestor = ancestor.get_parent()
        return visible


func _work10_check_container(control: Control, tag: String) -> void:
        var minimum := control.get_combined_minimum_size()
        check(control.size.x + 0.5 >= minimum.x and control.size.y + 0.5 >= minimum.y,
                tag + ": минимум контейнера %.1fx%.1f помещается в %.1fx%.1f" % [minimum.x, minimum.y, control.size.x, control.size.y])
        var visible := _work10_clipped_rect(control)
        check(visible.size.x + 0.5 >= minimum.x and visible.size.y + 0.5 >= minimum.y,
                tag + ": clipping предков сохраняет минимальный прямоугольник содержимого")


func _work10_check_text(label: Label, tag: String) -> void:
        check(label.is_visible_in_tree(), tag + ": текстовый элемент видим")
        var minimum := label.get_combined_minimum_size()
        check(label.size.x + 0.5 >= minimum.x and label.size.y + 0.5 >= minimum.y,
                tag + ": combined minimum %.1fx%.1f помещается в Label %.1fx%.1f" % [minimum.x, minimum.y, label.size.x, label.size.y])
        var font := label.get_theme_font("font")
        var font_size := label.get_theme_font_size("font_size")
        var lines := maxi(label.get_line_count(), 1)
        var line_height := font.get_height(font_size)
        var required_height := line_height * lines + label.get_theme_constant("line_spacing") * (lines - 1)
        check(label.size.y + 0.5 >= required_height,
                tag + ": высота %.1f вмещает %d строк шрифтом %d (нужно %.1f)" % [label.size.y, lines, font_size, required_height])
        check(label.get_visible_line_count() == label.get_line_count(),
                tag + ": видимы все строки (%d/%d)" % [label.get_visible_line_count(), label.get_line_count()])
        check(label.max_lines_visible < 0 or label.max_lines_visible >= label.get_line_count(),
                tag + ": max_lines_visible не скрывает строки")
        var visible := _work10_clipped_rect(label)
        var required_size := Vector2(minimum.x, maxf(minimum.y, required_height))
        check(visible.size.x + 0.5 >= required_size.x and visible.size.y + 0.5 >= required_size.y,
                tag + ": clipping-предки оставляют %.1fx%.1f из %.1fx%.1f" % [visible.size.x, visible.size.y, required_size.x, required_size.y])


func _work10_check_hint(ui: Control, item_id: String, quote: String, tag: String) -> void:
        ui.show_item_info(item_id, quote)
        await _frames(5)
        var info := ui.get("info_area") as Control
        var panel := ui.get("item_info_panel") as Control
        var chain := ui.get("item_info_chain") as Control
        var nav := ui.get("bottom_nav") as Control
        check(info.size.y >= WORK10_INFO_MIN and info.size.y <= WORK10_INFO_MAX,
                tag + ": компактная InfoArea %.1f px в диапазоне 64–72" % info.size.y)
        check(_rect_inside(panel.get_global_rect(), (ui.get("safe_area") as Control).get_global_rect()),
                tag + ": всплывающая панель целиком внутри safe area")
        _work10_check_container(panel, tag + ": ItemInfoPanel")
        _work10_check_container(chain, tag + ": цепочка")
        for key in ["item_info_title", "item_info_description", "item_info_source"]:
                _work10_check_text(ui.get(key) as Label, tag + ": " + key)
        var maximum := ui.get("item_info_level_hint") as Label
        if maximum.is_visible_in_tree():
                _work10_check_text(maximum, tag + ": максимальный уровень")
        var level_count := 0
        for slot in chain.get_children():
                if not slot is VBoxContainer:
                        continue
                _work10_check_container(slot as Control, tag + ": слот уровня %d" % (level_count + 1))
                for child in slot.get_children():
                        var control := child as Control
                        var visible := _work10_clipped_rect(control)
                        check(_rect_inside(visible, control.get_global_rect()) \
                                        and _rect_inside(control.get_global_rect(), panel.get_global_rect()),
                                tag + ": содержимое уровня %d не обрезано панелью" % (level_count + 1))
                        if child is ItemView:
                                _work10_check_container(control, tag + ": иконка уровня %d" % (level_count + 1))
                        elif child is Label and String((child as Label).text).begins_with("ур."):
                                level_count += 1
                                var label := child as Label
                                _work10_check_text(label, tag + ": подпись ур. %d" % level_count)
                                check(label.get_theme_font_size("font_size") >= AppTheme.FONT_LEVEL,
                                        tag + ": шрифт подписи ур. %d не уменьшен" % level_count)
                                check(nav.get_global_rect().position.y - label.get_global_rect().end.y >= WORK10_NAV_GAP,
                                        tag + ": подпись ур. %d выше навигации с запасом" % level_count)
        check(level_count == 6, tag + ": проверены все шесть подписей уровней")
        check(_rect_inside(chain.get_global_rect(), panel.get_global_rect()) \
                        and not chain.get_global_rect().intersects(nav.get_global_rect()),
                tag + ": цепочка не пересекается с навигацией")


func _test_work10_text_layout() -> void:
        _current = "work10_text_layout"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        _tree.root.content_scale_size = Vector2i(720, 1280)
        var variants: Array[Dictionary] = [
                {"item": "sewing_02", "quote": "", "name": "обычный предмет"},
                {"item": "sewing_06", "quote": "", "name": "финальный предмет"},
                {"item": "wood_01", "quote": "", "name": "длинное название"},
                {"item": "sewing_03", "quote": "Художественное описание обычного предмета специально занимает две строки панели", "name": "две строки описания"},
        ]
        for window_size in [Vector2i(720, 1280), Vector2i(600, 1000), Vector2i(540, 960)]:
                _tree.root.size = window_size
                await _frames(8)
                var size_tag := "%dx%d" % [window_size.x, window_size.y]
                _work9_check_board(ui, size_tag)
                var initial := _snapshot(ui)
                for variant in variants:
                        var tag := "%s / %s" % [size_tag, String(variant.name)]
                        await _work10_check_hint(ui, String(variant.item), String(variant.quote), tag)
                        _check_snapshot(initial, _snapshot(ui), "work10 " + tag)
                        if String(variant.name) == "две строки описания":
                                check((ui.get("item_info_description") as Label).get_line_count() >= 2,
                                        tag + ": описание действительно занимает две строки")
                        ui.close_item_info()
                        await _frames(4)
                        _check_snapshot(initial, _snapshot(ui), "work10 " + tag + " / neutral")
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work10_resize_while_open() -> void:
        _current = "work10_resize_while_open"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        _tree.root.content_scale_size = Vector2i(720, 1280)
        _tree.root.size = Vector2i(720, 1280)
        await _frames(8)
        var initial := _snapshot(ui)
        await _work10_check_hint(ui, "sewing_06", "", "resize / исходный 720x1280")
        _check_snapshot(initial, _snapshot(ui), "work10 resize initial hint")
        for window_size in [Vector2i(600, 1000), Vector2i(540, 960), Vector2i(720, 1280)]:
                _tree.root.size = window_size
                await _frames(8)
                await _work10_check_hint(ui, "sewing_06", "", "resize / открытая подсказка %dx%d" % [window_size.x, window_size.y])
                _work9_check_board(ui, "work10 resize %dx%d" % [window_size.x, window_size.y])
        ui.close_item_info()
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
