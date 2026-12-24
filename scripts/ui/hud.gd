class_name Hud
extends VBoxContainer
## На поле, в комнате и декоре — две строки показателей и меню.
## В режиме выбора предметов нижний ряд недоступен, возвращаем контекстные действия.

signal settings_requested
signal workshop_requested
signal inventory_requested

## Единый размер шрифта счётчиков (совпадает с темой).
const STATS_FONT_BASE := 26

var level_label: Label
var xp_label: Label
var coins_label: Label
var stars_label: Label
var workshop_button: Button
var settings_button: Button
## Кнопка инвентаря с показателем заполнения «Инвентарь · N/3».
var inventory_button: Button
## Компактный индикатор доступной ежедневной награды (этап 8): золотая
## точка в углу кнопки «Меню»; не меняет геометрию HUD.
var daily_badge: Label
## Строка показателей (для автотестов компоновки).
var stats_row: Control
var stat_boxes: Array[PanelContainer] = []
var _inventory_mode := false
var _field_workshop: Button
var stat_icons: Array[TextureRect] = []
## Строка кнопок навигации.
var buttons_row: Control

var _pulses: Dictionary = {}
## Цель обучения (этап 7): зелёная рамка кнопки «Мастерская» на шаге repair.
var tutorial_marked := false


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE
        stats_row = Control.new()
        stats_row.name = "Stats"
        stats_row.custom_minimum_size.y = 106
        stats_row.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(stats_row)
        level_label = _make_label()
        xp_label = _make_label()
        stars_label = _make_label()
        coins_label = _make_label()
        _add_stat(level_label, "icon_experience", AppTheme.COLOR_SAGE_LIGHT, AppTheme.COLOR_INFO_BORDER)
        _add_stat(xp_label, "icon_experience", AppTheme.COLOR_SKY, AppTheme.COLOR_SKY_BORDER)
        _add_stat(stars_label, "icon_star", AppTheme.COLOR_GOLD_LIGHT, AppTheme.COLOR_GOLD)
        _add_stat(coins_label, "icon_coin", AppTheme.COLOR_PEACH, AppTheme.COLOR_PANEL_BORDER)

        buttons_row = Control.new()
        buttons_row.mouse_filter = MOUSE_FILTER_IGNORE
        stats_row.add_child(buttons_row)
        buttons_row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        settings_button = _make_button(Loc.t("hud.settings"), 144.0)
        AppTheme.configure_button(settings_button, "icon_settings", Loc.t("hud.settings"))
        AppTheme.apply_button(settings_button, "sky")
        settings_button.pressed.connect(_on_settings_pressed)
        workshop_button = _make_button(Loc.t("hud.workshop"), 198.0)
        AppTheme.configure_button(workshop_button, "icon_workshop", Loc.t("hud.workshop"))
        AppTheme.apply_button(workshop_button, "secondary")
        workshop_button.pressed.connect(_on_workshop_pressed)
        inventory_button = _make_button(Loc.t("hud.inventory") % [0, 3], 238.0)
        AppTheme.configure_button(inventory_button, "icon_inventory", Loc.t("hud.inventory") % [0, 3])
        AppTheme.apply_button(inventory_button, "peach")
        inventory_button.pressed.connect(_on_inventory_pressed)
        for state in ["normal", "hover", "pressed", "disabled"]:
                var style := settings_button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
                style.content_margin_left = 10
                style.content_margin_right = 20
                settings_button.add_theme_stylebox_override(state, style)
        buttons_row.add_child(workshop_button)
        buttons_row.add_child(inventory_button)
        buttons_row.add_child(settings_button)
        _build_daily_badge()

        GameState.player.changed.connect(_on_player_changed)
        GameState.inventory_changed.connect(_on_inventory_changed)
        _update_inventory_count()
        stats_row.resized.connect(_fit_stats)
        for panel in stat_boxes:
                panel.minimum_size_changed.connect(_fit_stats)
        set_inventory_mode(false)
        _on_player_changed()


func _add_stat(label: Label, icon_name: String, color: Color, border: Color) -> void:
        var panel := PanelContainer.new()
        panel.mouse_filter = MOUSE_FILTER_IGNORE
        panel.add_theme_stylebox_override("panel", AppTheme.soft_box(color, border, 1, 13, 1, 1))
        var row := HBoxContainer.new()
        row.mouse_filter = MOUSE_FILTER_IGNORE
        row.alignment = BoxContainer.ALIGNMENT_CENTER
        row.add_theme_constant_override("separation", 6)
        var icon := AppTheme.make_icon(icon_name, 36)
        label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
        row.add_child(icon)
        row.add_child(label)
        panel.add_child(row)
        stats_row.add_child(panel)
        stat_icons.append(icon)
        stat_boxes.append(panel)


func get_coins_position() -> Vector2:
        return coins_label.global_position + coins_label.size * 0.5


## Золотая точка в углу кнопки «Меню»: награда доступна. Дочерний элемент
## кнопки: геометрия HUD не меняется, повторные вызовы идемпотентны.
func _build_daily_badge() -> void:
        if settings_button == null:
                return
        daily_badge = Label.new()
        daily_badge.name = "DailyBadge"
        daily_badge.text = "●"
        daily_badge.add_theme_font_size_override("font_size", 18)
        daily_badge.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)
        daily_badge.mouse_filter = MOUSE_FILTER_IGNORE
        daily_badge.anchor_left = 1.0
        daily_badge.anchor_right = 1.0
        daily_badge.anchor_top = 0.0
        daily_badge.anchor_bottom = 0.0
        daily_badge.offset_left = -20.0
        daily_badge.offset_right = -4.0
        daily_badge.offset_top = 2.0
        daily_badge.offset_bottom = 22.0
        daily_badge.visible = false
        settings_button.add_child(daily_badge)


## Показать/скрыть индикатор доступной ежедневной награды (этап 8).
func set_daily_reward_badge(on: bool) -> void:
        if daily_badge != null and daily_badge.visible != on:
                daily_badge.visible = on


func pulse_coins() -> void:
        _pulse(coins_label)
        _pulse(xp_label)
        _pulse(stars_label)


func set_inventory_mode(open: bool) -> void:
        _inventory_mode = open
        for button in [workshop_button, inventory_button]:
                button.visible = open
                button.disabled = not open
                button.focus_mode = FOCUS_ALL if open else FOCUS_NONE
        _on_player_changed()


func bind_workshop(button: Button) -> void:
        _field_workshop = button


## Показатель заполнения инвентаря на кнопке («Инвентарь · N/3»).
func set_inventory_count(used: int, capacity: int) -> void:
        if inventory_button != null:
                inventory_button.text = Loc.t("hud.inventory") % [used, capacity]


func _on_inventory_changed() -> void:
        _update_inventory_count()


func _update_inventory_count() -> void:
        set_inventory_count(GameState.get_inventory_used_count(), GameState.get_inventory_capacity())


func _on_inventory_pressed() -> void:
        inventory_requested.emit()


func _on_settings_pressed() -> void:
        settings_requested.emit()


func _on_workshop_pressed() -> void:
        workshop_requested.emit()


## Указатель цели обучения (этап 7): зелёная рамка кнопки «Мастерская».
## Повторные вызовы с тем же значением ничего не меняют; геометрия HUD
## не меняется (только стили кнопки).
func set_tutorial_mark(marked: bool) -> void:
        if tutorial_marked == marked:
                return
        tutorial_marked = marked
        if _field_workshop != null:
                AppTheme.set_button_selected(_field_workshop, marked or bool(_field_workshop.get_meta("room_active", false)))


func _on_player_changed() -> void:
        level_label.text = _stat_text("hud.level", GameState.player.level)
        xp_label.text = _stat_text("hud.xp", GameState.player.xp)
        coins_label.text = _stat_text("hud.coins", GameState.player.coins)
        stars_label.text = _stat_text("hud.stars", GameState.player.stars)
        if _inventory_mode:
                # The single-line inventory header may need numeric values without prefixes.
                var needed := 0.0
                for label in [level_label, xp_label, stars_label, coins_label]:
                        needed += label.get_minimum_size().x + 42
                if needed > 600:
                        xp_label.text = format_compact_number(GameState.player.xp)
                        coins_label.text = format_compact_number(GameState.player.coins)
        _fit_stats()
        queue_redraw()


func _stat_text(key: String, value: int) -> String:
        if absi(value) < 100000:
                return Loc.t(key) % value
        return Loc.t(key + ".compact") % format_compact_number(value)


static func format_compact_number(value: int) -> String:
        var magnitude := absi(value)
        if magnitude < 100000:
                return str(value)
        var units := [
                [1000000000000000000.0, "квинт."],
                [1000000000000000.0, "квадр."],
                [1000000000000.0, "трлн"],
                [1000000000.0, "млрд"],
                [1000000.0, "млн"],
                [1000.0, "тыс."],
        ]
        for unit in units:
                var divisor := float(unit[0])
                if magnitude >= int(divisor * 0.9995):
                        var precision := 1.0 if magnitude >= 100000000 else 0.1
                        var rounded := snappedf(value / divisor, precision)
                        var text := "%.1f" % rounded
                        if text.ends_with(".0"):
                                text = text.left(-2)
                        return text.replace(".", ",") + " " + String(unit[1])
        return str(value)


## Компактные значения освобождают место без скрытия иконок и уменьшения
## шрифта. Геометрия панели и все дочерние элементы остаются постоянными.
func _fit_stats() -> void:
        if stats_row == null or settings_button == null or stats_row.size.x <= 0:
                return
        var width := stats_row.size.x
        if _inventory_mode:
                # The inventory keeps its original three actions and the same total height.
                var remaining := width - 18.0
                for box in stat_boxes:
                        remaining -= box.get_combined_minimum_size().x
                var x := 0.0
                for box in stat_boxes:
                        var w := box.get_combined_minimum_size().x + floorf(remaining / 4.0)
                        box.position = Vector2(x, 0)
                        box.size = Vector2(w, 48)
                        x += w + 6
                workshop_button.position = Vector2(0, 52)
                workshop_button.size = Vector2(210, 54)
                inventory_button.position = Vector2(220, 52)
                inventory_button.size = Vector2(width - 396, 54)
                settings_button.position = Vector2(width - 166, 52)
                settings_button.size = Vector2(166, 54)
        else:
                var available := width - 192.0
                var left := clampf(184.0, maxf(stat_boxes[0].get_combined_minimum_size().x,
                        stat_boxes[2].get_combined_minimum_size().x), available - maxf(
                        stat_boxes[1].get_combined_minimum_size().x, stat_boxes[3].get_combined_minimum_size().x))
                for i in range(4):
                        var first := i % 2 == 0
                        stat_boxes[i].position = Vector2(0 if first else left + 10, 0 if i < 2 else 56)
                        stat_boxes[i].size = Vector2(left if first else available - left, 50)
                settings_button.position = Vector2(width - 172, 0)
                settings_button.size = Vector2(172, 106)


func _make_label() -> Label:
        var l := Label.new()
        AppTheme.apply_label(l, "numeric")
        l.mouse_filter = MOUSE_FILTER_IGNORE
        l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        return l


func _make_button(text: String, min_width: float) -> Button:
        var b := Button.new()
        b.text = text
        # не ниже 48 логических пикселей — требование тач-доступности
        b.custom_minimum_size = Vector2(min_width, 54.0)
        b.clip_text = false
        b.add_theme_font_size_override("font_size", 24)
        b.add_theme_constant_override("icon_max_width", 52)
        return b


func _pulse(l: Label) -> void:
        if _pulses.has(l) and _pulses[l] is Tween and (_pulses[l] as Tween).is_valid():
                (_pulses[l] as Tween).kill()
        var tw := l.create_tween()
        _pulses[l] = tw
        tw.tween_property(l, "modulate", Color(1.25, 1.15, 0.85), 0.08)
        tw.tween_property(l, "modulate", Color.WHITE, 0.14)
