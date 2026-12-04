class_name NullCloudSaveProvider
extends CloudSaveProvider
## Production-провайдер облачных сохранений без SDK (этап 10).
##
## Используется ВСЕГДА в обычном production-запуске (создаётся в
## GameState.initialize_game()), пока реальные SDK Яндекс Игр и RuStore
## не подключены. Честно сообщает «облако недоступно»:
##  - available() == false;
##  - все операции возвращают {ok: false, reason: "unavailable"} —
##    операция не началась, обратных вызовов НЕТ вообще;
##  - никаких фиктивных облачных копий, фиктивных успехов, окон и
##    данных «для вида»;
##  - никаких сетевых запросов, аккаунтов и токенов.
##
## Локальное сохранение полностью независимо от этого провайдера и
## продолжает работать без облака.

func _init() -> void:
        provider_id = "null"


## Облако не поддерживается на этой платформе — честный ответ.
func available() -> bool:
        return false


## Чтение невозможно: операция не началась, callbacks не будет.
func read_save(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": REASON_UNAVAILABLE}


## Запись невозможна: операция не началась, callbacks не будет.
func write_save(_request_id: String, _payload_text: String) -> Dictionary:
        return {"ok": false, "reason": REASON_UNAVAILABLE}


## Удаление невозможно: операция не началась, callbacks не будет.
func delete_save(_request_id: String) -> Dictionary:
        return {"ok": false, "reason": REASON_UNAVAILABLE}
