extends Control
## Корневой экран игры: лёгкий двухстрочный HUD, три заказа с портретами,
## крупное merge-поле 6×8 и компактная строка генераторов. Подробная
## подсказка предмета — отдельный нижний слой поверх поля, поэтому открытие
## и закрытие цепочки не меняют геометрию основного экрана.
## Экран комнаты переключается ВНУТРИ этого UI (кнопки «Мастерская»/
## «К полю»): GameState остаётся единственным autoload, поле, генераторы
## и заказы не сбрасываются, второй BoardModel/GameState не создаётся.
## Подписки устанавливаются один раз — возврат на экран их не дублирует.
## Три карточки используют один класс OrderCardView; длинная реплика
## показывается во всплывающей панели по нажатию на карточку. После всех 30 сюжетных
## заказов их место занимают три сохраняемых повторяющихся заказа;
## сообщения конца истории показываются только при неожиданно пустом окне
## и не блокируют продолжение игры.
## Когда окно пустое, но сюжет не закончен (заказы ждут ремонта) —
## подсказка с переходом в мастерскую.
## Учтены безопасные зоны, кнопки от 48 логических пикселей,
## на широком экране контент остаётся центрированной колонкой.

const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const ORDER_SCENE := preload("res://scenes/ui/order_card.tscn")
const BOARD_SCENE := preload("res://scenes/merge/merge_board.tscn")
## Максимум одновременно доступных заказов (сюжетное окно).
const ORDER_CARDS_MAX := 3
## Компактная строка генераторов; подробная подсказка рисуется отдельным слоем.
const INFO_AREA_HEIGHT := 68.0
const ITEM_INFO_HEIGHT := 250.0
## Состояния demo-сценария --screenshot-inventory (этап 6).
const INVENTORY_DEMO_STATES := ["empty", "two", "three", "return"]
## Состояния demo-сценария --screenshot-tutorial (этап 7).
const TUTORIAL_DEMO_STATES := ["generator", "merge", "order", "repair", "finished"]
## Состояния demo-сценария --screenshot-daily (этап 8).
const DAILY_DEMO_STATES := ["available", "claimed"]
## Состояния demo-сценария --screenshot-ads (этап 9).
const ADS_DEMO_STATES := ["rewarded", "interstitial", "menu", "after"]
## Состояния demo-сценария --screenshot-cloud (этап 10; этап 11.1 —
## delete/delete_error: тестовый стенд удаления с отложенным Promise).
const CLOUD_DEMO_STATES := ["unavailable", "cloud_newer", "conflict", "synced", "delete", "delete_error"]

var safe_area: Control
var hud: Hud
var orders_row: HBoxContainer
var order_cards: Array[OrderCardView] = []
var all_done_label: Label
var board_view: MergeBoardView
var info_area: Control
var status_label: Label
var neutral_info_panel: PanelContainer
var neutral_generator_labels: Dictionary = {}
var neutral_generator_panels: Dictionary = {}
var item_info_panel: PanelContainer
var item_info_title: Label
var item_info_description: Label
var item_info_level_hint: Label
var item_info_source: Label
var item_info_chain: HBoxContainer
var selected_info_item_id := ""
var selected_info_generator_id := ""
var toast_label: Label
## Подсказка «заказы ждут ремонта» / «остался финальный ремонт»
## (окно пустое, история не завершена полностью).
var repair_hint: PanelContainer
## Текст подсказки — меняется в зависимости от состояния истории.
var repair_hint_text: Label
## Экран комнаты (слоистый preview + карточка следующего ремонта).
var room_screen: RoomScreen
## Экран декора (этап 5): открывается с завершённого экрана комнаты.
var decor_screen: DecorScreen
## Панель инвентаря (этап 6): три слота, открывается/закрывается на
## экране поля, не перекрывает комнату и декор.
var inventory_panel: InventoryPanel
## Оверлей обучения (этап 7): плавающая панель с подсказкой, кнопка
## «Пропустить», зелёные подсветки цели; не блокирует ввод и не меняет
## геометрию остальных экранов.
var tutorial_overlay: TutorialOverlay
## Экран ежедневной награды (этап 8): модальная надстройка, строится
## один раз, включается видимостью; открывается из пункта меню
## «Ежедневная награда».
var daily_screen: DailyRewardScreen
## Панель облачного сохранения (этап 10): модальная надстройка,
## строится один раз, включается видимостью; открывается из пункта
## меню «Облачное сохранение». При NullCloudSaveProvider честно
## показывает «Облако недоступно на этой платформе».
var cloud_panel: CloudSavePanel
## Нижний отступ панели (виден только при открытой панели).
var inventory_bottom_spacer: Control
var board_wrap: Control
var bottom_nav: HBoxContainer
var inventory_count: Label
var bottom_buttons: Array[Button] = []
## Текущий режим: false — merge-поле, true — комната.
var in_room := false
## Панель инвентаря открыта (выбор предметов на поле разрешён).
var inventory_open := false
## Клетка поля с выбранным предметом (-1 — не выбран).
var selected_board_cell := -1
## Слот инвентаря с выбранным предметом (-1 — не выбран).
var selected_inventory_slot := -1

var _toast_tween: Tween
var _full_hint: Label
var _reward_panel: PanelContainer
var _reward_timer: Timer
var _reward_totals: Dictionary = {}
var _reward_values: Dictionary = {}
var _status_accum := 1.0


func _ready() -> void:
        theme = AppTheme.make_default()
        mouse_filter = MOUSE_FILTER_STOP
        _build_background()
        _build_layout()
        _connect_state()
        refresh_all()
        _apply_safe_area()
        get_viewport().size_changed.connect(_on_viewport_layout_changed)
        call_deferred("_layout_board")
        # начальное состояние безопасного момента для interstitial (этап 9)
        _update_ads_ui_safe()
        # этап 11: сообщить платформе готовность игры (LoadingAPI.ready()
        # для Яндекс Игр) — UI построен, экранов загрузки нет; отложенно,
        # чтобы кадр отрисовался до сообщения
        call_deferred("_notify_game_ready")
        _maybe_screenshot()


## Игра готова к взаимодействию (этап 11): GameState решает по платформе
## (Яндекс Игры — LoadingAPI.ready(); нативные сборки не требуют SDK).
func _notify_game_ready() -> void:
        GameState.game_ready()


func _build_background() -> void:
        var gradient := Gradient.new()
        gradient.set_color(0, AppTheme.COLOR_BG_TOP)
        gradient.set_color(1, AppTheme.COLOR_BG_BOTTOM)
        var texture := GradientTexture2D.new()
        texture.gradient = gradient
        texture.width = 16
        texture.height = 256
        texture.fill_from = Vector2(0.0, 0.0)
        texture.fill_to = Vector2(0.0, 1.0)
        var bg := TextureRect.new()
        bg.name = "WarmBackground"
        bg.texture = texture
        bg.set_anchors_preset(PRESET_FULL_RECT)
        bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        bg.stretch_mode = TextureRect.STRETCH_SCALE
        bg.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(bg)


func _build_layout() -> void:
        safe_area = Control.new()
        safe_area.name = "SafeArea"
        safe_area.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(safe_area)

        # колонка интерфейса: горизонтально центрируется (фиксированная ширина
        # на широких экранах), вертикально занимает всю безопасную зону —
        # HUD сверху, статус снизу, поле центрируется в оставшемся месте
        var hcenter := HBoxContainer.new()
        hcenter.set_anchors_preset(PRESET_FULL_RECT)
        hcenter.mouse_filter = MOUSE_FILTER_IGNORE
        safe_area.add_child(hcenter)

        var lspacer := Control.new()
        lspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        lspacer.mouse_filter = MOUSE_FILTER_IGNORE
        hcenter.add_child(lspacer)

        var col := VBoxContainer.new()
        col.add_theme_constant_override("separation", 4)
        col.mouse_filter = MOUSE_FILTER_IGNORE
        col.custom_minimum_size = Vector2(660.0, 0.0)
        col.size_flags_vertical = Control.SIZE_EXPAND_FILL
        hcenter.add_child(col)

        var rspacer := Control.new()
        rspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        rspacer.mouse_filter = MOUSE_FILTER_IGNORE
        hcenter.add_child(rspacer)

        hud = HUD_SCENE.instantiate() as Hud
        col.add_child(hud)
        hud.settings_requested.connect(_open_settings)
        hud.workshop_requested.connect(func() -> void: show_room(true))

        # ряд компактных карточек заказов (скрытые карточки не занимают место)
        orders_row = HBoxContainer.new()
        orders_row.add_theme_constant_override("separation", 10)
        orders_row.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(orders_row)
        for i in range(ORDER_CARDS_MAX):
                var card := ORDER_SCENE.instantiate() as OrderCardView
                card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                card.message_requested.connect(_show_toast)
                card.item_info_requested.connect(show_item_info)
                orders_row.add_child(card)
                order_cards.append(card)

        # сообщение после завершения всей истории (story_30 + все ремонты)
        all_done_label = Label.new()
        all_done_label.text = Loc.t("orders.all_done")
        all_done_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        all_done_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        all_done_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        all_done_label.add_theme_font_size_override("font_size", 22)
        all_done_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        all_done_label.custom_minimum_size = Vector2(0.0, 84.0)
        all_done_label.mouse_filter = MOUSE_FILTER_IGNORE
        all_done_label.visible = false
        col.add_child(all_done_label)

        # подсказка: окно заказов пустое, но сюжет не закончен —
        # заказы ждут ремонта комнаты (например, после story_06/story_12
        # для открытия wood/baking нужны remove_boxes+clean_floor и т.д.)
        repair_hint = PanelContainer.new()
        repair_hint.visible = false
        repair_hint.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(repair_hint)
        var hint_row := HBoxContainer.new()
        hint_row.add_theme_constant_override("separation", 12)
        hint_row.mouse_filter = MOUSE_FILTER_IGNORE
        repair_hint.add_child(hint_row)
        var hint_text := Label.new()
        hint_text.text = Loc.t("orders.repair_hint")
        hint_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        hint_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        hint_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        hint_text.mouse_filter = MOUSE_FILTER_IGNORE
        hint_row.add_child(hint_text)
        repair_hint_text = hint_text
        var hint_button := Button.new()
        hint_button.text = Loc.t("orders.go_repair")
        hint_button.custom_minimum_size = Vector2(210.0, 56.0)
        hint_button.pressed.connect(func() -> void: show_room(true))
        hint_row.add_child(hint_button)

        board_wrap = Control.new()
        board_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
        board_wrap.mouse_filter = MOUSE_FILTER_IGNORE
        board_wrap.clip_contents = true
        col.add_child(board_wrap)

        board_view = BOARD_SCENE.instantiate() as MergeBoardView
        board_wrap.add_child(board_view)
        board_wrap.resized.connect(_layout_board)

        # панель инвентаря (этап 6): нижняя выдвижная часть колонки,
        # поле остаётся полностью видимым; заказы и нижняя навигация
        # временно скрываются, чтобы крупное поле и слоты помещались;
        # снизу — переключаемый отступ до края экрана
        inventory_panel = InventoryPanel.new()
        inventory_panel.visible = false
        inventory_panel.close_requested.connect(func() -> void: toggle_inventory(false))
        inventory_panel.slot_pressed.connect(_on_inventory_slot_pressed)
        inventory_panel.to_field_requested.connect(_on_inventory_to_field)
        col.add_child(inventory_panel)

        inventory_bottom_spacer = Control.new()
        inventory_bottom_spacer.custom_minimum_size = Vector2(0.0, 12.0)
        inventory_bottom_spacer.mouse_filter = MOUSE_FILTER_IGNORE
        inventory_bottom_spacer.visible = false
        col.add_child(inventory_bottom_spacer)

        info_area = Control.new()
        info_area.name = "InfoArea"
        info_area.custom_minimum_size = Vector2(0.0, INFO_AREA_HEIGHT)
        info_area.mouse_filter = MOUSE_FILTER_IGNORE
        info_area.clip_contents = true
        col.add_child(info_area)
        status_label = Label.new()
        status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        status_label.mouse_filter = MOUSE_FILTER_IGNORE
        status_label.custom_minimum_size = Vector2(0.0, 36.0)
        status_label.add_theme_font_size_override("font_size", 24)
        status_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        status_label.anchor_right = 1.0
        status_label.offset_bottom = 40.0
        info_area.add_child(status_label)
        _build_neutral_info_panel(info_area)
        _build_item_info_panel(safe_area)

        # экран комнаты: скрывается/показывается целиком, строится один раз
        room_screen = RoomScreen.new()
        room_screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
        room_screen.visible = false
        room_screen.back_requested.connect(func() -> void: show_room(false))
        room_screen.repair_requested.connect(_on_repair_requested)
        room_screen.decor_requested.connect(func() -> void: show_decor(true))
        col.add_child(room_screen)

        # экран декора (этап 5): строится один раз, открывается только с
        # завершённого экрана комнаты (кнопка «Декор» после finish_workshop)
        decor_screen = DecorScreen.new()
        decor_screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
        decor_screen.visible = false
        decor_screen.back_requested.connect(func() -> void: show_decor(false))
        col.add_child(decor_screen)

        bottom_nav = HBoxContainer.new()
        bottom_nav.name = "BottomNavigation"
        bottom_nav.add_theme_constant_override("separation", 8)
        bottom_nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
        col.add_child(bottom_nav)
        var nav_definitions := [
                ["icon_board", Loc.t("hud.field")],
                ["icon_workshop", Loc.t("hud.workshop")],
                ["icon_inventory", "Инвентарь"],
                ["icon_daily", Loc.t("hud.reward")],
        ]
        var nav_font := AppTheme.default_font()
        var nav_min_width := 0.0
        for definition in nav_definitions:
                var text_width := nav_font.get_string_size(String(definition[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
                nav_min_width = maxf(nav_min_width, ceilf(text_width) + 16.0)
        for i in range(nav_definitions.size()):
                var definition: Array = nav_definitions[i]
                var button := Button.new()
                button.custom_minimum_size = Vector2(nav_min_width, 84.0)
                button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                button.size_flags_stretch_ratio = 1.0
                button.tooltip_text = String(definition[1])
                var content := VBoxContainer.new()
                content.name = "Content"
                content.set_anchors_preset(PRESET_FULL_RECT)
                content.offset_left = 2.0
                content.offset_top = 6.0
                content.offset_right = -2.0
                content.offset_bottom = -6.0
                content.alignment = BoxContainer.ALIGNMENT_CENTER
                content.add_theme_constant_override("separation", 2)
                content.mouse_filter = MOUSE_FILTER_IGNORE
                button.add_child(content)
                var icon := AppTheme.make_icon(String(definition[0]), 40.0)
                icon.name = "Icon"
                content.add_child(icon)
                if i == 2:
                        inventory_count = Label.new()
                        inventory_count.name = "InventoryCount"
                        inventory_count.mouse_filter = MOUSE_FILTER_IGNORE
                        inventory_count.add_theme_font_size_override("font_size", 24)
                        inventory_count.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
                        inventory_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
                        inventory_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                        icon.add_child(inventory_count)
                        inventory_count.position = Vector2(42, 0)
                        inventory_count.size = Vector2(54, 40)
                var label := Label.new()
                label.name = "Text"
                label.text = String(definition[1])
                label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                label.add_theme_font_size_override("font_size", 20)
                label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
                AppTheme.apply_button(button, "secondary")
                label.mouse_filter = MOUSE_FILTER_IGNORE
                content.add_child(label)
                bottom_nav.add_child(button)
                bottom_buttons.append(button)
        hud.bind_workshop(bottom_buttons[1])
        bottom_buttons[0].pressed.connect(func() -> void: show_room(false))
        bottom_buttons[1].pressed.connect(func() -> void: show_room(true))
        bottom_buttons[2].pressed.connect(func() -> void:
                if in_room:
                        show_room(false)
                toggle_inventory(not inventory_open))
        bottom_buttons[3].pressed.connect(func() -> void: show_daily(true))
        _refresh_bottom_nav()

        toast_label = Label.new()
        toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        toast_label.add_theme_font_size_override("font_size", 24)
        toast_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        toast_label.mouse_filter = MOUSE_FILTER_IGNORE
        toast_label.modulate = Color(1.0, 1.0, 1.0, 0.0)
        toast_label.anchor_left = 0.5
        toast_label.anchor_right = 0.5
        toast_label.anchor_top = 1.0
        toast_label.anchor_bottom = 1.0
        toast_label.offset_left = -280.0
        toast_label.offset_right = 280.0
        toast_label.offset_top = -180.0
        toast_label.offset_bottom = -126.0
        safe_area.add_child(toast_label)

        # оверлей обучения (этап 7): последний ребёнок safe_area — рисуется
        # поверх остального, но не перехватывает ввод (только кнопка
        # «Пропустить» обрабатывает нажатия)
        tutorial_overlay = TutorialOverlay.new()
        tutorial_overlay.setup(board_view, order_cards, room_screen, hud, bottom_nav)
        tutorial_overlay.skip_requested.connect(func() -> void: GameState.skip_tutorial())
        safe_area.add_child(tutorial_overlay)

        # перетаскивание меняет безопасный момент для interstitial (этап 9):
        # во время drag показ запрещён, после завершения — пересчёт
        board_view.drag.drag_started.connect(
                        func(_i: int, _it: ItemInstance) -> void: _update_ads_ui_safe())
        board_view.drag.drag_ended.connect(
                        func(_r: Dictionary) -> void: _update_ads_ui_safe())

        # экран ежедневной награды (этап 8): строится после оверлея —
        # рисуется над ним; при открытом экране подсказка временно
        # скрывается целиком (_refresh_tutorial), кнопки экрана не
        # перекрываются; при закрытии STOP-слой исчезает (visible=false)
        daily_screen = DailyRewardScreen.new()
        daily_screen.close_requested.connect(func() -> void: show_daily(false))
        daily_screen.claim_requested.connect(_on_daily_claim_pressed)
        safe_area.add_child(daily_screen)

        # панель облачного сохранения (этап 10): последняя надстройка
        # safe_area — подтверждения и сообщения облака рисуются поверх
        # остального UI; панель учитывается в безопасном моменте
        # interstitial (_update_ads_ui_safe), при закрытии STOP-слой
        # исчезает (visible=false), идущая операция продолжает жить
        # в CloudSaveService — панель можно закрыть в любой момент
        cloud_panel = CloudSavePanel.new()
        cloud_panel.close_requested.connect(func() -> void: show_cloud(false))
        safe_area.add_child(cloud_panel)


func _build_neutral_info_panel(parent: Control) -> void:
        neutral_info_panel = PanelContainer.new()
        neutral_info_panel.name = "NeutralInfoPanel"
        neutral_info_panel.mouse_filter = MOUSE_FILTER_IGNORE
        neutral_info_panel.clip_contents = true
        neutral_info_panel.set_anchors_preset(PRESET_FULL_RECT)
        neutral_info_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
        parent.add_child(neutral_info_panel)
        var row := HBoxContainer.new()
        row.add_theme_constant_override("separation", 8)
        row.mouse_filter = MOUSE_FILTER_IGNORE
        neutral_info_panel.add_child(row)
        _full_hint = Label.new()
        _full_hint.name = "NeutralHint"
        _full_hint.text = "Поле заполнено. Освободите клетку"
        AppTheme.apply_label(_full_hint, "body", 21)
        _full_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _full_hint.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
        _full_hint.mouse_filter = MOUSE_FILTER_IGNORE
        neutral_info_panel.add_child(_full_hint)
        _build_reward_panel()
        for generator_id in [GameState.GENERATOR_ID, GameState.GENERATOR_PANTRY]:
                var svc := GameState.get_generator_service(generator_id)
                if svc == null:
                        continue
                var generator_panel := PanelContainer.new()
                generator_panel.name = "Generator_" + generator_id
                generator_panel.custom_minimum_size = Vector2(0.0, 60.0)
                generator_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                generator_panel.mouse_filter = MOUSE_FILTER_IGNORE
                AppTheme.apply_panel(generator_panel, "generator_ready")
                row.add_child(generator_panel)
                neutral_generator_panels[generator_id] = generator_panel
                var generator_row := HBoxContainer.new()
                generator_row.custom_minimum_size = Vector2(0.0, 56.0)
                generator_row.add_theme_constant_override("separation", 8)
                generator_row.mouse_filter = MOUSE_FILTER_IGNORE
                generator_panel.add_child(generator_row)
                var icon := AppTheme.make_texture_icon(
                        SpriteLoader.load_sprite(svc.definition.sprite_path), 44.0)
                icon.name = "Icon"
                generator_row.add_child(icon)
                var label := Label.new()
                label.name = "Status"
                label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
                label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
                AppTheme.apply_label(label, "body", 18)
                label.mouse_filter = MOUSE_FILTER_IGNORE
                generator_row.add_child(label)
                neutral_generator_labels[generator_id] = label


func _build_item_info_panel(parent: Control) -> void:
        item_info_panel = PanelContainer.new()
        item_info_panel.name = "ItemInfoPanel"
        item_info_panel.visible = false
        item_info_panel.mouse_filter = MOUSE_FILTER_STOP
        item_info_panel.clip_contents = true
        item_info_panel.anchor_right = 1.0
        item_info_panel.anchor_top = 1.0
        item_info_panel.anchor_bottom = 1.0
        item_info_panel.offset_left = 24.0
        item_info_panel.offset_right = -24.0
        item_info_panel.offset_top = -92.0 - ITEM_INFO_HEIGHT
        item_info_panel.offset_bottom = -92.0
        item_info_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
        item_info_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
        AppTheme.apply_panel(item_info_panel, "info")
        parent.add_child(item_info_panel)
        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", 10)
        margin.add_theme_constant_override("margin_right", 10)
        margin.add_theme_constant_override("margin_top", 2)
        margin.add_theme_constant_override("margin_bottom", 2)
        margin.mouse_filter = MOUSE_FILTER_IGNORE
        item_info_panel.add_child(margin)
        var vb := VBoxContainer.new()
        vb.add_theme_constant_override("separation", 0)
        vb.mouse_filter = MOUSE_FILTER_IGNORE
        margin.add_child(vb)
        var header := HBoxContainer.new()
        header.add_theme_constant_override("separation", 8)
        header.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(header)
        item_info_title = Label.new()
        AppTheme.apply_label(item_info_title, "item_name")
        item_info_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        item_info_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        item_info_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        item_info_title.max_lines_visible = 2
        item_info_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        item_info_title.mouse_filter = MOUSE_FILTER_IGNORE
        header.add_child(item_info_title)
        var close_button := UiCloseButton.new()
        close_button.name = "CloseItemInfo"
        close_button.tooltip_text = Loc.t("info.close")
        close_button.pressed.connect(close_item_info)
        header.add_child(close_button)
        item_info_description = Label.new()
        AppTheme.apply_label(item_info_description, "secondary")
        item_info_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        item_info_description.max_lines_visible = 2
        item_info_description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        item_info_description.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(item_info_description)
        item_info_level_hint = Label.new()
        AppTheme.apply_label(item_info_level_hint, "body", 20)
        item_info_level_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        item_info_level_hint.max_lines_visible = 1
        item_info_level_hint.mouse_filter = MOUSE_FILTER_IGNORE
        item_info_level_hint.visible = false
        vb.add_child(item_info_level_hint)
        item_info_source = Label.new()
        AppTheme.apply_label(item_info_source, "secondary")
        item_info_source.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        item_info_source.max_lines_visible = 1
        item_info_source.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        item_info_source.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(item_info_source)
        item_info_chain = HBoxContainer.new()
        item_info_chain.custom_minimum_size = Vector2(0.0, 88.0)
        item_info_chain.alignment = BoxContainer.ALIGNMENT_CENTER
        item_info_chain.add_theme_constant_override("separation", 2)
        item_info_chain.mouse_filter = MOUSE_FILTER_IGNORE
        vb.add_child(item_info_chain)


func _on_viewport_layout_changed() -> void:
        _apply_safe_area()
        call_deferred("_layout_board")


func _layout_board() -> void:
        if board_wrap == null or board_view == null:
                return
        var full_size := Vector2(board_view.BOARD_W, board_view.BOARD_H)
        if board_wrap.size.x < 1.0 or board_wrap.size.y < 1.0:
                return
        var factor := minf(1.0, minf(board_wrap.size.x / full_size.x, board_wrap.size.y / full_size.y))
        factor = maxf(factor, 0.1)
        board_view.scale = Vector2.ONE * factor
        board_view.size = full_size
        board_view.position = (board_wrap.size - full_size * factor) * 0.5


func show_item_info(item_id: String, quote: String = "") -> void:
        var def := GameState.registry.get_item(item_id)
        if def == null or item_info_panel == null:
                return
        if board_view.drag.is_active():
                board_view.cancel_drag()
        selected_info_item_id = item_id
        selected_info_generator_id = ""
        item_info_title.text = Loc.t("info.item_level") % [def.display_name, def.level]
        if def.has_next():
                var next_def := GameState.registry.get_item(def.next_item_id)
                if next_def != null:
                        item_info_description.text = Loc.t("info.merge_next") % [def.display_name, next_def.display_name]
                if quote != "":
                        item_info_description.text = "«%s»" % quote
        else:
                item_info_description.text = Loc.t("info.final_description." + def.chain)
        item_info_level_hint.visible = not def.has_next()
        item_info_level_hint.text = Loc.t("info.max_level") if not def.has_next() else ""
        var source := GameState.registry.source_generator_for_item(item_id)
        item_info_source.text = Loc.t("info.source") % source.display_name if source != null else Loc.t("info.source_unknown")
        _rebuild_item_chain(def.chain)
        item_info_panel.visible = true
        neutral_info_panel.visible = false
        status_label.visible = false
        board_view.set_chain_hint(item_id)
        board_view.details_open = true
        _refresh_tutorial()


func _refresh_generator_title(generator_id: String) -> void:
        var full := GameState.board.free_cell_count() == 0
        item_info_title.text = _full_hint.text if full else GameState.generator_status_text(generator_id)
        item_info_source.visible = full
        if full:
                var svc := GameState.get_generator_service(generator_id)
                item_info_source.text = "%s · %d/%d" % [svc.definition.display_name,
                                GameState.generator_display_charges(generator_id), svc.definition.max_charges]


func show_generator_info(generator_id: String) -> void:
        if board_view != null:
                board_view.interrupt_feedback()
        if GameState.get_generator_service(generator_id) == null or item_info_panel == null:
                return
        selected_info_item_id = ""
        selected_info_generator_id = generator_id
        item_info_description.text = Loc.t("info.generator_hint")
        item_info_level_hint.visible = false
        item_info_level_hint.text = ""
        item_info_source.text = ""
        item_info_source.visible = false
        _refresh_generator_title(generator_id)
        item_info_chain.visible = false
        item_info_panel.visible = true
        neutral_info_panel.visible = false
        status_label.visible = false
        board_view.set_chain_hint("")
        board_view.details_open = true
        _refresh_tutorial()


func _rebuild_item_chain(chain_id: String) -> void:
        for child in item_info_chain.get_children():
                item_info_chain.remove_child(child)
                child.queue_free()
        var chain := GameState.registry.chain_items(chain_id)
        for i in range(chain.size()):
                if i > 0:
                        var arrow := Label.new()
                        arrow.text = "→"
                        arrow.custom_minimum_size = Vector2(18.0, 58.0)
                        arrow.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
                        arrow.add_theme_font_size_override("font_size", 22)
                        arrow.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
                        arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                        arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
                        arrow.mouse_filter = MOUSE_FILTER_IGNORE
                        item_info_chain.add_child(arrow)
                var slot := VBoxContainer.new()
                slot.custom_minimum_size = Vector2(82.0, 88.0)
                slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
                slot.add_theme_constant_override("separation", 0)
                slot.mouse_filter = MOUSE_FILTER_IGNORE
                item_info_chain.add_child(slot)
                var view := ItemView.new()
                view.custom_minimum_size = Vector2(58.0, 58.0)
                view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
                view.trim_transparent = true
                view.setup(null, chain[i])
                view.mouse_filter = MOUSE_FILTER_IGNORE
                slot.add_child(view)
                var level := Label.new()
                level.text = "ур. %d" % chain[i].level
                level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                AppTheme.apply_label(level, "level")
                level.mouse_filter = MOUSE_FILTER_IGNORE
                slot.add_child(level)
        item_info_chain.visible = true
        item_info_source.visible = true


func close_item_info() -> void:
        selected_info_item_id = ""
        selected_info_generator_id = ""
        if item_info_panel != null:
                item_info_panel.visible = false
        if board_view != null:
                board_view.set_chain_hint("")
                board_view.details_open = false
        _update_status()
        _refresh_tutorial()


func _connect_state() -> void:
        GameState.toast.connect(_show_toast)
        GameState.board.cell_changed.connect(_on_cell_status_changed)
        GameState.game_reset.connect(_dismiss_messages)
        GameState.orders.order_completed.connect(_on_order_completed)
        GameState.orders.state_changed.connect(func(_order_id: String) -> void: _refresh_orders())
        GameState.progression.chain_unlocked.connect(func(_chain: String) -> void: _refresh_orders())
        GameState.room.state_changed.connect(_on_room_state_changed)
        GameState.inventory_changed.connect(_on_inventory_changed)
        GameState.tutorial_changed.connect(_refresh_tutorial)
        GameState.daily_reward_changed.connect(_on_daily_reward_changed)
        GameState.cloud_changed.connect(_on_cloud_changed)
        GameState.game_loaded.connect(func(_n: bool) -> void: refresh_all())
        GameState.game_reset.connect(refresh_all)
        board_view.cell_tapped.connect(_on_board_cell_tapped)
        hud.inventory_requested.connect(func() -> void: toggle_inventory(not inventory_open))


func refresh_all() -> void:
        if item_info_panel != null and item_info_panel.visible:
                close_item_info()
        for card in order_cards:
                card.expanded = false
        _refresh_orders()
        _update_status()
        _update_inventory_indicators()
        _refresh_tutorial()
        _update_daily_badge()
        if daily_screen != null and daily_screen.visible:
                daily_screen.refresh()
        if in_room and room_screen != null:
                room_screen.refresh()


# ---------------------------------------------------------------- BACK (этап 12)

## Системная кнопка BACK (Android) и ui_cancel (десктоп-паритет).
## Иерархия закрытия — ровно один слой за нажатие:
##   1. открытый диалог-Window (меню, подтверждения, подтверждения облака)
##      -> закрыт штатным close_requested;
##   2. экран конфликта облака -> закрыт = «оставить локальный прогресс»
##      (штатная семантика закрытия панели: данные не пишутся, решение
##      CloudSaveService не подменяется);
##   3. облачная панель -> закрыта (идущая операция продолжает жить в
##      CloudSaveService — панель в любой момент можно открыть снова);
##   4. экран ежедневной награды -> закрыт;
##   5. экран декора -> возврат в комнату; экран комнаты -> возврат на поле;
##   6. панель инвентаря -> закрыта (выбор сбрасывается штатно);
##   7. всплывающая подсказка предмета -> закрыта без relayout поля;
##   8. идёт drag -> безопасная отмена (модель не меняется — предмет не
##      теряется и не дублируется);
##   9. главный экран -> предсказуемый выход: сохранение + quit. Прогресс
##      НЕ стирается, reset не выполняется.
## BACK никогда не закрывает игру «внезапно» из вложенного экрана: сначала
## закрываются все слои, и только на главном экране происходит выход.
## Тестовый крюк: back_exit_enabled=false заменяет реальный quit записью
## флага exit_requested (автотесты не завершают процесс).

var back_exit_enabled := true
## Действие последнего BACK (для автотестов): dialog/conflict/cloud/daily/
## decor/room/inventory/item_info/drag/exit.
var last_back_action := ""
## Флаг запроса выхода (устанавливается вместо quit при back_exit_enabled=false).
var exit_requested := false


func _notification(what: int) -> void:
        if what == NOTIFICATION_WM_GO_BACK_REQUEST:
                _handle_back_request()
        elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
                # потеря фокуса — безопасно отменяем перетаскивание
                # (GameState сохранил игру)
                if board_view != null:
                        board_view.cancel_drag()


func _unhandled_input(event: InputEvent) -> void:
        # Десктоп-паритет: ui_cancel (ESC) закрывает верхний слой. На Android
        # BACK приходит как NOTIFICATION_WM_GO_BACK_REQUEST, а не как input —
        # двойной обработки нет. Выход по ESC на десктопе не выполняется
        # (там закрытие окна штатное системное).
        if event.is_action_pressed("ui_cancel"):
                var action := _back_action()
                if action != "exit":
                        _execute_back_action(action)


func _handle_back_request() -> void:
        _execute_back_action(_back_action())


## Решение о действии BACK (без побочных эффектов — проверяется тестами).
func _back_action() -> String:
        var w := _top_visible_window()
        if w != null:
                return "dialog"
        if cloud_panel != null and cloud_panel.visible:
                if cloud_panel.find_child("CloudConflictDialog", true, false) != null:
                        return "conflict"
                return "cloud"
        if daily_screen != null and daily_screen.visible:
                return "daily"
        if decor_screen != null and decor_screen.visible:
                return "decor"
        if in_room and room_screen != null:
                return "room"
        if inventory_open:
                return "inventory"
        if item_info_panel != null and item_info_panel.visible:
                return "item_info"
        if board_view != null and board_view.drag != null \
                        and board_view.drag.is_active():
                return "drag"
        return "exit"


func _execute_back_action(action: String) -> void:
        last_back_action = action
        match action:
                "dialog":
                        var w := _top_visible_window()
                        if w != null:
                                # штатный путь закрытия: обработчики
                                # close_requested (queue_free / canceled)
                                w.close_requested.emit()
                                _update_ads_ui_safe()
                "conflict":
                        # закрытие экрана конфликта = «оставить локальный
                        # прогресс» (данные не пишутся — никакого скрытого
                        # download/upload, решение CloudSaveService не
                        # подменяется)
                        if cloud_panel != null:
                                cloud_panel.call("_close_conflict_dialog")
                "cloud":
                        show_cloud(false)
                "daily":
                        show_daily(false)
                "decor":
                        show_decor(false)
                "room":
                        show_room(false)
                "inventory":
                        toggle_inventory(false)
                "item_info":
                        close_item_info()
                "drag":
                        if board_view != null:
                                board_view.cancel_drag()
                                _update_ads_ui_safe()
                "exit":
                        # предсказуемый выход: прогресс сохранён, reset нет
                        exit_requested = true
                        GameState.save_now()
                        if back_exit_enabled:
                                get_tree().quit()


## Самый верхний видимый диалог среди потомков MainUI (меню, подтверждения,
## диалоги панели облака). Порядок дерева = порядок построения, последний
## видимый Window рисуется выше остальных.
func _top_visible_window() -> Window:
        var top: Window = null
        var stack: Array = [self]
        while not stack.is_empty():
                var node: Node = stack.pop_back()
                for child in node.get_children():
                        if child is AcceptDialog and (child as AcceptDialog).visible:
                                top = child
                        stack.push_back(child)
        return top


# ---------------------------------------------------------------- переключение экранов

## Переход между merge-полем и комнатой. Состояние поля, генераторов и
## заказов не сбрасывается: меняется только видимость частей интерфейса.
## Повторные переходы не создают подписок и не требуют перезапуска.
func show_room(show: bool) -> void:
        if room_screen == null:
                return
        # инвентарь — инструмент экрана поля: при входе в комнату закрывается
        # и не перекрывает управление комнаты/декора
        if show:
                toggle_inventory(false)
                close_item_info()
        if in_room != show:
                _dismiss_messages()
        in_room = show
        # комната и декор — взаимоисключающие режимы внутри одной колонки
        if decor_screen != null:
                decor_screen.visible = false
        orders_row.visible = not show
        board_wrap.visible = not show
        info_area.visible = not show
        status_label.visible = not show
        # сообщения над полем (все заказы / подсказка о ремонте) — только
        # в режиме поля
        all_done_label.visible = not show and all_done_label.visible
        repair_hint.visible = false if show else repair_hint.visible
        room_screen.visible = show
        if show:
                # перетаскивание на скрытом поле бессмысленно — снимаем
                board_view.interrupt_feedback()
                room_screen.refresh()
        else:
                _refresh_orders()
                _update_status()
                call_deferred("_layout_board")
        _refresh_tutorial()
        _refresh_bottom_nav()
        # комната/декор — не безопасный момент для interstitial (этап 9)
        _update_ads_ui_safe()


func _refresh_bottom_nav() -> void:
        for i in range(bottom_buttons.size()):
                var button := bottom_buttons[i]
                var active := (i == 0 and not in_room) or (i == 1 and in_room)
                var label := button.find_child("Text", true, false) as Label
                if label != null:
                        label.add_theme_color_override("font_color",
                                        AppTheme.COLOR_TEXT if active else AppTheme.COLOR_TEXT_SOFT)
                if i == 1:
                        button.set_meta("room_active", in_room)
                        active = active or hud.tutorial_marked
                AppTheme.set_button_selected(button, active)


## Переход между комнатой и экраном декора (этап 5). Состояние поля,
## генераторов, заказов и комнаты не меняется — переключается только
## видимость двух экранов внутри колонки. Декор доступен только после
## finish_workshop: открытие экрана из UI не открывает сам декор.
func show_decor(show: bool) -> void:
        if decor_screen == null:
                return
        if show and not GameState.is_decor_unlocked():
                return
        toggle_inventory(false)
        if room_screen != null:
                room_screen.visible = not show
        if decor_screen.visible != show:
                _dismiss_messages()
        decor_screen.visible = show
        if show:
                decor_screen.refresh()
        elif room_screen != null:
                room_screen.refresh()
        _refresh_tutorial()
        _update_ads_ui_safe()


func _on_room_state_changed() -> void:
        # после ремонта комната меняется без смены геометрии; на merge-поле
        # подсказка и карточки заказов обновляются при возврате
        if in_room and room_screen != null:
                room_screen.refresh()
        else:
                _refresh_orders()
        _refresh_tutorial()


# ---------------------------------------------------------------- инвентарь (этап 6)

## Открыть/закрыть панель инвентаря. Состояние поля не меняется; при
## открытии включается режим выбора (перетаскивание отключается — выбор
## не может случайно превратиться в жест), при закрытии выбор безопасно
## сбрасывается. В комнате и на декоре панель не открывается.
func toggle_inventory(open: bool) -> void:
        if inventory_panel == null:
                return
        if open == inventory_open:
                if not open:
                        _clear_selection()
                return
        if open and in_room:
                return
        _dismiss_messages()
        inventory_open = open
        hud.set_inventory_mode(open)
        if open:
                close_item_info()
                if board_view.drag.is_active():
                        board_view.cancel_drag()
                _clear_selection()
                board_view.set_selection_mode(true)
                inventory_panel.refresh()
                _update_inventory_visuals()
        else:
                _clear_selection()
                board_view.set_selection_mode(false)
        inventory_panel.visible = open
        if info_area != null:
                info_area.visible = not open and not in_room
        call_deferred("_layout_board")
        if orders_row != null:
                orders_row.visible = not open and not in_room
        if bottom_nav != null:
                bottom_nav.visible = not open
        if inventory_bottom_spacer != null:
                inventory_bottom_spacer.visible = open
        # строка состояния уступает место панели (поле остаётся доступным)
        if status_label != null and not in_room:
                status_label.visible = not open
        _update_inventory_indicators()
        _update_status()
        # подсказка обучения не перекрывает слоты инвентаря
        _refresh_tutorial()
        # открытый инвентарь — не безопасный момент для interstitial (этап 9)
        _update_ads_ui_safe()


## Индикатор заполнения на кнопке HUD + содержимое панели.
func _update_inventory_indicators() -> void:
        if hud != null:
                hud.set_inventory_count(GameState.get_inventory_used_count(), GameState.get_inventory_capacity())
        if inventory_count != null:
                inventory_count.text = "%d/%d" % [GameState.get_inventory_used_count(), GameState.get_inventory_capacity()]
                bottom_buttons[2].tooltip_text = Loc.t("hud.inventory") % [
                        GameState.get_inventory_used_count(), GameState.get_inventory_capacity()]
        if inventory_panel != null and inventory_open:
                inventory_panel.refresh()


## Безопасный сброс выбора (закрытие панели, завершённый перенос).
func _clear_selection() -> void:
        _select_board_cell(-1)
        _select_inventory_slot(-1)


## Выбрать предмет поля шалфейной рамкой (-1 — снять).
func _select_board_cell(index: int) -> void:
        selected_board_cell = index
        if board_view != null:
                board_view.set_selected_cell(index)
        _update_inventory_visuals()


## Выбрать предмет инвентаря рамкой слота (-1 — снять).
func _select_inventory_slot(slot: int) -> void:
        selected_inventory_slot = slot
        if inventory_panel != null:
                inventory_panel.set_selected(slot)
        _update_inventory_visuals()


## Согласованные подсказки: выбранный предмет поля подсвечивает свободные
## слоты, выбранный предмет инвентаря — свободные клетки поля.
func _update_inventory_visuals() -> void:
        if board_view != null:
                board_view.set_free_hint(selected_inventory_slot >= 0)
        if inventory_panel != null:
                inventory_panel.set_drop_hint(selected_board_cell >= 0)
        _update_inventory_hint()


func _update_inventory_hint() -> void:
        if inventory_panel == null:
                return
        var packed := GameState.get_inventory_used_count() >= GameState.get_inventory_capacity()
        var blocked := GameState.board.free_cell_count() == 0
        var key := "inventory.hint_select"
        if selected_inventory_slot >= 0:
                key = "inventory.hint_to_field"
                if blocked:
                        key = "inventory.hint_both_selected" if packed else "inventory.hint_blocked"
        elif packed and blocked:
                key = "inventory.hint_both"
        elif selected_board_cell >= 0:
                key = "inventory.hint_cancel_board" if packed else "inventory.hint_to_slot"
        elif packed:
                key = "inventory.hint_full"
        elif GameState.get_inventory_used_count() > 0 and GameState.board.count_items() == 0:
                key = "inventory.hint_empty_board"
        inventory_panel.set_hint(Loc.t(key))


## Инвентарь изменился (успешный перенос): обновить индикаторы и снять
## выбор, ставший недействительным.
func _on_inventory_changed() -> void:
        _update_inventory_indicators()
        if inventory_open:
                _update_inventory_hint()
        if selected_inventory_slot >= 0 \
                        and GameState.get_inventory_item(selected_inventory_slot) == null:
                _select_inventory_slot(-1)


## Нажатие на клетку поля в режиме выбора: выбор предмета для переноса
## в инвентарь либо возврат выбранного предмета инвентаря на свободную
## клетку. Генераторы и пустые клетки не выбираются.
func _on_board_cell_tapped(index: int) -> void:
        var cell := GameState.board.get_cell(index)
        if cell == null:
                return
        if not inventory_open:
                if cell.kind == BoardCell.Kind.ITEM and cell.item != null:
                        if item_info_panel.visible and selected_info_item_id == cell.item.item_id:
                                close_item_info()
                        else:
                                show_item_info(cell.item.item_id)
                elif cell.kind == BoardCell.Kind.GENERATOR:
                        if item_info_panel.visible and selected_info_generator_id == cell.generator_id:
                                close_item_info()
                        else:
                                show_generator_info(cell.generator_id)
                return
        # возврат выбранного предмета инвентаря на свободную клетку
        if selected_inventory_slot >= 0:
                if cell.kind == BoardCell.Kind.EMPTY:
                        var r: Dictionary = GameState.move_inventory_item_to_board(selected_inventory_slot, index)
                        if bool(r.ok):
                                _clear_selection()
                                _update_inventory_indicators()
                        else:
                                _show_inventory_error(r, false)
                else:
                        # занятая клетка или генератор — понятное сообщение
                        _show_toast(Loc.t("toast.inventory.cell_occupied"))
                return
        # выбор предмета поля (повторное нажатие снимает выбор)
        if cell.kind != BoardCell.Kind.ITEM or cell.item == null:
                return
        if selected_board_cell == index:
                _select_board_cell(-1)
                return
        _select_inventory_slot(-1)
        _select_board_cell(index)


## Нажатие на слот инвентаря: при выбранном предмете поля — перенос в этот
## слот; иначе выбор предмета слота для возврата (повторное нажатие
## снимает выбор).
func _on_inventory_slot_pressed(slot: int) -> void:
        if not inventory_open:
                return
        if selected_board_cell >= 0:
                # заполненный инвентарь — понятное сообщение сразу
                if GameState.get_inventory_used_count() >= GameState.get_inventory_capacity():
                        _show_toast(Loc.t("toast.inventory.full"))
                        return
                var r: Dictionary = GameState.move_board_item_to_inventory(selected_board_cell, slot)
                if bool(r.ok):
                        _clear_selection()
                        _update_inventory_indicators()
                else:
                        _show_inventory_error(r, true)
                return
        if GameState.get_inventory_item(slot) == null:
                return
        if selected_inventory_slot == slot:
                _select_inventory_slot(-1)
                return
        _select_inventory_slot(slot)


## Кнопка «На поле»: возврат выбранного предмета на первую свободную
## клетку (не заменяет прямой выбор клетки).
func _on_inventory_to_field(slot: int) -> void:
        var r: Dictionary = GameState.move_inventory_item_to_board(slot, -1)
        if bool(r.ok):
                _clear_selection()
                _update_inventory_indicators()
        else:
                _show_inventory_error(r, false)


## Понятные сообщения о неудачном переносе.
func _show_inventory_error(r: Dictionary, target_is_slot: bool) -> void:
        var reason := String(r.get("reason", ""))
        var key := "toast.inventory.generic"
        match reason:
                "inventory_full":
                        key = "toast.inventory.full"
                "board_full":
                        key = "toast.inventory.board_full"
                "occupied":
                        key = "toast.inventory.slot_occupied" if target_is_slot else "toast.inventory.cell_occupied"
        _show_toast(Loc.t(key))


func _on_repair_requested(repair_id: String) -> void:
        GameState.try_repair(repair_id)
        if room_screen != null:
                room_screen.refresh()


func _process(delta: float) -> void:
        _status_accum += delta
        if _status_accum >= 0.3:
                _status_accum = 0.0
                _update_status()
                # периодическое обновление подсказки (поле заполнено/пара
                # появилась и т.п.); сеттеры идемпотентны — без перерисовок
                if GameState.is_tutorial_active():
                        _refresh_tutorial()


func _on_cell_status_changed(_index: int) -> void:
        if inventory_open:
                _update_inventory_hint()
        if _full_hint.visible != (GameState.board.free_cell_count() == 0):
                _update_status()


func _update_status() -> void:
        var neutral_visible := not in_room and not inventory_open \
                        and item_info_panel != null and not item_info_panel.visible
        if status_label != null:
                status_label.text = GameState.generator_status_text()
                status_label.visible = false
        if neutral_info_panel != null:
                neutral_info_panel.visible = neutral_visible
        var full := GameState.board.free_cell_count() == 0
        _full_hint.visible = full
        for generator_id in neutral_generator_labels:
                var label := neutral_generator_labels[generator_id] as Label
                var svc := GameState.get_generator_service(generator_id)
                var full_status := GameState.generator_status_text(generator_id)
                var short_name: String = generator_id
                if svc != null:
                        short_name = svc.definition.display_name.split(" ", false)[0]
                        full_status = full_status.replace(svc.definition.display_name + ": ", "")
                if full and svc != null:
                        full_status = "%d/%d" % [GameState.generator_display_charges(generator_id), svc.definition.max_charges]
                # При общей подсказке значки остаются у внешних краёв полосы.
                var row := label.get_parent() as HBoxContainer
                if generator_id == GameState.GENERATOR_PANTRY:
                        var icon := row.get_node("Icon")
                        var target := 1 if full else 0
                        if icon.get_index() != target:
                                row.move_child(icon, target)
                label.size_flags_vertical = Control.SIZE_SHRINK_END if full else Control.SIZE_FILL
                label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if full else HORIZONTAL_ALIGNMENT_LEFT
                label.text = short_name + " · " + full_status
                var ready := GameState.generator_state(generator_id) == 0
                label.add_theme_color_override("font_color",
                        AppTheme.COLOR_SUCCESS_DARK if ready else AppTheme.COLOR_TEXT_SOFT)
                var panel := neutral_generator_panels.get(generator_id) as PanelContainer
                if panel != null:
                        AppTheme.apply_panel(panel, "generator_ready" if ready else "generator_rest")
        if selected_info_generator_id != "" and item_info_title != null:
                _refresh_generator_title(selected_info_generator_id)


# ---------------------------------------------------------------- заказы

## Распределение окна активных заказов по карточкам (скрытые не занимают
## место). Пустое сюжетное окно разбирается по состоянию; после story_30
## здесь уже находятся повторяющиеся заказы, поэтому сообщения скрыты.
func _refresh_orders() -> void:
        var window: Array = GameState.orders.active_window()
        for i in range(ORDER_CARDS_MAX):
                var card := order_cards[i]
                var oid: String = window[i] if i < window.size() else ""
                if card.order_id != oid:
                        card.order_id = oid
                        card.expanded = false
                card.refresh()
        var story_done: bool = GameState.orders.story_finished()
        var room_finished: bool = GameState.room.is_finished()
        var window_empty := window.is_empty()
        # запасные сообщения только для неожиданно пустого окна; при
        # штатных повторяющихся заказах оба сообщения скрыты
        all_done_label.visible = not in_room and window_empty and story_done and room_finished
        # пустое окно до конца истории означает ожидание открытия цепочки;
        # после истории оно возможно только при повреждённом пуле ресурсов
        repair_hint.visible = not in_room and window_empty and not (story_done and room_finished)
        if repair_hint_text != null:
                repair_hint_text.text = Loc.t("orders.story_final_repair") if story_done else Loc.t("orders.repair_hint")


# ---------------------------------------------------------------- уведомления

func _show_toast(text: String) -> void:
        # Полная доска уже отмечена в полосе или в справке генератора.
        if text == Loc.t("gen.status.full") and GameState.board.free_cell_count() == 0:
                return
        if toast_label == null:
                return
        var repair := text.begins_with(Loc.t("toast.repair_done") % "")
        if repair and GameState.room.is_finished():
                # Скрываем и предыдущий ремонт при двух быстрых нажатиях.
                if _toast_tween != null:
                        _toast_tween.kill()
                toast_label.modulate.a = 0.0
                return
        toast_label.text = text
        var info_height := item_info_panel.size.y + 8.0 if item_info_panel != null and item_info_panel.visible else 0.0
        toast_label.offset_top = -180.0 - info_height
        toast_label.offset_bottom = -126.0 - info_height
        if repair and in_room:
                # Сразу под заголовком комнаты, вне нижней карточки действий.
                var top := room_screen.back_button.get_global_rect().end.y + 12.0 - safe_area.get_global_rect().end.y
                toast_label.offset_top = top
                toast_label.offset_bottom = top + 54.0
                toast_label.add_theme_stylebox_override("normal", AppTheme.flat_box(AppTheme.COLOR_SAGE_LIGHT, AppTheme.COLOR_GREEN, 1, 12))
        else:
                toast_label.remove_theme_stylebox_override("normal")
        if _toast_tween != null and _toast_tween.is_valid():
                _toast_tween.kill()
        toast_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
        _toast_tween = toast_label.create_tween()
        _toast_tween.tween_interval(1.5)
        _toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.45)



func _build_reward_panel() -> void:
        _reward_panel = PanelContainer.new()
        _reward_panel.name = "OrderReward"
        _reward_panel.mouse_filter = MOUSE_FILTER_IGNORE
        _reward_panel.add_theme_stylebox_override("panel",
                        AppTheme.flat_box(Color("#fff2d6"), AppTheme.COLOR_GOLD, 2, 14))
        neutral_info_panel.add_child(_reward_panel)
        _reward_panel.hide()
        var row := HBoxContainer.new()
        row.alignment = BoxContainer.ALIGNMENT_CENTER
        row.mouse_filter = MOUSE_FILTER_IGNORE
        row.add_theme_constant_override("separation", 28)
        _reward_panel.add_child(row)
        var icons := {"coins": "icon_coin", "xp": "icon_experience", "stars": "icon_star"}
        for key in icons:
                var group := HBoxContainer.new()
                group.mouse_filter = MOUSE_FILTER_IGNORE
                row.add_child(group)
                group.add_child(AppTheme.make_icon(icons[key], 36))
                var label := Label.new()
                label.mouse_filter = MOUSE_FILTER_IGNORE
                label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
                AppTheme.apply_label(label, "numeric")
                group.add_child(label)
                _reward_values[key] = label
        _reward_timer = Timer.new()
        _reward_timer.one_shot = true
        _reward_timer.timeout.connect(_clear_reward)
        _reward_panel.add_child(_reward_timer)


func _clear_reward() -> void:
        _reward_timer.stop()
        _reward_totals.clear()
        _reward_panel.hide()
        _update_status()


func _dismiss_messages() -> void:
        if _toast_tween != null:
                _toast_tween.kill()
        toast_label.modulate.a = 0.0
        _clear_reward()


func _on_order_completed(_order_id: String, reward: Dictionary) -> void:
        _refresh_orders()
        _update_status()
        # GameState уже отправил текст заказа. Сохраняем отдельные сообщения обучения.
        var text := Loc.t("toast.order_done") % [reward.coins, reward.xp]
        if reward.stars > 0:
                text += Loc.t("toast.order_stars") % reward.stars
        if toast_label.text == text:
                if _toast_tween != null:
                        _toast_tween.kill()
                toast_label.modulate.a = 0.0
        for key in _reward_values:
                var label := _reward_values[key] as Label
                var amount := int(_reward_totals.get(key, 0)) + int(reward[key])
                _reward_totals[key] = amount
                label.text = "+%d" % amount
                label.get_parent().visible = amount > 0
        _reward_panel.show()
        _reward_timer.start(1.6)


# ---------------------------------------------------------------- ежедневная награда (этап 8)

## Открыть/закрыть экран ежедневной награды. Состояние не меняется:
## открытие и закрытие ничего не начисляют (награда — только по кнопке
## «Забрать» через GameState.claim_daily_reward()). Повторные открытие/
## закрытие безопасны; после закрытия STOP-слой исчезает (visible=false).
func show_daily(open: bool) -> void:
        if open and board_view != null:
                board_view.interrupt_feedback()
        if daily_screen == null:
                return
        if open == daily_screen.visible:
                return
        if open:
                # инвентарь — инструмент экрана поля: модальный экран награды
                # не должен висеть над открытым выбором предметов
                toggle_inventory(false)
        _dismiss_messages()
        daily_screen.visible = open
        if open:
                daily_screen.refresh()
        _refresh_tutorial()
        # открытый экран награды — не безопасный момент для interstitial (этап 9)
        _update_ads_ui_safe()


## Нажатие «Забрать»: ровно один вызов GameState.claim_daily_reward() на
## нажатие. Монеты, состояние сервиса, сигнал и сохранение — только внутри
## GameState (при неуспехе ничего не меняется).
func _on_daily_claim_pressed() -> void:
        GameState.claim_daily_reward()


## Ежедневная награда изменилась (успешное получение или обновление после
## загрузки/сброса профиля): индикатор меню и открытый экран обновляются;
## никаких сохранений и перестроений всего MainUI.
func _on_daily_reward_changed() -> void:
        _update_daily_badge()
        if daily_screen != null and daily_screen.visible:
                daily_screen.refresh()


# ---------------------------------------------------------------- облако (этап 10)

## Открыть/закрыть панель облачного сохранения. Открытие ничего не
## синхронизирует автоматически (при наличии провайдера панель сама
## запускает честную проверку облака); закрытие безопасно в любой момент:
## идущая операция продолжает жить в CloudSaveService (сервис не знает UI),
## подтверждающие диалоги убираются вместе с панелью, STOP-слой исчезает
## (visible=false) и ввод восстанавливается.
func show_cloud(open: bool) -> void:
        if open and board_view != null:
                board_view.interrupt_feedback()
        if cloud_panel == null:
                return
        if open == cloud_panel.visible:
                return
        if open:
                # панель — модальная надстройка: выбор предметов поля
                # не должен висеть под ней
                toggle_inventory(false)
                cloud_panel.open_panel()
        else:
                cloud_panel.close_panel()
        # открытая панель облака (и её ConfirmationDialog) — не безопасный
        # момент для interstitial (этап 10)
        _update_ads_ui_safe()


## Облако изменилось (статус/результат операции/смена провайдера):
## открытая панель обновляется; решения по-прежнему принимает только
## GameState/CloudSaveService.
func _on_cloud_changed() -> void:
        if cloud_panel != null and cloud_panel.visible:
                cloud_panel.on_cloud_changed()


## Компактный индикатор доступной награды на кнопке «Меню» (геометрия
## остального UI не меняется).
func _update_daily_badge() -> void:
        if hud != null:
                hud.set_daily_reward_badge(GameState.is_daily_reward_available())


# ---------------------------------------------------------------- меню и сброс

func _open_settings() -> void:
        if board_view != null:
                board_view.interrupt_feedback()
        var dlg := AcceptDialog.new()
        dlg.title = Loc.t("settings.title")
        dlg.borderless = true
        dlg.unresizable = true
        dlg.transparent_bg = true
        dlg.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
        dlg.add_theme_stylebox_override("embedded_border", StyleBoxEmpty.new())
        dlg.add_theme_stylebox_override("embedded_unfocused_border", StyleBoxEmpty.new())
        var close_icon := AppTheme.icon_with_size("icon_close", 40)
        dlg.add_theme_icon_override("close", close_icon)
        dlg.add_theme_icon_override("close_hover", close_icon)
        dlg.add_theme_icon_override("close_pressed", close_icon)
        dlg.add_theme_color_override("title_color", AppTheme.COLOR_TEXT_ON_ACCENT)
        dlg.add_theme_constant_override("title_height", 56)
        dlg.add_theme_font_size_override("title_font_size", 26)
        dlg.get_ok_button().visible = false
        var backdrop := PanelContainer.new()
        backdrop.name = "SettingsBackdrop"
        backdrop.set_anchors_preset(PRESET_FULL_RECT)
        backdrop.mouse_filter = MOUSE_FILTER_IGNORE
        AppTheme.apply_panel(backdrop, "modal")
        dlg.add_child(backdrop)
        var card := PanelContainer.new()
        card.name = "SettingsCard"
        card.set_anchors_preset(PRESET_FULL_RECT)
        AppTheme.apply_panel(card, "modal")
        var card_column := VBoxContainer.new()
        card_column.add_theme_constant_override("separation", 0)
        card.add_child(card_column)
        var header := PanelContainer.new()
        header.name = "SettingsHeader"
        header.custom_minimum_size = Vector2(0.0, 64.0)
        AppTheme.apply_panel(header, "header")
        card_column.add_child(header)
        var header_margin := MarginContainer.new()
        header_margin.add_theme_constant_override("margin_left", 16)
        header_margin.add_theme_constant_override("margin_right", 8)
        header_margin.add_theme_constant_override("margin_top", 4)
        header_margin.add_theme_constant_override("margin_bottom", 4)
        header.add_child(header_margin)
        var header_row := HBoxContainer.new()
        header_row.add_theme_constant_override("separation", 12)
        header_margin.add_child(header_row)
        var title_label := Label.new()
        title_label.name = "SettingsTitle"
        title_label.text = Loc.t("settings.title")
        AppTheme.apply_label(title_label, "modal_title")
        title_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_ON_ACCENT)
        title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        title_label.mouse_filter = MOUSE_FILTER_IGNORE
        header_row.add_child(title_label)
        var close_button := UiCloseButton.new()
        close_button.name = "SettingsCloseButton"
        close_button.tooltip_text = Loc.t("info.close")
        close_button.pressed.connect(func() -> void:
                dlg.hide()
                dlg.close_requested.emit())
        header_row.add_child(close_button)
        var body := MarginContainer.new()
        body.add_theme_constant_override("margin_left", 16)
        body.add_theme_constant_override("margin_right", 16)
        body.add_theme_constant_override("margin_top", 12)
        body.add_theme_constant_override("margin_bottom", 16)
        card_column.add_child(body)
        var vb := VBoxContainer.new()
        vb.custom_minimum_size = Vector2(520.0, 0.0)
        vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        vb.size_flags_vertical = 0
        vb.add_theme_constant_override("separation", 10)
        body.add_child(vb)
        var info := Label.new()
        var platform_names := {
                "local": "Локальное устройство",
                "demo_local": "Локальное демо",
                "android": "Android",
                "yandex": "Яндекс Игры",
        }
        var platform_id := String(GameState.platform.platform_id)
        info.text = "%s\n%s\n%s" % [
                Loc.t("settings.version") % GameState.APP_VERSION,
                Loc.t("settings.platform") % platform_names.get(platform_id, "Локальное устройство"),
                Loc.t("settings.revision") % GameState.revision,
        ]
        info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
        AppTheme.apply_label(info, "secondary")
        info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        vb.add_child(info)
        # пункт меню «Ежедневная награда» (этап 8): открывает экран награды;
        # открытие экрана ничего не начисляет
        var daily_btn := Button.new()
        daily_btn.name = "DailyMenuItem"
        AppTheme.configure_button(daily_btn, "icon_daily", Loc.t("daily.menu_item"))
        AppTheme.apply_button(daily_btn, "gold")
        daily_btn.custom_minimum_size = Vector2(0.0, 56.0)
        daily_btn.pressed.connect(func() -> void:
                dlg.hide()
                show_daily(true))
        vb.add_child(daily_btn)
        # пункт меню «Бесплатные монеты · ▶» (этап 9): запуск rewarded
        # только через GameState.show_rewarded(); при недоступном
        # провайдере (NullAdsProvider) пункт отключён и объяснён
        # сообщением — монеты начисляются исключительно внутри GameState
        # после подтверждённого rewarded-callback
        var ads_btn := Button.new()
        ads_btn.name = "RewardedAdsMenuItem"
        AppTheme.configure_button(ads_btn, "icon_rewarded", Loc.t("ads.menu_item"))
        AppTheme.apply_button(ads_btn, "secondary")
        ads_btn.custom_minimum_size = Vector2(0.0, 56.0)
        var ads_status: Dictionary = GameState.get_ads_status()
        ads_btn.disabled = not bool(ads_status.get("rewarded_available", false))
        ads_btn.pressed.connect(func() -> void:
                dlg.hide()
                _on_rewarded_ads_pressed())
        vb.add_child(ads_btn)
        if not bool(ads_status.get("rewarded_available", false)):
                var ads_hint := Label.new()
                ads_hint.name = "AdsUnavailableHint"
                # честная причина недоступности (этап 11): SDK загружается /
                # платформенные сервисы недоступны / реклама недоступна
                var ads_reason := String(ads_status.get("unavailable_reason", ""))
                if ads_reason == "sdk_loading":
                        ads_hint.text = Loc.t("ads.sdk_loading")
                else:
                        ads_hint.text = Loc.t("ads.unavailable")
                ads_hint.add_theme_font_size_override("font_size", 20)
                ads_hint.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
                ads_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                vb.add_child(ads_hint)
        # пункт меню «Облачное сохранение» (этап 10): открывает панель
        # облака (синхронизация — только через GameState.cloud_*; панель
        # ничего не пишет сама). Пункт доступен всегда: при
        # NullCloudSaveProvider панель честно показывает «Облако
        # недоступно на этой платформе» с отключёнными кнопками —
        # никакой имитации успешной синхронизации
        var cloud_btn := Button.new()
        cloud_btn.name = "CloudMenuItem"
        AppTheme.configure_button(cloud_btn, "icon_cloud_save", Loc.t("cloud.menu_item"))
        AppTheme.apply_button(cloud_btn, "sky")
        cloud_btn.custom_minimum_size = Vector2(0.0, 56.0)
        cloud_btn.pressed.connect(func() -> void:
                dlg.hide()
                show_cloud(true))
        vb.add_child(cloud_btn)
        var reset_btn := Button.new()
        reset_btn.name = "ResetMenuItem"
        reset_btn.text = Loc.t("settings.reset")
        AppTheme.apply_button(reset_btn, "destructive")
        reset_btn.custom_minimum_size = Vector2(0.0, 56.0)
        reset_btn.pressed.connect(_confirm_reset.bind(dlg))
        vb.add_child(reset_btn)
        var ok_content_button := Button.new()
        ok_content_button.name = "SettingsOkButton"
        ok_content_button.text = "ОК"
        ok_content_button.custom_minimum_size = Vector2(0.0, 52.0)
        ok_content_button.add_theme_font_size_override("font_size", 22)
        ok_content_button.pressed.connect(func() -> void:
                dlg.hide()
                dlg.confirmed.emit())
        vb.add_child(ok_content_button)
        dlg.add_child(card)
        dlg.confirmed.connect(dlg.queue_free)
        dlg.canceled.connect(dlg.queue_free)
        dlg.close_requested.connect(dlg.queue_free)
        # закрытие меню возвращает безопасный момент для interstitial
        dlg.visibility_changed.connect(_update_ads_ui_safe)
        add_child(dlg)
        # Высота вычисляется по фактическому содержимому, без пустой области.
        dlg.set("exclusive", true)
        dlg.show()
        _finish_settings_layout(dlg)
        _update_ads_ui_safe()


func _finish_settings_layout(dlg: AcceptDialog) -> void:
        for _i in range(6):
                await get_tree().process_frame
        if not is_instance_valid(dlg) or not dlg.visible:
                return
        dlg.get_ok_button().visible = false
        var dialog_height := int(ceil(dlg.get_contents_minimum_size().y))
        var final_size := Vector2i(580, dialog_height)
        dlg.size = final_size
        var card := dlg.find_child("SettingsCard", true, false) as Control
        card.position = Vector2.ZERO
        card.size = Vector2(final_size)
        var backdrop := dlg.find_child("SettingsBackdrop", true, false) as Control
        backdrop.position = Vector2.ZERO
        backdrop.size = Vector2(final_size)
        dlg.position = Vector2i((get_viewport().get_visible_rect().size - Vector2(final_size)) * 0.5)


func _confirm_reset(dlg: AcceptDialog) -> void:
        dlg.hide()
        dlg.queue_free()
        var conf := ConfirmationDialog.new()
        conf.dialog_text = Loc.t("settings.reset_confirm")
        conf.ok_button_text = Loc.t("settings.reset_yes")
        conf.cancel_button_text = Loc.t("settings.reset_no")
        conf.confirmed.connect(_do_reset)
        conf.confirmed.connect(conf.queue_free)
        conf.canceled.connect(conf.queue_free)
        conf.close_requested.connect(conf.queue_free)
        conf.visibility_changed.connect(_update_ads_ui_safe)
        add_child(conf)
        conf.popup_centered(Vector2i(460, 240))
        _update_ads_ui_safe()


func _do_reset() -> void:
        GameState.reset_progress()


# ---------------------------------------------------------------- реклама (этап 9)

## Нажатие пункта «Бесплатные монеты · ▶»: ровно один вызов
## GameState.show_rewarded() на нажатие. UI не обращается к SDK, не
## начисляет монеты и не меняет рекламную статистику: награда
## начисляется ТОЛЬКО внутри GameState после подтверждённого
## rewarded-callback. При недоступности показа игра продолжается.
func _on_rewarded_ads_pressed() -> void:
        var r: Dictionary = GameState.show_rewarded()
        if bool(r.get("ok", false)):
                return
        match String(r.get("reason", "")):
                "unavailable":
                        _show_toast(Loc.t("ads.unavailable"))
                "sdk_loading":
                        _show_toast(Loc.t("ads.sdk_loading"))
                "sdk_unavailable":
                        _show_toast(Loc.t("ads.unavailable"))
                "error":
                        _show_toast(Loc.t("ads.error"))
                _:
                        # busy — показ уже идёт: второго запроса не создаём
                        pass


## Безопасный момент для interstitial: игрок на стабильном главном
## экране — не в комнате/декоре, без открытых инвентаря, экрана
## ежедневной награды, меню и других модальных окон, без активного
## перетаскивания. MainUI — единственный владелец экранов: он вычисляет
## флаг целиком и сообщает его GameState (set_ads_ui_safe) при каждом
## изменении состояния. Во время активной рекламы момент не важен —
## AdsService блокирует второй запрос сам.
func _update_ads_ui_safe() -> void:
        var modal_open := false
        for child in get_children():
                if child is Window:
                        var w := child as Window
                        if w.visible:
                                modal_open = true
                                break
        var safe := not in_room \
                        and not inventory_open \
                        and daily_screen != null and not daily_screen.visible \
                        and decor_screen != null and not decor_screen.visible \
                        and cloud_panel != null and not cloud_panel.visible \
                        and not modal_open \
                        and board_view != null and not board_view.drag.is_active()
        GameState.set_ads_ui_safe(safe)


# ---------------------------------------------------------------- безопасная зона

func _apply_safe_area() -> void:
        if safe_area == null:
                return
        var vp := get_viewport()
        var window := get_window()
        if vp == null or window == null:
                return
        var vp_size: Vector2 = vp.get_visible_rect().size
        if OS.get_name() in ["Windows", "Linux", "macOS"]:
                _set_safe_rect(Rect2(Vector2.ZERO, vp_size))
                return
        var wa: Rect2i = DisplayServer.get_display_safe_area()
        var win_size: Vector2i = window.size
        var x0: int = clampi(wa.position.x, 0, win_size.x)
        var y0: int = clampi(wa.position.y, 0, win_size.y)
        var x1: int = clampi(wa.end.x, 0, win_size.x)
        var y1: int = clampi(wa.end.y, 0, win_size.y)
        if x1 - x0 <= 10 or y1 - y0 <= 10 or vp_size.x <= 1.0 or vp_size.y <= 1.0:
                _set_safe_rect(Rect2(Vector2.ZERO, vp_size))
                return
        var inv: Transform2D = vp.get_final_transform().affine_inverse()
        var p0: Vector2 = (inv * Vector2(x0, y0)).clamp(Vector2.ZERO, vp_size)
        var p1: Vector2 = (inv * Vector2(x1, y1)).clamp(Vector2.ZERO, vp_size)
        _set_safe_rect(Rect2(p0, p1 - p0))


func _set_safe_rect(r: Rect2) -> void:
        r = r.grow_individual(-4.0, -4.0, -4.0, -4.0)
        safe_area.anchor_left = 0.0
        safe_area.anchor_top = 0.0
        safe_area.anchor_right = 0.0
        safe_area.anchor_bottom = 0.0
        safe_area.offset_left = r.position.x
        safe_area.offset_top = r.position.y
        safe_area.offset_right = r.end.x
        safe_area.offset_bottom = r.end.y


# ---------------------------------------------------------------- dev: скриншот

## Запуск:
##   godot --path . -- --screenshot [путь]
##   godot --path . -- --screenshot-main <new|baking> [путь]
##   godot --path . -- --screenshot-room <before|remove_boxes|repair_window|finished> [путь]
##   godot --path . -- --screenshot-decor <craft|sage|terracotta> [путь]
##   godot --path . -- --screenshot-inventory [путь]
##   godot --path . -- --screenshot-inventory <empty|two|three|return> [путь]
##   godot --path . -- --screenshot-tutorial <generator|merge|order|repair|finished> [путь]
##   godot --path . -- --screenshot-daily <available|claimed> [путь]
##   godot --path . -- --screenshot-ads <rewarded|interstitial|menu|after> [путь]
##   godot --path . -- --screenshot-cloud <unavailable|cloud_newer|conflict|synced|delete|delete_error> [путь]
## (инструмент разработки; строит демо-состояние и сохраняет PNG).
## Базовый сценарий --screenshot-inventory [путь] — состояние «two»:
## чистый профиль, два предмета перемещены в инвентарь, панель открыта,
## кнопка показывает «Инвентарь · 2/3». Дополнительные состояния
## (empty/three/return) — те же шаги с другим числом предметов для отчёта.
## Обычный запуск без аргументов НЕ выдаёт звёзды, НЕ выполняет заказы
## и ремонты автоматически.
func _maybe_screenshot() -> void:
        var args := OS.get_cmdline_user_args()
        if args.has("--screenshot"):
                var path := "user://screenshot.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot" and i + 1 < args.size():
                                path = args[i + 1]
                                break
                _run_screenshot(path)
        elif args.has("--screenshot-main"):
                var state := "new"
                var path := "user://screenshot_main.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-main" and i + 1 < args.size():
                                state = args[i + 1]
                                if i + 2 < args.size():
                                        path = args[i + 2]
                                break
                _run_main_screenshot(state, path)
        elif args.has("--screenshot-room"):
                var state := "before"
                var path := "user://screenshot_room.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-room" and i + 1 < args.size():
                                state = args[i + 1]
                                if i + 2 < args.size():
                                        path = args[i + 2]
                                break
                _run_room_screenshot(state, path)
        elif args.has("--screenshot-decor"):
                var variant := "craft"
                var path := "user://screenshot_decor.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-decor" and i + 1 < args.size():
                                variant = args[i + 1]
                                if i + 2 < args.size():
                                        path = args[i + 2]
                                break
                _run_decor_screenshot(variant, path)
        elif args.has("--screenshot-inventory"):
                var state := "two"
                var path := "user://screenshot_inventory.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-inventory" and i + 1 < args.size():
                                var first := args[i + 1]
                                if INVENTORY_DEMO_STATES.has(first):
                                        state = first
                                        if i + 2 < args.size():
                                                path = args[i + 2]
                                else:
                                        # первый аргумент — путь: базовый сценарий 2/3
                                        path = first
                                break
                _run_inventory_screenshot(state, path)
        elif args.has("--screenshot-daily"):
                var d_state := "available"
                var d_path := "user://screenshot_daily.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-daily" and i + 1 < args.size():
                                var first := args[i + 1]
                                if DAILY_DEMO_STATES.has(first):
                                        d_state = first
                                        if i + 2 < args.size():
                                                d_path = args[i + 2]
                                else:
                                        # первый аргумент — путь: состояние available
                                        d_path = first
                                break
                _run_daily_screenshot(d_state, d_path)
        elif args.has("--screenshot-tutorial"):
                var t_state := "generator"
                var t_path := "user://screenshot_tutorial.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-tutorial" and i + 1 < args.size():
                                var first := args[i + 1]
                                if TUTORIAL_DEMO_STATES.has(first):
                                        t_state = first
                                        if i + 2 < args.size():
                                                t_path = args[i + 2]
                                else:
                                        # первый аргумент — путь: состояние generator
                                        t_path = first
                                break
                _run_tutorial_screenshot(t_state, t_path)
        elif args.has("--screenshot-ads"):
                var ad_state := "rewarded"
                var ad_path := "user://screenshot_ads.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-ads" and i + 1 < args.size():
                                var first := args[i + 1]
                                if ADS_DEMO_STATES.has(first):
                                        ad_state = first
                                        if i + 2 < args.size():
                                                ad_path = args[i + 2]
                                else:
                                        # первый аргумент — путь: базовый сценарий rewarded
                                        ad_path = first
                                break
                _run_ads_screenshot(ad_state, ad_path)
        elif args.has("--screenshot-cloud"):
                var c_state := "unavailable"
                var c_path := "user://screenshot_cloud.png"
                for i in range(args.size()):
                        if args[i] == "--screenshot-cloud" and i + 1 < args.size():
                                var first := args[i + 1]
                                if CLOUD_DEMO_STATES.has(first):
                                        c_state = first
                                        if i + 2 < args.size():
                                                c_path = args[i + 2]
                                else:
                                        # первый аргумент — путь: базовый сценарий unavailable
                                        c_path = first
                                break
                _run_cloud_screenshot(c_state, c_path)


func _run_screenshot(path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        # детерминированное состояние: чистый новый профиль независимо от
        # прогресса, оставшегося в user:// от предыдущего запуска
        _dev_fresh_profile()
        # демо-состояние: предметы из обоих генераторов + одно слияние
        for _i in range(5):
                GameState.try_use_generator("workshop_box")
        for _i in range(3):
                GameState.try_use_generator("pantry")
        var a: int = GameState.board.find_first_item_index("sewing_01")
        if a != -1:
                var b: int = GameState.board.find_first_item_index_after("sewing_01", a + 1)
                if b != -1:
                        MergeService.merge(GameState.board, GameState.registry, a, b)
        await get_tree().create_timer(1.0).timeout
        _capture_and_quit(path)


## Демо-состояния ГЛАВНОГО экрана для скриншотов:
##   new    — новый профиль, окно story_01..story_03;
##   baking — story_01..story_13 выполнены штатно, выпечка открыта
##            ремонтами (окно story_14/story_15/story_16, карточки с
##            заказами на выпечку видны).
func _run_main_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        _dev_fresh_profile()
        match state:
                "new":
                        for _i in range(5):
                                GameState.try_use_generator("workshop_box")
                        for _i in range(3):
                                GameState.try_use_generator("pantry")
                "baking":
                        _dev_complete_story_orders(13)
                        _dev_perform_available_repairs()
                _:
                        push_error("Неизвестное состояние скриншота главного экрана: " + state)
        await get_tree().create_timer(1.0).timeout
        _capture_and_quit(path)


## Демо-состояния экрана комнаты для скриншотов:
##   before        — story_01..03 выполнены, 1 звезда, ремонтов нет
##                   (карточка remove_boxes доступна);
##   remove_boxes  — то же + выполнен remove_boxes (прогресс 1/10);
##   repair_window — story_01..12 выполнены, выполнены 4 ремонта,
##                   открыты wood и baking (прогресс 4/10);
##   finished      — все 30 заказов выполнены штатно, все 10 ремонтов
##                   выполнены (полностью восстановленная мастерская;
##                   декор открыт и показывает выбранные варианты).
func _run_room_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        _dev_fresh_profile()
        match state:
                "before":
                        _dev_complete_story_orders(3)
                        GameState.economy.grant(0, 0, 1)
                "remove_boxes":
                        _dev_complete_story_orders(3)
                        GameState.economy.grant(0, 0, 1)
                        GameState.try_repair("remove_boxes")
                "repair_window":
                        _dev_complete_story_orders(12)
                        GameState.economy.grant(0, 0, 10)
                        for rid in ["remove_boxes", "clean_floor", "repair_walls", "repair_window"]:
                                GameState.try_repair(rid)
                "finished":
                        _dev_complete_story_orders(30)
                        _dev_perform_available_repairs()
                _:
                        push_error("Неизвестное состояние скриншота комнаты: " + state)
        show_room(true)
        # даём уведомлениям закрыться и слоям перерисоваться
        await get_tree().create_timer(2.2).timeout
        _capture_and_quit(path)


## Демо-состояния экрана декора (этап 5): craft/sage/terracotta —
## чистый профиль доводится до finish_workshop штатными методами
## (30 заказов fulfill'ом, все 10 ремонтов try_repair'ом — декор
## открывается финальным ремонтом), затем указанный вариант
## устанавливается ВО ВСЕХ пяти слотах через GameState.select_decor и
## открывается экран декора. Недостижимое состояние — ошибка (не молча).
func _run_decor_screenshot(variant: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        _dev_fresh_profile()
        if not DecorDefinition.VARIANTS.has(variant):
                push_error("Неизвестный вариант декора для скриншота: " + variant)
                get_tree().quit(1)
                return
        _dev_complete_story_orders(30)
        _dev_perform_available_repairs()
        if not GameState.room.is_finished():
                push_error("demo: не удалось довести профиль до finish_workshop")
                get_tree().quit(1)
                return
        if not GameState.is_decor_unlocked():
                push_error("demo: декор не открыт после finish_workshop")
                get_tree().quit(1)
                return
        for slot in DecorDefinition.SLOTS:
                var r: Dictionary = GameState.select_decor(DecorDefinition.make_id(slot, variant))
                if not bool(r.ok):
                        push_error("demo: вариант %s для слота %s не установлен: %s"
                                        % [variant, slot, String(r.get("reason", ""))])
                        get_tree().quit(1)
                        return
        show_room(true)
        show_decor(true)
        # даём уведомлениям закрыться и слоям перерисоваться
        await get_tree().create_timer(2.2).timeout
        _capture_and_quit(path)


## Демо-состояния инвентаря (этап 6). Базовый сценарий (по умолчанию,
## состояние two, вызывается как --screenshot-inventory [путь]):
##  1. чистый тестовый профиль (прошлый прогресс и сохранения стёрты);
##  2. заказы и ремонты НЕ выполняются; предметы появляются на поле
##     только штатно — генераторами;
##  3. два предмета перемещаются в инвентарь через
##     GameState.move_board_item_to_inventory() (НЕ прямой записью
##     в inventory.items);
##  4. открывается панель инвентаря, кнопка HUD показывает
##     «Инвентарь · 2/3»;
##  5. сохраняется PNG.
## Неудачное перемещение — ошибка запуска (демо не молчит). Дополнительные
## состояния для отчёта: empty (0/3, панель с пустыми слотами),
## three (3/3, инвентарь заполнен), return (2/3, выбран предмет
## инвентаря — рамка выбора и подсветка свободных клеток поля).
func _run_inventory_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        _dev_fresh_profile()
        var want := 0
        match state:
                "empty":
                        want = 0
                "two":
                        want = 2
                "three":
                        want = 3
                "return":
                        want = 2
                _:
                        push_error("Неизвестное состояние скриншота инвентаря: " + state)
                        get_tree().quit(1)
                        return
        # предметы существуют на стартовом поле только после штатной
        # работы генераторов (никаких прямых записей в инвентарь)
        for _i in range(5):
                GameState.try_use_generator("workshop_box")
        for _i in range(3):
                GameState.try_use_generator("pantry")
        var moved := 0
        while moved < want:
                var idx := -1
                for i in range(BoardModel.CELL_COUNT):
                        if GameState.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                                idx = i
                                break
                if idx == -1:
                        push_error("demo: на поле нет предметов для перемещения в инвентарь")
                        get_tree().quit(1)
                        return
                var r: Dictionary = GameState.move_board_item_to_inventory(idx)
                if not bool(r.ok):
                        push_error("demo: перемещение в инвентарь не удалось: %s"
                                        % String(r.get("reason", "")))
                        get_tree().quit(1)
                        return
                moved += 1
        if int(GameState.get_inventory_used_count()) != want:
                push_error("demo: в инвентаре %d предметов вместо %d"
                                % [GameState.get_inventory_used_count(), want])
                get_tree().quit(1)
                return
        toggle_inventory(true)
        if state == "return" and GameState.get_inventory_used_count() > 0:
                # предмет инвентаря выбран: рамка выбора и подсветка свободных
                _select_inventory_slot(0)
        # даём панели и полю перерисоваться
        await get_tree().create_timer(1.6).timeout
        _capture_and_quit(path)


## Демо-состояния обучения (этап 7). Все сценарии начинаются с чистого
## тестового профиля (_dev_fresh_profile) и используют ТОЛЬКО штатные
## игровые методы: tutorial.step напрямую не записывается, remove_boxes
## не вставляется в completed, производственный drop table не меняется.
## Недостигнутое состояние — ошибка запуска (демо не молчит):
##   generator — достаточно нового профиля (подсказка первого шага);
##   merge     — штатное использование workshop_box (шаг generator ->
##               merge), затем для кадра размещается пара одинаковых
##               предметов (как в demo эт. 1) БЕЗ выполнения слияния;
##   order     — штатный генератор + штатное слияние пары (шаг order),
##               текущий заказ story_01 НЕ выполняется до снимка;
##   repair    — штатное выполнение story_01..story_03 (звезда за
##               story_03), синхронизация обучения с прогрессом,
##               открытие комнаты; remove_boxes НЕ выполняется до снимка;
##   finished  — то же + remove_boxes через GameState.try_repair():
##               обучение завершено, оверлей скрыт.
func _run_tutorial_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        _dev_fresh_profile()
        match state:
                "generator":
                        pass  # новый профиль всегда начинает с generator
                "merge":
                        for _i in range(4):
                                GameState.try_use_generator("workshop_box")
                        if GameState.get_tutorial_step() != TutorialService.STEP_MERGE:
                                _demo_fail("merge: шаг merge не достигнут штатным использованием генератора")
                                return
                        if not _demo_place_pair():
                                _demo_fail("merge: не удалось разместить пару одинаковых предметов")
                                return
                "order":
                        for _i in range(4):
                                GameState.try_use_generator("workshop_box")
                        if not _demo_place_pair():
                                _demo_fail("order: не удалось разместить пару одинаковых предметов")
                                return
                        var a := _demo_first_pair_index()
                        var b := _demo_first_pair_index_after(a)
                        if a == -1 or b == -1:
                                _demo_fail("order: пара для штатного слияния не найдена")
                                return
                        var res := MergeService.merge(GameState.board, GameState.registry, a, b)
                        if not bool(res.ok) or GameState.get_tutorial_step() != TutorialService.STEP_ORDER:
                                _demo_fail("order: штатное слияние не привело к шагу order")
                                return
                "repair":
                        _dev_complete_story_orders(3)
                        # заказы выполнены раньше подсказки: шаг засчитывается
                        # штатной синхронизацией с фактическим прогрессом
                        GameState.synchronize_tutorial()
                        if GameState.get_tutorial_step() != TutorialService.STEP_REPAIR:
                                _demo_fail("repair: шаг repair не достигнут после story_01..story_03")
                                return
                        if int(GameState.player.stars) < 1:
                                _demo_fail("repair: звезда за story_03 не начислена")
                                return
                        show_room(true)
                "finished":
                        _dev_complete_story_orders(3)
                        GameState.synchronize_tutorial()
                        var rr: Dictionary = GameState.try_repair(TutorialService.TUTORIAL_REPAIR_ID)
                        if not bool(rr.ok):
                                _demo_fail("finished: remove_boxes не выполнен: %s" % String(rr.get("reason", "")))
                                return
                        if not GameState.tutorial.is_finished():
                                _demo_fail("finished: обучение не завершено после remove_boxes")
                                return
                _:
                        push_error("Неизвестное состояние скриншота обучения: " + state)
                        get_tree().quit(1)
                        return
        # даём подсказке, подсветкам и слоям перерисоваться
        _refresh_tutorial()
        await get_tree().create_timer(2.2).timeout
        _capture_and_quit(path)


## Демо-состояния экрана ежедневной награды (этап 8). Оба сценария
## начинаются с чистого изолированного профиля (_dev_fresh_profile), не
## зависят от реальной даты (компоновка одинакова в любой день), не
## изменяют обычный пользовательский профиль, tutorial.step напрямую не
## пишут и не подменяют баланс заказов:
##   available — новый профиль: награда доступна, кнопка «Забрать» активна;
##   claimed   — награда получена штатно через GameState.claim_daily_reward()
##               (монеты начислены EconomyService, состояние сохранено);
##               экран показывает «Получено сегодня» и countdown. Отсчёт
##               до следующего UTC-дня всегда положителен, поэтому состояние
##               не зависит от реальной даты; фиксированный timestamp не
##               требуется (производственный PlatformService не меняется).
## Недостигнутое состояние — ошибка запуска (демо не молчит).
func _run_daily_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        _dev_fresh_profile()
        match state:
                "available":
                        pass  # новый профиль: получение ещё не было — доступно
                "claimed":
                        var r: Dictionary = GameState.claim_daily_reward()
                        if not bool(r.get("ok", false)):
                                _demo_fail("daily: получение не удалось: %s" % String(r.get("reason", "")))
                                return
                        if int(GameState.player.coins) < int(r.get("reward_coins", 0)):
                                _demo_fail("daily: монеты не начислены после получения")
                                return
                _:
                        push_error("Неизвестное состояние скриншота ежедневной награды: " + state)
                        get_tree().quit(1)
                        return
        show_daily(true)
        # даём панели и слоям перерисоваться
        await get_tree().create_timer(2.2).timeout
        _capture_and_quit(path)


## Ошибка демо-сценария: сообщение в консоль и ненулевой код выхода
## (демо не продолжает молча с неверным состоянием).
func _demo_fail(message: String) -> void:
        push_error("demo: " + message)
        get_tree().quit(1)


## Демо-сценарии рекламы (этап 9). Все состояния:
##  1. изолированный чистый профиль в user://demo_ads_saves — обычный
##     пользовательский профиль и production PlatformService не
##     меняются (use_isolated_demo_profile);
##  2. MockAdsProvider подключается ТОЛЬКО внутри demo
##     (GameState.set_ads_provider) и честно подписан «Тестовая
##     реклама» / «Не является платформенной рекламой»;
##  3. никаких сетевых запросов и реальных SDK;
##  4. недостигнутое состояние — ненулевой код выхода.
## Состояния:
##   rewarded     — mock rewarded-экран открыт (награда 50 монет видна,
##                  монеты ещё НЕ начислены); кадр снят ДО завершения,
##                  затем кнопка «Завершить и получить награду» доводит
##                  поток до конца (+50 монет) — проверка не молчит;
##   interstitial — профиль доводится до 5-го заказа штатными методами
##                  (обучение завершено ремонтом remove_boxes, заказы
##                  fulfill'ом), тестовый interstitial показан на 5-м
##                  заказе; ads.interstitials_shown НЕ пишется напрямую;
##   menu         — меню с активным пунктом «Бесплатные монеты · ▶»;
##   after        — основной экран сразу после закрытия rewarded:
##                  монеты +50 в HUD, тестовый экран не остался поверх
##                  игры, ввод восстановлен.
func _run_ads_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        # 1. изолированный чистый профиль: пользовательские сохранения
        # в другом каталоге и не трогаются
        GameState.use_isolated_demo_profile("demo_ads_saves")
        # 2. mock-провайдер — только внутри demo
        var mock := MockAdsProvider.new()
        GameState.set_ads_provider(mock)
        match state:
                "rewarded":
                        await _ads_demo_rewarded(mock, path)
                "interstitial":
                        await _ads_demo_interstitial(mock, path)
                "menu":
                        await _ads_demo_menu(mock, path)
                "after":
                        await _ads_demo_after(mock, path)
                _:
                        push_error("Неизвестное состояние скриншота рекламы: " + state)
                        get_tree().quit(1)


## rewarded: открытый mock-экран с видимой наградой 50 монет;
## само открытие экрана монет не начисляет (проверяется явно),
## затем поток доводится до конца кнопкой «Завершить и получить награду».
func _ads_demo_rewarded(mock: MockAdsProvider, path: String) -> void:
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        var coins0 := int(GameState.player.coins)
        var r: Dictionary = GameState.show_rewarded()
        if not bool(r.get("ok", false)):
                _demo_fail("ads rewarded: показ не запустился: %s" % String(r.get("reason", "")))
                return
        await _demo_frames(3)
        if mock.overlay == null or not mock.overlay.visible:
                _demo_fail("ads rewarded: тестовый экран не открыт")
                return
        if not mock.overlay.has_reward_text():
                _demo_fail("ads rewarded: награда 50 монет не видна на экране")
                return
        if int(GameState.player.coins) != coins0:
                _demo_fail("ads rewarded: открытие экрана начислило монеты")
                return
        # кадр: открытый тестовый rewarded-экран (награда видна, монет ещё нет)
        await get_tree().create_timer(1.2).timeout
        if not _capture_png(path):
                _demo_fail("ads rewarded: скриншот не сохранён")
                return
        # доводим поток до конца штатной кнопкой: +50 ровно один раз
        var btn: Button = mock.overlay.find_child("CompleteButton", true, false)
        if btn == null:
                _demo_fail("ads rewarded: кнопка «Завершить и получить награду» не найдена")
                return
        btn.pressed.emit()
        await _demo_frames(3)
        if int(GameState.player.coins) != coins0 + 50:
                _demo_fail("ads rewarded: награда не начислена по кнопке завершения (%d вместо %d)"
                                % [int(GameState.player.coins), coins0 + 50])
                return
        if int(GameState.ads.rewarded_completed) != 1:
                _demo_fail("ads rewarded: rewarded_completed != 1")
                return
        get_tree().quit()


## interstitial: допустимое состояние готовится штатными методами
## (заказы fulfill'ом, обучение — ремонтом remove_boxes), показ — на
## 5-м заказе; прямая запись ads.interstitials_shown не используется.
func _ads_demo_interstitial(mock: MockAdsProvider, path: String) -> void:
        mock.scenario = MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS
        # штатная подготовка: story_01..story_03 (звезда) + remove_boxes —
        # обучение завершено; затем story_04..story_05 — 5-й заказ
        _dev_complete_story_orders(3)
        GameState.synchronize_tutorial()
        var rr: Dictionary = GameState.try_repair(TutorialService.TUTORIAL_REPAIR_ID)
        if not bool(rr.get("ok", false)):
                _demo_fail("ads interstitial: remove_boxes не выполнен: %s"
                                % String(rr.get("reason", "")))
                return
        if not GameState.tutorial.is_finished():
                _demo_fail("ads interstitial: обучение не завершено после remove_boxes")
                return
        _dev_complete_story_orders(5)
        if int(GameState.orders.completed_count()) != 5:
                _demo_fail("ads interstitial: доведён не 5-й заказ (%d)"
                                % int(GameState.orders.completed_count()))
                return
        await _demo_frames(3)
        if mock.overlay == null or not mock.overlay.visible:
                _demo_fail("ads interstitial: тестовый interstitial не показан на 5-м заказе")
                return
        if int(GameState.ads.interstitials_shown) != 1:
                _demo_fail("ads interstitial: счётчик фактических показов != 1")
                return
        if GameState.ads.last_interstitial_unix <= 0.0:
                _demo_fail("ads interstitial: timestamp показа не зафиксирован")
                return
        # кадр: открытый тестовый interstitial-экран
        await get_tree().create_timer(1.2).timeout
        if not _capture_png(path):
                _demo_fail("ads interstitial: скриншот не сохранён")
                return
        get_tree().quit()


## menu: меню с активным пунктом «Бесплатные монеты · ▶» (mock-провайдер
## доступен) и понятным сообщением при недоступности здесь не показывается.
func _ads_demo_menu(mock: MockAdsProvider, path: String) -> void:
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        _open_settings()
        await _demo_frames(3)
        var dlg: AcceptDialog = null
        for child in get_children():
                if child is AcceptDialog:
                        dlg = child
                        break
        if dlg == null:
                _demo_fail("ads menu: меню не открыто")
                return
        var item: Button = dlg.find_child("RewardedAdsMenuItem", true, false)
        if item == null:
                _demo_fail("ads menu: пункт «Бесплатные монеты · ▶» не найден")
                return
        if item.disabled:
                _demo_fail("ads menu: пункт «Бесплатные монеты · ▶» недоступен при mock-провайдере")
                return
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path):
                _demo_fail("ads menu: скриншот не сохранён")
                return
        get_tree().quit()


## after: основной экран сразу после закрытия rewarded — монеты +50,
## тестового экрана нет, ввод восстановлен.
func _ads_demo_after(mock: MockAdsProvider, path: String) -> void:
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        var coins0 := int(GameState.player.coins)
        var r: Dictionary = GameState.show_rewarded()
        if not bool(r.get("ok", false)):
                _demo_fail("ads after: показ не запустился: %s" % String(r.get("reason", "")))
                return
        await _demo_frames(3)
        var btn: Button = mock.overlay.find_child("CompleteButton", true, false) \
                        if mock.overlay != null else null
        if btn == null:
                _demo_fail("ads after: кнопка завершения не найдена")
                return
        btn.pressed.emit()
        await _demo_frames(3)
        if int(GameState.player.coins) != coins0 + 50:
                _demo_fail("ads after: награда не начислена")
                return
        if mock.overlay != null:
                _demo_fail("ads after: тестовый экран не закрылся после награды")
                return
        # кадр: основной экран после закрытия рекламы (+50 в HUD, toast)
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path):
                _demo_fail("ads after: скриншот не сохранён")
                return
        get_tree().quit()


## Демо-сценарии облака (этап 10). Все состояния:
##  1. изолированный чистый профиль в user://demo_cloud_saves — обычные
##     пользовательские сохранения не читаются и не перезаписываются
##     (use_isolated_demo_profile);
##  2. MockCloudSaveProvider подключается ТОЛЬКО внутри demo
##     (GameState.set_cloud_provider) и хранит «облако» в памяти —
##     никаких сетевых запросов, реальных SDK и подписей, будто
##     подключён настоящий SDK;
##  3. каждое состояние завершается exit 0 ТОЛЬКО после проверки
##     фактического состояния (демо не молчит об ошибках);
## Состояния:
##   unavailable — production-панель с NullCloudSaveProvider: «Облако
##                 недоступно на этой платформе», кнопки отключены
##                 (mock НЕ подключается — состояние честное);
##   cloud_newer — облако содержит копию с большей ревизией: панель
##                 предлагает загрузить (подтверждение, не автоматом);
##   conflict    — разные profile_id: экран конфликта с явным выбором;
##   synced      — копии совпадают после успешной записи (ревизия
##                 облака равна локальной, статус «Синхронизировано»).
func _run_cloud_screenshot(state: String, path: String) -> void:
        await get_tree().create_timer(0.5).timeout
        # 1. изолированный чистый профиль: пользовательские сохранения
        # в другом каталоге и не трогаются
        GameState.use_isolated_demo_profile("demo_cloud_saves")
        if state == "unavailable":
                await _cloud_demo_unavailable(path)
                return
        # 2. mock-провайдер — только внутри demo
        var mock := MockCloudSaveProvider.new()
        GameState.set_cloud_provider(mock)
        match state:
                "cloud_newer":
                        await _cloud_demo_cloud_newer(mock, path)
                "conflict":
                        await _cloud_demo_conflict(mock, path)
                "synced":
                        await _cloud_demo_synced(mock, path)
                "delete":
                        await _cloud_demo_delete(mock, path)
                "delete_error":
                        await _cloud_demo_delete_error(mock, path)
                _:
                        push_error("Неизвестное состояние скриншота облака: " + state)
                        get_tree().quit(1)


## unavailable: панель облака с честным NullCloudSaveProvider — провайдер
## недоступен, кнопки синхронизации отключены, имитации успеха нет.
## Локальный профиль в demo при этом сохраняется штатно.
func _cloud_demo_unavailable(path: String) -> void:
        # production-провайдер остаётся (mock не подключается) — панель
        # честно сообщает о недоступности облака
        show_cloud(true)
        await _demo_frames(3)
        if cloud_panel == null or not cloud_panel.visible:
                _demo_fail("cloud unavailable: панель не открыта")
                return
        var st: Dictionary = GameState.get_cloud_status()
        if bool(st.get("available", true)):
                _demo_fail("cloud unavailable: провайдер должен быть недоступен")
                return
        if String(st.get("status", "")) != CloudSaveService.STATUS_UNAVAILABLE:
                _demo_fail("cloud unavailable: статус — unavailable")
                return
        var check_btn: Button = cloud_panel.find_child("CloudCheckButton", true, false)
        var up_btn: Button = cloud_panel.find_child("CloudUploadButton", true, false)
        if check_btn == null or not check_btn.disabled:
                _demo_fail("cloud unavailable: «Проверить облако» должна быть отключена")
                return
        if up_btn == null or not up_btn.disabled:
                _demo_fail("cloud unavailable: «Сохранить в облако» должна быть отключена")
                return
        # локальная ревизия не должна вырасти от попытки облачной операции
        var rev0: int = int(GameState.revision)
        var r: Dictionary = GameState.cloud_check()
        if bool(r.get("ok", true)) or int(GameState.revision) != rev0:
                _demo_fail("cloud unavailable: операция должна честно отказать без ревизий")
                return
        cloud_panel.refresh()
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path):
                _demo_fail("cloud unavailable: скриншот не сохранён")
                return
        get_tree().quit()


## cloud_newer: в облаке копия с большей ревизией — панель предлагает
## загрузить её (кнопка активна, никакого автоматического применения).
func _cloud_demo_cloud_newer(mock: MockCloudSaveProvider, path: String) -> void:
        # локальный прогресс: 3 заказа (ревизия сохраняется)
        _dev_complete_story_orders(3)
        GameState.save_now()
        var local_rev: int = int(GameState.revision)
        # облако: тот же профиль, ревизия выше (имитация старого устройства)
        var cloud_copy: Dictionary = GameState.build_cloud_snapshot()
        cloud_copy["meta"]["revision"] = local_rev + 7
        cloud_copy["meta"]["updated_at"] = "2025-11-01T12:00:00"
        cloud_copy["meta"]["last_write_id"] = "demo_cloud_write"
        cloud_copy["player"]["coins"] = int(cloud_copy["player"].get("coins", 0)) + 500
        mock.cloud_data = JSON.stringify(cloud_copy)
        show_cloud(true)
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("decision", "")) != "cloud_newer":
                _demo_fail("cloud newer: решение — cloud_newer (получено %s)"
                                % String(st.get("decision", "")))
                return
        if int(GameState.player.coins) == int(cloud_copy["player"]["coins"]):
                _demo_fail("cloud newer: облачная копия применилась автоматически")
                return
        var dl_btn: Button = cloud_panel.find_child("CloudDownloadButton", true, false)
        if dl_btn == null or dl_btn.disabled:
                _demo_fail("cloud newer: «Загрузить из облака» должна быть активна")
                return
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path):
                _demo_fail("cloud newer: скриншот не сохранён")
                return
        get_tree().quit()


## conflict: в облаке копия ДРУГОГО профиля — экран конфликта с явным
## выбором «Оставить локальный» / «Загрузить облачный».
func _cloud_demo_conflict(mock: MockCloudSaveProvider, path: String) -> void:
        _dev_complete_story_orders(3)
        GameState.save_now()
        # чужой профиль в облаке (ревизия выше, но это не разрешает конфликт)
        var cloud_copy: Dictionary = GameState.build_cloud_snapshot()
        cloud_copy["meta"]["profile_id"] = "00000000-demo-0000-0000-000000000000"
        cloud_copy["meta"]["revision"] = int(GameState.revision) + 3
        cloud_copy["meta"]["updated_at"] = "2025-11-01T12:00:00"
        cloud_copy["meta"]["last_write_id"] = "demo_other_write"
        mock.cloud_data = JSON.stringify(cloud_copy)
        show_cloud(true)
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("decision", "")) != "conflict":
                _demo_fail("cloud conflict: решение — conflict (получено %s)"
                                % String(st.get("decision", "")))
                return
        # открываем экран конфликта кнопкой «Загрузить из облака»
        var dl_btn: Button = cloud_panel.find_child("CloudDownloadButton", true, false)
        if dl_btn == null or dl_btn.disabled:
                _demo_fail("cloud conflict: кнопка выбора должна быть активна")
                return
        dl_btn.pressed.emit()
        await _demo_frames(3)
        var dlg: Control = cloud_panel.find_child("CloudConflictDialog", true, false) as Control
        if dlg == null or not dlg.visible:
                _demo_fail("cloud conflict: экран конфликта не открыт")
                return
        var load_b: Button = dlg.find_child("ConflictLoadCloudButton", true, false)
        var keep_b: Button = dlg.find_child("ConflictKeepLocalButton", true, false)
        if load_b == null or keep_b == null:
                _demo_fail("cloud conflict: кнопки выбора не найдены")
                return
        if String(load_b.text) != Loc.t("cloud.conflict.load_cloud") \
                        or String(keep_b.text) != Loc.t("cloud.conflict.keep_local"):
                _demo_fail("cloud conflict: подписи кнопок выбора неверные")
                return
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path):
                _demo_fail("cloud conflict: скриншот не сохранён")
                return
        get_tree().quit()


## synced: копии совпадают после успешной записи (upload -> контрольное
## чтение -> «Синхронизировано»), ревизии локальная и облачная равны.
func _cloud_demo_synced(mock: MockCloudSaveProvider, path: String) -> void:
        _dev_complete_story_orders(3)
        GameState.save_now()
        var local_rev: int = int(GameState.revision)
        # честная проверка перед записью: пустое облако разрешает upload
        # без подтверждения (однозначно безопасный случай)
        var chk: Dictionary = GameState.cloud_check()
        if not bool(chk.get("ok", false)):
                _demo_fail("cloud synced: проверка облака не запустилась: %s" % String(chk.get("reason", "")))
                return
        var r: Dictionary = GameState.cloud_upload(false)
        if not bool(r.get("ok", false)):
                _demo_fail("cloud synced: upload не запустился: %s" % String(r.get("reason", "")))
                return
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("status", "")) != CloudSaveService.STATUS_SYNCED:
                _demo_fail("cloud synced: статус — synced (получено %s)" % String(st.get("status", "")))
                return
        if String(st.get("decision", "")) != "same":
                _demo_fail("cloud synced: решение — same (получено %s)" % String(st.get("decision", "")))
                return
        var cb: Dictionary = st.get("cloud", {})
        if int(cb.get("revision", -1)) != local_rev:
                _demo_fail("cloud synced: ревизия облака не равна локальной")
                return
        show_cloud(true)
        await _demo_frames(3)
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path):
                _demo_fail("cloud synced: скриншот не сохранён")
                return
        get_tree().quit()


## Несколько кадров для demo-сценариев (компоновка и перерисовка).
func _demo_frames(n: int) -> void:
        for _i in range(n):
                await get_tree().process_frame


## Общий подготовительный шаг стендов delete/delete_error (этап 11.1):
## копия в облаке, synced, панель открыта, кнопка удаления видна и
## активна. При неудаче — _demo_fail и null.
func _cloud_demo_delete_prepare(mock: MockCloudSaveProvider) -> Button:
        _dev_complete_story_orders(3)
        GameState.save_now()
        var chk: Dictionary = GameState.cloud_check()
        if not bool(chk.get("ok", false)):
                _demo_fail("cloud delete: проверка облака не запустилась: %s"
                                % String(chk.get("reason", "")))
                return null
        var r: Dictionary = GameState.cloud_upload(false)
        if not bool(r.get("ok", false)):
                _demo_fail("cloud delete: upload не запустился: %s"
                                % String(r.get("reason", "")))
                return null
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("status", "")) != CloudSaveService.STATUS_SYNCED:
                _demo_fail("cloud delete: копия в облаке — synced (получено %s)"
                                % String(st.get("status", "")))
                return null
        show_cloud(true)
        await _demo_frames(3)
        var del_btn: Button = cloud_panel.find_child("CloudDeleteButton", true, false) as Button
        if del_btn == null or not del_btn.visible or del_btn.disabled:
                _demo_fail("cloud delete: «Удалить облачную копию» видна и активна (decision same)")
                return null
        return del_btn


## Общий шаг нажатия удаления с подтверждением. Возвращает true при
## busy_delete (Promise в полёте).
func _cloud_demo_delete_press(del_btn: Button, tag: String) -> bool:
        del_btn.pressed.emit()
        await _demo_frames(2)
        var conf: ConfirmationDialog = cloud_panel.find_child("CloudDeleteConfirm", true, false) as ConfirmationDialog
        if conf == null or not conf.visible:
                _demo_fail(tag + ": удаление требует подтверждения (диалог)")
                return false
        conf.get_ok_button().pressed.emit()
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("status", "")) != CloudSaveService.STATUS_BUSY_DELETE \
                        or not bool(st.get("busy", false)):
                _demo_fail(tag + ": busy_delete во время Promise (получено %s)"
                                % String(st.get("status", "")))
                return false
        var busy_label: Label = cloud_panel.find_child("CloudBusy", true, false) as Label
        if busy_label == null or not busy_label.visible:
                _demo_fail(tag + ": busy-индикатор виден во время удаления")
                return false
        if not bool(del_btn.disabled):
                _demo_fail(tag + ": кнопки заблокированы во время удаления")
                return false
        return true


## delete: удаление копии через ОТЛОЖЕННЫЙ Promise (тестовый стенд
## этапа 11.1, проверка отсутствия вечного busy). Во время busy_delete
## кнопки заблокированы и виден busy-индикатор; после фактического
## успеха (контракт cloud_delete_completed) — cloud_empty, busy скрыт,
## delete скрыта, кнопки доступны. Скриншоты: path (busy) и
## path *_after.png (после успеха). В лог — маркеры CLOUD_DEMO_BUSY /
## CLOUD_DEMO_FINISHED (для браузерной проверки).
func _cloud_demo_delete(mock: MockCloudSaveProvider, path: String) -> void:
        var del_btn: Button = await _cloud_demo_delete_prepare(mock)
        if del_btn == null:
                return
        # отложенный Promise удаления: стенд доводит его сам (имитация
        # реальной задержки SDK)
        mock.delete_mode = MockCloudSaveProvider.MODE_DELAYED
        if not await _cloud_demo_delete_press(del_btn, "cloud delete"):
                return
        await get_tree().create_timer(0.5).timeout
        if not _capture_png(path):
                _demo_fail("cloud delete: скриншот busy не сохранён")
                return
        print("CLOUD_DEMO_BUSY delete")
        # пауза для внешнего наблюдателя (браузерная проверка снимает
        # busy-состояние по маркеру в консоли)
        await get_tree().create_timer(1.5).timeout
        # фактический успех Promise: контракт cloud_delete_completed
        mock.deliver_pending()
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("status", "")) != CloudSaveService.STATUS_CLOUD_EMPTY \
                        or bool(st.get("busy", false)):
                _demo_fail("cloud delete: после успеха — cloud_empty без busy (получено %s)"
                                % String(st.get("status", "")))
                return
        var busy_label: Label = cloud_panel.find_child("CloudBusy", true, false) as Label
        if busy_label != null and busy_label.visible:
                _demo_fail("cloud delete: busy-индикатор скрыт после успеха (нет вечного «Удаляем…»)")
                return
        var del_btn2: Button = cloud_panel.find_child("CloudDeleteButton", true, false) as Button
        if del_btn2 == null or del_btn2.visible:
                _demo_fail("cloud delete: delete скрыта (decision cloud_empty)")
                return
        cloud_panel.refresh()
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path.replace(".png", "_after.png")):
                _demo_fail("cloud delete: скриншот после успеха не сохранён")
                return
        print("CLOUD_DEMO_FINISHED delete")
        get_tree().quit()


## delete_error: отказ Promise удаления — честный offline, busy снят,
## кнопки снова доступны по фактической доступности, нет вечного
## «Удаляем…», повторная попытка возможна. Скриншоты: path (busy) и
## path *_after.png (после ошибки).
func _cloud_demo_delete_error(mock: MockCloudSaveProvider, path: String) -> void:
        var del_btn: Button = await _cloud_demo_delete_prepare(mock)
        if del_btn == null:
                return
        mock.delete_result = "network_error"
        mock.delete_mode = MockCloudSaveProvider.MODE_DELAYED
        if not await _cloud_demo_delete_press(del_btn, "cloud delete_error"):
                return
        await get_tree().create_timer(0.5).timeout
        if not _capture_png(path):
                _demo_fail("cloud delete_error: скриншот busy не сохранён")
                return
        print("CLOUD_DEMO_BUSY delete_error")
        # пауза для внешнего наблюдателя (как в delete)
        await get_tree().create_timer(1.5).timeout
        # отказ Promise: честный offline (не success, не cloud_empty)
        mock.deliver_pending()
        await _demo_frames(3)
        var st: Dictionary = GameState.get_cloud_status()
        if String(st.get("status", "")) != CloudSaveService.STATUS_OFFLINE \
                        or bool(st.get("busy", false)):
                _demo_fail("cloud delete_error: после ошибки — offline без busy (получено %s)"
                                % String(st.get("status", "")))
                return
        var busy_label: Label = cloud_panel.find_child("CloudBusy", true, false) as Label
        if busy_label != null and busy_label.visible:
                _demo_fail("cloud delete_error: busy-индикатор скрыт после ошибки")
                return
        var check_btn: Button = cloud_panel.find_child("CloudCheckButton", true, false) as Button
        if check_btn == null or check_btn.disabled:
                _demo_fail("cloud delete_error: кнопки снова доступны (SDK доступен)")
                return
        var del_btn2: Button = cloud_panel.find_child("CloudDeleteButton", true, false) as Button
        if del_btn2 == null or not del_btn2.visible or del_btn2.disabled:
                _demo_fail("cloud delete_error: повторная попытка возможна (delete активна)")
                return
        cloud_panel.refresh()
        await get_tree().create_timer(0.8).timeout
        if not _capture_png(path.replace(".png", "_after.png")):
                _demo_fail("cloud delete_error: скриншот после ошибки не сохранён")
                return
        print("CLOUD_DEMO_FINISHED delete_error")
        get_tree().quit()


## Разместить на поле пару одинаковых предметов для кадра демонстрации
## (как в существующих demo эт. 1: прямое размещение тестовых предметов;
## производственный drop table не меняется, слияние НЕ выполняется).
## Возвращает true, если пара есть на поле после размещения.
func _demo_place_pair() -> bool:
        var ids: Dictionary = {}
        for i in range(BoardModel.CELL_COUNT):
                var cell := GameState.board.get_cell(i)
                if cell.kind == BoardCell.Kind.ITEM and cell.item != null:
                        var key := String(cell.item.item_id)
                        ids[key] = int(ids.get(key, 0)) + 1
        var base := ""
        for key in ids:
                if int(ids[key]) >= 2:
                        return true  # пара уже есть
                if base == "":
                        base = key
        if base == "":
                base = "sewing_01"
        var placed := 0
        while placed < 2:
                var idx := GameState.board.first_empty_index()
                if idx == -1:
                        return false
                if not GameState.board.place_item(ItemInstance.new(base), idx):
                        return false
                placed += 1
        return true


## Первая клетка пары одинаковых предметов (для штатного слияния).
func _demo_first_pair_index() -> int:
        for i in range(BoardModel.CELL_COUNT):
                var cell := GameState.board.get_cell(i)
                if cell.kind != BoardCell.Kind.ITEM or cell.item == null:
                        continue
                var j := GameState.board.find_first_item_index_after(String(cell.item.item_id), i + 1)
                if j != -1:
                        return i
        return -1


## Вторая клетка пары для клетки from (-1 — пары нет).
func _demo_first_pair_index_after(from: int) -> int:
        if from < 0 or from >= BoardModel.CELL_COUNT:
                return -1
        var cell := GameState.board.get_cell(from)
        if cell == null or cell.kind != BoardCell.Kind.ITEM or cell.item == null:
                return -1
        return GameState.board.find_first_item_index_after(String(cell.item.item_id), from + 1)


# ---------------------------------------------------------------- обучение (этап 7)

## Обновление оверлея обучения по текущему экрану (идемпотентно:
## повторные вызовы без изменений состояния ничего не перерисовывают).
## При открытом экране награды подсказка скрывается целиком (кнопки
## экрана награды не перекрываются) — по аналогии с декором.
func _refresh_tutorial() -> void:
        if tutorial_overlay != null:
                tutorial_overlay.refresh(
                                in_room,
                                decor_screen != null and decor_screen.visible,
                                inventory_open,
                                daily_screen != null and daily_screen.visible,
                                item_info_panel != null and item_info_panel.visible)
        if status_label != null:
                status_label.visible = false
        if neutral_info_panel != null:
                neutral_info_panel.visible = not in_room and not inventory_open \
                                and (item_info_panel == null or not item_info_panel.visible) \
                                and not GameState.is_tutorial_active()


## Детерминированные демо-скриншоты обучения (этап 7): перед построением
## состояния профиль сбрасывается (копии сохранений стираются, new_game) —
## скриншот не зависит от прогресса, оставшегося в user:// от предыдущего
## запуска. Вызывается ТОЛЬКО из screenshot-сценариев.
func _dev_fresh_profile() -> void:
        for f in [SaveService.FILE_MAIN, SaveService.FILE_BACKUP, SaveService.FILE_TEMP]:
                GameState.platform.delete_save_file(f)
        GameState.new_game()


## Демо-выполнение сюжетных заказов story_01..story_XX (до любого номера
## 1–30): предметы раскладываются по свободным клеткам, затем заказ
## выполняется штатно (награды начисляются). Перед заказами, требующими
## закрытых цепочек, ремонты открывают wood (story_07+) и baking
## (story_14+) — ровно те же штатные try_repair, что и в игре.
## Недоступный заказ или ремонт НЕ выдаётся молча: демо останавливается
## с ошибкой в консоли.
func _dev_complete_story_orders(up_to: int) -> void:
        for n in range(1, up_to + 1):
                var oid := "story_%02d" % n
                if GameState.orders.is_completed(oid):
                        continue
                var order: OrderDefinition = GameState.registry.get_order(oid)
                if order == null:
                        push_error("demo: заказ %s не найден в реестре" % oid)
                        return
                # заказы на wood требуют открытой цепочки: открываем ремонтом
                if n >= 7 and not GameState.progression.is_chain_unlocked("wood"):
                        _dev_perform_chain_repairs(["remove_boxes", "clean_floor"])
                # заказы на выпечку требуют ремонта стен и окна
                if n >= 14 and not GameState.progression.is_chain_unlocked("baking"):
                        _dev_perform_chain_repairs(["repair_walls", "repair_window"])
                var cell := 0
                for r in order.get_requirements():
                        var need := int(r.get("count", 0))
                        for _c in range(need):
                                while cell < 48 and GameState.board.get_cell(cell).kind != BoardCell.Kind.EMPTY:
                                        cell += 1
                                if cell >= 48:
                                        push_error("demo: на поле нет свободных клеток для %s" % oid)
                                        return
                                GameState.board.place_item(ItemInstance.new(String(r.get("item_id", ""))), cell)
                var res: Dictionary = GameState.fulfill_order(oid)
                if not bool(res.ok):
                        push_error("demo: заказ %s не выполнен: %s" % [oid, String(res.get("reason", ""))])
                        return


## Штатное выполнение перечисленных ремонтов (текущий порядок ремонта
## соблюдается; отказ останавливает демо с ошибкой — ничего не выдаётся молча).
func _dev_perform_chain_repairs(repair_ids: Array) -> void:
        for rid in repair_ids:
                if GameState.room.is_repair_completed(rid):
                        continue
                var rr: Dictionary = GameState.try_repair(rid)
                if not bool(rr.ok):
                        push_error("demo: ремонт %s не выполнен: %s" % [rid, String(rr.get("reason", ""))])
                        return


## Штатное выполнение ТЕКУЩЕГО ремонта, пока он доступен (звёзды и
## требуемые заказы берутся из реального состояния профиля).
func _dev_perform_available_repairs() -> void:
        for _i in range(GameState.room.repair_count()):
                var rid := GameState.room.current_repair_id()
                if rid == "":
                        break
                var rr: Dictionary = GameState.try_repair(rid)
                if not bool(rr.ok):
                        break


func _capture_and_quit(path: String) -> void:
        if _capture_png(path):
                pass
        else:
                push_error("Не удалось сохранить скриншот: " + path)
        get_tree().quit()


## Сохранить PNG текущего кадра; false — не удалось (демо не молчит).
func _capture_png(path: String) -> bool:
        var tex := get_viewport().get_texture()
        if tex != null:
                var img := tex.get_image()
                if img != null and not img.is_empty():
                        var err := img.save_png(path)
                        if err == OK:
                                print("SCREENSHOT_SAVED: " + path)
                                return true
                        push_error("Не удалось сохранить скриншот, код " + str(err))
                        return false
        push_error("Не удалось получить изображение окна")
        return false
