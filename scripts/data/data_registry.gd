class_name DataRegistry
extends RefCounted
## Реестр игровых данных: загружает .tres-ресурсы из res://data/**
## и отдаёт их по id. Один источник данных для всей игры.

var items: Dictionary = {}
var generators: Dictionary = {}
var orders: Dictionary = {}
var repairs: Dictionary = {}
## Каталог декора (этап 5): decor_id -> DecorDefinition.
var decors: Dictionary = {}

var _repairs_in_order_cache: Array = []


func load_all() -> void:
        items.clear()
        generators.clear()
        orders.clear()
        repairs.clear()
        decors.clear()
        _repairs_in_order_cache = []
        _load_items()
        _load_generators()
        _load_orders()
        _load_repairs()
        _load_decors()
        _validate()


func get_item(item_id: String) -> ItemDefinition:
        return items.get(item_id) as ItemDefinition


func get_generator(generator_id: String) -> GeneratorDefinition:
        return generators.get(generator_id) as GeneratorDefinition


func get_order(order_id: String) -> OrderDefinition:
        return orders.get(order_id) as OrderDefinition


func chain_items(chain_id: String) -> Array[ItemDefinition]:
        var out: Array[ItemDefinition] = []
        for item in items.values():
                var def := item as ItemDefinition
                if def != null and def.chain == chain_id:
                        out.append(def)
        out.sort_custom(func(a: ItemDefinition, b: ItemDefinition) -> bool: return a.level < b.level)
        return out


func source_generator_for_item(item_id: String) -> GeneratorDefinition:
        var def := get_item(item_id)
        if def == null:
                return null
        var base_id := "%s_01" % def.chain
        for generator in generators.values():
                var gen := generator as GeneratorDefinition
                if gen == null:
                        continue
                for entry in gen.drop_table:
                        var dropped_id := String(entry.get("item_id", ""))
                        if dropped_id == item_id or dropped_id == base_id:
                                return gen
        return null


func get_repair(repair_id: String) -> RepairDefinition:
        return repairs.get(repair_id) as RepairDefinition


func get_decor(decor_id: String) -> DecorDefinition:
        return decors.get(decor_id) as DecorDefinition


## Варианты конкретного слота декора в каноническом порядке
## craft, sage, terracotta.
func decors_for_slot(slot_id: String) -> Array:
        var out: Array = []
        for variant in DecorDefinition.VARIANTS:
                var def: DecorDefinition = get_decor(DecorDefinition.make_id(slot_id, variant))
                if def != null and def.slot_id == slot_id:
                        out.append(def)
        return out


## Определения ремонтов в порядке выполнения (по order_number).
func repairs_in_order() -> Array:
        if _repairs_in_order_cache.is_empty() and not repairs.is_empty():
                var arr: Array = []
                for rid in repairs:
                        arr.append(repairs[rid])
                arr.sort_custom(func(a: RepairDefinition, b: RepairDefinition) -> bool:
                        return a.order_number < b.order_number)
                _repairs_in_order_cache = arr
        return _repairs_in_order_cache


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


func _load_repairs() -> void:
        for path in _list_tres("res://data/repairs"):
                var res: Resource = load(path)
                if res is RepairDefinition and res.id != "":
                        if repairs.has(res.id):
                                push_warning("DataRegistry: дубликат ремонта '%s' (%s)" % [res.id, path])
                        else:
                                repairs[res.id] = res
                else:
                        push_warning("DataRegistry: некорректный ресурс ремонта: " + path)


func _load_decors() -> void:
        for path in _list_tres("res://data/decor"):
                var res: Resource = load(path)
                if res is DecorDefinition and res.decor_id != "":
                        if decors.has(res.decor_id):
                                push_warning("DataRegistry: дубликат декора '%s' (%s)" % [res.decor_id, path])
                        else:
                                decors[res.decor_id] = res
                else:
                        push_warning("DataRegistry: некорректный ресурс декора: " + path)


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
        # Ремонты комнаты: порядок уникален, стоимость и слои корректны.
        # required_order_id всех десяти ремонтов ссылается на существующие
        # сюжетные заказы story_01..story_30 (этап 4). На существование
        # требуемый заказ здесь не проверяется — это делает автотест данных,
        # чтобы реестр оставался загружаемым даже при частично повреждённых
        # ресурсах контента.
        var repair_order_owners := {}
        for rid in repairs:
                var rdef: RepairDefinition = repairs[rid]
                if rdef.order_number < 1:
                        push_warning("DataRegistry: у ремонта '%s' некорректный порядковый номер %d" % [rid, rdef.order_number])
                if repair_order_owners.has(rdef.order_number):
                        push_warning("DataRegistry: ремонтам '%s' и '%s' назначен одинаковый номер %d" % [repair_order_owners[rdef.order_number], rid, rdef.order_number])
                else:
                        repair_order_owners[rdef.order_number] = rid
                if rdef.star_cost < 1:
                        push_warning("DataRegistry: у ремонта '%s' стоимость меньше одной звезды" % rid)
                if rdef.required_order_id == "":
                        push_warning("DataRegistry: у ремонта '%s' не указан требуемый заказ" % rid)
                for layer in rdef.show_layers:
                        if not RoomLayers.is_known_layer(layer):
                                push_warning("DataRegistry: ремонт '%s' показывает неизвестный слой '%s'" % [rid, layer])
                for layer in rdef.hide_layers:
                        if not RoomLayers.is_known_layer(layer):
                                push_warning("DataRegistry: ремонт '%s' скрывает неизвестный слой '%s'" % [rid, layer])
        if items.is_empty():
                push_warning("DataRegistry: не загружен ни один предмет")
        if generators.is_empty():
                push_warning("DataRegistry: не загружен ни один генератор")
        if orders.is_empty():
                push_warning("DataRegistry: не загружен ни один заказ")
        if repairs.is_empty():
                push_warning("DataRegistry: не загружен ни один ремонт")
        # Каталог декора (этап 5): структура decor_id/слот/вариант согласована.
        # Реестр остаётся загружаемым даже при частично повреждённых ресурсах —
        # полноту каталога (5 слотов × 3 варианта) проверяет автотест данных.
        for did in decors:
                var ddef: DecorDefinition = decors[did]
                if not ddef.is_valid():
                        push_warning("DataRegistry: декор '%s' некорректен (slot='%s', variant='%s')" % [did, ddef.slot_id, ddef.variant_id])
                if ddef.texture_path != "res://assets/room/decor/%s.png" % did:
                        push_warning("DataRegistry: у декора '%s' нестандартный путь текстуры '%s'" % [did, ddef.texture_path])
