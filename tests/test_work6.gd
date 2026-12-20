extends "res://tests/test_work5.gd"


func _run_work5() -> void:
        await super()
        await _run_work6()


func _run_work6() -> void:
        _header("work5.1: границы подсказок, меню и карточек ремонта")
        await _test_work6_item_info_geometry()
        await _test_work6_settings_contexts()
        await _test_work6_workshop_cards()


func _check_item_info_geometry(ui: Control, tag: String) -> Rect2:
        var panel := ui.get("item_info_panel") as Control
        var chain := ui.get("item_info_chain") as Control
        var nav := ui.get("bottom_nav") as Control
        var info := ui.get("info_area") as Control
        var panel_rect := panel.get_global_rect()
        var chain_rect := chain.get_global_rect()
        var nav_rect := nav.get_global_rect()
        check(absf(info.size.y - 68.0) <= 1.0, tag + ": компактная InfoArea 68 px")
        check(_rect_inside(panel_rect, (ui.get("safe_area") as Control).get_global_rect(), 1.0),
                tag + ": всплывающая панель внутри safe area")
        check(chain.is_visible_in_tree(), tag + ": цепочка видима")
        check(_rect_inside(chain_rect, panel_rect, 1.0), tag + ": цепочка полностью внутри панели")
        check(not chain_rect.intersects(nav_rect), tag + ": цепочка не пересекает нижнюю навигацию")
        var labels: Array[Control] = [
                ui.get("item_info_title"), ui.get("item_info_description"),
                ui.get("item_info_source"), panel.find_child("CloseItemInfo", true, false),
        ]
        if (ui.get("item_info_level_hint") as Control).is_visible_in_tree():
                labels.append(ui.get("item_info_level_hint"))
        for control in labels:
                check(_rect_inside(control.get_global_rect(), panel_rect, 1.0),
                        tag + ": элемент внутри панели: " + control.name)
        var level_count := 0
        for slot in chain.get_children():
                if not slot is VBoxContainer:
                        continue
                for child in slot.get_children():
                        var child_rect := (child as Control).get_global_rect()
                        if child is ItemView:
                                check(_rect_inside(child_rect, chain_rect, 1.0),
                                        tag + ": иконка цепочки внутри цепочки")
                        elif child is Label and String((child as Label).text).begins_with("ур."):
                                level_count += 1
                                check(_rect_inside(child_rect, chain_rect, 1.0),
                                        tag + ": подпись уровня %d внутри цепочки" % level_count)
                                check(_rect_inside(child_rect, panel_rect, 1.0),
                                        tag + ": подпись уровня %d внутри панели" % level_count)
                                check(not child_rect.intersects(nav_rect),
                                        tag + ": подпись уровня %d не пересекает навигацию" % level_count)
        check(level_count == 6, tag + ": видны подписи всех шести уровней")
        return chain_rect


func _test_work6_item_info_geometry() -> void:
        _current = "work6_item_info_geometry"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        var initial := _snapshot(ui)
        var first_chain := Rect2()
        for item_id in ["sewing_06", "packing_06", "wood_06", "baking_06"]:
                ui.call("show_item_info", item_id, "Длинная реплика не должна обрезать подписи цепочки финального предмета")
                await _frames(4)
                var chain_rect := _check_item_info_geometry(ui, String(item_id))
                var description := ui.get("item_info_description") as Label
                check(description.get_line_count() == 1, "%s: художественное описание занимает одну строку" % item_id)
                var definition: ItemDefinition = gs.registry.get_item(item_id)
                check(description.text == Loc.t("info.final_description." + definition.chain),
                        "%s: используется короткое описание финального предмета" % item_id)
                _check_snapshot(initial, _snapshot(ui), String(item_id))
                if item_id == "sewing_06":
                        first_chain = chain_rect
        ui.call("show_item_info", "sewing_06")
        await _frames(4)
        var repeated_chain := _check_item_info_geometry(ui, "sewing_06 повторно")
        check(_same_rect(first_chain, repeated_chain, 1.0), "повторное открытие не накапливает смещение цепочки")
        for item_id in ["packing_01", "sewing_03"]:
                var quote := ""
                if item_id == "sewing_03":
                        quote = "Художественное описание обычного предмета специально занимает две строки панели"
                ui.call("show_item_info", item_id, quote)
                await _frames(4)
                _check_item_info_geometry(ui, String(item_id))
                _check_snapshot(initial, _snapshot(ui), String(item_id))
                if item_id == "sewing_03":
                        check((ui.get("item_info_description") as Label).get_line_count() >= 2,
                                "обычная подсказка поддерживает описание в две строки")
        ui.call("close_item_info")
        _tree.root.content_scale_size = Vector2i(720, 1280)
        _tree.root.size = Vector2i(1920, 1080)
        await _frames(8)
        var wide := _snapshot(ui)
        for item_id in ["sewing_06", "packing_06", "wood_06", "baking_06", "packing_01"]:
                ui.call("show_item_info", item_id)
                await _frames(4)
                _check_item_info_geometry(ui, "wide " + String(item_id))
                _check_snapshot(wide, _snapshot(ui), "wide " + String(item_id))
        ui.call("close_item_info")
        _tree.root.size = Vector2i(720, 1280)
        await _frames(8)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work6_settings_contexts() -> void:
        _current = "work6_settings_contexts"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        await _frames(5)
        ui.call("show_item_info", "sewing_06")
        ui.call("_open_settings")
        await _frames(7)
        var dlg := _find_settings(ui)
        _check_settings_dialog(dlg, ui, "после подсказки")
        if dlg != null:
                check((dlg.find_child("RewardedAdsMenuItem", true, false) as Button).disabled,
                        "меню: disabled Rewarded сохраняет геометрию")
                check(not bool(gs.get_cloud_status().get("available", true)),
                        "меню: подготовлено недоступное облако")
                (dlg.find_child("SettingsCloseButton", true, false) as Button).pressed.emit()
                await _frames(4)
                check(_find_settings(ui) == null, "собственный крестик закрывает меню")
        ui.call("close_item_info")
        ui.toggle_inventory(true)
        await _frames(3)
        ui.toggle_inventory(false)
        await _frames(3)
        ui.call("_open_settings")
        await _frames(7)
        dlg = _find_settings(ui)
        _check_settings_dialog(dlg, ui, "после закрытия инвентаря")
        if dlg != null:
                dlg.close_requested.emit()
                await _frames(3)
        gs.set_cloud_provider(MockCloudSaveProvider.new())
        var ads := MockAdsProvider.new()
        ads.overlay_enabled = false
        ads.scenario = MockAdsProvider.SCENARIO_REWARDED_SUCCESS
        gs.set_ads_provider(ads)
        ui.call("_open_settings")
        await _frames(7)
        dlg = _find_settings(ui)
        _check_settings_dialog(dlg, ui, "доступные облако и Rewarded")
        if dlg != null:
                check(bool(gs.get_cloud_status().get("available", false)),
                        "меню: подготовлено доступное облако")
                check(not (dlg.find_child("RewardedAdsMenuItem", true, false) as Button).disabled,
                        "меню: доступный Rewarded сохраняет геометрию")
                check(dlg.find_child("AdsUnavailableHint", true, false) == null,
                        "меню: лишняя подсказка недоступности скрыта")
                dlg.close_requested.emit()
                await _frames(3)
        gs.set_ads_provider(NullAdsProvider.new())
        gs.set_cloud_provider(NullCloudSaveProvider.new())
        ui.show_room(true)
        await _frames(4)
        ui.call("_open_settings")
        await _frames(7)
        dlg = _find_settings(ui)
        _check_settings_dialog(dlg, ui, "из мастерской")
        if dlg != null:
                (dlg.find_child("SettingsOkButton", true, false) as Button).pressed.emit()
                await _frames(3)
        ui.show_room(false)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)


func _test_work6_workshop_cards() -> void:
        _current = "work6_workshop_cards"
        var gs: Node = _tree.root.get_node("GameState")
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        gs.skip_tutorial()
        ui.show_room(true)
        await _frames(5)
        var room: Control = ui.get("room_screen")
        var requirement := room.get("requirement_label") as Label
        var reason := room.get("reason_label") as Label
        var button := room.get("repair_button") as Button
        var card := room.get("card") as Control
        var repairs: Array = gs.registry.repairs_in_order()
        for index in range(repairs.size()):
                var repair: RepairDefinition = repairs[index]
                var order: OrderDefinition = gs.registry.get_order(repair.required_order_id)
                gs.orders.completed.clear()
                gs.room.completed.clear()
                for previous in range(index):
                        gs.room.completed[repairs[previous].id] = {"completed_at": 0.0, "revision": 0}
                room.call("refresh")
                await _frames(3)
                check(requirement.text.count("Сначала выполните заказ:") == 1 and reason.text.is_empty(),
                        "%s: только одна блокирующая строка" % repair.id)
                check(requirement.text.find("Требуется заказ:") == -1,
                        "%s: второй вариант требования отсутствует" % repair.id)
                check(requirement.text.find("story_") == -1 and reason.text.find("story_") == -1,
                        "%s: нет технического id" % repair.id)
                check(requirement.text.find(order.character_name) != -1,
                        "%s: отображается заказчик" % repair.id)
                for req in order.get_requirements():
                        var item: ItemDefinition = gs.registry.get_item(String(req.get("item_id", "")))
                        check(requirement.text.find(item.display_name) != -1,
                                "%s: отображается предмет" % repair.id)
                check(requirement.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART \
                                and requirement.get_combined_minimum_size().x <= requirement.size.x + 1.0,
                        "%s: длинный текст переносится внутри карточки" % repair.id)
                check(_rect_inside(requirement.get_global_rect(), card.get_global_rect(), 1.0),
                        "%s: требование внутри карточки" % repair.id)
                check(_rect_inside(button.get_global_rect(), card.get_global_rect(), 1.0) \
                                and not requirement.get_global_rect().intersects(button.get_global_rect()),
                        "%s: кнопка не перекрывается текстом" % repair.id)
        var first: RepairDefinition = repairs[0]
        gs.room.completed.clear()
        gs.orders.completed.clear()
        gs.orders.completed[first.required_order_id] = {"completed_at": 0.0, "revision": 0}
        gs.economy.grant(0, 0, first.star_cost)
        room.call("refresh")
        await _frames(4)
        check(not button.disabled, "после выполнения заказа и при наличии звезды ремонт доступен")
        check(requirement.text.find("Сначала выполните заказ:") == -1 and reason.text.is_empty(),
                "после выполнения заказа блокирующая строка исчезла")
        button.pressed.emit()
        await _frames(4)
        check(gs.room.is_repair_completed(first.id), "интерфейс обновляется после выполнения ремонта")
        ui.show_room(false)
        ui.get_parent().remove_child(ui)
        ui.free()
        _fresh_profile(gs)
