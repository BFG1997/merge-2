extends SceneTree

const OUT := "res://graphics_verification/work15_screenshots"
const PROFILE_DIR := "graphics_qa_work15_20261217"
const FIRST_REPORT := "res://graphics_verification/work15_e2e_first.json"
const EXPECTED_REPORT := "res://graphics_verification/work15_restart_expected.json"
const FINAL_REPORT := "res://graphics_verification/work15_runtime_checks.json"

var gs
var ui: Control
var checks: Array = []
var failures := 0
var measurements: Dictionary = {}
var text_metrics: Dictionary = {}
var button_metrics: Dictionary = {}
var resume := false


func _initialize() -> void:
        resume = OS.get_cmdline_user_args().has("--resume")
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK15_QA_FAIL: " + label)
        else:
                print("WORK15_QA_OK: " + label)


func _capture(name: String, expected: Vector2i = Vector2i(720, 1280)) -> void:
        await create_timer(1.4).timeout
        (ui.get("toast_label") as Label).visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == expected, "screenshot " + name)


func _save_fragment(image: Image, name: String, logical_rect: Rect2, zoom: int = 3) -> void:
        var factor := Vector2(float(image.get_width()) / 720.0, float(image.get_height()) / 1280.0)
        var rect := Rect2(logical_rect.position * factor, logical_rect.size * factor)
        var pixel_rect := Rect2i(Vector2i(maxi(0, floori(rect.position.x)), maxi(0, floori(rect.position.y))),
                Vector2i(mini(image.get_width() - maxi(0, floori(rect.position.x)), ceili(rect.size.x) + 2),
                mini(image.get_height() - maxi(0, floori(rect.position.y)), ceili(rect.size.y) + 2)))
        if pixel_rect.size.x <= 0 or pixel_rect.size.y <= 0:
                _check(false, "fragment " + name + " has pixels")
                return
        var fragment := image.get_region(pixel_rect)
        fragment.resize(fragment.get_width() * zoom, fragment.get_height() * zoom, Image.INTERPOLATE_NEAREST)
        var err := fragment.save_png("%s/fragments/%s.png" % [OUT, name])
        _check(err == OK, "fragment " + name)


func _capture_fragment(source: String, name: String, logical_rect: Rect2, zoom: int = 3) -> void:
        var image := Image.load_from_file("%s/%s.png" % [OUT, source])
        _check(image != null and not image.is_empty(), "fragment source " + source)
        if image != null:
                _save_fragment(image, name, logical_rect, zoom)


func _screen_rect(control: Control) -> Rect2:
        return Rect2(control.get_screen_position(), control.size)


func _close_pixel_center(image: Image, button: Button) -> Vector2:
        var icon := button.find_child("Icon", true, false) as TextureRect
        if icon == null:
                return Vector2(-10000.0, -10000.0)
        var factor := Vector2(float(image.get_width()) / 720.0, float(image.get_height()) / 1280.0)
        var rect := Rect2(_screen_rect(icon).position * factor, icon.get_global_rect().size * factor)
        var start := Vector2i(maxi(0, floori(rect.position.x)), maxi(0, floori(rect.position.y)))
        var finish := Vector2i(mini(image.get_width(), ceili(rect.end.x)), mini(image.get_height(), ceili(rect.end.y)))
        var sum := Vector2.ZERO
        var count := 0
        for y in range(start.y, finish.y):
                for x in range(start.x, finish.x):
                        var color := image.get_pixel(x, y)
                        if color.r - color.b > 0.12 and color.g < 0.90 and color.r < 0.99:
                                sum += Vector2(float(x) + 0.5, float(y) + 0.5)
                                count += 1
        return sum / float(count) if count > 0 else Vector2(-10000.0, -10000.0)


func _check_close_pixels(button: Button, tag: String) -> void:
        _check(button != null and button.find_child("Icon", true, false) is TextureRect,
                tag + ": shared close component")
        if button == null:
                return
        await _frames(3)
        await RenderingServer.frame_post_draw
        var normal_image := root.get_texture().get_image()
        var normal := _close_pixel_center(normal_image, button)
        var factor := Vector2(float(normal_image.get_width()) / 720.0,
                float(normal_image.get_height()) / 1280.0)
        var expected: Vector2 = _screen_rect(button).get_center() * factor
        _check(normal.x > -1000.0 and normal.distance_to(expected) <= 1.05,
                "%s: visible pixel center matches button (%.3f px)" % [tag, normal.distance_to(expected)])
        button.button_pressed = true
        await _frames(3)
        await RenderingServer.frame_post_draw
        var pressed_image := root.get_texture().get_image()
        var pressed := _close_pixel_center(pressed_image, button)
        _check(pressed.x > -1000.0 and pressed.distance_to(expected) <= 1.05,
                tag + ": pressed visible pixel center matches button")
        _check(normal.distance_to(pressed) <= 0.51, tag + ": normal/pressed icon does not move")
        button.button_pressed = false
        await _frames(2)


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


func _check_text(label: Label, tag: String) -> void:
        var minimum := label.get_combined_minimum_size()
        var font := label.get_theme_font("font")
        var font_size := label.get_theme_font_size("font_size")
        var lines := maxi(label.get_line_count(), 1)
        var required_height := font.get_height(font_size) * lines \
                        + label.get_theme_constant("line_spacing") * (lines - 1)
        var visible := _clipped_rect(label)
        if not text_metrics.has(tag):
                text_metrics[tag] = []
        text_metrics[tag].append({
                "text": label.text,
                "font_size": font_size,
                "lines": label.get_line_count(),
                "visible_lines": label.get_visible_line_count(),
                "minimum": minimum,
                "size": label.size,
                "rect": label.get_global_rect(),
                "clipped_rect": visible,
        })
        _check(label.is_visible_in_tree(), tag + ": text visible")
        _check(label.size.x + 0.5 >= minimum.x and label.size.y + 0.5 >= minimum.y,
                tag + ": combined minimum fits")
        _check(label.size.y + 0.5 >= required_height, tag + ": all font lines fit")
        _check(label.get_visible_line_count() == label.get_line_count(), tag + ": all lines visible")
        _check(label.max_lines_visible < 0 or label.max_lines_visible >= label.get_line_count(),
                tag + ": max_lines_visible does not truncate")
        _check(visible.size.x + 0.5 >= minimum.x \
                        and visible.size.y + 0.5 >= maxf(minimum.y, required_height),
                tag + ": ancestor clipping preserves text")


func _board_metrics() -> Dictionary:
        var board: Control = ui.get("board_view")
        return {"position": board.global_position, "size": board.size, "scale": board.scale}


func _check_board_same(before: Dictionary, tag: String) -> void:
        var board := _board_metrics()
        _check((before.position as Vector2).distance_to(board.position) <= 0.5 \
                        and (before.size as Vector2).distance_to(board.size) <= 0.5 \
                        and (before.scale as Vector2).distance_to(board.scale) <= 0.001, tag)


func _check_hint(tag: String) -> void:
        var info := ui.get("info_area") as Control
        var panel := ui.get("item_info_panel") as Control
        var chain := ui.get("item_info_chain") as Control
        _check(absf(info.size.y - 68.0) <= 1.0, tag + ": compact generator area is 68 px")
        _check(_inside(panel.get_global_rect(), (ui.get("safe_area") as Control).get_global_rect()),
                tag + ": popup inside safe area")
        _check(not panel.get_global_rect().intersects((ui.get("bottom_nav") as Control).get_global_rect()),
                tag + ": popup clears bottom navigation")
        for key in ["item_info_title", "item_info_description", "item_info_source"]:
                _check_text(ui.get(key) as Label, tag + ": " + key)
        var level_count := 0
        for slot in chain.get_children():
                if not slot is VBoxContainer:
                        continue
                for child in slot.get_children():
                        if child is Label and String((child as Label).text).begins_with("ур."):
                                level_count += 1
                                _check_text(child as Label, tag + ": level %d" % level_count)
                        _check(_inside((child as Control).get_global_rect(), panel.get_global_rect()),
                                tag + ": chain child inside panel")
        _check(level_count == 6, tag + ": full six-item chain")
        _check_chain_icons(tag)


func _item_visible_rect(view: ItemView) -> Rect2:
        var texture := AppTheme.trimmed_texture(view.texture) if view.trim_transparent else view.texture
        if texture == null:
                return Rect2()
        var texture_size := texture.get_size()
        var available := view.size - Vector2(4.0, 4.0)
        var content := available * view.fill_ratio
        var box := Rect2((view.size - content) * 0.5, content)
        var factor := minf(box.size.x / texture_size.x, box.size.y / texture_size.y)
        var drawn_size := texture_size * factor
        var drawn := Rect2(box.get_center() - drawn_size * 0.5, drawn_size)
        var used := Rect2(texture.get_image().get_used_rect())
        return Rect2(view.global_position + drawn.position + used.position * factor, used.size * factor)


func _check_chain_icons(tag: String) -> void:
        var chain := ui.get("item_info_chain") as HBoxContainer
        var slots: Array = []
        var arrows: Array = []
        var views: Array = []
        for child in chain.get_children():
                if child is VBoxContainer:
                        slots.append(child)
                elif child is Label:
                        arrows.append(child)
        _check(slots.size() == 6 and arrows.size() == 5, tag + ": six equal steps and five arrows")
        if slots.size() != 6:
                return
        for i in range(slots.size()):
                var slot := slots[i] as VBoxContainer
                var view := slot.get_child(0) as ItemView
                var level := slot.get_child(1) as Label
                views.append(view)
                var visible := _item_visible_rect(view)
                _check(maxf(visible.size.x, visible.size.y) >= 50.0 \
                                and maxf(visible.size.x, visible.size.y) <= 54.5,
                        "%s: item %d visible size %.2f" % [tag, i + 1, maxf(visible.size.x, visible.size.y)])
                _check(absf(visible.get_center().x - slot.get_global_rect().get_center().x) <= 1.0,
                        "%s: item %d centered in step" % [tag, i + 1])
                _check(absf(level.get_global_rect().get_center().x - visible.get_center().x) <= 1.0,
                        "%s: label %d matches its item" % [tag, i + 1])
                _check(absf(slot.size.x - (slots[0] as Control).size.x) <= 0.5,
                        "%s: step %d has equal width" % [tag, i + 1])
        for i in range(arrows.size()):
                var arrow := (arrows[i] as Label).get_global_rect()
                var left := (views[i] as ItemView).get_global_rect()
                var right := (views[i + 1] as ItemView).get_global_rect()
                _check(arrow.position.x >= left.end.x - 0.5 and arrow.end.x <= right.position.x + 0.5,
                        "%s: arrow %d between items" % [tag, i + 1])
                _check(absf(arrow.get_center().y - left.get_center().y) <= 1.0,
                        "%s: arrow %d aligned to icon center" % [tag, i + 1])


func _record_layout(tag: String) -> void:
        var board = ui.get("board_view")
        var board_rect := Rect2(board.global_position, board.size * board.scale)
        var cards: Array = []
        var heights: Array = []
        for card in ui.get("order_cards"):
                if (card as Control).is_visible_in_tree():
                        cards.append({
                                "id": card.order_id,
                                "rect": (card as Control).get_global_rect(),
                                "requirements": card._req_slots.size(),
                                "ready": not card.give_button.disabled,
                        })
                        heights.append((card as Control).size.y)
                        _check(card.name_label.text in ["Марта", "Тихон"], tag + ": readable customer")
                        _check(card.avatar_image.texture != null and card.avatar_image.visible and not card.avatar_text.visible,
                                tag + ": painted portrait replaces initials")
                        _check(not card.avatar.get_global_rect().intersects(card.name_label.get_global_rect()) \
                                        and not card.avatar.get_global_rect().intersects(card.reward_row.get_global_rect()),
                                tag + ": portrait clear of name and reward")
                        _check(card.reward_row.get_child_count() >= 5, tag + ": reward icons and values present")
                        for slot in card._req_slots:
                                _check(_inside((slot.box as Control).get_global_rect(), card.req_row.get_global_rect()),
                                        tag + ": requirement fits")
                                _check(maxf(_item_visible_rect(slot.view).size.x, _item_visible_rect(slot.view).size.y) >= 48.0,
                                        tag + ": large requirement icon")
                                _check(String((slot.count as Label).text).find("/") != -1,
                                        tag + ": have/need visible")
        measurements[tag] = {
                "board": board_rect,
                "viewport": root.get_visible_rect(),
                "hud": (ui.get("hud") as Control).get_global_rect(),
                "orders": (ui.get("orders_row") as Control).get_global_rect(),
                "cards": cards,
                "info": (ui.get("info_area") as Control).get_global_rect(),
                "navigation": (ui.get("bottom_nav") as Control).get_global_rect(),
        }
        _check(cards.size() == 3, tag + ": three order cards")
        _check(heights.all(func(h: float) -> bool: return absf(h - 200.0) <= 1.0),
                tag + ": all portrait card heights are 200 px")
        _check(_inside(board_rect, root.get_visible_rect()), tag + ": board inside viewport")
        _check(board.cell_views.size() == 48, tag + ": 48 cells")
        for i in range(board.cell_views.size()):
                var cell := board.cell_views[i] as Control
                var rect := Rect2(cell.global_position, cell.size * board.scale)
                _check(_inside(rect, root.get_visible_rect()), tag + ": cell %02d visible" % i)
                _check(absf(rect.size.x - rect.size.y) <= 0.01, tag + ": cell %02d square" % i)
        for region_name in ["orders_row", "info_area", "bottom_nav", "hud"]:
                var region := ui.get(region_name) as Control
                _check(not board_rect.intersects(region.get_global_rect()), tag + ": board clear of " + region_name)
        _check(absf((ui.get("info_area") as Control).size.y - 68.0) <= 1.0,
                tag + ": compact generator area")
        _check(board_rect.size.x >= 590.0 and board_rect.size.x <= 620.0,
                tag + ": board width 590–620 px")
        _check(not (ui.get("status_label") as Label).visible,
                tag + ": no duplicate status text behind generator cards")


func _button_icon_rect(button: Button) -> Rect2:
        if button.icon == null:
                return Rect2()
        var texture := button.icon as Texture2D
        var texture_size := texture.get_size()
        var max_width := float(button.get_theme_constant("icon_max_width"))
        var factor := minf(1.0, max_width / texture_size.x) if max_width > 0.0 else 1.0
        var drawn_size := texture_size * factor
        var button_rect := _screen_rect(button)
        var style := button.get_theme_stylebox("disabled" if button.disabled else "normal")
        var x := button_rect.position.x + (button_rect.size.x - drawn_size.x) * 0.5
        if button.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT:
                x = button_rect.position.x + style.get_margin(SIDE_LEFT)
        elif button.icon_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
                x = button_rect.end.x - style.get_margin(SIDE_RIGHT) - drawn_size.x
        var full := Rect2(Vector2(x, button_rect.position.y + (button_rect.size.y - drawn_size.y) * 0.5), drawn_size)
        var image := texture.get_image()
        if image == null or image.is_empty():
                return full
        var used := Rect2(image.get_used_rect())
        return Rect2(full.position + used.position * factor, used.size * factor)


func _button_text_rect(button: Button) -> Rect2:
        var font := button.get_theme_font("font")
        var font_size := button.get_theme_font_size("font_size")
        var text_size := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
        var button_rect := _screen_rect(button)
        var style := button.get_theme_stylebox("disabled" if button.disabled else "normal")
        var left := style.get_margin(SIDE_LEFT)
        var right := style.get_margin(SIDE_RIGHT)
        var available := button_rect.size.x - left - right
        var x := button_rect.position.x + left
        if button.icon != null and button.icon_alignment != HORIZONTAL_ALIGNMENT_CENTER:
                var reserved := _button_icon_rect(button).size.x + button.get_theme_constant("h_separation")
                if button.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT:
                        x += reserved
                available -= reserved
        match button.alignment:
                HORIZONTAL_ALIGNMENT_CENTER:
                        x += (available - text_size.x) * 0.5
                HORIZONTAL_ALIGNMENT_RIGHT:
                        x += available - text_size.x
        return Rect2(Vector2(x, button_rect.position.y + (button_rect.size.y - font.get_height(font_size)) * 0.5),
                Vector2(text_size.x, font.get_height(font_size)))


func _audit_button(button: Button, tag: String) -> void:
        if button == null or not button.is_visible_in_tree() or button.icon == null or button.text.is_empty():
                return
        var original_disabled := button.disabled
        var original_pressed := button.button_pressed
        var original_rect := _screen_rect(button)
        if not button_metrics.has(tag):
                button_metrics[tag] = []
        for state in ["normal", "pressed", "disabled"]:
                button.disabled = state == "disabled"
                button.button_pressed = state == "pressed"
                await _frames(3)
                await RenderingServer.frame_post_draw
                var rendered := root.get_texture().get_image()
                var icon := _button_icon_rect(button)
                var text := _button_text_rect(button)
                var rect := _screen_rect(button)
                var gap := text.position.x - icon.end.x
                _check(rendered != null and not rendered.is_empty(), "%s %s: real frame captured" % [tag, state])
                _check(button.icon_alignment != HORIZONTAL_ALIGNMENT_CENTER,
                        "%s %s: icon is not a centered overlay" % [tag, state])
                _check(not icon.intersects(text) and gap + 0.01 >= 8.0,
                        "%s %s: visible icon/text gap %.2f px" % [tag, state, gap])
                _check(_inside(icon, rect, 0.5) and _inside(text, rect, 0.5),
                        "%s %s: icon and complete text inside hit area" % [tag, state])
                _check(rect.position.distance_to(original_rect.position) <= 0.01 \
                                and rect.size.distance_to(original_rect.size) <= 0.01,
                        "%s %s: button size and hit area unchanged" % [tag, state])
                button_metrics[tag].append({"state": state, "button": rect, "icon": icon,
                        "text": text, "gap": gap, "viewport": rendered.get_size()})
        button.disabled = original_disabled
        button.button_pressed = original_pressed
        await _frames(2)


func _audit_buttons(node: Node, tag: String) -> void:
        if node is Button:
                await _audit_button(node as Button, tag + " " + String((node as Button).text))
        for child in node.get_children():
                if child is Window and not (child as Window).visible:
                        continue
                if child is Control and not (child as Control).visible:
                        continue
                await _audit_buttons(child, tag)


func _audit_navigation(tag: String) -> void:
        var visible_icons: Array[Rect2] = []
        for i in range(ui.bottom_buttons.size()):
                var button := ui.bottom_buttons[i] as Button
                var icon := button.find_child("Icon", true, false) as TextureRect
                var label := button.find_child("Text", true, false) as Label
                _check(icon != null and label != null, "%s nav %d: separate controls" % [tag, i])
                if icon == null or label == null:
                        continue
                var texture_size := icon.texture.get_size()
                var factor := minf(icon.size.x / texture_size.x, icon.size.y / texture_size.y)
                var drawn := Rect2(icon.global_position + (icon.size - texture_size * factor) * 0.5, texture_size * factor)
                var used := Rect2(icon.texture.get_image().get_used_rect())
                var icon_rect := Rect2(drawn.position + used.position * factor, used.size * factor)
                var font := label.get_theme_font("font")
                var font_size := label.get_theme_font_size("font_size")
                var text_size := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
                var text_rect := Rect2(label.global_position + Vector2((label.size.x - text_size.x) * 0.5,
                        (label.size.y - font.get_height(font_size)) * 0.5), text_size)
                _check(not icon_rect.intersects(text_rect) and text_rect.position.y - icon_rect.end.y >= 1.0,
                        "%s nav %d: visible icon/text vertical gap" % [tag, i])
                _check(_inside(icon_rect, _screen_rect(button), 0.5) \
                                and _inside(text_rect, _screen_rect(button), 0.5),
                        "%s nav %d: content inside button" % [tag, i])
                for other in visible_icons:
                        _check(not icon_rect.intersects(other), "%s nav %d: no icon/icon overlap" % [tag, i])
                visible_icons.append(icon_rect)


func _place(item_id: String) -> int:
        var index: int = gs.board.first_empty_index()
        if index >= 0:
                gs.board.place_item(ItemInstance.new(item_id), index)
        return index


func _place_requirements(order: OrderDefinition) -> void:
        for requirement in order.get_requirements():
                var iid := String(requirement.get("item_id", ""))
                var missing: int = int(requirement.get("count", 0)) - gs.board.count_items_of(iid)
                for _i in range(maxi(missing, 0)):
                        _place(iid)


func _fulfill_first() -> void:
        var card = ui.get("order_cards")[0]
        var oid := String(card.order_id)
        _place_requirements(gs.orders.get_order(oid))
        await _frames(3)
        _check(not card.give_button.disabled, oid + ": ready before fulfill")
        card.give_button.pressed.emit()
        await _frames(5)
        _check(not gs.orders.active_window().has(oid) and gs.orders.active_window().size() == 3,
                oid + ": exactly one replacement")


func _find_two_requirements() -> bool:
        for _step in range(30):
                for card in ui.get("order_cards"):
                        if card.is_visible_in_tree() and card._req_slots.size() == 2:
                                return true
                await _fulfill_first()
        return false


func _resume_profile() -> void:
        var platform := LocalPlatformService.new("demo_local")
        platform.base_dir = "user://" + PROFILE_DIR
        platform.initialize()
        gs.platform = platform
        gs.save_service = SaveService.new(platform)
        gs.save_service.saved.connect(gs._on_saved)
        gs.cloud.notify_profile_changed()
        gs.load_game()


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        DirAccess.make_dir_recursive_absolute(OUT + "/fragments")
        gs = root.get_node("GameState")
        if resume:
                await _run_resume()
                return
        gs.use_isolated_demo_profile(PROFILE_DIR)
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(8)
        ui._dev_fresh_profile()
        await _frames(6)
        await _capture("00_tutorial")
        gs.skip_tutorial()
        await _frames(4)
        await _capture("00_story_three_portraits")
        _capture_fragment("00_story_three_portraits", "story_order_card_x4",
                (ui.order_cards[0] as Control).get_global_rect().grow(6.0), 4)
        await _capture("00_nearly_empty_board")
        for card in ui.order_cards:
                _check(card.avatar_image.texture != null and card.avatar_image.visible,
                        "story portrait " + card.order_id)
        ui._dev_complete_story_orders(30)
        await _frames(8)
        _check(gs.orders.story_finished() and gs.orders.active_window().size() == 3,
                "story complete and three repeat orders active")
        _check(gs.player.coins == 6555 and gs.player.xp == 1529,
                "story balance unchanged before repeats")
        _place("sewing_01")
        _place("sewing_01")
        _place("wood_02")
        var selected_index := _place("sewing_06")
        _record_layout("main_720x1280")
        await _audit_buttons(ui, "main 720x1280")
        await _audit_navigation("main 720x1280")
        await _capture("01_main_720x1280")
        _capture_fragment("01_main_720x1280", "hud_buttons_x3",
                (ui.get("hud").buttons_row as Control).get_global_rect().grow(6.0), 3)
        _capture_fragment("01_main_720x1280", "bottom_navigation_x3",
                (ui.get("bottom_nav") as Control).get_global_rect().grow(6.0), 3)
        _capture_fragment("01_main_720x1280", "generators_x4",
                (ui.get("info_area") as Control).get_global_rect().grow(6.0), 4)

        var initial := _board_metrics()
        ui.board_view.set_selected_cell(selected_index)
        ui.show_item_info("sewing_06")
        await _frames(8)
        _check_board_same(initial, "selected chain preserves board")
        _check(ui.board_view.selected_cell == selected_index, "selected cell index retained")
        _check(ui.board_view.selection_overlay.is_visible_in_tree(), "selection overlay visible")
        _check_hint("selected chain")
        await create_timer(0.4).timeout
        _check(ui.board_view.selection_overlay.modulate.a >= 0.99,
                "selection overlay alpha settled after delay: %.3f" % ui.board_view.selection_overlay.modulate.a)
        await _capture("02_chain_720x1280")
        var info_close := ui.find_child("CloseItemInfo", true, false) as Button
        await _check_close_pixels(info_close, "InfoArea close 720x1280")
        _capture_fragment("02_chain_720x1280", "chain_720x1280_x3",
                (ui.get("item_info_chain") as Control).get_global_rect().grow(10.0), 3)
        _capture_fragment("02_chain_720x1280", "close_info_x4", info_close.get_global_rect().grow(8.0), 4)
        for cycle in range(5):
                ui.show_item_info("sewing_06")
                await _frames(3)
                _check_board_same(initial, "hint cycle %d open" % cycle)
                ui.close_item_info()
                await _frames(3)
                _check_board_same(initial, "hint cycle %d close" % cycle)
        for chain_id in ["sewing", "wood", "packing", "baking"]:
                ui.show_item_info(chain_id + "_06")
                await _frames(4)
                _check_hint("all chains " + chain_id)
                _check_board_same(initial, "all chains preserve board " + chain_id)
        ui.close_item_info()
        await _frames(3)
        root.size = Vector2i(540, 960)
        ui.show_item_info("sewing_06")
        await _frames(10)
        _check_hint("chain 540x960")
        await _capture("03_chain_540x960", Vector2i(540, 960))
        await _check_close_pixels(info_close, "InfoArea close 540x960")
        _capture_fragment("03_chain_540x960", "chain_540x960_x4",
                (ui.get("item_info_chain") as Control).get_global_rect().grow(10.0), 4)
        root.size = Vector2i(720, 1280)
        await _frames(10)
        _check(String(ui._back_action()) == "item_info", "BACK targets popup before exit")
        ui._handle_back_request()
        await _frames(4)
        _check(not ui.item_info_panel.visible, "BACK closes popup")
        ui._on_board_cell_tapped(selected_index)
        ui._on_board_cell_tapped(selected_index)
        await _frames(3)
        _check(not ui.item_info_panel.visible, "second tap on selected item closes popup")
        ui.board_view.set_selected_cell(-1)

        var first = ui.get("order_cards")[0]
        var first_id := String(first.order_id)
        var first_order: OrderDefinition = gs.orders.get_order(first_id)
        _place_requirements(first_order)
        await _frames(5)
        _check(not first.give_button.disabled, "first repeat ready")
        _record_layout("ready_repeat")
        await _audit_buttons(ui, "ready order 720x1280")
        await _capture("04_ready_order")
        _capture_fragment("04_ready_order", "order_ready_x3", first.get_global_rect().grow(6.0), 3)
        _capture_fragment("04_ready_order", "give_ready_x4", first.give_button.get_global_rect().grow(8.0), 4)
        var coins_before: int = gs.player.coins
        var xp_before: int = gs.player.xp
        var stars_before: int = gs.player.stars
        first.give_button.pressed.emit()
        await _frames(8)
        _check(gs.player.coins == coins_before + first_order.reward_coins \
                        and gs.player.xp == xp_before + first_order.reward_xp \
                        and gs.player.stars == stars_before,
                "fulfill grants exact reward and no stars")
        await _capture("11_after_fulfill")

        var found_two := await _find_two_requirements()
        _check(found_two, "two-requirement repeat found")
        await _frames(5)
        _record_layout("two_requirements")
        await _capture("05_two_requirements")
        for card in ui.get("order_cards"):
                if card.is_visible_in_tree() and card._req_slots.size() == 2:
                        _capture_fragment("05_two_requirements", "order_two_requirements_x3",
                                (card as Control).get_global_rect().grow(6.0), 3)
                        break

        for def in gs.registry.items.values():
                _place(def.id)
        await _frames(6)
        _check(gs.board.count_items() >= 24, "filled board contains at least all 24 item definitions")
        await _capture("05b_filled_board")
        var filled_board: Control = ui.board_view
        for view in filled_board.item_views.values():
                var visible := _item_visible_rect(view)
                var ratio: float = maxf(visible.size.x, visible.size.y) / BoardModel.CELL_SIZE
                _check(ratio >= 0.72 and ratio <= 0.84,
                        "filled board visible item ratio %.3f" % ratio)
                _check(_inside(visible, (view as Control).get_global_rect()),
                        "filled board item is not clipped")
        _capture_fragment("05b_filled_board", "large_items_x4",
                Rect2(filled_board.global_position + Vector2(0.0, 0.0), Vector2(300.0, 200.0)), 4)
        root.size = Vector2i(540, 960)
        await _frames(10)
        _record_layout("compact_540x960")
        await _audit_buttons(ui, "main 540x960")
        await _audit_navigation("main 540x960")
        await _capture("12_compact_540x960", Vector2i(540, 960))
        root.size = Vector2i(720, 1280)
        await _frames(10)

        _check(gs.get_inventory_used_count() == 0, "inventory starts at 0/3")
        ui.toggle_inventory(true)
        await _frames(6)
        await _capture("13_inventory_empty")
        ui.toggle_inventory(false)
        for iid in ["sewing_01", "wood_02", "packing_01"]:
                _place(iid)
        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved < 3 and gs.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        var result: Dictionary = gs.move_board_item_to_inventory(i)
                        _check(bool(result.ok), "move to inventory %d" % moved)
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(6)
        _check(gs.get_inventory_used_count() == 3, "inventory full at 3/3")
        await _capture("06_inventory_close")
        var inventory_close := ui.get("inventory_panel").close_button as Button
        await _check_close_pixels(inventory_close, "inventory close 720x1280")
        _capture_fragment("06_inventory_close", "close_inventory_x4",
                inventory_close.get_global_rect().grow(8.0), 4)
        ui.toggle_inventory(false)
        await _frames(4)

        ui._open_settings()
        await _frames(12)
        var dialog: Window = ui._top_visible_window()
        _check(dialog != null, "settings dialog visible")
        await _capture("07_settings")
        if dialog != null:
                await _audit_buttons(dialog, "settings unavailable 720x1280")
                var daily_item := dialog.find_child("DailyMenuItem", true, false) as Button
                var cloud_item := dialog.find_child("CloudMenuItem", true, false) as Button
                var settings_buttons := daily_item.get_global_rect()
                settings_buttons = settings_buttons.merge(cloud_item.get_global_rect())
                _capture_fragment("07_settings", "settings_icon_buttons_x3", settings_buttons.grow(8.0), 3)
                var settings_close := dialog.find_child("SettingsCloseButton", true, false) as Button
                await _check_close_pixels(settings_close, "settings close 720x1280")
                _capture_fragment("07_settings", "close_settings_x4",
                        _screen_rect(settings_close).grow(8.0), 4)
                root.size = Vector2i(540, 960)
                await _frames(10)
                await _capture("07_settings_540x960", Vector2i(540, 960))
                await _audit_buttons(dialog, "settings unavailable 540x960")
                root.size = Vector2i(720, 1280)
                await _frames(10)
                dialog.close_requested.emit()
        await _frames(5)
        var ads_mock := MockAdsProvider.new()
        ads_mock.overlay_enabled = false
        ads_mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        gs.set_ads_provider(ads_mock)
        ui._open_settings()
        await _frames(10)
        dialog = ui._top_visible_window()
        _check(dialog != null, "settings with available mock ads visible")
        if dialog != null:
                await _capture("07b_settings_ads_available")
                await _audit_buttons(dialog, "settings available 720x1280")
                root.size = Vector2i(540, 960)
                await _frames(10)
                await _capture("07b_settings_ads_available_540x960", Vector2i(540, 960))
                await _audit_buttons(dialog, "settings available 540x960")
                root.size = Vector2i(720, 1280)
                await _frames(10)
                dialog.close_requested.emit()
        gs.set_ads_provider(NullAdsProvider.new())
        await _frames(5)
        ui.show_cloud(true)
        await _frames(8)
        await _capture("07c_cloud_panel")
        await _audit_buttons(ui.cloud_panel, "cloud panel 720x1280")
        ui.show_cloud(false)
        await _frames(5)

        ui.show_daily(true)
        await _frames(6)
        _check(ui.daily_screen.day_cards.size() == 7, "daily reward shows seven days")
        await _capture("08_daily_reward")
        await _audit_buttons(ui.daily_screen, "daily available 720x1280")
        var daily_claim := ui.daily_screen.claim_button as Button
        var daily_back := ui.daily_screen.find_child("BackButton", true, false) as Button
        _capture_fragment("08_daily_reward", "daily_claim_x3", daily_claim.get_global_rect().grow(8.0), 3)
        _capture_fragment("08_daily_reward", "daily_back_x3", daily_back.get_global_rect().grow(8.0), 3)
        var daily_close := ui.get("daily_screen").find_child("CloseButton", true, false) as Button
        await _check_close_pixels(daily_close, "daily close 720x1280")
        _capture_fragment("08_daily_reward", "close_daily_x4", daily_close.get_global_rect().grow(8.0), 4)
        root.size = Vector2i(540, 960)
        await _frames(10)
        await _capture("08_daily_reward_540x960", Vector2i(540, 960))
        await _audit_buttons(ui.daily_screen, "daily available 540x960")
        root.size = Vector2i(720, 1280)
        await _frames(10)
        var daily_result: Dictionary = gs.claim_daily_reward()
        _check(bool(daily_result.get("ok", false)), "daily reward claimed once for disabled render")
        await _frames(6)
        _check(ui.daily_screen.claim_button.disabled, "daily claim disabled after claim")
        await _capture("08b_daily_reward_claimed")
        await _audit_buttons(ui.daily_screen, "daily claimed 720x1280")
        _capture_fragment("08b_daily_reward_claimed", "daily_claimed_x3",
                ui.daily_screen.claim_button.get_global_rect().grow(8.0), 3)
        root.size = Vector2i(540, 960)
        await _frames(10)
        await _capture("08b_daily_reward_claimed_540x960", Vector2i(540, 960))
        await _audit_buttons(ui.daily_screen, "daily claimed 540x960")
        root.size = Vector2i(720, 1280)
        await _frames(10)
        ui.show_daily(false)
        await _frames(4)

        ui.show_room(true)
        await _frames(8)
        _check(ui.room_screen.card.visible, "workshop repair card visible")
        var repair_button := ui.room_screen.repair_button as Button
        var repair_rect := _screen_rect(repair_button)
        var room_card_rect := _screen_rect(ui.room_screen.card)
        var room_nav_rect := _screen_rect(ui.bottom_nav)
        await _capture("11_workshop_repair")
        await _audit_buttons(ui.room_screen, "repair available 720x1280")
        await _audit_navigation("repair available 720x1280")
        _check(_screen_rect(repair_button).is_equal_approx(repair_rect) \
                        and _screen_rect(ui.room_screen.card).is_equal_approx(room_card_rect) \
                        and _screen_rect(ui.bottom_nav).is_equal_approx(room_nav_rect),
                "repair normal/pressed preserve button, card and navigation geometry")
        _capture_fragment("11_workshop_repair", "repair_available_x4", repair_rect.grow(12.0), 4)
        _capture_fragment("11_workshop_repair", "repair_back_x4",
                _screen_rect(ui.room_screen.back_button).grow(8.0), 4)
        root.size = Vector2i(540, 960)
        await _frames(10)
        _check(_screen_rect(repair_button).size.distance_to(repair_rect.size) <= 0.01,
                "repair 540x960 keeps logical button size")
        await _capture("14_repair_540x960", Vector2i(540, 960))
        await _audit_buttons(ui.room_screen, "repair available 540x960")
        await _audit_navigation("repair available 540x960")
        _capture_fragment("14_repair_540x960", "repair_540x960_x5", _screen_rect(repair_button).grow(12.0), 5)
        root.size = Vector2i(720, 1280)
        await _frames(10)
        var stars_before_disabled: int = gs.player.stars
        gs.player.stars = 0
        gs.player.changed.emit()
        ui.room_screen.refresh()
        await _frames(6)
        _check(repair_button.disabled, "repair disabled state rendered")
        await _capture("14_repair_disabled")
        var disabled_card_rect := _screen_rect(ui.room_screen.card)
        var disabled_nav_rect := _screen_rect(ui.bottom_nav)
        await _audit_buttons(ui.room_screen, "repair disabled 720x1280")
        _capture_fragment("14_repair_disabled", "repair_disabled_x4", _screen_rect(repair_button).grow(12.0), 4)
        _check(_screen_rect(repair_button).size.distance_to(repair_rect.size) <= 0.01,
                "repair disabled keeps available button size and hit area")
        _check(_screen_rect(ui.room_screen.card).is_equal_approx(disabled_card_rect) \
                        and _screen_rect(ui.bottom_nav).is_equal_approx(disabled_nav_rect),
                "repair disabled states preserve surrounding panel geometry")
        gs.player.stars = stars_before_disabled
        gs.player.changed.emit()
        ui.room_screen.refresh()
        await _frames(5)
        var room_width: float = ui.room_screen.room_view.size.x
        ui._dev_perform_available_repairs()
        await _frames(8)
        _check(gs.room.is_finished(), "all existing repairs completed for decor preview")
        _check(absf(ui.room_screen.room_view.size.x - room_width) <= 0.5,
                "room preview width unchanged after repairs")
        ui.show_decor(true)
        await _frames(8)
        _check(ui.decor_screen.visible and ui.decor_screen.variant_buttons.size() == 3,
                "decor screen shows existing variants")
        await _capture("12_decor")
        await _audit_buttons(ui.decor_screen, "decor 720x1280")
        await _audit_navigation("decor 720x1280")
        _capture_fragment("12_decor", "decor_back_x4",
                _screen_rect(ui.decor_screen.back_button).grow(8.0), 4)
        root.size = Vector2i(540, 960)
        await _frames(10)
        await _capture("12_decor_540x960", Vector2i(540, 960))
        await _audit_buttons(ui.decor_screen, "decor 540x960")
        await _audit_navigation("decor 540x960")
        root.size = Vector2i(720, 1280)
        await _frames(10)
        ui.show_decor(false)
        ui.show_room(false)
        await _frames(5)

        gs.save_now()
        var expected := {
                "active": gs.orders.to_dict().repeat.active,
                "seed": gs.orders.repeat_seed,
                "next_number": gs.orders.repeat_next_number,
                "completed_count": gs.orders.repeat_completed_count(),
                "coins": gs.player.coins,
                "xp": gs.player.xp,
                "stars": gs.player.stars,
                "room_finished": gs.room.is_finished(),
                "schema": gs.SCHEMA_VERSION,
        }
        var expected_file := FileAccess.open(EXPECTED_REPORT, FileAccess.WRITE)
        expected_file.store_string(JSON.stringify(expected, "\t"))
        expected_file.close()
        var first_report := {"checks": checks, "failures": failures, "count": checks.size(),
                "expected": expected, "button_metrics": button_metrics,
                "measurements": measurements, "text_metrics": text_metrics}
        var file := FileAccess.open(FIRST_REPORT, FileAccess.WRITE)
        file.store_string(JSON.stringify(first_report, "\t"))
        file.close()
        print("WORK15_QA_FIRST: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)


func _run_resume() -> void:
        _resume_profile()
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXPECTED_REPORT))
        _check(not bool(gs.is_new_game), "isolated profile loaded after actual restart")
        _check(JSON.parse_string(JSON.stringify(gs.orders.to_dict().repeat.active)) == expected.get("active", []),
                "active repeat records identical after restart")
        _check(gs.orders.repeat_seed == int(expected.get("seed", 0)) \
                        and gs.orders.repeat_next_number == int(expected.get("next_number", 0)) \
                        and gs.orders.repeat_completed_count() == int(expected.get("completed_count", -1)),
                "repeat seed, next number and completed count survive")
        _check(gs.player.coins == int(expected.get("coins", -1)) \
                        and gs.player.xp == int(expected.get("xp", -1)) \
                        and gs.player.stars == int(expected.get("stars", -1)),
                "currencies survive without duplicate rewards")
        _check(gs.SCHEMA_VERSION == 8 and int(expected.get("schema", 0)) == 8,
                "SCHEMA_VERSION remains 8")
        _check(gs.room.is_finished() and bool(expected.get("room_finished", false)),
                "workshop and decor progress survive")
        _record_layout("after_restart")
        await _capture("10_after_restart")
        gs.player.coins = 999999999
        gs.player.xp = 987654321
        gs.player.stars = 999999
        gs.player.changed.emit()
        await _frames(8)
        _record_layout("large_hud_720x1280")
        await _capture("09_large_hud_720x1280")
        root.size = Vector2i(540, 960)
        await _frames(12)
        _record_layout("large_hud_540x960")
        var hud = ui.get("hud")
        for icon in hud.stat_icons:
                _check((icon as TextureRect).is_visible_in_tree(), "large HUD: every icon remains visible")
                _check(_inside((icon as TextureRect).get_global_rect(), hud.stats_row.get_global_rect()),
                        "large HUD: icon fully inside stats row")
        for label in [hud.level_label, hud.xp_label, hud.stars_label, hud.coins_label]:
                _check((label as Label).is_visible_in_tree(), "large HUD: every label remains visible")
                _check(_inside((label as Label).get_global_rect(), hud.stats_row.get_global_rect()),
                        "large HUD: label fully inside stats row")
                _check((label as Label).get_theme_font_size("font_size") == 26,
                        "large HUD: font is not reduced")
        _check(_inside(hud.stats_row.get_global_rect(), (ui.get("safe_area") as Control).get_global_rect()),
                "large HUD: complete stats row inside safe area")
        await _capture("09_large_hud_540x960", Vector2i(540, 960))
        _capture_fragment("09_large_hud_540x960", "hud_large_540x960_x3",
                hud.stats_row.get_global_rect().grow(6.0), 3)

        var first: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIRST_REPORT))
        var all_checks: Array = first.get("checks", [])
        all_checks.append_array(checks)
        var all_button_metrics: Dictionary = first.get("button_metrics", {})
        all_button_metrics.merge(button_metrics, true)
        var all_measurements: Dictionary = first.get("measurements", {})
        all_measurements.merge(measurements, true)
        var all_text_metrics: Dictionary = first.get("text_metrics", {})
        all_text_metrics.merge(text_metrics, true)
        var total_failures := int(first.get("failures", 0)) + failures
        var report := {
                "checks": all_checks,
                "failures": total_failures,
                "count": all_checks.size(),
                "measurements": all_measurements,
                "text_metrics": all_text_metrics,
                "button_metrics": all_button_metrics,
                "restart_verified": total_failures == 0,
        }
        var file := FileAccess.open(FINAL_REPORT, FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK15_QA_TOTAL: %d checks, %d failures" % [all_checks.size(), total_failures])
        ui.queue_free()
        await _frames(3)
        AppTheme._trimmed_texture_cache.clear()
        AppTheme._texture_size_cache.clear()
        AppTheme._icon_size_cache.clear()
        SpriteLoader.clear_cache()
        await _frames(2)
        quit(0 if total_failures == 0 else 1)
