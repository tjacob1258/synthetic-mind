extends RefCounted
## Which file the current mind belongs to, and whether it has unsaved changes.

const MindController := preload("res://app/mind_controller.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const StarterMind := preload("res://app/starter_mind.gd")
## Everyday activity that is not worth a "save first?" question.
const PASSING: Array[StringName] = [
	MindEvent.MEMORY_ACTIVATED, MindEvent.CONCEPT_RECOGNIZED,
	MindEvent.PATTERN_UNRECOGNIZED, MindEvent.COMMAND_REJECTED,
]

var controller: MindController
## The save this mind came from or was last written to, or "" if none.
var slot := ""
var unsaved := false


func _init(mind_controller: MindController) -> void:
	controller = mind_controller
	controller.engine.event_emitted.connect(func(event: MindEvent) -> void:
		if event.type not in PASSING:
			unsaved = true)


## Opens the mind used last, or the starter mind. Returns the outcome of
## opening, or null if there was nothing to open.
func resume() -> MindController.MindStore.LoadOutcome:
	var last := controller.store.remembered()
	var outcome := open(last) if last != "" else null
	if outcome == null or not outcome.ok():
		start_new("Starter mind", true)
	return outcome


func start_new(mind_name: String, with_starter: bool) -> bool:
	if not controller.engine.new_mind(mind_name):
		return false
	if with_starter:
		StarterMind.fill(controller.engine)
	slot = ""
	unsaved = false
	return true


## The file name used for a mind's name.
static func slot_for(mind_name: String) -> String:
	var result := ""
	for character in mind_name.strip_edges().to_lower():
		if (character >= "a" and character <= "z") or (character >= "0" and character <= "9"):
			result += character
		elif not result.ends_with("_") and result != "":
			result += "_"
	result = result.left(50).trim_suffix("_")
	# Names in other scripts still need distinct files.
	return result if result != "" else "mind_%x" % mind_name.strip_edges().hash()


## True if saving under this name would replace a different mind's file.
func would_replace(mind_name: String) -> bool:
	var target := slot_for(mind_name)
	return target != slot and target in controller.store.list_slots()


## Returns errors, empty on success.
func save_as(mind_name: String) -> Array[String]:
	if mind_name.strip_edges() != controller.engine.state.name and not controller.engine.rename_mind(mind_name):
		return [controller.engine.last_error]
	return _save(slot_for(mind_name))


func save() -> Array[String]:
	return _save(slot)


func open(from_slot: String) -> MindController.MindStore.LoadOutcome:
	var outcome := controller.load_mind(from_slot)
	if outcome.ok():
		_use(from_slot)
	return outcome


func _save(to_slot: String) -> Array[String]:
	var errors := controller.save_mind(to_slot)
	if errors.is_empty():
		_use(to_slot)
	return errors


func _use(new_slot: String) -> void:
	slot = new_slot
	unsaved = false
	controller.store.remember(slot)
