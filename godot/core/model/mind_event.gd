extends RefCounted
## Something that happened in the engine. The view, UI and log listen for these.

const MEMORY_ADDED := &"memory_added"
const MEMORY_REMOVED := &"memory_removed"
const MEMORY_ACTIVATED := &"memory_activated"
const ASSOCIATION_ADDED := &"association_added"
const ASSOCIATION_STRENGTHENED := &"association_strengthened"
const ASSOCIATION_CHANGED := &"association_changed"
const ASSOCIATION_REMOVED := &"association_removed"
const RECOGNIZER_ADDED := &"recognizer_added"
const RECOGNIZER_REMOVED := &"recognizer_removed"
const PATTERN_LEARNED := &"pattern_learned"
const CONCEPT_RECOGNIZED := &"concept_recognized"
const PATTERN_UNRECOGNIZED := &"pattern_unrecognized"
const MIND_RENAMED := &"mind_renamed"
const PARAMETER_CHANGED := &"parameter_changed"
const COMMAND_REJECTED := &"command_rejected"

var tick := 0
var type := &""
## Id of the node concerned, a link's source, a parameter's name, or the reason
## a command was rejected.
var source := ""
## A link's target; otherwise empty.
var target := ""
## Activation, weight, new value, number of examples or novelty, by type.
var strength := 0.0


static func create(at_tick: int, event_type: StringName, from: String, to: String = "", value: float = 0.0) -> RefCounted:
	var event := new()
	event.tick = at_tick
	event.type = event_type
	event.source = from
	event.target = to
	event.strength = value
	return event


func _to_string() -> String:
	var text := "[%d] %s %s" % [tick, type, source]
	if target != "":
		text += " -> " + target
	return text + " (%.3f)" % strength
