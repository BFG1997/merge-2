class_name AppTheme
extends RefCounted
## Программная тема «уютной мастерской»: тёплые светлые поверхности,
## терракотовые, шалфейные, золотые, персиковые и голубые цветовые роли.

const COLOR_BG := Color("#F4EBDD")
const COLOR_TEXT := Color("#4A372C")
const COLOR_TEXT_SOFT := Color("#70584A")
const COLOR_ACCENT := Color("#C87555")
const COLOR_ACCENT_DARK := Color("#8F553E")
const COLOR_PRIMARY := Color("#AD573B")
const COLOR_PRIMARY_HOVER := Color("#B35C3F")
const COLOR_TEXT_ON_ACCENT := Color.WHITE
const COLOR_GOLD := Color("#C9942B")
const COLOR_GOLD_DARK := Color("#80601F")
const COLOR_GREEN := Color("#829873")
const COLOR_SAGE := COLOR_GREEN
const COLOR_SAGE_LIGHT := Color("#EEF2E5")
const COLOR_PANEL := Color("#FFF8EB")
const COLOR_PANEL_BORDER := Color("#D8C7AF")
const COLOR_SECONDARY := Color("#F2E6D6")
const COLOR_DISABLED := Color("#E6DACB")
const COLOR_DANGER := Color("#A96355")
const COLOR_DANGER_DARK := Color("#78463C")
const COLOR_SHADOW := Color(0.24, 0.15, 0.10, 0.16)

# UI Polish 3: цветовые роли поверх исходной тёплой палитры.
const COLOR_BG_TOP := Color("#FFF7EC")
const COLOR_BG_BOTTOM := Color("#F2E3D2")
const COLOR_CARD := Color("#FFFCF5")
const COLOR_REQUIREMENT := Color("#F7F1E7")
const COLOR_REWARD := Color("#FFF3D5")
const COLOR_PEACH := Color("#F7DFCF")
const COLOR_PEACH_PRESSED := Color("#EDC9B4")
const COLOR_SKY := Color("#E4F0F2")
const COLOR_SKY_BORDER := Color("#87AEB5")
const COLOR_SKY_PRESSED := Color("#CFE3E7")
const COLOR_GOLD_LIGHT := Color("#FBE9BC")
const COLOR_GOLD_PRESSED := Color("#EFD38B")
const COLOR_SUCCESS := Color("#607D52")
const COLOR_SUCCESS_DARK := Color("#465F3C")
const COLOR_SUCCESS_PRESSED := Color("#536E47")
const COLOR_DISABLED_SAGE := Color("#E5E9DE")
const COLOR_INFO_BORDER := Color("#C7D2C0")
const COLOR_CELL_A := Color("#F8EFDF")
const COLOR_CELL_B := Color("#F2E6D4")
const COLOR_CELL_BORDER := Color("#DECBAE")
const COLOR_BOARD := Color("#E6D2B6")
const COLOR_BOARD_BORDER := Color("#C7A983")

const BUTTON_RADIUS := 14
const PANEL_RADIUS := 16
const MODAL_RADIUS := 18
const BORDER_WIDTH := 2
const FONT_MODAL_TITLE := 26
const FONT_PANEL_TITLE := 30
const FONT_BODY := 26
const FONT_SECONDARY := 20
const FONT_NUMERIC := 26
const FONT_LEVEL := 18

static var _box_cache: Dictionary = {}
static var _icon_size_cache: Dictionary = {}
static var _texture_size_cache: Dictionary = {}
static var _trimmed_texture_cache: Dictionary = {}


static func make_default() -> Theme:
        var t := Theme.new()
        t.default_font = default_font()
        t.default_font_size = FONT_BODY
        t.set_color("font_color", "Label", COLOR_TEXT)
        var sample := Button.new()
        apply_button(sample)
        for state in ["normal", "hover", "pressed", "focus", "disabled"]:
                t.set_stylebox(state, "Button", sample.get_theme_stylebox(state))
        for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
                t.set_color(state, "Button", sample.get_theme_color(state))
        sample.free()
        t.set_stylebox("panel", "PanelContainer", panel_style("card"))
        t.set_stylebox("panel", "AcceptDialog", panel_style("modal"))
        t.set_color("title_color", "Window", COLOR_TEXT)
        return t


static func default_font() -> Font:
        if ResourceLoader.exists("res://assets/ui/fonts/DejaVuSans.ttf"):
                var res: Resource = load("res://assets/ui/fonts/DejaVuSans.ttf")
                if res is Font:
                        return res
        var sf := SystemFont.new()
        sf.font_names = ["DejaVu Sans", "Noto Sans", "Verdana", "Arial"]
        return sf


static func bold_font() -> Font:
        if ResourceLoader.exists("res://assets/ui/fonts/DejaVuSans-Bold.ttf"):
                var res: Resource = load("res://assets/ui/fonts/DejaVuSans-Bold.ttf")
                if res is Font:
                        return res
        return default_font()


static func icon(icon_name: String) -> Texture2D:
        return SpriteLoader.load_sprite("res://assets/ui/icons/%s.png" % icon_name)


static func icon_with_size(icon_name: String, side: int) -> Texture2D:
        var key := "%s:%d" % [icon_name, side]
        if _icon_size_cache.has(key):
                return _icon_size_cache[key]
        var result := texture_with_size(icon(icon_name), side)
        if result != null:
                _icon_size_cache[key] = result
        return result


static func trimmed_texture(source: Texture2D) -> Texture2D:
        if source == null:
                return null
        var key := source.get_instance_id()
        if _trimmed_texture_cache.has(key):
                return _trimmed_texture_cache[key]
        var image := source.get_image()
        if image == null or image.is_empty():
                return source
        var used := image.get_used_rect()
        if used.size.x <= 0 or used.size.y <= 0:
                return source
        var result := source
        if used != Rect2i(Vector2i.ZERO, image.get_size()):
                result = ImageTexture.create_from_image(image.get_region(used))
        _trimmed_texture_cache[key] = result
        return result


static func texture_with_size(source: Texture2D, side: int) -> Texture2D:
        if source == null or side <= 0:
                return null
        var trimmed := trimmed_texture(source)
        var key := "%d:%d" % [trimmed.get_instance_id(), side]
        if _texture_size_cache.has(key):
                return _texture_size_cache[key]
        var image := trimmed.get_image()
        if image == null or image.is_empty():
                return null
        var factor := minf(float(side) / image.get_width(), float(side) / image.get_height())
        var scaled_size := Vector2i(maxi(1, roundi(image.get_width() * factor)),
                maxi(1, roundi(image.get_height() * factor)))
        image.resize(scaled_size.x, scaled_size.y, Image.INTERPOLATE_LANCZOS)
        var square := Image.create(side, side, false, Image.FORMAT_RGBA8)
        square.fill(Color.TRANSPARENT)
        square.blit_rect(image, Rect2i(Vector2i.ZERO, scaled_size), (Vector2i(side, side) - scaled_size) / 2)
        var result := ImageTexture.create_from_image(square)
        _texture_size_cache[key] = result
        return result


static func configure_button(button: Button, icon_name: String, text: String = "", icon_size: int = 52) -> void:
        apply_button(button)
        button.text = text
        var texture := icon_with_size(icon_name, icon_size)
        if texture != null:
                button.icon = texture
                button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
                button.add_theme_constant_override("icon_max_width", icon_size)
                button.add_theme_constant_override("h_separation", 8)


static func apply_button(button: Button, variant: String = "primary", selected: bool = false) -> void:
        button.set_meta("theme_variant", variant)
        button.set_meta("theme_selected", selected)
        for state in ["normal", "hover", "pressed", "disabled"]:
                var colors := _button_colors(variant, state, selected)
                var border_width := 3 if selected and state != "disabled" else BORDER_WIDTH
                var style: StyleBoxFlat
                if state in ["normal", "hover"]:
                        style = soft_box(colors.bg, colors.border, border_width, BUTTON_RADIUS, 2, 2)
                else:
                        style = flat_box(colors.bg, colors.border, border_width, BUTTON_RADIUS)
                button.add_theme_stylebox_override(state, style)
        button.add_theme_stylebox_override("focus",
                flat_box(Color(0, 0, 0, 0), COLOR_SAGE, 3, BUTTON_RADIUS))
        var normal := _button_colors(variant, "normal", selected)
        var hover := _button_colors(variant, "hover", selected)
        var pressed := _button_colors(variant, "pressed", selected)
        var disabled := _button_colors(variant, "disabled", selected)
        button.add_theme_color_override("font_color", normal.font)
        button.add_theme_color_override("font_hover_color", hover.font)
        button.add_theme_color_override("font_pressed_color", pressed.font)
        button.add_theme_color_override("font_focus_color", normal.font)
        button.add_theme_color_override("font_disabled_color", disabled.font)
        if not button.has_meta("theme_press_connected"):
                button.set_meta("theme_press_connected", true)
                button.pressed.connect(_animate_button_press.bind(button))


static func _animate_button_press(button: Button) -> void:
        if not is_instance_valid(button):
                return
        var previous: Variant = button.get_meta("press_tween") if button.has_meta("press_tween") else null
        if previous is Tween and (previous as Tween).is_valid():
                (previous as Tween).kill()
        button.modulate = Color(0.94, 0.94, 0.94, 1.0)
        var tween := button.create_tween()
        button.set_meta("press_tween", tween)
        tween.tween_property(button, "modulate", Color.WHITE, 0.16) \
                .set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


static func set_button_selected(button: Button, selected: bool) -> void:
        apply_button(button, String(button.get_meta("theme_variant", "primary")), selected)


static func _button_colors(variant: String, state: String, selected: bool = false) -> Dictionary:
        if state == "disabled":
                if variant == "success":
                        return {"bg": COLOR_DISABLED_SAGE, "border": COLOR_INFO_BORDER, "font": COLOR_TEXT_SOFT}
                return {"bg": COLOR_DISABLED, "border": COLOR_PANEL_BORDER, "font": COLOR_TEXT_SOFT}
        if selected:
                match state:
                        "hover":
                                return {"bg": Color("#E4ECD9"), "border": COLOR_SAGE, "font": COLOR_TEXT}
                        "pressed":
                                return {"bg": Color("#D9E4CC"), "border": COLOR_SAGE, "font": COLOR_TEXT}
                return {"bg": COLOR_SAGE_LIGHT, "border": COLOR_SAGE, "font": COLOR_TEXT}
        if variant == "secondary":
                match state:
                        "hover":
                                return {"bg": COLOR_SAGE_LIGHT, "border": COLOR_ACCENT_DARK, "font": COLOR_TEXT}
                        "pressed":
                                return {"bg": Color("#E4D6C4"), "border": COLOR_ACCENT_DARK, "font": COLOR_TEXT}
                return {"bg": COLOR_PANEL, "border": COLOR_ACCENT_DARK, "font": COLOR_TEXT}
        if variant == "destructive":
                match state:
                        "hover":
                                return {"bg": COLOR_DANGER.lightened(0.07), "border": COLOR_DANGER_DARK, "font": COLOR_TEXT_ON_ACCENT}
                        "pressed":
                                return {"bg": COLOR_DANGER_DARK, "border": COLOR_DANGER_DARK, "font": COLOR_TEXT_ON_ACCENT}
                return {"bg": COLOR_DANGER, "border": COLOR_DANGER_DARK, "font": COLOR_TEXT_ON_ACCENT}
        if variant == "success":
                match state:
                        "hover":
                                return {"bg": COLOR_SUCCESS.lightened(0.08), "border": COLOR_SUCCESS_DARK, "font": COLOR_TEXT_ON_ACCENT}
                        "pressed":
                                return {"bg": COLOR_SUCCESS_PRESSED, "border": COLOR_SUCCESS_DARK, "font": COLOR_TEXT_ON_ACCENT}
                return {"bg": COLOR_SUCCESS, "border": COLOR_SUCCESS_DARK, "font": COLOR_TEXT_ON_ACCENT}
        var light_variants := {
                "peach": [COLOR_PEACH, COLOR_ACCENT_DARK, COLOR_PEACH_PRESSED],
                "sky": [COLOR_SKY, COLOR_SKY_BORDER, COLOR_SKY_PRESSED],
                "gold": [COLOR_GOLD_LIGHT, COLOR_GOLD, COLOR_GOLD_PRESSED],
        }
        if light_variants.has(variant):
                var colors: Array = light_variants[variant]
                var base: Color = colors[0]
                match state:
                        "hover":
                                return {"bg": base.lightened(0.06), "border": colors[1], "font": COLOR_TEXT}
                        "pressed":
                                return {"bg": colors[2], "border": colors[1], "font": COLOR_TEXT}
                return {"bg": colors[0], "border": colors[1], "font": COLOR_TEXT}
        match state:
                "hover":
                        return {"bg": COLOR_PRIMARY_HOVER, "border": COLOR_ACCENT_DARK, "font": COLOR_TEXT_ON_ACCENT}
                "pressed":
                        return {"bg": COLOR_ACCENT_DARK, "border": COLOR_ACCENT_DARK, "font": COLOR_TEXT_ON_ACCENT}
        return {"bg": COLOR_PRIMARY, "border": COLOR_ACCENT_DARK, "font": COLOR_TEXT_ON_ACCENT}


static func apply_label(label: Label, role: String = "body", preserve_size: int = 0) -> void:
        var font_size := FONT_BODY
        var color := COLOR_TEXT
        var font := default_font()
        match role:
                "modal_title":
                        font_size = FONT_MODAL_TITLE
                "panel_title":
                        font_size = FONT_PANEL_TITLE
                "customer":
                        font_size = 22
                "item_name":
                        font_size = 24
                "secondary":
                        font_size = FONT_SECONDARY
                        color = COLOR_TEXT_SOFT
                "numeric":
                        font_size = FONT_NUMERIC
                        font = bold_font()
                "level":
                        font_size = FONT_LEVEL
                        color = COLOR_TEXT_SOFT
        if preserve_size > 0:
                font_size = preserve_size
        label.add_theme_font_override("font", font)
        label.add_theme_font_size_override("font_size", font_size)
        label.add_theme_color_override("font_color", color)


static func panel_style(variant: String = "card") -> StyleBoxFlat:
        match variant:
                "light":
                        return flat_box(COLOR_PANEL, COLOR_PANEL_BORDER, BORDER_WIDTH, PANEL_RADIUS)
                "modal":
                        return soft_box(COLOR_PANEL, COLOR_PANEL_BORDER, BORDER_WIDTH, MODAL_RADIUS, 5, 3)
                "header":
                        return flat_box(COLOR_ACCENT_DARK, COLOR_ACCENT_DARK, BORDER_WIDTH, PANEL_RADIUS)
                "order":
                        return soft_box(COLOR_CARD, COLOR_PANEL_BORDER, BORDER_WIDTH, PANEL_RADIUS, 5, 3)
                "info":
                        return soft_box(COLOR_CARD, COLOR_INFO_BORDER, BORDER_WIDTH, PANEL_RADIUS, 4, 2)
                "requirements":
                        return flat_box(COLOR_REQUIREMENT, COLOR_PANEL_BORDER, 1, 10)
                "rewards":
                        return flat_box(COLOR_REWARD, COLOR_GOLD_LIGHT, 1, 9)
                "generator_ready":
                        return flat_box(COLOR_SAGE_LIGHT, COLOR_INFO_BORDER, 1, 10)
                "generator_rest":
                        return flat_box(COLOR_SECONDARY, COLOR_PANEL_BORDER, 1, 10)
                "avatar_peach":
                        return flat_box(COLOR_PEACH, COLOR_ACCENT, 2, 24)
                "avatar_sky":
                        return flat_box(COLOR_SKY, COLOR_SKY_BORDER, 2, 24)
        return soft_box(COLOR_PANEL, COLOR_PANEL_BORDER, BORDER_WIDTH, PANEL_RADIUS, 3, 2)


static func apply_panel(panel: PanelContainer, variant: String = "card") -> void:
        panel.add_theme_stylebox_override("panel", panel_style(variant))


static func make_icon(icon_name: String, side: float = 28.0) -> TextureRect:
        return make_texture_icon(icon(icon_name), side)


static func make_texture_icon(texture: Texture2D, side: float = 28.0) -> TextureRect:
        var view := TextureRect.new()
        view.texture = texture_with_size(texture, int(side))
        view.custom_minimum_size = Vector2(side, side)
        view.size = Vector2(side, side)
        view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
        view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        view.mouse_filter = Control.MOUSE_FILTER_IGNORE
        return view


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


static func soft_box(bg: Color, border: Color, border_w: int, radius: int,
                shadow_size: int = 3, shadow_y: int = 2) -> StyleBoxFlat:
        var sb := flat_box(bg, border, border_w, radius).duplicate() as StyleBoxFlat
        sb.shadow_color = COLOR_SHADOW
        sb.shadow_size = shadow_size
        sb.shadow_offset = Vector2(0.0, float(shadow_y))
        return sb


static func item_placeholder_box(hue: float, level: int) -> StyleBoxFlat:
        var l: float = clampf(0.86 - 0.12 * float(level - 1), 0.5, 0.9)
        var bg := Color.from_hsv(hue, 0.45, l)
        var border := Color.from_hsv(hue, 0.5, maxf(l - 0.35, 0.25), 1.0)
        return flat_box(bg, border, 2, 12)
