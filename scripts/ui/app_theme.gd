class_name AppTheme
extends RefCounted
## Программная тема оформления «уютной мастерской»: тёплая кремово-
## коричневая палитра, скругления, крупные кнопки. Стили кэшируются.

const COLOR_BG := Color("#F4EBDD")
const COLOR_TEXT := Color("#4E342E")
const COLOR_TEXT_SOFT := Color("#8D7B6F")
const COLOR_ACCENT := Color("#C97B5A")
const COLOR_ACCENT_DARK := Color("#8C4F35")
const COLOR_TEXT_ON_ACCENT := Color("#FFF8F0")
const COLOR_GOLD := Color("#C9942B")
const COLOR_GREEN := Color("#7FA653")

static var _box_cache: Dictionary = {}


static func make_default() -> Theme:
        var t := Theme.new()
        t.default_font = default_font()
        t.default_font_size = 26
        t.set_color("font_color", "Label", COLOR_TEXT)
        # Кнопки
        t.set_stylebox("normal", "Button", flat_box(COLOR_ACCENT, COLOR_ACCENT_DARK, 2, 14))
        t.set_stylebox("hover", "Button", flat_box(Color("#D28A69"), COLOR_ACCENT_DARK, 2, 14))
        t.set_stylebox("pressed", "Button", flat_box(COLOR_ACCENT_DARK, COLOR_ACCENT_DARK, 2, 14))
        t.set_stylebox("disabled", "Button", flat_box(Color("#E8CDBE"), Color("#D9BCA9"), 2, 14))
        t.set_stylebox("focus", "Button", flat_box(Color(0, 0, 0, 0), COLOR_ACCENT, 3, 14))
        t.set_color("font_color", "Button", COLOR_TEXT_ON_ACCENT)
        t.set_color("font_hover_color", "Button", COLOR_TEXT_ON_ACCENT)
        t.set_color("font_pressed_color", "Button", COLOR_TEXT_ON_ACCENT)
        t.set_color("font_disabled_color", "Button", Color("#B08066"))
        # Панели-карточки
        t.set_stylebox("panel", "PanelContainer", flat_box(Color("#FFF7EA"), Color("#E3D2BB"), 2, 18))
        # Диалоги
        t.set_stylebox("panel", "AcceptDialog", flat_box(Color("#FFF7EA"), Color("#E3D2BB"), 2, 18))
        t.set_color("title_color", "Window", COLOR_TEXT)
        return t


static func default_font() -> Font:
        if ResourceLoader.exists("res://assets/ui/fonts/DejaVuSans.ttf"):
                var res: Resource = load("res://assets/ui/fonts/DejaVuSans.ttf")
                if res is Font:
                        return res
        # запасной вариант: системный шрифт с поддержкой кириллицы
        var sf := SystemFont.new()
        sf.font_names = ["DejaVu Sans", "Noto Sans", "Verdana", "Arial"]
        return sf


static func icon(icon_name: String) -> Texture2D:
        return SpriteLoader.load_sprite("res://assets/ui/icons/%s.png" % icon_name)


static func configure_button(button: Button, icon_name: String, text: String = "") -> void:
        button.text = text
        var texture := icon(icon_name)
        if texture != null:
                button.icon = texture
                button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
                button.add_theme_constant_override("icon_max_width", 48)
                button.add_theme_constant_override("h_separation", 8)


static func make_icon(icon_name: String, side: float = 28.0) -> TextureRect:
        var view := TextureRect.new()
        view.texture = icon(icon_name)
        view.custom_minimum_size = Vector2(side, side)
        view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        view.mouse_filter = Control.MOUSE_FILTER_IGNORE
        return view


## StyleBoxFlat с кэшем (одинаковые боксы не пересоздаются).
static func flat_box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
        var key := "%s_%s_%d_%d" % [bg.to_html(false), border.to_html(false), border_w, radius]
        if _box_cache.has(key):
                return _box_cache[key]
        var sb := StyleBoxFlat.new()
        sb.bg_color = bg
        sb.border_color = border
        sb.set_border_width_all(border_w)
        sb.set_corner_radius_all(radius)
        sb.set_content_margin_all(0)
        _box_cache[key] = sb
        return sb


## Заглушка предмета: цвет стабилен внутри цепочки, уровень затемняет оттенок.
static func item_placeholder_box(hue: float, level: int) -> StyleBoxFlat:
        var l: float = clampf(0.86 - 0.12 * float(level - 1), 0.5, 0.9)
        var bg := Color.from_hsv(hue, 0.45, l)
        var border := Color.from_hsv(hue, 0.5, maxf(l - 0.35, 0.25))
        return flat_box(bg, border, 2, 12)
