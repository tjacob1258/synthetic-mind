extends VBoxContainer
## Give the mind a picture, see what it recognizes, and teach it.

const UiKit := preload("res://ui/ui_kit.gd")
const DrawingPad := preload("res://ui/drawing_pad.gd")
const MindController := preload("res://app/mind_controller.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const StarterMind := preload("res://app/starter_mind.gd")
const FORMATS: Array[String] = ["png", "jpg", "jpeg", "webp", "bmp", "tga", "svg"]
const GUESSES := 3

signal message(text: String, is_error: bool)

var pad := DrawingPad.new()
var name_field: LineEdit
var look_button: Button
var teach_button: Button

var _controller: MindController
var _drawings := StarterMind.drawings()
var _verdict := UiKit.label("", UiKit.TEXT, 18, true)
var _guesses := VBoxContainer.new()
var _undo_button: Button
var _files := FileDialog.new()


func setup(controller: MindController) -> void:
	_controller = controller
	add_child(UiKit.heading("PICTURE"))
	pad.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(pad)
	_undo_button = UiKit.button("Undo", pad.undo)
	pad.changed.connect(func() -> void: _undo_button.disabled = not pad.can_undo())
	_undo_button.disabled = true
	add_child(UiKit.row([
		UiKit.fill(UiKit.button("Open image", _files.popup_centered_ratio.bind(0.6), "Or drop an image file anywhere on the window")),
		_undo_button, UiKit.button("Clear", pad.clear)]))

	var starters := HFlowContainer.new()
	for i in _drawings.size():
		var starter: String = _drawings.keys()[i]
		var button := UiKit.button(starter, show_starter.bind(starter), "Key %d" % (i + 1))
		button.add_theme_font_size_override("font_size", 13)
		starters.add_child(button)
	add_child(UiKit.heading("STARTER DRAWINGS"))
	add_child(starters)

	look_button = UiKit.button("Show to the mind", look)
	add_child(look_button)
	add_child(_verdict)
	add_child(_guesses)

	add_child(UiKit.heading("TEACH"))
	name_field = UiKit.field("What is this?", func(_text: String) -> void: teach())
	teach_button = UiKit.button("Teach", teach, "Learn this picture under the name you typed")
	add_child(UiKit.row([name_field, teach_button]))

	_files.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_files.access = FileDialog.ACCESS_FILESYSTEM
	_files.use_native_dialog = true
	_files.title = "Open image"
	_files.filters = [", ".join(FORMATS.map(func(format: String) -> String: return "*." + format)) + ";Images"]
	_files.file_selected.connect(open_file)
	add_child(_files)

	controller.engine.perceived.connect(_on_perceived)
	controller.engine.state_replaced.connect(_reset)
	controller.picture_taught.connect(_on_taught)
	_reset()


func open_file(path: String) -> void:
	if path.get_extension().to_lower() not in FORMATS:
		message.emit("Can't open .%s files. Use PNG, JPEG, WebP, BMP, TGA or SVG." % path.get_extension(), true)
		return
	var image := Image.new()
	if image.load(path) != OK or image.is_empty():
		message.emit("Could not read %s as an image." % path.get_file(), true)
		return
	pad.set_picture(image)
	look()


func show_starter(starter: String) -> void:
	var values := Drawing.render(_drawings[starter])
	if _controller.show_picture(values):
		pad.set_values(values)


func show_starter_number(index: int) -> void:
	if index < _drawings.size():
		show_starter(_drawings.keys()[index])


func look() -> void:
	_controller.show_picture(pad.values())


func teach() -> void:
	if name_field.text.strip_edges() == "":
		message.emit("Type a name for the picture first.", true)
		name_field.grab_focus()
		return
	_controller.teach_picture(name_field.text, pad.values())


func _process(_delta: float) -> void:
	look_button.disabled = _controller.is_busy()
	teach_button.disabled = look_button.disabled


func _on_taught(label: String, object_id: String) -> void:
	if object_id != "":
		var examples: int = _controller.engine.find_concept(label).examples_seen
		message.emit("Learned \"%s\" (%d example%s)." % [label, examples, "" if examples == 1 else "s"], false)
		name_field.clear()


func _on_perceived(result: PerceptionResult) -> void:
	UiKit.clear(_guesses)
	if result.is_blank():
		_verdict.text = "I can't find any clear shapes."
		return
	var state := _controller.engine.state
	if result.recognized.is_empty():
		_verdict.text = "Not recognized."
	else:
		_verdict.text = "Recognized: " + ", ".join(result.recognized.map(func(id: String) -> String: return state.recognizers[id].label))
	var ids := result.concepts.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return result.concepts[a] > result.concepts[b])
	for id: String in ids.slice(0, GUESSES):
		var bar := UiKit.bar()
		bar.value = result.concepts[id]
		var name_label := UiKit.short_label(state.recognizers[id].label, 90)
		var percent := UiKit.label("%d%%" % roundi(result.concepts[id] * 100), UiKit.MUTED)
		percent.custom_minimum_size.x = 42
		percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_guesses.add_child(UiKit.row([name_label, bar, percent]))


func _reset() -> void:
	UiKit.clear(_guesses)
	_verdict.text = "Draw something, open an image or pick a starter drawing."
