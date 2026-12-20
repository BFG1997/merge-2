class_name UiCloseButton
extends Button

const BUTTON_SIZE := Vector2(64.0, 56.0)
const ICON_SIZE := 40.0


func _ready() -> void:
        custom_minimum_size = BUTTON_SIZE
        size = BUTTON_SIZE
        text = ""
        mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
        AppTheme.apply_button(self, "secondary")
        var center := CenterContainer.new()
        center.name = "Center"
        center.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(center)
        center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var icon := AppTheme.make_icon("icon_close", ICON_SIZE)
        icon.name = "Icon"
        center.add_child(icon)
