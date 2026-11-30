class_name AndroidPlatformService
extends LocalPlatformService
## Android (публикация в RuStore).
##
## Сохранения: РАБОТАЮТ сейчас — user:// на Android это внутреннее
## хранилище приложения (файлы удаляются вместе с приложением, не требуют
## разрешений).
##
## Будущее (НЕ подключено, подключается на этапе интеграции RuStore):
##   - RuStore SDK: платежи и каталог;
##   - RuStore review/обновления;
##   - серверное время RuStore.
## Эти возможности здесь не «притворяются работающими».


func _init() -> void:
	super("android_local")


func initialize() -> bool:
	var ok := super()
	# FUTURE(RuStore): здесь будет инициализация SDK платежей.
	return ok


func get_server_time() -> float:
	# FUTURE(RuStore): серверное время площадки. Пока системное.
	return Time.get_unix_time_from_system()
