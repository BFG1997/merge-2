class_name NullAdsProvider
extends AdsProvider
## Честная заглушка рекламы для текущих production-сборок (этап 9).
##
## Реальные рекламные SDK (Яндекс Игры, RuStore) на этом этапе НЕ
## подключены: до их интеграции production-сборки используют этот
## провайдер. Ничего не имитирует:
##  - rewarded_available() == false и interstitial_available() == false
##    всегда — честный ответ, а не «вроде работает»;
##  - запуск любого показа возвращает {ok: false, reason: "unavailable"}
##    и НЕ создаёт обратных вызовов;
##  - не создаёт фиктивных окон и тестовых экранов;
##  - никогда не вызывает on_reward/ad_rewarded — монеты начислены
##    быть не могут;
##  - не выполняет сетевых запросов и не обращается к файлам;
##  - не ломает игру: все вызовы безопасны и ничего не меняют.
##
## Игра при NullAdsProvider продолжается в полном объёме: пункт
## «Бесплатные монеты · ▶» недоступен с понятным сообщением,
## interstitial-логика — безопасный no-op без ошибок и лишних
## сохранений.


func _init() -> void:
        provider_id = "null"


## Rewarded недоступен: SDK не подключён.
func rewarded_available() -> bool:
        return false


## Interstitial недоступен: SDK не подключён.
func interstitial_available() -> bool:
        return false


## Запуск rewarded невозможен; показ не начался, callbacks не будет.
func show_rewarded(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": "unavailable"}


## Запуск interstitial невозможен; показ не начался, callbacks не будет.
func show_interstitial(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": "unavailable"}
