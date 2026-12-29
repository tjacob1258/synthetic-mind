extends RefCounted
## Strengthens links between memories used together, and lets all links fade.
##
##     strengthen: w <- w + rate * trace_i * trace_j * (1 - w)
##     forget:     w <- w * exp(-decay * seconds)
##
## Only direct activation leaves a trace. If activation that merely spread also
## counted, the network would keep reinforcing its own guesses.

const MindState := preload("res://core/model/mind_state.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const Association := preload("res://core/model/association.gd")

## Limited attention: only this many of the freshest memories can be linked at
## once. Otherwise activating n memories would create n * n links.
const MAX_ATTENDED := 8
## Weaker learned links are not created, and are removed once they fade.
const MIN_WEIGHT := 0.01


## What changed in one tick.
class Changes:
	var added: Array[Association] = []
	var strengthened: Array[Association] = []
	var forgotten: Array[Association] = []


## stimulated holds the memories that received direct input this tick.
static func step(state: MindState, stimulated: Array[MemoryNode]) -> Changes:
	var changes := Changes.new()
	_forget(state, changes)
	if not stimulated.is_empty():
		_strengthen(state, stimulated, changes)
	return changes


static func _strengthen(state: MindState, stimulated: Array[MemoryNode], changes: Changes) -> void:
	var rate: float = state.parameters["memory"]["learning_rate"]
	var attended: Array[MemoryNode] = []
	for memory: MemoryNode in state.memories.values():
		if memory.trace > 0.0:
			attended.append(memory)
	attended.sort_custom(func(a: MemoryNode, b: MemoryNode) -> bool:
		return a.trace > b.trace if a.trace != b.trace else a.id < b.id)
	attended = attended.slice(0, MAX_ATTENDED)
	for i in attended.size():
		for j in range(i + 1, attended.size()):
			# Nothing new happened between two memories that are both only fading.
			if attended[i] in stimulated or attended[j] in stimulated:
				var amount := rate * attended[i].trace * attended[j].trace
				_strengthen_link(state, attended[i].id, attended[j].id, amount, changes)
				_strengthen_link(state, attended[j].id, attended[i].id, amount, changes)


static func _strengthen_link(state: MindState, source: String, target: String, amount: float, changes: Changes) -> void:
	var link := state.association(source, target)
	if link == null:
		if amount < MIN_WEIGHT:
			return
		link = Association.new()
		link.source = source
		link.target = target
		link.origin = Association.LEARNED
		state.insert_association(link)
		changes.added.append(link)
	else:
		changes.strengthened.append(link)
	link.weight = minf(link.weight + amount * (1.0 - link.weight), 1.0)
	link.coactivations += 1
	link.last_used_tick = state.tick


## Links made by the user fade too, but are never removed.
static func _forget(state: MindState, changes: Changes) -> void:
	var decay: float = state.parameters["memory"]["decay_per_second"]
	if decay <= 0.0:
		return
	var remaining := exp(-decay / state.parameters["tick_rate_hz"])
	for link in state.associations():
		link.weight *= remaining
		if link.weight < MIN_WEIGHT and link.origin == Association.LEARNED:
			changes.forgotten.append(link)
	for link in changes.forgotten:
		state.erase_association(link)
