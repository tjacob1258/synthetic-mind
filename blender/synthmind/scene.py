"""Assemble the full Blender scene from the spec, layout and a snapshot."""

import colorsys

import bpy

from . import animation, geometry, lighting, materials
from .geometry import to_blender

MEMORY_STAGE = 5      # Stages 0 to 4 are the layers.
LAYER_SIDE = 5.9      # Where layer titles sit, right of the plates.
ACTIVE_LABEL = 0.2    # Activation above which a node's label is emphasized.


def _collection(scene, name):
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    return collection


def _place(collection, name, data, location=(0, 0, 0)):
    obj = bpy.data.objects.new(name, data)
    obj.location = location
    collection.objects.link(obj)
    return obj


def _label(collection, text, location, size, material, camera, align="CENTER"):
    curve = bpy.data.curves.new(f"Label {text}", "FONT")
    curve.body, curve.size, curve.align_x = text, size, align
    curve.materials.append(material)
    obj = _place(collection, f"Label {text}", curve, location)
    obj.constraints.new("COPY_ROTATION").target = camera
    return obj


def _node_label(labels, node, location, lift, text_materials, camera):
    """Name a node. Active nodes get larger, brighter text."""
    active = node["activation"] > ACTIVE_LABEL
    _label(labels, node["label"], location + to_blender((0, lift, 0)), 0.46 if active else 0.3,
           text_materials[active], camera)


def _nearest_slot(position, lookup):
    return lookup.get(tuple(round(c, 3) for c in position))


def _memory_clusters(snapshot):
    """Map each memory id to a cluster number.

    A memory linked from a concept starts a cluster; any other memory joins the
    cluster it is most strongly linked to. Unlinked memories are left out.
    """
    kinds = {n["id"]: (n["kind"], n.get("layer")) for n in snapshot["nodes"]}
    seeds = [a["target"] for a in snapshot["associations"]
             if kinds[a["source"]] == ("recognizer", "concepts") and kinds[a["target"]][0] == "memory"]
    clusters = {seed: i for i, seed in enumerate(dict.fromkeys(seeds))}
    for link in sorted(snapshot["associations"], key=lambda a: -a["weight"]):
        ends = link["source"], link["target"]
        for here, there in (ends, ends[::-1]):
            if here in seeds and there not in clusters and kinds[there][0] == "memory":
                clusters[there] = clusters[here]
    return clusters


def _cluster_color(cluster, count):
    """Violet to pink, so clusters differ but never look like a layer."""
    hue = 0.62 + 0.3 * cluster / max(count, 1)
    return (*colorsys.hsv_to_rgb(hue % 1, 0.72, 1.0), 1.0)


def build_scene(spec, layout, snapshot):
    """Fill the current file with the mind. Returns the scene."""
    scene = bpy.context.scene
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    lighting.build_world(scene)
    pivot = lighting.build_rig(scene, _collection(scene, "Rig"))
    animation.animate_camera(pivot)

    stages = {layer["id"]: layer["index"] for layer in spec["layers"]}
    labels = _collection(scene, "Labels")
    text_materials = (materials.glow_material("Label idle", "#8C96B4", 0.3),
                      materials.glow_material("Label active", "#FFFFFF", 1.0))

    for layer, placed in zip(spec["layers"], layout["layers"]):
        _build_layer(scene, layer, placed, snapshot, labels, text_materials, pivot)
    _build_memories(scene, spec["memory_region"], snapshot, labels, text_materials, pivot)
    _build_pathways(scene, spec, snapshot, stages)

    lighting.setup_render(scene)
    animation.setup_timeline(scene)
    return scene


def _title(labels, text, height, hex_color, pivot):
    """A layer title that swings with the camera, so it stays on the right."""
    material = materials.glow_material(f"Title {text}", hex_color, 1.0)
    title = _label(labels, text, (LAYER_SIDE, 0, height - pivot.location.z), 0.8, material,
                   bpy.context.scene.camera, "LEFT")
    title.parent = pivot


def _build_layer(scene, layer, placed, snapshot, labels, text_materials, pivot):
    collection = _collection(scene, f"Layer {layer['index']} {layer['name']}")
    frame = _place(collection, f"Frame {layer['name']}", geometry.frame_mesh(f"frame_{layer['id']}"),
                   to_blender(placed["origin"]))
    frame.data.materials.append(materials.glow_material(f"Frame {layer['name']}", layer["color"], 0.5))
    _title(labels, layer["name"], layer["height"], layer["color"], pivot)

    nodes = [n for n in snapshot["nodes"] if n.get("layer") == layer["id"]]
    template = geometry.asset_mesh(layer["asset"])
    if "grid" in layer:
        lookup = {tuple(round(c, 3) for c in p): i for i, p in enumerate(placed["node_positions"])}
        activations = {}
        for node in nodes:
            slot = _nearest_slot(node["position"], lookup)
            if slot is None:
                raise ValueError(f"{node['id']} is not on a {layer['id']} slot")
            activations[slot] = node["activation"]
        mesh = geometry.grid_mesh(f"grid_{layer['id']}", template, placed["node_positions"],
                                  activations, layer["grid"]["channels"])
        material = materials.grid_material(f"Nodes {layer['name']}", layer["color"], 1.3)
        mesh.materials.append(material)
        _place(collection, f"Grid {layer['name']}", mesh)
        bpy.data.meshes.remove(template)
    else:
        material = materials.node_material(f"Nodes {layer['name']}", 1.4)
        template.materials.append(material)
        for node in nodes:
            obj = _place(collection, node["id"], template, to_blender(node["position"]))
            obj["activation"] = node["activation"]
            obj.color = materials.linear_color(layer["color"])
            if layer["id"] != "objects" and node["label"]:  # Objects repeat their concept's name.
                _node_label(labels, node, obj.location, 0.55, text_materials, scene.camera)
    animation.animate_level(material, layer["index"])


def _build_memories(scene, region, snapshot, labels, text_materials, pivot):
    collection = _collection(scene, "Memory")
    shell = _place(collection, "Memory shell", geometry.shell_mesh("memory_shell", region["radius"]),
                   to_blender(region["center"]))
    shell.data.materials.append(materials.glow_material("Memory shell", region["color"], 0.05))
    _title(labels, "Memory", region["center"][1], region["color"], pivot)

    template = geometry.asset_mesh(region["asset"])
    material = materials.node_material("Nodes Memory", 1.4)
    template.materials.append(material)
    clusters = _memory_clusters(snapshot)
    count = len(set(clusters.values()))
    for node in snapshot["nodes"]:
        if node["kind"] != "memory":
            continue
        obj = _place(collection, node["id"], template, to_blender(node["position"]))
        obj["activation"] = node["activation"]
        cluster = clusters.get(node["id"])
        obj.color = (0.4, 0.4, 0.45, 1) if cluster is None else _cluster_color(cluster, count)
        _node_label(labels, node, obj.location, 0.42, text_materials, scene.camera)
    animation.animate_level(material, MEMORY_STAGE)


def _build_pathways(scene, spec, snapshot, stages):
    """One mesh per stage, named by the stage its pathways start from."""
    collection = _collection(scene, "Pathways")
    colors = {layer["index"]: layer["color"] for layer in spec["layers"]}
    colors[MEMORY_STAGE] = spec["memory_region"]["color"]
    center = to_blender(spec["memory_region"]["center"])
    nodes = {n["id"]: n for n in snapshot["nodes"]}
    groups = {}
    for link in snapshot["associations"]:
        source, target = nodes[link["source"]], nodes[link["target"]]
        start, end = to_blender(source["position"]), to_blender(target["position"])
        stage = stages[source["layer"]] if source["kind"] == "recognizer" else MEMORY_STAGE
        if stage == MEMORY_STAGE:
            # Bow memory links away from the middle so they do not overlap.
            push = ((start + end) / 2 - center) * 0.25
            bow = (end - start) / 3 + push, (start - end) / 3 + push
        else:
            rise = to_blender((0, (end.z - start.z) * 0.5, 0))
            bow = rise, -rise
        radius = 0.008 + 0.03 * link["weight"] * (0.4 if stage < 2 else 1.0)
        active = min(source["activation"], target["activation"])
        groups.setdefault(stage, []).append((start, end, bow, radius, active))
    for stage, pathways in sorted(groups.items()):
        mesh = geometry.pathway_mesh(f"pathways_{stage}", pathways)
        material = materials.flow_material(f"Flow {stage}", colors[stage], 5.0)
        mesh.materials.append(material)
        _place(collection, f"Pathways {stage}", mesh)
        animation.animate_flow(material, stage)
