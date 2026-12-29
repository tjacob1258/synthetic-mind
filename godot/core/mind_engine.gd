extends RefCounted
## Public interface of the simulation. Knows nothing about scenes or UI.
##
## Change a mind only through these commands. Each one is checked against the
## save contract first, so a mind can always be saved. A rejected command
## changes nothing, sets last_error and emits COMMAND_REJECTED.
##
## Nothing here uses real time or randomness: the same commands on the same
## ticks always give the same result.

const Contract := preload("res://core/contract/contract.gd")
const MindState := preload("res://core/model/mind_state.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const Association := preload("res://core/model/association.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PatternInput := preload("res://core/model/pattern_input.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const PixelLayer := preload("res://core/perception/pixel_layer.gd")
const Pipeline := preload("res://core/perception/pipeline.gd")
const Learner := preload("res://core/perception/learner.gd")
const ActivationSystem := preload("res://core/memory/activation_system.gd")
const AssociationSystem := preload("res://core/memory/association_system.gd")
const ExpectationSystem := preload("res://core/memory/expectation_system.gd")
const MAX_LOG_SIZE := 500
## A concept needs its variant to be more likely present than not.
const CONCEPT_THRESHOLD := 0.5

signal event_emitted(event: MindEvent)
signal ticked(tick: int)
## A picture went through all layers.
signal perceived(result: PerceptionResult)
## The whole mind was replaced: rebuild anything derived from it.
signal state_replaced

## Read freely; change only through commands.
var state: MindState
## Why the latest command was rejected, or "" if it was accepted.
var last_error := ""
## The latest picture's effect on every layer, or null before the first.
var perception: PerceptionResult
## The most recent events, oldest first.
var event_log: Array[MindEvent] = []

var _spec: Dictionary


## spec is a valid mind_spec document, from Contract.load_spec().
func _init(spec: Dictionary, mind_name: String = "Untitled mind") -> void:
	_spec = spec
	new_mind(mind_name)


# --- Whole mind -------------------------------------------------------------

func new_mind(mind_name: String) -> bool:
	mind_name = mind_name.strip_edges()
	if mind_name == "":
		if state != null:
			return _reject("a mind needs a name")
		mind_name = "Untitled mind"
	var fresh := MindState.new()
	fresh.name = mind_name
	fresh.spec_version = _spec["spec_version"]
	fresh.parameters = MindState.clean_parameters(_spec["defaults"])
	_replace_state(fresh)
	return true


func rename_mind(mind_name: String) -> bool:
	mind_name = mind_name.strip_edges()
	if mind_name == "":
		return _reject("a mind needs a name")
	state.name = mind_name
	_emit(MindEvent.MIND_RENAMED, mind_name)
	return true


## Replaces the mind with a mind_save document. Returns errors; if there are
## any, the current mind is kept.
func load_document(document: Variant) -> Array[String]:
	var errors := Contract.check("mind_save", document)
	if errors.is_empty():
		_replace_state(MindState.from_dict(document))
	return errors


func _replace_state(new_state: MindState) -> void:
	state = new_state
	last_error = ""
	perception = null
	event_log.clear()
	state_replaced.emit()


# --- Time -------------------------------------------------------------------

## Seconds of simulated time per tick.
func tick_interval() -> float:
	return 1.0 / state.parameters["tick_rate_hz"]


## Advances the simulation by one tick.
func step() -> void:
	state.tick += 1
	state.simulated_time_us += roundi(1_000_000.0 * tick_interval())
	# Finish the update before emitting, so listeners never see half a tick.
	var stimulated := ActivationSystem.step(state)
	var changes := AssociationSystem.step(state, stimulated)
	ExpectationSystem.step(state)
	for memory in stimulated:
		_emit(MindEvent.MEMORY_ACTIVATED, memory.id, "", memory.activation)
	for link in changes.added:
		_emit(MindEvent.ASSOCIATION_ADDED, link.source, link.target, link.weight)
	for link in changes.strengthened:
		_emit(MindEvent.ASSOCIATION_STRENGTHENED, link.source, link.target, link.weight)
	for link in changes.forgotten:
		_emit(MindEvent.ASSOCIATION_REMOVED, link.source, link.target, link.weight)
	ticked.emit(state.tick)


# --- Perception -------------------------------------------------------------

## Shows the mind a picture of any size.
func perceive_image(image: Image) -> PerceptionResult:
	return perceive(PixelLayer.from_image(image))


## Shows the mind 64 x 64 brightness values. Recognized concepts activate their
## memories on the next tick. Returns null if the data has the wrong size.
func perceive(values: PackedFloat32Array) -> PerceptionResult:
	return perceive_senses(Pipeline.sense(values)) if _valid_picture(values) else null


## Second half of perceive(), for callers that ran Pipeline.sense() on another
## thread. That part is slow but does not touch the mind.
func perceive_senses(senses: PerceptionResult) -> PerceptionResult:
	last_error = ""
	ExpectationSystem.step(state)  # Memories may have changed since the last tick.
	perception = Pipeline.recognize(senses, state)
	for id in perception.objects:
		state.recognizers[id].activation = perception.objects[id].activation
	for id in perception.concepts:
		state.recognizers[id].activation = perception.concepts[id]
	for id in perception.recognized:
		_emit(MindEvent.CONCEPT_RECOGNIZED, id, "", perception.concepts[id])
		for memory: MemoryNode in state.memories.values():
			if memory.concept_id == id:
				activate_memory(memory.id, perception.concepts[id])
	if perception.recognized.is_empty() and not perception.is_blank():
		_emit(MindEvent.PATTERN_UNRECOGNIZED, "", "", perception.novelty())
	perceived.emit(perception)
	return perception


func teach_image(label: String, image: Image) -> String:
	return teach(label, PixelLayer.from_image(image))


## Learns that a picture shows the named concept, creating the concept and its
## memory if needed. Returns the id of the object recognizer that learned, or
## "" if rejected.
func teach(label: String, values: PackedFloat32Array) -> String:
	return teach_senses(label, Pipeline.sense(values)) if _valid_picture(values) else ""


## Second half of teach(); see perceive_senses().
func teach_senses(label: String, senses: PerceptionResult) -> String:
	label = label.strip_edges()
	if label == "":
		_reject("a concept needs a label")
		return ""
	var shapes := senses.shapes
	var concept := find_concept(label)
	var variants: Array[PatternRecognizer] = []
	if concept != null:
		for input in concept.inputs:
			if state.recognizers.has(input.source):
				variants.append(state.recognizers[input.source])

	var learned := Learner.refine(variants, shapes)
	var is_new := learned == null
	if is_new:
		var object_id := _unused_id("object:", label, state.recognizers, true)
		learned = Learner.create(object_id, label, shapes, state.parameters["recognition"])
		if learned == null:
			_reject("no clear shapes in the picture")
			return ""
	if not _valid("recognizer", learned.to_dict()):
		return ""
	state.recognizers[learned.id] = learned
	if is_new:
		_emit(MindEvent.RECOGNIZER_ADDED, learned.id)
		if concept == null:
			concept = _add_concept(label, learned.id)
		else:
			concept.inputs.append(_variant_input(learned.id))
	concept.examples_seen += 1
	_link_memory(label, concept.id, senses.pixels)
	_emit(MindEvent.PATTERN_LEARNED, learned.id, concept.id, learned.examples_seen)
	return learned.id


## Finds a concept by label, ignoring case. Returns null if there is none.
func find_concept(label: String) -> PatternRecognizer:
	var wanted := label.strip_edges().to_lower()
	for recognizer: PatternRecognizer in state.recognizers.values():
		if recognizer.layer == "concepts" and recognizer.label.to_lower() == wanted:
			return recognizer
	return null


func _add_concept(label: String, object_id: String) -> PatternRecognizer:
	var concept := PatternRecognizer.new()
	concept.id = _unused_id("concept:", label, state.recognizers)
	concept.layer = "concepts"
	concept.label = label
	concept.threshold = CONCEPT_THRESHOLD
	concept.gain = state.parameters["recognition"]["gain"]
	concept.inputs.append(_variant_input(object_id))
	state.recognizers[concept.id] = concept
	_emit(MindEvent.RECOGNIZER_ADDED, concept.id)
	return concept


## Concepts ignore size and position, so those fields keep neutral values.
func _variant_input(object_id: String) -> PatternInput:
	var input := PatternInput.new()
	input.source = object_id
	return input


## Connects a concept to the memory with its label, creating that if needed.
## The memory keeps the first picture as its thumbnail.
func _link_memory(label: String, concept_id: String, pixels: PackedFloat32Array) -> void:
	var memory: MemoryNode = null
	for candidate: MemoryNode in state.memories.values():
		if candidate.concept_id == concept_id:
			memory = candidate
	if memory == null:
		memory = find_memory(label)
		if memory == null:
			memory = add_memory(label, concept_id)
		elif memory.concept_id == "":
			memory.concept_id = concept_id
	if memory != null and memory.concept_id == concept_id and memory.thumbnail_png_base64 == "":
		memory.thumbnail_png_base64 = _thumbnail(pixels)


static func _thumbnail(pixels: PackedFloat32Array) -> String:
	var bytes := PackedByteArray()
	for value in pixels:
		bytes.append(roundi(value * 255.0))
	var image := Image.create_from_data(PixelLayer.SIZE, PixelLayer.SIZE, false, Image.FORMAT_L8, bytes)
	return Marshalls.raw_to_base64(image.save_png_to_buffer())


func _valid_picture(values: PackedFloat32Array) -> bool:
	if values.size() != PixelLayer.SIZE * PixelLayer.SIZE:
		return _reject("a picture needs %d x %d values" % [PixelLayer.SIZE, PixelLayer.SIZE])
	for value in values:
		if not is_finite(value):
			return _reject("the picture contains invalid values")
	return true


# --- Memories ---------------------------------------------------------------

## Returns the new memory, or null if rejected.
func add_memory(label: String, concept_id: String = "") -> MemoryNode:
	label = label.strip_edges()
	if label == "":
		_reject("a memory needs a label")
		return null
	if find_memory(label) != null:
		_reject("a memory named \"%s\" already exists" % label)
		return null
	if concept_id != "" and (not state.recognizers.has(concept_id) or state.recognizers[concept_id].layer != "concepts"):
		_reject("no concept with id " + concept_id)
		return null
	var memory := MemoryNode.new()
	memory.id = _unused_id("mem:", label, state.memories)
	memory.label = label
	memory.concept_id = concept_id
	memory.created_tick = state.tick
	if not _valid("memory", memory.to_dict()):
		return null
	state.memories[memory.id] = memory
	_emit(MindEvent.MEMORY_ADDED, memory.id)
	return memory


## Removes a memory and every link to or from it.
func remove_memory(id: String) -> bool:
	if not _has_memory(id):
		return false
	for link in state.outgoing(id) + state.incoming(id):
		_erase_link(link)
	state.memories.erase(id)
	_emit(MindEvent.MEMORY_REMOVED, id)
	return true


## Finds a memory by label, ignoring case. Returns null if there is none.
func find_memory(label: String) -> MemoryNode:
	var wanted := label.strip_edges().to_lower()
	for memory: MemoryNode in state.memories.values():
		if memory.label.to_lower() == wanted:
			return memory
	return null


## Asks for a memory to be activated on the next tick.
func activate_memory(id: String, strength: float = 1.0) -> bool:
	if not _has_memory(id):
		return false
	if not (strength > 0.0 and strength <= 1.0):
		return _reject("activation strength must be above 0 and at most 1")
	var memory := state.memories[id]
	memory.pending_input = minf(memory.pending_input + strength, 1.0)
	return _accept()


# --- Associations -----------------------------------------------------------

## Links source to target. The reverse link is separate.
func connect_memories(source: String, target: String, weight: float, origin: String = Association.MANUAL) -> bool:
	if not _has_memory(source) or not _has_memory(target):
		return false
	if source == target:
		return _reject("a memory cannot link to itself")
	if state.association(source, target) != null:
		return _reject("\"%s\" is already linked to \"%s\"" % [state.memories[source].label, state.memories[target].label])
	var link := Association.new()
	link.source = source
	link.target = target
	link.weight = weight
	link.origin = origin
	link.last_used_tick = state.tick
	if not _valid("association", link.to_dict()):
		return false
	state.insert_association(link)
	_emit(MindEvent.ASSOCIATION_ADDED, source, target, link.weight)
	return true


func set_association_weight(source: String, target: String, weight: float) -> bool:
	var link := state.association(source, target)
	if link == null:
		return _reject("%s is not linked to %s" % [source, target])
	var changed := link.to_dict()
	changed["weight"] = weight
	if not _valid("association", changed):
		return false
	link.weight = weight
	_emit(MindEvent.ASSOCIATION_CHANGED, source, target, link.weight)
	return true


func disconnect_memories(source: String, target: String) -> bool:
	var link := state.association(source, target)
	if link == null:
		return _reject("%s is not linked to %s" % [source, target])
	_erase_link(link)
	return _accept()


# --- Recognizers ------------------------------------------------------------

## Stores a copy, so later changes to the argument have no effect.
func add_recognizer(recognizer: PatternRecognizer) -> bool:
	if state.recognizers.has(recognizer.id):
		return _reject("recognizer %s already exists" % recognizer.id)
	var data := recognizer.to_dict()
	if not _valid("recognizer", data):
		return false
	state.recognizers[recognizer.id] = PatternRecognizer.from_dict(data)
	_emit(MindEvent.RECOGNIZER_ADDED, recognizer.id)
	return true


## Memories evoked by the recognizer stay, but lose that connection.
func remove_recognizer(id: String) -> bool:
	if not state.recognizers.has(id):
		return _reject("no recognizer with id " + id)
	for other: PatternRecognizer in state.recognizers.values():
		for input in other.inputs:
			if input.source == id and other.id != id:
				return _reject("%s is used by %s" % [id, other.id])
	for memory: MemoryNode in state.memories.values():
		if memory.concept_id == id:
			memory.concept_id = ""
	state.recognizers.erase(id)
	_emit(MindEvent.RECOGNIZER_REMOVED, id)
	return true


## Undoes teaching. Forgetting a concept also forgets its variants; forgetting
## a concept's only variant also forgets the concept. Memories stay.
func forget_pattern(id: String) -> bool:
	if not state.recognizers.has(id):
		return _reject("no recognizer with id " + id)
	var concepts: Array[PatternRecognizer] = []
	for other: PatternRecognizer in state.recognizers.values():
		if other.id == id and other.layer == "concepts":
			concepts = [other]
			break
		if other.inputs.any(func(input: PatternInput) -> bool: return input.source == id):
			concepts.append(other)
	var forgotten: PatternRecognizer = state.recognizers[id]
	var variants: Array[String] = []
	if forgotten.layer == "objects":
		variants.append(id)
	for concept in concepts:
		if concept.id == id or concept.inputs.size() == 1:
			for input in concept.inputs:
				if input.source not in variants:
					variants.append(input.source)
			remove_recognizer(concept.id)
		else:
			concept.inputs = concept.inputs.filter(func(input: PatternInput) -> bool: return input.source != id)
			concept.examples_seen = maxi(concept.examples_seen - forgotten.examples_seen, 0)
	for variant in variants:
		var used := state.recognizers.values().any(func(other: PatternRecognizer) -> bool:
			return other.inputs.any(func(input: PatternInput) -> bool: return input.source == variant))
		if state.recognizers.has(variant) and not used:
			remove_recognizer(variant)
	return _accept()


# --- Parameters -------------------------------------------------------------

## path is "group/name", e.g. "memory/retention", or "tick_rate_hz".
func set_parameter(path: String, value: float) -> bool:
	var changed := state.parameters.duplicate(true)
	var group := changed
	var key := path
	if path.contains("/"):
		key = path.get_slice("/", 1)
		var found: Variant = changed.get(path.get_slice("/", 0))
		group = found if found is Dictionary else {}
	if path.get_slice_count("/") > 2 or not group.has(key) or group[key] is Dictionary:
		return _reject("no parameter named " + path)
	group[key] = value
	if not _valid("parameters", changed):
		return false
	state.parameters = MindState.clean_parameters(changed)
	_emit(MindEvent.PARAMETER_CHANGED, path, "", value)
	return true


# --- Helpers ----------------------------------------------------------------

func _accept() -> bool:
	last_error = ""
	return true


func _reject(reason: String) -> bool:
	_emit(MindEvent.COMMAND_REJECTED, reason)
	last_error = reason
	return false


func _valid(part: String, data: Dictionary) -> bool:
	var errors := Contract.check_part(part, data)
	if errors.any(func(error: String) -> bool: return error.begins_with("unstable")):
		return _reject("retention and spread must add up to less than 1")
	return true if errors.is_empty() else _reject("invalid %s: %s" % [part, ", ".join(errors)])


func _has_memory(id: String) -> bool:
	return true if state.memories.has(id) else _reject("no memory with id " + id)


func _erase_link(link: Association) -> void:
	state.erase_association(link)
	_emit(MindEvent.ASSOCIATION_REMOVED, link.source, link.target, link.weight)


func _emit(type: StringName, source: String, target: String = "", strength: float = 0.0) -> void:
	last_error = ""
	var event: MindEvent = MindEvent.create(state.tick, type, source, target, strength)
	event_log.append(event)
	if event_log.size() > MAX_LOG_SIZE:
		event_log.pop_front()
	event_emitted.emit(event)


## Builds a readable id. Labels in other scripts become "item". The first id
## has no number unless numbered is true.
func _unused_id(prefix: String, label: String, taken: Dictionary, numbered: bool = false) -> String:
	var slug := ""
	for character in label.to_lower():
		if (character >= "a" and character <= "z") or (character >= "0" and character <= "9"):
			slug += character
		elif not slug.ends_with("_"):
			slug += "_"
	slug = slug.trim_prefix("_").trim_suffix("_")
	var base := prefix + (slug if slug != "" else "item")
	var id := base + "_1" if numbered else base
	var number := 2
	while taken.has(id):
		id = "%s_%d" % [base, number]
		number += 1
	return id
