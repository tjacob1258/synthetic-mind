"""Small JSON Schema validator (Blender's Python does not ship `jsonschema`).

Supports only the keywords this project uses. An unknown keyword raises
SchemaError, so a schema can never look enforced when it is not.

Mirrors godot/core/contract/schema_validator.gd. Both are held to the same
expected results by shared/fixtures/cases.json; change them together.

Errors are strings of the form "<code> <path>", e.g. "type $.layers[0].index".
"""

import math
import re

SUPPORTED = {
    "$schema", "$defs", "$ref", "title", "description", "type", "properties",
    "required", "additionalProperties", "enum", "const", "minimum", "maximum",
    "exclusiveMinimum", "minLength", "pattern", "items", "minItems", "maxItems",
}


class SchemaError(Exception):
    """The schema itself is invalid or uses an unsupported keyword."""


def validate(value, schema):
    """Return a sorted list of errors; an empty list means valid."""
    errors = []
    _check(value, schema, schema, "$", errors)
    return sorted(errors)


def _is_number(value):
    # bool is a subclass of int in Python, but not a number in JSON.
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def _is_type(value, name):
    if name == "object":
        return isinstance(value, dict)
    if name == "array":
        return isinstance(value, list)
    if name == "string":
        return isinstance(value, str)
    if name == "boolean":
        return isinstance(value, bool)
    if name == "number":
        return _is_number(value) and math.isfinite(value)
    if name == "integer":
        return _is_number(value) and math.isfinite(value) and value % 1 == 0
    raise SchemaError(f"unsupported type: {name}")


def _same(a, b):
    """Equality that does not treat True as 1."""
    return isinstance(a, bool) == isinstance(b, bool) and a == b


def _resolve(schema, root):
    while "$ref" in schema:
        ref = schema["$ref"]
        name = ref.removeprefix("#/$defs/")
        if name == ref or name not in root.get("$defs", {}):
            raise SchemaError(f"unresolved $ref: {ref}")
        schema = root["$defs"][name]
    return schema


def _check(value, schema, root, path, errors):
    schema = _resolve(schema, root)
    unknown = set(schema) - SUPPORTED
    if unknown:
        raise SchemaError(f"unsupported keywords at {path}: {sorted(unknown)}")

    def fail(code, where=path):
        errors.append(f"{code} {where}")

    if "type" in schema and not _is_type(value, schema["type"]):
        fail("type")
        return
    if "const" in schema and not _same(value, schema["const"]):
        fail("const")
    if "enum" in schema and not any(_same(value, e) for e in schema["enum"]):
        fail("enum")

    if _is_number(value):
        if "minimum" in schema and value < schema["minimum"]:
            fail("minimum")
        if "maximum" in schema and value > schema["maximum"]:
            fail("maximum")
        if "exclusiveMinimum" in schema and value <= schema["exclusiveMinimum"]:
            fail("exclusiveMinimum")
    elif isinstance(value, str):
        if len(value) < schema.get("minLength", 0):
            fail("minLength")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            fail("pattern")
    elif isinstance(value, list):
        if len(value) < schema.get("minItems", 0):
            fail("minItems")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            fail("maxItems")
        if "items" in schema:
            for i, item in enumerate(value):
                _check(item, schema["items"], root, f"{path}[{i}]", errors)
    elif isinstance(value, dict):
        properties = schema.get("properties", {})
        for key in schema.get("required", []):
            if key not in value:
                fail("required", f"{path}.{key}")
        for key, item in value.items():
            if key in properties:
                _check(item, properties[key], root, f"{path}.{key}", errors)
            elif schema.get("additionalProperties", True) is False:
                fail("additionalProperties", f"{path}.{key}")
