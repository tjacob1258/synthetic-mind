extends RefCounted
## Small JSON Schema validator. Godot has none built in.
##
## Supports only the keywords this project uses. An unknown keyword is reported
## as a "schema_error", so a schema can never look enforced when it is not.
##
## Mirrors blender/synthmind/schema_validator.py. Both are held to the same
## expected results by shared/fixtures/cases.json; change them together.
##
## Errors are strings of the form "<code> <path>", e.g. "type $.layers[0].index".

const SUPPORTED: Array[String] = [
	"$schema", "$defs", "$ref", "title", "description", "type", "properties",
	"required", "additionalProperties", "enum", "const", "minimum", "maximum",
	"exclusiveMinimum", "minLength", "pattern", "items", "minItems", "maxItems",
]
const REF_PREFIX := "#/$defs/"


## Returns a sorted list of errors; an empty list means valid.
static func validate(value: Variant, schema: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	_check(value, schema, schema, "$", errors)
	errors.sort()
	return errors


static func _is_number(value: Variant) -> bool:
	return value is int or value is float


static func _is_type(value: Variant, type_name: String) -> bool:
	match type_name:
		"object":
			return value is Dictionary
		"array":
			return value is Array
		"string":
			return value is String
		"boolean":
			return value is bool
		"number":
			return _is_number(value) and is_finite(value)
		"integer":
			# Godot parses every JSON number as a float, so check the value.
			return _is_number(value) and is_finite(value) and value == floor(value)
	return false


## Equality that never compares unrelated types, which GDScript treats as an error.
static func _same(a: Variant, b: Variant) -> bool:
	if _is_number(a) and _is_number(b):
		return a == b
	return typeof(a) == typeof(b) and a == b


static func _check(value: Variant, schema: Dictionary, root: Dictionary, path: String, errors: Array[String]) -> void:
	while schema.has("$ref"):
		var ref: String = schema["$ref"]
		var definitions: Dictionary = root.get("$defs", {})
		var ref_name := ref.trim_prefix(REF_PREFIX)
		if not ref.begins_with(REF_PREFIX) or not definitions.has(ref_name):
			errors.append("schema_error " + path)
			return
		schema = definitions[ref_name]

	for keyword: String in schema:
		if keyword not in SUPPORTED:
			errors.append("schema_error " + path)
			return

	if schema.has("type") and not _is_type(value, schema["type"]):
		errors.append("type " + path)
		return
	if schema.has("const") and not _same(value, schema["const"]):
		errors.append("const " + path)
	if schema.has("enum"):
		var allowed: Array = schema["enum"]
		if not allowed.any(func(option: Variant) -> bool: return _same(value, option)):
			errors.append("enum " + path)

	if _is_number(value):
		if schema.has("minimum") and value < schema["minimum"]:
			errors.append("minimum " + path)
		if schema.has("maximum") and value > schema["maximum"]:
			errors.append("maximum " + path)
		if schema.has("exclusiveMinimum") and value <= schema["exclusiveMinimum"]:
			errors.append("exclusiveMinimum " + path)
	elif value is String:
		_check_string(value, schema, path, errors)
	elif value is Array:
		_check_array(value, schema, root, path, errors)
	elif value is Dictionary:
		_check_object(value, schema, root, path, errors)


static func _check_string(value: String, schema: Dictionary, path: String, errors: Array[String]) -> void:
	if value.length() < schema.get("minLength", 0):
		errors.append("minLength " + path)
	if schema.has("pattern"):
		var regex := RegEx.create_from_string(schema["pattern"])
		if not regex.is_valid():
			errors.append("schema_error " + path)
		elif regex.search(value) == null:
			errors.append("pattern " + path)


static func _check_array(value: Array, schema: Dictionary, root: Dictionary, path: String, errors: Array[String]) -> void:
	if value.size() < schema.get("minItems", 0):
		errors.append("minItems " + path)
	if schema.has("maxItems") and value.size() > schema["maxItems"]:
		errors.append("maxItems " + path)
	if schema.has("items"):
		for i in value.size():
			_check(value[i], schema["items"], root, "%s[%d]" % [path, i], errors)


static func _check_object(value: Dictionary, schema: Dictionary, root: Dictionary, path: String, errors: Array[String]) -> void:
	var properties: Dictionary = schema.get("properties", {})
	for key: String in schema.get("required", []):
		if not value.has(key):
			errors.append("required %s.%s" % [path, key])
	for key: String in value:
		if properties.has(key):
			_check(value[key], properties[key], root, "%s.%s" % [path, key], errors)
		elif schema.get("additionalProperties", true) is bool and not schema.get("additionalProperties", true):
			errors.append("additionalProperties %s.%s" % [path, key])
