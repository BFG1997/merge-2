extends RefCounted
## Автотесты критической логики. Чистая логика без UI: модели и сервисы
## инстанцируются напрямую, GameState подключается к изолированным
## каталогам сохранений.
## Этап 1: базовые сценарии (поле, слияние, генератор, заказ,
## перетаскивание, спрайты, сохранения) — адаптированы под универсальный
## API этапа 2. Этап 2: tests/test_stage2.gd расширяет этот класс.

const GAME_STATE_SCRIPT = preload("res://scripts/core/game_state.gd")
const BOARD_SIZE: int = 48

var _tree: SceneTree
var _dir_counter := 0
var _failures := 0
var _checks := 0
var _current := ""


func run_all(tree: SceneTree) -> bool:
        _tree = tree
        print("=== Уютная мастерская: автотесты (этапы 1-6) ===")
        _header("поле (модель)")
        _test_place_and_duplicate()
        _test_move_item()
        _test_board_serialization()
        _header("слияние")
        _test_merge_creates_level2()
        _test_merge_rejects_different_items()
        _test_merge_instance_ids()
        _test_merge_top_level_rejected()
        _header("генератор")
        _test_generator_recharge_math()
        _test_generator_no_negative_charges()
        _test_generator_full_field()
        _test_generator_rapid_taps()
        _header("заказ")
        _test_order_requires_item()
        _test_order_removes_exactly_one()
        _test_order_no_double_completion()
        _test_order_exact_rewards()
        _header("перетаскивание")
        _test_drag_move()
        _test_drag_cancel_no_loss()
        _test_drag_outside_returns()
        _test_drag_locked_after_merge()
        _test_generator_cannot_be_dragged()
        _header("спрайты-заглушки")
        _test_missing_png_safe()
        _header("сохранения (этап 1)")
        _test_save_load_roundtrip()
        _test_save_meta_fields()
        _test_corrupt_main_fallback_to_backup()
        _test_both_corrupt_starts_new_game()
        # await: тестовый сценарий этапа 3 может ждать кадры (отложенные _ready UI)
        await _run_stage2()
        print("=== ИТОГО: проверок %d, ошибок %d ===" % [_checks, _failures])
        return _failures == 0


## Крюк этапа 2: переопределяется в tests/test_stage2.gd.
func _run_stage2() -> void:
        pass


func check(condition: bool, label: String) -> void:
        _checks += 1
        if not condition:
                _failures += 1
                print("  [FAIL] %s  (тест: %s)" % [label, _current])
        elif OS.is_debug_build():
                print("  [ok] %s" % label)


func _header(title: String) -> void:
        print("--- " + title + " ---")


# ---------------------------------------------------------------- утилиты

func _registry() -> DataRegistry:
        var reg := DataRegistry.new()
        reg.load_all()
        return reg


func _make_board_with_generator(reg: DataRegistry) -> BoardModel:
        var board := BoardModel.new()
        var gdef := reg.get_generator("workshop_box")
        board.attach_generator(gdef.board_index, gdef.id)
        return board


func _make_generator(board: BoardModel, reg: DataRegistry) -> GeneratorService:
        var gdef := reg.get_generator("workshop_box")
        return GeneratorService.new(gdef, board, reg)


## GameState с изолированным каталогом сохранений (или указанным).
## clean_files: удалить старые файлы в каталоге (для тестов, начинающихся
## с чистого состояния; повторная загрузка существующего сейва — без очистки).
func _make_state(save_dir: String = "", clean_files := false) -> Node:
        return _make_state_platform(save_dir, clean_files, null)


func _make_state_platform(save_dir: String, clean_files: bool, plat: PlatformService) -> Node:
        var dir := save_dir
        if dir == "":
                _dir_counter += 1
                dir = "user://test_saves_%d" % _dir_counter
                clean_files = true
        if clean_files:
                var cleaner := LocalPlatformService.new("test_clean")
                cleaner.base_dir = dir
                cleaner.initialize()
                cleaner.delete_save_file(SaveService.FILE_MAIN)
                cleaner.delete_save_file(SaveService.FILE_BACKUP)
                cleaner.delete_save_file(SaveService.FILE_TEMP)
        var gs: Node = GAME_STATE_SCRIPT.new()
        gs.set("test_save_dir", dir)
        if plat != null:
                gs.set("test_platform", plat)
        _tree.root.add_child(gs)
        # страховка: если _ready не отработал в этом контексте
        if gs.get("board") == null:
                gs.call("initialize_game")
        return gs


func _drop_state(gs: Node) -> void:
        if gs == null:
                return
        if gs.get_parent() != null:
                gs.get_parent().remove_child(gs)
        gs.free()


func _platform_for(dir: String) -> LocalPlatformService:
        var p := LocalPlatformService.new("test_helper")
        p.base_dir = dir
        p.initialize()
        return p


func _read_json(p: LocalPlatformService, file_name: String) -> Dictionary:
        var text := p.read_save_file(file_name)
        if text == "":
                return {}
        var data: Variant = JSON.parse_string(text)
        if data is Dictionary:
                return data
        return {}


func _write_json(p: LocalPlatformService, file_name: String, data: Dictionary) -> bool:
        return p.write_save_file(file_name, JSON.stringify(data, "\t"))


# ---------------------------------------------------------------- поле

func _test_place_and_duplicate() -> void:
        _current = "place_and_duplicate"
        var board := BoardModel.new()
        var a := ItemInstance.new("sewing_01")
        var b := ItemInstance.new("sewing_01")
        check(board.place_item(a, 5), "предмет размещается")
        check(board.place_item(b, 5) == false, "в занятую клетку нельзя")
        check(board.place_item(a, 9) == false, "тот же экземпляр не размещается дважды")
        check(board.get_item(5) == a, "экземпляр лежит в клетке 5")
        check(board.find_item_index_by_instance(a.instance_id) == 5, "поиск по instance_id")
        check(board.count_items() == 1, "на поле один предмет")
        board.remove_item(5)
        check(board.get_item(5) == null, "клетка освобождена")
        check(board.count_items() == 0, "поле пустое")
        check(board.is_index_valid(-1) == false and board.is_index_valid(48) == false, "границы индексов")


func _test_move_item() -> void:
        _current = "move_item"
        var board := BoardModel.new()
        var a := ItemInstance.new("sewing_01")
        board.place_item(a, 0)
        check(board.move_item(0, 4), "перемещение в пустую клетку")
        check(board.get_item(4) == a and board.get_item(0) == null, "предмет переехал, источник пуст")
        check(board.move_item(4, 4) == false, "перемещение в себя запрещено")
        var b := ItemInstance.new("sewing_01")
        board.place_item(b, 8)
        check(board.move_item(4, 8) == false, "перемещение в занятую клетку запрещено")


func _test_board_serialization() -> void:
        _current = "board_serialization"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var a := ItemInstance.new("sewing_01")
        var b := ItemInstance.new("sewing_02")
        board.place_item(a, 0)
        board.place_item(b, 47)
        var data := board.to_dict()
        check(data.size() == BOARD_SIZE, "сериализуются все 48 клеток")
        var board2 := BoardModel.new()
        check(board2.apply_dict(data, reg), "поле восстанавливается")
        check(board2.get_item(0) != null and board2.get_item(0).instance_id == a.instance_id, "instance_id сохраняется")
        check(board2.get_item(47) != null and board2.get_item(47).item_id == "sewing_02", "item_id сохраняется")
        check(board2.find_generator_index("workshop_box") == 10, "генератор в клетке 10")
        # битые данные отклоняются
        check(board2.apply_dict([{"kind": "empty"}], reg) == false, "неверный размер отклоняется")
        check(board2.apply_dict([{}, 1, 2], reg) == false, "некорректные записи отклоняются")
        # неизвестный предмет отклоняется (проверка DataRegistry)
        var bad := board.to_dict()
        var entry: Dictionary = bad[0]
        entry["item"] = {"instance_id": "zzz", "item_id": "no_such_item"}
        check(board2.apply_dict(bad, reg) == false, "неизвестный item_id отклоняется")


# ---------------------------------------------------------------- слияние

func _test_merge_creates_level2() -> void:
        _current = "merge_creates_level2"
        var reg := _registry()
        var board := BoardModel.new()
        var a := ItemInstance.new("sewing_01")
        var b := ItemInstance.new("sewing_01")
        board.place_item(a, 0)
        board.place_item(b, 1)
        var res := MergeService.merge(board, reg, 0, 1)
        check(bool(res.ok), "sewing_01 + sewing_01 успешно")
        var new_item: ItemInstance = res.new_item
        check(new_item != null and new_item.item_id == "sewing_02", "создан sewing_02")
        check(board.get_item(1) != null and board.get_item(1).item_id == "sewing_02", "результат в клетке цели")
        check(board.get_item(0) == null, "клетка источника пуста")
        check(board.count_items() == 1, "на поле один предмет")


func _test_merge_rejects_different_items() -> void:
        _current = "merge_rejects_different_items"
        var reg := _registry()
        var board := BoardModel.new()
        var a := ItemInstance.new("sewing_01")
        var b := ItemInstance.new("sewing_02")
        board.place_item(a, 0)
        board.place_item(b, 1)
        check(MergeService.can_merge_items(a, b, reg) == false, "sewing_01 нельзя соединить с sewing_02")
        var res := MergeService.merge(board, reg, 0, 1)
        check(bool(res.ok) == false, "слияние отклонено")
        check(board.get_item(0) != null and board.get_item(1) != null, "оба предмета на месте")


func _test_merge_instance_ids() -> void:
        _current = "merge_instance_ids"
        var reg := _registry()
        var board := BoardModel.new()
        var a := ItemInstance.new("sewing_02")
        var b := ItemInstance.new("sewing_02")
        board.place_item(a, 3)
        board.place_item(b, 9)
        var ida := a.instance_id
        var idb := b.instance_id
        var res := MergeService.merge(board, reg, 3, 9)
        check(bool(res.ok), "слияние sewing_02 + sewing_02")
        var new_item: ItemInstance = res.new_item
        check(new_item != null and new_item.item_id == "sewing_03", "создан sewing_03")
        check(new_item.instance_id != ida and new_item.instance_id != idb, "новый instance_id")
        check(board.find_item_index_by_instance(ida) == -1, "старый instance_id A удалён")
        check(board.find_item_index_by_instance(idb) == -1, "старый instance_id B удалён")
        check(board.count_items() == 1, "ровно один предмет после слияния")


func _test_merge_top_level_rejected() -> void:
        _current = "merge_top_level_rejected"
        var reg := _registry()
        var board := BoardModel.new()
        var a := ItemInstance.new("sewing_06")
        var b := ItemInstance.new("sewing_06")
        board.place_item(a, 0)
        board.place_item(b, 1)
        check(MergeService.can_merge_items(a, b, reg) == false, "уровень 6 не имеет следующего")
        var res := MergeService.merge(board, reg, 0, 1)
        check(bool(res.ok) == false, "верхний уровень не сливается")
        check(board.count_items() == 2, "оба предмета остались")


# ---------------------------------------------------------------- генератор

func _test_generator_recharge_math() -> void:
        _current = "generator_recharge_math"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var gen := _make_generator(board, reg)
        check(gen.charges == 30, "стартовые заряды 30")
        gen.charges = 0
        gen.last_recharge_unix = 1000.0
        gen.recompute(1009.0)
        check(gen.charges == 0, "9 секунд не дают заряд")
        gen.recompute(1010.0)
        check(gen.charges == 1, "10 секунд дают заряд")
        gen.recompute(1100.0)
        check(gen.charges == 10, "заряды накапливаются (10 из 100 сек)")
        gen.charges = 30
        gen.recompute(106000.0)
        check(gen.charges == 30, "заряды не превышают max_charges")
        check(gen.get_display_charges(106000.0) == 30, "отображаемые заряды не превышают max")


func _test_generator_no_negative_charges() -> void:
        _current = "generator_no_negative_charges"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var gen := _make_generator(board, reg)
        # часы ушли назад
        gen.charges = 5
        gen.last_recharge_unix = 2000.0
        gen.recompute(500.0)
        check(gen.charges == 5, "отрицательная разница времени не меняет заряды")
        # быстрые нажатия при нулевых зарядах
        gen.charges = 0
        gen.last_recharge_unix = 1000.0
        for _i in range(5):
                gen.try_spawn(1005.0)
        check(gen.charges == 0, "невозможно получить отрицательные заряды")
        check(board.count_items() == 0, "предметы не создаются без зарядов")


func _test_generator_full_field() -> void:
        _current = "generator_full_field"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var gen := _make_generator(board, reg)
        # заполняем все свободные клетки (47 из 48, одна под генератор)
        for i in range(BOARD_SIZE):
                if board.get_cell(i).kind == BoardCell.Kind.EMPTY:
                        board.place_item(ItemInstance.new("sewing_01"), i)
        check(board.free_cell_count() == 0, "поле заполнено")
        var before: int = gen.charges
        var res := gen.try_spawn(50000.0)
        check(bool(res.ok) == false, "генератор отказывает на заполненном поле")
        check(String(res.reason) == "field_full", "причина: поле заполнено")
        check(gen.charges == before, "заряд НЕ расходуется на заполненном поле")


func _test_generator_rapid_taps() -> void:
        _current = "generator_rapid_taps"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var gen := _make_generator(board, reg)
        gen.charges = 2
        var spawned := 0
        for _i in range(5):
                var r := gen.try_spawn(1000.0)
                if bool(r.ok):
                        spawned += 1
        check(spawned == 2, "создано ровно 2 предмета по числу зарядов")
        check(gen.charges == 0, "быстрые нажатия не дают отрицательных зарядов")
        check(board.count_items() == 2, "на поле 2 предмета")


# ---------------------------------------------------------------- заказ

func _test_order_requires_item() -> void:
        _current = "order_requires_item"
        var gs: Node = _make_state()
        var r: Dictionary = gs.fulfill_order("story_01")
        check(bool(r.ok) == false, "заказ нельзя выполнить без sewing_02")
        check(int(gs.player.coins) == 0 and int(gs.player.xp) == 0, "награда не начислена")
        check(gs.orders.is_completed("story_01") == false, "заказ не отмечен выполненным")
        _drop_state(gs)


func _test_order_removes_exactly_one() -> void:
        _current = "order_removes_exactly_one"
        var gs: Node = _make_state()
        gs.board.place_item(ItemInstance.new("sewing_02"), 0)
        gs.board.place_item(ItemInstance.new("sewing_02"), 1)
        var r: Dictionary = gs.fulfill_order("story_01")
        check(bool(r.ok), "заказ выполнен")
        check(gs.board.count_items_of("sewing_02") == 1, "удалён ровно один sewing_02")
        check(gs.board.count_items() == 1, "второй остался на поле")
        _drop_state(gs)


func _test_order_no_double_completion() -> void:
        _current = "order_no_double_completion"
        var gs: Node = _make_state()
        gs.board.place_item(ItemInstance.new("sewing_02"), 4)
        var first: Dictionary = gs.fulfill_order("story_01")
        check(bool(first.ok), "первое выполнение успешно")
        gs.board.place_item(ItemInstance.new("sewing_02"), 6)
        var second: Dictionary = gs.fulfill_order("story_01")
        check(bool(second.ok) == false, "повторное выполнение отклонено")
        check(String(second.reason) == "already_completed", "причина: уже выполнен")
        check(gs.board.count_items_of("sewing_02") == 1, "предмет не изъят повторно")
        check(int(gs.player.coins) == 20, "монеты выданы один раз")
        _drop_state(gs)


func _test_order_exact_rewards() -> void:
        _current = "order_exact_rewards"
        var gs: Node = _make_state()
        gs.board.place_item(ItemInstance.new("sewing_02"), 2)
        gs.fulfill_order("story_01")
        check(int(gs.player.coins) == 20, "ровно 20 монет")
        check(int(gs.player.xp) == 5, "ровно 5 опыта")
        check(int(gs.player.level) == 1, "уровень не изменился")
        check(int(gs.player.stars) == 0, "звёзды не начислялись")
        _drop_state(gs)


# ---------------------------------------------------------------- перетаскивание

func _test_drag_move() -> void:
        _current = "drag_move"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var it := ItemInstance.new("sewing_01")
        board.place_item(it, 5)
        var dc := DragController.new(board, reg)
        check(dc.begin(5), "захват предмета")
        dc.update_hover(30)
        var r := dc.end()
        check(String(r.action) == "moved", "перемещение выполнено")
        check(board.get_item(30) == it, "предмет в новой клетке")
        check(board.get_item(5) == null, "старая клетка пуста")
        check(board.count_items() == 1, "дубликатов нет")


func _test_drag_cancel_no_loss() -> void:
        _current = "drag_cancel_no_loss"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var it := ItemInstance.new("sewing_01")
        board.place_item(it, 5)
        var dc := DragController.new(board, reg)
        check(dc.begin(5), "захват")
        dc.update_hover(20)
        var r := dc.cancel()
        check(String(r.action) == "canceled", "отмена жеста")
        check(board.get_item(5) != null and board.get_item(5).instance_id == it.instance_id, "предмет не потерян")
        check(board.count_items() == 1, "дубликатов нет")
        check(dc.is_active() == false, "жест завершён")


func _test_drag_outside_returns() -> void:
        _current = "drag_outside_returns"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var it := ItemInstance.new("sewing_01")
        board.place_item(it, 7)
        var dc := DragController.new(board, reg)
        dc.begin(7)
        dc.update_hover(-1)
        var r := dc.end()
        check(String(r.action) == "returned", "отпускание вне поля возвращает предмет")
        check(board.get_item(7) == it, "предмет в исходной клетке")
        check(board.count_items() == 1, "дубликатов нет")
        # отпускание над другим предметом (не слияние) — возврат
        var other := ItemInstance.new("sewing_02")
        board.place_item(other, 21)
        dc.begin(7)
        dc.update_hover(21)
        var r2 := dc.end()
        check(String(r2.action) == "returned", "отпускание над другим предметом возвращает")
        check(board.get_item(7) == it and board.get_item(21) == other, "оба предмета на месте")


func _test_drag_locked_after_merge() -> void:
        _current = "drag_locked_after_merge"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        board.place_item(ItemInstance.new("sewing_01"), 0)
        board.place_item(ItemInstance.new("sewing_01"), 1)
        var dc := DragController.new(board, reg)
        dc.begin(0)
        dc.update_hover(1)
        var r := dc.end()
        check(String(r.action) == "merged", "слияние через перетаскивание")
        check(board.get_item(1) != null and board.get_item(1).item_id == "sewing_02", "результат в клетке цели")
        # затронутые клетки кратковременно защищены
        check(dc.begin(1) == false, "клетка цели заблокирована сразу после слияния")


func _test_generator_cannot_be_dragged() -> void:
        _current = "generator_cannot_be_dragged"
        var reg := _registry()
        var board := _make_board_with_generator(reg)
        var dc := DragController.new(board, reg)
        check(dc.begin(10) == false, "генератор нельзя захватить")


# ---------------------------------------------------------------- спрайты

func _test_missing_png_safe() -> void:
        _current = "missing_png_safe"
        var reg := _registry()
        var path := "res://assets/items/sewing/sewing_01.png"
        check(reg.get_item("sewing_01") != null, "определение предмета загружено")
        check(ResourceLoader.exists(path), "PNG sewing_01 существует по точному пути и регистру")
        var texture := SpriteLoader.load_sprite(path)
        check(texture != null and texture.get_size() == Vector2(1024, 1024),
                "PNG sewing_01 загружается как текстура 1024×1024")
        check(SpriteLoader.load_sprite("res://assets/items/sewing/nope.png") == null, "неизвестный путь -> null")
        check(SpriteLoader.load_sprite("") == null, "пустой путь -> null")
        var view := ItemView.new()
        view.setup(ItemInstance.new("sewing_01"), reg.get_item("sewing_01"))
        check(view.texture == texture and texture.get_image().detect_alpha(),
                "ItemView реально использует PNG sewing_01 с alpha")
        check(view.def.placeholder_lines().size() >= 1, "fallback-текст сохранён для negative-сценария")
        var missing_def := ItemDefinition.new()
        missing_def.display_name = "Отсутствующий предмет"
        missing_def.sprite_path = "res://assets/items/sewing/nope.png"
        view.setup(ItemInstance.new("sewing_01"), missing_def)
        check(view.texture == null and view.def.placeholder_lines().size() >= 1,
                "отдельный negative-тест: отсутствующий PNG безопасно использует placeholder")
        view.free()


# ---------------------------------------------------------------- сохранения (этап 1)

func _test_save_load_roundtrip() -> void:
        _current = "save_load_roundtrip"
        _dir_counter += 1
        var dir := "user://rt_save_%d" % (_dir_counter + 1000)
        var gs: Node = _make_state(dir, true)
        var it := ItemInstance.new("sewing_01")
        check(bool(gs.board.place_item(it, 5)), "предмет 5 размещён (чистое состояние)")
        check(bool(gs.board.place_item(ItemInstance.new("sewing_02"), 17)), "предмет 17 размещён")
        gs.player.add_coins(34)
        gs.player.add_xp(9)
        gs.generator.charges = 12
        gs.save_now()
        var rev: int = gs.revision
        # слияние и выполнение заказа для полноты состояния
        var a := ItemInstance.new("sewing_01")
        var b := ItemInstance.new("sewing_01")
        check(bool(gs.board.place_item(a, 20)), "предмет 20 размещён")
        check(bool(gs.board.place_item(b, 21)), "предмет 21 размещён")
        check(bool(MergeService.merge(gs.board, gs.registry, 20, 21).ok), "слияние перед заказом")
        check(bool(gs.fulfill_order("story_01").ok), "заказ выполнен")
        var coins_after: int = gs.player.coins
        var xp_after: int = gs.player.xp
        check(coins_after == 54 and xp_after == 14, "награды начислены (54 монеты, 14 опыта)")
        _drop_state(gs)

        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "сохранение найдено")
        check(gs2.board.get_item(5) != null and gs2.board.get_item(5).instance_id == it.instance_id, "экземпляр 5 восстановлен")
        check(gs2.board.count_items() == 2, "предметы после заказа восстановлены без потерь")
        check(gs2.board.get_item(21) != null and gs2.board.get_item(21).item_id == "sewing_02", "результат слияния восстановлен")
        check(int(gs2.player.coins) == coins_after, "монеты восстановлены")
        check(int(gs2.player.xp) == xp_after, "опыт восстановлен")
        check(int(gs2.generator.charges) <= 12, "заряды генератора восстановлены")
        check(gs2.board.find_generator_index("workshop_box") == 10, "генератор в клетке 10")
        check(gs2.orders.is_completed("story_01") == true, "заказ отмечен выполненным")
        check(int(gs2.revision) >= rev, "ревизия сохранения восстановлена")
        _drop_state(gs2)


func _test_save_meta_fields() -> void:
        _current = "save_meta_fields"
        _dir_counter += 1
        var dir := "user://meta_save_%d" % (_dir_counter + 2000)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_01"), 1)
        gs.save_now()
        _drop_state(gs)
        var p := _platform_for(dir)
        var text := p.read_save_file(SaveService.FILE_MAIN)
        check(text != "", "файл сохранения существует")
        var data: Variant = JSON.parse_string(text)
        check(data is Dictionary, "JSON валиден")
        if data is Dictionary:
                var d: Dictionary = data
                var meta: Variant = d.get("meta")
                check(meta is Dictionary, "блок meta присутствует")
                if meta is Dictionary:
                        var m: Dictionary = meta
                        check(int(m.get("schema_version", 0)) == 8, "schema_version = 8")
                        check(int(m.get("revision", 0)) >= 1, "revision >= 1")
                        check(String(m.get("profile_id", "")) != "", "profile_id заполнен")
                        check(String(m.get("last_write_id", "")) != "", "last_write_id заполнен")
                        check(String(m.get("app_version", "")) == GAME_STATE_SCRIPT.APP_VERSION,
                                        "app_version = " + GAME_STATE_SCRIPT.APP_VERSION)
                        check(String(m.get("updated_at", "")) != "", "updated_at заполнен")
                for block in ["player", "board", "generators", "orders", "progression", "settings", "statistics", "tutorial", "inventory"]:
                        check(d.has(block), "корневой блок " + block)
                var gens: Variant = d.get("generators")
                if gens is Dictionary:
                        check((gens as Dictionary).has("workshop_box") and (gens as Dictionary).has("pantry"), "оба генератора в блоке generators")


func _test_corrupt_main_fallback_to_backup() -> void:
        _current = "corrupt_main_fallback_to_backup"
        _dir_counter += 1
        var dir := "user://corrupt_save_%d" % (_dir_counter + 3000)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_01"), 3)
        gs.save_now()
        gs.player.add_coins(7)
        gs.save_now()
        _drop_state(gs)
        # портим основной файл (вторая запись уже создала backup)
        var p := _platform_for(dir)
        check(p.save_file_exists(SaveService.FILE_BACKUP), "backup существует после двух записей")
        p.write_save_file(SaveService.FILE_MAIN, "{ ЭТО НЕ JSON !!!")
        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == false, "игра загрузилась (из backup), профиль не сброшен")
        check(gs2.board.get_item(3) != null, "поле восстановлено из backup")
        _drop_state(gs2)


func _test_both_corrupt_starts_new_game() -> void:
        _current = "both_corrupt_starts_new_game"
        _dir_counter += 1
        var dir := "user://bothcorrupt_save_%d" % (_dir_counter + 4000)
        var gs: Node = _make_state(dir, true)
        gs.board.place_item(ItemInstance.new("sewing_01"), 3)
        gs.save_now()
        gs.save_now()
        _drop_state(gs)
        var p := _platform_for(dir)
        p.write_save_file(SaveService.FILE_MAIN, "мусор")
        p.write_save_file(SaveService.FILE_BACKUP, "{ тоже мусор")
        var gs2: Node = _make_state(dir)
        check(bool(gs2.is_new_game) == true, "оба файла повреждены -> новая игра (без падения)")
        check(int(gs2.player.coins) == 0, "новая игра: монеты 0")
        check(gs2.board.find_generator_index("workshop_box") == 10, "генератор на месте в новой игре")
        _drop_state(gs2)
