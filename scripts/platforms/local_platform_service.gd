class_name LocalPlatformService
extends PlatformService
## Локальное хранилище: файлы в user:// (на десктопе — папка приложения,
## в браузере — IndexedDB, на Android — внутреннее хранилище приложения).
## Это РАБОЧАЯ реализация, не заглушка.

var base_dir: String = "user://saves"


func _init(p_platform_id: String = "local") -> void:
        platform_id = p_platform_id


func initialize() -> bool:
        if DirAccess.dir_exists_absolute(base_dir):
                return true
        return DirAccess.make_dir_recursive_absolute(base_dir) == OK


func _path(file_name: String) -> String:
        return base_dir + "/" + file_name


func write_save_file(file_name: String, text: String) -> bool:
        var fa := FileAccess.open(_path(file_name), FileAccess.WRITE)
        if fa == null:
                push_error("LocalPlatform: не удалось открыть на запись: " + _path(file_name))
                return false
        fa.store_string(text)
        fa.close()
        return true


func read_save_file(file_name: String) -> String:
        if not save_file_exists(file_name):
                return ""
        var fa := FileAccess.open(_path(file_name), FileAccess.READ)
        if fa == null:
                return ""
        var text := fa.get_as_text()
        fa.close()
        return text


func save_file_exists(file_name: String) -> bool:
        return FileAccess.file_exists(_path(file_name))


func delete_save_file(file_name: String) -> bool:
        if not save_file_exists(file_name):
                return true
        return DirAccess.remove_absolute(_path(file_name)) == OK


func copy_save_file(from_name: String, to_name: String) -> bool:
        return DirAccess.copy_absolute(_path(from_name), _path(to_name)) == OK


func rename_save_file(from_name: String, to_name: String) -> bool:
        return DirAccess.rename_absolute(_path(from_name), _path(to_name)) == OK


func create_save_subdir(name: String) -> bool:
        return DirAccess.make_dir_recursive_absolute(base_dir + "/" + name) == OK


func copy_save_file_to(file_name: String, subdir: String) -> bool:
        return DirAccess.copy_absolute(_path(file_name), base_dir + "/" + subdir + "/" + file_name) == OK


func save_subdir_path(name: String) -> String:
        return base_dir + "/" + name


func get_server_time() -> float:
        return Time.get_unix_time_from_system()
