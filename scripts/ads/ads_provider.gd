class_name AdsProvider
extends RefCounted
## Платформенный интерфейс рекламы (этап 9).
##
## Единая точка подключения будущих рекламных SDK (Яндекс Игры, RuStore):
## игра работает только с этим интерфейсом и AdsService — конкретные
## площадки подключаются наследниками, UI и игровые сервисы не меняются.
##
## Контракт (одинаков для всех реализаций):
##  - rewarded_available() / interstitial_available() — честный ответ
##    о поддержке ПРЯМО СЕЙЧАС; false означает «показ невозможен»;
##  - show_rewarded(request_id) / show_interstitial(request_id) — запуск
##    показа от имени УЖЕ созданного запроса (request_id выдаёт
##    AdsService). Возвращают {ok: bool, reason: String}:
##      ok == false — показ НЕ начался, обратных вызовов не будет
##                    вообще (unavailable / error / no_fill);
##      ok == true  — показ начался; далее возможны обратные вызовы
##                    (см. сигналы) вплоть до ad_closed;
##  - сигналы — единственный способ сообщить результат:
##      ad_rewarded(request_id)   — rewarded: награда за просмотр
##                                  подтверждена платформой;
##      ad_shown(request_id)      — interstitial: фактическое открытие
##                                  показа (момент засчитанного показа);
##      ad_closed(request_id, result) — показ завершён; result:
##                                  completed / cancelled / error.
##
## Требования к реализации: не начисляет игровые награды, не трогает
## файлы сохранений, не обращается к UI игры. Обратные вызовы чужого,
## уже закрытого или неизвестного request_id игнорируются ДО них —
## эту защиту выполняет AdsService; провайдер просто помечает каждый
## callback идентификатором запроса.
##
## Наследники: NullAdsProvider (production без SDK), MockAdsProvider
## (только автотесты и demo-сценарии). Реальные SDK подключаются
## наследниками на будущих этапах.

## Результат закрытия показа: показ завершён штатно
## (rewarded-награда уже выдана через ad_rewarded, interstitial
## показан и закрыт).
const RESULT_COMPLETED := "completed"
## Показ закрыт пользователем без завершения (без награды).
const RESULT_CANCELLED := "cancelled"
## Показ завершился ошибкой платформы (без награды).
const RESULT_ERROR := "error"

## Rewarded-награда подтверждена платформой (ровно к моменту,
## когда пользователь честно завершил просмотр).
signal ad_rewarded(request_id: String)
## Interstitial фактически открыт (засчитанный показ).
signal ad_shown(request_id: String)
## Показ завершён (result — одна из констант RESULT_*).
signal ad_closed(request_id: String, result: String)

## Идентификатор провайдера (для статуса и логов).
var provider_id: String = "none"


## Почему показ недоступен прямо сейчас (для честных статусов UI, этап
## 11): "" — недоступность без особой причины (null-провайдер),
## "sdk_loading" — платформенный SDK ещё загружается, "sdk_unavailable" —
## платформенные сервисы недоступны. Не содержит технических деталей.
func unavailable_reason() -> String:
        return ""


## Поддерживается ли rewarded прямо сейчас.
func rewarded_available() -> bool:
        return false


## Поддерживается ли interstitial прямо сейчас.
func interstitial_available() -> bool:
        return false


## Запуск rewarded-показа для запроса request_id.
func show_rewarded(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": "unavailable"}


## Запуск interstitial-показа для запроса request_id.
func show_interstitial(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": "unavailable"}
