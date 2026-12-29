extends RefCounted
## Finds and names nodes in every layer of a mind.

const MindState := preload("res://core/model/mind_state.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const EDGE_DIRECTIONS: Array[String] = ["horizontal", "rising", "vertical", "falling"]


class Match:
	var id := ""
	## A layer id from the spec, or "memory".
	var layer := ""
	var title := ""
	var score := 0.0


## Best matches first. With an empty text, returns the most used memories.
static func find(state: MindState, text: String, limit: int, only_memories: bool = false) -> Array[Match]:
	var wanted := text.strip_edges().to_lower()
	var found: Array[Match] = []
	for memory: MemoryNode in state.memories.values():
		# Among equally good matches, prefer memories that are used more.
		_consider(found, memory.id, "memory", memory.label, wanted, 0.5 + 0.4 * memory.times_activated / (memory.times_activated + 10.0))
	if not only_memories and wanted != "":
		for recognizer: PatternRecognizer in state.recognizers.values():
			var is_concept := recognizer.layer == "concepts"
			_consider(found, recognizer.id, recognizer.layer, title(state, recognizer.id, recognizer.layer), wanted, 0.4 if is_concept else 0.2)
	found.sort_custom(func(a: Match, b: Match) -> bool:
		return a.score > b.score if a.score != b.score else a.title.naturalnocasecmp_to(b.title) < 0)
	return found.slice(0, limit)


## A readable name for any node.
static func title(state: MindState, id: String, layer: String) -> String:
	match layer:
		"memory":
			return state.memories[id].label if state.memories.has(id) else id
		"pixels":
			return "row %d, column %d" % [int(id) / 64 + 1, int(id) % 64 + 1]
		"edges":
			return "%s, row %d, column %d" % [EDGE_DIRECTIONS[int(id) % 4], int(id) / 64 + 1, int(id) / 4 % 16 + 1]
	if state.recognizers.has(id):
		var label: String = state.recognizers[id].label
		return label if layer == "concepts" else "%s, variant %s" % [label, id.get_slice("_", id.get_slice_count("_") - 1)]
	return id.get_slice(":", 1)


static func _consider(found: Array[Match], id: String, layer: String, name: String, wanted: String, bonus: float) -> void:
	var lower := name.to_lower()
	var score := bonus
	if lower == wanted:
		score += 3.0
	elif lower.begins_with(wanted):
		score += 2.0
	elif lower.contains(" " + wanted):
		score += 1.0
	elif not lower.contains(wanted):
		return
	var item := Match.new()
	item.id = id
	item.layer = layer
	item.title = name
	item.score = score
	found.append(item)
