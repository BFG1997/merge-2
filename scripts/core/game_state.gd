extends Node
## GameState — автозагрузка (см. project.godot). Владеет моделями и сервисами,
## связывает их с UI. UI не мутирует модели напрямую и не пишет файлы:
## только читает состояние, вызывает методы GameState и слушит сигналы.
##
## Этап 2:
##  - два независимых генератора (generators: id -> GeneratorService);
##    свойство generator осталось алиасом workshop_box для совместимости;
##  - ProgressionService: открытие цепочек wood/baking по сюжетным заказам;
##  - OrderService: универсальные требования и окно из трёх активных заказов;
##  - сохранения: схема 2, миграция v1 -> v2, порядок восстановления
##    main -> backup -> temp, карантин повреждённых копий.
##
## Модели создаются один раз и сбрасываются на месте (reset/apply_dict),
## поэтому подписки UI на сигналы моделей живут всю сессию.

signal game_loaded(is_new_game: bool)
signal game_reset
signal game_saved(revision: int)
signal toast(text: String)

const APP_VERSION := "0.2.0"
const SCHEMA_VERSION := 2
## Задержка автосохранения после слияния/перемещения/генератора (сек).
const AUTOSAVE_DELAY := 0.8
const GENERATOR_ID := "workshop_box"
const GENERATOR_PANTRY := "pantry"
const STORY_ORDER_01 := "story_01"
## Тексты сообщений об открытии цепочек.
const CHAIN_UNLOCK_TOASTS := {
        "wood": "unlock.wood",
        "baking": "unlock.baking",
}
## Корневые блоки сохранения, известные этой версии.
const KNOWN_SAVE_BLOCKS := [
        "meta", "player", "tutorial", "board", "generators", "inventory",
        "orders", "progression", "room", "daily_rewards", "decor_collection",
        "statistics", "settings", "seasonal",
]

var registry: DataRegistry
var platform: PlatformService
var save_service: SaveService
var economy: EconomyService
var player: PlayerProfile
var board: BoardModel
## Все генераторы: id -> GeneratorService. Заряды и таймеры независимы.
var generators: Dictionary = {}
## Совместимость этапа 1: алиас сервиса «Ящика мастерской».
var generator: GeneratorService
## Последний использованный генератор (для строки статуса внизу экрана).
var last_generator_id := GENERATOR_ID
var orders: OrderService
var progression: ProgressionService
var router: SceneRouter
var stats: GameStats
var settings: Dictionary = {"language": "ru"}

var profile_id := ""
var revision := 0
var created_at_utc := ""
var last_platform := "local"
var is_new_game := true
## Загруженный профиль был мигрирован из схемы 1 (этап 1).
var migrated_from_v1 := false

## Только для автотестов: изолированный каталог сохранений.
var test_save_dir := ""
## Только для автотестов: подмена платформенного сервиса.
var test_platform: PlatformService = null

var _autosave_countdown := -1.0
var _save_lock := false
var _loading := false
var _initialized := false
## Карантин повреждённых сохранений не создан: новый профиль живёт только
## в памяти, автосохранение заблокировано до явного сброса прогресса.
var _save_blocked := false
## Неизвестные блоки чужой/старой версии — сохраняются при следующей записи.
var _extra_save_blocks: Dictionary = {}
## После успешного применения мигрированных данных нужно немедленно
## записать сохранение новой схемы (старый main остаётся в backup).
var _pending_migration_save := false


func _ready() -> void:
        # работаем даже при паузе, чтобы автосейв не останавливался
        process_mode = Node.PROCESS_MODE_ALWAYS
        initialize_game()


func initialize_game() -> void:
        if _initialized:
                return
        _initialized = true
        registry = DataRegistry.new()
        registry.load_all()
        if test_platform != null:
                platform = test_platform
        else:
                platform = PlatformFactory.create_default()
        if test_save_dir != "" and platform is LocalPlatformService:
                (platform as LocalPlatformService).base_dir = test_save_dir
        platform.initialize()
        save_service = SaveService.new(platform)
        player = PlayerProfile.new()
        economy = EconomyService.new(player)
        stats = GameStats.new()
        board = BoardModel.new()
        progression = ProgressionService.new()
        orders = OrderService.new(registry, progression)
        generators.clear()
        for gid in registry.generators:
                var def: GeneratorDefinition = registry.generators[gid]
                var svc := GeneratorService.new(def, board, registry, progression)
                generators[gid] = svc
        generator = generators.get(GENERATOR_ID)
        if generator == null:
                push_warning("GameState: определение генератора '%s' не найдено" % GENERATOR_ID)
        router = SceneRouter.new(get_tree() if is_inside_tree() else null)
        _connect_models()
        load_game()


func _connect_models() -> void:
        board.cell_changed.connect(_on_board_cell_changed)
        board.item_moved.connect(_on_item_moved)
        board.items_merged.connect(_on_items_merged)
        for gid in generators:
                (generators[gid] as GeneratorService).item_spawned.connect(_on_item_spawned)
        orders.order_completed.connect(_on_order_completed)
        player.changed.connect(_on_player_changed)
        save_service.saved.connect(_on_saved)
        progression.chain_unlocked.connect(_on_chain_unlocked)


func _process(delta: float) -> void:
        stats.playtime_seconds += delta
        # отложенное автосохранение
        if _autosave_countdown > 0.0:
                _autosave_countdown -= delta
                if _autosave_countdown <= 0.0:
                        _do_save()
        # пересчёт подзарядки генераторов (дёшево, сигнал только при изменении)
        for gid in generators:
                (generators[gid] as GeneratorService).recompute(_now())


func _notification(what: int) -> void:
        # сворачивание, потеря фокуса, закрытие — немедленное сохранение
        if what in [
                NOTIFICATION_WM_CLOSE_REQUEST,
                NOTIFICATION_WM_GO_BACK_REQUEST,
                NOTIFICATION_APPLICATION_PAUSED,
                NOTIFICATION_WM_WINDOW_FOCUS_OUT,
        ]:
                save_now()


# ---------------------------------------------------------------- загрузка

## Полный порядок восстановления: main -> backup -> temp.
## temp используется только если main и backup не применились.
## Если не применилось ничего — карантин повреждённых копий и новый профиль
## (автосохранение блокируется, только если карантин создать не удалось).
func load_game() -> void:
        _loading = true
        var loaded := false
        var used_temp := false
        var data := save_service.read_main()
        if not data.is_empty():
                loaded = _try_apply(data)
        if not loaded:
                var backup := save_service.read_backup()
                if not backup.is_empty():
                        loaded = _try_apply(backup)
                        if loaded:
                                # самовосстановление main из backup
                                save_service.restore_main_from_backup()
        if not loaded:
                var temp := save_service.read_temp()
                if not temp.is_empty():
                        loaded = _try_apply(temp)
                        if loaded:
                                used_temp = true
        _loading = false
        if loaded:
                is_new_game = false
                if used_temp:
                        # новый main создаётся копией temp; temp не удаляем
                        if save_service.restore_main_from_temp():
                                push_warning("GameState: прогресс восстановлен из profile_temp.json")
                        else:
                                push_error("GameState: не удалось восстановить main из temp")
                if _pending_migration_save:
                        _pending_migration_save = false
                        migrated_from_v1 = true
                        # новая схема записывается ТОЛЬКО после успешного
                        # применения; старый main при этом уходит в backup
                        save_now()
        else:
                var had_files := save_service.has_any_save() or platform.save_file_exists(SaveService.FILE_TEMP)
                new_game()
                if had_files:
                        var quarantine_dir := save_service.quarantine_corrupted()
                        if quarantine_dir == "":
                                _save_blocked = true
                                push_error("GameState: карантин повреждённых сохранений не создан — автосохранение заблокировано до сброса прогресса")
                        else:
                                push_warning("GameState: повреждённые сохранения скопированы в " + quarantine_dir)
                        toast.emit(Loc.t("toast.save_unrecoverable"))
        game_loaded.emit(is_new_game)


## Попытка применить сохранение: старая схема мигрируется, затем применяется.
func _try_apply(data: Dictionary) -> bool:
        var meta: Variant = data.get("meta")
        if not (meta is Dictionary):
                return false
        var schema := int((meta as Dictionary).get("schema_version", 0))
        if schema > SCHEMA_VERSION:
                return false
        if schema < SCHEMA_VERSION:
                data = _migrate_v1_to_v2(data)
                _pending_migration_save = true
        return apply_save(data)


func new_game() -> void:
        _loading = true
        if profile_id == "":
                profile_id = UuidUtil.generate()
        created_at_utc = Time.get_datetime_string_from_system(true)
        revision = 0
        last_platform = platform.platform_id
        player.reset()
        stats.reset()
        board.reset()
        orders.reset()
        progression.reset()
        for gid in generators:
                (generators[gid] as GeneratorService).reset()
        _attach_generators_default()
        settings = {"language": "ru"}
        _extra_save_blocks.clear()
        _loading = false
        game_reset.emit()


## Применение сохранения. false — данные невалидны (caller пробует следующую копию).
func apply_save(data: Dictionary) -> bool:
        if not (data.get("meta") is Dictionary):
                return false
        var meta: Dictionary = data["meta"]
        if int(meta.get("schema_version", 0)) != SCHEMA_VERSION:
                return false
        var pid := String(meta.get("profile_id", ""))
        if pid == "":
                return false
        _loading = true
        profile_id = pid
        revision = maxi(int(meta.get("revision", 0)), 0)
        created_at_utc = String(meta.get("created_at", ""))
        last_platform = String(meta.get("last_platform", "local"))
        var ok := true
        # игрок
        if data.get("player") is Dictionary:
                player.apply_dict(data["player"])
        else:
                ok = false
        # поле (все 48 клеток, включая клетки генераторов; item_id и
        # генераторы проверяются по DataRegistry)
        board.reset()
        if ok and data.get("board") is Array:
                if not board.apply_dict(data["board"], registry):
                        push_warning("GameState: блок board невалиден (проверка DataRegistry)")
                        ok = false
        # генераторы: независимые заряды и таймеры + оффлайн-пересчёт
        if ok:
                var gen_block: Dictionary = {}
                if data.get("generators") is Dictionary:
                        gen_block = data["generators"]
                for gid in generators:
                        var svc: GeneratorService = generators[gid]
                        svc.reset()
                        if gen_block.get(gid) is Dictionary:
                                svc.apply_dict(gen_block[gid])
                        svc.recompute(_now())
                # самовосстановление: каждый генератор обязан быть на поле
                _attach_generators_default()
        # заказы (выполняются до прогрессии: открытия выводятся из completed)
        orders.reset()
        if ok and data.get("orders") is Dictionary:
                orders.apply_dict(data["orders"])
        # прогрессия + повторное открытие по завершённым заказам
        if ok:
                progression.reset()
                progression.apply_dict(data.get("progression"), orders.completed)
        # статистика и настройки
        if data.get("statistics") is Dictionary:
                stats.apply_dict(data["statistics"])
        if data.get("settings") is Dictionary:
                settings = (data["settings"] as Dictionary).duplicate()
        # неизвестные блоки — сохранить при следующей записи
        _extra_save_blocks.clear()
        for key in data:
                if key is String and not KNOWN_SAVE_BLOCKS.has(key):
                        _extra_save_blocks[key] = data[key]
        _loading = false
        if ok:
                game_reset.emit()
        return ok


# ---------------------------------------------------------------- миграция v1 -> v2

## Миграция сохранения схемы 1 (первый этап) в схему 2. Идемпотентна:
## повторный вызов не добавляет pantry повторно и не начисляет награды.
## Исходный словарь не мутируется (duplicate). Награды не выдаются.
func _migrate_v1_to_v2(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        meta_d["schema_version"] = SCHEMA_VERSION
        meta_d["app_version"] = APP_VERSION
        d["meta"] = meta_d
        # 1. генераторы: добавляем pantry (если ещё нет)
        var pantry_def := registry.get_generator(GENERATOR_PANTRY)
        if pantry_def != null:
                var gens: Dictionary = {}
                if d.get("generators") is Dictionary:
                        gens = d["generators"]
                if not gens.has(GENERATOR_PANTRY):
                        gens[GENERATOR_PANTRY] = {
                                "id": GENERATOR_PANTRY,
                                "charges": pantry_def.initial_charges,
                                "last_recharge_unix": _now(),
                        }
                d["generators"] = gens
                # 2. поле: закрепляем кладовую в её клетке; предмет из этой
                # клетки переезжает на первую свободную
                if d.get("board") is Array and (d["board"] as Array).size() == BoardModel.CELL_COUNT:
                        var arr: Array = d["board"]
                        var pantry_cell := {"kind": "generator", "generator_id": GENERATOR_PANTRY}
                        var entry: Variant = arr[pantry_def.board_index]
                        if entry is Dictionary and (entry as Dictionary).get("kind") == "empty":
                                arr[pantry_def.board_index] = pantry_cell
                        else:
                                var free := -1
                                for i in range(arr.size()):
                                        var e: Variant = arr[i]
                                        if e is Dictionary and (e as Dictionary).get("kind") == "empty":
                                                free = i
                                                break
                                if entry is Dictionary and (entry as Dictionary).get("kind") == "item" and free != -1:
                                        arr[free] = entry
                                elif entry is Dictionary and (entry as Dictionary).get("kind") == "item":
                                        push_warning("Миграция: нет свободной клетки, предмет в клетке кладовой утерян")
                                arr[pantry_def.board_index] = pantry_cell
        # 3. прогрессия: sewing/packing открыты, wood/baking — по завершённым
        # заказам (старые сохранения первого этапа их не содержат)
        var completed: Dictionary = {}
        if d.get("orders") is Dictionary and (d["orders"] as Dictionary).get("completed") is Dictionary:
                completed = (d["orders"] as Dictionary)["completed"]
        d["progression"] = {
                "unlocked_chains": {
                        "sewing": true,
                        "packing": true,
                        "wood": completed.has("story_06"),
                        "baking": completed.has("story_12"),
                },
        }
        return d


# ---------------------------------------------------------------- сохранение

func build_save_data() -> Dictionary:
        revision += 1
        var generators_dict: Dictionary = {}
        for gid in generators:
                generators_dict[gid] = (generators[gid] as GeneratorService).to_dict()
        var data := {
                "meta": {
                        "schema_version": SCHEMA_VERSION,
                        "revision": revision,
                        "profile_id": profile_id,
                        "created_at": created_at_utc,
                        "updated_at": Time.get_datetime_string_from_system(true),
                        "last_platform": platform.platform_id,
                        "app_version": APP_VERSION,
                        "last_write_id": "",
                },
                "player": player.to_dict(),
                "tutorial": {"finished": false},
                "board": board.to_dict(),
                "generators": generators_dict,
                "inventory": {"items": []},
                "orders": orders.to_dict(),
                "progression": progression.to_dict(),
                "room": {"level": 0},
                "daily_rewards": {"last_claim_unix": 0.0},
                "decor_collection": {"owned": []},
                "statistics": stats.to_dict(),
                "settings": settings.duplicate(),
                "seasonal": {"active": "none"},
        }
        # неизвестные блоки старых версий переносим дальше
        for key in _extra_save_blocks:
                if not data.has(key):
                        data[key] = _extra_save_blocks[key]
        return data


## Отложенное автосохранение (схлопывает серию изменений в одну запись).
func request_autosave() -> void:
        if _loading or _save_blocked:
                return
        _autosave_countdown = AUTOSAVE_DELAY


## Немедленное сохранение.
func save_now() -> void:
        _autosave_countdown = -1.0
        _do_save()


func _do_save() -> void:
        if _save_lock or _loading:
                return
        if _save_blocked:
                push_warning("GameState: сохранение заблокировано (повреждённые файлы не удалось скопировать в карантин)")
                return
        _save_lock = true
        var data := build_save_data()
        var ok := save_service.save_game(data)
        _save_lock = false
        if ok:
                stats.total_saves += 1
        else:
                push_error("GameState: не удалось сохранить игру")
                toast.emit(Loc.t("toast.save_failed"))


# ---------------------------------------------------------------- действия UI

## Универсальный доступ к сервису генератора по id.
func get_generator_service(generator_id: String) -> GeneratorService:
        return generators.get(generator_id) as GeneratorService


## Нажатие на генератор (по generator_id клетки). Возвращает результат
## GeneratorService.try_spawn.
func try_use_generator(generator_id: String = GENERATOR_ID) -> Dictionary:
        var svc := get_generator_service(generator_id)
        if svc == null:
                return {"ok": false, "reason": "no_generator", "index": -1, "item": null}
        last_generator_id = generator_id
        var r := svc.try_spawn(_now())
        if not r.ok:
                match String(r.reason):
                        "field_full":
                                toast.emit(Loc.t("gen.status.full"))
                        "recharging":
                                toast.emit(Loc.t("gen.status.recharging_short"))
                        "no_available_items":
                                toast.emit(Loc.t("gen.no_available_items"))
        return r


## Выполнение заказа. Возвращает результат OrderService.
func fulfill_order(order_id: String) -> Dictionary:
        return orders.fulfill(order_id, board, economy, revision)


## Полный сброс прогресса (с подтверждением из UI). Снимает блокировку
## сохранения, возникшую из-за неудачного карантина.
func reset_progress() -> void:
        save_service.reset_all()
        _save_blocked = false
        new_game()
        save_now()
        router.go_to_main()


# ---------------------------------------------------------------- тексты состояния

## Строка статуса генератора (по умолчанию — последнего использованного).
@warning_ignore("integer_division")
func generator_status_text(generator_id: String = "") -> String:
        var gid := generator_id if generator_id != "" else last_generator_id
        var svc := get_generator_service(gid)
        if svc == null:
                return ""
        var now := _now()
        var ch := svc.get_display_charges(now)
        if board.free_cell_count() == 0:
                return Loc.t("gen.status.full")
        if ch <= 0:
                var secs := int(svc.seconds_to_next_charge(now))
                return Loc.t("gen.status.recharging") % [svc.definition.display_name, secs / 60, secs % 60]
        return Loc.t("gen.status.ready") % [svc.definition.display_name, ch, svc.definition.max_charges]


func generator_display_charges(generator_id: String = "") -> int:
        var gid := generator_id if generator_id != "" else last_generator_id
        var svc := get_generator_service(gid)
        if svc == null:
                return 0
        return svc.get_display_charges(_now())


## Состояние генератора для отрисовки: 0 — готов, 1 — восстанавливается,
## 2 — поле заполнено.
func generator_state(generator_id: String = "") -> int:
        var gid := generator_id if generator_id != "" else last_generator_id
        var svc := get_generator_service(gid)
        if svc == null:
                return 0
        if board.free_cell_count() == 0:
                return 2
        if svc.get_display_charges(_now()) <= 0:
                return 1
        return 0


# ---------------------------------------------------------------- внутреннее

func _attach_generators_default() -> void:
        for gid in generators:
                var svc: GeneratorService = generators[gid]
                if board.find_generator_index(gid) != -1:
                        continue
                var def := svc.definition
                if board.attach_generator(def.board_index, gid):
                        continue
                var free := board.first_empty_index()
                if free != -1:
                        board.attach_generator(free, gid)
                        push_warning("GameState: генератор %s размещён в резервной клетке %d" % [gid, free])
                else:
                        push_error("GameState: нет свободной клетки для генератора " + gid)


func _now() -> float:
        var t := platform.get_server_time()
        if t <= 0.0:
                t = Time.get_unix_time_from_system()
        return t


func _on_board_cell_changed(_index: int) -> void:
        request_autosave()


func _on_item_spawned(_index: int, _item: ItemInstance) -> void:
        stats.items_spawned += 1


func _on_item_moved(_from: int, _to: int, _item: ItemInstance) -> void:
        stats.moves_done += 1


func _on_items_merged(_source: int, _target: int, _new_item: ItemInstance) -> void:
        stats.merges_done += 1


func _on_order_completed(_order_id: String, reward: Dictionary) -> void:
        stats.orders_done += 1
        # после выполнения заказа — немедленное сохранение
        save_now()
        var text := Loc.t("toast.order_done") % [int(reward.get("coins", 0)), int(reward.get("xp", 0))]
        var stars := int(reward.get("stars", 0))
        if stars > 0:
                text += Loc.t("toast.order_stars") % stars
        toast.emit(text)


func _on_player_changed() -> void:
        # UI слушает player.changed напрямую (анимации валют)
        pass


func _on_chain_unlocked(chain: String) -> void:
        if _loading:
                return
        var key := String(CHAIN_UNLOCK_TOASTS.get(chain, ""))
        if key != "":
                toast.emit(Loc.t(key))
        request_autosave()


func _on_saved(rev: int) -> void:
        game_saved.emit(rev)
