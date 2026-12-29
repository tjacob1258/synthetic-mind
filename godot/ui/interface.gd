extends CanvasLayer
## Puts the panels on screen and connects them to the engine, view and camera.

const UiKit := preload("res://ui/ui_kit.gd")
const PicturePanel := preload("res://ui/picture_panel.gd")
const NodePicker := preload("res://ui/node_picker.gd")
const DetailsPanel := preload("res://ui/details_panel.gd")
const MindBar := preload("res://ui/mind_bar.gd")
const DebugPanel := preload("res://ui/debug_panel.gd")
const MindController := preload("res://app/mind_controller.gd")
const MindSession := preload("res://app/mind_session.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const MindView := preload("res://view/mind_view.gd")
const SnapshotExport := preload("res://view/snapshot_export.gd")
const CameraRig := preload("res://view/camera_rig.gd")
const MARGIN := 14
const LEFT_WIDTH := 300
const RIGHT_WIDTH := 330
const MESSAGE_SECONDS := 5.0
const HELP := """Picture: draw, open or drop an image, then show it to the mind. To teach, type a name and press Teach.

Click a node to see its details. Double-click to go there.
Drag, or two fingers on a trackpad: turn
Scroll or pinch: zoom
Shift+drag, or W A S D Q E: move
F: switch between orbit and fly     H: whole mind
Space: pause     1 to 8: starter drawings
/: search     `: debug tools     Cmd+S: save

This is a simulation of pattern matching and association. It does not understand what it recognizes."""

var picture := PicturePanel.new()
var search := NodePicker.new()
var details := DetailsPanel.new()
var bar := MindBar.new()
var debug := DebugPanel.new()

var _controller: MindController
var _session: MindSession
var _view: MindView
var _camera: CameraRig
var _debug_box: PanelContainer
var _mind_name := UiKit.short_label("", 100, 20)
var _mind_heading := UiKit.heading("MIND")
var _export_files := FileDialog.new()
var _message := UiKit.label("", UiKit.TEXT, 16)
var _message_box: PanelContainer
var _message_left := 0.0
var _search_changed := false


func setup(controller: MindController, session: MindSession, view: MindView, camera: CameraRig) -> void:
	_controller = controller
	_session = session
	_view = view
	_camera = camera
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	add_child(root)

	bar.setup(controller, session)
	picture.setup(controller)
	search.always_open = true
	search.setup(controller.engine, view.colors(), "Search memories and patterns")
	details.setup(controller.engine, view.colors())
	debug.setup(controller)

	var top := UiKit.panel(bar)
	_place(root, top, Control.PRESET_TOP_WIDE, Vector2(0, MARGIN))
	top.offset_left = LEFT_WIDTH + MARGIN * 2
	top.offset_right = -RIGHT_WIDTH - MARGIN * 2
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	var left_column := VBoxContainer.new()
	left_column.add_child(_mind_heading)
	left_column.add_child(_mind_name)
	left_column.add_child(HSeparator.new())
	left_column.add_child(picture)
	var left := UiKit.panel(_scrolling(left_column))
	left.custom_minimum_size.x = LEFT_WIDTH
	_place(root, left, Control.PRESET_LEFT_WIDE, Vector2(MARGIN, MARGIN))
	var column := VBoxContainer.new()
	column.add_child(UiKit.heading("EXPLORE"))
	column.add_child(search)
	column.add_child(HSeparator.new())
	var scroll := _scrolling(details)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var right := UiKit.panel(column)
	right.custom_minimum_size.x = RIGHT_WIDTH
	_place(root, right, Control.PRESET_RIGHT_WIDE, Vector2(MARGIN, MARGIN))
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_debug_box = UiKit.panel(debug)
	_debug_box.visible = false
	root.add_child(_debug_box)
	_debug_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_debug_box.offset_left = LEFT_WIDTH + MARGIN * 2
	_debug_box.offset_right = -RIGHT_WIDTH - MARGIN * 2
	_debug_box.offset_top = -285 - MARGIN
	_debug_box.offset_bottom = -MARGIN
	_message_box = UiKit.panel(_message)
	_message_box.visible = false
	_place(root, _message_box, Control.PRESET_CENTER_TOP, Vector2(0, 78))
	_message_box.grow_horizontal = Control.GROW_DIRECTION_BOTH

	for source: Node in [picture, bar]:
		source.connect("message", say)
	_export_files.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_export_files.access = FileDialog.ACCESS_FILESYSTEM
	_export_files.use_native_dialog = true
	_export_files.title = "Export for Blender"
	_export_files.filters = ["*.json;Snapshot"]
	_export_files.file_selected.connect(export_snapshot)
	add_child(_export_files)
	bar.export_requested.connect(func() -> void:
		_export_files.current_file = MindSession.slot_for(controller.engine.state.name) + ".json"
		_export_files.popup_centered_ratio(0.6))
	bar.debug_toggled.connect(toggle_debug)
	bar.help_requested.connect(_show_help)
	search.picked.connect(open)
	search.create_requested.connect(func(label: String) -> void:
		var created := controller.engine.add_memory(label)
		if created != null:
			open(created.id, "memory"))
	details.open_requested.connect(open)
	details.focus_requested.connect(go_to_selection)
	debug.open_requested.connect(open)
	view.node_selected.connect(details.show_node)
	controller.engine.event_emitted.connect(_on_event)
	controller.engine.state_replaced.connect(func() -> void:
		_search_changed = true
		camera.home())


func _ready() -> void:
	get_window().files_dropped.connect(func(files: PackedStringArray) -> void: picture.open_file(files[0]))
	get_window().min_size = Vector2i(1000, 640)
	get_tree().auto_accept_quit = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		bar.when_saved(func() -> void: get_tree().quit())


func _process(delta: float) -> void:
	if _search_changed:
		_search_changed = false
		search.refresh()
	_mind_name.text = _controller.engine.state.name
	_mind_heading.text = "MIND  (unsaved changes)" if _session.unsaved else "MIND"
	_message_left -= delta
	_message_box.visible = _message_left > 0.0


## Selects a node and moves the camera to it.
func open(id: String, layer: String) -> void:
	if _view.has_node_at(id, layer):
		_view.select(id, layer)
		go_to_selection()


func go_to_selection() -> void:
	if _view.selection() != "":
		_camera.go_to(_view.selected_position(), 12.0)


func say(text: String, is_error: bool = false) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", UiKit.ERROR if is_error else UiKit.TEXT)
	_message_left = MESSAGE_SECONDS


func export_snapshot(path: String) -> void:
	if path.get_extension().to_lower() != "json":
		path += ".json"
	var errors := SnapshotExport.save(_view, path)
	if errors.is_empty():
		say("Exported %s. The README explains how to render it in Blender." % path.get_file())
	else:
		say("Could not export: " + errors[0], true)


func toggle_debug() -> void:
	_debug_box.visible = not _debug_box.visible


func _on_event(event: MindEvent) -> void:
	match event.type:
		MindEvent.COMMAND_REJECTED:
			say(event.source.left(1).to_upper() + event.source.substr(1) + ".", true)
		MindEvent.MEMORY_ADDED, MindEvent.MEMORY_REMOVED, MindEvent.RECOGNIZER_ADDED, MindEvent.RECOGNIZER_REMOVED:
			_search_changed = true


func _unhandled_input(event: InputEvent) -> void:
	# A click outside the panels ends typing, so that keys move the camera.
	if event is InputEventMouseButton and event.pressed:
		get_viewport().gui_release_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	if event.is_command_or_control_pressed():
		if event.keycode == KEY_S:
			bar.save()
			get_viewport().set_input_as_handled()
		return
	if event.keycode >= KEY_1 and event.keycode <= KEY_9:
		picture.show_starter_number(event.keycode - KEY_1)
	elif event.keycode == KEY_SPACE:
		bar.toggle_pause()
	elif event.keycode == KEY_QUOTELEFT:
		toggle_debug()
	elif event.keycode == KEY_SLASH:
		search.field.grab_focus()
		search.field.select_all()
		get_viewport().set_input_as_handled()


func _show_help() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Help"
	dialog.theme = UiKit.theme()
	dialog.dialog_text = HELP
	dialog.dialog_autowrap = true
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered(Vector2i(560, 380))


func _scrolling(content: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Leaves room for the scroll bar.
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_child(content)
	scroll.add_child(margin)
	return scroll


func _place(root: Control, panel: Control, preset: Control.LayoutPreset, margin: Vector2) -> void:
	root.add_child(panel)
	panel.set_anchors_preset(preset)
	match preset:
		Control.PRESET_LEFT_WIDE:
			panel.offset_left = margin.x
			panel.offset_top = margin.y
			panel.offset_bottom = -margin.y
		Control.PRESET_RIGHT_WIDE:
			panel.offset_right = -margin.x
			panel.offset_left = -margin.x
			panel.offset_top = margin.y
			panel.offset_bottom = -margin.y
		_:
			panel.offset_top = margin.y
