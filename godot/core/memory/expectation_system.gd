extends RefCounted
## Sends expectations from active memories down to the recognizers.
##
## When "house" makes "door" active, a door becomes easier to recognize. The
## object layer adds the expectation to its evidence, but only if the picture
## itself already provides some.

const MindState := preload("res://core/model/mind_state.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")

## Activity that counts as fully expected. A memory reached only by spreading
## rarely exceeds this.
const FULL_EXPECTATION := 0.25


static func step(state: MindState) -> void:
	for recognizer in state.recognizers.values():
		recognizer.expectation = 0.0
	for memory: MemoryNode in state.memories.values():
		if memory.concept_id == "" or memory.activation <= 0.0:
			continue
		var concept := state.recognizers[memory.concept_id]
		concept.expectation = maxf(concept.expectation, minf(memory.activation / FULL_EXPECTATION, 1.0))
		for input in concept.inputs:
			if state.recognizers.has(input.source):
				var variant := state.recognizers[input.source]
				variant.expectation = maxf(variant.expectation, concept.expectation)
