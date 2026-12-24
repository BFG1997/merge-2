extends "res://tests/test_stage3.gd"
## UI regression-тесты (этап 3.1): адаптивная компоновка интерфейса.
##
## В отличие от логических тестов, здесь строится РЕАЛЬНАЯ сцена main.tscn,
## дереву даётся несколько кадров на компоновку, и проверяются фактические
## get_global_rect() / get_combined_minimum_size() / видимость элементов.
##
## Сценарии:
##  1. Новый профиль, главное поле: HUD, кнопки целиком в безопасной зоне.
##  2. Комната до ремонтов: preview внутри экрана, карточка и кнопка видны
##     целиком, снизу отступ >= 16.
##  3. Комната после remove_boxes: ширина preview не изменилась, смена
##     набора слоёв не двигает RoomView.
##  4. Комната после четырёх ремонтов: требование ссылается на существующий
##     story_15 (этап 4), тексты не расширяют экран.
##  5. Комната после всех десяти ремонтов (контролируемые тестовые заказы):
##     состояние завершённой мастерской помещается без обрезки.
##  6. HUD с большими значениями уровня/опыта/монет/звёзд: всё помещается,
##     шрифт счётчиков остаётся читаемым (>= 16).
##  7. Переходы поле <-> комната не меняют поле, генераторы, заказы, звёзды
##     и RoomService.
##  8. Финальные слои комнаты: PNG загружены, placeholder-подписи
##     отсутствуют в игровых состояниях и при экстремальных размерах.
##
## Требование к состоянию автозагрузки: тест сам приводит профиль к чистому
## новому (стирает копии сохранений и вызывает new_game) — результат не
## зависит от того, что лежало в user://. Никаких «or true»: только
## фактические проверки прямоугольников.

## Ширина центральной колонки интерфейса (main_ui: col.custom_minimum_size).
const COLUMN_WIDTH := 660.0
## Нижний отступ под карточкой/кнопкой ремонта.
const BOTTOM_MARGIN := 16.0
## Минимальная высота интерактивных элементов.
const MIN_TOUCH_HEIGHT := 48.0

## Тестовые крупные значения валют (читаемые).
const BIG_VALUES := {"level": 99, "xp": 9999999, "coins": 99999999, "stars": 9999}
## Экстремальные значения (проверка адаптивного шрифта счётчиков).
const HUGE_VALUES := {"level": 999, "xp": 999999999999999999, "coins": 999999999999999999, "stars": 999999}


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–3, затем UI; await сохраняет
        # строгую последовательность (корутины не должны перемешиваться)
        await super()
        await _run_stage3_ui()


func _run_stage3_ui() -> void:
        _header("UI regression: компоновка (этап 3.1)")
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        # детерминированное состояние: чистый новый профиль независимо от
        # содержимого user:// (например, после demo-скриншотов)
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        var width_before := 0.0
        width_before = await _scenario_main_field(gs, ui)
        width_before = await _scenario_room_before_repairs(gs, ui, width_before)
        width_before = await _scenario_after_remove_boxes(gs, ui, width_before)
        width_before = await _scenario_after_four_repairs(gs, ui, width_before)
        width_before = await _scenario_room_finished(gs, ui, width_before)
        await _scenario_hud_big_values(gs, ui)
        await _scenario_transitions_preserve_state(gs, ui)
        await _test_placeholder_labels_no_overlap()
        _test_geometry_helpers()
        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        ui.get_parent().remove_child(ui)
        ui.free()


# ---------------------------------------------------------------- утилиты UI

## Несколько кадров дереву: _ready, компоновка контейнеров и перерисовка.
func _frames(n: int) -> void:
        for _i in range(n):
                await _tree.process_frame


## Прямоугольник целиком внутри другого (с допуском на округление float).
func _rect_inside(inner: Rect2, outer: Rect2, eps := 0.5) -> bool:
        return inner.position.x >= outer.position.x - eps \
                        and inner.position.y >= outer.position.y - eps \
                        and inner.end.x <= outer.end.x + eps \
                        and inner.end.y <= outer.end.y + eps


func _same_rect(a: Rect2, b: Rect2, eps := 0.5) -> bool:
        return absf(a.position.x - b.position.x) <= eps \
                        and absf(a.position.y - b.position.y) <= eps \
                        and absf(a.size.x - b.size.x) <= eps \
                        and absf(a.size.y - b.size.y) <= eps


## Чистый новый профиль автозагрузки: копии сохранений стираются,
## модели сбрасываются на месте (new_game), сцена не меняется.
func _fresh_profile(gs: Node) -> void:
        for f in [SaveService.FILE_MAIN, SaveService.FILE_BACKUP, SaveService.FILE_TEMP]:
                gs.platform.delete_save_file(f)
        gs.call("new_game")


## Реальная главная сцена: instantiate + несколько кадров на компоновку.
func _build_main_ui() -> Control:
        var packed: PackedScene = load(MAIN_SCENE_PATH)
        check(packed != null, "main.tscn загружается")
        if packed == null:
                return null
        var ui: Control = packed.instantiate() as Control
        _tree.root.add_child(ui)
        await _frames(4)
        check(ui.get("room_screen") != null, "UI построен: RoomScreen создан")
        check(ui.get("hud") != null, "UI построен: HUD создан")
        return ui


## Видимая область окна (для проверки «ничего не обрезано краем экрана»).
func _visible_rect(ui: Control) -> Rect2:
        var vp := ui.get_viewport()
        var r := vp.get_visible_rect()
        return Rect2(Vector2.ZERO, r.size)


## Кнопки HUD целиком внутри безопасной зоны, окна и самой колонки HUD
## (колонка всегда 660 — проверка не зависит от ширины окна теста),
## высота >= 48. Скрытые кнопки пропускаются (в комнате «Мастерская»
## скрыта намеренно).
func _check_buttons_inside(ui: Control, tag: String) -> void:
        var hud: Object = ui.get("hud")
        check(hud != null, "%s: HUD есть" % tag)
        if hud == null:
                return
        var safe: Rect2 = (ui.get("safe_area") as Control).get_global_rect()
        var hud_rect: Rect2 = (hud as Control).get_global_rect()
        var vis := _visible_rect(ui)
        for btn_name in ["settings_button", "workshop_button"]:
                var btn: Control = hud.get(btn_name)
                var bounds := hud_rect
                if btn_name == "workshop_button" and ui.get("bottom_nav").is_visible_in_tree():
                        btn = ui.get("bottom_buttons")[1]
                        bounds = ui.get("bottom_nav").get_global_rect()
                check(btn != null, "%s: %s существует" % [tag, btn_name])
                if btn == null:
                        continue
                if not btn.is_visible_in_tree():
                        continue
                var r: Rect2 = btn.get_global_rect()
                check(_rect_inside(r, safe), "%s: %s целиком в безопасной зоне (%s в %s)" % [tag, btn_name, r, safe])
                check(_rect_inside(r, vis), "%s: %s целиком в видимой области окна" % [tag, btn_name])
                check(_rect_inside(r, bounds), "%s: %s целиком внутри панели навигации (никогда не обрезана)" % [tag, btn_name])
                check(r.size.y >= MIN_TOUCH_HEIGHT, "%s: %s высота %.0f >= %.0f" % [tag, btn_name, r.size.y, MIN_TOUCH_HEIGHT])
                check(r.size.x >= 40.0, "%s: %s не схлопнулась по ширине (%.0f)" % [tag, btn_name, r.size.x])


## Общие проверки экрана комнаты в ЛЮБОМ состоянии ремонта:
## preview внутри экрана, карточка/кнопка/финал не обрезаны, отступ снизу,
## минимальная ширина текстов не расширяет экран.
func _check_room_layout(ui: Control, tag: String) -> float:
        var rs: Control = ui.get("room_screen")
        check(rs != null and rs.is_visible_in_tree(), "%s: экран комнаты виден" % tag)
        if rs == null:
                return 0.0
        var rs_rect: Rect2 = rs.get_global_rect()
        var vis := _visible_rect(ui)
        check(_rect_inside(rs_rect, vis), "%s: RoomScreen целиком в окне (%s)" % [tag, rs_rect])
        check(rs.get_combined_minimum_size().x <= COLUMN_WIDTH + 0.5,
                        "%s: min width экрана %.0f <= %.0f (длинные тексты не расширяют)" % [tag, rs.get_combined_minimum_size().x, COLUMN_WIDTH])
        # верхняя строка компактна: кнопка «К полю» не раздувается по высоте
        # (регрессия: autowrap-Label при сжатии до 1px раздувал min height)
        var back: Control = rs.get("back_button")
        check(back.is_visible_in_tree() and back.size.y <= 96.0,
                        "%s: верхняя строка компактна (кнопка «К полю» %.0f px)" % [tag, back.size.y])
        check(back.size.y >= MIN_TOUCH_HEIGHT, "%s: «К полю» высота %.0f >= %.0f" % [tag, back.size.y, MIN_TOUCH_HEIGHT])
        var rv: Control = rs.get("room_view")
        check(rv != null, "%s: RoomView есть" % tag)
        var rv_rect: Rect2 = rv.get_global_rect()
        check(_rect_inside(rv_rect, rs_rect), "%s: RoomView внутри RoomScreen (%s в %s)" % [tag, rv_rect, rs_rect])
        # холст комнаты: квадрат, вписан и центрирован в RoomView
        var fit: Rect2 = (rv as RoomView).fitted_canvas_rect()
        var fit_global := Rect2(rv_rect.position + fit.position, fit.size)
        check(absf(fit.size.x - fit.size.y) < 0.5 and absf(fit.size.x - minf(rv_rect.size.x, rv_rect.size.y)) < 0.5,
                        "%s: холст комнаты — квадрат по меньшей стороне (%.0f)" % [tag, fit.size.x])
        check(absf((fit.position.x + fit.size.x * 0.5) - rv_rect.size.x * 0.5) < 0.5, "%s: холст центрирован по горизонтали" % tag)
        check(_rect_inside(fit_global, rs_rect), "%s: холст комнаты внутри экрана" % tag)
        # карточка следующего ремонта / завершённое состояние
        var card: Control = rs.get("card")
        var btn: Control = rs.get("repair_button")
        var finished: Control = rs.get("finished_label")
        var bottom: float = 0.0
        if card.is_visible_in_tree():
                var card_rect: Rect2 = card.get_global_rect()
                check(_rect_inside(card_rect, rs_rect), "%s: карточка целиком внутри экрана (%s)" % [tag, card_rect])
                check(card.get_combined_minimum_size().x <= COLUMN_WIDTH + 0.5, "%s: карточка не шире колонки" % tag)
                bottom = card_rect.end.y
                check(btn.is_visible_in_tree(), "%s: кнопка ремонта видна" % tag)
                var btn_rect: Rect2 = btn.get_global_rect()
                check(_rect_inside(btn_rect, rs_rect), "%s: кнопка целиком внутри экрана (%s)" % [tag, btn_rect])
                check(btn_rect.size.y >= MIN_TOUCH_HEIGHT, "%s: кнопка высотой %.0f >= %.0f" % [tag, btn_rect.size.y, MIN_TOUCH_HEIGHT])
                bottom = btn_rect.end.y
                # длинные строки не задают минимальную ширину больше доступной
                var req: Control = rs.get("requirement_label")
                check(req.get_combined_minimum_size().x <= req.size.x + 0.5,
                                "%s: requirement_label не задаёт min width больше доступной (%.0f <= %.0f)" % [tag, req.get_combined_minimum_size().x, req.size.x])
                var title: Control = rs.get("title_label")
                check(title.get_combined_minimum_size().x <= title.size.x + 0.5, "%s: title_label не расширяет карточку" % tag)
                var desc: Control = rs.get("desc_label")
                check(desc.get_combined_minimum_size().x <= desc.size.x + 0.5, "%s: desc_label не расширяет карточку" % tag)
                var reason: Control = rs.get("reason_label")
                check(reason.get_combined_minimum_size().x <= reason.size.x + 0.5, "%s: reason_label не расширяет карточку" % tag)
        elif finished.is_visible_in_tree():
                var fin_rect: Rect2 = finished.get_global_rect()
                check(_rect_inside(fin_rect, rs_rect), "%s: завершённое состояние целиком внутри экрана" % tag)
                bottom = fin_rect.end.y
        check(bottom <= rs_rect.end.y - BOTTOM_MARGIN + 0.5,
                        "%s: нижний отступ %.0f >= %.0f" % [tag, rs_rect.end.y - bottom, BOTTOM_MARGIN])
        return rv_rect.size.x


# ---------------------------------------------------------------- сценарии

## 1. Новый профиль, главное поле.
func _scenario_main_field(gs: Node, ui: Control) -> float:
        _current = "ui_main_field"
        check(bool(ui.get("in_room")) == false, "режим поля после запуска")
        _check_buttons_inside(ui, "поле")
        var hud: Object = ui.get("hud")
        var workshop: Control = ui.get("bottom_buttons")[1]
        check(workshop.is_visible_in_tree(), "«Мастерская» видна на поле")
        # счётчики читаются
        var level: Label = hud.get("level_label")
        var xp: Label = hud.get("xp_label")
        var stars: Label = hud.get("stars_label")
        var coins: Label = hud.get("coins_label")
        check(level.text != "" and level.text.find("1") != -1, "уровень читается: '%s'" % level.text)
        check(xp.text != "", "опыт читается: '%s'" % xp.text)
        check(stars.text != "", "звёзды читаются: '%s'" % stars.text)
        check(coins.text != "", "монеты читаются: '%s'" % coins.text)
        # строка показателей не шире центральной колонки; сама колонка при
        # обычных значениях не выходит за проектные 660 (доступная ширина)
        var col: Control = (hud as Node).get_parent()
        var stats: Control = hud.get("stats_row")
        check(col.size.x <= COLUMN_WIDTH + 1.5, "колонка не шире %.0f (%.0f)" % [COLUMN_WIDTH, col.size.x])
        check(_rect_inside(col.get_global_rect(), _visible_rect(ui)), "колонка целиком в окне")
        check(stats.get_combined_minimum_size().x <= col.size.x + 0.5,
                        "min width счётчиков %.0f <= ширины колонки %.0f" % [stats.get_combined_minimum_size().x, col.size.x])
        # merge-поле видно
        check((ui.get("board_wrap") as Control).is_visible_in_tree(), "merge-поле видно")
        return 0.0


## 2. Комната до ремонтов (карточка remove_boxes, заказ не выполнен).
func _scenario_room_before_repairs(gs: Node, ui: Control, _prev: float) -> float:
        _current = "ui_room_before"
        ui.call("show_room", true)
        await _frames(3)
        var hud: Object = ui.get("hud")
        check((hud.get("workshop_button") as Control).is_visible_in_tree() == false,
                        "в комнате «Мастерская» скрыта (экран уже открыт)")
        check((hud.get("settings_button") as Control).is_visible_in_tree(), "в комнате «Меню» видна")
        _check_buttons_inside(ui, "комната-до")
        var rs: Control = ui.get("room_screen")
        check(gs.room.completed_count() == 0, "до ремонтов: 0/10")
        check(String(rs.get("progress_label").text).find("0/10") != -1, "прогресс показывает 0/10")
        var req: Label = rs.get("requirement_label")
        check(req.text.find("Марта") != -1 and req.text.find("Лоскутная заготовка") != -1 \
                        and req.text.find("story_") == -1,
                "требование первого ремонта содержит заказчика и предмет без технического id")
        return _check_room_layout(ui, "комната-до")


## 3. Комната после remove_boxes: ширина preview стабильна, смена слоёв
## не меняет position/size RoomView.
func _scenario_after_remove_boxes(gs: Node, ui: Control, width_before: float) -> float:
        _current = "ui_after_remove_boxes"
        _inject_orders(gs, ["story_03"])
        gs.economy.grant(0, 0, 1)
        var r: Dictionary = gs.try_repair("remove_boxes")
        check(bool(r.ok), "remove_boxes выполнен в UI-сессии")
        await _frames(3)
        var width_now := _check_room_layout(ui, "после-remove_boxes")
        check(absf(width_now - width_before) < 0.5,
                        "ширина RoomView не изменилась после ремонта (%.1f -> %.1f)" % [width_before, width_now])
        # прямая смена набора слоёв не двигает RoomView
        var rv: RoomView = ui.get("room_screen").get("room_view")
        var rect_before: Rect2 = rv.get_global_rect()
        rv.setup(RoomLayers.INITIAL_VISIBLE)
        await _frames(2)
        check(_same_rect(rv.get_global_rect(), rect_before), "смена слоёв (начальный набор) не меняет rect RoomView")
        var all_layers: Array[String] = []
        for l in RoomLayers.DRAW_ORDER:
                all_layers.append(l)
        rv.setup(all_layers)
        await _frames(2)
        check(_same_rect(rv.get_global_rect(), rect_before), "смена слоёв (полный набор) не меняет rect RoomView")
        ui.get("room_screen").call("refresh")
        await _frames(2)
        check(_same_rect(rv.get_global_rect(), rect_before), "refresh экрана не меняет rect RoomView")
        check(gs.room.completed_count() == 1, "прогресс 1/10")
        return width_now


## 4. Комната после четырёх ремонтов: текущий install_table, требование
## ссылается на существующий с этапа 4 заказ story_15; тексты не расширяют
## экран, кнопка честно недоступна (заказ ещё не выполнен).
func _scenario_after_four_repairs(gs: Node, ui: Control, width_before: float) -> float:
        _current = "ui_after_four"
        _inject_orders(gs, ["story_06", "story_09", "story_12"])
        gs.economy.grant(0, 0, 3)
        for rid in ["clean_floor", "repair_walls", "repair_window"]:
                var r: Dictionary = gs.try_repair(rid)
                check(bool(r.ok), "%s выполнен в UI-сессии" % rid)
        await _frames(3)
        check(gs.room.completed_count() == 4, "прогресс 4/10")
        check(gs.room.current_repair_id() == "install_table", "текущий ремонт: install_table")
        var rs: Control = ui.get("room_screen")
        var req: Label = rs.get("requirement_label")
        # story_15 существует (этап 4): одна блокирующая строка содержит
        # человекочитаемый заказ, без fallback и повторения требования
        check(req.text.find("Марта") != -1 and req.text.find("Домашнее печенье") != -1 \
                        and req.text.find("story_") == -1,
                "требование содержит человекочитаемый заказ: '%s'" % req.text)
        check(req.text.find("следующих главах") == -1, "fallback «в следующих главах» для story_15 не показывается")
        check(req.text.find("Сначала выполните заказ") != -1 and req.text.find("Требуется заказ") == -1,
                "показана только одна блокирующая строка")
        check(req.get_combined_minimum_size().x <= req.size.x + 0.5, "длинное требование не расширяет карточку")
        var width_now := _check_room_layout(ui, "после-4-ремонтов")
        check(absf(width_now - width_before) < 0.5,
                        "ширина RoomView одинакова до и после четырёх ремонтов (%.1f -> %.1f)" % [width_before, width_now])
        # кнопка недоступна (story_15 ещё не выполнен игроком), но видна целиком
        var btn: Control = rs.get("repair_button")
        check(btn.is_visible_in_tree(), "кнопка ремонта видна (недоступна, но не обрезана)")
        check(bool(btn is Button) and (btn as Button).disabled, "кнопка недоступна: story_15 ещё не выполнен")
        var reason: Label = rs.get("reason_label")
        check(reason.text == "", "причина недоступности не дублирует требование")
        check(reason.get_combined_minimum_size().x <= reason.size.x + 0.5, "причина недоступности не расширяет карточку")
        return width_now


## 5. Комната после всех десяти ремонтов (контролируемые тестовые заказы).
func _scenario_room_finished(gs: Node, ui: Control, width_before: float) -> float:
        _current = "ui_room_finished"
        _inject_orders(gs, ["story_15", "story_18", "story_21", "story_24", "story_27", "story_30"])
        gs.economy.grant(0, 0, 6)
        for rid in ["install_table", "install_shelf", "install_chair", "install_lamp", "install_plant", "finish_workshop"]:
                var r: Dictionary = gs.try_repair(rid)
                check(bool(r.ok), "%s выполнен в UI-сессии" % rid)
        await _frames(3)
        check(gs.room.is_finished(), "мастерская завершена (10/10)")
        var rs: Control = ui.get("room_screen")
        check((rs.get("card") as Control).is_visible_in_tree() == false, "карточка скрыта после финала")
        var fin: Label = rs.get("finished_label")
        check(fin.is_visible_in_tree() and fin.text != "", "завершённое состояние показано")
        var width_now := _check_room_layout(ui, "финал")
        check(absf(width_now - width_before) < 0.5, "ширина RoomView стабильна и в финале (%.1f)" % width_now)
        return width_now


## 6. HUD с увеличенными (и экстремальными) значениями валют.
func _scenario_hud_big_values(gs: Node, ui: Control) -> void:
        _current = "ui_hud_big_values"
        ui.call("show_room", false)
        await _frames(3)
        check(bool(ui.get("in_room")) == false, "возврат на поле")
        var hud: Object = ui.get("hud")
        var col: Control = (hud as Node).get_parent()
        var stats: Control = hud.get("stats_row")
        # крупные, но реальные значения
        gs.player.apply_dict(BIG_VALUES)
        await _frames(3)
        _check_buttons_inside(ui, "большие-значения")
        check(stats.get_combined_minimum_size().x <= col.size.x + 0.5,
                        "большие значения: min width счётчиков %.0f <= %.0f" % [stats.get_combined_minimum_size().x, col.size.x])
        var level: Label = hud.get("level_label")
        var coins: Label = hud.get("coins_label")
        check(level.text.find("99") != -1, "уровень 99 показан: '%s'" % level.text)
        check(coins.text == "100 млн" and gs.player.coins == 99999999,
                "монеты 99999999 компактно показаны без изменения модели: '%s'" % coins.text)
        # Work 12.1: экстремальные значения сокращаются только в представлении;
        # шрифт остаётся читаемым, модель хранит точное число.
        gs.player.apply_dict(HUGE_VALUES)
        await _frames(3)
        _check_buttons_inside(ui, "экстрим-значения")
        check(stats.get_combined_minimum_size().x <= col.size.x + 0.5,
                        "экстрим: min width счётчиков %.0f <= %.0f (адаптивный шрифт)" % [stats.get_combined_minimum_size().x, col.size.x])
        check(col.size.x <= 719.0, "экстрим: колонка %.0f <= 719 — в целевое окно 720 помещается" % col.size.x)
        for l_name in ["level_label", "xp_label", "stars_label", "coins_label"]:
                var l: Label = hud.get(l_name)
                check(l.get_theme_font_size("font_size") >= 16,
                                "%s: шрифт счётчика %d >= 16 (читаемость сохранена)" % [l_name, l.get_theme_font_size("font_size")])
        # возврат к обычным значениям: полное представление восстанавливается
        gs.player.apply_dict({"level": 1, "xp": 10, "coins": 100, "stars": 2})
        await _frames(3)
        check(stats.get_combined_minimum_size().x <= col.size.x + 0.5, "обычные значения: всё помещается")


## 7. Переходы поле <-> комната не меняют игровые состояния.
func _scenario_transitions_preserve_state(gs: Node, ui: Control) -> void:
        _current = "ui_transitions"
        var board_before: Array = gs.board.to_dict()
        var wb: GeneratorService = gs.get_generator_service("workshop_box")
        var pt: GeneratorService = gs.get_generator_service("pantry")
        var wb_before: Dictionary = wb.to_dict()
        var pt_before: Dictionary = pt.to_dict()
        var orders_before: Dictionary = gs.orders.to_dict()
        var stars_before: int = gs.player.stars
        var room_before: Dictionary = gs.room.to_dict()
        var board_ref: Object = gs.board
        for _i in range(3):
                ui.call("show_room", true)
                await _frames(2)
                check(bool(ui.get("in_room")), "комната открыта")
                ui.call("show_room", false)
                await _frames(2)
                check(bool(ui.get("in_room")) == false, "возврат на поле")
        check(gs.board.to_dict() == board_before, "переходы не меняют поле")
        check(_same_generator_state(wb, wb_before), "переходы не меняют workshop_box")
        check(_same_generator_state(pt, pt_before), "переходы не меняют pantry")
        check(gs.orders.to_dict() == orders_before, "переходы не меняют заказы")
        check(int(gs.player.stars) == stars_before, "переходы не меняют звёзды (%d)" % stars_before)
        check(_same_room_block(gs.room.to_dict(), room_before), "переходы не меняют RoomService")
        check(gs.board == board_ref, "второго BoardModel не появилось")


## Сравнение состояния генератора до/после. При полном запасе таймер
## «пришпилен» к текущему моменту (recompute обновляет его каждый кадр)
## — это НЕ смена состояния, поэтому last_recharge_unix при полном заряде
## не сравнивается. Заряды и признак отложенного размещения — строго.
func _same_generator_state(svc: GeneratorService, before: Dictionary) -> bool:
        var now: Dictionary = svc.to_dict()
        if int(now.get("charges", -1)) != int(before.get("charges", -2)):
                return false
        if bool(now.get("pending_placement", false)) != bool(before.get("pending_placement", false)):
                return false
        if int(now.get("charges", 0)) >= int(svc.definition.max_charges):
                return true
        return absf(float(now.get("last_recharge_unix", 0.0)) - float(before.get("last_recharge_unix", 0.0))) < 0.001


## 8. Заглушки комнаты: подписи не накладываются друг на друга.
func _test_placeholder_labels_no_overlap() -> void:
        _current = "ui_placeholder_labels"
        var view := RoomView.new()
        view.clip_contents = true
        _tree.root.add_child(view)
        var all_layers: Array[String] = []
        for l in RoomLayers.DRAW_ORDER:
                all_layers.append(l)
        # игровые наборы слоёв + полный набор (конфликтные пары damaged/
        # repaired в полном наборе обязаны получить максимум одну подпись)
        var after4: Array[String] = ["base", "floor_clean", "walls_repaired", "window_repaired"]
        var final_layers: Array[String] = ["base", "floor_clean", "walls_repaired", "window_repaired",
                        "table", "shelf", "chair", "lamp", "plant", "finishing"]
        var states := {
                "начальный": RoomLayers.INITIAL_VISIBLE,
                "после-4": after4,
                "финальный": final_layers,
                "полный": all_layers,
        }
        for size in [Vector2(660, 660), Vector2(660, 300), Vector2(320, 660), Vector2(210, 210), Vector2(120, 120)]:
                view.size = size
                for state_name in states:
                        view.setup(states[state_name])
                        await _frames(2)
                        var n: int = view.last_label_rects.size()
                        var overlaps := 0
                        for i in range(n):
                                for j in range(i + 1, n):
                                        if (view.last_label_rects[i] as Rect2).intersects(view.last_label_rects[j]):
                                                overlaps += 1
                        check(overlaps == 0, "%s при %s: подписи не накладываются (0 из %d пар)" % [state_name, size, overlaps])
                        if state_name != "полный":
                                check(n == 0 and view.missing_textures.is_empty(),
                                                "%s при %s: финальные PNG без placeholder-подписей" % [state_name, size])
                        # все подписи внутри холста комнаты
                        var fit: Rect2 = view.fitted_canvas_rect()
                        for lr in view.last_label_rects:
                                check(_rect_inside(lr, fit, 2.0), "%s при %s: подпись внутри холста" % [state_name, size])
        check(view.missing_textures.is_empty() and view.last_label_rects.is_empty(),
                "все слои используют финальные PNG без placeholder-подписей")
        view.get_parent().remove_child(view)
        view.free()


## Геометрия холста: квадрат по меньшей стороне, центрирование,
## независимость от набора слоёв.
func _test_geometry_helpers() -> void:
        _current = "ui_geometry_helpers"
        var view := RoomView.new()
        _tree.root.add_child(view)
        view.size = Vector2(660, 400)
        var fit := view.fitted_canvas_rect()
        check(absf(fit.size.x - 400.0) < 0.01 and absf(fit.size.y - 400.0) < 0.01, "квадрат по меньшей стороне (400)")
        check(absf(fit.position.x - 130.0) < 0.01, "центрирование по горизонтали (x=130)")
        check(absf(fit.position.y) < 0.01, "примыкает к верхней границе (высота меньше ширины)")
        view.size = Vector2(300, 660)
        var fit2 := view.fitted_canvas_rect()
        check(absf(fit2.size.x - 300.0) < 0.01 and absf(fit2.position.y - 180.0) < 0.01, "квадрат 300, центрирован по вертикали")
        # геометрия — чистая функция размера: слои не влияют
        var before := view.fitted_canvas_rect()
        var layers: Array[String] = ["base", "table", "finishing"]
        view.setup(layers)
        check(view.fitted_canvas_rect() == before, "набор слоёв не влияет на геометрию холста")
        view.get_parent().remove_child(view)
        view.free()
