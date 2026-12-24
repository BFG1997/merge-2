class_name MergeBoardView
extends Control
## Визуальное представление merge-поля 6x8.
## Модель не мутируется напрямую: нажатия идут в DragController /
## GameState, изменения приходят назад сигналами BoardModel.
## Во время перетаскивания «летающий» предмет — только визуал,
## модель остаётся нетронутой до отпускания.
##
## Этап 2: генераторы обрабатываются по их id (клетка знает generator_id),
## состояние и заряды каждого генератора независимы.
## Этап 6: режим выбора (selection_mode, включается при открытой панели
## инвентаря): нажатие на предмет поля отправляет cell_tapped вместо
## начала перетаскивания — выбор не может случайно превратиться в
## перетаскивание, а drag-and-drop-слияние продолжает работать после
## закрытия панели.

signal cell_tapped(cell_index: int)

const BOARD_W: float = BoardModel.COLS * BoardModel.CELL_SIZE + float(BoardModel.COLS - 1) * BoardModel.CELL_GAP
const BOARD_H: float = BoardModel.ROWS * BoardModel.CELL_SIZE + float(BoardModel.ROWS - 1) * BoardModel.CELL_GAP
## Насколько предмет поднимается выше точки касания (палец не закрывает).
const DRAG_LIFT_OFFSET: float = 64.0
const DRAG_SCALE: float = 1.15
## Защита от «залипшего» перетаскивания, мс.
const DRAG_GRACE_MSEC := 120

var drag: DragController
var cell_views: Array[MergeCellView] = []
## instance_id -> ItemView
var item_views: Dictionary = {}
var floating: ItemView = null
## Режим выбора для инвентаря (этап 6): нажатия выбирают предметы,
## перетаскивание не начинается (включается/выключает MainUI).
var selection_mode := false
## Клетка с выбранным предметом (-1 — выбора нет).
var selected_cell := -1
var selection_overlay: Panel
var _selection_tween: Tween
## Клетка — текущая цель обучения (этап 7), зелёная рамка; -1 — нет.
var tutorial_cell := -1
## Подсказка свободных клеток при выбранном предмете инвентаря.
var free_hint := false
var chain_hint_item_id := ""
var details_open := false

var _drag_origin_id := ""
var _merge_view: ItemView
var _return_tween: Tween
var _returning_view: ItemView = null
## generator_id -> {textures: Dictionary, label: String, index: int, color: Color}
var _gen_views: Dictionary = {}
var _status_accum := 0.0
var _drag_start_msec := 0


func _ready() -> void:
        custom_minimum_size = Vector2(BOARD_W, BOARD_H)
        mouse_filter = MOUSE_FILTER_STOP
        drag = DragController.new(GameState.board, GameState.registry)
        _build_cells()
        selection_overlay = Panel.new()
        selection_overlay.name = "SelectionOverlay"
        selection_overlay.size = Vector2(BoardModel.CELL_SIZE - 12.0, BoardModel.CELL_SIZE - 12.0)
        selection_overlay.mouse_filter = MOUSE_FILTER_IGNORE
        selection_overlay.z_index = 4
        selection_overlay.visible = false
        selection_overlay.add_theme_stylebox_override("panel",
                AppTheme.flat_box(Color(AppTheme.COLOR_SAGE_LIGHT, 0.28), AppTheme.COLOR_GREEN, 5, 12))
        add_child(selection_overlay)
        _load_generator_textures()
        _connect_signals()
        _sync_from_model()
        _update_generator_visuals()


func _notification(what: int) -> void:
        if what == NOTIFICATION_EXIT_TREE:
                # страховка: уходим из дерева — гасим перетаскивание
                if drag != null and drag.is_active():
                        drag.cancel()
                _cancel_return()
                _stop_merge()


func _draw() -> void:
        # фон поля
        draw_style_box(
                AppTheme.soft_box(AppTheme.COLOR_BOARD, AppTheme.COLOR_BOARD_BORDER, 2, 18, 5, 3),
                Rect2(Vector2.ZERO, Vector2(BOARD_W, BOARD_H))
        )


# ---------------------------------------------------------------- построение

func _build_cells() -> void:
        for i in range(BoardModel.CELL_COUNT):
                var cv := MergeCellView.new()
                cv.cell_index = i
                cv.name = "Cell%02d" % i
                cv.size = Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE)
                cv.position = cell_position(i)
                cv.set_kind(GameState.board.get_cell(i).kind)
                add_child(cv)
                cell_views.append(cv)


## Текстуры и метки всех генераторов (по id из GameState.generators).
func _load_generator_textures() -> void:
        _gen_views.clear()
        for gid_key in GameState.generators:
                var gid := String(gid_key)
                var svc: GeneratorService = GameState.generators[gid_key]
                var d := svc.definition
                var words: PackedStringArray = d.display_name.split(" ", false)
                var label := words[0].to_upper() if not words.is_empty() else "GEN"
                _gen_views[gid] = {
                        "textures": {
                                "normal": SpriteLoader.load_sprite(d.sprite_path),
                                "ready": SpriteLoader.load_sprite(d.sprite_ready_path),
                                "empty": SpriteLoader.load_sprite(d.sprite_empty_path),
                        },
                        "label": label,
                        "index": GameState.board.find_generator_index(gid),
                        "color": d.placeholder_color,
                }


func cell_position(index: int) -> Vector2:
        var col: int = index % BoardModel.COLS
        var row: int = int(index / BoardModel.COLS)
        var pitch: float = BoardModel.CELL_SIZE + BoardModel.CELL_GAP
        return Vector2(float(col) * pitch, float(row) * pitch)


@warning_ignore("integer_division")
func cell_index_at(local: Vector2) -> int:
        if local.x < 0.0 or local.y < 0.0 or local.x > BOARD_W or local.y > BOARD_H:
                return -1
        var pitch: float = BoardModel.CELL_SIZE + BoardModel.CELL_GAP
        var col := clampi(int(local.x / pitch), 0, BoardModel.COLS - 1)
        var row := clampi(int(local.y / pitch), 0, BoardModel.ROWS - 1)
        return row * BoardModel.COLS + col


# ---------------------------------------------------------------- сигналы модели

func _connect_signals() -> void:
        GameState.board.item_added.connect(_on_item_added)
        GameState.board.item_removed.connect(_on_item_removed)
        GameState.board.item_moved.connect(_on_item_moved)
        GameState.board.items_merged.connect(_on_items_merged)
        GameState.board.cell_changed.connect(_on_cell_changed)
        GameState.board.board_reset.connect(_on_board_reset)
        GameState.game_reset.connect(_on_game_reset)
        GameState.game_loaded.connect(func(_n: bool) -> void: _on_game_reset())
        drag.drag_started.connect(_on_drag_started)
        drag.drag_hover_changed.connect(_on_drag_hover_changed)
        drag.drag_ended.connect(_on_drag_ended)


func _on_item_added(index: int, item: ItemInstance) -> void:
        if item_views.has(item.instance_id):
                return
        var v := _create_item_view(index, item)
        v.pop_in()


func _on_item_removed(_index: int, item: ItemInstance) -> void:
        if _is_returning(item):
                _cancel_return()
        var v: ItemView = item_views.get(item.instance_id)
        if v == null:
                return
        item_views.erase(item.instance_id)
        v.stop_pop()
        if _drag_origin_id != "" and not drag.is_active():
                # Оба исходных изображения заменяются за один кадр.
                v.hide()
                v.queue_free()
                return
        var tw := v.create_tween()
        tw.tween_property(v, "scale", Vector2(0.4, 0.4), 0.12) \
                .set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
        tw.parallel().tween_property(v, "modulate:a", 0.0, 0.12)
        tw.tween_callback(v.queue_free)


func _on_item_moved(_from: int, to: int, item: ItemInstance) -> void:
        if _is_returning(item):
                _cancel_return()
        var v: ItemView = item_views.get(item.instance_id)
        if v == null:
                _create_item_view(to, item)
                return
        v.visible = true
        var tw := v.create_tween()
        tw.tween_property(v, "position", cell_position(to), 0.12) \
                .set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _on_items_merged(_source: int, _target: int, new_item: ItemInstance) -> void:
        _stop_merge()
        _merge_view = item_views.get(new_item.instance_id)
        if _merge_view != null:
                _merge_view.pop_merge()


func _stop_merge() -> void:
        if is_instance_valid(_merge_view):
                _merge_view.stop_pop()
        _merge_view = null


func interrupt_feedback() -> void:
        cancel_drag()
        _cancel_return()
        _stop_merge()


func _on_cell_changed(index: int) -> void:
        if index < 0 or index >= cell_views.size():
                return
        var cell := GameState.board.get_cell(index)
        if cell != null:
                cell_views[index].set_kind(cell.kind)
        # выбранный предмет мог уйти с клетки (перенос/слияние/заказ) —
        # снимаем выбор; при изменениях поля обновляем подсказку свободных клеток
        if selected_cell == index and (cell == null or cell.kind != BoardCell.Kind.ITEM):
                set_selected_cell(-1)
        refresh_free_hint()


func _on_board_reset() -> void:
        _sync_from_model()


func _on_game_reset() -> void:
        _load_generator_textures()
        _sync_from_model()
        _update_generator_visuals()


func _create_item_view(index: int, item: ItemInstance) -> ItemView:
        var v := ItemView.new()
        v.setup(item, GameState.registry.get_item(item.item_id))
        v.trim_transparent = true
        v.fill_ratio = 0.82
        v.size = Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE)
        v.position = cell_position(index)
        v.pivot_offset = Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE) * 0.5
        v.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(v)
        item_views[item.instance_id] = v
        return v


func _sync_from_model() -> void:
        interrupt_feedback()
        set_selected_cell(-1)
        for key in item_views:
                if is_instance_valid(item_views[key]):
                        item_views[key].queue_free()
        item_views.clear()
        for i in range(BoardModel.CELL_COUNT):
                var cell := GameState.board.get_cell(i)
                cell_views[i].set_kind(cell.kind)
                if cell.kind == BoardCell.Kind.ITEM and cell.item != null:
                        _create_item_view(i, cell.item)
        _update_generator_visuals()


func _flash_cell(index: int) -> void:
        if index >= 0 and index < cell_views.size():
                cell_views[index].flash()


# ---------------------------------------------------------------- ввод

func _gui_input(event: InputEvent) -> void:
        # начало жеста — только внутри поля; touch приходит эмуляцией мыши
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
                if event.pressed:
                        var idx := cell_index_at(event.position)
                        if idx != -1:
                                _handle_press(idx)
                                accept_event()
        elif event is InputEventMouseMotion and drag.is_active():
                _update_drag_position(event.position)
                accept_event()


func _input(event: InputEvent) -> void:
        # во время активного перетаскивания следим за мышью глобально,
        # чтобы отпускание вне поля корректно завершало жест
        if not drag.is_active():
                return
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
                if not event.pressed:
                        var local := _to_local(event)
                        var index := cell_index_at(local)
                        var tapped := index >= 0 and index == drag.get_source_index()
                        drag.update_hover(index)
                        drag.end()
                        if tapped:
                                cell_tapped.emit(index)
                        get_viewport().set_input_as_handled()
        elif event is InputEventMouseMotion:
                _update_drag_position(_to_local(event))
                get_viewport().set_input_as_handled()


func _to_local(event: InputEvent) -> Vector2:
        var ev = make_input_local(event)
        if ev != null:
                return ev.position
        return Vector2(-10000.0, -10000.0)


func _handle_press(idx: int) -> void:
        var cell := GameState.board.get_cell(idx)
        if cell == null:
                return
        if cell.kind == BoardCell.Kind.GENERATOR:
                # генератор вызывается по id клетки, а не по константе;
                # в режиме выбора генератор также не выбирается как предмет
                GameState.try_use_generator(cell.generator_id)
                _flash_cell(idx)
                cell_tapped.emit(idx)
                return
        if selection_mode:
                # панель инвентаря открыта: нажатие выбирает предмет,
                # перетаскивание не начинается (защита от случайного жеста)
                cell_tapped.emit(idx)
                return
        # Справку открывает только отпускание на исходной клетке.
        # Иначе после переноса она перехватила бы следующий жест.
        if details_open:
                cell_tapped.emit(idx)
        elif cell.kind == BoardCell.Kind.ITEM:
                drag.begin(idx)
        else:
                cell_tapped.emit(idx)


func _update_drag_position(local: Vector2) -> void:
        if floating == null:
                return
        floating.position = local - Vector2(
                BoardModel.CELL_SIZE * 0.5,
                BoardModel.CELL_SIZE * 0.5 + DRAG_LIFT_OFFSET
        )
        # Верхний ряд находится у границы clip_contents. Смещаем только
        # рисунок, цель по-прежнему определяется координатой указателя.
        floating.position = floating.position.clamp(Vector2.ZERO, Vector2(BOARD_W, BOARD_H) - floating.size)
        drag.update_hover(cell_index_at(local))


func _process(delta: float) -> void:
        if drag.is_active():
                # защита от «залипшего» жеста (окно потеряло событие отпускания)
                if Time.get_ticks_msec() - _drag_start_msec > DRAG_GRACE_MSEC \
                                and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
                        cancel_drag()
        # периодическое обновление визуала генераторов
        _status_accum += delta
        if _status_accum >= 0.3:
                _status_accum = 0.0
                _update_generator_visuals()


func cancel_drag() -> void:
        if drag != null and drag.is_active():
                drag.cancel()


# ---------------------------------------------------------------- выбор (этап 6)

## Включить/выключить режим выбора (панель инвентаря открыта/закрыта).
## При выключении выбор и подсказки снимаются; активное перетаскивание
## отменяется (безопасно: модель не менялась).
func set_selection_mode(enabled: bool) -> void:
        selection_mode = enabled
        interrupt_feedback()
        if not enabled:
                set_selected_cell(-1)
                set_free_hint(false)


## Выделить предмет в клетке шалфейной рамкой (-1 — снять выбор).
func set_selected_cell(cell_index: int) -> void:
        selected_cell = cell_index
        for i in range(cell_views.size()):
                cell_views[i].set_selected(i == cell_index)
        if selection_overlay == null:
                return
        if _selection_tween != null and _selection_tween.is_valid():
                _selection_tween.kill()
        selection_overlay.visible = cell_index >= 0
        if cell_index >= 0:
                selection_overlay.position = cell_position(cell_index) + Vector2(6.0, 6.0)
                selection_overlay.modulate.a = 0.0
                _selection_tween = selection_overlay.create_tween()
                _selection_tween.tween_property(selection_overlay, "modulate:a", 1.0, 0.18)


## Указатель цели обучения (этап 7): зелёная рамка на клетке генератора.
## Отдельный tutorial-стиль, не смешивается с золотой рамкой выбора;
## подсветка не меняет геометрию поля (только перерисовка клеток).
func set_tutorial_cell(cell_index: int) -> void:
        if tutorial_cell == cell_index:
                return
        tutorial_cell = cell_index
        for i in range(cell_views.size()):
                cell_views[i].set_tutorial_mark(i == cell_index)


## Мягкая подсветка свободных клеток (подсказка «куда можно вернуть
## предмет из инвентаря»). Не конфликтует с подсветкой перетаскивания:
## в режиме выбора перетаскивание не начинается.
func set_free_hint(enabled: bool) -> void:
        free_hint = enabled
        _apply_idle_highlights()


func set_chain_hint(item_id: String) -> void:
        if item_id != "":
                interrupt_feedback()
        chain_hint_item_id = item_id
        _apply_idle_highlights()


func _apply_idle_highlights() -> void:
        if drag != null and drag.is_active():
                return
        for i in range(cell_views.size()):
                var want := MergeCellView.Highlight.NONE
                if free_hint and GameState.board.is_empty(i):
                        want = MergeCellView.Highlight.FREE_SOFT
                elif chain_hint_item_id != "":
                        var item := GameState.board.get_item(i)
                        if item != null and item.item_id == chain_hint_item_id:
                                var def := GameState.registry.get_item(item.item_id)
                                if def != null and def.has_next():
                                        want = MergeCellView.Highlight.MERGE_SOFT
                cell_views[i].set_highlight(want)


## Подсветка свободных клеток изменилась (предмет вернули/убрали) —
## обновить подсказку, не меняя режим.
func refresh_free_hint() -> void:
        _apply_idle_highlights()


## Обновление визуала ВСЕХ генераторов: текстура по состоянию, заряды,
## индивидуальный цвет заглушки.
func _update_generator_visuals() -> void:
        for gid_key in _gen_views:
                var gid := String(gid_key)
                var rec: Dictionary = _gen_views[gid_key]
                var idx: int = int(rec.get("index", -1))
                if idx == -1 or idx >= cell_views.size() \
                                or GameState.board.get_cell(idx) == null \
                                or GameState.board.get_cell(idx).generator_id != gid:
                        idx = GameState.board.find_generator_index(gid)
                        rec["index"] = idx
                if idx == -1 or idx >= cell_views.size():
                        continue
                var state: int = GameState.generator_state(gid)
                var textures: Dictionary = rec.get("textures", {})
                var tex: Texture2D = textures.get("normal")
                var charges: int = GameState.generator_display_charges(gid)
                var svc := GameState.get_generator_service(gid)
                var max_charges: int = svc.definition.max_charges if svc != null else 30
                match state:
                        0:
                                var ready: Texture2D = textures.get("ready")
                                if ready != null and charges >= max_charges:
                                        tex = ready
                        1:
                                var empty: Texture2D = textures.get("empty")
                                if empty != null:
                                        tex = empty
                var text := "%d/%d" % [charges, max_charges]
                cell_views[idx].set_generator_visual(tex, String(rec.get("label", "")), text, state, rec.get("color", Color("#7B5E4B")))


# ---------------------------------------------------------------- визуал перетаскивания

func _on_drag_started(cell_index: int, item: ItemInstance) -> void:
        _cancel_return()
        _stop_merge()
        _drag_start_msec = Time.get_ticks_msec()
        _drag_origin_id = item.instance_id
        # оригинал прячем (модель не меняется!)
        var origin: ItemView = item_views.get(item.instance_id)
        if origin != null:
                origin.visible = false
        # летающая копия
        floating = ItemView.new()
        floating.setup(item, GameState.registry.get_item(item.item_id))
        floating.trim_transparent = true
        floating.fill_ratio = 0.82
        floating.size = Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE)
        floating.pivot_offset = Vector2(BoardModel.CELL_SIZE, BoardModel.CELL_SIZE) * 0.5
        floating.scale = Vector2(DRAG_SCALE, DRAG_SCALE)
        floating.z_index = 10
        floating.mouse_filter = MOUSE_FILTER_IGNORE
        floating.position = (cell_position(cell_index) - Vector2(0.0, DRAG_LIFT_OFFSET * 0.5)).max(Vector2.ZERO)
        add_child(floating)
        _update_highlights()


func _on_drag_hover_changed(_cell_index: int, _mode: int) -> void:
        _update_highlights()


func _update_highlights() -> void:
        var active := drag.is_active()
        if not active:
                _apply_idle_highlights()
                return
        for i in range(cell_views.size()):
                cell_views[i].set_highlight(drag.cell_mode(i))


func _on_drag_ended(result: Dictionary) -> void:
        _update_highlights()
        var action := String(result.get("action", "none"))
        var fl := floating
        floating = null
        var origin: ItemView = item_views.get(_drag_origin_id)
        _drag_origin_id = ""
        if fl != null:
                if action == "moved" or action == "merged":
                        fl.hide()
                        # представления обновятся сигналами item_moved / items_merged
                        fl.queue_free()
                else:
                        # возврат в исходную клетку — анимируем полёт назад
                        var from_index := int(result.get("from_index", -1))
                        var target_pos := cell_position(from_index)
                        _returning_view = fl
                        var tw := fl.create_tween()
                        _return_tween = tw
                        tw.tween_property(fl, "position", target_pos, 0.15) \
                                .set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
                        tw.parallel().tween_property(fl, "scale", Vector2.ONE, 0.15)
                        tw.tween_callback(_finish_return)
        if action == "moved" and origin != null and is_instance_valid(origin):
                # item_moved уже передвинул вид в целевую клетку
                origin.visible = true


func _is_returning(item: ItemInstance) -> bool:
        return is_instance_valid(_returning_view) and _returning_view.item == item


func _cancel_return() -> void:
        if _return_tween != null:
                _return_tween.kill()
                _finish_return(false)


## Между отпусканием и callback исходный ItemView может исчезнуть.
## Не передаём его через bind: Godot проверяет тип до входа в метод.
func _finish_return(flash: bool = true) -> void:
        _return_tween = null
        var copy := _returning_view
        _returning_view = null
        if not is_instance_valid(copy):
                return
        var id := copy.item.instance_id
        copy.hide()
        copy.queue_free()
        var index := GameState.board.find_item_index_by_instance(id)
        if index < 0:
                return
        var origin = item_views.get(id)
        if not is_instance_valid(origin) or origin.is_queued_for_deletion():
                _create_item_view(index, GameState.board.get_item(index))
        else:
                origin.show()
        if flash:
                _flash_cell(index)
