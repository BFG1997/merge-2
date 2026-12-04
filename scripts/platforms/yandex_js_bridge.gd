class_name YandexJsBridge
extends RefCounted
## Тонкий мост Godot -> JavaScript для Яндекс Игр (этап 11).
##
## ЕДИНСТВЕННЫЙ файл проекта, которому разрешено обращаться к
## JavaScriptBridge (правило этапа 11: игровой код и UI не используют
## JS-мост напрямую). Все вызовы SDK идут через методы этого класса:
##   YandexSdk            — загрузка скрипта /sdk.js, YaGames.init(),
##                          LoadingAPI.ready()/GameplayAPI.start()/stop(),
##                          serverTime();
##   YandexAdsProvider    — adv.showRewardedVideo / adv.showFullscreenAdv;
##   YandexCloudSaveProvider — getPlayer, getData/setData (один выделенный
##                          ключ — полная JSON-запись профиля).
##
## Вне Web-сборки (Windows/Linux/Android/редактор) каждый метод безопасно
## возвращает нейтральный результат: is_web() == false, обратные вызовы
## не вызываются (YandexSdk по is_web() сразу переходит в unavailable).
##
## Названия SDK-методов и событий соответствуют официальной документации
## Яндекс Игр (SDK v2, yandex.ru/dev/games/doc):
##   <script src="/sdk.js"> (сервер Яндекса) или
##       https://sdk.games.s3.yandex.net/sdk.js (свой домен);
##   YaGames.init() -> Promise<ysdk>;
##   ysdk.adv.showRewardedVideo({callbacks:{onOpen,onRewarded,
##       onClose(wasShown),onError}});
##   ysdk.adv.showFullscreenAdv({callbacks:{onOpen,onClose(wasShown),
##       onError}});
##   ysdk.getPlayer() -> Promise<player>; player.isAuthorized();
##   player.getData([keys]) -> Promise<object>;
##   player.setData(data, flush) -> Promise<void> (лимит 200 КБ);
##   ysdk.features.LoadingAPI?.ready();
##   ysdk.features.GameplayAPI?.start()/.stop();
##   ysdk.serverTime() -> unix-время в МИЛЛИСЕКУНДАХ.
##
## Тестовая подмена: автотесты этапа 11 используют наследника с той же
## поверхностью методов (FakeYandexJsBridge в tests/test_stage11.gd),
## проверяя РЕАЛЬНУЮ логику YandexSdk/YandexAdsProvider/
## YandexCloudSaveProvider на границе платформенного адаптера — без
## изменения самих провайдеров.

## URL SDK на сервере Яндекса (рекомендованный относительный путь).
const SDK_URL_RELATIVE := "/sdk.js"
## URL SDK для размещения на собственном домене.
const SDK_URL_ABSOLUTE := "https://sdk.games.s3.yandex.net/sdk.js"


## Работает ли игра в Web-сборке (единственное окружение SDK).
func is_web() -> bool:
        return OS.has_feature("web")


# ---------------------------------------------------------------- SDK

## Динамическая загрузка скрипта SDK (документация: «Динамическая
## загрузка — позволяет программно контролировать процесс подключения
## и обрабатывать события загрузки»). Ровно один из двух callbacks:
## on_loaded() или on_error(reason: String).
func load_script(url: String, on_loaded: Callable, on_error: Callable) -> void:
        if not is_web():
                on_error.call("not_web")
                return
        var doc: Variant = JavaScriptBridge.get_interface("document")
        if doc == null:
                on_error.call("no_document")
                return
        var script: Variant = doc.createElement("script")
        if script == null:
                on_error.call("no_script_element")
                return
        script.src = url
        script.async = true
        var load_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_loaded.call())
        var err_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_error.call("script_error"))
        script.onload = load_cb
        script.onerror = err_cb
        var head: Variant = doc.getElementsByTagName("head")[0]
        if head == null:
                on_error.call("no_head")
                return
        head.appendChild(script)


## YaGames.init() -> Promise<ysdk>. Ровно один из двух callbacks:
## on_ready(ysdk: Variant) или on_fail(reason: String).
func init_sdk(on_ready: Callable, on_fail: Callable) -> void:
        if not is_web():
                on_fail.call("not_web")
                return
        var ya: Variant = JavaScriptBridge.get_interface("YaGames")
        if ya == null:
                on_fail.call("no_yagames")
                return
        var promise: Variant = ya.init()
        if promise == null:
                on_fail.call("no_init_promise")
                return
        var ok_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                var value: Variant = args[0] if args.size() > 0 else null
                                on_ready.call(value))
        var fail_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_fail.call("init_failed"))
        promise.then(ok_cb, fail_cb)


# ---------------------------------------------------------------- реклама

## ysdk.adv.showRewardedVideo({callbacks:{onOpen,onRewarded,onClose,
## onError}}). cbs — словарь Callable: {on_open, on_rewarded, on_close
## (аргумент was_shown: bool), on_error (аргумент reason: String)}.
func adv_show_rewarded(ysdk: Variant, cbs: Dictionary) -> void:
        if not is_web():
                return
        var adv: Variant = ysdk.adv
        if adv == null:
                _call_error(cbs, "no_adv")
                return
        var callbacks: Variant = JavaScriptBridge.create_object("Object")
        if callbacks == null:
                _call_error(cbs, "no_callbacks_object")
                return
        callbacks.onOpen = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: _call(cbs, "on_open"))
        callbacks.onRewarded = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: _call(cbs, "on_rewarded"))
        callbacks.onClose = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                var was_shown: bool = bool(args[0]) if args.size() > 0 else false
                                _call1(cbs, "on_close", was_shown))
        callbacks.onError = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                _call1(cbs, "on_error", _error_text(args)))
        var arg: Variant = JavaScriptBridge.create_object("Object")
        arg.callbacks = callbacks
        adv.showRewardedVideo(arg)


## ysdk.adv.showFullscreenAdv({callbacks:{onOpen,onClose,onError}}).
func adv_show_interstitial(ysdk: Variant, cbs: Dictionary) -> void:
        if not is_web():
                return
        var adv: Variant = ysdk.adv
        if adv == null:
                _call_error(cbs, "no_adv")
                return
        var callbacks: Variant = JavaScriptBridge.create_object("Object")
        if callbacks == null:
                _call_error(cbs, "no_callbacks_object")
                return
        callbacks.onOpen = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: _call(cbs, "on_open"))
        callbacks.onClose = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                var was_shown: bool = bool(args[0]) if args.size() > 0 else false
                                _call1(cbs, "on_close", was_shown))
        callbacks.onError = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                _call1(cbs, "on_error", _error_text(args)))
        var arg: Variant = JavaScriptBridge.create_object("Object")
        arg.callbacks = callbacks
        adv.showFullscreenAdv(arg)


# ---------------------------------------------------------------- игрок

## ysdk.getPlayer() -> Promise<player>. Ровно один callback:
## on_ok(player: Variant) или on_fail(reason: String). Авторизацию НЕ
## запрашиваем автоматически (правило этапа 11): авторизованность
## проверяется отдельно через player_is_authorized().
func player_get(ysdk: Variant, on_ok: Callable, on_fail: Callable) -> void:
        if not is_web():
                on_fail.call("not_web")
                return
        var promise: Variant = ysdk.getPlayer()
        if promise == null:
                on_fail.call("no_player_promise")
                return
        var ok_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                var value: Variant = args[0] if args.size() > 0 else null
                                on_ok.call(value))
        var fail_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_fail.call("player_failed"))
        promise.then(ok_cb, fail_cb)


## player.isAuthorized() — синхронная проверка авторизации игрока.
func player_is_authorized(player: Variant) -> bool:
        if player == null or not is_web():
                return false
        var result: Variant = player.isAuthorized()
        return bool(result)


## player.getData([key]) -> Promise<object>. Возвращает СЫРОЕ значение
## ключа (строка) через on_ok(value: String); пусто/нет ключа — "".
## Профиль хранится одним выделенным ключом (правило этапа 11).
func player_get_data(player: Variant, key: String,
                on_ok: Callable, on_fail: Callable) -> void:
        if not is_web():
                on_fail.call("not_web")
                return
        var keys: Variant = JavaScriptBridge.create_object("Array")
        if keys == null:
                on_fail.call("no_keys_object")
                return
        keys.push(key)
        var promise: Variant = player.getData(keys)
        if promise == null:
                on_fail.call("no_get_promise")
                return
        var ok_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(args: Array) -> void:
                                var text := _json_stringify(args[0] if args.size() > 0 else null)
                                var value := ""
                                if text != "":
                                        var parsed: Variant = JSON.parse_string(text)
                                        if parsed is Dictionary:
                                                value = String((parsed as Dictionary).get(key, ""))
                                on_ok.call(value))
        var fail_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_fail.call("network_error"))
        promise.then(ok_cb, fail_cb)


## player.setData({key: value}, true) -> Promise<void>. flush=true —
## немедленная отправка на сервер (надёжность записи профиля).
## Значение — строка JSON полного снимка.
func player_set_data(player: Variant, key: String, value: String,
                on_ok: Callable, on_fail: Callable) -> void:
        if not is_web():
                on_fail.call("not_web")
                return
        var js_json: Variant = JavaScriptBridge.get_interface("JSON")
        if js_json == null:
                on_fail.call("no_json_interface")
                return
        var data: Variant = js_json.parse(JSON.stringify({key: value}))
        if data == null:
                on_fail.call("no_data_object")
                return
        var promise: Variant = player.setData(data, true)
        if promise == null:
                on_fail.call("no_set_promise")
                return
        var ok_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_ok.call())
        var fail_cb: JavaScriptObject = JavaScriptBridge.create_callback(
                        func(_args: Array) -> void: on_fail.call("network_error"))
        promise.then(ok_cb, fail_cb)


# ---------------------------------------------------------------- прочее

## ysdk.features.LoadingAPI?.ready() — игра загрузилась и готова к
## взаимодействию (требование площадки 1.19.2). Мягкая защита от
## отсутствия features/LoadingAPI (?. в JS недоступна из GDScript).
func features_loading_ready(ysdk: Variant) -> void:
        if not is_web() or ysdk == null:
                return
        var features: Variant = ysdk.features
        if features == null:
                return
        var loading: Variant = features.LoadingAPI
        if loading == null:
                return
        loading.ready()


## ysdk.features.GameplayAPI?.start() — игрок начал/возобновил игру.
func gameplay_start(ysdk: Variant) -> void:
        if not is_web() or ysdk == null:
                return
        var features: Variant = ysdk.features
        if features == null:
                return
        var gameplay: Variant = features.GameplayAPI
        if gameplay == null:
                return
        gameplay.start()


## ysdk.features.GameplayAPI?.stop() — игровой процесс остановлен
## (открытая реклама, пауза платформы).
func gameplay_stop(ysdk: Variant) -> void:
        if not is_web() or ysdk == null:
                return
        var features: Variant = ysdk.features
        if features == null:
                return
        var gameplay: Variant = features.GameplayAPI
        if gameplay == null:
                return
        gameplay.stop()


## ysdk.serverTime() -> unix-время в МИЛЛИСЕКУНДАХ. Возвращает СЕКУНДЫ
## (формат игрового времени) или 0.0 — «нет данных» (вызывающий код
## GameState._now откатывается на системное время).
func server_time(ysdk: Variant) -> float:
        if not is_web() or ysdk == null:
                return 0.0
        var value: Variant = ysdk.serverTime()
        if not (value is float or value is int):
                return 0.0
        var ms := float(value)
        if ms <= 0.0:
                return 0.0
        return ms / 1000.0


# ---------------------------------------------------------------- внутреннее

func _call(cbs: Dictionary, name: String) -> void:
        var c: Variant = cbs.get(name)
        if c is Callable:
                (c as Callable).call()


func _call1(cbs: Dictionary, name: String, arg: Variant) -> void:
        var c: Variant = cbs.get(name)
        if c is Callable:
                (c as Callable).call(arg)


func _call_error(cbs: Dictionary, reason: String) -> void:
        _call1(cbs, "on_error", reason)


## Ошибка SDK -> компактный текст (диагностика; игроку не показывается).
func _error_text(args: Array) -> String:
        if args.is_empty():
                return "error"
        var value: Variant = args[0]
        if value is String:
                return value
        var text := _json_stringify(value)
        if text != "":
                return text
        return "error"


func _json_stringify(value: Variant) -> String:
        if value == null:
                return ""
        var js_json: Variant = JavaScriptBridge.get_interface("JSON")
        if js_json == null:
                return ""
        var text: Variant = js_json.stringify(value)
        if text is String:
                return text
        return ""
