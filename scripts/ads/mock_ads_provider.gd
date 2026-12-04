class_name MockAdsProvider
extends AdsProvider
## Тестовый провайдер рекламы (этап 9) — ТОЛЬКО автотесты и demo-сценарии.
##
## Никогда не используется в обычном production-запуске: production
## создаёт NullAdsProvider в GameState.initialize_game(); mock
## подключается явно вызовом GameState.set_ads_provider() из тестов
## и demo-команд (--screenshot-ads). Никаких сетевых запросов, реальных
## рекламных SDK и внешних ссылок — все «показы» рисуются локальным
## тестовым экраном MockAdOverlay с честной подписью «Тестовая реклама»
## / «Не является платформенной рекламой».
##
## Детерминированное моделирование сценариями (scenario):
##  - rewarded_success         — тестовый экран; по кнопке «Завершить и
##                               получить награду» выдаётся callback
##                               награды, затем показ закрывается;
##  - rewarded_cancel          — экран закрывается БЕЗ награды;
##  - rewarded_error           — запуск возвращает ошибку без награды
##                               (показ не начался, callbacks нет);
##  - rewarded_double_callback — как success, но callback награды
##                               отправляется ДВАЖДЫ для проверки защиты
##                               AdsService от дублей;
##  - interstitial_success     — тестовый экран; фактическое открытие
##                               (ad_shown) фиксируется сразу, закрытие
##                               по кнопке «Закрыть»;
##  - interstitial_cancel      — показ отменяется ДО фактического
##                               открытия: экрана нет, ad_shown не было,
##                               приходит только ad_closed(cancelled);
##  - interstitial_error       — запуск возвращает ошибку (показ не
##                               начался, callbacks нет);
##  - unavailable              — провайдер «недоступен»: оба
##                               *_available() == false, запуски
##                               возвращают unavailable.
##
## Все запросы помечаются уникальным request_id (выдаёт AdsService).
## Прямые тестовые крючки mock_complete_rewarded / mock_cancel /
## mock_close_interstitial не ждут реального времени и работают без
## UI; overlay_enabled=false полностью отключает экраны (сервисные
## тесты логики без сцены).

## Сценарий следующего показа (одна из констант SCENARIO_*).
const SCENARIO_REWARDED_SUCCESS := "rewarded_success"
const SCENARIO_REWARDED_CANCEL := "rewarded_cancel"
const SCENARIO_REWARDED_ERROR := "rewarded_error"
const SCENARIO_REWARDED_DOUBLE_CALLBACK := "rewarded_double_callback"
const SCENARIO_INTERSTITIAL_SUCCESS := "interstitial_success"
const SCENARIO_INTERSTITIAL_CANCEL := "interstitial_cancel"
const SCENARIO_INTERSTITIAL_ERROR := "interstitial_error"
const SCENARIO_UNAVAILABLE := "unavailable"

## Все поддерживаемые сценарии.
const SCENARIOS := [
        SCENARIO_REWARDED_SUCCESS,
        SCENARIO_REWARDED_CANCEL,
        SCENARIO_REWARDED_ERROR,
        SCENARIO_REWARDED_DOUBLE_CALLBACK,
        SCENARIO_INTERSTITIAL_SUCCESS,
        SCENARIO_INTERSTITIAL_CANCEL,
        SCENARIO_INTERSTITIAL_ERROR,
        SCENARIO_UNAVAILABLE,
]

## Сценарий следующего показа.
var scenario: String = SCENARIO_REWARDED_SUCCESS
## Показывать ли тестовый экран (demo/UI-тесты); false — только логика
## обратных вызовов без сцены (сервисные автотесты).
var overlay_enabled := true
## Активный тестовый экран или null (закрыт/не создавался).
var overlay: MockAdOverlay = null
## Счётчики запусков (для проверок «нет повторных попыток каждый кадр»).
var rewarded_calls := 0
var interstitial_calls := 0

## Награда, показываемая на экране (источник — GameState.REWARDED_COINS,
## с безопасным значением по умолчанию, если GameState недоступен).
var _rewarded_preview_coins := 50

var _tree: SceneTree = null


func _init() -> void:
        provider_id = "mock"


## Доступность: всё недоступно только в сценарии unavailable.
func rewarded_available() -> bool:
        return scenario != SCENARIO_UNAVAILABLE


func interstitial_available() -> bool:
        return scenario != SCENARIO_UNAVAILABLE


## Запуск rewarded-показа. error/unavailable — показ не начался
## (обратных вызовов не будет); остальные сценарии открывают тестовый
## экран и ждут действий пользователя (или тестовых крючков).
func show_rewarded(request_id: String) -> Dictionary:
        rewarded_calls += 1
        match scenario:
                SCENARIO_UNAVAILABLE:
                        return {"ok": false, "reason": "unavailable"}
                SCENARIO_REWARDED_ERROR:
                        # ошибка без награды: показ не начался
                        return {"ok": false, "reason": "error"}
                SCENARIO_REWARDED_SUCCESS, SCENARIO_REWARDED_CANCEL, \
                                SCENARIO_REWARDED_DOUBLE_CALLBACK:
                        _open_overlay("rewarded", request_id)
                        return {"ok": true, "reason": "started",
                                        "request_id": request_id}
                _:
                        push_error("MockAdsProvider: неизвестный сценарий " + scenario)
                        return {"ok": false, "reason": "error"}


## Запуск interstitial-показа. error/unavailable — показ не начался;
## cancel — показ отменяется до фактического открытия (только
## ad_closed(cancelled)); success — тестовый экран и фактическое
## открытие (ad_shown) сразу.
func show_interstitial(request_id: String) -> Dictionary:
        interstitial_calls += 1
        match scenario:
                SCENARIO_UNAVAILABLE:
                        return {"ok": false, "reason": "unavailable"}
                SCENARIO_INTERSTITIAL_ERROR:
                        # ошибка: показ не начался
                        return {"ok": false, "reason": "error"}
                SCENARIO_INTERSTITIAL_CANCEL:
                        # показ отменён до фактического открытия:
                        # экрана и ad_shown нет, только закрытие
                        ad_closed.emit(request_id, RESULT_CANCELLED)
                        return {"ok": true, "reason": "cancelled",
                                        "request_id": request_id}
                SCENARIO_INTERSTITIAL_SUCCESS:
                        _open_overlay("interstitial", request_id)
                        # фактическое открытие показа — сразу
                        ad_shown.emit(request_id)
                        return {"ok": true, "reason": "started",
                                        "request_id": request_id}
                _:
                        push_error("MockAdsProvider: неизвестный сценарий " + scenario)
                        return {"ok": false, "reason": "error"}


# ---------------------------------------------------------------- тестовые крючки

## Тестовое завершение rewarded-просмотра: callback награды (в сценарии
## double_callback — дважды, для проверки защиты), затем закрытие
## показа. Вызывается кнопкой «Завершить и получить награду» или
## напрямую из автотестов.
func mock_complete_rewarded(request_id: String) -> void:
        ad_rewarded.emit(request_id)
        if scenario == SCENARIO_REWARDED_DOUBLE_CALLBACK:
                # дубль того же запроса: AdsService обязан выдать
                # награду только один раз
                ad_rewarded.emit(request_id)
        ad_closed.emit(request_id, RESULT_COMPLETED)
        _close_overlay()


## Тестовое закрытие rewarded-показа без награды (cancel).
func mock_cancel(request_id: String) -> void:
        ad_closed.emit(request_id, RESULT_CANCELLED)
        _close_overlay()


## Тестовое закрытие interstitial-показа (после фактического открытия).
func mock_close_interstitial(request_id: String) -> void:
        ad_closed.emit(request_id, RESULT_COMPLETED)
        _close_overlay()


# ---------------------------------------------------------------- тестовый экран

## Открыть локальный тестовый экран (без сети и реальных баннеров).
func _open_overlay(kind: String, request_id: String) -> void:
        _close_overlay()
        if not overlay_enabled:
                return
        _tree = Engine.get_main_loop() as SceneTree
        if _tree == null or _tree.root == null:
                return
        var o := MockAdOverlay.new()
        o.name = "MockAdOverlay"
        o.setup(kind, request_id, _rewarded_coins())
        o.reward_requested.connect(mock_complete_rewarded)
        o.close_requested.connect(_on_overlay_close_requested)
        _tree.root.add_child(o)
        overlay = o


## Кнопка «Закрыть» тестового экрана: rewarded — cancel без награды,
## interstitial — штатное закрытие показа.
func _on_overlay_close_requested(request_id: String) -> void:
        if overlay != null and overlay.kind == "interstitial":
                mock_close_interstitial(request_id)
        else:
                mock_cancel(request_id)


## Убрать тестовый экран (невидимого слоя не остаётся).
func _close_overlay() -> void:
        if overlay != null and is_instance_valid(overlay):
                overlay.queue_free()
        overlay = null


## Сумма награды для подписи: берётся из GameState.REWARDED_COINS
## (единственный источник правды), безопасное значение 50 — если
## автозагрузка недоступна (сервисные тесты без сцены).
func _rewarded_coins() -> int:
        if _tree == null:
                _tree = Engine.get_main_loop() as SceneTree
        if _tree == null or _tree.root == null:
                return _rewarded_preview_coins
        var gs := _tree.root.get_node_or_null("GameState")
        if gs != null:
                var v: Variant = gs.get("REWARDED_COINS")
                if v is float or v is int:
                        return maxi(int(v), 0)
        return _rewarded_preview_coins
