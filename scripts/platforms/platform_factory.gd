class_name PlatformFactory
extends RefCounted
## Выбор платформенного сервиса по текущему окружению.
##
## web: сейчас возвращается LocalPlatformService (реальные сохранения в
## IndexedDB браузера). YandexPlatformService подключается на этапе
## интеграции SDK Яндекс Игр — тогда ветка ниже сменится на него.


static func create_default() -> PlatformService:
	if OS.has_feature("android"):
		return AndroidPlatformService.new()
	if OS.has_feature("web"):
		# FUTURE(Яндекс Игры): return YandexPlatformService.new()
		return LocalPlatformService.new("web_local")
	return LocalPlatformService.new("local")
