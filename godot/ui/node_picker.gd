extends VBoxContainer
## A search field with a list of matching nodes.

const UiKit := preload("res://ui/ui_kit.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const NodeSearch := preload("res://core/node_search.gd")
const LIMIT := 40

signal picked(id: String, layer: String)
## The user chose to make a new memory with this name.
signal create_requested(label: String)

var field: LineEdit
var list := ItemList.new()
## Offer memories only.
var only_memories := false
## Show the list even before anything is typed.
var always_open := false

var _engine: MindEngine
var _colors := {}


## colors maps a layer id or "memory" to its color.
func setup(engine: MindEngine, colors: Dictionary, placeholder: String) -> void:
	_engine = engine
	_colors = colors
	field = UiKit.field(placeholder, func(_text: String) -> void: _choose(0))
	field.clear_button_enabled = true
	field.text_changed.connect(func(_text: String) -> void: refresh())
	add_child(field)
	list.custom_minimum_size.y = 132
	list.focus_mode = Control.FOCUS_ACCESSIBILITY
	list.item_clicked.connect(func(index: int, _at: Vector2, _button: int) -> void: _choose(index))
	add_child(list)
	refresh()


func refresh() -> void:
	var text := field.text.strip_edges()
	list.visible = always_open or text != ""
	list.clear()
	if not list.visible:
		return
	for found in NodeSearch.find(_engine.state, text, LIMIT, only_memories):
		var kind: String = "" if found.layer == "memory" else "   (%s)" % found.layer.trim_suffix("s")
		_add(found.title + kind, _colors[found.layer], [found.id, found.layer])
	if text != "" and _engine.find_memory(text) == null:
		_add("+ New memory \"%s\"" % text, UiKit.TEXT, [])


func _add(text: String, color: Color, target: Array) -> void:
	var index := list.add_item(text)
	list.set_item_custom_fg_color(index, color.lerp(Color.WHITE, 0.3))
	list.set_item_metadata(index, target)


func _choose(index: int) -> void:
	if index >= list.item_count:
		return
	var target: Array = list.get_item_metadata(index)
	var text := field.text.strip_edges()
	if not always_open:
		field.clear()
		refresh()
	if target.is_empty():
		create_requested.emit(text)
	else:
		picked.emit(target[0], target[1])
