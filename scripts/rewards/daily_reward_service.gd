class_name DailyRewardService
extends RefCounted
## Ежедневная награда (этап 8): семидневный цикл, одна награда за
## календарные сутки UTC, сохранение серии.
##
## Отдельный сервис-модель (аналогично TutorialService и InventoryService):
## не обращается к файлам сохранения, не начисляет монеты (EconomyService
## вызывается GameState) и не обращается к UI. GameState остаётся
## единственным владельцем состояния: UI не мутирует сервис напрямую,
## а вызывает высокоуровневый метод GameState.claim_daily_reward().
##
## Правила (задание этапа 8):
##  - сутки определяются как floor(unix_time / 86400) — календарные сутки
##    UTC, а НЕ «прошло 24 часа с предыдущего получения»;
##  - награда не выдаётся автоматически: запуск, загрузка профиля и
##    открытие экрана ничего не начисляют, только claim();
##  - получение «вчера по UTC» продолжает серию; пропуск одного или
##    нескольких дней начинает серию заново с day 1;
##  - после day 7 цикл повторяется: reward_day = ((streak - 1) % 7) + 1,
##    где streak — общее число последовательных дней; total_claims при
##    завершении цикла НЕ сбрасывается;
##  - повторный claim в тот же UTC-день неуспешен и ничего не меняет;
##  - now_unix <= 0 — invalid_time (награда недоступна, состояние цело);
##  - last_claim_day == текущий день — already_claimed;
##  - last_claim_day > текущего дня — clock_rollback: награда не выдаётся,
##    серия НЕ сбрасывается, остальная игра не блокируется; когда
##    сохранённый «будущий» день наступает, получение этого дня
##    распознаётся как already_claimed, следующий день продолжает серию.
##
## Суммы одного цикла: 50, 75, 100, 150, 200, 250, 400 (итого 1225).
##
## Сериализация (блок daily_rewards схемы 7):
##   { "last_claim_unix": float, "last_claim_day": int, "streak": int,
##     "total_claims": int }
## last_claim_day = -1 — получений ещё не было. Поле "legacy" добавляется
## только при наличии неизвестных данных; неизвестные поля старого блока
## не уничтожаются. Некорректные значения нормализуются безопасно
## (без падений): отрицательные счётчики, некорректный day, отрицательный
## unix; рассогласованные значения не позволяют получить две награды
## за один календарный день.
##
## Согласование timestamp/day (этап 8.1): если last_claim_unix > 0,
## день пересчитывается из timestamp (derived_day = floor(unix / 86400))
## и сверяется с сохранённым last_claim_day. Более раннее из двух
## свидетельств не может отменить более позднее свидетельство уже
## полученной награды: при противоречии используется консервативный
## максимум max(saved_day, derived_day). Так «timestamp сегодня +
## день вчера» распознаётся как already_claimed, а «timestamp из
## будущего + день вчера» — как clock_rollback (stale day index больше
## не позволяет обойти проверку отката часов).

signal state_changed

## Длина цикла (дней).
const CYCLE_DAYS := 7
## Секунды в сутках: индекс суток UTC = floor(unix / SECONDS_PER_DAY).
const SECONDS_PER_DAY := 86400
## Суммы наград дня 1..7 (индекс = день - 1).
const REWARDS: Array[int] = [50, 75, 100, 150, 200, 250, 400]
## Сумма одного полного цикла (контрольный тест этапа 8).
const CYCLE_TOTAL := 1225

## Возможные reason preview/claim.
const REASON_AVAILABLE := "available"
const REASON_ALREADY_CLAIMED := "already_claimed"
const REASON_CLOCK_ROLLBACK := "clock_rollback"
const REASON_INVALID_TIME := "invalid_time"

## Фактическое время последнего успешного получения (unix; 0 — не было).
var last_claim_unix := 0.0
## Целочисленный индекс суток UTC последнего получения (-1 — не было).
var last_claim_day := -1
## Текущая последовательная серия дней.
var streak := 0
## Количество успешных получений за всё время (никогда не сбрасывается).
var total_claims := 0
## Неизвестные поля старого блока daily_rewards: переносятся в сохранения
## без изменений (аналогично legacy у tutorial/inventory/room).
var legacy: Dictionary = {}


func _init() -> void:
        reset()


## Новый профиль / сброс прогресса.
func reset() -> void:
        last_claim_unix = 0.0
        last_claim_day = -1
        streak = 0
        total_claims = 0
        legacy.clear()
        state_changed.emit()


# ---------------------------------------------------------------- награды

## Сумма награды дня цикла (1..7). Некорректный день — 0 (без падения).
func get_reward_for_day(day_number: int) -> int:
        if day_number < 1 or day_number > CYCLE_DAYS:
                return 0
        return REWARDS[day_number - 1]


## Номер дня цикла для серии next_streak (общее число последовательных
## дней после получения): ((streak - 1) % 7) + 1. После day 7 цикл
## повторяется с первого.
static func reward_day_for_streak(next_streak: int) -> int:
        var s := maxi(next_streak, 1)
        return ((s - 1) % CYCLE_DAYS) + 1


## Индекс календарных суток UTC для момента now_unix.
static func day_index(now_unix: float) -> int:
        return int(floor(now_unix / float(SECONDS_PER_DAY)))


## Секунды до начала следующего UTC-дня. Результат никогда не отрицателен
## (для UI): остаток суток <= 0 означает «уже следующий день» — 0 секунд.
func seconds_until_next_day(now_unix: float) -> int:
        if now_unix <= 0.0:
                return 0
        var day := day_index(now_unix)
        var remaining := float((day + 1) * SECONDS_PER_DAY) - now_unix
        return maxi(int(ceil(remaining)), 0)


# ---------------------------------------------------------------- предпросмотр

## Полная информация для UI. Не меняет состояние и ничего не начисляет
## (многократный вызов безопасен).
func preview(now_unix: float) -> Dictionary:
        var ok_time := now_unix > 0.0
        var now_day := day_index(now_unix) if ok_time else -1
        var result := {
                "ok": ok_time,
                "available": false,
                "reason": REASON_AVAILABLE,
                "current_day": 1,
                "reward_coins": get_reward_for_day(1),
                "streak": streak,
                "next_streak": streak,
                "seconds_until_next_day": seconds_until_next_day(now_unix),
        }
        if not ok_time:
                result["reason"] = REASON_INVALID_TIME
                return result
        var same_day: bool = last_claim_day == now_day
        var future_day: bool = last_claim_day > now_day
        if future_day:
                # откат часов: награду не выдаём, серию не сбрасываем
                result["reason"] = REASON_CLOCK_ROLLBACK
                # current_day — день последнего сохранённого получения
                result["current_day"] = reward_day_for_streak(maxi(streak, 1))
                result["reward_coins"] = get_reward_for_day(int(result["current_day"]))
                result["next_streak"] = streak
                return result
        if same_day:
                # сегодня уже получено: показываем, что именно получено
                result["reason"] = REASON_ALREADY_CLAIMED
                result["current_day"] = reward_day_for_streak(maxi(streak, 1))
                result["reward_coins"] = get_reward_for_day(int(result["current_day"]))
                result["next_streak"] = streak
                return result
        # доступно: вычисляем день следующего получения
        var next_streak := 1
        if last_claim_day == now_day - 1:
                # получение «вчера по UTC» — серия продолжается
                next_streak = streak + 1
        result["reason"] = REASON_AVAILABLE
        result["available"] = true
        result["current_day"] = reward_day_for_streak(next_streak)
        result["reward_coins"] = get_reward_for_day(int(result["current_day"]))
        result["next_streak"] = next_streak
        return result


## Можно ли получить награду прямо сейчас.
func can_claim(now_unix: float) -> bool:
        return bool(preview(now_unix).get("available", false))


# ---------------------------------------------------------------- получение

## Получение награды. Атомарно: при недоступности состояние не меняется
## (возвращается неуспешный результат); при успехе состояние меняется
## ровно один раз, счётчики увеличиваются корректно. Повторный claim в
## тот же UTC-день неуспешен. Монеты НЕ начисляются здесь — вызов
## EconomyService выполняет GameState по успешному результату.
func claim(now_unix: float) -> Dictionary:
        var p := preview(now_unix)
        if not bool(p.get("available", false)):
                return {
                        "ok": false,
                        "reason": String(p.get("reason", REASON_INVALID_TIME)),
                        "day": int(p.get("current_day", 1)),
                        "reward_coins": 0,
                        "streak": streak,
                        "total_claims": total_claims,
                        "last_claim_unix": last_claim_unix,
                        "last_claim_day": last_claim_day,
                }
        # успешное получение: ровно одна мутация состояния
        var now_day := day_index(now_unix)
        var next_streak := int(p.get("next_streak", 1))
        var day_num := int(p.get("current_day", reward_day_for_streak(next_streak)))
        var coins := get_reward_for_day(day_num)
        last_claim_unix = now_unix
        last_claim_day = now_day
        streak = next_streak
        total_claims += 1
        state_changed.emit()
        return {
                "ok": true,
                "reason": REASON_AVAILABLE,
                "day": day_num,
                "reward_coins": coins,
                "streak": streak,
                "next_streak": streak,
                "total_claims": total_claims,
                "last_claim_unix": last_claim_unix,
                "last_claim_day": last_claim_day,
                "seconds_until_next_day": seconds_until_next_day(now_unix),
        }


# ---------------------------------------------------------------- сериализация

## Блок daily_rewards схемы 7: {last_claim_unix, last_claim_day, streak,
## total_claims}; legacy — только если не пуст.
func to_dict() -> Dictionary:
        var d := {
                "last_claim_unix": last_claim_unix,
                "last_claim_day": last_claim_day,
                "streak": streak,
                "total_claims": total_claims,
        }
        if not legacy.is_empty():
                d["legacy"] = legacy.duplicate(true)
        return d


## Восстановление из блока daily_rewards. Некорректные данные
## обрабатываются безопасно, без падений:
##  - не-словарь — блок игнорируется (получений нет), false;
##  - отсутствующий/пустой блок — отсутствие получений;
##  - отрицательный last_claim_unix — нормализуется в 0;
##  - некорректный last_claim_day (не-число или меньше -1) — безопасное
##    значение: при известном unix пересчитывается из unix, иначе -1;
##  - unix > 0 при last_claim_day == -1 (рассогласование) — день
##    восстанавливается из unix (две награды за один день невозможны);
##  - ПРОТИВОРЕЧИЕ unix/day (этап 8.1): если unix > 0 и сохранённый
##    day >= 0 не совпадает с derived_day = floor(unix / 86400),
##    используется более поздний из двух дней (max) — более раннее
##    значение не отменяет свидетельства уже полученной награды.
##    «timestamp сегодня + день вчера» -> already_claimed; «timestamp
##    послезавтра + день вчера» -> clock_rollback; «timestamp вчера +
##    день завтра» -> сохраняется день завтра (clock_rollback);
##    «timestamp вчера + день сегодня» -> already_claimed;
##    согласованные значения не меняются (идемпотентность);
##  - отрицательные streak/total_claims — нормализуются в 0; при наличии
##    фактического получения (day >= 0) счётчики не остаются нулевыми:
##    серия и количество получений минимум 1 (согласовано с миграцией);
##  - сериализация после apply_dict не увеличивает streak/total_claims
##    сама по себе (нормализация идемпотентна);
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
                        if String(k) != "last_claim_unix" and String(k) != "last_claim_day" \
                                        and String(k) != "streak" and String(k) != "total_claims" \
                                        and String(k) != "legacy":
                                legacy[k] = d[k]
                # время последнего получения
                var uv: Variant = d.get("last_claim_unix", 0.0)
                if uv is float or uv is int:
                        last_claim_unix = maxf(float(uv), 0.0)
                else:
                        last_claim_unix = 0.0
                # индекс суток последнего получения
                var dv: Variant = d.get("last_claim_day", -1)
                if dv is float or dv is int:
                        var day := int(dv)
                        if day >= -1:
                                last_claim_day = day
                        else:
                                push_warning("DailyRewardService: last_claim_day=%d — нормализован" % day)
                                last_claim_day = day_index(last_claim_unix) if last_claim_unix > 0.0 else -1
                else:
                        push_warning("DailyRewardService: некорректный last_claim_day — пересчитан из unix")
                        last_claim_day = day_index(last_claim_unix) if last_claim_unix > 0.0 else -1
                # согласование timestamp/day (этап 8.1): derived_day —
                # независимое свидетельство о сутках последнего получения.
                # Правило: более раннее из двух значений не отменяет
                # более позднего свидетельства уже полученной награды —
                # используется консервативный максимум. Нормализация
                # ничего не начисляет и не трогает счётчики: меняется
                # только last_claim_day (и только при противоречии).
                if last_claim_unix > 0.0:
                        var derived_day := day_index(last_claim_unix)
                        if last_claim_day == -1:
                                # сохранённый день неизвестен — день
                                # восстанавливается из timestamp
                                push_warning("DailyRewardService: unix > 0 при last_claim_day=-1 — день восстановлен из unix")
                                last_claim_day = derived_day
                        elif derived_day != last_claim_day:
                                # противоречие: берём более поздний день
                                push_warning("DailyRewardService: противоречие last_claim_day=%d и unix-суток=%d — использован более поздний %d" % [last_claim_day, derived_day, maxi(last_claim_day, derived_day)])
                                last_claim_day = maxi(last_claim_day, derived_day)
                # timestamp == 0 при сохранённом day >= 0: существующее
                # безопасное поведение — день остаётся как сохранён
                # счётчики (не отрицательные; при фактическом получении не нулевые)
                var sv: Variant = d.get("streak", 0)
                streak = maxi(int(sv), 0) if sv is float or sv is int else 0
                var tv: Variant = d.get("total_claims", 0)
                total_claims = maxi(int(tv), 0) if tv is float or tv is int else 0
                if last_claim_day >= 0:
                        # получение было: счётчики обязаны это отражать (иначе
                        # рассогласованное состояние раздуло бы серию позже)
                        if streak < 1:
                                push_warning("DailyRewardService: streak=0 при фактическом получении — нормализован в 1")
                                streak = 1
                        if total_claims < 1:
                                push_warning("DailyRewardService: total_claims=0 при фактическом получении — нормализован в 1")
                                total_claims = 1
        else:
                push_warning("DailyRewardService: блок daily_rewards имеет неожиданный тип — получений нет")
        state_changed.emit()
        return valid
