class_name SceneRouter
extends RefCounted
## Маршрутизация сцен. Пока единственная сцена — главная; класс нужен,
## чтобы следующие этапы (комната, склад, меню) не трогали UI напрямую.

const MAIN_SCENE := "res://scenes/main/main.tscn"

var _tree: SceneTree
var current_scene_path: String = ""


func _init(tree: SceneTree) -> void:
	_tree = tree
	if tree != null and tree.current_scene != null:
		current_scene_path = tree.current_scene.scene_file_path


func go_to_main() -> bool:
	return change_scene(MAIN_SCENE)


func change_scene(path: String) -> bool:
	if _tree == null:
		push_error("SceneRouter: SceneTree недоступен")
		return false
	if not ResourceLoader.exists(path):
		push_error("SceneRouter: сцена не найдена: " + path)
		return false
	var err := _tree.change_scene_to_file(path)
	if err == OK:
		current_scene_path = path
		return true
	push_error("SceneRouter: не удалось сменить сцену: " + path)
	return false
