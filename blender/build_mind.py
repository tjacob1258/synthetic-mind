"""Build the mind in Blender, export assets for Godot, and optionally render.

    Blender --background --factory-startup --python-exit-code 1 \
        --python blender/build_mind.py -- [options]

Options:
    --still            render one image
    --animation        render the 10-second loop (slow)
    --snapshot FILE    draw this snapshot instead of the illustrative demo
    --scale PERCENT    render at a smaller size, e.g. 50

Always writes:
    godot/assets/generated/     one .glb per asset, plus layout.json
    blender/output/synthetic_mind.blend

With --snapshot, results are named after that file instead of synthetic_mind,
still and thought, so they do not replace the demo's.
"""

import argparse
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "blender"))

from synthmind import animation, compat, contract  # noqa: E402
from synthmind.demo import demo_snapshot  # noqa: E402
from synthmind.export import export_assets, export_layout  # noqa: E402
from synthmind.layout import build_layout  # noqa: E402
from synthmind.scene import build_scene  # noqa: E402

GENERATED = ROOT / "godot" / "assets" / "generated"
OUTPUT = ROOT / "blender" / "output"


def parse_arguments():
    own = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(prog="build_mind.py")
    parser.add_argument("--still", action="store_true")
    parser.add_argument("--animation", action="store_true")
    parser.add_argument("--snapshot", type=Path)
    parser.add_argument("--scale", type=int, default=100)
    return parser.parse_args(own)


def main():
    options = parse_arguments()
    compat.require_supported_version()
    spec = contract.load_spec()
    layout = build_layout(spec)
    snapshot = contract.load("snapshot", options.snapshot) if options.snapshot else demo_snapshot(spec, layout)

    export_assets(spec, GENERATED)
    export_layout(layout, GENERATED)
    print(f"EXPORTED {len(spec['assets'])} meshes and layout.json to {GENERATED}")

    scene = build_scene(spec, layout, snapshot)
    scene.render.resolution_percentage = options.scale
    name = options.snapshot.stem if options.snapshot else None
    OUTPUT.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0  # No .blend1 backups.
    blend = OUTPUT / f"{name or 'synthetic_mind'}.blend"
    bpy.ops.wm.save_as_mainfile(filepath=str(blend), compress=True)
    print(f"SAVED {blend}")

    if options.still:
        scene.frame_set(animation.STILL_FRAME)
        compat.set_image_output(scene)
        scene.render.filepath = str(OUTPUT / f"{name or 'still'}.png")
        bpy.ops.render.render(write_still=True)
        print(f"RENDERED {scene.render.filepath}")
    if options.animation:
        compat.set_video_output(scene)
        scene.render.filepath = str(OUTPUT / f"{name or 'thought'}.mp4")
        bpy.ops.render.render(animation=True)
        print(f"RENDERED {scene.render.filepath}")


main()
