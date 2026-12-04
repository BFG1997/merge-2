class_name MockCloudSaveProvider
extends CloudSaveProvider
## Тестовый провайдер облачных сохранений (этап 10) — ТОЛЬКО автотесты
## и demo-сценарии (--screenshot-cloud).
##
## Никогда не используется в обычном production-запуске: production
## создаёт NullCloudSaveProvider в GameState.initialize_game(); mock
## подключается явно вызовом GameState.set_cloud_provider() из тестов
## и demo-команд. Никаких сетевых запросов, реальных SDK, аккаунтов
## и JS-моста платформы — «облачная копия» хранится ТОЛЬКО в памяти
## тестового объекта (строка cloud_data), обычные пользовательские
## сохранения не читаются и не пишутся.
##
## Детерминированное моделирование:
##  - provider_available — доступность провайдера (false = сценарий
##    unavailable: операции не начинаются, callbacks нет);
##  - read_result / write_result / delete_result — результат следующей
##    операции:
##      "success"        — чтение: cloud_data (или empty, если она пуста);
##                         запись: cloud_data = payload; удаление:
##                         cloud_data = "";
##      "empty"          — чтение: облако пусто (только для read);
##      "timeout"        — операция началась, но завершилась таймаутом
##                         (облако НЕ изменилось);
##      "network_error"  — то же, сетевая ошибка;
##      "malformed_json" — чтение «успешно» возвращает битый JSON
##                         (только для read; облако «хранит» мусор);
##      "invalid_save"   — чтение «успешно» возвращает структуру,
##                         которая не проходит игровую валидацию
##                         (только для read);
##      "unavailable"    — операция не началась (ok=false), callbacks
##                         нет — как реальный SDK без сети;
##  - read_mode / write_mode / delete_mode — "immediate" (callback
##    синхронно внутри вызова операции, как мгновенный SDK) или
##    "delayed" (callback НЕ отправляется: тест доводит его сам через
##    deliver_pending()/emit_* — имитация отложенного ответа SDK;
##    никакого реального ожидания времени).
##
## Тестовые крючки:
##  - deliver_pending() — доставить все отложенные callbacks по порядку;
##  - emit_read/emit_write/emit_delete(request_id, result) — отправить
##    ЛЮБОЙ callback (дубль, чужой/устаревший request_id, поздний
##    callback уже завершённой операции) для проверки защиты
##    CloudSaveService.

## Режим операции: callback немедленно (синхронно).
const MODE_IMMEDIATE := "immediate"
## Режим операции: callback отложен — доставляет тест (deliver_pending).
const MODE_DELAYED := "delayed"

## Доступность провайдера (false — сценарий unavailable).
var provider_available := true
## Результат следующей операции чтения (см. шапку класса).
var read_result := "success"
## Результат следующей операции записи (см. шапку класса).
var write_result := "success"
## Результат следующей операции удаления (см. шапку класса).
var delete_result := "success"
## Режим доставки результата каждой операции.
var read_mode := MODE_IMMEDIATE
var write_mode := MODE_IMMEDIATE
var delete_mode := MODE_IMMEDIATE
## «Облачная копия» — ТОЛЬКО в памяти теста (сырой текст JSON).
var cloud_data := ""
## «Битое» содержимое для сценария malformed_json.
var malformed_payload := "{ this is not json "
## Неструктурируемая структура для сценария invalid_save.
var invalid_payload: Dictionary = {"no_meta_here": true}

## Счётчики запусков операций (защита от повторных попыток).
var read_calls := 0
var write_calls := 0
var delete_calls := 0

## Отложенные callbacks: [{kind: "read"|"write"|"delete",
## request_id: String, result: Dictionary}].
var pending: Array = []


func _init() -> void:
        provider_id = "mock"


## Доступность: честно отражает тестовый сценарий.
func available() -> bool:
        return provider_available


## Запуск чтения. unavailable — операция не началась (callbacks нет);
## delayed — результат будет доставлен тестом; иначе callback сразу.
func read_save(request_id: String) -> Dictionary:
        read_calls += 1
        if not provider_available or read_result == "unavailable":
                return {"ok": false, "reason": REASON_UNAVAILABLE}
        var result := _build_read_result()
        return _start("read", request_id, result, read_mode)


## Запуск записи. Облако меняется ТОЛЬКО при успешном результате
## (timeout/network_error оставляют cloud_data без изменений).
func write_save(request_id: String, payload_text: String) -> Dictionary:
        write_calls += 1
        if not provider_available or write_result == "unavailable":
                return {"ok": false, "reason": REASON_UNAVAILABLE}
        var result := _build_write_result(payload_text)
        return _start("write", request_id, result, write_mode)


## Запуск удаления. Облако очищается ТОЛЬКО при успешном результате.
func delete_save(request_id: String) -> Dictionary:
        delete_calls += 1
        if not provider_available or delete_result == "unavailable":
                return {"ok": false, "reason": REASON_UNAVAILABLE}
        var result := _build_delete_result()
        return _start("delete", request_id, result, delete_mode)


# ---------------------------------------------------------------- тестовые крючки

## Доставить ВСЕ отложенные callbacks по порядку (без ожидания времени).
func deliver_pending() -> void:
        var queue := pending.duplicate()
        pending.clear()
        for entry in queue:
                _emit(String(entry["kind"]), String(entry["request_id"]),
                                entry["result"] as Dictionary)


## Отправить произвольный callback чтения (дубль, чужой id, поздний).
func emit_read(request_id: String, result: Dictionary) -> void:
        _emit("read", request_id, result)


## Отправить произвольный callback записи (дубль, чужой id, поздний).
func emit_write(request_id: String, result: Dictionary) -> void:
        _emit("write", request_id, result)


## Отправить произвольный callback удаления (дубль, чужой id, поздний).
func emit_delete(request_id: String, result: Dictionary) -> void:
        _emit("delete", request_id, result)


# ---------------------------------------------------------------- внутреннее

## Сформировать результат чтения по сценарию.
func _build_read_result() -> Dictionary:
        match read_result:
                "empty":
                        return {"ok": true, "reason": REASON_EMPTY}
                "timeout":
                        return {"ok": false, "reason": REASON_TIMEOUT}
                "network_error":
                        return {"ok": false, "reason": REASON_NETWORK_ERROR}
                "malformed_json":
                        return {"ok": true, "reason": REASON_SUCCESS,
                                        "data": malformed_payload}
                "invalid_save":
                        return {"ok": true, "reason": REASON_SUCCESS,
                                        "data": JSON.stringify(invalid_payload)}
                _:
                        # success: пустая копия читается как empty
                        if cloud_data == "":
                                return {"ok": true, "reason": REASON_EMPTY}
                        return {"ok": true, "reason": REASON_SUCCESS,
                                        "data": cloud_data}


## Сформировать результат записи по сценарию (успех меняет облако).
func _build_write_result(payload_text: String) -> Dictionary:
        match write_result:
                "timeout":
                        return {"ok": false, "reason": REASON_TIMEOUT}
                "network_error":
                        return {"ok": false, "reason": REASON_NETWORK_ERROR}
                _:
                        cloud_data = payload_text
                        return {"ok": true, "reason": REASON_SUCCESS}


## Сформировать результат удаления по сценарию (успех чистит облако).
func _build_delete_result() -> Dictionary:
        match delete_result:
                "timeout":
                        return {"ok": false, "reason": REASON_TIMEOUT}
                "network_error":
                        return {"ok": false, "reason": REASON_NETWORK_ERROR}
                _:
                        cloud_data = ""
                        return {"ok": true, "reason": REASON_SUCCESS}


## Запуск операции: immediate — callback синхронно, delayed — в очередь.
func _start(kind: String, request_id: String, result: Dictionary, mode: String) -> Dictionary:
        if mode == MODE_DELAYED:
                pending.append({"kind": kind, "request_id": request_id,
                                "result": result})
        else:
                _emit(kind, request_id, result)
        return {"ok": true, "reason": "started", "request_id": request_id}


## Отправить callback нужного типа.
func _emit(kind: String, request_id: String, result: Dictionary) -> void:
        match kind:
                "read":
                        cloud_read_completed.emit(request_id, result)
                "write":
                        cloud_write_completed.emit(request_id, result)
                "delete":
                        cloud_delete_completed.emit(request_id, result)
