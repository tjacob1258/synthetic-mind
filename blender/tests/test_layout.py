"""Layout and demo network tests. No Blender needed."""

import unittest

from synthmind import contract
from synthmind.demo import CONCEPTS, demo_snapshot
from synthmind.layout import build_layout, dumps

GENERATED = contract.SHARED_DIR.parent / "godot" / "assets" / "generated"


class LayoutTests(unittest.TestCase):
    def setUp(self):
        self.spec = contract.load_spec()
        self.layout = build_layout(self.spec)

    def test_layout_is_valid_and_follows_the_spec(self):
        self.assertEqual(contract.check("layout", self.layout), [])
        self.assertEqual([l["id"] for l in self.layout["layers"]], [l["id"] for l in self.spec["layers"]])
        for spec_layer, layer in zip(self.spec["layers"], self.layout["layers"]):
            slots = layer["node_positions"]
            if "grid" in spec_layer:
                g = spec_layer["grid"]
                self.assertEqual(len(slots), g["columns"] * g["rows"] * g["channels"])
            self.assertEqual(len({tuple(p) for p in slots}), len(slots), "slots overlap")
            for x, y, z in slots:
                self.assertEqual(y, spec_layer["height"])
                self.assertLessEqual(max(abs(x), abs(z)), layer["size"][0] / 2)

    def test_grid_slot_order(self):
        """Row by row, then column, then channel; row 0 is farthest away."""
        slots = self.layout["layers"][0]["node_positions"]
        self.assertLess(slots[0][0], slots[1][0])
        self.assertLess(slots[0][2], slots[64][2])

    def test_every_concept_and_shape_has_a_slot(self):
        slots = {l["id"]: len(l["node_positions"]) for l in self.layout["layers"]}
        self.assertEqual(slots["shapes"], len(self.spec["shape_vocabulary"]))
        for layer in ("objects", "concepts"):
            self.assertGreaterEqual(slots[layer], len(self.spec["starter_concepts"]))

    def test_demo_snapshot(self):
        snapshot = demo_snapshot(self.spec, self.layout)
        self.assertEqual(contract.check("snapshot", snapshot), [])
        self.assertEqual(snapshot, demo_snapshot(self.spec, self.layout), "not repeatable")
        self.assertEqual(sorted(CONCEPTS), sorted(self.spec["starter_concepts"]))
        region = self.layout["memory_region"]
        for node in snapshot["nodes"]:
            if node["kind"] == "memory":
                offset = sum((a - b) ** 2 for a, b in zip(node["position"], region["center"])) ** 0.5
                self.assertLessEqual(offset, region["radius"], node["id"])

    def test_exported_layout_is_current(self):
        exported = (GENERATED / "layout.json").read_text(encoding="utf-8")
        self.assertEqual(exported, dumps(self.layout), "run blender/build_mind.py again")
