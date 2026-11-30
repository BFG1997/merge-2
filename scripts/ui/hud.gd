class_name Hud
extends Control
## Верхняя панель: уровень, опыт, монеты, звёзды, кнопка «Меню».

signal settings_requested

var level_label: Label
var xp_label: Label
var coins_label: Label
var stars_label: Label
var settings_button: Button

var _pulses: Dictionary = {}


func _ready() -> void:
        mouse_filter = MOUSE_FILTER_IGNORE
        custom_minimum_size = Vector2(0.0, 64.0)

        var row := HBoxContainer.new()
        row.set_anchors_preset(Control.PRESET_FULL_RECT)
        row.add_theme_constant_override("separation", 12)
        row.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(row)

        level_label = _make_label()
        xp_label = _make_label()
        coins_label = _make_label()
        stars_label = _make_label()
        stars_label.add_theme_color_override("font_color", AppTheme.COLOR_GOLD)

        var spacer := Control.new()
        spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        spacer.mouse_filter = MOUSE_FILTER_IGNORE

        settings_button = Button.new()
        settings_button.text = Loc.t("hud.settings")
        settings_button.custom_minimum_size = Vector2(132.0, 56.0)
        settings_button.pressed.connect(_on_settings_pressed)

        row.add_child(level_label)
        row.add_child(xp_label)
        row.add_child(spacer)
        row.add_child(stars_label)
        row.add_child(coins_label)
        row.add_child(settings_button)

        GameState.player.changed.connect(_on_player_changed)
        _on_player_changed()


func get_coins_position() -> Vector2:
        return coins_label.global_position + coins_label.size * 0.5


func pulse_coins() -> void:
        _pulse(coins_label)
        _pulse(xp_label)
        _pulse(stars_label)


func _on_settings_pressed() -> void:
        settings_requested.emit()


func _on_player_changed() -> void:
        level_label.text = Loc.t("hud.level") % GameState.player.level
        xp_label.text = Loc.t("hud.xp") % GameState.player.xp
        coins_label.text = Loc.t("hud.coins") % GameState.player.coins
        stars_label.text = Loc.t("hud.stars") % GameState.player.stars


func _make_label() -> Label:
        var l := Label.new()
        l.mouse_filter = MOUSE_FILTER_IGNORE
        l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        return l


func _pulse(l: Label) -> void:
        if _pulses.has(l) and _pulses[l] is Tween and (_pulses[l] as Tween).is_valid():
                (_pulses[l] as Tween).kill()
        var tw := l.create_tween()
        _pulses[l] = tw
        tw.tween_property(l, "modulate", Color(1.7, 1.3, 0.7), 0.1)
        tw.tween_property(l, "modulate", Color.WHITE, 0.3)
