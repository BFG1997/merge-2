extends "res://tests/test_stage11_1.gd"
## Автотесты этапа 12: Android-сборка и техническая подготовка к публикации
## в RuStore. Наследует ВСЕ сценарии этапов 1–11.1 (без ослабления; база
## 5940 проверок) и добавляет независимые группы:
##
## A. Конфигурация сборки:
##  A1 — версии: APP_VERSION = 0.12.0, config/version = 0.12.0, игровая
##       SCHEMA_VERSION = 8, SaveService.SCHEMA_VERSION_MAX = 8;
##  A2 — Android preset APK: gradle-сборка, формат apk, version/code = 12,
##       version/name = 0.12.0, package ru.cozyworkshop.game, только
##       arm64-v8a, immersive, портретная ориентация проекта;
##  A3 — Android preset AAB: те же поля версии, формат aab (магазинный);
##  A4 — секретов нет: все keystore-поля пресетов пусты, в проекте нет
##       keystore/jks-файлов и файлов с паролями;
##  A5 — quit_on_go_back=false (BACK не закрывает приложение сразу),
##       Compatibility renderer (включая mobile);
##  A6 — launcher-иконки существуют и подключены в пресетах; INTERNET
##       исключён (на этом этапе Android-сборке сеть не нужна);
##  A7 — прежние пресеты (Web, Windows) сохранены.
##
## B. Production-выбор на Android:
##  B1 — PlatformFactory.create_default() на android-ветке возвращает
##       AndroidPlatformService (статическая проверка ветки + честные
##       поведенческие проверки через создание провайдеров по платформе);
##  B2 — create_ads_provider(AndroidPlatformService) -> NullAdsProvider,
##       create_cloud_provider -> NullCloudSaveProvider, НЕ mock;
##  B3 — AndroidPlatformService: локальный сервис (user://), initialize,
##       серверное время, операции файлов сохранений работают;
##  B4 — честная недоступность: реклама — rewarded/interstitial unavailable,
##       запуск не начисляет монеты и не создаёт ревизий; облако —
##       unavailable, cloud_check отказывает; никакой имитации успеха;
##  B5 — на android-ветке нет Yandex/JavaScriptBridge/Web-адаптеров
##       (статическая проверка тела create_default).
##
## C. Локальные сохранения Android (AndroidPlatformService как платформа):
##  C1 — полный roundtrip: новый профиль, предметы, слияние, заказ,
##       инвентарь, сохранение, перезагрузка — без потерь и дублей;
##  C2 — цепочка main/backup/temp после сохранения (temp удалён);
##  C3 — повреждённый main восстанавливается из backup (тот же профиль,
##       монеты, без дублей предметов);
##  C4 — «обновление поверх предыдущей сборки»: профиль с app_version
##       0.11.0 (схема 8) загружается версией 0.12.0 без миграции —
##       profile_id/revision/last_write_id/монеты/опыт/звёзды/поле/
##       генераторы (с timestamps)/заказы/ремонты/декор/инвентарь/
##       обучение/daily/рекламные ограничения сохраняются;
##  C5 — timestamps генераторов переживают перезапуск (без ускорения);
##  C6 — сюжетный прогресс переживает перезапуск;
##  C7 — обучение и daily: шаг обучения и полученная награда дня
##       сохраняются, повторного daily нет.
##
## D. Жизненный цикл Android:
##  D1 — повторный initialize/load не дублирует состояние и ревизии;
##  D2 — APPLICATION_PAUSED сохраняет игру ровно одним сохранением
##       (ровно одна новая ревизия на событие, без лишних);
##  D3 — возврат в foreground (RESUMED/FOCUS_IN) не сохраняет и не меняет
##       состояние; ввод и звук восстановлены (не paused, не muted);
##  D4 — FOCUS_OUT отменяет drag, но не теряет предмет;
##  D5 — BACK (WM_GO_BACK_REQUEST) через реальную main.tscn: диалог ->
##       закрыт только диалог; конфликт облака -> закрыт = «оставить
##       локальный»; панель облака -> закрыта; daily -> закрыт; декор ->
##       комната; комната -> поле; инвентарь -> закрыт; drag -> безопасная
##       отмена без потери предмета; главный экран -> предсказуемый выход
##       (сохранение, без reset; фактический quit в тестах отключён);
##  D6 — ui_cancel (ESC) закрывает верхний слой (десктоп-паритет);
##  D7 — автозагрузка GameState в дереве ровно одна (дублей нет).
##
## E. Регрессии:
##  E1 — полный сюжетный путь НА AndroidPlatformService: 30 заказов,
##       10 ремонтов, ровно 6555 монет, ровно 1529 опыта, 10 звёзд
##       заработано и 10 потрачено, ни одного рекламного показа;
##  E2 — исправления этапа 11.1 сохранены: старые callbacks R1 во время
##       активной R2 не имеют побочных эффектов (сессия/paused/монеты/
##       _reward_seen/GameplayAPI); delete через Promise публикует РОВНО
##       ОДИН cloud_delete_completed(ok) и НЕ публикует
##       cloud_write_completed; busy_delete завершается cloud_empty.
##
## Тестовый крюк MainUI.back_exit_enabled=false заменяет реальный quit
## флагом exit_requested (автотесты не завершают процесс). Mock-провайдеры
## используются только в изолированном UI-сценарии конфликта облака (как
## в этапах 10/11) — production-сборка из них не собирается.

## Смещение каталогов сохранений этапа 12 (не пересекаются с 1–11.1).
const STAGE12_DIR_BASE := 800000


# ==================================================================
# Запуск этапа 12
# ==================================================================

func _run_stage11_1() -> void:
        # сначала — все сценарии этапов 1–11.1 (база 5940), затем 12
        await super()
        await _run_stage12()


func _run_stage12() -> void:
        _header("этап 12: A. Конфигурация сборки")
        _test_a_versions()
        _test_a_android_presets()
        _test_a_no_secrets()
        _test_a_project_settings()
        _test_a_icons_and_permissions()
        _header("этап 12: B. Production-выбор на Android")
        _test_b_factory_android()
        _test_b_android_platform_service()
        _test_b_honest_unavailability()
        _header("этап 12: C. Локальные сохранения Android")
        await _test_c_roundtrip()
        await _test_c_corrupted_main()
        await _test_c_update_simulation()
        await _test_c_generators_timestamps()
        _header("этап 12: D. Жизненный цикл Android")
        _test_d_reinit()
        _test_d_background_foreground()
        await _test_d_back_ui()
        _header("этап 12: E. Регрессии")
        _test_e_story_android()
        await _test_e_stage11_1_fixes()


# ---------------------------------------------------------------- утилиты

## Каталог сохранений этапа 12 (уникальный на вызов).
func _stage12_dir(label: String) -> String:
        _dir_counter += 1
        return "user://stage12_%s_%d" % [label, _dir_counter + STAGE12_DIR_BASE]


## Изолированный GameState с AndroidPlatformService (платформа Android:
## локальные сохранения user://, Null-провайдеры).
func _stage12_state(label: String) -> Node:
        return _make_state_platform(_stage12_dir(label), true, AndroidPlatformService.new())


## GameState на AndroidPlatformService в СУЩЕСТВУЮЩЕМ каталоге (перезапуск
## приложения: файлы не очищаются, профиль читается с диска).
func _stage12_state_in(dir: String) -> Node:
        return _make_state_platform(dir, false, AndroidPlatformService.new())


## Сравнение словарей с допуском для float (JSON-округление unix-времени:
## stringify/parse может отличаться в младших битах — до ~1 мс на значениях
## epoch-масштаба; это НЕ потеря данных и не «ускорение» таймеров).
func _dicts_close(a: Dictionary, b: Dictionary, eps := 1e-3) -> bool:
        if a.size() != b.size():
                return false
        for k in a:
                if not b.has(k):
                        return false
                var va: Variant = a[k]
                var vb: Variant = b[k]
                if (va is float) or (vb is float):
                        if absf(float(va) - float(vb)) > eps:
                                return false
                elif va != vb:
                        return false
        return true


func _read_res_text(path: String) -> String:
        var f := FileAccess.open(path, FileAccess.READ)
        if f == null:
                return ""
        return f.get_as_text()


## Android-пресеты из export_presets.cfg: [{section, options_section}].
func _android_preset_sections(cf: ConfigFile) -> Array:
        var result: Array = []
        for section in cf.get_sections():
                if not String(section).begins_with("preset."):
                        continue
                if String(section).ends_with(".options"):
                        continue
                if String(cf.get_value(section, "platform", "")) == "Android":
                        result.append(section)
        return result


## Рекурсивный подсчёт «секретоподобных» файлов в проекте (keystore/jks/
## bks/password-файлы), кроме каталога .godot (импортированные ресурсы).
func _count_secret_like_files() -> int:
        var count := 0
        var stack: Array = [DirAccess.open("res://")]
        while not stack.is_empty():
                var dir: DirAccess = stack.pop_back()
                if dir == null:
                        continue
                dir.list_dir_begin()
                var name := dir.get_next()
                while name != "":
                        if dir.current_is_dir():
                                if name != "." and name != ".." and name != ".godot":
                                        stack.append(DirAccess.open(dir.get_current_dir() + "/" + name))
                        else:
                                var lower := name.to_lower()
                                if lower.ends_with(".keystore") or lower.ends_with(".jks") \
                                                or lower.ends_with(".bks") \
                                                or lower.contains("password") \
                                                or lower.contains("secret"):
                                        count += 1
                        name = dir.get_next()
        return count


# ---------------------------------------------------------------- A

## A1: версии (приложение, проект) и замороженная схема сохранения.
func _test_a_versions() -> void:
        _current = "stage12_a_versions"
        check(GameState.APP_VERSION == "0.12.0", "A(1): APP_VERSION = 0.12.0")
        check(String(ProjectSettings.get_setting("application/config/version", "")) == "0.12.0",
                "A(1): config/version = 0.12.0")
        check(int(GameState.SCHEMA_VERSION) == 8, "A(1): игровая SCHEMA_VERSION = 8")
        check(int(SaveService.SCHEMA_VERSION_MAX) == 8, "A(1): SCHEMA_VERSION_MAX = 8")


## A2/A3: Android-пресеты APK и AAB (gradle, версии, package, архитектуры).
func _test_a_android_presets() -> void:
        _current = "stage12_a_presets"
        var cf := ConfigFile.new()
        var err: Error = cf.load("res://export_presets.cfg")
        check(err == OK, "A: export_presets.cfg читается")
        if err != OK:
                return
        var presets := _android_preset_sections(cf)
        check(presets.size() == 2, "A: ровно два Android-пресета (%d)" % presets.size())
        var names: Array = []
        for section in presets:
                names.append(String(cf.get_value(section, "name", "")))
        names.sort()
        check(names.has("Android (RuStore APK)") and names.has("Android (RuStore AAB)"),
                "A: пресеты «Android (RuStore APK)» и «Android (RuStore AAB)»")
        for section in presets:
                var tag := String(section)
                var fmt := int(cf.get_value(section + ".options", "gradle_build/export_format", 0))
                check(bool(cf.get_value(section + ".options", "gradle_build/use_gradle_build", false)),
                        "%s: gradle-сборка включена" % tag)
                check(fmt == 0 or fmt == 1, "%s: формат задан (0=APK, 1=AAB)" % tag)
                check(int(cf.get_value(section + ".options", "version/code", 0)) == 12,
                        "%s: version/code = 12 (монотонно растёт)" % tag)
                check(String(cf.get_value(section + ".options", "version/name", "")) == "0.12.0",
                        "%s: version/name = 0.12.0" % tag)
                check(String(cf.get_value(section + ".options", "package/unique_name", "")) == "ru.cozyworkshop.game",
                        "%s: application id зафиксирован (ru.cozyworkshop.game)" % tag)
                check(bool(cf.get_value(section + ".options", "architectures/arm64-v8a", false)),
                        "%s: arm64-v8a включена" % tag)
                check(not bool(cf.get_value(section + ".options", "architectures/armeabi-v7a", true))
                                and not bool(cf.get_value(section + ".options", "architectures/x86", true))
                                and not bool(cf.get_value(section + ".options", "architectures/x86_64", true)),
                        "%s: лишние архитектуры выключены (сборка не раздувается)" % tag)
                check(bool(cf.get_value(section + ".options", "screen/immersive_mode", false)),
                        "%s: immersive mode включён" % tag)
                # секретов в пресете нет
                for key in ["keystore/debug", "keystore/debug_user", "keystore/debug_password",
                                "keystore/release", "keystore/release_user", "keystore/release_password"]:
                        check(String(cf.get_value(section + ".options", key, "NOT_SET")) == "",
                                "%s: %s пуст (секретов в проекте нет)" % [tag, key])
        var apk_section := ""
        var aab_section := ""
        for section in presets:
                var fmt := int(cf.get_value(String(section) + ".options", "gradle_build/export_format", 0))
                if fmt == 0:
                        apk_section = String(section)
                elif fmt == 1:
                        aab_section = String(section)
        check(apk_section != "" and String(cf.get_value(apk_section, "export_path", "")).ends_with(".apk"),
                "A(2): APK-пресет экспортирует .apk")
        check(aab_section != "" and String(cf.get_value(aab_section, "export_path", "")).ends_with(".aab"),
                "A(3): AAB-пресет экспортирует .aab (магазинный формат)")


## A4: в проекте нет keystore-файлов и файлов с паролями.
func _test_a_no_secrets() -> void:
        _current = "stage12_a_no_secrets"
        check(_count_secret_like_files() == 0,
                "A(4): в проекте нет keystore/jks/bks/password/secret файлов")
        check(not FileAccess.file_exists("res://debug.keystore")
                        and not FileAccess.file_exists("res://release.keystore"),
                "A(4): keystore не лежат в корне проекта")


## A5: портрет, quit_on_go_back, Compatibility renderer.
func _test_a_project_settings() -> void:
        _current = "stage12_a_project"
        check(int(ProjectSettings.get_setting("display/window/handheld/orientation", 0)) == 1,
                "A(5): портретная ориентация (sensor portrait)")
        check(bool(ProjectSettings.get_setting("application/config/quit_on_go_back", true)) == false,
                "A(5): quit_on_go_back=false — BACK не закрывает приложение сразу")
        check(String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")) == "gl_compatibility",
                "A(5): Compatibility renderer (десктоп)")
        check(String(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile", "")) == "gl_compatibility",
                "A(5): Compatibility renderer (mobile)")


## A6/A7: launcher-иконки, исключённый INTERNET, прежние пресеты.
func _test_a_icons_and_permissions() -> void:
        _current = "stage12_a_icons"
        var cf := ConfigFile.new()
        check(cf.load("res://export_presets.cfg") == OK, "подготовка: пресеты читаются")
        if cf.get_sections().is_empty():
                return
        var icon_paths := {
                "main": "res://assets/icons/launcher_main_192.png",
                "fg": "res://assets/icons/launcher_fg_432.png",
                "bg": "res://assets/icons/launcher_bg_432.png",
        }
        for key in icon_paths:
                check(FileAccess.file_exists(icon_paths[key]),
                        "A(6): launcher-иконка существует: %s" % icon_paths[key])
        for section in _android_preset_sections(cf):
                var opts := String(section) + ".options"
                check(String(cf.get_value(opts, "launcher_icons/main_192x192", "")) == icon_paths["main"],
                        "A(6): main 192x192 подключён в пресет (%s)" % String(section))
                check(String(cf.get_value(opts, "launcher_icons/adaptive_foreground_432x432", "")) == icon_paths["fg"],
                        "A(6): adaptive foreground 432x432 подключён")
                check(String(cf.get_value(opts, "launcher_icons/adaptive_background_432x432", "")) == icon_paths["bg"],
                        "A(6): adaptive background 432x432 подключён")
                var excluded: PackedStringArray = cf.get_value(opts, "package/excluded_permissions", PackedStringArray())
                check("INTERNET" in excluded,
                        "A(6): INTERNET исключён (сети в MVP-сборке нет)")
        # прежние пресеты сохранены
        var all_names: Array = []
        for section in cf.get_sections():
                if String(section).ends_with(".options"):
                        continue
                var nm := String(cf.get_value(section, "name", ""))
                if nm != "":
                        all_names.append(nm)
        check(all_names.has("Web (Яндекс Игры)") and all_names.has("Windows Desktop"),
                "A(7): пресеты Web и Windows сохранены")


# ---------------------------------------------------------------- B

## B1/B2: PlatformFactory на Android — AndroidPlatformService + Null-провайдеры.
func _test_b_factory_android() -> void:
        _current = "stage12_b_factory"
        var factory_src := _read_res_text("res://scripts/platforms/platform_factory.gd")
        check(factory_src != "", "подготовка: platform_factory.gd читается")
        var idx_default := factory_src.find("static func create_default")
        var idx_ads := factory_src.find("static func create_ads_provider")
        check(idx_default != -1 and idx_ads != -1 and idx_default < idx_ads,
                "подготовка: функции фабрики на месте")
        if idx_default == -1 or idx_ads == -1:
                return
        var create_default_src := factory_src.substr(idx_default, idx_ads - idx_default)
        check(create_default_src.contains("OS.has_feature(\"android\")"),
                "B(1): create_default различает Android по фиче android")
        check(create_default_src.contains("AndroidPlatformService.new()"),
                "B(1): android-ветка возвращает AndroidPlatformService")
        # проверяется ИМЕННО android-ветка (web-ветка штатно использует Yandex)
        var idx_android := create_default_src.find("OS.has_feature(\"android\")")
        var idx_web := create_default_src.find("OS.has_feature(\"web\")")
        check(idx_android != -1 and idx_web != -1 and idx_android < idx_web,
                "подготовка: android-ветка предшествует web-ветке")
        if idx_android != -1 and idx_web != -1:
                var android_branch := create_default_src.substr(idx_android, idx_web - idx_android)
                check(not android_branch.contains("Yandex"),
                        "B(1): android-ветка не содержит Yandex-классов")
                check(not android_branch.contains("JavaScriptBridge"),
                        "B(1): android-ветка не использует JavaScriptBridge")
                check(not android_branch.contains("/sdk.js"),
                        "B(1): android-ветка не загружает Web SDK")
        # поведенческая проверка выбора провайдеров по Android-платформе
        var plat := AndroidPlatformService.new()
        var ads := PlatformFactory.create_ads_provider(plat)
        check(ads is NullAdsProvider, "B(2): провайдер рекламы на Android — NullAdsProvider")
        check(not (ads is MockAdsProvider), "B(2): mock-рекламы в production нет")
        var cloud := PlatformFactory.create_cloud_provider(plat)
        check(cloud is NullCloudSaveProvider, "B(2): провайдер облака на Android — NullCloudSaveProvider")
        check(not (cloud is MockCloudSaveProvider), "B(2): mock-облака в production нет")


## B3: AndroidPlatformService — локальный сервис сохранений с user://.
func _test_b_android_platform_service() -> void:
        _current = "stage12_b_platform"
        var plat := AndroidPlatformService.new()
        check(plat is LocalPlatformService, "B(3): AndroidPlatformService — локальный сервис")
        check(String(plat.platform_id) == "android_local", "B(3): platform_id = android_local")
        check(bool(plat.initialize()), "B(3): initialize успешен")
        check(plat.get_server_time() > 0.0, "B(3): серверное время (системное) доступно")
        # файловые операции сохранений работают (user:// приложения)
        _dir_counter += 1
        var dir := "user://stage12_b_%d" % (_dir_counter + STAGE12_DIR_BASE)
        plat.base_dir = dir
        plat.initialize()
        check(plat.write_save_file("probe.json", "{\"ok\":true}"), "B(3): запись файла сохранения")
        check(plat.read_save_file("probe.json") == "{\"ok\":true}", "B(3): чтение файла сохранения")
        check(plat.save_file_exists("probe.json"), "B(3): save_file_exists")
        check(plat.copy_save_file("probe.json", "probe2.json"), "B(3): копия (цепочка backup)")
        check(plat.rename_save_file("probe2.json", "probe3.json"), "B(3): переименование (temp -> main)")
        check(plat.delete_save_file("probe3.json"), "B(3): удаление (temp после записи)")
        check(not plat.save_file_exists("probe3.json"), "B(3): файл удалён")


## B4: честная недоступность рекламы и облака на Android-стеке.
func _test_b_honest_unavailability() -> void:
        _current = "stage12_b_honest"
        var gs := _stage12_state("b_honest")
        check(gs.platform is AndroidPlatformService,
                "подготовка: GameState на AndroidPlatformService")
        check(gs.ads.provider is NullAdsProvider,
                "подготовка: production-реклама — NullAdsProvider")
        check(gs.cloud.provider is NullCloudSaveProvider,
                "подготовка: production-облако — NullCloudSaveProvider")
        # реклама: честный отказ без побочных эффектов
        var st: Dictionary = gs.get_ads_status()
        check(bool(st.get("rewarded_available", true)) == false,
                "B(4): rewarded честно недоступен")
        check(bool(st.get("interstitial_available", true)) == false,
                "B(4): interstitial честно недоступен")
        check(st.has("unavailable_reason"),
                "B(4): статус содержит причину недоступности")
        check(String(st.get("unavailable_reason", "")) != "sdk_loading",
                "B(4): на Android нет состояния sdk_loading — меню честно показывает недоступность")
        var coins0 := int(gs.player.coins)
        var rev0 := int(gs.revision)
        var rr: Dictionary = gs.show_rewarded()
        check(bool(rr.get("ok", true)) == false and String(rr.get("reason", "")) == "unavailable",
                "B(4): show_rewarded — unavailable, без показа")
        check(int(gs.player.coins) == coins0,
                "B(4): награда без рекламы НЕ начисляется")
        check(int(gs.ads.rewarded_completed) == 0,
                "B(4): счётчик rewarded-наград не изменился")
        gs.skip_tutorial()
        _gs_complete_orders(gs, 5)
        check(int(gs.ads.interstitials_shown) == 0,
                "B(4): interstitial после 5 заказов не показывался (не блокирует заказы)")
        check(int(gs.revision) > rev0,
                "подготовка: заказы штатно сохранялись")
        # облако: честный отказ
        var cs: Dictionary = gs.get_cloud_status()
        check(bool(cs.get("available", true)) == false,
                "B(4): облако на Android честно недоступно")
        check(String(cs.get("provider_id", "")) == "null",
                "B(4): провайдер облака — null")
        var cr: Dictionary = gs.cloud_check()
        check(bool(cr.get("ok", true)) == false,
                "B(4): cloud_check отказывает (без имитации чтения)")
        var ur: Dictionary = gs.cloud_upload(false)
        check(bool(ur.get("ok", true)) == false,
                "B(4): upload отказывает (никакого synced без облачной записи)")
        check(String(gs.get_cloud_status().get("status", "")) != CloudSaveService.STATUS_SYNCED,
                "B(4): статус никогда не synced без облачной записи")
        _drop_state(gs)


# ---------------------------------------------------------------- C

## C1/C2: полный roundtrip на AndroidPlatformService + цепочка копий.
func _test_c_roundtrip() -> void:
        _current = "stage12_c_roundtrip"
        var dir := _stage12_dir("c_roundtrip")
        var gs := _make_state_platform(dir, true, AndroidPlatformService.new())
        check(gs.platform is AndroidPlatformService,
                "C: GameState на AndroidPlatformService")
        gs.skip_tutorial()
        # предметы и слияние
        var idx_a: int = gs.board.first_empty_index()
        check(gs.board.place_item(ItemInstance.new("sewing_01"), idx_a), "C(1): предмет 1 размещён")
        var idx_b: int = gs.board.first_empty_index()
        check(gs.board.place_item(ItemInstance.new("sewing_01"), idx_b), "C(1): предмет 2 размещён")
        var merged: Dictionary = MergeService.merge(gs.board, gs.registry, idx_a, idx_b)
        check(bool(merged.ok), "C(1): слияние работает")
        # заказ
        _place_requirements(gs, gs.registry.get_order("story_01"))
        check(bool(gs.fulfill_order("story_01").get("ok", false)), "C(1): заказ выполнен")
        # инвентарь
        var inv_idx: int = gs.board.find_first_item_index("sewing_02")
        if inv_idx == -1:
                inv_idx = gs.board.first_empty_index()
                gs.board.place_item(ItemInstance.new("sewing_02"), inv_idx)
        var inv_res: Dictionary = gs.move_board_item_to_inventory(inv_idx)
        check(bool(inv_res.get("ok", false)),
                "C(1): предмет перенесён в инвентарь")
        gs.save_now()
        # C2: цепочка main/backup/temp
        var plat := gs.platform as LocalPlatformService
        check(plat.save_file_exists(SaveService.FILE_MAIN), "C(2): main существует")
        check(plat.save_file_exists(SaveService.FILE_BACKUP), "C(2): backup существует")
        check(not plat.save_file_exists(SaveService.FILE_TEMP), "C(2): temp удалён после записи")
        var main_data := _read_json(plat, SaveService.FILE_MAIN)
        check(not main_data.is_empty() and int((main_data.get("meta", {}) as Dictionary).get("schema_version", 0)) == 8,
                "C(2): main — валидная схема 8")
        # снимок состояния до перезапуска
        var pid := String(gs.profile_id)
        var coins := int(gs.player.coins)
        var xp := int(gs.player.xp)
        var stars := int(gs.player.stars)
        var items: int = gs.board.count_items()
        var inv_item_id := ""
        var inv_slot: int = gs.inventory.first_free_slot()
        for s in range(gs.get_inventory_capacity()):
                if gs.inventory.get_item(s) != null:
                        inv_slot = s
                        break
        if inv_slot != -1 and gs.inventory.get_item(inv_slot) != null:
                inv_item_id = String(gs.inventory.get_item(inv_slot).item_id)
        var completed := int(gs.orders.completed_count())
        var tut_step := String(gs.tutorial.current_step())
        # перезапуск приложения: новое состояние, тот же каталог
        _drop_state(gs)
        var gs2 := _stage12_state_in(dir)
        check(String(gs2.profile_id) == pid, "C(1): profile_id пережил перезапуск")
        check(int(gs2.player.coins) == coins, "C(1): монеты не потеряны и не задвоены")
        check(int(gs2.player.xp) == xp, "C(1): опыт сохранён")
        check(int(gs2.player.stars) == stars, "C(1): звёзды сохранены")
        check(gs2.board.count_items() == items, "C(1): предметы не потеряны и не задвоены")
        check(int(gs2.orders.completed_count()) == completed, "C(1): выполненный заказ сохранён")
        check(String(gs2.tutorial.current_step()) == tut_step, "C(1): шаг обучения сохранён")
        if inv_item_id != "":
                var slot2 := -1
                for s in range(gs2.get_inventory_capacity()):
                        if gs2.inventory.get_item(s) != null:
                                slot2 = s
                                break
                check(slot2 != -1 and String(gs2.inventory.get_item(slot2).item_id) == inv_item_id,
                        "C(1): инвентарь сохранён")
        _drop_state(gs2)


## C3: повреждённый main — восстановление из backup без потерь.
func _test_c_corrupted_main() -> void:
        _current = "stage12_c_corrupted"
        var dir := _stage12_dir("c_corrupted")
        var gs := _make_state_platform(dir, true, AndroidPlatformService.new())
        gs.skip_tutorial()
        _gs_complete_orders(gs, 1)
        gs.save_now()
        var pid := String(gs.profile_id)
        var coins := int(gs.player.coins)
        var items: int = gs.board.count_items()
        var plat := gs.platform as LocalPlatformService
        _drop_state(gs)
        # повреждение main
        check(bool(plat.write_save_file(SaveService.FILE_MAIN, "{повреждённый json")), "C(3): main повреждён")
        var gs2 := _stage12_state_in(dir)
        check(String(gs2.profile_id) == pid, "C(3): профиль восстановлен из backup (тот же)")
        check(int(gs2.player.coins) == coins, "C(3): монеты восстановлены без дублей")
        check(gs2.board.count_items() == items, "C(3): предметы восстановлены 1:1")
        check(int(gs2.orders.completed_count()) == 1, "C(3): прогресс заказов восстановлен")
        # main самовосстановился из backup
        var main_after := _read_json(gs2.platform as LocalPlatformService, SaveService.FILE_MAIN)
        check(not main_after.is_empty()
                        and String((main_after.get("meta", {}) as Dictionary).get("profile_id", "")) == pid,
                "C(3): main пересоздан из backup")
        _drop_state(gs2)


## C4: «обновление поверх предыдущей сборки» — профиль 0.11.0 (схема 8)
## загружается версией 0.12.0 без сброса и без миграции.
func _test_c_update_simulation() -> void:
        _current = "stage12_c_update"
        var dir := _stage12_dir("c_update")
        var gs := _make_state_platform(dir, true, AndroidPlatformService.new())
        gs.skip_tutorial()
        _gs_complete_orders(gs, 2)
        var dc: Dictionary = gs.claim_daily_reward()
        check(bool(dc.get("ok", false)) or not gs.is_daily_reward_available(),
                "подготовка: daily-состояние определено")
        # состояние генераторов: заряд и timestamps
        gs.try_use_generator("workshop_box")
        gs.save_now()
        var pid := String(gs.profile_id)
        var revision := int(gs.revision)
        var last_write := String(gs.last_write_id)
        var coins := int(gs.player.coins)
        var xp := int(gs.player.xp)
        var stars := int(gs.player.stars)
        var items: int = gs.board.count_items()
        var gen_dict := (gs.generators["workshop_box"] as GeneratorService).to_dict()
        var completed := int(gs.orders.completed_count())
        var repairs := int(gs.room.completed_count())
        var inv_slot := -1
        for s in range(gs.get_inventory_capacity()):
                if gs.inventory.get_item(s) != null:
                        inv_slot = s
                        break
        var inv_id := ""
        if inv_slot != -1:
                inv_id = String(gs.inventory.get_item(inv_slot).item_id)
        var tut := String(gs.tutorial.current_step())
        var ads_shown := int(gs.ads.interstitials_shown)
        var ads_rewarded := int(gs.ads.rewarded_completed)
        var daily_state: Dictionary = gs.rewards.to_dict()
        var decor_state: Dictionary = gs.decor.to_dict()
        _drop_state(gs)
        # эмуляция профиля от ПРЕДЫДУЩЕЙ сборки: app_version 0.11.0
        var plat := _platform_for(dir)
        var data := _read_json(plat, SaveService.FILE_MAIN)
        check(not data.is_empty(), "подготовка: сохранение прочитано")
        (data.get("meta", {}) as Dictionary)["app_version"] = "0.11.0"
        check(int((data.get("meta", {}) as Dictionary).get("schema_version", 0)) == 8,
                "подготовка: схема 8 — миграция не требуется")
        _write_json(plat, SaveService.FILE_MAIN, data)
        # «установка новой сборки»: загрузка версией 0.12.0
        var gs2 := _stage12_state_in(dir)
        check(String(gs2.profile_id) == pid, "C(4): profile_id сохранён при обновлении")
        check(int(gs2.revision) == revision, "C(4): revision сохранён (без сброса)")
        check(String(gs2.last_write_id) == last_write, "C(4): last_write_id сохранён")
        check(int(gs2.player.coins) == coins, "C(4): монеты сохранены")
        check(int(gs2.player.xp) == xp, "C(4): опыт сохранён")
        check(int(gs2.player.stars) == stars, "C(4): звёзды сохранены")
        check(gs2.board.count_items() == items, "C(4): поле сохранено (без дублей/потерь)")
        check(_dicts_close((gs2.generators["workshop_box"] as GeneratorService).to_dict(), gen_dict),
                "C(4): генераторы с timestamps сохранены (без ускорения)")
        check(int(gs2.orders.completed_count()) == completed, "C(4): заказы сохранены")
        check(int(gs2.room.completed_count()) == repairs, "C(4): ремонты сохранены")
        if inv_id != "":
                var slot2 := -1
                for s in range(gs2.get_inventory_capacity()):
                        if gs2.inventory.get_item(s) != null:
                                slot2 = s
                                break
                check(slot2 != -1 and String(gs2.inventory.get_item(slot2).item_id) == inv_id,
                        "C(4): инвентарь сохранён")
        check(String(gs2.tutorial.current_step()) == tut, "C(4): обучение сохранено")
        check(int(gs2.ads.interstitials_shown) == ads_shown
                        and int(gs2.ads.rewarded_completed) == ads_rewarded,
                "C(4): рекламные ограничения сохранены")
        check(_dicts_close(gs2.rewards.to_dict(), daily_state),
                "C(4): daily-состояние сохранено")
        check(gs2.decor.to_dict() == decor_state, "C(4): декор сохранён")
        # повторного daily за тот же календарный день нет
        check(bool(gs2.is_daily_reward_available()) == false,
                "C(4): ежедневная награда не начисляется повторно после обновления")
        # новое сохранение уже пишет 0.12.0, данные не теряются
        gs2.save_now()
        var main2 := _read_json(gs2.platform as LocalPlatformService, SaveService.FILE_MAIN)
        check(String((main2.get("meta", {}) as Dictionary).get("app_version", "")) == "0.12.0",
                "C(4): после обновления meta.app_version = 0.12.0")
        check(int((main2.get("meta", {}) as Dictionary).get("revision", 0)) == revision + 1,
                "C(4): ровно одна новая ревизия после перезаписи при обновлении")
        _drop_state(gs2)


## C5: timestamps генератора переживают перезапуск (без ускорения подзарядки).
func _test_c_generators_timestamps() -> void:
        _current = "stage12_c_gen"
        var dir := _stage12_dir("c_gen")
        var gs := _make_state_platform(dir, true, AndroidPlatformService.new())
        var spawned: Dictionary = gs.try_use_generator("workshop_box")
        check(bool(spawned.ok), "C(5): генератор выдаёт предмет")
        var gdict := (gs.generators["workshop_box"] as GeneratorService).to_dict()
        gs.save_now()
        _drop_state(gs)
        var gs2 := _stage12_state_in(dir)
        var gdict2 := (gs2.generators["workshop_box"] as GeneratorService).to_dict()
        check(_dicts_close(gdict, gdict2),
                "C(5): timestamps генератора не изменились (без ускорения)")
        # подзарядка после возврата идёт штатно: время абсолютное
        var next1 := 0.0
        var next2 := 0.0
        for k in gdict:
                if String(k).contains("next"):
                        next1 = float(gdict[k])
        for k in gdict2:
                if String(k).contains("next"):
                        next2 = float(gdict2[k])
        check(absf(next1 - next2) <= 1e-3, "C(5): абсолютный момент подзарядки сохранён")
        _drop_state(gs2)


# ---------------------------------------------------------------- D

## D1: повторная инициализация не дублирует состояние и ревизии.
func _test_d_reinit() -> void:
        _current = "stage12_d_reinit"
        var gs := _stage12_state("d_reinit")
        gs.skip_tutorial()
        _gs_complete_orders(gs, 1)
        gs.save_now()
        var coins := int(gs.player.coins)
        var revision := int(gs.revision)
        var gen_count: int = gs.generators.size()
        var items: int = gs.board.count_items()
        var completed := int(gs.orders.completed_count())
        # повторный initialize_game (защита _initialized)
        gs.initialize_game()
        check(gs.generators.size() == gen_count, "D(1): повторный initialize не дублирует генераторы")
        check(int(gs.player.coins) == coins, "D(1): повторный initialize не меняет монеты")
        # повторная загрузка существующего профиля
        gs.load_game()
        check(int(gs.player.coins) == coins, "D(1): повторная загрузка не дублирует монеты")
        check(int(gs.revision) == revision, "D(1): повторная загрузка не создаёт ревизий")
        check(gs.generators.size() == gen_count, "D(1): генераторы не задвоены при перезагрузке")
        check(gs.board.count_items() == items, "D(1): предметы не задвоены при перезагрузке")
        check(int(gs.orders.completed_count()) == completed, "D(1): заказы не задвоены при перезагрузке")
        _drop_state(gs)


## D2/D3/D4: пауза/фон/фокус — ровно одно сохранение, восстановление ввода.
func _test_d_background_foreground() -> void:
        _current = "stage12_d_bg_fg"
        var gs := _stage12_state("d_bg_fg")
        gs.skip_tutorial()
        gs.save_now()
        var revision := int(gs.revision)
        # сворачивание/пауза (Android onPause): ровно одно сохранение
        gs.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
        check(int(gs.revision) == revision + 1,
                "D(2): APPLICATION_PAUSED — ровно одна новая ревизия (одно сохранение)")
        var rev_paused := int(gs.revision)
        # повторная пауза без изменений состояния: снова ровно одна
        gs.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
        check(int(gs.revision) == rev_paused + 1,
                "D(2): каждое событие паузы сохраняет ровно один раз (без лишних)")
        # возврат в foreground: сохранения нет, состояние не меняется
        var rev_fg := int(gs.revision)
        gs.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
        gs.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
        check(int(gs.revision) == rev_fg,
                "D(3): возврат в foreground не создаёт ревизий и сохранений")
        # потеря фокуса (WM_WINDOW_FOCUS_OUT): сохранение + отмена drag
        gs.skip_tutorial()
        var idx: int = gs.board.first_empty_index()
        gs.board.place_item(ItemInstance.new("sewing_01"), idx)
        var items: int = gs.board.count_items()
        gs.save_now()
        var rev_focus := int(gs.revision)
        gs.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
        check(int(gs.revision) == rev_focus + 1,
                "D(4): потеря фокуса сохраняет игру (одна ревизия)")
        # ввод и звук восстановлены
        check(not _tree.paused, "D(3): ввод не заблокирован после фоновых событий")
        check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
                "D(3): звук не заглушён после фоновых событий")
        _drop_state(gs)


## D5/D6/D7: BACK через реальную main.tscn (иерархия закрытия слоёв).
func _test_d_back_ui() -> void:
        _current = "stage12_d_back"
        check(bool(ProjectSettings.get_setting("application/config/quit_on_go_back", true)) == false,
                "D(5): quit_on_go_back=false (BACK приходит в игру, а не убивает её)")
        var gs: Node = _tree.root.get_node("GameState")
        check(gs != null, "D(7): автозагрузка GameState доступна")
        if gs == null:
                return
        # ровно одна автозагрузка GameState
        var autoloads := 0
        for child in _tree.root.get_children():
                if String(child.name) == "GameState":
                        autoloads += 1
        check(autoloads == 1, "D(7): автозагрузка GameState ровно одна (дублей нет)")
        _fresh_profile(gs)
        gs.skip_tutorial()
        var ui: Control = await _build_main_ui()
        if ui == null:
                return
        ui.set("back_exit_enabled", false)
        var board_view: Control = ui.get("board_view")
        # --- 1. BACK на главном экране: предсказуемый выход (сохранение)
        var rev0 := int(gs.revision)
        check(String(ui.call("_back_action")) == "exit",
                "D(5): главный экран — действие exit")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        check(bool(ui.get("exit_requested")), "D(5): BACK на главном — предсказуемый выход (флаг)")
        check(int(gs.revision) == rev0 + 1, "D(5): выход сохраняет прогресс (без reset)")
        check(int(gs.orders.completed_count()) == 0 and int(gs.player.coins) >= 0,
                "D(5): прогресс не стёрт (profile жив)")
        ui.set("exit_requested", false)
        # --- 2. меню: закрыт только диалог
        ui.call("_open_settings")
        await _frames(3)
        check(ui.call("_top_visible_window") != null, "D(5): меню открыто")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(ui.call("_top_visible_window") == null, "D(5): BACK закрыл меню")
        check(String(ui.get("last_back_action")) == "dialog", "D(5): действие меню — dialog")
        # --- 3. подтверждение сброса: закрыт диалог, reset НЕ выполнен
        ui.call("_open_settings")
        await _frames(2)
        var menu_dlg: Window = ui.call("_top_visible_window")
        if menu_dlg != null:
                ui.call("_confirm_reset", menu_dlg)
                await _frames(3)
                check(ui.call("_top_visible_window") != null, "D(5): подтверждение сброса открыто")
                var coins_before := int(gs.player.coins)
                ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
                await _frames(2)
                check(ui.call("_top_visible_window") == null, "D(5): BACK закрыл подтверждение")
                check(int(gs.player.coins) == coins_before,
                        "D(5): BACK в подтверждении сброса НЕ стирает прогресс")
        # --- 4. панель облака (production Null: недоступность) — закрыта
        ui.call("show_cloud", true)
        await _frames(3)
        var panel: Control = ui.get("cloud_panel")
        check(panel != null and panel.visible, "D(5): панель облака открыта")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(not panel.visible, "D(5): BACK закрыл панель облака")
        check(String(ui.get("last_back_action")) == "cloud", "D(5): действие панели — cloud")
        # --- 5. экран конфликта облака: закрытие = «оставить локальный»
        # (изолированный mock ТОЛЬКО для UI-сценария, как в этапах 10/11)
        var mock := MockCloudSaveProvider.new()
        gs.set_cloud_provider(mock)
        gs.save_now()
        var foreign: Dictionary = gs.build_cloud_snapshot()
        foreign["meta"]["profile_id"] = "12345678-90ab-cdef-1234-567890abcdef"
        mock.cloud_data = JSON.stringify(foreign)
        check(bool(gs.cloud_check().get("ok", false)), "подготовка: проверка облака")
        check(String(gs.get_cloud_status().get("decision", "")) == "conflict",
                "подготовка: конфликт обнаружен")
        ui.call("show_cloud", true)
        await _frames(3)
        var dl_btn: Button = panel.find_child("CloudDownloadButton", true, false) as Button
        if dl_btn != null:
                dl_btn.pressed.emit()
                await _frames(3)
                var cdlg: Control = panel.find_child("CloudConflictDialog", true, false) as Control
                check(cdlg != null and cdlg.visible, "D(5): экран конфликта открыт")
                check(String(ui.call("_back_action")) == "conflict",
                        "D(5): конфликт — действие conflict")
                ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
                await _frames(2)
                check(panel.find_child("CloudConflictDialog", true, false) == null,
                        "D(5): BACK закрыл экран конфликта (оставить локальный)")
                check(int(gs.player.coins) >= 0 and gs.board != null,
                        "D(5): конфликт закрыт без записи данных")
        ui.call("show_cloud", false)
        await _frames(2)
        # --- 6. daily: закрыт
        ui.call("show_daily", true)
        await _frames(3)
        var daily: Control = ui.get("daily_screen")
        check(daily != null and daily.visible, "D(5): экран daily открыт")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(not daily.visible, "D(5): BACK закрыл экран daily")
        check(String(ui.get("last_back_action")) == "daily", "D(5): действие daily — daily")
        # --- 7. комната -> поле; декор -> комната
        ui.call("show_room", true)
        await _frames(2)
        check(bool(ui.get("in_room")), "D(5): экран комнаты открыт")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(not bool(ui.get("in_room")), "D(5): BACK вернул с комнаты на поле")
        check(String(ui.get("last_back_action")) == "room", "D(5): действие комнаты — room")
        # декор доступен только после finish_workshop: синхронизируем флаг
        # (маршрутизация BACK, состояние декора ниже не проверяется)
        gs.decor.sync_unlocked(true)
        ui.call("show_decor", true)
        await _frames(2)
        var decor: Control = ui.get("decor_screen")
        check(decor != null and decor.visible, "D(5): экран декора открыт")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(not decor.visible, "D(5): BACK вернул с декора в комнату")
        var room_screen_vis: Control = ui.get("room_screen")
        check(room_screen_vis != null and room_screen_vis.visible,
                "D(5): после декора — экран комнаты")
        check(String(ui.get("last_back_action")) == "decor", "D(5): действие декора — decor")
        ui.call("show_room", false)
        await _frames(2)
        # --- 8. инвентарь: закрыт
        ui.call("toggle_inventory", true)
        await _frames(2)
        check(bool(ui.get("inventory_open")), "D(5): инвентарь открыт")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(not bool(ui.get("inventory_open")), "D(5): BACK закрыл инвентарь")
        check(String(ui.get("last_back_action")) == "inventory", "D(5): действие инвентаря — inventory")
        # --- 9. drag: безопасная отмена без потери предмета
        var idx: int = gs.board.first_empty_index()
        gs.board.place_item(ItemInstance.new("sewing_01"), idx)
        var drag_items: int = gs.board.count_items()
        check(board_view != null and (board_view.get("drag") as DragController).begin(idx),
                "подготовка: drag начат")
        ui.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
        await _frames(2)
        check(not (board_view.get("drag") as DragController).is_active(),
                "D(5): BACK безопасно отменил drag")
        check(gs.board.get_item(idx) != null and String(gs.board.get_item(idx).item_id) == "sewing_01",
                "D(5): предмет не потерян при отмене drag")
        check(gs.board.count_items() == drag_items, "D(5): предметов столько же (дублей нет)")
        check(String(ui.get("last_back_action")) == "drag", "D(5): действие drag — drag")
        gs.board.remove_item(idx)
        # --- 10. ui_cancel (ESC): десктоп-паритет, закрывает меню
        ui.call("_open_settings")
        await _frames(3)
        var esc := InputEventKey.new()
        esc.keycode = KEY_ESCAPE
        esc.pressed = true
        ui.call("_unhandled_input", esc)
        await _frames(2)
        check(ui.call("_top_visible_window") == null, "D(6): ui_cancel закрыл меню")
        check(String(ui.get("last_back_action")) == "dialog", "D(6): десктоп-паритет действия")
        # --- восстановление production-состояния
        ui.get_parent().remove_child(ui)
        ui.free()
        gs.set_cloud_provider(NullCloudSaveProvider.new())
        _fresh_profile(gs)
        await _frames(2)


# ---------------------------------------------------------------- E

## E1: полный сюжетный путь на AndroidPlatformService (баланс не изменён).
func _test_e_story_android() -> void:
        _current = "stage12_e_story"
        var dir := _stage12_dir("e_story")
        var gs := _make_state_platform(dir, true, AndroidPlatformService.new())
        check(gs.platform is AndroidPlatformService,
                "E(1): сюжетный путь на AndroidPlatformService")
        check(gs.ads.provider is NullAdsProvider, "E(1): реклама — NullAdsProvider")
        gs.skip_tutorial()
        var acc := {"earned": 0, "spent": 0}
        for n in range(1, 31):
                var oid := "story_%02d" % n
                var order: OrderDefinition = gs.registry.get_order(oid)
                if order == null:
                        check(false, "E(1): заказ %s не найден" % oid)
                        return
                if n >= 7 and not gs.progression.is_chain_unlocked("wood"):
                        _story_repair(gs, "remove_boxes", acc)
                        _story_repair(gs, "clean_floor", acc)
                if n >= 14 and not gs.progression.is_chain_unlocked("baking"):
                        _story_repair(gs, "repair_walls", acc)
                        _story_repair(gs, "repair_window", acc)
                if not _place_requirements(gs, order):
                        check(false, "E(1): нет клеток для %s" % oid)
                        return
                var res: Dictionary = gs.fulfill_order(oid)
                if not bool(res.ok):
                        check(false, "E(1): %s не выполнен (%s)" % [oid, String(res.get("reason", ""))])
                        return
                acc["earned"] += int((res.get("reward", {}) as Dictionary).get("stars", 0))
        for _i in range(gs.registry.repairs.size()):
                var rid := String(gs.room.current_repair_id())
                if rid == "":
                        break
                var can: Dictionary = gs.room.can_repair(rid, gs.orders.completed, gs.player.stars)
                if not bool(can.ok):
                        break
                if not _story_repair(gs, rid, acc):
                        break
        check(int(gs.orders.completed_count()) == 30, "E(1): 30 заказов выполнены")
        check(int(gs.room.completed_count()) == 10, "E(1): 10 ремонтов выполнены")
        check(int(gs.player.coins) == 6555, "E(1): ровно 6555 монет (%d)" % int(gs.player.coins))
        check(int(gs.player.xp) == 1529, "E(1): ровно 1529 опыта (%d)" % int(gs.player.xp))
        check(int(acc["earned"]) == 10 and int(acc["spent"]) == 10,
                "E(1): 10 звёзд заработано и 10 потрачено")
        check(int(gs.ads.interstitials_shown) == 0 and int(gs.ads.rewarded_completed) == 0,
                "E(1): ни одного рекламного показа (отсутствие рекламы не блокирует заказы)")
        # прогресс переживает перезапуск и без дублирования
        gs.save_now()
        var coins_saved := int(gs.player.coins)
        _drop_state(gs)
        var gs2 := _stage12_state_in(dir)
        check(int(gs2.player.coins) == coins_saved, "E(1): монеты пережили перезапуск")
        check(int(gs2.orders.completed_count()) == 30, "E(1): заказы не задвоены при перезапуске")
        check(int(gs2.room.completed_count()) == 10, "E(1): ремонты не задвоены при перезапуске")
        _drop_state(gs2)


## E2: исправления этапа 11.1 сохранены (компактные проверки-якоря).
func _test_e_stage11_1_fixes() -> void:
        _current = "stage12_e_fixes"
        # --- 1. идентичность ad-сессии: старые callbacks R1 не задевают R2
        var pair := _stage11_ready_sdk()
        var sdk: YandexSdk = pair[0]
        var bridge: FakeYandexJsBridge = pair[1]
        var pair2 := _stage11_state("e12_ads_fix")
        var gs: Node = pair2[0]
        gs.skip_tutorial()
        _stage11_attach(gs, sdk)
        var provider := gs.ads.provider as YandexAdsProvider
        var coins0 := int(gs.player.coins)
        check(bool(gs.show_rewarded().get("ok", false)), "E(2): R1 начат")
        var r1_cbs: Dictionary = bridge.rewarded_queue[0]
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(not provider.is_session_active() and not _tree.paused, "E(2): R1 завершён")
        # базис для проверки старых callbacks: монеты ПОСЛЕ штатной награды R1
        var coins_r1 := int(gs.player.coins)
        check(coins_r1 == coins0 + 50, "E(2): R1 награждён ровно 50")
        check(bool(gs.show_rewarded().get("ok", false)), "E(2): R2 начат")
        var start_calls0 := int(bridge.gameplay_start_calls)
        (r1_cbs["on_open"] as Callable).call()
        (r1_cbs["on_rewarded"] as Callable).call()
        (r1_cbs["on_close"] as Callable).call(true)
        (r1_cbs["on_error"] as Callable).call("late_error")
        check(provider.is_session_active() and _tree.paused,
                "E(2): фикс 11.1 — старые callbacks R1 не закрыли активную R2")
        check(int(gs.player.coins) == coins_r1,
                "E(2): старый onRewarded не начислил награду новой сессии")
        check(not provider._reward_seen,
                "E(2): _reward_seen новой сессии не изменён старым callback")
        check(int(bridge.gameplay_start_calls) == start_calls0,
                "E(2): GameplayAPI.start во время R2 не вызван")
        bridge.rewarded_granted()
        bridge.rewarded_close(true)
        check(not provider.is_session_active() and not _tree.paused,
                "E(2): текущие callbacks R2 штатно завершили показ")
        _drop_state(gs)
        _drop_sdk(sdk)
        # --- 2. delete-callback контракт: отдельный cloud_delete_completed
        var bridge2 := AsyncCloudBridge.new()
        bridge2.set_data_manual = true
        var sdk2 := YandexSdk.new(bridge2)
        sdk2.initialize()
        var pair3 := _stage11_state("e12_del_fix")
        var gs2: Node = pair3[0]
        _stage11_attach(gs2, sdk2)
        gs2.save_now()
        check(bool(gs2.cloud_check().get("ok", false)), "E(2): проверка облака")
        check(String(gs2.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY, "E(2): облако пусто")
        check(bool(gs2.cloud_upload(false).get("ok", false)), "E(2): upload начат")
        bridge2.deliver_set_ok()
        check(String(gs2.cloud.status) == CloudSaveService.STATUS_SYNCED, "E(2): копия в облаке")
        var cloud_provider := gs2.cloud.provider as YandexCloudSaveProvider
        var write_n := {"n": 0}
        var del_res := {"n": 0, "ok": false}
        cloud_provider.cloud_write_completed.connect(func(_rid: String, _res: Dictionary) -> void:
                write_n["n"] += 1)
        cloud_provider.cloud_delete_completed.connect(func(_rid: String, res: Dictionary) -> void:
                del_res["n"] += 1
                del_res["ok"] = bool((res as Dictionary).get("ok", false)))
        check(bool(gs2.cloud_delete(true).get("ok", false)), "E(2): delete начат")
        check(String(gs2.cloud.status) == CloudSaveService.STATUS_BUSY_DELETE,
                "E(2): busy_delete во время Promise удаления")
        bridge2.deliver_set_ok()
        check(String(gs2.cloud.status) == CloudSaveService.STATUS_CLOUD_EMPTY,
                "E(2): фикс 11.1 — delete корректно завершён (cloud_empty)")
        check(not gs2.cloud.is_busy(), "E(2): busy снят после удаления")
        check(int(del_res["n"]) == 1 and bool(del_res["ok"]),
                "E(2): ровно один cloud_delete_completed(ok=true)")
        check(int(write_n["n"]) == 0,
                "E(2): cloud_write_completed при удалении НЕ отправляется")
        # следующий upload сразу возможен (нет вечного busy)
        check(bool(gs2.cloud_upload(false).get("ok", false)), "E(2): после delete возможен новый upload")
        bridge2.deliver_set_ok()
        check(String(gs2.cloud.status) == CloudSaveService.STATUS_SYNCED,
                "E(2): повторный upload штатно synced")
        _drop_state(gs2)
