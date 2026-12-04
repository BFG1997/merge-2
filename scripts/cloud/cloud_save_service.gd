class_name CloudSaveService
extends RefCounted
## Оркестрация облачных сохранений (этап 10).
##
## Сервис-модель (аналогично AdsService): владеет состоянием синхронизации
## и жизненным циклом облачных операций. НЕ обращается к UI, НЕ читает и
## НЕ пишет локальные файлы сохранений, НЕ изменяет игровую валюту,
## предметы, заказы, рекламную статистику и ревизию профиля. Применение
## облачной копии к локальному профилю выполняет ТОЛЬКО GameState
## (cloud_download) — сервис лишь отдаёт ему проверенные данные.
##
## Единственная активная операция (read/write/delete) с уникальным
## request_id на каждый вызов провайдера. Upload — составная операция:
## write → контрольное чтение (verify) → synced только после
## подтверждённого успешного callback записи И совпадения записанной
## копии с отправленным снимком (статус synced не опережает факты).
##
## Защита от нежелательных callbacks (выполняется ДО любых действий):
##  - чужой request_id — игнорируется;
##  - повторный callback той же фазы — игнорируется (фаза уже завершена);
##  - callback уже завершённой/отменённой операции — игнорируется;
##  - смена профиля (notify_profile_changed) или провайдера
##    (set_provider) отменяет логическое ожидание: поздние callbacks
##    старого запроса ничего не применяют, не показывают успех и не
##    разблокируют чужие операции.
##
## Время и локальное состояние сервис получает ТОЛЬКО через строго
## контролируемые Callable-провайдеры, которые передаёт GameState при
## создании (те же правила, что у AdsService в этапе 9.1):
##  - now_provider() -> float                — игровое время (GameState._now);
##  - local_info_provider() -> Dictionary    — локальная копия для
##        сравнения: {valid, is_empty, profile_id, revision,
##        last_write_id, data} (data — снимок через build_cloud_snapshot);
##  - snapshot_provider() -> Dictionary      — снимок для upload
##        (без увеличения ревизии и без записи файлов);
##  - cloud_validator(data) -> Dictionary    — валидация и миграция
##        облачной копии существующими механизмами GameState
##        ({} = невалидна).
##
## Свежесть данных последнего чтения (этап 10.1): успешное чтение
## запоминает ЛОКАЛЬНЫЙ снимок, на основе которого принято решение —
## профиль, провайдер и всё содержимое состояния игрока.
## has_fresh_read_info() подтверждает свежесть, только если после чтения
## СОСТОЯНИЕ ИГРОКА не изменилось. Проверка содержимого ОБЯЗАТЕЛЬНА и
## ловит любые изменения, включая несохранённые (действия игрока до
## автосохранения — ревизия и last_write_id ещё прежние).
##
## Техническое сохранение БЕЗ изменения состояния (штатный немедленный
## save_now при открытии диалога/потере фокуса окна — поведение этапа 3,
## тест этапа 8 (41)) меняет только meta (ревизия/last_write_id) и НЕ
## делает решение недействительным: решение описывает то же самое
## состояние игрока, действия по нему остаются безопасными. Реальные
## изменения (монеты, поле, заказы и т.д.) всегда попадают в содержимое.
##
## Устаревшее чтение (stale_read) непригодно ни для download, ни для
## upload: решение по старым данным не используется, действия требуют
## нового чтения.
##
## Статусы (STATUS_*): unavailable, idle, busy_read, busy_write,
## busy_delete, cloud_empty, synced, local_newer, cloud_newer, conflict,
## offline, error, invalid_cloud, unsupported_future_schema. Статус synced
## устанавливается ТОЛЬКО после подтверждённого успешного callback и
## проверки идентичности записанной копии (upload) либо после успешного
## применения облачной копии GameState'ом (download, см. notify_download_applied).

signal status_changed(status: String, info: Dictionary)

# ---------------------------------------------------------------- статусы

## Облако недоступно на этой платформе.
const STATUS_UNAVAILABLE := "unavailable"
## Простой: активной операции нет.
const STATUS_IDLE := "idle"
## Идёт чтение облака.
const STATUS_BUSY_READ := "busy_read"
## Идёт запись в облако (включая контрольное чтение-проверку).
const STATUS_BUSY_WRITE := "busy_write"
## Идёт удаление облачной копии.
const STATUS_BUSY_DELETE := "busy_delete"
## Облако пусто (копии нет).
const STATUS_CLOUD_EMPTY := "cloud_empty"
## Копии синхронизированы (подтверждено проверкой).
const STATUS_SYNCED := "synced"
## Локальная копия новере облачной.
const STATUS_LOCAL_NEWER := "local_newer"
## Облачная копия новее локальной.
const STATUS_CLOUD_NEWER := "cloud_newer"
## Конфликт копий: требуется явный выбор игрока.
const STATUS_CONFLICT := "conflict"
## Нет связи с облаком (сетевая ошибка платформы).
const STATUS_OFFLINE := "offline"
## Ошибка операции.
const STATUS_ERROR := "error"
## Облачная копия повреждена/невалидна.
const STATUS_INVALID_CLOUD := "invalid_cloud"
## Облачная копия сохранена новой версией игры (схема выше поддерживаемой).
const STATUS_UNSUPPORTED_FUTURE_SCHEMA := "unsupported_future_schema"

# ---------------------------------------------------------------- операции

## Логическая операция: чтение (проверка облака).
const OP_READ := "read"
## Логическая операция: запись (upload).
const OP_WRITE := "write"
## Логическая операция: удаление облачной копии.
const OP_DELETE := "delete"

## Фаза провайдера: чтение.
const PHASE_READ := "read"
## Фаза провайдера: запись.
const PHASE_WRITE := "write"
## Фаза провайдера: контрольное чтение записанной копии.
const PHASE_VERIFY := "verify"
## Фаза провайдера: удаление.
const PHASE_DELETE := "delete"

## Текущий провайдер (production: NullCloudSaveProvider; тесты/demo:
## MockCloudSaveProvider). Устанавливается через set_provider.
var provider: CloudSaveProvider = null
## Текущий статус (одна из STATUS_*).
var status: String = STATUS_IDLE
## Техническая причина последней неудачи ("" — успех/простой).
var last_error := ""
## Результат последнего успешного чтения: {decision, profile_id,
## local: {profile_id, revision, last_write_id, updated_at},
## cloud: {profile_id, revision, last_write_id, updated_at},
## data: Dictionary (валидная мигрированная копия схемы 8),
## read_at_unix: float}. Пуста, если облако не читали/пусто/невалидно.
## Очищается при смене профиля или провайдера.
var last_read_info: Dictionary = {}

## Строго контролируемые источники состояния (передаёт GameState).
var _now_provider: Callable
var _local_info_provider: Callable
var _snapshot_provider: Callable
var _cloud_validator: Callable

## Активная логическая операция ("" — нет).
var _op_kind := ""
## Фаза активной операции (ожидаемый источник callbacks).
var _op_phase := ""
## request_id, ожидаемый от провайдера в текущей фазе.
var _call_id := ""
## Логическое ожидание отменено (смена профиля/провайдера): callbacks
## текущей операции игнорируются до её полной очистки.
var _op_cancelled := false
## Сериализованный снимок текущей записи (для контрольного сравнения).
var _upload_payload_text := ""
## Снимок текущей записи (словарь, для сравнения содержимого).
var _upload_payload_data: Dictionary = {}
## Профиль, к которому относится last_read_info (для проверки актуальности).
var _read_info_profile_id := ""
## Провайдер, которым выполнено последнее чтение.
var _read_info_provider_id := ""
## Локальный снимок содержимого на момент чтения (этап 10.1): глубокая
## копия data из local_info. Обязательная проверка содержимого ловит все
## изменения состояния игрока (включая несохранённые — ревизия и
## last_write_id ещё прежние). Пассивно-временные поля (playtime,
## подзарядка генераторов) и meta не считаются изменением состояния —
## см. CloudSaveCompare._content_equal.
var _read_info_local_data: Dictionary = {}


func _init(p_now_provider: Callable = Callable(),
                p_local_info_provider: Callable = Callable(),
                p_snapshot_provider: Callable = Callable(),
                p_cloud_validator: Callable = Callable()) -> void:
        _now_provider = p_now_provider
        _local_info_provider = p_local_info_provider
        _snapshot_provider = p_snapshot_provider
        _cloud_validator = p_cloud_validator


# ---------------------------------------------------------------- провайдер

## Установка/замена провайдера: подписки старого снимаются, нового
## устанавливаются; активная операция ОТМЕНЯЕТСЯ (поздние callbacks
## старого провайдера игнорируются), данные последнего чтения очищаются.
func set_provider(p: CloudSaveProvider) -> void:
        if provider != null:
                _disconnect_provider(provider)
        provider = p
        _cancel_active_op()
        _clear_read_info()
        last_error = ""
        if provider != null:
                provider.cloud_read_completed.connect(_on_provider_read)
                provider.cloud_write_completed.connect(_on_provider_write)
                provider.cloud_delete_completed.connect(_on_provider_delete)
                if not provider.available():
                        _set_status(STATUS_UNAVAILABLE, "unavailable")
                else:
                        _set_status(STATUS_IDLE, "")
        else:
                _set_status(STATUS_UNAVAILABLE, "no_provider")


func _disconnect_provider(p: CloudSaveProvider) -> void:
        if p.cloud_read_completed.is_connected(_on_provider_read):
                p.cloud_read_completed.disconnect(_on_provider_read)
        if p.cloud_write_completed.is_connected(_on_provider_write):
                p.cloud_write_completed.disconnect(_on_provider_write)
        if p.cloud_delete_completed.is_connected(_on_provider_delete):
                p.cloud_delete_completed.disconnect(_on_provider_delete)


# ---------------------------------------------------------------- состояние

## Есть ли активная операция (для UI и защиты от повторных нажатий).
func is_busy() -> bool:
        return _op_kind != ""


## Актуальны ли данные последнего чтения (этап 10.1): профиль тот же,
## провайдер тот же и содержимое текущего локального снимка совпадает с
## содержимым, которое использовалось при сравнении. Проверка содержимого
## обязательна и решающая: действия игрока меняют состояние ДО
## автосохранения (ревизия и last_write_id ещё прежние) и после него.
## Техническое сохранение без изменения содержимого (открытие диалога /
## потеря фокуса — штатный save_now этапа 3) не меняет состояние игрока —
## решение остаётся действительным. При любом реальном изменении данные
## чтения непригодны для действий — нужно новое чтение.
func has_fresh_read_info() -> bool:
        if last_read_info.is_empty():
                return false
        if _read_info_profile_id == "" or _read_info_provider_id == "":
                return false
        if provider == null or provider.provider_id != _read_info_provider_id:
                return false
        var local_now := _call_local_info()
        if String(local_now.get("profile_id", "")) != _read_info_profile_id:
                return false
        # ОБЯЗАТЕЛЬНАЯ проверка содержимого: fingerprint исключает meta
        # (ревизия/last_write_id/updated_at — учётная книга сохранения) и
        # поля, меняющиеся без изменения состояния игрока (playtime,
        # total_saves, подзарядка генераторов — см. CloudSaveCompare), но
        # ловит любой реальный сдвиг состояния игрока
        return CloudSaveCompare.content_equal(_read_info_local_data,
                        local_now.get("data", {}) as Dictionary)


## Есть ли данные последнего чтения, которые устарели (после локальных
## изменений): старое решение показывать как актуальное нельзя — UI
## обязан предложить новое чтение. Не пусто, но не свежо.
func has_stale_read_info() -> bool:
        return not last_read_info.is_empty() and not has_fresh_read_info()


## Смена профиля (new_game/reset/загрузка другого сохранения):
## логическое ожидание отменяется, данные последнего чтения очищаются —
## поздние callbacks старого профиля ничего не применяют и не показывают.
func notify_profile_changed() -> void:
        _cancel_active_op()
        _clear_read_info()
        if status != STATUS_BUSY_READ and status != STATUS_BUSY_WRITE \
                        and status != STATUS_BUSY_DELETE:
                # терминальные статусы (ошибки, конфликт и т.д.) тоже
                # относятся к старому профилю — возвращаем честный idle
                # (или unavailable, если провайдера нет/он недоступен)
                if provider == null:
                        _set_status(STATUS_UNAVAILABLE, "no_provider")
                elif not provider.available():
                        _set_status(STATUS_UNAVAILABLE, "unavailable")
                else:
                        _set_status(STATUS_IDLE, "")
        else:
                _set_status(STATUS_IDLE, "cancelled")


## GameState вызывает после УСПЕШНОГО применения облачной копии
## (cloud_download): статус synced, данные чтения остаются для панели.
func notify_download_applied() -> void:
        _set_status(STATUS_SYNCED, "")


## Принудительная установка статуса (только для GameState: результат
## применения облачной копии). Не используется UI.
func set_result_status(new_status: String, reason: String) -> void:
        _set_status(new_status, reason)


# ---------------------------------------------------------------- операции

## «Проверить облако»: чтение облачной копии, валидация, миграция и
## сравнение с локальной. Возвращает {ok, reason}: ok=false — операция
## не началась (unavailable/busy); ok=true — началась (или уже завершилась
## синхронно — мгновенный провайдер), итог придёт в status_changed.
func begin_read() -> Dictionary:
        var pre := _precheck()
        if not bool(pre["ok"]):
                return pre
        _op_kind = OP_READ
        _op_phase = PHASE_READ
        _op_cancelled = false
        _call_id = _next_call_id()
        _set_status(STATUS_BUSY_READ, "")
        var r: Dictionary = provider.read_save(_call_id)
        if not bool(r.get("ok", false)):
                _finish(_failure_status(String(r.get("reason", "error"))),
                                String(r.get("reason", "error")))
                return {"ok": false, "reason": String(r.get("reason", "error"))}
        # мгновенный провайдер мог завершить операцию синхронно
        if _op_kind == OP_READ:
                return {"ok": true, "reason": "started"}
        # операция завершилась синхронно (мгновенный провайдер):
        # итог — фактический статус (успех или честная ошибка)
        return {"ok": true, "reason": status}


## «Сохранить в облако». Без подтверждения (confirmed=false) запись
## разрешена ТОЛЬКО в однозначно безопасных случаях: облако пусто или
## копии совпадают (fresh read info). Во всех остальных случаях
## (local_newer/cloud_newer/conflict/invalid_cloud/unsupported_future_
## schema/нет данных) — {ok: false, reason: "confirmation_required",
## decision: ...} БЕЗ запуска операции: перезапись облачной копии
## требует явного подтверждения игрока (UI показывает ConfirmationDialog
## и повторяет вызов с confirmed=true).
##
## Запись: снимок → сериализация → контроль обратного чтения (снимок
## обязан читаться и проходить валидацию) → провайдер → успешный callback
## → контрольное чтение записанной копии → совпадение всего снимка →
## synced. Битый снимок в облако НЕ отправляется.
##
## Свежесть (этап 10.1): и confirmed=false, и confirmed=true обязаны
## опираться на АКТУАЛЬНОЕ чтение. confirmed=true — подтверждение решения
## для уже известного свежего состояния, а НЕ разрешение писать вслепую:
## при устаревшем чтении запись не начинается (stale_read), требуется
## новое чтение и новое подтверждение, если оно нужно.
func begin_upload(confirmed: bool) -> Dictionary:
        var pre := _precheck()
        if not bool(pre["ok"]):
                return pre
        if not has_fresh_read_info():
                if last_read_info.is_empty():
                        if not confirmed:
                                return {"ok": false, "reason": "confirmation_required",
                                                "decision": "no_info"}
                        # подтверждение без чтения: писать вслепую нельзя
                        return {"ok": false, "reason": "no_cloud_data"}
                # чтение устарело после локальных изменений: локальный
                # профиль мог стать НОВЕЕ облака — старое решение
                # (cloud_empty/same/local_newer) не описывает реальность
                if not confirmed:
                        return {"ok": false, "reason": "confirmation_required",
                                        "decision": "stale_read"}
                return {"ok": false, "reason": "stale_read"}
        if not confirmed:
                var decision := String(last_read_info.get("decision", ""))
                if decision != CloudSaveCompare.CLOUD_EMPTY \
                                and decision != CloudSaveCompare.SAME:
                        # неоднозначный случай: молча перезаписать облако нельзя
                        return {"ok": false, "reason": "confirmation_required",
                                        "decision": decision}
        return _start_write_phase()


## «Загрузить из облака»: применение выполняет GameState (сервис только
## хранит проверенные данные); этот метод — контроль актуальности:
## возвращает {ok: true, info} если данные последнего чтения валидны,
## относятся к текущему профилю и провайдеру, не устарели после локальных
## изменений (иначе reason="stale_read" — данные для применения НЕ
## отдаются) и решение допускает загрузку (cloud_newer/conflict/
## local_empty); иначе {ok: false, reason}.
func request_download_info() -> Dictionary:
        if provider == null or not provider.available():
                return {"ok": false, "reason": "unavailable"}
        if is_busy():
                return {"ok": false, "reason": "busy"}
        if not has_fresh_read_info():
                if last_read_info.is_empty():
                        return {"ok": false, "reason": "no_cloud_data"}
                # чтение устарело после локальных изменений: старая копия
                # из облака может оказаться ДРЕВНЕЙ текущего локального
                # прогресса — применение перезаписало бы свежие данные
                return {"ok": false, "reason": "stale_read"}
        var decision := String(last_read_info.get("decision", ""))
        if decision != CloudSaveCompare.CLOUD_NEWER \
                        and decision != CloudSaveCompare.CONFLICT \
                        and decision != CloudSaveCompare.LOCAL_EMPTY:
                return {"ok": false, "reason": "not_allowed",
                                "decision": decision}
        return {"ok": true, "reason": "allowed", "info": last_read_info.duplicate(true)}


## «Удалить облачную копию»: ТОЛЬКО с явным подтверждением игрока
## (confirmed=true — UI показывает ConfirmationDialog). Без подтверждения
## — отказ без запуска операции. Удаление не трогает локальный профиль.
func begin_delete(confirmed: bool) -> Dictionary:
        var pre := _precheck()
        if not bool(pre["ok"]):
                return pre
        if not confirmed:
                return {"ok": false, "reason": "confirmation_required"}
        _op_kind = OP_DELETE
        _op_phase = PHASE_DELETE
        _op_cancelled = false
        _call_id = _next_call_id()
        _set_status(STATUS_BUSY_DELETE, "")
        var r: Dictionary = provider.delete_save(_call_id)
        if not bool(r.get("ok", false)):
                _finish(_failure_status(String(r.get("reason", "error"))),
                                String(r.get("reason", "error")))
                return {"ok": false, "reason": String(r.get("reason", "error"))}
        if _op_kind == OP_DELETE:
                return {"ok": true, "reason": "started"}
        # операция завершилась синхронно: итог — фактический статус
        return {"ok": true, "reason": status}


# ---------------------------------------------------------------- callbacks провайдера

## Callback чтения. Валиден только для активной (не отменённой) операции
## в фазе read или verify с совпадающим request_id; прочие игнорируются.
func _on_provider_read(request_id: String, result: Dictionary) -> void:
        if not _callback_valid(request_id, PHASE_READ) \
                        and not _callback_valid(request_id, PHASE_VERIFY):
                return
        if _op_phase == PHASE_VERIFY:
                _handle_verify_result(result)
        else:
                _handle_read_result(result)


## Callback записи. Валиден только для активной операции в фазе write
## с совпадающим request_id.
func _on_provider_write(request_id: String, result: Dictionary) -> void:
        if not _callback_valid(request_id, PHASE_WRITE):
                return
        if not bool(result.get("ok", false)):
                # запись не удалась: облако не изменилось
                _finish(_failure_status(String(result.get("reason", "error"))),
                                String(result.get("reason", "error")))
                return
        # запись подтверждена: контрольное чтение записанной копии
        _op_phase = PHASE_VERIFY
        _call_id = _next_call_id()
        var r: Dictionary = provider.read_save(_call_id)
        if not bool(r.get("ok", false)):
                _finish(STATUS_ERROR, "verify_failed")
                return


## Callback удаления. Валиден только для активной операции в фазе delete
## с совпадающим request_id.
func _on_provider_delete(request_id: String, result: Dictionary) -> void:
        if not _callback_valid(request_id, PHASE_DELETE):
                return
        if not bool(result.get("ok", false)):
                # удаление не удалось — это НЕ успех (честный статус)
                _finish(_failure_status(String(result.get("reason", "error"))),
                                String(result.get("reason", "error")))
                return
        # копия удалена: решение cloud_empty (данные копии пусты),
        # свежесть привязывается к текущему локальному состоянию
        var li_del := _call_local_info()
        last_read_info = {
                "decision": CloudSaveCompare.CLOUD_EMPTY,
                "profile_id": String(li_del.get("profile_id", "")),
                "local": {
                        "profile_id": String(li_del.get("profile_id", "")),
                        "revision": int(li_del.get("revision", 0)),
                        "last_write_id": String(li_del.get("last_write_id", "")),
                },
                "cloud": {},
                "data": {},
                "read_at_unix": _now_value(),
        }
        _anchor_read_info(li_del)
        _finish(STATUS_CLOUD_EMPTY, "")


# ---------------------------------------------------------------- обработка результатов

## Результат фазы чтения: пусто / ошибка / разбор / схема / валидация /
## миграция / сравнение.
func _handle_read_result(result: Dictionary) -> void:
        if not bool(result.get("ok", false)):
                var reason := String(result.get("reason", "error"))
                _finish(_failure_status(reason), reason)
                return
        if String(result.get("reason", "")) == CloudSaveProvider.REASON_EMPTY \
                        or not result.has("data") or String(result.get("data", "")) == "":
                # облако пусто: решение cloud_empty запоминается (привязка
                # к профилю и провайдеру) — upload в подтверждённо пустое
                # облако безопасен без дополнительного подтверждения
                var li_empty := _call_local_info()
                last_read_info = {
                        "decision": CloudSaveCompare.CLOUD_EMPTY,
                        "profile_id": String(li_empty.get("profile_id", "")),
                        "local": {
                                "profile_id": String(li_empty.get("profile_id", "")),
                                "revision": int(li_empty.get("revision", 0)),
                                "last_write_id": String(li_empty.get("last_write_id", "")),
                        },
                        "cloud": {},
                        "data": {},
                        "read_at_unix": _now_value(),
                }
                _anchor_read_info(li_empty)
                _finish(STATUS_CLOUD_EMPTY, "")
                return
        # разбор сырого текста (битый JSON не применяется к игре)
        var parsed: Variant = JSON.parse_string(String(result.get("data", "")))
        if not (parsed is Dictionary):
                _finish(STATUS_INVALID_CLOUD, "malformed_json")
                return
        var data: Dictionary = parsed
        # проверка схемы: будущая версия игры — понятный отказ,
        # «исправлять» удалением полей нельзя
        var meta: Variant = data.get("meta")
        if not (meta is Dictionary):
                _finish(STATUS_INVALID_CLOUD, "no_meta")
                return
        var sv: Variant = (meta as Dictionary).get("schema_version")
        if not (sv is float or sv is int):
                _finish(STATUS_INVALID_CLOUD, "bad_schema_version")
                return
        var schema := int(sv)
        if schema < 1:
                _finish(STATUS_INVALID_CLOUD, "bad_schema_version")
                return
        if schema > SaveService.SCHEMA_VERSION_MAX:
                _finish(STATUS_UNSUPPORTED_FUTURE_SCHEMA,
                                "schema_%d_unsupported" % schema)
                return
        # валидация и миграция существующими механизмами GameState:
        # старые поддерживаемые схемы v1–v7 мигрируют до схемы 8, только
        # после успешной проверки копия участвует в сравнении
        var validated: Dictionary = _call_validator(data)
        if validated.is_empty():
                _finish(STATUS_INVALID_CLOUD, "invalid_save")
                return
        # сравнение с локальной копией (единый классификатор)
        var local_info := _call_local_info()
        var cloud_meta: Dictionary = validated.get("meta", {})
        var cloud_info := {
                "present": true,
                "valid": true,
                "profile_id": String(cloud_meta.get("profile_id", "")),
                "revision": int(cloud_meta.get("revision", 0)),
                "last_write_id": String(cloud_meta.get("last_write_id", "")),
                "data": validated,
        }
        var decision := CloudSaveCompare.classify(local_info, cloud_info)
        last_read_info = {
                "decision": decision,
                "profile_id": String(local_info.get("profile_id", "")),
                "local": {
                        "profile_id": String(local_info.get("profile_id", "")),
                        "revision": int(local_info.get("revision", 0)),
                        "last_write_id": String(local_info.get("last_write_id", "")),
                },
                "cloud": {
                        "profile_id": String(cloud_info["profile_id"]),
                        "revision": int(cloud_info["revision"]),
                        "last_write_id": String(cloud_info["last_write_id"]),
                        "updated_at": String(cloud_meta.get("updated_at", "")),
                        # эффективная схема ПОСЛЕ миграции (v1–v7 -> 8)
                        "schema_version": int(cloud_meta.get("schema_version", schema)),
                },
                "data": validated,
                "read_at_unix": _now_value(),
        }
        # этап 10.1: запоминаем ЛОКАЛЬНЫЙ снимок, на основе которого
        # принято решение (профиль, провайдер, ревизия, last_write_id и
        # содержимое) — любое последующее локальное изменение делает
        # решение непригодным (stale_read), действия требуют перечитывания
        _anchor_read_info(local_info)
        _finish(_decision_status(decision), "")


## Результат контрольного чтения после записи: копия в облаке обязана
## совпадать с отправленным снимком ЦЕЛИКОМ, включая meta (этап 10.1) —
## только тогда synced. Провайдер не имеет права менять ни один байт
## снимка: подмена profile_id/revision/last_write_id/schema_version или
## любого другого поля (и игрового блока) — verify_failed, synced не
## показывается, старое решение чтения недействительно.
func _handle_verify_result(result: Dictionary) -> void:
        if not bool(result.get("ok", false)) \
                        or String(result.get("reason", "")) == CloudSaveProvider.REASON_EMPTY \
                        or not result.has("data"):
                _clear_read_info()
                _finish(STATUS_ERROR, "verify_failed")
                return
        var parsed: Variant = JSON.parse_string(String(result.get("data", "")))
        if not (parsed is Dictionary):
                _clear_read_info()
                _finish(STATUS_ERROR, "verify_failed")
                return
        var cloud_data: Dictionary = parsed
        # записанная копия обязана проходить валидацию теми же механизмами,
        # что и при чтении (schema_version вне поддерживаемого диапазона,
        # пустой profile_id, битая структура — здесь не проходят)
        if _call_validator(cloud_data).is_empty():
                _clear_read_info()
                _finish(STATUS_ERROR, "verify_failed")
                return
        # ПОЛНОЕ сравнение с отправленным снимком ВКЛЮЧАЯ meta:
        # форматирование JSON и int/float после round-trip не создают
        # ложных расхождений (числовое равенство с допуском в классификаторе)
        if not CloudSaveCompare.snapshots_equal(_upload_payload_data, cloud_data):
                _clear_read_info()
                _finish(STATUS_ERROR, "verify_failed")
                return
        # записанная копия подтверждена: обновляем данные чтения. Локальный
        # якорь свежести — снимок, РЕАЛЬНО отправленный на upload (это и
        # есть локальное состояние на момент записи): последующая проверка
        # свежести работает корректно, пока локальное состояние не изменилось
        var payload_meta: Dictionary = _upload_payload_data.get("meta", {})
        last_read_info = {
                "decision": CloudSaveCompare.SAME,
                "profile_id": String(payload_meta.get("profile_id", "")),
                "local": {
                        "profile_id": String(payload_meta.get("profile_id", "")),
                        "revision": int(payload_meta.get("revision", 0)),
                        "last_write_id": String(payload_meta.get("last_write_id", "")),
                },
                "cloud": {
                        "profile_id": String(payload_meta.get("profile_id", "")),
                        "revision": int(payload_meta.get("revision", 0)),
                        "last_write_id": String(payload_meta.get("last_write_id", "")),
                        "updated_at": String(payload_meta.get("updated_at", "")),
                        "schema_version": int(payload_meta.get("schema_version", 0)),
                },
                "data": _upload_payload_data.duplicate(true),
                "read_at_unix": _now_value(),
        }
        _read_info_profile_id = String(payload_meta.get("profile_id", ""))
        _read_info_provider_id = provider.provider_id if provider != null else ""
        _read_info_local_data = _upload_payload_data.duplicate(true)
        _finish(STATUS_SYNCED, "")


# ---------------------------------------------------------------- фазы записи

## Запуск фазы записи: снимок → сериализация → контроль обратного
## чтения → провайдер. Битый или невалидируемый снимок не отправляется.
func _start_write_phase() -> Dictionary:
        var snapshot: Dictionary = _call_snapshot()
        if snapshot.is_empty() or not (snapshot.get("meta") is Dictionary):
                _set_status(STATUS_ERROR, "snapshot_failed")
                return {"ok": false, "reason": "snapshot_failed"}
        var text := JSON.stringify(snapshot, "\t")
        # снимок обязан читаться обратно и проходить валидацию —
        # заведомо повреждённое состояние в облако не отправляется
        var parsed: Variant = JSON.parse_string(text)
        if not (parsed is Dictionary):
                _set_status(STATUS_ERROR, "snapshot_unreadable")
                return {"ok": false, "reason": "snapshot_unreadable"}
        var validated: Dictionary = _call_validator(parsed)
        if validated.is_empty():
                _set_status(STATUS_ERROR, "snapshot_invalid")
                return {"ok": false, "reason": "snapshot_invalid"}
        _upload_payload_text = text
        _upload_payload_data = snapshot
        _op_kind = OP_WRITE
        _op_phase = PHASE_WRITE
        _op_cancelled = false
        _call_id = _next_call_id()
        _set_status(STATUS_BUSY_WRITE, "")
        var r: Dictionary = provider.write_save(_call_id, _upload_payload_text)
        if not bool(r.get("ok", false)):
                _finish(_failure_status(String(r.get("reason", "error"))),
                                String(r.get("reason", "error")))
                return {"ok": false, "reason": String(r.get("reason", "error"))}
        if _op_kind == OP_WRITE:
                return {"ok": true, "reason": "started"}
        # операция завершилась синхронно: итог — фактический статус
        return {"ok": true, "reason": status}


# ---------------------------------------------------------------- внутреннее

## Предпроверка любой операции: провайдер есть и доступен, операция
## не выполняется. При неудаче возвращает {ok: false, reason}.
func _precheck() -> Dictionary:
        if provider == null or not provider.available():
                _set_status(STATUS_UNAVAILABLE, "unavailable")
                return {"ok": false, "reason": "unavailable"}
        if _op_kind != "":
                # повторное нажатие во время busy: второй запрос не создаётся
                return {"ok": false, "reason": "busy",
                                "status": status}
        return {"ok": true, "reason": "ok"}


## Валидация входящего callback: операция активна и не отменена,
## request_id совпадает с ожидаемым, фаза совпадает.
func _callback_valid(request_id: String, phase: String) -> bool:
        if _op_kind == "" or _op_cancelled:
                return false
        if request_id != _call_id:
                return false
        return _op_phase == phase


## Завершение активной операции с терминальным статусом.
func _finish(new_status: String, reason: String) -> void:
        _op_kind = ""
        _op_phase = ""
        _call_id = ""
        _op_cancelled = false
        _upload_payload_text = ""
        _upload_payload_data = {}
        _set_status(new_status, reason)


## Отмена логического ожидания (смена профиля/провайдера): текущая
## операция помечается отменённой — её callbacks (даже с верным
## request_id) игнорируются и ничего не применяют.
func _cancel_active_op() -> void:
        if _op_kind == "":
                return
        _op_cancelled = true
        _op_kind = ""
        _op_phase = ""
        _call_id = ""
        _upload_payload_text = ""
        _upload_payload_data = {}


## Очистка данных последнего чтения (вместе с якорем свежести).
func _clear_read_info() -> void:
        last_read_info = {}
        _read_info_profile_id = ""
        _read_info_provider_id = ""
        _read_info_local_data = {}


## Запомнить локальное состояние, на основе которого принято решение
## чтения (этап 10.1): профиль, провайдер и глубокая копия содержимого.
## Проверка has_fresh_read_info() сравнивает текущее локальное состояние
## с этим якорем: несохранённые изменения (содержимое меняется при
## прежних ревизии/last_write_id) и изменения, попавшие в сохранение,
## делают данные чтения устаревшими. Пассивно-временные поля (playtime,
## подзарядка генераторов) и meta не считаются изменением состояния.
func _anchor_read_info(local_info: Dictionary) -> void:
        _read_info_profile_id = String(local_info.get("profile_id", ""))
        _read_info_provider_id = provider.provider_id if provider != null else ""
        var data: Variant = local_info.get("data", {})
        _read_info_local_data = (data as Dictionary).duplicate(true) if data is Dictionary else {}


## Решение классификатора -> статус сервиса.
func _decision_status(decision: String) -> String:
        match decision:
                CloudSaveCompare.SAME:
                        return STATUS_SYNCED
                CloudSaveCompare.CLOUD_EMPTY:
                        return STATUS_CLOUD_EMPTY
                CloudSaveCompare.LOCAL_EMPTY:
                        # локального прогресса нет: облако можно загрузить —
                        # отдельного статуса local_empty в UI-наборе нет,
                        # решение сохраняется в last_read_info.decision
                        return STATUS_CLOUD_NEWER
                CloudSaveCompare.LOCAL_NEWER:
                        return STATUS_LOCAL_NEWER
                CloudSaveCompare.CLOUD_NEWER:
                        return STATUS_CLOUD_NEWER
                CloudSaveCompare.CONFLICT:
                        return STATUS_CONFLICT
                CloudSaveCompare.INVALID_CLOUD:
                        return STATUS_INVALID_CLOUD
                CloudSaveCompare.INVALID_LOCAL:
                        return STATUS_ERROR
                _:
                        return STATUS_ERROR


## Причина отказа -> статус: сетевая ошибка — offline, недоступность —
## unavailable, прочее (timeout и др.) — error.
func _failure_status(reason: String) -> String:
        match reason:
                CloudSaveProvider.REASON_NETWORK_ERROR:
                        return STATUS_OFFLINE
                CloudSaveProvider.REASON_UNAVAILABLE:
                        return STATUS_UNAVAILABLE
                _:
                        return STATUS_ERROR


## Установка статуса с уведомлением подписчиков (GameState -> UI).
func _set_status(new_status: String, reason: String) -> void:
        status = new_status
        last_error = "" if new_status in [STATUS_IDLE, STATUS_BUSY_READ,
                        STATUS_BUSY_WRITE, STATUS_BUSY_DELETE, STATUS_SYNCED,
                        STATUS_CLOUD_EMPTY, STATUS_CLOUD_NEWER,
                        STATUS_LOCAL_NEWER, STATUS_CONFLICT] else reason
        status_changed.emit(status, _status_info())


## Сводка состояния для подписчиков (без тяжёлых данных: тело копии
## не рассылается — его читает только GameState по запросу).
func _status_info() -> Dictionary:
        var info := {
                "status": status,
                "error": last_error,
                "busy": is_busy(),
                "provider_id": provider.provider_id if provider != null else "none",
                "available": provider != null and provider.available(),
        }
        if not last_read_info.is_empty():
                info["decision"] = String(last_read_info.get("decision", ""))
                info["local"] = (last_read_info.get("local", {}) as Dictionary).duplicate()
                info["cloud"] = (last_read_info.get("cloud", {}) as Dictionary).duplicate()
        return info


## Уникальный request_id вызова провайдера.
func _next_call_id() -> String:
        return "cloud_" + UuidUtil.generate()


## Текущее игровое время (0.0 — источник не задан; тестовое окружение).
func _now_value() -> float:
        if not _now_provider.is_valid():
                return 0.0
        var value: Variant = _now_provider.call()
        if value is float or value is int:
                return maxf(float(value), 0.0)
        return 0.0


## Локальная копия для сравнения (безопасный вызов источника).
func _call_local_info() -> Dictionary:
        if not _local_info_provider.is_valid():
                return {}
        var value: Variant = _local_info_provider.call()
        return value if value is Dictionary else {}


## Снимок для upload (безопасный вызов источника).
func _call_snapshot() -> Dictionary:
        if not _snapshot_provider.is_valid():
                return {}
        var value: Variant = _snapshot_provider.call()
        return value if value is Dictionary else {}


## Валидация облачной копии существующими механизмами GameState.
func _call_validator(data: Dictionary) -> Dictionary:
        if not _cloud_validator.is_valid():
                return {}
        var value: Variant = _cloud_validator.call(data)
        return value if value is Dictionary else {}
