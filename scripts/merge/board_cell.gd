class_name BoardCell
extends RefCounted
## Клетка поля. Может быть пустой, содержать предмет или закреплённый генератор.

enum Kind { EMPTY, ITEM, GENERATOR }

var kind: int = Kind.EMPTY
var item: ItemInstance = null
var generator_id: String = ""
