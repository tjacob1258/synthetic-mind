"""Run the Python tests, in plain Python or inside Blender.

    python3 blender/tests/run_tests.py
    Blender --background --factory-startup --python blender/tests/run_tests.py
"""

import sys
import unittest
from pathlib import Path

TESTS = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS.parent))
sys.dont_write_bytecode = True

try:
    import bpy
    print(f"HOST Blender {bpy.app.version_string}")
except ImportError:
    print(f"HOST Python {sys.version.split()[0]}")

suite = unittest.defaultTestLoader.discover(str(TESTS))
result = unittest.TextTestRunner(stream=sys.stdout).run(suite)
passed = result.wasSuccessful() and result.testsRun > 0
print("TESTS_PASSED" if passed else "TESTS_FAILED")
sys.exit(0 if passed else 1)
