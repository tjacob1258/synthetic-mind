"""Materials for the Blender scene and for the exported meshes.

Animated materials expose a Value node, found by name:
  "Level"  how strongly a layer's active nodes glow, 0 to 1
  "Head"   position of the pulse along a pathway, 0 to 1
"""

import bpy

from . import compat

LEVEL = "Level"
HEAD = "Head"
PULSE_WIDTH = 0.16


def linear_color(hex_color):
    """Convert "#RRGGBB" to linear RGBA."""
    channels = [int(hex_color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels) + (1.0,)


class _Nodes:
    """Shorthand for building node trees."""

    def __init__(self, owner):
        self.tree = compat.empty_node_tree(owner)

    def add(self, kind, **settings):
        node = self.tree.nodes.new(kind)
        for key, value in settings.items():
            setattr(node, key, value)
        return node

    def link(self, output, socket):
        self.tree.links.new(output, socket)

    def math(self, operation, a, b=0.0, clamp=False):
        node = self.add("ShaderNodeMath", operation=operation, use_clamp=clamp)
        for socket, value in zip(node.inputs, (a, b)):
            if isinstance(value, (int, float)):
                socket.default_value = value
            else:
                self.link(value, socket)
        return node.outputs[0]

    def value(self, name, default):
        node = self.add("ShaderNodeValue", name=name, label=name)
        node.outputs[0].default_value = default
        return node.outputs[0]

    def attribute(self, name, source):
        return self.add("ShaderNodeAttribute", attribute_name=name, attribute_type=source).outputs["Fac"]


def _glowing(name, build, roughness=0.35, metallic=0.0, specular=0.5):
    """Principled material. build(nodes) returns (color, emission strength).

    color is a node socket or an RGBA tuple.
    """
    material = bpy.data.materials.new(name)
    nodes = _Nodes(material)
    shader = nodes.add("ShaderNodeBsdfPrincipled")
    nodes.link(shader.outputs[0], nodes.add("ShaderNodeOutputMaterial").inputs[0])
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Specular IOR Level"].default_value = specular
    color, strength = build(nodes)
    dark = nodes.add("ShaderNodeVectorMath", operation="SCALE")
    dark.inputs["Scale"].default_value = 0.25
    if isinstance(color, tuple):
        dark.inputs[0].default_value = color[:3]
        shader.inputs["Emission Color"].default_value = color
    else:
        nodes.link(color, dark.inputs[0])
        nodes.link(color, shader.inputs["Emission Color"])
    nodes.link(dark.outputs[0], shader.inputs["Base Color"])
    if isinstance(strength, (int, float)):
        shader.inputs["Emission Strength"].default_value = strength
    else:
        nodes.link(strength, shader.inputs["Emission Strength"])
    return material


def grid_material(name, hex_color, brightness):
    """For merged layers: activation is a vertex attribute."""
    def build(nodes):
        active = nodes.math("MULTIPLY", nodes.attribute("activation", "GEOMETRY"), nodes.value(LEVEL, 1.0))
        return linear_color(hex_color), nodes.math("ADD", nodes.math("MULTIPLY", active, brightness), 0.02)
    # Matte: a flat grid would otherwise mirror the lights as the camera swings.
    return _glowing(name, build, roughness=1.0, specular=0.0)


def node_material(name, brightness):
    """For single objects: color and activation come from the object."""
    def build(nodes):
        active = nodes.math("MULTIPLY", nodes.attribute("activation", "OBJECT"), nodes.value(LEVEL, 1.0))
        strength = nodes.math("ADD", nodes.math("MULTIPLY", active, brightness), 0.12)
        return nodes.add("ShaderNodeObjectInfo").outputs["Color"], strength
    return _glowing(name, build, roughness=0.2, metallic=0.3)


def flow_material(name, hex_color, brightness):
    """For pathways: a pulse travels from source to target.

    The pulse and the glow it leaves behind scale with activation.
    """
    def build(nodes):
        along, head = nodes.attribute("along", "GEOMETRY"), nodes.value(HEAD, 2.0)
        active = nodes.attribute("activation", "GEOMETRY")
        distance = nodes.math("ABSOLUTE", nodes.math("SUBTRACT", along, head))
        pulse = nodes.math("SUBTRACT", 1.0, nodes.math("DIVIDE", distance, PULSE_WIDTH), clamp=True)
        pulse = nodes.math("MULTIPLY", nodes.math("POWER", pulse, 2.0), brightness)
        trail = nodes.math("MULTIPLY", nodes.math("LESS_THAN", along, head), nodes.value(LEVEL, 1.0))
        glow = nodes.math("ADD", pulse, nodes.math("MULTIPLY", trail, 0.7))
        return linear_color(hex_color), nodes.math("ADD", nodes.math("MULTIPLY", glow, active), 0.03)
    return _glowing(name, build, roughness=0.6)


def glow_material(name, hex_color, strength):
    """Constant glow, for frames and labels."""
    return _glowing(name, lambda nodes: (linear_color(hex_color), strength))


def export_material(name, hex_color):
    """Simple material that glTF can store. Godot adds the live effects."""
    return _glowing(name, lambda nodes: (linear_color(hex_color), 0.2))
