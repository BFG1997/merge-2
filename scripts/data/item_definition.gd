class_name ItemDefinition
extends Resource
## Определение предмета цепочки merge. Данные, а не код: все параметры
## предметов живут в .tres-файлах каталога res://data/items/.

@export var id: String = ""
@export var display_name: String = ""
## Цепочка (sewing, ...). Предметы одной цепочки разных уровней сливаются.
@export var chain: String = ""
@export var level: int = 1
## ID следующего предмета цепочки. Пустая строка — верхний уровень (слияния нет).
@export var next_item_id: String = ""
## Путь к PNG. Файл может отсутствовать — тогда рисуется цветная заглушка.
@export var sprite_path: String = ""
## Оттенок заглушки (0..1), один на цепочку. Отрицательное значение —
## авто-подбор по имени цепочки. Уровень различается текстом и
## затемнением оттенка.
@export var placeholder_hue: float = -1.0
## Разрешено ли слияние двух предметов одного item_id.
@export var mergeable: bool = true


func has_next() -> bool:
        return next_item_id != ""


## Короткие строки для заглушки (когда PNG отсутствует).
func placeholder_lines() -> PackedStringArray:
        var out := PackedStringArray()
        if display_name == "":
                out.append(id)
                return out
        var words := display_name.split(" ", false)
        out.append(words[0])
        if words.size() > 1:
                out.append(words[1])
        return out
