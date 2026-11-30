extends Control
## Корневой экран игры. Компоновка (этап 2):
##   [Ур.][Опыт] ... [★][Монеты][Меню]        — HUD
##   [Карточка 1][Карточка 2][Карточка 3]     — до трёх активных заказов
##   Merge-поле 6x8 (центр)                   — видимо без прокрутки
##   [Состояние последнего генератора]
## Три карточки компактные (один класс OrderCardView); длинная реплика
## показывается полностью по нажатию на карточку. Когда все 12 сюжетных
## заказов выполнены — вместо карточек сообщение о следующем этапе.
## Учтены безопасные зоны, кнопки от 48 логических пикселей,
## на широком экране контент остаётся центрированной колонкой.

const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const ORDER_SCENE := preload("res://scenes/ui/order_card.tscn")
const BOARD_SCENE := preload("res://scenes/merge/merge_board.tscn")
## Максимум одновременно доступных заказов (сюжетное окно).
const ORDER_CARDS_MAX := 3

var safe_area: Control
var hud: Hud
var orders_row: HBoxContainer
var order_cards: Array[OrderCardView] = []
var all_done_label: Label
var board_view: MergeBoardView
var status_label: Label
var toast_label: Label

var _toast_tween: Tween
var _status_accum := 1.0


func _ready() -> void:
        theme = AppTheme.make_default()
        mouse_filter = MOUSE_FILTER_STOP
        _build_background()
        _build_layout()
        _connect_state()
        refresh_all()
        _apply_safe_area()
        get_viewport().size_changed.connect(_apply_safe_area)
        _maybe_screenshot()


func _build_background() -> void:
        var bg := ColorRect.new()
        bg.color = AppTheme.COLOR_BG
        bg.set_anchors_preset(PRESET_FULL_RECT)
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
        col.add_theme_constant_override("separation", 12)
        col.mouse_filter = MOUSE_FILTER_IGNORE
        col.custom_minimum_size = Vector2(660.0, 0.0)
        col.size_flags_vertical = Control.SIZE_FILL
        hcenter.add_child(col)

        var rspacer := Control.new()
        rspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        rspacer.mouse_filter = MOUSE_FILTER_IGNORE
        hcenter.add_child(rspacer)

        hud = HUD_SCENE.instantiate() as Hud
        col.add_child(hud)
        hud.settings_requested.connect(_open_settings)

        # ряд компактных карточек заказов (скрытые карточки не занимают место)
        orders_row = HBoxContainer.new()
        orders_row.add_theme_constant_override("separation", 10)
        orders_row.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(orders_row)
        for i in range(ORDER_CARDS_MAX):
                var card := ORDER_SCENE.instantiate() as OrderCardView
                card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                card.message_requested.connect(_show_toast)
                orders_row.add_child(card)
                order_cards.append(card)

        # сообщение после завершения всех 12 сюжетных заказов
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

        var board_wrap := CenterContainer.new()
        board_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
        board_wrap.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(board_wrap)

        board_view = BOARD_SCENE.instantiate() as MergeBoardView
        board_wrap.add_child(board_view)

        status_label = Label.new()
        status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        status_label.mouse_filter = MOUSE_FILTER_IGNORE
        status_label.custom_minimum_size = Vector2(0.0, 44.0)
        status_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        col.add_child(status_label)

        toast_label = Label.new()
        toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        toast_label.add_theme_font_size_override("font_size", 24)
        toast_label.add_theme_color_override("font_color", Color("#5D4037"))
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


func _connect_state() -> void:
        GameState.toast.connect(_show_toast)
        GameState.orders.order_completed.connect(_on_order_completed)
        GameState.orders.state_changed.connect(func(_order_id: String) -> void: _refresh_orders())
        GameState.progression.chain_unlocked.connect(func(_chain: String) -> void: _refresh_orders())
        GameState.game_loaded.connect(func(_n: bool) -> void: refresh_all())
        GameState.game_reset.connect(refresh_all)


func refresh_all() -> void:
        _refresh_orders()
        _update_status()


func _process(delta: float) -> void:
        _status_accum += delta
        if _status_accum >= 0.3:
                _status_accum = 0.0
                _update_status()


func _update_status() -> void:
        if status_label != null:
                status_label.text = GameState.generator_status_text()


# ---------------------------------------------------------------- заказы

## Распределение окна активных заказов по карточкам (скрытые не занимают
## место); после story_12 — сообщение о следующем этапе.
func _refresh_orders() -> void:
        var window: Array = GameState.orders.active_window()
        for i in range(ORDER_CARDS_MAX):
                var card := order_cards[i]
                var oid: String = window[i] if i < window.size() else ""
                if card.order_id != oid:
                        card.order_id = oid
                card.refresh()
        all_done_label.visible = window.is_empty() and GameState.orders.story_finished()


# ---------------------------------------------------------------- уведомления

func _show_toast(text: String) -> void:
        if toast_label == null:
                return
        toast_label.text = text
        if _toast_tween != null and _toast_tween.is_valid():
                _toast_tween.kill()
        toast_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
        _toast_tween = toast_label.create_tween()
        _toast_tween.tween_interval(1.5)
        _toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.45)


func _notification(what: int) -> void:
        # потеря фокуса — безопасно отменяем перетаскивание (GameState сохранил игру)
        if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
                if board_view != null:
                        board_view.cancel_drag()


## Анимация начисленной награды: «+N монет» летит к счётчику.
func _on_order_completed(_order_id: String, reward: Dictionary) -> void:
        _update_status()
        _refresh_orders()
        var coins := int(reward.get("coins", 0))
        var xp := int(reward.get("xp", 0))
        if coins <= 0 and xp <= 0:
                return
        var fly := Label.new()
        fly.text = "+%d" % maxi(coins, 1)
        fly.add_theme_font_size_override("font_size", 36)
        fly.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)
        fly.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(fly)
        var start: Vector2 = orders_row.global_position + Vector2(orders_row.size.x * 0.5 - 20.0, 26.0)
        var end: Vector2 = Vector2(60.0, 30.0)
        if hud != null:
                end = hud.get_coins_position() - Vector2(20.0, 36.0)
        fly.position = start
        var tw := fly.create_tween()
        tw.set_parallel(true)
        tw.tween_property(fly, "position", end, 0.8) \
                .set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
        tw.tween_property(fly, "modulate:a", 0.0, 0.45).set_delay(0.4)
        tw.chain().tween_callback(fly.queue_free)
        tw.chain().tween_callback(_pulse_hud)


func _pulse_hud() -> void:
        if hud != null and is_instance_valid(hud):
                hud.pulse_coins()


# ---------------------------------------------------------------- меню и сброс

func _open_settings() -> void:
        var dlg := AcceptDialog.new()
        dlg.title = Loc.t("settings.title")
        var vb := VBoxContainer.new()
        vb.add_theme_constant_override("separation", 12)
        var info := Label.new()
        info.text = "%s\n%s\n%s" % [
                Loc.t("settings.version") % GameState.APP_VERSION,
                Loc.t("settings.platform") % GameState.platform.platform_id,
                Loc.t("settings.revision") % GameState.revision,
        ]
        info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
        vb.add_child(info)
        var reset_btn := Button.new()
        reset_btn.text = Loc.t("settings.reset")
        reset_btn.custom_minimum_size = Vector2(0.0, 56.0)
        reset_btn.pressed.connect(_confirm_reset.bind(dlg))
        vb.add_child(reset_btn)
        dlg.add_child(vb)
        dlg.confirmed.connect(dlg.queue_free)
        dlg.canceled.connect(dlg.queue_free)
        dlg.close_requested.connect(dlg.queue_free)
        add_child(dlg)
        dlg.popup_centered(Vector2i(480, 340))


func _confirm_reset(dlg: AcceptDialog) -> void:
        dlg.queue_free()
        var conf := ConfirmationDialog.new()
        conf.dialog_text = Loc.t("settings.reset_confirm")
        conf.ok_button_text = Loc.t("settings.reset_yes")
        conf.cancel_button_text = Loc.t("settings.reset_no")
        conf.confirmed.connect(_do_reset)
        conf.confirmed.connect(conf.queue_free)
        conf.canceled.connect(conf.queue_free)
        add_child(conf)
        conf.popup_centered(Vector2i(460, 240))


func _do_reset() -> void:
        GameState.reset_progress()


# ---------------------------------------------------------------- безопасная зона

func _apply_safe_area() -> void:
        if safe_area == null:
                return
        var vp := get_viewport()
        var window := get_window()
        if vp == null or window == null:
                return
        var wa: Rect2i = DisplayServer.get_display_safe_area()
        var win_size: Vector2i = window.size
        var x0: int = clampi(wa.position.x, 0, win_size.x)
        var y0: int = clampi(wa.position.y, 0, win_size.y)
        var x1: int = clampi(wa.end.x, 0, win_size.x)
        var y1: int = clampi(wa.end.y, 0, win_size.y)
        var vp_size: Vector2 = vp.get_visible_rect().size
        if x1 - x0 <= 10 or y1 - y0 <= 10 or vp_size.x <= 1.0 or vp_size.y <= 1.0:
                _set_safe_rect(Rect2(Vector2.ZERO, vp_size))
                return
        var inv: Transform2D = vp.get_final_transform().affine_inverse()
        var p0: Vector2 = (inv * Vector2(x0, y0)).clamp(Vector2.ZERO, vp_size)
        var p1: Vector2 = (inv * Vector2(x1, y1)).clamp(Vector2.ZERO, vp_size)
        _set_safe_rect(Rect2(p0, p1 - p0))


func _set_safe_rect(r: Rect2) -> void:
        safe_area.anchor_left = 0.0
        safe_area.anchor_top = 0.0
        safe_area.anchor_right = 0.0
        safe_area.anchor_bottom = 0.0
        safe_area.offset_left = r.position.x
        safe_area.offset_top = r.position.y
        safe_area.offset_right = r.end.x
        safe_area.offset_bottom = r.end.y


# ---------------------------------------------------------------- dev: скриншот

## Запуск: godot --path . -- --screenshot [путь]
## (инструмент разработки; строит демо-состояние и сохраняет PNG)
func _maybe_screenshot() -> void:
        var args := OS.get_cmdline_user_args()
        if not args.has("--screenshot"):
                return
        var path := "user://screenshot.png"
        for i in range(args.size()):
                if args[i] == "--screenshot" and i + 1 < args.size():
                        path = args[i + 1]
                        break
        _run_screenshot(path)


func _run_screenshot(path: String) -> void:
        await get_tree().create_timer(0.5).timeout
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
        var tex := get_viewport().get_texture()
        if tex != null:
                var img := tex.get_image()
                if img != null and not img.is_empty():
                        var err := img.save_png(path)
                        if err == OK:
                                print("SCREENSHOT_SAVED: " + path)
                        else:
                                push_error("Не удалось сохранить скриншот, код " + str(err))
        get_tree().quit()
