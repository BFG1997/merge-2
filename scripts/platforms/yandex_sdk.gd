class_name YandexSdk
extends RefCounted
## Жизненный цикл SDK Яндекс Игр (этап 11).
##
## Единственный компонент, отвечающий за:
##  - однократную загрузку скрипта SDK (/sdk.js -> абсолютный URL);
##  - однократную инициализацию YaGames.init();
##  - ожидание готовности SDK;
##  - корректную обработку повторной инициализации (во время loading
##    новый запрос НЕ создаётся — возвращается текущее состояние);
##  - обработку отсутствия SDK (скрипт не загрузился) — unavailable;
##  - обработку таймаута загрузки/инициализации — unavailable;
##  - обработку ошибки инициализации — error;
##  - защиту от delayed/double/late callbacks (попытка-идентификатор:
##    callbacks устаревшей попытки игнорируются, состояние повторно
##    не меняется).
##
## Состояния (различимы в диагностике, честные для UI):
##  not_started -> loading -> ready
##                         |-> unavailable (нет SDK / таймаут / не web)
##                         |-> error       (отказ YaGames.init())
## Повторный initialize() после unavailable/error разрешён — новая
## попытка (параллельной быть не может: loading возвращает early).
##
## Игра не зависает на экране загрузки: initialize() неблокирующий,
## таймаут доступности проверяется SceneTreeTimer; при недоступном SDK
## предусмотрен честный fallback — YandexAdsProvider/YandexCloudSaveProvider
## сообщают unavailable, локальное сохранение продолжает работать.
## Ошибки не маскируются: состояния и причина хранятся (last_reason).
##
## Все обращения к JavaScriptBridge — ТОЛЬКО через YandexJsBridge
## (подменяется в автотестах наследником с той же поверхностью).

signal state_changed(new_state: String, old_state: String)

## SDK ещё не пытались инициализировать.
const STATE_NOT_STARTED := "not_started"
## Идёт загрузка скрипта или инициализация.
const STATE_LOADING := "loading"
## SDK загружен и инициализирован (ysdk доступен).
const STATE_READY := "ready"
## SDK недоступен (не web, скрипт не загрузился, таймаут).
const STATE_UNAVAILABLE := "unavailable"
## Ошибка инициализации SDK.
const STATE_ERROR := "error"

## Таймаут загрузки+инициализации SDK (сек): игра не ждёт дольше.
var timeout_sec := 10.0

var state: String = STATE_NOT_STARTED
## Причина последней неудачи ("" — для loading/ready/not_started).
var last_reason := ""
## Объект ysdk (JavaScriptObject в web; подменяется тестами). null — нет.
var ysdk: Variant = null
## Мост к JavaScript (подменяется тестами).
var bridge: YandexJsBridge

var _attempt := 0
var _tried_fallback := false


func _init(p_bridge: YandexJsBridge = null) -> void:
        bridge = p_bridge if p_bridge != null else YandexJsBridge.new()


## Запуск инициализации (неблокирующий). Повторные вызовы:
##  - loading — {ok: true, reason: "already_loading"} БЕЗ нового запроса;
##  - ready — {ok: true, reason: "ready"} БЕЗ повторной инициализации;
##  - unavailable/error — новая попытка (единственная активная).
func initialize() -> Dictionary:
        if bridge == null or not bridge.is_web():
                _set_state(STATE_UNAVAILABLE, "not_web")
                return {"ok": false, "reason": last_reason, "state": state}
        if state == STATE_LOADING:
                # параллельный запрос не создаётся
                return {"ok": true, "reason": "already_loading", "state": state}
        if state == STATE_READY:
                return {"ok": true, "reason": "ready", "state": state}
        _start_attempt()
        return {"ok": true, "reason": "started", "state": state}


# ---------------------------------------------------------------- чтение состояния

## Готов ли SDK прямо сейчас.
func is_ready() -> bool:
        return state == STATE_READY


## Серверное время Яндекса (секунды) или 0.0 — SDK не готов.
func server_time() -> float:
        if state != STATE_READY or ysdk == null:
                return 0.0
        return bridge.server_time(ysdk)


## ysdk.features.LoadingAPI?.ready() — сообщить платформе готовность
## игры (вызывается один раз, когда игрок может приступать к игре).
func loading_ready() -> void:
        if state != STATE_READY or ysdk == null:
                return
        bridge.features_loading_ready(ysdk)


## ysdk.features.GameplayAPI?.start() — игровой процесс возобновлён.
func gameplay_start() -> void:
        if state != STATE_READY or ysdk == null:
                return
        bridge.gameplay_start(ysdk)


## ysdk.features.GameplayAPI?.stop() — игровой процесс остановлен.
func gameplay_stop() -> void:
        if state != STATE_READY or ysdk == null:
                return
        bridge.gameplay_stop(ysdk)


# ---------------------------------------------------------------- попытки

func _start_attempt() -> void:
        _attempt += 1
        _tried_fallback = false
        _set_state(STATE_LOADING, "")
        var attempt := _attempt
        _schedule_timeout(attempt)
        bridge.load_script(YandexJsBridge.SDK_URL_RELATIVE,
                        _on_script_loaded.bind(attempt),
                        _on_script_error.bind(attempt))


## Таймаут: если загрузка/инициализация не завершились — честный
## unavailable (игра продолжает работать без платформенных сервисов).
func _schedule_timeout(attempt: int) -> void:
        if timeout_sec <= 0.0:
                return
        var tree := Engine.get_main_loop() as SceneTree
        if tree == null:
                return
        var timer := tree.create_timer(timeout_sec)
        timer.timeout.connect(_on_timeout.bind(attempt))


func _on_timeout(attempt: int) -> void:
        if attempt != _attempt or state != STATE_LOADING:
                # поздний таймаут устаревшей попытки — состояние не меняет
                return
        _set_state(STATE_UNAVAILABLE, "timeout")


func _on_script_loaded(attempt: int) -> void:
        if attempt != _attempt or state != STATE_LOADING:
                return
        bridge.init_sdk(
                        _on_sdk_ready.bind(attempt),
                        _on_sdk_fail.bind(attempt))


## Скрипт не загрузился: одна повторная попытка с абсолютным URL
## (документация: свой домен -> https://sdk.games.s3.yandex.net/sdk.js),
## затем честный unavailable («отсутствие SDK»). Аргумент attempt
## присоединён через bind (добавляется ПОСЛЕ аргументов вызова).
func _on_script_error(reason: String, attempt: int) -> void:
        if attempt != _attempt or state != STATE_LOADING:
                # late callback старой попытки — игнорируется
                return
        if not _tried_fallback:
                _tried_fallback = true
                bridge.load_script(YandexJsBridge.SDK_URL_ABSOLUTE,
                                _on_script_loaded.bind(attempt),
                                _on_script_error.bind(attempt))
                return
        _set_state(STATE_UNAVAILABLE, "no_sdk (" + reason + ")")


func _on_sdk_ready(sdk_object: Variant, attempt: int) -> void:
        if attempt != _attempt or state != STATE_LOADING:
                # delayed/double/late callbacks состояние повторно не меняют
                return
        ysdk = sdk_object
        _set_state(STATE_READY, "")


func _on_sdk_fail(reason: String, attempt: int) -> void:
        if attempt != _attempt or state != STATE_LOADING:
                return
        ysdk = null
        _set_state(STATE_ERROR, reason)


func _set_state(new_state: String, reason: String) -> void:
        var old := state
        if old == new_state:
                return
        state = new_state
        last_reason = reason if new_state in [STATE_UNAVAILABLE, STATE_ERROR] else ""
        state_changed.emit(state, old)
