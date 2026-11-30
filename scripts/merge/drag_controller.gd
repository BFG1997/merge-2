class_name DragController
extends RefCounted
## Логика перетаскивания предмета, отделённая от отрисовки.
##
## Ключевой инвариант: модель поля НЕ меняется, пока идёт перетаскивание.
## Предмет остаётся в исходной клетке, «летающий» предмет — чисто визуальный.
## Поэтому отмена (палец снят, потеря фокуса, отпускание вне поля) физически
## не может потерять или задублировать предмет.
##
## После слияния затронутые клетки кратковременно блокируются от повторных
## действий (merge_lock_msec).

signal drag_started(cell_index: int, item: ItemInstance)
signal drag_hover_changed(cell_index: int, mode: int)
signal drag_ended(result: Dictionary)

const MODE_NONE := 0
const MODE_FREE := 1
const MODE_MERGE := 2
const MODE_BLOCK := 3

const MOVE_LOCK_MSEC := 200.0
const MERGE_LOCK_MSEC := 350.0

var board: BoardModel
var registry: DataRegistry

var _active := false
var _from_index := -1
var _hover_index := -1
var _item: ItemInstance = null
var _locks: Dictionary = {}


func _init(p_board: BoardModel, p_registry: DataRegistry) -> void:
	board = p_board
	registry = p_registry


func is_active() -> bool:
	return _active


func get_source_index() -> int:
	return _from_index


func get_hover_index() -> int:
	return _hover_index


func get_item() -> ItemInstance:
	return _item


## Начать перетаскивание. Отказ, если уже идёт, клетка заблокирована,
## пуста или содержит генератор (генератор нельзя захватить).
func begin(cell_index: int) -> bool:
	if _active:
		return false
	if not board.is_index_valid(cell_index):
		return false
	if _is_locked(cell_index):
		return false
	var item := board.get_item(cell_index)
	if item == null:
		return false
	_active = true
	_from_index = cell_index
	_hover_index = cell_index
	_item = item
	drag_started.emit(cell_index, item)
	drag_hover_changed.emit(_hover_index, MODE_NONE)
	return true


## Обновить клетку под пальцем (index = -1 означает «вне поля»).
func update_hover(cell_index: int) -> void:
	if not _active:
		return
	_hover_index = cell_index if board.is_index_valid(cell_index) else -1
	drag_hover_changed.emit(_hover_index, hover_mode())


## Режим для логики отпускания над текущей клеткой.
func hover_mode() -> int:
	if not _active:
		return MODE_NONE
	if _hover_index < 0 or _hover_index == _from_index:
		return MODE_NONE
	var hover_item := board.get_item(_hover_index)
	if hover_item == null:
		return MODE_FREE
	if MergeService.can_merge_items(_item, hover_item, registry):
		return MODE_MERGE
	return MODE_BLOCK


## Режим подсветки для произвольной клетки (для отрисовки).
func cell_mode(index: int) -> int:
	if not _active:
		return MergeCellView.Highlight.NONE
	if index == _from_index:
		return MergeCellView.Highlight.ORIGIN
	var cell := board.get_cell(index)
	if cell == null:
		return MergeCellView.Highlight.NONE
	if cell.kind == BoardCell.Kind.GENERATOR:
		return MergeCellView.Highlight.BLOCK
	var it := cell.item
	if it == null:
		return MergeCellView.Highlight.FREE_SOFT
	if MergeService.can_merge_items(_item, it, registry):
		if index == _hover_index:
			return MergeCellView.Highlight.MERGE_STRONG
		return MergeCellView.Highlight.MERGE_SOFT
	if index == _hover_index:
		return MergeCellView.Highlight.BLOCK
	return MergeCellView.Highlight.NONE


## Отпускание: перемещение, слияние или возврат в исходную клетку.
## Возвращает {action: "none"|"moved"|"merged"|"returned", from_index, to_index, ...}.
func end() -> Dictionary:
	if not _active:
		return {"action": "none", "from_index": -1, "to_index": -1, "item": null}
	var from := _from_index
	var target := _hover_index
	var mode := hover_mode()
	var item := _item
	# сессию завершаем ДО мутаций — повторный вход невозможен
	_active = false
	_item = null
	_hover_index = -1
	_from_index = -1
	var result := {"action": "returned", "from_index": from, "to_index": target, "item": item}
	match mode:
		MODE_FREE:
			if board.move_item(from, target):
				result.action = "moved"
				_lock_cell(from, MOVE_LOCK_MSEC)
				_lock_cell(target, MOVE_LOCK_MSEC)
		MODE_MERGE:
			var mr := MergeService.merge(board, registry, from, target)
			if mr.ok:
				result.action = "merged"
				result.merge = mr
				_lock_cell(from, MERGE_LOCK_MSEC)
				_lock_cell(target, MERGE_LOCK_MSEC)
	drag_ended.emit(result)
	return result


## Безопасная отмена: модель не менялась, предмет остаётся в исходной клетке.
func cancel() -> Dictionary:
	if not _active:
		return {"action": "none", "from_index": -1, "to_index": -1, "item": null}
	var from := _from_index
	var item := _item
	_active = false
	_item = null
	_hover_index = -1
	_from_index = -1
	var result := {"action": "canceled", "from_index": from, "to_index": -1, "item": item}
	drag_ended.emit(result)
	return result


func _lock_cell(index: int, duration_msec: float) -> void:
	if not board.is_index_valid(index):
		return
	_locks[index] = float(Time.get_ticks_msec()) + duration_msec


func _is_locked(index: int) -> bool:
	if not _locks.has(index):
		return false
	return float(Time.get_ticks_msec()) < float(_locks[index])
