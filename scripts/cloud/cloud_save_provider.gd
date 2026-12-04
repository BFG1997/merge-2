class_name CloudSaveProvider
extends RefCounted
## Платформенный интерфейс облачных сохранений (этап 10).
##
## Единая точка подключения будущих облачных SDK (Яндекс Игры, RuStore):
## игра работает только с этим интерфейсом и CloudSaveService — конкретные
## площадки подключаются наследниками на следующих этапах, игровые сервисы
## и UI при этом не меняются.
##
## Контракт (одинаков для всех реализаций):
##  - available() — честный ответ о поддержке облака ПРЯМО СЕЙЧАС;
##    false означает «облачные операции невозможны»;
##  - read_save(request_id) / write_save(request_id, payload_text) /
##    delete_save(request_id) — запуск операции от имени УЖЕ созданного
##    запроса (request_id выдаёт CloudSaveService). Возвращают
##    {ok: bool, reason: String}:
##      ok == false — операция НЕ началась, обратных вызовов не будет
##                    вообще (unavailable / error);
##      ok == true  — операция началась; результат придёт сигналом
##                    (см. ниже) — немедленно или позже (реальный SDK
##                    отвечает асинхронно).
##  - сигналы — единственный способ сообщить результат операции:
##      cloud_read_completed(request_id, result)   — result:
##          {ok: true,  reason: "success", data: <строка JSON>} — в облаке
##              есть копия, data — её сырое текстовое содержимое;
##          {ok: true,  reason: "empty"} — облако пусто (копии нет);
##          {ok: false, reason: "timeout"|"network_error"|...} — операция
##              не удалась;
##      cloud_write_completed(request_id, result)  — result:
##          {ok: true, reason: "success"} — копия записана;
##          {ok: false, reason: ...} — запись не удалась (облако НЕ
##              изменилось);
##      cloud_delete_completed(request_id, result) — result:
##          {ok: true, reason: "success"} — копия удалена;
##          {ok: false, reason: ...} — удаление не удалось.
##
## Требования к реализации: не начисляет игровые награды, не читает и не
## пишет локальные файлы сохранений, не обращается к UI игры, не создаёт
## фиктивных данных и фиктивных успехов. Обратные вызовы чужого, уже
## завершённого или неизвестного request_id игнорируются ДО них — эту
## защиту выполняет CloudSaveService; провайдер просто помечает каждый
## callback идентификатором запроса. Записывается только переданный
## payload: провайдер не решает, ЧТО отправлять в облако.
##
## Наследники: NullCloudSaveProvider (production без SDK),
## MockCloudSaveProvider (только автотесты и demo-сценарии). Реальные
## SDK подключаются наследниками на будущих этапах; сетевые запросы,
## JS-мост платформы и аккаунты на этапе 10 НЕ подключаются.

## Причина отказа: платформа не поддерживает облако.
const REASON_UNAVAILABLE := "unavailable"
## Причина отказа: операция не уложилась в таймаут платформы.
const REASON_TIMEOUT := "timeout"
## Причина отказа: сетевая ошибка платформы.
const REASON_NETWORK_ERROR := "network_error"
## Результат успеха: операция выполнена.
const REASON_SUCCESS := "success"
## Результат чтения: облако пусто (копии нет).
const REASON_EMPTY := "empty"

## Чтение облачной копии завершено (result — словарь, см. контракт).
signal cloud_read_completed(request_id: String, result: Dictionary)
## Запись облачной копии завершена (result — словарь, см. контракт).
signal cloud_write_completed(request_id: String, result: Dictionary)
## Удаление облачной копии завершено (result — словарь, см. контракт).
signal cloud_delete_completed(request_id: String, result: Dictionary)

## Идентификатор провайдера (для статуса и логов).
var provider_id: String = "none"


## Почему облако недоступно прямо сейчас (для честных статусов UI, этап
## 11): "" — без особой причины (null-провайдер), "sdk_loading" —
## платформенный SDK ещё загружается, "sdk_unavailable" — платформенные
## сервисы недоступны, "auth_required" — игрок не авторизован на
## платформе (авторизация не запрашивается автоматически). Не содержит
## технических деталей и request_id.
func unavailable_reason() -> String:
        return ""


## Поддерживается ли облачное хранилище прямо сейчас.
func available() -> bool:
        return false


## Запуск чтения облачной копии для запроса request_id.
func read_save(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": REASON_UNAVAILABLE}


## Запуск записи облачной копии: payload_text — сериализованный JSON
## полного снимка сохранения (что именно отправлять, решает игра).
func write_save(_request_id: String, _payload_text: String) -> Dictionary:
        return {"ok": false, "reason": REASON_UNAVAILABLE}


## Запуск удаления облачной копии для запроса request_id.
func delete_save(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": REASON_UNAVAILABLE}
