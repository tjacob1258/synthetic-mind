"""Load and validate the JSON documents shared by Blender and Godot.

Two checks run in order: the JSON Schema, then the rules a schema cannot
express (unique ids, valid references, stable parameters).

Mirrors godot/core/contract/contract.gd. No bpy import, so this also runs in
plain Python.
"""

import hashlib
import json
from pathlib import Path

from .schema_validator import validate

SHARED_DIR = Path(__file__).resolve().parents[2] / "shared"
SPEC_PATH = SHARED_DIR / "mind_spec.json"


class ContractError(Exception):
    """A shared document is missing, malformed or invalid."""


def _reject_constant(name):
    raise ValueError(f"{name} is not valid JSON")


def read_json(path):
    try:
        text = Path(path).read_text(encoding="utf-8")
        # Python accepts NaN and Infinity by default; JSON does not.
        return json.loads(text, parse_constant=_reject_constant)
    except (OSError, ValueError) as exc:
        raise ContractError(f"cannot read {path}: {exc}") from exc


def check(kind, document):
    """Return sorted errors for a document of the given kind.

    kind is a schema name: mind_spec, layout, snapshot or mind_save.
    """
    schema = read_json(SHARED_DIR / "schemas" / f"{kind}.schema.json")
    errors = validate(document, schema)
    if errors:
        return errors  # The rules below assume a well-formed document.
    _RULES[kind](document, errors)
    return sorted(errors)


def load(kind, path):
    """Read a document and raise ContractError unless it is valid."""
    document = read_json(path)
    errors = check(kind, document)
    if errors:
        raise ContractError(f"{path} is not a valid {kind}: " + "; ".join(errors))
    return document


def load_spec():
    return load("mind_spec", SPEC_PATH)


def fingerprint(path=SPEC_PATH):
    """SHA-256 of a file, used to prove both tools read the same bytes."""
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _unique_ids(items, path, errors):
    seen = set()
    for i, item in enumerate(items):
        if item["id"] in seen:
            errors.append(f"duplicate {path}[{i}].id")
        seen.add(item["id"])
    return seen


def _links(associations, ids, errors):
    for i, link in enumerate(associations):
        for end in ("source", "target"):
            if link[end] not in ids:
                errors.append(f"reference $.associations[{i}].{end}")
        if link["source"] == link["target"]:
            errors.append(f"self_link $.associations[{i}]")


def _stability(parameters, path, errors):
    memory = parameters["memory"]
    # Total activity can only fade if each tick multiplies it by less than 1.
    if memory["retention"] + memory["spread"] >= 1:
        errors.append(f"unstable {path}.memory")


def _mind_spec_rules(doc, errors):
    _unique_ids(doc["layers"], "$.layers", errors)
    assets = _unique_ids(doc["assets"], "$.assets", errors)
    for i, layer in enumerate(doc["layers"]):
        if layer["index"] != i:
            errors.append(f"layer_order $.layers[{i}].index")
        if layer["asset"] not in assets:
            errors.append(f"reference $.layers[{i}].asset")
    if doc["memory_region"]["asset"] not in assets:
        errors.append("reference $.memory_region.asset")
    _stability(doc["defaults"], "$.defaults", errors)


def _layout_rules(doc, errors):
    _unique_ids(doc["layers"], "$.layers", errors)


def _snapshot_rules(doc, errors):
    ids = _unique_ids(doc["nodes"], "$.nodes", errors)
    _links(doc["associations"], ids, errors)


def _mind_save_rules(doc, errors):
    recognizers = _unique_ids(doc["recognizers"], "$.recognizers", errors)
    memories = _unique_ids(doc["memories"], "$.memories", errors)
    for i, memory in enumerate(doc["memories"]):
        if "concept_id" in memory and memory["concept_id"] not in recognizers:
            errors.append(f"reference $.memories[{i}].concept_id")
    _links(doc["associations"], memories, errors)
    pairs = set()
    for i, link in enumerate(doc["associations"]):
        pair = (link["source"], link["target"])
        if pair in pairs:
            errors.append(f"duplicate $.associations[{i}]")
        pairs.add(pair)
    _stability(doc["parameters"], "$.parameters", errors)


_RULES = {
    "mind_spec": _mind_spec_rules,
    "layout": _layout_rules,
    "snapshot": _snapshot_rules,
    "mind_save": _mind_save_rules,
}
