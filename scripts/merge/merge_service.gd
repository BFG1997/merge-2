class_name MergeService
extends RefCounted
## Слияние предметов. Все проверки выполняются ДО мутации поля,
## операция атомарна: удаляются два старых instance_id, создаётся один новый.


## Можно ли слить два экземпляра (одинаковый item_id, у предмета есть следующий).
static func can_merge_items(a: ItemInstance, b: ItemInstance, registry: DataRegistry) -> bool:
	if a == null or b == null:
		return false
	if a.item_id != b.item_id:
		return false
	var def := registry.get_item(a.item_id)
	if def == null or not def.mergeable:
		return false
	if not def.has_next():
		return false
	return registry.get_item(def.next_item_id) != null


## Атомарное слияние source -> target. Возвращает словарь:
## ok, error, source_index, target_index, new_item, removed, new_index.
static func merge(board: BoardModel, registry: DataRegistry, source_index: int, target_index: int) -> Dictionary:
	var result := {
		"ok": false,
		"error": "",
		"source_index": source_index,
		"target_index": target_index,
		"new_item": null,
		"removed": [],
		"new_index": -1,
	}
	var src := board.get_item(source_index)
	var dst := board.get_item(target_index)
	if src == null or dst == null:
		result.error = "no_item"
		return result
	if source_index == target_index:
		result.error = "same_cell"
		return result
	if not can_merge_items(src, dst, registry):
		result.error = "not_mergeable"
		return result
	var def := registry.get_item(src.item_id)
	if def == null or not def.has_next():
		result.error = "no_next"
		return result
	var next_def := registry.get_item(def.next_item_id)
	if next_def == null:
		result.error = "no_next_def"
		return result
	# --- все проверки пройдены: мутация ---
	var new_item := ItemInstance.new(def.next_item_id)
	var removed_a := board.remove_item(source_index)
	var removed_b := board.remove_item(target_index)
	if removed_a == null or removed_b == null:
		push_error("MergeService: неожиданное состояние поля при слиянии")
		return result
	if not board.place_item(new_item, target_index):
		push_error("MergeService: не удалось разместить результат слияния")
		return result
	result.ok = true
	result.new_item = new_item
	result.removed = [removed_a, removed_b]
	result.new_index = target_index
	board.items_merged.emit(source_index, target_index, new_item)
	return result
