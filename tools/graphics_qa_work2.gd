extends SceneTree

const OUT := "res://graphics_verification/work2_screenshots"
const REPAIRS := [
        "remove_boxes", "clean_floor", "repair_walls", "repair_window",
        "install_table", "install_shelf", "install_chair", "install_lamp",
        "install_plant", "finish_workshop",
]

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
                printerr("GRAPHICS_QA_FAIL: " + label)
        else:
                print("GRAPHICS_QA_OK: " + label)


func _capture(name: String) -> void:
        await create_timer(2.05).timeout
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var path := "%s/%s.png" % [OUT, name]
        var err := image.save_png(path)
        _check(err == OK and image.get_size() == Vector2i(720, 1280), "screenshot %s 720x1280" % name)


func _fresh(skip_tutorial := true) -> void:
        ui.call("_dev_fresh_profile")
        if skip_tutorial:
                GameState.skip_tutorial()


func _verify_resources() -> void:
        var registry: DataRegistry = GameState.registry
        var loaded := 0
        for chain in ["packing", "wood", "sewing", "baking"]:
                for level in range(1, 7):
                        var item_id := "%s_%02d" % [chain, level]
                        var definition := registry.get_item(item_id)
                        var texture := SpriteLoader.load_sprite(definition.sprite_path) if definition != null else null
                        var ok := texture != null and texture.get_size() == Vector2(1024, 1024)
                        _check(ok, "item " + item_id)
                        loaded += int(ok)
        _check(loaded == 24, "all 24 item textures")
        for generator_id in ["workshop_box", "pantry"]:
                var definition := registry.get_generator(generator_id)
                for path in [definition.sprite_path, definition.sprite_ready_path, definition.sprite_empty_path]:
                        var texture := SpriteLoader.load_sprite(path)
                        _check(texture != null and texture.get_size() == Vector2(1024, 1024), "generator " + path)
        for layer in RoomLayers.DRAW_ORDER:
                var texture := SpriteLoader.load_sprite(RoomLayers.texture_path(layer))
                _check(texture != null and texture.get_size() == Vector2(1440, 1440), "room " + layer)
        var decor_loaded := 0
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        var decor_id := DecorDefinition.make_id(slot, variant)
                        var texture := SpriteLoader.load_sprite(RoomLayers.texture_path(decor_id))
                        var ok := texture != null and texture.get_size() == Vector2(1440, 1440)
                        _check(ok, "decor " + decor_id)
                        decor_loaded += int(ok)
        _check(decor_loaded == 15, "all 15 decor textures")
        var icons_loaded := 0
        for icon_name in ["board", "workshop", "inventory", "orders", "daily", "settings", "coin", "star", "experience", "repair", "decor", "rewarded", "cloud_save", "back", "close", "confirmed"]:
                        var texture := AppTheme.icon("icon_" + icon_name)
                        var ok := texture != null and texture.get_size() == Vector2(256, 256)
                        _check(ok, "icon " + icon_name)
                        icons_loaded += int(ok)
        _check(icons_loaded == 16, "all 16 UI icons")
        _check(BoardModel.CELL_COUNT == 48 and BoardModel.COLS == 6 and BoardModel.ROWS == 8, "board is 6x8")
        _check(GameState.SCHEMA_VERSION == 8 and SaveService.SCHEMA_VERSION_MAX == 8, "schema version remains 8")
        var measured_board_width: float = ui.get("board_view").BOARD_W
        _check(measured_board_width >= 720.0 * 0.88 and measured_board_width <= 720.0 * 0.92, "board width is 88-92 percent")
        _check(ProjectSettings.get_setting("application/config/icon") == "res://assets/icons/app_icon.png", "final app icon configured")
        var app_icon := SpriteLoader.load_sprite("res://assets/icons/app_icon.png")
        _check(app_icon != null and app_icon.get_size() == Vector2(1024, 1024), "final app icon 1024x1024")
        for path in ["res://assets/icons/launcher_main_192.png", "res://assets/icons/launcher_fg_432.png", "res://assets/icons/launcher_bg_432.png"]:
                _check(SpriteLoader.load_sprite(path) != null, "launcher " + path)


func _tutorial() -> void:
        _fresh(false)
        await _frames(10)
        var board_rect: Rect2 = (ui.get("board_view") as Control).get_global_rect()
        var hint_rect: Rect2 = (ui.get("tutorial_overlay").get("hint_panel") as Control).get_global_rect()
        var nav_rect: Rect2 = (ui.get("bottom_nav") as Control).get_global_rect()
        _check(board_rect.end.y <= hint_rect.position.y, "tutorial does not overlap board")
        _check(hint_rect.end.y <= nav_rect.position.y, "tutorial does not overlap bottom navigation")
        _check(nav_rect.end.y <= root.get_visible_rect().end.y, "bottom navigation fully visible")
        await _capture("00_tutorial")


func _pantry_states() -> void:
        var dialog: Window = ui.call("_top_visible_window")
        if dialog != null:
                dialog.hide()
                dialog.queue_free()
        await _frames(3)
        for state in ["ready", "normal", "empty"]:
                _fresh()
                if state == "normal":
                        GameState.try_use_generator("pantry")
                elif state == "empty":
                        for _i in range(30):
                                GameState.try_use_generator("pantry")
                await _frames(10)
                var expected_charges := {"ready": 30, "normal": 29, "empty": 0}
                _check(GameState.generator_display_charges("pantry") == expected_charges[state], "pantry charges " + state)
                var pantry_index: int = GameState.board.find_generator_index("pantry")
                var board_view = ui.get("board_view")
                var cell_view = board_view.cell_views[pantry_index]
                var texture: Texture2D = cell_view.gen_texture
                var expected_path := "res://assets/generators/pantry_%s.png" % state
                if state == "normal":
                        expected_path = "res://assets/generators/pantry.png"
                _check(texture != null and texture == SpriteLoader.load_sprite(expected_path), "pantry texture " + state)
                await _capture("12_pantry_" + state)


func _main_and_items() -> void:
        _fresh()
        for _i in range(5):
                GameState.try_use_generator("workshop_box")
        for _i in range(3):
                GameState.try_use_generator("pantry")
        await _frames(12)
        await _capture("01_main")
        await _capture("02_orders")
        _fresh()
        var representatives := ["packing_03", "wood_04", "sewing_05", "baking_04"]
        for i in range(representatives.size()):
                GameState.board.place_item(ItemInstance.new(representatives[i]), i)
        await _frames(8)
        await _capture("03_four_chains")
        _fresh()
        var index := 0
        for chain in ["packing", "wood", "sewing", "baking"]:
                for level in range(1, 7):
                        while GameState.board.get_cell(index).kind != BoardCell.Kind.EMPTY:
                                index += 1
                        GameState.board.place_item(ItemInstance.new("%s_%02d" % [chain, level]), index)
                        index += 1
        await _frames(8)
        await _capture("04_all_24_items")


func _room_and_decor() -> void:
        _fresh()
        GameState.economy.grant(0, 0, 1)
        ui.show_room(true)
        await _frames(10)
        await _capture("05_room_00_initial")
        var required_orders := [3, 6, 9, 12, 15, 18, 21, 24, 27, 30]
        for i in range(REPAIRS.size()):
                ui.call("_dev_complete_story_orders", required_orders[i])
                var result: Dictionary = GameState.try_repair(REPAIRS[i])
                _check(bool(result.ok), "repair " + REPAIRS[i])
                await _frames(8)
                await _capture("06_room_%02d_%s" % [i + 1, REPAIRS[i]])
        _check(GameState.room.is_finished(), "all ten repairs finished")
        for variant in ["sage", "terracotta", "craft"]:
                for slot in DecorDefinition.SLOTS:
                        var result: Dictionary = GameState.select_decor(DecorDefinition.make_id(slot, variant))
                        _check(bool(result.ok), "select %s %s" % [slot, variant])
                ui.show_room(true)
                await _frames(8)
                await _capture("07_room_" + variant)
                ui.show_decor(true)
                await _frames(8)
                await _capture("08_decor_" + variant)
                ui.show_decor(false)
        GameState.save_now()
        var revision: int = GameState.revision
        GameState.load_game()
        _check(GameState.room.is_finished(), "repair state survives load")
        _check(GameState.get_decor_visible_layers().size() == 5, "five decor choices survive load")
        _check(GameState.revision == revision, "load does not add revision")
        _check(GameState.get_equipped_decor("rug") == "rug_craft", "selected decor survives load")


func _panels() -> void:
        ui.show_room(false)
        _fresh()
        for _i in range(5):
                GameState.try_use_generator("workshop_box")
        for _i in range(3):
                GameState.try_use_generator("pantry")
        var moved := 0
        for i in range(BoardModel.CELL_COUNT):
                if moved == 2:
                        break
                if GameState.board.get_cell(i).kind == BoardCell.Kind.ITEM:
                        var result: Dictionary = GameState.move_board_item_to_inventory(i)
                        _check(bool(result.ok), "inventory move %d" % moved)
                        moved += 1
        ui.toggle_inventory(true)
        await _frames(8)
        await _capture("09_inventory")
        ui.toggle_inventory(false)
        ui.show_daily(true)
        await _frames(8)
        await _capture("10_daily_reward")
        ui.show_daily(false)
        ui.call("_open_settings")
        await _frames(8)
        await _capture("11_settings")


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_20261212")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(8)
        _verify_resources()
        await _tutorial()
        await _main_and_items()
        await _room_and_decor()
        await _panels()
        await _pantry_states()
        var report := {"checks": checks, "failures": failures, "count": checks.size()}
        var file := FileAccess.open("res://graphics_verification/work2_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("GRAPHICS_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
