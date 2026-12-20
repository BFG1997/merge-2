class_name Hud
extends VBoxContainer
## Верхняя панель: ДВЕ строки вместо одной.
##   строка 1: [Ур.][Опыт] ... [★][Монеты] — показатели игрока
##   строка 2: .............. [Мастерская][Меню] — навигация справа
## При доступной ширине центральной колонки (660) одна строка не помещалась:
## минимальная ширина HUD доходила до 738–836, и кнопка «Меню» выходила за
## край экрана. Две строки гарантируют, что всё видно целиком при любом
## уровне валют: большие числа получают компактное представление,
## иконки и подписи остаются видимыми, кнопки навигации полностью доступны.
## «Мастерская» скрывается, когда комната уже открыта (set_room_mode):
## повторная кнопка навигации не нужна и не тратит ширину.
## Этап 6: кнопка «Инвентарь · N/3» — только на экране поля (в комнате и
## на декоре скрывается, чтобы инвентарь не перекрывал управление этих
## экранов).
## Этап 8: компактный индикатор доступной ежедневной награды — золотая
## точка в углу кнопки «Меню» (set_daily_reward_badge). Индикатор —
## дочерний элемент кнопки и не меняет геометрию HUD и остального UI.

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
var stats_row: HBoxContainer
var stat_icons: Array[TextureRect] = []
## Строка кнопок навигации.
var buttons_row: HBoxContainer

var _pulses: Dictionary = {}
## Цель обучения (этап 7): зелёная рамка кнопки «Мастерская» на шаге repair.
var tutorial_marked := false


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE
        add_theme_constant_override("separation", 4)

        # строка 1: показатели игрока
        stats_row = HBoxContainer.new()
        stats_row.custom_minimum_size = Vector2(0.0, 48.0)
        stats_row.add_theme_constant_override("separation", 4)
        stats_row.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(stats_row)

        level_label = _make_label()
        xp_label = _make_label()
        stars_label = _make_label()
        coins_label = _make_label()
        stars_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        var spacer := Control.new()
        spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer.mouse_filter = MOUSE_FILTER_IGNORE
        stats_row.add_child(AppTheme.make_icon("icon_experience", 36.0))
        stats_row.add_child(level_label)
        stats_row.add_child(AppTheme.make_icon("icon_experience", 36.0))
        stats_row.add_child(xp_label)
        stats_row.add_child(spacer)
        stats_row.add_child(AppTheme.make_icon("icon_star", 36.0))
        stats_row.add_child(stars_label)
        stats_row.add_child(AppTheme.make_icon("icon_coin", 36.0))
        stats_row.add_child(coins_label)
        for child in stats_row.get_children():
                child.size_flags_vertical = Control.SIZE_SHRINK_CENTER
                if child is TextureRect:
                        stat_icons.append(child)

        # строка 2: навигация (справа)
        buttons_row = HBoxContainer.new()
        buttons_row.add_theme_constant_override("separation", 12)
        buttons_row.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(buttons_row)

        var b_spacer := Control.new()
        b_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        b_spacer.mouse_filter = MOUSE_FILTER_IGNORE
        buttons_row.add_child(b_spacer)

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
        workshop_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        workshop_button.size_flags_stretch_ratio = 1.0
        inventory_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        inventory_button.size_flags_stretch_ratio = 1.25
        settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        settings_button.size_flags_stretch_ratio = 0.75
        buttons_row.add_child(workshop_button)
        buttons_row.add_child(inventory_button)
        buttons_row.add_child(settings_button)
        _build_daily_badge()

        GameState.player.changed.connect(_on_player_changed)
        GameState.inventory_changed.connect(_on_inventory_changed)
        _update_inventory_count()
        resized.connect(_fit_stats)
        _on_player_changed()


func _draw() -> void:
        if stats_row == null:
                return
        var pairs := [Vector2i(0, 1), Vector2i(2, 3), Vector2i(5, 6), Vector2i(7, 8)]
        var backgrounds := [AppTheme.COLOR_SAGE_LIGHT, AppTheme.COLOR_SKY,
                AppTheme.COLOR_GOLD_LIGHT, AppTheme.COLOR_PEACH]
        var borders := [AppTheme.COLOR_INFO_BORDER, AppTheme.COLOR_SKY_BORDER,
                AppTheme.COLOR_GOLD, AppTheme.COLOR_PANEL_BORDER]
        var children := stats_row.get_children()
        for i in range(pairs.size()):
                var pair: Vector2i = pairs[i]
                if pair.y >= children.size():
                        continue
                var icon := children[pair.x] as Control
                var label := children[pair.y] as Control
                if not label.visible:
                        continue
                var left := icon.position.x if icon.visible else label.position.x
                var rect := Rect2(stats_row.position + Vector2(left - 2.0, 1.0),
                        Vector2(label.position.x + label.size.x - left + 4.0, stats_row.size.y - 2.0))
                draw_style_box(AppTheme.soft_box(backgrounds[i], borders[i], 1, 13, 1, 1), rect)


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


## Режим экрана: в комнате кнопка «Мастерская» не нужна (экран уже открыт),
## на поле — видна и ведёт в мастерскую. Кнопка «Инвентарь» — только на
## поле: в комнате и на декоре инвентарь не открывается и не перекрывает
## управление этих экранов.
func set_room_mode(in_room: bool) -> void:
        if workshop_button != null:
                workshop_button.visible = not in_room
        if inventory_button != null:
                inventory_button.visible = not in_room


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
        if workshop_button == null or tutorial_marked == marked:
                return
        tutorial_marked = marked
        if marked:
                workshop_button.add_theme_stylebox_override("normal",
                                AppTheme.flat_box(AppTheme.COLOR_PRIMARY, AppTheme.COLOR_GREEN, 3, 14))
                workshop_button.add_theme_stylebox_override("hover",
                                AppTheme.flat_box(AppTheme.COLOR_PRIMARY_HOVER, AppTheme.COLOR_GREEN, 3, 14))
                workshop_button.add_theme_stylebox_override("pressed",
                                AppTheme.flat_box(AppTheme.COLOR_ACCENT_DARK, AppTheme.COLOR_GREEN, 3, 14))
        else:
                AppTheme.apply_button(workshop_button, "secondary")


func _on_player_changed() -> void:
        level_label.text = _stat_text("hud.level", GameState.player.level)
        xp_label.text = _stat_text("hud.xp", GameState.player.xp)
        coins_label.text = _stat_text("hud.coins", GameState.player.coins)
        stars_label.text = _stat_text("hud.stars", GameState.player.stars)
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
        if stats_row == null:
                return
        for texture in stat_icons:
                texture.visible = true
        queue_redraw()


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
