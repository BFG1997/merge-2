extends SceneTree

const OUT := "res://graphics_verification/work8_screenshots"

var GameState
var ui: Control
var checks: Array = []
var failures := 0
var measurements: Dictionary = {}
var initial_room_rect := Rect2()
var finished_room_rect := Rect2()


func _initialize() -> void:
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK8_QA_FAIL: " + label)
        else:
                print("WORK8_QA_OK: " + label)


func _room_view() -> RoomView:
        return (ui.get("room_screen") as Control).get("room_view") as RoomView


func _save_floor_crop(image: Image, name: String) -> void:
        var view := _room_view()
        var fit := view.fitted_canvas_rect()
        fit.position += view.global_position
        var factor := fit.size.x / RoomLayers.CANVAS_SIZE
        var position := Vector2i((fit.position + Vector2(160, 760) * factor).round())
        var dimensions := Vector2i((Vector2(1120, 570) * factor).round())
        var crop := image.get_region(Rect2i(position, dimensions))
        crop.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_LANCZOS)
        var err := crop.save_png("%s/%s_floor_crop.png" % [OUT, name])
        _check(err == OK and crop.get_width() > 0, "runtime floor crop " + name)


func _capture(name: String, crop_floor := true) -> void:
        await create_timer(0.2).timeout
        var toast := ui.get("toast_label") as Label
        if toast != null:
                toast.visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == Vector2i(720, 1280), "screenshot " + name)
        if crop_floor:
                _save_floor_crop(image, name)
        var current := _room_view().get_global_rect()
        if GameState.room.is_finished():
                if not finished_room_rect.has_area():
                        finished_room_rect = current
                _check(current == finished_room_rect, name + ": finished room layout remains stable")
        else:
                _check(current == initial_room_rect, name + ": repair preserves room layout")
        _check(_room_view().missing_textures.is_empty(), name + ": all visible textures loaded")


func _complete_repair(repair_id: String) -> void:
        var definition: RepairDefinition = GameState.registry.get_repair(repair_id)
        GameState.orders.completed[definition.required_order_id] = {"completed_at": 0.0, "revision": 0}
        GameState.economy.grant(0, 0, definition.star_cost)
        var result: Dictionary = GameState.try_repair(repair_id)
        _check(bool(result.ok), "repair completed through GameState: " + repair_id)
        await _frames(5)


func _select_variant(variant: String) -> void:
        for slot in DecorDefinition.SLOTS:
                var decor_id := DecorDefinition.make_id(slot, variant)
                var result: Dictionary = GameState.select_decor(decor_id)
                _check(bool(result.ok), "decor selected: " + decor_id)
        await _frames(6)


func _capture_native(name: String, layers: Array[String], decor: Array[String] = []) -> void:
        var view := RoomView.new()
        root.add_child(view)
        view.position = Vector2.ZERO
        view.size = Vector2(1440, 1440)
        view.setup(layers, decor)
        await _frames(6)
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == Vector2i(1440, 1440), "native RoomView render " + name)
        _check(view.missing_textures.is_empty(), name + ": native textures loaded")
        var crop := image.get_region(Rect2i(160, 760, 1120, 570))
        _check(crop.save_png("%s/%s_crop.png" % [OUT, name]) == OK, "native floor crop " + name)
        root.remove_child(view)
        view.free()


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        GameState = root.get_node("GameState")
        GameState.use_isolated_demo_profile("graphics_qa_work8_20261216")
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        ui.call("_dev_fresh_profile")
        GameState.skip_tutorial()
        ui.show_room(true)
        await _frames(7)
        initial_room_rect = _room_view().get_global_rect()
        _check(_room_view().layers.has("boxes"), "initial workshop contains boxes")
        await _capture("04_runtime_initial_with_boxes")

        await _complete_repair("remove_boxes")
        _check(not _room_view().layers.has("boxes"), "workshop without boxes")
        await _capture("05_runtime_without_boxes")
        await _complete_repair("clean_floor")
        _check(_room_view().layers.has("floor_clean") and not _room_view().layers.has("floor_damaged"),
                "immediately after clean_floor: clean layer visible")
        await _capture("06_runtime_after_clean_floor")

        for repair_id in ["repair_walls", "repair_window", "install_table", "install_shelf",
                        "install_chair", "install_lamp", "install_plant", "finish_workshop"]:
                await _complete_repair(repair_id)
        _check(GameState.room.is_finished() and GameState.is_decor_unlocked(), "fully repaired workshop")
        _check(GameState.get_decor_visible_layers().has("rug_craft"), "Craft rug equipped")
        await _capture("07_runtime_fully_repaired_craft")
        await _select_variant("sage")
        _check(GameState.get_decor_visible_layers().has("rug_sage"), "Sage rug equipped")
        await _capture("08_runtime_sage")
        await _select_variant("terracotta")
        _check(GameState.get_decor_visible_layers().has("rug_terracotta"), "Terracotta rug equipped")
        await _capture("09_runtime_terracotta")

        ui.hide()
        root.size = Vector2i(1440, 1440)
        root.content_scale_size = Vector2i(1440, 1440)
        await _frames(8)
        await _capture_native("10_native_roomview_damaged",
                ["base", "floor_damaged", "walls_damaged", "window_damaged", "boxes"])
        await _capture_native("11_native_roomview_clean",
                ["base", "floor_clean", "walls_damaged", "window_damaged"])

        var report := {"checks": checks, "failures": failures, "count": checks.size(), "measurements": measurements}
        var file := FileAccess.open("res://graphics_verification/work8_runtime_checks.json", FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK8_QA_TOTAL: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)
