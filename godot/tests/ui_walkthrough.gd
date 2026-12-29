extends SceneTree
## Uses the real app through mouse and keyboard events only: draws, teaches,
## recognizes, searches, links, saves and reopens. Takes about 15 seconds.
##
##     Godot --headless --path godot --script res://tests/ui_walkthrough.gd
##
## In a window (without --headless), add "-- FOLDER" to save screenshots.

const MindStore := preload("res://core/persistence/mind_store.gd")
const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const SAVE := "walkthrough_mind"
## A flag: a pole and a rectangle. Not one of the starter concepts.
const FLAG: Array = [[[0.25, 0.1], [0.25, 0.92]], [[0.25, 0.1], [0.85, 0.1], [0.85, 0.5], [0.25, 0.5]]]

## One per run, so that runs at the same time do not disturb each other.
var folder := "user://ui_walkthrough_%d" % OS.get_process_id()
var main: Node3D
var ui: CanvasLayer
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_remove_files()
	main = load("res://app/main.tscn").instantiate()
	main.save_folder = folder
	root.add_child(main)
	ui = main.interface
	var engine: RefCounted = main.controller.engine
	await _wait(0.5)

	# Recognize a starter drawing.
	await _click(_button(ui.picture, "house"))
	await _until(func() -> bool: return engine.perception != null)
	_check(engine.perception.best() == "concept:house", "a starter drawing is recognized")
	await _wait(1.8)
	_shot("1_house")

	# Draw something new and teach it.
	await _click(_button(ui.picture, "Clear"))
	await _draw_flag()
	await _click(ui.picture.look_button)
	await _wait(0.5)
	_check(engine.perception.recognized.is_empty(), "a flag is unknown at first")
	await _click(ui.picture.teach_button)
	_check(engine.find_concept("flag") == null and ui.picture.name_field.has_focus(), "teaching asks for a name")
	await _type("flag")
	_check(not main.controller.paused and not main.camera.flying, "typing does not trigger shortcuts")
	await _press(KEY_ENTER)
	await _until(func() -> bool: return engine.find_concept("flag") != null)
	_check(engine.find_concept("flag") != null, "drawing taught with the mouse")
	await _wait(1.5)
	_shot("2_taught")
	await _click(_button(ui.picture, "Clear"))
	await _draw_flag(0.8, Vector2(0.1, 0.12))
	await _click(ui.picture.look_button)
	await _wait(0.5)
	_check(engine.perception.best() == "concept:flag", "a smaller flag elsewhere is recognized")

	# The user's own image files: dark on white, wide, and one broken file.
	_save_image("tree.png")
	ui.picture.open_file(folder.path_join("tree.png"))
	await _wait(0.5)
	_check(engine.perception.best() == "concept:tree", "an image file is recognized")
	_shot("3_image")
	var before: RefCounted = engine.perception
	ui.picture.open_file("photo.heic")
	await _wait(0.2)
	_check(ui._message_box.visible and engine.perception == before, "an unsupported file is explained")

	# Search, inspect, link and adjust.
	await _press(KEY_SLASH)
	await _type("fla")
	await _press(KEY_ENTER)
	await _wait(0.4)
	_check(main.view.selection() == "mem:flag", "search opens a memory")
	_check(not _find(ui.details, "TextureRect").is_empty(), "the memory shows its picture")
	await _click(ui.details.link_picker.field)
	await _type("coffee")
	await _press(KEY_ENTER)
	await _wait(0.3)
	_check(engine.state.association("mem:flag", "mem:coffee") != null and engine.state.association("mem:coffee", "mem:flag") != null, "linked both ways")
	await _click(ui.details.link_picker.field)
	await _type("castle")
	await _press(KEY_ENTER)
	await _wait(0.4)
	_check(engine.find_memory("castle") != null and engine.state.association("mem:flag", "mem:castle") != null, "new memory made and linked")
	var slider: HSlider = null
	for row: Node in ui.details._links.get_children():
		if slider == null and row is HBoxContainer and row.get_child(0).text == "castle":
			slider = row.get_child(1)
	await _show(slider)
	await _click_at(slider.get_global_rect().position + slider.size * Vector2(0.9, 0.5))
	var weight: float = engine.state.association("mem:flag", "mem:castle").weight
	_check(weight > 0.8, "slider sets the weight: %.2f" % weight)
	await _wait(0.8)
	_shot("4_details")
	await _show(slider)
	await _click(slider.get_parent().get_child(3))
	await _wait(0.3)
	_check(engine.state.association("mem:flag", "mem:castle") == null, "link removed")
	await _click(_button(ui.details, "Activate"))
	await _wait(0.4)
	_check(engine.state.memories["mem:coffee"].activation > 0.0, "activity spreads along the new link")

	# Scrolling over a panel must not move the camera.
	var distance: float = main.camera.distance
	await _scroll(ui.details.get_global_rect().position + Vector2(60, 40))
	_check(main.camera.distance == distance, "scrolling a panel leaves the camera alone")
	await _scroll(Vector2(620, 500))
	_check(main.camera.distance != distance, "scrolling the scene zooms")

	# Save, start over, reopen.
	await _press(KEY_SPACE)
	_check(main.controller.paused, "space pauses")
	await _click(_button(ui.bar, "Save"))
	await _type("Walkthrough mind")
	await _press(KEY_ENTER)
	await _wait(0.5)
	_check(FileAccess.file_exists(folder.path_join(SAVE + ".json")) and not main.session.unsaved, "saved from the bar")
	var saved := JSON.stringify(engine.state.to_dict())
	await _click(_button(ui.bar, "New"))
	await _press(KEY_ENTER)
	await _wait(0.4)
	_check(engine.state.memories.is_empty() and engine.state.name == "My mind", "new empty mind")
	await _click(_button(ui.bar, "Open"))
	_shot("5_open")
	await _press(KEY_ENTER)
	await _wait(0.5)
	_check(JSON.stringify(engine.state.to_dict()) == saved, "reopened mind is identical")
	await _press(KEY_SPACE)
	await _click(ui.picture.look_button)
	await _wait(0.5)
	_check(engine.perception.best() == "concept:tree", "reopened mind still recognizes")

	ui.export_snapshot(folder.path_join("export.json"))
	_check(Contract.load_document("snapshot", folder.path_join("export.json")).ok(), "exported for Blender")

	# Debug tools.
	await _press(KEY_QUOTELEFT)
	await _wait(0.5)
	_shot("6_events")
	ui.debug.current_tab = 1
	await _wait(0.2)
	_shot("7_parameters")
	ui.debug.parameter_fields["memory/retention"].value = 0.95
	_check(is_equal_approx(engine.state.parameters["memory"]["retention"], 0.6) and is_equal_approx(ui.debug.parameter_fields["memory/retention"].value, 0.6), "unstable setting is refused")
	ui.debug.parameter_fields["memory/spread"].value = 0.2
	_check(is_equal_approx(engine.state.parameters["memory"]["spread"], 0.2), "setting changed")
	ui.debug._reset()
	_check(is_equal_approx(engine.state.parameters["memory"]["spread"], 0.3), "settings reset")
	ui.debug.current_tab = 2
	await _press(KEY_H)
	await _wait(0.8)
	_shot("8_performance")

	# Undo teaching.
	ui.open("concept:flag", "concepts")
	await _wait(0.8)
	_shot("9_concept")
	await _click(_button(ui.details, "Forget"))
	await _press(KEY_ENTER)
	await _wait(0.3)
	_check(engine.find_concept("flag") == null and main.view.selection() == "", "concept forgotten")
	_check(engine.find_memory("flag") != null, "its memory stays")

	# Click a node in the scene.
	await _press(KEY_H)
	await _wait(1.2)
	var at: Vector2 = main.camera.unproject_position(main.view.position_of("concept:boat", "concepts"))
	await _click_at(at)
	_check(main.view.selection() != "", "clicking the scene selects a node")

	# Closing the window with unsaved changes asks first.
	ui.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _wait(0.3)
	_check(not _find(ui.bar, "ConfirmationDialog").is_empty(), "quitting offers to save")
	await _press(KEY_ESCAPE)
	await _wait(0.2)
	_check(_find(ui.bar, "ConfirmationDialog").is_empty(), "cancelling keeps the app open")

	# Starting the app again brings back the saved mind.
	root.remove_child(main)
	main.free()
	main = load("res://app/main.tscn").instantiate()
	main.save_folder = folder
	root.add_child(main)
	ui = main.interface
	await _wait(0.5)
	_check(main.controller.engine.state.name == "Walkthrough mind" and main.session.slot == SAVE, "the last mind reopens at launch")

	_remove_files()
	print("TESTS_PASSED" if failures == 0 else "TESTS_FAILED")
	quit(0 if failures == 0 else 1)


# --- Helpers ------------------------------------------------------------------

func _check(condition: bool, what: String) -> void:
	print("%s %s" % ["ok  " if condition else "FAIL", what])
	failures += int(not condition)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(condition: Callable) -> void:
	for i in 300:
		if condition.call():
			return
		await process_frame


func _shot(name: String) -> void:
	if DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().is_empty():
		root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _button(parent: Node, text: String) -> Button:
	for button: Button in _find(parent, "Button"):
		if button.text == text:
			return button
	return null


func _find(parent: Node, type: String) -> Array[Node]:
	return parent.find_children("*", type, true, false)


## Scrolls a control into view, as a user would before clicking it.
func _show(control: Control) -> void:
	var parent := control.get_parent()
	while parent != null:
		if parent is ScrollContainer:
			parent.ensure_control_visible(control)
		parent = parent.get_parent()
	await _frames()


func _click(control: Control) -> void:
	await _show(control)
	await _click_at(control.get_global_rect().get_center())


func _click_at(at: Vector2) -> void:
	_move(at, false)
	await _frames()
	_mouse(at, MOUSE_BUTTON_LEFT, true)
	await _frames()
	_mouse(at, MOUSE_BUTTON_LEFT, false)
	await _frames()


func _scroll(at: Vector2) -> void:
	_move(at, false)
	for i in 3:
		_mouse(at, MOUSE_BUTTON_WHEEL_UP, true)
		_mouse(at, MOUSE_BUTTON_WHEEL_UP, false)
	await _frames()


func _draw_flag(scale: float = 1.0, offset: Vector2 = Vector2.ZERO) -> void:
	var area: Rect2 = ui.picture.pad.get_global_rect()
	for stroke: Array in FLAG:
		var points := stroke.map(func(p: Array) -> Vector2: return area.position + (Vector2(p[0], p[1]) * scale + offset) * area.size)
		_mouse(points[0], MOUSE_BUTTON_LEFT, true)
		for point: Vector2 in points.slice(1):
			_move(point, true)
			await process_frame
		_mouse(points[-1], MOUSE_BUTTON_LEFT, false)
	await _frames()


func _mouse(at: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = at
	event.global_position = at
	event.pressed = pressed
	root.push_input(event, true)


func _move(at: Vector2, held: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	root.push_input(event, true)


func _type(text: String) -> void:
	for character in text:
		_key(OS.find_keycode_from_string(character.to_upper()) if character != " " else KEY_SPACE, character.unicode_at(0))
	await _frames()


func _press(key: Key) -> void:
	_key(key, 0)
	await _frames()


func _key(key: Key, unicode: int) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.unicode = unicode
		event.pressed = pressed
		root.push_input(event, true)


func _frames() -> void:
	for i in 3:
		await process_frame


## A tree in dark lines on a wide white page.
func _save_image(name: String) -> void:
	var values := Drawing.render(JSON.parse_string(FileAccess.get_file_as_string("res://data/starter_drawings.json"))["tree"])
	var small := Image.create_empty(64, 64, false, Image.FORMAT_RGB8)
	for i in values.size():
		var shade := 1.0 - 0.8 * values[i]
		small.set_pixel(i % 64, i / 64, Color(shade, shade, shade))
	small.resize(600, 600, Image.INTERPOLATE_CUBIC)
	var page := Image.create_empty(1000, 700, false, Image.FORMAT_RGB8)
	page.fill(Color.WHITE)
	page.blit_rect(small, Rect2i(0, 0, 600, 600), Vector2i(330, 60))
	DirAccess.make_dir_recursive_absolute(folder)
	page.save_png(folder.path_join(name))


## Removes only the files this script makes.
func _remove_files() -> void:
	for file_name: String in ["tree.png", "export.json", MindStore.LAST, SAVE + ".json", SAVE + ".json.bak"]:
		if FileAccess.file_exists(folder.path_join(file_name)):
			DirAccess.remove_absolute(folder.path_join(file_name))
	if DirAccess.dir_exists_absolute(folder):
		DirAccess.remove_absolute(folder)
