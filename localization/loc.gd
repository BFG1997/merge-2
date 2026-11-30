class_name Loc
extends RefCounted
## Строки интерфейса. RU-словарь — рабочий источник строк первого и второго
## этапов. При подключении переводов (будущие этапы) те же ключи автоматически
## возьмутся из TranslationServer, без изменения кода UI.

const RU := {
        "app.name": "Уютная мастерская",
        "hud.level": "Ур. %d",
        "hud.xp": "Опыт %d",
        "hud.coins": "Монеты %d",
        "hud.stars": "★ %d",
        "hud.settings": "Меню",
        "order.reward": "Награда: %d монет, %d опыта",
        "order.reward_compact": "%d мон · %d оп",
        "order.found": "Найдено: %d/%d",
        "order.ready": "Всё найдено",
        "order.give": "Выдать",
        "order.done.story_01": "Первый заказ выполнен. Основа игры готова",
        "orders.all_done": "Первые заказы выполнены. Скоро — восстановление мастерской",
        "toast.order_done": "Заказ выполнен: +%d монет, +%d опыта",
        "toast.order_stars": " · +%d ★",
        "toast.order_missing": "Не хватает предметов для заказа",
        "toast.save_failed": "Не удалось сохранить игру",
        "toast.save_corrupted": "Сохранение повреждено, начата новая игра",
        "toast.save_unrecoverable": "Не удалось загрузить старый прогресс. Начата новая игра",
        "unlock.wood": "Открыты деревянные поделки",
        "unlock.baking": "Открыта выпечка",
        "gen.status.ready": "%s: %d/%d · готов",
        "gen.status.recharging": "%s: восстановление %d:%02d",
        "gen.status.recharging_short": "Генератор восстанавливается",
        "gen.status.full": "Поле заполнено — освободите клетку",
        "gen.no_available_items": "Генератор пока не может создавать предметы",
        "settings.title": "Меню",
        "settings.version": "Версия: %s",
        "settings.platform": "Платформа: %s",
        "settings.revision": "Сохранение: ревизия %d",
        "settings.reset": "Сбросить прогресс",
        "settings.reset_confirm": "Сбросить весь прогресс? Это действие нельзя отменить.",
        "settings.reset_yes": "Сбросить",
        "settings.reset_no": "Отмена",
}


static func t(key: String) -> String:
        var s := TranslationServer.translate(key)
        if s != key:
                return s
        return String(RU.get(key, key))
