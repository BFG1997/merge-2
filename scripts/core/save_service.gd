class_name SaveService
extends RefCounted
## Сохранения. Формат — JSON с корневыми блоками (meta, player, board, ...).
## Безопасная запись: сериализация -> temp -> проверка чтением ->
## backup из main -> замена main -> удаление temp.
## Загрузка (этап 2): main -> backup -> temp. temp используется ТОЛЬКО
## если main и backup не загрузились; после успешного восстановления
## новый main создаётся копией temp (сам temp не удаляется).
## Если нечитаемы все три копии — перед созданием нового профиля
## повреждённые файлы копируются в карантин (corrupted_<timestamp>),
## оригиналы не перезаписываются автоматически.
## Игровой UI не пишет файлы напрямую — только через этот сервис.

signal saved(revision: int)
signal save_failed(reason: String)

const FILE_MAIN := "profile_main.json"
const FILE_BACKUP := "profile_backup.json"
const FILE_TEMP := "profile_temp.json"
## Максимальная поддерживаемая схема сохранения (этап 9: схема 8).
const SCHEMA_VERSION_MAX := 8

var platform: PlatformService


func _init(p_platform: PlatformService) -> void:
        platform = p_platform


func save_game(data: Dictionary) -> bool:
        if not (data.get("meta") is Dictionary):
                push_error("SaveService: нет блока meta")
                return false
        var meta: Dictionary = data["meta"]
        meta["last_write_id"] = UuidUtil.generate()
        meta["updated_at"] = Time.get_datetime_string_from_system(true)
        var text := JSON.stringify(data, "\t")
        # 1. запись во временный файл
        if not platform.write_save_file(FILE_TEMP, text):
                _fail("write_temp_failed")
                return false
        # 2. проверка чтением временного файла
        var check_text := platform.read_save_file(FILE_TEMP)
        var parsed: Variant = JSON.parse_string(check_text)
        if not (parsed is Dictionary) or not ((parsed as Dictionary).get("meta") is Dictionary):
                platform.delete_save_file(FILE_TEMP)
                _fail("temp_verify_failed")
                return false
        # 3. предыдущая основная версия -> backup
        if platform.save_file_exists(FILE_MAIN):
                if not platform.copy_save_file(FILE_MAIN, FILE_BACKUP):
                        platform.delete_save_file(FILE_TEMP)
                        _fail("backup_copy_failed")
                        return false
        # 4. temp -> main
        if not platform.rename_save_file(FILE_TEMP, FILE_MAIN):
                # запасной путь: копия + удаление
                if not (platform.copy_save_file(FILE_TEMP, FILE_MAIN) and platform.delete_save_file(FILE_TEMP)):
                        platform.delete_save_file(FILE_TEMP)
                        _fail("promote_failed")
                        return false
        # 5. страховка: temp не должен остаться
        platform.delete_save_file(FILE_TEMP)
        saved.emit(int(meta.get("revision", 0)))
        return true


## Загрузка (совместимость первого этапа): main, при повреждении — backup
## (с самовосстановлением main). Пробы temp в ЭТОМ методе нет — полный
## порядок main -> backup -> temp реализован в GameState.load_game().
## Возвращает {} если читаемого сохранения нет.
func load_game() -> Dictionary:
        var main: Dictionary = _read_validated(FILE_MAIN)
        if not main.is_empty():
                return main
        var backup: Dictionary = _read_validated(FILE_BACKUP)
        if not backup.is_empty():
                push_warning("SaveService: основной файл повреждён, загружен backup")
                restore_main_from_backup()
                return backup
        return {}


## Прямое чтение backup (когда main парсится, но не применяется).
func load_backup() -> Dictionary:
        return _read_validated(FILE_BACKUP)


## Гранулярное чтение копий для полного порядка восстановления
## (main -> backup -> temp) в GameState.
func read_main() -> Dictionary:
        return _read_validated(FILE_MAIN)


func read_backup() -> Dictionary:
        return _read_validated(FILE_BACKUP)


func read_temp() -> Dictionary:
        return _read_validated(FILE_TEMP)


## Самовосстановление main из backup (backup при этом остаётся).
func restore_main_from_backup() -> bool:
        return platform.copy_save_file(FILE_BACKUP, FILE_MAIN)


## Восстановление main из temp: temp НЕ удаляется (исходник живёт до
## успешного создания новой основной копии — это и есть новая копия).
func restore_main_from_temp() -> bool:
        return platform.copy_save_file(FILE_TEMP, FILE_MAIN)


func has_any_save() -> bool:
        return platform.save_file_exists(FILE_MAIN) or platform.save_file_exists(FILE_BACKUP)


## Карантин повреждённых копий: main/backup/temp копируются в
## user://saves/corrupted_<timestamp>/ (оригиналы НЕ удаляются и не
## перезаписываются). Возвращает путь каталога карантина или ""
## (не удалось скопировать — сохранение нового профиля блокируется).
func quarantine_corrupted() -> String:
        var dir_name := "corrupted_%d" % int(Time.get_unix_time_from_system())
        if not platform.create_save_subdir(dir_name):
                push_error("SaveService: не удалось создать каталог карантина")
                return ""
        var any_file := false
        var all_copied := true
        for file_name in [FILE_MAIN, FILE_BACKUP, FILE_TEMP]:
                if platform.save_file_exists(file_name):
                        any_file = true
                        if not platform.copy_save_file_to(file_name, dir_name):
                                all_copied = false
                                push_error("SaveService: не удалось скопировать в карантин: " + file_name)
        if not any_file or not all_copied:
                return ""
        return platform.save_subdir_path(dir_name)


## Полная очистка (кнопка «Сбросить прогресс»).
func reset_all() -> void:
        platform.delete_save_file(FILE_MAIN)
        platform.delete_save_file(FILE_BACKUP)
        platform.delete_save_file(FILE_TEMP)


func _read_validated(file_name: String) -> Dictionary:
        if not platform.save_file_exists(file_name):
                return {}
        var text := platform.read_save_file(file_name)
        if text == "":
                return {}
        var data: Variant = JSON.parse_string(text)
        if not (data is Dictionary):
                return {}
        var d: Dictionary = data
        if not (d.get("meta") is Dictionary):
                return {}
        var meta: Dictionary = d["meta"]
        # ВАЖНО: JSON.parse_string возвращает числа как float, поэтому
        # проверяем числовой тип, а не int, и конвертируем через int().
        var sv: Variant = meta.get("schema_version")
        if not (sv is float or sv is int):
                return {}
        var schema_version := int(sv)
        if schema_version < 1 or schema_version > SCHEMA_VERSION_MAX:
                return {}
        if not (d.get("player") is Dictionary) or not (d.get("board") is Array):
                return {}
        return d


func _fail(reason: String) -> void:
        push_error("SaveService: ошибка сохранения: " + reason)
        save_failed.emit(reason)
