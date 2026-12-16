extends SceneTree

const OUT := "res://graphics_verification/work7_screenshots"

var checks: Array = []
var failures := 0
var showcase: Control


func _initialize() -> void:
        call_deferred("_run")


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("THEME_QA_FAIL: " + label)


func _label(text: String, role: String = "body", size: int = 0) -> Label:
        var label := Label.new()
        label.text = text
        AppTheme.apply_label(label, role, size)
        label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        label.mouse_filter = Control.MOUSE_FILTER_IGNORE
        return label


func _button(text: String, variant: String, selected: bool = false) -> Button:
        var button := Button.new()
        button.text = text
        button.custom_minimum_size = Vector2(180, 64)
        button.add_theme_font_size_override("font_size", 22)
        AppTheme.apply_button(button, variant, selected)
        return button


func _panel(variant: String) -> PanelContainer:
        var panel := PanelContainer.new()
        panel.custom_minimum_size = Vector2(0, 150)
        panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        AppTheme.apply_panel(panel, variant)
        return panel


func _build() -> void:
        showcase = Control.new()
        showcase.set_anchors_preset(Control.PRESET_FULL_RECT)
        showcase.theme = AppTheme.make_default()
        root.add_child(showcase)
        var background := ColorRect.new()
        background.color = AppTheme.COLOR_BG
        background.set_anchors_preset(Control.PRESET_FULL_RECT)
        background.mouse_filter = Control.MOUSE_FILTER_IGNORE
        showcase.add_child(background)
        var margin := MarginContainer.new()
        margin.set_anchors_preset(Control.PRESET_FULL_RECT)
        for side in ["left", "right", "top", "bottom"]:
                margin.add_theme_constant_override("margin_" + side, 28)
        showcase.add_child(margin)
        var column := VBoxContainer.new()
        column.add_theme_constant_override("separation", 14)
        margin.add_child(column)
        var title := _label("Уютная мастерская · UI Polish 1", "panel_title")
        title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        column.add_child(title)
        var subtitle := _label("Единая палитра, типографика, состояния и игровые иконки", "secondary")
        subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        column.add_child(subtitle)

        var buttons := HBoxContainer.new()
        buttons.add_theme_constant_override("separation", 10)
        column.add_child(buttons)
        var primary := _button("Основная", "primary")
        primary.name = "PrimaryButton"
        buttons.add_child(primary)
        var secondary := _button("Вторичная", "secondary")
        secondary.name = "SecondaryButton"
        buttons.add_child(secondary)
        var selected := _button("Выбрана", "primary", true)
        selected.name = "SelectedButton"
        buttons.add_child(selected)
        var disabled := _button("Недоступна", "primary")
        disabled.name = "DisabledButton"
        disabled.disabled = true
        buttons.add_child(disabled)
        var pressed := _button("Нажата", "primary")
        pressed.name = "PressedButton"
        pressed.toggle_mode = true
        pressed.button_pressed = true
        buttons.add_child(pressed)
        var destructive := _button("Сбросить", "destructive")
        destructive.name = "DestructiveButton"
        buttons.add_child(destructive)

        var panels := HBoxContainer.new()
        panels.add_theme_constant_override("separation", 14)
        panels.size_flags_vertical = Control.SIZE_EXPAND_FILL
        column.add_child(panels)
        var light := _panel("light")
        light.name = "LightPanel"
        panels.add_child(light)
        var light_margin := MarginContainer.new()
        light_margin.add_theme_constant_override("margin_left", 18)
        light_margin.add_theme_constant_override("margin_top", 14)
        light.add_child(light_margin)
        var light_text := VBoxContainer.new()
        light_text.add_theme_constant_override("separation", 8)
        light_margin.add_child(light_text)
        light_text.add_child(_label("Светлая панель", "item_name"))
        light_text.add_child(_label("Кремовый фон и мягкая линия разделителя.", "secondary"))
        var card := _panel("card")
        card.name = "CardPanel"
        panels.add_child(card)
        var card_margin := MarginContainer.new()
        card_margin.add_theme_constant_override("margin_left", 18)
        card_margin.add_theme_constant_override("margin_top", 14)
        card.add_child(card_margin)
        var card_text := VBoxContainer.new()
        card_text.add_theme_constant_override("separation", 8)
        card_margin.add_child(card_text)
        card_text.add_child(_label("Карточка", "item_name"))
        card_text.add_child(_label("Умеренное скругление и лёгкая тень.", "secondary"))

        var bottom := HBoxContainer.new()
        bottom.add_theme_constant_override("separation", 14)
        bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
        column.add_child(bottom)
        var typography := _panel("card")
        typography.name = "TypographyPanel"
        bottom.add_child(typography)
        var type_margin := MarginContainer.new()
        for side in ["left", "right", "top", "bottom"]:
                type_margin.add_theme_constant_override("margin_" + side, 18)
        typography.add_child(type_margin)
        var type_column := VBoxContainer.new()
        type_column.add_theme_constant_override("separation", 5)
        type_margin.add_child(type_column)
        type_column.add_child(_label("Заголовок панели", "panel_title"))
        type_column.add_child(_label("Название предмета", "item_name"))
        type_column.add_child(_label("Основной текст с поддержкой кириллицы.", "body"))
        type_column.add_child(_label("Вторичный текст остаётся контрастным.", "secondary"))
        type_column.add_child(_label("1 250 · 8 · 24", "numeric"))
        type_column.add_child(_label("ур. 1  ·  уровень предмета", "level"))

        var resources := _panel("card")
        resources.name = "ResourcesPanel"
        bottom.add_child(resources)
        var resource_margin := MarginContainer.new()
        for side in ["left", "right", "top", "bottom"]:
                resource_margin.add_theme_constant_override("margin_" + side, 18)
        resources.add_child(resource_margin)
        var resource_column := VBoxContainer.new()
        resource_column.add_theme_constant_override("separation", 14)
        resource_margin.add_child(resource_column)
        resource_column.add_child(_label("Игровые ресурсы", "item_name"))
        var icons := GridContainer.new()
        icons.name = "ResourceIcons"
        icons.columns = 3
        icons.add_theme_constant_override("h_separation", 20)
        icons.add_theme_constant_override("v_separation", 16)
        resource_column.add_child(icons)
        for name in ["icon_star", "icon_coin", "icon_experience", "icon_orders", "icon_workshop", "icon_inventory"]:
                var slot := VBoxContainer.new()
                slot.add_theme_constant_override("separation", 6)
                icons.add_child(slot)
                var icon := AppTheme.make_icon(name, 52)
                icon.name = name
                slot.add_child(icon)
                var caption := _label(name.trim_prefix("icon_"), "level")
                caption.autowrap_mode = TextServer.AUTOWRAP_OFF
                caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                slot.add_child(caption)
        resource_column.add_child(_label("Один оптический размер, пропорции сохранены.", "secondary"))


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        root.get_node("GameState").use_isolated_demo_profile("theme_component_showcase_20261216")
        root.size = Vector2i(1200, 900)
        root.content_scale_size = Vector2i(1200, 900)
        _build()
        for _i in range(8):
                await process_frame
        for name in ["PrimaryButton", "SecondaryButton", "SelectedButton", "DisabledButton", "PressedButton", "DestructiveButton"]:
                var button := showcase.find_child(name, true, false) as Button
                _check(button != null and button.size.y >= 64 and button.get_global_rect().end.x <= 1200,
                        name + ": visible and correctly sized")
        for name in ["LightPanel", "CardPanel", "TypographyPanel", "ResourcesPanel"]:
                var panel := showcase.find_child(name, true, false) as Control
                var rect := panel.get_global_rect()
                _check(rect.position.x >= 0 and rect.position.y >= 0 and rect.end.x <= 1200 and rect.end.y <= 900,
                        name + ": panel fully inside viewport")
        var pressed := showcase.find_child("PressedButton", true, false) as Button
        _check(pressed.button_pressed and pressed.get_theme_stylebox("pressed").bg_color == AppTheme.COLOR_ACCENT_DARK,
                "pressed state is visible")
        var selected := showcase.find_child("SelectedButton", true, false) as Button
        _check(selected.get_theme_stylebox("normal").bg_color == AppTheme.COLOR_SAGE_LIGHT,
                "selected state is visible")
        var icons := showcase.find_child("ResourceIcons", true, false)
        for icon in icons.find_children("*", "TextureRect", true, false):
                _check(icon.texture != null and icon.texture.get_size() == Vector2(52, 52),
                        icon.name + ": 52 px resource texture")
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png(OUT + "/00_theme_components.png")
        _check(err == OK and image.get_size() == Vector2i(1200, 900), "theme component screenshot")
        var report := {
                "checks": checks, "failures": failures, "count": checks.size(),
                "palette": {
                        "background": "#F4EBDD", "panel": "#FFF8EB", "text": "#4A372C",
                        "secondary_text": "#70584A", "terracotta": "#C87555", "outline": "#8F553E",
                        "sage": "#829873", "sage_light": "#EEF2E5", "divider": "#D8C7AF",
                },
                "parameters": {"button_radius": 14, "panel_radius": 16, "modal_radius": 18, "border": 2},
        }
        var file := FileAccess.open("res://graphics_verification/work7_theme_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("THEME_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
