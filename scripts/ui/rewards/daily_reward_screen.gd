class_name DailyRewardScreen
extends Control
## Экран ежедневной награды (этап 8): семидневный цикл, получение по
## нажатию «Забрать».
##
## Модальное надстройка над главным экраном (строится один раз, включается
## видимостью): затемнение + карточка с семью днями цикла, текущей серией
## и кнопкой получения. Состояние НЕ мутирует: чтение — только через
## высокоуровневые методы GameState (get_daily_reward_preview,
## is_daily_reward_available, get_daily_reward_total_claims), получение —
## только сигнал claim_requested (MainUI вызывает
## GameState.claim_daily_reward() ровно один раз на нажатие).
##
## Требования этапа 8:
##  - награда НЕ получается при открытии экрана, повторном открытии,
##    обновлении UI и закрытии — только по кнопке «Забрать» (активна
##    только при available=true);
##  - после получения экран сразу обновляется (сигнал
##    daily_reward_changed -> refresh);
##  - при already_claimed показывается «Получено сегодня» и countdown
##    до следующего UTC-дня;
##  - при clock_rollback — понятное нейтральное сообщение, остальная
##    игра остаётся доступной;
##  - закрытие экрана не меняет состояние и не оставляет полноэкранный
##    STOP-элемент (root просто скрывается);
##  - countdown обновляется не чаще одного раза в секунду и только пока
##    экран видим; сохранений и перестроения MainUI нет;
##  - интерактивные элементы не ниже 48 логических пикселей, тексты
##    не обрезаются при 720x1280 (= нативные 405x720).

signal close_requested
signal claim_requested

## Ширина карточки экрана (совпадает с центральной колонкой интерфейса).
const PANEL_WIDTH := 660.0
## Минимальная высота интерактивных элементов (тач-доступность).
const MIN_TOUCH_HEIGHT := 48.0
## Внутренние поля панели.
const PANEL_MARGIN := 14.0
## Интервал обновления countdown (сек): не чаще одного раза в секунду.
const COUNTDOWN_INTERVAL := 1.0

## Семь карточек дней: {panel, day_label, amount_label, status_label}.
var day_cards: Array = []
var streak_label: Label
var total_label: Label
var claim_button: Button
var status_label: Label
var countdown_label: Label

var _countdown_accum := 0.0


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_STOP
        set_anchors_preset(PRESET_FULL_RECT)
        visible = false
        _build()
        refresh()


func _build() -> void:
        # затемнение фона (часть корня: при закрытии скрывается целиком)
        var dim := ColorRect.new()
        dim.color = Color(0.18, 0.10, 0.06, 0.45)
        dim.set_anchors_preset(PRESET_FULL_RECT)
        dim.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(dim)

        var center := CenterContainer.new()
        center.set_anchors_preset(PRESET_FULL_RECT)
        center.mouse_filter = MOUSE_FILTER_STOP
        add_child(center)

        var panel := PanelContainer.new()
        panel.name = "DailyPanel"
        panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
        panel.add_theme_stylebox_override(
                "panel", AppTheme.flat_box(Color("#FFF7EA"), Color("#E3D2BB"), 2, 18))
        center.add_child(panel)

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", PANEL_MARGIN)
        margin.add_theme_constant_override("margin_right", PANEL_MARGIN)
        margin.add_theme_constant_override("margin_top", 12.0)
        margin.add_theme_constant_override("margin_bottom", 12.0)
        margin.mouse_filter = MOUSE_FILTER_IGNORE
        panel.add_child(margin)

        var col := VBoxContainer.new()
        col.add_theme_constant_override("separation", 10)
        col.mouse_filter = MOUSE_FILTER_IGNORE
        margin.add_child(col)

        # --- заголовок и закрытие (всегда доступно)
        var header := HBoxContainer.new()
        header.add_theme_constant_override("separation", 12)
        header.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(header)

        var title := Label.new()
        title.name = "TitleLabel"
        title.text = Loc.t("daily.title")
        title.add_theme_font_size_override("font_size", 30)
        title.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        title.mouse_filter = MOUSE_FILTER_IGNORE
        header.add_child(title)

        var close_button := Button.new()
        close_button.name = "CloseButton"
        AppTheme.configure_button(close_button, "icon_close", "")
        close_button.add_theme_font_size_override("font_size", 34)
        close_button.custom_minimum_size = Vector2(64.0, MIN_TOUCH_HEIGHT)
        close_button.pressed.connect(func() -> void: close_requested.emit())
        header.add_child(close_button)

        # --- пояснение цикла
        var info := Label.new()
        info.text = Loc.t("daily.cycle_info")
        info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        info.add_theme_font_size_override("font_size", 20)
        info.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        info.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(info)

        # --- семь дней цикла
        var days_row := HBoxContainer.new()
        days_row.name = "DaysRow"
        days_row.add_theme_constant_override("separation", 6)
        days_row.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(days_row)
        for i in range(1, DailyRewardService.CYCLE_DAYS + 1):
                days_row.add_child(_build_day_card(i))

        # --- серия и общее число получений
        streak_label = Label.new()
        streak_label.name = "StreakLabel"
        streak_label.add_theme_font_size_override("font_size", 24)
        streak_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        streak_label.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(streak_label)

        total_label = Label.new()
        total_label.name = "TotalLabel"
        total_label.add_theme_font_size_override("font_size", 20)
        total_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        total_label.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(total_label)

        # --- кнопка получения
        claim_button = Button.new()
        claim_button.name = "ClaimButton"
        AppTheme.configure_button(claim_button, "icon_confirmed", Loc.t("daily.claim") % 50)
        claim_button.custom_minimum_size = Vector2(0.0, 56.0)
        claim_button.pressed.connect(_on_claim_pressed)
        col.add_child(claim_button)

        # --- состояние и countdown
        status_label = Label.new()
        status_label.name = "StatusLabel"
        status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        status_label.add_theme_font_size_override("font_size", 22)
        status_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        status_label.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(status_label)

        countdown_label = Label.new()
        countdown_label.name = "CountdownLabel"
        countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        countdown_label.add_theme_font_size_override("font_size", 20)
        countdown_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        countdown_label.mouse_filter = MOUSE_FILTER_IGNORE
        col.add_child(countdown_label)

        # --- возврат в меню
        var back_button := Button.new()
        back_button.name = "BackButton"
        AppTheme.configure_button(back_button, "icon_back", Loc.t("daily.close"))
        back_button.custom_minimum_size = Vector2(0.0, MIN_TOUCH_HEIGHT)
        back_button.pressed.connect(func() -> void: close_requested.emit())
        col.add_child(back_button)


## Карточка дня i (1..7): номер, сумма награды, строка состояния.
func _build_day_card(day: int) -> PanelContainer:
        var card := PanelContainer.new()
        card.name = "DayCard%d" % day
        card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        card.custom_minimum_size = Vector2(0.0, 96.0)
        card.mouse_filter = MOUSE_FILTER_IGNORE

        var inner := VBoxContainer.new()
        inner.add_theme_constant_override("separation", 2)
        inner.alignment = BoxContainer.ALIGNMENT_CENTER
        inner.mouse_filter = MOUSE_FILTER_IGNORE
        card.add_child(inner)

        var day_label := Label.new()
        day_label.text = Loc.t("daily.day") % day
        day_label.add_theme_font_size_override("font_size", 16)
        day_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        day_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        day_label.mouse_filter = MOUSE_FILTER_IGNORE
        inner.add_child(day_label)

        var amount_label := Label.new()
        amount_label.text = str(DailyRewardService.REWARDS[day - 1])
        amount_label.add_theme_font_size_override("font_size", 26)
        amount_label.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)
        amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        amount_label.mouse_filter = MOUSE_FILTER_IGNORE
        inner.add_child(amount_label)

        var status_label := Label.new()
        status_label.text = ""
        status_label.add_theme_font_size_override("font_size", 14)
        status_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        status_label.mouse_filter = MOUSE_FILTER_IGNORE
        inner.add_child(status_label)

        day_cards.append({
                "panel": card,
                "day_label": day_label,
                "amount_label": amount_label,
                "status_label": status_label,
        })
        return card


func _process(delta: float) -> void:
        # countdown: не чаще одного раза в секунду и только пока экран
        # видим; никаких сохранений и перестроения MainUI
        if not visible:
                _countdown_accum = 0.0
                return
        _countdown_accum += delta
        if _countdown_accum >= COUNTDOWN_INTERVAL:
                _countdown_accum = 0.0
                refresh()


# ---------------------------------------------------------------- обновление

## Перерисовать по актуальному состоянию (идемпотентно: перерисовка
## только значениями; никаких изменений состояния и начислений).
func refresh() -> void:
        var p: Dictionary = GameState.get_daily_reward_preview()
        var available: bool = bool(p.get("available", false))
        var reason := String(p.get("reason", ""))
        var current_day := int(p.get("current_day", 1))
        var streak := int(p.get("streak", 0))
        var coins := int(p.get("reward_coins", 0))
        var secs := int(p.get("seconds_until_next_day", 0))

        for i in range(day_cards.size()):
                _style_day_card(i, current_day, reason)

        streak_label.text = Loc.t("daily.streak") % maxi(streak, 0)
        total_label.text = Loc.t("daily.total_claims") % GameState.get_daily_reward_total_claims()

        claim_button.text = Loc.t("daily.claim") % coins
        claim_button.disabled = not available

        match reason:
                DailyRewardService.REASON_AVAILABLE:
                        status_label.text = ""
                        countdown_label.text = ""
                        countdown_label.visible = false
                DailyRewardService.REASON_ALREADY_CLAIMED:
                        status_label.text = Loc.t("daily.claimed_today")
                        countdown_label.text = _format_countdown(secs)
                        countdown_label.visible = true
                DailyRewardService.REASON_CLOCK_ROLLBACK:
                        status_label.text = Loc.t("daily.clock_rollback")
                        countdown_label.text = ""
                        countdown_label.visible = false
                _:
                        # invalid_time и прочие безопасные состояния: нейтральный
                        # текст, остальная игра не блокируется
                        status_label.text = Loc.t("daily.invalid_time")
                        countdown_label.text = ""
                        countdown_label.visible = false


## Стиль карточки дня: пройден / сегодня / будущий / нейтральный.
func _style_day_card(index: int, current_day: int, reason: String) -> void:
        if index < 0 or index >= day_cards.size():
                return
        var day := index + 1
        var card: Dictionary = day_cards[index]
        var panel: PanelContainer = card["panel"]
        var status: Label = card["status_label"]
        var is_today := day == current_day \
                        and (reason == DailyRewardService.REASON_AVAILABLE \
                        or reason == DailyRewardService.REASON_ALREADY_CLAIMED)
        var is_passed := (day < current_day) \
                        or (reason == DailyRewardService.REASON_ALREADY_CLAIMED and day == current_day) \
                        or (reason == DailyRewardService.REASON_CLOCK_ROLLBACK and day == current_day)
        if reason == DailyRewardService.REASON_INVALID_TIME:
                is_today = false
                is_passed = false
        var style: StyleBoxFlat
        var status_text := ""
        if is_today and reason == DailyRewardService.REASON_ALREADY_CLAIMED:
                # сегодняшний день уже получен (внутри того же UTC-дня)
                style = AppTheme.flat_box(Color("#E7EEDF"), AppTheme.COLOR_GREEN, 3, 12)
                status_text = Loc.t("daily.card.done_today")
        elif is_today:
                # сегодняшняя доступная награда
                style = AppTheme.flat_box(Color("#FFF7EA"), AppTheme.COLOR_ACCENT, 3, 12)
                status_text = Loc.t("daily.card.today")
        elif is_passed:
                # пройденные дни текущей серии
                style = AppTheme.flat_box(Color("#FBE9C4"), AppTheme.COLOR_GOLD, 2, 12)
                status_text = Loc.t("daily.card.passed")
        else:
                style = AppTheme.flat_box(Color("#EFE7D8"), Color("#CDBFA8"), 2, 12)
        panel.add_theme_stylebox_override("panel", style)
        status.text = status_text


## Countdown до следующего UTC-дня: H:MM:SS; значение безопасное
## (никогда не отрицательное — ограничение в сервисе).
func _format_countdown(secs: int) -> String:
        var s := maxi(secs, 0)
        var h := s / 3600
        var m := (s % 3600) / 60
        var ss := s % 60
        return Loc.t("daily.next_in") % [h, m, ss]


# ---------------------------------------------------------------- действия

## Нажатие «Забрать»: ровно один сигнал — MainUI вызывает
## GameState.claim_daily_reward() ровно один раз; повторные нажатия
## до обновления экрана невозможны двойной награды не дают (сервис
## отклоняет второй claim в тот же день).
func _on_claim_pressed() -> void:
        if claim_button != null and claim_button.disabled:
                return
        claim_requested.emit()
