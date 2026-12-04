class_name TutorialService
extends RefCounted
## Обучение (этап 7): ненавязчивое пошаговое обучение основному циклу —
## генератор -> слияние -> заказ -> первый ремонт (remove_boxes).
##
## Отдельный сервис-модель: хранит ТОЛЬКО состояние обучения. Не обращается
## к файлам сохранения, не выполняет игровых действий, ничего не начисляет
## (монеты, опыт, звёзды, предметы) и не выполняет действия за игрока.
## GameState остаётся единственным владельцем состояния: UI не мутирует
## сервис напрямую, а вызывает высокоуровневые методы GameState
## (skip_tutorial / synchronize_tutorial), переходы приходят из штатных
## событий (_on_item_spawned, _on_items_merged, _on_order_completed,
## _on_repair_completed).
##
## Шаги (стабильные ID):
##   generator — использовать генератор workshop_box;
##   merge     — соединить любые одинаковые предметы;
##   order     — выполнить любой сюжетный заказ;
##   repair    — выполнить ремонт remove_boxes;
##   finished  — обучение завершено (навсегда; обычные игровые события
##               не могут вернуть его в активное состояние).
##
## Идемпотентность переходов (монотонные):
##  - каждое уведомление продвигает обучение НЕ ДАЛЬШЕ своего шага:
##    слияние завершает generator (раннее слияние, этап 7.1) или merge
##    — но на order/repair не прыгает; сюжетный заказ завершает
##    generator/merge/order -> repair; remove_boxes завершает любой
##    активный шаг -> finished. Повторные события того же типа не
##    продвигают обучение дальше (повторное слияние не переводит
##    order в repair), события «чужих» шагов ничего не пропускают;
##  - завершённое (finished/skipped) обучение не меняется никакими
##    событиями;
##  - synchronize_with_progress учитывает действия, выполненные РАНЬШЕ
##    подсказки (по фактическим статистикам и прогрессу профиля) и
##    продвигает шаг только вперёд — назад не откатывает никогда.
##
## Повреждённые сохранённые состояния нормализуются безопасно
## (этап 7.1): finished=false при step=finished — противоречивая
## комбинация (обучение «активно», но оверлей скрыт и обычные события
## его не продвигают) — заменяется безопасным активным шагом generator,
## после чего синхронизация с фактическим прогрессом ставит актуальный
## шаг. Такое состояние НЕ считается автоматически завершённым.
##
## Сериализация (блок tutorial схемы 6):
##   { "finished": bool, "skipped": bool, "step": String }
## Поле "legacy" добавляется только при наличии неизвестных данных.
## Некорректные значения обрабатываются безопасно: неизвестный step
## заменяется безопасным значением (generator или finished), повреждённый
## блок целиком — новым профилем обучения.

signal state_changed

## Стабильные ID шагов обучения.
const STEP_GENERATOR := "generator"
const STEP_MERGE := "merge"
const STEP_ORDER := "order"
const STEP_REPAIR := "repair"
const STEP_FINISHED := "finished"

## Известные шаги (для проверки сохранённого step; порядок = прогресс).
const KNOWN_STEPS: Array[String] = [
        STEP_GENERATOR, STEP_MERGE, STEP_ORDER, STEP_REPAIR, STEP_FINISHED,
]

## Генератор, завершающий шаг generator (нажатие pantry шаг не завершает).
const TUTORIAL_GENERATOR_ID := "workshop_box"
## Ремонт, завершающий обучение.
const TUTORIAL_REPAIR_ID := "remove_boxes"
## Префикс сюжетных заказов, завершающих шаг order.
const STORY_ORDER_PREFIX := "story_"

## Обучение завершено (пройдено или пропущено): навсегда.
var finished := false
## Обучение пропущено кнопкой «Пропустить» (finished тоже true).
var skipped := false
## Текущий шаг (один из KNOWN_STEPS).
var step: String = STEP_GENERATOR
## Неизвестные поля старого блока tutorial: переносятся в сохранения
## без изменений (аналогично legacy у room/decor_collection/inventory).
var legacy: Dictionary = {}


func _init() -> void:
        reset()


## Новое обучение (новый профиль / сброс прогресса).
func reset() -> void:
        finished = false
        skipped = false
        step = STEP_GENERATOR
        legacy.clear()
        state_changed.emit()


# ---------------------------------------------------------------- состояние

## Текущий шаг (стабильный ID из KNOWN_STEPS).
func current_step() -> String:
        return step


func is_finished() -> bool:
        return finished


## Обучение активно: подсказки показываются (не завершено и не пропущено).
func is_active() -> bool:
        return not finished


## Порядок шага для монотонного продвижения (finished — максимальный).
func _step_order(step_id: String) -> int:
        var idx := KNOWN_STEPS.find(step_id)
        return idx if idx >= 0 else 0


# ---------------------------------------------------------------- переходы

## Успешное использование генератора. Шаг generator завершает ТОЛЬКО
## использование workshop_box (по заданию этапа); использование pantry
## и события на других шагах ничего не меняют.
func notify_generator_used(generator_id: String) -> bool:
        if finished or step != STEP_GENERATOR:
                return false
        if generator_id != TUTORIAL_GENERATOR_ID:
                return false
        _advance_to(STEP_MERGE)
        return true


## Успешное слияние ЛЮБОЙ одинаковой пары (конкретный item_id не важен).
## Слияние, выполненное РАНЬШЕ подсказки (этап 7.1), засчитывается: на
## шаге generator обучение переводится сразу на order (слияние освоено,
## подсказка merge не требуется, workshop_box после этого ничего не
## меняет). На шаге merge — штатный переход на order. На шагах order и
## repair слияние ничего не меняет (повторные слияния не продвигают
## обучение к repair), после finished — тоже. Одно слияние — максимум
## один переход (state_changed один раз).
func notify_merge_completed() -> bool:
        if finished or _step_order(step) >= _step_order(STEP_ORDER):
                return false
        _advance_to(STEP_ORDER)
        return true


## Выполнение сюжетного заказа (любого). Заказ мог быть выполнен РАНЬШЕ
## подсказки (действия в другом порядке): событие монотонно продвигает
## шаг к repair (заказ не требует повторного выполнения). Повторные
## уведомления на шаге repair и позже ничего не меняют.
func notify_order_completed(order_id: String) -> bool:
        if finished or _step_order(step) >= _step_order(STEP_REPAIR):
                return false
        if not order_id.begins_with(STORY_ORDER_PREFIX):
                return false
        _advance_to(STEP_REPAIR)
        return true


## Фактическое выполнение ремонта. Обучение завершает ТОЛЬКО
## remove_boxes (по заданию этапа). Ремонт мог быть выполнен раньше
## подсказки: событие монотонно завершает обучение с любого активного
## шага. finished нельзя получить повторным событием и нельзя отменить.
func notify_repair_completed(repair_id: String) -> bool:
        if finished:
                return false
        if repair_id != TUTORIAL_REPAIR_ID:
                return false
        _advance_to(STEP_FINISHED)
        return true


## Кнопка «Пропустить»: немедленное завершение обучения. Не выполняет
## игровых действий (генератор, слияние, заказ, ремонт не трогаются) —
## меняет только состояние обучения. Повторный пропуск ничего не меняет.
func skip() -> bool:
        if finished:
                return false
        finished = true
        skipped = true
        step = STEP_FINISHED
        state_changed.emit()
        return true


## Внутренний переход вперёд с уведомлением (идемпотентность обеспечена
## проверками в notify_*: сюда попадаем только при фактическом изменении).
func _advance_to(next_step: String) -> void:
        step = next_step
        if next_step == STEP_FINISHED:
                finished = true
        state_changed.emit()


# ---------------------------------------------------------------- синхронизация

## Синхронизация с фактическим прогрессом профиля: учитывает действия,
## выполненные раньше подсказки (в любом порядке). Вызывается GameState
## при загрузке сохранения; никогда не откатывает шаг назад и не возвращает
## finished в активное состояние.
##
## Аргументы (фактическое состояние профиля):
##  - remove_boxes_done      — ремонт remove_boxes уже выполнен;
##  - any_story_order_done   — выполнен хотя бы один сюжетный заказ;
##  - merges_count           — сохранённая статистика слияний (GameStats);
##  - spawns_count           — сохранённая статистика использований
##                             генераторов.
## Возвращает true, если состояние изменилось (нужно уведомить UI).
func synchronize_with_progress(remove_boxes_done: bool, any_story_order_done: bool,
                merges_count: int, spawns_count: int) -> bool:
        if finished:
                # завершённое обучение не активируется игровыми событиями
                if step != STEP_FINISHED:
                        step = STEP_FINISHED
                        state_changed.emit()
                        return true
                return false
        # целевой шаг по фактическому прогрессу (монотонно вперёд)
        var target := STEP_GENERATOR
        if remove_boxes_done:
                target = STEP_FINISHED
        elif any_story_order_done:
                # заказ уже выполнялся: generator и order освоены
                # (заказ story_01 требует слияния — merge тоже освоен;
                #   если статистики слияний нет, подсказка merge всё равно
                #   неактуальна: шаг repair не блокирует игру)
                target = STEP_REPAIR
        elif merges_count > 0:
                # слияния уже были: generator и merge освоены
                target = STEP_ORDER
        elif spawns_count > 0:
                # генератор уже использовался (например, другим генератором):
                # подсказка workshop_box неактуальна, дальше — слияние
                target = STEP_MERGE
        if _step_order(target) > _step_order(step):
                _advance_to(target)
                return true
        return false


# ---------------------------------------------------------------- сериализация

## Блок tutorial: {finished, skipped, step}; legacy — только если не пуст.
func to_dict() -> Dictionary:
        var d := {
                "finished": finished,
                "skipped": skipped,
                "step": step,
        }
        if not legacy.is_empty():
                d["legacy"] = legacy.duplicate(true)
        return d


## Восстановление из блока tutorial. Некорректные данные обрабатываются
## безопасно, без падений:
##  - не-словарь — блок игнорируется (обучение нового профиля), false;
##  - неизвестный/повреждённый step — безопасное значение: finished
##    при finished=true, иначе generator (синхронизация с прогрессом
##    скорректирует шаг для профиля с существенным прогрессом);
##  - противоречивая комбинация finished=false + step=finished —
##    повреждённое состояние (этап 7.1): нормализуется в безопасный
##    активный шаг generator (НЕ считается завершённым), затем
##    синхронизация с фактическим прогрессом ставит актуальный шаг;
##    оригинальное значение сохраняется в legacy;
##  - skipped=true при finished=false — пропущенное обучение считается
##    завершённым (пропуск нельзя «отменить»);
##  - неизвестные поля блока уходят в legacy (не уничтожаются).
func apply_dict(data: Variant) -> bool:
        reset()
        var valid: bool = data is Dictionary
        if data is Dictionary:
                var d: Dictionary = data
                if d.get("legacy") is Dictionary:
                        var old_lg: Dictionary = d["legacy"]
                        for k in old_lg:
                                legacy[k] = old_lg[k]
                for k in d:
                        if String(k) != "finished" and String(k) != "skipped" \
                                        and String(k) != "step" and String(k) != "legacy":
                                legacy[k] = d[k]
                var fin: bool = d.get("finished") == true
                var skip_flag: bool = d.get("skipped") == true
                if skip_flag and not fin:
                        # пропуск без finished — повреждённые данные:
                        # пропущенное обучение считается завершённым
                        push_warning("TutorialService: skipped=true при finished=false — считается завершённым")
                        fin = true
                finished = fin
                skipped = skip_flag and fin
                var saved_step := str(d.get("step", ""))
                if saved_step == "" or not KNOWN_STEPS.has(saved_step):
                        if saved_step != "":
                                push_warning("TutorialService: неизвестный step '%s' — заменён безопасным значением" % saved_step)
                                # повреждённое значение шага не уничтожается:
                                # оригинал сохраняется в legacy-части блока
                                legacy["step"] = d.get("step")
                        step = STEP_FINISHED if finished else STEP_GENERATOR
                else:
                        step = saved_step
                # нормализация: завершённое обучение всегда в шаге finished
                if finished and step != STEP_FINISHED:
                        step = STEP_FINISHED
                # противоречивая комбинация (этап 7.1): «активное» обучение
                # на шаге finished — повреждённое состояние: оверлей был бы
                # скрыт, а обычные события его не продвигали. Нормализация в
                # безопасный активный шаг generator (НЕ автоматически
                # завершённое); синхронизация с фактическим прогрессом
                # (GameState при загрузке) поставит актуальный шаг.
                if not finished and step == STEP_FINISHED:
                        push_warning("TutorialService: finished=false при step=finished — повреждённая комбинация, нормализована в generator")
                        if not legacy.has("step"):
                                legacy["step"] = d.get("step")
                        step = STEP_GENERATOR
        else:
                push_warning("TutorialService: блок tutorial имеет неожиданный тип — обучение нового профиля")
        state_changed.emit()
        return valid
