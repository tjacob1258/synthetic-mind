"""Animate one thought: activity climbs the layers, then spreads in memory.

The clip loops: every value ends where it began.
"""

import math

from . import compat
from .materials import HEAD, LEVEL

FPS = 24
FRAME_END = 240
START = 10          # First frame of activity.
STEP = 27           # Frames between one stage lighting up and the next.
RISE = 12           # Frames for a stage to light up.
FADE_START, FADE_END = 212, 236
IDLE_LEVEL = 0.0
SWING_DEGREES = 24
STILL_FRAME = 164   # Everything is lit and pulses are crossing the memory.


def _key(owner, path, frames_and_values, interpolation):
    for frame, value in frames_and_values:
        setattr(owner, path, value)
        owner.keyframe_insert(path, frame=frame)
    for curve in compat.fcurves(owner.id_data):
        for point in curve.keyframe_points:
            point.interpolation = interpolation


def _socket(material, name):
    return material.node_tree.nodes[name].outputs[0]


def animate_level(material, stage):
    """Light a stage up when activity reaches it, then fade."""
    on = START + stage * STEP
    _key(_socket(material, LEVEL), "default_value",
         [(1, IDLE_LEVEL), (on, IDLE_LEVEL), (on + RISE, 1.0),
          (FADE_START, 1.0), (FADE_END, IDLE_LEVEL), (FRAME_END + 1, IDLE_LEVEL)], "LINEAR")


def animate_flow(material, stage):
    """Send a pulse from this stage's nodes to the next stage's."""
    start = START + stage * STEP + RISE // 2
    animate_level(material, stage)
    _key(_socket(material, HEAD), "default_value", [(start, -0.2), (start + STEP, 1.2)], "LINEAR")


def animate_camera(pivot):
    swing = math.radians(SWING_DEGREES)
    pivot.rotation_mode = "XYZ"
    _key(pivot, "rotation_euler",
         [(1, (0, 0, -swing)), (1 + FRAME_END // 2, (0, 0, swing)), (FRAME_END + 1, (0, 0, -swing))], "SINE")


def setup_timeline(scene):
    scene.render.fps = FPS
    scene.frame_start, scene.frame_end = 1, FRAME_END
    scene.frame_set(STILL_FRAME)
