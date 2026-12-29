extends "res://tests/test_case.gd"
## Contract tests. The Python runner checks the same cases.

const Contract := preload("res://core/contract/contract.gd")
const SchemaValidator := preload("res://core/contract/schema_validator.gd")
const FIXTURES := Contract.SHARED_DIR + "/fixtures"


func test_shared_cases() -> void:
	var cases: Array = Contract.read_json(FIXTURES + "/cases.json").document
	expect_true(not cases.is_empty(), "cases exist")
	for case: Dictionary in cases:
		var expected: Array[String] = []
		expected.assign(case["errors"])
		expect_equal(Contract.check(case["schema"], _build_case(case)), expected, case["name"])
	print("CASES_CHECKED %d" % cases.size())


func test_spec_loads() -> void:
	var result := Contract.load_spec()
	expect_equal(result.errors, [] as Array[String], "spec is valid")
	var ids: Array = result.document["layers"].map(func(layer: Dictionary) -> String: return layer["id"])
	expect_equal(ids, ["pixels", "edges", "shapes", "objects", "concepts"], "layer order")
	print("SPEC_FINGERPRINT " + Contract.fingerprint())


func test_bad_schemas_are_rejected() -> void:
	var expected: Array[String] = ["schema_error $"]
	expect_equal(SchemaValidator.validate(1, {"multipleOf": 2}), expected, "unsupported keyword")
	expect_equal(SchemaValidator.validate(1, {"$ref": "#/$defs/nope"}), expected, "unresolved ref")


func test_non_finite_numbers_are_rejected() -> void:
	var expected: Array[String] = ["type $"]
	for value: float in [NAN, INF]:
		expect_equal(SchemaValidator.validate(value, {"type": "number", "minimum": 0}), expected, str(value))


func test_malformed_and_missing_files() -> void:
	var path := "user://test_malformed.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{ not json")
	file.close()
	expect_true(not Contract.load_document("mind_spec", path).ok(), "malformed file fails")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	expect_true(not Contract.load_document("mind_spec", path).ok(), "missing file fails")


## Takes a valid document and applies the case's edits.
func _build_case(case: Dictionary) -> Variant:
	var kind: String = case["schema"]
	var path := Contract.SPEC_PATH if kind == "mind_spec" else "%s/%s.valid.json" % [FIXTURES, kind]
	var document: Variant = Contract.read_json(path).document
	for edit: Dictionary in case["set"]:
		var keys: Array = edit["path"]
		_parent(document, keys)[keys.back()] = edit["value"]
	for keys: Array in case["remove"]:
		_parent(document, keys).erase(keys.back())
	return document


func _parent(document: Variant, keys: Array) -> Variant:
	for key: Variant in keys.slice(0, -1):
		document = document[key]
	return document
