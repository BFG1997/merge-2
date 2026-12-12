# Отчёт интеграции графики — «Уютная мастерская»

> Актуальное продолжение с новыми исходниками и исправлениями: `graphics_integration_work2_report.md`.

Дата: 2026-12-12. Godot: **4.7.2 stable** (`ed1daf0bf`). Проект: `project.godot`, версия приложения 0.12.0.

## Итог

Интегрированы 24 предмета, `workshop_box`, три состояния `pantry`, 16 отдельных UI-иконок, 14 слоёв комнаты и 15 файлов декора. Всего создано **73 игровых PNG**. Исходники в `Images` не удалялись и не перезаписывались. Перед заменой создана копия `backups/assets_before_graphics_20261212`; резервная копия не входит в ZIP и production-экспорт.

**Работа завершена частично только в части иконки приложения:** принятого `Gemini_Generated_Image_nz0qmxnz0qmxnz0q(1).jpeg` нет ни в `Images`, ни в `images.rar`. Поэтому старая launcher-заглушка сохранена, а имеющийся другой вариант не использован. Остальные игровые слои и ресурсы подключены и визуально проверены.

Игровой баланс, merge-логика, заказы, генераторы, ремонты, сохранения, реклама и облачные сервисы не менялись. `SCHEMA_VERSION = 8`, `SaveService.SCHEMA_VERSION_MAX = 8`. Тесты не редактировались.

## Фактические пути и подключение

- Предметы: `res://assets/items/<chain>/<item_id>.png` — пути взяты из 24 `.tres`.
- Генераторы: `res://assets/generators/`. Для `workshop_box` предусмотрен существующий fallback на обычную текстуру: отдельные `workshop_box_ready.png` и `workshop_box_empty.png` не выдумывались.
- Комната: `res://assets/room/%s.png`; декор: `res://assets/room/decor/%s.png`.
- UI: `res://assets/ui/icons/`. Иконки назначены в HUD, нижней навигации, заказах, ремонте, декоре, инвентаре, daily, настройках и облачном пункте меню. `icon_back` и `icon_close` разнесены корректно; монета, звезда и опыт стоят в своих счётчиках.
- Нижняя навигация содержит четыре кнопки: «Поле», «Мастерская», «Инвентарь», «Награда». Поле 6×8 содержит 48 клеток. На экране мастерской нет дополнительного блока заказов.
- Целые скриншоты и UI-kit как игровые текстуры не подключались. Панели и кнопки сохранены на Godot `StyleBox`/`Theme`; запечённого текста из макетов нет.
- `Images/.gdignore` добавлен. Во всех четырёх пресетах `exclude_filter="Images/*,backups/*,graphics_verification/*"`.

## Техническая проверка созданных PNG

Файлов: **73**; ошибок размера/режима/alpha: **0**. Предметы и генераторы — 1024×1024 RGBA, UI — 256×256 RGBA, комната и декор — 1440×1440 RGBA. Все слои, кроме `base`, имеют прозрачные области; alpha `base` = (255, 255). Видимый размер иконок — около 215 px по большей стороне; предметы занимают около 86% канвы.

| Игровой файл | Содержимое | Размер | Режим / alpha |
|---|---|---:|---|
| `assets/items/packing/packing_01.png` | Обрывок крафт-бумаги | 1024×1024 | RGBA, [0, 255] |
| `assets/items/packing/packing_02.png` | Лист крафт-бумаги | 1024×1024 | RGBA, [0, 255] |
| `assets/items/packing/packing_03.png` | Рулон бумаги | 1024×1024 | RGBA, [0, 255] |
| `assets/items/packing/packing_04.png` | Подарочная коробка | 1024×1024 | RGBA, [0, 255] |
| `assets/items/packing/packing_05.png` | Упакованный подарок | 1024×1024 | RGBA, [0, 255] |
| `assets/items/packing/packing_06.png` | Подарочный набор | 1024×1024 | RGBA, [0, 255] |
| `assets/items/wood/wood_01.png` | Деревянная заготовка | 1024×1024 | RGBA, [0, 255] |
| `assets/items/wood/wood_02.png` | Набор деталей | 1024×1024 | RGBA, [0, 255] |
| `assets/items/wood/wood_03.png` | Детали домика | 1024×1024 | RGBA, [0, 255] |
| `assets/items/wood/wood_04.png` | Деревянный домик | 1024×1024 | RGBA, [0, 255] |
| `assets/items/wood/wood_05.png` | Резной домик | 1024×1024 | RGBA, [0, 255] |
| `assets/items/wood/wood_06.png` | Светящийся домик | 1024×1024 | RGBA, [0, 255] |
| `assets/items/sewing/sewing_01.png` | Лоскут | 1024×1024 | RGBA, [0, 255] |
| `assets/items/sewing/sewing_02.png` | Набор лоскутов | 1024×1024 | RGBA, [0, 255] |
| `assets/items/sewing/sewing_03.png` | Лоскутная заготовка | 1024×1024 | RGBA, [0, 255] |
| `assets/items/sewing/sewing_04.png` | Заготовка игрушки | 1024×1024 | RGBA, [0, 255] |
| `assets/items/sewing/sewing_05.png` | Мягкий зайчик | 1024×1024 | RGBA, [0, 255] |
| `assets/items/sewing/sewing_06.png` | Дизайнерский зайчик | 1024×1024 | RGBA, [0, 255] |
| `assets/items/baking/baking_01.png` | Пакет ингредиентов | 1024×1024 | RGBA, [0, 255] |
| `assets/items/baking/baking_02.png` | Миска теста | 1024×1024 | RGBA, [0, 255] |
| `assets/items/baking/baking_03.png` | Домашнее печенье | 1024×1024 | RGBA, [0, 255] |
| `assets/items/baking/baking_04.png` | Тарелка печенья | 1024×1024 | RGBA, [0, 255] |
| `assets/items/baking/baking_05.png` | Коробка печенья | 1024×1024 | RGBA, [0, 255] |
| `assets/items/baking/baking_06.png` | Праздничный набор | 1024×1024 | RGBA, [0, 255] |
| `assets/generators/workshop_box.png` | Закреплённый ящик мастерской | 1024×1024 | RGBA, [0, 255] |
| `assets/generators/pantry.png` | Кладовая, обычное состояние | 1024×1024 | RGBA, [0, 255] |
| `assets/generators/pantry_ready.png` | Кладовая, готовое/полное состояние | 1024×1024 | RGBA, [0, 255] |
| `assets/generators/pantry_empty.png` | Кладовая, пустое состояние | 1024×1024 | RGBA, [0, 255] |
| `assets/room/base.png` | Базовая архитектура комнаты | 1440×1440 | RGBA, [255, 255] |
| `assets/room/boxes.png` | Три группы коробок | 1440×1440 | RGBA, [0, 255] |
| `assets/room/floor_damaged.png` | Повреждённый деревянный пол | 1440×1440 | RGBA, [0, 255] |
| `assets/room/floor_clean.png` | Чистый деревянный пол | 1440×1440 | RGBA, [0, 255] |
| `assets/room/walls_damaged.png` | Повреждённые стены | 1440×1440 | RGBA, [0, 255] |
| `assets/room/walls_repaired.png` | Отремонтированные стены | 1440×1440 | RGBA, [0, 255] |
| `assets/room/window_damaged.png` | Повреждённое окно | 1440×1440 | RGBA, [0, 255] |
| `assets/room/window_repaired.png` | Отремонтированное окно | 1440×1440 | RGBA, [0, 255] |
| `assets/room/table.png` | Рабочий стол | 1440×1440 | RGBA, [0, 255] |
| `assets/room/shelf.png` | Две настенные полки | 1440×1440 | RGBA, [0, 255] |
| `assets/room/chair.png` | Стул | 1440×1440 | RGBA, [0, 255] |
| `assets/room/lamp.png` | Потолочная лампа | 1440×1440 | RGBA, [0, 255] |
| `assets/room/plant.png` | Растение в горшке | 1440×1440 | RGBA, [0, 255] |
| `assets/room/finishing.png` | Банки, книги и мелкие предметы на полках и столе | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/curtains_craft.png` | Шторы, Craft/Крафт | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/curtains_sage.png` | Шторы, Sage/Шалфей | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/curtains_terracotta.png` | Шторы, Terracotta/Терракота | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/lamp_craft.png` | Абажур, Craft/Крафт | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/lamp_sage.png` | Абажур, Sage/Шалфей | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/lamp_terracotta.png` | Абажур, Terracotta/Терракота | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/rug_craft.png` | Ковёр, Craft/Крафт | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/rug_sage.png` | Ковёр, Sage/Шалфей | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/rug_terracotta.png` | Ковёр, Terracotta/Терракота | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/tabletop_craft.png` | Декор столешницы, Craft/Крафт | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/tabletop_sage.png` | Декор столешницы, Sage/Шалфей | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/tabletop_terracotta.png` | Декор столешницы, Terracotta/Терракота | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/wall_art_craft.png` | Картина, Craft/Крафт | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/wall_art_sage.png` | Картина, Sage/Шалфей | 1440×1440 | RGBA, [0, 255] |
| `assets/room/decor/wall_art_terracotta.png` | Картина, Terracotta/Терракота | 1440×1440 | RGBA, [0, 255] |
| `assets/ui/icons/icon_back.png` | Назад | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_board.png` | Поле | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_close.png` | Закрыть | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_cloud_save.png` | Облачное сохранение | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_coin.png` | Монета | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_confirmed.png` | Подтверждено | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_daily.png` | Ежедневная награда | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_decor.png` | Декор | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_experience.png` | Опыт | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_inventory.png` | Инвентарь | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_orders.png` | Заказы | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_repair.png` | Ремонт | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_rewarded.png` | Rewarded-награда | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_settings.png` | Настройки | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_star.png` | Звезда | 256×256 | RGBA, [0, 255] |
| `assets/ui/icons/icon_workshop.png` | Мастерская | 256×256 | RGBA, [0, 255] |

## Аудит каждого исходного файла `Images`

Размер и формат определены декодированием, а не по расширению. Категории относятся к исходнику; производные всегда записывались отдельно.

| Исходник | Размер / формат / alpha | Визуальное содержимое | Категория | Игровой результат |
|---|---|---|---|---|
| `Gemini_Generated_Image_134wt2134wt2134w.png` | 2048×2048 / PNG / RGBA | Обрывок крафт-бумаги | подключён | assets/items/packing/packing_01.png |
| `Gemini_Generated_Image_19vqq119vqq119vq(1).jpeg` | 2048×2048 / JPEG / без alpha | Абажур, Terracotta/Терракота | подключён | assets/room/decor/lamp_terracotta.png |
| `Gemini_Generated_Image_19vqq119vqq119vq(2).jpeg` | 2048×2048 / JPEG / без alpha | Абажур, Craft/Крафт | подключён | assets/room/decor/lamp_craft.png |
| `Gemini_Generated_Image_19vqq119vqq119vq.jpeg` | 2048×2048 / JPEG / без alpha | Абажур, Sage/Шалфей | подключён | assets/room/decor/lamp_sage.png |
| `Gemini_Generated_Image_19wesn19wesn19we.png` | 2048×2048 / PNG / RGBA | Альтернативное повреждённое окно на прозрачном фоне | не использован — выбрано окно серии fyrfd8 с более подходящей геометрией | — |
| `Gemini_Generated_Image_2qd1mt2qd1mt2qd1.jpeg` | 2048×2048 / JPEG / без alpha | Поле; Мастерская; Инвентарь; Заказы; Ежедневная награда; Настройки; Монета; Звезда; Опыт; Ремонт; Декор; Rewarded-награда; Облачное сохранение; Назад; Закрыть; Подтверждено | использован после нарезки | assets/ui/icons/icon_board.png; assets/ui/icons/icon_workshop.png; assets/ui/icons/icon_inventory.png; assets/ui/icons/icon_orders.png; assets/ui/icons/icon_daily.png; assets/ui/icons/icon_settings.png; assets/ui/icons/icon_coin.png; assets/ui/icons/icon_star.png; assets/ui/icons/icon_experience.png; assets/ui/icons/icon_repair.png; assets/ui/icons/icon_decor.png; assets/ui/icons/icon_rewarded.png; assets/ui/icons/icon_cloud_save.png; assets/ui/icons/icon_back.png; assets/ui/icons/icon_close.png; assets/ui/icons/icon_confirmed.png |
| `Gemini_Generated_Image_4gnzkh4gnzkh4gnz.jpeg` | 1530×2720 / JPEG / без alpha | Компоновочный референс экрана мастерской | оставлен как референс | — |
| `Gemini_Generated_Image_5juhjy5juhjy5juh(1).jpeg` | 1530×2720 / JPEG / без alpha | Макет главного экрана с неверной сеткой/навигацией | отклонённый вариант | — |
| `Gemini_Generated_Image_5juhjy5juhjy5juh.jpeg` | 1530×2720 / JPEG / без alpha | Макет главного экрана с неверной сеткой/навигацией | дубликат | — |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(1).png` | 2400×900 / PNG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(2).png` | 2048×2048 / PNG / RGBA | Лоскут | подключён | assets/items/sewing/sewing_01.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(3).png` | 2048×2048 / PNG / RGBA | Набор лоскутов | подключён | assets/items/sewing/sewing_02.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(4).png` | 2048×2048 / PNG / RGBA | Лоскутная заготовка | подключён | assets/items/sewing/sewing_03.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(5).png` | 2048×2048 / PNG / RGBA | Заготовка игрушки | подключён | assets/items/sewing/sewing_04.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(6).png` | 2048×2048 / PNG / RGBA | Мягкий зайчик | подключён | assets/items/sewing/sewing_05.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(7).png` | 2048×2048 / PNG / RGBA | Дизайнерский зайчик | подключён | assets/items/sewing/sewing_06.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03(8).png` | 2048×2048 / PNG / RGBA | Закреплённый ящик мастерской | подключён | assets/generators/workshop_box.png |
| `Gemini_Generated_Image_cm03m3cm03m3cm03.png` | 2400×900 / PNG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_exdu04exdu04exdu(1).jpeg` | 2048×2048 / JPEG / без alpha | Отклонённый абажур, вариант (1) | отклонённый вариант | — |
| `Gemini_Generated_Image_exdu04exdu04exdu(2).jpeg` | 2048×2048 / JPEG / без alpha | Отклонённый абажур, вариант (2) | отклонённый вариант | — |
| `Gemini_Generated_Image_exdu04exdu04exdu.jpeg` | 2048×2048 / JPEG / без alpha | Отклонённый абажур, вариант базовый | отклонённый вариант | — |
| `Gemini_Generated_Image_ffrcmoffrcmoffrc(1).jpeg` | 2048×2048 / JPEG / без alpha | Ковёр, Terracotta/Терракота | подключён | assets/room/decor/rug_terracotta.png |
| `Gemini_Generated_Image_ffrcmoffrcmoffrc(2).jpeg` | 2048×2048 / JPEG / без alpha | Ковёр, Craft/Крафт | подключён | assets/room/decor/rug_craft.png |
| `Gemini_Generated_Image_ffrcmoffrcmoffrc.jpeg` | 2048×2048 / JPEG / без alpha | Ковёр, Sage/Шалфей | подключён | assets/room/decor/rug_sage.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(1).jpeg` | 2048×2048 / JPEG / без alpha | Отдельный base_reference | оставлен как референс | — |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(1).png` | 2048×2048 / PNG / RGBA | Чистый деревянный пол | подключён | assets/room/floor_clean.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(2).jpeg` | 2048×2048 / JPEG / без alpha | Отдельный boxes_reference | оставлен как референс | — |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(2).png` | 2048×2048 / PNG / RGBA | Повреждённые стены | подключён | assets/room/walls_damaged.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(3).png` | 2048×2048 / PNG / RGBA | Отремонтированные стены | подключён | assets/room/walls_repaired.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(4).png` | 2048×2048 / PNG / RGBA | Повреждённое окно | подключён | assets/room/window_damaged.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(5).png` | 2048×2048 / PNG / RGBA | Отремонтированное окно | подключён | assets/room/window_repaired.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf(6).png` | 2048×2048 / PNG / RGBA | Рабочий стол | подключён | assets/room/table.png |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf.jpeg` | 2048×2048 / JPEG / без alpha | Собранная отремонтированная комната, референс | оставлен как референс | — |
| `Gemini_Generated_Image_fyrfd8fyrfd8fyrf.png` | 2048×2048 / PNG / RGBA | Повреждённый деревянный пол | подключён | assets/room/floor_damaged.png |
| `Gemini_Generated_Image_g896agg896agg896(1).jpeg` | 2048×2048 / JPEG / без alpha | Картина, Terracotta/Терракота | подключён | assets/room/decor/wall_art_terracotta.png |
| `Gemini_Generated_Image_g896agg896agg896(2).jpeg` | 2048×2048 / JPEG / без alpha | Картина, Craft/Крафт | подключён | assets/room/decor/wall_art_craft.png |
| `Gemini_Generated_Image_g896agg896agg896.jpeg` | 2048×2048 / JPEG / без alpha | Картина, Sage/Шалфей | подключён | assets/room/decor/wall_art_sage.png |
| `Gemini_Generated_Image_ix7urix7urix7uri(1).png` | 2048×2048 / PNG / RGBA | Кладовая, готовое/полное состояние | подключён | assets/generators/pantry_ready.png |
| `Gemini_Generated_Image_ix7urix7urix7uri(2).png` | 2048×2048 / PNG / RGBA | Кладовая, обычное состояние | подключён | assets/generators/pantry.png |
| `Gemini_Generated_Image_ix7urix7urix7uri(3).png` | 2048×2048 / PNG / RGBA | Праздничный набор | подключён | assets/items/baking/baking_06.png |
| `Gemini_Generated_Image_ix7urix7urix7uri(4).png` | 2048×2048 / PNG / RGBA | Коробка печенья | подключён | assets/items/baking/baking_05.png |
| `Gemini_Generated_Image_ix7urix7urix7uri(5).png` | 2048×2048 / PNG / RGBA | Тарелка печенья | подключён | assets/items/baking/baking_04.png |
| `Gemini_Generated_Image_ix7urix7urix7uri(6).png` | 2048×2048 / PNG / RGBA | Домашнее печенье | подключён | assets/items/baking/baking_03.png |
| `Gemini_Generated_Image_ix7urix7urix7uri.jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_ix7urix7urix7uri.png` | 2048×2048 / PNG / RGBA | Кладовая, пустое состояние | подключён | assets/generators/pantry_empty.png |
| `Gemini_Generated_Image_j1f13bj1f13bj1f1(1) — копия.jpeg` | 2048×2048 / JPEG / без alpha | Отдельный boxes_reference, копия | дубликат | — |
| `Gemini_Generated_Image_j1f13bj1f13bj1f1(1).jpeg` | 2048×2048 / JPEG / без alpha | Отдельный boxes_reference | дубликат | — |
| `Gemini_Generated_Image_j1f13bj1f13bj1f1.jpeg` | 2048×2048 / JPEG / без alpha | Базовая архитектура комнаты | подключён | assets/room/base.png |
| `Gemini_Generated_Image_nk5cjtnk5cjtnk5c.jpeg` | 2048×2048 / JPEG / без alpha | UI-kit: рамки, панели, кнопки и карточки | оставлен как референс | — |
| `Gemini_Generated_Image_nz0qmxnz0qmxnz0q.jpeg` | 2048×2048 / JPEG / без alpha | Домик и катушка; не является указанным финальным файлом (1).jpeg | не использован — отсутствует принятый файл (1).jpeg; этот вариант не разрешён | — |
| `Gemini_Generated_Image_ob764xob764xob76.jpeg` | 1530×2720 / JPEG / без alpha | Компоновочный референс главного экрана | оставлен как референс | — |
| `Gemini_Generated_Image_olxw4uolxw4uolxw(1).png` | 2048×2048 / PNG / RGBA | Пакет ингредиентов | подключён | assets/items/baking/baking_01.png |
| `Gemini_Generated_Image_olxw4uolxw4uolxw.png` | 2048×2048 / PNG / RGBA | Миска теста | подключён | assets/items/baking/baking_02.png |
| `Gemini_Generated_Image_prskpyprskpyprsk(1).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс состояния комнаты (1) | оставлен как референс | — |
| `Gemini_Generated_Image_prskpyprskpyprsk(1).png` | 2048×2048 / PNG / RGBA | Растение в горшке | подключён | assets/room/plant.png |
| `Gemini_Generated_Image_prskpyprskpyprsk(2).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс состояния комнаты (2) | дубликат | — |
| `Gemini_Generated_Image_prskpyprskpyprsk(2).png` | 2048×2048 / PNG / RGBA | Две настенные полки | подключён | assets/room/shelf.png |
| `Gemini_Generated_Image_prskpyprskpyprsk(3).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс состояния комнаты (3) | оставлен как референс | — |
| `Gemini_Generated_Image_prskpyprskpyprsk(3).png` | 2048×2048 / PNG / RGBA | Стул | подключён | assets/room/chair.png |
| `Gemini_Generated_Image_prskpyprskpyprsk(4).png` | 2048×2048 / PNG / RGBA | Потолочная лампа | подключён | assets/room/lamp.png |
| `Gemini_Generated_Image_prskpyprskpyprsk(5).png` | 2048×2048 / PNG / RGBA | Запасной художественный вариант | дубликат | — |
| `Gemini_Generated_Image_prskpyprskpyprsk(6).png` | 2048×2048 / PNG / RGBA | Банки, книги и мелкие предметы на полках и столе | использован после нарезки | assets/room/finishing.png |
| `Gemini_Generated_Image_prskpyprskpyprsk.jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс состояния комнаты базовый | дубликат | — |
| `Gemini_Generated_Image_prskpyprskpyprsk.png` | 2048×2048 / PNG / RGBA | Запасной художественный вариант | дубликат | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry(1).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: повреждённое окно | оставлен как референс | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry(2).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: стол | оставлен как референс | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry(3).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: финальное оформление | оставлен как референс | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry(4).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: исходная комната | оставлен как референс | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry(5).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: отремонтированная комната | оставлен как референс | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry(6).jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: финальная комната | оставлен как референс | — |
| `Gemini_Generated_Image_t1ryx4t1ryx4t1ry.jpeg` | 2048×2048 / JPEG / без alpha | Художественный референс: отремонтированное окно | оставлен как референс | — |
| `Gemini_Generated_Image_t4sf30t4sf30t4sf(1).jpeg` | 2048×2048 / JPEG / без alpha | Декор столешницы, Terracotta/Терракота | подключён | assets/room/decor/tabletop_terracotta.png |
| `Gemini_Generated_Image_t4sf30t4sf30t4sf(2).jpeg` | 2048×2048 / JPEG / без alpha | Декор столешницы, Craft/Крафт | подключён | assets/room/decor/tabletop_craft.png |
| `Gemini_Generated_Image_t4sf30t4sf30t4sf.jpeg` | 2048×2048 / JPEG / без alpha | Декор столешницы, Sage/Шалфей | подключён | assets/room/decor/tabletop_sage.png |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(1).jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(1).png` | 2048×2048 / PNG / RGBA | Рулон бумаги | подключён | assets/items/packing/packing_03.png |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(2).jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(2).png` | 2048×2048 / PNG / RGBA | Подарочная коробка | подключён | assets/items/packing/packing_04.png |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(3).jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | дубликат | — |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(3).png` | 2048×2048 / PNG / RGBA | Подарочный набор | подключён | assets/items/packing/packing_06.png |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(4).jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_u94a4ku94a4ku94a(4).png` | 2048×2048 / PNG / RGBA | Упакованный подарок | подключён | assets/items/packing/packing_05.png |
| `Gemini_Generated_Image_u94a4ku94a4ku94a.jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_u94a4ku94a4ku94a.png` | 2048×2048 / PNG / RGBA | Лист крафт-бумаги | подключён | assets/items/packing/packing_02.png |
| `Gemini_Generated_Image_wodrdpwodrdpwodr(1).jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_wodrdpwodrdpwodr(1).png` | 2048×2048 / PNG / RGBA | Набор деталей | подключён | assets/items/wood/wood_02.png |
| `Gemini_Generated_Image_wodrdpwodrdpwodr(2).png` | 2048×2048 / PNG / RGBA | Детали домика | подключён | assets/items/wood/wood_03.png |
| `Gemini_Generated_Image_wodrdpwodrdpwodr(3).png` | 2048×2048 / PNG / RGBA | Деревянный домик | подключён | assets/items/wood/wood_04.png |
| `Gemini_Generated_Image_wodrdpwodrdpwodr(4).png` | 2048×2048 / PNG / RGBA | Резной домик | подключён | assets/items/wood/wood_05.png |
| `Gemini_Generated_Image_wodrdpwodrdpwodr(5).png` | 2048×2048 / PNG / RGBA | Светящийся домик | подключён | assets/items/wood/wood_06.png |
| `Gemini_Generated_Image_wodrdpwodrdpwodr.jpeg` | 2720×1530 / JPEG / без alpha | Контактный художественный лист цепочки/генераторов | оставлен как референс | — |
| `Gemini_Generated_Image_wodrdpwodrdpwodr.png` | 2048×2048 / PNG / RGBA | Деревянная заготовка | подключён | assets/items/wood/wood_01.png |
| `Gemini_Generated_Image_x3ev54x3ev54x3ev.jpeg` | 2048×2048 / JPEG / без alpha | Альтернативный base_reference | оставлен как референс | — |
| `Gemini_Generated_Image_x3ev54x3ev54x3ev.png` | 2048×2048 / PNG / RGBA | Три группы коробок | подключён | assets/room/boxes.png |
| `Gemini_Generated_Image_xcl8w5xcl8w5xcl8(1).jpeg` | 2048×2048 / JPEG / без alpha | Шторы, Terracotta/Терракота | подключён | assets/room/decor/curtains_terracotta.png |
| `Gemini_Generated_Image_xcl8w5xcl8w5xcl8(2).jpeg` | 2048×2048 / JPEG / без alpha | Шторы, Craft/Крафт | подключён | assets/room/decor/curtains_craft.png |
| `Gemini_Generated_Image_xcl8w5xcl8w5xcl8.jpeg` | 2048×2048 / JPEG / без alpha | Шторы, Sage/Шалфей | подключён | assets/room/decor/curtains_sage.png |
| `Gemini_Generated_Image_yzt1dvyzt1dvyzt1.jpeg` | 1530×2720 / JPEG / без alpha | Макет мастерской с лишним блоком заказов | отклонённый вариант | — |
| `images.rar` | RAR | Архив тех же исходников; принятой иконки `(1).jpeg` в нём также нет | дубликат | — |

## Комната: готовность 14 слоёв

Все 14 файлов существуют, загружаются и имеют общую канву 1440×1440. `base` создан из отдельного `base_reference`, а не из скриншота главного экрана. Пол и стены используют общую исходную геометрию; мебель, окно, лампа, полки, коробки, растение и finishing — отдельные прозрачные слои, выровненные по архитектуре. `finishing` содержит только мелкие предметы и не закрывает комнату.

Проверен порядок `base → пол → стены → окно → мебель → boxes → lamp → plant → finishing` и вставки декора по якорям `RoomLayers`. Ковёр под мебелью, картина поверх стен, шторы поверх окна, tabletop поверх стола, вариант абажура поверх базовой лампы. Состояния damaged/repaired используют одну композицию. По визуальной проверке все 14 слоёв готовы; приблизительные полноэкранные JPEG-слои не используются.

## Автотесты и импорт

- Чистый импорт: `graphics_verification/import.log`; отсутствующих игровых текстур и ошибок импорта нет. Предупреждение `Unable to open Android 'build-tools' directory` относится к локальной Android-конфигурации, не к графике.
- Полный `tests/run_tests.gd`: **6122 проверок, 45 ошибок**. Тесты не изменялись; количество проверок не уменьшалось искусственно. Указанный в задании ориентир 6183 не совпал с фактическим текущим раннером: он выполнил 6122 проверки.
- Все 45 ошибок — прежние проверки, которые явно требуют отсутствия PNG: 3 в `missing_png_safe`, 1 в `itemview_all_items`, 28 в `room_view_missing_png`, 13 в `ui_placeholder_labels`. Это несовместимость старых ожиданий с выполненной задачей интеграции, а не отсутствующие ресурсы. Ошибки UI-компоновки, обнаруженные в первом прогоне, исправлены; финальных функциональных ошибок кроме этих 45 нет.
- Ошибки разбора намеренно повреждённых JSON в `tests.log` — ожидаемые сценарии восстановления сохранений, соответствующие проверки проходят.
- Отдельного раннера на 22 независимые проверки этапа 12 в репозитории нет; этап 12 выполнен внутри общего раннера. Отдельный результат 22/0 не заявляется.
- Дополнительный реальный runtime/visual-раннер `tools/graphics_qa.gd`: **136 проверок, 0 ошибок**. Проверены 24 предмета, генераторы, 14 слоёв, 15 декоров, 16 иконок, 48 клеток, схема 8, десять ремонтов, загрузка выбранного декора и ремонтов, скриншоты 720×1280.
- Декор и ремонты сохраняются и загружаются в изолированном demo-профиле без новой ревизии при чтении. Совместимость со старой схемой 8 и main/backup/temp проверена общим набором.
- Публикационная сборка, release-keystore, реальные Android и Яндекс Игры не выполнялись и не заявляются.

## Визуальная проверка

Рендер: NVIDIA GeForce GTX 1050 Ti, OpenGL Compatibility, Godot 4.7.2, 720×1280. Использован изолированный `user://graphics_qa_20261212`, обычный прогресс не сбрасывался.

- `screenshots/01_main.png`, `02_orders.png` — поле, заказы, HUD, нижняя навигация.
- `screenshots/03_four_chains.png` — представители четырёх цепочек.
- `screenshots/04_all_24_items.png` — все уровни; `items_96_contact.png` — читаемость при 96×96.
- `screenshots/05_room_00_initial.png` и `06_room_01…10_*.png` — начальная комната и каждый ремонт; `repairs_contact.png` — контактный лист.
- `screenshots/07_room_{sage,terracotta,craft}.png` и `08_decor_*.png` — три комплекта и пять категорий; `decor_runtime_contact.png`.
- `screenshots/09_inventory.png`, `10_daily_reward.png`, `11_settings.png` — панели с новым UI.
- `icons_64_contact.png` — читаемость UI при 64×64.
- `launcher_current_unaccepted.png` — уменьшенная **старая** иконка, а не принятый финальный вариант.

При просмотре подтверждены: 48 клеток, целые предметы без обрезки, отсутствие белых/кремовых прямоугольников, единая канва и стабильный z-order, читаемый Godot-текст, отсутствие запечённого текста из макетов, отсутствие скачков при смене декора, UI в пределах 720×1280.

## Оставшиеся placeholders и ограничения

1. **Launcher:** старые `assets/icons/launcher_*.png` остаются placeholder, поскольку обязательный принятый источник `(1).jpeg` отсутствует. Другой вариант иконки не подменял его.
2. **Состояния закреплённого ящика:** отдельных `workshop_box_ready/empty` в принятых исходниках нет; работает существующий fallback на `workshop_box.png`. Это не отдельные художественные состояния.
3. Указанного имени `fyrfd8fyrfd8fyrf(1)(1).png` нет; использован визуально соответствующий изолированный `fyrfd8fyrfd8fyrf(1).png`.
4. Визуальных placeholder для 24 предметов, pantry, 14 слоёв, 15 декоров и 16 UI-иконок не осталось.
5. Импорт, исходники и локальная визуальная проверка не являются проверкой реального Android/Яндекс-окружения.
