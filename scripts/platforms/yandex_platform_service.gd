class_name YandexPlatformService
extends LocalPlatformService
## Яндекс Игры — РЕАЛЬНАЯ платформенная интеграция (этап 11).
##
## Локальные сохранения остаются ОСНОВНЫМИ и работают точно так же, как
## на других платформах: файлы user:// (в браузере — IndexedDB) и
## штатные правила безопасной записи SaveService
## serialize -> temp -> validate temp -> main to backup -> temp to main
## -> delete temp; восстановление main -> backup -> temp. Для этого класс
## наследует РАБОЧУЮ реализацию LocalPlatformService и НЕ переопределяет
## файловые операции (никакого второго, конкурирующего формата сохранения
## нет; JavaScript localStorage как игровой профиль не используется).
##
## Поверх локальных файлов класс добавляет:
##  - YandexSdk: однократная загрузка/инициализация SDK Яндекс Игр
##    (not_started/loading/ready/unavailable/error, таймаут, честный
##    fallback при недоступном SDK — игра продолжает работать локально);
##  - серверное время площадки ysdk.serverTime() (этап 11): возвращается
##    в секундах, пока SDK не готов — 0.0 («нет данных»: GameState._now
##    откатывается на системное время, поведение этапа 8 сохранено);
##  - notify_game_ready(): ysdk.features.LoadingAPI?.ready() — вызывается,
##    когда игрок может приступать к игре (MainUI готов, экранов загрузки
##    нет; требование площадки 1.19.2);
##  - gameplay_start()/gameplay_stop(): разметка геймплея (реклама
##    останавливает геймплей — YandexAdsProvider, возобновление — после).
##
## Провайдеры рекламы/облака (YandexAdsProvider/YandexCloudSaveProvider)
## создаются PlatformFactory.create_ads_provider()/create_cloud_provider()
## по факту платформы — GameState/UI не знает деталей SDK и не обращается
## к JavaScriptBridge (правило этапа 11).
##
## Если SDK не загрузился (запуск вне Яндекс Игр, нет сети) — сервис
## честно сообщает unavailable: реклама и облачная синхронизация
## недоступны, никаких имитаций и ложных успехов, локальная игра полна.


func _init() -> void:
        platform_id = "yandex"
        sdk = YandexSdk.new()


## SDK Яндекс Игр (жизненный цикл: not_started/loading/ready/unavailable/
## error). GameState подключает YandexAdsProvider/YandexCloudSaveProvider
## к этому sdk; UI читает состояние через GameState.get_ads_status()/
## get_cloud_status() (без обращения к sdk напрямую).
var sdk: YandexSdk


func initialize() -> bool:
        # локальные файлы user:// работают в браузере через IndexedDB
        var files_ok := super.initialize()
        # SDK инициализируется неблокирующе: игра не зависает на экране
        # загрузки; при недоступном SDK — честный fallback (unavailable)
        sdk.initialize()
        return files_ok


## Серверное время площадки (секунды). SDK не готов — 0.0: вызывающий
## код обязан откатиться на системное время (контракт PlatformService).
func get_server_time() -> float:
        var t := sdk.server_time()
        if t <= 0.0:
                return 0.0
        return t


## Игра готова к взаимодействию (вызывает GameState.game_ready() из
## MainUI, когда UI построен и экранов загрузки нет).
func notify_game_ready() -> void:
        sdk.loading_ready()


## Игровой процесс возобновился (после рекламы/паузы платформы).
func gameplay_resume() -> void:
        sdk.gameplay_start()


## Игровой процесс остановлен (реклама, пауза платформы).
func gameplay_pause() -> void:
        sdk.gameplay_stop()


## Строка состояния SDK для диагностики (UI показывает только
## локализованные статусы, без технических деталей).
func sdk_state() -> String:
        return sdk.state
