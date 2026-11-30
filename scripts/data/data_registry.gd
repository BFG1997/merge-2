class_name DataRegistry
extends RefCounted
## Реестр игровых данных: загружает .tres-ресурсы из res://data/**
## и отдаёт их по id. Один источник данных для всей игры.

var items: Dictionary = {}
var generators: Dictionary = {}
var orders: Dictionary = {}


func load_all() -> void:
        items.clear()
        generators.clear()
        orders.clear()
        _load_items()
        _load_generators()
        _load_orders()
        _validate()


func get_item(item_id: String) -> ItemDefinition:
        return items.get(item_id) as ItemDefinition


func get_generator(generator_id: String) -> GeneratorDefinition:
        return generators.get(generator_id) as GeneratorDefinition


func get_order(order_id: String) -> OrderDefinition:
        return orders.get(order_id) as OrderDefinition


func _load_items() -> void:
        for path in _list_tres("res://data/items"):
                var res: Resource = load(path)
                if res is ItemDefinition and res.id != "":
                        if items.has(res.id):
                                push_warning("DataRegistry: дубликат предмета '%s' (%s)" % [res.id, path])
                        else:
                                items[res.id] = res
                else:
                        push_warning("DataRegistry: некорректный ресурс предмета: " + path)


func _load_generators() -> void:
        for path in _list_tres("res://data/generators"):
                var res: Resource = load(path)
                if res is GeneratorDefinition and res.id != "":
                        if generators.has(res.id):
                                push_warning("DataRegistry: дубликат генератора '%s' (%s)" % [res.id, path])
                        else:
                                generators[res.id] = res
                else:
                        push_warning("DataRegistry: некорректный ресурс генератора: " + path)


func _load_orders() -> void:
        for path in _list_tres("res://data/orders"):
                var res: Resource = load(path)
                if res is OrderDefinition and res.id != "":
                        if orders.has(res.id):
                                push_warning("DataRegistry: дубликат заказа '%s' (%s)" % [res.id, path])
                        else:
                                orders[res.id] = res
                else:
                        push_warning("DataRegistry: некорректный ресурс заказа: " + path)


## Список .tres-ресурсов каталога.
## ВАЖНО: в экспортированных сборках Godot конвертирует .tres в бинарный
## .res и листинг каталога отдаёт имена с суффиксом ".tres.remap".
## Логический путь (без суффикса) корректно разрешается ResourceLoader'ом.
func _list_tres(dir_path: String) -> PackedStringArray:
        var out := PackedStringArray()
        var dir := DirAccess.open(dir_path)
        if dir == null:
                push_warning("DataRegistry: каталог данных не найден: " + dir_path)
                return out
        dir.list_dir_begin()
        var file_name := dir.get_next()
        while file_name != "":
                if file_name.ends_with(".tres.remap"):
                        out.append(dir_path + "/" + file_name.trim_suffix(".remap"))
                elif file_name.ends_with(".tres") and not file_name.begins_with("."):
                        out.append(dir_path + "/" + file_name)
                file_name = dir.get_next()
        dir.list_dir_end()
        return out


func _validate() -> void:
        # Проверка ссылок next_item_id: следующий предмет существует,
        # принадлежит той же цепочке и имеет уровень ровно на единицу больше.
        for item_id in items:
                var def: ItemDefinition = items[item_id]
                if def.next_item_id != "":
                        var nxt: ItemDefinition = items.get(def.next_item_id)
                        if nxt == null:
                                push_warning("DataRegistry: у '%s' указан несуществующий следующий предмет '%s'" % [item_id, def.next_item_id])
                        elif nxt.chain != def.chain or nxt.level != def.level + 1:
                                push_warning("DataRegistry: next_item_id у '%s' ведёт на несмежный предмет '%s'" % [item_id, def.next_item_id])
                if def.level < 1 or def.level > 6:
                        push_warning("DataRegistry: у '%s' необычный уровень %d" % [item_id, def.level])
        # Проверка таблиц выпадения генераторов: предметы существуют.
        for gid in generators:
                var gdef: GeneratorDefinition = generators[gid]
                for entry in gdef.drop_table:
                        if entry is Dictionary:
                                var iid := String((entry as Dictionary).get("item_id", ""))
                                if iid == "" or not items.has(iid):
                                        push_warning("DataRegistry: у генератора '%s' неизвестный предмет таблицы выпадения '%s'" % [gid, iid])
        if items.is_empty():
                push_warning("DataRegistry: не загружен ни один предмет")
        if generators.is_empty():
                push_warning("DataRegistry: не загружен ни один генератор")
        if orders.is_empty():
                push_warning("DataRegistry: не загружен ни один заказ")
