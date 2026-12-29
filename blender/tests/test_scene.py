"""Scene and export tests. Skipped in plain Python; tools/test.py runs them in Blender."""

import json
import struct
import tempfile
import unittest
from pathlib import Path

try:
    import bpy
except ImportError:
    bpy = None

from synthmind import contract
from synthmind.demo import demo_snapshot
from synthmind.layout import build_layout


@unittest.skipUnless(bpy, "needs Blender")
class SceneTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from synthmind.scene import build_scene
        bpy.ops.wm.read_factory_settings(use_empty=True)
        cls.spec = contract.load_spec()
        cls.layout = build_layout(cls.spec)
        cls.snapshot = cls.make_snapshot()
        cls.scene = build_scene(cls.spec, cls.layout, cls.snapshot)

    @classmethod
    def make_snapshot(cls):
        return demo_snapshot(cls.spec, cls.layout)

    def test_every_node_and_link_is_drawn(self):
        from synthmind.geometry import TUBE_SIDES, TUBE_STEPS
        for node in self.snapshot["nodes"]:
            if node.get("layer") not in ("pixels", "edges"):
                obj = bpy.data.objects[node["id"]]
                self.assertAlmostEqual(obj["activation"], node["activation"], places=4)
                x, y, z = node["position"]
                for actual, expected in zip(obj.location, (x, -z, y)):
                    self.assertAlmostEqual(actual, expected, places=3)
        tubes = sum(len(o.data.vertices) for o in bpy.data.objects if o.name.startswith("Pathways"))
        self.assertEqual(tubes, len(self.snapshot["associations"]) * TUBE_SIDES * (TUBE_STEPS + 1))

    def test_grid_layers_carry_activation(self):
        for layer in self.spec["layers"][:2]:
            values = bpy.data.objects[f"Grid {layer['name']}"].data.attributes["activation"].data
            lit = sum(v.value > 0 for v in values) / 8  # Each node has 8 vertices.
            self.assertEqual(lit, sum(n.get("layer") == layer["id"] for n in self.snapshot["nodes"]))

    def test_activity_climbs_in_order(self):
        from synthmind import animation, compat
        starts = []
        for stage in range(6):
            tree = bpy.data.materials[f"Flow {stage}"].node_tree
            curves = compat.fcurves(tree)
            self.assertEqual(len(curves), 2)
            head = next(c for c in curves if len(c.keyframe_points) == 2)
            starts.append(head.keyframe_points[0].co.x)
        self.assertEqual(starts, sorted(set(starts)))
        self.assertLess(starts[-1] + animation.STEP, animation.FADE_START)

    def test_animation_loops(self):
        from synthmind import animation, compat
        ids = [m.node_tree for m in bpy.data.materials if compat.fcurves(m.node_tree)]
        ids.append(bpy.data.objects["Camera pivot"])
        self.assertGreater(len(ids), 6)
        for owner in ids:
            for curve in compat.fcurves(owner):
                if len(curve.keyframe_points) > 2:  # A pulse's Head rests off the pathway.
                    self.assertAlmostEqual(curve.evaluate(1), curve.evaluate(animation.FRAME_END + 1), places=5)

    def test_exports(self):
        from synthmind.export import export_assets
        with tempfile.TemporaryDirectory() as folder:
            export_assets(self.spec, folder)
            for asset in self.spec["assets"]:
                data = (Path(folder) / asset["file"]).read_bytes()
                magic, _, size, json_size = struct.unpack("<4sIII", data[:16])
                self.assertEqual((magic, size), (b"glTF", len(data)))
                document = json.loads(data[20:20 + json_size])
                self.assertEqual([m["name"] for m in document["meshes"]], [asset["id"]])
        self.assertIs(bpy.context.window.scene, self.scene)


@unittest.skipUnless(bpy, "needs Blender")
class SnapshotFileTests(unittest.TestCase):
    """A small snapshot from outside the demo, with empty layers."""

    def test_draws_a_snapshot_file(self):
        from synthmind.scene import build_scene
        bpy.ops.wm.read_factory_settings(use_empty=True)
        spec = contract.load_spec()
        snapshot = contract.load("snapshot", contract.SHARED_DIR / "fixtures" / "snapshot.valid.json")
        build_scene(spec, build_layout(spec), snapshot)
        for node in snapshot["nodes"]:
            self.assertIn(node["id"], bpy.data.objects)
        self.assertEqual([o.name for o in bpy.data.objects if o.name.startswith("Pathways")], ["Pathways 5"])
