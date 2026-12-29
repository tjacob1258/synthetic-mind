extends "res://tests/test_case.gd"
## Phase 3's goal: save and reload gives an identical mind.

const Contract := preload("res://core/contract/contract.gd")
const Exact := preload("res://core/model/exact.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindStore := preload("res://core/persistence/mind_store.gd")
const PatternInput := preload("res://core/model/pattern_input.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const FOLDER := "user://test_minds"
const SLOT := "test"

var _store := MindStore.new(FOLDER)


func test_numbers_survive_json_exactly() -> void:
	var random := _random(1)
	var values: Array[float] = []
	for i in 50_000:
		values.append(Exact.snap(random.randf() * [1e-6, 1.0, 1.0, 1000.0][i % 4]))
	var parsed: Array = JSON.parse_string(JSON.stringify(values, "", false, true))
	var changed := 0
	for i in values.size():
		changed += int(Exact.snap(parsed[i]) != values[i])
	expect_equal(changed, 0, "changed values")
	var large := 9_007_199_254_740_991  # The largest whole number JSON keeps exactly.
	expect_equal(int(JSON.parse_string(JSON.stringify(large))), large, "large whole number")


func test_reloaded_mind_is_identical_and_behaves_identically() -> void:
	for mind_seed in 5:
		var original := _random_mind(mind_seed)
		expect_equal(_store.save(original.state, SLOT), [] as Array[String], "saves")
		var outcome := _store.load_mind(SLOT)
		expect_true(outcome.ok() and not outcome.from_backup, "loads")
		var copy := MindEngine.new(Contract.load_spec().document)
		expect_equal(copy.load_document(outcome.document), [] as Array[String], "is accepted")
		expect_true(copy.state.to_dict() == original.state.to_dict(), "seed %d is identical" % mind_seed)
		_run(original, _random(99), 200)
		_run(copy, _random(99), 200)
		expect_true(copy.state.to_dict() == original.state.to_dict(), "seed %d stays identical" % mind_seed)
	_clean_up()


func test_damaged_save_falls_back_to_backup() -> void:
	var engine := _random_mind(1)
	_store.save(engine.state, SLOT)
	var first := engine.state.to_dict()
	engine.step()
	_store.save(engine.state, SLOT)
	for damage: String in ["{ \"format_version\": 1, \"na", "", "{}"]:
		_write(_store.path_of(SLOT), damage)
		var outcome := _store.load_mind(SLOT)
		expect_true(outcome.ok() and outcome.from_backup, "recovers")
		expect_true(not outcome.errors.is_empty(), "reports the damage")
		expect_equal(int(outcome.document["tick"]), int(first["tick"]), "previous save")
	# Saving over a damaged file must not replace the good backup with it.
	_store.save(engine.state, SLOT)
	DirAccess.remove_absolute(_store.path_of(SLOT))
	expect_true(_store.load_mind(SLOT).from_backup, "backup survived")
	expect_equal(_store.list_slots(), [SLOT] as Array[String], "still listed")
	_clean_up()


func test_failed_load_keeps_current_mind() -> void:
	var engine := _random_mind(2)
	var before := engine.state.to_dict()
	var newer := engine.state.to_dict()
	newer["format_version"] = 2
	expect_equal(engine.load_document(newer), ["const $.format_version"] as Array[String], "newer format")
	expect_true(not engine.load_document(null).is_empty(), "not a document")
	expect_equal(engine.state.to_dict(), before, "mind kept")
	expect_true(not _store.load_mind("missing").ok(), "missing slot")


func test_invalid_mind_does_not_replace_save() -> void:
	var engine := _random_mind(3)
	_store.save(engine.state, SLOT)
	var good := FileAccess.get_file_as_string(_store.path_of(SLOT))
	engine.state.memories.values()[0].activation = 5.0  # Bypasses the commands.
	expect_true(not _store.save(engine.state, SLOT).is_empty(), "save refused")
	expect_equal(FileAccess.get_file_as_string(_store.path_of(SLOT)), good, "old save untouched")
	expect_true(not FileAccess.file_exists(_store.path_of(SLOT) + ".tmp"), "no leftovers")
	_clean_up()


func test_slot_names_cannot_escape_the_folder() -> void:
	var engine := _random_mind(4)
	for slot: String in ["", "../escape", "a/b", "A", "a.b", "a\n"]:
		expect_true(not _store.save(engine.state, slot).is_empty(), "save " + slot.c_escape())
		expect_true(not _store.load_mind(slot).ok(), "load " + slot.c_escape())


## Builds a mind with every kind of data, stopped mid-activity.
func _random_mind(mind_seed: int) -> MindEngine:
	var random := _random(mind_seed)
	var engine := MindEngine.new(Contract.load_spec().document, "Mind %d é家" % mind_seed)
	engine.set_parameter("memory/retention", random.randf_range(0.4, 0.65))
	for i in 6:
		var recognizer := PatternRecognizer.new()
		recognizer.id = "concept:c%d" % i
		recognizer.layer = "concepts"
		recognizer.label = "c%d" % i
		recognizer.threshold = random.randf()
		recognizer.gain = random.randf_range(1, 40)
		for j in 3:
			var input := PatternInput.new()
			input.source = "object:o%d" % j
			input.weight = random.randf()
			input.expected_size = random.randf() * 64
			input.size_variability = random.randf_range(0.01, 5)
			input.expected_x = random.randf_range(-64, 64)
			input.expected_y = random.randf_range(-64, 64)
			input.position_variability = random.randf_range(0.01, 5)
			recognizer.inputs.append(input)
		expect_true(engine.add_recognizer(recognizer), "recognizer added")
	for i in 40:
		engine.add_memory("Memory %d \"é家\"\\" % i, "concept:c%d" % i if i < 6 else "")
	engine.state.memories.values()[0].thumbnail_png_base64 = "iVBORw0KGgo="
	_run(engine, random, 100)
	engine.activate_memory(engine.state.memories.keys()[3], 0.37)  # Not yet applied.
	return engine


## Issues random commands, including some that are rejected.
func _run(engine: MindEngine, random: RandomNumberGenerator, ticks: int) -> void:
	for i in ticks:
		var ids: Array = engine.state.memories.keys()
		var a: String = ids[random.randi() % ids.size()]
		var b: String = ids[random.randi() % ids.size()]
		engine.connect_memories(a, b, random.randf())
		engine.activate_memory(b, random.randf_range(0.01, 1.0))
		if i % 7 == 0:
			engine.set_association_weight(a, b, random.randf())
		if i % 50 == 49:
			engine.remove_memory(a)
		engine.step()


func _random(value: int) -> RandomNumberGenerator:
	var random := RandomNumberGenerator.new()
	random.seed = value
	return random


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _clean_up() -> void:
	for ending: String in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(_store.path_of(SLOT) + ending):
			DirAccess.remove_absolute(_store.path_of(SLOT) + ending)
	DirAccess.remove_absolute(FOLDER)
