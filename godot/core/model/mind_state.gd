extends RefCounted
## Everything one mind knows. Pure data: MindEngine holds the rules.
##
## Dictionaries keep insertion order and are saved in that order, so a reloaded
## mind processes its nodes in the same sequence as the original.

const Exact := preload("res://core/model/exact.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const Association := preload("res://core/model/association.gd")
const FORMAT_VERSION := 1

var name := ""
var spec_version := ""
var tick := 0
## Whole microseconds, so that long runs stay exact.
var simulated_time_us := 0
## Same shape as "defaults" in mind_spec.json.
var parameters := {}
var recognizers: Dictionary[String, PatternRecognizer] = {}
var memories: Dictionary[String, MemoryNode] = {}

var _associations: Dictionary[String, Association] = {}
# Links by the memory they leave and enter. Derived, so not saved.
var _outgoing: Dictionary[String, Array] = {}
var _incoming: Dictionary[String, Array] = {}


func associations() -> Array[Association]:
	return _associations.values()


func association_count() -> int:
	return _associations.size()


## Returns null if there is no such link.
func association(source: String, target: String) -> Association:
	return _associations.get(_key(source, target))


func outgoing(memory_id: String) -> Array[Association]:
	var links: Array[Association] = []
	links.assign(_outgoing.get(memory_id, []))
	return links


func incoming(memory_id: String) -> Array[Association]:
	var links: Array[Association] = []
	links.assign(_incoming.get(memory_id, []))
	return links


func insert_association(link: Association) -> void:
	_associations[_key(link.source, link.target)] = link
	_outgoing.get_or_add(link.source, []).append(link)
	_incoming.get_or_add(link.target, []).append(link)


func erase_association(link: Association) -> void:
	_associations.erase(_key(link.source, link.target))
	_outgoing[link.source].erase(link)
	_incoming[link.target].erase(link)


## Returns a mind_save document. See shared/schemas/mind_save.schema.json.
func to_dict() -> Dictionary:
	return {
		"format_version": FORMAT_VERSION,
		"spec_version": spec_version,
		"name": name,
		"tick": tick,
		"simulated_time_us": simulated_time_us,
		"parameters": parameters.duplicate(true),
		"recognizers": recognizers.values().map(func(r: PatternRecognizer) -> Dictionary: return r.to_dict()),
		"memories": memories.values().map(func(m: MemoryNode) -> Dictionary: return m.to_dict()),
		"associations": _associations.values().map(func(a: Association) -> Dictionary: return a.to_dict()),
	}


## Expects a document that already passed Contract.check("mind_save", ...).
static func from_dict(data: Dictionary) -> RefCounted:
	var state := new()
	state.name = data["name"]
	state.spec_version = data["spec_version"]
	state.tick = int(data["tick"])
	state.simulated_time_us = int(data["simulated_time_us"])
	state.parameters = clean_parameters(data["parameters"])
	for item: Dictionary in data["recognizers"]:
		state.recognizers[item["id"]] = PatternRecognizer.from_dict(item)
	for item: Dictionary in data["memories"]:
		state.memories[item["id"]] = MemoryNode.from_dict(item)
	for item: Dictionary in data["associations"]:
		state.insert_association(Association.from_dict(item))
	return state


## Copies parameters, restoring the types that JSON loses.
static func clean_parameters(source: Dictionary) -> Dictionary:
	var copy: Dictionary = Exact.snap_all(source)
	copy["tick_rate_hz"] = int(source["tick_rate_hz"])
	return copy


static func _key(source: String, target: String) -> String:
	return source + ">" + target  # Ids cannot contain ">".
