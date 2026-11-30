class_name YandexPlatformService
extends PlatformService
## Яндекс Игры — ЗАГЛУШКА БУДУЩЕГО ЭТАПА, НЕ ПОДКЛЮЧЕНА.
##
## Реальная интеграция потребует (отдельный этап):
##   - подключение Yandex Games SDK через JavaScriptBridge;
##   - облако сохранений игрока (player.getData/setData);
##   - серверное время SDK, реклама и платежи по правилам площадки.
##
## Класс сознательно не имитирует работу: методы сообщают, что
## интеграция не выполнена, и возвращают «нет данных». Пока веб-сборка
## игры использует LocalPlatformService (IndexedDB) — это честно работает.
## Как только SDK будет подключён, PlatformFactory начнёт возвращать
## этот сервис на web-платформе.


func _init() -> void:
        platform_id = "yandex_future"


func initialize() -> bool:
        push_warning("YandexPlatformService: SDK Яндекс Игр не подключён (будущий этап).")
        return false


func write_save_file(_file_name: String, _text: String) -> bool:
        _not_integrated()
        return false


func read_save_file(_file_name: String) -> String:
        _not_integrated()
        return ""


func save_file_exists(_file_name: String) -> bool:
        return false


func delete_save_file(_file_name: String) -> bool:
        _not_integrated()
        return false


func copy_save_file(_from_name: String, _to_name: String) -> bool:
        _not_integrated()
        return false


func rename_save_file(_from_name: String, _to_name: String) -> bool:
        _not_integrated()
        return false


func create_save_subdir(_name: String) -> bool:
        _not_integrated()
        return false


func copy_save_file_to(_file_name: String, _subdir: String) -> bool:
        _not_integrated()
        return false


func save_subdir_path(_name: String) -> String:
        return ""


func get_server_time() -> float:
        # 0.0 = «нет данных»: вызывающий код откатывается на системное время.
        return 0.0


func _not_integrated() -> void:
        push_warning("YandexPlatformService: метод не реализован, интеграция SDK — будущий этап.")
