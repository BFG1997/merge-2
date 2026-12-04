extends "res://tests/test_stage4.gd"
## Автотесты пятого этапа: декоративное оформление мастерской.
##
## Наследует все сценарии этапов 1–4 (механика слияния, генераторы,
## атомарность заказов, сохранения/карантин, миграции v1→v2→v3, RoomService,
## слои, полная история story_01..story_30, UI-регрессии) и добавляет:
##  - каталог декора: ровно 5 слотов × 3 варианта, согласованные пути
##    текстур, корректные decor_id;
##  - порядок отрисовки: rug над полом под мебелью, wall_art поверх стен,
##    curtains поверх окна, tabletop поверх стола, lamp_* поверх базовой
##    лампы (слой ремонта «lamp» — отдельный слой);
##  - открытие декора ТОЛЬКО финальным ремонтом finish_workshop (все 15
##    вариантов сразу, craft по умолчанию, повторная синхронизация без
##    дубликатов и без сброса выбора);
##  - выбор: все 15 вариантов последовательно, смена только своего слота,
##    ровно один вариант на слот, ошибки без мутаций, ревизия растёт
##    только при реальном изменении, валюты не меняются;
##  - сохранение: round-trip произвольной комбинации пяти слотов, повторная
##    загрузка не сбрасывает выбор на craft, блок decor_collection {owned,
##    equipped} без второго блока выбора;
##  - миграции: v1/v2/v3 → v4, старый завершённый профиль получает декор,
##    незавершённый — нет; tutorial/inventory/seasonal и неизвестные блоки
##    переживают миграции; мусорные decor_id не ломают загрузку;
##  - баланс: полный путь по-прежнему 6555 монет / 1529 опыта / ровно 10
##    звёзд на 10 ремонтов, бесплатное переключение декора баланс не меняет;
##  - повреждённые сохранения схемы 4: восстановление из backup сохраняет
##    выбранный декор;
##  - UI: экран декора помещается (те же логические прямоугольники, что
##    рендерятся в окне 405×720 через canvas_items stretch), кнопка «Декор»
##    отсутствует до финального ремонта и появляется после, геометрия
##    RoomView стабильна при переключении декора;
##  - demo-сценарий не зависит от прошлого тестового профиля.
##
## Никаких «or true»: только фактические проверки состояния.

const STAGE5_DIR_BASE := 60000
## Полная сумма наград 30 сюжетных заказов (проверена по реестру).
const TOTAL_COINS := 6555
const TOTAL_XP := 1529
## Русские названия слотов и вариантов (как в UI).
const SLOT_TITLES := ["Шторы", "Ковёр", "Картина", "Стол", "Абажур"]
const VARIANT_TITLES := ["Крафт", "Шалфей", "Терракота"]
## Финальный порядок слоёв полностью восстановленной мастерской с декором:
## декор вставлен на фиксированные позиции (проверка детерминизма).
const COMPOSED_WITH_DECOR := [
        "base", "floor_clean", "RUG", "walls_repaired", "WALL_ART",
        "window_repaired", "CURTAINS", "table", "TABLETOP", "shelf", "chair",
        "lamp", "LAMP_DECOR", "plant", "finishing",
]


func _run_stage2() -> void:
        # сначала — все сценарии этапов 1–4, затем этап 5; await обязателен:
        # без него корутины UI-сценариев перемешиваются и портят состояние
        await super()
        await _run_stage5()


func _run_stage5() -> void:
        _header("этап 5: каталог декора")
        _test_decor_catalog()
        _test_decor_compose_order()
        _header("этап 5: открытие декора")
        _test_decor_locked_before_finish()
        _test_finish_workshop_unlocks_decor()
        _header("этап 5: выбор декора")
        _test_equip_all_variants()
        _test_equip_errors_no_mutation()
        _test_decor_revision_and_currencies()
        _header("этап 5: сохранение и загрузка")
        _test_save_load_decor_combinations()
        _header("этап 5: миграции v1/v2/v3 -> v4")
        _test_migration_v3_finished_gets_decor()
        _test_migration_v3_unfinished_stays_locked()
        _test_migration_v1_v2_to_v4_blocks_preserved()
        _test_migration_v3_junk_decor_data()
        _header("этап 5: баланс и повреждённые сохранения")
        _test_full_path_balance_with_decor()
        _test_corrupt_save_schema4()
        _header("этап 5: UI декора и demo")
        await _test_ui_decor_and_demo()


# ---------------------------------------------------------------- утилиты этапа 5

## Полностью пройденный профиль: 30 заказов + 10 ремонтов штатными методами
## (декор открывается финальным ремонтом finish_workshop).
func _make_finished_state(label: String) -> Node:
        _dir_counter += 1
        var dir := "user://stage5_%s_%d" % [label, _dir_counter + STAGE5_DIR_BASE]
        var gs: Node = _make_state(dir, true)
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs)
        return gs


## Переписать живое сохранение в формат схемы 3 (этапы 3–4):
## meta.schema_version=3, decor_collection в старом виде {owned: []}.
func _rewrite_save_as_v3(platform: LocalPlatformService, source_platform: LocalPlatformService) -> bool:
        var v3: Dictionary = _read_json(source_platform, SaveService.FILE_MAIN)
        if v3.is_empty():
                return false
        v3["meta"]["schema_version"] = 3
        v3["meta"]["app_version"] = "0.4.0"
        v3["decor_collection"] = {"owned": []}
        return _write_json(platform, SaveService.FILE_MAIN, v3)


# ---------------------------------------------------------------- каталог

## 1–3: ровно пять слотов и 15 вариантов; в каждом слоте craft/sage/terracotta;
## texture_path соответствуют согласованным путям; decor_id согласованы.
func _test_decor_catalog() -> void:
        _current = "stage5_catalog"
        var reg := _registry()
        check(reg.decors.size() == 15, "в каталоге ровно 15 вариантов (%d)" % reg.decors.size())
        var slots_seen := {}
        for did in reg.decors:
                var def: DecorDefinition = reg.decors[did]
                slots_seen[def.slot_id] = true
                check(def.is_valid(), "%s: decor_id согласован с парой слот/вариант" % did)
                check(String(def.decor_id) == String(did), "%s: ключ совпадает с decor_id" % did)
                check(def.texture_path == "res://assets/room/decor/%s.png" % did,
                        "%s: texture_path соответствует согласованному пути" % did)
                check(def.display_name != "", "%s: русское название заполнено" % did)
                check(RoomLayers.is_decor_layer(String(did)), "%s: RoomLayers распознаёт слой декора" % did)
                check(RoomLayers.texture_path(String(did)) == def.texture_path,
                        "%s: маршрут текстуры RoomLayers совпадает с каталогом" % did)
        check(slots_seen.size() == 5, "в каталоге ровно пять слотов (%d)" % slots_seen.size())
        for slot in DecorDefinition.SLOTS:
                check(slots_seen.has(slot), "слот %s присутствует" % slot)
        # базовые слои не путаются с декором (слой ремонта «lamp» — отдельный)
        for layer in ["lamp", "table", "boxes", "base", "finishing"]:
                check(RoomLayers.is_decor_layer(layer) == false, "%s — не декоративный слой" % layer)
        # в каждом слоте ровно craft, sage, terracotta (порядок канонический)
        var expected_names := {"craft": "Крафт", "sage": "Шалфей", "terracotta": "Терракота"}
        for slot in DecorDefinition.SLOTS:
                var variants: Array = reg.decors_for_slot(slot)
                check(variants.size() == 3, "%s: ровно три варианта (%d)" % [slot, variants.size()])
                for i in range(variants.size()):
                        var def: DecorDefinition = variants[i]
                        var variant_id := String(DecorDefinition.VARIANTS[i])
                        check(String(def.variant_id) == variant_id,
                                "%s: вариант #%d — %s" % [slot, i + 1, variant_id])
                        check(String(def.display_name) == String(expected_names[variant_id]),
                                "%s: название варианта «%s»" % [slot, String(expected_names[variant_id])])
        # GameState отдаёт варианты слота из каталога
        var gs: Node = _make_state()
        var options: Array = gs.get_decor_options("rug")
        check(options.size() == 3, "get_decor_options: три варианта ковра")
        if options.size() == 3:
                check(String((options[0] as DecorDefinition).decor_id) == "rug_craft"
                                and String((options[1] as DecorDefinition).decor_id) == "rug_sage"
                                and String((options[2] as DecorDefinition).decor_id) == "rug_terracotta",
                        "get_decor_options: порядок craft/sage/terracotta")
        check(gs.get_decor_options("no_such_slot").is_empty(), "неизвестный слот — пустой список")
        _drop_state(gs)


## Детерминированный порядок отрисовки: декор вставлен на фиксированные
## позиции; дубликаты и неизвестные id игнорируются; в каждом слоте — один.
func _test_decor_compose_order() -> void:
        _current = "stage5_compose_order"
        var base: Array[String] = []
        for l in ["base", "floor_clean", "walls_repaired", "window_repaired",
                        "table", "shelf", "chair", "lamp", "plant", "finishing"]:
                base.append(l)
        var decor: Array[String] = []
        for slot in DecorDefinition.SLOTS:
                decor.append(DecorDefinition.make_id(slot, "sage"))
        var composed: Array[String] = RoomLayers.compose_layers(base, decor)
        check(composed.size() == 15, "финальная композиция: 10 базовых + 5 декоративных (%d)" % composed.size())
        # ожидаемый порядок целиком (RUG/WALL_ART/... — маркеры декора)
        for i in range(mini(composed.size(), COMPOSED_WITH_DECOR.size())):
                var want := String(COMPOSED_WITH_DECOR[i])
                if want == "RUG":
                        check(String(composed[i]) == "rug_sage", "позиция %d: rug поверх пола" % (i + 1))
                elif want == "WALL_ART":
                        check(String(composed[i]) == "wall_art_sage", "позиция %d: wall_art поверх стен" % (i + 1))
                elif want == "CURTAINS":
                        check(String(composed[i]) == "curtains_sage", "позиция %d: curtains поверх окна" % (i + 1))
                elif want == "TABLETOP":
                        check(String(composed[i]) == "tabletop_sage", "позиция %d: tabletop поверх стола" % (i + 1))
                elif want == "LAMP_DECOR":
                        check(String(composed[i]) == "lamp_sage", "позиция %d: декор лампы поверх базовой лампы" % (i + 1))
                else:
                        check(String(composed[i]) == want, "позиция %d: слой %s" % [i + 1, want])
        # смысловые соотношения (независимо от полного списка)
        var i_floor := composed.find("floor_clean")
        var i_rug := composed.find("rug_sage")
        var i_table := composed.find("table")
        var i_lamp := composed.find("lamp")
        var i_lamp_decor := composed.find("lamp_sage")
        var i_plant := composed.find("plant")
        check(i_rug > i_floor and i_rug < i_table, "ковёр над полом, но под мебелью")
        check(composed.find("curtains_sage") > composed.find("window_repaired"), "шторы поверх окна")
        check(composed.find("wall_art_sage") > composed.find("walls_repaired"), "картина поверх стен")
        check(composed.find("tabletop_sage") > i_table, "декор стола поверх стола")
        check(i_lamp_decor > i_lamp and i_lamp_decor < i_plant, "декоративный абажур поверх базовой лампы (слой ремонта «lamp» не переименован)")
        # дубликаты в списке декора: остаётся первый корректный на слот
        var dup: Array[String] = ["rug_terracotta", "rug_sage", "rug_craft", "curtains_craft", "nope_nope"]
        dup.append_array(decor)
        var composed2: Array[String] = RoomLayers.compose_layers(base, dup)
        check(composed2.find("rug_terracotta") != -1 and composed2.find("rug_sage") == -1 and composed2.find("rug_craft") == -1,
                "в слоте ковра остаётся ровно один вариант (первый корректный)")
        check(composed2.size() == composed.size(), "дубликаты не увеличивают композицию")
        # порядок не зависит от перечисления
        var reversed_decor: Array[String] = decor.duplicate()
        reversed_decor.reverse()
        check(RoomLayers.compose_layers(base, reversed_decor) == composed, "порядок отрисовки не зависит от порядка перечисления декора")
        # без декора — прежний порядок базовых слоёв
        var no_decor: Array[String] = RoomLayers.compose_layers(base, [])
        check(no_decor == base, "без декора композиция равна базовым слоям")


# ---------------------------------------------------------------- открытие

## 4–6: на новом профиле декор закрыт; equip() не меняет состояние;
## декоративных visible_layers() нет.
func _test_decor_locked_before_finish() -> void:
        _current = "stage5_locked_before_finish"
        var gs: Node = _make_state()
        check(gs.is_decor_unlocked() == false, "новый профиль: декор закрыт")
        check(gs.decor.is_owned("rug_sage") == false, "новый профиль: вариантов нет")
        check(gs.get_equipped_decor("rug") == "", "новый профиль: слоты не выбраны")
        check(gs.get_decor_visible_layers().is_empty(), "новый профиль: декоративных слоёв нет")
        var rev0: int = gs.revision
        var r1: Dictionary = gs.select_decor("rug_sage")
        check(bool(r1.ok) == false and String(r1.reason) == "locked", "select_decor до открытия: locked")
        var r2: Dictionary = gs.decor.equip("curtains_terracotta")
        check(bool(r2.ok) == false and String(r2.reason) == "locked", "equip до открытия: locked")
        check(gs.decor.owned.is_empty() and gs.decor.equipped.is_empty(), "состояние декора не изменилось")
        check(gs.get_decor_visible_layers().is_empty(), "видимых декоративных слоёв по-прежнему нет")
        check(gs.revision == rev0, "ревизия не выросла (сохранения не было)")
        _drop_state(gs)
        # середина пути: после 12 заказов и ремонтов открытия цепочек
        # декор всё ещё закрыт
        var gs2: Node = _make_state_completed(12)
        check(gs2.room.completed_count() == 2, "профиль с 12 заказами: 2 ремонта (открытие wood)")
        check(gs2.is_decor_unlocked() == false, "до finish_workshop декор закрыт")
        check(gs2.get_decor_visible_layers().is_empty(), "декоративных слоёв нет")
        var r3: Dictionary = gs2.select_decor("lamp_craft")
        check(bool(r3.ok) == false and String(r3.reason) == "locked", "select_decor до финального ремонта отклонён")
        _drop_state(gs2)


## 7–9: finish_workshop открывает все 15 вариантов ровно один раз;
## по умолчанию пять craft; повторная синхронизация не дублирует owned.
func _test_finish_workshop_unlocks_decor() -> void:
        _current = "stage5_unlock"
        _dir_counter += 1
        var dir := "user://stage5_unlock_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs, 9)
        check(gs.room.completed_count() == 9, "9 из 10 ремонтов: finish_workshop остался")
        check(gs.is_decor_unlocked() == false, "до финального ремонта декор закрыт")
        var unlock_signals := {"n": 0}
        gs.decor_changed.connect(func() -> void: unlock_signals["n"] += 1)
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        check(bool(gs.try_repair("finish_workshop").ok), "finish_workshop выполнен штатно")
        check(gs.is_decor_unlocked(), "декор открыт в том же переходе (try_repair)")
        check(unlock_signals["n"] == 1, "сигнал об открытии декора — ровно один раз (%d)" % unlock_signals["n"])
        check(gs.decor.owned.size() == 15, "открыты все 15 вариантов (%d)" % gs.decor.owned.size())
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        check(gs.decor.is_owned(DecorDefinition.make_id(slot, variant)),
                                "вариант %s_%s принадлежит игроку" % [slot, variant])
        for slot in DecorDefinition.SLOTS:
                check(gs.get_equipped_decor(slot) == DecorDefinition.make_id(slot, "craft"),
                        "по умолчанию в слоте %s выбран craft" % slot)
        var layers: Array[String] = gs.get_decor_visible_layers()
        check(layers.size() == 5, "видимых декоративных слоёв пять (%d)" % layers.size())
        for slot in DecorDefinition.SLOTS:
                check(layers.has(DecorDefinition.make_id(slot, "craft")), "слой %s_craft виден" % slot)
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0,
                "открытие декора не начисляет монет и опыта")
        check(int(gs.player.stars) == stars0 - 1, "финальный ремонт списал ровно одну звезду")
        # сохранение финального ремонта: owned без дубликатов, equipped полон
        var p := _platform_for(dir)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        var dc: Dictionary = saved.get("decor_collection", {})
        check((dc.get("owned", []) as Array).size() == 15, "в файле 15 owned без дубликатов")
        check((dc.get("equipped", {}) as Dictionary).size() == 5, "в файле пять equipped")
        # повторные загрузки (повторная синхронизация) не дублируют owned
        _drop_state(gs)
        for round_n in range(2):
                var gs2: Node = _make_state(dir)
                check(gs2.is_decor_unlocked(), "загрузка %d: декор открыт" % (round_n + 1))
                check(gs2.decor.owned.size() == 15, "загрузка %d: owned без дубликатов (15)" % (round_n + 1))
                check(gs2.get_equipped_decor("rug") == "rug_craft", "загрузка %d: выбор по умолчанию на месте" % (round_n + 1))
                check(gs2.get_decor_visible_layers().size() == 5, "загрузка %d: пять декоративных слоёв" % (round_n + 1))
                _drop_state(gs2)


# ---------------------------------------------------------------- выбор

## 10–12: последовательно выбирается каждый из 15 вариантов; смена меняет
## только свой слот; в слоях всегда не более одного варианта на слот.
func _test_equip_all_variants() -> void:
        _current = "stage5_equip_all"
        var gs: Node = _make_finished_state("equip")
        check(gs.is_decor_unlocked(), "декор открыт (профиль завершён)")
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        var id := DecorDefinition.make_id(slot, variant)
                        var r: Dictionary = gs.select_decor(id)
                        check(bool(r.ok), "вариант %s выбирается (%s)" % [id, String(r.get("reason", ""))])
                        check(gs.get_equipped_decor(slot) == id, "в слоте %s выбран %s" % [slot, id])
                        var layers: Array[String] = gs.get_decor_visible_layers()
                        check(layers.size() == 5, "после выбора %s: пять декоративных слоёв" % id)
                        check(layers.has(id), "слой %s виден" % id)
                        # ровно один вариант на слот
                        var per_slot := 0
                        for l in layers:
                                if DecorDefinition.slot_of(String(l)) == slot:
                                        per_slot += 1
                        check(per_slot == 1, "в слоте %s ровно один вариант (%d)" % [slot, per_slot])
        # смена одного слота не трогает остальные
        var before := {}
        for slot in DecorDefinition.SLOTS:
                before[slot] = gs.get_equipped_decor(slot)
        check(bool(gs.select_decor("curtains_terracotta").ok), "curtains переключен на terracotta")
        for slot in DecorDefinition.SLOTS:
                var expected: String = before[slot]
                if slot == "curtains":
                        expected = "curtains_terracotta"
                check(gs.get_equipped_decor(slot) == expected,
                        "слот %s после смены штор: %s" % [slot, expected])
        # повторный unlock_all (синхронизация) не сбрасывает выбор
        gs.decor.unlock_all()
        check(gs.get_equipped_decor("curtains") == "curtains_terracotta", "повторный unlock_all не сбросил выбор штор")
        for slot in DecorDefinition.SLOTS:
                if slot != "curtains":
                        check(gs.get_equipped_decor(slot) == String(before[slot]),
                                "повторный unlock_all не сбросил %s" % slot)
        _drop_state(gs)


## 13: несуществующий decor_id — ошибка без мутаций (в т.ч. not_owned).
func _test_equip_errors_no_mutation() -> void:
        _current = "stage5_equip_errors"
        var gs: Node = _make_finished_state("err")
        var equipped_before: Dictionary = gs.decor.to_dict()
        var rev0: int = gs.revision
        var r1: Dictionary = gs.select_decor("curtains_nonsense")
        check(bool(r1.ok) == false and String(r1.reason) == "unknown_decor", "несуществующий decor_id: unknown_decor")
        var r2: Dictionary = gs.select_decor("no_slot_craft")
        check(bool(r2.ok) == false and String(r2.reason) == "unknown_decor", "id вне схемы слотов: unknown_decor")
        check(gs.decor.to_dict() == equipped_before, "состояние декора не изменилось")
        check(gs.revision == rev0, "ревизия не выросла (без сохранения)")
        # not_owned: отдельный сервис с открытым декором, но пустым owned
        var svc := DecorService.new(_registry())
        svc.unlocked = true
        var r3: Dictionary = svc.equip("rug_sage")
        check(bool(r3.ok) == false and String(r3.reason) == "not_owned", "не принадлежащий вариант: not_owned")
        check(svc.equipped.is_empty(), "not_owned не мутирует equipped")
        _drop_state(gs)


## 14–16: повторный выбор не растит ревизию; реальная смена — ровно +1;
## валюты не меняются; сигнал decor_changed — по одному на реальную смену.
func _test_decor_revision_and_currencies() -> void:
        _current = "stage5_revision"
        var gs: Node = _make_finished_state("rev")
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        var saves0: int = gs.stats.total_saves
        var rev0: int = gs.revision
        # повторный выбор уже активного варианта (craft по умолчанию)
        var r1: Dictionary = gs.select_decor("rug_craft")
        check(bool(r1.ok) and bool(r1.changed) == false, "повторный выбор активного: changed=false")
        check(gs.revision == rev0, "повторный выбор не увеличивает ревизию")
        check(gs.stats.total_saves == saves0, "повторный выбор не создаёт лишнего сохранения")
        # реальная смена: +1 ровно, сигнал один раз (счётчик в словаре:
        # лямбды GDScript захватывают локальные переменные по значению)
        var signals := {"n": 0}
        gs.decor_changed.connect(func() -> void: signals["n"] += 1)
        check(bool(gs.select_decor("rug_sage").changed), "реальная смена: changed=true")
        check(gs.revision == rev0 + 1, "реальная смена увеличивает ревизию ровно на 1 (%d -> %d)" % [rev0, gs.revision])
        check(signals["n"] == 1, "сигнал decor_changed — один (%d)" % signals["n"])
        check(bool(gs.select_decor("rug_sage").changed) == false, "снова тот же вариант: changed=false")
        check(gs.revision == rev0 + 1 and signals["n"] == 1, "повтор не растит ревизию и сигнал")
        # многие бесплатные переключения: смена каждого слота во всех
        # вариантах; точное число смен детерминировано (см. ниже)
        var switches := 0
        for variant in DecorDefinition.VARIANTS:
                for slot in DecorDefinition.SLOTS:
                        if bool(gs.select_decor(DecorDefinition.make_id(slot, variant)).get("changed", false)):
                                switches += 1
        # к этому моменту: во всех слотах craft, кроме rug=sage.
        # craft: rug меняется (sage -> craft) = 1; sage: все 5 слотов = 5;
        # terracotta: все 5 слотов = 5. Итого ровно 11.
        check(switches == 11, "выполнено ровно 11 бесплатных переключений (%d)" % switches)
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 and int(gs.player.stars) == stars0,
                "переключение декора не меняет монеты, опыт и звёзды")
        check(gs.revision == rev0 + 1 + switches, "ревизия выросла ровно на число реальных смен")
        for slot in DecorDefinition.SLOTS:
                check(gs.get_equipped_decor(slot) == DecorDefinition.make_id(slot, "terracotta"),
                        "после серии переключений везде terracotta (%s)" % slot)
        _drop_state(gs)


# ---------------------------------------------------------------- сохранение

## 17–18: round-trip произвольной комбинации пяти слотов; повторная загрузка
## не сбрасывает выбор на craft.
func _test_save_load_decor_combinations() -> void:
        _current = "stage5_save_load"
        var gs: Node = _make_finished_state("rt")
        var combo := {
                "curtains": "curtains_terracotta",
                "rug": "rug_sage",
                "wall_art": "wall_art_craft",
                "tabletop": "tabletop_terracotta",
                "lamp": "lamp_sage",
        }
        for slot in combo:
                check(bool(gs.select_decor(String(combo[slot])).ok), "выбран %s" % combo[slot])
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        for round_n in range(2):
                var gs2: Node = _make_state(dir)
                for slot in combo:
                        check(gs2.get_equipped_decor(String(slot)) == String(combo[slot]),
                                "загрузка %d: слот %s = %s (не сброшен на craft)" % [round_n + 1, slot, combo[slot]])
                var layers: Array[String] = gs2.get_decor_visible_layers()
                check(layers.size() == 5, "загрузка %d: пять декоративных слоёв" % (round_n + 1))
                for slot in combo:
                        check(layers.has(String(combo[slot])), "загрузка %d: слой %s виден" % [round_n + 1, combo[slot]])
                check(gs2.decor.owned.size() == 15, "загрузка %d: все 15 owned" % (round_n + 1))
                _drop_state(gs2)
        # структура блока в файле: единственный блок decor_collection
        var saved: Dictionary = _read_json(_platform_for(dir), SaveService.FILE_MAIN)
        var dc: Dictionary = saved.get("decor_collection", {})
        check(dc.has("owned") and dc.has("equipped"), "блок decor_collection: {owned, equipped}")
        var owned_arr: Array = dc.get("owned", [])
        check(owned_arr.size() == 15, "в файле 15 owned")
        var eq: Dictionary = dc.get("equipped", {})
        check(eq.size() == 5, "в файле пять equipped")
        for slot in combo:
                check(String(eq.get(String(slot), "")) == String(combo[slot]),
                        "в файле слот %s = %s" % [slot, combo[slot]])
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "схема сохранения 7")


# ---------------------------------------------------------------- миграции

## 19–20: старый завершённый профиль схемы 3 автоматически получает декор.
func _test_migration_v3_finished_gets_decor() -> void:
        _current = "stage5_mig_v3_finished"
        var gs: Node = _make_finished_state("v3fsrc")
        gs.save_now()
        var src: String = gs.test_save_dir
        _drop_state(gs)
        _dir_counter += 1
        var dir := "user://stage5_v3f_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        check(_rewrite_save_as_v3(p, _platform_for(src)), "завершённый v3-профиль записан")
        var gs2: Node = _make_state(dir)
        check(gs2.room.is_finished(), "v3: мастерская завершена")
        check(gs2.is_decor_unlocked(), "старый завершённый профиль получил декор автоматически")
        check(gs2.decor.owned.size() == 15, "все 15 вариантов выданы")
        for slot in DecorDefinition.SLOTS:
                check(gs2.get_equipped_decor(slot) == DecorDefinition.make_id(slot, "craft"),
                        "стандартный набор: %s_craft" % slot)
        check(gs2.orders.completed_count() == 30, "заказы не потеряны (30)")
        check(gs2.room.completed_count() == 10, "ремонты не потеряны (10)")
        check(int(gs2.player.coins) == TOTAL_COINS and int(gs2.player.xp) == TOTAL_XP,
                "валюты не изменились при миграции")
        # выбор игрока сразу после открытия делается свободно
        check(bool(gs2.select_decor("lamp_terracotta").ok), "после миграции выбор работает")
        _drop_state(gs2)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "файл перезаписан в схеме 8")
        var dc: Dictionary = saved.get("decor_collection", {})
        check((dc.get("owned", []) as Array).size() == 15, "в файле 15 owned")
        check(String((dc.get("equipped", {}) as Dictionary).get("lamp", "")) == "lamp_terracotta",
                "выбор после миграции сохранён")


## 21: старый незавершённый профиль не получает декор преждевременно.
func _test_migration_v3_unfinished_stays_locked() -> void:
        _current = "stage5_mig_v3_unfinished"
        _dir_counter += 1
        var src := "user://stage5_v3u_src_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var dir := "user://stage5_v3u_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var gs: Node = _make_state(src, true)
        _gs_complete_orders(gs, 12)
        gs.save_now()
        _drop_state(gs)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        check(_rewrite_save_as_v3(p, _platform_for(src)), "незавершённый v3-профиль записан")
        var gs2: Node = _make_state(dir)
        check(gs2.room.completed_count() == 2 and gs2.room.is_finished() == false,
                "незавершённый профиль: 2 ремонта, финала нет")
        check(gs2.is_decor_unlocked() == false, "декор НЕ открыт преждевременно")
        check(gs2.decor.owned.is_empty(), "варианты не выданы преждевременно")
        check(gs2.get_decor_visible_layers().is_empty(), "декоративных слоёв нет")
        var r: Dictionary = gs2.select_decor("rug_sage")
        check(bool(r.ok) == false and String(r.reason) == "locked", "select_decor отклонён (locked)")
        check(gs2.orders.completed_count() == 12, "прогресс заказов не тронут (12)")
        check(int(gs2.player.stars) == 2, "звёзды не тронуты")
        _drop_state(gs2)
        var saved: Dictionary = _read_json(p, SaveService.FILE_MAIN)
        check(int(saved.get("meta", {}).get("schema_version", 0)) == 8, "миграция v3 -> v8 выполнена")
        check((saved.get("decor_collection", {}) as Dictionary).get("owned", []).is_empty(),
                "owned в файле пуст (декор не выдан)")


## 19, 22: v1 и v2 мигрируют в v4; блоки tutorial/inventory/seasonal
## и неизвестные блоки переживают миграции.
func _test_migration_v1_v2_to_v4_blocks_preserved() -> void:
        _current = "stage5_mig_v1_v2"
        # --- v1 -> v2 -> v3 -> v4
        _dir_counter += 1
        var dir1 := "user://stage5_migv1_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var p1 := _platform_for(dir1)
        p1.delete_save_file(SaveService.FILE_MAIN)
        p1.delete_save_file(SaveService.FILE_BACKUP)
        p1.delete_save_file(SaveService.FILE_TEMP)
        var v1 := _make_v1_save()
        check(_write_json(p1, SaveService.FILE_MAIN, v1), "v1-сохранение записано")
        var gs1: Node = _make_state(dir1)
        check(bool(gs1.migrated_from_v1), "v1-профиль мигрирован")
        check(gs1.is_decor_unlocked() == false, "v1: декор закрыт (комната не завершена)")
        check(gs1.orders.completed_count() == 1, "v1: выполнен только story_01")
        _drop_state(gs1)
        var saved1: Dictionary = _read_json(p1, SaveService.FILE_MAIN)
        check(int(saved1.get("meta", {}).get("schema_version", 0)) == 8, "v1 -> v8: схема 8")
        check(bool((saved1.get("tutorial", {}) as Dictionary).get("finished", false)), "tutorial пережил миграцию")
        check(String((saved1.get("seasonal", {}) as Dictionary).get("active", "")) == "none", "seasonal пережил миграцию")
        check(saved1.has("custom_future_block"), "неизвестный блок пережил миграцию")
        var dc1: Dictionary = saved1.get("decor_collection", {})
        check(dc1.has("owned") and dc1.has("equipped"), "v1 -> v4: блок decor_collection расширен")
        # --- v2 -> v3 -> v4
        _dir_counter += 1
        var src2 := "user://stage5_migv2_src_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var dir2 := "user://stage5_migv2_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var gs2: Node = _make_state(src2, true)
        _gs_complete_orders(gs2, 12)
        gs2.save_now()
        _drop_state(gs2)
        var p2 := _platform_for(dir2)
        p2.delete_save_file(SaveService.FILE_MAIN)
        p2.delete_save_file(SaveService.FILE_BACKUP)
        p2.delete_save_file(SaveService.FILE_TEMP)
        var v2: Dictionary = _read_json(_platform_for(src2), SaveService.FILE_MAIN)
        v2["meta"]["schema_version"] = 2
        v2["meta"]["app_version"] = "0.2.0"
        v2["room"] = {"level": 0}
        check(_write_json(p2, SaveService.FILE_MAIN, v2), "v2-сохранение записано")
        var gs3: Node = _make_state(dir2)
        check(bool(gs3.migrated_from_v2), "v2-профиль мигрирован")
        check(gs3.is_decor_unlocked() == false, "v2: декор закрыт (ремонты не хранятся)")
        check(gs3.orders.completed_count() == 12, "v2: заказы перенесены (12)")
        _drop_state(gs3)
        var saved2: Dictionary = _read_json(p2, SaveService.FILE_MAIN)
        check(int(saved2.get("meta", {}).get("schema_version", 0)) == 8, "v2 -> v8: схема 8")
        check(bool((saved2.get("tutorial", {}) as Dictionary).get("finished", false)) == true,
                "v2: tutorial-блок не потерян (завершённое состояние сохранено)")


## Некорректные decor_id и несоответствие слота не ломают загрузку.
func _test_migration_v3_junk_decor_data() -> void:
        _current = "stage5_mig_v3_junk"
        var gs: Node = _make_finished_state("v3jsrc")
        gs.save_now()
        var src: String = gs.test_save_dir
        _drop_state(gs)
        _dir_counter += 1
        var dir := "user://stage5_v3j_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var p := _platform_for(dir)
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        var v3: Dictionary = _read_json(_platform_for(src), SaveService.FILE_MAIN)
        v3["meta"]["schema_version"] = 3
        v3["decor_collection"] = {
                "owned": ["decor_chair_01", "rug_sage"],
                "equipped": {
                        "rug": "curtains_craft",
                        "curtains": "nonexistent_id",
                        "junk_slot": "rug_sage",
                },
        }
        check(_write_json(p, SaveService.FILE_MAIN, v3), "v3 с мусорным декором записан")
        var gs2: Node = _make_state(dir)
        check(gs2.is_decor_unlocked(), "мусорные данные не мешают открытию декора")
        # несоответствие слота и неизвестные id отклонены, дефолты — craft
        check(gs2.get_equipped_decor("rug") == "rug_craft", "rug: несоответствие слота отклонено (craft)")
        check(gs2.get_equipped_decor("curtains") == "curtains_craft", "curtains: неизвестный id отклонён (craft)")
        check(gs2.get_equipped_decor("lamp") == "lamp_craft", "lamp: стандартный craft")
        # неизвестный owned не уничтожен, все 15 добавлены
        check(gs2.decor.is_owned("decor_chair_01"), "неизвестный owned сохранён (не уничтожен)")
        for slot in DecorDefinition.SLOTS:
                for variant in DecorDefinition.VARIANTS:
                        check(gs2.decor.is_owned(DecorDefinition.make_id(slot, variant)),
                                "%s_%s добавлен" % [slot, variant])
        check(gs2.get_decor_visible_layers().size() == 5, "пять корректных видимых слоёв")
        _drop_state(gs2)


# ---------------------------------------------------------------- баланс

## 23–25: полный путь — прежние 6555 монет / 1529 опыта / 10 звёзд на
## 10 ремонтов; бесплатное переключение декора баланс не меняет.
func _test_full_path_balance_with_decor() -> void:
        _current = "stage5_balance"
        _dir_counter += 1
        var dir := "user://stage5_bal_%d" % (_dir_counter + STAGE5_DIR_BASE)
        var gs: Node = _make_state(dir, true)
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs)
        check(gs.orders.completed_count() == 30, "30 заказов выполнены")
        check(gs.room.completed_count() == 10, "10 ремонтов выполнены")
        check(int(gs.player.coins) == TOTAL_COINS, "полный путь: ровно %d монет (%d)" % [TOTAL_COINS, gs.player.coins])
        check(int(gs.player.xp) == TOTAL_XP, "полный путь: ровно %d опыта (%d)" % [TOTAL_XP, gs.player.xp])
        var star_cost := 0
        for def in gs.registry.repairs_in_order():
                star_cost += (def as RepairDefinition).star_cost
        check(star_cost == 10, "все 10 ремонтов стоят ровно 10 звёзд (%d)" % star_cost)
        check(int(gs.player.stars) == 0, "после пути звёзд осталось ровно 0")
        # бесплатное переключение: балансы не меняются
        var coins0: int = gs.player.coins
        var xp0: int = gs.player.xp
        var stars0: int = gs.player.stars
        for variant in DecorDefinition.VARIANTS:
                for slot in DecorDefinition.SLOTS:
                        gs.select_decor(DecorDefinition.make_id(slot, variant))
        check(int(gs.player.coins) == coins0 and int(gs.player.xp) == xp0 and int(gs.player.stars) == stars0,
                "итоговый баланс после переключения декора прежний")
        _drop_state(gs)


## 26: повреждённое сохранение схемы 4 — восстановление из backup
## сохраняет открытый декор и сделанный выбор.
func _test_corrupt_save_schema4() -> void:
        _current = "stage5_corrupt_v4"
        var gs: Node = _make_finished_state("corr")
        check(bool(gs.select_decor("rug_sage").ok), "выбран rug_sage")
        gs.save_now()
        var dir: String = gs.test_save_dir
        _drop_state(gs)
        var p := _platform_for(dir)
        var backup: Dictionary = _read_json(p, SaveService.FILE_BACKUP)
        check(int(backup.get("meta", {}).get("schema_version", 0)) == 8, "backup в схеме 8")
        check(_write_json(p, SaveService.FILE_MAIN, {"garbage": true}), "main испорчен")
        var gs2: Node = _make_state(dir)
        check(gs2.room.is_finished(), "повреждённый main: профиль восстановлен из backup")
        check(gs2.is_decor_unlocked(), "декор открыт после восстановления")
        check(gs2.get_equipped_decor("rug") == "rug_sage", "выбор декора пережил восстановление")
        check(gs2.get_decor_visible_layers().size() == 5, "пять декоративных слоёв после восстановления")
        _drop_state(gs2)


# ---------------------------------------------------------------- UI и demo

## 27–29: экран декора помещается; геометрия RoomView стабильна при
## переключении декора; кнопка «Декор» отсутствует до финального ремонта
## и появляется после него. 30: demo не зависит от прошлого профиля.
## Логическая компоновка 720x1280 — та же, что рендерится в окне 405x720
## (stretch canvas_items + expand: 405/720 = 0.5625 -> логические 720x1280),
## поэтому проверки прямоугольников внутри окна доказывают и 405x720;
## дополнительно нативные скриншоты 405x720 проверяются отдельно.
func _test_ui_decor_and_demo() -> void:
        _current = "ui_decor_stage5"
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "автозагрузка GameState доступна")
        if gs == null:
                return
        _fresh_profile(gs)
        var ui: Control = await _build_main_ui()
        if ui == null:
                return

        # --- 29: до финального ремонта кнопки «Декор» нет
        _gs_complete_orders(gs, 30)
        _drain_repairs(gs, 9)
        await _frames(2)
        check(gs.room.completed_count() == 9, "UI: 9 из 10 ремонтов")
        ui.call("show_room", true)
        await _frames(3)
        var rs: Control = ui.get("room_screen")
        var decor_btn: Control = rs.get("decor_button")
        check(decor_btn != null, "UI: кнопка «Декор» существует")
        check(decor_btn.is_visible_in_tree() == false, "до финального ремонта кнопка «Декор» скрыта")
        check(gs.is_decor_unlocked() == false, "до финального ремонта декор закрыт")
        check((rs.get("room_view") as RoomView).decor_layers.is_empty(),
                "до финального ремонта в комнате нет декоративных слоёв")

        # --- финальный ремонт: кнопка появляется
        check(bool(gs.try_repair("finish_workshop").ok), "UI-сессия: finish_workshop выполнен")
        await _frames(3)
        check(gs.is_decor_unlocked(), "UI-сессия: декор открыт")
        check(decor_btn.is_visible_in_tree(), "после финального ремонта кнопка «Декор» видна")
        var btn_rect: Rect2 = decor_btn.get_global_rect()
        check(_rect_inside(btn_rect, _visible_rect(ui)), "кнопка «Декор» целиком в окне")
        check(btn_rect.size.y >= MIN_TOUCH_HEIGHT, "кнопка «Декор» высотой %.0f >= 48" % btn_rect.size.y)
        var rv: RoomView = rs.get("room_view")
        check(rv.decor_layers.size() == 5, "превью комнаты: пять декоративных слоёв (craft)")

        # --- открытие экрана декора и компоновка
        decor_btn.pressed.emit()
        await _frames(3)
        var ds: Control = ui.get("decor_screen")
        check(ds != null and ds.is_visible_in_tree(), "экран декора открыт кнопкой «Декор»")
        check(rs.is_visible_in_tree() == false, "экран комнаты скрыт")
        _check_buttons_inside(ui, "декор")
        _check_decor_layout(ui, "декор-craft")

        # вкладки слотов и карточки вариантов
        var tabs: Array = ds.get("tab_buttons")
        check(tabs.size() == 5, "пять вкладок слотов")
        for i in range(tabs.size()):
                check(String((tabs[i] as Button).text) == SLOT_TITLES[i],
                        "вкладка %d: «%s»" % [i + 1, SLOT_TITLES[i]])
        var variants: Array = ds.get("variant_buttons")
        check(variants.size() == 3, "три варианта текущего слота")
        for i in range(variants.size()):
                check(String((variants[i] as Button).text) == VARIANT_TITLES[i],
                        "вариант %d: «%s»" % [i + 1, VARIANT_TITLES[i]])
        check(bool((variants[0] as Button).button_pressed), "карточка «Крафт» подсвечена (выбрана по умолчанию)")
        check((variants[1] as Button).button_pressed == false and (variants[2] as Button).button_pressed == false,
                "остальные карточки не подсвечены")
        var status: Label = ds.get("status_label")
        check(status != null and status.text.find("Крафт") != -1, "строка состояния: «Выбрано: Крафт»")

        # --- 28: геометрия предпросмотра стабильна при переключении декора
        var preview: RoomView = ds.get("preview")
        var pv_rect := preview.get_global_rect()
        var pv_fit := preview.fitted_canvas_rect()
        (variants[1] as Button).pressed.emit()
        await _frames(2)
        check(gs.get_equipped_decor("curtains") == "curtains_sage", "через UI выбран curtains_sage")
        check(gs.get_equipped_decor("rug") == "rug_craft", "остальные слоты не изменились")
        check(preview.decor_layers.has("curtains_sage"), "предпросмотр обновился сразу")
        check(preview.decor_layers.has("lamp_craft") and preview.decor_layers.size() == 5,
                "в предпросмотре по-прежнему ровно пять декоративных слоёв")
        check(_same_rect(preview.get_global_rect(), pv_rect), "rect предпросмотра не изменился")
        check(preview.fitted_canvas_rect() == pv_fit, "холст предпросмотра не изменился")
        var variants_now: Array = ds.get("variant_buttons")
        check(bool((variants_now[1] as Button).button_pressed), "карточка «Шалфей» подсвечена после выбора")

        # смена слота: карточки перестраиваются, меняется только этот слот
        (tabs[1] as Button).pressed.emit()
        await _frames(2)
        check(String(ds.get("current_slot")) == "rug", "вкладка «Ковёр» активна")
        var rug_variants: Array = ds.get("variant_buttons")
        check(rug_variants.size() == 3, "карточки вариантов перестроены для ковра")
        check(bool((rug_variants[0] as Button).button_pressed), "в ковре пока выбран «Крафт»")
        (rug_variants[2] as Button).pressed.emit()
        await _frames(2)
        check(gs.get_equipped_decor("rug") == "rug_terracotta", "через UI выбран rug_terracotta")
        check(gs.get_equipped_decor("curtains") == "curtains_sage", "шторы не изменились при смене ковра")
        check(_same_rect(preview.get_global_rect(), pv_rect), "rect предпросмотра стабилен и после смены слота")
        _check_decor_layout(ui, "декор-после-выбора")

        # --- возврат в комнату: комната показывает выбранный декор
        (ds.get("back_button") as Button).pressed.emit()
        await _frames(2)
        check(ds.is_visible_in_tree() == false, "возврат: экран декора скрыт")
        check(rs.is_visible_in_tree(), "возврат: экран комнаты виден")
        check(rv.decor_layers.has("curtains_sage") and rv.decor_layers.has("rug_terracotta"),
                "комната показывает выбранный декор")
        check(rv.decor_layers == gs.get_decor_visible_layers(), "слои комнаты = get_decor_visible_layers()")

        # --- 30: demo-сценарий не зависит от прошлого тестового профиля
        _test_demo_independence(ui, gs)

        # не оставляем тестовый прогресс: профиль снова чистый
        _fresh_profile(gs)
        await _frames(2)
        ui.get_parent().remove_child(ui)
        ui.free()


## Общие проверки экрана декора в любом состоянии: экран, кнопки, вкладки,
## карточки и статус целиком в окне; кнопки от 48; предпросмотр — квадрат;
## min width не расширяет колонку; нижний отступ >= 16.
func _check_decor_layout(ui: Control, tag: String) -> void:
        var ds: Control = ui.get("decor_screen")
        check(ds != null and ds.is_visible_in_tree(), "%s: экран декора виден" % tag)
        if ds == null:
                return
        var ds_rect: Rect2 = ds.get_global_rect()
        var vis := _visible_rect(ui)
        check(_rect_inside(ds_rect, vis), "%s: DecorScreen целиком в окне (%s)" % [tag, ds_rect])
        check(ds.get_combined_minimum_size().x <= COLUMN_WIDTH + 0.5,
                        "%s: min width экрана %.0f <= %.0f (длинные тексты не расширяют)"
                                        % [tag, ds.get_combined_minimum_size().x, COLUMN_WIDTH])
        var back: Control = ds.get("back_button")
        check(back.is_visible_in_tree() and back.size.y >= MIN_TOUCH_HEIGHT and back.size.y <= 96.0,
                        "%s: «К комнате» высотой %.0f (48..96)" % [tag, back.size.y])
        check(_rect_inside(back.get_global_rect(), vis), "%s: «К комнате» целиком в окне" % tag)
        var title: Label = ds.get("title_label")
        check(title != null and title.text == "Декор мастерской", "%s: заголовок «Декор мастерской»" % tag)
        # предпросмотр
        var pv: Control = ds.get("preview")
        check(pv != null and pv.is_visible_in_tree(), "%s: предпросмотр виден" % tag)
        var pv_rect: Rect2 = pv.get_global_rect()
        check(_rect_inside(pv_rect, ds_rect), "%s: предпросмотр внутри экрана (%s)" % [tag, pv_rect])
        check(pv_rect.size.x <= COLUMN_WIDTH + 1.0, "%s: предпросмотр не растягивает экран по горизонтали" % tag)
        var fit: Rect2 = (pv as RoomView).fitted_canvas_rect()
        check(absf(fit.size.x - fit.size.y) < 0.5 and absf(fit.size.x - minf(pv_rect.size.x, pv_rect.size.y)) < 0.5,
                        "%s: холст предпросмотра — квадрат по меньшей стороне (%.0f)" % [tag, fit.size.x])
        check(_rect_inside(Rect2(pv_rect.position + fit.position, fit.size), ds_rect), "%s: холст внутри экрана" % tag)
        # вкладки слотов
        var tabs: Array = ds.get("tab_buttons")
        check(tabs.size() == 5, "%s: пять вкладок (%d)" % [tag, tabs.size()])
        var pressed_tabs := 0
        for t in tabs:
                var tb: Control = t
                check(tb.is_visible_in_tree(), "%s: вкладка видна" % tag)
                check(tb.size.y >= MIN_TOUCH_HEIGHT, "%s: вкладка высотой %.0f >= 48" % [tag, tb.size.y])
                check(_rect_inside(tb.get_global_rect(), vis), "%s: вкладка целиком в окне" % tag)
                if (tb as Button).button_pressed:
                        pressed_tabs += 1
        check(pressed_tabs == 1, "%s: ровно одна вкладка активна (%d)" % [tag, pressed_tabs])
        # карточки вариантов
        var variants: Array = ds.get("variant_buttons")
        check(variants.size() == 3, "%s: три варианта (%d)" % [tag, variants.size()])
        var pressed_variants := 0
        for v in variants:
                var vb: Control = v
                check(vb.is_visible_in_tree(), "%s: карточка варианта видна" % tag)
                check(vb.size.y >= MIN_TOUCH_HEIGHT, "%s: карточка высотой %.0f >= 48" % [tag, vb.size.y])
                check(_rect_inside(vb.get_global_rect(), vis), "%s: карточка целиком в окне" % tag)
                if (vb as Button).button_pressed:
                        pressed_variants += 1
        check(pressed_variants == 1, "%s: ровно один вариант подсвечен (%d)" % [tag, pressed_variants])
        # статус и нижний отступ
        var st: Control = ds.get("status_label")
        check(st != null and st.is_visible_in_tree() and String(st.get("text")) != "", "%s: строка состояния не пустая" % tag)
        check(int(st.get("autowrap_mode")) != TextServer.AUTOWRAP_OFF, "%s: статус переносится по словам" % tag)
        check(st.get_global_rect().end.y <= ds_rect.end.y - BOTTOM_MARGIN + 0.5,
                        "%s: нижний отступ %.0f >= %.0f" % [tag, ds_rect.end.y - st.get_global_rect().end.y, BOTTOM_MARGIN])
        # колонка интерфейса не шире проектной
        var hud: Object = ui.get("hud")
        var col: Control = (hud as Node).get_parent()
        check(col.size.x <= COLUMN_WIDTH + 1.5, "%s: колонка не шире %.0f (%.0f)" % [tag, COLUMN_WIDTH, col.size.x])
        check(_rect_inside(col.get_global_rect(), vis), "%s: колонка целиком в окне" % tag)


## 30: повторный запуск demo-последовательности (как --screenshot-decor)
## не зависит от предыдущего тестового профиля.
func _test_demo_independence(ui: Control, gs: Node) -> void:
        _current = "stage5_demo_independence"
        # «грязный» профиль: посторонний прогресс и сохранение
        _gs_complete_orders(gs, 5)
        gs.economy.grant(777, 77, 3)
        gs.save_now()
        # demo-последовательность (как в --screenshot-decor terracotta)
        ui.call("_dev_fresh_profile")
        ui.call("_dev_complete_story_orders", 30)
        ui.call("_dev_perform_available_repairs")
        check(gs.room.is_finished(), "demo: профиль доведён до finish_workshop штатно")
        check(gs.is_decor_unlocked(), "demo: декор открыт финальным ремонтом")
        check(gs.orders.completed_count() == 30, "demo: выполнены 30 заказов (прошлый прогресс не мешает)")
        check(gs.room.completed_count() == 10, "demo: выполнены 10 ремонтов")
        check(int(gs.player.coins) == TOTAL_COINS, "demo: монеты равны наградам 30 заказов (%d, грязные 777 исчезли)" % gs.player.coins)
        for slot in DecorDefinition.SLOTS:
                var r: Dictionary = gs.select_decor(DecorDefinition.make_id(slot, "terracotta"))
                check(bool(r.ok), "demo: terracotta установлен в %s" % slot)
        # повторный запуск demo с другим вариантом — от прошлого запуска не зависит
        gs.select_decor("rug_sage")
        gs.save_now()
        ui.call("_dev_fresh_profile")
        ui.call("_dev_complete_story_orders", 30)
        ui.call("_dev_perform_available_repairs")
        check(gs.is_decor_unlocked(), "повторный demo: декор снова открыт")
        for slot in DecorDefinition.SLOTS:
                check(gs.get_equipped_decor(slot) == DecorDefinition.make_id(slot, "craft"),
                        "повторный demo: %s = craft (прошлый выбор не унаследован)" % slot)
        check(int(gs.player.coins) == TOTAL_COINS, "повторный demo: баланс снова базовый (%d)" % gs.player.coins)
        check(gs.orders.completed_count() == 30, "повторный demo: 30 заказов")
