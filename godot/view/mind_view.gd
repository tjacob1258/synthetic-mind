extends Node3D
## The live 3D mind. Shows a MindEngine's state and never changes it.
##
## A picture's effect climbs the layers as a wave: each layer lights up STAGE
## seconds after the one below. The engine finishes in an instant, so memory
## activity caused by a picture is shown late, when the wave arrives.

const Contract := preload("res://core/contract/contract.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const Association := preload("res://core/model/association.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const MemoryLayout := preload("res://view/memory_layout.gd")
const NodeSet := preload("res://view/node_set.gd")
const PathwaySet := preload("res://view/pathway_set.gd")
const PictureLinks := preload("res://view/picture_links.gd")
const LabelPool := preload("res://view/label_pool.gd")
const Scenery := preload("res://view/scenery.gd")
const ASSETS := "res://assets/generated/"
const NODE_SHADER := preload("res://shaders/node.gdshader")
const PATHWAY_SHADER := preload("res://shaders/pathway.gdshader")

const STAGE := 0.28
const WAVE := STAGE * 5
const MEMORY_FADE := 1.6
const RELAX_PER_FRAME := 14
const REFRESH_PER_FRAME := 40  # Links checked per frame for faded weights.
const MIN_RISE := 0.01
const MIN_PULSE := 0.02
const LONELY := Color(0.6, 0.62, 0.7)

## A node's id and layer: a layer id from the spec, or "memory".
signal node_selected(id: String, layer: String)

var engine: MindEngine
var memory_layout: MemoryLayout
## Seconds of display time, shared with the shaders.
var clock := 0.0

var _spec: Dictionary
var _layout: Dictionary
var _slots := {}                   # layer id -> Array of Vector3
var _colors := {}                  # layer id or "memory" -> Color
var _layers := {}                  # layer id -> NodeSet
var _places: Dictionary[String, Vector3] = {}  # recognizer id -> position
var _taken := {}                   # layer id -> {slot index: recognizer id}
var _memories: NodeSet
var _links: PathwaySet
var _structure: PathwaySet         # Shape to object to concept to memory.
var _bundles: PathwaySet           # Pixels to edges to shapes, per picture.
var _materials: Array[ShaderMaterial] = []
var _labels: LabelPool
var _marker: MeshInstance3D
var _last_level: Dictionary[String, float] = {}
var _glow := {}                    # memory id -> Vector2(level, start time)
var _peaks := {}                   # memory id -> brightest since the last picture
var _memory_colors: Dictionary[String, Color] = {}
var _wave_ends := -1.0
var _structure_changed := false
var _colors_changed := false
var _refresh_next := 0
var _selected := ""
var _selected_layer := ""


## Call once, before adding to the scene.
func setup(mind: MindEngine) -> void:
	engine = mind
	_spec = Contract.load_spec().document
	_layout = Contract.load_document("layout", ASSETS + "layout.json").document
	var region: Dictionary = _spec["memory_region"]
	var center := _vector(region["center"])
	var bounds := AABB(Vector3(-12, -2, -12), Vector3(24, 32, 24))
	for i in _spec["layers"].size():
		var layer: Dictionary = _spec["layers"][i]
		_colors[layer["id"]] = Color(layer["color"])
		_slots[layer["id"]] = _layout["layers"][i]["node_positions"].map(_vector)
		_taken[layer["id"]] = {}
		var nodes := NodeSet.new()
		nodes.setup(_mesh(layer["asset"]), _node_material(0.0, 0.03 if layer.has("grid") else 0.12), bounds)
		_layers[layer["id"]] = nodes
		add_child(nodes)
		add_child(Scenery.frame(_vector(_layout["layers"][i]["origin"]), layer["name"], _colors[layer["id"]]))
	_colors["memory"] = Color(region["color"])
	add_child(Scenery.shell(center, region["radius"], _colors["memory"]))

	_memories = NodeSet.new()
	_memories.setup(_mesh(region["asset"]), _node_material(MEMORY_FADE, 0.16), bounds)
	_links = _pathways(0.10, 0.3, MEMORY_FADE, bounds)
	_structure = _pathways(0.07, STAGE, 5.0, bounds)
	_bundles = _pathways(0.05, STAGE, 5.0, bounds)
	_labels = LabelPool.new()
	_marker = Scenery.marker()
	for node: Node in [_memories, _links, _structure, _bundles, _labels, _marker]:
		add_child(node)
	memory_layout = MemoryLayout.new(center, region["radius"])

	_place_grid("pixels", 1)
	_place_grid("edges", int(_spec["layers"][1]["grid"]["channels"]))
	for i in _spec["shape_vocabulary"].size():
		var id: String = "shape:" + _spec["shape_vocabulary"][i]
		_places[id] = _slots["shapes"][i]
		_add_node(_layers["shapes"], id, _places[id], _colors["shapes"])

	engine.event_emitted.connect(_on_event)
	engine.ticked.connect(_on_tick)
	engine.perceived.connect(_on_perceived)
	engine.state_replaced.connect(rebuild)
	rebuild()


## Shows a different mind from scratch.
func rebuild() -> void:
	for layer: String in ["objects", "concepts"]:
		for id: String in _taken[layer].values():
			_places.erase(id)
		_taken[layer].clear()
		_layers[layer].clear()
	for id: String in memory_layout.positions.keys():
		memory_layout.remove(id)
	for nodes: Node in [_memories, _links, _bundles]:
		nodes.clear()
	_last_level.clear()
	_glow.clear()
	_peaks.clear()
	_wave_ends = -1.0
	select("", "")
	for layer: String in ["pixels", "edges", "shapes"]:
		for key: Variant in _layers[layer].keys():
			_layers[layer].set_custom(key, 0, 0, 0, 0)
	for recognizer: PatternRecognizer in engine.state.recognizers.values():
		_add_recognizer(recognizer)
	for memory: MemoryNode in engine.state.memories.values():
		_add_memory(memory.id)
	memory_layout.settle(engine.state, 150)
	for id in memory_layout.positions:
		_memories.place(id, Transform3D(Basis.IDENTITY, memory_layout.positions[id]))
	for link in engine.state.associations():
		_draw_link(link)
	_structure_changed = true
	_colors_changed = true


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	clock += delta
	for material in _materials:
		material.set_shader_parameter("clock", clock)
	if _colors_changed:
		_color_clusters()
	for id in memory_layout.relax(engine.state, RELAX_PER_FRAME):
		_move_memory(id)
	if _structure_changed:
		_draw_structure()
	_refresh_links()
	_labels.advance(delta, self)
	if _selected != "":
		_marker.position = position_of(_selected, _selected_layer)
	for nodes: NodeSet in _layers.values():
		nodes.flush()
	_memories.flush()
	_links.flush()
	_structure.flush()
	_bundles.flush()


# --- Questions about the view -------------------------------------------------

## Display colors by layer id, plus "memory".
func colors() -> Dictionary:
	return _colors


func has_node_at(id: String, layer: String) -> bool:
	match layer:
		"memory": return memory_layout.positions.has(id)
		"pixels", "edges": return id.is_valid_int() and int(id) < _slots[layer].size()
	return _places.has(id)


## Where a node is. Pixels and edges are named by their slot number.
func position_of(id: String, layer: String) -> Vector3:
	match layer:
		"memory": return memory_layout.positions.get(id, Vector3.ZERO)
		"pixels", "edges": return _slots[layer][int(id)]
	return _places.get(id, Vector3.ZERO)


## How brightly a memory is glowing on screen right now, 0 to 1.
func shown_level(memory_id: String) -> float:
	var glow: Vector2 = _glow.get(memory_id, Vector2.ZERO)
	return glow.x * exp(-(clock - glow.y) / MEMORY_FADE) if clock >= glow.y else 0.0


## The brightest a memory has glowed since the latest picture, 0 to 1.
func peak_level(memory_id: String) -> float:
	return _peaks.get(memory_id, 0.0)


func shape_ids() -> Array:
	return _layers["shapes"].keys()


func selection() -> String:
	return _selected


func selected_position() -> Vector3:
	return position_of(_selected, _selected_layer)


## Finds the node nearest to the camera along a ray: [id, layer], or [] if none.
func pick(from: Vector3, direction: Vector3) -> Array:
	var best := []
	var nearest := INF
	var candidates := [["memory", memory_layout.positions, 0.42]]
	for layer: String in ["shapes", "objects", "concepts"]:
		var found := {}
		for id in _places:
			if id.begins_with(layer.trim_suffix("s") + ":"):
				found[id] = _places[id]
		candidates.append([layer, found, 0.45])
	for layer: String in ["pixels", "edges"]:
		# Thousands of slots: find where the ray meets the plate instead.
		var height: float = _slots[layer][0].y
		if absf(direction.y) < 1e-6 or (height - from.y) / direction.y <= 0.0:
			continue
		var hit := from + direction * ((height - from.y) / direction.y)
		var found := {}
		for i in _slots[layer].size():
			if hit.distance_squared_to(_slots[layer][i]) < 0.03:
				found[str(i)] = _slots[layer][i]
		candidates.append([layer, found, 0.12])
	for candidate: Array in candidates:
		for id: String in candidate[1]:
			var offset: Vector3 = candidate[1][id] - from
			var distance := offset.dot(direction)
			if distance > 0.0 and distance < nearest and (offset - direction * distance).length() < candidate[2]:
				nearest = distance
				best = [id, candidate[0]]
	return best


## Marks a node. Use "" to clear.
func select(id: String, layer: String) -> void:
	_selected = id
	_selected_layer = layer
	_marker.visible = id != ""
	if id != "":
		_marker.scale = Vector3.ONE * (0.3 if layer in ["pixels", "edges"] else 1.0)
	node_selected.emit(id, layer)


## Priority, text, position and brightness for labels, most important first.
func label_candidates(camera_position: Vector3, limit: int) -> Array:
	var found := []
	for memory: MemoryNode in engine.state.memories.values():
		var place: Vector3 = memory_layout.positions[memory.id]
		var level := shown_level(memory.id)
		var important := 3.0 if memory.id == _selected else level * 2.0 + (0.3 if memory.concept_id != "" else 0.0)
		found.append([important - camera_position.distance_to(place) * 0.02, memory.label, place + Vector3.UP * 0.45, level])
	for layer: String in ["shapes", "concepts"]:
		for id in _places:
			if id.begins_with(layer.trim_suffix("s") + ":"):
				var level := 0.0
				var text := id.get_slice(":", 1)
				if engine.state.recognizers.has(id):
					text = engine.state.recognizers[id].label
				# Wait until the wave reaches this layer.
				if engine.perception != null and clock > _wave_ends - (3 if layer == "shapes" else 1) * STAGE:
					level = engine.perception.concepts.get(id, engine.perception.shape_activations().get(text, 0.0) if layer == "shapes" else 0.0)
				found.append([1.0 + level, text, _places[id] + Vector3.UP * 0.6, level])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	return found.slice(0, limit)


# --- Following the engine -----------------------------------------------------

func _on_event(event: MindEvent) -> void:
	match event.type:
		MindEvent.MEMORY_ADDED:
			_add_memory(event.source)
			_structure_changed = true
			_colors_changed = true
		MindEvent.MEMORY_REMOVED:
			_memories.remove(event.source)
			memory_layout.remove(event.source)
			_last_level.erase(event.source)
			_glow.erase(event.source)
			_peaks.erase(event.source)
			if _selected == event.source:
				select("", "")
			_structure_changed = true
			_colors_changed = true
		MindEvent.ASSOCIATION_ADDED, MindEvent.ASSOCIATION_STRENGTHENED, MindEvent.ASSOCIATION_CHANGED:
			var link := engine.state.association(event.source, event.target)
			if link != null:
				# Recoloring everything is slow, so a lone memory just takes the
				# color of its first linked neighbor.
				for ends: Array in [[link.source, link.target], [link.target, link.source]]:
					if _memory_colors.has(ends[0]) and not _memory_colors.has(ends[1]):
						_memory_colors[ends[1]] = _memory_colors[ends[0]]
						_memories.tint(ends[1], _memory_colors[ends[1]])
				_draw_link(link)
			memory_layout.disturb(0.25)
		MindEvent.ASSOCIATION_REMOVED:
			_links.remove(_link_key(event.source, event.target))
		MindEvent.RECOGNIZER_ADDED:
			_add_recognizer(engine.state.recognizers[event.source])
			_structure_changed = true
		MindEvent.RECOGNIZER_REMOVED:
			for layer: String in ["objects", "concepts"]:
				_layers[layer].remove(event.source)
				_taken[layer].erase(_taken[layer].find_key(event.source))
			_places.erase(event.source)
			if _selected == event.source:
				select("", "")
			_structure_changed = true
		MindEvent.PATTERN_LEARNED:
			_structure_changed = true


## Shows memories that became more active, and pulses along their links.
func _on_tick(_tick: int) -> void:
	var start := clock + (WAVE if clock < _wave_ends else 0.0)
	for memory: MemoryNode in engine.state.memories.values():
		var level := memory.activation
		var before: float = _last_level.get(memory.id, 0.0)
		_last_level[memory.id] = level
		if level <= before + MIN_RISE:
			continue
		# Spreading activity is weak; the square root makes it visible.
		var shown := sqrt(level)
		_memories.light(memory.id, shown, start, clock)
		_glow[memory.id] = Vector2(shown, start)
		_peaks[memory.id] = maxf(_peaks.get(memory.id, 0.0), shown)
		for link in engine.state.outgoing(memory.id):
			var strength := level * link.weight
			if strength > MIN_PULSE:
				_links.pulse(_link_key(link.source, link.target), sqrt(strength), start + 0.05)


func _on_perceived(result: PerceptionResult) -> void:
	_wave_ends = clock + WAVE
	_peaks.clear()
	if _structure_changed:
		_draw_structure()
	_light_grid("pixels", result.pixels, 0)
	_light_grid("edges", result.edges, 1)
	var shapes := result.shape_activations()
	for id: String in _layers["shapes"].keys():
		_layers["shapes"].light(id, shapes.get(id.get_slice(":", 1), 0.0), clock + 2 * STAGE, clock)
	for id in result.objects:
		_layers["objects"].light(id, result.objects[id].activation, clock + 3 * STAGE, clock)
	for id in result.concepts:
		_layers["concepts"].light(id, result.concepts[id], clock + 4 * STAGE, clock)
	_draw_bundles(result)
	_pulse_structure(result, shapes)


func _light_grid(layer: String, values: PackedFloat32Array, stage: int) -> void:
	var nodes: NodeSet = _layers[layer]
	for i in values.size():
		# Most of a drawing is empty: skip nodes that were and stay dark.
		if values[i] > 0.02 or nodes.is_lit(i):
			nodes.light(i, values[i], clock + stage * STAGE, clock)


## Draws where this picture's edges and shapes came from.
func _draw_bundles(result: PerceptionResult) -> void:
	_bundles.clear()
	for link in PictureLinks.pixels_to_edges(result):
		_draw_bundle("p%d" % link[1], _slots["pixels"][link[0]], _slots["edges"][link[1]], "pixels", 0.6 * link[2], 0)
	var strands := PictureLinks.edges_to_shapes(result)
	for i in strands.size():
		_draw_bundle("s%d" % i, _slots["edges"][strands[i][0]], _places[strands[i][1]], "edges", 0.5 * strands[i][2], 1)


func _draw_bundle(key: String, from: Vector3, to: Vector3, layer: String, strength: float, stage: int) -> void:
	_bundles.connect_points(key, from, to, 1.0, 0.012)
	_bundles.tint(key, _colors[layer])
	_bundles.pulse(key, strength, clock + stage * STAGE)


func _pulse_structure(result: PerceptionResult, shapes: Dictionary[String, float]) -> void:
	for recognizer: PatternRecognizer in engine.state.recognizers.values():
		for input in recognizer.inputs:
			var key := input.source + ">" + recognizer.id
			if not _structure.has(key):
				continue
			if recognizer.layer == "objects":
				var strength: float = shapes.get(input.source.get_slice(":", 1), 0.0) * result.objects[recognizer.id].activation
				_structure.pulse(key, strength, clock + 2 * STAGE)
			elif result.objects.has(input.source):
				_structure.pulse(key, result.objects[input.source].activation * result.concepts[recognizer.id], clock + 3 * STAGE)
	for memory: MemoryNode in engine.state.memories.values():
		var key := memory.concept_id + ">" + memory.id
		if _structure.has(key):
			_structure.pulse(key, result.concepts.get(memory.concept_id, 0.0), clock + 4 * STAGE)


# --- Placing things -----------------------------------------------------------

func _place_grid(layer: String, channels: int) -> void:
	for i in _slots[layer].size():
		var turn := Basis(Vector3.UP, PI / 4 * (i % channels))
		_layers[layer].place(i, Transform3D(turn, _slots[layer][i]))
		_layers[layer].tint(i, _colors[layer])


func _add_node(nodes: NodeSet, id: String, where: Vector3, color: Color) -> void:
	nodes.place(id, Transform3D(Basis.IDENTITY, where))
	nodes.tint(id, color)


func _add_recognizer(recognizer: PatternRecognizer) -> void:
	var taken: Dictionary = _taken[recognizer.layer]
	var slot := 0
	while taken.has(slot):
		slot += 1
	taken[slot] = recognizer.id
	var slots: Array = _slots[recognizer.layer]
	if slot < slots.size():
		_places[recognizer.id] = slots[slot]
	else:
		# More than the layout planned for: line up around the plate's edge.
		var angle := (slot - slots.size()) * TAU / 40.0
		_places[recognizer.id] = Vector3(sin(angle) * 6.2, slots[0].y, cos(angle) * 6.2)
	_add_node(_layers[recognizer.layer], recognizer.id, _places[recognizer.id], _colors[recognizer.layer])


func _add_memory(id: String) -> void:
	memory_layout.add(id)
	_add_node(_memories, id, memory_layout.positions[id], _memory_colors.get(id, LONELY))


func _move_memory(id: String) -> void:
	var where: Vector3 = memory_layout.positions[id]
	_memories.place(id, Transform3D(Basis.IDENTITY, where))
	for link in engine.state.outgoing(id):
		_draw_link(link)
	for link in engine.state.incoming(id):
		_draw_link(link)
	var concept: String = engine.state.memories[id].concept_id
	if _structure.has(concept + ">" + id):
		_connect_structure(concept, id, where, _colors["concepts"], 1.0)


func _draw_link(link: Association) -> void:
	var key := _link_key(link.source, link.target)
	var is_new := not _links.has(key)
	_links.connect_points(key, memory_layout.positions[link.source], memory_layout.positions[link.target],
			link.weight, 0.006 + 0.026 * link.weight, 0.18)
	if is_new:
		_links.tint(key, _memory_colors.get(link.source, _colors["memory"]))


## Weights fade without events, so keep checking a few links at a time.
func _refresh_links() -> void:
	var keys := _links.keys()
	for i in mini(REFRESH_PER_FRAME, keys.size()):
		_refresh_next = (_refresh_next + 1) % keys.size()
		var ends: PackedStringArray = keys[_refresh_next].split(">")
		var link := engine.state.association(ends[0], ends[1])
		if link != null and absf(_links.custom(keys[_refresh_next]).x - link.weight) > 0.01:
			_draw_link(link)


## Redraws the links between recognizers, and from concepts to memories.
func _draw_structure() -> void:
	_structure_changed = false
	var wanted := {}
	for recognizer: PatternRecognizer in engine.state.recognizers.values():
		var color: Color = _colors["shapes" if recognizer.layer == "objects" else "objects"]
		# A sun uses "line" once per ray. Those uses share one link, drawn with
		# the strongest weight.
		var weights := {}
		for input in recognizer.inputs:
			if _places.has(input.source):
				weights[input.source] = maxf(weights.get(input.source, 0.0), input.weight)
		for source: String in weights:
			wanted[_connect_structure(source, recognizer.id, _places[recognizer.id], color, weights[source])] = true
	for memory: MemoryNode in engine.state.memories.values():
		if memory.concept_id != "":
			wanted[_connect_structure(memory.concept_id, memory.id, memory_layout.positions[memory.id], _colors["concepts"], 1.0)] = true
	for key: String in _structure.keys().duplicate():
		if not wanted.has(key):
			_structure.remove(key)


func _connect_structure(source: String, target: String, to: Vector3, color: Color, weight: float) -> String:
	var key := source + ">" + target
	_structure.connect_points(key, _places[source], to, weight, 0.022)
	_structure.tint(key, color)
	return key


## Colors each memory like the concept it is most strongly linked to.
func _color_clusters() -> void:
	_colors_changed = false
	_memory_colors.clear()
	var seeds: Array[String] = []
	for memory: MemoryNode in engine.state.memories.values():
		if memory.concept_id != "":
			seeds.append(memory.id)
	for i in seeds.size():
		_memory_colors[seeds[i]] = Color.from_hsv(0.58 + 0.36 * i / seeds.size(), 0.62, 1.0)
	var links := engine.state.associations()
	links.sort_custom(func(a: Association, b: Association) -> bool: return a.weight > b.weight)
	for round_number in 2:  # The second round reaches friends of friends.
		for link in links:
			if _memory_colors.has(link.source) and not _memory_colors.has(link.target):
				_memory_colors[link.target] = _memory_colors[link.source]
	for id: String in _memories.keys():
		_memories.tint(id, _memory_colors.get(id, LONELY))
	for link in links:
		_links.tint(_link_key(link.source, link.target), _memory_colors.get(link.source, LONELY))


func _link_key(source: String, target: String) -> String:
	return source + ">" + target


func _pathways(idle: float, travel_time: float, trail_time: float, bounds: AABB) -> PathwaySet:
	var material := ShaderMaterial.new()
	material.shader = PATHWAY_SHADER
	material.set_shader_parameter("idle", idle)
	material.set_shader_parameter("travel_time", travel_time)
	material.set_shader_parameter("trail_time", trail_time)
	_materials.append(material)
	var pathways := PathwaySet.new()
	pathways.setup(_mesh("pathway"), material, bounds)
	return pathways


func _node_material(fade_time: float, idle: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = NODE_SHADER
	material.set_shader_parameter("fade_time", fade_time)
	material.set_shader_parameter("idle", idle)
	_materials.append(material)
	return material


## Loads a mesh exported by Blender.
func _mesh(asset: String) -> Mesh:
	var scene: Node = load(ASSETS + asset + ".glb").instantiate()
	var mesh: Mesh = scene.find_children("*", "MeshInstance3D", true, false)[0].mesh
	scene.free()
	return mesh


static func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])
