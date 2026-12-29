extends "res://tests/test_case.gd"
## Engine commands, ticks and events.

const Contract := preload("res://core/contract/contract.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const PatternInput := preload("res://core/model/pattern_input.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")


func test_new_mind_is_valid() -> void:
	var engine := _engine()
	expect_equal(Contract.check("mind_save", engine.state.to_dict()), [] as Array[String], "valid")
	expect_equal(engine.state.parameters["tick_rate_hz"], 20, "tick rate from spec")


func test_activation_rises_then_fades_to_rest() -> void:
	var engine := _engine()
	var house := engine.add_memory("House")
	engine.activate_memory(house.id, 0.8)
	expect_equal(house.activation, 0.0, "waits for the tick")
	engine.step()
	expect_equal(house.activation, 0.8, "activated")
	expect_equal(house.times_activated, 1, "counted")
	engine.step()
	expect_true(absf(house.activation - 0.48) < 1e-8, "retains 60%")
	for i in 30:
		engine.step()
	expect_equal(house.activation, 0.0, "comes to rest")
	expect_equal(house.times_activated, 1, "fading is not activation")
	expect_equal(engine.state.tick, 32, "tick count")
	expect_equal(engine.state.simulated_time_us, 1_600_000, "simulated time")


func test_activation_never_exceeds_one() -> void:
	var engine := _engine()
	var house := engine.add_memory("house")
	for i in 10:
		engine.activate_memory(house.id)
		engine.activate_memory(house.id)
		engine.step()
	expect_equal(house.activation, 1.0, "capped")


func test_rejected_commands_change_nothing() -> void:
	var engine := _engine()
	engine.add_memory("house")
	engine.add_memory("door")
	engine.connect_memories("mem:house", "mem:door", 0.5)
	var before := engine.state.to_dict()
	var attempts: Dictionary[String, Callable] = {
		"empty label": func() -> bool: return engine.add_memory("  ") != null,
		"same label": func() -> bool: return engine.add_memory(" HOUSE ") != null,
		"unknown concept": func() -> bool: return engine.add_memory("x", "concept:nope") != null,
		"unknown memory": func() -> bool: return engine.activate_memory("mem:nope"),
		"zero strength": func() -> bool: return engine.activate_memory("mem:house", 0.0),
		"NaN strength": func() -> bool: return engine.activate_memory("mem:house", NAN),
		"link to nothing": func() -> bool: return engine.connect_memories("mem:house", "mem:nope", 0.5),
		"self link": func() -> bool: return engine.connect_memories("mem:house", "mem:house", 0.5),
		"second link": func() -> bool: return engine.connect_memories("mem:house", "mem:door", 0.9),
		"weight above 1": func() -> bool: return engine.connect_memories("mem:door", "mem:house", 1.1),
		"NaN weight": func() -> bool: return engine.set_association_weight("mem:house", "mem:door", NAN),
		"unknown origin": func() -> bool: return engine.connect_memories("mem:door", "mem:house", 0.5, "magic"),
		"missing link": func() -> bool: return engine.disconnect_memories("mem:door", "mem:house"),
		"unknown parameter": func() -> bool: return engine.set_parameter("memory/nope", 0.5),
		"parameter group": func() -> bool: return engine.set_parameter("memory", 0.5),
		"unknown group": func() -> bool: return engine.set_parameter("nope/retention", 0.5),
		"nested too deep": func() -> bool: return engine.set_parameter("memory/spread/x", 0.5),
		"runaway activation": func() -> bool: return engine.set_parameter("memory/retention", 0.7),
		"fractional tick rate": func() -> bool: return engine.set_parameter("tick_rate_hz", 20.5),
		"empty recognizer": func() -> bool: return engine.add_recognizer(PatternRecognizer.new()),
		"unknown recognizer": func() -> bool: return engine.remove_recognizer("concept:nope"),
		"empty mind name": func() -> bool: return engine.new_mind(" "),
	}
	for attempt in attempts:
		expect_equal(attempts[attempt].call(), false, attempt + " is rejected")
		expect_true(engine.last_error != "", attempt + " gives a reason")
		expect_equal(engine.event_log.back().type, MindEvent.COMMAND_REJECTED, attempt + " is logged")
	expect_equal(engine.state.to_dict(), before, "state unchanged")
	engine.activate_memory("mem:house")
	expect_equal(engine.last_error, "", "error cleared by success")


func test_removing_a_memory_removes_its_links() -> void:
	var engine := _engine()
	for label: String in ["a", "b", "c"]:
		engine.add_memory(label)
	engine.connect_memories("mem:a", "mem:b", 0.5)
	engine.connect_memories("mem:b", "mem:c", 0.5)
	engine.connect_memories("mem:c", "mem:a", 0.5)
	expect_true(engine.remove_memory("mem:b"), "removed")
	expect_equal(engine.state.association_count(), 1, "one link left")
	expect_equal(engine.state.outgoing("mem:a").size(), 0, "outgoing index updated")
	expect_equal(engine.state.incoming("mem:c").size(), 0, "incoming index updated")
	expect_equal(Contract.check("mind_save", engine.state.to_dict()), [] as Array[String], "still valid")


func test_recognizers() -> void:
	var engine := _engine()
	var object := _recognizer("object:house_1", "objects", "shape:triangle")
	expect_true(engine.add_recognizer(object), "object added")
	expect_true(engine.add_recognizer(_recognizer("concept:house", "concepts", "object:house_1")), "concept added")
	object.threshold = 0.1
	expect_true(engine.state.recognizers["object:house_1"].threshold > 0.5, "stored a copy")
	expect_equal(engine.add_memory("x", "object:house_1"), null, "an object is not a concept")
	var memory := engine.add_memory("house", "concept:house")
	expect_true(not engine.remove_recognizer("object:house_1"), "in use")
	expect_true(engine.remove_recognizer("concept:house"), "concept removed")
	expect_equal(memory.concept_id, "", "memory unlinked")
	expect_true(engine.remove_recognizer("object:house_1"), "object removed")


func test_labels_become_unique_ids() -> void:
	var engine := _engine()
	expect_equal(engine.add_memory("Ice cream!").id, "mem:ice_cream", "readable")
	expect_equal(engine.add_memory("ice-cream").id, "mem:ice_cream_2", "unique")
	expect_equal(engine.add_memory("家").id, "mem:item", "other scripts")
	expect_equal(engine.find_memory("ICE CREAM!").id, "mem:ice_cream", "found by label")


func test_events() -> void:
	var engine := _engine()
	var types: Array[StringName] = []
	engine.event_emitted.connect(func(event: MindEvent) -> void: types.append(event.type))
	engine.add_memory("a")
	engine.add_memory("b")
	engine.connect_memories("mem:a", "mem:b", 0.5)
	engine.set_association_weight("mem:a", "mem:b", 0.6)
	engine.activate_memory("mem:a")
	engine.step()
	engine.set_parameter("memory/spread", 0.2)
	engine.remove_memory("mem:a")
	expect_equal(types, [MindEvent.MEMORY_ADDED, MindEvent.MEMORY_ADDED, MindEvent.ASSOCIATION_ADDED,
			MindEvent.ASSOCIATION_CHANGED, MindEvent.MEMORY_ACTIVATED, MindEvent.PARAMETER_CHANGED,
			MindEvent.ASSOCIATION_REMOVED, MindEvent.MEMORY_REMOVED] as Array[StringName], "order")
	for i in 600:
		engine.set_parameter("memory/spread", 0.2)
	expect_equal(engine.event_log.size(), MindEngine.MAX_LOG_SIZE, "log is bounded")


func _engine() -> MindEngine:
	return MindEngine.new(Contract.load_spec().document)


func _recognizer(id: String, layer: String, source: String) -> PatternRecognizer:
	var recognizer := PatternRecognizer.new()
	recognizer.id = id
	recognizer.layer = layer
	var input := PatternInput.new()
	input.source = source
	recognizer.inputs.append(input)
	return recognizer
