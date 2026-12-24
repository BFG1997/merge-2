extends "res://tests/test_work10.gd"

const WORK11_DIR_BASE := 110000
const WORK11_GENERATIONS := 1000
# Только для UI после истории. В первом окне есть оба персонажа,
# одно требование у Тихона и по два у Тихона и Марты (профиль profile-0).
const REPEAT_UI_SEED := 285112954378191079


func _run_work10() -> void:
        await super()
        await _run_work11()


func _run_work11() -> void:
        _header("Work 11: бесконечные повторяющиеся заказы")
        _test_work11_generation_and_determinism()
        _test_work11_atomic_fulfill()
        _test_work11_long_generation()
        _test_work11_save_cloud_and_reset()
        _test_work11_legacy_schema8()
        _test_work11_ads()
        await _test_work11_ui()


func _work11_service(profile_key: String = "work11-fixed-profile") -> OrderService:
        var reg := _registry()
        var svc := OrderService.new(reg, ProgressionService.new())
        svc.reset(profile_key)
        for n in range(1, 31):
                svc.completed["story_%02d" % n] = {"completed_at": 0.0, "revision": 0}
        return svc


func _work11_add_missing(board: BoardModel, requirements: Array) -> void:
        for requirement in requirements:
                var iid := String(requirement.get("item_id", ""))
                var missing := int(requirement.get("count", 0)) - board.count_items_of(iid)
                for _i in range(maxi(missing, 0)):
                        var cell := board.first_empty_index()
                        if cell >= 0:
                                board.place_item(ItemInstance.new(iid), cell)


func _work11_finished_state(label: String) -> Node:
        _dir_counter += 1
        var dir := "user://work11_%s_%d" % [label, _dir_counter + WORK11_DIR_BASE]
        var gs: Node = _make_state(dir, true)
        gs.skip_tutorial()
        _gs_complete_orders(gs, 30)
        return gs


func _test_work11_generation_and_determinism() -> void:
        _current = "work11_generation"
        var gs: Node = _make_state()
        check(gs.orders.active_window().size() == 3, "до истории сохраняется окно из трёх сюжетных заказов")
        check(gs.orders.repeat_orders.is_empty(), "новый профиль не получает повторяющиеся заказы")
        check(gs.registry.orders.size() == 30, "динамические заказы не меняют реестр 30 сюжетных ресурсов")
        var story_coins := 0
        var story_xp := 0
        var story_stars := 0
        for n in range(1, 31):
                var def: OrderDefinition = gs.registry.get_order("story_%02d" % n)
                story_coins += def.reward_coins
                story_xp += def.reward_xp
                story_stars += def.reward_stars
        check(story_coins == 6555 and story_xp == 1529 and story_stars == 10,
                "сюжетный баланс остаётся 6555/1529/10")
        _drop_state(gs)

        var svc := _work11_service()
        var window := svc.active_window()
        check(window.size() == 3, "после story_30 автоматически созданы три заказа")
        check(svc.next_story_number() == 31 and svc.story_finished(), "указатель и признак завершения истории не изменены")
        check(svc.repeat_seed > 0 and svc.repeat_next_number == 4, "seed и следующий номер сохраняемы")
        var ids := {}
        var signatures := {}
        for oid in window:
                var order := svc.get_order(oid)
                check(order != null and not order.is_story, "%s: is_story=false" % oid)
                check(not ids.has(oid) and oid.begins_with("repeat_"), "%s: уникальный отдельный ID" % oid)
                ids[oid] = true
                check(order.generation_number >= 1 and order.status == "active", "%s: номер и активное состояние" % oid)
                check(order.reward_stars == 0, "%s: нулевая награда звёздами" % oid)
                check(order.reward_coins > 0 and order.reward_xp > 0, "%s: монеты и опыт положительны" % oid)
                check(order.character_name in ["Марта", "Тихон"], "%s: существующий заказчик" % oid)
                check(order.get_requirements().size() >= 1 and order.get_requirements().size() <= 2,
                        "%s: одно или два требования" % oid)
                var signature := String(svc.get_repeat_record(oid).get("signature", ""))
                check(not signatures.has(signature), "%s: содержимое не дублирует активный шаблон" % oid)
                signatures[signature] = true
                for requirement in order.get_requirements():
                        var iid := String(requirement.get("item_id", ""))
                        var item: ItemDefinition = svc.registry.get_item(iid)
                        check(item != null and svc.registry.source_generator_for_item("%s_01" % item.chain) != null,
                                "%s: предмет %s достижим существующим генератором" % [oid, iid])
                        check(ResourceLoader.exists(item.sprite_path) and load(item.sprite_path) is Texture2D,
                                "%s: иконка %s загружается" % [oid, iid])
        var first_state := JSON.stringify(svc.to_dict().get("repeat", {}))
        for _i in range(10):
                svc.active_window()
        check(JSON.stringify(svc.to_dict().get("repeat", {})) == first_state,
                "повторная инициализация и чтение окна не создают заказы")
        var restored := _work11_service()
        restored.apply_dict(svc.to_dict())
        check(JSON.stringify(restored.to_dict().get("repeat", {})) == first_state,
                "roundtrip сохраняет активные записи и награды без перегенерации")
        var same_seed := _work11_service()
        same_seed.active_window()
        check(JSON.stringify(same_seed.to_dict().get("repeat", {})) == first_state,
                "одинаковый profile seed даёт идентичную начальную последовательность")


func _test_work11_atomic_fulfill() -> void:
        _current = "work11_atomic"
        var svc := _work11_service("work11-atomic-profile")
        var board := BoardModel.new()
        var player := PlayerProfile.new()
        var economy := EconomyService.new(player)
        var oid := String(svc.active_window()[0])
        var order := svc.get_order(oid)
        var requirements := order.get_requirements()
        var final_requirement: Dictionary = requirements.back()
        for i in range(requirements.size() - 1):
                _work11_add_missing(board, [requirements[i]])
        var partial_count := int(final_requirement.get("count", 1)) - 1
        for _i in range(partial_count):
                board.place_item(ItemInstance.new(String(final_requirement.item_id)), board.first_empty_index())
        var before := board.to_dict()
        var failed := svc.fulfill(oid, board, economy, 1)
        check(not bool(failed.ok) and String(failed.reason) == "missing_items", "неполный повторяющийся заказ отклонён")
        check(board.to_dict() == before, "неполный заказ не списывает часть предметов")
        check(player.coins == 0 and player.xp == 0 and player.stars == 0, "до выполнения награды нет")
        check(svc.repeat_completed_count() == 0 and not svc.is_completed(oid), "неполный заказ не отмечен выполненным")
        _work11_add_missing(board, requirements)
        var old_window := svc.active_window()
        var result := svc.fulfill(oid, board, economy, 2)
        check(bool(result.ok), "полный повторяющийся заказ выполнен")
        check(int(result.reward.get("stars", -1)) == 0 and player.stars == 0, "выполнение не даёт сюжетных звёзд")
        check(player.coins == order.reward_coins and player.xp == order.reward_xp, "сохранённая награда выдана точно")
        check(svc.repeat_completed_count() == 1 and svc.is_completed(oid), "счётчик и защита от дубля обновлены")
        var new_window := svc.active_window()
        check(new_window.size() == 3 and not new_window.has(oid), "место выполненного занял ровно один новый заказ")
        var added := 0
        for value in new_window:
                if not old_window.has(value):
                        added += 1
        check(added == 1, "в окне ровно один новый ID")
        check(svc.repeat_next_number == 5, "следующий номер увеличен ровно на одну генерацию")
        _work11_add_missing(board, requirements)
        var coins_after := player.coins
        var xp_after := player.xp
        var board_after := board.to_dict()
        var duplicate := svc.fulfill(oid, board, economy, 3)
        check(not bool(duplicate.ok) and String(duplicate.reason) == "already_completed", "повторный callback отклонён")
        check(player.coins == coins_after and player.xp == xp_after and player.stars == 0, "повторный callback не даёт награду")
        check(board.to_dict() == board_after, "повторный callback не списывает предметы")
        check(svc.repeat_completed_count() == 1 and svc.repeat_next_number == 5, "повторный callback не создаёт заказы")
        check(svc.completed_count() == 30 and svc.next_story_number() == 31, "повтор не меняет сюжетный прогресс")


func _test_work11_long_generation() -> void:
        _current = "work11_long_generation"
        var svc := _work11_service("work11-long-profile")
        var board := BoardModel.new()
        var player := PlayerProfile.new()
        var economy := EconomyService.new(player)
        var chains := {}
        var two_requirements := 0
        var level_six := 0
        var previous_signature := ""
        var examples := {}
        for generation in range(WORK11_GENERATIONS):
                var window := svc.active_window()
                check(window.size() <= 3, "генерация %04d: активных не больше трёх" % generation)
                var oid := String(window[0])
                var order := svc.get_order(oid)
                var record := svc.get_repeat_record(oid)
                check(order != null and not order.is_story and order.reward_stars == 0,
                        "генерация %04d: корректный тип и ноль звёзд" % generation)
                var requirements := order.get_requirements()
                check(requirements.size() >= 1 and requirements.size() <= 2,
                        "генерация %04d: 1–2 разных требования" % generation)
                if requirements.size() == 2:
                        two_requirements += 1
                var signature := String(record.get("signature", ""))
                check(signature != previous_signature, "генерация %04d: шаблон не повторяется подряд" % generation)
                previous_signature = signature
                var active_signatures := {}
                for active_id in window:
                        var active_signature := String(svc.get_repeat_record(active_id).get("signature", ""))
                        check(not active_signatures.has(active_signature),
                                "генерация %04d: нет одинаковых активных заказов" % generation)
                        active_signatures[active_signature] = true
                var unique_items := {}
                var expensive := 0
                for requirement in requirements:
                        var iid := String(requirement.get("item_id", ""))
                        var count := int(requirement.get("count", 0))
                        var item: ItemDefinition = svc.registry.get_item(iid)
                        check(item != null and count >= 1 and count <= 3 and not unique_items.has(iid),
                                "генерация %04d: существующий предмет %s, объединённое количество" % [generation, iid])
                        unique_items[iid] = true
                        chains[String(item.chain)] = true
                        if item.level >= 5:
                                expensive += count
                        if item.level == 6:
                                level_six += 1
                        check(svc._repeat_item_reachable(iid),
                                "генерация %04d: %s достижим по merge-правилам" % [generation, iid])
                        if not examples.has(item.level) and count == 1 and requirements.size() == 1:
                                examples[item.level] = {"coins": order.reward_coins, "xp": order.reward_xp}
                check(expensive <= 1, "генерация %04d: нет нескольких дорогих предметов 5–6 уровней" % generation)
                _work11_add_missing(board, requirements)
                var result := svc.fulfill(oid, board, economy, generation)
                check(bool(result.ok), "генерация %04d: выполняется через общий OrderService" % generation)
                check(board.count_items() == 0, "генерация %04d: списано точное количество" % generation)
        check(svc.repeat_completed_count() == WORK11_GENERATIONS, "длительный прогон: 1000 выполненных заказов")
        check(svc.repeat_next_number == WORK11_GENERATIONS + 4, "длительный прогон: номера не переиспользуются")
        check(chains.size() == 4, "длительный прогон использует все четыре цепочки")
        check(two_requirements > 0 and level_six > 0, "есть составные и редкие сложные заказы")
        check(player.stars == 0, "1000 повторяющихся заказов не дали ни одной звезды")
        for level in [1, 3, 6]:
                check(examples.has(level), "пример награды для уровня %d найден" % level)
                if examples.has(level):
                        print("WORK11_REWARD level=%d coins=%d xp=%d" % [level, examples[level].coins, examples[level].xp])
        print("WORK11_LONG generated=%d two_requirements=%d level6=%d coins=%d xp=%d" % [
                WORK11_GENERATIONS, two_requirements, level_six, player.coins, player.xp])


func _test_work11_save_cloud_and_reset() -> void:
        _current = "work11_save_cloud_reset"
        var gs := _work11_finished_state("save")
        var dir := String(gs.test_save_dir)
        var active_before := JSON.stringify(gs.orders.to_dict().get("repeat", {}).get("active", []))
        var next_before: int = gs.orders.repeat_next_number
        var revision_before: int = gs.revision
        var saves_before: int = gs.stats.total_saves
        for _i in range(5):
                gs.orders.active_window()
        check(gs.orders.repeat_next_number == next_before and gs.revision == revision_before \
                        and gs.stats.total_saves == saves_before,
                "открытие/чтение окна не создаёт сохранений и генераций")
        gs.save_now()
        var mock := MockCloudSaveProvider.new()
        gs.set_cloud_provider(mock)
        check(bool(gs.cloud_check().get("ok", false)), "облачная подготовка выполнена")
        check(bool(gs.cloud_upload(false).get("ok", false)), "snapshot с repeat отправлен в облако")
        check(String(gs.cloud.status) == CloudSaveService.STATUS_SYNCED, "verify полного snapshot завершился synced")
        var sent: Dictionary = JSON.parse_string(mock.cloud_data)
        check(sent.get("orders", {}).has("repeat"), "облачный snapshot содержит orders.repeat")
        check(JSON.parse_string(active_before) == sent.get("orders", {}).get("repeat", {}).get("active", []),
                "облачный verify учитывает активные повторяющиеся заказы")
        var cloud_text := mock.cloud_data
        _drop_state(gs)

        var restored: Node = _make_state(dir)
        check(not bool(restored.is_new_game), "профиль с повторяющимися заказами загружен")
        check(JSON.parse_string(active_before) == restored.orders.to_dict().get("repeat", {}).get("active", []),
                "перезапуск сохраняет те же активные заказы")
        check(restored.orders.repeat_next_number == next_before, "перезапуск не перебрасывает заказы")
        var oid := String(restored.orders.active_window()[0])
        var order: OrderDefinition = restored.orders.get_order(oid)
        _place_requirements(restored, order)
        check(bool(restored.fulfill_order(oid).ok), "повторяющийся заказ выполнен после перезапуска")
        check(restored.orders.repeat_completed_count() == 1, "счётчик выполненных увеличен")
        restored.save_now()
        var active_after := JSON.stringify(restored.orders.to_dict().get("repeat", {}).get("active", []))
        _drop_state(restored)
        var again: Node = _make_state(dir)
        check(again.orders.repeat_completed_count() == 1 and again.orders.repeat_completed.has(oid),
                "счётчик и завершённый ID восстановлены")
        check(JSON.parse_string(active_after) == again.orders.to_dict().get("repeat", {}).get("active", []),
                "новое окно после выполнения тоже переживает перезапуск")
        _place_requirements(again, order)
        var coins_before: int = again.player.coins
        var board_before: Array = again.board.to_dict()
        var duplicate: Dictionary = again.fulfill_order(oid)
        check(not bool(duplicate.ok) and String(duplicate.reason) == "already_completed", "завершённый ID защищён после загрузки")
        check(again.player.coins == coins_before and again.board.to_dict() == board_before,
                "защита после загрузки не даёт награду и не списывает предметы")
        var reset_mock := MockCloudSaveProvider.new()
        reset_mock.cloud_data = cloud_text
        again.set_cloud_provider(reset_mock)
        again.reset_progress()
        check(again.orders.repeat_orders.is_empty() and again.orders.repeat_completed_count() == 0 \
                        and again.orders.repeat_next_number == 1,
                "reset очищает локальное состояние повторяющихся заказов")
        check(again.orders.active_window().has("story_01") and not again.orders.story_finished(),
                "reset возвращает сюжет к началу")
        check(reset_mock.cloud_data == cloud_text and reset_mock.delete_calls == 0 and reset_mock.write_calls == 0,
                "reset не удаляет и не перезаписывает облако")
        _drop_state(again)


func _test_work11_legacy_schema8() -> void:
        _current = "work11_legacy_schema8"
        var gs := _work11_finished_state("legacy_done")
        var dir := String(gs.test_save_dir)
        var expected := JSON.stringify(gs.orders.to_dict().get("repeat", {}).get("active", []))
        gs.save_now()
        _drop_state(gs)
        var p := _platform_for(dir)
        var legacy := _read_json(p, SaveService.FILE_MAIN)
        legacy.get("orders", {}).erase("repeat")
        check(int(legacy.get("meta", {}).get("schema_version", 0)) == 8, "старый профиль остаётся схемой 8")
        check(_write_json(p, SaveService.FILE_MAIN, legacy), "старый schema8 без repeat записан")
        var restored: Node = _make_state(dir)
        check(not bool(restored.is_new_game) and restored.orders.completed_count() == 30,
                "старый завершённый профиль загружен без сброса")
        check(restored.orders.active_window().size() == 3 and restored.orders.repeat_next_number == 4,
                "старый завершённый профиль один раз инициализирует три заказа")
        check(JSON.stringify(restored.orders.to_dict().get("repeat", {}).get("active", [])) == expected,
                "инициализация старого профиля детерминирована")
        restored.save_now()
        _drop_state(restored)
        var second: Node = _make_state(dir)
        check(JSON.parse_string(expected) == second.orders.to_dict().get("repeat", {}).get("active", []) \
                        and second.orders.repeat_next_number == 4,
                "повторный запуск старого профиля не создаёт лишние заказы")
        var damaged := _read_json(p, SaveService.FILE_MAIN)
        var active: Array = damaged.get("orders", {}).get("repeat", {}).get("active", [])
        active.append({"id": "repeat_999999", "unknown": true})
        active.append("повреждённая запись")
        check(_write_json(p, SaveService.FILE_MAIN, damaged), "повреждённые repeat-записи записаны для проверки")
        _drop_state(second)
        var repaired: Node = _make_state(dir)
        check(not bool(repaired.is_new_game) and repaired.orders.completed_count() == 30,
                "повреждённые repeat-записи не роняют весь профиль")
        check(repaired.orders.active_window().size() == 3, "неизвестные записи безопасно заменены валидными")
        check(repaired.orders.repeat_next_number >= 1000000, "повреждённый высокий номер не позволяет переиспользовать ID")
        _drop_state(repaired)

        _dir_counter += 1
        var unfinished_dir := "user://work11_legacy_open_%d" % (_dir_counter + WORK11_DIR_BASE)
        var unfinished: Node = _make_state(unfinished_dir, true)
        _gs_complete_orders(unfinished, 12)
        unfinished.save_now()
        _drop_state(unfinished)
        var up := _platform_for(unfinished_dir)
        var old_open := _read_json(up, SaveService.FILE_MAIN)
        old_open.get("orders", {}).erase("repeat")
        _write_json(up, SaveService.FILE_MAIN, old_open)
        var open_state: Node = _make_state(unfinished_dir)
        check(not bool(open_state.is_new_game) and open_state.orders.completed_count() == 12,
                "старая незавершённая история продолжена с того же места")
        check(open_state.orders.repeat_orders.is_empty() and not open_state.orders.story_finished(),
                "старая незавершённая история не получает повторы преждевременно")
        check(open_state.orders.active_window().has("story_13"), "сюжетное окно старого профиля сохранено")
        _drop_state(open_state)


func _test_work11_ads() -> void:
        _current = "work11_ads"
        var gs := _work11_finished_state("ads")
        var mock := _stage9_mock(MockAdsProvider.SCENARIO_INTERSTITIAL_SUCCESS)
        gs.set_ads_provider(mock)
        gs.set_ads_ui_safe(true)
        var oid := String(gs.orders.active_window()[0])
        _place_requirements(gs, gs.orders.get_order(oid))
        check(bool(gs.fulfill_order(oid).ok), "реклама: повторяющийся заказ выполнен")
        check(mock.interstitial_calls == 0 and gs.ads.interstitials_shown == 0,
                "повторяющийся заказ не запускает дополнительный interstitial")
        check(gs.ads.last_interstitial_unix == 0.0 and not gs.ads.has_active_request(),
                "повтор не меняет timestamp и не оставляет рекламный запрос")
        mock.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        var coins_before: int = gs.player.coins
        var rewarded: Dictionary = gs.show_rewarded()
        check(bool(rewarded.ok), "rewarded по-прежнему запускается")
        mock.mock_complete_rewarded(String(rewarded.get("request_id", "")))
        check(gs.player.coins == coins_before + 50 and gs.ads.rewarded_completed == 1,
                "подтверждённый rewarded даёт ровно 50 монет один раз")
        _drop_state(gs)


func _check_repeat_ui_window(gs: Node) -> void:
        var characters := {}
        var sizes := {}
        for id in gs.orders.active_window():
                var order: OrderDefinition = gs.orders.get_order(id)
                characters[order.character_id] = true
                sizes[order.get_requirements().size()] = true
                print("repeat UI ", id, " ", order.character_id, " ", gs.orders.get_repeat_record(id).signature)
        check(characters.has("marta") and characters.has("tikhon"), "UI повторов: Марта и Тихон")
        check(sizes.has(1) and sizes.has(2), "UI повторов: одно и два требования")


func _test_work11_ui() -> void:
        _current = "work11_ui"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        gs.orders.repeat_seed = REPEAT_UI_SEED
        _gs_complete_orders(gs, 30)
        await _frames(5)
        _check_repeat_ui_window(gs)
        check(gs.orders.active_window().size() == 3, "UI: после story_30 доступны три повторяющихся заказа")
        check((ui.get("all_done_label") as Control).is_visible_in_tree() == false,
                "UI: сообщение о завершении не заменяет заказы")
        check((ui.get("repair_hint") as Control).is_visible_in_tree() == false,
                "UI: пустая подсказка конца истории не показана")
        _work9_check_orders_geometry(ui, "work11 repeat 720x1280", gs)
        var first = ui.get("order_cards")[0]
        var old_id := String(first.order_id)
        check(first.name_label.text in ["Марта", "Тихон"] and first.name_label.text.find("repeat_") == -1,
                "UI: человекочитаемое имя без технического ID")
        check(not first.star_icon.is_visible_in_tree() and not first.reward_star_icon.is_visible_in_tree(),
                "UI: звёзды не отображаются")
        check(first.give_button.text.find("Выдать") != -1 and first.give_button.disabled,
                "UI: кнопка «Выдать» неготового заказа disabled")
        var order: OrderDefinition = gs.orders.get_order(old_id)
        _place_requirements(gs, order)
        await _frames(4)
        check(not first.give_button.disabled, "UI: готовый повторяющийся заказ активирует кнопку")
        _work9_check_orders_geometry(ui, "work11 ready repeat", gs)
        var coins_before: int = gs.player.coins
        var stars_before: int = gs.player.stars
        first.give_button.pressed.emit()
        await _frames(5)
        check(String(first.order_id) != old_id and String(first.order_id).begins_with("repeat_"),
                "UI: карточка обновилась новым заказом без перезапуска сцены")
        check(gs.orders.active_window().size() == 3 and not gs.orders.active_window().has(old_id),
                "UI: после выполнения остаётся три активных заказа")
        check(gs.player.coins == coins_before + order.reward_coins and gs.player.stars == stars_before,
                "UI: награда начислена после фактического выполнения")
        first._emit_first_requirement_info()
        await _frames(3)
        check((ui.get("item_info_panel") as Control).is_visible_in_tree(), "UI: подсказка предмета открывается")
        check(String(ui.get("selected_info_item_id")) == String(gs.orders.get_order(first.order_id).get_requirements()[0].item_id),
                "UI: подсказка относится к предмету нового заказа")
        check((ui.get("item_info_title") as Label).text.find("repeat_") == -1,
                "UI: подсказка не содержит технических ID")
        ui.close_item_info()
        var found_two := false
        for _step in range(20):
                for card in ui.get("order_cards"):
                        if card.is_visible_in_tree() and card._req_slots.size() == 2:
                                found_two = true
                if found_two:
                        break
                var current = ui.get("order_cards")[0]
                _place_requirements(gs, gs.orders.get_order(current.order_id))
                current.give_button.pressed.emit()
                await _frames(3)
        check(found_two, "UI: повторяющийся заказ с двумя требованиями отображается")
        _work9_check_orders_geometry(ui, "work11 two requirements", gs)
        _tree.root.size = Vector2i(540, 960)
        await _frames(8)
        _work9_check_orders_geometry(ui, "work11 compact", gs)
        _work9_check_board(ui, "work11 compact board")
        _tree.root.size = Vector2i(720, 1280)
        await _frames(5)
        _work9_check_orders_geometry(ui, "work11 restored portrait", gs)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
