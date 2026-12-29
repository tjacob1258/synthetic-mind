"""An illustrative mind, used until Godot can export a real one.

The result is an ordinary snapshot document, so real snapshots take the same
path through the renderer. Weights and activations here are HAND-WRITTEN for
the picture. They are not output from the recognition or memory engine.

Pure Python (no bpy).
"""

import math

from .layout import sphere_points

# concept: (shapes its object is made of, related memories)
CONCEPTS = {
    "house": (["triangle", "rectangle"], ["door", "family", "shelter"]),
    "tree": (["circle", "rectangle"], ["leaf", "forest", "shade"]),
    "sun": (["circle", "line"], ["warmth", "light", "summer"]),
    "face": (["circle", "ellipse", "arc"], ["smile", "friend", "eyes"]),
    "car": (["rectangle", "circle"], ["road", "wheel", "speed"]),
    "boat": (["polygon", "triangle"], ["water", "sail", "island"]),
    "flower": (["ellipse", "circle", "line"], ["garden", "petal", "scent"]),
    "cup": (["rectangle", "arc"], ["coffee", "kitchen", "morning"]),
}
CROSS_LINKS = [
    ("house", "tree", 0.55), ("tree", "flower", 0.6), ("sun", "flower", 0.5),
    ("sun", "tree", 0.45), ("car", "road", 0.8), ("house", "kitchen", 0.7),
    ("family", "friend", 0.5), ("house", "car", 0.4), ("boat", "sun", 0.3),
    ("cup", "friend", 0.35), ("garden", "house", 0.5), ("shade", "summer", 0.4),
]
ACTIVE = "house"
IDLE = 0.04
IMAGE_SIZE = 64
EDGE_THRESHOLD = 0.45

# The "house" drawing as line segments, in pixels: (x0, y0, x1, y1).
ROOF = [(10, 30, 32, 9), (32, 9, 54, 30), (10, 30, 54, 30)]
WALLS = [(15, 30, 15, 54), (49, 30, 49, 54), (15, 54, 49, 54)]


def _segment_distance(x, y, segment):
    x0, y0, x1, y1 = segment
    dx, dy = x1 - x0, y1 - y0
    t = max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / (dx * dx + dy * dy)))
    return math.hypot(x - x0 - t * dx, y - y0 - t * dy)


def draw_house():
    """Rasterize the drawing as rows of brightness from 0 to 1."""
    return [[max(0.0, min(1.0, 1.8 - min(_segment_distance(x, y, s) for s in ROOF + WALLS)))
             for x in range(IMAGE_SIZE)] for y in range(IMAGE_SIZE)]


def _edge_strengths(cells):
    """Strength per (row, column, channel). Channels are 0, 45, 90, 135 degrees.

    Uses the known line directions, not image filtering: the real edge detector
    belongs to the Godot engine.
    """
    size = IMAGE_SIZE / cells
    found = {}
    for segment in ROOF + WALLS:
        x0, y0, x1, y1 = segment
        channel = round(math.degrees(math.atan2(y0 - y1, x1 - x0)) / 45) % 4
        for row in range(cells):
            for column in range(cells):
                d = _segment_distance((column + 0.5) * size, (row + 0.5) * size, segment)
                strength = max(0.0, 1.0 - d / size)
                key = (row, column, channel)
                found[key] = max(found.get(key, 0.0), strength)
    return {k: v for k, v in found.items() if v > EDGE_THRESHOLD}


def demo_snapshot(spec, layout):
    slots = {layer["id"]: layer["node_positions"] for layer in layout["layers"]}
    nodes, links = [], []

    def recognizer(node_id, layer, index, label, activation):
        nodes.append({"id": node_id, "kind": "recognizer", "layer": layer, "label": label,
                      "activation": round(activation, 4), "position": slots[layer][index]})

    def link(source, target, weight):
        links.append({"source": source, "target": target, "weight": round(weight, 4)})

    image = draw_house()
    for row, values in enumerate(image):
        for column, value in enumerate(values):
            if value > 0:
                recognizer(f"pixel:{row}:{column}", "pixels", row * IMAGE_SIZE + column, "", value)

    grid = next(layer["grid"] for layer in spec["layers"] if layer["id"] == "edges")
    cells, channels = grid["columns"], grid["channels"]
    size = IMAGE_SIZE // cells
    for (row, column, channel), strength in sorted(_edge_strengths(cells).items()):
        edge_id = f"edge:{row}:{column}:{channel}"
        recognizer(edge_id, "edges", (row * cells + column) * channels + channel, "", strength)
        value, y, x = max((image[y][x], y, x)
                          for y in range(row * size, (row + 1) * size)
                          for x in range(column * size, (column + 1) * size))
        if value > 0:
            link(f"pixel:{y}:{x}", edge_id, strength)
        # The roof base is shared, so split the drawing there.
        shape = "triangle" if (row + 0.5) * size < 31 else "rectangle"
        link(edge_id, f"shape:{shape}", strength * 0.6)

    active_shapes = CONCEPTS[ACTIVE][0]
    for i, shape in enumerate(spec["shape_vocabulary"]):
        recognizer(f"shape:{shape}", "shapes", i, shape, 0.92 if shape in active_shapes else IDLE)

    region = layout["memory_region"]
    centers = sphere_points(len(CONCEPTS), region["center"], region["radius"] * 0.62)
    memories = {}
    for i, (concept, (shapes, related)) in enumerate(CONCEPTS.items()):
        on = concept == ACTIVE
        recognizer(f"object:{concept}_1", "objects", i, f"{concept} drawing", 0.88 if on else IDLE)
        recognizer(f"concept:{concept}", "concepts", i, concept, 0.95 if on else IDLE)
        for shape in shapes:
            link(f"shape:{shape}", f"object:{concept}_1", 0.8)
        link(f"object:{concept}_1", f"concept:{concept}", 0.9)
        link(f"concept:{concept}", f"mem:{concept}", 0.9)
        memories[concept] = centers[i]
        # Related memories sit around their concept, facing outward.
        for j, position in enumerate(sphere_points(len(related), centers[i], region["radius"] * 0.3)):
            memories[related[j]] = position
            link(f"mem:{concept}", f"mem:{related[j]}", 0.85 - 0.12 * j)
    for source, target, weight in CROSS_LINKS:
        link(f"mem:{source}", f"mem:{target}", weight)

    activation = {f"mem:{ACTIVE}": 0.95}
    for item in links:
        ends = (item["source"], item["target"])
        if f"mem:{ACTIVE}" in ends and all(e.startswith("mem:") for e in ends):
            other = ends[0] if ends[1] == f"mem:{ACTIVE}" else ends[1]
            activation[other] = 0.9 * item["weight"]
    for label, position in memories.items():
        nodes.append({"id": f"mem:{label}", "kind": "memory", "label": label,
                      "activation": round(activation.get(f"mem:{label}", IDLE), 4),
                      "position": [round(c, 4) for c in position]})
    return {"spec_version": spec["spec_version"], "tick": 0, "nodes": nodes, "associations": links}
