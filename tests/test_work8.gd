extends "res://tests/test_work7.gd"

const FLOOR_INSIDE_POINTS: Array[Vector2i] = [
        Vector2i(742, 870), Vector2i(500, 940), Vector2i(980, 940),
        Vector2i(260, 1008), Vector2i(1180, 1008), Vector2i(720, 1050),
        Vector2i(400, 1130), Vector2i(900, 1130), Vector2i(530, 1110),
        Vector2i(680, 1180), Vector2i(600, 1200), Vector2i(720, 1275),
]
const FLOOR_OUTSIDE_POINTS: Array[Vector2i] = [
        Vector2i(720, 800), Vector2i(720, 830), Vector2i(180, 1008),
        Vector2i(1260, 1008), Vector2i(250, 1210), Vector2i(1190, 1210),
        Vector2i(720, 1320), Vector2i(100, 1300),
]


func _run_work7() -> void:
        await super()
        await _run_work8()


func _run_work8() -> void:
        _header("UI Polish 1.1: единый контур пола и совмещение слоёв")
        _test_work8_floor_resources()
        await _test_work8_floor_transition()


func _test_work8_floor_resources() -> void:
        _current = "work8_floor_resources"
        var images: Dictionary = {}
        for layer in ["floor_damaged", "floor_clean"]:
                var path := RoomLayers.texture_path(layer)
                check(FileAccess.file_exists(path), layer + ": PNG существует")
                var texture := SpriteLoader.load_sprite(path)
                check(texture != null and texture.get_size() == Vector2(1440, 1440),
                        layer + ": текстура загружается в размере 1440×1440")
                var image := texture.get_image() if texture != null else null
                check(image != null and image.get_size() == Vector2i(1440, 1440) \
                                and image.get_format() == Image.FORMAT_RGBA8,
                        layer + ": исходный PNG RGBA 1440×1440")
                if image != null:
                        images[layer] = image
        if images.size() != 2:
                return
        var damaged: Image = images["floor_damaged"]
        var clean: Image = images["floor_clean"]
        var damaged_data := damaged.get_data()
        var clean_data := clean.get_data()
        var alpha_mismatches := 0
        var transparent_holes := 0
        if damaged_data.size() == clean_data.size():
                for index in range(3, damaged_data.size(), 4):
                        if damaged_data[index] != clean_data[index]:
                                alpha_mismatches += 1
        else:
                alpha_mismatches = -1
        check(alpha_mismatches == 0, "повреждённый и чистый пол имеют побайтово одинаковую alpha-маску")
        for point in FLOOR_INSIDE_POINTS:
                var da := damaged.get_pixel(point.x, point.y).a8
                var ca := clean.get_pixel(point.x, point.y).a8
                if da < 250 or ca < 250:
                        transparent_holes += 1
                check(da == 255 and ca == 255,
                        "контрольная точка пола %s заполнена в обоих состояниях" % point)
        check(transparent_holes == 0, "внутри контура пола нет незаполненных контрольных точек")
        for point in FLOOR_OUTSIDE_POINTS:
                check(damaged.get_pixel(point.x, point.y).a8 == 0 \
                                and clean.get_pixel(point.x, point.y).a8 == 0,
                        "точка вне комнаты %s прозрачна в обоих состояниях" % point)
        check(damaged.get_pixel(720, 1050) != clean.get_pixel(720, 1050),
                "очистка меняет внешний вид досок при неизменной геометрии")

        var base_texture := SpriteLoader.load_sprite(RoomLayers.texture_path("base"))
        var base := base_texture.get_image() if base_texture != null else null
        check(base != null and base.get_size() == Vector2i(1440, 1440) \
                        and base.detect_alpha() == Image.ALPHA_NONE,
                "base остаётся полностью непрозрачным 1440×1440")
        check(RoomLayers.DRAW_ORDER.size() == 14, "в комнате по-прежнему 14 базовых слоёв")
        for layer in RoomLayers.DRAW_ORDER:
                var texture := SpriteLoader.load_sprite(RoomLayers.texture_path(layer))
                check(texture != null and texture.get_size() == Vector2(1440, 1440),
                        "базовый слой доступен: " + layer)
        var decor_count := 0
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        var decor_id := DecorDefinition.make_id(slot, variant)
                        var texture := SpriteLoader.load_sprite(RoomLayers.texture_path(decor_id))
                        check(texture != null and texture.get_size() == Vector2(1440, 1440),
                                "вариант декора доступен: " + decor_id)
                        decor_count += 1
        check(decor_count == 15, "загружены все 15 вариантов декора")
        var composed := RoomLayers.compose_layers(
                ["base", "floor_clean", "walls_repaired", "table", "chair", "boxes"], ["rug_sage"])
        check(composed.find("floor_clean") < composed.find("walls_repaired"),
                "стены закрывают перекрывающий запас пола")
        check(composed.find("floor_clean") < composed.find("rug_sage") \
                        and composed.find("rug_sage") < composed.find("table") \
                        and composed.find("rug_sage") < composed.find("chair"),
                "ковёр остаётся над полом и под мебелью")


func _test_work8_floor_transition() -> void:
        _current = "work8_floor_transition"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        ui.show_room(true)
        await _frames(5)
        var room: Control = ui.get("room_screen")
        var view := room.get("room_view") as RoomView
        var initial_fit := view.fitted_canvas_rect()
        var initial_rect := view.get_global_rect()
        check(view.layers.has("floor_damaged") and not view.layers.has("floor_clean"),
                "начальная мастерская показывает повреждённый пол")
        for repair_id in ["remove_boxes", "clean_floor"]:
                var definition: RepairDefinition = gs.registry.get_repair(repair_id)
                gs.orders.completed[definition.required_order_id] = {"completed_at": 0.0, "revision": 0}
                gs.economy.grant(0, 0, definition.star_cost)
                var result: Dictionary = gs.try_repair(repair_id)
                check(bool(result.ok), "штатно выполнен ремонт: " + repair_id)
                await _frames(3)
        check(view.layers.has("floor_clean") and not view.layers.has("floor_damaged"),
                "clean_floor переключает только состояние пола")
        check(view.fitted_canvas_rect() == initial_fit and view.get_global_rect() == initial_rect \
                        and view.scale == Vector2.ONE,
                "переключение пола не меняет размер, позицию и масштаб RoomView")
        check(not view.layers.has("boxes"), "после remove_boxes коробки скрыты")
        ui.show_room(false)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
