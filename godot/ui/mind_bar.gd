extends HBoxContainer
## Saving and loading, and control of time.

const UiKit := preload("res://ui/ui_kit.gd")
const MindController := preload("res://app/mind_controller.gd")
const MindSession := preload("res://app/mind_session.gd")
const SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0, 5.0, 10.0]

signal message(text: String, is_error: bool)
signal export_requested
signal debug_toggled
signal help_requested

var _controller: MindController
var _session: MindSession
var _pause: Button
var _step: Button


func setup(controller: MindController, session: MindSession) -> void:
	_controller = controller
	_session = session
	add_child(UiKit.button("New", ask_new))
	add_child(UiKit.button("Open", ask_open))
	add_child(UiKit.button("Save", save))
	add_child(UiKit.button("Save as", ask_save_as))
	add_child(VSeparator.new())
	_pause = UiKit.button("Pause", toggle_pause, "Space")
	_pause.custom_minimum_size.x = 76
	_step = UiKit.button("Step", controller.step_once, "Run one tick while paused")
	add_child(_pause)
	add_child(_step)
	var speed := OptionButton.new()
	speed.focus_mode = Control.FOCUS_ACCESSIBILITY
	speed.tooltip_text = "Speed of simulated time"
	for value in SPEEDS:
		speed.add_item("%sx" % String.num(value))
	speed.selected = SPEEDS.find(1.0)
	speed.item_selected.connect(func(index: int) -> void: controller.speed = SPEEDS[index])
	add_child(speed)
	add_child(VSeparator.new())
	add_child(UiKit.button("Export", export_requested.emit, "Save what you see for rendering in Blender"))
	add_child(UiKit.button("Debug", debug_toggled.emit, "Key `"))
	add_child(UiKit.button("Help", help_requested.emit))


func _process(_delta: float) -> void:
	_pause.text = "Resume" if _controller.paused else "Pause"
	_step.disabled = not _controller.paused


func toggle_pause() -> void:
	_controller.paused = not _controller.paused


# --- Files --------------------------------------------------------------------

## Runs an action, first offering to save if there are unsaved changes.
func when_saved(action: Callable) -> void:
	if not _session.unsaved:
		action.call()
		return
	var dialog := UiKit.dialog(self, "Unsaved changes", "Save",
			"Save the changes to \"%s\" first?" % _controller.engine.state.name)
	dialog.add_button("Don't save", true, "discard")
	dialog.custom_action.connect(func(_name: StringName) -> void:
		dialog.hide()
		action.call())
	dialog.confirmed.connect(save.bind(action))
	dialog.popup_centered()


## Saves, asking for a name the first time. Then runs the action, if any.
func save(then: Callable = Callable()) -> void:
	if _session.slot == "":
		ask_save_as(then)
	else:
		_finish_save(_session.save(), then)


func ask_save_as(then: Callable = Callable()) -> void:
	var dialog := UiKit.dialog(self, "Save mind", "Save")
	var field := UiKit.field("Name", func(_text: String) -> void: pass)
	field.text = _controller.engine.state.name
	field.custom_minimum_size.x = 320
	dialog.add_child(field)
	dialog.register_text_enter(field)
	dialog.confirmed.connect(func() -> void:
		var chosen := field.text
		if chosen.strip_edges() == "":
			message.emit("The mind needs a name to be saved.", true)
		elif _session.would_replace(chosen):
			var question := UiKit.dialog(self, "Replace?", "Replace",
					"A mind is already saved as \"%s\". Replace it?" % MindSession.slot_for(chosen))
			question.confirmed.connect(func() -> void: _finish_save(_session.save_as(chosen), then))
			question.popup_centered()
		else:
			_finish_save(_session.save_as(chosen), then))
	dialog.popup_centered()
	field.grab_focus()
	field.select_all()


func ask_open() -> void:
	when_saved(func() -> void:
		var slots := _controller.store.list_slots()
		if slots.is_empty():
			message.emit("There are no saved minds yet.", false)
			return
		var dialog := UiKit.dialog(self, "Open mind", "Open")
		var list := ItemList.new()
		list.name = "Slots"
		list.custom_minimum_size = Vector2(380, 240)
		for slot in slots:
			var bias: int = Time.get_time_zone_from_system()["bias"] * 60
			var saved := FileAccess.get_modified_time(_controller.store.path_of(slot))
			var when := Time.get_datetime_string_from_unix_time(saved + bias, true).left(16) if saved > 0 else "backup only"
			list.add_item("%s    %s" % [slot, when])
		list.select(0)
		dialog.add_child(list)
		dialog.confirmed.connect(func() -> void: _open(slots[list.get_selected_items()[0]]))
		list.item_activated.connect(func(index: int) -> void:
			dialog.hide()
			_open(slots[index]))
		dialog.popup_centered())


func ask_new() -> void:
	when_saved(func() -> void:
		var dialog := UiKit.dialog(self, "New mind", "Create")
		var content := VBoxContainer.new()
		var field := UiKit.field("Name", func(_text: String) -> void: pass)
		field.text = "My mind"
		field.custom_minimum_size.x = 320
		var starter := CheckBox.new()
		starter.text = "Start with the eight starter concepts"
		content.add_child(field)
		content.add_child(starter)
		dialog.add_child(content)
		dialog.register_text_enter(field)
		dialog.confirmed.connect(func() -> void: _session.start_new(field.text, starter.button_pressed))
		dialog.popup_centered()
		field.grab_focus()
		field.select_all())


func _open(slot: String) -> void:
	report_opened(slot, _session.open(slot))


## Tells the user how opening a save went.
func report_opened(slot: String, outcome: MindController.MindStore.LoadOutcome) -> void:
	if not outcome.ok():
		message.emit("Could not open \"%s\": %s" % [slot, outcome.errors[0]], true)
	elif outcome.from_backup:
		message.emit("The save \"%s\" was damaged, so its previous version was opened." % slot, true)
	else:
		message.emit("Opened \"%s\"." % _controller.engine.state.name, false)


func _finish_save(errors: Array[String], then: Callable) -> void:
	if not errors.is_empty():
		message.emit("Could not save: " + errors[0], true)
		return
	message.emit("Saved \"%s\"." % _controller.engine.state.name, false)
	if then.is_valid():
		then.call()

