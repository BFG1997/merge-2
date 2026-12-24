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
##  - сохранения: миграция v1 -> v2, порядок восстановления
##    main -> backup -> temp, карантин повреждённых копий.
## Этап 3:
##  - RoomService: последовательный ремонт комнаты за звёзды, слои комнаты
##    вычисляются из completed_repairs;
##  - открытие wood/baking стало комбинированным (заказ + ремонт);
##  - сохранения: схема 3, последовательные миграции v1 -> v2 -> v3.
## Этап 5:
##  - DecorService: бесплатное декоративное оформление восстановленной
##    мастерской (5 слотов × 3 варианта), открывается финальным ремонтом
##    finish_workshop; блок decor_collection перешёл под управление
##    DecorService (аналогично room -> RoomService на этапе 3);
##  - сохранения: схема 4, последовательные миграции v1 -> v2 -> v3 -> v4.
## Этап 6:
##  - InventoryService: инвентарь на три ячейки для временного хранения
##    предметов вне merge-поля (перенос поле <-> инвентарь без копий,
##    дублей и изменения уровня); блок inventory перешёл под управление
##    InventoryService (аналогично room и decor_collection);
##  - сохранения: схема 5, последовательные миграции v1 -> v2 -> v3 -> v4
##    -> v5 (старые профили получают пустой инвентарь на три ячейки).
## Этап 7:
##  - TutorialService: ненавязчивое пошаговое обучение основному циклу
##    (генератор -> слияние -> заказ -> первый ремонт remove_boxes);
##    сервис хранит только состояние обучения, переходы приходят из
##    штатных игровых событий, сигнал tutorial_changed уведомляет UI;
##    шаг продвигается только при фактическом изменении (ровно один
##    сигнал и одно сохранение), повторные события ничего не пишут;
##  - синхронизация с прогрессом при загрузке: действия, выполненные
##    раньше подсказки, засчитываются автоматически (по выполненным
##    заказам/ремонтам и статистикам GameStats), обучение не застревает;
##  - сохранения: схема 6, последовательные миграции v1 -> ... -> v5 ->
##    v6; блок tutorial перешёл под управление TutorialService.
## Этап 8:
##  - DailyRewardService: полноценная ежедневная награда — семидневный
##    цикл, одна награда за календарные сутки UTC (floor(unix/86400),
##    НЕ «24 часа с прошлого получения»), серия продолжается только
##    получением «вчера по UTC», пропуск дней начинает серию заново,
##    total_claims никогда не сбрасывается; награда не выдаётся
##    автоматически (только claim_daily_reward() по нажатию игрока);
##  - claim_daily_reward(): проверка -> изменение DailyRewardService ->
##    начисление монет EconomyService -> сигнал daily_reward_changed ->
##    toast -> ровно одно немедленное сохранение; при неуспехе ничего
##    не меняется (валюты, ревизия, total_saves, сигналы);
##  - базовая обработка отката часов (clock_rollback): награда не
##    выдаётся, серия не сбрасывается, остальная игра не блокируется
##    (в MVP используется существующий PlatformService/локальное время);
##  - сохранения: схема 7, последовательные миграции v1 -> ... -> v6 ->
##    v7; блок daily_rewards перешёл под управление DailyRewardService
##    (из PASSTHROUGH_SAVE_BLOCKS).
## Этап 9:
##  - AdsService + провайдеры (AdsProvider/NullAdsProvider/
##    MockAdsProvider): rewarded «Бесплатные монеты · ▶» (50 монет за
##    полностью подтверждённый показ) и редкий interstitial после
##    выполнения заказов (каждый 5-й, cooldown 180 сек, только в
##    безопасный момент); монеты начисляются ТОЛЬКО после
##    подтверждённого rewarded-callback (show_rewarded -> reward);
##  - production без SDK честно использует NullAdsProvider: доступность
##    false, показы unavailable, никаких имитаций; MockAdsProvider —
##    только автотесты и demo (--screenshot-ads) через set_ads_provider;
##  - сохранения: схема 8, последовательные миграции v1 -> ... -> v7 ->
##    v8; блок ads под управлением AdsService (cooldown и статистика
##    переживают перезапуск; активный запрос не сериализуется).
## Этап 9.1:
##  - timestamp фактического interstitial-показа фиксируется в момент
##    первого валидного ad_shown (а не при создании запроса): AdsService
##    получает время через строго контролируемый time provider —
##    GameState передаёт ему свою функцию _now при создании сервиса;
##    отложенный платформенным SDK ad_shown больше не сокращает
##    cooldown на задержку открытия (было: 1000 вместо фактических 1100).
## Этап 10:
##  - безопасная абстракция облачных сохранений: CloudSaveService +
##    провайдеры (CloudSaveProvider/NullCloudSaveProvider/
##    MockCloudSaveProvider) и единый классификатор CloudSaveCompare;
##    локальное сохранение остаётся основным и полностью работает без
##    облака; production честно использует NullCloudSaveProvider
##    (облако недоступно, без имитаций), mock — только автотесты и
##    demo (--screenshot-cloud) через set_cloud_provider;
##  - GameState владеет CloudSaveService, предоставляет UI публичные
##    методы (cloud_check/cloud_upload/cloud_download/cloud_delete) и
##    ЕДИНСТВЕННЫЙ применяет облачную копию к локальному профилю:
##    резервное сохранение текущего состояния -> валидация и миграция
##    существующими механизмами (validate_cloud_save/_migrate_to_current)
##    -> применение целиком -> сохранение; при ошибке локальный профиль
##    восстанавливается из main (load_game), ложного «Загружено» нет;
##  - upload отправляет только проверенный снимок (build_cloud_snapshot
##    БЕЗ увеличения ревизии и без записи файлов); облачные операции не
##    меняют ревизию и не создают лишних сохранений; технические
##    метаданные последней операции — в отдельном cloud_sync.json
##    (не входит в игровое сохранение и не увеличивает ревизию);
##  - сброс прогресса не удаляет облако и не запускает автоматический
##    upload; перезапись другой облачной копии — только с подтверждением.
##
## Этап 11:
##  - настоящая Web-версия и платформенный слой Яндекс Игр: реальный
##    YandexPlatformService (локальные файлы user:// остаются основным
##    сохранением + SDK/loading/ready/unavailable/error + серверное время
##    ysdk.serverTime()), YandexAdsProvider (onRewarded — подтверждённый
##    просмотр; onOpen interstitial — фактический показ; во время показа
##    ввод заблокирован, звук заглушён) и YandexCloudSaveProvider (одна
##    полная JSON-запись профиля в выделенном ключе player data; честные
##    статусы unavailable/auth_required; все правила stale_read/verify
##    сохранены без ослабления);
##  - провайдеры выбираются централизованно PlatformFactory по факту
##    платформы: Windows/Linux/Android — Null-провайдеры, Web — Яндекс;
##    mock — только автотесты и demo через set_*_provider;
##  - состояние SDK честно отражается в UI: sdk_loading/
##    sdk_unavailable/auth_required; авторизация не запрашивается
##    автоматически; LoadingAPI.ready() вызывается, когда игрок может
##    приступать к игре.
##
## Модели создаются один раз и сбрасываются на месте (reset/apply_dict),
## поэтому подписки UI на сигналы моделей живут всю сессию.
## Work 11: orders.repeat хранит seed, номера и полные повторяющиеся заказы
## в прежней схеме 8; облачный снимок использует тот же _build_save_payload.

signal game_loaded(is_new_game: bool)
signal game_reset
signal game_saved(revision: int)
signal toast(text: String)
## Декор изменился (успешный выбор варианта или открытие после ремонта).
signal decor_changed
## Инвентарь изменился (успешный перенос предмета поле <-> инвентарь;
## unsuccessful операции сигнал не отправляют).
signal inventory_changed
## Шаг обучения изменился (фактический переход: успех notify_*, skip или
## синхронизация с прогрессом). Повторные события сигнал не отправляют.
signal tutorial_changed
## Ежедневная награда изменилась: фактическое успешное получение либо
## необходимое обновление после загрузки/сброса профиля. Периодический
## пересчёт countdown сигнал не отправляет и сохранений не создаёт.
signal daily_reward_changed
## Реклама изменилась (этап 9): подтверждённый rewarded, фактический
## interstitial-показ, смена провайдера либо обновление после
## загрузки/сброса профиля. Неудачные попытки показа сигнал не
## отправляют.
signal ads_changed
## Облако изменилось (этап 10): статус синхронизации, результат операции
## или смена провайдера. UI (панель облака) только читает состояние и
## слушит этот сигнал — решения принимает GameState/CloudSaveService.
signal cloud_changed

const APP_VERSION := "0.12.0"
const SCHEMA_VERSION := 8
## Исторические версии схемы (для последовательных миграций).
const SCHEMA_V1 := 1
const SCHEMA_V2 := 2
const SCHEMA_V3 := 3
const SCHEMA_V4 := 4
const SCHEMA_V5 := 5
const SCHEMA_V6 := 6
const SCHEMA_V7 := 7
## Награда за один полностью подтверждённый rewarded-показ (этап 9).
const REWARDED_COINS := 50
## Interstitial показывается на заказах с порядковым номером,
## кратным этому шагу (5, 10, 15, ...), начиная с него же.
const INTERSTITIAL_ORDER_STEP := 5
## Cooldown между фактическими interstitial-показами (сек) — в AdsService.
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
        "orders", "progression", "room", "daily_rewards", "ads",
        "decor_collection", "statistics", "settings", "seasonal",
]
## Блоки без реализованных сервисов (появятся на следующих этапах):
## при загрузке запоминаются и переносятся в следующее сохранение
## БЕЗ ИЗМЕНЕНИЙ — данные будущих систем не уничтожаются.
## Этап 3: блок room перешёл под управление RoomService и исключён
## из этого списка. Этап 5: блок decor_collection перешёл под
## управление DecorService. Этап 6: блок inventory перешёл под
## управление InventoryService и исключён из этого списка.
## Этап 7: блок tutorial перешёл под управление TutorialService и
## исключён из этого списка. Этап 8: блок daily_rewards перешёл под
## управление DailyRewardService и исключён из этого списка.
## Этап 9: блок ads перешёл под управление AdsService.
const PASSTHROUGH_SAVE_BLOCKS := [
        "seasonal",
]
## Начальные значения этих блоков — только для действительно нового профиля.
## Блок room нового профиля сериализует RoomService (completed_repairs пуст),
## блок decor_collection — DecorService (owned пуст, equipped пуст),
## блок inventory — InventoryService (три пустые ячейки), блок tutorial —
## TutorialService (шаг generator, не завершено), блок daily_rewards —
## DailyRewardService (получений ещё не было).
const INITIAL_SAVE_BLOCKS := {
        "seasonal": {"active": "none"},
}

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
## Комната мастерской: последовательный ремонт за звёзды (этап 3).
var room: RoomService
## Декоративное оформление восстановленной мастерской (этап 5).
var decor: DecorService
## Инвентарь: три ячейки временного хранения предметов (этап 6).
var inventory: InventoryService
## Обучение основному циклу (этап 7): только состояние обучения,
## никаких игровых действий.
var tutorial: TutorialService
## Ежедневная награда (этап 8): семидневный цикл, серия по UTC-суткам.
var rewards: DailyRewardService
## Реклама (этап 9): оркестрация rewarded/interstitial, статистика и
## cooldown; провайдер — NullAdsProvider (production) или mock (тесты).
var ads: AdsService
## Облачные сохранения (этап 10): оркестрация операций и статус
## синхронизации; провайдер — NullCloudSaveProvider (production) или
## mock (тесты/demo). Локальное сохранение остаётся основным.
var cloud: CloudSaveService
## last_write_id последней УСПЕШНОЙ локальной записи (runtime-значение
## для сравнения копий; заполняется при сохранении и загрузке профиля;
## в само сохранение его пишет SaveService). Этап 10.
var last_write_id := ""
## Имя файла технических метаданных облака (ОТДЕЛЬНО от игрового
## сохранения: не входит в корневые блоки и не увеличивает ревизию
## при изменении статуса). Этап 10.
const CLOUD_SYNC_FILE := "cloud_sync.json"
var router: SceneRouter
var stats: GameStats
var settings: Dictionary = {"language": "ru"}

## Безопасный момент для interstitial (этап 9): UI (MainUI — единственный
## владелец экранов) сообщает, что игрок на стабильном главном экране:
## нет drag-and-drop, открытых инвентаря/экрана награды/меню/модальных
## окон, ремонта и выбора декора. GameState только читает флаг.
var ads_ui_safe := true

var profile_id := ""
var revision := 0
var created_at_utc := ""
var last_platform := "local"
var is_new_game := true
## Загруженный профиль был мигрирован из схемы 1 (этап 1).
var migrated_from_v1 := false
## Загруженный профиль был мигрирован из схемы 2 (этап 2 -> этап 3).
var migrated_from_v2 := false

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
## Загруженные блоки без сервисов (tutorial, inventory, ...) — переносятся
## в сохранение без изменений; пуст для нового профиля.
var _passthrough_save_blocks: Dictionary = {}
## После успешного применения мигрированных данных нужно немедленно
## записать сохранение новой схемы (старый main остаётся в backup).
## Сбрасывается перед КАЖДОЙ попыткой загрузки копии и устанавливается
## ТОЛЬКО после успешного apply_save() мигрированных данных.
var _pending_migration_save := false
## Схема-источник миграции (1 или 2) — для флагов migrated_from_*.
var _migration_source := 0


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
        room = RoomService.new(registry)
        decor = DecorService.new(registry)
        inventory = InventoryService.new()
        tutorial = TutorialService.new()
        rewards = DailyRewardService.new()
        # реклама (этап 9): оркестрация в AdsService. Этап 11: production-
        # провайдер выбирается PlatformFactory по факту платформы —
        # Windows/Linux/Android: NullAdsProvider; Web: YandexAdsProvider
        # (честные статусы, пока SDK не готов; при недоступном SDK —
        # unavailable без имитаций). Этап 9.1: сервис получает строго
        # контролируемый источник времени — собственную функцию _now
        # GameState (server time -> system fallback), чтобы timestamp
        # фактического interstitial-показа фиксировался в момент первого
        # валидного ad_shown. Mock-провайдеры — только автотесты и demo
        # (--screenshot-ads) через set_ads_provider.
        ads = AdsService.new(_now)
        ads.set_provider(PlatformFactory.create_ads_provider(platform))
        # облачные сохранения (этап 10): оркестрация в CloudSaveService.
        # Этап 11: production-провайдер выбирается PlatformFactory по
        # факту платформы — Windows/Linux/Android: NullCloudSaveProvider;
        # Web: YandexCloudSaveProvider (одна полная JSON-запись профиля в
        # выделенном ключе player data; unavailable/auth_required;
        # stale_read/verify — без ослабления). Сервис получает строго
        # контролируемые источники состояния (те же правила, что у
        # AdsService в 9.1): время, локальную копию для сравнения, снимок
        # для upload и валидатор/мигратор облачных данных — прямого
        # доступа к UI, файлам и системным часам у сервиса нет.
        # Mock-провайдеры — только автотесты и demo (--screenshot-cloud)
        # через set_cloud_provider.
        cloud = CloudSaveService.new(_now, _cloud_local_info,
                        build_cloud_snapshot, validate_cloud_save)
        cloud.set_provider(PlatformFactory.create_cloud_provider(platform))
        cloud.status_changed.connect(_on_cloud_status_changed)
        # этап 11: состояние SDK Яндекс честно отражается в UI (реклама
        # и облако обновляются по факту loading/ready/unavailable/error);
        # на других платформах подключения нет
        if platform is YandexPlatformService:
                (platform as YandexPlatformService).sdk.state_changed.connect(
                                _on_platform_sdk_state_changed)
        # условия открытия wood/baking учитывают ремонты комнаты
        progression.room = room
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
        # генератор передаёт свой id третьим аргументом обработчика
        # (для обучения: шаг generator завершает только workshop_box)
        for gid in generators:
                (generators[gid] as GeneratorService).item_spawned.connect(
                                _on_item_spawned.bind(gid))
        orders.order_completed.connect(_on_order_completed)
        player.changed.connect(_on_player_changed)
        save_service.saved.connect(_on_saved)
        progression.chain_unlocked.connect(_on_chain_unlocked)
        room.repair_completed.connect(_on_repair_completed)
        ads.reward_confirmed.connect(_on_ads_reward_confirmed)
        ads.interstitial_shown.connect(_on_ads_interstitial_shown)


## Состояние SDK Яндекс изменилось (loading/ready/unavailable/error):
## честно обновить UI рекламы и облака. Решения не принимает — только
## уведомление о новом состоянии платформенных сервисов.
func _on_platform_sdk_state_changed(_new_state: String, _old_state: String) -> void:
        ads_changed.emit()
        cloud_changed.emit()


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
        # признаки прошлой загрузки не должны переживать новую попытку
        _pending_migration_save = false
        _migration_source = 0
        migrated_from_v1 = false
        migrated_from_v2 = false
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
                        migrated_from_v1 = _migration_source <= SCHEMA_V1
                        migrated_from_v2 = _migration_source == SCHEMA_V2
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


## Попытка применить сохранение: старые схемы последовательно мигрируются
## (v1 -> v2 -> v3), затем данные применяются.
## _pending_migration_save сбрасывается перед каждой новой попыткой и
## устанавливается только при успешном apply_save() МИГРИРОВАННЫХ данных
## (если v1-main не применился, а затем загрузился v2/v3-backup — профиль
## не считается мигрированным из v1).
func _try_apply(data: Dictionary) -> bool:
        _pending_migration_save = false
        var meta: Variant = data.get("meta")
        if not (meta is Dictionary):
                return false
        var schema := int((meta as Dictionary).get("schema_version", 0))
        if schema > SCHEMA_VERSION:
                return false
        var from_old := schema < SCHEMA_VERSION
        if from_old:
                data = _migrate_to_current(data, schema)
        var ok := apply_save(data)
        if ok and from_old:
                _pending_migration_save = true
                _migration_source = schema
        return ok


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
        orders.reset(profile_id)
        progression.reset()
        room.reset()
        decor.reset()
        inventory.reset()
        tutorial.reset()
        rewards.reset()
        ads.reset()
        daily_reward_changed.emit()
        ads_changed.emit()
        for gid in generators:
                (generators[gid] as GeneratorService).reset()
        _attach_generators_default()
        settings = {"language": "ru"}
        _extra_save_blocks.clear()
        # новый профиль — блоки без сервисов записываются с начальными значениями
        _passthrough_save_blocks.clear()
        # этап 10: новый профиль — своя линейность записи; облачное
        # ожидание и данные чтения старого профиля отменяются (поздние
        # callbacks ничего не применят)
        last_write_id = ""
        if cloud != null:
                cloud.notify_profile_changed()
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
        # этап 10: текущий last_write_id применённой копии — для сравнения
        # с облаком (снимок upload наследует линейность записи)
        last_write_id = String(meta.get("last_write_id", ""))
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
        # инвентарь (этап 6): три ячейки; некорректные записи пропускаются
        # без падения; пересечения instance_id с полом (внешние/битые
        # данные) отбрасываются из инвентаря — предмет остаётся на поле
        inventory.reset()
        if ok:
                var inv_data: Variant = data.get("inventory")
                if inv_data != null and not inventory.apply_dict(inv_data):
                        push_warning("GameState: блок inventory невалиден — инвентарь пуст")
                var dropped := 0
                for i in range(inventory.capacity()):
                        var inv_item: ItemInstance = inventory.get_item(i)
                        if inv_item != null \
                                        and board.find_item_index_by_instance(inv_item.instance_id) != -1:
                                inventory.remove_instance(inv_item.instance_id)
                                dropped += 1
                if dropped > 0:
                        push_warning("GameState: %d предметов инвентаря уже на поле — дубликаты отброшены" % dropped)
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
        # заказы (выполняются до комнаты и прогрессии: открытия выводятся
        # из completed и completed_repairs)
        orders.reset(profile_id)
        if ok and data.get("orders") is Dictionary:
                orders.apply_dict(data["orders"])
        # комната — ДО финального пересчёта ProgressionService: комбинированные
        # условия открытия wood/baking проверяют выполненные ремонты
        room.reset()
        if ok and data.get("room") is Dictionary:
                room.apply_dict(data["room"])
        # декор (этап 5): восстановление блока decor_collection и
        # синхронизация открытия с фактическим состоянием комнаты —
        # finish_workshop выполнен -> декор открыт (старый завершённый
        # профиль без данных декора получает все варианты и craft по
        # умолчанию), не выполнен -> декор закрыт; выбор игрока,
        # сохранённый в профиле, не сбрасывается
        decor.reset()
        if ok and data.get("decor_collection") is Dictionary:
                decor.apply_dict(data["decor_collection"])
        if ok:
                decor.sync_unlocked(room.is_finished())
        # прогрессия + повторное открытие по завершённым заказам и ремонтам
        if ok:
                progression.reset()
                progression.apply_dict(data.get("progression"), orders.completed)
        # статистика и настройки
        if data.get("statistics") is Dictionary:
                stats.apply_dict(data["statistics"])
        if data.get("settings") is Dictionary:
                settings = (data["settings"] as Dictionary).duplicate()
        # обучение (этап 7): под управлением TutorialService. Применяется
        # ПОСЛЕ заказов, комнаты и статистики — синхронизация с фактическим
        # прогрессом засчитывает действия, выполненные раньше подсказки
        # (не теряя данные заказов/инвентаря/комнаты/декора).
        tutorial.reset()
        if ok:
                var tut_data: Variant = data.get("tutorial")
                if tut_data != null and not tutorial.apply_dict(tut_data):
                        push_warning("GameState: блок tutorial невалиден — обучение нового профиля")
                if _tutorial_synchronize() and not _loading:
                        tutorial_changed.emit()
        # ежедневная награда (этап 8): под управлением DailyRewardService.
        # Отсутствующий блок означает отсутствие получений; некорректный
        # блок не падает и не позволяет получить две награды за день
        rewards.reset()
        if ok:
                var dr_data: Variant = data.get("daily_rewards")
                if dr_data != null and not rewards.apply_dict(dr_data):
                        push_warning("GameState: блок daily_rewards невалиден — получений нет")
        # реклама (этап 9): блок ads под управлением AdsService. Отсутствующий
        # блок — начальная статистика; не-словарь и повреждённые значения
        # нормализуются безопасно без падений; активный запрос из файла не
        # восстанавливается (незавершённый показ не может начислить монеты)
        ads.reset()
        if ok:
                var ads_data: Variant = data.get("ads")
                if ads_data != null and not ads.apply_dict(ads_data):
                        push_warning("GameState: блок ads невалиден — начальная статистика рекламы")
        # блоки без реализованных сервисов (seasonal) — запомнить как есть:
        # следующее сохранение перенесёт их без изменений
        _passthrough_save_blocks.clear()
        for key in PASSTHROUGH_SAVE_BLOCKS:
                if data.has(key):
                        _passthrough_save_blocks[key] = _duplicate_value(data[key])
        # неизвестные блоки — сохранить при следующей записи
        _extra_save_blocks.clear()
        for key in data:
                if key is String and not KNOWN_SAVE_BLOCKS.has(key):
                        _extra_save_blocks[key] = data[key]
        _loading = false
        if ok:
                # обновление экрана/индикатора награды после загрузки профиля
                # (фактического начисления нет — только отражение состояния)
                daily_reward_changed.emit()
                ads_changed.emit()
                # этап 10: применён другой профиль — облачное ожидание и
                # данные чтения старого профиля неактуальны
                if cloud != null:
                        cloud.notify_profile_changed()
                game_reset.emit()
        return ok


# ---------------------------------------------------------------- миграции (v1 -> v2 -> v3 -> v4 -> v5 -> v6 -> v7 -> v8)

## Последовательная миграция до текущей схемы: шаги применяются по одному,
## каждое звено — отдельная проверяемая функция. Порядок шагов обязателен:
## v1 -> v2 (генераторы/поле/прогрессия), затем v2 -> v3 (комната),
## затем v3 -> v4 (декор), затем v4 -> v5 (инвентарь), затем v5 -> v6
## (обучение), затем v6 -> v7 (ежедневная награда), затем v7 -> v8
## (реклама).
func _migrate_to_current(data: Dictionary, from_schema: int) -> Dictionary:
        if from_schema <= SCHEMA_V1:
                data = _migrate_v1_to_v2(data)
        if from_schema <= SCHEMA_V2:
                data = _migrate_v2_to_v3(data)
        if from_schema <= SCHEMA_V3:
                data = _migrate_v3_to_v4(data)
        if from_schema <= SCHEMA_V4:
                data = _migrate_v4_to_v5(data)
        if from_schema <= SCHEMA_V5:
                data = _migrate_v5_to_v6(data)
        if from_schema <= SCHEMA_V6:
                data = _migrate_v6_to_v7(data)
        if from_schema <= SCHEMA_V7:
                data = _migrate_v7_to_v8(data)
        return data


## Миграция сохранения схемы 1 (первый этап) в схему 2. Идемпотентна:
## повторный вызов не добавляет pantry повторно, не перемещает предметы
## повторно и не начисляет награды. Исходный словарь не мутируется
## (duplicate). Награды не выдаются. Ни один предмет не теряется и не
## дублируется: если клетка кладовой занята предметом и свободных клеток
## нет, размещание генератора ОТКЛАДЫВАЕТСЯ (pending_placement), предмет
## остаётся в своей клетке; генератор будет размещён автоматически при
## первом освобождении клетки.
func _migrate_v1_to_v2(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        # звено v1 -> v2: исторические значения второй схемы; следующее
        # звено (v2 -> v3) при необходимости допишет актуальные
        meta_d["schema_version"] = SCHEMA_V2
        meta_d["app_version"] = "0.2.0"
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
                # 2. поле: закрепляем кладовую в её клетке. Предмет из этой
                # клетки переезжает на первую свободную. Если клетка занята
                # предметом и свободных клеток нет — размещение генератора
                # откладывается (признак в блоке generators), предмет
                # остаётся на месте: миграция не теряет предметы.
                if d.get("board") is Array and (d["board"] as Array).size() == BoardModel.CELL_COUNT:
                        var arr: Array = d["board"]
                        # pantry уже на поле? (повторная миграция) — не трогаем
                        var already_on_board := false
                        for e in arr:
                                if e is Dictionary and String((e as Dictionary).get("generator_id", "")) == GENERATOR_PANTRY:
                                        already_on_board = true
                                        break
                        if not already_on_board:
                                var pantry_cell := {"kind": "generator", "generator_id": GENERATOR_PANTRY}
                                var entry: Variant = arr[pantry_def.board_index]
                                var free := -1
                                for i in range(arr.size()):
                                        var e: Variant = arr[i]
                                        if e is Dictionary and (e as Dictionary).get("kind") == "empty":
                                                free = i
                                                break
                                if entry is Dictionary and (entry as Dictionary).get("kind") == "empty":
                                        arr[pantry_def.board_index] = pantry_cell
                                elif entry is Dictionary and (entry as Dictionary).get("kind") == "item" and free != -1:
                                        # предмет переезжает на первую свободную клетку
                                        arr[free] = entry
                                        arr[pantry_def.board_index] = pantry_cell
                                elif free != -1:
                                        # клетка занята не предметом и не пуста —
                                        # резервная клетка (в валидных данных не встречается)
                                        arr[free] = pantry_cell
                                else:
                                        # поле заполнено целиком: предмет в клетке
                                        # кладовой остаётся на месте, генератор
                                        # отложен до появления свободной клетки
                                        gens[GENERATOR_PANTRY]["pending_placement"] = true
                                        push_warning("Миграция: поле заполнено — размещение pantry отложено, предметы сохранены")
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


## Миграция сохранения схемы 2 (этап 2) в схему 3 (комната мастерской).
## Идемпотентна: повторный вызов не меняет результат. Правила:
##  - существующий room.level НЕ преобразуется в выполненные ремонты
##    (в реальных профилях второго этапа это placeholder level=0);
##  - completed_repairs по умолчанию пуст, ремонты НЕ выполняются
##    автоматически;
##  - звёзды не начисляются и не списываются;
##  - остальные данные профиля не меняются: tutorial, inventory,
##    daily_rewards, decor_collection, seasonal и неизвестные блоки
##    переносятся как есть (passthrough-механика apply_save);
##  - дополнительные неизвестные поля старого блока room (включая level)
##    сохраняются в отдельной legacy-части, не смешиваясь
##    с completed_repairs.
func _migrate_v2_to_v3(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        # звено v2 -> v3: исторические значения третьей схемы; следующее
        # звено при необходимости допишет актуальные
        meta_d["schema_version"] = SCHEMA_V3
        meta_d["app_version"] = "0.3.0"
        d["meta"] = meta_d
        # блок room переходит под управление RoomService
        var new_room := {}
        var legacy := {}
        var old_room: Variant = d.get("room")
        if old_room is Dictionary:
                var rb: Dictionary = old_room
                # уже знакомый формат (повторная миграция/данные будущих
                # версий): записи о ремонтах сохраняются как есть
                if rb.get("completed_repairs") is Dictionary:
                        new_room["completed_repairs"] = (rb["completed_repairs"] as Dictionary).duplicate(true)
                else:
                        new_room["completed_repairs"] = {}
                if rb.get("legacy") is Dictionary:
                        for k in rb["legacy"]:
                                legacy[k] = (rb["legacy"] as Dictionary)[k]
                # прочие поля старого блока (включая level) — в legacy
                for k in rb:
                        if String(k) != "completed_repairs" and String(k) != "legacy":
                                legacy[k] = rb[k]
        else:
                # блока room не было (нетипично, но безопасно)
                new_room["completed_repairs"] = {}
        if not legacy.is_empty():
                new_room["legacy"] = legacy
        d["room"] = new_room
        return d


## Миграция сохранения схемы 3 (этапы 3–4) в схему 4 (этап 5, декор).
## Идемпотентна: повторный вызов не меняет результат. Правила:
##  - блок decor_collection расширяется до структуры {owned, equipped}
##    (единственный блок выбранного декора, второй не заводится);
##  - значения owned переносятся как есть (в том числе неизвестные id —
##    валидацию делает DecorService.apply_dict без падения);
##  - открытие НЕ прописывается в файл: оно выводится из фактического
##    состояния комнаты при загрузке (finish_workshop);
##  - остальные данные профиля не меняются: tutorial, inventory,
##    daily_rewards, seasonal и неизвестные блоки переносятся как есть;
##  - прочие неизвестные поля старого блока decor_collection — в legacy,
##    не смешиваясь с owned/equipped.
func _migrate_v3_to_v4(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        # звено v3 -> v4: исторические значения четвёртой схемы
        meta_d["schema_version"] = SCHEMA_V4
        meta_d["app_version"] = "0.4.0"
        d["meta"] = meta_d
        # блок decor_collection переходит под управление DecorService
        var new_dc := {"owned": [], "equipped": {}}
        var legacy := {}
        var old_dc: Variant = d.get("decor_collection")
        if old_dc is Dictionary:
                var dc: Dictionary = old_dc
                if dc.get("owned") is Array:
                        new_dc["owned"] = (dc["owned"] as Array).duplicate(true)
                if dc.get("equipped") is Dictionary:
                        new_dc["equipped"] = (dc["equipped"] as Dictionary).duplicate(true)
                if dc.get("legacy") is Dictionary:
                        for k in dc["legacy"]:
                                legacy[k] = (dc["legacy"] as Dictionary)[k]
                # прочие поля старого блока (будущие версии) — в legacy
                for k in dc:
                        if String(k) != "owned" and String(k) != "equipped" and String(k) != "legacy":
                                legacy[k] = dc[k]
        if not legacy.is_empty():
                new_dc["legacy"] = legacy
        d["decor_collection"] = new_dc
        return d


## Миграция сохранения схемы 4 (этап 5) в схему 5 (этап 6, инвентарь).
## Идемпотентна: повторный вызов не меняет результат (блок, уже имеющий
## формат схемы 5 — items ровно из трёх записей, — сохраняется как есть).
## Правила:
##  - блок inventory переходит под управление InventoryService:
##    старый профиль получает items = [null, null, null] — три пустые
##    ячейки (в реальных профилях v1–v4 items всегда был заглушкой []);
##  - старое содержимое items (если оно не пусто) и неизвестные
##    дополнительные поля блока inventory сохраняются в legacy-части,
##    не уничтожаясь и не смешиваясь с новыми items;
##  - предметы не переносятся в инвентарь автоматически, монеты, опыт
##    и звёзды не меняются;
##  - остальные данные профиля не меняются: tutorial, daily_rewards,
##    seasonal, decor_collection и неизвестные блоки переносятся как есть.
func _migrate_v4_to_v5(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        # звено v4 -> v5: исторические значения пятой схемы
        meta_d["schema_version"] = SCHEMA_V5
        meta_d["app_version"] = "0.5.0"
        d["meta"] = meta_d
        # блок inventory переходит под управление InventoryService
        var new_inv := {"items": [null, null, null]}
        var inv_legacy := {}
        var old_inv: Variant = d.get("inventory")
        if old_inv is Dictionary:
                var inv: Dictionary = old_inv
                # уже знакомый формат схемы 5 (повторная миграция/данные
                # будущих версий): items ровно из трёх записей — не трогаем
                var already_v5 := false
                if inv.get("items") is Array and (inv["items"] as Array).size() == InventoryService.INVENTORY_CAPACITY:
                        already_v5 = true
                if not already_v5:
                        if inv.get("legacy") is Dictionary:
                                for k in inv["legacy"]:
                                        inv_legacy[k] = (inv["legacy"] as Dictionary)[k]
                        for k in inv:
                                if String(k) == "legacy":
                                        continue
                                # пустую заглушку items не храним — это не данные
                                if String(k) == "items" and (inv[k] is Array) and (inv[k] as Array).is_empty():
                                        continue
                                inv_legacy[k] = inv[k]
                        if not inv_legacy.is_empty():
                                new_inv["legacy"] = inv_legacy
                else:
                        new_inv = inv.duplicate(true)
        d["inventory"] = new_inv
        return d


## Миграция сохранения схемы 5 (этап 6) в схему 6 (этап 7, обучение).
## Идемпотентна: повторный вызов не меняет результат (блок, уже имеющий
## формат схемы 6 — есть и skipped, и step, — сохраняется как есть).
## Правила:
##  - блок tutorial переходит под управление TutorialService:
##    {finished, skipped, step};
##  - старое {"finished": true} сохраняет завершённое состояние
##    ({finished: true, skipped: false, step: "finished"});
##  - старое {"finished": false} превращается в актуальный шаг
##    ПОСЛЕ применения — синхронизацией с фактическим прогрессом
##    (apply_save), миграция сама никаких шагов не вычисляет;
##  - неизвестные поля блока сохраняются в legacy-части, не уничтожаясь;
##  - повреждённый блок (не-словарь) заменяется блоком нового профиля;
##  - остальные данные профиля не меняются: daily_rewards, seasonal,
##    decor_collection и неизвестные блоки переносятся как есть.
func _migrate_v5_to_v6(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        # звено v5 -> v6: исторические значения шестой схемы
        meta_d["schema_version"] = SCHEMA_V6
        meta_d["app_version"] = "0.6.0"
        d["meta"] = meta_d
        # блок tutorial переходит под управление TutorialService
        var new_tut := {
                "finished": false,
                "skipped": false,
                "step": TutorialService.STEP_GENERATOR,
        }
        var old_tut: Variant = d.get("tutorial")
        if old_tut is Dictionary:
                var tb: Dictionary = old_tut
                # уже знакомый формат схемы 6 (повторная миграция/данные
                # будущих версий): блок сохраняется как есть
                var already_v6: bool = tb.has("skipped") and tb.has("step")
                if already_v6:
                        new_tut = tb.duplicate(true)
                else:
                        var fin: bool = tb.get("finished") == true
                        new_tut["finished"] = fin
                        new_tut["skipped"] = false
                        new_tut["step"] = TutorialService.STEP_FINISHED if fin \
                                        else TutorialService.STEP_GENERATOR
                        var tut_legacy := {}
                        if tb.get("legacy") is Dictionary:
                                for k in tb["legacy"]:
                                        tut_legacy[k] = (tb["legacy"] as Dictionary)[k]
                        for k in tb:
                                # в схемах 1–5 поля skipped/step не существовали:
                                # всё, кроме finished и legacy, — неизвестные
                                # данные старого блока, сохраняются в legacy
                                if String(k) == "finished" or String(k) == "legacy":
                                        continue
                                tut_legacy[k] = tb[k]
                        if not tut_legacy.is_empty():
                                new_tut["legacy"] = tut_legacy
        d["tutorial"] = new_tut
        return d


## Миграция сохранения схемы 6 (этап 7) в схему 7 (этап 8, ежедневная
## награда). Идемпотентна: повторный вызов не меняет результат (блок,
## уже имеющий формат схемы 7 — есть last_claim_day, — сохраняется как есть).
## Правила:
##  - блок daily_rewards переходит под управление DailyRewardService:
##    {last_claim_unix, last_claim_day, streak, total_claims};
##  - старый обычный блок {"last_claim_unix": 0.0} превращается в пустое
##    состояние {last_claim_unix: 0.0, last_claim_day: -1, streak: 0,
##    total_claims: 0} — получений ещё не было;
##  - если в старом блоке last_claim_unix > 0: timestamp сохраняется,
##    last_claim_day = floor(last_claim_unix / 86400), безопасная серия
##    streak = 1, total_claims = 1 — прежде всего для предотвращения
##    повторного получения в тот же сохранённый день;
##  - неизвестные поля старого блока переносятся в legacy (не уничтожаясь);
##  - повреждённый блок (не-словарь) заменяется пустым состоянием;
##  - миграция не начисляет монеты и не считается новым получением;
##  - остальные данные профиля не меняются: player, board, generators,
##    inventory, tutorial, orders, progression, room, decor_collection,
##    statistics, settings, seasonal и неизвестные блоки переносятся
##    как есть.
func _migrate_v6_to_v7(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        # звено v6 -> v7: исторические значения седьмой схемы; звено
        # v7 -> v8 допишет актуальные (этап 9)
        meta_d["schema_version"] = SCHEMA_V7
        meta_d["app_version"] = "0.7.0"
        d["meta"] = meta_d
        # блок daily_rewards переходит под управление DailyRewardService
        var new_dr := {
                "last_claim_unix": 0.0,
                "last_claim_day": -1,
                "streak": 0,
                "total_claims": 0,
        }
        var old_dr: Variant = d.get("daily_rewards")
        if old_dr is Dictionary:
                var dr: Dictionary = old_dr
                # уже знакомый формат схемы 7 (повторная миграция/данные
                # будущих версий): блок сохраняется как есть
                var already_v7: bool = dr.has("last_claim_day")
                if already_v7:
                        new_dr = dr.duplicate(true)
                else:
                        var unix := 0.0
                        var uv: Variant = dr.get("last_claim_unix", 0.0)
                        if uv is float or uv is int:
                                unix = maxf(float(uv), 0.0)
                        new_dr["last_claim_unix"] = unix
                        if unix > 0.0:
                                # получение уже было: день из timestamp, счётчики
                                # минимум 1 — повторное получение в тот же день
                                # невозможно после миграции
                                new_dr["last_claim_day"] = int(floor(unix / float(DailyRewardService.SECONDS_PER_DAY)))
                                new_dr["streak"] = 1
                                new_dr["total_claims"] = 1
                        var dr_legacy := {}
                        if dr.get("legacy") is Dictionary:
                                for k in dr["legacy"]:
                                        dr_legacy[k] = (dr["legacy"] as Dictionary)[k]
                        for k in dr:
                                # в схеме 6 поля last_claim_day/streak/total_claims
                                # не существовали: всё, кроме last_claim_unix и
                                # legacy, — неизвестные данные старого блока
                                if String(k) == "last_claim_unix" or String(k) == "legacy":
                                        continue
                                dr_legacy[k] = dr[k]
                        if not dr_legacy.is_empty():
                                new_dr["legacy"] = dr_legacy
        d["daily_rewards"] = new_dr
        return d


## Миграция сохранения схемы 7 (этап 8) в схему 8 (реклама, этап 9).
## Идемпотентна: повторный вызов не меняет результат. Правила:
##  - добавляется начальный ads-блок (показов не было, статистика 0);
##  - если ads-блок уже существует (в реальных профилях схемы 7 его
##    нет; защита от внешних/битых данных): известные корректные
##    значения сохраняются, повреждённые нормализуются
##    (отрицательные -> 0, некорректные типы -> начальные значения),
##    неизвестные поля переносятся в legacy-часть блока;
##  - награды не начисляются, реклама не показывается;
##  - остальные блоки профиля не меняются: player, board, generators,
##    inventory, tutorial, orders, progression, room, daily_rewards,
##    decor_collection, statistics, settings, seasonal и неизвестные
##    корневые блоки переносятся как есть.
func _migrate_v7_to_v8(data: Dictionary) -> Dictionary:
        var d: Dictionary = data.duplicate(true)
        var meta: Variant = d.get("meta")
        var meta_d: Dictionary = meta if meta is Dictionary else {}
        meta_d["schema_version"] = SCHEMA_VERSION
        meta_d["app_version"] = APP_VERSION
        d["meta"] = meta_d
        # начальный ads-блок схемы 8
        var new_ads := {
                "last_interstitial_unix": 0.0,
                "interstitials_shown": 0,
                "rewarded_completed": 0,
        }
        var old_ads: Variant = d.get("ads")
        if old_ads is Dictionary:
                var a: Dictionary = old_ads
                # знакомые поля: сохранить корректные значения,
                # повреждённые нормализуются
                var lu: Variant = a.get("last_interstitial_unix", 0.0)
                if lu is float or lu is int:
                        new_ads["last_interstitial_unix"] = maxf(float(lu), 0.0)
                var iv: Variant = a.get("interstitials_shown", 0)
                if iv is float or iv is int:
                        new_ads["interstitials_shown"] = maxi(int(iv), 0)
                var rv: Variant = a.get("rewarded_completed", 0)
                if rv is float or rv is int:
                        new_ads["rewarded_completed"] = maxi(int(rv), 0)
                # неизвестные поля старого блока — в legacy (не уничтожаются)
                var ads_legacy := {}
                if a.get("legacy") is Dictionary:
                        var old_lg: Dictionary = a["legacy"]
                        for k in old_lg:
                                ads_legacy[k] = old_lg[k]
                for k in a:
                        if String(k) == "last_interstitial_unix" \
                                        or String(k) == "interstitials_shown" \
                                        or String(k) == "rewarded_completed" \
                                        or String(k) == "legacy":
                                continue
                        ads_legacy[k] = a[k]
                if not ads_legacy.is_empty():
                        new_ads["legacy"] = ads_legacy
        d["ads"] = new_ads
        return d


# ---------------------------------------------------------------- сохранение

func build_save_data() -> Dictionary:
        revision += 1
        return _build_save_payload()


## Полный снимок текущего состояния для upload в облако (этап 10).
## Тот же формат, что и локальное сохранение (один строительный метод),
## но БЕЗ увеличения ревизии и БЕЗ записи файлов: облачная операция не
## создаёт лишних ревизий и сохранений. last_write_id наследуется от
## последней локальной записи — облачная копия остаётся в той же
## линейности, что и локальная (правило сравнения last_write_id).
func build_cloud_snapshot() -> Dictionary:
        return _build_save_payload()


## Общее тело сохранения: meta + все блоки сервисов + passthrough +
## неизвестные блоки. Ревизию увеличивает только build_save_data;
## last_write_id в main/backup/temp перезаписывает SaveService.save_game.
func _build_save_payload() -> Dictionary:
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
                        "last_write_id": last_write_id,
                },
                "player": player.to_dict(),
                "board": board.to_dict(),
                "generators": generators_dict,
                "inventory": inventory.to_dict(),
                "tutorial": tutorial.to_dict(),
                "orders": orders.to_dict(),
                "progression": progression.to_dict(),
                "room": room.to_dict(),
                "daily_rewards": rewards.to_dict(),
                "ads": ads.to_dict(),
                "decor_collection": decor.to_dict(),
                "statistics": stats.to_dict(),
                "settings": settings.duplicate(),
                "seasonal": _passthrough_block("seasonal"),
        }
        # неизвестные блоки старых версий переносим дальше
        for key in _extra_save_blocks:
                if not data.has(key):
                        data[key] = _extra_save_blocks[key]
        return data


## Блок сохранения без реализованного сервиса: если профиль был загружен —
## его актуальное (загруженное) состояние, для нового профиля — начальные
## значения. Реализованные сервисы сериализуются напрямую (player, board,
## generators, orders, progression, room, decor_collection, statistics,
## settings, tutorial, daily_rewards, ads).
func _passthrough_block(key: String) -> Variant:
        if _passthrough_save_blocks.has(key):
                return _duplicate_value(_passthrough_save_blocks[key])
        return _duplicate_value(INITIAL_SAVE_BLOCKS[key])


## Глубокое копирование значения блока сохранения (для словарей и массивов).
func _duplicate_value(value: Variant) -> Variant:
        if value is Dictionary:
                return (value as Dictionary).duplicate(true)
        if value is Array:
                return (value as Array).duplicate(true)
        return value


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
        # Commit the same count in memory only after the write succeeds.
        var next_total := stats.total_saves + 1
        data.statistics.total_saves = next_total
        var ok := save_service.save_game(data)
        _save_lock = false
        if ok:
                stats.total_saves = next_total
                # этап 10: линейность записи для сравнения с облаком
                # (SaveService присвоил новый last_write_id в meta)
                var saved_meta: Variant = data.get("meta")
                if saved_meta is Dictionary:
                        last_write_id = String((saved_meta as Dictionary).get("last_write_id", last_write_id))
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


## Выполнение ремонта комнаты (кнопка «Отремонтировать» на экране комнаты).
## UI не списывает звёзды напрямую — только через этот метод.
## Финальный ремонт finish_workshop открывает декор в том же игровом
## переходе (см. _on_repair_completed: до сохранения и уведомления).
## Возвращает результат RoomService.perform_repair:
## {ok, reason, repair_id, stars_spent}.
func try_repair(repair_id: String) -> Dictionary:
        return room.perform_repair(repair_id, orders.completed, economy, revision)


# ---------------------------------------------------------------- декор (этап 5)

## Декор открыт? Открытие происходит ТОЛЬКО через финальный ремонт
## finish_workshop (try_repair) — UI не может открыть декор заранее,
## а select_decor() не обходит проверку (DecorService.equip).
func is_decor_unlocked() -> bool:
        return decor.is_unlocked()


## Варианты слота из каталога (DecorDefinition в порядке craft/sage/terracotta).
## UI не хардкодит список вариантов — только этот метод.
func get_decor_options(slot_id: String) -> Array:
        return decor.get_slot_variants(slot_id)


## Выбранный вариант слота ("" — ничего не выбрано/декор закрыт).
func get_equipped_decor(slot_id: String) -> String:
        return decor.get_equipped(slot_id)


## Видимые декоративные слои (пусто до открытия декора).
func get_decor_visible_layers() -> Array[String]:
        return decor.visible_layers()


## Выбор варианта декора. Бесплатно: монеты, опыт и звёзды не меняются.
## Ревизия и сохранение — только при фактическом изменении; повторный
## выбор активного варианта ничего не пишет. UI вызывает ТОЛЬКО этот
## метод и никогда не мутирует DecorService напрямую.
func select_decor(decor_id: String) -> Dictionary:
        var r: Dictionary = decor.equip(decor_id)
        if bool(r.get("changed", false)):
                decor_changed.emit()
                save_now()
        return r


# ---------------------------------------------------------------- инвентарь (этап 6)

## Предмет в слоте инвентаря или null. UI читает состояние только здесь.
func get_inventory_item(slot_index: int) -> ItemInstance:
        return inventory.get_item(slot_index)


## Количество занятых ячеек (для индикатора «Инвентарь · N/3»).
func get_inventory_used_count() -> int:
        return inventory.used_count()


## Вместимость инвентаря (на этом этапе — константа 3).
func get_inventory_capacity() -> int:
        return inventory.capacity()


## Переместить предмет с поля в инвентарь. План и все проверки обеих
## сторон выполняются ДО первой мутации; при ошибке состояние не меняется.
## Возвращает {ok, reason, cell_index, slot_index, item}:
##  - invalid_cell         — индекс клетки некорректен;
##  - empty_cell           — клетка пуста (пустые клетки не перемещаются);
##  - generator_not_allowed — в клетке генератор (генераторы не помещаются
##                           в инвентарь);
##  - invalid_slot         — слот некорректен (кроме служебного -1);
##  - occupied             — указанный слот занят;
##  - inventory_full       — свободных слотов нет;
##  - duplicate_instance   — предмет с этим instance_id уже в инвентаре;
##  - internal_error       — внутреннее расхождение (с откатом).
## Успех: предмет извлечён с поля и лежит в слоте (тот же экземпляр),
## отправлен inventory_changed, выполнено сохранение (ровно одна ревизия).
func move_board_item_to_inventory(cell_index: int, slot_index: int = -1) -> Dictionary:
        var result := {"ok": false, "reason": "", "cell_index": cell_index,
                        "slot_index": slot_index, "item": null}
        # 1. индекс клетки
        if not board.is_index_valid(cell_index):
                result.reason = "invalid_cell"
                return result
        # 2. в клетке именно предмет
        var cell := board.get_cell(cell_index)
        if cell.kind == BoardCell.Kind.EMPTY:
                result.reason = "empty_cell"
                return result
        if cell.kind != BoardCell.Kind.ITEM or cell.item == null:
                result.reason = "generator_not_allowed"
                return result
        var item := cell.item
        # 3. слот: -1 — первый свободный
        var target_slot := slot_index
        if target_slot == -1:
                target_slot = inventory.first_free_slot()
                if target_slot == -1:
                        result.reason = "inventory_full"
                        return result
        else:
                if not inventory.is_valid_slot(target_slot):
                        result.reason = "invalid_slot"
                        return result
                if not inventory.is_empty_slot(target_slot):
                        result.reason = "occupied"
                        return result
        # 4. дубликат instance_id (один экземпляр не живёт в двух местах)
        if inventory.has_instance(item.instance_id):
                result.reason = "duplicate_instance"
                return result
        # 5. атомарный перенос: извлечь с поля, положить в инвентарь;
        #    при внутреннем расхождении — откат в исходную клетку
        var taken := board.remove_item(cell_index)
        if taken == null:
                result.reason = "internal_error"
                return result
        var put: Dictionary = inventory.put_item(taken, target_slot)
        if not bool(put.ok):
                # откат: предмет возвращается в исходную клетку
                # (клетка только что освобождена; страховка на случай,
                # если её успел занять отложенный генератор)
                if not board.place_item(taken, cell_index):
                        var free := board.first_empty_index()
                        if free == -1 or not board.place_item(taken, free):
                                push_error("GameState: предмет %s потерян при откате переноса в инвентарь" % taken.instance_id)
                result.reason = String(put.get("reason", "internal_error"))
                return result
        result.ok = true
        result.reason = "moved_to_inventory"
        result.slot_index = target_slot
        result.item = taken
        # 6. уведомление (UI обновится синхронно) и сохранение —
        #    ровно одна ревизия на успешную операцию
        inventory_changed.emit()
        save_now()
        return result


## Вернуть предмет из инвентаря на поле. Все проверки — до мутации;
## при неудаче предмет остаётся в исходном слоте. Возвращает
## {ok, reason, cell_index, slot_index, item}:
##  - invalid_slot       — слот некорректен;
##  - empty_slot         — слот пуст;
##  - not_item           — предмет неизвестен реестру (такое возможно
##                         только во внешних/битых данных; на поле такой
##                         предмет сделал бы сохранение нечитаемым);
##  - invalid_cell       — индекс клетки некорректен;
##  - occupied           — клетка занята предметом или генератором;
##  - board_full         — свободных клеток нет;
##  - duplicate_instance — этот instance_id уже на поле;
##  - internal_error     — внутреннее расхождение (с откатом в слот).
## cell_index = -1 — первая свободная клетка. Успех: предмет на поле
## (тот же экземпляр и instance_id), inventory_changed + одно сохранение.
func move_inventory_item_to_board(slot_index: int, cell_index: int = -1) -> Dictionary:
        var result := {"ok": false, "reason": "", "cell_index": cell_index,
                        "slot_index": slot_index, "item": null}
        # 1. слот и предмет в нём
        if not inventory.is_valid_slot(slot_index):
                result.reason = "invalid_slot"
                return result
        var item := inventory.get_item(slot_index)
        if item == null:
                result.reason = "empty_slot"
                return result
        # 2. предмет известен реестру (поле валидируется по DataRegistry)
        if registry.get_item(item.item_id) == null:
                result.reason = "not_item"
                return result
        # 3. клетка: -1 — первая свободная
        var target_cell := cell_index
        if target_cell == -1:
                target_cell = board.first_empty_index()
                if target_cell == -1:
                        result.reason = "board_full"
                        return result
        else:
                if not board.is_index_valid(target_cell):
                        result.reason = "invalid_cell"
                        return result
                if not board.is_empty(target_cell):
                        result.reason = "occupied"
                        return result
        # 4. дубликат instance_id на поле
        if board.find_item_index_by_instance(item.instance_id) != -1:
                result.reason = "duplicate_instance"
                return result
        # 5. атомарный перенос: извлечь из слота, разместить на поле;
        #    при неудаче — откат в исходный слот
        var taken := inventory.take_item(slot_index)
        if taken == null:
                result.reason = "internal_error"
                return result
        if not board.place_item(taken, target_cell):
                var put_back: Dictionary = inventory.put_item(taken, slot_index)
                if not bool(put_back.ok):
                        push_error("GameState: предмет %s потерян при откате возврата на поле" % taken.instance_id)
                result.reason = "internal_error"
                return result
        result.ok = true
        result.reason = "moved_to_board"
        result.cell_index = target_cell
        result.item = taken
        # 6. уведомление и сохранение
        inventory_changed.emit()
        save_now()
        return result


## Полный сброс прогресса (с подтверждением из UI). Снимает блокировку
## сохранения, возникшую из-за неудачного карантина.
func reset_progress() -> void:
        save_service.reset_all()
        _save_blocked = false
        new_game()
        save_now()
        router.go_to_main()


## Изолированный demo-профиль (этап 9; ТОЛЬКО demo-сценарии
## --screenshot-ads): отдельный локальный каталог сохранений и чистый
## профиль — обычный пользовательский профиль не читается и не
## перезаписывается. Production PlatformService/PlatformFactory не
## меняются: создаётся отдельный LocalPlatformService с собственным
## каталогом; после выхода из demo процесс завершается, при обычном
## запуске initialize_game() снова создаёт production-сервис.
func use_isolated_demo_profile(dir_name: String) -> void:
        var p := LocalPlatformService.new("demo_local")
        p.base_dir = "user://" + dir_name
        p.initialize()
        # чистый demo-профиль в изолированном каталоге
        p.delete_save_file(SaveService.FILE_MAIN)
        p.delete_save_file(SaveService.FILE_BACKUP)
        p.delete_save_file(SaveService.FILE_TEMP)
        platform = p
        save_service = SaveService.new(p)
        save_service.saved.connect(_on_saved)
        _save_blocked = false
        _autosave_countdown = -1.0
        # этап 10: смена каталога/платформы = другой профиль — облачное
        # ожидание и данные чтения отменяются (провайдер остаётся)
        last_write_id = ""
        if cloud != null:
                cloud.notify_profile_changed()
        new_game()


# ---------------------------------------------------------------- обучение (этап 7)

## Текущий шаг обучения (стабильный ID: generator/merge/order/repair/finished).
func get_tutorial_step() -> String:
        return tutorial.current_step()


## Обучение активно (не завершено и не пропущено) — UI показывает подсказки.
func is_tutorial_active() -> bool:
        return tutorial.is_active() if tutorial != null else false


## Кнопка «Пропустить»: немедленное завершение обучения. Не выполняет
## игровых действий и не меняет поле/заказы/комнату/валюты. При фактическом
## изменении — сигнал UI и сохранение (повторный пропуск ничего не пишет).
func skip_tutorial() -> void:
        if tutorial == null:
                return
        if tutorial.skip():
                tutorial_changed.emit()
                save_now()


## Синхронизация обучения с фактическим прогрессом (публичная: используется
## при демонстрационных сценариях и повторном применении сохранений).
## При изменении — сигнал UI и сохранение. Уведомления, не меняющие
## состояние, не создают ни сигнала, ни сохранения.
func synchronize_tutorial() -> bool:
        if tutorial == null:
                return false
        if _tutorial_synchronize():
                tutorial_changed.emit()
                if not _loading:
                        save_now()
                return true
        return false


## Синхронизация по фактическому состоянию (без сигналов и сохранений —
## решает только TutorialService). Вызывается при загрузке, из
## synchronize_tutorial() и демо-сценариев.
func _tutorial_synchronize() -> bool:
        if tutorial == null:
                return false
        var remove_boxes_done: bool = room != null \
                        and room.is_repair_completed(TutorialService.TUTORIAL_REPAIR_ID)
        var story_done := false
        for oid in orders.completed:
                if String(oid).begins_with(TutorialService.STORY_ORDER_PREFIX):
                        story_done = true
                        break
        return tutorial.synchronize_with_progress(
                        remove_boxes_done, story_done,
                        stats.merges_done, stats.items_spawned)


## Уведомление об успехе генератора (из _on_item_spawned). При фактическом
## переходе — сигнал UI; сохранение выполняет вызывающий переход
## (_on_item_spawned сохраняет немедленно, т.к. автосохранение отложено).
func _tutorial_on_generator(generator_id: String) -> bool:
        if tutorial == null or _loading:
                return false
        if tutorial.notify_generator_used(generator_id):
                tutorial_changed.emit()
                return true
        return false


## Уведомление об успешном слиянии (из _on_items_merged).
func _tutorial_on_merge() -> bool:
        if tutorial == null or _loading:
                return false
        if tutorial.notify_merge_completed():
                tutorial_changed.emit()
                return true
        return false


## Уведомление о выполненном сюжетном заказе (из _on_order_completed;
## вызывается ДО штатного save_now — одна ревизия на весь переход).
func _tutorial_on_order(order_id: String) -> bool:
        if tutorial == null or _loading:
                return false
        if tutorial.notify_order_completed(order_id):
                tutorial_changed.emit()
                return true
        return false


## Уведомление о выполненном ремонте (из _on_repair_completed; вызывается
## ДО штатного save_now — одна ревизия на весь переход).
func _tutorial_on_repair(repair_id: String) -> bool:
        if tutorial == null or _loading:
                return false
        if tutorial.notify_repair_completed(repair_id):
                tutorial_changed.emit()
                return true
        return false


# ---------------------------------------------------------------- ежедневная награда (этап 8)

## Предпросмотр ежедневной награды для UI (без изменений состояния).
func get_daily_reward_preview() -> Dictionary:
        return rewards.preview(_now())


## Награда доступна для получения прямо сейчас.
func is_daily_reward_available() -> bool:
        return rewards.can_claim(_now())


## Количество успешных получений за всё время (для UI; не сбрасывается).
func get_daily_reward_total_claims() -> int:
        return rewards.total_claims


## Получение ежедневной награды (единственный путь для UI). UI не меняет
## DailyRewardService, PlayerProfile или EconomyService напрямую.
## Порядок успешного получения:
##  1. время через существующий PlatformService/_now();
##  2. проверка доступности; 3. подготовка результата; 4. изменение
##  DailyRewardService (атомарно в DailyRewardService.claim);
##  5. начисление монет через существующий EconomyService;
##  6. сигнал daily_reward_changed; 7. toast с количеством монет;
##  8. ровно одно немедленное сохранение.
## Порядок «сначала сервис, затем монеты» не создаёт состояния, в котором
## монеты начислены, а получение не зафиксировано (claim атомарен).
## При неуспехе: монеты не меняются, last_claim_unix/last_claim_day/streak/
## total_claims не меняются, ревизия и total_saves не растут, лишний
## сигнал изменения не отправляется.
func claim_daily_reward() -> Dictionary:
        var result: Dictionary = rewards.claim(_now())
        if not bool(result.get("ok", false)):
                # ничего не изменилось: ни валюты, ни состояния, ни сигналов
                return result
        var coins := int(result.get("reward_coins", 0))
        economy.grant(coins, 0, 0)
        daily_reward_changed.emit()
        save_now()
        toast.emit(Loc.t("toast.daily_claimed") % coins)
        return result


# ---------------------------------------------------------------- реклама (этап 9)

## Статус рекламы для UI (без изменений состояния): провайдер,
## доступность, активный запрос, награда и статистика. UI читает
## только этот метод и не обращается к провайдеру/SDK напрямую.
## unavailable_reason — честная причина недоступности для статуса
## (этап 11): sdk_loading / sdk_unavailable / "".
func get_ads_status() -> Dictionary:
        var rewarded_ok := false
        var interstitial_ok := false
        var pid := "none"
        var unavail_reason := ""
        if ads != null and ads.provider != null:
                pid = ads.provider.provider_id
                rewarded_ok = ads.provider.rewarded_available()
                interstitial_ok = ads.provider.interstitial_available()
                if not rewarded_ok:
                        unavail_reason = ads.provider.unavailable_reason()
        return {
                "provider_id": pid,
                "rewarded_available": rewarded_ok,
                "interstitial_available": interstitial_ok,
                "unavailable_reason": unavail_reason,
                "request_active": ads != null and ads.has_active_request(),
                "rewarded_coins": REWARDED_COINS,
                "rewarded_completed": ads.rewarded_completed if ads != null else 0,
                "interstitials_shown": ads.interstitials_shown if ads != null else 0,
        }


## Rewarded доступен прямо сейчас (для состояния пункта меню).
func is_rewarded_available() -> bool:
        return ads != null and ads.provider != null and ads.provider.rewarded_available()


## Установка рекламного провайдера. Вызывается ТОЛЬКО автотестами и
## demo-сценариями (--screenshot-ads); обычный production-запуск всегда
## создаёт NullAdsProvider в initialize_game() и этот метод не использует
## (mock-реклама никогда не выдаётся за платформенную интеграцию).
func set_ads_provider(p: AdsProvider) -> void:
        if ads == null:
                return
        ads.set_provider(p)
        ads_changed.emit()


## UI (MainUI) сообщает состояние для решения о безопасном моменте
## interstitial: стабильный главный экран без drag/инвентаря/экрана
## награды/меню/модальных окон/ремонта/выбора декора.
func set_ads_ui_safe(safe: bool) -> void:
        ads_ui_safe = safe


## Запуск rewarded-показа (единственный путь для UI; кнопка «Бесплатные
## монеты · ▶»). Монеты начисляются ТОЛЬКО в _on_ads_reward_confirmed
## после подтверждённого callback провайдера — не при нажатии кнопки,
## не при начале показа и не при открытии тестового экрана.
## Порядок:
##  1. доступность провайдера;
##  2. отсутствие другого активного рекламного запроса;
##  3. создание уникального request_id (AdsService);
##  4. запуск провайдера; при отказе (error/unavailable) запрос
##     снимается — состояние игры и сохранения не меняются.
## Возвращает {ok, reason, request_id}: ok=false — unavailable/busy/
## error без каких-либо изменений; ok=true — показ идёт, награда
## придёт подтверждённым callback'ом.
func show_rewarded() -> Dictionary:
        var result := {"ok": false, "reason": "", "request_id": ""}
        if ads == null or ads.provider == null:
                result.reason = "unavailable"
                return result
        # 1. доступность провайдера (честная причина для статуса UI)
        if not ads.provider.rewarded_available():
                var unavail := ads.provider.unavailable_reason()
                result.reason = unavail if unavail != "" else "unavailable"
                return result
        # 2. нет другого активного рекламного запроса
        if ads.has_active_request():
                result.reason = "busy"
                return result
        # 3. уникальный request_id + 4. запуск провайдера
        var rid := ads.begin_rewarded()
        if rid == "":
                result.reason = "busy"
                return result
        var r: Dictionary = ads.provider.show_rewarded(rid)
        if not bool(r.get("ok", false)):
                # показ не начался: запрос снят, ничего не изменилось
                ads.end_request(rid)
                result.reason = String(r.get("reason", "error"))
                return result
        result.ok = true
        result.reason = "started"
        result.request_id = rid
        return result


## Полное решение о допустимости interstitial ПРЯМО СЕЙЧАС (без
## изменений состояния). Проверяется только при успешном выполнении
## заказа (_on_order_completed); никаких очередей, повторных попыток
## и проверки каждый кадр. Условия (в порядке проверки):
##  1. обучение завершено или пропущено;
##  2. выполнено не меньше INTERSTITIAL_ORDER_STEP заказов за профиль;
##  3. текущее выполнение имеет порядковый номер 5, 10, 15, ...;
##  4. с предыдущего ФАКТИЧЕСКОГО показа прошло >= cooldown (180 сек);
##  5. нет другого активного рекламного запроса;
##  6-11. безопасный момент: стабильный главный экран без drag,
##      инвентаря, экрана награды, меню/модальных окон, ремонта
##      и выбора декора (ads_ui_safe от UI);
##  12. провайдер interstitial доступен.
func can_show_interstitial_now() -> Dictionary:
        if tutorial != null and not tutorial.is_finished():
                return {"ok": false, "reason": "tutorial_active"}
        var done := orders.completed_count()
        if done < INTERSTITIAL_ORDER_STEP:
                return {"ok": false, "reason": "not_enough_orders"}
        if done % INTERSTITIAL_ORDER_STEP != 0:
                return {"ok": false, "reason": "not_order_number"}
        if ads == null:
                return {"ok": false, "reason": "unavailable"}
        if not ads.cooldown_passed(_now()):
                return {"ok": false, "reason": "cooldown"}
        if ads.has_active_request():
                return {"ok": false, "reason": "busy"}
        if not ads_ui_safe:
                return {"ok": false, "reason": "unsafe_moment"}
        if ads.provider == null or not ads.provider.interstitial_available():
                return {"ok": false, "reason": "unavailable"}
        return {"ok": true, "reason": "allowed"}


## Попытка показать interstitial (только из _on_order_completed после
## полной выдачи награды заказа). Награда заказа уже выдана и
## сохранена ДО этой попытки — реклама не блокирует, не отменяет и
## не дублирует её. Если безопасный момент не наступил или показ не
## начался (unavailable/error): ничего не показывается, никаких очередей
## и повторов — следующая проверка при следующем подходящем событии
## (следующий кратный 5 заказ). Timestamp и счётчик меняются ТОЛЬКО
## при фактическом открытии показа (callback ad_shown в AdsService;
## время открытия — из time provider GameState._now, этап 9.1).
func _maybe_show_interstitial() -> void:
        if ads == null or ads.provider == null:
                return
        var d := can_show_interstitial_now()
        if not bool(d.get("ok", false)):
                return
        var rid := ads.begin_interstitial()
        if rid == "":
                return
        var r: Dictionary = ads.provider.show_interstitial(rid)
        if not bool(r.get("ok", false)):
                # показ не начался: запрос снят, состояние не меняется
                ads.end_request(rid)
                return
        # фактическое открытие придёт callback'ом ad_shown (mock —
        # синхронно внутри show_interstitial, платформенный SDK может
        # открыть показ позже): AdsService зафиксирует timestamp (по
        # текущему времени из GameState._now) и счётчик ровно один раз,
        # обработчик ниже сохранит


## Подтверждённый rewarded-callback (AdsService уже проверил: запрос
## активен, награда ещё не выдана, callback первый). Порядок успеха:
##  7. ровно REWARDED_COINS монет через EconomyService;
##  8. rewarded_completed ровно +1;
##  9. сигнал ads_changed;
##  10. toast;
##  11. ровно одно немедленное сохранение;
##  12. завершение и очистка запроса.
## Повторные on_reward/on_close того же запроса сюда не попадают
## (защита в AdsService) и не создают монет, сигналов, ревизий
## и сохранений.
func _on_ads_reward_confirmed(request_id: String) -> void:
        if _loading:
                return
        economy.grant(REWARDED_COINS, 0, 0)
        ads.register_rewarded_completed()
        ads_changed.emit()
        toast.emit(Loc.t("toast.ads_rewarded") % REWARDED_COINS)
        save_now()
        ads.end_request(request_id)


## Фактический interstitial-показ (timestamp и счётчик уже обновил
## AdsService ровно один раз): сигнал UI и одно сохранение — cooldown
## переживает перезапуск. Для неудачных попыток (unavailable/error/
## cancel до показа) этот обработчик не вызывается — лишних сохранений нет.
func _on_ads_interstitial_shown(_request_id: String) -> void:
        if _loading:
                return
        ads_changed.emit()
        save_now()


# ---------------------------------------------------------------- облако (этап 10)

## Сводка состояния облака для UI (панель читает ТОЛЬКО этот метод и
## слушает cloud_changed — решений не принимает). read_info_stale=true —
## данные последнего чтения устарели после локальных изменений: старое
## решение (decision) не выдаётся как актуальное, панель показывает
## «Состояние изменилось, проверьте облако ещё раз».
func get_cloud_status() -> Dictionary:
        if cloud == null:
                return {"available": false, "status": CloudSaveService.STATUS_UNAVAILABLE,
                                "provider_id": "none", "busy": false,
                                "error": "", "has_read_info": false,
                                "read_info_stale": false,
                                "unavailable_reason": "",
                                "decision": "", "local": {}, "cloud": {}}
        var read_stale := cloud.has_stale_read_info()
        var c_provider := cloud.provider
        var unavail_reason := ""
        if c_provider != null and not c_provider.available():
                unavail_reason = c_provider.unavailable_reason()
        var info := {
                "available": c_provider != null and c_provider.available(),
                "status": cloud.status,
                "provider_id": c_provider.provider_id if c_provider != null else "none",
                "busy": cloud.is_busy(),
                "error": cloud.last_error,
                "has_read_info": cloud.has_fresh_read_info(),
                "read_info_stale": read_stale,
                "unavailable_reason": unavail_reason,
                "decision": "",
                "local": {},
                "cloud": {},
        }
        # решение выдаётся ТОЛЬКО если чтение свежее: устаревшее решение
        # (например cloud_newer после локальных сохранений) не показывается
        if not cloud.last_read_info.is_empty() and not read_stale:
                info["decision"] = String(cloud.last_read_info.get("decision", ""))
                info["local"] = (cloud.last_read_info.get("local", {}) as Dictionary).duplicate()
                info["cloud"] = (cloud.last_read_info.get("cloud", {}) as Dictionary).duplicate()
        # локальная копия всегда показывается из живого профиля
        info["local_revision"] = revision
        info["local_updated_at"] = String(_read_local_updated_at())
        return info


## «Проверить облако»: чтение, валидация, миграция и сравнение копий.
## Результат приходит асинхронно (cloud_changed); при недоступном
## провайдере или занятости — немедленный честный отказ. Ничего не
## начисляет и не пишет в локальные сохранения.
func cloud_check() -> Dictionary:
        if cloud == null:
                return {"ok": false, "reason": "unavailable"}
        return cloud.begin_read()


## «Сохранить в облако». Отправляется ТОЛЬКО проверенный снимок текущего
## состояния (сериализация + контрольное чтение + валидация — битое
## состояние в облако не попадает). Запись поверх существующей облачной
## копии в неоднозначных случаях (не cloud_empty/same) требует
## подтверждения игрока: сначала вызов без confirmed, UI показывает
## ConfirmationDialog и повторяет с confirmed=true. При заблокированном
## локальном сохранении (неудачный карантин/повреждение) upload запрещён.
func cloud_upload(confirmed := false) -> Dictionary:
        if cloud == null:
                return {"ok": false, "reason": "unavailable"}
        if _save_blocked:
                cloud.set_result_status(CloudSaveService.STATUS_ERROR, "save_blocked")
                return {"ok": false, "reason": "save_blocked"}
        return cloud.begin_upload(confirmed)


## «Загрузить из облака»: ЕДИНСТВЕННОЕ место применения облачной копии
## к локальному профилю (UI не читает и не пишет файлы). Порядок:
##  1. операция всё ещё актуальна: данные последнего чтения свежие,
##     решение допускает загрузку, профиль не менялся, сервис не занят;
##  2. резервная локальная копия текущего состояния через существующий
##     безопасный механизм (save_now: текущее состояние -> main,
##     прежний main -> backup);
##  3. повторная валидация и миграция облачных данных (схема 8);
##  4. применение ЦЕЛИКОМ (apply_save) — частичной загрузки нет;
##  5. при ошибке применения локальный профиль восстанавливается из
##     main (load_game), прежний прогресс остаётся рабочим, ложного
##     «Загружено» нет;
##  6. при успехе — сохранение применённого состояния (облако -> main,
##     доклаудное состояние -> backup) и статус synced.
func cloud_download() -> Dictionary:
        if cloud == null:
                return {"ok": false, "reason": "unavailable"}
        if _save_blocked:
                cloud.set_result_status(CloudSaveService.STATUS_ERROR, "save_blocked")
                return {"ok": false, "reason": "save_blocked"}
        # 1. актуальность операции
        var req: Dictionary = cloud.request_download_info()
        if not bool(req.get("ok", false)):
                return {"ok": false, "reason": String(req.get("reason", "not_allowed"))}
        var info: Dictionary = req.get("info", {})
        var data: Dictionary = info.get("data", {})
        if data.is_empty():
                return {"ok": false, "reason": "no_cloud_data"}
        # 3. повторная валидация и миграция (данные могли быть заменены)
        var validated: Dictionary = validate_cloud_save(data)
        if validated.is_empty():
                cloud.set_result_status(CloudSaveService.STATUS_INVALID_CLOUD, "invalid_save")
                return {"ok": false, "reason": "invalid_save"}
        # 2. резервная копия текущего локального состояния
        save_now()
        # 4. применение целиком
        var applied := apply_save(validated)
        if not applied:
                # 5. ошибка: восстановить прежний локальный профиль из main
                load_game()
                cloud.set_result_status(CloudSaveService.STATUS_ERROR, "apply_failed")
                push_error("GameState: облачная копия не применилась — локальный профиль восстановлен")
                return {"ok": false, "reason": "apply_failed"}
        # 6. применённое состояние сохраняется; доклаудное осталось в backup
        save_now()
        cloud.notify_download_applied()
        toast.emit(Loc.t("toast.cloud_loaded"))
        return {"ok": true, "reason": "applied"}


## «Удалить облачную копию»: ТОЛЬКО с подтверждением игрока (UI показывает
## ConfirmationDialog и вызывает с confirmed=true). Не трогает локальный
## профиль; ошибка удаления НЕ отображается как успех.
func cloud_delete(confirmed := false) -> Dictionary:
        if cloud == null:
                return {"ok": false, "reason": "unavailable"}
        return cloud.begin_delete(confirmed)


## Установка облачного провайдера. Вызывается ТОЛЬКО автотестами и
## demo-сценариями (--screenshot-cloud); обычный production-запуск всегда
## создаёт NullCloudSaveProvider в initialize_game() и этот метод не
## использует (mock никогда не выдаётся за платформенную интеграцию).
func set_cloud_provider(p: CloudSaveProvider) -> void:
        if cloud == null:
                return
        cloud.set_provider(p)
        cloud_changed.emit()


## Локальная копия для сравнения (источник для CloudSaveService):
## валидность, «пустой» профиль, идентификация и полный снимок тела.
func _cloud_local_info() -> Dictionary:
        return {
                "present": true,
                "valid": profile_id != "",
                "is_empty": _is_local_profile_empty(),
                "profile_id": profile_id,
                "revision": revision,
                "last_write_id": last_write_id,
                "data": build_cloud_snapshot(),
        }


## Локальный прогресс отсутствует (нет ни одной сохранённой ревизии и
## сюжетного прогресса): восстановление из облака безопасно, конфликта
## с несуществующим прогрессом нет.
func _is_local_profile_empty() -> bool:
        if revision > 0:
                return false
        if save_service != null and save_service.has_any_save():
                return false
        if platform != null and platform.save_file_exists(SaveService.FILE_TEMP):
                return false
        return orders == null or orders.completed_count() == 0


## Валидация и миграция облачной копии СУЩЕСТВУЮЩИМИ механизмами
## (правило 7–8 этапа 10): структурная проверка meta (profile_id,
## revision, типы) и блоков player/board; старые поддерживаемые схемы
## v1–v7 проходят последовательную миграцию _migrate_to_current до
## схемы 8 и проверяются повторно. Возвращает валидный словарь схемы 8
## или {} (копия к игре не применяется). Вызывается CloudSaveService
## (для прочитанных данных и контрольной проверки снимка перед upload).
func validate_cloud_save(data: Dictionary) -> Dictionary:
        var meta: Variant = data.get("meta")
        if not (meta is Dictionary):
                return {}
        var m: Dictionary = meta
        if String(m.get("profile_id", "")) == "":
                return {}
        var rev: Variant = m.get("revision", 0)
        if not (rev is float or rev is int) or int(rev) < 0:
                return {}
        if not (data.get("player") is Dictionary):
                return {}
        if not (data.get("board") is Array):
                return {}
        var sv: Variant = m.get("schema_version", 0)
        if not (sv is float or sv is int):
                return {}
        var schema := int(sv)
        if schema < 1 or schema > SCHEMA_VERSION:
                return {}
        var d: Dictionary = data.duplicate(true)
        if schema < SCHEMA_VERSION:
                d = _migrate_to_current(d, schema)
                if not (d.get("meta") is Dictionary):
                        return {}
                if int((d["meta"] as Dictionary).get("schema_version", 0)) != SCHEMA_VERSION:
                        return {}
                if not (d.get("player") is Dictionary) or not (d.get("board") is Array):
                        return {}
        return d


## Статус облака изменился: технические метаданные — в отдельный
## cloud_sync.json (не в игровое сохранение, ревизия не растёт), UI
## уведомляется сигналом cloud_changed.
func _on_cloud_status_changed(_status: String, _info: Dictionary) -> void:
        _write_cloud_sync_meta()
        cloud_changed.emit()


## Технические метаданные последней облачной операции (диагностика;
## ОТСУТСТВУЮТ в игровом сохранении и не увеличивают ревизию).
func _write_cloud_sync_meta() -> void:
        if platform == null or cloud == null:
                return
        var cloud_block: Dictionary = {}
        var decision := ""
        if not cloud.last_read_info.is_empty():
                cloud_block = (cloud.last_read_info.get("cloud", {}) as Dictionary).duplicate()
                decision = String(cloud.last_read_info.get("decision", ""))
        var meta := {
                "profile_id": profile_id,
                "local_revision": revision,
                "status": cloud.status,
                "last_error": cloud.last_error,
                "decision": decision,
                "cloud_revision": int(cloud_block.get("revision", -1)),
                "cloud_updated_at": String(cloud_block.get("updated_at", "")),
                "updated_at": Time.get_datetime_string_from_system(true),
        }
        if not platform.write_save_file(CLOUD_SYNC_FILE, JSON.stringify(meta, "\t")):
                push_warning("GameState: не удалось записать cloud_sync.json")


## updated_at последнего локального сохранения (для панели облака;
## читается из main, при отсутствии — пусто).
func _read_local_updated_at() -> String:
        if save_service == null:
                return ""
        var data := save_service.read_main()
        if data.is_empty():
                return ""
        var meta: Variant = data.get("meta")
        if meta is Dictionary:
                return String((meta as Dictionary).get("updated_at", ""))
        return ""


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
        if ch < svc.definition.max_charges:
                var secs := maxi(1, int(ceil(svc.seconds_to_next_charge(now))))
                return Loc.t("gen.status.recharging") % [svc.definition.display_name, ch, svc.definition.max_charges, secs]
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
                        svc.pending_placement = false
                        continue
                var def := svc.definition
                if board.attach_generator(def.board_index, gid):
                        svc.pending_placement = false
                        continue
                var free := board.first_empty_index()
                if free != -1:
                        board.attach_generator(free, gid)
                        svc.pending_placement = false
                        push_warning("GameState: генератор %s размещён в резервной клетке %d" % [gid, free])
                else:
                        # свободных клеток нет (например, миграция полностью
                        # заполненного поля): генератор остаётся отложенным,
                        # будет размещён при освобождении первой клетки
                        svc.pending_placement = true


## Автоматическое размещение отложенных генераторов (миграция полностью
## заполненного поля): вызывается при каждом изменении клеток поля; как
## только появляется свободная клетка, генератор закрепляется на ней
## (предпочтительна штатная клетка из определения).
func _try_place_pending_generators() -> void:
        if _loading:
                return
        var any_pending := false
        for gid in generators:
                if (generators[gid] as GeneratorService).pending_placement:
                        any_pending = true
                        break
        if not any_pending:
                return
        for gid in generators:
                var svc: GeneratorService = generators[gid]
                if not svc.pending_placement:
                        continue
                if board.find_generator_index(gid) != -1:
                        svc.pending_placement = false
                        continue
                var def := svc.definition
                var idx := def.board_index if board.is_empty(def.board_index) else board.first_empty_index()
                if idx == -1:
                        continue
                # признак снимаем ДО размещения: attach_generator порождает
                # cell_changed и защищает от повторного входа
                svc.pending_placement = false
                if not board.attach_generator(idx, gid):
                        svc.pending_placement = true
                        continue
                push_warning("GameState: отложенный генератор %s размещён в клетке %d" % [gid, idx])


func _now() -> float:
        var t := platform.get_server_time()
        if t <= 0.0:
                t = Time.get_unix_time_from_system()
        return t


## Игра готова к взаимодействию с игроком (вызывает MainUI после
## построения интерфейса, этап 11): для Яндекс Игр сообщается
## LoadingAPI.ready() (требование площадки 1.19.2); на других платформах
## — ничего (нативные сборки не требуют SDK).
func game_ready() -> void:
        if platform is YandexPlatformService:
                (platform as YandexPlatformService).notify_game_ready()


func _on_board_cell_changed(_index: int) -> void:
        # сначала — попытка разместить отложенные генераторы (мигрированное
        # полностью заполненное поле), затем автосохранение
        _try_place_pending_generators()
        request_autosave()


func _on_item_spawned(_index: int, _item: ItemInstance, generator_id: String = "") -> void:
        stats.items_spawned += 1
        # обучение: успешное использование workshop_box завершает шаг
        # generator (pantry и события на других шагах ничего не меняют)
        if _tutorial_on_generator(generator_id):
                save_now()


func _on_item_moved(_from: int, _to: int, _item: ItemInstance) -> void:
        stats.moves_done += 1


func _on_items_merged(_source: int, _target: int, _new_item: ItemInstance) -> void:
        stats.merges_done += 1
        # обучение: любое успешное слияние завершает шаг merge (только
        # если он текущий); при переходе — немедленное сохранение
        if _tutorial_on_merge():
                save_now()


func _on_order_completed(_order_id: String, reward: Dictionary) -> void:
        stats.orders_done += 1
        # обучение: любой сюжетный заказ завершает шаг order (уведомление
        # ДО сохранения — одна ревизия на весь переход)
        var tutorial_advanced := _tutorial_on_order(_order_id)
        # после выполнения заказа — немедленное сохранение
        save_now()
        var text := Loc.t("toast.order_done") % [int(reward.get("coins", 0)), int(reward.get("xp", 0))]
        var stars := int(reward.get("stars", 0))
        if stars > 0:
                text += Loc.t("toast.order_stars") % stars
        toast.emit(text)
        # финальное сообщение о пройденном шаге (после toast заказа)
        if tutorial_advanced:
                _tutorial_maybe_finish_toast()
        # interstitial сохраняет прежние сюжетные порядковые номера;
        # повторяющиеся заказы не создают дополнительных показов
        if not _order_id.begins_with("repeat_"):
                _maybe_show_interstitial()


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


## Ремонт выполнен: пересчёт открытий цепочек (ремонт может открыть
## wood/baking), открытие декора финальным ремонтом (ДО сохранения —
## одно сохранение на переход), немедленное сохранение и уведомление.
## UI обновляется по сигналам room.state_changed / progression.chain_unlocked
## / player.changed / decor_changed.
func _on_repair_completed(repair_id: String) -> void:
        # условия открытия wood/baking комбинированные (заказ + ремонт)
        progression.on_orders_changed(orders.completed)
        # финальный ремонт открывает декор в том же переходе: все 15 вариантов
        # одновременно, craft по умолчанию; повторное открытие невозможно
        if room.is_finished() and not decor.is_unlocked():
                decor.unlock_all()
                decor_changed.emit()
        # обучение: фактическое выполнение remove_boxes завершает обучение
        # (уведомление ДО сохранения — одна ревизия на весь переход)
        var tutorial_advanced := _tutorial_on_repair(repair_id)
        # немедленное сохранение после ремонта
        save_now()
        var def := registry.get_repair(repair_id)
        var title := repair_id if def == null else def.title
        toast.emit(Loc.t("toast.repair_done") % title)
        if tutorial_advanced:
                _tutorial_maybe_finish_toast()


## Короткое финальное сообщение обучения (после remove_boxes).
func _tutorial_maybe_finish_toast() -> void:
        if tutorial != null and tutorial.is_finished() and not tutorial.skipped:
                toast.emit(Loc.t("toast.tutorial_finished"))


func _on_saved(rev: int) -> void:
        game_saved.emit(rev)
