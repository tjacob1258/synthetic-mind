extends TabContainer
## Looks inside the running engine: events, parameters and performance.

const UiKit := preload("res://ui/ui_kit.gd")
const Contract := preload("res://core/contract/contract.gd")
const MindController := preload("res://app/mind_controller.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const NodeSearch := preload("res://core/node_search.gd")
const SHOWN_EVENTS := 150
const REFRESH_SECONDS := 0.3
const HINTS := {
	"tick_rate_hz": "Ticks per simulated second",
	"recognition/gain": "How sharply a match switches on at the threshold (new patterns only)",
	"recognition/threshold": "Evidence a pattern needs (new patterns only)",
	"recognition/expectation_bias": "How much an expecting memory helps recognition",
	"recognition/minimum_evidence": "Evidence needed before expectation counts",
	"memory/retention": "Share of activity kept each tick. With spread, must stay below 1",
	"memory/spread": "Share of activity passed along links each tick",
	"memory/learning_rate": "How fast links strengthen",
	"memory/decay_per_second": "How fast unused links fade",
	"memory/association_window": "Seconds within which two uses count as together",
}

signal open_requested(id: String, layer: String)

var parameter_fields: Dictionary[String, SpinBox] = {}

var _controller: MindController
var _log := RichTextLabel.new()
var _filter: LineEdit
var _hold: CheckBox
var _stats := UiKit.label("", UiKit.TEXT, 15)
var _wait := 0.0
var _log_changed := true


func setup(controller: MindController) -> void:
	_controller = controller
	tab_focus_mode = Control.FOCUS_ACCESSIBILITY
	_build_log()
	_build_parameters()
	var performance := MarginContainer.new()
	performance.name = "Performance"
	performance.add_child(_stats)
	add_child(performance)
	controller.engine.event_emitted.connect(func(event: MindEvent) -> void:
		_log_changed = true
		if event.type == MindEvent.PARAMETER_CHANGED:
			_show_parameters())
	controller.engine.state_replaced.connect(func() -> void:
		_log_changed = true
		_show_parameters())


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or not is_visible_in_tree():
		return
	_wait = REFRESH_SECONDS
	if _log_changed and not _hold.button_pressed:
		_show_log()
	_show_stats()


# --- Events -------------------------------------------------------------------

func _build_log() -> void:
	var page := VBoxContainer.new()
	page.name = "Events"
	_filter = UiKit.field("Filter, e.g. house or association", func(_text: String) -> void: pass)
	_filter.text_changed.connect(func(_text: String) -> void: _show_log())
	_hold = CheckBox.new()
	_hold.text = "Hold"
	_hold.tooltip_text = "Stop updating the list"
	_hold.focus_mode = Control.FOCUS_ACCESSIBILITY
	page.add_child(UiKit.row([_filter, _hold]))
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.scroll_following = true
	_log.focus_mode = Control.FOCUS_NONE
	_log.add_theme_font_size_override("normal_font_size", 14)
	_log.meta_clicked.connect(func(target: Variant) -> void: open_requested.emit(target[0], target[1]))
	page.add_child(_log)
	add_child(page)


func _show_log() -> void:
	_log_changed = false
	var wanted := _filter.text.strip_edges().to_lower()
	var shown: Array[MindEvent] = []
	var events := _controller.engine.event_log
	for i in range(events.size() - 1, -1, -1):
		if wanted == "" or str(events[i]).to_lower().contains(wanted):
			shown.append(events[i])
			if shown.size() == SHOWN_EVENTS:
				break
	shown.reverse()
	_log.clear()
	for event in shown:
		_log.push_color(UiKit.ERROR if event.type == MindEvent.COMMAND_REJECTED else UiKit.MUTED)
		_log.add_text("%d  %s  " % [event.tick, event.type.replace("_", " ")])
		_log.pop()
		_add_node(event.source)
		if event.target != "":
			_log.add_text(" to ")
			_add_node(event.target)
		if event.type != MindEvent.COMMAND_REJECTED and event.strength != 0.0:
			_log.add_text("  %s" % String.num(event.strength, 3))
		_log.newline()


## Writes a node's name as a link if it still exists, or any other text as is.
func _add_node(id: String) -> void:
	var state := _controller.engine.state
	var layer: String = "memory" if state.memories.has(id) else state.recognizers[id].layer if state.recognizers.has(id) else ""
	if layer == "":
		_log.add_text(id)
		return
	_log.push_meta([id, layer])
	_log.add_text(NodeSearch.title(state, id, layer))
	_log.pop()


# --- Parameters ---------------------------------------------------------------

func _build_parameters() -> void:
	var page := ScrollContainer.new()
	page.name = "Parameters"
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	for path: String in HINTS:
		var name_label := UiKit.label(path.get_slice("/", path.get_slice_count("/") - 1).replace("_", " ").capitalize())
		name_label.tooltip_text = HINTS[path]
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS
		var number := SpinBox.new()
		number.tooltip_text = HINTS[path]
		number.step = 1.0 if path == "tick_rate_hz" else 0.0001 if path == "memory/decay_per_second" else 0.01
		number.max_value = 240.0 if path == "tick_rate_hz" else 60.0
		number.value_changed.connect(_change.bind(path))
		parameter_fields[path] = number
		grid.add_child(UiKit.fill(name_label))
		grid.add_child(number)
	content.add_child(grid)
	content.add_child(UiKit.button("Reset to defaults", _reset))
	page.add_child(content)
	add_child(page)
	_show_parameters()


func _change(value: float, path: String) -> void:
	if not _controller.engine.set_parameter(path, value):
		_show_parameters()  # Rejected: show the real value again.


func _show_parameters() -> void:
	for path in parameter_fields:
		parameter_fields[path].set_value_no_signal(_value(_controller.engine.state.parameters, path))
		parameter_fields[path].get_line_edit().text = String.num(parameter_fields[path].value)


func _reset() -> void:
	var defaults: Dictionary = Contract.load_spec().document["defaults"]
	var paths := HINTS.keys()
	# Lower values first, so retention and spread never add up to 1 on the way.
	paths.sort_custom(func(a: String, b: String) -> bool: return _change_to(defaults, a) < _change_to(defaults, b))
	for path: String in paths:
		if _change_to(defaults, path) != 0.0:
			_controller.engine.set_parameter(path, _value(defaults, path))


func _change_to(defaults: Dictionary, path: String) -> float:
	return _value(defaults, path) - _value(_controller.engine.state.parameters, path)


func _value(parameters: Dictionary, path: String) -> float:
	return parameters[path.get_slice("/", 0)][path.get_slice("/", 1)] if path.contains("/") else parameters[path]


# --- Performance --------------------------------------------------------------

func _show_stats() -> void:
	var state := _controller.engine.state
	_stats.text = "\n".join([
		"%d frames per second" % Engine.get_frames_per_second(),
		"%.2f ms to compute the latest tick" % _controller.last_tick_ms,
		"%d draw calls" % RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"%d memories, %d links, %d learned patterns" % [state.memories.size(), state.association_count(), state.recognizers.size()],
		"Tick %d, %.1f simulated seconds" % [state.tick, state.simulated_time_us / 1_000_000.0],
	])
