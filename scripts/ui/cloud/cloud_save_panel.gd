class_name CloudSavePanel
extends Control
## Панель облачного сохранения (этап 10).
##
## Модальная надстройка над главным экраном (строится один раз, включается
## видимостью — как экран ежедневной награды). Состояние НЕ мутирует:
## чтение — только через GameState.get_cloud_status(), действия — только
## вызовы GameState.cloud_check/cloud_upload/cloud_download/cloud_delete
## ровно один раз на нажатие. Все решения (сравнение копий, применение,
## подтверждения) принимает GameState/CloudSaveService — панель только
## отображает статус и спрашивает подтверждения.
##
## Требования этапа 10:
##  - при NullCloudSaveProvider панель честно показывает «Облако
##    недоступно на этой платформе», кнопки синхронизации отключены,
##    никаких имитаций успешной синхронизации;
##  - cloud_newer — предложение загрузить облачную копию (с ревизиями
##    обеих копий) через ConfirmationDialog, БЕЗ автоматического
##    применения;
##  - conflict — отдельный КОМПАКТНЫЙ центрированный экран конфликта
##    (этап 10.1) с явным выбором «Оставить локальный прогресс» /
##    «Загрузить облачный прогресс» (время устройства не выбирает копию
##    само); заголовок виден, ревизии читаются, кнопки >= 48, окно целиком
##    в 405×720, после выбора блокирующего слоя не остаётся;
##  - stale_read (этап 10.1) — после локальных изменений старое решение
##    не показывается как актуальное: «Загрузить из облака» отключена,
##    «Сохранить в облако» сначала выполняет новую проверку, панель
##    показывает «Состояние изменилось, проверьте облако ещё раз»;
##  - потенциально разрушительные действия (перезапись облака, замена
##    локального прогресса, удаление облачной копии) — только через
##    ConfirmationDialog с однозначными подписями;
##  - busy — понятный индикатор без бесконечной анимации, кнопки
##    отключены; повторное нажатие не создаёт вторую операцию;
##  - панель полностью блокирует игровой ввод ТОЛЬКО пока видима; после
##    закрытия ввод восстанавливается, невидимого STOP-слоя не остаётся
##    (MainUI учитывает панель в безопасном моменте interstitial);
##  - закрытие панели до завершения операции безопасно: операция
##    продолжается в CloudSaveService, панель просто перестаёт быть
##    видимой (к freed Node никто не обращается — сервис не знает UI);
##  - интерактивные элементы не ниже 48 логических пикселей, тексты
##    не обрезаются при 720x1280 (= нативные 405x720).

signal close_requested

## Ширина карточки панели (совпадает с центральной колонкой интерфейса).
const PANEL_WIDTH := 660.0
## Ширина КОМПАКТНОЙ карточки экрана конфликта (этап 10.1): заметно уже
## экрана, без пустых зон; при 405×720 карточка целиком в окне.
const CONFLICT_CARD_WIDTH := 560.0
## Минимальная высота интерактивных элементов (тач-доступность).
const MIN_TOUCH_HEIGHT := 48.0

## Показывать кнопку удаления только когда облачная копия известна
## и существует (после проверки облака, decision != cloud_empty).
var _title_label: Label
var _status_label: Label
var _local_label: Label
var _cloud_label: Label
var _message_label: Label
var _busy_label: Label
var _check_button: Button
var _upload_button: Button
var _download_button: Button
var _delete_button: Button
var _close_button: Button
var _button_box: VBoxContainer
## Ожидание завершения проверки перед upload (панель сама вызвала
## cloud_check по нажатию «Сохранить в облако» без данных).
var _pending_upload := false
## Открытый экран конфликта (Control-карточка внутри панели; освобождается
## при выборе, закрытии панели — блокирующего слоя не остаётся).
var _conflict_dialog: Control = null


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_STOP
        set_anchors_preset(PRESET_FULL_RECT)
        visible = false
        _build()


# ---------------------------------------------------------------- построение

func _build() -> void:
        # затемнение фона (часть корня: при закрытии скрывается целиком)
        var dim := ColorRect.new()
        dim.name = "CloudDim"
        dim.color = Color(0.18, 0.10, 0.06, 0.45)
        dim.set_anchors_preset(PRESET_FULL_RECT)
        dim.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(dim)

        var center := CenterContainer.new()
        center.name = "CloudCenter"
        center.set_anchors_preset(PRESET_FULL_RECT)
        center.mouse_filter = MOUSE_FILTER_STOP
        add_child(center)

        var panel := PanelContainer.new()
        panel.name = "CloudPanelCard"
        panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
        panel.add_theme_stylebox_override(
                "panel", AppTheme.flat_box(Color("#FFF7EA"), Color("#E3D2BB"), 2, 18))
        center.add_child(panel)

        var vb := VBoxContainer.new()
        vb.name = "CloudPanelBox"
        vb.add_theme_constant_override("separation", 10)
        panel.add_child(vb)

        _title_label = Label.new()
        _title_label.name = "CloudTitle"
        _title_label.text = Loc.t("cloud.title")
        _title_label.add_theme_font_size_override("font_size", 30)
        _title_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        _title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        vb.add_child(_title_label)

        _status_label = Label.new()
        _status_label.name = "CloudStatus"
        _status_label.add_theme_font_size_override("font_size", 22)
        _status_label.add_theme_color_override("font_color", AppTheme.COLOR_ACCENT_DARK)
        _status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        vb.add_child(_status_label)

        _local_label = Label.new()
        _local_label.name = "CloudLocalInfo"
        _local_label.add_theme_font_size_override("font_size", 18)
        _local_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        _local_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        vb.add_child(_local_label)

        _cloud_label = Label.new()
        _cloud_label.name = "CloudCloudInfo"
        _cloud_label.add_theme_font_size_override("font_size", 18)
        _cloud_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        _cloud_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        vb.add_child(_cloud_label)

        _message_label = Label.new()
        _message_label.name = "CloudMessage"
        _message_label.add_theme_font_size_override("font_size", 18)
        _message_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT_SOFT)
        _message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        _message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        vb.add_child(_message_label)

        _busy_label = Label.new()
        _busy_label.name = "CloudBusy"
        _busy_label.text = Loc.t("cloud.busy")
        _busy_label.add_theme_font_size_override("font_size", 20)
        _busy_label.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)
        _busy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _busy_label.visible = false
        vb.add_child(_busy_label)

        _button_box = VBoxContainer.new()
        _button_box.name = "CloudButtons"
        _button_box.add_theme_constant_override("separation", 8)
        vb.add_child(_button_box)

        _check_button = _make_button("CloudCheckButton", "cloud.check")
        _check_button.pressed.connect(_on_check_pressed)
        _button_box.add_child(_check_button)

        _upload_button = _make_button("CloudUploadButton", "cloud.upload")
        _upload_button.pressed.connect(_on_upload_pressed)
        _button_box.add_child(_upload_button)

        _download_button = _make_button("CloudDownloadButton", "cloud.download")
        _download_button.pressed.connect(_on_download_pressed)
        _button_box.add_child(_download_button)

        _delete_button = _make_button("CloudDeleteButton", "cloud.delete")
        _delete_button.pressed.connect(_on_delete_pressed)
        _button_box.add_child(_delete_button)

        _close_button = _make_button("CloudCloseButton", "cloud.close")
        _close_button.pressed.connect(_on_close_pressed)
        _button_box.add_child(_close_button)


func _make_button(node_name: String, key: String) -> Button:
        var b := Button.new()
        b.name = node_name
        b.text = Loc.t(key)
        var icon_name := "icon_cloud_save"
        if key == "cloud.delete":
                icon_name = "icon_close"
        elif key == "cloud.close":
                icon_name = "icon_back"
        AppTheme.configure_button(b, icon_name, Loc.t(key))
        b.custom_minimum_size = Vector2(0.0, MIN_TOUCH_HEIGHT)
        return b


# ---------------------------------------------------------------- открытие/закрытие

## Открыть панель (MainUI). Если облако доступно и данных ещё нет —
## сразу честная проверка (статус busy_read до ответа провайдера).
func open_panel() -> void:
        _pending_upload = false
        visible = true
        refresh()
        var st := GameState.get_cloud_status()
        if bool(st.get("available", false)) and not bool(st.get("has_read_info", false)) \
                        and not bool(st.get("busy", false)):
                GameState.cloud_check()
                refresh()


## Закрыть панель: подтверждающие диалоги убираются вместе с ней,
## ввод восстанавливается (невидимого блокирующего слоя не остаётся),
## идущая облачная операция продолжает выполняться в сервисе.
func close_panel() -> void:
        _pending_upload = false
        _close_dialogs()
        visible = false


func _on_close_pressed() -> void:
        close_requested.emit()


func _close_dialogs() -> void:
        for child in get_children():
                if child is Window:
                        (child as Window).queue_free()
                elif child == _conflict_dialog:
                        _conflict_dialog.queue_free()
                        _conflict_dialog = null


# ---------------------------------------------------------------- обновление

## Единственный источник отображаемого состояния — GameState.
func refresh() -> void:
        if not visible:
                return
        var st := GameState.get_cloud_status()
        var available := bool(st.get("available", false))
        var busy := bool(st.get("busy", false))
        var status := String(st.get("status", CloudSaveService.STATUS_IDLE))
        var decision := String(st.get("decision", ""))
        var stale := bool(st.get("read_info_stale", false))

        # статус
        _status_label.text = _status_text(status, available)
        # локальная копия: ревизия и дата последнего сохранения
        var local_rev := int(st.get("local_revision", 0))
        var local_updated := String(st.get("local_updated_at", ""))
        if local_updated == "":
                _local_label.text = Loc.t("cloud.local_no_save") % local_rev
        else:
                _local_label.text = Loc.t("cloud.local_info") % [local_rev, local_updated]
        # облачная копия: известна только после СВЕЖЕЙ проверки; устаревшее
        # решение не показывается как актуальное (после локальных изменений
        # оно могло уже поменяться — требуется новое чтение)
        if not available:
                _cloud_label.text = Loc.t("cloud.cloud_unknown")
        elif stale or decision == "" or not bool(st.get("has_read_info", false)):
                _cloud_label.text = Loc.t("cloud.cloud_unknown")
        elif status == CloudSaveService.STATUS_CLOUD_EMPTY:
                _cloud_label.text = Loc.t("cloud.cloud_empty")
        else:
                var cb: Dictionary = st.get("cloud", {})
                _cloud_label.text = Loc.t("cloud.cloud_info") % [
                                int(cb.get("revision", 0)), String(cb.get("updated_at", ""))]
        # сообщение об ошибке; устаревшее чтение — понятная подсказка вместо
        # старого решения (приоритет выше подсказок решений); недоступность —
        # честная причина (этап 11): SDK загружается / требуется вход /
        # недоступно на платформе
        var err := String(st.get("error", ""))
        if not available:
                var unavail := String(st.get("unavailable_reason", ""))
                if unavail == "auth_required":
                        _message_label.text = Loc.t("cloud.auth_required")
                elif unavail == "sdk_loading":
                        _message_label.text = Loc.t("platform.sdk_loading")
                else:
                        _message_label.text = Loc.t("cloud.unavailable")
        elif err != "":
                _message_label.text = _error_text(err)
        elif stale:
                _message_label.text = Loc.t("cloud.stale_hint")
        elif decision != "" and decision != "same":
                _message_label.text = _decision_hint(decision)
        else:
                _message_label.text = ""
        # busy-индикатор: виден только во время операции (без анимации)
        _busy_label.visible = busy
        # кнопки: всё отключено при недоступности и в busy; загрузка — только
        # при свежем решении, допускающем восстановление (stale отключает)
        _check_button.disabled = not available or busy
        _upload_button.disabled = not available or busy
        _download_button.disabled = not available or busy \
                        or not bool(st.get("has_read_info", false)) \
                        or not (decision == "cloud_newer" or decision == "conflict"
                                        or decision == "local_empty")
        _delete_button.disabled = not available or busy \
                        or not bool(st.get("has_read_info", false)) \
                        or decision == "" or decision == "cloud_empty"
        _delete_button.visible = bool(st.get("has_read_info", false)) \
                        and decision != "" and decision != "cloud_empty"
        _close_button.disabled = false


func _status_text(status: String, available: bool) -> String:
        if not available:
                return Loc.t("cloud.status.unavailable")
        match status:
                CloudSaveService.STATUS_IDLE:
                        return Loc.t("cloud.status.idle")
                CloudSaveService.STATUS_BUSY_READ:
                        return Loc.t("cloud.status.busy_read")
                CloudSaveService.STATUS_BUSY_WRITE:
                        return Loc.t("cloud.status.busy_write")
                CloudSaveService.STATUS_BUSY_DELETE:
                        return Loc.t("cloud.status.busy_delete")
                CloudSaveService.STATUS_CLOUD_EMPTY:
                        return Loc.t("cloud.status.cloud_empty")
                CloudSaveService.STATUS_SYNCED:
                        return Loc.t("cloud.status.synced")
                CloudSaveService.STATUS_LOCAL_NEWER:
                        return Loc.t("cloud.status.local_newer")
                CloudSaveService.STATUS_CLOUD_NEWER:
                        return Loc.t("cloud.status.cloud_newer")
                CloudSaveService.STATUS_CONFLICT:
                        return Loc.t("cloud.status.conflict")
                CloudSaveService.STATUS_OFFLINE:
                        return Loc.t("cloud.status.offline")
                CloudSaveService.STATUS_INVALID_CLOUD:
                        return Loc.t("cloud.status.invalid_cloud")
                CloudSaveService.STATUS_UNSUPPORTED_FUTURE_SCHEMA:
                        return Loc.t("cloud.status.unsupported_future_schema")
                _:
                        return Loc.t("cloud.status.error")


## Подсказка по решению классификатора (без действий — только объяснение).
func _decision_hint(decision: String) -> String:
        match decision:
                "cloud_newer":
                        return Loc.t("cloud.hint.cloud_newer")
                "local_newer":
                        return Loc.t("cloud.hint.local_newer")
                "local_empty":
                        return Loc.t("cloud.hint.local_empty")
                "conflict":
                        return Loc.t("cloud.hint.conflict")
                _:
                        return ""


func _error_text(err: String) -> String:
        return Loc.t("cloud.error_prefix") + err


# ---------------------------------------------------------------- действия

## «Проверить облако»: ровно один вызов на нажатие.
func _on_check_pressed() -> void:
        GameState.cloud_check()
        refresh()


## «Сохранить в облако»: без СВЕЖИХ данных — сначала проверка (её результат
## обработает on_cloud_changed с _pending_upload; устаревшее чтение тоже
## требует нового); при однозначно безопасном решении (cloud_empty/same) —
## запись сразу; иначе — подтверждение перезаписи облачной копии.
func _on_upload_pressed() -> void:
        var st := GameState.get_cloud_status()
        if not bool(st.get("has_read_info", false)) and not bool(st.get("busy", false)):
                _pending_upload = true
                GameState.cloud_check()
                refresh()
                return
        _upload_with_decision(st)


func _upload_with_decision(st: Dictionary) -> void:
        # страховой контроль: решение принимается только по свежим данным;
        # если данных нет/устарели — сначала новое чтение (подтверждающий
        # диалог по устаревшему решению не открывается)
        if not bool(st.get("has_read_info", false)):
                if not bool(st.get("busy", false)):
                        _pending_upload = true
                        GameState.cloud_check()
                        refresh()
                return
        var decision := String(st.get("decision", ""))
        if decision == "cloud_empty" or decision == "same":
                GameState.cloud_upload(false)
                refresh()
                return
        # неоднозначный случай: перезапись облака требует подтверждения
        var cloud_rev := 0
        var local_rev := int(st.get("local_revision", 0))
        var cb: Dictionary = st.get("cloud", {})
        cloud_rev = int(cb.get("revision", 0))
        _show_confirm("CloudUploadConfirm",
                        Loc.t("cloud.confirm.upload_text") % [cloud_rev, local_rev],
                        Loc.t("cloud.confirm.yes"), Loc.t("cloud.confirm.no"),
                        _on_upload_confirmed)


func _on_upload_confirmed() -> void:
        # подтверждение не выполняет операцию вслепую: если локальное
        # состояние изменилось, пока диалог был открыт, сервис откажет
        # (stale_read) — панель покажет «Состояние изменилось…»
        var r: Dictionary = GameState.cloud_upload(true)
        if not bool(r.get("ok", false)) and String(r.get("reason", "")) == "stale_read":
                push_warning("Облачная запись не начата: состояние изменилось (stale_read)")
        refresh()


## «Загрузить из облака»: конфликт — отдельный экран выбора; остальные
## допустимые решения — подтверждение замены локального прогресса.
## Без СВЕЖИХ данных загрузка невозможна — сначала новое чтение.
func _on_download_pressed() -> void:
        var st := GameState.get_cloud_status()
        if not bool(st.get("has_read_info", false)) and not bool(st.get("busy", false)):
                refresh()
                return
        var decision := String(st.get("decision", ""))
        if decision == "conflict":
                _show_conflict_dialog(st)
                return
        var cloud_rev := 0
        var local_rev := int(st.get("local_revision", 0))
        var cb: Dictionary = st.get("cloud", {})
        cloud_rev = int(cb.get("revision", 0))
        _show_confirm("CloudDownloadConfirm",
                        Loc.t("cloud.confirm.download_text") % [local_rev, cloud_rev],
                        Loc.t("cloud.confirm.download_yes"), Loc.t("cloud.confirm.no"),
                        _on_download_confirmed)


func _on_download_confirmed() -> void:
        var r: Dictionary = GameState.cloud_download()
        if not bool(r.get("ok", false)):
                # честная ошибка: ложного «Загружено» нет; stale_read —
                # состояние изменилось, требуется новое чтение облака
                push_warning("Облачная копия не загружена: " + String(r.get("reason", "")))
        refresh()


## Отдельный экран конфликта (этап 10.1): КОМПАКТНЫЙ центрированный
## диалог — карточка внутри панели (как карточка самой панели), а не
## системное окно почти на весь экран. Заголовок полностью виден сверху
## карточки, обе ревизии читаются, обе кнопки имеют тач-доступную высоту
## (>= 48), большого пустого пространства нет, карточка целиком помещается
## при 405×720. Явный выбор «Оставить локальный прогресс» (закрытие =
## оставить локальный) / «Загрузить облачный прогресс»; после выбора
## диалог освобождается — блокирующего слоя не остаётся.
func _show_conflict_dialog(st: Dictionary) -> void:
        _close_dialogs()
        var local_rev := int(st.get("local_revision", 0))
        var cb: Dictionary = st.get("cloud", {})
        var cloud_rev := int(cb.get("revision", 0))
        var cloud_updated := String(cb.get("updated_at", ""))
        var local_updated := String(st.get("local_updated_at", ""))
        var dlg := Control.new()
        dlg.name = "CloudConflictDialog"
        dlg.mouse_filter = Control.MOUSE_FILTER_STOP
        var dim := ColorRect.new()
        dim.name = "ConflictDim"
        dim.color = Color(0.18, 0.10, 0.06, 0.45)
        dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
        dlg.add_child(dim)
        var center := CenterContainer.new()
        center.name = "ConflictCenter"
        center.mouse_filter = Control.MOUSE_FILTER_STOP
        dlg.add_child(center)
        var card := PanelContainer.new()
        card.name = "ConflictCard"
        card.custom_minimum_size = Vector2(CONFLICT_CARD_WIDTH, 0.0)
        card.add_theme_stylebox_override("panel",
                        AppTheme.flat_box(Color("#FFF7EA"), Color("#E3D2BB"), 2, 18))
        center.add_child(card)
        var vb := VBoxContainer.new()
        vb.name = "ConflictBox"
        vb.add_theme_constant_override("separation", 12)
        card.add_child(vb)
        var title_label := Label.new()
        title_label.name = "ConflictTitle"
        title_label.text = Loc.t("cloud.conflict.title")
        title_label.add_theme_font_size_override("font_size", 26)
        title_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        vb.add_child(title_label)
        var text_label := Label.new()
        text_label.name = "CloudConflictText"
        text_label.text = Loc.t("cloud.conflict.text") % [
                        local_rev, local_updated, cloud_rev, cloud_updated]
        text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        text_label.add_theme_font_size_override("font_size", 18)
        text_label.add_theme_color_override("font_color", AppTheme.COLOR_TEXT)
        vb.add_child(text_label)
        var load_btn := Button.new()
        load_btn.name = "ConflictLoadCloudButton"
        load_btn.text = Loc.t("cloud.conflict.load_cloud")
        load_btn.custom_minimum_size = Vector2(0.0, MIN_TOUCH_HEIGHT)
        load_btn.pressed.connect(_on_download_confirmed)
        load_btn.pressed.connect(_close_conflict_dialog)
        vb.add_child(load_btn)
        var keep_btn := Button.new()
        keep_btn.name = "ConflictKeepLocalButton"
        keep_btn.text = Loc.t("cloud.conflict.keep_local")
        keep_btn.custom_minimum_size = Vector2(0.0, MIN_TOUCH_HEIGHT)
        keep_btn.pressed.connect(_close_conflict_dialog)
        vb.add_child(keep_btn)
        _conflict_dialog = dlg
        add_child(dlg)
        # anchors+offsets: set_anchors_preset после add_child не задаёт
        # оффсеты (остаются нулевые размеры) — нужен полный пресет
        dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        dlg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        refresh()


## Закрыть экран конфликта (выбор «Оставить локальный прогресс»,
## «Загрузить облачный прогресс» или закрытие панели): диалог освобождается,
## блокирующего STOP-слоя не остаётся.
func _close_conflict_dialog() -> void:
        if _conflict_dialog != null and is_instance_valid(_conflict_dialog):
                _conflict_dialog.queue_free()
        _conflict_dialog = null
        refresh()


## «Удалить облачную копию»: только через ConfirmationDialog.
func _on_delete_pressed() -> void:
        _show_confirm("CloudDeleteConfirm",
                        Loc.t("cloud.confirm.delete_text"),
                        Loc.t("cloud.confirm.delete_yes"), Loc.t("cloud.confirm.no"),
                        _on_delete_confirmed)


func _on_delete_confirmed() -> void:
        GameState.cloud_delete(true)
        refresh()


# ---------------------------------------------------------------- подтверждения

## Общий ConfirmationDialog с однозначными подписями кнопок. Перед открытием
## закрывает ранее открытые диалоги панели (не остаётся второго exclusive
## child и старых блокирующих окон).
func _show_confirm(node_name: String, text: String, yes: String, no: String, on_yes: Callable) -> void:
        _close_dialogs()
        var dlg := ConfirmationDialog.new()
        dlg.name = node_name
        dlg.title = Loc.t("cloud.confirm.title")
        dlg.dialog_text = text
        dlg.ok_button_text = yes
        dlg.cancel_button_text = no
        dlg.confirmed.connect(on_yes)
        dlg.confirmed.connect(dlg.queue_free)
        dlg.canceled.connect(dlg.queue_free)
        dlg.close_requested.connect(dlg.queue_free)
        dlg.visibility_changed.connect(refresh)
        add_child(dlg)
        dlg.popup_centered(Vector2i(500, 280))
        refresh()


# ---------------------------------------------------------------- обратная связь GameState

## MainUI подключает этот обработчик к GameState.cloud_changed:
## операция завершилась (или началась) — обновиться; если ждали
## проверки перед upload — продолжить сценарий.
func on_cloud_changed() -> void:
        if not visible:
                return
        var st := GameState.get_cloud_status()
        if _pending_upload and not bool(st.get("busy", false)):
                _pending_upload = false
                _upload_with_decision(st)
                return
        refresh()
