class_name PlatformService
extends RefCounted
## Базовый интерфейс платформенного слоя. Игровой код не знает, где хранятся
## файлы и откуда берётся время. Конкретные площадки реализуют наследники:
##   LocalPlatformService     — локальные файлы (user://), рабочая реализация;
##   AndroidPlatformService   — Android/RuStore (сохранения работают, SDK — будущее);
##   YandexPlatformService    — Яндекс Игры, SDK НЕ подключён (будущий этап).
##
## Методы ниже — «виртуальные»: база возвращает нейтральные значения,
## наследники переопределяют нужное.

## Идентификатор платформы для блока meta.last_platform.
var platform_id: String = "none"


func initialize() -> bool:
        return true


## --- Сохранения (текстовые файлы в хранилище платформы) ---

func write_save_file(_file_name: String, _text: String) -> bool:
        return false


func read_save_file(_file_name: String) -> String:
        return ""


func save_file_exists(_file_name: String) -> bool:
        return false


func delete_save_file(_file_name: String) -> bool:
        return false


func copy_save_file(_from_name: String, _to_name: String) -> bool:
        return false


func rename_save_file(_from_name: String, _to_name: String) -> bool:
        return false


## --- Карантин повреждённых сохранений (этап 2) ---

## Создать подкаталог внутри каталога сохранений (например
## user://saves/corrupted_<timestamp>). false — не удалось.
func create_save_subdir(_name: String) -> bool:
        return false


## Скопировать файл сохранения в подкаталог (оригинал не удаляется).
func copy_save_file_to(_file_name: String, _subdir: String) -> bool:
        return false


## Полный путь подкаталога (для логов/тестов).
func save_subdir_path(_name: String) -> String:
        return ""


## --- Время ---
## Серверное время площадки, unix float. 0.0 — «нет данных»,
## вызывающий код обязан откатиться на системное время.
func get_server_time() -> float:
        return 0.0
