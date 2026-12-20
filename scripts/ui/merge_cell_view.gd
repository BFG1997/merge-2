class_name MergeCellView
extends Control
## Клетка поля: фон, подсветка при перетаскивании, изображение генератора
## (или заглушка с индивидуальным цветом генератора), вспышка при слиянии.
## Ввод ловит MergeBoardView.

enum Highlight { NONE, FREE_SOFT, FREE_STRONG, MERGE_SOFT, MERGE_STRONG, BLOCK, ORIGIN }

var cell_index := -1
var kind: int = BoardCell.Kind.EMPTY
var highlight: Highlight = Highlight.NONE
## Предмет в этой клетке выбран для переноса в инвентарь (этап 6):
## рисуется мягкая шалфейная рамка поверх обычного состояния клетки.
var selected := false
## Цель обучения (этап 7): зелёная рамка-указатель. Отдельный стиль,
## НЕ смешивается с золотой рамкой выбора предмета инвентаря.
var tutorial_marked := false
var gen_texture: Texture2D = null
var gen_label := ""
var gen_charges_text := ""
var gen_state := 0  # 0 готов, 1 восстановление, 2 поле заполнено
## Индивидуальный цвет генератора (отличает ящик от кладовой).
var gen_color := Color("#7B5E4B")

var _flash := 0.0
var _selection_strength := 0.0
var _selection_tween: Tween


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE


func set_highlight(h: Highlight) -> void:
        if highlight != h:
                highlight = h
                queue_redraw()


func set_kind(k: int) -> void:
        if kind != k:
                kind = k
                queue_redraw()


## Рамка выбора предмета (перенос в инвентарь/возврат на поле).
func set_selected(v: bool) -> void:
        if selected == v:
                return
        selected = v
        if _selection_tween != null and _selection_tween.is_valid():
                _selection_tween.kill()
        if selected:
                _selection_strength = 0.0
                _selection_tween = create_tween()
                _selection_tween.tween_property(self, "_selection_strength", 1.0, 0.18)
                _selection_tween.step_finished.connect(func(_i: int) -> void: queue_redraw())
        else:
                _selection_strength = 0.0
        queue_redraw()


## Указатель цели обучения (этап 7): зелёная рамка. Не влияет на
## highlight/selected и не меняет геометрию клетки (только перерисовка).
func set_tutorial_mark(v: bool) -> void:
        if tutorial_marked != v:
                tutorial_marked = v
                queue_redraw()


func set_generator_visual(texture: Texture2D, label: String, charges_text: String, state: int, color: Color = Color(0, 0, 0, 0)) -> void:
        gen_texture = texture
        gen_label = label
        gen_charges_text = charges_text
        gen_state = state
        if color != Color(0, 0, 0, 0):
                gen_color = color
        queue_redraw()


func flash() -> void:
        _flash = 1.0
        queue_redraw()
        var tw := create_tween()
        tw.tween_property(self, "_flash", 0.0, 0.35)
        tw.step_finished.connect(func(_i: int) -> void: queue_redraw())


func _draw() -> void:
        var r := Rect2(Vector2.ZERO, size)
        if kind == BoardCell.Kind.GENERATOR:
                draw_style_box(_generator_style(), r)
                _draw_generator_face(r)
                if gen_state == 0:
                        var center := Vector2(r.end.x - 10.0, r.position.y + 10.0)
                        draw_circle(center, 6.0, AppTheme.COLOR_GOLD_LIGHT)
                        draw_circle(center, 3.5, AppTheme.COLOR_GOLD)
        else:
                draw_style_box(_cell_style(), r)
        if _flash > 0.004:
                draw_rect(Rect2(r.position + Vector2(2.0, 2.0), r.size - Vector2(4.0, 4.0)), Color(1.0, 0.98, 0.9, _flash * 0.65))
        # рамка выбора предмета — поверх всего остального
        if selected:
                var fill := Color(AppTheme.COLOR_SAGE_LIGHT, 0.5 * _selection_strength)
                var border := Color(AppTheme.COLOR_GREEN, _selection_strength)
                draw_style_box(AppTheme.flat_box(fill, border, 5, 12),
                        Rect2(Vector2(6.0, 6.0), r.size - Vector2(12.0, 12.0)))
        # указатель цели обучения — самый верхний слой, свой стиль (зелёный)
        if tutorial_marked:
                draw_style_box(
                                AppTheme.flat_box(Color(0, 0, 0, 0), AppTheme.COLOR_GREEN, 4, 12),
                                Rect2(Vector2(1.0, 1.0), r.size - Vector2(2.0, 2.0)))
                draw_style_box(
                                AppTheme.flat_box(Color(0, 0, 0, 0), Color(0.5, 0.65, 0.33, 0.4), 2, 8),
                                Rect2(Vector2(6.0, 6.0), r.size - Vector2(12.0, 12.0)))


func _cell_style() -> StyleBoxFlat:
        match highlight:
                Highlight.FREE_SOFT:
                        return AppTheme.flat_box(Color("#E7EEDF"), Color("#B9CFAC"), 2, 10)
                Highlight.FREE_STRONG:
                        return AppTheme.flat_box(Color("#C9E6BC"), Color("#7FA653"), 3, 10)
                Highlight.MERGE_SOFT:
                        return AppTheme.flat_box(Color("#EDE2CF"), Color("#9CC178"), 2, 10)
                Highlight.MERGE_STRONG:
                        return AppTheme.flat_box(Color("#B7E2A4"), Color("#5C8A3C"), 4, 10)
                Highlight.BLOCK:
                        return AppTheme.flat_box(Color("#EDE2CF"), Color("#BCAFA2"), 2, 10)
                Highlight.ORIGIN:
                        return AppTheme.flat_box(Color("#DFD4BF"), Color("#C4B49B"), 2, 10)
        var row := int(cell_index / BoardModel.COLS)
        var col := cell_index % BoardModel.COLS
        var bg := AppTheme.COLOR_CELL_A if (row + col) % 2 == 0 else AppTheme.COLOR_CELL_B
        return AppTheme.soft_box(bg, AppTheme.COLOR_CELL_BORDER, 1, 10, 1, 1)


func _generator_style() -> StyleBoxFlat:
        match gen_state:
                1:
                        # разряженный генератор заметно серее
                        var grey := gen_color.lerp(Color(0.45, 0.45, 0.45), 0.6)
                        return AppTheme.flat_box(grey, gen_color.darkened(0.45), 2, 10)
                2:
                        return AppTheme.flat_box(gen_color.darkened(0.3), gen_color.darkened(0.55), 3, 10)
        return AppTheme.soft_box(gen_color.lightened(0.04), AppTheme.COLOR_GOLD, 3, 12, 2, 1)


func _draw_generator_face(r: Rect2) -> void:
        var f := get_theme_default_font()
        if gen_texture != null:
                var display_texture := AppTheme.trimmed_texture(gen_texture)
                var ts := display_texture.get_size()
                var area := Rect2(r.position + Vector2(5.0, 3.0), Vector2(r.size.x - 10.0, r.size.y - 25.0))
                if ts.x > 0.5 and ts.y > 0.5:
                        var sc: float = minf(area.size.x / ts.x, area.size.y / ts.y)
                        var ds := ts * sc
                        draw_texture_rect(display_texture, Rect2(area.get_center() - ds * 0.5, ds), false)
                else:
                        gen_texture = null
        if gen_texture == null:
                # заглушка генератора в его индивидуальном цвете
                var face := Rect2(r.position + Vector2(9.0, 5.0), Vector2(r.size.x - 18.0, 36.0))
                draw_style_box(AppTheme.flat_box(gen_color.lightened(0.12), gen_color.darkened(0.35), 2, 8), face)
                draw_style_box(
                        AppTheme.flat_box(gen_color.lightened(0.25), gen_color.darkened(0.35), 1, 6),
                        Rect2(face.position + Vector2(2.0, 2.0), Vector2(face.size.x - 4.0, 8.0))
                )
                if f != null:
                        # подпись внутри «лица» генератора, отдельно от зарядов
                        draw_string(
                                        f,
                                        Vector2(r.position.x + 2.0, face.end.y - 3.0),
                                        gen_label,
                                        HORIZONTAL_ALIGNMENT_CENTER,
                                        r.size.x - 4.0,
                                        12,
                                        Color(1.0, 0.95, 0.88)
                        )
        if f != null and gen_charges_text != "":
                var badge := Rect2(r.position + Vector2(17.0, r.size.y - 23.0), Vector2(r.size.x - 34.0, 20.0))
                draw_style_box(AppTheme.flat_box(Color(0.24, 0.18, 0.13, 0.88), Color(0, 0, 0, 0), 0, 9), badge)
                draw_string(
                                f,
                                Vector2(badge.position.x, badge.position.y + 15.0),
                                gen_charges_text,
                                HORIZONTAL_ALIGNMENT_CENTER,
                                badge.size.x,
                                16,
                                Color(1.0, 0.96, 0.88)
                )
