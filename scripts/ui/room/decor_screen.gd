class_name DecorScreen
extends Control
## Экран декоративного оформления мастерской (этап 5).
##
## Содержимое:
##   [К комнате]        Декор мастерской
##   Предпросмотр комнаты (RoomView: базовые слои + выбранный декор)
##   Пять вкладок слотов: Шторы · Ковёр · Картина · Стол · Абажур
##   Три варианта выбранного слота (Крафт / Шалфей / Терракота)
##   Строка состояния «Выбрано: ...»
##
## Все варианты уже открыты и бесплатны: нет цен, замков и рекламы.
## Экран не владеет данными: варианты берёт из каталога
## (GameState.get_decor_options), выбор выполняет ТОЛЬКО через
## GameState.select_decor() и слушает сигнал GameState.decor_changed.
## Предпросмотр обновляется сразу при выборе; смена варианта меняет только
## свой слот. Тексты переносятся по словам, кнопки от 48 логических
## пикселей, предпросмотр не растягивает экран по горизонтали
## (компоновка повторяет RoomScreen).

signal back_requested

## Пять вкладок-слотов (порядок фиксированный, как в DecorDefinition.SLOTS).
const SLOT_TAB_KEYS := {
        "curtains": "decor.slot.curtains",
        "rug": "decor.slot.rug",
        "wall_art": "decor.slot.wall_art",
        "tabletop": "decor.slot.tabletop",
        "lamp": "decor.slot.lamp",
}

var back_button: Button
var title_label: Label
var preview: RoomView
var tabs_row: HBoxContainer
var variants_row: HBoxContainer
var status_label: Label
## Вкладки слотов (кнопка -> slot_id в tab_slots, тот же порядок).
var tab_buttons: Array[Button] = []
var tab_slots: Array[String] = []
## Карточки вариантов текущего слота (DecorDefinition в button_meta).
var variant_buttons: Array[Button] = []
## Выбранный слот (вкладка).
var current_slot := "curtains"

var _tab_group: ButtonGroup
var _variant_group: ButtonGroup


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE
        _tab_group = ButtonGroup.new()
        _variant_group = ButtonGroup.new()
        _build_ui()
        GameState.decor_changed.connect(refresh)
        current_slot = DecorDefinition.SLOTS[0]


func _build_ui() -> void:
        var col := VBoxContainer.new()
        col.set_anchors_preset(PRESET_FULL_RECT)
        col.add_theme_constant_override("separation", 12)
        col.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(col)

        # верхняя строка: назад + заголовок
        var top := HBoxContainer.new()
        top.add_theme_constant_override("separation", 12)
        top.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(top)
        back_button = Button.new()
        AppTheme.configure_button(back_button, "icon_back", Loc.t("decor.back_to_room"))
        AppTheme.apply_button(back_button, "secondary")
        back_button.custom_minimum_size = Vector2(190.0, 56.0)
        back_button.pressed.connect(func() -> void: back_requested.emit())
        top.add_child(back_button)
        var spacer := Control.new()
        spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(spacer)
        title_label = Label.new()
        title_label.text = Loc.t("decor.title")
        title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        title_label.add_theme_font_size_override("font_size", 30)
        title_label.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(title_label)

        # предпросмотр комнаты: обновляется сразу при выборе варианта.
        # Минимальная высота невелика: при нехватке места предпросмотр
        # уступает высоту вкладкам и карточкам (они всегда видны целиком),
        # а не выталкивает их за нижний край
        preview = RoomView.new()
        preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
        preview.custom_minimum_size = Vector2(0.0, 120.0)
        preview.mouse_filter = MOUSE_FILTER_IGNORE
        preview.clip_contents = true
        col.add_child(preview)

        # пять компактных вкладок слотов
        tabs_row = HBoxContainer.new()
        tabs_row.add_theme_constant_override("separation", 8)
        tabs_row.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(tabs_row)
        for slot in DecorDefinition.SLOTS:
                var tab := Button.new()
                tab.text = Loc.t(String(SLOT_TAB_KEYS.get(slot, slot)))
                AppTheme.apply_button(tab, "secondary")
                tab.toggle_mode = true
                tab.button_group = _tab_group
                tab.custom_minimum_size = Vector2(0.0, 52.0)
                tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                tab.pressed.connect(_on_tab_pressed.bind(slot))
                tabs_row.add_child(tab)
                tab_buttons.append(tab)
                tab_slots.append(slot)

        # три варианта оформления выбранного слота
        variants_row = HBoxContainer.new()
        variants_row.add_theme_constant_override("separation", 10)
        variants_row.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(variants_row)

        # строка состояния выбранного варианта
        status_label = Label.new()
        status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        status_label.add_theme_font_size_override("font_size", 24)
        status_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        status_label.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(status_label)

        # нижний отступ: кнопки и статус всегда целиком в экране
        var bottom_pad := Control.new()
        bottom_pad.custom_minimum_size = Vector2(0.0, 16.0)
        bottom_pad.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(bottom_pad)


## Полное обновление экрана: предпросмотр, вкладки, карточки вариантов,
## индикация выбранного. Вызывается при открытии и по decor_changed.
func refresh() -> void:
        if preview == null:
                return
        preview.setup(GameState.room.visible_layers(), GameState.get_decor_visible_layers())
        # вкладка активного слота
        for i in range(tab_buttons.size()):
                var selected := tab_slots[i] == current_slot
                tab_buttons[i].button_pressed = selected
                AppTheme.set_button_selected(tab_buttons[i], selected)
        _rebuild_variants()


## Перестроить карточки вариантов текущего слота из каталога.
## Список вариантов не хардкодится: только GameState.get_decor_options().
func _rebuild_variants() -> void:
        for btn in variant_buttons:
                btn.queue_free()
        variant_buttons.clear()
        var options: Array = GameState.get_decor_options(current_slot)
        var equipped := GameState.get_equipped_decor(current_slot)
        for def in options:
                var ddef: DecorDefinition = def
                var btn := Button.new()
                btn.text = ddef.display_name
                AppTheme.apply_button(btn, "secondary")
                btn.toggle_mode = true
                btn.button_group = _variant_group
                btn.custom_minimum_size = Vector2(0.0, 60.0)
                btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                btn.set_meta("decor_id", ddef.decor_id)
                # заметная индикация выбранного: нажатое состояние + светлый
                # фон + рамка цвета варианта + тёмный текст (читается на светлом)
                btn.button_pressed = ddef.decor_id == equipped
                btn.pressed.connect(_on_variant_pressed.bind(ddef.decor_id))
                if ddef.decor_id == equipped:
                        # заметная индикация выбранного: светлый фон + рамка
                        # цвета варианта + тёмный текст (читается на светлом)
                        btn.add_theme_stylebox_override("normal", _selected_box(ddef.variant_id))
                        btn.add_theme_stylebox_override("hover", _selected_box(ddef.variant_id))
                        btn.add_theme_stylebox_override("pressed", _selected_box(ddef.variant_id))
                        btn.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
                        btn.add_theme_color_override("font_hover_color", AppTheme.COLOR_TEXT)
                        btn.add_theme_color_override("font_pressed_color", AppTheme.COLOR_TEXT)
                        btn.add_theme_color_override("font_focus_color", AppTheme.COLOR_TEXT)
                variants_row.add_child(btn)
                variant_buttons.append(btn)
        var equipped_name := ""
        if equipped != "":
                var def: DecorDefinition = GameState.registry.get_decor(equipped)
                equipped_name = def.display_name if def != null else equipped
        if equipped_name != "":
                status_label.text = Loc.t("decor.selected") % equipped_name
        else:
                status_label.text = Loc.t("decor.none")


func _on_tab_pressed(slot: String) -> void:
        current_slot = slot
        _rebuild_variants()


## Выбор варианта: только через GameState (сохранение и сигнал — там).
## Предпросмотр обновится по сигналу decor_changed.
func _on_variant_pressed(decor_id: String) -> void:
        GameState.select_decor(decor_id)


## Стиль выбранной карточки: тёплая рамка варианта поверх темы.
func _selected_box(variant_id: String) -> StyleBoxFlat:
        var border: Color = AppTheme.COLOR_ACCENT_DARK
        var colors: Dictionary = RoomView.DECOR_VARIANT_COLORS.get(variant_id, {})
        if colors.has("border"):
                border = colors["border"]
        var sb := StyleBoxFlat.new()
        sb.bg_color = Color("#FFF7EA")
        sb.border_color = border
        sb.set_border_width_all(5)
        sb.set_corner_radius_all(14)
        sb.content_margin_left = 10.0
        sb.content_margin_right = 10.0
        sb.content_margin_top = 4.0
        sb.content_margin_bottom = 4.0
        return sb
