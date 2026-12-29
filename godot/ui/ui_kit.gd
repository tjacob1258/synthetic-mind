extends RefCounted
## The interface's look, and short ways to build common controls.

const TEXT := Color(0.88, 0.91, 0.98)
const MUTED := Color(0.62, 0.68, 0.82)
const ACCENT := Color("#6F8CFF")
const ERROR := Color("#FF8A8A")


static func theme() -> Theme:
	var result := Theme.new()
	result.default_font_size = 15
	for type: String in ["Label", "Button", "LineEdit", "CheckBox", "ItemList", "OptionButton", "RichTextLabel"]:
		result.set_color("font_color", type, TEXT)
	result.set_color("default_color", "RichTextLabel", TEXT)
	result.set_stylebox("panel", "PanelContainer", _box(Color(0.045, 0.06, 0.12, 0.97), 10, 14, Color(0.3, 0.38, 0.62, 0.4)))
	for type: String in ["Button", "OptionButton"]:
		result.set_stylebox("normal", type, _box(Color(0.13, 0.17, 0.3), 6, 9))
		result.set_stylebox("hover", type, _box(Color(0.19, 0.25, 0.43), 6, 9))
		result.set_stylebox("pressed", type, _box(Color(0.27, 0.35, 0.65), 6, 9))
		result.set_stylebox("disabled", type, _box(Color(0.09, 0.11, 0.18), 6, 9))
		result.set_color("font_disabled_color", type, Color(MUTED, 0.5))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		result.set_stylebox(state, "CheckBox", StyleBoxEmpty.new())
	for color: String in ["font_pressed_color", "checkbox_checked_color", "checkbox_unchecked_color"]:
		result.set_color(color, "CheckBox", TEXT)
	result.set_stylebox("panel", "TabContainer", _box(Color.TRANSPARENT, 0, 10))
	var window := _box(Color(0.07, 0.09, 0.17), 10, 14, Color(0.3, 0.38, 0.62, 0.7))
	result.set_stylebox("panel", "AcceptDialog", _box(Color(0.07, 0.09, 0.17), 0, 14))
	# The border also has to cover the title bar above the content.
	window.expand_margin_top = 34
	window.set_expand_margin(SIDE_LEFT, 2)
	window.set_expand_margin(SIDE_RIGHT, 2)
	window.set_expand_margin(SIDE_BOTTOM, 2)
	result.set_stylebox("embedded_border", "Window", window)
	result.set_stylebox("embedded_unfocused_border", "Window", window)
	result.set_stylebox("normal", "LineEdit", _box(Color(0.02, 0.03, 0.07), 6, 9, Color(0.3, 0.38, 0.62, 0.6)))
	result.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0), 6, 9, ACCENT))
	result.set_color("font_placeholder_color", "LineEdit", Color(MUTED, 0.75))
	result.set_stylebox("panel", "ItemList", _box(Color(0.02, 0.03, 0.07), 6, 5))
	result.set_stylebox("background", "ProgressBar", _box(Color(0.02, 0.03, 0.07), 4, 0))
	result.set_stylebox("fill", "ProgressBar", _box(ACCENT, 4, 0))
	result.set_constant("separation", "VBoxContainer", 8)
	result.set_constant("separation", "HBoxContainer", 8)
	return result


static func label(text: String, color: Color = TEXT, size: int = 15, wrap: bool = false) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_color_override("font_color", color)
	result.add_theme_font_size_override("font_size", size)
	if wrap:
		result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result


## A label that shortens long text instead of growing.
static func short_label(text: String, width: float, size: int = 15) -> Label:
	var result := label(text, TEXT, size)
	result.custom_minimum_size.x = width
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return result


static func heading(text: String) -> Label:
	return label(text, MUTED, 13)


## Buttons never take the keyboard, so W A S D keep moving the camera.
static func button(text: String, action: Callable, tip: String = "") -> Button:
	var result := Button.new()
	result.text = text
	result.tooltip_text = tip
	result.focus_mode = Control.FOCUS_ACCESSIBILITY
	result.pressed.connect(action)
	return result


## A text field that gives the keyboard back after Enter or Escape.
static func field(placeholder: String, submitted: Callable) -> LineEdit:
	var result := LineEdit.new()
	result.placeholder_text = placeholder
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.text_submitted.connect(func(text: String) -> void:
		result.release_focus()
		submitted.call(text))
	result.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel"):
			result.release_focus())
	return result


static func bar() -> ProgressBar:
	var result := ProgressBar.new()
	result.max_value = 1.0
	result.step = 0.001
	result.show_percentage = false
	result.custom_minimum_size = Vector2(0, 8)
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return result


static func row(children: Array) -> HBoxContainer:
	var result := HBoxContainer.new()
	for child: Control in children:
		result.add_child(child)
	return result


static func fill(control: Control) -> Control:
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return control


## A question or form that removes itself when closed.
static func dialog(owner: Node, title: String, action_name: String, text: String = "") -> ConfirmationDialog:
	var result := ConfirmationDialog.new()
	result.theme = theme()
	result.title = title
	result.ok_button_text = action_name
	result.dialog_text = text
	result.visibility_changed.connect(func() -> void:
		if not result.visible:
			result.queue_free())
	owner.add_child(result)
	return result


## A panel that keeps clicks and scrolling away from the camera.
static func panel(content: Control) -> PanelContainer:
	var result := PanelContainer.new()
	result.mouse_force_pass_scroll_events = false
	result.add_child(content)
	return result


static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func _box(color: Color, radius: int, margin: int, border: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var result := StyleBoxFlat.new()
	result.bg_color = color
	result.set_corner_radius_all(radius)
	result.set_content_margin_all(margin)
	if margin > 0 and margin < 12:
		result.content_margin_top = margin * 0.55
		result.content_margin_bottom = margin * 0.55
	if border.a > 0.0:
		result.set_border_width_all(1)
		result.border_color = border
	return result
