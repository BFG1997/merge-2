class_name ItemView
extends Control
## Отображение предмета: PNG из assets (если есть) или цветная заглушка
## с коротким названием и уровнем. Ввод не обрабатывает — им занимается
## MergeBoardView.
## Компактный режим (<56 px) для иконок требований в карточках заказов:
## рисуется только номер уровня. Цвет цепочки — def.placeholder_hue.

var item: ItemInstance
var def: ItemDefinition
var texture: Texture2D
var trim_transparent := false
var fill_ratio := 1.0
var _appearance: Tween
var merge_factor := 1.0:
        set(value):
                merge_factor = value
                queue_redraw()


func setup(p_item: ItemInstance, p_def: ItemDefinition) -> void:
        item = p_item
        def = p_def
        texture = null
        if p_def != null and p_def.sprite_path != "":
                texture = SpriteLoader.load_sprite(p_def.sprite_path)
        queue_redraw()


## Анимация появления (предмет из генератора).
func pop_in() -> void:
        pivot_offset = size * 0.5
        scale = Vector2(0.2, 0.2)
        modulate = Color(1.0, 1.0, 1.0, 0.0)
        _appearance = create_tween()
        var tw := _appearance
        tw.tween_property(self, "scale", Vector2(1.06, 1.06), 0.18) \
                .set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
        tw.parallel().tween_property(self, "modulate:a", 1.0, 0.12)
        tw.tween_property(self, "scale", Vector2.ONE, 0.08)


## Меняется только прямоугольник рисунка. Геометрия Control остаётся прежней.
func stop_pop() -> void:
        if _appearance != null:
                _appearance.kill()
                _appearance = null
        scale = Vector2.ONE
        modulate.a = 1.0
        merge_factor = 1.0


func pop_merge() -> void:
        # place_item уже вызвал pop_in в том же стеке, до первого кадра.
        stop_pop()
        _appearance = create_tween()
        _appearance.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
        _appearance.tween_property(self, "merge_factor", 1.06, 0.09)
        _appearance.tween_property(self, "merge_factor", 1.0, 0.13)


func _draw() -> void:
        var available := size - Vector2(4.0, 4.0)
        var content_size := available * merge_factor * clampf(fill_ratio, 0.1, 1.0)
        var box := Rect2((size - content_size) * 0.5, content_size)
        if texture != null:
                var display_texture := AppTheme.trimmed_texture(texture) if trim_transparent else texture
                var ts := display_texture.get_size()
                if ts.x > 0.5 and ts.y > 0.5:
                        var sc: float = minf(box.size.x / ts.x, box.size.y / ts.y)
                        var dsize := ts * sc
                        draw_texture_rect(display_texture, Rect2(box.get_center() - dsize * 0.5, dsize), false)
                        return
        _draw_placeholder(box)


func _draw_placeholder(box: Rect2) -> void:
        var hue := _hue()
        var level := 1
        if def != null:
                level = def.level
        draw_style_box(AppTheme.item_placeholder_box(hue, level), box)
        var f := get_theme_default_font()
        if f == null:
                return
        # компактный режим (иконки требований): только номер уровня
        if box.size.y < 56.0:
                var fs_small := clampi(int(box.size.y * 0.42), 12, 24)
                if def != null:
                        draw_string(
                                        f,
                                        Vector2(box.position.x, box.get_center().y + fs_small * 0.4),
                                        str(def.level),
                                        HORIZONTAL_ALIGNMENT_CENTER,
                                        box.size.x,
                                        fs_small,
                                        Color(0.31, 0.2, 0.18, 0.9)
                        )
                return
        var lines := _placeholder_lines()
        var fs := _fit_font_size(f, lines, box.size.x - 6.0)
        var lh := float(fs) + 2.0
        var total := lh * float(lines.size())
        var cy := box.get_center().y - total * 0.5
        for i in range(lines.size()):
                var line: String = _clip_to_width(f, lines[i], box.size.x - 6.0, fs)
                draw_string(
                                f,
                                Vector2(box.position.x, cy + lh * float(i) + fs),
                                line,
                                HORIZONTAL_ALIGNMENT_CENTER,
                                box.size.x,
                                fs,
                                AppTheme.COLOR_TEXT
                )
        # маленький номер уровня в углу
        if def != null:
                var badge: String = str(def.level)
                draw_string(
                                f,
                                Vector2(box.position.x + 2.0, box.position.y + box.size.y - 3.0),
                                badge,
                                HORIZONTAL_ALIGNMENT_RIGHT,
                                box.size.x - 6.0,
                                11,
                                Color(0.31, 0.2, 0.18, 0.85)
                )


## Подбор размера шрифта так, чтобы самая длинная строка вошла в ширину.
func _fit_font_size(f: Font, lines: PackedStringArray, max_width: float) -> int:
        var fs := 15
        while fs > 9:
                var widest := 0.0
                for line in lines:
                        widest = maxf(widest, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x)
                if widest <= max_width:
                        break
                fs -= 1
        return fs


## Обрезка строки с многоточием, если она всё ещё шире доступного места.
func _clip_to_width(f: Font, line: String, max_width: float, fs: int) -> String:
        if line == "" or f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x <= max_width:
                return line
        var text := line
        while text.length() > 1 \
                        and f.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x > max_width:
                text = text.substr(0, text.length() - 1)
        return text + "…"


## Оттенок заглушки: явное значение из определения (одинаковое внутри
## цепочки) или автоподбор по имени цепочки.
func _hue() -> float:
        if def == null:
                return 0.08
        if def.placeholder_hue >= 0.0:
                return def.placeholder_hue
        if def.chain != "":
                return float(abs(hash(def.chain)) % 360) / 360.0
        return 0.08


func _placeholder_lines() -> PackedStringArray:
        if def == null:
                var unknown := PackedStringArray()
                unknown.append("?")
                return unknown
        return def.placeholder_lines()
