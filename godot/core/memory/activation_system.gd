extends RefCounted
## Updates memory activation once per tick:
##
##     a_j <- clamp(retention * a_j + input_j + spread * sum(a_i * w'_ij))
##
## w' is a memory's outgoing weights, scaled down if they add up to more than 1.
## No memory can then pass on more than "spread" times its own activity, and
## since retention + spread < 1, activity without input always dies out.

const MindState := preload("res://core/model/mind_state.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")

## Activity below this counts as none, so fading memories come to rest.
const REST_LEVEL := 1e-4


## Returns the memories that received direct input this tick.
static func step(state: MindState) -> Array[MemoryNode]:
	var retention: float = state.parameters["memory"]["retention"]
	var spread: float = state.parameters["memory"]["spread"]
	var window: float = state.parameters["memory"]["association_window"]
	var trace_retention := exp(-1.0 / (window * state.parameters["tick_rate_hz"]))

	# Collect everything from the old values first, so order does not matter.
	var received: Dictionary[String, float] = {}
	for memory: MemoryNode in state.memories.values():
		if memory.activation <= 0.0:
			continue
		var links := state.outgoing(memory.id)
		var total := 0.0
		for link in links:
			total += link.weight
		var share := spread * memory.activation / maxf(total, 1.0)
		for link in links:
			received[link.target] = received.get(link.target, 0.0) + share * link.weight

	var stimulated: Array[MemoryNode] = []
	for memory: MemoryNode in state.memories.values():
		var level := clampf(retention * memory.activation + memory.pending_input + received.get(memory.id, 0.0), 0.0, 1.0)
		memory.activation = level if level >= REST_LEVEL else 0.0
		var trace := maxf(memory.trace * trace_retention, memory.pending_input)
		memory.trace = trace if trace >= REST_LEVEL else 0.0
		if memory.pending_input > 0.0:
			memory.pending_input = 0.0
			memory.times_activated += 1
			stimulated.append(memory)
	return stimulated
