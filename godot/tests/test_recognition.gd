extends "res://tests/test_case.gd"
## Phase 4's goal, plus teaching, novelty and the link to memory.

const Benchmark := preload("res://tests/recognition_benchmark.gd")
const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindEvent := preload("res://core/model/mind_event.gd")
const MindState := preload("res://core/model/mind_state.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const ObjectLayer := preload("res://core/perception/object_layer.gd")

var _drawings := Benchmark.load_drawings(Benchmark.STARTERS)


func test_goal_90_percent_on_unseen_variants() -> void:
	var minds: Array[MindState] = [Benchmark.taught_mind().state]
	var score := Benchmark.run(minds, _drawings, Benchmark.CONDITIONS["all"], 15, 5000)[0]
	expect_true(score.accuracy() >= 0.9, "accuracy %.3f, mistakes %s" % [score.accuracy(), score.mistakes])
	var unfamiliar := Benchmark.run(minds, Benchmark.load_drawings(Benchmark.UNFAMILIAR), Benchmark.CONDITIONS["all"], 8, 6000, true)[0]
	expect_true(unfamiliar.accuracy() >= 0.9, "unfamiliar rejected %.3f, mistakes %s" % [unfamiliar.accuracy(), unfamiliar.mistakes])
	print("ACCURACY variants %.1f%%, unfamiliar rejected %.1f%%" % [100 * score.accuracy(), 100 * unfamiliar.accuracy()])


func test_starter_concepts_match_the_spec() -> void:
	expect_equal(_drawings.keys(), Contract.load_spec().document["starter_concepts"], "names")


func test_teaching_then_recognizing_activates_the_memory() -> void:
	var engine := _engine()
	expect_equal(engine.perceive(_picture("house")).best(), "", "knows nothing yet")
	expect_equal(engine.event_log.back().type, MindEvent.PATTERN_UNRECOGNIZED, "says so")
	expect_equal(engine.teach("House", _picture("house")), "object:house_1", "learns")
	var result := engine.perceive(_picture("house"))
	expect_equal(result.recognized, ["concept:house"] as Array[String], "recognizes")
	expect_true(result.novelty() < 0.05, "familiar")
	var memory := engine.find_memory("house")
	expect_equal(memory.concept_id, "concept:house", "memory is linked")
	expect_equal(memory.activation, 0.0, "waits for the tick")
	engine.step()
	expect_true(memory.activation > 0.9, "memory is active")
	expect_equal(engine.perceive(_picture("tree")).best(), "", "a tree is new")


func test_similar_examples_refine_and_different_ones_add_a_variant() -> void:
	var engine := _engine()
	engine.teach("house", _picture("house"))
	var random := RandomNumberGenerator.new()
	random.seed = 1
	var second := engine.teach("HOUSE", Benchmark.picture(_drawings["house"], {"shift": 0.05, "scale": [0.8, 0.9]}, random))
	expect_equal(second, "object:house_1", "refined")
	expect_equal(engine.state.recognizers["object:house_1"].examples_seen, 2, "counted")
	expect_equal(engine.teach("house", _picture("cup")), "object:house_2", "new variant")
	expect_equal(engine.find_concept("house").inputs.size(), 2, "concept has both")
	for name: String in ["house", "cup"]:
		expect_equal(engine.perceive(_picture(name)).best(), "concept:house", name + " drawing is a house")
	expect_equal(engine.state.memories.size(), 1, "one memory")


func test_teaching_links_an_existing_memory() -> void:
	var engine := _engine()
	engine.add_memory("Sun")
	engine.teach("sun", _picture("sun"))
	expect_equal(engine.state.memories.size(), 1, "no duplicate")
	expect_equal(engine.find_memory("sun").concept_id, "concept:sun", "linked")


func test_two_objects_in_one_picture() -> void:
	var engine := Benchmark.taught_mind()
	var values := PackedFloat32Array()
	values.resize(64 * 64)
	for side: Array in [["house", -0.25], ["tree", 0.25]]:
		var placement := Drawing.Placement.new()
		placement.scale = 0.6
		placement.offset = Vector2(side[1], 0)
		var pixels := Drawing.render(_drawings[side[0]], placement)
		for i in values.size():
			values[i] = maxf(values[i], pixels[i])
	var found := engine.perceive(values).recognized
	found.sort()
	expect_equal(found, ["concept:house", "concept:tree"] as Array[String], "both found")


func test_expectation_tips_the_balance_only_with_evidence() -> void:
	var parameters: Dictionary = _engine().state.parameters["recognition"]
	var recognizer := PatternRecognizer.new()
	recognizer.gain = 12.0
	recognizer.threshold = 0.6
	expect_true(ObjectLayer.activation(recognizer, 0.55, parameters) < 0.5, "not quite")
	recognizer.expectation = 1.0
	expect_true(ObjectLayer.activation(recognizer, 0.55, parameters) > 0.5, "expected")
	expect_true(ObjectLayer.activation(recognizer, 0.3, parameters) < 0.1, "too little evidence")
	expect_equal(ObjectLayer.activation(recognizer, 0.0, parameters), 0.0, "no evidence")


func test_invalid_teaching_changes_nothing() -> void:
	var engine := _engine()
	var before := engine.state.to_dict()
	var blank := PackedFloat32Array()
	blank.resize(64 * 64)
	var broken := _picture("house")
	broken[5] = NAN
	expect_equal(engine.teach("x", blank), "", "blank picture")
	expect_equal(engine.last_error, "no clear shapes in the picture", "reason")
	expect_equal(engine.teach(" ", _picture("house")), "", "no label")
	expect_equal(engine.teach("x", PackedFloat32Array([1.0])), "", "wrong size")
	expect_equal(engine.teach("x", broken), "", "NaN")
	expect_equal(engine.perceive(broken), null, "NaN picture")
	expect_equal(engine.state.to_dict(), before, "unchanged")
	expect_true(engine.perceive(blank).is_blank(), "a blank picture may be shown")


func test_reloaded_mind_recognizes_identically() -> void:
	var engine := Benchmark.taught_mind(5)
	expect_equal(Contract.check("mind_save", engine.state.to_dict()), [] as Array[String], "valid")
	var copy := _engine()
	var text := JSON.stringify(engine.state.to_dict(), "", false, true)
	expect_equal(copy.load_document(JSON.parse_string(text)), [] as Array[String], "loads")
	expect_true(copy.state.to_dict() == engine.state.to_dict(), "identical")
	for name: String in _drawings:
		expect_equal(copy.perceive(_picture(name)).concepts, engine.perceive(_picture(name)).concepts, name)


func _engine() -> MindEngine:
	return MindEngine.new(Contract.load_spec().document)


func _picture(name: String) -> PackedFloat32Array:
	return Drawing.render(_drawings[name])
