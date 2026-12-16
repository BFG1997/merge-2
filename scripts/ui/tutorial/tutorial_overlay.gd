class_name TutorialOverlay
extends Control
## Ненавязчивый оверлей обучения (этап 7): компактная панель с текстом
## текущего шага, кнопка «Пропустить» и зелёные подсветки цели.
##
## Требования ненавязчивости:
##  - оверлей НЕ перехватывает нажатия вне своих реальных кнопок:
##    корень, панель и все подписки — MOUSE_FILTER_IGNORE, клики проходят
##    сквозь панель к генератору, карточкам заказов и кнопкам комнаты
##    (никакого полноэкранного STOP-слоя);
##  - панель не участвует в контейнерах: не меняет геометрию BoardView,
##    карточек заказов и RoomView (только собственные position/size);
##  - на поле компактная панель размещается в зарезервированном MainUI
##    промежутке над нижней навигацией и не перекрывает поле или кнопки;
##    в комнате — над карточкой ремонта (не закрывает кнопку ремонта);
##    при открытой панели инвентаря подсказка временно скрывается и не
##    мешает слотам;
##  - кнопка «Пропустить» — не ниже 48 логических пикселей, текст
##    переносится по словам;
##  - подсветка цели — отдельный tutorial-стиль (зелёная рамка клетки
##    поля / карточки заказа / кнопки ремонта / кнопки «Мастерская»),
##    не смешивается с золотой рамкой выбора предмета инвентаря;
##  - без анимаций и Tween: перерисовка только по фактическому изменению;
##  - после finished/skipped оверлей полностью скрывается.
##
## Оверлей не владеет состоянием: читает GameState (единственный autoload)
## и слушает высокоуровневые команды от MainUI (refresh/skip_requested).

signal skip_requested

## Ширина панели совпадает с центральной колонкой интерфейса.
const PANEL_WIDTH := 660.0
## Отступы панели от краёв безопасной зоны.
const BOTTOM_MARGIN := 10.0
const SIDE_MARGIN := 4.0
## Минимальная высота интерактивных элементов (тач-доступность).
const MIN_TOUCH_HEIGHT := 48.0
## Внутренние поля панели.
const PANEL_MARGIN := 14.0
## Не размещать панель выше нижней границы HUD (не закрывать валюты/кнопки).
const TOP_LIMIT_OVER_HUD := 8.0

var board_view: MergeBoardView
var order_cards: Array = []
var room_screen: RoomScreen
var hud: Hud
var bottom_nav: Control

var hint_panel: PanelContainer
var hint_title: Label
var hint_label: Label
var skip_button: Button

var _panel_pos := Vector2(-1.0, -1.0)
var _panel_h := 0.0


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE
        set_anchors_preset(PRESET_FULL_RECT)
        _build_panel()


func _build_panel() -> void:
        hint_panel = PanelContainer.new()
        hint_panel.name = "HintPanel"
        hint_panel.mouse_filter = MOUSE_FILTER_IGNORE
        hint_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
        hint_panel.add_theme_stylebox_override(
                "panel", AppTheme.flat_box(Color("#FFF7EA"), AppTheme.COLOR_GREEN, 3, 18))
        add_child(hint_panel)

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", PANEL_MARGIN)
        margin.add_theme_constant_override("margin_right", PANEL_MARGIN)
        margin.add_theme_constant_override("margin_top", 4.0)
        margin.add_theme_constant_override("margin_bottom", 4.0)
        margin.mouse_filter = MOUSE_FILTER_IGNORE
        hint_panel.add_child(margin)

        var row := HBoxContainer.new()
        row.add_theme_constant_override("separation", 12)
        row.mouse_filter = MOUSE_FILTER_IGNORE
        margin.add_child(row)

        var text_col := VBoxContainer.new()
        text_col.add_theme_constant_override("separation", 0)
        text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        text_col.mouse_filter = MOUSE_FILTER_IGNORE
        row.add_child(text_col)

        hint_title = Label.new()
        hint_title.add_theme_font_size_override("font_size", 22)
        hint_title.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        hint_title.mouse_filter = MOUSE_FILTER_IGNORE
        text_col.add_child(hint_title)

        skip_button = Button.new()
        skip_button.text = Loc.t("tutorial.skip")
        skip_button.custom_minimum_size = Vector2(170.0, MIN_TOUCH_HEIGHT)
        skip_button.pressed.connect(func() -> void: skip_requested.emit())
        row.add_child(skip_button)

        hint_label = Label.new()
        hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        hint_label.add_theme_font_size_override("font_size", 20)
        hint_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        hint_label.mouse_filter = MOUSE_FILTER_IGNORE
        text_col.add_child(hint_label)

        visible = false


## Привязка к целям подсветки (вызывается MainUI один раз при построении).
func setup(p_board_view: MergeBoardView, p_order_cards: Array,
                p_room_screen: RoomScreen, p_hud: Hud, p_bottom_nav: Control = null) -> void:
        board_view = p_board_view
        order_cards = p_order_cards
        room_screen = p_room_screen
        hud = p_hud
        bottom_nav = p_bottom_nav


func _process(_delta: float) -> void:
        # панель плавающая (не в контейнере): позиция уточняется по
        # фактической раскладке (комната: над карточкой ремонта).
        # Дёшево: пара проверок и минимум перерисовок.
        if visible and hint_panel != null:
                _place_panel()


# ---------------------------------------------------------------- обновление

## Обновить подсказку и подсветки по актуальному состоянию обучения и
## экрана. in_room — открыт экран комнаты; decor_open — экран декора;
## inventory_open — открыта панель инвентаря (подсказка скрывается,
## слоты не перекрываются); daily_open — открыт экран ежедневной
## награды (этап 8): модальный экран поверх всего, подсказка скрывается
## целиком, кнопки экрана награды не перекрываются.
func refresh(in_room: bool, decor_open: bool, inventory_open: bool,
                daily_open: bool = false, item_info_open: bool = false) -> void:
        var active: bool = GameState.is_tutorial_active()
        if not active or decor_open or daily_open or item_info_open:
                _hide_all()
                return
        var step := GameState.get_tutorial_step()
        var on_field := not in_room
        var title := ""
        var text := ""
        var target_cell := -1
        var target_card := -1
        var mark_room := false
        var mark_workshop := false
        match step:
                TutorialService.STEP_GENERATOR:
                        if on_field:
                                title = Loc.t("tutorial.generator.title")
                                if GameState.board.free_cell_count() == 0:
                                        # поле заполнено: подсказка освободить клетку,
                                        # предметы автоматически не удаляются
                                        text = Loc.t("tutorial.generator.board_full")
                                else:
                                        text = Loc.t("tutorial.generator.text")
                                target_cell = _generator_cell_index()
                        else:
                                text = Loc.t("tutorial.go_field")
                TutorialService.STEP_MERGE:
                        if on_field:
                                text = Loc.t("tutorial.merge.text")
                        else:
                                text = Loc.t("tutorial.go_field")
                TutorialService.STEP_ORDER:
                        if on_field:
                                text = Loc.t("tutorial.order.text")
                                target_card = _first_visible_card()
                        else:
                                text = Loc.t("tutorial.go_field")
                TutorialService.STEP_REPAIR:
                        if on_field:
                                if not GameState.orders.is_completed("story_03"):
                                        # remove_boxes ещё недоступен: объясняем,
                                        # что сначала нужно выполнить заказы до story_03
                                        text = Loc.t("tutorial.repair.need_orders")
                                elif GameState.player.stars < 1:
                                        text = Loc.t("tutorial.repair.need_stars")
                                else:
                                        # звезда есть и story_03 выполнен: открыть мастерскую
                                        text = Loc.t("tutorial.repair.go")
                                        mark_workshop = true
                        else:
                                text = Loc.t("tutorial.repair.room")
                                mark_room = true
                _:
                        # неизвестный шаг (не должен возникать): без подсказки
                        _hide_all()
                        return
        hint_title.text = title
        hint_title.visible = false
        hint_label.text = text
        visible = true
        hint_panel.visible = not inventory_open
        _panel_h = hint_panel.get_combined_minimum_size().y
        hint_panel.size = Vector2(PANEL_WIDTH, _panel_h)
        _place_panel()
        # подсветки целей (идемпотентные сеттеры; -1/false — снять)
        if board_view != null:
                board_view.set_tutorial_cell(target_cell)
        for i in range(order_cards.size()):
                var card: OrderCardView = order_cards[i]
                if card != null:
                        card.set_tutorial_mark(i == target_card)
        if room_screen != null:
                room_screen.set_tutorial_mark(mark_room)
        if hud != null:
                hud.set_tutorial_mark(mark_workshop)


## Полное скрытие (finished/skipped): панель и все подсветки исчезают.
func _hide_all() -> void:
        visible = false
        if hint_panel != null:
                hint_panel.visible = false
        if board_view != null:
                board_view.set_tutorial_cell(-1)
        for card in order_cards:
                if card != null:
                        (card as OrderCardView).set_tutorial_mark(false)
        if room_screen != null:
                room_screen.set_tutorial_mark(false)
        if hud != null:
                hud.set_tutorial_mark(false)


# ---------------------------------------------------------------- размещение и цели

## Позиция панели: на поле — снизу (генератор и карточки заказов сверху,
## не закрываются); в комнате — над карточкой ремонта (кнопка ремонта
## остаётся видимой и нажимаемой).
func _place_panel() -> void:
        if hint_panel == null or not visible or not hint_panel.visible:
                return
        var x: float = maxf((size.x - PANEL_WIDTH) * 0.5, 0.0)
        var y: float
        var room_mode: bool = room_screen != null and room_screen.visible \
                        and room_screen.card != null and room_screen.card.visible
        if room_mode:
                # над карточкой ремонта, но не выше нижней границы HUD
                var card_top: float = _local_y(room_screen.card.get_global_rect().position.y)
                y = card_top - _panel_h - 12.0
                if hud != null and hud.is_visible_in_tree():
                        var hud_bottom: float = _local_y(hud.get_global_rect().end.y)
                        y = maxf(y, hud_bottom + TOP_LIMIT_OVER_HUD)
        else:
                y = size.y - _panel_h - BOTTOM_MARGIN
                if bottom_nav != null and bottom_nav.is_visible_in_tree():
                        y = _local_y(bottom_nav.get_global_rect().position.y) - _panel_h - 8.0
        y = clampf(y, 0.0, maxf(size.y - _panel_h - BOTTOM_MARGIN, 0.0))
        var p := Vector2(x + SIDE_MARGIN * 0.0, y)
        if _panel_pos.distance_to(p) > 0.5:
                _panel_pos = p
                hint_panel.position = p


func _local_y(global_y: float) -> float:
        return global_y - get_global_rect().position.y


## Клетка генератора workshop_box (цель шага generator) или -1.
func _generator_cell_index() -> int:
        if GameState.get_generator_service(TutorialService.TUTORIAL_GENERATOR_ID) == null:
                return -1
        return GameState.board.find_generator_index(TutorialService.TUTORIAL_GENERATOR_ID)


## Первая видимая карточка активного заказа (цель шага order) или -1.
func _first_visible_card() -> int:
        for i in range(order_cards.size()):
                var card: OrderCardView = order_cards[i]
                if card != null and card.order_id != "" and card.is_visible_in_tree():
                        return i
        return -1
