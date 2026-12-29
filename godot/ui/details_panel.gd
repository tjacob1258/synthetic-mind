extends VBoxContainer
## Everything about the selected node, updated live, with commands to change it.

const UiKit := preload("res://ui/ui_kit.gd")
const NodePicker := preload("res://ui/node_picker.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const Association := preload("res://core/model/association.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const NodeSearch := preload("res://core/node_search.gd")
const MAX_LINKS := 40          # Per direction, strongest first.
const REFRESH_SECONDS := 0.15
const NEW_LINK_WEIGHT := 0.5

## The user followed a reference to another node.
signal open_requested(id: String, layer: String)
signal focus_requested

var link_picker: NodePicker
var both_ways: CheckBox

var _engine: MindEngine
var _colors := {}
var _id := ""
var _layer := ""
var _live: Array[Callable] = []       # Refresh values that change.
var _live_links: Array[Callable] = []
var _links: VBoxContainer
var _links_changed := false
var _pattern_changed := false
var _dragging := false
var _wait := 0.0


func setup(engine: MindEngine, colors: Dictionary) -> void:
	_engine = engine
	_colors = colors
	engine.event_emitted.connect(_on_event)
	show_node("", "")


func show_node(id: String, layer: String) -> void:
	_id = id
	_layer = layer
	_live.clear()
	_live_links.clear()
	_links = null
	_dragging = false
	_pattern_changed = false
	UiKit.clear(self)
	if id == "":
		add_child(UiKit.label("Click any node, or search, to see what it does and how it is connected.", UiKit.MUTED, 15, true))
		return
	var kind := "Memory" if layer == "memory" else layer.trim_suffix("s").capitalize()
	add_child(UiKit.label(kind.to_upper(), _colors[layer], 13))
	add_child(UiKit.label(NodeSearch.title(_engine.state, id, layer), UiKit.TEXT, 22, true))
	match layer:
		"memory": _build_memory(_engine.state.memories[id])
		"concepts": _build_concept(_engine.state.recognizers[id])
		"objects": _build_object(_engine.state.recognizers[id])
		"shapes": _build_shape()
		_: _build_grid_cell()
	refresh()


func refresh() -> void:
	if _pattern_changed:
		show_node(_id, _layer)
		return
	if _links_changed and not _dragging:
		_build_links()
	for update in _live + _live_links:
		update.call()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = REFRESH_SECONDS
		refresh()


func _on_event(event: MindEvent) -> void:
	match event.type:
		MindEvent.ASSOCIATION_ADDED, MindEvent.ASSOCIATION_REMOVED:
			if _layer == "memory" and _id in [event.source, event.target]:
				_links_changed = true
		MindEvent.RECOGNIZER_ADDED, MindEvent.RECOGNIZER_REMOVED, MindEvent.PATTERN_LEARNED:
			# Memories show the concept that evokes them. Rebuilding would lose
			# text being typed, so memories only follow changes that matter.
			if _layer in ["concepts", "objects", "shapes"] or (_layer == "memory" and event.type != MindEvent.RECOGNIZER_ADDED):
				_pattern_changed = _id != ""


# --- Memory -------------------------------------------------------------------

func _build_memory(memory: MemoryNode) -> void:
	if memory.thumbnail_png_base64 != "":
		var image := Image.new()
		if image.load_png_from_buffer(Marshalls.base64_to_raw(memory.thumbnail_png_base64)) == OK:
			var picture := TextureRect.new()
			picture.texture = ImageTexture.create_from_image(image)
			picture.custom_minimum_size = Vector2(96, 96)
			picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			picture.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			add_child(picture)
	add_child(UiKit.row([
		UiKit.fill(UiKit.button("Activate", func() -> void: _engine.activate_memory(_id))),
		UiKit.fill(UiKit.button("Go there", focus_requested.emit)),
		UiKit.button("Delete", _confirm.bind("Delete the memory \"%s\" and all its links? This can't be undone." % memory.label, "Delete",
				func() -> void: _engine.remove_memory(memory.id)))]))
	_meter("Activation", func() -> float: return memory.activation)
	_meter("Recent use", func() -> float: return memory.trace, "Memories used within a short time of each other become linked")
	_fact("Times activated", func() -> String: return str(memory.times_activated))
	if memory.concept_id != "":
		add_child(UiKit.heading("EVOKED BY"))
		add_child(_reference(memory.concept_id, "concepts"))
	add_child(UiKit.heading("LINK TO ANOTHER MEMORY"))
	link_picker = NodePicker.new()
	link_picker.only_memories = true
	link_picker.setup(_engine, _colors, "Name of a memory")
	link_picker.picked.connect(func(id: String, _picked_layer: String) -> void: _connect_to(id))
	link_picker.create_requested.connect(func(label: String) -> void:
		var created := _engine.add_memory(label)
		if created != null:
			_connect_to(created.id))
	add_child(link_picker)
	both_ways = CheckBox.new()
	both_ways.text = "Link both ways"
	both_ways.button_pressed = true
	both_ways.focus_mode = Control.FOCUS_ACCESSIBILITY
	add_child(both_ways)
	_links = VBoxContainer.new()
	add_child(_links)
	_build_links()


func _connect_to(id: String) -> void:
	# One direction may exist already; only add what is missing.
	var forward := _engine.state.association(_id, id) == null
	var back := both_ways.button_pressed and _engine.state.association(id, _id) == null
	if forward or not back:
		if not _engine.connect_memories(_id, id, NEW_LINK_WEIGHT):
			return
	if back:
		_engine.connect_memories(id, _id, NEW_LINK_WEIGHT)


func _build_links() -> void:
	_links_changed = false
	_live_links.clear()
	UiKit.clear(_links)
	_link_section("LINKS TO", _engine.state.outgoing(_id), true)
	_link_section("LINKS FROM", _engine.state.incoming(_id), false)


func _link_section(title: String, links: Array[Association], outgoing: bool) -> void:
	_links.add_child(UiKit.heading("%s (%d)" % [title, links.size()]))
	links.sort_custom(func(a: Association, b: Association) -> bool: return a.weight > b.weight)
	for link: Association in links.slice(0, MAX_LINKS):
		var other := link.target if outgoing else link.source
		var name_button := _reference(other, "memory")
		name_button.custom_minimum_size.x = 104
		name_button.size_flags_horizontal = Control.SIZE_FILL
		name_button.tooltip_text = "Made by hand" if link.origin == Association.MANUAL else "Learned from use"
		var slider := HSlider.new()
		slider.min_value = 0.01
		slider.max_value = 1.0
		slider.step = 0.01
		slider.scrollable = false
		slider.focus_mode = Control.FOCUS_ACCESSIBILITY
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.set_value_no_signal(link.weight)
		var number := UiKit.label("", UiKit.MUTED, 13)
		number.custom_minimum_size.x = 30
		slider.value_changed.connect(func(value: float) -> void:
			_engine.set_association_weight(link.source, link.target, value)
			number.text = "%.2f" % value)
		slider.drag_started.connect(func() -> void: _dragging = true)
		slider.drag_ended.connect(func(_changed: bool) -> void: _dragging = false)
		var remove := UiKit.button("x", func() -> void: _engine.disconnect_memories(link.source, link.target), "Remove this link")
		_links.add_child(UiKit.row([name_button, UiKit.fill(slider), number, remove]))
		_live_links.append(func() -> void:
			if not _dragging:
				slider.set_value_no_signal(link.weight)
				number.text = "%.2f" % link.weight)
	if links.size() > MAX_LINKS:
		_links.add_child(UiKit.label("and %d weaker links" % (links.size() - MAX_LINKS), UiKit.MUTED))


# --- Patterns -----------------------------------------------------------------

func _build_concept(concept: PatternRecognizer) -> void:
	_pattern_buttons("Forget the concept \"%s\"? The mind will no longer recognize it. Its memory stays. This can't be undone." % concept.label)
	_meter("Match with last picture", func() -> float: return _engine.perception.concepts.get(_id, 0.0) if _engine.perception != null else 0.0)
	_fact("Examples seen", func() -> String: return str(concept.examples_seen))
	add_child(UiKit.heading("VARIANTS"))
	for input in concept.inputs:
		add_child(_reference(input.source, "objects"))
	add_child(UiKit.heading("EVOKES"))
	for memory: MemoryNode in _engine.state.memories.values():
		if memory.concept_id == _id:
			add_child(_reference(memory.id, "memory"))


func _build_object(object: PatternRecognizer) -> void:
	_pattern_buttons("Forget this variant of \"%s\"? If it is the only one, the concept goes too. This can't be undone." % object.label)
	_meter("Match with last picture", func() -> float: return _last_match("activation"))
	_meter("Evidence", func() -> float: return _last_match("evidence"), "How well the shapes agree, before the threshold")
	_fact("Threshold", func() -> String: return "%.2f" % object.threshold)
	_meter("Expected by memory", func() -> float: return object.expectation, "An active memory makes this pattern easier to see")
	_fact("Examples seen", func() -> String: return str(object.examples_seen))
	add_child(UiKit.heading("LOOKS FOR"))
	for i in object.inputs.size():
		var input := object.inputs[i]
		var fit := UiKit.label("", UiKit.MUTED, 13)
		add_child(UiKit.row([UiKit.fill(_reference(input.source, "shapes")), fit]))
		_live.append(func() -> void:
			var text := "weight %.2f" % input.weight
			var found: RefCounted = _engine.perception.objects.get(_id) if _engine.perception != null else null
			if found != null and i < found.assigned.size():
				text += ", fit %d%%" % roundi(found.fits[i] * 100) if found.assigned[i] >= 0 else ", not found"
			fit.text = text)
	for concept: PatternRecognizer in _engine.state.recognizers.values():
		if concept.inputs.any(func(input: RefCounted) -> bool: return input.source == _id):
			add_child(UiKit.heading("PART OF"))
			add_child(_reference(concept.id, "concepts"))


func _build_shape() -> void:
	var kind := _id.get_slice(":", 1)
	add_child(UiKit.button("Go there", focus_requested.emit))
	_meter("Strength in last picture", func() -> float: return _engine.perception.shape_activations().get(kind, 0.0) if _engine.perception != null else 0.0)
	_fact("Found in last picture", func() -> String:
		return str(_engine.perception.shapes.filter(func(shape: RefCounted) -> bool: return shape.kind() == kind).size()) if _engine.perception != null else "0")
	add_child(UiKit.label("Shapes are built in, not learned.", UiKit.MUTED, 14, true))
	add_child(UiKit.heading("USED BY"))
	for object: PatternRecognizer in _engine.state.recognizers.values():
		if object.inputs.any(func(input: RefCounted) -> bool: return input.source == _id):
			add_child(_reference(object.id, "objects"))


func _build_grid_cell() -> void:
	_meter("Strength in last picture", func() -> float:
		if _engine.perception == null:
			return 0.0
		return (_engine.perception.pixels if _layer == "pixels" else _engine.perception.edges)[int(_id)])
	add_child(UiKit.label("One of 4,096 pixels: how much this spot differs from the background." if _layer == "pixels"
			else "Responds to lines in one direction in a 4 x 4 pixel area. Built in, not learned.", UiKit.MUTED, 14, true))


# --- Parts --------------------------------------------------------------------

func _pattern_buttons(question: String) -> void:
	var id := _id
	add_child(UiKit.row([
		UiKit.fill(UiKit.button("Go there", focus_requested.emit)),
		UiKit.fill(UiKit.button("Forget", _confirm.bind(question, "Forget", func() -> void: _engine.forget_pattern(id))))]))


func _last_match(property: String) -> float:
	var found: RefCounted = _engine.perception.objects.get(_id) if _engine.perception != null else null
	return found.get(property) if found != null else 0.0


func _meter(title: String, read: Callable, tip: String = "") -> void:
	var bar := UiKit.bar()
	var number := UiKit.label("", UiKit.MUTED, 13)
	var name_label := UiKit.label(title)
	name_label.tooltip_text = tip
	name_label.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(UiKit.row([UiKit.fill(name_label), number]))
	add_child(bar)
	_live.append(func() -> void:
		bar.value = read.call()
		number.text = "%.2f" % bar.value)


func _fact(title: String, read: Callable) -> void:
	var value := UiKit.label("", UiKit.MUTED)
	add_child(UiKit.row([UiKit.fill(UiKit.label(title)), value]))
	_live.append(func() -> void: value.text = read.call())


func _reference(id: String, layer: String) -> Button:
	var button := UiKit.button(NodeSearch.title(_engine.state, id, layer), open_requested.emit.bind(id, layer))
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.add_theme_color_override("font_color", _colors[layer].lerp(Color.WHITE, 0.3))
	return button


func _confirm(question: String, action_name: String, action: Callable) -> void:
	# Not a child of this panel, which may be rebuilt while the dialog is open.
	var dialog := UiKit.dialog(get_tree().root, action_name, action_name, question)
	dialog.dialog_autowrap = true
	dialog.confirmed.connect(action)
	dialog.popup_centered(Vector2i(420, 150))
