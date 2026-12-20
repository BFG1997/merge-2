extends SceneTree

const OUT := "res://graphics_verification/work11_screenshots"
const PROFILE_DIR := "graphics_qa_work11_20261217"
const FIRST_REPORT := "res://graphics_verification/work11_e2e_first.json"
const EXPECTED_REPORT := "res://graphics_verification/work11_restart_expected.json"
const FINAL_REPORT := "res://graphics_verification/work11_runtime_checks.json"

var gs
var ui: Control
var checks: Array = []
var failures := 0
var measurements: Dictionary = {}
var resume := false


func _initialize() -> void:
        resume = OS.get_cmdline_user_args().has("--resume")
        call_deferred("_run")


func _frames(count: int) -> void:
        for _i in range(count):
                await process_frame


func _check(ok: bool, label: String) -> void:
        checks.append({"check": label, "ok": ok})
        if not ok:
                failures += 1
                printerr("WORK11_QA_FAIL: " + label)
        else:
                print("WORK11_QA_OK: " + label)


func _capture(name: String, expected: Vector2i = Vector2i(720, 1280)) -> void:
        await create_timer(1.4).timeout
        (ui.get("toast_label") as Label).visible = false
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        var err := image.save_png("%s/%s.png" % [OUT, name])
        _check(err == OK and image.get_size() == expected, "screenshot " + name)


func _inside(inner: Rect2, outer: Rect2, eps := 1.0) -> bool:
        return inner.position.x >= outer.position.x - eps and inner.position.y >= outer.position.y - eps \
                        and inner.end.x <= outer.end.x + eps and inner.end.y <= outer.end.y + eps


func _record_layout(tag: String) -> void:
        var board = ui.get("board_view")
        var board_rect := Rect2(board.global_position, board.size * board.scale)
        var visible := root.get_visible_rect()
        var cards: Array = []
        for card in ui.get("order_cards"):
                if (card as Control).is_visible_in_tree():
                        cards.append({
                                "id": card.order_id,
                                "rect": (card as Control).get_global_rect(),
                                "requirements": card._req_slots.size(),
                                "stars": card.reward_star_icon.visible,
                        })
                        _check(not card.reward_star_icon.is_visible_in_tree(), tag + ": repeat card has no stars")
                        _check(card.name_label.text in ["Марта", "Тихон"], tag + ": customer name is human-readable")
        measurements[tag] = {
                "board": board_rect,
                "viewport": visible,
                "cards": cards,
                "info": (ui.get("info_area") as Control).get_global_rect(),
                "navigation": (ui.get("bottom_nav") as Control).get_global_rect(),
        }
        _check(cards.size() == 3, tag + ": three repeat cards")
        _check(_inside(board_rect, visible), tag + ": board inside viewport")
        _check(board.cell_views.size() == 48, tag + ": 48 cells")
        for i in range(board.cell_views.size()):
                var cell := board.cell_views[i] as Control
                var rect := Rect2(cell.global_position, cell.size * board.scale)
                _check(_inside(rect, visible), tag + ": cell %02d visible" % i)
        for region_name in ["orders_row", "info_area", "bottom_nav"]:
                var region := ui.get(region_name) as Control
                _check(not board_rect.intersects(region.get_global_rect()), tag + ": board clear of " + region_name)


func _place_requirements(order: OrderDefinition) -> void:
        for requirement in order.get_requirements():
                var iid := String(requirement.get("item_id", ""))
                var missing: int = int(requirement.get("count", 0)) - gs.board.count_items_of(iid)
                for _i in range(maxi(missing, 0)):
                        for cell in range(BoardModel.CELL_COUNT):
                                if gs.board.is_empty(cell):
                                        gs.board.place_item(ItemInstance.new(iid), cell)
                                        break


func _fulfill_first() -> Dictionary:
        var card = ui.get("order_cards")[0]
        var oid := String(card.order_id)
        var order: OrderDefinition = gs.orders.get_order(oid)
        _place_requirements(order)
        await _frames(3)
        _check(not card.give_button.disabled, oid + ": ready button enabled")
        var result: Dictionary = gs.fulfill_order(oid)
        _check(bool(result.ok), oid + ": fulfilled through GameState")
        _check(int(result.get("reward", {}).get("stars", -1)) == 0, oid + ": zero stars")
        await _frames(4)
        _check(gs.orders.active_window().size() == 3 and not gs.orders.active_window().has(oid),
                oid + ": exactly one replacement in three-card window")
        return result


func _find_two_requirements() -> void:
        for _step in range(30):
                for card in ui.get("order_cards"):
                        if card.is_visible_in_tree() and card._req_slots.size() == 2:
                                return
                await _fulfill_first()


func _resume_profile() -> void:
        var platform := LocalPlatformService.new("demo_local")
        platform.base_dir = "user://" + PROFILE_DIR
        platform.initialize()
        gs.platform = platform
        gs.save_service = SaveService.new(platform)
        gs.save_service.saved.connect(gs._on_saved)
        gs.cloud.notify_profile_changed()
        gs.load_game()


func _run() -> void:
        DirAccess.make_dir_recursive_absolute(OUT)
        gs = root.get_node("GameState")
        if resume:
                await _run_resume()
                return
        gs.use_isolated_demo_profile(PROFILE_DIR)
        gs.skip_tutorial()
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(8)
        ui._dev_complete_story_orders(30)
        await _frames(6)
        _check(gs.orders.story_finished() and gs.orders.next_story_number() == 31,
                "story complete with pointer 31")
        _check(gs.player.coins == 6555 and gs.player.xp == 1529, "story rewards remain 6555/1529")
        _check(gs.orders.active_window().size() == 3, "repeat window appears immediately after story_30")
        _check((ui.get("all_done_label") as Control).is_visible_in_tree() == false,
                "story completion message does not block repeats")
        _record_layout("after_story")
        await _capture("01_after_story_720x1280")
        await _capture("02_three_repeat_orders")

        var first = ui.get("order_cards")[0]
        var first_id := String(first.order_id)
        var first_order: OrderDefinition = gs.orders.get_order(first_id)
        _place_requirements(first_order)
        await _frames(4)
        _check(not first.give_button.disabled, "first repeat order is ready")
        await _capture("03_ready_repeat_order")
        var coins_before: int = gs.player.coins
        var xp_before: int = gs.player.xp
        var stars_before: int = gs.player.stars
        var result: Dictionary = gs.fulfill_order(first_id)
        _check(bool(result.ok), "ready repeat fulfilled")
        _check(gs.player.coins == coins_before + first_order.reward_coins \
                        and gs.player.xp == xp_before + first_order.reward_xp \
                        and gs.player.stars == stars_before,
                "repeat grants saved coins/xp and no stars")
        await _frames(5)
        await _capture("05_after_fulfill")

        await _find_two_requirements()
        await _frames(4)
        var found_two := false
        for card in ui.get("order_cards"):
                if card.is_visible_in_tree() and card._req_slots.size() == 2:
                        found_two = true
        _check(found_two, "two-requirement repeat card found")
        await _capture("04_two_requirements")
        await _fulfill_first()
        await _fulfill_first()
        gs.save_now()
        var expected := {
                "active": gs.orders.to_dict().repeat.active,
                "seed": gs.orders.repeat_seed,
                "next_number": gs.orders.repeat_next_number,
                "completed_count": gs.orders.repeat_completed_count(),
                "coins": gs.player.coins,
                "xp": gs.player.xp,
                "stars": gs.player.stars,
                "story_completed": gs.orders.completed_count(),
        }
        var expected_file := FileAccess.open(EXPECTED_REPORT, FileAccess.WRITE)
        expected_file.store_string(JSON.stringify(expected, "\t"))
        expected_file.close()
        _record_layout("main_720x1280")
        await _capture("07_main_720x1280")
        root.size = Vector2i(540, 960)
        await _frames(10)
        _record_layout("compact_540x960")
        await _capture("08_compact_540x960", Vector2i(540, 960))
        var first_report := {"checks": checks, "failures": failures, "count": checks.size(), "expected": expected}
        var file := FileAccess.open(FIRST_REPORT, FileAccess.WRITE)
        file.store_string(JSON.stringify(first_report, "\t"))
        file.close()
        print("WORK11_QA_FIRST: %d checks, %d failures" % [checks.size(), failures])
        quit(0 if failures == 0 else 1)


func _run_resume() -> void:
        _resume_profile()
        root.size = Vector2i(720, 1280)
        root.content_scale_size = Vector2i(720, 1280)
        ui = load("res://scenes/main/main.tscn").instantiate() as Control
        root.add_child(ui)
        await _frames(10)
        var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXPECTED_REPORT))
        _check(not bool(gs.is_new_game), "isolated profile loaded after actual project restart")
        _check(JSON.parse_string(JSON.stringify(gs.orders.to_dict().repeat.active)) == expected.get("active", []),
                "active repeat records are identical after restart")
        _check(gs.orders.repeat_seed == int(expected.get("seed", 0)) \
                        and gs.orders.repeat_next_number == int(expected.get("next_number", 0)),
                "seed and next generation number survive restart")
        _check(gs.orders.repeat_completed_count() == int(expected.get("completed_count", -1)),
                "completed repeat counter survives restart")
        _check(gs.player.coins == int(expected.get("coins", -1)) and gs.player.xp == int(expected.get("xp", -1)) \
                        and gs.player.stars == int(expected.get("stars", -1)),
                "currencies survive restart without duplicate rewards")
        _check(gs.orders.completed_count() == 30 and gs.orders.next_story_number() == 31,
                "story progress is unchanged after repeats and restart")
        _record_layout("after_restart")
        await _capture("06_same_profile_after_restart")
        var first: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIRST_REPORT))
        var all_checks: Array = first.get("checks", [])
        all_checks.append_array(checks)
        var total_failures := int(first.get("failures", 0)) + failures
        var report := {"checks": all_checks, "failures": total_failures, "count": all_checks.size(),
                "measurements": measurements, "restart_verified": total_failures == 0}
        var file := FileAccess.open(FINAL_REPORT, FileAccess.WRITE)
        file.store_string(JSON.stringify(report, "\t"))
        file.close()
        print("WORK11_QA_TOTAL: %d checks, %d failures" % [all_checks.size(), total_failures])
        quit(0 if total_failures == 0 else 1)
