extends RefCounted
## Writes what the 3D view shows as a snapshot document, for Blender to render.
##
## Activations are the brightness on screen at the height of the latest
## picture's effect, not the current moment, when most of it has faded.

const Contract := preload("res://core/contract/contract.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const MindView := preload("res://view/mind_view.gd")
const PictureLinks := preload("res://view/picture_links.gd")
const MIN_INK := 0.02


static func build(view: MindView) -> Dictionary:
	var state := view.engine.state
	var result := view.engine.perception
	var nodes := {}
	var links := {}
	if result != null:
		for i in result.pixels.size():
			if result.pixels[i] > MIN_INK:
				_add_cell(nodes, view, "pixels", i, result)
		for link: Array in PictureLinks.pixels_to_edges(result):
			_add_link(links, _add_cell(nodes, view, "pixels", link[0], result), _add_cell(nodes, view, "edges", link[1], result), link[2])
		for link: Array in PictureLinks.edges_to_shapes(result):
			_add_link(links, _add_cell(nodes, view, "edges", link[0], result), link[1], link[2] * 0.6)
	var shapes: Dictionary[String, float] = {}
	if result != null:
		shapes = result.shape_activations()
	for id: String in view.shape_ids():
		var kind: String = id.get_slice(":", 1)
		_add_node(nodes, id, "shapes", kind, shapes.get(kind, 0.0), view.position_of(id, "shapes"))
	for recognizer: PatternRecognizer in state.recognizers.values():
		var level := 0.0
		if result != null:
			level = result.concepts.get(recognizer.id, 0.0)
			if result.objects.has(recognizer.id):
				level = result.objects[recognizer.id].activation
		_add_node(nodes, recognizer.id, recognizer.layer, recognizer.label, level, view.position_of(recognizer.id, recognizer.layer))
	for memory: MemoryNode in state.memories.values():
		_add_node(nodes, memory.id, "memory", memory.label, view.peak_level(memory.id), view.position_of(memory.id, "memory"))
	for recognizer: PatternRecognizer in state.recognizers.values():
		for input in recognizer.inputs:
			if nodes.has(input.source):
				_add_link(links, input.source, recognizer.id, input.weight)
	for memory: MemoryNode in state.memories.values():
		if memory.concept_id != "":
			_add_link(links, memory.concept_id, memory.id, 1.0)
	for link in state.associations():
		_add_link(links, link.source, link.target, link.weight)
	return {"spec_version": state.spec_version, "tick": state.tick, "nodes": nodes.values(), "associations": links.values()}


## Returns errors, empty on success.
static func save(view: MindView, path: String) -> Array[String]:
	var document := build(view)
	var errors := Contract.check("snapshot", document)
	if not errors.is_empty():
		return errors
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ["cannot write %s: %s" % [path, error_string(FileAccess.get_open_error())]]
	if not file.store_string(JSON.stringify(document, " ") + "\n"):
		return ["cannot write " + path]
	return []


static func _add_cell(nodes: Dictionary, view: MindView, layer: String, slot: int, result: PerceptionResult) -> String:
	var id := "pixel:%d:%d" % [slot / 64, slot % 64] if layer == "pixels" else "edge:%d:%d:%d" % [slot / 64, slot / 4 % 16, slot % 4]
	if not nodes.has(id):
		_add_node(nodes, id, layer, "", (result.pixels if layer == "pixels" else result.edges)[slot], view.position_of(str(slot), layer))
	return id


static func _add_node(nodes: Dictionary, id: String, layer: String, label: String, level: float, at: Vector3) -> void:
	var node := {
		"id": id, "kind": "memory" if layer == "memory" else "recognizer", "label": label,
		"activation": snappedf(clampf(level, 0.0, 1.0), 0.0001),
		# Rounded, because Blender finds grid slots by their exact position.
		"position": [snappedf(at.x, 0.0001), snappedf(at.y, 0.0001), snappedf(at.z, 0.0001)],
	}
	if layer != "memory":
		node["layer"] = layer
	nodes[id] = node


## Several uses of one input share a link with the strongest weight.
static func _add_link(links: Dictionary, source: String, target: String, weight: float) -> void:
	var key := source + ">" + target
	var strongest := maxf(links[key]["weight"] if links.has(key) else 0.0, snappedf(clampf(weight, 0.0, 1.0), 0.0001))
	links[key] = {"source": source, "target": target, "weight": strongest}
