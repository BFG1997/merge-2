class_name OrderCardView
extends PanelContainer
## Компактная карточка заказа — один из до трёх активных заказов.
## Свёрнутый режим: инициал персонажа, имя, до трёх иконок требований
## с количеством have/need, полная награда и кнопка «Выдать» (активна
## только при готовности). Реплика показывается в развёрнутом режиме.
## Нажатие на карточку разворачивает полную реплику (обратно к свёрнутой —
## повторным нажатием). Кнопки карты не обрабатывают это нажатие.
## Один класс обслуживает любую карточку — отдельной логики на карточку нет.

signal message_requested(text: String)

const REQ_ICON_SIZE := Vector2(40.0, 40.0)

var order_id := ""
var expanded := false
## Цель обучения (этап 7): зелёная рамка карточки (и кнопки «Выдать»,
## когда заказ готов). Не меняет геометрию карточки — только стили.
var tutorial_marked := false

var avatar: PanelContainer
var avatar_text: Label
var name_label: Label
var star_label: Label
var quote_label: Label
var req_row: HBoxContainer
var reward_label: Label
var give_button: Button
## Слоты требований: [{box: VBoxContainer, view: ItemView, count: Label}]
var _req_slots: Array = []


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_STOP
        custom_minimum_size = Vector2(0.0, 132.0)
        _build()
        _connect()
        refresh()


func _build() -> void:
        var vb := VBoxContainer.new()
        vb.add_theme_constant_override("separation", 4)
        vb.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(vb)

        # строка 1: инициал персонажа, имя, звезда заказа
        var top := HBoxContainer.new()
        top.add_theme_constant_override("separation", 8)
        top.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(top)

        avatar = PanelContainer.new()
        avatar.custom_minimum_size = Vector2(28.0, 28.0)
        avatar.mouse_filter = MOUSE_FILTER_IGNORE
        avatar.add_theme_stylebox_override(
                "panel",
                AppTheme.flat_box(Color("#E8D5C0"), Color("#C9A887"), 2, 24)
        )
        avatar_text = Label.new()
        avatar_text.add_theme_font_size_override("font_size", 20)
        avatar_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        avatar_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        avatar_text.mouse_filter = MOUSE_FILTER_IGNORE
        avatar.add_child(avatar_text)
        top.add_child(avatar)

        name_label = _make_label(16)
        name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        top.add_child(name_label)

        star_label = _make_label(18)
        star_label.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)
        star_label.visible = false
        top.add_child(star_label)

        # строка 2: реплика (свёрнутая — одна строка с многоточием)
        quote_label = _make_label(14)
        quote_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        vb.add_child(quote_label)

        # строка 3: иконки требований с have/need
        req_row = HBoxContainer.new()
        req_row.add_theme_constant_override("separation", 10)
        req_row.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(req_row)

        # строка 4: награда и кнопка
        var bottom := HBoxContainer.new()
        bottom.add_theme_constant_override("separation", 8)
        bottom.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(bottom)

        reward_label = _make_label(13)
        reward_label.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)
        reward_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        reward_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        reward_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        reward_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
        bottom.add_child(reward_label)

        give_button = Button.new()
        AppTheme.configure_button(give_button, "icon_orders", Loc.t("order.give"))
        give_button.add_theme_font_size_override("font_size", 16)
        give_button.add_theme_constant_override("icon_max_width", 40)
        give_button.custom_minimum_size = Vector2(96.0, 44.0)
        give_button.pressed.connect(_on_give_pressed)
        bottom.add_child(give_button)


func _connect() -> void:
        GameState.orders.state_changed.connect(_on_orders_changed)
        GameState.orders.order_completed.connect(_on_order_completed)
        GameState.board.cell_changed.connect(_on_board_changed)
        GameState.game_reset.connect(refresh)
        GameState.game_loaded.connect(func(_n: bool) -> void: refresh())


func _make_label(font_size: int) -> Label:
        var l := Label.new()
        l.mouse_filter = MOUSE_FILTER_IGNORE
        l.add_theme_font_size_override("font_size", font_size)
        return l


# ---------------------------------------------------------------- ввод

func _gui_input(event: InputEvent) -> void:
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
                set_expanded(not expanded)
                accept_event()


func set_expanded(value: bool) -> void:
        if expanded == value:
                return
        expanded = value
        refresh()


# ---------------------------------------------------------------- обновление

func refresh() -> void:
        var order := GameState.registry.get_order(order_id) if order_id != "" else null
        var in_window := order != null and GameState.orders.is_available(order_id)
        if order == null or not in_window:
                visible = false
                return
        visible = true
        name_label.text = order.character_name
        avatar_text.text = order.character_name.substr(0, 1)
        star_label.visible = order.reward_stars > 0
        if order.reward_stars > 0:
                star_label.text = "★%d" % order.reward_stars
        quote_label.text = "«%s»" % order.quote
        _apply_quote_mode()
        var reward_text := Loc.t("order.reward_compact") % [order.reward_coins, order.reward_xp]
        if order.reward_stars > 0:
                reward_text += " ·★%d" % order.reward_stars
        reward_label.text = reward_text
        # требования: до трёх иконок
        var reqs: Array = order.get_requirements()
        var slots_needed := mini(reqs.size(), 3)
        _rebuild_req_slots(slots_needed)
        var st: Dictionary = GameState.orders.requirement_status(order_id, GameState.board)
        var items: Array = st.get("items", [])
        for i in range(_req_slots.size()):
                var slot: Dictionary = _req_slots[i]
                var r: Dictionary = items[i] if i < items.size() else {}
                var def: ItemDefinition = GameState.registry.get_item(String(r.get("item_id", "")))
                (slot.view as ItemView).setup(null, def)
                var have := int(r.get("have", 0))
                var need := int(r.get("need", 0))
                var count_label: Label = slot.count
                count_label.text = "%d/%d" % [have, need]
                if have >= need and need > 0:
                        count_label.add_theme_color_override("font_color", AppTheme.COLOR_GREEN)
                else:
                        count_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        give_button.disabled = not bool(st.get("ready", false))
        # рамка обучения перерисовывается по актуальному состоянию кнопки
        if tutorial_marked:
                _apply_tutorial_styles()


func _apply_quote_mode() -> void:
        quote_label.visible = expanded
        if expanded:
                quote_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                quote_label.custom_minimum_size = Vector2(0.0, 64.0)
                quote_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
        else:
                quote_label.custom_minimum_size = Vector2.ZERO


## Указатель цели обучения (этап 7): зелёная рамка карточки; кнопка
## «Выдать» подсвечивается, когда заказ уже можно выполнить. Повторные
## вызовы с тем же значением ничего не меняют; геометрия не меняется.
func set_tutorial_mark(marked: bool) -> void:
        if tutorial_marked == marked:
                return
        tutorial_marked = marked
        _apply_tutorial_styles()


func _apply_tutorial_styles() -> void:
        if tutorial_marked:
                add_theme_stylebox_override("panel",
                                AppTheme.flat_box(Color("#FFF7EA"), AppTheme.COLOR_GREEN, 4, 18))
                _mark_button(give_button, not give_button.disabled)
        else:
                remove_theme_stylebox_override("panel")
                _mark_button(give_button, false)


## Зелёная рамка кнопки (on=false — вернуть тему).
func _mark_button(btn: Button, on: bool) -> void:
        if on:
                btn.add_theme_stylebox_override("normal",
                                AppTheme.flat_box(AppTheme.COLOR_ACCENT, AppTheme.COLOR_GREEN, 3, 14))
                btn.add_theme_stylebox_override("hover",
                                AppTheme.flat_box(Color("#D28A69"), AppTheme.COLOR_GREEN, 3, 14))
                btn.add_theme_stylebox_override("pressed",
                                AppTheme.flat_box(AppTheme.COLOR_ACCENT_DARK, AppTheme.COLOR_GREEN, 3, 14))
        else:
                btn.remove_theme_stylebox_override("normal")
                btn.remove_theme_stylebox_override("hover")
                btn.remove_theme_stylebox_override("pressed")


func _rebuild_req_slots(count: int) -> void:
        while _req_slots.size() > count:
                var slot: Dictionary = _req_slots.pop_back()
                (slot.box as VBoxContainer).queue_free()
        while _req_slots.size() < count:
                var box := VBoxContainer.new()
                box.add_theme_constant_override("separation", 0)
                box.mouse_filter = MOUSE_FILTER_IGNORE
                var view := ItemView.new()
                view.custom_minimum_size = REQ_ICON_SIZE
                view.size = REQ_ICON_SIZE
                view.mouse_filter = MOUSE_FILTER_IGNORE
                box.add_child(view)
                var count_label := _make_label(14)
                count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                box.add_child(count_label)
                req_row.add_child(box)
                _req_slots.append({"box": box, "view": view, "count": count_label})


# ---------------------------------------------------------------- события

func _on_give_pressed() -> void:
        var r: Dictionary = GameState.fulfill_order(order_id)
        if not r.ok:
                message_requested.emit(Loc.t("toast.order_missing"))
        refresh()


func _on_orders_changed(order_changed: String) -> void:
        if order_changed == order_id:
                refresh()


func _on_order_completed(order_completed: String, _reward: Dictionary) -> void:
        if order_completed != order_id:
                return
        refresh()
        # короткая анимация успеха карточки
        var tw := create_tween()
        tw.tween_property(self, "modulate", Color(0.75, 1.0, 0.8), 0.12)
        tw.tween_property(self, "modulate", Color.WHITE, 0.25)


func _on_board_changed(_index: int) -> void:
        if order_id != "" and GameState.orders.is_available(order_id):
                refresh()
