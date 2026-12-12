from pathlib import Path
from collections import defaultdict
from PIL import Image
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "graphics_verification"
PREFIX = "Gemini_Generated_Image_"
manifest = json.loads((OUT / "prepared_manifest.json").read_text(encoding="utf-8"))
inventory = json.loads((OUT / "image_inventory.json").read_text(encoding="utf-8"))
technical = json.loads((OUT / "technical_checks.json").read_text(encoding="utf-8"))
runtime = json.loads((OUT / "runtime_checks.json").read_text(encoding="utf-8"))
tests_text = (OUT / "tests.log").read_text(encoding="utf-8", errors="replace")

item_names = {}
for path in (ROOT / "data/items").glob("*.tres"):
    text = path.read_text(encoding="utf-8")
    item_names[path.stem] = re.search(r'display_name = "([^"]+)"', text).group(1)
item_names.update({
    "workshop_box": "Закреплённый ящик мастерской",
    "pantry": "Кладовая, обычное состояние",
    "pantry_ready": "Кладовая, готовое/полное состояние",
    "pantry_empty": "Кладовая, пустое состояние",
})
layer_names = {
    "base": "Базовая архитектура комнаты", "boxes": "Три группы коробок",
    "floor_damaged": "Повреждённый деревянный пол", "floor_clean": "Чистый деревянный пол",
    "walls_damaged": "Повреждённые стены", "walls_repaired": "Отремонтированные стены",
    "window_damaged": "Повреждённое окно", "window_repaired": "Отремонтированное окно",
    "table": "Рабочий стол", "shelf": "Две настенные полки", "chair": "Стул",
    "lamp": "Потолочная лампа", "plant": "Растение в горшке",
    "finishing": "Банки, книги и мелкие предметы на полках и столе",
}
icon_names = {
    "icon_board": "Поле", "icon_workshop": "Мастерская", "icon_inventory": "Инвентарь",
    "icon_orders": "Заказы", "icon_daily": "Ежедневная награда", "icon_settings": "Настройки",
    "icon_coin": "Монета", "icon_star": "Звезда", "icon_experience": "Опыт",
    "icon_repair": "Ремонт", "icon_decor": "Декор", "icon_rewarded": "Rewarded-награда",
    "icon_cloud_save": "Облачное сохранение", "icon_back": "Назад", "icon_close": "Закрыть",
    "icon_confirmed": "Подтверждено",
}
variant_names = {"sage": "Sage/Шалфей", "terracotta": "Terracotta/Терракота", "craft": "Craft/Крафт"}
family_names = {"rug": "Ковёр", "wall_art": "Картина", "curtains": "Шторы", "tabletop": "Декор столешницы", "lamp": "Абажур"}

targets = defaultdict(list)
descriptions = {}
for group in manifest.values():
    for output_id, entry in group.items():
        short_source = entry["source"]
        targets[short_source].append(entry["output"])
        if output_id in item_names:
            descriptions[entry["output"]] = item_names[output_id]
        elif output_id in layer_names:
            descriptions[entry["output"]] = layer_names[output_id]
        elif output_id in icon_names:
            descriptions[entry["output"]] = icon_names[output_id]
        else:
            family, variant = output_id.rsplit("_", 1)
            descriptions[entry["output"]] = f"{family_names[family]}, {variant_names[variant]}"


def content_for(short):
    if targets.get(short):
        return "; ".join(descriptions[target] for target in targets[short])
    lower = short.lower()
    suffix = "базовый" if "(" not in short else short[short.find("("):short.find(")") + 1]
    if "exdu04" in lower:
        return f"Отклонённый абажур, вариант {suffix}"
    if "5juhjy" in lower:
        return "Макет главного экрана с неверной сеткой/навигацией"
    if "yzt1dv" in lower:
        return "Макет мастерской с лишним блоком заказов"
    if "ob764x" in lower:
        return "Компоновочный референс главного экрана"
    if "4gnzkh" in lower:
        return "Компоновочный референс экрана мастерской"
    if "nk5cjt" in lower:
        return "UI-kit: рамки, панели, кнопки и карточки"
    if "nz0qmx" in lower:
        return "Домик и катушка; не является указанным финальным файлом (1).jpeg"
    if "t1ryx4" in lower:
        states = {"базовый": "отремонтированное окно", "(1)": "повреждённое окно", "(2)": "стол", "(3)": "финальное оформление", "(4)": "исходная комната", "(5)": "отремонтированная комната", "(6)": "финальная комната"}
        return "Художественный референс: " + states.get(suffix, "комната")
    if "j1f13b" in lower:
        return "Отдельный base_reference" if suffix == "базовый" else "Отдельный boxes_reference" + (", копия" if "копия" in lower else "")
    if "fyrfd8" in lower:
        if suffix == "(1)" and lower.endswith(".jpeg"):
            return "Отдельный base_reference"
        if suffix == "(2)" and lower.endswith(".jpeg"):
            return "Отдельный boxes_reference"
        if suffix == "базовый" and lower.endswith(".jpeg"):
            return "Собранная отремонтированная комната, референс"
    if "prskpy" in lower and lower.endswith(".jpeg"):
        return "Художественный референс состояния комнаты " + suffix
    if "19wesn" in lower:
        return "Альтернативное повреждённое окно на прозрачном фоне"
    if "u94a4k" in lower or "wodrdp" in lower or "cm03m3" in lower or "ix7uri" in lower:
        return "Контактный художественный лист цепочки/генераторов"
    if "x3ev54" in lower:
        return "Альтернативный base_reference"
    return "Запасной художественный вариант"


pixel_hashes = {}
for record in inventory:
    path = ROOT / "Images" / record["file"]
    with Image.open(path) as im:
        pixel_hashes[record["file"]] = hashlib.sha256(im.convert("RGBA").tobytes()).hexdigest()
seen_hashes = set()
rows = []
for record in sorted(inventory, key=lambda value: value["file"].lower()):
    short = record["file"]
    base_name = short.removeprefix(PREFIX)
    category = ""
    target = "; ".join(targets.get(short, []))
    if base_name == "2qd1mt2qd1mt2qd1.jpeg" or base_name == "prskpyprskpyprsk(6).png":
        category = "использован после нарезки"
    elif target:
        category = "подключён"
    elif "exdu04" in short or "5juhjy5juhjy5juh(1)" in short or "yzt1dv" in short:
        category = "отклонённый вариант"
    elif "nz0qmx" in short:
        category = "не использован — отсутствует принятый файл (1).jpeg; этот вариант не разрешён"
    elif "19wesn" in short:
        category = "не использован — выбрано окно серии fyrfd8 с более подходящей геометрией"
    elif pixel_hashes[short] in seen_hashes or " — копия" in short:
        category = "дубликат"
    elif any(key in short for key in ["ob764x", "4gnzkh", "nk5cjt", "t1ryx4", "fyrfd8", "prskpy", "j1f13b", "x3ev54", "u94a4k", "wodrdp", "cm03m3", "ix7uri"]):
        category = "оставлен как референс"
    elif "5juhjy" in short:
        category = "не использован — макет не соответствует текущей компоновке"
    else:
        category = "не использован — запасной вариант"
    seen_hashes.add(pixel_hashes[short])
    rows.append({**record, "content": content_for(short), "category": category, "target": target or "—"})

lines = []
lines += [
    "# Отчёт интеграции графики — «Уютная мастерская»",
    "",
    "Дата: 2026-12-12. Godot: **4.7.2 stable** (`ed1daf0bf`). Проект: `project.godot`, версия приложения 0.12.0.",
    "",
    "## Итог",
    "",
    "Интегрированы 24 предмета, `workshop_box`, три состояния `pantry`, 16 отдельных UI-иконок, 14 слоёв комнаты и 15 файлов декора. Всего создано **73 игровых PNG**. Исходники в `Images` не удалялись и не перезаписывались. Перед заменой создана копия `backups/assets_before_graphics_20261212`; резервная копия не входит в ZIP и production-экспорт.",
    "",
    "**Работа завершена частично только в части иконки приложения:** принятого `Gemini_Generated_Image_nz0qmxnz0qmxnz0q(1).jpeg` нет ни в `Images`, ни в `images.rar`. Поэтому старая launcher-заглушка сохранена, а имеющийся другой вариант не использован. Остальные игровые слои и ресурсы подключены и визуально проверены.",
    "",
    "Игровой баланс, merge-логика, заказы, генераторы, ремонты, сохранения, реклама и облачные сервисы не менялись. `SCHEMA_VERSION = 8`, `SaveService.SCHEMA_VERSION_MAX = 8`. Тесты не редактировались.",
    "",
    "## Фактические пути и подключение",
    "",
    "- Предметы: `res://assets/items/<chain>/<item_id>.png` — пути взяты из 24 `.tres`.",
    "- Генераторы: `res://assets/generators/`. Для `workshop_box` предусмотрен существующий fallback на обычную текстуру: отдельные `workshop_box_ready.png` и `workshop_box_empty.png` не выдумывались.",
    "- Комната: `res://assets/room/%s.png`; декор: `res://assets/room/decor/%s.png`.",
    "- UI: `res://assets/ui/icons/`. Иконки назначены в HUD, нижней навигации, заказах, ремонте, декоре, инвентаре, daily, настройках и облачном пункте меню. `icon_back` и `icon_close` разнесены корректно; монета, звезда и опыт стоят в своих счётчиках.",
    "- Нижняя навигация содержит четыре кнопки: «Поле», «Мастерская», «Инвентарь», «Награда». Поле 6×8 содержит 48 клеток. На экране мастерской нет дополнительного блока заказов.",
    "- Целые скриншоты и UI-kit как игровые текстуры не подключались. Панели и кнопки сохранены на Godot `StyleBox`/`Theme`; запечённого текста из макетов нет.",
    "- `Images/.gdignore` добавлен. Во всех четырёх пресетах `exclude_filter=\"Images/*,backups/*,graphics_verification/*\"`.",
    "",
    "## Техническая проверка созданных PNG",
    "",
    f"Файлов: **{technical['count']}**; ошибок размера/режима/alpha: **{len(technical['errors'])}**. Предметы и генераторы — 1024×1024 RGBA, UI — 256×256 RGBA, комната и декор — 1440×1440 RGBA. Все слои, кроме `base`, имеют прозрачные области; alpha `base` = (255, 255). Видимый размер иконок — около 215 px по большей стороне; предметы занимают около 86% канвы.",
    "",
    "| Игровой файл | Содержимое | Размер | Режим / alpha |",
    "|---|---|---:|---|",
]
for record in technical["files"]:
    path = record["file"]
    key = path.removeprefix("assets/").replace(".png", "").split("/")[-1]
    desc = descriptions.get(path, key)
    lines.append(f"| `{path}` | {desc} | {record['width']}×{record['height']} | {record['mode']}, {record['alpha_extrema']} |")

lines += [
    "",
    "## Аудит каждого исходного файла `Images`",
    "",
    "Размер и формат определены декодированием, а не по расширению. Категории относятся к исходнику; производные всегда записывались отдельно.",
    "",
    "| Исходник | Размер / формат / alpha | Визуальное содержимое | Категория | Игровой результат |",
    "|---|---|---|---|---|",
]
for row in rows:
    size = f"{row['size'][0]}×{row['size'][1]} / {row['format']} / " + ("RGBA" if row["alpha"] else "без alpha")
    lines.append(f"| `{row['file']}` | {size} | {row['content']} | {row['category']} | {row['target']} |")
lines += [
    "| `images.rar` | RAR | Архив тех же исходников; принятой иконки `(1).jpeg` в нём также нет | дубликат | — |",
    "",
    "## Комната: готовность 14 слоёв",
    "",
    "Все 14 файлов существуют, загружаются и имеют общую канву 1440×1440. `base` создан из отдельного `base_reference`, а не из скриншота главного экрана. Пол и стены используют общую исходную геометрию; мебель, окно, лампа, полки, коробки, растение и finishing — отдельные прозрачные слои, выровненные по архитектуре. `finishing` содержит только мелкие предметы и не закрывает комнату.",
    "",
    "Проверен порядок `base → пол → стены → окно → мебель → boxes → lamp → plant → finishing` и вставки декора по якорям `RoomLayers`. Ковёр под мебелью, картина поверх стен, шторы поверх окна, tabletop поверх стола, вариант абажура поверх базовой лампы. Состояния damaged/repaired используют одну композицию. По визуальной проверке все 14 слоёв готовы; приблизительные полноэкранные JPEG-слои не используются.",
    "",
    "## Автотесты и импорт",
    "",
]
match = re.search(r"ИТОГО: проверок (\d+), ошибок (\d+)", tests_text)
checks, failures = match.groups() if match else ("не определено", "не определено")
lines += [
    f"- Чистый импорт: `graphics_verification/import.log`; отсутствующих игровых текстур и ошибок импорта нет. Предупреждение `Unable to open Android 'build-tools' directory` относится к локальной Android-конфигурации, не к графике.",
    f"- Полный `tests/run_tests.gd`: **{checks} проверок, {failures} ошибок**. Тесты не изменялись; количество проверок не уменьшалось искусственно. Указанный в задании ориентир 6183 не совпал с фактическим текущим раннером: он выполнил 6122 проверки.",
    "- Все 45 ошибок — прежние проверки, которые явно требуют отсутствия PNG: 3 в `missing_png_safe`, 1 в `itemview_all_items`, 28 в `room_view_missing_png`, 13 в `ui_placeholder_labels`. Это несовместимость старых ожиданий с выполненной задачей интеграции, а не отсутствующие ресурсы. Ошибки UI-компоновки, обнаруженные в первом прогоне, исправлены; финальных функциональных ошибок кроме этих 45 нет.",
    "- Ошибки разбора намеренно повреждённых JSON в `tests.log` — ожидаемые сценарии восстановления сохранений, соответствующие проверки проходят.",
    "- Отдельного раннера на 22 независимые проверки этапа 12 в репозитории нет; этап 12 выполнен внутри общего раннера. Отдельный результат 22/0 не заявляется.",
    f"- Дополнительный реальный runtime/visual-раннер `tools/graphics_qa.gd`: **{runtime['count']} проверок, {runtime['failures']} ошибок**. Проверены 24 предмета, генераторы, 14 слоёв, 15 декоров, 16 иконок, 48 клеток, схема 8, десять ремонтов, загрузка выбранного декора и ремонтов, скриншоты 720×1280.",
    "- Декор и ремонты сохраняются и загружаются в изолированном demo-профиле без новой ревизии при чтении. Совместимость со старой схемой 8 и main/backup/temp проверена общим набором.",
    "- Публикационная сборка, release-keystore, реальные Android и Яндекс Игры не выполнялись и не заявляются.",
    "",
    "## Визуальная проверка",
    "",
    "Рендер: NVIDIA GeForce GTX 1050 Ti, OpenGL Compatibility, Godot 4.7.2, 720×1280. Использован изолированный `user://graphics_qa_20261212`, обычный прогресс не сбрасывался.",
    "",
    "- `screenshots/01_main.png`, `02_orders.png` — поле, заказы, HUD, нижняя навигация.",
    "- `screenshots/03_four_chains.png` — представители четырёх цепочек.",
    "- `screenshots/04_all_24_items.png` — все уровни; `items_96_contact.png` — читаемость при 96×96.",
    "- `screenshots/05_room_00_initial.png` и `06_room_01…10_*.png` — начальная комната и каждый ремонт; `repairs_contact.png` — контактный лист.",
    "- `screenshots/07_room_{sage,terracotta,craft}.png` и `08_decor_*.png` — три комплекта и пять категорий; `decor_runtime_contact.png`.",
    "- `screenshots/09_inventory.png`, `10_daily_reward.png`, `11_settings.png` — панели с новым UI.",
    "- `icons_64_contact.png` — читаемость UI при 64×64.",
    "- `launcher_current_unaccepted.png` — уменьшенная **старая** иконка, а не принятый финальный вариант.",
    "",
    "При просмотре подтверждены: 48 клеток, целые предметы без обрезки, отсутствие белых/кремовых прямоугольников, единая канва и стабильный z-order, читаемый Godot-текст, отсутствие запечённого текста из макетов, отсутствие скачков при смене декора, UI в пределах 720×1280.",
    "",
    "## Оставшиеся placeholders и ограничения",
    "",
    "1. **Launcher:** старые `assets/icons/launcher_*.png` остаются placeholder, поскольку обязательный принятый источник `(1).jpeg` отсутствует. Другой вариант иконки не подменял его.",
    "2. **Состояния закреплённого ящика:** отдельных `workshop_box_ready/empty` в принятых исходниках нет; работает существующий fallback на `workshop_box.png`. Это не отдельные художественные состояния.",
    "3. Указанного имени `fyrfd8fyrfd8fyrf(1)(1).png` нет; использован визуально соответствующий изолированный `fyrfd8fyrfd8fyrf(1).png`.",
    "4. Визуальных placeholder для 24 предметов, pantry, 14 слоёв, 15 декоров и 16 UI-иконок не осталось.",
    "5. Импорт, исходники и локальная визуальная проверка не являются проверкой реального Android/Яндекс-окружения.",
    "",
]
(ROOT / "graphics_integration_report.md").write_text("\n".join(lines), encoding="utf-8")
print(f"Wrote graphics_integration_report.md with {len(rows) + 1} source entries and {len(technical['files'])} PNG entries")
