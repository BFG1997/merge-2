class_name OrderCardView
extends PanelContainer
## Карточка заказа с крупным портретом, компактной наградой и крупными
## требуемыми предметами. Реплика открывается в нижней панели по нажатию.

signal message_requested(text: String)
signal item_info_requested(item_id: String, quote: String)

const CARD_HEIGHT := 200.0
const REQ_ICON_SIZE := Vector2(56.0, 56.0)
const PORTRAIT_PATHS := {
        "goro": "res://assets/characters/goro.png",
        "roswell": "res://assets/characters/roswell.png",
        "candice": "res://assets/characters/candice.png",
        "marta": "res://assets/characters/marta.png",
        "tikhon": "res://assets/characters/tikhon.png",
}

var order_id := ""
var expanded := false
var tutorial_marked := false

var avatar: PanelContainer
var avatar_image: TextureRect
var avatar_text: Label
var name_label: Label
var star_label: Label
var star_icon: TextureRect
var quote_label: Label
var req_row: HBoxContainer
var reward_row: HBoxContainer
var reward_label: Label
var reward_xp_label: Label
var reward_star_label: Label
var reward_star_icon: TextureRect
var _star_gaps: Array[Control] = []
var give_button: Button
var _req_slots: Array = []


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_STOP
        custom_minimum_size = Vector2(0.0, CARD_HEIGHT)
        _build()
        _connect()
        refresh()


func _build() -> void:
        AppTheme.apply_panel(self, "order")
        var vb := VBoxContainer.new()
        vb.add_theme_constant_override("separation", 2)
        vb.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(vb)

        var top := HBoxContainer.new()
        top.name = "Customer"
        top.custom_minimum_size = Vector2(0.0, 82.0)
        top.add_theme_constant_override("separation", 2)
        top.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(top)

        avatar = PanelContainer.new()
        avatar.name = "Portrait"
        avatar.custom_minimum_size = Vector2(82.0, 82.0)
        avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
        avatar.mouse_filter = MOUSE_FILTER_IGNORE
        avatar.clip_contents = true
        avatar.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
        top.add_child(avatar)
        avatar_image = TextureRect.new()
        avatar_image.name = "PortraitImage"
        avatar_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        avatar_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        avatar_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        avatar_image.mouse_filter = MOUSE_FILTER_IGNORE
        avatar.add_child(avatar_image)
        avatar_text = Label.new()
        avatar_text.visible = false
        avatar_text.add_theme_font_override("font", AppTheme.bold_font())
        avatar_text.add_theme_font_size_override("font_size", 28)
        avatar_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        avatar_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        avatar_text.mouse_filter = MOUSE_FILTER_IGNORE
        avatar.add_child(avatar_text)

        var customer := VBoxContainer.new()
        customer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        customer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
        customer.add_theme_constant_override("separation", 5)
        customer.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(customer)
        name_label = _make_label(22)
        AppTheme.apply_label(name_label, "customer")
        name_label.add_theme_font_override("font", AppTheme.bold_font())
        name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        customer.add_child(name_label)

        var reward_panel := PanelContainer.new()
        reward_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
        reward_panel.name = "RewardsPanel"
        reward_panel.custom_minimum_size = Vector2(0.0, 30.0)
        reward_panel.mouse_filter = MOUSE_FILTER_IGNORE
        AppTheme.apply_panel(reward_panel, "rewards")
        # Reallocate the original gaps (6 or 10 px) without changing the card minimum.
        var background := reward_panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
        background.content_margin_left = 1
        background.content_margin_right = 5
        reward_panel.add_theme_stylebox_override("panel", background)
        customer.add_child(reward_panel)
        reward_row = HBoxContainer.new()
        reward_row.name = "Rewards"
        reward_row.custom_minimum_size = Vector2(0.0, 30.0)
        reward_row.alignment = BoxContainer.ALIGNMENT_CENTER
        reward_row.add_theme_constant_override("separation", 0)
        reward_row.mouse_filter = MOUSE_FILTER_IGNORE
        reward_panel.add_child(reward_row)
        reward_row.add_child(AppTheme.make_icon("icon_coin", 24.0))
        reward_label = _make_label(18)
        AppTheme.apply_label(reward_label, "numeric", 18)
        reward_label.add_theme_color_override("font_color", AppTheme.COLOR_GOLD_DARK)
        reward_row.add_child(reward_label)
        reward_row.add_child(AppTheme.make_icon("icon_experience", 24.0))
        reward_xp_label = _make_label(18)
        AppTheme.apply_label(reward_xp_label, "numeric", 18)
        reward_row.add_child(reward_xp_label)
        reward_star_icon = AppTheme.make_icon("icon_star", 24.0)
        # Preserve the two original 2 px gaps around the optional star.
        _add_star_gap()
        reward_row.add_child(reward_star_icon)
        _add_star_gap()
        reward_star_label = _make_label(18)
        AppTheme.apply_label(reward_star_label, "numeric", 18)
        reward_row.add_child(reward_star_label)
        star_icon = reward_star_icon
        star_label = reward_star_label

        quote_label = _make_label(20)
        quote_label.visible = false
        quote_label.custom_minimum_size = Vector2.ZERO
        vb.add_child(quote_label)

        var req_panel := PanelContainer.new()
        req_panel.name = "RequirementsPanel"
        req_panel.custom_minimum_size = Vector2(0.0, 66.0)
        req_panel.mouse_filter = MOUSE_FILTER_IGNORE
        AppTheme.apply_panel(req_panel, "requirements")
        vb.add_child(req_panel)
        req_row = HBoxContainer.new()
        req_row.name = "Requirements"
        req_row.custom_minimum_size = Vector2(0.0, 66.0)
        req_row.alignment = BoxContainer.ALIGNMENT_CENTER
        req_row.add_theme_constant_override("separation", 3)
        req_row.mouse_filter = MOUSE_FILTER_IGNORE
        req_panel.add_child(req_row)
        req_row.draw.connect(_draw_divider)

        give_button = Button.new()
        give_button.name = "GiveButton"
        AppTheme.configure_button(give_button, "icon_orders", Loc.t("order.give"), 26)
        AppTheme.apply_button(give_button, "success")
        give_button.add_theme_font_size_override("font_size", 22)
        give_button.add_theme_constant_override("icon_max_width", 26)
        give_button.custom_minimum_size = Vector2(0.0, 48.0)
        give_button.pressed.connect(_on_give_pressed)
        # The inset depends on final width and must not feed back into HBox sizing.
        var hit_area := Control.new()
        hit_area.mouse_filter = MOUSE_FILTER_IGNORE
        hit_area.custom_minimum_size = give_button.get_combined_minimum_size()
        vb.add_child(hit_area)
        hit_area.add_child(give_button)
        give_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        # The 26 px icon contains three transparent pixels on either side.
        give_button.add_theme_constant_override("h_separation", 5)
        hit_area.resized.connect(_layout_give)
        _layout_give()


func _add_star_gap() -> void:
        var gap := Control.new()
        gap.custom_minimum_size.x = 2.0
        gap.mouse_filter = MOUSE_FILTER_IGNORE
        reward_row.add_child(gap)
        _star_gaps.append(gap)


func _layout_give() -> void:
        var area := give_button.get_parent() as Control
        var font := give_button.get_theme_font("font")
        var label_width := font.get_string_size(give_button.text, HORIZONTAL_ALIGNMENT_LEFT,
                -1, give_button.get_theme_font_size("font_size")).x
        var group_width := give_button.icon.get_width() + give_button.get_theme_constant("h_separation") + label_width
        var inset := maxf(0.0, roundf((area.size.x - group_width - 3.0) * 0.5))
        for state in ["normal", "hover", "pressed", "disabled"]:
                var style := give_button.get_theme_stylebox(state) as StyleBoxFlat
                if style.content_margin_left != inset:
                        # AppTheme caches flat boxes shared with other buttons.
                        var local := style.duplicate() as StyleBoxFlat
                        local.content_margin_left = inset
                        give_button.add_theme_stylebox_override(state, local)
        give_button.add_theme_color_override("font_disabled_color", AppTheme.COLOR_TEXT)
        give_button.size = area.size


func _draw_divider() -> void:
        if _req_slots.size() == 2:
                var x := req_row.size.x * 0.5
                req_row.draw_line(Vector2(x, 10), Vector2(x, req_row.size.y - 10), AppTheme.COLOR_PANEL_BORDER, 1.0)


func _position_tick(label: Label, tick: Line2D) -> void:
        tick.position = Vector2(floorf(label.size.x * 0.5), -10)


func _connect() -> void:
        GameState.orders.state_changed.connect(_on_orders_changed)
        GameState.orders.order_completed.connect(_on_order_completed)
        GameState.board.cell_changed.connect(_on_board_changed)
        GameState.game_reset.connect(refresh)
        GameState.game_loaded.connect(func(_n: bool) -> void: refresh())


func _make_label(font_size: int) -> Label:
        var label := Label.new()
        label.mouse_filter = MOUSE_FILTER_IGNORE
        label.add_theme_font_size_override("font_size", font_size)
        return label


func _gui_input(event: InputEvent) -> void:
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
                set_expanded(not expanded)
                _emit_first_requirement_info()
                accept_event()


func set_expanded(value: bool) -> void:
        if expanded == value:
                return
        expanded = value
        refresh()


static func portrait_path(order: OrderDefinition) -> String:
        if order == null:
                return ""
        var registered := String(PORTRAIT_PATHS.get(order.character_id, ""))
        if registered != "" and ResourceLoader.exists(registered):
                return registered
        return ""


func _show_customer(order: OrderDefinition) -> void:
        name_label.text = order.character_name
        var path := portrait_path(order)
        avatar_image.texture = SpriteLoader.load_sprite(path)
        avatar_image.visible = avatar_image.texture != null
        avatar_text.visible = avatar_image.texture == null
        avatar_text.text = order.character_name.substr(0, 1) if avatar_image.texture == null else ""
        quote_label.text = "«%s»" % order.quote
        reward_label.text = str(order.reward_coins)
        reward_xp_label.text = str(order.reward_xp)
        reward_star_label.text = str(order.reward_stars)
        reward_star_label.visible = order.reward_stars > 0
        reward_star_icon.visible = order.reward_stars > 0
        for gap in _star_gaps:
                gap.visible = reward_star_icon.visible


func refresh() -> void:
        var order := GameState.orders.get_order(order_id) if order_id != "" else null
        var in_window := order != null and GameState.orders.is_available(order_id)
        if order == null or not in_window:
                give_button.disabled = true
                for slot in _req_slots:
                        slot.tick.visible = false
                avatar_image.texture = null
                visible = false
                return
        visible = true
        _show_customer(order)

        var reqs: Array = order.get_requirements()
        _rebuild_req_slots(mini(reqs.size(), 3))
        var st: Dictionary = GameState.orders.requirement_status(order_id, GameState.board)
        var items: Array = st.get("items", [])
        for i in range(_req_slots.size()):
                var slot: Dictionary = _req_slots[i]
                var requirement: Dictionary = items[i] if i < items.size() else {}
                var def: ItemDefinition = GameState.registry.get_item(String(requirement.get("item_id", "")))
                (slot.view as ItemView).setup(null, def)
                (slot.view as ItemView).set_meta("item_id", String(requirement.get("item_id", "")))
                var have := int(requirement.get("have", 0))
                var need := int(requirement.get("need", 0))
                var count_label: Label = slot.count
                slot.tick.visible = have >= need and need > 0
                count_label.text = "%d/%d" % [have, need]
                count_label.add_theme_color_override("font_color",
                        AppTheme.COLOR_SUCCESS_DARK if have >= need and need > 0 else AppTheme.COLOR_TEXT)
        give_button.disabled = not bool(st.get("ready", false))
        _apply_card_style()


func _apply_card_style() -> void:
        if tutorial_marked:
                _apply_tutorial_styles()
        elif not give_button.disabled:
                add_theme_stylebox_override("panel",
                        AppTheme.soft_box(AppTheme.COLOR_CARD, AppTheme.COLOR_SAGE, 3, 18, 5, 3))
        else:
                AppTheme.apply_panel(self, "order")


func set_tutorial_mark(marked: bool) -> void:
        if tutorial_marked == marked:
                return
        tutorial_marked = marked
        _apply_card_style()


func _apply_tutorial_styles() -> void:
        add_theme_stylebox_override("panel",
                AppTheme.flat_box(Color("#FFF7EA"), AppTheme.COLOR_GREEN, 4, 18))
        _mark_button(give_button, not give_button.disabled)
        _layout_give()


func _mark_button(btn: Button, on: bool) -> void:
        if on:
                btn.add_theme_stylebox_override("normal",
                        AppTheme.flat_box(AppTheme.COLOR_PRIMARY, AppTheme.COLOR_GREEN, 3, 14))
                btn.add_theme_stylebox_override("hover",
                        AppTheme.flat_box(AppTheme.COLOR_PRIMARY_HOVER, AppTheme.COLOR_GREEN, 3, 14))
                btn.add_theme_stylebox_override("pressed",
                        AppTheme.flat_box(AppTheme.COLOR_ACCENT_DARK, AppTheme.COLOR_GREEN, 3, 14))
        else:
                AppTheme.apply_button(btn, "success")


func _rebuild_req_slots(count: int) -> void:
        while _req_slots.size() > count:
                var slot: Dictionary = _req_slots.pop_back()
                (slot.box as HBoxContainer).queue_free()
        while _req_slots.size() < count:
                var box := HBoxContainer.new()
                box.alignment = BoxContainer.ALIGNMENT_CENTER
                box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                box.size_flags_stretch_ratio = 1.0
                box.add_theme_constant_override("separation", 1)
                box.mouse_filter = MOUSE_FILTER_IGNORE
                var view := ItemView.new()
                view.custom_minimum_size = REQ_ICON_SIZE
                view.size = REQ_ICON_SIZE
                view.trim_transparent = true
                view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
                view.mouse_filter = MOUSE_FILTER_STOP
                view.gui_input.connect(_on_requirement_input.bind(view))
                box.add_child(view)
                var count_label := _make_label(20)
                count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
                box.add_child(count_label)
                req_row.add_child(box)
                var tick := Line2D.new()
                tick.name = "Collected"
                tick.points = PackedVector2Array([Vector2(-6, 0), Vector2(-2, 4), Vector2(6, -4)])
                tick.width = 3.0
                tick.antialiased = true
                tick.default_color = AppTheme.COLOR_SUCCESS_DARK
                tick.visible = false
                count_label.add_child(tick)
                count_label.resized.connect(_position_tick.bind(count_label, tick))
                _req_slots.append({"box": box, "view": view, "count": count_label, "tick": tick})
        req_row.queue_redraw()


func _on_requirement_input(event: InputEvent, view: ItemView) -> void:
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
                var item_id := String(view.get_meta("item_id", ""))
                if item_id != "":
                        var order := GameState.orders.get_order(order_id)
                        item_info_requested.emit(item_id, order.quote if order != null else "")
                view.accept_event()


func _emit_first_requirement_info() -> void:
        var order := GameState.orders.get_order(order_id)
        if order == null:
                return
        var requirements := order.get_requirements()
        if not requirements.is_empty():
                item_info_requested.emit(String(requirements[0].get("item_id", "")), order.quote)


func _on_give_pressed() -> void:
        var result: Dictionary = GameState.fulfill_order(order_id)
        if not result.ok:
                message_requested.emit(Loc.t("toast.order_missing"))
        refresh()


func _on_orders_changed(order_changed: String) -> void:
        if order_changed == order_id:
                refresh()


func _on_order_completed(order_completed: String, _reward: Dictionary) -> void:
        if order_completed != order_id:
                return
        refresh()
        var tween := create_tween()
        tween.tween_property(self, "modulate", Color(0.82, 1.0, 0.84), 0.08)
        tween.tween_property(self, "modulate", Color.WHITE, 0.14)


func _on_board_changed(_index: int) -> void:
        if order_id != "" and GameState.orders.is_available(order_id):
                refresh()
