extends RefCounted
## Loads and validates the JSON documents shared by Blender and Godot.
##
## Two checks run in order: the JSON Schema, then the rules a schema cannot
## express (unique ids, valid references, stable parameters).
##
## Mirrors blender/synthmind/contract.py. Has no scene or UI dependencies.
##
## res://data/shared is a generated copy of the repository's shared/ folder,
## because Godot cannot read outside its project. Refresh it with
## tools/sync_shared.py; never edit it by hand.

const SchemaValidator := preload("res://core/contract/schema_validator.gd")
const SHARED_DIR := "res://data/shared"
const SPEC_PATH := SHARED_DIR + "/mind_spec.json"

static var _schemas := {}


## Outcome of reading a document. `document` is null unless `ok()` is true.
class LoadResult:
	var document: Variant = null
	var errors: Array[String] = []

	func ok() -> bool:
		return errors.is_empty()


## Reads JSON without validating it.
static func read_json(path: String) -> LoadResult:
	var result := LoadResult.new()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		result.errors.append("unreadable " + path)
		return result
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		result.errors.append("malformed %s line %d" % [path, parser.get_error_line()])
		return result
	result.document = parser.data
	return result


## Returns sorted errors for a document of the given kind.
## `kind` is a schema name: mind_spec, layout, snapshot or mind_save.
static func check(kind: String, document: Variant) -> Array[String]:
	var schema := _schema(kind)
	if not schema.ok():
		return schema.errors
	var errors := SchemaValidator.validate(document, schema.document)
	if not errors.is_empty():
		return errors  # The rules below assume a well-formed document.
	match kind:
		"mind_spec":
			_mind_spec_rules(document, errors)
		"layout":
			_unique_ids(document["layers"], "$.layers", errors)
		"snapshot":
			var ids := _unique_ids(document["nodes"], "$.nodes", errors)
			_links(document["associations"], ids, errors)
		"mind_save":
			_mind_save_rules(document, errors)
		_:
			errors.append("unknown_kind " + kind)
	errors.sort()
	return errors


## Checks one part of a mind_save: recognizer, memory, association or
## parameters. The engine uses this so that no command can create a state that
## could not be saved.
static func check_part(part: String, value: Dictionary) -> Array[String]:
	var schema := _schema("mind_save")
	if not schema.ok():
		return schema.errors
	var errors := SchemaValidator.validate(value, {"$ref": "#/$defs/" + part, "$defs": schema.document["$defs"]})
	if part == "parameters" and errors.is_empty():
		_stability(value, "$", errors)
	return errors


## Schemas never change while running, so each is read once.
static func _schema(kind: String) -> LoadResult:
	if not _schemas.has(kind):
		_schemas[kind] = read_json("%s/schemas/%s.schema.json" % [SHARED_DIR, kind])
	return _schemas[kind]


## Reads and validates a document.
static func load_document(kind: String, path: String) -> LoadResult:
	var result := read_json(path)
	if result.ok():
		result.errors = check(kind, result.document)
		if not result.ok():
			result.document = null
	return result


static func load_spec() -> LoadResult:
	return load_document("mind_spec", SPEC_PATH)


## SHA-256 of a file, used to prove both tools read the same bytes.
static func fingerprint(path: String = SPEC_PATH) -> String:
	return FileAccess.get_sha256(path)


static func _unique_ids(items: Array, path: String, errors: Array[String]) -> Dictionary:
	var seen := {}
	for i in items.size():
		var id: String = items[i]["id"]
		if seen.has(id):
			errors.append("duplicate %s[%d].id" % [path, i])
		seen[id] = true
	return seen


static func _links(associations: Array, ids: Dictionary, errors: Array[String]) -> void:
	for i in associations.size():
		var link: Dictionary = associations[i]
		for end: String in ["source", "target"]:
			if not ids.has(link[end]):
				errors.append("reference $.associations[%d].%s" % [i, end])
		if link["source"] == link["target"]:
			errors.append("self_link $.associations[%d]" % i)


static func _stability(parameters: Dictionary, path: String, errors: Array[String]) -> void:
	var memory: Dictionary = parameters["memory"]
	# Total activity can only fade if each tick multiplies it by less than 1.
	if memory["retention"] + memory["spread"] >= 1:
		errors.append("unstable %s.memory" % path)


static func _mind_spec_rules(document: Dictionary, errors: Array[String]) -> void:
	var layers: Array = document["layers"]
	_unique_ids(layers, "$.layers", errors)
	var assets := _unique_ids(document["assets"], "$.assets", errors)
	for i in layers.size():
		if int(layers[i]["index"]) != i:
			errors.append("layer_order $.layers[%d].index" % i)
		if not assets.has(layers[i]["asset"]):
			errors.append("reference $.layers[%d].asset" % i)
	if not assets.has(document["memory_region"]["asset"]):
		errors.append("reference $.memory_region.asset")
	_stability(document["defaults"], "$.defaults", errors)


static func _mind_save_rules(document: Dictionary, errors: Array[String]) -> void:
	var recognizers := _unique_ids(document["recognizers"], "$.recognizers", errors)
	var memories := _unique_ids(document["memories"], "$.memories", errors)
	for i in document["memories"].size():
		var memory: Dictionary = document["memories"][i]
		if memory.has("concept_id") and not recognizers.has(memory["concept_id"]):
			errors.append("reference $.memories[%d].concept_id" % i)
	_links(document["associations"], memories, errors)
	var pairs := {}
	for i in document["associations"].size():
		var pair := [document["associations"][i]["source"], document["associations"][i]["target"]]
		if pairs.has(pair):
			errors.append("duplicate $.associations[%d]" % i)
		pairs[pair] = true
	_stability(document["parameters"], "$.parameters", errors)
