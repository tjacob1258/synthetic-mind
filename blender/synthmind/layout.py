"""Decide where every node slot sits, and write layout.json for Godot.

Pure Python (no bpy). Coordinates are meters with Y up, as in Godot;
geometry.to_blender() converts them.

Slot order matters, because Godot finds a slot by index:
  grid layers   row by row, then column, then channel
  shapes        in shape_vocabulary order, around a ring
  other layers  in order of creation, spread so that early slots are far apart
"""

import json
import math

GRID_WIDTH = 9.6
PLATE_THICKNESS = 0.2
GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
# Slots reserved for recognizers that users will teach at runtime.
LEARNED_SLOTS = {"objects": (24, 4.2), "concepts": (16, 3.6)}
SHAPE_RING_RADIUS = 3.2


def _round(point):
    return [round(c, 4) + 0.0 for c in point]


def _grid_slots(grid, height):
    """Row 0 is the far edge, so images read upright from the front (+Z)."""
    columns, rows, channels = grid["columns"], grid["rows"], grid["channels"]
    cell = GRID_WIDTH / columns
    side = math.ceil(math.sqrt(channels))  # Channels tile their cell.
    slots = []
    for row in range(rows):
        for column in range(columns):
            for channel in range(channels):
                x = (column + (channel % side + 0.5) / side) * cell - GRID_WIDTH / 2
                z = (row + (channel // side + 0.5) / side) * (GRID_WIDTH / rows) - GRID_WIDTH / 2
                slots.append((x, height, z))
    return slots


def _ring_slots(count, radius, height):
    angles = [2 * math.pi * i / count for i in range(count)]
    return [(radius * math.sin(a), height, radius * math.cos(a)) for a in angles]


def _disc_slots(count, radius, height):
    """Sunflower spiral: even spacing for any count."""
    slots = []
    for i in range(count):
        r, a = radius * math.sqrt((i + 0.5) / count), i * GOLDEN_ANGLE
        slots.append((r * math.cos(a), height, r * math.sin(a)))
    return _spread_order(slots)


def _spread_order(points):
    """Reorder so each point is as far as possible from the ones before it."""
    remaining = list(points[1:])
    ordered = [points[0]]
    while remaining:
        best = max(remaining, key=lambda p: min(math.dist(p, q) for q in ordered))
        remaining.remove(best)
        ordered.append(best)
    return ordered


def build_layout(spec):
    layers = []
    for layer in spec["layers"]:
        height = layer["height"]
        if "grid" in layer:
            slots = _grid_slots(layer["grid"], height)
        elif layer["id"] == "shapes":
            slots = _ring_slots(len(spec["shape_vocabulary"]), SHAPE_RING_RADIUS, height)
        else:
            count, radius = LEARNED_SLOTS[layer["id"]]
            slots = _disc_slots(count, radius, height)
        layers.append({
            "id": layer["id"],
            "origin": [0.0, height, 0.0],
            "size": [GRID_WIDTH, PLATE_THICKNESS, GRID_WIDTH],
            "node_positions": [_round(p) for p in slots],
        })
    region = spec["memory_region"]
    return {
        "spec_version": spec["spec_version"],
        "layers": layers,
        "memory_region": {"center": region["center"], "radius": region["radius"]},
    }


def sphere_points(count, center, radius):
    """Evenly spread points on a sphere."""
    points = []
    for i in range(count):
        y = 1 - 2 * (i + 0.5) / count
        r, a = math.sqrt(1 - y * y), i * GOLDEN_ANGLE
        points.append((center[0] + radius * r * math.cos(a),
                       center[1] + radius * y,
                       center[2] + radius * r * math.sin(a)))
    return points


def dumps(layout):
    """Compact JSON: indenting 5,000 positions would make a huge file."""
    return json.dumps(layout, separators=(",", ":")) + "\n"
