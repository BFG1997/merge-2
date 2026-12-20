class_name RoomScreen
extends Control
## Экран комнаты мастерской.
##
## Содержимое:
##   [К полю]        Отремонтировано: X/10   [иконка звезды] N
##   Слоистый preview комнаты (RoomView: базовые слои + декор этапа 5)
##   Карточка СЛЕДУЮЩЕГО ремонта (только он интерактивен):
##     название, описание, человекочитаемое требование и причина недоступности;
##     кнопка ремонта с игровой иконкой звезды
##   После десятого ремонта — состояние завершённой мастерской и кнопка
##     «Декор» (открывает экран оформления; видна только после
##     finish_workshop — как только декор открыт).
##
## Экран не владеет данными и не мутирует их: читает GameState (единственный
## autoload), вызывает GameState.try_repair() и слушает сигналы. Все подписки
## устанавливаются один раз в _ready — повторное отображение экрана их
## не дублирует.

signal back_requested
signal repair_requested(repair_id: String)
## Нажата кнопка «Декор» (открывает DecorScreen в MainUI).
signal decor_requested

var back_button: Button
var progress_label: Label
var stars_label: Label
var room_view: RoomView
var card: PanelContainer
var title_label: Label
var desc_label: Label
var requirement_label: Label
var reason_label: Label
var repair_button: Button
var finished_label: Label
## Кнопка «Декор»: появляется только после finish_workshop.
var decor_button: Button
## Цель обучения (этап 7): зелёная рамка кнопки ремонта.
var tutorial_marked := false


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE
        _build_ui()
        GameState.room.state_changed.connect(refresh)
        GameState.player.changed.connect(_on_player_changed)
        GameState.decor_changed.connect(refresh)


func _build_ui() -> void:
        var col := VBoxContainer.new()
        col.set_anchors_preset(PRESET_FULL_RECT)
        col.add_theme_constant_override("separation", 12)
        col.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(col)

        # верхняя строка: назад, прогресс, звёзды
        var top := HBoxContainer.new()
        top.add_theme_constant_override("separation", 12)
        top.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(top)
        back_button = Button.new()
        AppTheme.configure_button(back_button, "icon_back", Loc.t("room.back_to_field"))
        AppTheme.apply_button(back_button, "secondary")
        back_button.custom_minimum_size = Vector2(190.0, 56.0)
        back_button.pressed.connect(func() -> void: back_requested.emit())
        top.add_child(back_button)
        var spacer_l := Control.new()
        spacer_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer_l.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(spacer_l)
        progress_label = Label.new()
        progress_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        # текст прогресса короткий и фиксированного формата («X/10») —
        # autowrap здесь НЕ включаем: у автопереноса минимальная ширина
        # почти нулевая, и при сжатии до 1px Label раздувает минимальную
        # высоту до сотен пикселей, растягивая строку
        progress_label.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(progress_label)
        var spacer_r := Control.new()
        spacer_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer_r.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(spacer_r)
        var stars_box := HBoxContainer.new()
        stars_box.name = "StarsCounter"
        stars_box.add_theme_constant_override("separation", 6)
        stars_box.mouse_filter = MOUSE_FILTER_IGNORE
        top.add_child(stars_box)
        stars_box.add_child(AppTheme.make_icon("icon_star", 36.0))
        stars_label = Label.new()
        stars_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        AppTheme.apply_label(stars_label, "numeric", 30)
        stars_label.mouse_filter = MOUSE_FILTER_IGNORE
        stars_box.add_child(stars_label)

        # слоистый preview. Минимальная высота невелика: при нехватке места
        # preview уступает высоту карточке (карточка и кнопка всегда видны
        # целиком), а не выталкивает её за нижний край
        room_view = RoomView.new()
        room_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
        room_view.custom_minimum_size = Vector2(0.0, 120.0)
        room_view.mouse_filter = MOUSE_FILTER_IGNORE
        room_view.clip_contents = true
        col.add_child(room_view)

        # карточка следующего ремонта
        card = PanelContainer.new()
        card.mouse_filter = MOUSE_FILTER_IGNORE
        AppTheme.apply_panel(card, "order")
        col.add_child(card)
        var card_col := VBoxContainer.new()
        card_col.add_theme_constant_override("separation", 6)
        card_col.mouse_filter = MOUSE_FILTER_IGNORE
        card.add_child(card_col)
        # Все тексты карточки переносятся по словам (autowrap): длинные
        # строки (requirement_future, причины недоступности, названия
        # заказов) НЕ увеличивают минимальную ширину карточки и экрана —
        # у autowrap-Label минимальная ширина почти нулевая, текст просто
        # занимает больше строк. Горизонтального обрезания нет.
        title_label = _make_wrap_label(28)
        AppTheme.apply_label(title_label, "item_name", 28)
        card_col.add_child(title_label)
        desc_label = _make_wrap_label(26)
        AppTheme.apply_label(desc_label, "secondary", 26)
        card_col.add_child(desc_label)
        requirement_label = _make_wrap_label(26)
        requirement_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        card_col.add_child(requirement_label)
        reason_label = _make_wrap_label(26)
        reason_label.add_theme_color_override("font_color", AppTheme.COLOR_ACCENT_DARK)
        card_col.add_child(reason_label)
        repair_button = Button.new()
        AppTheme.configure_button(repair_button, "icon_star", "", 32)
        AppTheme.apply_button(repair_button, "gold")
        repair_button.add_theme_constant_override("icon_max_width", 32)
        repair_button.custom_minimum_size = Vector2(0.0, 60.0)
        repair_button.pressed.connect(_on_repair_pressed)
        card_col.add_child(repair_button)

        # завершённая мастерская
        finished_label = _make_wrap_label(26)
        finished_label.text = Loc.t("room.finished")
        finished_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        finished_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        finished_label.add_theme_color_override("font_color", AppTheme.COLOR_GREEN)
        finished_label.custom_minimum_size = Vector2(0.0, 120.0)
        finished_label.visible = false
        col.add_child(finished_label)

        # кнопка «Декор»: только после финального ремонта (finish_workshop)
        decor_button = Button.new()
        AppTheme.configure_button(decor_button, "icon_decor", Loc.t("room.decor_button"))
        AppTheme.apply_button(decor_button, "secondary")
        decor_button.custom_minimum_size = Vector2(0.0, 56.0)
        decor_button.visible = false
        decor_button.pressed.connect(func() -> void: decor_requested.emit())
        col.add_child(decor_button)

        # нижний отступ: под карточкой (и под завершённой мастерской)
        # всегда остаётся не менее 16 логических пикселей свободного места
        var bottom_pad := Control.new()
        bottom_pad.custom_minimum_size = Vector2(0.0, 16.0)
        bottom_pad.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(bottom_pad)


## Полное обновление экрана: прогресс, звёзды, слои (+декор), карточка
## ремонта, кнопка «Декор».
func refresh() -> void:
        var room: RoomService = GameState.room
        var total := room.repair_count()
        progress_label.text = Loc.t("room.progress") % [room.completed_count(), total]
        stars_label.text = Loc.t("room.stars") % GameState.player.stars
        # слои комнаты + выбранные декоративные (до finish_workshop список пуст)
        room_view.setup(room.visible_layers(), GameState.get_decor_visible_layers())
        var finished := room.is_finished()
        card.visible = not finished
        finished_label.visible = finished
        # «Декор» — только после финального ремонта (открытие декора)
        decor_button.visible = finished and GameState.is_decor_unlocked()
        if finished:
                return
        var rid := room.current_repair_id()
        if rid == "":
                return
        var def: RepairDefinition = GameState.registry.get_repair(rid)
        if def == null:
                title_label.text = ""
                desc_label.text = ""
                requirement_label.text = ""
                reason_label.text = ""
                repair_button.disabled = true
                return
        title_label.text = "%d/%d · %s" % [def.order_number, total, def.title]
        desc_label.text = def.description
        var can: Dictionary = room.can_repair(rid, GameState.orders.completed, GameState.player.stars)
        var reason := "" if bool(can.ok) else _reason_text(String(can.reason), def)
        if String(can.get("reason", "")) == "required_order_incomplete":
                requirement_label.text = reason
                reason_label.text = ""
        else:
                requirement_label.text = _requirement_text(def)
                reason_label.text = reason
        repair_button.text = Loc.t("room.repair_button") % def.star_cost
        repair_button.disabled = not bool(can.ok)


## Человекочитаемое название заказа: заказчик и названия требуемых предметов.
func _order_title(order: OrderDefinition) -> String:
        if order == null:
                return ""
        var item_names := PackedStringArray()
        for requirement in order.get_requirements():
                var item := GameState.registry.get_item(String(requirement.get("item_id", "")))
                if item != null:
                        item_names.append(item.display_name)
        var title := ", ".join(item_names)
        if title == "":
                title = order.quote
        if order.character_name != "" and title != "":
                return "%s · %s" % [order.character_name, title]
        return title if title != "" else order.character_name


func _requirement_text(def: RepairDefinition) -> String:
        var order: OrderDefinition = GameState.registry.get_order(def.required_order_id)
        var order_title := _order_title(order)
        if GameState.orders.is_completed(def.required_order_id):
                return Loc.t("room.requirement_done") % order_title
        if order == null or order_title == "":
                return Loc.t("room.requirement_unknown")
        return Loc.t("room.requirement") % order_title


## Причина недоступности ремонта (или пустая строка).
func _reason_text(reason: String, def: RepairDefinition) -> String:
        match reason:
                "required_order_incomplete":
                        var order: OrderDefinition = GameState.registry.get_order(def.required_order_id)
                        var order_title := _order_title(order)
                        if order_title == "":
                                return Loc.t("room.reason.unavailable")
                        return Loc.t("room.reason.required_order_incomplete") % order_title
                "not_enough_stars":
                        return Loc.t("room.reason.not_enough_stars")
                "wrong_order":
                        return Loc.t("room.reason.wrong_order")
                "workshop_finished":
                        return Loc.t("room.reason.workshop_finished")
                _:
                        return Loc.t("room.reason.unavailable")


func _on_repair_pressed() -> void:
        var rid := GameState.room.current_repair_id()
        if rid == "":
                return
        repair_requested.emit(rid)


## Указатель цели обучения (этап 7): зелёная рамка кнопки первого ремонта.
## Повторные вызовы с тем же значением ничего не меняют; геометрия экрана
## не меняется (только стили кнопки).
func set_tutorial_mark(marked: bool) -> void:
        if tutorial_marked == marked:
                return
        tutorial_marked = marked
        if marked:
                repair_button.add_theme_stylebox_override("normal",
                                AppTheme.flat_box(AppTheme.COLOR_PRIMARY, AppTheme.COLOR_GREEN, 3, 14))
                repair_button.add_theme_stylebox_override("hover",
                                AppTheme.flat_box(AppTheme.COLOR_PRIMARY_HOVER, AppTheme.COLOR_GREEN, 3, 14))
                repair_button.add_theme_stylebox_override("pressed",
                                AppTheme.flat_box(AppTheme.COLOR_ACCENT_DARK, AppTheme.COLOR_GREEN, 3, 14))
        else:
                repair_button.remove_theme_stylebox_override("normal")
                repair_button.remove_theme_stylebox_override("hover")
                repair_button.remove_theme_stylebox_override("pressed")


## Многострочный текст карточки: autowrap по словам + вертикальный центр.
func _make_wrap_label(font_size: int) -> Label:
        var l := Label.new()
        l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        l.add_theme_font_size_override("font_size", font_size)
        l.mouse_filter = MOUSE_FILTER_IGNORE
        return l


func _on_player_changed() -> void:
        # звёзды обновляются сразу после ремонта
        if stars_label != null and is_visible_in_tree():
                stars_label.text = Loc.t("room.stars") % GameState.player.stars
