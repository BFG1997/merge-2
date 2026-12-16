class_name MockAdOverlay
extends CanvasLayer
## Тестовый рекламный экран (этап 9). Создаётся ТОЛЬКО MockAdsProvider'ом
## для автотестов и demo-сценариев — production-сборки его не используют.
##
## Честное обозначение: крупная подпись «Тестовая реклама» и пояснение
## «Не является платформенной рекламой». Никаких реальных рекламных
## баннеров, внешних ссылок и сетевых запросов.
##
## Модальность: полноэкранный слой с mouse_filter=STOP — игровой ввод
## блокируется только этим ВИДИМЫМ слоем. После завершения показа слой
## удаляется целиком (queue_free) — невидимого STOP-слоя не остаётся.
##
## Состояние не мутирует и ничего не начисляет: кнопки лишь отправляют
## сигналы провайдеру (reward_requested / close_requested), все решения
## и начисления выполняют AdsService и GameState.

## Пользователь завершил тестовый просмотр (кнопка «Завершить и
## получить награду» — только rewarded-экран).
signal reward_requested(request_id: String)
## Пользователь закрыл тестовый экран без завершения просмотра.
signal close_requested(request_id: String)

## Ширина карточки (совпадает с центральной колонкой интерфейса).
const PANEL_WIDTH := 660.0
## Минимальная высота интерактивных элементов (тач-доступность).
const MIN_TOUCH_HEIGHT := 56.0

## Идентификатор запроса, к которому относится экран.
var request_id := ""
## Тип экрана: "rewarded" или "interstitial".
var kind := ""
## Сумма награды для подписи (только rewarded).
var rewarded_coins := 0
## Метка суммы награды («Награда: N монет») — только rewarded.
var reward_label: Label
## Кнопка «Завершить и получить награду» — только rewarded.
var complete_button: Button
## Кнопка закрытия (всегда).
var close_button: Button

var _panel: PanelContainer


func _ready() -> void:
        layer = 100
        _build()


func setup(p_kind: String, p_request_id: String, p_rewarded_coins: int) -> void:
        kind = p_kind
        request_id = p_request_id
        rewarded_coins = p_rewarded_coins
        _refresh_reward_text()
        _apply_kind()


## Обновить подпись награды (вызывается из setup и после _build).
func _refresh_reward_text() -> void:
        if reward_label != null:
                reward_label.text = Loc.t("ads.mock_reward") % maxi(rewarded_coins, 0)


## Построение карточки (вызывается один раз при создании).
func _build() -> void:
        var root := Control.new()
        root.name = "MockAdRoot"
        root.set_anchors_preset(Control.PRESET_FULL_RECT)
        root.mouse_filter = Control.MOUSE_FILTER_STOP
        add_child(root)

        var dim := ColorRect.new()
        dim.color = Color(0.12, 0.07, 0.04, 0.72)
        dim.set_anchors_preset(Control.PRESET_FULL_RECT)
        dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
        root.add_child(dim)

        var center := CenterContainer.new()
        center.set_anchors_preset(Control.PRESET_FULL_RECT)
        center.mouse_filter = Control.MOUSE_FILTER_IGNORE
        root.add_child(center)

        _panel = PanelContainer.new()
        _panel.name = "MockAdPanel"
        _panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
        _panel.add_theme_stylebox_override("panel",
                        AppTheme.flat_box(Color("#FFF7EA"), Color("#E3D2BB"), 2, 18))
        center.add_child(_panel)

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", 16)
        margin.add_theme_constant_override("margin_right", 16)
        margin.add_theme_constant_override("margin_top", 14)
        margin.add_theme_constant_override("margin_bottom", 14)
        margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _panel.add_child(margin)

        var col := VBoxContainer.new()
        col.add_theme_constant_override("separation", 10)
        col.mouse_filter = Control.MOUSE_FILTER_IGNORE
        margin.add_child(col)

        # --- честная подпись тестовой рекламы
        var title := Label.new()
        title.name = "MockAdTitle"
        title.text = Loc.t("ads.mock_title")
        title.add_theme_font_size_override("font_size", 32)
        title.add_theme_color_override("font_color", AppTheme.COLOR_ACCENT_DARK)
        title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        title.mouse_filter = Control.MOUSE_FILTER_IGNORE
        col.add_child(title)

        var subtitle := Label.new()
        subtitle.name = "MockAdSubtitle"
        subtitle.text = Loc.t("ads.mock_subtitle")
        subtitle.add_theme_font_size_override("font_size", 20)
        subtitle.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
        col.add_child(subtitle)

        # --- награда (только rewarded; текст задаётся в setup)
        reward_label = Label.new()
        reward_label.name = "MockAdReward"
        reward_label.add_theme_font_size_override("font_size", 26)
        reward_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        reward_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
        col.add_child(reward_label)

        # --- «тело» тестовой рекламы: локальная заглушка без сети
        var body := PanelContainer.new()
        body.add_theme_stylebox_override("panel",
                        AppTheme.flat_box(Color("#F0E2CC"), Color("#D8C4A8"), 2, 12))
        body.mouse_filter = Control.MOUSE_FILTER_IGNORE
        col.add_child(body)
        var body_text := Label.new()
        body_text.name = "MockAdBody"
        body_text.text = Loc.t("ads.mock_body")
        body_text.add_theme_font_size_override("font_size", 22)
        body_text.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        body_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        body_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        body_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        body_text.custom_minimum_size = Vector2(0.0, 120.0)
        body_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
        body.add_child(body_text)

        # --- кнопка «Завершить и получить награду» (только rewarded)
        complete_button = Button.new()
        complete_button.name = "CompleteButton"
        AppTheme.configure_button(complete_button, "icon_rewarded", Loc.t("ads.mock_complete"))
        complete_button.add_theme_font_size_override("font_size", 24)
        complete_button.custom_minimum_size = Vector2(0.0, MIN_TOUCH_HEIGHT)
        complete_button.pressed.connect(
                        func() -> void: reward_requested.emit(request_id))
        col.add_child(complete_button)

        # --- кнопка закрытия (всегда)
        close_button = Button.new()
        close_button.name = "CloseButton"
        AppTheme.configure_button(close_button, "icon_close", Loc.t("ads.mock_close"))
        close_button.add_theme_font_size_override("font_size", 24)
        close_button.custom_minimum_size = Vector2(0.0, MIN_TOUCH_HEIGHT)
        close_button.pressed.connect(
                        func() -> void: close_requested.emit(request_id))
        col.add_child(close_button)

        _refresh_reward_text()
        _apply_kind()


## Показ/скрытие элементов по типу экрана (kind задаётся до добавления
## в дерево или в setup — оба вызова покрыты).
func _apply_kind() -> void:
        var rewarded := kind == "rewarded"
        if reward_label != null:
                reward_label.visible = rewarded
        if complete_button != null:
                complete_button.visible = rewarded


## Награда N монет действительно видна на экране (для demo-проверок:
## подпись содержит сумму, переданную провайдером).
func has_reward_text() -> bool:
        return reward_label != null and reward_label.visible \
                        and String(reward_label.text).find(str(maxi(rewarded_coins, 0))) != -1
