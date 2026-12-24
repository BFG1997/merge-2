extends SceneTree
## Точка входа автотестов:
##   godot --headless --path . --script res://tests/run_tests.gd
## Код возврата: 0 — успех, 1 — есть ошибки.
## Этап 3.1: test_stage3_ui.gd наследует сценарии этапов 1–3 и добавляет
## UI regression-тесты (реальная сцена main.tscn, проверка прямоугольников).
## Этап 4: test_stage4.gd наследует все предыдущие сценарии и добавляет
## проверку полной истории story_01..story_30 и UI завершения истории.
## Этап 5: test_stage5.gd наследует все предыдущие сценарии и добавляет
## декоративное оформление (каталог 5x3, открытие finish_workshop,
## выбор/сохранение/миграция v3->v4, экран DecorScreen, demo-скриншоты).
## Этап 6: test_stage6.gd наследует все предыдущие сценарии и добавляет
## инвентарь на три ячейки (InventoryService, перенос поле <-> инвентарь,
## схема 5 с миграцией v4 -> v5, панель инвентаря, demo-скриншоты).
## Этап 7: test_stage7.gd наследует все предыдущие сценарии и добавляет
## ненавязчивое пошаговое обучение (TutorialService, переходы по штатным
## событиям, синхронизация с прогрессом, схема 6 с миграцией v5 -> v6,
## оверлей обучения, demo-скриншоты --screenshot-tutorial).
## Этап 7.1: test_stage7_1.gd наследует все предыдущие сценарии и
## добавляет регрессии корректировки: раннее слияние (merge на шаге
## generator -> order через модель и штатную интеграцию GameState) и
## безопасную нормализацию противоречивого сохранённого состояния
## (finished=false + step=finished -> generator + синхронизация).
## Этап 8: test_stage8.gd наследует все предыдущие сценарии и добавляет
## полноценную ежедневную награду (DailyRewardService: семидневный цикл,
## календарные сутки UTC, серия, откат часов; миграция v6 -> v7 и схема 7;
## GameState.claim_daily_reward с ровно одним сигналом и сохранением;
## экран DailyRewardScreen с пунктом меню; demo --screenshot-daily).
## Этап 8.1: test_stage8_1.gd наследует все предыдущие сценарии и добавляет
## регрессии нормализации противоречивых last_claim_unix/last_claim_day в
## DailyRewardService.apply_dict() (консервативный max(saved_day,
## derived_day) — без второй награды за календарный день и без обхода
## clock_rollback через устаревший day index).
## Этап 9: test_stage9.gd наследует все предыдущие сценарии и добавляет
## законченную рекламную абстракцию (AdsProvider/NullAdsProvider/
## MockAdsProvider/AdsService, rewarded 50 монет, редкий interstitial
## каждый 5-й заказ с cooldown 180 сек, схема 8 с миграцией v7 -> v8,
## пункт меню «Бесплатные монеты · ▶», demo --screenshot-ads).
## Этап 9.1: test_stage9_1.gd наследует все предыдущие сценарии и
## добавляет регрессии фикса timestamp фактического interstitial-показа:
## время фиксируется в момент ПЕРВОГО валидного ad_shown через строго
## контролируемый time provider (GameState._now), а не при создании
## запроса; отложенный ad_shown провайдера-имитатора SDK (1000 -> 1100),
## границы cooldown 1279/1280, отказы до открытия, немедленный ad_shown,
## rewarded без регрессий, save/load/backup/temp, сюжетный путь.
## Этап 10: test_stage10.gd наследует все предыдущие сценарии и добавляет
## безопасную абстракцию облачных сохранений (CloudSaveProvider/
## NullCloudSaveProvider/MockCloudSaveProvider/CloudSaveService/
## CloudSaveCompare, панель облака с пунктом меню, подтверждения для
## разрушительных действий, защита от loss/stale/double callbacks,
## атомарное применение, миграция облачных копий, demo --screenshot-cloud).
## Этап 10.1: test_stage10_1.gd наследует все предыдущие сценарии и
## добавляет регрессии двух дефектов безопасности облачной синхронизации:
## (1) stale read — чтение фиксирует локальный снимок (профиль, провайдер,
## ревизия, last_write_id, содержимое); любое локальное изменение (в том
## числе несохранённое) делает решение непригодным: request_download_info
## возвращает stale_read, download отказывает без save_now/ревизий/backup,
## upload (confirmed=false и confirmed=true) не пишет вслепую; после
## нового чтения копии классифицируются заново; (2) verify после upload
## сравнивает ВЕСЬ отправленный снимок с прочитанным ВКЛЮЧАЯ meta —
## подмена profile_id/revision/last_write_id/schema_version исключает
## synced (verify_failed); плюс компактный экран конфликта и UI stale.
## Этап 11: test_stage11.gd наследует все предыдущие сценарии и добавляет
## настоящую Web-версию и платформенный слой Яндекс Игр: A — жизненный
## цикл SDK (single init/loading/ready/unavailable/timeout/delayed),
## B — production-выбор провайдеров (без mock), C — rewarded через
## реальный YandexAdsProvider, D — interstitial (timestamp/cooldown/
## безопасный момент), E — облачные операции через реальный
## YandexCloudSaveProvider (включая подмену meta на границе адаптера),
## F — web persistence (main/backup/temp), G — регрессии сюжетного
## баланса (6555/1529/10+10) при подключённых Yandex-провайдерах.
## Этап 11.1: test_stage11_1.gd наследует все предыдущие сценарии и
## добавляет регрессии двух дефектов Яндекс-интеграции: (1) идентичность
## рекламной сессии — YandexAdsProvider сам хранит
## _active_request_id/_active_ad_kind, каждый SDK-обработчик проверяет
## их первым действием; старые callbacks R1/I1, доставленные во время
## R2/I2, не имеют побочных эффектов (сессия/paused/mute/overlay/награды/
## GameplayAPI/сигналы), повторные текущие callbacks не завершают сессию
## дважды; (2) delete-callback контракт — delete_save() публикует
## cloud_delete_completed через отдельные _on_delete_ok/_on_delete_fail
## (Promise player.setData), CloudSaveService корректно завершает
## busy_delete: cloud_empty при успехе, offline при ошибке; ручная
## доставка Promise (AsyncCloudBridge) проверяет двойные/поздние
## callbacks и UI панели облака без вечного «Удаляем…».
## Этап 12: test_stage12.gd наследует все предыдущие сценарии и добавляет
## Android-сборку (этап 12): A — конфигурация (версии 0.12.0/code 12,
## схема 8, портрет, ARM64, gradle-пресеты APK+AAB, отсутствие секретов,
## launcher-иконки, исключённый INTERNET); B — production-выбор на Android
## (AndroidPlatformService + NullAdsProvider + NullCloudSaveProvider,
## честная недоступность рекламы и облака, без Yandex/Web-адаптеров);
## C — локальные сохранения на AndroidPlatformService (roundtrip,
## main/backup/temp, восстановление повреждённого main, обновление
## поверх предыдущей сборки, timestamps генераторов, сюжет/инвентарь/
## обучение/daily); D — жизненный цикл (повторный initialize, пауза/фон
## с ровно одним сохранением, восстановление ввода, иерархия BACK через
## реальную main.tscn: диалог/конфликт/панель/daily/декор/комната/
## инвентарь/drag/предсказуемый выход); E — регрессии (полный сюжетный
## путь на AndroidPlatformService: 30 заказов, 10 ремонтов, 6555/1529,
## 10+10 звёзд; исправления ad-session и cloud-delete этапа 11.1).

## UI Polish 2: test_work9.gd сохраняет прежние 7940 проверок и добавляет
## целевой размер поля, компактные заказы, нейтральный статус и safe area.
## UI Polish 2.1: test_work10.gd добавляет проверки метрик текста, clipping
## всех предков и полной видимости шести подписей цепочки при resize.
## Work 11: test_work11.gd добавляет детерминированные бесконечные заказы,
## 1000 генераций, schema8/cloud/reset и обновление UI после истории.
## Work 12: test_work12.gd добавляет визуальные контракты AppTheme, контраст,
## пять циклов подсказки, большие HUD и общие экраны без смены геометрии.
## Work 12.1: test_work13.gd измеряет видимые пиксели иконок, шаги цепочки,
## оптическое центрирование крестиков и сохранность больших значений HUD.
## Work 13.1: test_work14.gd измеряет фактические границы текста и иконок,
## интервал между ними и неизменность hit area во всех состояниях кнопок.
## Work 15: крупное поле 596×796, 24 нормализованных предмета, портреты,
## крупные требования и всплывающие цепочки без изменения геометрии поля.
const TestRunnerClass = preload("res://tests/test_work15_5.gd")


func _initialize() -> void:
        var runner: RefCounted = TestRunnerClass.new()
        # await: интеграционный тест UI ждёт кадры (отложенные _ready)
        var ok: bool = await runner.run_all(self)
        quit(0 if ok else 1)
