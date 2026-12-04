class_name PlatformFactory
extends RefCounted
## Централизованный выбор платформенного сервиса и production-провайдеров
## рекламы/облака по текущему окружению (этап 11).
##
## Production-выбор (предсказуемый, без mock):
##  - Windows/Linux (разработка): LocalPlatformService + NullAdsProvider
##    + NullCloudSaveProvider;
##  - Android (до следующего этапа): локальная платформа + Null-провайдеры;
##  - Web внутри Яндекс Игр: YandexPlatformService + YandexAdsProvider +
##    YandexCloudSaveProvider (честные статусы, пока SDK не готов);
##  - Web вне Яндекс Игр / недоступный SDK: те же Yandex-классы честно
##    сообщают unavailable — локальные сохранения работают, реклама и
##    облако недоступны (без ложного успеха и без mock).
##
## Mock-провайдеры (MockAdsProvider/MockCloudSaveProvider) создаются
## ТОЛЬКО в автотестах и явно изолированных demo-сценариях через
## GameState.set_ads_provider()/set_cloud_provider() — фабрика их никогда
## не возвращает, поэтому mock не попадает в production Web-экспорт.


static func create_default() -> PlatformService:
        if OS.has_feature("android"):
                return AndroidPlatformService.new()
        if OS.has_feature("web"):
                return YandexPlatformService.new()
        return LocalPlatformService.new("local")


## Production-провайдер рекламы по факту платформы.
static func create_ads_provider(platform: PlatformService) -> AdsProvider:
        if platform is YandexPlatformService:
                return YandexAdsProvider.new((platform as YandexPlatformService).sdk)
        return NullAdsProvider.new()


## Production-провайдер облачных сохранений по факту платформы.
static func create_cloud_provider(platform: PlatformService) -> CloudSaveProvider:
        if platform is YandexPlatformService:
                return YandexCloudSaveProvider.new((platform as YandexPlatformService).sdk)
        return NullCloudSaveProvider.new()
