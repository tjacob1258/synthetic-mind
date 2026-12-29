extends "res://tests/test_case.gd"
## Phase 5: spreading, link learning, forgetting and expectation.

const Benchmark := preload("res://tests/recognition_benchmark.gd")
const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const AssociationSystem := preload("res://core/memory/association_system.gd")


func test_activation_spreads_by_weight_and_distance() -> void:
	var engine := _engine(["house", "door", "family", "friend", "car"])
	engine.connect_memories("mem:house", "mem:door", 0.8)
	engine.connect_memories("mem:house", "mem:family", 0.2)
	engine.connect_memories("mem:family", "mem:friend", 0.5)
	engine.activate_memory("mem:house")
	engine.step()
	expect_equal(_level(engine, "door"), 0.0, "takes one tick per link")
	engine.step()
	expect_true(absf(_level(engine, "door") - 0.24) < 1e-4, "0.3 * 1.0 * 0.8, got %f" % _level(engine, "door"))
	expect_equal(_level(engine, "friend"), 0.0, "two links away")
	engine.step()
	expect_true(_level(engine, "door") > _level(engine, "family"), "stronger link, more activity")
	expect_true(_level(engine, "family") > _level(engine, "friend") and _level(engine, "friend") > 0.0, "weaker with distance")
	expect_equal(_level(engine, "car"), 0.0, "unlinked")


func test_activity_always_dies_out() -> void:
	# The worst case: everything linked to everything at full weight.
	var labels: Array[String] = []
	for i in 12:
		labels.append("m%d" % i)
	var engine := _engine(labels)
	engine.set_parameter("memory/retention", 0.6)
	engine.set_parameter("memory/spread", 0.39)
	engine.set_parameter("memory/decay_per_second", 0.0)
	for a in labels:
		for b in labels:
			if a != b:
				engine.connect_memories("mem:" + a, "mem:" + b, 1.0)
	engine.activate_memory("mem:m0")
	engine.step()
	var previous := _total(engine)
	var grew := false
	for i in 1000:
		engine.step()
		grew = grew or _total(engine) > previous + 1e-6
		previous = _total(engine)
	expect_true(not grew, "total activity never grows")
	expect_equal(previous, 0.0, "comes to rest")


func test_repeated_pairing_strengthens_a_link() -> void:
	var engine := _engine(["house", "door"])
	var weights: Array[float] = []
	for i in 30:
		engine.activate_memory("mem:house")
		engine.activate_memory("mem:door")
		engine.step()
		weights.append(engine.state.association("mem:house", "mem:door").weight)
		_wait(engine, 20.0)
	expect_true(absf(weights[0] - 0.1) < 1e-3, "first pairing gives the learning rate")
	expect_true(weights[1] > weights[0] and weights[9] > weights[1], "each pairing adds")
	expect_true(weights[1] - weights[0] > weights[29] - weights[28], "by less each time")
	expect_true(weights[29] > 0.7 and weights[29] <= 1.0, "becomes strong: %f" % weights[29])
	var back := engine.state.association("mem:door", "mem:house")
	expect_true(back.weight > 0.7, "in both directions")
	expect_equal(back.origin, "learned", "origin")
	expect_equal(back.coactivations, 30, "counted")


func test_one_after_the_other_also_links() -> void:
	var gained: Array[float] = []
	for gap: float in [0.5, 2.0, 30.0]:
		var engine := _engine(["house", "door"])
		engine.activate_memory("mem:house")
		engine.step()
		_wait(engine, gap)
		engine.activate_memory("mem:door")
		engine.step()
		var link := engine.state.association("mem:house", "mem:door")
		gained.append(link.weight if link != null else 0.0)
	expect_true(gained[0] > gained[1] and gained[1] > 0.0, "less for longer gaps: %s" % str(gained))
	expect_equal(gained[2], 0.0, "not after half a minute")


func test_spreading_alone_never_strengthens() -> void:
	var engine := _engine(["house", "door", "family"])
	engine.set_parameter("memory/decay_per_second", 0.0)
	engine.connect_memories("mem:house", "mem:door", 0.8)
	engine.connect_memories("mem:house", "mem:family", 0.8)
	for i in 100:
		engine.activate_memory("mem:house")
		engine.step()
	expect_true(_level(engine, "door") > 0.1 and _level(engine, "family") > 0.1, "both are active")
	expect_equal(engine.state.association_count(), 2, "no new links")
	expect_equal(engine.state.association("mem:house", "mem:door").weight, 0.8, "weight unchanged")


func test_unused_links_fade() -> void:
	var engine := _engine(["house", "door", "car"])
	engine.set_parameter("memory/decay_per_second", 0.1)
	engine.connect_memories("mem:house", "mem:door", 0.8)
	engine.connect_memories("mem:house", "mem:car", 0.05, "learned")
	_wait(engine, 10.0)
	var weight := engine.state.association("mem:house", "mem:door").weight
	expect_true(absf(weight - 0.8 * exp(-1.0)) < 1e-5, "follows simulated time: %f" % weight)
	_wait(engine, 10.0)
	expect_equal(engine.state.association("mem:house", "mem:car"), null, "faint learned link is forgotten")
	expect_equal(engine.event_log.back().type, MindEvent.ASSOCIATION_REMOVED, "reported")
	_wait(engine, 60.0)
	expect_true(engine.state.association("mem:house", "mem:door") != null, "a link made by hand stays")


func test_forgetting_does_not_depend_on_tick_rate() -> void:
	var weights: Array[float] = []
	for rate: int in [10, 60]:
		var engine := _engine(["house", "door"])
		engine.set_parameter("tick_rate_hz", rate)
		engine.set_parameter("memory/decay_per_second", 0.05)
		engine.connect_memories("mem:house", "mem:door", 0.8)
		_wait(engine, 10.0)
		weights.append(engine.state.association("mem:house", "mem:door").weight)
	expect_true(absf(weights[0] - weights[1]) < 1e-5, "same after 10 seconds: %s" % str(weights))


func test_attention_limits_new_links() -> void:
	var labels: Array[String] = []
	for i in 40:
		labels.append("m%d" % i)
	var engine := _engine(labels)
	for label in labels:
		engine.activate_memory("mem:" + label)
	engine.step()
	expect_equal(engine.state.association_count(), AssociationSystem.MAX_ATTENDED * (AssociationSystem.MAX_ATTENDED - 1), "links")


func test_seeing_things_together_links_them() -> void:
	var engine := Benchmark.taught_mind()
	var drawings := Benchmark.load_drawings(Benchmark.STARTERS)
	for i in 5:
		engine.perceive(Drawing.render(drawings["house"]))
		engine.step()
		_wait(engine, 0.5)
		engine.perceive(Drawing.render(drawings["tree"]))
		engine.step()
		_wait(engine, 20.0)
	var link := engine.state.association("mem:house", "mem:tree")
	expect_true(link != null and link.weight > 0.2, "house and tree are linked")
	# Now a house alone brings a tree to mind, and makes one expected.
	engine.perceive(Drawing.render(drawings["house"]))
	_wait(engine, 0.2)
	expect_true(_level(engine, "tree") > 0.05, "house evokes tree")
	expect_true(engine.state.recognizers["object:tree_1"].expectation > 0.2, "tree is expected")
	expect_equal(engine.state.recognizers["object:cup_1"].expectation, 0.0, "cup is not")
	_wait(engine, 20.0)
	expect_equal(engine.state.recognizers["object:tree_1"].expectation, 0.0, "expectation fades")


func test_expectation_helps_with_hidden_parts() -> void:
	for remove_strokes: bool in [false, true]:
		var score := Benchmark.run_hidden(12, 7000, remove_strokes)
		var name := "parts missing" if remove_strokes else "side covered"
		print("HIDDEN %s: no context %.1f%%, right %.1f%%, wrong %.1f%%, misled %.1f%%" % [
				name, 100 * score.none, 100 * score.right, 100 * score.wrong, 100 * score.misled])
		expect_true(score.right > score.none + 0.15, name + ": the right context helps")
		expect_true(score.misled < 0.05, name + ": the wrong context rarely misleads")


func _engine(labels: Array[String]) -> MindEngine:
	var engine := MindEngine.new(Contract.load_spec().document)
	for label in labels:
		engine.add_memory(label)
	return engine


func _level(engine: MindEngine, label: String) -> float:
	return engine.find_memory(label).activation


func _total(engine: MindEngine) -> float:
	var total := 0.0
	for memory: MemoryNode in engine.state.memories.values():
		total += memory.activation
	return total


func _wait(engine: MindEngine, seconds: float) -> void:
	for i in roundi(seconds / engine.tick_interval()):
		engine.step()
