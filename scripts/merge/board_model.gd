class_name BoardModel
extends RefCounted
## Модель merge-поля 6x8. Чистая логика без UI: все изменения валидируются,
## предмет не может оказаться в двух клетках одновременно, генератор
## закрепляется в клетке и не может быть перетащен или удалён предметом.

signal cell_changed(index: int)
signal item_added(index: int, item: ItemInstance)
signal item_removed(index: int, item: ItemInstance)
signal item_moved(from_index: int, to_index: int, item: ItemInstance)
signal items_merged(source_index: int, target_index: int, new_item: ItemInstance)
signal board_reset

const COLS: int = 6
const ROWS: int = 8
const CELL_SIZE: float = 100.0
const CELL_GAP: float = 7.0
const CELL_COUNT: int = COLS * ROWS

var cells: Array[BoardCell] = []


func _init() -> void:
        reset()


func reset() -> void:
        cells.clear()
        for i in range(CELL_COUNT):
                cells.append(BoardCell.new())
        board_reset.emit()


func is_index_valid(index: int) -> bool:
        return index >= 0 and index < CELL_COUNT


func get_cell(index: int) -> BoardCell:
        if not is_index_valid(index):
                return null
        return cells[index]


func get_item(index: int) -> ItemInstance:
        var c := get_cell(index)
        if c == null:
                return null
        return c.item


func is_empty(index: int) -> bool:
        var c := get_cell(index)
        return c != null and c.kind == BoardCell.Kind.EMPTY


## Закрепить генератор. Только в пустую клетку, один генератор на поле.
func attach_generator(index: int, generator_id: String) -> bool:
        if not is_index_valid(index) or generator_id == "":
                return false
        if cells[index].kind != BoardCell.Kind.EMPTY:
                return false
        if find_generator_index(generator_id) != -1:
                return false
        cells[index].kind = BoardCell.Kind.GENERATOR
        cells[index].generator_id = generator_id
        cell_changed.emit(index)
        return true


## Положить предмет. Отказ, если клетка занята или этот экземпляр уже на поле.
func place_item(item: ItemInstance, index: int) -> bool:
        if item == null or not is_index_valid(index):
                return false
        if cells[index].kind != BoardCell.Kind.EMPTY:
                return false
        if find_item_index_by_instance(item.instance_id) != -1:
                push_warning("BoardModel: предмет %s уже на поле" % item.instance_id)
                return false
        cells[index].kind = BoardCell.Kind.ITEM
        cells[index].item = item
        item_added.emit(index, item)
        cell_changed.emit(index)
        return true


## Убрать предмет из клетки (возвращает экземпляр или null).
func remove_item(index: int) -> ItemInstance:
        if not is_index_valid(index):
                return null
        var c := cells[index]
        if c.kind != BoardCell.Kind.ITEM or c.item == null:
                return null
        var it := c.item
        c.item = null
        c.kind = BoardCell.Kind.EMPTY
        item_removed.emit(index, it)
        cell_changed.emit(index)
        return it


## Переместить предмет (атомарно: сначала проверки, потом перенос).
func move_item(from_index: int, to_index: int) -> bool:
        if not is_index_valid(from_index) or not is_index_valid(to_index):
                return false
        if from_index == to_index:
                return false
        var from_cell := cells[from_index]
        var to_cell := cells[to_index]
        if from_cell.kind != BoardCell.Kind.ITEM or from_cell.item == null:
                return false
        if to_cell.kind != BoardCell.Kind.EMPTY:
                return false
        var it := from_cell.item
        from_cell.item = null
        from_cell.kind = BoardCell.Kind.EMPTY
        to_cell.item = it
        to_cell.kind = BoardCell.Kind.ITEM
        item_moved.emit(from_index, to_index, it)
        cell_changed.emit(from_index)
        cell_changed.emit(to_index)
        return true


func random_empty_index(rng: RandomNumberGenerator) -> int:
        var free: Array[int] = []
        for i in range(CELL_COUNT):
                if cells[i].kind == BoardCell.Kind.EMPTY:
                        free.append(i)
        if free.is_empty():
                return -1
        return free[rng.randi_range(0, free.size() - 1)]


func first_empty_index() -> int:
        for i in range(CELL_COUNT):
                if cells[i].kind == BoardCell.Kind.EMPTY:
                        return i
        return -1


func free_cell_count() -> int:
        var n := 0
        for i in range(CELL_COUNT):
                if cells[i].kind == BoardCell.Kind.EMPTY:
                        n += 1
        return n


func count_items() -> int:
        var n := 0
        for i in range(CELL_COUNT):
                if cells[i].kind == BoardCell.Kind.ITEM:
                        n += 1
        return n


func count_items_of(item_id: String) -> int:
        var n := 0
        for i in range(CELL_COUNT):
                var c := cells[i]
                if c.kind == BoardCell.Kind.ITEM and c.item != null and c.item.item_id == item_id:
                        n += 1
        return n


func find_first_item_index(item_id: String) -> int:
        for i in range(CELL_COUNT):
                var c := cells[i]
                if c.kind == BoardCell.Kind.ITEM and c.item != null and c.item.item_id == item_id:
                        return i
        return -1


func find_first_item_index_after(item_id: String, from_index: int) -> int:
        for i in range(from_index, CELL_COUNT):
                var c := cells[i]
                if c.kind == BoardCell.Kind.ITEM and c.item != null and c.item.item_id == item_id:
                        return i
        return -1


func find_item_index_by_instance(instance_id: String) -> int:
        for i in range(CELL_COUNT):
                var c := cells[i]
                if c.kind == BoardCell.Kind.ITEM and c.item != null and c.item.instance_id == instance_id:
                        return i
        return -1


func find_generator_index(generator_id: String) -> int:
        for i in range(CELL_COUNT):
                var c := cells[i]
                if c.kind == BoardCell.Kind.GENERATOR and c.generator_id == generator_id:
                        return i
        return -1


## Сериализация: ровно CELL_COUNT записей.
func to_dict() -> Array:
        var out: Array = []
        for i in range(CELL_COUNT):
                var c := cells[i]
                match c.kind:
                        BoardCell.Kind.ITEM:
                                out.push_back({"kind": "item", "item": c.item.to_dict()})
                        BoardCell.Kind.GENERATOR:
                                out.push_back({"kind": "generator", "generator_id": c.generator_id})
                        _:
                                out.push_back({"kind": "empty"})
        return out


## Загрузка. Возвращает false, если данные невалидны (вызывающий код
## решает, что делать — обычно откат к backup, затем к temp).
## При переданном DataRegistry каждый item_id проверяется по реестру:
## неизвестный предмет делает версию сохранения недействительной;
## если запись несёт chain/level — они обязаны совпадать с реестром;
## неизвестный генератор также отклоняется.
func apply_dict(arr: Array, registry: DataRegistry = null) -> bool:
        reset()
        if arr.size() != CELL_COUNT:
                push_warning("BoardModel: неверный размер поля в сохранении: %d" % arr.size())
                return false
        for i in range(arr.size()):
                var e: Variant = arr[i]
                if not (e is Dictionary):
                        return false
                var entry: Dictionary = e
                var kind := String(entry.get("kind", "empty"))
                match kind:
                        "item":
                                var item_data: Variant = entry.get("item")
                                if not (item_data is Dictionary):
                                        return false
                                var it := ItemInstance.from_dict(item_data)
                                if it.item_id == "" or it.instance_id == "":
                                        return false
                                if find_item_index_by_instance(it.instance_id) != -1:
                                        return false
                                if registry != null:
                                        var def := registry.get_item(it.item_id)
                                        if def == null:
                                                push_warning("BoardModel: неизвестный предмет в сохранении: " + it.item_id)
                                                return false
                                        # цепочка/уровень, если сохранение их несёт, должны совпадать
                                        if item_data.has("chain") and String(item_data["chain"]) != def.chain:
                                                push_warning("BoardModel: цепочка предмета %s не совпадает с реестром" % it.item_id)
                                                return false
                                        if item_data.has("level") and int(item_data["level"]) != def.level:
                                                push_warning("BoardModel: уровень предмета %s не совпадает с реестром" % it.item_id)
                                                return false
                                if not place_item(it, i):
                                        return false
                        "generator":
                                var gid := String(entry.get("generator_id", ""))
                                if gid == "":
                                        return false
                                if registry != null and registry.get_generator(gid) == null:
                                        push_warning("BoardModel: неизвестный генератор в сохранении: " + gid)
                                        return false
                                if not attach_generator(i, gid):
                                        return false
                        "empty":
                                pass
                        _:
                                return false
        return true
