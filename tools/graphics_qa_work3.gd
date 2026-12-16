extends SceneTree

const OUT := "res://graphics_verification/work3_screenshots"

var GameState
var ui: Control
var checks: Array = []
var failures := 0


func _initialize() -> void:
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK3_QA_FAIL: " + label)
        else:
                print("WORK3_QA_OK: " + label)


func _capture(name: String, expected := Vector2i(720, 1280)) -> void:
        await create_timer(1.1).timeout
        var toast := ui.get("toast_label") as Label
        if toast != null:
                toast.visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var path := "%s/%s.png" % [OUT, name]
        var err := image.save_png(path)
        _check(err == OK and image.get_size() == expected, "screenshot %s %s" % [name, str(expected)])


func _fresh() -> void:
        ui.call("_dev_fresh_profile")
        GameState.skip_tutorial()
        ui.call("close_item_info")


func _spawn_demo_items() -> void:
        for _i in range(5):
                GameState.try_use_generator("workshop_box")
        for _i in range(3):
                GameState.try_use_generator("pantry")


func _verify_resources() -> void:
        var registry: DataRegistry = GameState.registry
        for chain in ["packing", "wood", "sewing", "baking"]:
                _check(registry.chain_items(chain).size() == 6, "six items in " + chain)
                for level in range(1, 7):
                        var def := registry.get_item("%s_%02d" % [chain, level])
                        var texture := SpriteLoader.load_sprite(def.sprite_path) if def != null else null
                        _check(texture != null and texture.get_size() == Vector2(1024, 1024),
                                "item resource %s_%02d" % [chain, level])
        for icon_name in ["board", "workshop", "inventory", "orders", "daily", "settings", "coin", "star", "experience", "repair", "decor", "rewarded", "cloud_save", "back", "close", "confirmed"]:
                _check(AppTheme.icon("icon_" + icon_name) != null, "icon resource " + icon_name)
        _check(BoardModel.CELL_COUNT == 48 and BoardModel.COLS == 6 and BoardModel.ROWS == 8,
                "board remains 6x8")
        _check(GameState.SCHEMA_VERSION == 8, "save schema remains 8")
        _check(registry.orders.size() >= 30 and registry.repairs.size() == 10,
                "30 story orders and 10 repairs remain")
        for gid in ["workshop_box", "pantry"]:
                _check(registry.get_generator(gid).recharge_seconds == 10.0,
                        gid + " recharge is ten seconds")


func _main_and_wide() -> void:
        _fresh()
        _spawn_demo_items()
        await _frames(12)
        await _capture("01_main_720x1280")
        var board: Control = ui.get("board_view")
        var visual_rect := Rect2(board.get_global_rect().position,
                        board.get_global_rect().size * board.get_global_transform().get_scale())
        _check(visual_rect.end.y <= (ui.get("status_label") as Control).get_global_rect().position.y + 1.0,
                "main board does not overlap status")
        _check((ui.get("bottom_nav") as Control).get_global_rect().end.y <= root.get_visible_rect().end.y,
                "main bottom navigation fully visible")
        root.size = Vector2i(1280, 720)
        root.content_scale_size = Vector2i(720, 1280)
        await _frames(12)
        await _capture("02_main_wide_1280x720", Vector2i(1280, 720))
        _check((ui.get("bottom_nav") as Control).get_global_rect().end.y <= root.get_visible_rect().end.y,
                "wide bottom navigation fully visible")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        await _frames(8)


func _order_hint() -> void:
        _fresh()
        ui.call("_dev_complete_story_orders", 26)
        await _frames(10)
        var card: Control = (ui.get("order_cards") as Array)[0]
        _check(String(card.get("order_id")) == "story_27", "rabbit order card is active")
        var click := InputEventMouseButton.new()
        click.button_index = MOUSE_BUTTON_LEFT
        click.pressed = true
        card.call("_gui_input", click)
        await _frames(8)
        _check((ui.get("item_info_title") as Label).text == "Дизайнерский зайчик · ур. 6",
                "rabbit order hint title")
        _check((ui.get("item_info_source") as Label).text == "Источник: Ящик мастерской.",
                "rabbit order hint source")
        await _capture("03_rabbit_order_hint")


func _source_hint() -> void:
        _fresh()
        var generator: GeneratorService = GameState.get_generator_service("workshop_box")
        generator._rng.seed = 101
        var guard := 0
        var index := -1
        while index == -1 and guard < 20:
                GameState.try_use_generator("workshop_box")
                index = GameState.board.find_first_item_index("sewing_01")
                guard += 1
        _check(index != -1, "source item spawned from workshop box")
        ui.call("show_item_info", "sewing_01")
        await _frames(8)
        _check((ui.get("item_info_title") as Label).text == "Лоскут · ур. 1", "source item title")
        _check((ui.get("item_info_chain") as Control).get_child_count() == 11, "six-icon sewing chain")
        await _capture("04_sewing_source_chain")


func _merge_all_pairs() -> void:
        var merged_any := true
        while merged_any:
                merged_any = false
                for chain_id in ["sewing", "wood"]:
                        for level in range(1, 6):
                                var item_id := "%s_%02d" % [chain_id, level]
                                var a: int = GameState.board.find_first_item_index(item_id)
                                var b: int = GameState.board.find_first_item_index_after(item_id, a + 1) if a != -1 else -1
                                if a == -1 or b == -1:
                                        continue
                                var result := MergeService.merge(GameState.board, GameState.registry, a, b)
                                _check(bool(result.get("ok", false)), "visual path merge " + item_id)
                                merged_any = true


func _created_rabbit() -> void:
        _fresh()
        ui.call("_dev_complete_story_orders", 26)
        var generator: GeneratorService = GameState.get_generator_service("workshop_box")
        generator._rng.seed = 20261216
        var guard := 0
        while GameState.board.count_items_of("sewing_06") == 0 and guard < 300:
                guard += 1
                if generator.get_display_charges(Time.get_unix_time_from_system()) <= 0:
                        generator.last_recharge_unix = Time.get_unix_time_from_system() - 10.0
                var result: Dictionary = GameState.try_use_generator("workshop_box")
                if not bool(result.get("ok", false)):
                        _check(false, "visual rabbit path spawn: " + String(result.get("reason", "")))
                        break
                _merge_all_pairs()
        _check(GameState.board.count_items_of("sewing_06") == 1, "visual rabbit created through generator and merges")
        ui.call("close_item_info")
        await _frames(10)
        await _capture("05_created_rabbit")


func _generator_timer() -> void:
        _fresh()
        var generator: GeneratorService = GameState.get_generator_service("workshop_box")
        generator.apply_dict({"charges": 24, "last_recharge_unix": Time.get_unix_time_from_system() - 3.0})
        ui.show_generator_info("workshop_box")
        await _frames(8)
        var title: String = (ui.get("item_info_title") as Label).text
        _check(title.find("Ящик мастерской: 24/30 · +1 через") != -1, "generator timer shows charges and next charge")
        await _capture("06_workshop_box_timer")


func _panels() -> void:
        _fresh()
        ui.call("_dev_complete_story_orders", 3)
        GameState.economy.grant(0, 0, 1)
        ui.show_room(true)
        await _frames(10)
        await _capture("07_workshop")
        ui.show_room(false)
        _spawn_demo_items()
        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved == 2:
                        break
                if GameState.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        var result: Dictionary = GameState.move_board_item_to_inventory(i)
                        _check(bool(result.ok), "inventory screenshot move")
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(10)
        await _capture("08_inventory")
        ui.toggle_inventory(false)
        ui.call("_open_settings")
        await _frames(10)
        await _capture("09_settings")
        var dialog: Window = ui.call("_top_visible_window")
        if dialog != null:
                dialog.hide()
                dialog.queue_free()
        await _frames(5)
        ui.show_daily(true)
        await _frames(10)
        await _capture("10_daily_reward")
        ui.show_daily(false)


func _pantry_states() -> void:
        for state in ["ready", "normal", "empty"]:
                _fresh()
                var generator: GeneratorService = GameState.get_generator_service("pantry")
                var charges: int = {"ready": 30, "normal": 29, "empty": 0}[state]
                var stamp := Time.get_unix_time_from_system() + (60.0 if state != "ready" else 0.0)
                generator.apply_dict({"charges": charges, "last_recharge_unix": stamp})
                await _frames(10)
                var index: int = GameState.board.find_generator_index("pantry")
                var texture: Texture2D = ui.get("board_view").cell_views[index].gen_texture
                var expected := "res://assets/generators/pantry.png"
                if state != "normal":
                        expected = "res://assets/generators/pantry_%s.png" % state
                _check(texture == SpriteLoader.load_sprite(expected), "pantry texture " + state)
                await _capture("11_pantry_" + state)


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_work3_20261216")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        _verify_resources()
        await _main_and_wide()
        await _order_hint()
        await _source_hint()
        await _created_rabbit()
        await _generator_timer()
        await _panels()
        await _pantry_states()
        var report := {"checks": checks, "failures": failures, "count": checks.size()}
        var file := FileAccess.open("res://graphics_verification/work3_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK3_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
