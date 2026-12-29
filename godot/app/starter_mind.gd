extends RefCounted
## Gives a new mind something to work with: the eight starter concepts, learned
## from one drawing each, plus related memories. The links between memories are
## hand-written, not learned.

const Drawing := preload("res://core/perception/drawing.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const DRAWINGS := "res://data/starter_drawings.json"
const LINKS := "res://data/starter_links.json"


static func drawings() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DRAWINGS))


static func fill(engine: MindEngine) -> void:
	var pictures := drawings()
	for label: String in pictures:
		engine.teach(label, Drawing.render(pictures[label]))
	for link: Array in JSON.parse_string(FileAccess.get_file_as_string(LINKS)):
		var ids: Array[String] = []
		for label: String in link.slice(0, 2):
			var memory := engine.find_memory(label)
			ids.append((memory if memory != null else engine.add_memory(label)).id)
		engine.connect_memories(ids[0], ids[1], link[2])
		engine.connect_memories(ids[1], ids[0], link[2])
