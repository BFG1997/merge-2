class_name InventoryPanel
extends PanelContainer
## Компактная выдвижная панель инвентаря (этап 6): три слота временного
## хранения предметов вне merge-поля.
##
## Панель живёт в нижней части колонки главного экрана (над строкой
## состояния) и переключается видимостью: merge-поле остаётся полностью
## видимым и доступным для выбора предметов. Панель не мутирует состояние:
## все переходы — только через GameState (сигналы MainUI).
##
## Взаимодействие (тач-экран):
##  - нажатие на занятый слот — выбор предмета для возврата на поле
##    (повторное нажатие снимает выбор);
##  - нажатие на свободный слот при выбранном предмете поля — перенос
##    предмета в этот слот (обрабатывает MainUI);
##  - кнопка «На поле» — возврат выбранного предмета на первую свободную
##    клетку (не заменяет прямой выбор клетки);
##  - кнопка закрытия «×» доступна всегда.
##
## Предметы отрисовываются существующим ItemView (текущие
## placeholder-иконки и будущие PNG по старым путям). Пустые слоты
## визуально отличаются: мягкий фон и подпись «Пусто».

signal close_requested
signal slot_pressed(slot_index: int)
signal to_field_requested(slot_index: int)

## Минимальная высота интерактивных элементов (тач-доступность).
const MIN_TOUCH_HEIGHT := 48.0
## Внутренние отступы панели.
const PANEL_MARGIN := 12.0

var title_label: Label
var close_button: Button
## Три кнопки-слота (для автотестов).
var slot_buttons: Array = []
## ItemView каждого слота (пустой слот — скрыт).
var item_views: Array = []
var hint_label: Label
var to_field_button: Button
## Выбранный слот (-1 — выбора нет) — рамка выбора.
var selected_slot := -1
## Подсказка «свободные слоты готовы принять предмет» (выбран предмет поля).
var drop_hint := false


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_STOP

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", PANEL_MARGIN)
        margin.add_theme_constant_override("margin_right", PANEL_MARGIN)
        margin.add_theme_constant_override("margin_top", 10.0)
        margin.add_theme_constant_override("margin_bottom", 10.0)
        margin.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(margin)

        var col := VBoxContainer.new()
        col.add_theme_constant_override("separation", 8)
        col.mouse_filter = MOUSE_FILTER_IGNORE
        margin.add_child(col)

        # --- заголовок и закрытие (всегда доступно)
        var header := HBoxContainer.new()
        header.add_theme_constant_override("separation", 12)
        header.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(header)

        title_label = Label.new()
        title_label.text = Loc.t("inventory.title")
        title_label.add_theme_font_size_override("font_size", 30)
        title_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        title_label.mouse_filter = MOUSE_FILTER_IGNORE
        header.add_child(title_label)

        close_button = Button.new()
        AppTheme.configure_button(close_button, "icon_close", "")
        close_button.add_theme_font_size_override("font_size", 34)
        close_button.custom_minimum_size = Vector2(64.0, MIN_TOUCH_HEIGHT)
        close_button.pressed.connect(func() -> void: close_requested.emit())
        header.add_child(close_button)

        # --- три слота
        var slots_row := HBoxContainer.new()
        slots_row.add_theme_constant_override("separation", 10)
        slots_row.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(slots_row)

        # --- подсказка и «На поле»
        var footer := HBoxContainer.new()
        footer.add_theme_constant_override("separation", 12)
        footer.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(footer)

        hint_label = Label.new()
        hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        hint_label.add_theme_font_size_override("font_size", 20)
        hint_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        hint_label.mouse_filter = MOUSE_FILTER_IGNORE
        footer.add_child(hint_label)

        to_field_button = Button.new()
        to_field_button.text = Loc.t("inventory.to_field")
        to_field_button.custom_minimum_size = Vector2(170.0, MIN_TOUCH_HEIGHT)
        to_field_button.disabled = true
        to_field_button.pressed.connect(_on_to_field_pressed)
        footer.add_child(to_field_button)

        for i in range(3):
                _build_slot(i, slots_row)
        _apply_styles()
        refresh()


## Построение слота i: кнопка с центрированным ItemView.
func _build_slot(i: int, row: HBoxContainer) -> void:
        var btn := Button.new()
        btn.name = "Slot%d" % i
        btn.custom_minimum_size = Vector2(0.0, 128.0)
        btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        btn.add_theme_font_size_override("font_size", 20)
        btn.pressed.connect(func() -> void: slot_pressed.emit(i))
        row.add_child(btn)
        slot_buttons.append(btn)

        var center := CenterContainer.new()
        center.set_anchors_preset(PRESET_FULL_RECT)
        center.mouse_filter = MOUSE_FILTER_IGNORE
        btn.add_child(center)

        var view := ItemView.new()
        view.custom_minimum_size = Vector2(158.0, 112.0)
        view.size = Vector2(158.0, 112.0)
        view.mouse_filter = MOUSE_FILTER_IGNORE
        center.add_child(view)
        item_views.append(view)
        # скрытая метка «Пусто» не нужна: пустой слот подписывает сама кнопка


# ---------------------------------------------------------------- обновление

## Перерисовать содержимое по актуальному состоянию GameState.
func refresh() -> void:
        for i in range(slot_buttons.size()):
                var btn: Button = slot_buttons[i]
                var view: ItemView = item_views[i]
                var item: ItemInstance = GameState.get_inventory_item(i)
                if item != null:
                        btn.text = ""
                        view.visible = true
                        view.setup(item, GameState.registry.get_item(item.item_id))
                else:
                        btn.text = Loc.t("inventory.slot_empty")
                        view.visible = false
        _apply_styles()


## Выбранный слот (-1 — снять): рамка выбора на занятом слоте.
func set_selected(slot_index: int) -> void:
        selected_slot = slot_index
        _apply_styles()


## Подсказка приёма: свободные слоты подсвечиваются, когда выбран предмет
## поля (drop_hint), выбранный слот — золотая рамка.
func set_drop_hint(enabled: bool) -> void:
        drop_hint = enabled
        _apply_styles()


## Текст подсказки внизу панели.
func set_hint(text: String) -> void:
        if hint_label != null:
                hint_label.text = text


## Кнопка «На поле» активна только при выбранном предмете инвентаря.
func _on_to_field_pressed() -> void:
        if selected_slot >= 0:
                to_field_requested.emit(selected_slot)


## Стили слотов: пустой/занятый/выбранный/готов принять.
func _apply_styles() -> void:
        if to_field_button != null:
                to_field_button.disabled = selected_slot < 0
        if slot_buttons.is_empty():
                return
        for i in range(slot_buttons.size()):
                var btn: Button = slot_buttons[i]
                var empty: bool = GameState.get_inventory_item(i) == null
                var selected: bool = i == selected_slot
                var normal: StyleBoxFlat
                var hover: StyleBoxFlat
                var pressed: StyleBoxFlat
                if selected:
                        # выбранный предмет — заметная золотая рамка
                        normal = AppTheme.flat_box(Color("#FBE9C4"), AppTheme.COLOR_GOLD, 4, 14)
                        hover = AppTheme.flat_box(Color("#FDF0CE"), AppTheme.COLOR_GOLD, 4, 14)
                        pressed = AppTheme.flat_box(Color("#F5DFA8"), Color("#9A6E1E"), 4, 14)
                elif empty and drop_hint:
                        # свободный слот готов принять выбранный предмет поля
                        normal = AppTheme.flat_box(Color("#E7EEDF"), Color("#7FA653"), 3, 14)
                        hover = AppTheme.flat_box(Color("#C9E6BC"), Color("#7FA653"), 3, 14)
                        pressed = AppTheme.flat_box(Color("#C9E6BC"), Color("#5C8A3C"), 3, 14)
                elif empty:
                        # пустой слот визуально отличается: мягкий нейтральный фон
                        normal = AppTheme.flat_box(Color("#EFE7D8"), Color("#CDBFA8"), 2, 14)
                        hover = AppTheme.flat_box(Color("#F3ECDD"), Color("#CDBFA8"), 2, 14)
                        pressed = AppTheme.flat_box(Color("#E6DCC8"), Color("#B5A78E"), 2, 14)
                else:
                        # занятый слот — карточка
                        normal = AppTheme.flat_box(Color("#FFF7EA"), Color("#D8C6A9"), 2, 14)
                        hover = AppTheme.flat_box(Color("#FFFBF2"), Color("#C9B392"), 2, 14)
                        pressed = AppTheme.flat_box(Color("#F4E8D4"), Color("#B5A78E"), 2, 14)
                btn.add_theme_stylebox_override("normal", normal)
                btn.add_theme_stylebox_override("hover", hover)
                btn.add_theme_stylebox_override("pressed", pressed)
                btn.add_theme_stylebox_override("disabled", normal)
                btn.add_theme_stylebox_override("focus", AppTheme.flat_box(Color(0, 0, 0, 0), AppTheme.COLOR_ACCENT, 3, 14))
                if empty:
                        btn.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
                        btn.add_theme_color_override("font_hover_color", AppTheme.COLOR_TEXT_SOFT)
                        btn.add_theme_color_override("font_pressed_color", AppTheme.COLOR_TEXT_SOFT)
                else:
                        btn.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_ON_ACCENT)
                        btn.add_theme_color_override("font_hover_color", AppTheme.COLOR_TEXT_ON_ACCENT)
                        btn.add_theme_color_override("font_pressed_color", AppTheme.COLOR_TEXT_ON_ACCENT)
