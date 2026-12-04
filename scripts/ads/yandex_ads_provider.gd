class_name YandexAdsProvider
extends AdsProvider
## РЕАЛЬНЫЙ провайдер рекламы Яндекс Игр (этап 11), наследник AdsProvider.
##
## Подключается к существующему AdsService (GameState.initialize_game ->
## PlatformFactory.create_ads_provider) и НЕ заменяет рекламную логику
## игры: награды начисляет только GameState по подтверждённому callback
## (reward_confirmed), правила частоты/cooldown — AdsService и
## can_show_interstitial_now(). Провайдер только честно транслирует
## события платформенного SDK в сигналы AdsProvider:
##
##  ysdk.adv.showRewardedVideo({callbacks:{onOpen, onRewarded,
##      onClose(wasShown), onError}}):
##      onRewarded  -> ad_rewarded(request_id)  — награда ПОДТВЕРЖДЕНА
##                     платформой (единственный источник награды);
##      onClose     -> ad_closed(request_id, completed|cancelled):
##                     completed — только если был подтверждён onRewarded;
##                     wasShown=false или просмотр без награды — cancelled;
##      onError     -> ad_closed(request_id, error);
##      onOpen      — ничего: открытие рекламы само по себе НЕ награда
##                     и НЕ ad_shown (ad_shown — сигнал interstitial).
##
##  ysdk.adv.showFullscreenAdv({callbacks:{onOpen, onClose(wasShown),
##      onError}}):
##      onOpen      -> ad_shown(request_id)  — ФАКТИЧЕСКОЕ открытие
##                     interstitial: timestamp показа AdsService
##                     фиксируется именно в этот момент (этап 9.1);
##      onClose     -> ad_closed(request_id, completed|cancelled по
##                     wasShown);
##      onError     -> ad_closed(request_id, error).
##
## Отображение событий SDK -> игровая модель (для отчёта этапа 11):
## интерстишл: ad_shown == SDK onOpen (фактический показ); rewarded:
## награда == SDK onRewarded (подтверждённый просмотр); открытие
## (onOpen) без onRewarded награду не даёт.
##
## Правила этапа 11 (Web):
##  - на время показа игровой ввод заблокирован: SceneTree.paused и
##    корневой STOP-слой (процесс рекламной сессии — PROCESS_MODE_ALWAYS);
##    игрок не может взаимодействовать с полем поверх рекламы;
##  - звук приглушается на время показа и восстанавливается после;
##  - GameplayAPI: остановка геймплея на время показа, возобновление
##    после закрытия;
##  - пауза/возобновление не создаёт повторных наград: награда
##    отправляется ровно один раз за показ (двойные/поздние callbacks
##    отбрасывает AdsService — защита сохранена);
##  - ошибка SDK не ломает игровой цикл: сессия закрывается, запрос
##    снимается ad_closed(error), интерфейс остаётся доступным;
##  - SDK не готов — unavailable БЕЗ обратных вызовов (показ не
##    начался).
##
## Идентичность сессии (этап 11.1, дефект «старый callback закрывает
## новую сессию»): провайдер САМ хранит идентичность активного показа
## (_active_request_id + _active_ad_kind, устанавливаются при начале
## показа). КАЖДЫЙ SDK-обработчик ПЕРВЫМ ДЕЙСТВИЕМ проверяет
## _session_valid(): сессия активна, request_id совпадает, тип рекламы
## совпадает. При несовпадении — немедленный return БЕЗ побочных
## эффектов: _end_session() не вызывается, _reward_seen не меняется,
## paused/mute/overlay не трогаются, GameplayAPI.start()/stop() не
## вызывается, сигналы AdsService не отправляются. Защита AdsService по
## request_id сохранена, но не несёт ответственности за побочные
## эффекты провайдера: они исключены ДО emit. Валидный завершающий
## callback: результат фиксируется ДО снятия идентичности, идентичность
## снимается в _end_session() первой (повторный callback того же показа
## уже ничего не может изменить), сессия завершается ровно один раз,
## сигнал отправляется ровно один.
##
## Провайдер не знает UI игры (STOP-слой — платформенный минимальный
## оверлей «Реклама…», не игровая логика) и не трогает сохранения.

## Минимальная платформенная сессия показа: блокирующий слой «Реклама…»
## на время реального показа (игровое поле не принимает ввод).
class YandexAdOverlay extends Control:
        func _init() -> void:
                mouse_filter = MOUSE_FILTER_STOP
                set_anchors_preset(PRESET_FULL_RECT)
                process_mode = Node.PROCESS_MODE_ALWAYS
                var dim := ColorRect.new()
                dim.color = Color(0.12, 0.08, 0.05, 0.6)
                dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
                dim.mouse_filter = MOUSE_FILTER_IGNORE
                add_child(dim)
                var label := Label.new()
                label.text = Loc.t("ads.during_show")
                label.add_theme_font_size_override("font_size", 26)
                label.add_theme_color_override("font_color", Color(1, 0.96, 0.9))
                label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
                label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
                label.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
                label.mouse_filter = MOUSE_FILTER_IGNORE
                add_child(label)

## Тип показа: rewarded (идентичность сессии, этап 11.1).
const AD_KIND_REWARDED := "rewarded"
## Тип показа: interstitial (идентичность сессии, этап 11.1).
const AD_KIND_INTERSTITIAL := "interstitial"

## SDK Яндекс Игр (общий с платформенным сервисом; готовность определяет
## доступность показов).
var sdk: YandexSdk

## Активная рекламная сессия (показ начался, сессия ещё не закрыта).
var _session_active := false
## Идентичность активной сессии (этап 11.1): request_id ТЕКУЩЕГО показа
## и его тип. SDK-обработчики обязаны совпадать ДО любых действий —
## старые/delayed/double callbacks чужого показа отбрасываются самим
## провайдером, а не только AdsService.
var _active_request_id := ""
var _active_ad_kind := ""
var _overlay: Control = null
var _overlay_tree: SceneTree = null
var _pause_prev := false
var _mute_prev := false
## Подтверждённая награда ТЕКУЩЕГО rewarded-показа (для честного
## результата закрытия; новый показ сбрасывает).
var _reward_seen := false
## Время начала сессии (для диагностики/тестов).
var session_started_unix := 0.0


func _init(p_sdk: YandexSdk) -> void:
        sdk = p_sdk
        provider_id = "yandex"


func rewarded_available() -> bool:
        return sdk != null and sdk.is_ready()


func interstitial_available() -> bool:
        return sdk != null and sdk.is_ready()


func unavailable_reason() -> String:
        if sdk == null:
                return "sdk_unavailable"
        if sdk.state == YandexSdk.STATE_LOADING:
                return "sdk_loading"
        if not sdk.is_ready():
                return "sdk_unavailable"
        return ""


func show_rewarded(request_id: String) -> Dictionary:
        if not rewarded_available():
                # показ НЕ начался: обратных вызовов не будет вообще
                var reason := unavailable_reason()
                return {"ok": false, "reason": reason if reason != "" else "unavailable"}
        if _session_active:
                # параллельный показ невозможен (AdsService гарантирует
                # единственный запрос); страховой отказ без callbacks
                return {"ok": false, "reason": "busy"}
        # идентичность новой сессии: ровно одна активная сессия, её
        # request_id и тип фиксируются ДО вызова SDK — все callbacks
        # этого показа обязаны совпадать с ними (этап 11.1)
        _reward_seen = false
        _active_request_id = request_id
        _active_ad_kind = AD_KIND_REWARDED
        _begin_session()
        sdk.bridge.adv_show_rewarded(sdk.ysdk, {
                "on_open": _on_rewarded_open.bind(request_id),
                "on_rewarded": _on_rewarded_granted.bind(request_id),
                "on_close": _on_rewarded_closed.bind(request_id),
                "on_error": _on_rewarded_error.bind(request_id),
        })
        return {"ok": true, "reason": "started", "request_id": request_id}


func show_interstitial(request_id: String) -> Dictionary:
        if not interstitial_available():
                var reason := unavailable_reason()
                return {"ok": false, "reason": reason if reason != "" else "unavailable"}
        if _session_active:
                return {"ok": false, "reason": "busy"}
        # идентичность новой сессии (этап 11.1)
        _reward_seen = false
        _active_request_id = request_id
        _active_ad_kind = AD_KIND_INTERSTITIAL
        _begin_session()
        sdk.bridge.adv_show_interstitial(sdk.ysdk, {
                "on_open": _on_interstitial_open.bind(request_id),
                "on_close": _on_interstitial_closed.bind(request_id),
                "on_error": _on_interstitial_error.bind(request_id),
        })
        return {"ok": true, "reason": "started", "request_id": request_id}


# ---------------------------------------------------------------- callbacks SDK

## Валиден ли callback для АКТИВНОЙ сессии (этап 11.1): сессия активна,
## request_id совпадает с сохранённым при начале показа, тип рекламы
## совпадает. ЕДИНСТВЕННАЯ первая проверка каждого SDK-обработчика:
## чужой/старый/повторный callback не имеет никаких побочных эффектов.
func _session_valid(request_id: String, ad_kind: String) -> bool:
        if not _session_active:
                return false
        if request_id == "" or request_id != _active_request_id:
                return false
        return ad_kind == _active_ad_kind


func _on_rewarded_open(_request_id: String) -> void:
        # ПЕРВОЕ действие — проверка идентичности сессии: старый onOpen
        # чужого показа не имеет эффектов (открытие — не награда и не
        # подтверждение просмотра; награда приходит только onRewarded)
        if not _session_valid(_request_id, AD_KIND_REWARDED):
                return
        pass


func _on_rewarded_granted(request_id: String) -> void:
        # ПЕРВОЕ действие — проверка идентичности: старый onRewarded НЕ
        # меняет _reward_seen новой сессии (иначе новый rewarded без
        # награды мог бы закрыться как completed)
        if not _session_valid(request_id, AD_KIND_REWARDED):
                return
        # подтверждённый просмотр ТЕКУЩЕГО показа: ровно один сигнал
        _reward_seen = true
        ad_rewarded.emit(request_id)


func _on_rewarded_closed(was_shown: bool, request_id: String) -> void:
        if not _session_valid(request_id, AD_KIND_REWARDED):
                return
        # честный результат фиксируется ДО снятия идентичности (нужен
        # _reward_seen ТЕКУЩЕЙ сессии): completed — только при
        # подтверждённом просмотре; закрытие без награды — cancelled
        var result := RESULT_COMPLETED if (bool(was_shown) and _reward_seen) \
                        else RESULT_CANCELLED
        # валидный завершающий callback: _end_session() первой снимает
        # идентичность — повторный onClose этого же показа уже ничего
        # не может изменить; сессия завершается ровно один раз
        _end_session()
        ad_closed.emit(request_id, result)


func _on_interstitial_open(request_id: String) -> void:
        # ПЕРВОЕ действие — проверка идентичности: старый onOpen чужого
        # показа не отправляет ad_shown (timestamp AdsService не растёт)
        if not _session_valid(request_id, AD_KIND_INTERSTITIAL):
                return
        # фактическое открытие interstitial (SDK onOpen): AdsService
        # зафиксирует timestamp в этот момент (этап 9.1)
        ad_shown.emit(request_id)


func _on_interstitial_closed(was_shown: bool, request_id: String) -> void:
        if not _session_valid(request_id, AD_KIND_INTERSTITIAL):
                return
        var result := RESULT_COMPLETED if bool(was_shown) else RESULT_CANCELLED
        _end_session()
        ad_closed.emit(request_id, result)


func _on_rewarded_error(_reason: String, request_id: String) -> void:
        if not _session_valid(request_id, AD_KIND_REWARDED):
                return
        # ошибка SDK текущего показа: без награды, сессия закрывается,
        # интерфейс доступен
        _end_session()
        ad_closed.emit(request_id, RESULT_ERROR)


func _on_interstitial_error(_reason: String, request_id: String) -> void:
        if not _session_valid(request_id, AD_KIND_INTERSTITIAL):
                return
        _end_session()
        ad_closed.emit(request_id, RESULT_ERROR)


# ---------------------------------------------------------------- сессия показа

## Активна ли рекламная сессия (для тестов и диагностики).
func is_session_active() -> bool:
        return _session_active


func _begin_session() -> void:
        _session_active = true
        var tree := Engine.get_main_loop() as SceneTree
        if tree == null:
                return
        _overlay_tree = tree
        _pause_prev = tree.paused
        # игровой ввод заблокирован на время рекламы: пауза сцены
        # (GameState продолжит работать — PROCESS_MODE_ALWAYS) + STOP-слой
        tree.paused = true
        var overlay := YandexAdOverlay.new()
        overlay.name = "YandexAdOverlay"
        tree.root.add_child(overlay)
        _overlay = overlay
        # звук приглушается на время рекламы
        var bus := AudioServer.get_bus_index("Master")
        _mute_prev = AudioServer.is_bus_mute(bus)
        AudioServer.set_bus_mute(bus, true)
        # разметка геймплея: показ рекламы останавливает игровой процесс
        sdk.gameplay_stop()


func _end_session() -> void:
        if not _session_active:
                # повторный/поздний callback сессии не закрывает чужую
                return
        # идентичность снимается ПЕРВОЙ (этап 11.1): повторный callback
        # того же показа уже не пройдёт _session_valid и не сможет
        # повторно завершить сессию или повторить побочные эффекты
        _active_request_id = ""
        _active_ad_kind = ""
        _session_active = false
        var bus := AudioServer.get_bus_index("Master")
        AudioServer.set_bus_mute(bus, _mute_prev)
        if _overlay_tree != null:
                _overlay_tree.paused = _pause_prev
                if _overlay != null and is_instance_valid(_overlay):
                        _overlay.queue_free()
        _overlay = null
        _overlay_tree = null
        # разметка геймплея: показ завершён — игровой процесс возобновлён
        sdk.gameplay_start()
