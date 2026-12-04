class_name YandexCloudSaveProvider
extends CloudSaveProvider
## РЕАЛЬНЫЙ провайдер облачных сохранений Яндекс Игр (этап 11), наследник
## CloudSaveProvider. Работает через существующий CloudSaveService
## (GameState.initialize_game -> PlatformFactory.create_cloud_provider):
## правила сравнения копий (CloudSaveCompare), stale_read, verify после
## upload, подтверждения игрока — НЕ тронуты, провайдер только честно
## выполняет read/write/delete платформенного хранилища.
##
## Хранилище: player.getData()/player.setData() SDK Яндекс Игр (облако
## данных игрока, лимит 200 КБ). Одна полная JSON-запись профиля
## хранится В ОДНОМ выделенном ключе SAVE_KEY (правило этапа 11: профиль
## не разбивается на множество независимо обновляемых полей). Значение
## ключа — строка JSON полного снимка (payload_text из write_save).
## Удаление копии — запись пустой строки в тот же ключ (официальный
## способ очистки — player.setData; частичного удаления ключей в SDK
## нет), чтение пустой строки честно отображается в REASON_EMPTY.
##
## Доступность облака ЧЕСТНАЯ:
##  - SDK не готов (loading/unavailable/error) — available()==false,
##    reason sdk_loading / sdk_unavailable;
##  - игрок не авторизован на платформе — available()==false, reason
##    auth_required (отдельный понятный статус для UI). Авторизация НЕ
##    запрашивается автоматически и не навязчиво (правило этапа 11):
##    локальная игра остаётся доступной;
##  - нельзя сообщить «Синхронизировано», если запись выполнена только
##    в локальное браузерное хранилище — статус synced устанавливает
##    CloudSaveService ТОЛЬКО после записи в платформенное облако и
##    совпадения контрольного чтения (verify).
##
## Асинхронность и request_id: операции read/write/delete асинхронны
## (Promise SDK), каждый вызов помечен request_id от CloudSaveService;
## delayed/double/stale/late callbacks игнорируются защитой сервиса
## (этап 10 сохранена без ослабления).
##
## Сетевая ошибка платформы -> REASON_NETWORK_ERROR (CloudSaveService
## переведёт в честный статус offline). Игровые данные провайдер не
## анализирует и не меняет: отправляется ровно тот payload, что передал
## сервис; profile_backup.json / profile_temp.json / карантин и прочие
## секреты в облако не попадают (провайдер вообще не читает файлы).
##
## Контракт callbacks удаления (этап 11.1, дефект «delete отправляет
## write-callback»): delete_save() вешает ОТДЕЛЬНЫЕ обработчики
## _on_delete_ok/_on_delete_fail, отправляющие cloud_delete_completed —
## тот же сигнал, который ожидает CloudSaveService в фазе PHASE_DELETE
## (_on_provider_delete). Запись и удаление — РАЗНЫЕ операции с разными
## сигналами: переиспользование write-обработчиков оставляло сервис в
## busy_delete навсегда. Результат определяет фактический Promise
## player.setData: успех — {ok: true, reason: success}; отказ —
## {ok: false, reason: network_error/unavailable} (никакой имитации
## успеха, никаких принудительных cloud_empty).

## Выделенный ключ облачного хранилища с ПОЛНОЙ JSON-записью профиля.
const SAVE_KEY := "cozy_workshop_save"

## SDK Яндекс Игр (общий с платформенным сервисом).
var sdk: YandexSdk

## Объект player SDK (Variant; null — пока не получен).
var _player: Variant = null
## Состояние получения player: not_started/loading/ready/error.
var _player_state := "not_started"
## Авторизован ли игрок (обновляется при получении player).
var _authorized := false


func _init(p_sdk: YandexSdk) -> void:
        sdk = p_sdk
        provider_id = "yandex"
        sdk.state_changed.connect(_on_sdk_state_changed)
        # SDK мог стать готовым ещё до создания провайдера (пересоздание
        # провайдера тестом/demo): синхронизируемся с текущим состоянием
        if sdk.is_ready():
                _on_sdk_state_changed(YandexSdk.STATE_READY, "")


func available() -> bool:
        return sdk != null and sdk.is_ready() and _player_state == "ready" \
                        and _authorized


func unavailable_reason() -> String:
        if sdk == null:
                return "sdk_unavailable"
        if sdk.state == YandexSdk.STATE_LOADING:
                return "sdk_loading"
        if not sdk.is_ready():
                return "sdk_unavailable"
        if _player_state == "loading":
                return "sdk_loading"
        if _player_state != "ready":
                return "sdk_unavailable"
        if not _authorized:
                return "auth_required"
        return ""


# ---------------------------------------------------------------- операции

func read_save(request_id: String) -> Dictionary:
        if not available():
                # операция НЕ началась: обратных вызовов не будет вообще
                return {"ok": false, "reason": REASON_UNAVAILABLE}
        sdk.bridge.player_get_data(_player, SAVE_KEY,
                        _on_read_ok.bind(request_id),
                        _on_read_fail.bind(request_id))
        return {"ok": true, "reason": "started", "request_id": request_id}


func write_save(request_id: String, payload_text: String) -> Dictionary:
        if not available():
                return {"ok": false, "reason": REASON_UNAVAILABLE}
        sdk.bridge.player_set_data(_player, SAVE_KEY, payload_text,
                        _on_write_ok.bind(request_id),
                        _on_write_fail.bind(request_id))
        return {"ok": true, "reason": "started", "request_id": request_id}


func delete_save(request_id: String) -> Dictionary:
        if not available():
                return {"ok": false, "reason": REASON_UNAVAILABLE}
        # удаление копии: пустая строка в выделенном ключе (читается
        # как «облако пусто»); локальный профиль не трогается.
        # ОТДЕЛЬНЫЕ обработчики удаления (этап 11.1): результат этого
        # Promise публикуется cloud_delete_completed — сигнал фазы
        # PHASE_DELETE CloudSaveService; write-обработчики здесь
        # НЕ используются (чужая фаза = вечный busy_delete)
        sdk.bridge.player_set_data(_player, SAVE_KEY, "",
                        _on_delete_ok.bind(request_id),
                        _on_delete_fail.bind(request_id))
        return {"ok": true, "reason": "started", "request_id": request_id}


# ---------------------------------------------------------------- callbacks

func _on_read_ok(value: String, request_id: String) -> void:
        if value == "":
                cloud_read_completed.emit(request_id, {
                        "ok": true, "reason": REASON_EMPTY})
                return
        cloud_read_completed.emit(request_id, {
                "ok": true, "reason": REASON_SUCCESS, "data": value})


func _on_read_fail(reason: String, request_id: String) -> void:
        cloud_read_completed.emit(request_id, {
                "ok": false, "reason": _network_reason(reason)})


func _on_write_ok(request_id: String) -> void:
        cloud_write_completed.emit(request_id, {
                "ok": true, "reason": REASON_SUCCESS})


func _on_write_fail(reason: String, request_id: String) -> void:
        # облако НЕ изменилось: честная сетевая ошибка (без успеха)
        cloud_write_completed.emit(request_id, {
                "ok": false, "reason": _network_reason(reason)})


# ---------------------------------------------------------------- delete callbacks

## Успешное удаление: Promise player.setData (пустая строка в ключе)
## завершился успешно — РОВНО ОДИН cloud_delete_completed для запроса
## (валидацию request_id выполняет CloudSaveService; delayed/double/
## late callbacks уже отбрасываются его защитой). Никакой имитации
## успеха и никакой записи write-сигнала: фазу delete завершает только
## этот контракт.
func _on_delete_ok(request_id: String) -> void:
        cloud_delete_completed.emit(request_id, {
                "ok": true, "reason": REASON_SUCCESS})


## Отказ удаления: Promise player.setData завершился ошибкой — копия
## в облаке НЕ удалена. Честный отказ (не success, не empty):
## CloudSaveService снимет busy и переведёт статус в offline/error;
## повторная попытка остаётся возможной.
func _on_delete_fail(reason: String, request_id: String) -> void:
        cloud_delete_completed.emit(request_id, {
                "ok": false, "reason": _network_reason(reason)})


## Причина отказа Promise SDK -> причина контракта CloudSaveProvider.
func _network_reason(reason: String) -> String:
        if reason == "not_web" or reason == "no_json_interface":
                return REASON_UNAVAILABLE
        return REASON_NETWORK_ERROR


# ---------------------------------------------------------------- player

func _on_sdk_state_changed(new_state: String, _old_state: String) -> void:
        if new_state == YandexSdk.STATE_READY:
                # SDK готов: получить player (неблокирующе; доступность
                # облака станет честной по результату)
                _fetch_player()
        elif new_state in [YandexSdk.STATE_UNAVAILABLE, YandexSdk.STATE_ERROR]:
                # SDK недоступен: облако честно недоступно
                _player = null
                _authorized = false
                _player_state = "not_started"


## ysdk.getPlayer(): авторизация НЕ запрашивается (правило этапа 11);
## неавторизованный игрок -> auth_required, локальная игра доступна.
func _fetch_player() -> void:
        if sdk.ysdk == null or _player_state == "loading":
                return
        _player_state = "loading"
        sdk.bridge.player_get(sdk.ysdk,
                        _on_player_ok,
                        _on_player_fail)


func _on_player_ok(player: Variant) -> void:
        _player = player
        _player_state = "ready"
        _authorized = sdk.bridge.player_is_authorized(player) if player != null else false


func _on_player_fail(_reason: String) -> void:
        _player = null
        _authorized = false
        _player_state = "error"
